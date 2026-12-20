//! Typed pipelines and incremental, length-prefixed input.
mod route;
mod shadow;
use super::{check, extension, Error, Event, Extension, Limits, Plan, Raw, Row, BATCH_MAX};
pub use route::{ContractChanges, Counters, Revision, Route, RouteInfo, StageDecision};
pub use shadow::{Shadow, ShadowReport};
use std::{mem::MaybeUninit, ptr};

#[repr(C)]
struct Stage {
    plan: Raw,
    limits: Limits,
}

#[repr(C)]
#[derive(Debug)]
pub struct PipelineResult {
    count: usize,
    stages: [Event; 8],
}
impl PipelineResult {
    pub fn stages(&self) -> &[Event] {
        &self.stages[..self.count]
    }
    pub fn failed_stage(&self) -> Option<usize> {
        (self.stages[self.count - 1].outcome != 0).then_some(self.count - 1)
    }
    pub fn value(&self) -> Option<u64> {
        self.failed_stage()
            .is_none()
            .then_some(self.stages[self.count - 1].bits)
    }
}
#[derive(Debug)]
pub struct PipelineError {
    pub error: Error,
    pub completed: Vec<PipelineResult>,
}

type OpenPipeline = unsafe extern "C" fn(*const Stage, usize, *mut Raw) -> u32;
#[repr(C)]
struct PipelineApi {
    base: Extension<OpenPipeline>,
    execute: unsafe extern "C" fn(Raw, *const u8, usize, *mut PipelineResult) -> u32,
    batch:
        unsafe extern "C" fn(Raw, *const Row, usize, *mut PipelineResult, usize, *mut usize) -> u32,
    close: unsafe extern "C" fn(Raw),
}

pub struct Pipeline {
    api: PipelineApi,
    handle: Raw,
}
fn stage_inputs(stages: &[(&Plan, Limits)]) -> Result<Vec<Stage>, Error> {
    if !(1..=8).contains(&stages.len()) {
        return Err(Error::Host(1));
    }
    Ok(stages
        .iter()
        .map(|(p, l)| Stage {
            plan: p.0,
            limits: *l,
        })
        .collect())
}
impl Pipeline {
    /// The native handle retains the plans and snapshots the run limits.
    pub fn open(stages: &[(&Plan, Limits)]) -> Result<Self, Error> {
        if !(2..=8).contains(&stages.len()) {
            return Err(Error::Host(1));
        }
        let api = unsafe { extension(5, 1, |t: &PipelineApi| &t.base)? };
        let inputs = stage_inputs(stages)?;
        let mut handle = ptr::null_mut();
        unsafe {
            check((api.base.function)(
                inputs.as_ptr(),
                inputs.len(),
                &mut handle,
            ))?;
        }
        Ok(Self { api, handle })
    }
    pub fn execute(&self, data: &[u8]) -> Result<PipelineResult, Error> {
        let mut out = MaybeUninit::uninit();
        unsafe {
            check((self.api.execute)(
                self.handle,
                data.as_ptr(),
                data.len(),
                out.as_mut_ptr(),
            ))?;
            Ok(out.assume_init())
        }
    }
    /// One deadline covers the entire ordered batch. On host error only
    /// whole rows preceding the failed row are returned.
    pub fn execute_batch(&self, rows: &[&[u8]]) -> Result<Vec<PipelineResult>, PipelineError> {
        if rows.len() > BATCH_MAX {
            return Err(PipelineError {
                error: Error::Host(2),
                completed: Vec::new(),
            });
        }
        let inputs: Vec<_> = rows
            .iter()
            .map(|row| Row {
                data: row.as_ptr(),
                size: row.len(),
            })
            .collect();
        let mut results = Vec::with_capacity(rows.len());
        let mut done = 0;
        let status = unsafe {
            (self.api.batch)(
                self.handle,
                inputs.as_ptr(),
                inputs.len(),
                results.as_mut_ptr(),
                rows.len(),
                &mut done,
            )
        };
        // The native call initializes all stage slots for each completed row.
        assert!(done <= rows.len());
        unsafe {
            results.set_len(done);
        }
        match check(status) {
            Ok(()) => Ok(results),
            Err(error) => Err(PipelineError {
                error,
                completed: results,
            }),
        }
    }
}
impl Drop for Pipeline {
    fn drop(&mut self) {
        unsafe { (self.api.close)(self.handle) }
    }
}

#[repr(C)]
#[derive(Debug, Default, Clone, Copy)]
pub struct Progress {
    pub consumed: usize,
    pub produced: usize,
    pub index: u64,
    state: u32,
    detail: u32,
}
#[derive(Debug, PartialEq, Eq)]
pub enum StreamState {
    NeedInput,
    NeedOutput,
    Complete,
    Stopped,
}
#[derive(Debug, PartialEq, Eq)]
pub enum FrameError {
    ShortHeader,
    ShortPayload,
    Oversized,
}
impl Progress {
    pub fn state(&self) -> StreamState {
        match self.state {
            0 => StreamState::NeedInput,
            1 => StreamState::NeedOutput,
            2 => StreamState::Complete,
            _ => StreamState::Stopped,
        }
    }
    pub fn frame_error(&self) -> Option<FrameError> {
        match self.detail {
            1 => Some(FrameError::ShortHeader),
            2 => Some(FrameError::ShortPayload),
            3 => Some(FrameError::Oversized),
            _ => None,
        }
    }
}
#[derive(Debug)]
pub struct StreamError {
    pub error: Error,
    pub progress: Progress,
}
type OpenStream = unsafe extern "C" fn(Raw, *const Limits, *mut Raw) -> u32;
type Feed<T> =
    unsafe extern "C" fn(Raw, *const u8, usize, u32, *mut T, usize, *mut Progress) -> u32;
type OpenPipelineStream = unsafe extern "C" fn(Raw, *mut Raw) -> u32;
#[repr(C)]
struct StreamApi<F, T> {
    base: Extension<F>,
    feed: Feed<T>,
    close: unsafe extern "C" fn(Raw),
}

pub struct Stream<T = Event> {
    feed: Feed<T>,
    close: unsafe extern "C" fn(Raw),
    handle: Raw,
    events: Vec<T>,
}
impl Pipeline {
    /// Retain this snapshot with one absolute deadline across all feeds.
    pub fn stream(&self) -> Result<Stream<PipelineResult>, Error> {
        let api = unsafe {
            extension(
                10,
                1,
                |t: &StreamApi<OpenPipelineStream, PipelineResult>| &t.base,
            )?
        };
        let mut handle = ptr::null_mut();
        unsafe { check((api.base.function)(self.handle, &mut handle))? };
        Ok(Stream {
            feed: api.feed,
            close: api.close,
            handle,
            events: Vec::new(),
        })
    }
}
impl Stream {
    pub fn open(plan: &Plan, limits: &Limits) -> Result<Self, Error> {
        let api = unsafe { extension(6, 1, |t: &StreamApi<OpenStream, Event>| &t.base)? };
        let mut handle = ptr::null_mut();
        unsafe {
            check((api.base.function)(plan.0, limits, &mut handle))?;
        }
        Ok(Self {
            feed: api.feed,
            close: api.close,
            handle,
            events: Vec::new(),
        })
    }
}
impl<T> Stream<T> {
    /// Events produced by the last feed, including the prefix before an error.
    pub fn events(&self) -> &[T] {
        &self.events
    }
    /// Resubmit only the unconsumed suffix, preserving the final flag.
    pub fn feed(
        &mut self,
        data: &[u8],
        end: bool,
        capacity: usize,
    ) -> Result<Progress, StreamError> {
        self.events.clear();
        let mut progress = Progress::default();
        if capacity > BATCH_MAX {
            return Err(StreamError {
                error: Error::Host(2),
                progress,
            });
        }
        self.events.reserve(capacity);
        let status = unsafe {
            (self.feed)(
                self.handle,
                data.as_ptr(),
                data.len(),
                end.into(),
                self.events.as_mut_ptr(),
                capacity,
                &mut progress,
            )
        };
        assert!(progress.produced <= capacity);
        // The stream publishes the prefix even on a terminal frame error.
        unsafe {
            self.events.set_len(progress.produced);
        }
        check(status).map_err(|error| StreamError { error, progress })?;
        Ok(progress)
    }
}
impl<T> Drop for Stream<T> {
    fn drop(&mut self) {
        unsafe { (self.close)(self.handle) }
    }
}
