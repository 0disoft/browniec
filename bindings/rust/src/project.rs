use std::num::NonZeroU64;

use crate::{
    check, ffi, present_handle, source_rows, CompileProgress, Engine, Error, Program, Source,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProjectLimits {
    pub source_bytes: u32,
    pub source_files: u32,
    pub file_bytes: u32,
}

/// Checked revision 3 entry points bound to one Engine.
pub struct ProjectCompiler<'engine> {
    engine: &'engine Engine<'engine>,
    limits: ProjectLimits,
    begin: ffi::ProjectBegin,
    step: ffi::ProjectStep,
    cancel: ffi::ProjectCancel,
}

impl<'engine> ProjectCompiler<'engine> {
    pub(crate) fn checked(
        engine: &'engine Engine<'engine>,
        table: ffi::RawProjectApi,
    ) -> Result<Self, Error> {
        let (Some(begin), Some(step), Some(cancel)) = (table.begin, table.step, table.cancel)
        else {
            return Err(Error::InvalidAbi);
        };
        if table.struct_size != ffi::struct_size::<ffi::RawProjectApi>()
            || table.revision != ffi::PROJECT_REVISION
            || table.reserved != 0
            || table.max_source_files == 0
            || table.max_file_bytes == 0
            || table.max_source_bytes == 0
        {
            return Err(Error::InvalidAbi);
        }
        Ok(Self {
            engine,
            begin,
            step,
            cancel,
            limits: ProjectLimits {
                source_bytes: table.max_source_bytes,
                source_files: table.max_source_files,
                file_bytes: table.max_file_bytes,
            },
        })
    }

    /// The Engine policy can further restrict these SDK ceilings.
    pub fn limits(&self) -> ProjectLimits {
        self.limits
    }

    /// Begin a named byte-input project. The SDK copies the source and names
    /// before returning. Binding and compilation happen in subsequent steps.
    pub fn begin(
        &self,
        sources: &[Source<'_>],
        module: &str,
        function: &str,
    ) -> Result<ProjectSession<'engine>, Error> {
        let (rows, count) = source_rows(sources, self.limits.source_files)?;
        let mut token = 0;
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.begin)(
                self.engine.handle.get(),
                rows.as_ptr(),
                count,
                ffi::Slice::new(module.as_bytes()),
                ffi::Slice::new(function.as_bytes()),
                &mut token,
                &mut diagnostic,
            )
        };
        check(status, Some(&diagnostic))?;
        Ok(ProjectSession {
            engine: self.engine,
            step: self.step,
            cancel: self.cancel,
            token: Some(present_handle(token)?),
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[non_exhaustive]
pub enum ProjectPhase {
    Eligibility,
    Index,
    Imports,
    SourceNames,
    Entry,
    Lower,
    Initialize,
    Body,
    Verify,
    Image,
    Publish,
    Cleanup,
    Unknown(u32),
}

/// Preparation bounds and observed costs for one call. Heap and bridge
/// counters cover explicit SDK operations. Elapsed time can be unavailable (0).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProjectWork {
    pub phase: ProjectPhase,
    pub metadata_bound: u32,
    pub preparation_read_bytes_bound: u32,
    pub preparation_copy_bytes_bound: u32,
    pub heap_requests: u64,
    pub heap_requested_bytes: u64,
    pub heap_releases: u64,
    pub bridge_copied_bytes: u64,
    pub bridge_cleared_bytes: u64,
    pub elapsed_ns: u64,
}

impl ProjectWork {
    fn decode(raw: ffi::StepWork) -> Result<Self, Error> {
        if raw.struct_size != ffi::struct_size::<ffi::StepWork>()
            || raw.reserved != 0
            || raw.phase == 0
        {
            return Err(Error::InvalidResponse("invalid project work"));
        }
        Ok(Self {
            phase: match raw.phase {
                1 => ProjectPhase::Eligibility,
                2 => ProjectPhase::Index,
                3 => ProjectPhase::Imports,
                4 => ProjectPhase::SourceNames,
                5 => ProjectPhase::Entry,
                6 => ProjectPhase::Lower,
                7 => ProjectPhase::Initialize,
                8 => ProjectPhase::Body,
                9 => ProjectPhase::Verify,
                10 => ProjectPhase::Image,
                11 => ProjectPhase::Publish,
                12 => ProjectPhase::Cleanup,
                other => ProjectPhase::Unknown(other),
            },
            metadata_bound: raw.metadata_bound,
            preparation_read_bytes_bound: raw.preparation_read_bytes_bound,
            preparation_copy_bytes_bound: raw.preparation_copy_bytes_bound,
            heap_requests: raw.heap_requests,
            heap_requested_bytes: raw.heap_requested_bytes,
            heap_releases: raw.heap_releases,
            bridge_copied_bytes: raw.bridge_copied_bytes,
            bridge_cleared_bytes: raw.bridge_cleared_bytes,
            elapsed_ns: raw.elapsed_ns,
        })
    }
}

pub type ProjectProgress<'engine> = CompileProgress<'engine, ProjectWork>;

/// A single pending candidate. Drop cancels it on the Engine owner thread.
///
/// ```compile_fail
/// use brownie_embed::ProjectSession;
/// fn send(session: ProjectSession<'static>) {
///     std::thread::spawn(move || drop(session));
/// }
/// ```
///
/// ```compile_fail
/// use brownie_embed::{Library, ProjectSession, Source};
/// fn escape(library: &Library, policy: &[u8], rows: &[Source<'_>]) -> ProjectSession<'static> {
///     let engine = library.engine(policy).unwrap();
///     engine.project_compiler().unwrap().unwrap().begin(rows, "app", "solve").unwrap()
/// }
/// ```
#[must_use = "dropping a pending project session cancels compilation"]
pub struct ProjectSession<'engine> {
    engine: &'engine Engine<'engine>,
    step: ffi::ProjectStep,
    cancel: ffi::ProjectCancel,
    token: Option<NonZeroU64>,
}

impl<'engine> ProjectSession<'engine> {
    /// Advance once. Ready transfers one ordinary Program to the caller.
    pub fn step(&mut self) -> Result<ProjectProgress<'engine>, Error> {
        let token = self.token.ok_or(Error::CompileSessionFinished)?;
        let mut progress = ffi::CompileProgress {
            struct_size: ffi::struct_size::<ffi::CompileProgress>(),
            ..Default::default()
        };
        let mut work = ffi::StepWork::new();
        let mut diagnostic = ffi::Diagnostic::new();
        let status = unsafe {
            (self.step)(
                self.engine.handle.get(),
                token.get(),
                &mut progress,
                &mut work,
                &mut diagnostic,
            )
        };
        // Terminal failure consumes the token even when the SDK reports a
        // nonzero status. Preflight errors leave the token available.
        if matches!(progress.kind, 2 | 3) {
            self.token = None;
        }
        check(status, Some(&diagnostic))?;
        let batches = progress.batches;
        let program = match progress.kind {
            1 if progress.program == 0 => None,
            2 => Some(Program {
                engine: self.engine,
                handle: present_handle(progress.program)?,
            }),
            _ => return Err(Error::InvalidResponse("invalid project progress")),
        };
        // Own the transferred handle before validating the remaining outputs.
        if progress.struct_size != ffi::struct_size::<ffi::CompileProgress>() {
            return Err(Error::InvalidResponse("invalid project progress size"));
        }
        let work = ProjectWork::decode(work)?;
        Ok(match program {
            None => ProjectProgress::Pending { batches, work },
            Some(program) => ProjectProgress::Ready {
                batches,
                work,
                program,
            },
        })
    }

    /// Return cleanup measurements, or None if the session already finished.
    pub fn cancel(&mut self) -> Result<Option<ProjectWork>, Error> {
        let Some(token) = self.token else {
            return Ok(None);
        };
        let mut work = ffi::StepWork::new();
        check(
            unsafe { (self.cancel)(self.engine.handle.get(), token.get(), &mut work) },
            None,
        )?;
        self.token = None;
        let measured = ProjectWork::decode(work)?;
        if measured.phase != ProjectPhase::Cleanup {
            return Err(Error::InvalidResponse("invalid project cleanup phase"));
        }
        Ok(Some(measured))
    }
}

impl Drop for ProjectSession<'_> {
    fn drop(&mut self) {
        let _ = self.cancel();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_malformed_work() {
        for (struct_size, reserved) in [(0, 0), (72, 1)] {
            let raw = ffi::StepWork {
                struct_size,
                reserved,
                phase: 1,
                ..Default::default()
            };
            assert!(matches!(
                ProjectWork::decode(raw),
                Err(Error::InvalidResponse(_))
            ));
        }
    }

    #[test]
    fn project_layouts_and_work() {
        assert_eq!(ffi::struct_size::<ffi::RawProjectApi>(), 48);
        assert_eq!(ffi::struct_size::<ffi::CompileProgress>(), 24);
        assert_eq!(ffi::struct_size::<ffi::StepWork>(), 72);
        assert!(ProjectWork::decode(ffi::StepWork::new()).is_err());
        let mut raw = ffi::StepWork::new();
        raw.phase = 13;
        raw.heap_requested_bytes = u64::MAX;
        let work = ProjectWork::decode(raw).unwrap();
        assert_eq!(work.phase, ProjectPhase::Unknown(13));
        assert_eq!(work.heap_requested_bytes, u64::MAX);
    }
}
