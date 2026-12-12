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
        Self::build(source, bits, false)
    }
    pub fn compile_project(snapshot: &[u8], bits: u32) -> Result<Self, (u32, Event)> {
        Self::build(snapshot, bits, true)
    }
    fn build(source: &[u8], bits: u32, project: bool) -> Result<Self, (u32, Event)> {
        let mut diag = Event::default();
        let api = api().map_err(|s| (s, diag))?;
        let mut p = Image {
            id: 0,
            digest: [0; 64],
        };
        let compile = if project {
            api.compile_project
        } else {
            api.compile
        };
        let status = unsafe { compile(source.as_ptr(), source.len(), bits, &mut p, &mut diag) };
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
