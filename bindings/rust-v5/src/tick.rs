//! Ordered engine ticks for independent rules evaluated on one host snapshot.
//! A reference library must have one owner thread for all of its calls.
use super::{check, extension, Error, Extension, Limits, BATCH_MAX};
use std::marker::PhantomData;

const REQUEST: usize = 16;
const EVENT: usize = 104;
const REPORT: usize = 24 + EVENT;
const TICK: u32 = 8;
const WORKSPACE: u32 = 16;
const INVALID: Error = Error::Host(1);
const LIMIT: Error = Error::Host(2);

extern "C" {
    fn bc5_engine_version() -> u32;
    fn bc5_engine_features() -> u32;
    fn bc5_engine_prepare(
        previous: u32,
        arena: *mut u8,
        size: u32,
        source: u32,
        length: u32,
        signature: u32,
        signature_length: u32,
        fuel: u32,
        deadline_ms: u32,
        input_bytes: u32,
        output: u32,
    ) -> u32;
    fn bc5_engine_release(handle: u32) -> u32;
    fn bc5_engine_tick(
        arena: *mut u8,
        size: u32,
        requests: u32,
        count: u32,
        fuel: u64,
        events: u32,
        report: u32,
    ) -> u32;
}

#[repr(C)]
struct Table {
    base: Extension<unsafe extern "C" fn(u32, *mut usize) -> u32>,
    tick_into: unsafe extern "C" fn(*mut u8, u32, u32, u32, u64, u32, u32, *mut u8, usize) -> u32,
}

fn features() -> Result<u32, Error> {
    // Both queries are side-effect free and require no caller storage.
    let (version, mask) = unsafe { (bc5_engine_version(), bc5_engine_features()) };
    if version != 1 || mask & TICK == 0 {
        return Err(Error::Host(4));
    }
    Ok(mask)
}

#[derive(Debug, Clone, Copy)]
#[repr(u8)]
pub enum Kind {
    I32 = 1,
    Bool = 2,
    I8 = 3,
    I16 = 4,
    U16 = 5,
    U64 = 6,
    Bytes = 7,
    I64 = 9,
    U8 = 10,
    U32 = 11,
    Index = 12,
}

/// Expected source contract, supplied independently by the host.
#[derive(Clone, Copy)]
pub struct Signature<'a> {
    pub rule: &'a str,
    pub output: Kind,
    pub inputs: &'a [(&'a str, Kind)],
}

fn name(buf: &mut Vec<u8>, s: &str) -> Result<(), Error> {
    if s.is_empty() || s.len() > 64 || !s.is_ascii() {
        return Err(INVALID);
    }
    buf.push(s.len() as u8);
    buf.extend_from_slice(s.as_bytes());
    Ok(())
}

fn word(data: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(data[at..at + 4].try_into().unwrap())
}
fn cell(data: &[u8], at: usize) -> u64 {
    u64::from_le_bytes(data[at..at + 8].try_into().unwrap())
}
fn narrow(n: u64) -> Result<u32, Error> {
    u32::try_from(n).map_err(|_| LIMIT)
}

/// Sole owner of one registry handle. Cannot be cloned or sent to another thread.
///
/// ```compile_fail
/// use brownie_embed::tick::TickPlan;
/// fn requires_send<T: Send>() {}
/// requires_send::<TickPlan>();
/// ```
pub struct TickPlan {
    handle: u32,
    owner: PhantomData<*mut ()>,
}
impl TickPlan {
    pub fn prepare(source: &[u8], sig: Signature<'_>, limits: Limits) -> Result<Self, Error> {
        features()?;
        Ok(Self {
            handle: Self::install(0, source, sig, limits)?,
            owner: PhantomData,
        })
    }
    /// Invalidates queued requests for this generation only on success.
    pub fn replace(
        &mut self,
        source: &[u8],
        sig: Signature<'_>,
        limits: Limits,
    ) -> Result<(), Error> {
        self.handle = Self::install(self.handle, source, sig, limits)?;
        Ok(())
    }
    fn install(
        previous: u32,
        source: &[u8],
        sig: Signature<'_>,
        limits: Limits,
    ) -> Result<u32, Error> {
        if source.len() > 65536 || sig.inputs.len() > 8 {
            return Err(LIMIT);
        }
        let mut arena = vec![0; EVENT];
        arena.extend_from_slice(source);
        let start = arena.len();
        arena.extend_from_slice(&[sig.output as u8, sig.inputs.len() as u8]);
        name(&mut arena, sig.rule)?;
        for &(key, kind) in sig.inputs {
            arena.push(kind as u8);
            name(&mut arena, key)?;
        }
        // The event, source and signature are disjoint. No pointers escape the call.
        let status = unsafe {
            bc5_engine_prepare(
                previous,
                arena.as_mut_ptr(),
                arena.len() as u32,
                EVENT as u32,
                source.len() as u32,
                start as u32,
                (arena.len() - start) as u32,
                narrow(limits.fuel)?,
                narrow(limits.deadline_ms)?,
                narrow(limits.input_bytes)?,
                0,
            )
        };
        if status == 3 {
            return Err(Error::Compile(super::Event {
                bits: 0,
                fuel_used: 0,
                offset: word(&arena, 12).into(),
                generation: 0,
                outcome: 0,
                error: word(&arena, 8),
                reason: [0; 65],
            }));
        }
        check(status)?;
        Ok(word(&arena, 0))
    }
}
impl Drop for TickPlan {
    fn drop(&mut self) {
        // Successful replacement already released the superseded handle.
        unsafe {
            bc5_engine_release(self.handle);
        }
    }
}

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Backend {
    Workspace,
    Legacy,
}

/// Reusable scratch plus a bounded arena. No per-tick Rust allocation.
///
/// ```compile_fail
/// use brownie_embed::tick::TickWorkspace;
/// fn requires_sync<T: Sync>() {}
/// requires_sync::<TickWorkspace>();
/// ```
pub struct TickWorkspace {
    api: Option<Table>,
    arena: Vec<u8>,
    scratch: Vec<u8>,
    capacity: usize,
    events: usize,
    report: usize,
    owner: PhantomData<*mut ()>,
}

impl TickWorkspace {
    /// Select extension 12 when advertised. Engines with only the original
    /// tick feature use the allocating backend, visible through backend().
    pub fn new(rows: usize, input_bytes: usize) -> Result<Self, Error> {
        Self::build(rows, input_bytes, features()?)
    }
    /// Explicitly select the allocating engine tick, including on newer SDKs.
    pub fn legacy(rows: usize, input_bytes: usize) -> Result<Self, Error> {
        Self::build(rows, input_bytes, features()? & !WORKSPACE)
    }
    fn build(rows: usize, input_bytes: usize, mask: u32) -> Result<Self, Error> {
        if rows == 0 {
            return Err(INVALID);
        }
        if rows > BATCH_MAX {
            return Err(LIMIT);
        }
        let events = (rows * REQUEST).checked_add(input_bytes).ok_or(LIMIT)?;
        let total = events.checked_add(rows * EVENT + REPORT).ok_or(LIMIT)?;
        if total > u32::MAX as usize {
            return Err(LIMIT);
        }
        let mut bytes = 0;
        let api = if mask & WORKSPACE != 0 {
            // Extension 12 v1 matches bc5_engine_tick_v1 in brownie_engine_v1.h.
            let table = unsafe { extension(12, 1, |t: &Table| &t.base)? };
            unsafe {
                check((table.base.function)(rows as u32, &mut bytes))?;
            }
            Some(table)
        } else {
            None
        };
        Ok(Self {
            api,
            arena: vec![0; total],
            scratch: vec![0; bytes],
            capacity: rows,
            events,
            report: total - REPORT,
            owner: PhantomData,
        })
    }
    pub fn backend(&self) -> Backend {
        if self.api.is_some() {
            Backend::Workspace
        } else {
            Backend::Legacy
        }
    }
    pub fn begin(&mut self) -> Tick<'_> {
        Tick {
            count: 0,
            cursor: self.capacity * REQUEST,
            workspace: self,
        }
    }
}

pub struct Tick<'a> {
    workspace: &'a mut TickWorkspace,
    count: usize,
    cursor: usize,
}

#[derive(Debug, PartialEq, Eq)]
pub struct TickEvent<'a> {
    pub bits: u64,
    pub fuel_used: u64,
    pub offset: u32,
    pub error: u32,
    pub outcome: u32,
    pub reason: &'a [u8],
}
fn event(data: &[u8]) -> TickEvent<'_> {
    let reason = &data[32..97];
    TickEvent {
        bits: cell(data, 16),
        fuel_used: cell(data, 24),
        offset: word(data, 12),
        error: word(data, 8),
        outcome: word(data, 4),
        reason: &reason[..reason.iter().position(|&v| v == 0).unwrap_or(reason.len())],
    }
}

#[derive(Debug)]
pub struct Events<'a>(&'a [u8]);
impl<'a> Events<'a> {
    pub fn iter(&self) -> impl ExactSizeIterator<Item = TickEvent<'a>> + 'a {
        self.0.chunks_exact(EVENT).map(event)
    }
}

#[derive(Debug, PartialEq, Eq)]
pub enum Stop<'a> {
    Deferred,
    Guest(TickEvent<'a>),
    Host(u32),
}

#[derive(Debug)]
pub enum TickResult<'a> {
    Committed {
        events: Events<'a>,
        spent: u64,
    },
    Stopped {
        index: usize,
        cause: Stop<'a>,
        spent: u64,
        unknown: bool,
    },
}

impl<'a> Tick<'a> {
    /// Copy one bytes input or ordered little-endian cells. The engine
    /// resolves the captured generation at execution, never a replacement.
    pub fn push(&mut self, plan: &TickPlan, input: &[u8], cap: u32) -> Result<(), Error> {
        let w = &mut self.workspace;
        if self.count == w.capacity || input.len() > w.events - self.cursor {
            return Err(LIMIT);
        }
        let pos = self.count * REQUEST;
        let fields = [plan.handle, self.cursor as u32, input.len() as u32, cap];
        for (out, value) in w.arena[pos..pos + REQUEST].chunks_exact_mut(4).zip(fields) {
            out.copy_from_slice(&value.to_le_bytes());
        }
        w.arena[self.cursor..self.cursor + input.len()].copy_from_slice(input);
        self.count += 1;
        self.cursor += input.len();
        Ok(())
    }
    pub fn run(self, fuel: u64) -> Result<TickResult<'a>, Error> {
        if self.count == 0 {
            return Err(INVALID);
        }
        let w = self.workspace;
        let (ptr, size, n, e, r) = (
            w.arena.as_mut_ptr(),
            w.arena.len() as u32,
            self.count as u32,
            w.events as u32,
            w.report as u32,
        );
        // Construction checked all offsets and scratch capacity. The exclusive
        // borrow keeps both disjoint allocations live through synchronous FFI.
        unsafe {
            check(match &w.api {
                Some(table) => (table.tick_into)(
                    ptr,
                    size,
                    0,
                    n,
                    fuel,
                    e,
                    r,
                    w.scratch.as_mut_ptr(),
                    w.scratch.len(),
                ),
                None => bc5_engine_tick(ptr, size, 0, n, fuel, e, r),
            })?;
        }
        let report = &w.arena[w.report..];
        let index = word(report, 4) as usize;
        let spent = cell(report, 16);
        let state = word(report, 0);
        if state == 0 {
            let bytes = &w.arena[w.events..w.events + self.count * EVENT];
            if index != self.count
                || bytes.chunks_exact(EVENT).enumerate().any(|(i, row)| {
                    word(row, 0) != word(&w.arena, i * REQUEST) || word(row, 4) != 0
                })
            {
                return Err(INVALID);
            }
            return Ok(TickResult::Committed {
                events: Events(bytes),
                spent,
            });
        }
        if index >= self.count || word(report, 24) != word(&w.arena, index * REQUEST) {
            return Err(INVALID);
        }
        let cause = match state {
            1 => Stop::Deferred,
            2 => Stop::Guest(event(&report[24..])),
            3 => Stop::Host(word(report, 8)),
            _ => return Err(INVALID),
        };
        Ok(TickResult::Stopped {
            index,
            cause,
            spent,
            unknown: word(report, 12) != 0,
        })
    }
}
