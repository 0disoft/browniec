//! Closed packet-access profile. Keep the grant outside guest control.
use std::ffi::c_void;
use std::mem::{size_of, MaybeUninit};
use std::ptr::null_mut;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Proof {
    pub digest: [u8; 64],
    pub target: u64,
    pub features: u64,
    pub fuel: u64,
    pub memory: u64,
}
#[repr(C)]
#[derive(Clone, Copy)]
pub struct Grant {
    pub proof: Proof,
    pub generation: u64,
    pub deadline_ms: u64,
}
#[repr(C)]
#[derive(Default)]
pub struct Event {
    pub generation: u64,
    pub status: u64,
    pub tag: u64,
    pub reason: u64,
    pub winner: u64,
    pub spent: u64,
    pub consumed: u64,
    pub completed: u64,
    pub produced: u64,
    pub error: u64,
    pub field: u64,
    pub offset: u64,
    pub first_tag: u64,
    pub first_fuel: u64,
    pub second_tag: u64,
    pub second_fuel: u64,
}
type Handle = *mut c_void;
#[repr(C)]
struct Api {
    version: u32,
    size: u32,
    inspect: unsafe extern "C" fn(u64, *mut Proof) -> u32,
    approve: unsafe extern "C" fn(*const Grant, *mut Handle) -> u32,
    run: unsafe extern "C" fn(Handle, u64, *const u8, usize, u32, u32, *mut Event) -> u32,
    revoke: unsafe extern "C" fn(Handle) -> u32,
    drop_plan: unsafe extern "C" fn(Handle),
}
#[link(name = "brownie")]
extern "C" {
    fn bc_get_cross_v1(version: u32, size: usize, out: *mut Api) -> u32;
}
fn check(status: u32) -> Result<(), u32> {
    if status == 0 {
        Ok(())
    } else {
        Err(status)
    }
}
fn api() -> Result<Api, u32> {
    let mut raw = MaybeUninit::uninit();
    unsafe {
        check(bc_get_cross_v1(1, size_of::<Api>(), raw.as_mut_ptr()))?;
        Ok(raw.assume_init())
    }
}
pub fn inspect(features: u64) -> Result<Proof, u32> {
    let table = api()?;
    let mut proof = MaybeUninit::uninit();
    unsafe {
        check((table.inspect)(features, proof.as_mut_ptr()))?;
        Ok(proof.assume_init())
    }
}
pub struct Plan(Api, Handle);
impl Plan {
    pub fn approve(grant: &Grant) -> Result<Self, u32> {
        let table = api()?;
        let mut handle = null_mut();
        unsafe {
            check((table.approve)(grant, &mut handle))?;
        }
        Ok(Self(table, handle))
    }
    pub fn run(
        &mut self,
        generation: u64,
        packet: &[u8],
        suspended: bool,
        cancelled: bool,
    ) -> Event {
        let mut e = Event::default();
        e.status = unsafe {
            (self.0.run)(
                self.1,
                generation,
                packet.as_ptr(),
                packet.len(),
                suspended as u32,
                cancelled as u32,
                &mut e,
            )
        } as u64;
        e
    }
    pub fn revoke(&mut self) -> Result<(), u32> {
        unsafe { check((self.0.revoke)(self.1)) }
    }
}
impl Drop for Plan {
    fn drop(&mut self) {
        unsafe { (self.0.drop_plan)(self.1) }
    }
}
