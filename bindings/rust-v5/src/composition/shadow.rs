//! Opt-in sampling of a pinned active and candidate generation.
use super::{check, extension, Error, Extension, PipelineResult, Raw, Route};
use std::panic::{catch_unwind, resume_unwind, AssertUnwindSafe};
use std::ptr;

#[repr(C)]
#[derive(Debug, Default, Clone, Copy)]
pub struct ShadowReport {
    pub active: u64,
    pub candidate: u64,
    pub matched: u64,
    pub different: u64,
    pub incomparable: u64,
    pub skipped: u64,
    pub failure_stage_changes: u64,
    pub active_errors: u64,
    pub candidate_deadlines: u64,
    pub candidate_revocations: u64,
    pub candidate_cpu_ns: u64,
    pub clock_errors: u64,
}

type Acquire = unsafe extern "C" fn(Raw, u64, u64, *mut Raw) -> u32;
type Deliver = unsafe extern "C" fn(Raw, *const PipelineResult) -> u64;
#[repr(C)]
struct ShadowApi {
    base: Extension<Acquire>,
    execute: unsafe extern "C" fn(Raw, *const u8, usize, Deliver, Raw) -> u32,
    read: unsafe extern "C" fn(Raw, *mut ShadowReport) -> u32,
    publish: unsafe extern "C" fn(Raw, Raw) -> u32,
    close: unsafe extern "C" fn(Raw),
}

/// Keeps both snapshots alive. Acquire a fresh session for a new route decision.
pub struct Shadow {
    api: ShadowApi,
    handle: Raw,
}
impl Route {
    pub fn shadow(&self, active: u64, candidate: u64) -> Result<Shadow, Error> {
        let api = unsafe { extension(11, 1, |t: &ShadowApi| &t.base)? };
        let mut handle = ptr::null_mut();
        unsafe {
            check((api.base.function)(
                self.handle,
                active,
                candidate,
                &mut handle,
            ))?
        };
        Ok(Shadow { api, handle })
    }

    /// Explicitly publish the reviewed pair only if still staged on this route.
    pub fn publish_shadow(&self, pair: &Shadow) -> Result<(), Error> {
        unsafe { check((pair.api.publish)(self.handle, pair.handle)) }
    }
}

struct Delivery<F> {
    callback: Option<F>,
    panic: Option<Box<dyn std::any::Any + Send>>,
}

unsafe extern "C" fn deliver<F: FnOnce(&PipelineResult) -> u64>(
    context: Raw,
    result: *const PipelineResult,
) -> u64 {
    // The SDK calls synchronously, at most once, before execute returns.
    let delivery = &mut *context.cast::<Delivery<F>>();
    match catch_unwind(AssertUnwindSafe(|| {
        (delivery.callback.take().unwrap())(&*result)
    })) {
        Ok(budget) => budget,
        Err(payload) => {
            delivery.panic = Some(payload);
            0
        }
    }
}

impl Shadow {
    /// Deliver the active response first. Return a candidate time cap in
    /// milliseconds, or zero to skip. Candidate errors affect only the report.
    pub fn execute<F: FnOnce(&PipelineResult) -> u64>(
        &mut self,
        data: &[u8],
        callback: F,
    ) -> Result<(), Error> {
        let mut state = Delivery {
            callback: Some(callback),
            panic: None,
        };
        let status = unsafe {
            (self.api.execute)(
                self.handle,
                data.as_ptr(),
                data.len(),
                deliver::<F>,
                ptr::from_mut(&mut state).cast(),
            )
        };
        if let Some(payload) = state.panic {
            resume_unwind(payload);
        }
        check(status)
    }

    pub fn report(&self) -> Result<ShadowReport, Error> {
        let mut report = ShadowReport::default();
        unsafe { check((self.api.read)(self.handle, &mut report))? };
        Ok(report)
    }
}
impl Drop for Shadow {
    fn drop(&mut self) {
        unsafe { (self.api.close)(self.handle) }
    }
}
