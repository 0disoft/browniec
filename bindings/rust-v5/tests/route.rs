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
    let other = Arc::clone(&route);
    thread::spawn(move || other.publish(1, 2)).join().unwrap()?;
    let row = 5u64.to_le_bytes();
    assert_eq!(snapshot.execute(&row)?.value(), Some(6));
    assert_eq!(initial.counters()?.returned, 1);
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
    assert!(matches!(route.acquire(), Err(Error::Host(5))));
    assert_eq!(route.inspect()?.active.revoked_mask, 1);
    Ok(())
}
