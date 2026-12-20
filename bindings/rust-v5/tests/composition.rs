use brownie_embed::{
    Approval, Error, FrameError, Limits, Pipeline, Plan, Program, Stream, StreamState,
};

fn prepare(source: &[u8]) -> (Plan, Limits) {
    let p = Program::compile(source).unwrap();
    let limits = Limits {
        fuel: 1000,
        deadline_ms: 5000,
        input_bytes: 8,
    };
    let plan = p
        .approve(&Approval {
            digest: p.descriptor().digest,
            generation: 1,
            limits,
        })
        .unwrap();
    (plan, limits)
}

#[test]
fn chain_retains_stages_and_stops_on_guest_failure() {
    let (p, l) = prepare(b"rule inc(n: i64): i64 { return n + 1 }");
    let (q, _) = prepare(b"rule ratio(n: i64): i64 { return 6 / n }");
    let chain = Pipeline::open(&[(&p, l), (&q, l), (&p, l)]).unwrap();
    drop((p, q));
    let row = 1i64.to_le_bytes();
    assert_eq!(chain.execute(&row).unwrap().value(), Some(4));
    let results = chain
        .execute_batch(&[&(-1i64).to_le_bytes(), &row])
        .unwrap();
    assert_eq!(results[0].failed_stage(), Some(1));
    assert_eq!(results[0].value(), None);
    assert_eq!(results[0].stages()[1].error, 7);
    assert_eq!(results[1].value(), Some(4));
    let err = chain.execute_batch(&[&row, &[], &row]).unwrap_err();
    assert!(matches!(err.error, Error::Host(1)));
    assert_eq!(err.completed.len(), 1);
}
#[test]
fn resume_without_replay() {
    let (p, l) = prepare(b"rule total(x: bytes): i64 { return sum(i64,x) }");
    let mut stream = Stream::open(&p, &l).unwrap();
    let mut bad = Stream::open(&p, &l).unwrap();
    drop(p);
    assert_eq!(
        stream.feed(&[2, 0], false, 1).unwrap().state(),
        StreamState::NeedInput
    );
    let state = stream.feed(&[0, 0, 5, 6], true, 0).unwrap();
    assert_eq!(state.state(), StreamState::NeedOutput);
    assert_eq!(state.consumed, 4);
    assert_eq!(
        stream.feed(&[], true, 1).unwrap().state(),
        StreamState::Complete
    );
    assert_eq!(stream.events()[0].bits, 11);
    assert_eq!(stream.feed(&[], true, 1).unwrap().produced, 0);
    let err = bad
        .feed(&[1, 0, 0, 0, 99, 2, 0, 0, 0, 1], true, 2)
        .unwrap_err();
    assert_eq!(err.progress.frame_error(), Some(FrameError::ShortPayload));
    assert_eq!(err.progress.index, 1);
    assert_eq!(bad.events()[0].bits, 99);
}

#[test]
fn pipeline_stream_retains_byte_stage_and_reports_prefix() {
    let (sum, l) = prepare(b"rule total(x: bytes): i64 { return sum(i64,x) }");
    let (inc, _) = prepare(b"rule inc(n: i64): i64 { return n + 1 }");
    let mut reader = Pipeline::open(&[(&sum, l), (&inc, l)])
        .unwrap()
        .stream()
        .unwrap();
    drop((sum, inc));
    let error = reader
        .feed(&[2, 0, 0, 0, 5, 6, 3, 0, 0, 0, 1], true, 2)
        .unwrap_err();
    assert_eq!(error.progress.frame_error(), Some(FrameError::ShortPayload));
    assert_eq!(error.progress.produced, 1);
    assert_eq!(reader.events()[0].value(), Some(12));
    assert_eq!(reader.events()[0].stages().len(), 2);
}
