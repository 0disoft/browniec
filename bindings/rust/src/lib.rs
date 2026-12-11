//! Brownie C embedding for trusted native hosts on Windows and Linux AMD64.
//!
//! A loaded library outlives its Engines, an Engine outlives its Programs,
//! and a Program outlives its Instances. The owner-thread types are neither
//! `Send` nor `Sync`. Events and diagnostics contain owned data.
//!
//! ```compile_fail
//! use brownie_embed::Engine;
//! fn send_to_another_thread(engine: Engine<'static>) {
//!     std::thread::spawn(move || drop(engine));
//! }
//! ```
//!
//! ```compile_fail
//! use brownie_embed::Engine;
//! fn share_with_another_thread(engine: &Engine<'_>) {
//!     std::thread::scope(|scope| { scope.spawn(|| { let _ = engine.catalog_compiler(); }); });
//! }
//! ```
//!
//! ```compile_fail
//! use brownie_embed::{Library, Source};
//! fn release_out_of_order(library: &Library, policy: &[u8], run: &[u8]) {
//!     let engine = library.engine(policy).unwrap();
//!     let program = engine.compile(&[Source::new("main", "module main;pub fn i32 main(){return 77;}")]).unwrap();
//!     let instance = program.instantiate(&[], run).unwrap();
//!     drop(program);
//!     drop(instance);
//! }
//! ```
//!
//! ```compile_fail
//! use brownie_embed::{Library, Program, Source};
//! fn escape_engine(library: &Library, policy: &[u8]) -> Program<'static> {
//!     let engine = library.engine(policy).unwrap();
//!     engine.compile(&[Source::new("main", "module main;pub fn i32 main(){return 77;}")]).unwrap()
//! }
//! ```

#![deny(unsafe_op_in_unsafe_fn)]

#[cfg(not(all(
    target_arch = "x86_64",
    any(target_os = "windows", all(target_os = "linux", target_env = "gnu")),
)))]
compile_error!("brownie-embed supports Windows AMD64 and Linux GNU AMD64");

mod catalog;
mod ffi;
mod project;

pub use project::{
    ProjectCompiler, ProjectLimits, ProjectPhase, ProjectProgress, ProjectSession, ProjectWork,
};

pub use catalog::{
    CatalogCompiler, CatalogLimits, CompilePhase, CompileProgress, CompileSession, CompileWork,
};

use std::fmt;
use std::marker::PhantomData;
use std::num::{NonZeroU32, NonZeroU64};
use std::path::{Path, PathBuf};
use std::rc::Rc;

/// Owned SDK diagnostic. `source_index` refers to the caller's source order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Diagnostic {
    pub code: u32,
    pub source_index: Option<u32>,
    pub byte_start: u32,
    pub byte_end: u32,
    pub truncated: bool,
    pub message: String,
}

impl Diagnostic {
    fn from_raw(raw: &ffi::Diagnostic) -> Option<Self> {
        if raw.code == 0 {
            return None;
        }
        let length = raw
            .message
            .iter()
            .position(|&b| b == 0)
            .unwrap_or(raw.message.len());
        Some(Self {
            code: raw.code,
            source_index: (raw.source_index != u32::MAX).then_some(raw.source_index),
            byte_start: raw.byte_start,
            byte_end: raw.byte_end,
            truncated: raw.flags & 1 != 0,
            message: String::from_utf8_lossy(&raw.message[..length]).into_owned(),
        })
    }
}

#[derive(Debug)]
#[non_exhaustive]
pub enum Error {
    Load {
        path: PathBuf,
        message: String,
    },
    MissingSymbol(&'static str),
    InvalidAbi,
    InvalidResponse(&'static str),
    TooManySources,
    CompileSessionFinished,
    /// Status is a `bc_api_result`. A failed compile can include a source span.
    Native {
        status: u32,
        diagnostic: Option<Diagnostic>,
    },
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Load { path, message } => {
                write!(f, "could not load {}: {message}", path.display())
            }
            Self::MissingSymbol(name) => write!(f, "missing Brownie C export {name}"),
            Self::InvalidAbi => f.write_str("incompatible Brownie C ABI layout or feature table"),
            Self::InvalidResponse(reason) => write!(f, "invalid Brownie C result: {reason}"),
            Self::TooManySources => f.write_str("source count exceeds the SDK profile limit"),
            Self::CompileSessionFinished => f.write_str("the compile session has finished"),
            Self::Native { status, diagnostic } => {
                write!(f, "Brownie C API status {status}")?;
                if let Some(diagnostic) = diagnostic {
                    write!(f, " ({})", diagnostic.message)?;
                }
                Ok(())
            }
        }
    }
}

impl std::error::Error for Error {}

fn check(status: u32, diagnostic: Option<&ffi::Diagnostic>) -> Result<(), Error> {
    if status == 0 {
        Ok(())
    } else {
        Err(Error::Native {
            status,
            diagnostic: diagnostic.and_then(Diagnostic::from_raw),
        })
    }
}

fn present_handle(handle: ffi::Handle) -> Result<NonZeroU64, Error> {
    NonZeroU64::new(handle).ok_or(Error::InvalidResponse("missing handle on success"))
}

/// A native C SDK library with the revision 2 ABI validated before use.
pub struct Library {
    module: ffi::Module,
    api: ffi::Api,
}

impl Library {
    /// Load a trusted SDK library from an explicit file path.
    ///
    /// # Safety
    /// The library and all its dependencies must be trusted native code. Its
    /// exports must implement the documented Brownie C ABI. The process must
    /// follow the SDK's rules for interoperating with other native callers,
    /// including using a fresh process when switching SDK versions.
    pub unsafe fn load(path: impl AsRef<Path>) -> Result<Self, Error> {
        let module = unsafe { ffi::Module::open(path.as_ref()) }?;
        let api = unsafe { ffi::Api::load(&module) }?;
        Ok(Self { module, api })
    }

    pub fn engine(&self, policy_json: &[u8]) -> Result<Engine<'_>, Error> {
        let mut handle = 0;
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.api.create_engine)(
                ffi::REVISION,
                ffi::Slice::new(policy_json),
                &mut handle,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        Ok(Engine {
            library: self,
            handle: present_handle(handle)?,
            owner_thread: PhantomData,
        })
    }
}

#[derive(Clone, Copy)]
pub struct Source<'a> {
    pub module: &'a str,
    pub text: &'a str,
}

impl<'a> Source<'a> {
    pub fn new(module: &'a str, text: &'a str) -> Self {
        Self { module, text }
    }
}

fn source_rows(sources: &[Source<'_>], maximum: u32) -> Result<(Vec<ffi::Source>, u32), Error> {
    if sources.len() > maximum as usize {
        return Err(Error::TooManySources);
    }
    let rows = sources
        .iter()
        .map(|source| ffi::Source {
            module: ffi::Slice::new(source.module.as_bytes()),
            source_utf8: ffi::Slice::new(source.text.as_bytes()),
        })
        .collect();
    Ok((rows, sources.len() as u32))
}

/// Owner of compiled Programs and compilation sessions on its creating thread.
pub struct Engine<'library> {
    library: &'library Library,
    handle: NonZeroU64,
    owner_thread: PhantomData<Rc<()>>,
}

impl Engine<'_> {
    /// Compile the revision 2 `main::main` entry without a host catalog.
    pub fn compile(&self, sources: &[Source<'_>]) -> Result<Program<'_>, Error> {
        let (rows, count) = source_rows(sources, 16)?;
        let mut handle = 0;
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.library.api.compile)(
                self.handle.get(),
                rows.as_ptr(),
                count,
                ffi::Slice::new(&[]),
                &mut handle,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        Ok(Program {
            engine: self,
            handle: present_handle(handle)?,
        })
    }

    /// Discover revision 3 staged compilation for trusted byte-input projects.
    /// A missing export is normal on older SDKs. Incompatible tables are errors.
    pub fn project_compiler(&self) -> Result<Option<ProjectCompiler<'_>>, Error> {
        self.library
            .module
            .project_table()?
            .map(|table| ProjectCompiler::checked(self, table))
            .transpose()
    }

    /// Query the optional catalog-backed project extension in the loaded SDK.
    /// An older SDK without that export returns `Ok(None)`.
    pub fn catalog_compiler(&self) -> Result<Option<CatalogCompiler<'_>>, Error> {
        self.library
            .module
            .catalog_table()?
            .map(|table| CatalogCompiler::checked(self, table))
            .transpose()
    }
}

impl Drop for Engine<'_> {
    fn drop(&mut self) {
        // Programs and sessions borrow this Engine and drop first.
        unsafe { (self.library.api.destroy_engine)(self.handle.get()) };
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InputKind {
    None,
    Bytes,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EntryInfo {
    pub input_kind: InputKind,
    pub required_capabilities_json: Vec<u8>,
}

/// A verified Program. Every Instance keeps this Program borrowed.
pub struct Program<'engine> {
    engine: &'engine Engine<'engine>,
    handle: NonZeroU64,
}

impl Program<'_> {
    pub fn entry(&self, module: &str, function: &str) -> Result<EntryInfo, Error> {
        let mut raw = ffi::EntryInfo {
            struct_size: ffi::struct_size::<ffi::EntryInfo>(),
            abi_revision: 0,
            input_kind: 0,
            reserved: 0,
            required_capabilities_json: ffi::Slice::new(&[]),
        };
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.engine.library.api.get_entry)(
                self.engine.handle.get(),
                self.handle.get(),
                ffi::Slice::new(module.as_bytes()),
                ffi::Slice::new(function.as_bytes()),
                &mut raw,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        if raw.struct_size != ffi::struct_size::<ffi::EntryInfo>()
            || raw.abi_revision != ffi::REVISION
        {
            return Err(Error::InvalidAbi);
        }
        let input_kind = match raw.input_kind {
            0 => InputKind::None,
            1 => InputKind::Bytes,
            _ => return Err(Error::InvalidResponse("unknown input kind")),
        };
        let required_capabilities_json = unsafe { raw.required_capabilities_json.copy() }?;
        Ok(EntryInfo {
            input_kind,
            required_capabilities_json,
        })
    }

    /// The SDK copies the input. The run document explicitly grants capabilities.
    pub fn instantiate(&self, input: &[u8], run_json: &[u8]) -> Result<Instance<'_>, Error> {
        let mut handle = 0;
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.engine.library.api.create_instance)(
                self.engine.handle.get(),
                self.handle.get(),
                ffi::Slice::new(input),
                ffi::Slice::new(run_json),
                &mut handle,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        Ok(Instance {
            program: self,
            handle: present_handle(handle)?,
        })
    }
}

impl Drop for Program<'_> {
    fn drop(&mut self) {
        unsafe {
            (self.engine.library.api.release_program)(self.engine.handle.get(), self.handle.get())
        };
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Metrics {
    pub fuel_used: u64,
    pub peak_accounted_bytes: u64,
    pub elapsed_us: u64,
}

#[derive(Debug, PartialEq, Eq)]
pub enum EventKind {
    Yield,
    HostRequest {
        request_id: u64,
        import_id: u32,
        payload: Vec<u8>,
    },
    Done {
        value: i32,
        output: Vec<u8>,
    },
    Trap {
        code: u32,
        diagnostic: Option<Diagnostic>,
    },
    Failed {
        code: u32,
        diagnostic: Option<Diagnostic>,
    },
    Wait,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Event {
    pub kind: EventKind,
    pub metrics: Metrics,
}

/// Typed reply bytes encoded using the SDK's TLV format.
pub enum Reply<'a> {
    Ok(&'a [u8]),
    Err(&'a [u8]),
    Fatal,
}

pub struct Instance<'program> {
    program: &'program Program<'program>,
    handle: NonZeroU64,
}

impl Instance<'_> {
    /// Advance by the requested number of SDK work units. Output and host
    /// requests are copied before the next SDK call can invalidate a view.
    pub fn step(&mut self, max_work_units: NonZeroU32) -> Result<Event, Error> {
        let mut raw = ffi::Event::new();
        let status = unsafe {
            (self.program.engine.library.api.step)(
                self.handle.get(),
                max_work_units.get(),
                &mut raw,
            )
        };
        check(status, None)?;
        let kind = match raw.kind {
            1 => EventKind::Yield,
            2 => EventKind::HostRequest {
                request_id: raw.request_id,
                import_id: raw.import_id,
                payload: unsafe { raw.payload.copy() }?,
            },
            3 => EventKind::Done {
                value: raw.return_i32,
                output: unsafe { raw.payload.copy() }?,
            },
            4 => EventKind::Trap {
                code: raw.trap_code,
                diagnostic: Diagnostic::from_raw(&raw.diagnostic),
            },
            5 => EventKind::Failed {
                code: raw.trap_code,
                diagnostic: Diagnostic::from_raw(&raw.diagnostic),
            },
            6 => EventKind::Wait,
            _ => return Err(Error::InvalidResponse("unknown event kind")),
        };
        Ok(Event {
            kind,
            metrics: Metrics {
                fuel_used: raw.fuel_used,
                peak_accounted_bytes: raw.peak_accounted_bytes,
                elapsed_us: raw.elapsed_us,
            },
        })
    }

    /// Correlate the reply with this Instance's exact request ID. On SDK
    /// status `BC_RUN_TERMINATED`, use `step` to read the terminal event.
    pub fn reply(&mut self, request_id: u64, reply: Reply<'_>) -> Result<(), Error> {
        let (kind, bytes) = match reply {
            Reply::Ok(bytes) => (0, bytes),
            Reply::Err(bytes) => (1, bytes),
            Reply::Fatal => (2, &[][..]),
        };
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.program.engine.library.api.host_reply)(
                self.handle.get(),
                request_id,
                kind,
                ffi::Slice::new(bytes),
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))
    }

    pub fn cancel(&mut self) -> Result<(), Error> {
        check(
            unsafe { (self.program.engine.library.api.cancel)(self.handle.get()) },
            None,
        )
    }
}

impl Drop for Instance<'_> {
    fn drop(&mut self) {
        unsafe { (self.program.engine.library.api.destroy_instance)(self.handle.get()) };
    }
}
