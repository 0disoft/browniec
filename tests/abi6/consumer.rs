use brownie6::{Approval, Contract, Image, Outcome, Wire};
fn main() {
    let cfg = Contract::new(Wire::Cells, 8, Some((11, 22)), &[]).unwrap();
    let image = Image::compile(include_bytes!("../../examples/v4/access.brc"), &cfg).unwrap();
    let proof = image.inspect().unwrap();
    let grant = Approval::new(
        proof.digest,
        u64::MAX,
        proof.frame_fuel,
        proof.frame_fuel,
        proof.session_bytes,
        1,
        4,
        3000,
    );
    let plan = image.approve(&grant).unwrap();
    let mut buf = vec![0; proof.session_bytes.div_ceil(8) as usize];
    for (i, want) in [Outcome::Deny(22), Outcome::Allow(11), Outcome::NoMatch]
        .into_iter()
        .enumerate()
    {
        let mut session = plan.open(&mut buf).unwrap();
        let (rc, e, v) = session.step(&(i as u64).to_le_bytes(), true, false);
        assert_eq!((rc, e.progress, v), (0, 2, None));
        let (rc, e, v) = session.step(&[], false, true);
        assert_eq!((rc, e.generation, v), (0, u64::MAX, Some(want)));
    }
    image.revoke(u64::MAX).unwrap();
    assert!(plan.open(&mut buf).is_err());
    let length = brownie6::Length {
        width: 2,
        order: 2,
        unit_bytes: 1,
        includes_prefix: 0,
        minimum: 3,
        maximum: 30,
    };
    let frame = Image::compile_frame(
        include_bytes!("../../examples/v4/frame.brc"),
        length,
        None,
        None,
    )
    .unwrap();
    let proof = frame.inspect().unwrap();
    let grant = Approval::new(
        proof.digest,
        1,
        proof.frame_fuel,
        proof.frame_fuel,
        proof.session_bytes,
        1,
        2,
        3000,
    );
    let plan = frame.approve(&grant).unwrap();
    let mut buf = vec![0; proof.session_bytes.div_ceil(8) as usize];
    let mut session = plan.open(&mut buf).unwrap();
    assert_eq!(session.step(&[0], false, true).1.progress, 1);
    assert_eq!(
        session.step(&[3, 1, 1, 0], true, true).2,
        Some(Outcome::Value(2))
    );
    let source = include_bytes!("../../examples/v4/packet.brc");
    assert!(Image::compile_packet(source, u32::MAX, 6, None).is_err());
    let packet = Image::compile_packet(source, 3, 6, None).unwrap();
    let proof = packet.inspect().unwrap();
    let grant = Approval::new(
        proof.digest,
        1,
        proof.frame_fuel,
        proof.frame_fuel,
        proof.session_bytes,
        1,
        4,
        3000,
    );
    let plan = packet.approve(&grant).unwrap();
    let mut storage = vec![0; proof.session_bytes.div_ceil(8) as usize];
    let mut s = plan.open(&mut storage).unwrap();
    assert_eq!(s.step(&[0, 6, 2, 1, 1, 52], false, true).1.progress, 1);
    assert_eq!(s.step(&[18, 0], true, true).2, Some(Outcome::Value(4660)));
    let src = include_bytes!("../../examples/v4/frame.brc");
    let stream = Image::compile_stream(src, 3, 6, None).unwrap();
    let proof = stream.inspect().unwrap();
    let grant = Approval::new(
        proof.digest,
        7,
        proof.frame_fuel,
        proof.frame_fuel,
        proof.session_bytes,
        1,
        4,
        3000,
    );
    let plan = stream.approve(&grant).unwrap();
    let mut memory = vec![0; proof.session_bytes.div_ceil(8) as usize];
    let mut session = plan.open(&mut memory).unwrap();
    let mut first = [0, 11, 1, 1, 1, 17, 6, 0];
    let (rc, event, result) = session.step(&first, false, true);
    assert_eq!(
        (rc, event.progress, event.consumed, result),
        (0, 1, 8, None)
    );
    first.fill(255);
    let (rc, event, result) = session.step(&[1, 2, 3, 4, 5], true, false);
    assert_eq!(
        (rc, event.progress, event.consumed, result),
        (0, 2, 5, None)
    );
    assert_eq!(session.step(&[], false, true).2, Some(Outcome::Value(41)));
    println!("PASS Rust decision roundtrip and generation");
}
