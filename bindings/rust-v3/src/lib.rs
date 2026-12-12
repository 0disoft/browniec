//! Trusted Linux AMD64 hosts. Link against libbrownie.so.3. The caller
//! owns the approval store. Never derive approval from untrusted input.
//! Do not use inherited handles in a fork child.
//! ```compile_fail
//! fn transfer(ctx: brownie_embed::Context) {
//!     std::thread::spawn(move || drop(ctx));
//! }
//! ```
use std::{
    marker::PhantomData,
    mem::{size_of, MaybeUninit},
    rc::Rc,
};

#[repr(C)]
#[derive(Default, Debug, Copy, Clone)]
pub struct Event {
    pub value: i64,
    pub fuel_used: u64,
    pub offset: u64,
    pub error: u32,
    reserved: u32,
}
#[repr(C)]
pub struct Approval {
    pub digest: [u8; 64],
    pub generation: u64,
    pub fuel_ceiling: u64,
    pub deadline_ceiling_ms: u64,
}
#[repr(C)]
struct Image {
    id: u64,
    digest: [u8; 64],
}
type Compile = unsafe extern "C" fn(*const u8, usize, u32, *mut Image, *mut Event) -> u32;
#[repr(C)]
#[derive(Copy, Clone)]
struct Api {
    revision: u32,
    size: u32,
    compile: Compile,
    plan: unsafe extern "C" fn(u64, *const Approval, u64, u64, *mut u64) -> u32,
    context: unsafe extern "C" fn(*mut u64) -> u32,
    eval: unsafe extern "C" fn(u64, u64, i64, *mut Event) -> u32,
    revoke: unsafe extern "C" fn(u64) -> u32,
    release: unsafe extern "C" fn(u64) -> u32,
    compile_project: Compile,
    batch: unsafe extern "C" fn(u64, u64, *const i64, usize, *mut Event, usize) -> u32,
    begin: unsafe extern "C" fn(u64, u64, i64) -> u32,
    step: unsafe extern "C" fn(u64, u32, *mut Event) -> u32,
    cancel: unsafe extern "C" fn(u64) -> u32,
}
#[link(name = "brownie")]
unsafe extern "C" {
    fn bc_get_api_v3(revision: u32, size: usize, out: *mut Api) -> u32;
}
fn api() -> Result<Api, u32> {
    let mut raw = MaybeUninit::uninit();
    // The SDK initializes the whole table only on success.
    let status = unsafe { bc_get_api_v3(3, size_of::<Api>(), raw.as_mut_ptr()) };
    if status != 0 {
        return Err(status);
    }
    // A smaller preview may initialize just the prefix of our table.
    let ptr = raw.as_ptr();
    if unsafe { (*ptr).revision != 3 || (*ptr).size as usize != size_of::<Api>() } {
        return Err(9);
    }
    Ok(unsafe { raw.assume_init() })
}

struct Handle {
    api: Api,
    id: u64,
}
impl Drop for Handle {
    fn drop(&mut self) {
        unsafe {
            (self.api.release)(self.id);
        }
    }
}
pub struct Program {
    handle: Handle,
    digest: [u8; 64],
}
pub struct Plan(Handle);
pub struct Context(Handle, PhantomData<Rc<()>>);
impl Program {
    pub fn compile(source: &[u8], bits: u32) -> Result<Self, (u32, Event)> {
        Self::build(source, bits, |api| api.compile)
    }
    pub fn compile_project(snapshot: &[u8], bits: u32) -> Result<Self, (u32, Event)> {
        Self::build(snapshot, bits, |api| api.compile_project)
    }
    pub fn compile_bytes(source: &[u8], max_length: u32) -> Result<Self, (u32, Event)> {
        let typed = typed_api().map_err(|s| (s, Event::default()))?;
        Self::build(source, max_length, |_| typed.compile_bytes)
    }
    fn build(
        source: &[u8],
        parameter: u32,
        select: impl FnOnce(Api) -> Compile,
    ) -> Result<Self, (u32, Event)> {
        let mut diag = Event::default();
        let api = api().map_err(|s| (s, diag))?;
        let mut p = Image {
            id: 0,
            digest: [0; 64],
        };
        let compile = select(api);
        let status =
            unsafe { compile(source.as_ptr(), source.len(), parameter, &mut p, &mut diag) };
        if status != 0 {
            return Err((status, diag));
        }
        Ok(Self {
            handle: Handle { api, id: p.id },
            digest: p.digest,
        })
    }
    pub fn digest(&self) -> [u8; 64] {
        self.digest
    }
    pub fn plan(&self, approval: &Approval, fuel: u64, ms: u64) -> Result<Plan, u32> {
        let api = self.handle.api;
        let mut id = 0;
        let status = unsafe { (api.plan)(self.handle.id, approval, fuel, ms, &mut id) };
        if status != 0 {
            return Err(status);
        }
        Ok(Plan(Handle { api, id }))
    }
}
impl Plan {
    pub fn revoke(&self) -> Result<(), u32> {
        let status = unsafe { (self.0.api.revoke)(self.0.id) };
        if status != 0 {
            return Err(status);
        }
        Ok(())
    }
}
impl Context {
    pub fn new() -> Result<Self, u32> {
        let api = api()?;
        let mut id = 0;
        let status = unsafe { (api.context)(&mut id) };
        if status != 0 {
            return Err(status);
        }
        Ok(Self(Handle { api, id }, PhantomData))
    }
    pub fn batch(&mut self, plan: &Plan, inputs: &[i64], out: &mut [Event]) -> Result<(), u32> {
        let status = unsafe {
            (self.0.api.batch)(
                self.0.id,
                plan.0.id,
                inputs.as_ptr(),
                inputs.len(),
                out.as_mut_ptr(),
                out.len(),
            )
        };
        if status != 0 {
            return Err(status);
        }
        Ok(())
    }
    pub fn begin<'a>(&'a mut self, plan: &'a Plan, input: i64) -> Result<Pending<'a>, u32> {
        let status = unsafe { (self.0.api.begin)(self.0.id, plan.0.id, input) };
        if status != 0 {
            return Err(status);
        }
        Ok(Pending {
            ctx: self,
            _plan: plan,
            done: false,
        })
    }
    pub fn eval(&mut self, plan: &Plan, input: i64) -> Result<Event, u32> {
        let mut out = Event::default();
        let status = unsafe { (self.0.api.eval)(self.0.id, plan.0.id, input, &mut out) };
        if status != 0 {
            return Err(status);
        }
        Ok(out)
    }
}

/// Dropping a yielded call cancels it. The absolute deadline keeps running.
pub struct Pending<'a> {
    ctx: &'a mut Context,
    _plan: &'a Plan,
    done: bool,
}
impl Pending<'_> {
    pub fn step(&mut self, blocks: u32) -> Result<Option<Event>, u32> {
        if self.done {
            return Err(2);
        }
        let mut out = Event::default();
        let status = unsafe { (self.ctx.0.api.step)(self.ctx.0.id, blocks, &mut out) };
        match status {
            0 => {
                self.done = true;
                Ok(Some(out))
            }
            10 => Ok(None),
            error => Err(error),
        }
    }
}
impl Drop for Pending<'_> {
    fn drop(&mut self) {
        if !self.done {
            unsafe {
                (self.ctx.0.api.cancel)(self.ctx.0.id);
            }
        }
    }
}

#[test]
fn shared_plan() {
    let p = Program::compile(b"module main; fn i32 evaluate(i32 x){return x+1;}", 32).unwrap();
    let a = Approval {
        digest: p.digest(),
        generation: 1,
        fuel_ceiling: 256,
        deadline_ceiling_ms: 2000,
    };
    let plan = p.plan(&a, 256, 2000).unwrap();
    drop(p);
    std::thread::scope(|s| {
        s.spawn(|| {
            let e = Context::new().unwrap().eval(&plan, 76).unwrap();
            assert_eq!((e.value, e.error), (77, 0));
        });
    });
    let mut ctx = Context::new().unwrap();
    let mut rows = [Event::default(); 2];
    ctx.batch(&plan, &[76, i32::MAX as i64], &mut rows).unwrap();
    assert_eq!((rows[0].value, rows[1].error), (77, 6));
    drop(ctx.begin(&plan, 42).unwrap());
    let result = ctx.begin(&plan, 76).unwrap().step(1).unwrap().unwrap();
    assert_eq!(result.value, 77);
    plan.revoke().unwrap();
    assert_eq!(Context::new().unwrap().eval(&plan, 1).unwrap_err(), 6);
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Proof {
    Unknown,
    Proven,
    Exceeds,
}
#[derive(Debug, Clone, Copy)]
pub struct Cost {
    pub status: Proof,
    pub maximum_fuel: Option<u64>,
    pub maximum_frames: Option<u64>,
}
#[repr(C)]
#[derive(Default)]
struct CostRaw {
    fuel: u64,
    frames: u64,
    status: u32,
    reserved: u32,
}
#[repr(C)]
struct Extension {
    base: Api,
    analyze: unsafe extern "C" fn(u64, u64, *mut CostRaw) -> u32,
    route: unsafe extern "C" fn(u64, u32, *mut u64) -> u32,
    replace: unsafe extern "C" fn(u64, u64, u64, u32, *mut u64) -> u32,
}
fn extension() -> Result<Extension, u32> {
    let mut raw = MaybeUninit::<Extension>::uninit();
    let base = raw.as_mut_ptr().cast::<Api>();
    let status = unsafe { bc_get_api_v3(3, size_of::<Extension>(), base) };
    if status != 0 {
        return Err(status);
    }
    // An older SDK may have initialized only the original table.
    if unsafe { (*base).revision != 3 || (*base).size as usize != size_of::<Extension>() } {
        return Err(9);
    }
    Ok(unsafe { raw.assume_init() })
}

impl Program {
    pub fn analyze(&self, budget: u64) -> Result<Cost, u32> {
        let mut raw = CostRaw::default();
        let api = extension()?;
        let status = unsafe { (api.analyze)(self.handle.id, budget, &mut raw) };
        if status != 0 {
            return Err(status);
        }
        let status = match raw.status {
            0 => Proof::Unknown,
            1 => Proof::Proven,
            2 => Proof::Exceeds,
            _ => return Err(9),
        };
        Ok(Cost {
            status,
            maximum_fuel: (raw.fuel != 0).then_some(raw.fuel),
            maximum_frames: (raw.frames != 0).then_some(raw.frames),
        })
    }
}

pub enum Switch {
    Drain,
    RevokeOld,
}
/// A shared deployment. The first epoch is 1. The host serializes its
/// approval decisions, and a stale replace fails without changing the route.
pub struct Route(Plan);
impl Route {
    pub fn new(plan: &Plan, require_proof: bool) -> Result<Self, u32> {
        let api = extension()?;
        let mut id = 0;
        let status = unsafe { (api.route)(plan.0.id, require_proof as u32, &mut id) };
        if status != 0 {
            return Err(status);
        }
        Ok(Self(Plan(Handle { api: api.base, id })))
    }
    /// Use in Context::eval, Context::batch, Context::begin or Plan::revoke.
    pub fn current(&self) -> &Plan {
        &self.0
    }
    pub fn replace(&self, epoch: u64, candidate: &Plan, mode: Switch) -> Result<u64, u32> {
        let api = extension()?;
        let mut next = 0;
        let status = unsafe {
            (api.replace)(
                self.0 .0.id,
                epoch,
                candidate.0.id,
                matches!(mode, Switch::RevokeOld) as u32,
                &mut next,
            )
        };
        if status != 0 {
            return Err(status);
        }
        Ok(next)
    }
}

#[test]
fn deployment() {
    let make = |source: &[u8]| {
        let program = Program::compile(source, 32).unwrap();
        let cost = program.analyze(256).unwrap();
        assert_eq!(cost.status, Proof::Proven);
        let approval = Approval {
            digest: program.digest(),
            generation: 1,
            fuel_ceiling: 256,
            deadline_ceiling_ms: 1000,
        };
        program
            .plan(&approval, cost.maximum_fuel.unwrap(), 1000)
            .unwrap()
    };
    let a = make(b"module main;fn i32 evaluate(i32 x){return x;}");
    let b = make(b"module main;fn i32 evaluate(i32 x){return x+1;}");
    let route = Route::new(&a, true).unwrap();
    drop(a);
    let mut ctx = Context::new().unwrap();
    assert_eq!(ctx.eval(route.current(), 1).unwrap().value, 1);
    assert_eq!(route.replace(1, &b, Switch::Drain), Ok(2));
    assert_eq!(route.replace(1, &b, Switch::Drain), Err(9));
    assert_eq!(ctx.eval(route.current(), 1).unwrap().value, 2);
}

/// Budgets for a single bounded bulk operation. The workspace includes
/// staging, VM stores and additional worker stack reservations.
#[derive(Debug, Clone, Copy)]
pub struct BulkLimits {
    pub total_fuel: u64,
    pub deadline_ms: u64,
    pub workspace_bytes: u64,
    pub output_bytes: u64,
    pub workers: u32,
    pub chunk_rows: u32,
    pub require_proof: bool,
    pub reference: bool,
}
#[repr(C)]
struct RawLimits {
    fuel: u64,
    ms: u64,
    workspace: u64,
    output: u64,
    workers: u32,
    chunk: u32,
    flags: u32,
    reserved: u32,
}
impl From<BulkLimits> for RawLimits {
    fn from(limits: BulkLimits) -> Self {
        Self {
            fuel: limits.total_fuel,
            ms: limits.deadline_ms,
            workspace: limits.workspace_bytes,
            output: limits.output_bytes,
            workers: limits.workers,
            chunk: limits.chunk_rows,
            flags: u32::from(limits.require_proof) | (u32::from(limits.reference) << 1),
            reserved: 0,
        }
    }
}
#[repr(C)]
#[derive(Default, Debug, Clone, Copy)]
pub struct Progress {
    pub completed: u64,
    pub fuel_reserved: u64,
    pub fuel_used: u64,
    pub workspace_bytes: u64,
    pub workers: u32,
    fast: u32,
}
impl Progress {
    pub fn used_fast_path(&self) -> bool {
        self.fast != 0
    }
}
#[derive(Debug)]
pub struct BulkError {
    pub status: u32,
    pub progress: Progress,
}
#[repr(C)]
struct Api12 {
    previous: Extension,
    bulk: unsafe extern "C" fn(
        u64,
        u64,
        *const i64,
        usize,
        *const RawLimits,
        *mut Event,
        usize,
        *mut Progress,
    ) -> u32,
}
impl Context {
    /// Only out[..progress.completed] was published, including on error.
    pub fn bulk(
        &mut self,
        plan: &Plan,
        inputs: &[i64],
        limits: BulkLimits,
        out: &mut [Event],
    ) -> Result<Progress, BulkError> {
        let mut progress = Progress::default();
        let mut raw = MaybeUninit::<Api12>::uninit();
        let ptr = raw.as_mut_ptr().cast::<Api>();
        let size = size_of::<Api12>();
        let status = unsafe { bc_get_api_v3(3, size, ptr) };
        if status != 0 {
            return Err(BulkError { status, progress });
        }
        // Older tables initialize only their prefix.
        if unsafe { (*ptr).revision != 3 || (*ptr).size as usize != size } {
            return Err(BulkError {
                status: 9,
                progress,
            });
        }
        let api = unsafe { raw.assume_init() };
        let config = RawLimits::from(limits);
        let status = unsafe {
            (api.bulk)(
                self.0.id,
                plan.0.id,
                inputs.as_ptr(),
                inputs.len(),
                &config,
                out.as_mut_ptr(),
                out.len(),
                &mut progress,
            )
        };
        if status != 0 {
            return Err(BulkError { status, progress });
        }
        Ok(progress)
    }
}
#[test]
fn bounded_bulk() {
    let p = Program::compile(b"module main;fn i64 evaluate(i64 x){return x+1;}", 64).unwrap();
    let a = Approval {
        digest: p.digest(),
        generation: 1,
        fuel_ceiling: 256,
        deadline_ceiling_ms: 1000,
    };
    let plan = p.plan(&a, 256, 1000).unwrap();
    let route = Route::new(&plan, true).unwrap();
    let cost = p.analyze(256).unwrap().maximum_fuel.unwrap();
    let mut ctx = Context::new().unwrap();
    let mut rows = [Event::default(); 3];
    let mut limits = BulkLimits {
        total_fuel: cost * 3,
        deadline_ms: 1000,
        workspace_bytes: 64 << 20,
        output_bytes: 96,
        workers: 2,
        chunk_rows: 2,
        require_proof: true,
        reference: false,
    };
    let input = [1, i64::MAX, -1];
    let progress = ctx
        .bulk(route.current(), &input, limits, &mut rows)
        .unwrap();
    assert_eq!(progress.completed, 3);
    assert!(progress.used_fast_path());
    assert_eq!((rows[0].value, rows[1].error, rows[2].value), (2, 6, 0));
    limits.total_fuel -= 1;
    let err = ctx.bulk(&plan, &input, limits, &mut rows).unwrap_err();
    assert_eq!((err.status, err.progress.completed), (3, 0));
}

/// Sentinel for a missing edge in the maximum-Fuel witness.
pub const NO_PC: u64 = 256;

#[repr(C)]
#[derive(Debug, Copy, Clone)]
pub struct Block {
    pub cost: u64,
    pub offset: u64,
    pub function_id: u64,
    pub successor: u64,
    pub callee: u64,
    pub visits: u64,
}

#[repr(C)]
#[derive(Debug)]
pub struct Trace {
    /// Indexed by PC. Only leaders have nonzero cost.
    pub blocks: [Block; 256],
    pub entry: u64,
    /// 0 finite, 1 cycle, 2 proof ceiling.
    pub reason: u64,
    pub unresolved: u64,
}

#[derive(Debug, Copy, Clone)]
#[repr(u32)]
pub enum Stage {
    Compile = 0,
    Execute = 1,
}

#[derive(Debug)]
pub struct Diagnostic {
    pub stage: Stage,
    pub error: u32,
    pub name: String,
    pub message: String,
    pub location: Option<(u64, u64)>,
}

#[repr(C)]
struct RawDiagnostic {
    name: *const std::ffi::c_char,
    message: *const std::ffi::c_char,
    line: u64,
    byte_column: u64,
    stage: u32,
    error: u32,
}

#[repr(C)]
struct Api111 {
    previous: Api12,
    explain: unsafe extern "C" fn(u64, *mut Trace) -> u32,
    describe: unsafe extern "C" fn(u32, *const Event, *const u8, usize, *mut RawDiagnostic) -> u32,
}

fn details() -> Result<Api111, u32> {
    let mut raw = MaybeUninit::<Api111>::uninit();
    let base = raw.as_mut_ptr().cast::<Api>();
    let size = size_of::<Api111>();
    let status = unsafe { bc_get_api_v3(3, size, base) };
    if status != 0 {
        return Err(status);
    }
    // Older tables initialize only their prefix.
    if unsafe { (*base).revision != 3 || (*base).size as usize != size } {
        return Err(9);
    }
    Ok(unsafe { raw.assume_init() })
}

impl Program {
    pub fn explain(&self) -> Result<Trace, u32> {
        let api = details()?;
        let mut trace = MaybeUninit::uninit();
        let status = unsafe { (api.explain)(self.handle.id, trace.as_mut_ptr()) };
        if status != 0 {
            return Err(status);
        }
        Ok(unsafe { trace.assume_init() })
    }
}

impl Event {
    /// Supply concatenated source bytes (without framing) or an empty slice for names only.
    pub fn describe(&self, stage: Stage, source: &[u8]) -> Result<Diagnostic, u32> {
        let api = details()?;
        let mut raw = MaybeUninit::uninit();
        let status = unsafe {
            (api.describe)(
                stage as u32,
                self,
                source.as_ptr(),
                source.len(),
                raw.as_mut_ptr(),
            )
        };
        if status != 0 {
            return Err(status);
        }
        let d = unsafe { raw.assume_init() };
        // The SDK returns static NUL-terminated strings on success.
        let text = |ptr| {
            unsafe { std::ffi::CStr::from_ptr(ptr) }
                .to_string_lossy()
                .into_owned()
        };
        Ok(Diagnostic {
            stage,
            error: d.error,
            name: text(d.name),
            message: text(d.message),
            location: (d.line != 0).then_some((d.line, d.byte_column)),
        })
    }
}

#[test]
fn proof_and_diagnostics() {
    let source = b"module main;\nfn i32 evaluate(i32 x){return 42/x;}";
    let p = Program::compile(source, 32).unwrap();
    let t = p.explain().unwrap();
    assert_eq!((t.reason, t.unresolved), (0, NO_PC));
    let charge = t.blocks.iter().map(|b| b.visits * b.cost).sum::<u64>();
    assert_eq!(Some(charge), p.analyze(256).unwrap().maximum_fuel);
    let a = Approval {
        digest: p.digest(),
        generation: 1,
        fuel_ceiling: 256,
        deadline_ceiling_ms: 1000,
    };
    let plan = p.plan(&a, 256, 1000).unwrap();
    let e = Context::new().unwrap().eval(&plan, 0).unwrap();
    let d = e.describe(Stage::Execute, source).unwrap();
    assert_eq!(d.name, "zero_divisor");
    assert_eq!(d.location.unwrap().0, 2);
    assert_eq!(e.describe(Stage::Execute, &[]).unwrap().location, None);
}

#[repr(C)]
struct Api113 {
    previous: Api111,
    compile_bytes: Compile,
    eval_bytes: unsafe extern "C" fn(u64, u64, *const u8, usize, *mut Event) -> u32,
}

fn typed_api() -> Result<Api113, u32> {
    let mut raw = MaybeUninit::<Api113>::uninit();
    let base = raw.as_mut_ptr().cast::<Api>();
    let size = size_of::<Api113>();
    let status = unsafe { bc_get_api_v3(3, size, base) };
    if status != 0 {
        return Err(status);
    }
    // Older tables initialize only their prefix.
    if unsafe { (*base).revision != 3 || (*base).size as usize != size } {
        return Err(9);
    }
    Ok(unsafe { raw.assume_init() })
}

impl Context {
    pub fn eval_bytes(&mut self, plan: &Plan, input: &[u8]) -> Result<Event, u32> {
        let api = typed_api()?;
        let mut event = Event::default();
        let status = unsafe {
            (api.eval_bytes)(
                self.0.id,
                plan.0.id,
                input.as_ptr(),
                input.len(),
                &mut event,
            )
        };
        if status != 0 {
            return Err(status);
        }
        Ok(event)
    }
}

#[test]
fn borrowed_bytes() {
    let source = b"module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}";
    let program = Program::compile_bytes(source, 2).unwrap();
    let approval = Approval {
        digest: program.digest(),
        generation: 1,
        fuel_ceiling: 1000000,
        deadline_ceiling_ms: 1000,
    };
    let plan = program.plan(&approval, 1000000, 1000).unwrap();
    drop(program);
    let mut ctx = Context::new().unwrap();
    assert_eq!(ctx.eval_bytes(&plan, &[255, 0]).unwrap().value, 255);
    assert_eq!(ctx.eval_bytes(&plan, &[]).unwrap().error, 14);
    assert_eq!(ctx.eval_bytes(&plan, &[1, 2, 3]).unwrap_err(), 1);
    assert_eq!(ctx.eval(&plan, 1).unwrap_err(), 9);
    plan.revoke().unwrap();
    assert_eq!(ctx.eval_bytes(&plan, &[1]).unwrap_err(), 6);
}

#[repr(C)]
struct Api114 {
    previous: Api113,
    bulk_bytes: unsafe extern "C" fn(
        u64,
        u64,
        *const u8,
        usize,
        *const u32,
        usize,
        *const RawLimits,
        *mut Event,
        usize,
        *mut Progress,
    ) -> u32,
}

impl Context {
    /// Adjacent offsets delimit each record, starting at zero and ending
    /// at payload.len(). Only the completed prefix is published on error.
    pub fn bulk_bytes(
        &mut self,
        plan: &Plan,
        payload: &[u8],
        offsets: &[u32],
        limits: BulkLimits,
        out: &mut [Event],
    ) -> Result<Progress, BulkError> {
        let mut progress = Progress::default();
        if offsets.len() < 2 {
            return Err(BulkError {
                status: 1,
                progress,
            });
        }
        let mut raw = MaybeUninit::<Api114>::uninit();
        let ptr = raw.as_mut_ptr().cast::<Api>();
        let size = size_of::<Api114>();
        let status = unsafe { bc_get_api_v3(3, size, ptr) };
        if status != 0 {
            return Err(BulkError { status, progress });
        }
        if unsafe { (*ptr).revision != 3 || (*ptr).size as usize != size } {
            return Err(BulkError {
                status: 9,
                progress,
            });
        }
        let api = unsafe { raw.assume_init() };
        let config = RawLimits::from(limits);
        let status = unsafe {
            (api.bulk_bytes)(
                self.0.id,
                plan.0.id,
                payload.as_ptr(),
                payload.len(),
                offsets.as_ptr(),
                offsets.len() - 1,
                &config,
                out.as_mut_ptr(),
                out.len(),
                &mut progress,
            )
        };
        if status != 0 {
            return Err(BulkError { status, progress });
        }
        Ok(progress)
    }
}

#[repr(C)]
struct Api118 {
    previous: Api114,
    byte_path: unsafe extern "C" fn(u64, *mut u32) -> u32,
}

#[repr(C)]
#[derive(Debug, Default, Copy, Clone)]
pub struct AutoProgress {
    pub progress: Progress,
    pub chunk_rows: u32,
    reserved: u32,
}

#[repr(C)]
struct Api119 {
    previous: Api118,
    bulk_bytes_auto: unsafe extern "C" fn(
        u64,
        u64,
        *const u8,
        usize,
        *const u32,
        usize,
        *const RawLimits,
        *mut Event,
        usize,
        *mut AutoProgress,
    ) -> u32,
}

#[derive(Debug)]
pub struct AutoBulkError {
    pub status: u32,
    pub report: AutoProgress,
}

impl Context {
    /// Select workers and publication window within the requested ceilings.
    /// On failure only out[..report.progress.completed] has been published.
    pub fn bulk_bytes_auto(
        &mut self,
        plan: &Plan,
        payload: &[u8],
        offsets: &[u32],
        limits: BulkLimits,
        out: &mut [Event],
    ) -> Result<AutoProgress, AutoBulkError> {
        let mut report = AutoProgress::default();
        if offsets.len() < 2 {
            return Err(AutoBulkError { status: 1, report });
        }
        let mut raw = MaybeUninit::<Api119>::uninit();
        let ptr = raw.as_mut_ptr().cast::<Api>();
        let size = size_of::<Api119>();
        let status = unsafe { bc_get_api_v3(3, size, ptr) };
        if status != 0 {
            return Err(AutoBulkError { status, report });
        }
        if unsafe { (*ptr).revision != 3 || (*ptr).size as usize != size } {
            return Err(AutoBulkError { status: 9, report });
        }
        let api = unsafe { raw.assume_init() };
        let config = RawLimits::from(limits);
        let status = unsafe {
            (api.bulk_bytes_auto)(
                self.0.id,
                plan.0.id,
                payload.as_ptr(),
                payload.len(),
                offsets.as_ptr(),
                offsets.len() - 1,
                &config,
                out.as_mut_ptr(),
                out.len(),
                &mut report,
            )
        };
        if status != 0 {
            return Err(AutoBulkError { status, report });
        }
        Ok(report)
    }
}

#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub enum BytePath {
    General,
    Compact,
}

impl Program {
    /// Default execution path for a byte program. Requires the 1.18 table.
    pub fn byte_path(&self) -> Result<BytePath, u32> {
        let mut raw = MaybeUninit::<Api118>::uninit();
        let ptr = raw.as_mut_ptr().cast::<Api>();
        let size = size_of::<Api118>();
        let status = unsafe { bc_get_api_v3(3, size, ptr) };
        if status != 0 {
            return Err(status);
        }
        if unsafe { (*ptr).revision != 3 || (*ptr).size as usize != size } {
            return Err(9);
        }
        let api = unsafe { raw.assume_init() };
        let mut path = 0;
        let status = unsafe { (api.byte_path)(self.handle.id, &mut path) };
        if status != 0 {
            return Err(status);
        }
        match path {
            0 => Ok(BytePath::General),
            1 => Ok(BytePath::Compact),
            _ => Err(9),
        }
    }
}

#[test]
fn byte_records() {
    let program = Program::compile_bytes(
        b"module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}",
        2,
    )
    .unwrap();
    let approval = Approval {
        digest: program.digest(),
        generation: 1,
        fuel_ceiling: 1000000,
        deadline_ceiling_ms: 1000,
    };
    let plan = program.plan(&approval, 1000000, 1000).unwrap();
    let mut ctx = Context::new().unwrap();
    let limits = BulkLimits {
        total_fuel: 3000000,
        deadline_ms: 1000,
        workspace_bytes: 32 << 20,
        output_bytes: 96,
        workers: 2,
        chunk_rows: 2,
        require_proof: false,
        reference: false,
    };
    let mut out = [Event::default(); 3];
    let report = ctx
        .bulk_bytes(&plan, &[255, 0, 42], &[0, 2, 2, 3], limits, &mut out)
        .unwrap();
    assert_eq!(program.byte_path(), Ok(BytePath::Compact));
    assert!(report.used_fast_path());
    assert_eq!(report.completed, 3);
    assert_eq!((out[0].value, out[1].error, out[2].value), (255, 14, 42));
    assert_eq!(
        ctx.bulk_bytes(&plan, &[], &[], limits, &mut out)
            .unwrap_err()
            .status,
        1
    );
    assert_eq!(
        ctx.bulk_bytes(&plan, &[1], &[0, 2], limits, &mut out)
            .unwrap_err()
            .status,
        1
    );
    assert_eq!(out[0].value, 255);
    let auto = ctx
        .bulk_bytes_auto(&plan, &[255, 0, 42], &[0, 2, 2, 3], limits, &mut out)
        .unwrap();
    assert_eq!(
        (
            auto.progress.workers,
            auto.chunk_rows,
            auto.progress.completed
        ),
        (1, 2, 3)
    );
    assert_eq!(auto.progress.fuel_used, report.fuel_used);
    assert_eq!((out[0].value, out[1].error, out[2].value), (255, 14, 42));
    let err = ctx
        .bulk_bytes_auto(&plan, &[], &[], limits, &mut out)
        .unwrap_err();
    assert_eq!((err.status, err.report.progress.completed), (1, 0));
}
