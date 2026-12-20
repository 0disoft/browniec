use brownie_embed::{Approval, Error, Limits, Program, Route, ScalarRange};
use std::sync::Arc;
use std::thread;

#[test]
fn snapshots_and_constrained_rollback() -> Result<(), Error> {
    let a = Program::compile(b"rule add(n: index): index { for i in 0..n {}\nreturn n + 1 }")?;
    let b = Program::compile(b"rule add(n: index): index { return n + 2 }")?;
    let limits = Limits {
        fuel: 1000,
        deadline_ms: 5000,
        input_bytes: 8,
    };
    let grant = |generation| Approval {
        digest: a.descriptor().digest,
        generation,
        limits,
    };
    let initial = a.approve_ranges(
        &grant(1),
        &[ScalarRange {
            field: 0,
            minimum: 1,
            maximum: 8,
        }],
    )?;
    let candidate = b.approve(&Approval {
        digest: b.descriptor().digest,
        generation: 2,
        limits,
    })?;
    initial.enable_telemetry()?;
    let route = Arc::new(Route::create(&[(&initial, limits)])?);
    route.stage(1, &[(&candidate, limits)])?;
    let snapshot = route.acquire()?;
    let mut reader = snapshot.stream()?;
    let frame = [8, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0];
    let paused = reader.feed(&frame, false, 0).unwrap();
    assert_eq!(paused.consumed, frame.len());
    assert!(reader.events().is_empty());
    let other = Arc::clone(&route);
    thread::spawn(move || other.publish(1, 2)).join().unwrap()?;
    let row = 5u64.to_le_bytes();
    assert_eq!(snapshot.execute(&row)?.value(), Some(6));
    assert_eq!(initial.counters()?.returned, 1);
    drop(snapshot);
    assert_eq!(reader.feed(&[], false, 1).unwrap().produced, 1);
    assert_eq!(reader.events()[0].value(), Some(6));
    assert_eq!(initial.counters()?.returned, 2);
    assert_eq!(route.acquire()?.execute(&row)?.value(), Some(7));
    let info = route.inspect()?;
    assert_eq!(info.active.digests(), &[b.descriptor().digest]);
    assert_eq!(info.previous.generation, 1);
    assert!(matches!(
        route.rollback(2, &[grant(2)]),
        Err(Error::Host(4))
    ));
    route.rollback(2, &[grant(3)])?;
    let restored = route.acquire()?;
    restored.enable_stage_telemetry(0)?;
    assert!(matches!(
        restored.execute(&9u64.to_le_bytes()),
        Err(Error::Host(4))
    ));
    assert_eq!(restored.execute(&row)?.value(), Some(6));
    assert_eq!(restored.stage_counters(0)?.generation, 3);
    assert_eq!(restored.stage_counters(0)?.rejected, 1);
    let discarded = b.approve(&Approval {
        digest: b.descriptor().digest,
        generation: 4,
        limits,
    })?;
    route.stage(3, &[(&discarded, limits)])?;
    route.discard(4)?;
    assert!(matches!(
        route.stage(3, &[(&discarded, limits)]),
        Err(Error::Host(4))
    ));
    a.revoke(3)?;
    let stopped = reader.feed(&frame, true, 1).unwrap_err();
    assert!(matches!(stopped.error, Error::Host(5)));
    assert_eq!(stopped.progress.index, 1);
    assert!(reader.events().is_empty());
    assert!(matches!(route.acquire(), Err(Error::Host(5))));
    assert_eq!(route.inspect()?.active.revoked_mask, 1);
    Ok(())
}

#[test]
fn strict_layouts() -> Result<(), Error> {
    use brownie_embed::StageDecision;
    let a = Program::compile(b"layout A { n: u16le }\nrule size_of(p: bytes): i32 { return 1 }")?;
    let b = Program::compile(b"layout A { n: u16be }\nrule size_of(p: bytes): i32 { return 1 }")?;
    let changes = a.contract_changes(&b)?;
    assert!(changes.layouts && !changes.compatible());
    let limits = Limits {
        fuel: 1000,
        deadline_ms: 5000,
        input_bytes: 8,
    };
    let grant = |p: &Program, generation| Approval {
        digest: p.descriptor().digest,
        generation,
        limits,
    };
    let first = a.approve(&grant(&a, 1))?;
    let other = b.approve(&grant(&b, 2))?;
    let next = a.approve(&grant(&a, 2))?;
    let route = Route::create(&[(&first, limits)])?;
    assert_eq!(
        route.stage_strict(1, &[(&other, limits)])?,
        StageDecision::Incompatible(changes)
    );
    assert_eq!(route.inspect()?.latest, 1);
    let reduced = Limits {
        fuel: 900,
        ..limits
    };
    assert!(
        matches!(route.stage_strict(1, &[(&next, reduced)])?, StageDecision::Staged(c) if c.policy && c.compatible())
    );
    route.publish(1, 2)?;
    assert!(matches!(
        route.stage_strict(1, &[(&next, limits)]),
        Err(Error::Host(4))
    ));
    Ok(())
}

#[test]
fn pinned_comparison_and_explicit_publication() -> Result<(), Error> {
    let a = Program::compile(b"rule f(x: i64): i64 { return x }")?;
    let b = Program::compile(b"rule f(x: i64): i64 { if x < 0 { fail Negative }\nreturn x }")?;
    let limits = Limits {
        fuel: 100,
        deadline_ms: 5000,
        input_bytes: 8,
    };
    let plan = |p: &Program, generation| {
        p.approve(&Approval {
            digest: p.descriptor().digest,
            generation,
            limits,
        })
    };
    let first = plan(&a, 1)?;
    let next = plan(&b, 2)?;
    let create = || Route::create(&[(&first, limits)]);
    let route = create()?;
    assert!(matches!(route.shadow(1, 2), Err(Error::Host(4))));
    route.stage(1, &[(&next, limits)])?;
    let mut pair = route.shadow(1, 2)?;
    next.enable_telemetry()?;
    for (index, x) in [7i64, -1, 0].into_iter().enumerate() {
        pair.execute(&x.to_le_bytes(), |active| {
            assert_eq!(active.value(), Some(x as u64));
            assert_eq!(next.counters().unwrap().executions, index as u64);
            assert_eq!(route.inspect().unwrap().active.generation, 1);
            if x == 0 {
                0
            } else {
                10
            }
        })?;
    }
    assert_eq!(next.counters()?.executions, 2);
    assert!(matches!(
        pair.execute(&[], |_| panic!("invalid input delivered")),
        Err(Error::Host(1))
    ));
    let r = pair.report()?;
    assert_eq!((r.active, r.candidate), (1, 2));
    assert_eq!(
        (r.matched, r.different, r.incomparable, r.skipped),
        (1, 1, 1, 1)
    );
    assert_eq!((r.active_errors, r.failure_stage_changes), (1, 1));
    let unrelated = create()?;
    unrelated.stage(1, &[(&next, limits)])?;
    assert!(matches!(
        unrelated.publish_shadow(&pair),
        Err(Error::Host(4))
    ));
    route.publish_shadow(&pair)?;
    assert_eq!(route.inspect()?.active.generation, 2);
    assert!(matches!(route.publish_shadow(&pair), Err(Error::Host(4))));
    Ok(())
}
