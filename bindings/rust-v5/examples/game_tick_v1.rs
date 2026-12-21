// All rules consume the same snapshot. Publish the next world only on commit.
use brownie_embed::{
    tick::{Kind, Signature, Stop, TickPlan, TickResult, TickWorkspace},
    Error, Limits,
};

const NAMES: [&str; 3] = ["move", "hurt", "cool"];

fn prepare(i: usize) -> Result<TickPlan, Error> {
    let name = NAMES[i];
    let op = if i == 0 { "+" } else { "-" };
    let source = format!("rule {name}(v: i32, d: i32): i32 {{ return v {op} d }}");
    TickPlan::prepare(
        source.as_bytes(),
        Signature {
            rule: name,
            output: Kind::I32,
            inputs: &[("v", Kind::I32), ("d", Kind::I32)],
        },
        Limits {
            fuel: 10,
            deadline_ms: 1000,
            input_bytes: 16,
        },
    )
}

fn tick(
    work: &mut TickWorkspace,
    plans: &[TickPlan; 3],
    state: &mut [i32; 3],
    delta: [i32; 3],
    fuel: u64,
) -> Result<(), Error> {
    let mut tick = work.begin();
    for i in 0..3 {
        let mut row = [0; 16];
        row[..8].copy_from_slice(&i64::from(state[i]).to_le_bytes());
        row[8..].copy_from_slice(&i64::from(delta[i]).to_le_bytes());
        tick.push(&plans[i], &row, 8)?;
    }
    let spent = match tick.run(fuel)? {
        TickResult::Committed { events, spent } => {
            let mut pending = [0; 3];
            for (slot, event) in pending.iter_mut().zip(events.iter()) {
                *slot = i32::try_from(event.bits as i64).map_err(|_| Error::Host(1))?;
            }
            *state = pending;
            print!("committed");
            spent
        }
        TickResult::Stopped {
            index,
            cause,
            spent,
            unknown,
        } => {
            print!("stopped rule={} ", NAMES[index]);
            match cause {
                Stop::Deferred => print!("budget"),
                Stop::Guest(e) if e.outcome == 1 => {
                    print!("fail={}", String::from_utf8_lossy(e.reason))
                }
                Stop::Guest(e) => print!("trap={}", e.error),
                Stop::Host(code) => print!("host={code} unknown={}", u8::from(unknown)),
            }
            spent
        }
    };
    println!(
        " spent={spent} x={} hp={} cooldown={}",
        state[0], state[1], state[2]
    );
    Ok(())
}

fn main() -> Result<(), Error> {
    let plans = [prepare(0)?, prepare(1)?, prepare(2)?];
    let mut work = TickWorkspace::new(3, 48)?;
    let mut state = [10, 100, 3];
    if std::env::args().nth(1).as_deref() == Some("--session") {
        use std::io::{stdin, stdout, Write};
        let mut probe = state;
        tick(&mut work, &plans, &mut probe, [-3, 20, 1], 15)?;
        if probe != [7, 80, 2] {
            return Err(Error::Host(1));
        }
        stdout().flush().map_err(|_| Error::Host(1))?;
        for line in stdin().lines() {
            if line.as_deref().ok() != Some("tick") {
                return Err(Error::Host(1));
            }
            tick(&mut work, &plans, &mut state, [-3, 20, 1], 15)?;
            stdout().flush().map_err(|_| Error::Host(1))?;
        }
        return Ok(());
    }
    tick(&mut work, &plans, &mut state, [-3, 20, 1], 15)?;
    tick(&mut work, &plans, &mut state, [-3, 20, 1], 14)?;
    tick(&mut work, &plans, &mut state, [-3, i32::MIN, 1], 15)?;
    assert_eq!(state, [7, 80, 2]);
    Ok(())
}
