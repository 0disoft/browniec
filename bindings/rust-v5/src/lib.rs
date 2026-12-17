//! Linux AMD64 Brownie 3 typed host. Only trusted hosts issue approvals.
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
pub struct Plan(Raw);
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
        Ok(Plan(h))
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
#[cfg(test)]
mod tests {
    use super::*;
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
