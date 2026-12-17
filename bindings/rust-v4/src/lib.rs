//! ABI 4 pure rule host. Link against the matching Linux AMD64 SDK.
//! Approvals must come from the trusted host, never from guest input.
use std::{
    ffi::c_void,
    mem::{size_of, MaybeUninit},
    ptr,
    sync::OnceLock,
};
type Raw = *mut c_void;
#[repr(C)]
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct Signature {
    pub input: u32,
    pub output: u32,
    pub max_bytes: u32,
    pub format: u32,
}
impl Signature {
    pub const I32: Self = Self {
        input: 1,
        output: 1,
        max_bytes: 4,
        format: 1,
    };
    pub const I64: Self = Self {
        input: 2,
        output: 2,
        max_bytes: 8,
        format: 1,
    };
    pub fn record(width: u32, wide_result: bool) -> Self {
        Self {
            input: 4,
            output: if wide_result { 2 } else { 1 },
            max_bytes: width,
            format: 1,
        }
    }
    pub fn bytes(max_bytes: u32) -> Self {
        Self {
            input: 3,
            output: 1,
            max_bytes,
            format: 1,
        }
    }
}
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Descriptor {
    pub signature: Signature,
    pub digest: [u8; 64],
    pub workspace_bytes: u64,
    pub cost_revision: u32,
    pub compact: u32,
}
#[repr(C)]
pub struct Approval {
    pub digest: [u8; 64],
    pub generation: u64,
    pub fuel: u64,
    pub deadline_ms: u64,
    pub workspace_bytes: u64,
    pub input_bytes: u32,
    pub flags: u32,
}
#[repr(C)]
#[derive(Default)]
pub struct Limits {
    pub fuel: u64,
    pub deadline_ms: u64,
    pub input_bytes: u32,
    reserved: u32,
}
impl Limits {
    pub fn new(fuel: u64, deadline_ms: u64, input_bytes: u32) -> Self {
        Self {
            fuel,
            deadline_ms,
            input_bytes,
            reserved: 0,
        }
    }
}
#[repr(C)]
struct Value {
    kind: u32,
    reserved: u32,
    data: *const u8,
    size: usize,
}
#[repr(C)]
struct Buffer {
    data: *mut u8,
    capacity: usize,
}
#[repr(C)]
#[derive(Default, Debug, Clone, Copy)]
pub struct Event {
    pub fuel_used: u64,
    pub offset: u64,
    pub generation: u64,
    pub output_bytes: u64,
    pub error: u32,
    pub kind: u32,
    pub state: u32,
    reserved: u32,
}
#[derive(Debug)]
pub enum Error {
    Host(u32),
    Compile(Event),
    Guest(Event),
}
#[repr(C)]
struct Api {
    revision: u32,
    size: u32,
    features: u64,
    domain: unsafe extern "C" fn(*mut Raw) -> u32,
    compile: unsafe extern "C" fn(*const Signature, *const u8, usize, *mut Raw, *mut Event) -> u32,
    describe: unsafe extern "C" fn(Raw, *mut Descriptor) -> u32,
    analyze: unsafe extern "C" fn(Raw, u64, *mut Proof, *mut Node, usize) -> u32,
    approve: unsafe extern "C" fn(Raw, Raw, *const Approval, *mut Raw) -> u32,
    revoke: unsafe extern "C" fn(Raw, *const u8, u64) -> u32,
    route: unsafe extern "C" fn(Raw, *mut Raw) -> u32,
    replace: unsafe extern "C" fn(Raw, u64, Raw, u32, *mut u64) -> u32,
    execute: unsafe extern "C" fn(Raw, *const Limits, Value, Buffer, *mut Event) -> u32,
    submit: unsafe extern "C" fn(Raw, *const Limits, Value, *mut Raw) -> u32,
    resume: unsafe extern "C" fn(Raw, u32, Buffer, *mut Event) -> u32,
    cancel: unsafe extern "C" fn(Raw) -> u32,
    release: unsafe extern "C" fn(Raw) -> u32,
    batch: unsafe extern "C" fn(
        Raw,
        *const Limits,
        *const Value,
        *const Buffer,
        usize,
        *mut Event,
    ) -> u32,
    layout: unsafe extern "C" fn(Raw, *mut Field) -> u32,
    stream_open: unsafe extern "C" fn(Raw, *const Limits, *mut Raw) -> u32,
    stream_feed: unsafe extern "C" fn(Raw, *const u8, usize, *mut usize, Buffer, *mut Event) -> u32,
    stream_finish: unsafe extern "C" fn(Raw) -> u32,
    pipeline_open: unsafe extern "C" fn(*const Raw, *const Limits, usize, *mut Raw) -> u32,
    pipeline_execute: unsafe extern "C" fn(Raw, Value, Buffer, *mut Report) -> u32,
    pipeline_feed:
        unsafe extern "C" fn(Raw, *const u8, usize, *mut usize, Buffer, *mut Report) -> u32,
}
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Field {
    kind: u8,
    length: u8,
    name: [u8; 32],
}
#[repr(C)]
#[derive(Default, Debug)]
pub struct Proof {
    pub fuel: u64,
    pub frames: u64,
    pub count: usize,
    pub status: u32,
    pub entry: u32,
    pub reason: u32,
    pub unresolved: u32,
}
#[repr(C)]
#[derive(Default, Debug, Clone)]
pub struct Node {
    pub cost: u64,
    pub offset: u64,
    pub visits: u64,
    pub id: u32,
    pub function_id: u32,
    pub successor: u32,
    pub callee: u32,
}
#[link(name = "libbrownie.so.4", kind = "dylib", modifiers = "+verbatim")]
extern "C" {
    fn bc_get_api_v4(revision: u32, size: usize, out: *mut Api) -> u32;
}
fn api() -> &'static Api {
    static API: OnceLock<Api> = OnceLock::new();
    API.get_or_init(|| unsafe {
        let mut a = MaybeUninit::uninit();
        assert_eq!(bc_get_api_v4(4, size_of::<Api>(), a.as_mut_ptr()), 0);
        // Older libraries write only a prefix. Never read the tail in that case.
        assert_eq!(
            ptr::addr_of!((*a.as_ptr()).size).read() as usize,
            size_of::<Api>()
        );
        let a = a.assume_init();
        assert_eq!((a.revision, a.size as usize), (4, size_of::<Api>()));
        a
    })
}
fn check(code: u32) -> Result<(), Error> {
    if code == 0 {
        Ok(())
    } else {
        Err(Error::Host(code))
    }
}
struct Handle(Raw);
// ABI 4 retains all internal dependencies. Calls are synchronized by the
// registry and the last Rust owner cannot drop during a borrowed call.
unsafe impl Send for Handle {}
unsafe impl Sync for Handle {}
impl Drop for Handle {
    fn drop(&mut self) {
        unsafe {
            (api().release)(self.0);
        }
    }
}
pub struct Program(Handle);
pub struct Domain(Handle);
pub struct Plan(Handle);
pub struct Route(Plan);
pub struct Invocation(Handle);
/// One framed stream pins a plan and an absolute deadline until completion.
pub struct Stream(Handle);
/// A single driver for direct inputs or framed rows.
pub struct Pipeline(Handle);
#[repr(C)]
#[derive(Default)]
struct Report {
    fuel_used: u64,
    count: usize,
    events: [Event; 8],
}
#[derive(Debug)]
pub struct PipelineRow {
    pub value: Option<i64>,
    pub fuel_used: u64,
    pub events: Vec<Event>,
}
impl Report {
    fn row(self, data: [u8; 8]) -> Result<PipelineRow, Error> {
        let events = self.events.get(..self.count).ok_or(Error::Host(1))?;
        let event = *events.last().ok_or(Error::Host(1))?;
        let value = if event.error == 0 {
            Some(finish(event, data)?.0)
        } else {
            None
        };
        Ok(PipelineRow {
            value,
            fuel_used: self.fuel_used,
            events: events.to_vec(),
        })
    }
}
impl Pipeline {
    pub fn open(plans: &[&Plan], limits: &[Limits]) -> Result<Self, Error> {
        if !(2..=8).contains(&plans.len()) || plans.len() != limits.len() {
            return Err(Error::Host(1));
        }
        let targets: Vec<_> = plans.iter().map(|p| p.0 .0).collect();
        let mut h = ptr::null_mut();
        unsafe {
            check((api().pipeline_open)(
                targets.as_ptr(),
                limits.as_ptr(),
                plans.len(),
                &mut h,
            ))?;
        }
        Ok(Self(Handle(h)))
    }
    fn run(&self, input: Value) -> Result<PipelineRow, Error> {
        let mut data = [0; 8];
        let mut report = Report::default();
        unsafe {
            check((api().pipeline_execute)(
                self.0 .0,
                input,
                output(&mut data),
                &mut report,
            ))?;
        }
        report.row(data)
    }
    pub fn execute(&self, input: Input<'_>) -> Result<PipelineRow, Error> {
        self.run(input.view())
    }
    pub fn execute_record(&self, row: &[u8]) -> Result<PipelineRow, Error> {
        self.run(record_view(row))
    }
    pub fn feed(&self, bytes: &[u8]) -> Result<(usize, Option<PipelineRow>), Error> {
        let mut data = [0; 8];
        let mut report = Report::default();
        let mut used = 0;
        let code = unsafe {
            (api().pipeline_feed)(
                self.0 .0,
                bytes.as_ptr(),
                bytes.len(),
                &mut used,
                output(&mut data),
                &mut report,
            )
        };
        if code == 12 {
            return Ok((used, None));
        }
        check(code)?;
        Ok((used, Some(report.row(data)?)))
    }
    pub fn finish(&self) -> Result<(), Error> {
        unsafe { check((api().stream_finish)(self.0 .0)) }
    }
    pub fn cancel(&self) -> Result<(), Error> {
        unsafe { check((api().cancel)(self.0 .0)) }
    }
}

#[derive(Debug)]
pub struct StreamStep {
    pub consumed: usize,
    /// None means more input is required. A guest trap has an event but no value.
    pub row: Option<(Option<i64>, Event)>,
}
impl Plan {
    pub fn stream(&self, limits: &Limits) -> Result<Stream, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().stream_open)(self.0 .0, limits, &mut h))?;
        }
        Ok(Stream(Handle(h)))
    }
}
impl Stream {
    /// Pass LE u32 length-prefixed input. Advance by consumed, including on traps.
    pub fn feed(&self, input: &[u8]) -> Result<StreamStep, Error> {
        let mut consumed = 0;
        let mut data = [0; 8];
        let mut event = Event::default();
        let status = unsafe {
            (api().stream_feed)(
                self.0 .0,
                input.as_ptr(),
                input.len(),
                &mut consumed,
                output(&mut data),
                &mut event,
            )
        };
        if status == 12 {
            return Ok(StreamStep {
                consumed,
                row: None,
            });
        }
        check(status)?;
        let value = if event.error == 0 {
            Some(finish(event, data)?.0)
        } else {
            None
        };
        Ok(StreamStep {
            consumed,
            row: Some((value, event)),
        })
    }
    pub fn finish(&self) -> Result<(), Error> {
        unsafe { check((api().stream_finish)(self.0 .0)) }
    }
    pub fn cancel(&self) -> Result<(), Error> {
        unsafe { check((api().cancel)(self.0 .0)) }
    }
}

impl Program {
    pub fn compile(sig: Signature, src: &[u8]) -> Result<Self, Error> {
        let mut h = ptr::null_mut();
        let mut e = Event::default();
        let s = unsafe { (api().compile)(&sig, src.as_ptr(), src.len(), &mut h, &mut e) };
        if s == 3 {
            return Err(Error::Compile(e));
        }
        check(s)?;
        Ok(Self(Handle(h)))
    }
    /// Ordered (name, signed width in bytes) pairs.
    pub fn layout(&self) -> Result<Vec<(String, usize)>, Error> {
        let mut fields = [Field::default(); 8];
        unsafe {
            check((api().layout)(self.0 .0, fields.as_mut_ptr()))?;
        }
        fields
            .iter()
            .take_while(|f| f.kind != 0)
            .map(|f| {
                let name = std::str::from_utf8(&f.name[..f.length as usize])
                    .map_err(|_| Error::Host(1))?;
                Ok((name.to_owned(), if f.kind == 1 { 4 } else { 8 }))
            })
            .collect()
    }
    pub fn describe(&self) -> Result<Descriptor, Error> {
        let mut d = MaybeUninit::uninit();
        unsafe {
            check((api().describe)(self.0 .0, d.as_mut_ptr()))?;
            Ok(d.assume_init())
        }
    }
    pub fn analyze(&self, fuel: u64) -> Result<(Proof, Vec<Node>), Error> {
        let mut p = Proof::default();
        unsafe {
            check((api().analyze)(self.0 .0, fuel, &mut p, ptr::null_mut(), 0))?;
        }
        let mut nodes = vec![Node::default(); p.count];
        unsafe {
            check((api().analyze)(
                self.0 .0,
                fuel,
                &mut p,
                nodes.as_mut_ptr(),
                nodes.len(),
            ))?;
        }
        Ok((p, nodes))
    }
}
impl Domain {
    pub fn new() -> Result<Self, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().domain)(&mut h))?;
        }
        Ok(Self(Handle(h)))
    }
    pub fn approve(&self, p: &Program, a: &Approval) -> Result<Plan, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().approve)(self.0 .0, p.0 .0, a, &mut h))?;
        }
        Ok(Plan(Handle(h)))
    }
    pub fn revoke(&self, digest: &[u8; 64], through: u64) -> Result<(), Error> {
        unsafe { check((api().revoke)(self.0 .0, digest.as_ptr(), through)) }
    }
}
impl Route {
    pub fn new(plan: &Plan) -> Result<Self, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().route)(plan.0 .0, &mut h))?;
        }
        Ok(Self(Plan(Handle(h))))
    }
    pub fn current(&self) -> &Plan {
        &self.0
    }
    pub fn replace(&self, epoch: u64, plan: &Plan, revoke_old: bool) -> Result<u64, Error> {
        let mut next = 0;
        unsafe {
            check((api().replace)(
                self.0 .0 .0,
                epoch,
                plan.0 .0,
                u32::from(revoke_old),
                &mut next,
            ))?;
        }
        Ok(next)
    }
}
pub enum Input<'a> {
    I32(i32),
    I64(i64),
    Bytes(&'a [u8]),
}
impl Input<'_> {
    fn view(&self) -> Value {
        let (kind, data, size) = match self {
            Self::I32(v) => (1, ptr::from_ref(v).cast(), 4),
            Self::I64(v) => (2, ptr::from_ref(v).cast(), 8),
            Self::Bytes(b) => (3, b.as_ptr(), b.len()),
        };
        Value {
            kind,
            data,
            size,
            reserved: 0,
        }
    }
}
fn output(data: &mut [u8]) -> Buffer {
    Buffer {
        data: data.as_mut_ptr(),
        capacity: data.len(),
    }
}
fn finish(e: Event, data: [u8; 8]) -> Result<(i64, Event), Error> {
    if e.error != 0 {
        return Err(Error::Guest(e));
    }
    let value = if e.kind == 1 {
        i32::from_le_bytes(data[..4].try_into().unwrap()) as i64
    } else {
        i64::from_le_bytes(data)
    };
    Ok((value, e))
}
fn record_view(row: &[u8]) -> Value {
    Value {
        kind: 4,
        reserved: 0,
        data: row.as_ptr().cast(),
        size: row.len(),
    }
}
impl Plan {
    pub fn execute_record(&self, l: &Limits, row: &[u8]) -> Result<(i64, Event), Error> {
        self.execute_view(l, record_view(row))
    }
    pub fn submit_record(&self, l: &Limits, row: &[u8]) -> Result<Invocation, Error> {
        self.submit_view(l, record_view(row))
    }
    pub fn batch_records(
        &self,
        l: &Limits,
        rows: &[&[u8]],
    ) -> Result<Vec<(Option<i64>, Event)>, Error> {
        if rows.is_empty() || rows.len() > 64 {
            return Err(Error::Host(1));
        }
        self.batch_views(l, &rows.iter().map(|r| record_view(r)).collect::<Vec<_>>())
    }
    pub fn execute(&self, l: &Limits, v: Input<'_>) -> Result<(i64, Event), Error> {
        self.execute_view(l, v.view())
    }
    fn execute_view(&self, l: &Limits, v: Value) -> Result<(i64, Event), Error> {
        let mut e = Event::default();
        let mut data = [0; 8];
        unsafe {
            check((api().execute)(self.0 .0, l, v, output(&mut data), &mut e))?;
        }
        finish(e, data)
    }
    pub fn batch(
        &self,
        l: &Limits,
        rows: &[Input<'_>],
    ) -> Result<Vec<(Option<i64>, Event)>, Error> {
        if rows.is_empty() || rows.len() > 64 {
            return Err(Error::Host(1));
        }
        let inputs: Vec<_> = rows.iter().map(Input::view).collect();
        self.batch_views(l, &inputs)
    }
    fn batch_views(
        &self,
        l: &Limits,
        inputs: &[Value],
    ) -> Result<Vec<(Option<i64>, Event)>, Error> {
        let mut data = vec![[0; 8]; inputs.len()];
        let outputs: Vec<_> = data.iter_mut().map(|b| output(b)).collect();
        let mut events = vec![Event::default(); inputs.len()];
        unsafe {
            check((api().batch)(
                self.0 .0,
                l,
                inputs.as_ptr(),
                outputs.as_ptr(),
                inputs.len(),
                events.as_mut_ptr(),
            ))?;
        }
        Ok(events
            .into_iter()
            .zip(data)
            .map(|(e, b)| (finish(e, b).ok().map(|v| v.0), e))
            .collect())
    }
    pub fn submit(&self, l: &Limits, v: Input<'_>) -> Result<Invocation, Error> {
        self.submit_view(l, v.view())
    }
    fn submit_view(&self, l: &Limits, v: Value) -> Result<Invocation, Error> {
        let mut h = ptr::null_mut();
        unsafe {
            check((api().submit)(self.0 .0, l, v, &mut h))?;
        }
        Ok(Invocation(Handle(h)))
    }
}
impl Invocation {
    pub fn resume(&self, quantum: u32) -> Result<Option<(i64, Event)>, Error> {
        let mut e = Event::default();
        let mut data = [0; 8];
        let s = unsafe { (api().resume)(self.0 .0, quantum, output(&mut data), &mut e) };
        if s == 8 {
            return Ok(None);
        }
        check(s)?;
        finish(e, data).map(Some)
    }
    pub fn cancel(&self) -> Result<(), Error> {
        unsafe { check((api().cancel)(self.0 .0)) }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn byte_proof() {
        let p = Program::compile(
            Signature::bytes(33),
            b"module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}",
        )
        .unwrap();
        let (proof, nodes) = p.analyze(16_000_000).unwrap();
        assert_eq!(proof.status, 1);
        assert_eq!(
            nodes.iter().map(|n| n.cost * n.visits).sum::<u64>(),
            proof.fuel
        );
        assert_eq!(p.analyze(proof.fuel - 1).unwrap().0.status, 2);
        let d = p.describe().unwrap();
        let a = Approval {
            digest: d.digest,
            generation: 1,
            fuel: proof.fuel,
            deadline_ms: 1000,
            workspace_bytes: d.workspace_bytes,
            input_bytes: 33,
            flags: 2,
        };
        let plan = Domain::new().unwrap().approve(&p, &a).unwrap();
        let l = Limits::new(proof.fuel, 1000, 33);
        let stream = plan.stream(&l).unwrap();
        assert!(stream.feed(&[0, 0]).unwrap().row.is_none());
        let first = stream.feed(&[0, 0, 1, 0, 0, 0, 42]).unwrap();
        assert_eq!(first.consumed, 2);
        assert_eq!(first.row.unwrap().1.error, 14);
        let second = stream.feed(&[1, 0, 0, 0, 42]).unwrap();
        assert_eq!(second.row.unwrap().0, Some(42));
        stream.finish().unwrap();
        assert!(matches!(stream.feed(&[]), Err(Error::Host(7))));
        let (value, e) = plan.execute(&l, Input::Bytes(&[255; 33])).unwrap();
        assert_eq!((value, e.fuel_used), (255, proof.fuel));
    }
    #[test]
    fn records() {
        let p = Program::compile(
            Signature::record(12, true),
            b"module main;fn i64 evaluate(i32 flag,i64 price){if(flag<0){return price;}return 0;}",
        )
        .unwrap();
        assert_eq!(
            p.layout().unwrap(),
            vec![("flag".into(), 4), ("price".into(), 8)]
        );
        let d = p.describe().unwrap();
        let a = Approval {
            digest: d.digest,
            generation: 1,
            fuel: 100,
            deadline_ms: 1000,
            workspace_bytes: d.workspace_bytes,
            input_bytes: 12,
            flags: 2,
        };
        let plan = Domain::new().unwrap().approve(&p, &a).unwrap();
        let l = Limits::new(100, 1000, 12);
        let mut row = (-1i32).to_le_bytes().to_vec();
        row.extend(i64::MIN.to_le_bytes());
        let q = plan.submit_record(&l, &row).unwrap();
        row.fill(0);
        assert_eq!(q.resume(16).unwrap().unwrap().0, i64::MIN);
        assert_eq!(plan.batch_records(&l, &[&row]).unwrap()[0].0, Some(0));
    }
    #[test]
    fn pipeline() {
        let p = Program::compile(
            Signature::I32,
            b"module main;fn i32 evaluate(i32 x){return x+1;}",
        )
        .unwrap();
        let d = p.describe().unwrap();
        let a = Approval {
            digest: d.digest,
            generation: 9,
            fuel: 100,
            deadline_ms: 5000,
            workspace_bytes: d.workspace_bytes,
            input_bytes: 4,
            flags: 2,
        };
        let plan = Domain::new().unwrap().approve(&p, &a).unwrap();
        let chain = Pipeline::open(
            &[&plan, &plan],
            &[Limits::new(100, 5000, 4), Limits::new(100, 5000, 4)],
        )
        .unwrap();
        drop(plan);
        let row = chain.execute(Input::I32(40)).unwrap();
        assert_eq!(row.value, Some(42));
        assert_eq!(
            row.fuel_used,
            row.events.iter().map(|e| e.fuel_used).sum::<u64>()
        );
        let trap = chain.execute(Input::I32(i32::MAX - 1)).unwrap();
        assert!(trap.value.is_none());
        assert_eq!(trap.events[1].error, 6);
        assert_eq!(chain.feed(&[4, 0]).unwrap().0, 2);
        let (n, row) = chain.feed(&[0, 0, 7, 0, 0, 0]).unwrap();
        assert_eq!((n, row.unwrap().value), (6, Some(9)));
        chain.finish().unwrap();
    }
    #[test]
    fn roundtrip() {
        let p = Program::compile(
            Signature::I64,
            b"module main;fn i64 evaluate(i64 x){return x;}",
        )
        .unwrap();
        let d = p.describe().unwrap();
        let domain = Domain::new().unwrap();
        let a = Approval {
            digest: d.digest,
            generation: 1,
            fuel: 100,
            deadline_ms: 1000,
            workspace_bytes: d.workspace_bytes,
            input_bytes: 8,
            flags: 2,
        };
        let plan = domain.approve(&p, &a).unwrap();
        let l = Limits::new(100, 1000, 8);
        assert_eq!(p.analyze(100).unwrap().0.status, 1);
        let route = Route::new(&plan).unwrap();
        let q = route.current().submit(&l, Input::I64(i64::MIN)).unwrap();
        drop(route);
        drop(p);
        assert_eq!(
            std::thread::spawn(move || q.resume(16).unwrap().unwrap().0)
                .join()
                .unwrap(),
            i64::MIN
        );
        domain.revoke(&d.digest, 1).unwrap();
        assert!(matches!(
            plan.execute(&l, Input::I64(1)),
            Err(Error::Host(5))
        ));
    }
}
