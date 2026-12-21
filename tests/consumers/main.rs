// A downstream crate using the installed public binding and a packaged rule.
use brownie_embed::{
    tick::{Kind, Signature, Stop, TickPlan, TickResult, TickWorkspace},
    Error, Limits,
};

fn main() -> Result<(), Error> {
    let plan = TickPlan::prepare(
        include_bytes!("../native/examples/move_x_v1.brc"),
        Signature {
            rule: "move_x",
            output: Kind::I32,
            inputs: &[("x", Kind::I32), ("dx", Kind::I32)],
        },
        Limits {
            fuel: 5,
            deadline_ms: 1000,
            input_bytes: 16,
        },
    )?;
    let mut work = TickWorkspace::new(2, 32)?;
    let row = |x: i64, dx: i64| {
        let mut bytes = [0; 16];
        bytes[..8].copy_from_slice(&x.to_le_bytes());
        bytes[8..].copy_from_slice(&dx.to_le_bytes());
        bytes
    };
    let mut first = work.begin();
    first.push(&plan, &row(10, -3), 5)?;
    let TickResult::Committed { events, spent: 5 } = first.run(5)? else {
        panic!("expected one committed movement")
    };
    let events = events.iter().collect::<Vec<_>>();
    assert_eq!(events.len(), 1);
    assert_eq!((events[0].bits, events[0].fuel_used), (7, 5));

    let mut next = work.begin();
    next.push(&plan, &row(10, -3), 5)?;
    next.push(&plan, &row(i32::MAX.into(), 1), 5)?;
    let TickResult::Stopped {
        index: 1,
        cause: Stop::Guest(event),
        spent: 9,
        unknown: false,
    } = next.run(10)?
    else {
        panic!("expected an atomic stop")
    };
    assert_eq!((event.outcome, event.error, event.fuel_used), (2, 6, 4));
    println!("PASS external Rust crate");
    Ok(())
}
