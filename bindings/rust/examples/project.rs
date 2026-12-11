//! Keep serving a compiled rule between steps of a replacement.
use brownie_embed::{Error, EventKind, Library, Program, ProjectPhase, ProjectProgress, Source};
use std::{fs, num::NonZeroU32, path::Path};

const ORIGINAL: &str = "module main;pub fn i32 main(ref u8[] data){return data[0] as i32;}";
const REPLACEMENT: &str =
    "module main;import lib as rule;pub fn i32 main(ref u8[] data){return rule::value();}";
const HELPER: &str = "module lib;pub fn i32 value(){return 88;}";

fn serve(program: &Program<'_>, run: &[u8], expected: i32) -> Result<(), Error> {
    let mut instance = program.instantiate(&[77], run)?;
    for _ in 0..4096 {
        let event = instance.step(NonZeroU32::new(64).unwrap())?;
        if event.kind == EventKind::Yield {
            continue;
        }
        assert_eq!(
            event.kind,
            EventKind::Done {
                value: expected,
                output: vec![]
            }
        );
        return Ok(());
    }
    panic!("rule did not finish");
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let [path, fixtures] = args.as_slice() else {
        return Err("usage: project LIBRARY SDK_EXAMPLES_DIRECTORY".into());
    };
    let fixtures = Path::new(fixtures);
    // Load only a trusted native SDK chosen by the host.
    let library = unsafe { Library::load(path) }?;
    let engine = library.engine(&fs::read(fixtures.join("policy-staged.json"))?)?;
    let run = fs::read(fixtures.join("run-staged.json"))?;
    let active = engine.compile(&[Source::new("main", ORIGINAL)])?;
    let Some(compiler) = engine.project_compiler()? else {
        serve(&active, &run, 77)?;
        println!("PASS project v3: extension absent, original 77");
        return Ok(());
    };

    let rows = [Source::new("main", REPLACEMENT), Source::new("lib", HELPER)];
    let limits = compiler.limits();
    assert_eq!(
        (limits.source_files, limits.file_bytes, limits.source_bytes),
        (16, 4096, 16384)
    );
    assert!(matches!(
        compiler.begin(&[rows[0]; 17], "main", "main"),
        Err(Error::TooManySources)
    ));
    let mut cancelled = compiler.begin(&rows, "main", "main")?;
    assert!(matches!(cancelled.step()?, ProjectProgress::Pending { .. }));
    assert_eq!(cancelled.cancel()?.unwrap().phase, ProjectPhase::Cleanup);
    assert!(cancelled.cancel()?.is_none());
    assert!(matches!(
        cancelled.step(),
        Err(Error::CompileSessionFinished)
    ));

    let abandoned = compiler.begin(&rows, "main", "main")?;
    assert!(matches!(
        compiler.begin(&rows, "main", "main"),
        Err(Error::Native { status: 3, .. })
    ));
    drop(abandoned);

    let broken = Source::new(
        "lib",
        "module lib;pub fn i32 value(){while(false){}return 88;}",
    );
    let mut rejected = compiler.begin(&[rows[0], broken], "main", "main")?;
    assert!(matches!(rejected.step()?, ProjectProgress::Pending { .. }));
    match rejected.step() {
        Err(Error::Native {
            status: 5,
            diagnostic: Some(d),
        }) => assert_eq!(d.source_index, Some(1)),
        _ => panic!("expected a deferred diagnostic for lib"),
    }
    assert!(matches!(
        rejected.step(),
        Err(Error::CompileSessionFinished)
    ));

    let mut session = {
        let text = REPLACEMENT.to_owned();
        compiler.begin(&[Source::new("main", &text), rows[1]], "main", "main")?
    };
    let mut served = false;
    let mut previous = 0;
    for _ in 0..16384 {
        match session.step()? {
            ProjectProgress::Pending { batches, work } => {
                assert!(batches >= previous);
                previous = batches;
                if !served {
                    assert_eq!(work.phase, ProjectPhase::Eligibility);
                    serve(&active, &run, 77)?;
                    served = true;
                }
            }
            ProjectProgress::Ready { program, work, .. } => {
                assert!(served);
                assert_eq!(work.phase, ProjectPhase::Publish);
                assert!(matches!(session.step(), Err(Error::CompileSessionFinished)));
                drop(session);
                serve(&program, &run, 88)?;
                serve(&active, &run, 77)?;
                println!("PASS project v3: 77 during compile, 88 after publish, cancellation, diagnostic");
                return Ok(());
            }
        }
    }
    Err("candidate did not finish".into())
}
