//! Linux AMD64 host binding. Host policy owns approval and generation allocation.
use std::ffi::c_void;
use std::mem::{size_of, MaybeUninit};
use std::ptr::null_mut;
include!("tags.rs");
type Handle = *mut c_void;
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Range {
    pub field: u64,
    pub minimum: u64,
    pub maximum: u64,
}
#[repr(C)]
pub struct Contract {
    size: u32,
    abi: u32,
    fuel: u32,
    target: u32,
    features: u32,
    wire: u32,
    bytes: u32,
    count: u32,
    decision: u32,
    allow: u32,
    deny: u32,
    reserved: u32,
    ranges: [Range; 8],
}
#[repr(u32)]
#[derive(Clone, Copy)]
pub enum Wire {
    Cells = 1,
    Fixed,
    U32Le,
}
impl Contract {
    pub fn new(
        wire: Wire,
        bytes: u32,
        reasons: Option<(u32, u32)>,
        ranges: &[Range],
    ) -> Result<Self, u32> {
        if ranges.len() > 8 {
            return Err(1);
        }
        let mut args = [Range::default(); 8];
        args[..ranges.len()].copy_from_slice(ranges);
        let (allow, deny) = reasons.unwrap_or_default();
        Ok(Self {
            size: size_of::<Self>() as u32,
            abi: 6,
            fuel: 5,
            target: 1,
            features: 1
                | if reasons.is_some() { 2 } else { 0 }
                | if matches!(wire, Wire::U32Le) { 4 } else { 0 },
            wire: wire as u32,
            bytes,
            count: ranges.len() as u32,
            decision: reasons.is_some() as u32,
            allow,
            deny,
            reserved: 0,
            ranges: args,
        })
    }
}
#[repr(C)]
pub struct Proof {
    pub digest: [u8; 64],
    pub rule: [u8; 65],
    pub output: u8,
    pub count: u8,
    pub types: [u8; 8],
    pub frame_fuel: u64,
    pub session_bytes: u64,
}
#[repr(C)]
pub struct Approval {
    size: u32,
    abi: u32,
    pub digest: [u8; 64],
    pub generation: u64,
    pub frame_fuel: u64,
    pub total_fuel: u64,
    pub memory: u64,
    pub frames: u64,
    pub feeds: u64,
    pub deadline_ms: u64,
}
impl Approval {
    pub fn new(
        digest: [u8; 64],
        generation: u64,
        frame_fuel: u64,
        total_fuel: u64,
        memory: u64,
        frames: u64,
        feeds: u64,
        deadline_ms: u64,
    ) -> Self {
        Self {
            size: size_of::<Self>() as u32,
            abi: 6,
            digest,
            generation,
            frame_fuel,
            total_fuel,
            memory,
            frames,
            feeds,
            deadline_ms,
        }
    }
}
#[repr(C)]
#[derive(Default)]
struct Output {
    tag: u32,
    reason: u32,
    bits: u64,
}
#[repr(C)]
pub struct Event {
    pub progress: u32,
    pub guest: u32,
    pub error: u32,
    pub produced: u32,
    pub fuel_known: u32,
    pub terminal: u32,
    pub consumed: u64,
    pub required: u64,
    pub available: u64,
    pub generation: u64,
    pub frame_index: u64,
    pub relative_offset: u64,
    pub absolute_offset: u64,
    pub source_offset: u64,
    pub fuel_used: u64,
    pub field_index: u64,
    pub reason: [u8; 65],
}
#[repr(C)]
#[derive(Clone, Copy)]
struct Api {
    size: u32,
    abi: u32,
    features: u32,
    fuel: u32,
    compile: unsafe extern "C" fn(*const u8, usize, *const Contract, *mut Handle) -> u32,
    inspect: unsafe extern "C" fn(Handle, *mut Proof) -> u32,
    approve: unsafe extern "C" fn(Handle, &Approval, *mut Handle) -> u32,
    open: unsafe extern "C" fn(Handle, Handle, usize, *mut Handle) -> u32,
    step: unsafe extern "C" fn(Handle, u64, *const u8, usize, u32, *mut Output, *mut Event) -> u32,
    cancel: unsafe extern "C" fn(Handle) -> u32,
    revoke: unsafe extern "C" fn(Handle, u64) -> u32,
    close: unsafe extern "C" fn(Handle),
    drop_plan: unsafe extern "C" fn(Handle),
    drop_image: unsafe extern "C" fn(Handle),
}
#[link(name = "brownie")]
unsafe extern "C" {
    fn bc_get_api_v6(abi: u32, size: usize, api: *mut Api) -> u32;
}
fn check(status: u32) -> Result<(), u32> {
    if status == 0 {
        Ok(())
    } else {
        Err(status)
    }
}
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Length {
    pub width: u32,
    pub order: u32,
    pub unit_bytes: u32,
    pub includes_prefix: u32,
    pub minimum: u32,
    pub maximum: u32,
}
#[repr(C)]
struct FrameContract {
    base: Contract,
    prefix: Length,
    field: Length,
    offset: u32,
    reserved: u32,
}
#[repr(C)]
struct PacketContract {
    base: Contract,
    depth: u32,
    items: u32,
    data_bytes: u32,
    fields: u32,
}
pub struct Image(Api, Handle);
pub struct Plan<'a>(&'a Image, Handle, u64);
pub struct Session<'a> {
    api: Api,
    ptr: Handle,
    generation: u64,
    _memory: &'a mut [u64],
}
impl Image {
    pub fn compile(src: &[u8], cfg: &Contract) -> Result<Self, u32> {
        Self::from_contract(src, cfg)
    }
    pub fn compile_packet(
        src: &[u8],
        items: u32,
        data_bytes: u32,
        reasons: Option<(u32, u32)>,
    ) -> Result<Self, u32> {
        Self::packet_contract(src, items, data_bytes, reasons, false)
    }
    /// The rule receives the validated raw body, without its two-byte prefix.
    pub fn compile_stream(
        src: &[u8],
        items: u32,
        data_bytes: u32,
        reasons: Option<(u32, u32)>,
    ) -> Result<Self, u32> {
        Self::packet_contract(src, items, data_bytes, reasons, true)
    }
    fn packet_contract(
        src: &[u8],
        items: u32,
        data_bytes: u32,
        reasons: Option<(u32, u32)>,
        stream: bool,
    ) -> Result<Self, u32> {
        if !(1..=3).contains(&items) || data_bytes > 6 {
            return Err(1);
        }
        let mut base = Contract::new(Wire::Fixed, 30, reasons, &[])?;
        base.size = size_of::<PacketContract>() as u32;
        base.wire = if stream { 6 } else { 5 };
        base.features |= if stream { 16 | 32 } else { 16 };
        let packet = PacketContract {
            base,
            depth: 2,
            items,
            data_bytes,
            fields: 5 + 3 * items,
        };
        Self::from_contract(src, (&raw const packet).cast())
    }
    pub fn compile_frame(
        src: &[u8],
        prefix: Length,
        field: Option<(u32, Length)>,
        reasons: Option<(u32, u32)>,
    ) -> Result<Self, u32> {
        let mut base = Contract::new(Wire::Fixed, prefix.maximum, reasons, &[])?;
        base.size = size_of::<FrameContract>() as u32;
        base.wire = 4;
        base.features |= 8;
        if field.is_some_and(|(_, l)| l.width == 0) {
            return Err(1);
        }
        let (offset, field) = field.unwrap_or_default();
        let frame = FrameContract {
            base,
            prefix,
            field,
            offset,
            reserved: 0,
        };
        Self::from_contract(src, (&raw const frame).cast())
    }
    fn from_contract(src: &[u8], cfg: *const Contract) -> Result<Self, u32> {
        let mut api = MaybeUninit::uninit();
        let mut h = null_mut();
        unsafe {
            check(bc_get_api_v6(6, size_of::<Api>(), api.as_mut_ptr()))?;
            let a = api.assume_init();
            check((a.compile)(src.as_ptr(), src.len(), cfg, &mut h))?;
            Ok(Self(a, h))
        }
    }
    pub fn inspect(&self) -> Result<Proof, u32> {
        let mut p = MaybeUninit::uninit();
        unsafe {
            check((self.0.inspect)(self.1, p.as_mut_ptr()))?;
            Ok(p.assume_init())
        }
    }
    pub fn approve(&self, a: &Approval) -> Result<Plan<'_>, u32> {
        let mut h = null_mut();
        unsafe { check((self.0.approve)(self.1, a, &mut h))? }
        Ok(Plan(self, h, a.generation))
    }
    pub fn revoke(&self, generation: u64) -> Result<(), u32> {
        unsafe { check((self.0.revoke)(self.1, generation)) }
    }
}
impl Plan<'_> {
    pub fn open<'a>(&'a self, memory: &'a mut [u64]) -> Result<Session<'a>, u32> {
        let mut ptr = null_mut();
        let api = self.0 .0;
        unsafe {
            check((api.open)(
                self.1,
                memory.as_mut_ptr().cast(),
                std::mem::size_of_val(memory),
                &mut ptr,
            ))?
        }
        Ok(Session {
            api,
            ptr,
            generation: self.2,
            _memory: memory,
        })
    }
}
#[derive(Debug, PartialEq)]
pub enum Outcome {
    Value(u64),
    Allow(u32),
    Deny(u32),
    NoMatch,
}
impl Session<'_> {
    pub fn cancel(&mut self) -> Result<(), u32> {
        unsafe { check((self.api.cancel)(self.ptr)) }
    }
    pub fn step(
        &mut self,
        input: &[u8],
        last: bool,
        capacity: bool,
    ) -> (u32, Event, Option<Outcome>) {
        let mut out = Output::default();
        let mut e: Event = unsafe { std::mem::zeroed() };
        let status = unsafe {
            (self.api.step)(
                self.ptr,
                self.generation,
                input.as_ptr(),
                input.len(),
                last as u32,
                if capacity { &mut out } else { null_mut() },
                &mut e,
            )
        };
        let result = if status != 0 || e.produced != 1 {
            None
        } else if out.tag == Tag::Value as u32 {
            Some(Outcome::Value(out.bits))
        } else if out.tag == Tag::Allow as u32 {
            Some(Outcome::Allow(out.reason))
        } else if out.tag == Tag::Deny as u32 {
            Some(Outcome::Deny(out.reason))
        } else if out.tag == Tag::NoMatch as u32 {
            Some(Outcome::NoMatch)
        } else {
            panic!("unrecognized ABI 6 result")
        };
        (status, e, result)
    }
}
impl Drop for Session<'_> {
    fn drop(&mut self) {
        unsafe { (self.api.close)(self.ptr) }
    }
}
impl Drop for Plan<'_> {
    fn drop(&mut self) {
        unsafe { (self.0 .0.drop_plan)(self.1) }
    }
}
impl Drop for Image {
    fn drop(&mut self) {
        unsafe { (self.0.drop_image)(self.1) }
    }
}
pub mod cross;
