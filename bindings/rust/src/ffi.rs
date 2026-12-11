use std::ffi::c_void;
use std::mem::{size_of, transmute};
use std::path::Path;
use std::ptr::{self, NonNull};

use crate::Error;

pub(crate) const REVISION: u32 = 2;
pub(crate) type Handle = u64;

pub(crate) const fn struct_size<T>() -> u32 {
    size_of::<T>() as u32
}

#[repr(C)]
pub(crate) struct Slice {
    pub(crate) data: *const u8,
    pub(crate) len: usize,
}

impl Slice {
    pub(crate) fn new(bytes: &[u8]) -> Self {
        Self {
            data: if bytes.is_empty() {
                ptr::null()
            } else {
                bytes.as_ptr()
            },
            len: bytes.len(),
        }
    }

    // Call while the paired handle still owns the readable SDK view.
    pub(crate) unsafe fn copy(&self) -> Result<Vec<u8>, Error> {
        if self.len == 0 {
            return Ok(Vec::new());
        }
        if self.data.is_null() || self.len > isize::MAX as usize {
            return Err(Error::InvalidResponse("invalid byte view"));
        }
        Ok(unsafe { std::slice::from_raw_parts(self.data, self.len) }.to_vec())
    }
}

#[repr(C)]
pub(crate) struct Source {
    pub(crate) module: Slice,
    pub(crate) source_utf8: Slice,
}

#[repr(C)]
pub(crate) struct Diagnostic {
    pub(crate) struct_size: u32,
    pub(crate) code: u32,
    pub(crate) source_index: u32,
    pub(crate) byte_start: u32,
    pub(crate) byte_end: u32,
    pub(crate) flags: u32,
    pub(crate) message: [u8; 240],
}

impl Diagnostic {
    pub(crate) fn new() -> Self {
        Self {
            struct_size: struct_size::<Self>(),
            code: 0,
            source_index: u32::MAX,
            byte_start: 0,
            byte_end: 0,
            flags: 0,
            message: [0; 240],
        }
    }
}

#[repr(C)]
pub(crate) struct Event {
    pub(crate) struct_size: u32,
    pub(crate) kind: u32,
    pub(crate) trap_code: u32,
    pub(crate) return_i32: i32,
    pub(crate) import_id: u32,
    reserved: u32,
    pub(crate) request_id: u64,
    pub(crate) fuel_used: u64,
    pub(crate) peak_accounted_bytes: u64,
    pub(crate) elapsed_us: u64,
    pub(crate) payload: Slice,
    pub(crate) diagnostic: Diagnostic,
}

impl Event {
    pub(crate) fn new() -> Self {
        Self {
            struct_size: struct_size::<Self>(),
            kind: 0,
            trap_code: 0,
            return_i32: 0,
            import_id: 0,
            reserved: 0,
            request_id: 0,
            fuel_used: 0,
            peak_accounted_bytes: 0,
            elapsed_us: 0,
            payload: Slice::new(&[]),
            diagnostic: Diagnostic::new(),
        }
    }
}

#[repr(C)]
pub(crate) struct EntryInfo {
    pub(crate) struct_size: u32,
    pub(crate) abi_revision: u32,
    pub(crate) input_kind: u32,
    pub(crate) reserved: u32,
    pub(crate) required_capabilities_json: Slice,
}

#[repr(C)]
#[derive(Default, PartialEq, Eq)]
pub(crate) struct AbiInfo {
    struct_size: u32,
    abi_revision: u32,
    pointer_bits: u32,
    diagnostic_size: u32,
    event_size: u32,
    entry_info_size: u32,
    source_size: u32,
    slice_size: u32,
}

impl AbiInfo {
    fn expected() -> Self {
        Self {
            struct_size: struct_size::<Self>(),
            abi_revision: REVISION,
            pointer_bits: usize::BITS,
            diagnostic_size: struct_size::<Diagnostic>(),
            event_size: struct_size::<Event>(),
            entry_info_size: struct_size::<EntryInfo>(),
            source_size: struct_size::<Source>(),
            slice_size: struct_size::<Slice>(),
        }
    }
}

#[repr(C)]
#[derive(Default)]
pub(crate) struct CompileProgress {
    pub(crate) struct_size: u32,
    pub(crate) kind: u32,
    pub(crate) batches: u64,
    pub(crate) program: Handle,
}

#[repr(C)]
#[derive(Default)]
pub(crate) struct CompileWork {
    pub(crate) struct_size: u32,
    pub(crate) phase: u32,
    pub(crate) compile_fuel_limit: u64,
    pub(crate) compile_fuel_used: u64,
}

type CompileBegin = unsafe extern "C" fn(
    Handle,
    *const Source,
    u32,
    Slice,
    Slice,
    Slice,
    Slice,
    *mut Handle,
    *mut Diagnostic,
) -> u32;
type CompileStep = unsafe extern "C" fn(
    Handle,
    Handle,
    *mut CompileProgress,
    *mut CompileWork,
    *mut Diagnostic,
) -> u32;
type CompileCancel = unsafe extern "C" fn(Handle, Handle) -> u32;

#[repr(C)]
#[derive(Default)]
pub(crate) struct RawCatalogApi {
    pub(crate) struct_size: u32,
    pub(crate) revision: u32,
    pub(crate) max_source_files: u32,
    pub(crate) max_file_bytes: u32,
    pub(crate) max_json_bytes: u32,
    pub(crate) reserved: u32,
    pub(crate) begin: Option<CompileBegin>,
    pub(crate) step: Option<CompileStep>,
    pub(crate) cancel: Option<CompileCancel>,
}

#[derive(Clone, Copy)]
pub(crate) struct CatalogApi {
    pub(crate) begin: CompileBegin,
    pub(crate) step: CompileStep,
    pub(crate) cancel: CompileCancel,
}

pub(crate) const PROJECT_REVISION: u32 = 3;

#[repr(C)]
#[derive(Default)]
pub(crate) struct StepWork {
    pub(crate) struct_size: u32,
    pub(crate) phase: u32,
    pub(crate) metadata_bound: u32,
    pub(crate) preparation_read_bytes_bound: u32,
    pub(crate) preparation_copy_bytes_bound: u32,
    pub(crate) reserved: u32,
    pub(crate) heap_requests: u64,
    pub(crate) heap_requested_bytes: u64,
    pub(crate) heap_releases: u64,
    pub(crate) bridge_copied_bytes: u64,
    pub(crate) bridge_cleared_bytes: u64,
    pub(crate) elapsed_ns: u64,
}

impl StepWork {
    pub(crate) fn new() -> Self {
        Self {
            struct_size: struct_size::<Self>(),
            ..Self::default()
        }
    }
}

pub(crate) type ProjectBegin = unsafe extern "C" fn(
    Handle,
    *const Source,
    u32,
    Slice,
    Slice,
    *mut Handle,
    *mut Diagnostic,
) -> u32;
pub(crate) type ProjectStep = unsafe extern "C" fn(
    Handle,
    Handle,
    *mut CompileProgress,
    *mut StepWork,
    *mut Diagnostic,
) -> u32;
pub(crate) type ProjectCancel = unsafe extern "C" fn(Handle, Handle, *mut StepWork) -> u32;

#[repr(C)]
#[derive(Default)]
pub(crate) struct RawProjectApi {
    pub(crate) struct_size: u32,
    pub(crate) revision: u32,
    pub(crate) max_source_bytes: u32,
    pub(crate) max_source_files: u32,
    pub(crate) max_file_bytes: u32,
    pub(crate) reserved: u32,
    pub(crate) begin: Option<ProjectBegin>,
    pub(crate) step: Option<ProjectStep>,
    pub(crate) cancel: Option<ProjectCancel>,
}

type GetProject = unsafe extern "C" fn(u32, u32, *mut RawProjectApi) -> u32;
type GetAbi = unsafe extern "C" fn(u32, u32, *mut AbiInfo) -> u32;
type GetCatalog = unsafe extern "C" fn(u32, u32, *mut RawCatalogApi) -> u32;
type CreateEngine = unsafe extern "C" fn(u32, Slice, *mut Handle, *mut Diagnostic) -> u32;
type Compile =
    unsafe extern "C" fn(Handle, *const Source, u32, Slice, *mut Handle, *mut Diagnostic) -> u32;
type GetEntry =
    unsafe extern "C" fn(Handle, Handle, Slice, Slice, *mut EntryInfo, *mut Diagnostic) -> u32;
type CreateInstance =
    unsafe extern "C" fn(Handle, Handle, Slice, Slice, *mut Handle, *mut Diagnostic) -> u32;
type Step = unsafe extern "C" fn(Handle, u32, *mut Event) -> u32;
type HostReply = unsafe extern "C" fn(Handle, u64, u32, Slice, *mut Diagnostic) -> u32;
type Unary = unsafe extern "C" fn(Handle) -> u32;
type ReleaseProgram = unsafe extern "C" fn(Handle, Handle) -> u32;

pub(crate) struct Api {
    pub(crate) create_engine: CreateEngine,
    pub(crate) compile: Compile,
    pub(crate) get_entry: GetEntry,
    pub(crate) create_instance: CreateInstance,
    pub(crate) step: Step,
    pub(crate) host_reply: HostReply,
    pub(crate) cancel: Unary,
    pub(crate) destroy_instance: Unary,
    pub(crate) release_program: ReleaseProgram,
    pub(crate) destroy_engine: Unary,
}

impl Api {
    pub(crate) unsafe fn load(module: &Module) -> Result<Self, Error> {
        macro_rules! resolve {
            ($name:literal, $signature:ty) => {{
                let address = module
                    .symbol(concat!($name, "\0").as_bytes())
                    .ok_or(Error::MissingSymbol($name))?;
                // Brownie ABI specifies this exact signature for this export.
                unsafe { transmute::<*mut c_void, $signature>(address.as_ptr()) }
            }};
        }
        let get_abi = resolve!("bc_get_abi_info_v2", GetAbi);
        let mut info = AbiInfo::default();
        let status = unsafe { get_abi(REVISION, struct_size::<AbiInfo>(), &mut info) };
        crate::check(status, None)?;
        if info != AbiInfo::expected() {
            return Err(Error::InvalidAbi);
        }
        Ok(Self {
            create_engine: resolve!("bc_engine_create", CreateEngine),
            compile: resolve!("bc_compile", Compile),
            get_entry: resolve!("bc_program_entry_info", GetEntry),
            create_instance: resolve!("bc_instance_create", CreateInstance),
            step: resolve!("bc_step", Step),
            host_reply: resolve!("bc_host_reply", HostReply),
            cancel: resolve!("bc_cancel", Unary),
            destroy_instance: resolve!("bc_instance_destroy", Unary),
            release_program: resolve!("bc_program_release", ReleaseProgram),
            destroy_engine: resolve!("bc_engine_destroy", Unary),
        })
    }
}

pub(crate) struct Module(NonNull<c_void>);

impl Module {
    pub(crate) unsafe fn open(path: &Path) -> Result<Self, Error> {
        let open = || {
            let absolute = path.canonicalize().map_err(|error| error.to_string())?;
            unsafe { platform::open(&absolute) }.map(Self)
        };
        open().map_err(|message| Error::Load {
            path: path.to_owned(),
            message,
        })
    }

    fn symbol(&self, name: &[u8]) -> Option<NonNull<c_void>> {
        NonNull::new(unsafe { platform::symbol(self.0, name.as_ptr()) })
    }

    pub(crate) fn project_table(&self) -> Result<Option<RawProjectApi>, Error> {
        let Some(address) = self.symbol(b"bc_get_project_compile_session_api_v3\0") else {
            return Ok(None);
        };
        // This optional query has its own revision, independent of ABI 2.
        let query = unsafe { transmute::<*mut c_void, GetProject>(address.as_ptr()) };
        let mut table = RawProjectApi::default();
        let status = unsafe { query(PROJECT_REVISION, struct_size::<RawProjectApi>(), &mut table) };
        crate::check(status, None)?;
        Ok(Some(table))
    }

    pub(crate) fn catalog_table(&self) -> Result<Option<RawCatalogApi>, Error> {
        let Some(address) = self.symbol(b"bc_get_host_project_compile_session_api_v1\0") else {
            return Ok(None);
        };
        let query = unsafe { transmute::<*mut c_void, GetCatalog>(address.as_ptr()) };
        let mut table = RawCatalogApi::default();
        let status = unsafe { query(1, struct_size::<RawCatalogApi>(), &mut table) };
        crate::check(status, None)?;
        Ok(Some(table))
    }
}

impl Drop for Module {
    fn drop(&mut self) {
        unsafe { platform::close(self.0) };
    }
}

#[cfg(target_os = "windows")]
mod platform {
    use super::*;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn LoadLibraryExW(path: *const u16, file: *mut c_void, flags: u32) -> *mut c_void;
        fn GetProcAddress(module: *mut c_void, name: *const u8) -> *mut c_void;
        fn FreeLibrary(module: *mut c_void) -> i32;
    }

    pub(super) unsafe fn open(path: &Path) -> Result<NonNull<c_void>, String> {
        const DLL_LOAD_DIR: u32 = 0x100;
        const DEFAULT_DIRS: u32 = 0x1000;
        let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
        NonNull::new(unsafe {
            LoadLibraryExW(wide.as_ptr(), ptr::null_mut(), DLL_LOAD_DIR | DEFAULT_DIRS)
        })
        .ok_or_else(|| std::io::Error::last_os_error().to_string())
    }

    pub(super) unsafe fn symbol(module: NonNull<c_void>, name: *const u8) -> *mut c_void {
        unsafe { GetProcAddress(module.as_ptr(), name) }
    }

    pub(super) unsafe fn close(module: NonNull<c_void>) {
        unsafe { FreeLibrary(module.as_ptr()) };
    }
}

#[cfg(target_os = "linux")]
mod platform {
    use super::*;
    use std::ffi::{c_char, CStr, CString};
    use std::os::unix::ffi::OsStrExt;

    #[link(name = "dl")]
    unsafe extern "C" {
        fn dlopen(path: *const c_char, flags: i32) -> *mut c_void;
        fn dlsym(module: *mut c_void, name: *const c_char) -> *mut c_void;
        fn dlerror() -> *const c_char;
        fn dlclose(module: *mut c_void) -> i32;
    }

    pub(super) unsafe fn open(path: &Path) -> Result<NonNull<c_void>, String> {
        const RTLD_NOW: i32 = 2;
        let path = CString::new(path.as_os_str().as_bytes()).map_err(|e| e.to_string())?;
        NonNull::new(unsafe { dlopen(path.as_ptr(), RTLD_NOW) }).ok_or_else(|| {
            let reason = unsafe { dlerror() };
            if reason.is_null() {
                "dlopen failed".to_owned()
            } else {
                unsafe { CStr::from_ptr(reason) }
                    .to_string_lossy()
                    .into_owned()
            }
        })
    }

    pub(super) unsafe fn symbol(module: NonNull<c_void>, name: *const u8) -> *mut c_void {
        unsafe { dlsym(module.as_ptr(), name.cast()) }
    }

    pub(super) unsafe fn close(module: NonNull<c_void>) {
        unsafe { dlclose(module.as_ptr()) };
    }
}
