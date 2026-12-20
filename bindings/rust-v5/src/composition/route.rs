use super::{check, extension, Error, Extension, Limits, Pipeline, PipelineApi, Plan, Raw, Stage};
use crate::{Approval, Program};
use std::{mem::MaybeUninit, ptr};

#[repr(C)]
#[derive(Debug)]
pub struct Revision {
    pub generation: u64,
    count: usize,
    digests: [[u8; 64]; 8],
    pub revoked_mask: u64,
}
impl Revision {
    pub fn digests(&self) -> &[[u8; 64]] {
        &self.digests[..self.count]
    }
}
#[repr(C)]
#[derive(Debug)]
pub struct RouteInfo {
    pub active: Revision,
    pub candidate: Revision,
    pub previous: Revision,
    pub latest: u64,
}
type Create = unsafe extern "C" fn(*const Stage, usize, *mut Raw) -> u32;
#[repr(C)]
struct RouteApi {
    base: Extension<Create>,
    stage: unsafe extern "C" fn(Raw, u64, *const Stage, usize) -> u32,
    publish: unsafe extern "C" fn(Raw, u64, u64) -> u32,
    acquire: unsafe extern "C" fn(Raw, *mut Raw) -> u32,
    rollback: unsafe extern "C" fn(Raw, u64, *const Approval, usize) -> u32,
    inspect: unsafe extern "C" fn(Raw, *mut RouteInfo) -> u32,
    discard: unsafe extern "C" fn(Raw, u64) -> u32,
    close: unsafe extern "C" fn(Raw),
}
#[repr(C)]
struct CompatibilityApi {
    base: Extension<unsafe extern "C" fn(Raw, Raw, *mut u32) -> u32>,
    stage_strict: unsafe extern "C" fn(Raw, u64, *const Stage, usize, *mut u32) -> u32,
}
fn compatibility() -> Result<CompatibilityApi, Error> {
    unsafe { extension(9, 1, |t: &CompatibilityApi| &t.base) }
}
#[derive(Debug, PartialEq, Eq)]
pub struct ContractChanges {
    pub inputs: bool,
    pub output: bool,
    pub layouts: bool,
    pub policy: bool,
}
impl ContractChanges {
    fn decode(flags: u32) -> Self {
        Self {
            inputs: flags & 1 != 0,
            output: flags & 2 != 0,
            layouts: flags & 4 != 0,
            policy: flags & 8 != 0,
        }
    }
    pub fn compatible(&self) -> bool {
        !self.inputs && !self.output && !self.layouts
    }
}
impl Program {
    /// Images have no approval policy. Compare the declared contracts only.
    pub fn contract_changes(&self, other: &Program) -> Result<ContractChanges, Error> {
        let api = compatibility()?;
        let mut flags = 0;
        unsafe { check((api.base.function)(self.0, other.0, &mut flags))? };
        Ok(ContractChanges::decode(flags))
    }
}
#[derive(Debug, PartialEq, Eq)]
#[must_use]
pub enum StageDecision {
    Staged(ContractChanges),
    Incompatible(ContractChanges),
}
/// Atomic publication for a single rule or an entire typed chain.
pub struct Route {
    api: RouteApi,
    pub(super) handle: Raw,
}
// The native mutex protects publication and acquisition. Each snapshot
// retains immutable plans and the last Rust owner closes the route.
unsafe impl Send for Route {}
unsafe impl Sync for Route {}
impl Route {
    pub fn create(stages: &[(&Plan, Limits)]) -> Result<Self, Error> {
        let api = unsafe { extension(7, 1, |t: &RouteApi| &t.base)? };
        let inputs = super::stage_inputs(stages)?;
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
    pub fn stage(&self, expected: u64, stages: &[(&Plan, Limits)]) -> Result<(), Error> {
        let inputs = super::stage_inputs(stages)?;
        unsafe {
            check((self.api.stage)(
                self.handle,
                expected,
                inputs.as_ptr(),
                inputs.len(),
            ))
        }
    }
    /// Only Staged consumes the candidate generation. Policy changes are advisory.
    pub fn stage_strict(
        &self,
        expected: u64,
        stages: &[(&Plan, Limits)],
    ) -> Result<StageDecision, Error> {
        let api = compatibility()?;
        let inputs = super::stage_inputs(stages)?;
        let mut flags = 0;
        let status = unsafe {
            (api.stage_strict)(
                self.handle,
                expected,
                inputs.as_ptr(),
                inputs.len(),
                &mut flags,
            )
        };
        let changes = ContractChanges::decode(flags);
        if status == 1 && !changes.compatible() {
            return Ok(StageDecision::Incompatible(changes));
        }
        check(status)?;
        Ok(StageDecision::Staged(changes))
    }
    pub fn publish(&self, expected: u64, candidate: u64) -> Result<(), Error> {
        unsafe { check((self.api.publish)(self.handle, expected, candidate)) }
    }
    pub fn discard(&self, candidate: u64) -> Result<(), Error> {
        unsafe { check((self.api.discard)(self.handle, candidate)) }
    }
    pub fn rollback(&self, expected: u64, grants: &[Approval]) -> Result<(), Error> {
        unsafe {
            check((self.api.rollback)(
                self.handle,
                expected,
                grants.as_ptr(),
                grants.len(),
            ))
        }
    }
    pub fn inspect(&self) -> Result<RouteInfo, Error> {
        let mut info = MaybeUninit::uninit();
        unsafe {
            check((self.api.inspect)(self.handle, info.as_mut_ptr()))?;
            Ok(info.assume_init())
        }
    }
    pub fn acquire(&self) -> Result<Pipeline, Error> {
        let api = unsafe { extension(5, 1, |t: &PipelineApi| &t.base)? };
        let mut handle = ptr::null_mut();
        unsafe {
            check((self.api.acquire)(self.handle, &mut handle))?;
        }
        Ok(Pipeline { api, handle })
    }
}
impl Drop for Route {
    fn drop(&mut self) {
        unsafe { (self.api.close)(self.handle) }
    }
}

#[repr(C)]
#[derive(Debug, Default, Clone, Copy)]
pub struct Counters {
    pub generation: u64,
    pub executions: u64,
    pub returned: u64,
    pub failed: u64,
    pub trapped: u64,
    pub fuel: u64,
    pub deadlines: u64,
    pub revoked: u64,
    pub rejected: u64,
}
type Enable = unsafe extern "C" fn(Raw) -> u32;
#[repr(C)]
struct Telemetry {
    base: Extension<Enable>,
    read: unsafe extern "C" fn(Raw, *mut Counters) -> u32,
    enable_stage: unsafe extern "C" fn(Raw, usize) -> u32,
    read_stage: unsafe extern "C" fn(Raw, usize, *mut Counters) -> u32,
}
fn telemetry() -> Result<Telemetry, Error> {
    unsafe { extension(8, 1, |t: &Telemetry| &t.base) }
}
impl Plan {
    pub fn enable_telemetry(&self) -> Result<(), Error> {
        unsafe { check((telemetry()?.base.function)(self.0)) }
    }
    pub fn counters(&self) -> Result<Counters, Error> {
        let mut result = Counters::default();
        unsafe {
            check((telemetry()?.read)(self.0, &mut result))?;
        }
        Ok(result)
    }
}

impl Pipeline {
    pub fn enable_stage_telemetry(&self, index: usize) -> Result<(), Error> {
        unsafe { check((telemetry()?.enable_stage)(self.handle, index)) }
    }
    pub fn stage_counters(&self, index: usize) -> Result<Counters, Error> {
        let mut out = Counters::default();
        unsafe {
            check((telemetry()?.read_stage)(self.handle, index, &mut out))?;
        }
        Ok(out)
    }
}
