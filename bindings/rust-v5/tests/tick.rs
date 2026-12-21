use brownie_embed::{
    tick::{Backend, Kind, Signature, Stop, TickPlan, TickResult::*, TickWorkspace},
    Error, Limits,
};

const ADD: &[u8] = b"rule f(x: i32, y: i32): i32 { return x + y }";
const SUB: &[u8] = b"rule f(x: i32, y: i32): i32 { return x - y }";
const FAIL: &[u8] = b"rule f(x: i32, y: i32): i32 { fail Blocked }";
const SIG: Signature<'static> = Signature {
    rule: "f",
    output: Kind::I32,
    inputs: &[("x", Kind::I32), ("y", Kind::I32)],
};
const LIMITS: Limits = Limits {
    fuel: 10,
    deadline_ms: 1000,
    input_bytes: 16,
};

fn row(x: i64, y: i64) -> [u8; 16] {
    let mut bytes = [0; 16];
    bytes[..8].copy_from_slice(&x.to_le_bytes());
    bytes[8..].copy_from_slice(&y.to_le_bytes());
    bytes
}

// Run in one test on one thread, including for the reference library.
#[test]
fn atomic_ticks() -> Result<(), Error> {
    assert!(matches!(TickWorkspace::new(0, 1), Err(Error::Host(1))));
    assert!(matches!(TickWorkspace::new(4097, 1), Err(Error::Host(2))));
    assert!(matches!(
        TickWorkspace::new(1, usize::MAX),
        Err(Error::Host(2))
    ));
    let mut modern = TickWorkspace::new(3, 48)?;
    assert_eq!(modern.backend(), Backend::Workspace);
    let mut legacy = TickWorkspace::legacy(3, 48)?;
    assert_eq!(legacy.backend(), Backend::Legacy);
    for w in [&mut modern, &mut legacy] {
        let mut plan = TickPlan::prepare(ADD, SIG, LIMITS)?;
        let fail = TickPlan::prepare(FAIL, SIG, LIMITS)?;
        assert!(matches!(w.begin().run(15), Err(Error::Host(1))));
        let mut tick = w.begin();
        assert!(matches!(tick.push(&plan, &[0; 49], 8), Err(Error::Host(2))));
        let mut input = row(10, -3);
        tick.push(&plan, &input, 8)?;
        input.fill(0);
        tick.push(&plan, &row(1, 2), 5)?;
        tick.push(&plan, &row(0, -2), 100)?;
        assert!(matches!(tick.push(&plan, &[], 0), Err(Error::Host(2))));
        let Committed { events, spent: 15 } = tick.run(15)? else {
            panic!("expected commit")
        };
        assert_eq!(
            events
                .iter()
                .map(|e| (e.bits as i64, e.fuel_used))
                .collect::<Vec<_>>(),
            [(7, 5), (3, 5), (-2, 5)]
        );
        let mut tick = w.begin();
        for _ in 0..3 {
            tick.push(&plan, &row(1, 2), 5)?;
        }
        assert!(matches!(
            tick.run(14)?,
            Stopped {
                index: 2,
                spent: 10,
                cause: Stop::Deferred,
                unknown: false
            }
        ));
        let mut tick = w.begin();
        tick.push(&plan, &row(1, 2), 4)?;
        assert!(matches!(
            tick.run(15)?,
            Stopped {
                index: 0,
                spent: 0,
                cause: Stop::Deferred,
                unknown: false
            }
        ));
        for (p, x, code, reason) in [
            (&plan, i64::from(i32::MAX), 6, ""),
            (&fail, 1, 40, "Blocked"),
        ] {
            let mut tick = w.begin();
            tick.push(&plan, &row(1, 2), 5)?;
            tick.push(p, &row(x, 1), 5)?;
            tick.push(&plan, &row(1, 2), 5)?;
            let Stopped {
                index: 1,
                spent: 9,
                cause: Stop::Guest(e),
                unknown: false,
            } = tick.run(15)?
            else {
                panic!("guest")
            };
            assert_eq!(
                (e.error, e.fuel_used, e.reason),
                (code, 4, reason.as_bytes())
            );
            assert_eq!(e.outcome, if code == 6 { 2 } else { 1 });
        }
        let mut tick = w.begin();
        tick.push(&plan, &row(1, 2), 5)?;
        tick.push(&plan, &row(1 << 32, 1), 5)?;
        assert!(matches!(
            tick.run(15)?,
            Stopped {
                index: 1,
                spent: 5,
                cause: Stop::Host(1),
                unknown: true
            }
        ));
        let mut tick = w.begin();
        tick.push(&plan, &row(10, -3), 5)?;
        assert!(matches!(
            plan.replace(b"rule", SIG, LIMITS),
            Err(Error::Compile(_))
        ));
        assert!(matches!(
            plan.replace(SUB, SIG, Limits { fuel: 4, ..LIMITS }),
            Err(Error::Host(4))
        ));
        let Committed { events, .. } = tick.run(5)? else {
            panic!("lost previous approval")
        };
        assert_eq!(events.iter().next().unwrap().bits, 7);
        let mut tick = w.begin();
        tick.push(&plan, &row(10, -3), 5)?;
        plan.replace(SUB, SIG, LIMITS)?;
        assert!(matches!(
            tick.run(5)?,
            Stopped {
                index: 0,
                spent: 0,
                cause: Stop::Host(4),
                unknown: false
            }
        ));
        let mut tick = w.begin();
        tick.push(&plan, &row(10, -3), 5)?;
        tick.push(&fail, &row(1, 0), 5)?;
        drop(fail);
        assert!(matches!(
            tick.run(10)?,
            Stopped {
                index: 1,
                spent: 5,
                cause: Stop::Host(4),
                unknown: false
            }
        ));
        let mut tick = w.begin();
        tick.push(&plan, &row(10, -3), 5)?;
        let Committed { events, spent: 5 } = tick.run(5)? else {
            panic!("replacement")
        };
        assert_eq!(events.iter().next().unwrap().bits, 13);
    }
    Ok(())
}
