//! Linux AMD64 Brownie 3 typed host. Only trusted hosts issue approvals.
mod composition;
pub mod tick;
pub use composition::{
    ContractChanges, Counters, FrameError, Pipeline, PipelineError, PipelineResult, Progress,
    Revision, Route, RouteInfo, Shadow, ShadowReport, StageDecision, Stream, StreamError,
    StreamState,
};
use std::{
    ffi::c_void,
    mem::{size_of, MaybeUninit},
    ptr,
    sync::OnceLock,
};
type Raw = *mut c_void;
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct Field {
    pub name: [u8; 65],
    pub kind: u8,
}
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct Descriptor {
    pub size: u32,
    pub revision: u32,
    pub digest: [u8; 64],
    pub name: [u8; 65],
    pub output: u8,
    pub count: u32,
    pub instructions: u32,
    pub functions: u32,
    pub cost_revision: u32,
    pub fields: [Field; 8],
}
#[repr(C)]
#[derive(Clone, Copy)]
pub struct Limits {
    pub fuel: u64,
    pub deadline_ms: u64,
    pub input_bytes: u64,
}
#[repr(C)]
pub struct Approval {
    pub digest: [u8; 64],
    pub generation: u64,
    pub limits: Limits,
}
#[repr(C)]
#[derive(Debug)]
pub struct Event {
    pub bits: u64,
    pub fuel_used: u64,
    pub offset: u64,
    pub generation: u64,
    pub outcome: u32,
    pub error: u32,
    pub reason: [u8; 65],
}
#[derive(Debug)]
pub enum Error {
    Host(u32),
    Compile(Event),
}
#[repr(C)]
struct Api {
    revision: u32,
    size: u32,
    compile: unsafe extern "C" fn(*const u8, usize, *mut Raw, *mut Descriptor, *mut Event) -> u32,
    approve: unsafe extern "C" fn(Raw, *const Approval, *mut Raw) -> u32,
    execute: unsafe extern "C" fn(Raw, *const Limits, *const u8, usize, *mut Event) -> u32,
    revoke: unsafe extern "C" fn(Raw, u64) -> u32,
    drop_image: unsafe extern "C" fn(Raw),
    drop_plan: unsafe extern "C" fn(Raw),
    migrate: unsafe extern "C" fn(*const u8, usize, *mut u8, usize, *mut usize, *mut Event) -> u32,
}
#[link(name = "libbrownie.so.5", kind = "dylib", modifiers = "+verbatim")]
extern "C" {
    fn bc5_query_extension(id: u32, version: u32, size: usize, out: Raw) -> u32;
    fn bc_get_api_v5(revision: u32, size: usize, out: *mut Api) -> u32;
}
fn api() -> &'static Api {
    static API: OnceLock<Api> = OnceLock::new();
    API.get_or_init(|| unsafe {
        let mut a = MaybeUninit::uninit();
        assert_eq!(bc_get_api_v5(5, size_of::<Api>(), a.as_mut_ptr()), 0);
        assert_eq!(
            ptr::addr_of!((*a.as_ptr()).size).read() as usize,
            size_of::<Api>()
        );
        a.assume_init()
    })
}
fn check(code: u32) -> Result<(), Error> {
    if code == 0 {
        Ok(())
    } else {
        Err(Error::Host(code))
    }
}
pub struct Program(Raw, Descriptor);
pub struct Plan(Raw, [u8; 64], Limits);
impl Drop for Program {
    fn drop(&mut self) {
        unsafe { (api().drop_image)(self.0) }
    }
}
impl Drop for Plan {
    fn drop(&mut self) {
        unsafe { (api().drop_plan)(self.0) }
    }
}
impl Program {
    pub fn compile(source: &[u8]) -> Result<Self, Error> {
        let mut h = ptr::null_mut();
        let mut desc = MaybeUninit::uninit();
        let mut e = MaybeUninit::uninit();
        unsafe {
            let status = (api().compile)(
                source.as_ptr(),
                source.len(),
                &mut h,
                desc.as_mut_ptr(),
                e.as_mut_ptr(),
            );
            if status == 3 {
                return Err(Error::Compile(e.assume_init()));
            }
            check(status)?;
            Ok(Self(h, desc.assume_init()))
        }
    }
    pub fn descriptor(&self) -> &Descriptor {
        &self.1
    }
    pub fn approve(&self, a: &Approval) -> Result<Plan, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().approve)(self.0, a, &mut h))?;
        }
        Ok(Plan(h, a.digest, a.limits))
    }
    pub fn revoke(&self, through: u64) -> Result<(), Error> {
        unsafe { check((api().revoke)(self.0, through)) }
    }
}
impl Plan {
    /// Supply raw bytes or one little-endian 64-bit cell per declared field.
    pub fn execute(&self, limits: &Limits, row: &[u8]) -> Result<Event, Error> {
        let mut e = MaybeUninit::uninit();
        unsafe {
            check((api().execute)(
                self.0,
                limits,
                row.as_ptr(),
                row.len(),
                e.as_mut_ptr(),
            ))?;
            Ok(e.assume_init())
        }
    }
}
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Proof {
    pub fuel_upper: u64,
    pub range_loops: u64,
    pub slice_loops: u64,
    pub record_loops: u64,
    pub bounded_loops: u64,
    pub reductions: u64,
    pub compare_masks: u64,
    pub field_sums: u64,
    pub max_lane_bytes: u64,
}
#[derive(Debug, PartialEq, Eq)]
pub enum Bound {
    Bounded(u64),
    OverBudget,
    Unknown,
}
impl Proof {
    pub fn bound(&self) -> Bound {
        match self.fuel_upper {
            16_000_001 => Bound::OverBudget,
            16_000_002 => Bound::Unknown,
            n => Bound::Bounded(n),
        }
    }
}
#[repr(C)]
#[derive(Clone, Copy)]
struct NamedCell {
    field: Field,
    value: u64,
}
#[repr(C)]
struct Extension<F> {
    version: u32,
    size: u32,
    features: u64,
    function: F,
}
type Analyze = unsafe extern "C" fn(Raw, usize, *mut Proof) -> u32;
#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct CostNode {
    pub kind: u64,
    pub offset: u64,
    pub count: u64,
    pub cost: u64,
}
#[repr(C)]
#[derive(Debug)]
pub struct Explanation {
    pub proof: Proof,
    pub admission: u64,
    pub continuation_bytes: u64,
    pub continuation_upper: u64,
    pub early_upper: u64,
    node_count: u64,
}
#[repr(C)]
struct AnalysisV2 {
    base: Extension<Analyze>,
    explain: unsafe extern "C" fn(Raw, usize, *mut Explanation, *mut CostNode, usize) -> u32,
    approve_proven: unsafe extern "C" fn(Raw, *const Approval, *mut Raw) -> u32,
}
/// Inclusive canonical cells for a zero-based descriptor field.
/// Sign-extend signed endpoints before casting to u64.
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct ScalarRange {
    pub field: u64,
    pub minimum: u64,
    pub maximum: u64,
}
#[repr(C)]
#[derive(Clone, Debug)]
pub struct Context {
    pub node: CostNode,
    field: u64,
    depth: u64,
    calls: [u64; 128],
}
impl Context {
    pub fn parameter(&self) -> Option<usize> {
        self.field.checked_sub(1).map(|i| i as usize)
    }
    pub fn call_path(&self) -> &[u64] {
        &self.calls[..self.depth as usize]
    }
}
#[repr(C)]
#[derive(Debug)]
pub struct Report {
    pub summary: Explanation,
    pub specializations: u64,
    pub fallbacks: u64,
}
#[repr(C)]
struct AnalysisV3 {
    base: AnalysisV2,
    analyze_ranges: unsafe extern "C" fn(
        Raw,
        usize,
        *const ScalarRange,
        usize,
        *mut Report,
        *mut Context,
        usize,
    ) -> u32,
    approve_ranges:
        unsafe extern "C" fn(Raw, *const Approval, *const ScalarRange, usize, *mut Raw) -> u32,
}
fn analysis_v3() -> Result<AnalysisV3, Error> {
    unsafe { extension(1, 3, |t: &AnalysisV3| &t.base.base) }
}
impl Program {
    pub fn explain_ranges(
        &self,
        input_bytes: usize,
        ranges: &[ScalarRange],
    ) -> Result<(Report, Vec<Context>), Error> {
        let table = analysis_v3()?;
        let mut report = MaybeUninit::uninit();
        let mut nodes = vec![
            Context {
                node: CostNode::default(),
                field: 0,
                depth: 0,
                calls: [0; 128]
            };
            self.1.instructions as usize
        ];
        let info = unsafe {
            check((table.analyze_ranges)(
                self.0,
                input_bytes,
                ranges.as_ptr(),
                ranges.len(),
                report.as_mut_ptr(),
                nodes.as_mut_ptr(),
                nodes.len(),
            ))?;
            report.assume_init()
        };
        nodes.truncate(info.summary.node_count as usize);
        Ok((info, nodes))
    }
    pub fn approve_ranges(&self, a: &Approval, ranges: &[ScalarRange]) -> Result<Plan, Error> {
        let table = analysis_v3()?;
        let mut h = ptr::null_mut();
        unsafe {
            check((table.approve_ranges)(
                self.0,
                a,
                ranges.as_ptr(),
                ranges.len(),
                &mut h,
            ))?;
        }
        Ok(Plan(h, a.digest, a.limits))
    }
}
fn analysis_v2() -> Result<AnalysisV2, Error> {
    unsafe { extension(1, 2, |t: &AnalysisV2| &t.base) }
}
impl Program {
    pub fn explain(&self, input_bytes: usize) -> Result<(Explanation, Vec<CostNode>), Error> {
        let table = analysis_v2()?;
        let mut nodes = vec![CostNode::default(); self.1.instructions as usize];
        let mut out = MaybeUninit::uninit();
        let info = unsafe {
            check((table.explain)(
                self.0,
                input_bytes,
                out.as_mut_ptr(),
                nodes.as_mut_ptr(),
                nodes.len(),
            ))?;
            out.assume_init()
        };
        nodes.truncate(info.node_count as usize);
        Ok((info, nodes))
    }
    /// Require a finite bound covered by the grant and all subsequent executions.
    pub fn approve_proven(&self, a: &Approval) -> Result<Plan, Error> {
        let table = analysis_v2()?;
        let mut h = ptr::null_mut();
        unsafe {
            check((table.approve_proven)(self.0, a, &mut h))?;
        }
        Ok(Plan(h, a.digest, a.limits))
    }
}

pub const BATCH_MAX: usize = 4096;

#[derive(Debug)]
pub struct BatchError {
    pub error: Error,
    pub completed: Vec<Event>,
}

#[repr(C)]
struct Row {
    data: *const u8,
    size: usize,
}
type ExecuteMode =
    unsafe extern "C" fn(u32, Raw, *const Limits, *const u8, usize, *mut Event) -> u32;
#[repr(C)]
struct ExecutionV2 {
    base: Extension<ExecuteMode>,
    batch: unsafe extern "C" fn(
        u32,
        Raw,
        *const Limits,
        *const Row,
        usize,
        *mut Event,
        usize,
        *mut usize,
    ) -> u32,
}

type ExecuteUntil = unsafe extern "C" fn(
    u32,
    Raw,
    *const Limits,
    *const Row,
    usize,
    *mut Event,
    usize,
    *mut usize,
    u64,
) -> u32;

#[repr(C)]
struct ExecutionV3 {
    base: ExecutionV2,
    deadline_after: unsafe extern "C" fn(u64) -> u64,
    execute_until: ExecuteUntil,
}

#[repr(C)]
#[derive(Clone, Copy, Default, Debug)]
pub struct WorkspaceSize {
    pub words: usize,
    pub values: usize,
    pub views: usize,
    pub flags: usize,
    pub frames: usize,
}
#[repr(C)]
struct ExecutionV4 {
    base: ExecutionV3,
    workspace_size: unsafe extern "C" fn(Raw, *mut WorkspaceSize) -> u32,
    execute_into: unsafe extern "C" fn(
        u32,
        Raw,
        *const Limits,
        *const Row,
        usize,
        *mut Event,
        usize,
        *mut usize,
        u64,
        *mut u64,
        usize,
    ) -> u32,
}

/// Reusable row descriptors, VM scratch and output. Each call replaces
/// the previous results, including on errors with a completed prefix.
pub struct BatchWorkspace {
    api: ExecutionV4,
    capacity: usize,
    words: Vec<u64>,
    rows: Vec<Row>,
    events: Vec<Event>,
}
impl BatchWorkspace {
    pub fn completed(&self) -> &[Event] {
        &self.events
    }
}
fn execution_v4() -> Result<ExecutionV4, Error> {
    unsafe { extension(2, 4, |t: &ExecutionV4| &t.base.base.base) }
}
impl Plan {
    pub fn workspace_size(&self) -> Result<WorkspaceSize, Error> {
        let mut size = WorkspaceSize::default();
        unsafe {
            check((execution_v4()?.workspace_size)(self.0, &mut size))?;
        }
        Ok(size)
    }
    pub fn batch_workspace(&self, capacity: usize) -> Result<BatchWorkspace, Error> {
        if capacity > BATCH_MAX {
            return Err(Error::Host(2));
        }
        let size = self.workspace_size()?;
        Ok(BatchWorkspace {
            api: execution_v4()?,
            capacity,
            words: vec![0; size.words],
            rows: Vec::with_capacity(capacity),
            events: Vec::with_capacity(capacity),
        })
    }
    /// No allocation after workspace construction. On error inspect
    /// workspace.completed() before reusing the workspace.
    pub fn execute_batch_into<'w>(
        &self,
        limits: &Limits,
        rows: &[&[u8]],
        workspace: &'w mut BatchWorkspace,
    ) -> Result<&'w [Event], Error> {
        self.execute_batch_into_until(limits, rows, workspace, None)
    }
    pub fn execute_batch_into_until<'w>(
        &self,
        limits: &Limits,
        rows: &[&[u8]],
        workspace: &'w mut BatchWorkspace,
        deadline: Option<BatchDeadline>,
    ) -> Result<&'w [Event], Error> {
        workspace.events.clear();
        if rows.len() > workspace.capacity {
            return Err(Error::Host(2));
        }
        workspace.rows.clear();
        for row in rows {
            workspace.rows.push(Row {
                data: row.as_ptr(),
                size: row.len(),
            });
        }
        let mut done = 0;
        // The input borrows last through this synchronous call. The v4
        // table publishes exactly the first done events even on failure.
        let status = unsafe {
            (workspace.api.execute_into)(
                0,
                self.0,
                limits,
                workspace.rows.as_ptr(),
                rows.len(),
                workspace.events.as_mut_ptr(),
                workspace.capacity,
                &mut done,
                deadline.map_or(u64::MAX, |d| d.ticks),
                workspace.words.as_mut_ptr(),
                workspace.words.len(),
            )
        };
        workspace.rows.clear();
        if done > rows.len() {
            return Err(Error::Host(1));
        }
        unsafe {
            workspace.events.set_len(done);
        }
        check(status)?;
        Ok(workspace.completed())
    }
}

/// Absolute boot-clock cutoff. Copy it to share one budget across calls.
#[derive(Clone, Copy)]
pub struct BatchDeadline {
    ticks: u64,
    execute: ExecuteUntil,
}
impl BatchDeadline {
    pub fn after_ms(milliseconds: u64) -> Result<Self, Error> {
        let table = unsafe { extension(2, 3, |t: &ExecutionV3| &t.base.base)? };
        let ticks = unsafe { (table.deadline_after)(milliseconds) };
        if ticks == 0 {
            return Err(Error::Host(6));
        }
        Ok(Self {
            ticks,
            execute: table.execute_until,
        })
    }
}

impl Plan {
    /// Execute in order with independent limits. Guest failures and traps are
    /// events. A host error retains the successful prefix in BatchError.
    pub fn execute_batch(&self, limits: &Limits, rows: &[&[u8]]) -> Result<Vec<Event>, BatchError> {
        self.batch_impl(limits, rows, None)
    }

    /// Apply the earlier of the shared deadline and each row's limit.
    pub fn execute_batch_until(
        &self,
        limits: &Limits,
        rows: &[&[u8]],
        deadline: BatchDeadline,
    ) -> Result<Vec<Event>, BatchError> {
        self.batch_impl(limits, rows, Some(deadline))
    }

    fn batch_impl(
        &self,
        limits: &Limits,
        rows: &[&[u8]],
        deadline: Option<BatchDeadline>,
    ) -> Result<Vec<Event>, BatchError> {
        let empty = |error| BatchError {
            error,
            completed: Vec::new(),
        };
        if rows.len() > BATCH_MAX {
            return Err(empty(Error::Host(2)));
        }
        let inputs: Vec<_> = rows
            .iter()
            .map(|row| Row {
                data: row.as_ptr(),
                size: row.len(),
            })
            .collect();
        let mut events = Vec::with_capacity(inputs.len());
        let mut completed = 0;
        let status = unsafe {
            if let Some(d) = deadline {
                (d.execute)(
                    0,
                    self.0,
                    limits,
                    inputs.as_ptr(),
                    inputs.len(),
                    events.as_mut_ptr(),
                    inputs.len(),
                    &mut completed,
                    d.ticks,
                )
            } else {
                let table = execution_v2().map_err(empty)?;
                (table.batch)(
                    0,
                    self.0,
                    limits,
                    inputs.as_ptr(),
                    inputs.len(),
                    events.as_mut_ptr(),
                    inputs.len(),
                    &mut completed,
                )
            }
        };
        assert!(completed <= inputs.len());
        // Execution v2 initializes exactly the completed prefix, even on error.
        unsafe { events.set_len(completed) };
        match check(status) {
            Ok(()) => Ok(events),
            Err(error) => Err(BatchError {
                error,
                completed: events,
            }),
        }
    }
}

fn execution_v2() -> Result<ExecutionV2, Error> {
    unsafe { extension(2, 2, |t: &ExecutionV2| &t.base) }
}

type Encode = unsafe extern "C" fn(Raw, *const NamedCell, usize, *mut u8, usize) -> u32;

// Safety: T must be the complete C table for this ID and version in brownie_v5.h.
// The host initializes it only when the query succeeds.
unsafe fn extension<T, F>(
    id: u32,
    version: u32,
    base: fn(&T) -> &Extension<F>,
) -> Result<T, Error> {
    let mut out = MaybeUninit::<T>::uninit();
    let size = size_of::<T>();
    check(bc5_query_extension(
        id,
        version,
        size,
        out.as_mut_ptr().cast(),
    ))?;
    let table = out.assume_init();
    let header = base(&table);
    if header.version != version
        || header.size as usize != size
        || header.features & (1 << (id - 1)) == 0
    {
        return Err(Error::Host(1));
    }
    Ok(table)
}

pub struct Input<'a> {
    program: &'a Program,
    cells: [NamedCell; 8],
    len: usize,
}
macro_rules! setters {
    ($( $name:ident : $kind:literal => $ty:ty ),*) => {
        $(pub fn $name(self,name:&str,value:$ty)->Result<Self,Error>{
            self.add(name,$kind,value as u64)
        })*
    };
}
impl Input<'_> {
    fn add(mut self, name: &str, kind: u8, value: u64) -> Result<Self, Error> {
        if name.is_empty() || name.len() > 64 || name.as_bytes().contains(&0) {
            return Err(Error::Host(1));
        }
        let mut field = Field {
            name: [0; 65],
            kind,
        };
        field.name[..name.len()].copy_from_slice(name.as_bytes());
        let d = self.program.descriptor();
        if !d.fields[..d.count as usize]
            .iter()
            .any(|f| f.name == field.name && f.kind == kind)
            || self.cells[..self.len]
                .iter()
                .any(|c| c.field.name == field.name)
        {
            return Err(Error::Host(1));
        }
        self.cells[self.len] = NamedCell { field, value };
        self.len += 1;
        Ok(self)
    }
    setters!(
        i32:1=>i32,
        boolean:2=>bool,
        i8:3=>i8,
        i16:4=>i16,
        u16:5=>u16,
        u64:6=>u64,
        i64:9=>i64,
        u8:10=>u8,
        u32:11=>u32,
        index:12=>u64
    );
}

impl Program {
    pub fn analyze(&self, input_bytes: usize) -> Result<Proof, Error> {
        unsafe {
            let table = extension(1, 1, |t: &Extension<Analyze>| t)?;
            let mut proof = MaybeUninit::uninit();
            check((table.function)(self.0, input_bytes, proof.as_mut_ptr()))?;
            Ok(proof.assume_init())
        }
    }
    pub fn input(&self) -> Input<'_> {
        let empty = NamedCell {
            field: Field {
                name: [0; 65],
                kind: 0,
            },
            value: 0,
        };
        Input {
            program: self,
            cells: [empty; 8],
            len: 0,
        }
    }
}
impl Plan {
    /// Evaluate a named scalar row under the approved limits.
    pub fn evaluate(&self, input: &Input<'_>) -> Result<Event, Error> {
        if self.1 != input.program.descriptor().digest {
            return Err(Error::Host(1));
        }
        let mut row = [0u8; 64];
        unsafe {
            let table = extension(3, 1, |t: &Extension<Encode>| t)?;
            check((table.function)(
                input.program.0,
                input.cells.as_ptr(),
                input.len,
                row.as_mut_ptr(),
                row.len(),
            ))?;
        }
        self.execute(&self.2, &row[..8 * input.len])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ordered_batch() {
        let program = Program::compile(b"rule next(x: i64): i64 { return x + 1 }").unwrap();
        let limits = Limits {
            fuel: 100,
            deadline_ms: 5000,
            input_bytes: 8,
        };
        let plan = program
            .approve(&Approval {
                digest: program.descriptor().digest,
                generation: 7,
                limits,
            })
            .unwrap();
        let row = 41i64.to_le_bytes();
        assert!(plan.execute_batch(&limits, &[]).unwrap().is_empty());
        let expired = BatchDeadline::after_ms(0).unwrap();
        let failure = plan
            .execute_batch_until(&limits, &[&row], expired)
            .unwrap_err();
        assert!(matches!(failure.error, Error::Host(6)));
        assert!(failure.completed.is_empty());
        let deadline = BatchDeadline::after_ms(5000).unwrap();
        for _ in 0..2 {
            let out = plan
                .execute_batch_until(&limits, &[&row], deadline)
                .unwrap();
            assert_eq!(out[0].bits, 42);
        }
        let events = plan
            .execute_batch(&limits, &[&row, &i64::MAX.to_le_bytes(), &row])
            .unwrap();
        assert_eq!(events.len(), 3);
        assert_eq!(
            (events[0].bits, events[1].outcome, events[2].bits),
            (42, 2, 42)
        );
        let mut work = plan.batch_workspace(3).unwrap();
        let words = work.words.as_ptr();
        let outputs = work.events.as_ptr();
        let inputs = work.rows.as_ptr();
        for _ in 0..10 {
            let values = plan
                .execute_batch_into(&limits, &[&row, &row], &mut work)
                .unwrap();
            assert_eq!(values.len(), 2);
            assert_eq!(values[1].bits, 42);
            assert_eq!(values.as_ptr(), outputs);
            assert_eq!(work.words.as_ptr(), words);
            assert_eq!(work.rows.as_ptr(), inputs);
        }
        assert!(matches!(
            plan.execute_batch_into(&limits, &[&row, &[], &row], &mut work),
            Err(Error::Host(1))
        ));
        assert_eq!(work.completed().len(), 1);
        assert_eq!(work.completed()[0].bits, 42);
        assert!(matches!(
            plan.execute_batch_into(&limits, &[row.as_slice(); 4], &mut work),
            Err(Error::Host(2))
        ));
        assert!(work.completed().is_empty());
        assert_eq!(
            plan.execute_batch_into_until(
                &limits,
                &[&row],
                &mut work,
                Some(BatchDeadline::after_ms(5000).unwrap())
            )
            .unwrap()[0]
                .bits,
            42
        );
        let fail = plan.execute_batch(&limits, &[&row, &[], &row]).unwrap_err();
        assert!(matches!(fail.error, Error::Host(1)));
        assert_eq!(fail.completed.len(), 1);
        assert_eq!(fail.completed[0].bits, 42);
        program.revoke(7).unwrap();
        let fail = plan.execute_batch(&limits, &[&row]).unwrap_err();
        assert!(matches!(fail.error, Error::Host(5)));
        assert!(fail.completed.is_empty());
    }

    #[test]
    fn outcomes() {
        let program = Program::compile(
            b"rule accept(x: i64): i64 { if x < 0 { fail Negative }\nreturn x + 1 }",
        )
        .unwrap();
        let limits = Limits {
            fuel: 100,
            deadline_ms: 5000,
            input_bytes: 8,
        };
        let plan = program
            .approve(&Approval {
                digest: program.descriptor().digest,
                generation: 1,
                limits,
            })
            .unwrap();
        assert_eq!(
            plan.execute(&limits, &41i64.to_le_bytes()).unwrap().bits,
            42
        );
        let fail = plan.execute(&limits, &(-1i64).to_le_bytes()).unwrap();
        assert_eq!(fail.outcome, 1);
        assert!(fail.reason.starts_with(b"Negative\0"));
        assert_eq!(
            plan.execute(&limits, &i64::MAX.to_le_bytes())
                .unwrap()
                .outcome,
            2
        );
        program.revoke(1).unwrap();
        assert!(matches!(
            plan.execute(&limits, &41i64.to_le_bytes()),
            Err(Error::Host(5))
        ));
    }
}

#[cfg(test)]
mod typed_tests {
    use super::*;
    #[test]
    fn named_input_and_analysis() -> Result<(), Error> {
        assert_eq!(size_of::<Api>(), 64);
        assert_eq!(size_of::<Descriptor>(), 684);
        assert_eq!(size_of::<Event>(), 112);
        assert_eq!(size_of::<Proof>(), 72);
        assert_eq!(size_of::<NamedCell>(), 80);
        assert_eq!(std::mem::offset_of!(Descriptor, fields), 156);
        assert_eq!(std::mem::offset_of!(NamedCell, value), 72);
        assert_eq!(std::mem::offset_of!(Extension<Analyze>, function), 16);
        assert_eq!(size_of::<Extension<Analyze>>(), 24);
        let p=Program::compile(b"rule price(x: i64, okflag: bool, y: i64): i64 { if okflag { return x - y }\nreturn x }")?;
        assert!(matches!(p.analyze(24)?.bound(), Bound::Bounded(_)));
        assert!(p.analyze(16).is_err());
        let a = Approval {
            digest: p.descriptor().digest,
            generation: 1,
            limits: Limits {
                fuel: 100,
                deadline_ms: 1000,
                input_bytes: 24,
            },
        };
        let plan = p.approve(&a)?;
        let row = p
            .input()
            .boolean("okflag", true)?
            .i64("y", 2000)?
            .i64("x", 31000)?;
        assert_eq!(plan.evaluate(&row)?.bits, 29000);
        assert!(p.input().i32("x", 1).is_err());
        assert!(p.input().i64("bad", 1).is_err());
        assert!(p.input().i64("x", 1)?.i64("x", 2).is_err());
        assert!(plan.evaluate(&p.input()).is_err());
        let other =
            Program::compile(b"rule other(x: i64, okflag: bool, y: i64): i64 { return x }")?;
        assert!(plan
            .evaluate(
                &other
                    .input()
                    .i64("x", 2)?
                    .boolean("okflag", false)?
                    .i64("y", 1)?
            )
            .is_err());
        p.revoke(1)?;
        assert!(matches!(plan.evaluate(&row), Err(Error::Host(5))));
        Ok(())
    }
}

#[cfg(test)]
mod proof_tests {
    use super::*;
    #[test]
    fn call_path_and_approved_ranges() -> Result<(), Error> {
        let p=Program::compile(b"fn walk(x: index): index { for i in 0..x {}\nreturn x }\nrule f(n: index): index { return walk(n) }")?;
        let ranges = [ScalarRange {
            field: 0,
            minimum: 1,
            maximum: 8,
        }];
        let (info, nodes) = p.explain_ranges(8, &ranges)?;
        assert_eq!(nodes[0].parameter(), Some(0));
        assert_eq!(nodes[0].call_path().len(), 1);
        assert_eq!(nodes[0].node.count, 8);
        assert_eq!(p.analyze(8)?.bound(), Bound::Unknown);
        let a = Approval {
            digest: p.descriptor().digest,
            generation: 1,
            limits: Limits {
                fuel: info.summary.proof.fuel_upper,
                deadline_ms: 1000,
                input_bytes: 8,
            },
        };
        let plan = p.approve_ranges(&a, &ranges)?;
        assert_eq!(plan.evaluate(&p.input().index("n", 8)?)?.bits, 8);
        assert!(matches!(
            plan.evaluate(&p.input().index("n", 9)?),
            Err(Error::Host(4))
        ));
        Ok(())
    }
    #[test]
    fn guards_and_strict_plan() -> Result<(), Error> {
        let p=Program::compile(b"rule f(n: index): i32 { if n > 7 { fail Limit }\nvar x := 0\nfor j in 0..n { x += 1 }\nreturn x }")?;
        let (info, nodes) = p.explain(8)?;
        assert_eq!(nodes.len(), 1);
        assert_eq!(nodes[0].count, 7);
        assert_eq!(info.proof.bound(), p.analyze(8)?.bound());
        let mut a = Approval {
            digest: p.descriptor().digest,
            generation: 1,
            limits: Limits {
                fuel: info.proof.fuel_upper - 1,
                deadline_ms: 1000,
                input_bytes: 8,
            },
        };
        assert!(matches!(p.approve_proven(&a), Err(Error::Host(4))));
        a.limits.fuel += 1;
        let plan = p.approve_proven(&a)?;
        assert_eq!(plan.evaluate(&p.input().index("n", 7)?)?.bits, 7);
        a.limits.fuel -= 1;
        assert!(matches!(
            plan.execute(&a.limits, &7u64.to_le_bytes()),
            Err(Error::Host(4))
        ));
        Ok(())
    }
}
