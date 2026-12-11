use std::num::NonZeroU64;

use crate::{check, ffi, present_handle, source_rows, Engine, Error, Program, Source};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CatalogLimits {
    pub source_files: u32,
    pub file_bytes: u32,
    pub json_bytes: u32,
}

/// The checked revision 1 catalog project table for a specific Engine.
pub struct CatalogCompiler<'engine> {
    engine: &'engine Engine<'engine>,
    api: ffi::CatalogApi,
    limits: CatalogLimits,
}

impl<'engine> CatalogCompiler<'engine> {
    pub(crate) fn checked(
        engine: &'engine Engine<'engine>,
        table: ffi::RawCatalogApi,
    ) -> Result<Self, Error> {
        let (Some(begin), Some(step), Some(cancel)) = (table.begin, table.step, table.cancel)
        else {
            return Err(Error::InvalidAbi);
        };
        if table.struct_size != ffi::struct_size::<ffi::RawCatalogApi>()
            || table.revision != 1
            || table.reserved != 0
            || table.max_source_files == 0
            || table.max_file_bytes == 0
            || table.max_json_bytes == 0
        {
            return Err(Error::InvalidAbi);
        }
        Ok(Self {
            engine,
            api: ffi::CatalogApi {
                begin,
                step,
                cancel,
            },
            limits: CatalogLimits {
                source_files: table.max_source_files,
                file_bytes: table.max_file_bytes,
                json_bytes: table.max_json_bytes,
            },
        })
    }

    pub fn limits(&self) -> CatalogLimits {
        self.limits
    }

    /// Begin a candidate using explicit run authority. The SDK copies the
    /// supplied source and configuration. A pending session occupies the
    /// Engine's single compile slot while existing Instances can still run.
    pub fn begin(
        &self,
        sources: &[Source<'_>],
        catalog_json: &[u8],
        run_json: &[u8],
        module: &str,
        function: &str,
    ) -> Result<CompileSession<'engine>, Error> {
        let (rows, count) = source_rows(sources, self.limits.source_files)?;
        let mut token = 0;
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.api.begin)(
                self.engine.handle.get(),
                rows.as_ptr(),
                count,
                ffi::Slice::new(catalog_json),
                ffi::Slice::new(run_json),
                ffi::Slice::new(module.as_bytes()),
                ffi::Slice::new(function.as_bytes()),
                &mut token,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        Ok(CompileSession {
            engine: self.engine,
            api: self.api,
            token: Some(present_handle(token)?),
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub enum CompilePhase {
    Index,
    Bind,
    Lower,
    Verify,
    Publish,
    Unknown(u32),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CompileWork {
    pub phase: CompilePhase,
    pub compile_fuel_limit: u64,
    pub compile_fuel_used: u64,
}

/// A pending batch or a published Program. Catalog sessions use the default work type.
pub enum CompileProgress<'engine, W = CompileWork> {
    Pending {
        batches: u64,
        work: W,
    },
    Ready {
        batches: u64,
        work: W,
        program: Program<'engine>,
    },
}

/// A staged candidate. Dropping a pending session cancels it on the same thread.
pub struct CompileSession<'engine> {
    engine: &'engine Engine<'engine>,
    api: ffi::CatalogApi,
    token: Option<NonZeroU64>,
}

impl<'engine> CompileSession<'engine> {
    /// Advance one catalog-compile stage. A successful publication transfers
    /// one Program. A terminal compile failure releases the native candidate.
    pub fn step(&mut self) -> Result<CompileProgress<'engine>, Error> {
        let token = self.token.ok_or(Error::CompileSessionFinished)?;
        let mut progress = ffi::CompileProgress {
            struct_size: ffi::struct_size::<ffi::CompileProgress>(),
            ..Default::default()
        };
        let mut measured = ffi::CompileWork {
            struct_size: ffi::struct_size::<ffi::CompileWork>(),
            ..Default::default()
        };
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.api.step)(
                self.engine.handle.get(),
                token.get(),
                &mut progress,
                &mut measured,
                &mut diagnostic,
            )
        };
        // The C API writes a terminal kind only when it consumes the token.
        if matches!(progress.kind, 2 | 3) {
            self.token = None;
        }
        check(status, Some(&diagnostic))?;
        let work = CompileWork {
            phase: match measured.phase {
                1 => CompilePhase::Index,
                2 => CompilePhase::Bind,
                3 => CompilePhase::Lower,
                4 => CompilePhase::Verify,
                5 => CompilePhase::Publish,
                other => CompilePhase::Unknown(other),
            },
            compile_fuel_limit: measured.compile_fuel_limit,
            compile_fuel_used: measured.compile_fuel_used,
        };
        match progress.kind {
            1 if progress.program == 0 => Ok(CompileProgress::Pending {
                batches: progress.batches,
                work,
            }),
            2 => Ok(CompileProgress::Ready {
                batches: progress.batches,
                work,
                program: Program {
                    engine: self.engine,
                    handle: present_handle(progress.program)?,
                },
            }),
            _ => Err(Error::InvalidResponse("unknown compile progress")),
        }
    }

    /// Cancel the candidate. Completed and previously cancelled sessions are idle.
    pub fn cancel(&mut self) -> Result<(), Error> {
        if let Some(token) = self.token {
            check(
                unsafe { (self.api.cancel)(self.engine.handle.get(), token.get()) },
                None,
            )?;
            self.token = None;
        }
        Ok(())
    }
}

impl Drop for CompileSession<'_> {
    fn drop(&mut self) {
        let _ = self.cancel();
    }
}
