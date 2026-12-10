use brownie_embed::{
    CompilePhase, CompileProgress, Error, EventKind, InputKind, Instance, Library, Reply, Source,
};
use std::fs;
use std::num::NonZeroU32;
use std::path::Path;

const OUTPUT_RULE: &str =
    "module main;pub fn i32 main(ref u8[] data){output::emit(ref data);return 77;}";
const HOST_RULE: &str =
    "module main;import host::example as api;pub fn i32 main(){return api::check(41)+35;}";
const BAD_RULE: &str = "module main;import host::example as api;pub fn i32 main(){return unknown;}";
const CATALOG: &[u8] = br#"{"schema":"brownie.catalog/1","imports":[{"id":0,"module":"host::example","symbol":"check","parameters":["i32"],"result":"Result<i32,u32>","effect":"read","capability":"host.example.check","adapter_revision":"v1"}]}"#;

fn next_event(instance: &mut Instance<'_>) -> Result<EventKind, Error> {
    let work = NonZeroU32::new(64).unwrap();
    for _ in 0..4096 {
        let event = instance.step(work)?;
        if event.kind != EventKind::Yield {
            return Ok(event.kind);
        }
    }
    panic!("rule did not reach an event");
}

fn bytes(library: &Library, fixtures: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let engine = library.engine(&fs::read(fixtures.join("policy-output.json"))?)?;
    let program = engine.compile(&[Source::new("main", OUTPUT_RULE)])?;
    let entry = program.entry("main", "main")?;
    assert_eq!(entry.input_kind, InputKind::Bytes);
    assert_eq!(
        entry.required_capabilities_json,
        br#"["brownie.output.emit"]"#
    );
    let run = fs::read(fixtures.join("run-output.json"))?;
    let mut input = [65, 0];
    let mut instance = program.instantiate(&input, &run)?;
    input[0] = 9;
    let completed = next_event(&mut instance)?;
    drop(instance);
    assert_eq!(
        completed,
        EventKind::Done {
            value: 77,
            output: vec![65, 0]
        }
    );
    let mut stopped = program.instantiate(&input, &run)?;
    stopped.cancel()?;
    assert!(
        matches!(next_event(&mut stopped)?, EventKind::Failed { diagnostic: Some(diagnostic), .. }
        if diagnostic.code == 33)
    );
    println!("PASS revision 2: 77, output 4100, cancellation");
    Ok(())
}

fn catalog(library: &Library, fixtures: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let engine = library.engine(&fs::read(fixtures.join("policy-host.json"))?)?;
    let Some(compiler) = engine.catalog_compiler()? else {
        println!("PASS catalog project: extension absent");
        return Ok(());
    };
    assert!(compiler.limits().source_files >= 2);
    let run = fs::read(fixtures.join("run-host.json"))?;
    let helper = Source::new("helper", "module helper;pub fn i32 value(){return 9;}");
    let rows = [Source::new("main", HOST_RULE), helper];
    let mut dropped = compiler.begin(&rows, CATALOG, &run, "main", "main")?;
    assert!(matches!(
        dropped.step()?,
        CompileProgress::Pending { batches: 1, .. }
    ));
    assert!(matches!(
        compiler.begin(&rows, CATALOG, &run, "main", "main"),
        Err(Error::Native { status: 3, .. })
    ));
    drop(dropped);
    let mut cancelled = compiler.begin(&rows, CATALOG, &run, "main", "main")?;
    cancelled.cancel()?;
    assert!(matches!(
        cancelled.step(),
        Err(Error::CompileSessionFinished)
    ));

    let mut invalid = compiler.begin(
        &[Source::new("main", BAD_RULE)],
        CATALOG,
        &run,
        "main",
        "main",
    )?;
    let mut diagnosed = false;
    for _ in 0..4096 {
        match invalid.step() {
            Ok(CompileProgress::Pending { .. }) => continue,
            Err(Error::Native {
                status: 4,
                diagnostic: Some(diagnostic),
            }) => {
                assert_eq!(diagnostic.source_index, Some(0));
                assert_eq!(
                    diagnostic.byte_start as usize,
                    BAD_RULE.find("unknown").unwrap()
                );
                assert!(diagnostic.byte_end > diagnostic.byte_start);
                diagnosed = true;
                break;
            }
            Err(error) => return Err(error.into()),
            Ok(CompileProgress::Ready { .. }) => panic!("invalid candidate published"),
        }
    }
    assert!(diagnosed);
    assert!(matches!(invalid.step(), Err(Error::CompileSessionFinished)));

    let mut compiling = {
        let text = HOST_RULE.to_owned();
        let catalog = CATALOG.to_owned();
        let compile_run = run.clone();
        compiler.begin(
            &[Source::new("main", &text), helper],
            &catalog,
            &compile_run,
            "main",
            "main",
        )?
    };
    let mut ready = None;
    for index in 1..=4096 {
        match compiling.step()? {
            CompileProgress::Pending { batches, work } => {
                assert_eq!(batches, index);
                assert!(work.compile_fuel_used <= work.compile_fuel_limit);
            }
            CompileProgress::Ready {
                batches,
                work,
                program,
            } => {
                assert_eq!(batches, index);
                assert_eq!(work.phase, CompilePhase::Publish);
                ready = Some(program);
                break;
            }
        }
    }
    let program = ready.expect("candidate did not finish");
    assert!(matches!(
        compiling.step(),
        Err(Error::CompileSessionFinished)
    ));
    drop(compiling);

    let mut instance = program.instantiate(&[], &run)?;
    let EventKind::HostRequest {
        request_id,
        import_id,
        payload,
    } = next_event(&mut instance)?
    else {
        panic!("missing host request");
    };
    assert_eq!(import_id, 0);
    assert_eq!(next_event(&mut instance)?, EventKind::Wait);
    assert_eq!(payload, [1, 0, 3, 0, 0, 0, 4, 0, 0, 0, 41, 0, 0, 0]);
    let typed_reply = [3, 0, 0, 0, 4, 0, 0, 0, 42, 0, 0, 0];
    assert!(matches!(
        instance.reply(0, Reply::Ok(&typed_reply)),
        Err(Error::Native { status: 1, .. })
    ));
    instance.reply(request_id, Reply::Ok(&typed_reply))?;
    assert_eq!(
        next_event(&mut instance)?,
        EventKind::Done {
            value: 77,
            output: vec![]
        }
    );
    println!(
        "PASS catalog project: 77, reply correlation, explicit and drop cancellation, diagnostic"
    );
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let [library, fixtures] = args.as_slice() else {
        return Err("usage: host LIBRARY SDK_EXAMPLES_DIRECTORY".into());
    };
    // Only load the trusted SDK file selected by the native host operator.
    let library = unsafe { Library::load(library) }?;
    bytes(&library, Path::new(fixtures))?;
    catalog(&library, Path::new(fixtures))
}
