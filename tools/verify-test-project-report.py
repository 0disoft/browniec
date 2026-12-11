"""Verify both project batch report formats on the native CLI."""

import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


contract = import_module("check-cli-contract")
SCHEMA = "browniec.test-project-report/v2"


def read_report(exe, args, flags, exit_code, *, report="--report-json-v2", stdin=None):
    result = contract.invoke(exe, [*args, *flags, report], exit_code, input_bytes=stdin)
    assert not result.stderr and result.stdout.endswith(b"\n"), result
    return [json.loads(line) for line in result.stdout.splitlines()]


def row(number, stage="pass", exit_code=0, error=None, location=None, **extra):
    return dict(schema=SCHEMA, row=number, stage=stage, exit_code=exit_code, error=error, location=location, **extra)


def verify(exe, root, *, reuse=False, metrics=False):
    project = root / "report-project"
    shutil.copytree(contract.CONFIGURED, project)
    manifest, policy, run = (project / name for name in ("project.json", "policy.json", "run.json"))
    source = project / "app.brc"
    program = (b"module app; pub fn i32 transform(ref u8[] data){"
               b"output::emit(ref data); return 77/(data[0] as i32);}")
    source.write_bytes(program)
    limits = json.loads(policy.read_bytes())
    limits["worker"].update(startup_ms=8000, io_idle_ms=3000, shutdown_grace_ms=1000, session_ms=15000)
    policy.write_text(json.dumps(limits), encoding="utf-8")
    cases = project / "cases.tsv"
    data = project / "nonempty.bin"
    data.write_bytes(b"A\x00\xff")
    full = project / "full-row.bin"
    full.write_bytes(b"A" + bytes(range(255, -1, -1)) * 15 + b"\x00" * 255)
    empty = project / "empty.bin"
    empty.write_bytes(b"")
    args = ["test-project", manifest, cases, "--policy", policy, "--run", run]
    modes = ([], ["--isolated"])
    if reuse:
        modes += (["--isolated", "--reuse-worker"],)
    observed = {"return_i32": 1, "error": None}
    trap = {"return_i32": None, "error": "bounds"}
    cases.write_text(f"file:{full}\treturn\t1\t{full.read_bytes().hex()}\nfile:{empty}\terror\tbounds\n"
                     "stdin\treturn\t1\t4100ff\n",
                     encoding="utf-8")
    success = [row(1, observed=observed), row(2, observed=trap), row(3, observed=observed),
               dict(schema=SCHEMA, passed=3)]
    for mode in modes:
        assert read_report(exe, args, mode, 0, stdin=data.read_bytes()) == success
        text = contract.invoke(exe, [*args, *mode], 0, input_bytes=data.read_bytes())
        assert not text.stdout and text.stderr == b"test-project: 3 cases passed\n", text
    if metrics:
        for mode, mode_name, count in ((modes[1], "per_row", 3), (modes[-1], "reused", 1)):
            require_metrics(exe, args, mode, mode_name, 0, success, count, count, stdin=data.read_bytes())
        require_timings(exe, args, modes[-1], 0, success, stdin=data.read_bytes())
        original_cases = cases.read_bytes()
        oversized = project / "oversized.bin"
        oversized.write_bytes(bytes(4097))
        cases.write_text(f"file:{oversized}\treturn\t1\n", encoding="utf-8")
        require_timings(exe, args, modes[-1], 5, [row(1, "input", 5, "input_limit")], stage="input")
        cases.write_bytes(original_cases)
        for invalid_options in (["--batch-timings", "--isolated", "--report-json-v2"],
                                [*modes[-1], "--report-json-v2", "--batch-metrics", "--batch-timings"],
                                [*modes[-1], "--report-json-v2", "--batch-timings", "--batch-timings"],
                                ["--batch-metrics", "--report-json-v2"],
                                ["--batch-metrics", "--isolated"],
                                ["--batch-metrics", "--isolated", "--report-json"],
                                ["--batch-metrics", "--isolated", "--report-json-v2", "--batch-metrics"]):
            assert not contract.invoke(exe, [*args, *invalid_options], 2).stdout
    legacy_schema = "browniec.test-project-report/v1"
    legacy = [row(i) | {"schema": legacy_schema} for i in range(1, 4)] + [
        dict(schema=legacy_schema, passed=3)]
    for mode in modes[1:]:
        assert read_report(exe, args, mode, 0, report="--report-json", stdin=data.read_bytes()) == legacy
    for flags in (["--report-json"], ["--isolated", "--report-json", "--report-json-v2"],
                  ["--report-json-v2", "--report-json-v2"]):
        invalid = contract.invoke(exe, [*args, *flags], 2)
        assert not invalid.stdout and invalid.stderr, invalid

    cases.write_text(f"file:{data}\treturn\t1\t4100ff\nfile:{data}\treturn\t1\t4110ff\n"
                     "file:must-not-open.bin\treturn\t1\n", encoding="utf-8")
    difference = [row(1, observed=observed), row(2, "output", 1, "output_mismatch", output_byte=1, observed=observed)]
    for mode in modes:
        assert read_report(exe, args, mode, 1) == difference
    for mode in modes[1:]:
        assert read_report(exe, args, mode, 1, report="--report-json") == [
            row(1) | {"schema": legacy_schema},
            row(2, "output", 1, "output_mismatch", output_byte=1) | {"schema": legacy_schema},
        ]
    if metrics:
        require_metrics(exe, args, modes[1], "per_row", 1, difference, 2, 2, "output")
        require_metrics(exe, args, modes[-1], "reused", 1, difference, 1, 1, "output")
    cases.write_text(f"file:{data}\treturn\t2\n", encoding="utf-8")
    for mode in modes:
        assert read_report(exe, args, mode, 1) == [row(1, "result", 1, "result_mismatch", observed=observed)]

    cases.write_text(f"file:{empty}\treturn\t1\n", encoding="utf-8")
    invocation = [*contract.configured_arguments(project), "--input", empty]
    trap_location = contract.check_json(exe, invocation, 5, version=2, profile="brownie.m2-reference/1")["location"]
    location = dict(source_index=0, start=trap_location["offset"], end=trap_location["end_offset"])
    for mode in modes:
        assert read_report(exe, args, mode, 1) == [row(1, "run", 1, "bounds", location, observed=trap)]

    broken = program.replace(b"77/(data[0] as i32)", b"missing")
    broken_offset = broken.index(b"missing")
    source.write_bytes(broken)
    for mode in modes:
        result, = read_report(exe, args, mode, 3)
        assert result["schema"] == SCHEMA and result["row"] == (1 if mode else None), result
        assert result["stage"] == "compile" and result["error"] == "type", result
        assert result["location"]["source_index"] == 0 and result["location"]["start"] == broken_offset, result
    legacy_compile = [read_report(exe, args, mode, 3, report="--report-json") for mode in modes[1:]]
    assert legacy_compile == [legacy_compile[0]] * (len(modes) - 1)
    prior, = legacy_compile[0]
    assert prior["schema"] == legacy_schema and prior["row"] == 1 and prior["stage"] == "compile", prior
    assert prior["error"] == "type" and prior["location"]["start"] == broken_offset, prior
    if metrics:
        for mode, mode_name in ((modes[1], "per_row"), (modes[-1], "reused")):
            baseline = read_report(exe, args, mode, 3)
            require_metrics(exe, args, mode, mode_name, 3, baseline, 1, 1, "compile")
    source.write_bytes(program)

    settings = json.loads(run.read_bytes())
    run.write_text(json.dumps(settings | {"grants": []}), encoding="utf-8")
    for mode in modes:
        result, = read_report(exe, args, mode, 4)
        assert result["schema"] == SCHEMA and result["row"] is None, result
        assert result["stage"] in ("prepare", "compile") and result["error"] == "unavailable", result

    _, replay = contract.make_host_project(root / "report-replay", bounded_transport=True)
    replay_policy = replay[replay.index("--policy") + 1]
    replay_limits = json.loads(replay_policy.read_bytes())
    replay_limits["worker"].update(startup_ms=8000, io_idle_ms=3000, shutdown_grace_ms=1000, session_ms=15000)
    replay_policy.write_text(json.dumps(replay_limits), encoding="utf-8")
    replay_cases = project / "replay.json"
    replay_cases.write_text(json.dumps({"schema": "brownie.test-project/2", "cases": [
        {"input": "none", "expect_return": 77, "host_replies": str(replay[-1])},
        {"input": "none", "expect_return": 77, "host_replies": str(root / "absent-fixture.json")},
    ]}), encoding="utf-8")
    replay_args = ["test-project", replay[2], replay_cases, *replay[3:-2], "--cases-v2"]
    for mode in modes:
        assert read_report(exe, replay_args, mode, 7) == [
            row(1, observed={"return_i32": 77, "error": None}), row(2, "fixture", 7, "input_io")]
        text = contract.invoke(exe, [*replay_args, *mode], 7)
        assert not text.stdout and text.stderr == b"test-project: row 2: browniec: input_io\n", text
    if metrics:
        baseline = read_report(exe, replay_args, modes[-1], 7)
        for mode, mode_name in ((modes[1], "per_row"), (modes[-1], "reused")):
            require_metrics(exe, replay_args, mode, mode_name, 7, baseline, 1, 1, "fixture")
        print("PASS opt-in isolated batch metrics, report parity and stage-specific failure counts")
    if reuse:
        for flags in (["--reuse-worker"], ["--isolated", "--reuse-worker", "--reuse-worker"]):
            invalid = contract.invoke(exe, [*args, *flags], 2)
            assert not invalid.stdout and invalid.stderr
        alternative = replay_cases.with_name("alternate-replies.json")
        alternate_table = json.loads(replay[-1].read_bytes())
        alternate_table["replies"][0]["reply_hex"] = "030000000400000035000000"
        alternative.write_text(json.dumps(alternate_table), encoding="utf-8")
        replay_cases.write_text(json.dumps({"schema": "brownie.test-project/2", "cases": [
            {"input": "none", "expect_return": 77, "host_replies": str(replay[-1])},
            {"input": "none", "expect_return": 88, "host_replies": str(alternative)},
            {"input": "none", "expect_return": 77},
        ]}), encoding="utf-8")
        replay_with_fallback = [*replay_args, "--host-replies", replay[-1]]
        expected = [
            row(i, observed={"return_i32": value, "error": None})
            for i, value in enumerate((77, 88, 77), 1)
        ] + [dict(schema=SCHEMA, passed=3)]
        for mode in modes[1:]:
            assert read_report(exe, replay_with_fallback, mode, 0) == expected
        verify_reused_cancellation(exe, args, source, data, cases, policy, run, limits, settings)
    print("PASS test-project v2 report parity, observed values, source locations, authority, fail-fast and legacy modes")


def require_timings(exe, args, mode, status, expected, *, stage=None, stdin=None):
    result = contract.invoke(exe, [*args, *mode, "--report-json-v2", "--batch-timings"], status, input_bytes=stdin)
    assert [json.loads(line) for line in result.stdout.splitlines()] == expected, result
    report = json.loads(result.stderr)
    for key in ("start_pack_ticks", "startup_compile_ticks", "input_pack_ticks", "row_roundtrip_ticks"):
        value = report.pop(key)
        assert type(value) is int and value >= 0, result
        if stage == "input" and key in ("input_pack_ticks", "row_roundtrip_ticks"):
            assert value == 0, result
    assert report == {"schema": "browniec.test-project-batch-timings/v1", "mode": "reused",
                      "worker_starts": 1, "compiles_observed": 1, "failure_stage": stage}, result


def require_metrics(exe, args, mode, mode_name, exit_code, report, starts, compiles, stage=None, *, stdin=None):
    result = contract.invoke(exe, [*args, *mode, "--report-json-v2", "--batch-metrics"], exit_code,
                             input_bytes=stdin)
    assert [json.loads(line) for line in result.stdout.splitlines()] == report, result
    assert json.loads(result.stderr) == {
        "schema": "browniec.test-project-batch-metrics/v1",
        "mode": mode_name,
        "worker_starts": starts,
        "compiles_observed": compiles,
        "failure_stage": stage,
    }, result


def verify_reused_cancellation(exe, args, source, data, cases, policy, run, limits, settings):
    source.write_bytes(b"module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);"
                       b"var i32 i=0;while(i<100000000){i+=1;}return 77;}")
    cases.write_text(f"file:{data}\treturn\t77\nfile:must-not-open.bin\treturn\t77\n", encoding="utf-8")
    limits["run"]["fuel"] = settings["limits"]["fuel"] = 16_000_000
    policy.write_text(json.dumps(limits), encoding="utf-8")
    run.write_text(json.dumps(settings), encoding="utf-8")
    command = [exe, *args, "--isolated", "--reuse-worker"]
    if os.name == "nt":
        code = ('import runpy,sys; runpy.run_path(sys.argv[1])["check_interrupted_worker"]('
                'sys.argv[2:],batch_error="cancelled")')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, "-B", "-c", code, contract.__file__, *map(str, command)],
                       startupinfo=startup, creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=15)
    else:
        contract.check_interrupted_worker(command, batch_error="cancelled")
    settings["limits"]["deadline_ms"] = 1
    run.write_text(json.dumps(settings), encoding="utf-8")
    contract.check_interrupted_worker(command, batch_error="deadline", cancel=False)
    print("PASS reused worker cancellation and deadline reap the child before returning")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--reuse-worker", action="store_true")
    parser.add_argument("--batch-metrics", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="browniec-test-report-") as temporary:
        verify(args.exe.resolve(strict=True), Path(temporary), reuse=args.reuse_worker or args.batch_metrics, metrics=args.batch_metrics)


if __name__ == "__main__":
    main()
