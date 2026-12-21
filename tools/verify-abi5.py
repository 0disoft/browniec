"""Relocated Ubuntu AMD64 v3 SDK, native host and file contract checks."""

import argparse
import ctypes
import fcntl
import json
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

import jsonschema
from referencing import Registry, Resource
from verify_tick_fuel import fuel_baseline
from verify_tick_replay import verify_tick_replay

ROOT = Path(__file__).resolve().parents[1]


def exercise(sdk, work):
    def call(*args, reject=False):
        proc = subprocess.run(
            [sdk / "bin/brownie", *args],
            cwd=work,
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
        if reject:
            assert proc.returncode == 2 and "error:" in proc.stderr, (args, proc)
            return {}
        assert proc.returncode == 0, (args, proc.stderr)
        return json.loads(proc.stdout)

    def save(name, obj):
        (work / name).write_text(json.dumps(obj))

    paths = sdk / "schemas/v4"
    contract = call("limits", "--json")
    assert contract == json.loads((sdk / "spec/contract.json").read_bytes())
    assert contract["schema"] == "brownie.limits/1" and contract["abi"] == 5
    assert contract["cost_model"] == "brownie.fuel/4"
    assert contract["batch_rows"] == 4096
    assert contract["execution"] == {
        "fuel": 16000000,
        "deadline_ms": 60000,
        "input_bytes": 1048576,
    }
    assert contract["language"]["parameters"] == 8
    assert contract["language"]["instructions"] == 4096
    assert contract["input"]["scalar_cell_bytes"] == 8
    assert {name: t["id"] for name, t in contract["types"].items()} == {
        "i32": 1,
        "bool": 2,
        "i8": 3,
        "i16": 4,
        "u16": 5,
        "u64": 6,
        "bytes": 7,
        "i64": 9,
        "u8": 10,
        "u32": 11,
        "index": 12,
    }
    header, *rows = json.loads((sdk / "spec/instructions.json").read_bytes())
    ops = {row[0]: dict(zip(header, row, strict=True)) for row in rows}
    assert len(ops) == len(rows)
    assert {op: r["fuel"] for op, r in ops.items() if r["fuel"] != 1} == {
        5: 4,
        6: 4,
        9: 8,
        31: 2,
        55: 2,
        57: 2,
    }
    assert {op for op, r in ops.items() if r["immediate"] != "-"} == {
        1,
        19,
        32,
        44,
        54,
        56,
        71,
        72,
    }
    assert ops[19]["immediate"] == "backedge"
    print("PASS relocated limits, ABI tags, Fuel prices and immediate classes")
    registry = Registry().with_resources(
        (p.as_uri(), Resource.from_contents(json.loads(p.read_text())))
        for p in paths.glob("*.schema.json")
    )

    def validate(name, value):
        path = paths / f"{name}.schema.json"
        schema = json.loads(path.read_text())
        schema["$id"] = path.as_uri()
        jsonschema.validate(value, schema, registry=registry)

    def prepare(name, fuel=100000):
        files = {k: f"{name}-{k}.json" for k in ("deployment", "policy", "run")}
        files["project"] = name + ".json"
        project = {
            "schema": "brownie.project/4",
            "source": name + ".brc",
            "requires": [],
        }
        save(files["project"], project)
        d = call("inspect", files["project"])
        info = call("check", files["project"])
        inputs = d["inputs"]
        width = 1048576 if inputs and inputs[0]["type"] == "bytes" else 8 * len(inputs)
        run = {
            "schema": "brownie.run/4",
            "deployment_digest": info["deployment_digest"],
            "generation": 1,
            "limits": {"fuel": fuel, "deadline_ms": 1000, "input_bytes": width},
        }
        policy = dict(run, schema="brownie.policy/4", capabilities=[])
        for key, obj in [("deployment", d), ("policy", policy), ("run", run)]:
            save(files[key], obj)
            validate(key, obj)
        validate("project", project)
        return files

    def run(files, row, reject=False):
        if isinstance(row, bytes):
            (work / "row").write_bytes(row)
        else:
            save("row", row)
        return call(
            "run",
            files["project"],
            "--deployment",
            files["deployment"],
            "--policy",
            files["policy"],
            "--run",
            files["run"],
            "--input",
            "row",
            reject=reject,
        )

    def custom(code, row, fuel=100000):
        (work / "test.brc").write_text(code)
        return run(prepare("test", fuel), row)

    for path in (sdk / "examples").glob("*.brc"):
        shutil.copy(path, work)
    game = work / "game_tick_v1"
    subprocess.run([
        "gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-I" + str(sdk / "include"),
        sdk / "examples/game_tick_v1.c", "-L" + str(sdk / "lib"), "-l:libbrownie.so.5", "-o", game,
    ], check=True)
    ticks = subprocess.check_output(
        [game], env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")), text=True, timeout=10
    )
    assert ticks.splitlines() == [
        "committed spent=15 x=7 hp=80 cooldown=2",
        "stopped rule=cool budget spent=10 x=7 hp=80 cooldown=2",
        "stopped rule=hurt trap=6 spent=9 x=7 hp=80 cooldown=2",
    ], ticks
    rust_ticks = subprocess.check_output(
        ["cargo", "run", "--quiet", "--locked", "--offline", "--example", "game_tick_v1"],
        cwd=sdk / "bindings/rust-v5",
        env=dict(
            os.environ,
            LD_LIBRARY_PATH=str(sdk / "lib"),
            RUSTFLAGS=f"-L native={sdk}/lib",
            CARGO_TARGET_DIR=str(work / "rust"),
        ),
        text=True,
        timeout=60,
    )
    assert rust_ticks == ticks, (rust_ticks, ticks)
    for executable in (game, work / "rust/debug/examples/game_tick_v1"):
        session = subprocess.check_output(
            [executable, "--session"], input="tick\ntick\n", text=True, timeout=10,
            env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")),
        )
        assert session.splitlines() == [ticks.splitlines()[0]] * 2 + [
            "committed spent=15 x=4 hp=60 cooldown=1"
        ], session
    print("PASS C and Rust session probes leave live state untouched")
    print("PASS Rust and C game tick output matches byte for byte")
    print("PASS relocated game ticks commit once and preserve state on failure")

    movement = sdk / "examples/move_x_v1"
    vectors = json.loads(movement.with_suffix(".json").read_bytes())
    files = prepare("move_x_v1", 5)
    assert [case["input"] for case in vectors] == [
        {"x": 10, "dx": -3}, {"x": 2**31 - 1, "dx": 1}
    ]
    for case in vectors:
        row = case["input"]
        cells = b"".join(row[k].to_bytes(8, "little", signed=True) for k in ("x", "dx"))
        assert cells == bytes.fromhex(case["cells_le"])
        event = run(files, row)
        expected = case["expected"]
        assert all(event[k] == v for k, v in expected.items() if k != "x")
        assert expected["x"] == (event["value"] if event["outcome"] == "return" else row["x"])
    assert vectors[0]["expected"]["x"] == 7 and vectors[1]["expected"]["error"] == 6
    assert bytes.fromhex(vectors[0]["sprite_le"]) == b"".join(
        v.to_bytes(4, "little", signed=True) for v in (7, 20, 8, 8)
    )
    binary = work / "move_x_v1"
    subprocess.run([
        "gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-I" + str(sdk / "include"),
        movement.with_suffix(".c"), "-L" + str(sdk / "lib"), "-l:libbrownie.so.5", "-o", binary,
    ], check=True)
    command = [binary, movement.with_suffix(".brc")]
    env = dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib"))
    lines = subprocess.check_output(command, env=env, timeout=10).splitlines()
    assert [json.loads(line) for line in lines] == [case["expected"] for case in vectors]
    timing = json.loads(subprocess.check_output([*command, "--bench"], env=env, timeout=20))
    assert timing["ticks"] == 100000 and timing["final_x"] == 10
    assert timing["prepare_ns"] > 0 and timing["execute_ns"] > 0
    print("PASS relocated move_x_v1, signed cells, overflow, sprite bytes and plan reuse")

    cli = runpy.run_path(str(sdk / "bin/brownie"))
    corpus_args = argparse.Namespace(format="framed", max_differences=None, corpus=work)
    for name, args in (
        ("read", (work,)),
        ("feed_frames", (None, None, work, 1, cli["Result"], None)),
        ("compare_corpus", (None, None, None, corpus_args, None)),
    ):
        before = set(os.listdir("/proc/self/fd"))
        try:
            cli[name](*args)
        except IsADirectoryError:
            pass
        else:
            raise AssertionError(f"{name} accepted a directory")
        assert set(os.listdir("/proc/self/fd")) == before, name
    assert ctypes.sizeof(cli["Api"]) == 64
    assert ctypes.sizeof(cli["Descriptor"]) == 684
    assert cli["Descriptor"].fields.offset == 156
    assert ctypes.sizeof(cli["Result"]) == 112
    assert ctypes.sizeof(cli["Proof"]) == 72
    assert ctypes.sizeof(cli["Analysis"]) == 24 and cli["Analysis"].analyze.offset == 16
    assert cli["TYPES"] == {
        1: "i32",
        2: "bool",
        3: "i8",
        4: "i16",
        5: "u16",
        6: "u64",
        7: "bytes",
        9: "i64",
        10: "u8",
        11: "u32",
        12: "index",
    }
    target = work / "interrupted"
    original_open = Path.open
    original_unlink = Path.unlink

    def fail_open(path, *args, **kwargs):
        if path == target / "deployment.json":
            raise OSError(28, "disk full", str(path))
        return original_open(path, *args, **kwargs)

    def fail_unlink(path, *args, **kwargs):
        if path == target / "rule.brc":
            raise OSError(5, "unlink failed", str(path))
        return original_unlink(path, *args, **kwargs)

    snapshot = {"rule.brc": b"source", "project.json": {}, "deployment.json": {}}
    def cancel_open(path, *args, **kwargs):
        if path == target / "deployment.json":
            raise KeyboardInterrupt
        return original_open(path, *args, **kwargs)

    with patch.object(Path, "open", cancel_open):
        try:
            cli["publish"](target, snapshot)
        except KeyboardInterrupt:
            assert not target.exists()
        else:
            raise AssertionError("publication swallowed cancellation")

        with patch.object(Path, "unlink", fail_unlink):
            try:
                cli["publish"](target, snapshot)
            except KeyboardInterrupt as exc:
                assert "unlink failed" in str(exc)
                assert isinstance(exc.__cause__, KeyboardInterrupt)
                assert list(target.iterdir()) == [target / "rule.brc"]
            else:
                raise AssertionError("partial rollback swallowed cancellation")
    (target / "rule.brc").unlink()
    target.rmdir()
    print("PASS publication cancellation and partial rollback")
    with patch.object(Path, "open", fail_open):
        try:
            cli["publish"](target, snapshot)
        except OSError as exc:
            assert exc.errno == 28 and not target.exists()
        else:
            raise AssertionError("publication unexpectedly succeeded")
        with patch.object(Path, "unlink", fail_unlink):
            try:
                cli["publish"](target, snapshot)
            except OSError as exc:
                assert "disk full" in str(exc) and "unlink failed" in str(exc)
                assert isinstance(exc.__cause__, OSError) and exc.__cause__.errno == 28
                assert list(target.iterdir()) == [target / "rule.brc"]
            else:
                raise AssertionError("partial rollback unexpectedly succeeded")
    print("PASS publication rollback and original error reporting")
    for template, row, expected in [
        ("shipping", {"total": 29999}, 3000),
        ("checkout", {"subtotal": 31000, "member": True, "coupon": 2000}, 32000),
        ("ledger", bytes.fromhex("46 42 01 00 89"), 0),
    ]:
        path = call("init", template)["project"]
        call("init", template, reject=True)
        dest = template + ".prepared"
        report = call("prepare", path, "--output", dest, "--generation", "42")
        assert (
            report["review_required"]
            and report["deployment_digest"]
            == call("check", template + ".brc")["deployment_digest"]
        )
        call("prepare", path, "--output", dest, reject=True)
        files = {
            k: work / dest / (k + ".json")
            for k in ("project", "deployment", "run", "policy")
        }
        assert not files["policy"].exists()
        draft = work / dest / "policy.draft.json"
        run(dict(files, policy=draft), row, reject=True)
        policy = json.loads(draft.read_text())["policy"]
        assert (
            policy["generation"] == 42
            and policy["limits"]["fuel"] == report["analysis"]["fuel_upper"]
        )
        save(files["policy"], policy)
        if template == "checkout":
            check = call("preflight", dest, "--target", "typed-worker", "--json")
            assert check["compatible"] and check["authorized"] is False
            assert check["status"] == "platform_check_required" and not check["diagnostics"]
            assert check["fuel_upper"] == policy["limits"]["fuel"]
            assert check["deployment_digest"] == report["deployment_digest"]
            save(files["policy"], dict(policy, deployment_digest="0" * 64))
            call("preflight", dest, "--target", "typed-worker", reject=True)
            save(files["policy"], policy)
            print("PASS read-only Worker preflight, exact Fuel and stale policy rejection")
        for key, file in files.items():
            validate(key, json.loads(file.read_text()))
        result = run(files, row)
        assert result["value"] == expected and result["generation"] == 42
    # Draft inspection never authorizes execution. A comparison reads one
    # named row and encodes it independently in each descriptor's order.
    for version, args, expr in [
        ("left", "x: i32, y: i32", "x - y"),
        ("right", "y: i32, x: i32", "x - y + 1"),
    ]:
        (work / f"{version}.brc").write_text(f"rule price({args}): i32 {{ return {expr} }}")
        call("prepare", f"{version}.brc", "--generation", "3" if version == "left" else "4")
    dirs = ("left.prepared", "right.prepared")
    save("values.json", {"x": 9, "y": 4})
    assert call("diff", dirs[0], dirs[0])["changes"] == {}
    assert call("diff", *dirs, "--strict-contract")["contract"]["reasons"] == ["inputs"]
    for name, layouts in {
        "first": "layout A { n: u16le }\nlayout B { m: u8 }",
        "flipped": "layout B { m: u8 }\nlayout A { n: u16le }",
        "big": "layout A { n: u16be }\nlayout B { m: u8 }",
    }.items():
        (work / f"{name}.brc").write_text(layouts + "\nrule val(p: bytes): i32 { return 1 }")
        call("prepare", f"{name}.brc")
    assert call("diff", "first.prepared", "flipped.prepared", "--strict-contract")["contract"]["compatible"]
    assert call("diff", "first.prepared", "big.prepared", "--strict-contract")["contract"]["reasons"] == ["layouts"]
    for name, kind, lo, hi in [
        ("flag_range", "bool", False, True),
        ("int_range", "i32", 0, 1),
    ]:
        (work / f"{name}.brc").write_text(f"rule flag(x: {kind}): i32 {{ return 1 }}")
        save("endpoints.json", {"x": {"min": lo, "max": hi}})
        call("prepare", f"{name}.brc", "--ranges", "endpoints.json", "--fuel", "100")
    pair = ("flag_range.prepared", "int_range.prepared")
    for left, right in (pair, pair[::-1]):
        report = call("diff", left, right, "--strict-contract")
        assert report["contract"]["policy_changes"] == ["ranges"]
        changed = report["changes"]["ranges"]
        assert changed["old"]["x"]["max"] == 1 and changed["new"]["x"]["max"] == 1
        assert type(changed["old"]["x"]["max"]) is (bool if left == pair[0] else int)
        assert type(changed["new"]["x"]["max"]) is (bool if right == pair[0] else int)
    changes = call("diff", *dirs)
    assert not changes["same_interface"] and changes["same_layouts"]
    assert {"inputs", "generation", "program_digest", "deployment_digest", "fuel_upper"} <= changes["changes"].keys()
    call("compare", *dirs, "--input", "values.json", reject=True)
    for folder in dirs:
        draft = json.loads((work / folder / "policy.draft.json").read_bytes())
        save(work / folder / "policy.json", draft["policy"])
    comparison = call("compare", *dirs, "--input", "values.json", "--require-proof")
    assert not comparison["same_result"] and comparison["fuel_delta"] == 2
    assert comparison["old"]["value"] == 5 and comparison["new"]["value"] == 6
    (work / "same.bin").write_bytes(bytes.fromhex("46 42 01 00 89"))
    ledger_dir = "ledger.prepared"
    same = call("compare", ledger_dir, ledger_dir, "--input", "same.bin")
    assert same["same_result"] and same["fuel_delta"] == 0
    assert not call("diff", ledger_dir, dirs[0])["same_layouts"]
    call("compare", ledger_dir, dirs[0], "--input", "same.bin", reject=True)

    def corpus(path, *folders, rc=0, fmt="jsonl", limit=10):
        proc = subprocess.run(
            [sdk / "bin/brownie", "compare", *folders, "--corpus", path,
             "--format", fmt, "--max-differences", str(limit), "--strict-contract"],
            cwd=work, capture_output=True, text=True, timeout=20, check=False,
        )
        assert proc.returncode == rc, (proc.returncode, proc.stderr)
        result = json.loads(proc.stdout)["corpus"]
        assert result["rows"] == sum(result[k] for k in ("matched", "different", "invalid", "incomparable"))
        assert result["complete"] == (rc == 0)
        return result

    line = b'{"x":9,"y":4}\n'
    rows = work / "rows.jsonl"
    rows.write_text("".join(
        json.dumps({"subtotal": total, "member": True, "coupon": coupon}) + "\n"
        for total, coupon in [(29999, 1), (30000, 1), (30000, 30001), (30000, -1)]
    ))
    checkout = corpus(rows, "checkout.prepared", "checkout.prepared", limit=0)
    assert checkout["matched"] == 4 and checkout["same_result"] and checkout["samples"] == []
    rows.write_bytes(line * 10000)
    summary = corpus(rows, *dirs, limit=1)
    assert summary["different"] == 10000 and summary["fuel_delta"] == 20000
    assert summary["same_result"] is False and len(summary["samples"]) == 1
    for key in ("old", "new", "same_result", "fuel_delta"):
        assert summary["samples"][0][key] == comparison[key]
    rows.write_bytes(line + b'{"x":1,"x":2,"y":4}\n' + b" " * 65537 + b"\n" + line)
    summary = corpus(rows, dirs[0], dirs[0], rc=3)
    assert summary["matched"] == summary["invalid"] == 2 and summary["same_result"] is None
    assert [s["row"] for s in summary["samples"]] == [2, 3]
    rows.write_bytes(b"")
    empty = corpus(rows, *dirs, rc=3)
    assert empty["rows"] == 0 and empty["same_result"] is None and empty["fuel_delta"] is None
    call("compare", *dirs, "--corpus", rows, "--format", "framed", reject=True)
    frame = (5).to_bytes(4, "little") + (work / "same.bin").read_bytes()
    rows.write_bytes(frame + bytes(4))
    assert corpus(rows, ledger_dir, ledger_dir, fmt="framed")["matched"] == 2
    for tail, reason in [(b"x", "short_header"), (frame[:-1], "short_payload"),
                         (bytes.fromhex("ffffffff"), "oversized_frame")]:
        rows.write_bytes(frame + tail)
        report = corpus(rows, ledger_dir, ledger_dir, fmt="framed", rc=3)
        assert report["matched"] == report["invalid"] == 1
        assert report["samples"] == [{"row": 2, "kind": "invalid", "error": reason}]
    print("PASS bounded comparison corpus, reordered fields, Fuel deltas and truncated frames")
    (work / dirs[0] / "left.brc").write_text("rule price(): i32 { return 1 }")
    call("diff", *dirs, reject=True)
    print("PASS prepared diff, draft separation, reordered inputs and differential events")
    call("init", "bad-name", reject=True)
    call("prepare", "shipping.brc", "--generation", "0", reject=True)
    call("prepare", "shipping.brc", "--input-bytes", "7", reject=True)
    (work / "dynamic.brc").write_text(
        "rule f(n: index): i32 { for i in 0..n {}\nreturn 1 }"
    )
    call("prepare", "dynamic.brc", reject=True)
    assert (
        call("prepare", "dynamic.brc", "--fuel", "500")["analysis"]["status"]
        == "unknown"
    )
    print(
        "PASS C/Rust/Python layouts, project initialization, draft review and deployment identity"
    )
    spec = sdk / "spec"
    for entry in ("types", "operators", "builtins", "tokens", "diagnostics"):
        assert json.loads((spec / f"{entry}.json").read_text())
    assert (spec / "grammar.ebnf").read_bytes() == (sdk / "grammar.ebnf").read_bytes()
    assert (spec / "language.md").is_file()
    assert call("check", spec / "examples/checkout.brc", "--json")["diagnostics"] == []

    def output(*args, rc=0):
        proc = subprocess.run(
            [sdk / "bin/brownie", *args],
            check=False,
            cwd=work,
            capture_output=True,
            timeout=10,
        )
        assert proc.returncode == rc, (args, proc.stderr)
        return proc.stdout

    def issue(source):
        path = work / "edit.brc"
        path.write_bytes(source)
        diag = json.loads(output("check", path, "--json", rc=2))["diagnostics"][0]
        assert path.read_bytes() == source
        return diag

    prefix = "// 가격\nrule fee(".encode()
    for char in ("é", "금", "𐐀"):
        diag = issue(prefix + char.encode() + b": i32): i32 { return 0 }")
        assert diag["code"] == "E0001" and diag["found"] == char
        assert (diag["offset"], diag["line"], diag["column"]) == (len(prefix), 2, 10)
    assert issue(prefix + b"\xe2\x82")["found"] == "\ufffd"
    assert issue(b"rule f(")["found"] == ""

    for kind, op, right in [
        ("i32", "1 +", "2"),
        ("bool", "true &&", "false"),
        ("i32", "-", "1"),
        ("bool", "!", "true"),
    ]:
        left = f"rule f(): {kind} {{ return {op}"
        diag = issue(f"{left} // stop\r\n{right} }}".encode())
        assert diag["code"] == "E0002" and diag["line"] == 1
    assert custom("rule f(): i32 { return (1 +\n2) }", {})["value"] == 3
    assert custom("rule f(x: bytes): u8 { return x[0 +\n1] }", b"ab")["value"] == 98

    for source in (
        b"rule f(x: i32): i32 { return min\n(x, 1) }",
        b"fn g(x: i32): i32 { return x }\nrule f(): i32 { return g\n(2) }",
        b"rule f(x: i32): i64 { return i64\n(x) }",
        b"rule f(x: bytes): u8 { return x\n[0] }",
        b"rule f(x: bytes): index { return x // stop\r\n.len }",
        b"rule f(x: bytes): u8 { return read.\nu8(x, 0) }",
    ):
        diag = issue(source)
        assert diag["code"] == "E0002" and diag["offset"] == source.rindex(b"\n") + 1
    assert custom("rule f(x: i32): i32 { return (min\n(x, 1))\n}", {"x": 2})["value"] == 1
    assert custom("rule f(x: bytes): u8 { return x[\n0\n]\n}", b"ab")["value"] == 97

    for source in (
        b"rule f(b: bytes): i32 { if b\n.len > 0 { return 1 }\nreturn 0 }",
        b"rule f(): i32 { if\ntrue { return 1 }\nreturn 0 }",
        b"rule f(): i32 { for i in 0..\n2 {}\nreturn 0 }",
        b"rule f(): i32 { for i\nin 0..2 {}\nreturn 0 }",
        b"rule f(): i32 { while false limit // stop\r\n1 {}\nreturn 0 }",
        b"rule f(): i32 { while false\nlimit 1 {}\nreturn 0 }",
        (b"fn g(): maybe[i32] { return some(1) }\n"
         b"rule f(): i32 { match g\n() { some(y) { return y } none { return 0 } } }"),
    ):
        diag = issue(source)
        assert diag["code"] == "E0002"
        assert diag["offset"] == source.index(b"\n", source.index(b"rule f")) + 1
    grouped_control = (
        "fn g(x: i32): maybe[i32] { return some(x) }\n"
        "rule f(): i32 {\nvar n := 0\nfor i in 0..(\n2) {\n"
        "if (i ==\n1) { while (n <\n3) limit 3 { n += 1 } }\n}\n"
        "match g(\nn) { some(y) { return y } none { return 0 } }\n}"
    )
    assert custom(grouped_control, {})["value"] == 3

    for binding in [
        "var\nx := 1",
        "x\n:= 1",
        "x := // stop\r\n1",
        "x:\ni32 = 1",
        "x: i32\n= 1",
        "x: i32 =\n1",
        "var x := 0\nx =\n2",
        "var x := 0\nx\n+= 2",
        "var x := 0\nx +=\n2",
        "a: [1]\ni32 = [1]",
        "a: [1]i32 =\n[1]",
        "var a: [1]i32 = [1]\na[0]\n= 2",
        "var a: [1]i32 = [1]\na[0] =\n2",
    ]:
        diag = issue(f"rule f(): i32 {{\n{binding}\nreturn 0\n}}".encode())
        assert diag["code"] == "E0002"
    grouped = (
        "rule f(): i32 {\nvar a: [1]i32 = [\n1\n]\n"
        "x := (\n2\n)\na[\n0\n] = (a[0] +\nx)\nreturn a[0]\n}"
    )
    assert custom(grouped, {})["value"] == 3

    bad = b"// cost\nrule cost(i32 amount): i32 { return amount }"
    diag = issue(bad)
    assert (diag["code"], diag["line"], diag["column"]) == ("E1204", 2, 11)
    assert diag["expected"] == diag["fix"]["replacement"] == "amount: i32"
    assert call("explain", "E1204")["message"] == diag["message"]
    assert output("fix", "edit.brc") == bad.replace(b"i32 amount", b"amount: i32")
    assert (work / "edit.brc").read_bytes() == bad
    assert issue(b"rule f(): i32 { return 1; }")["fix"]["replacement"] == ""
    assert output("fix", "edit.brc") == b"rule f(): i32 { return 1 }"
    assert issue(b"rule f(): i32 { return true }")["fix"] is None
    assert not output("fix", "edit.brc", rc=2)
    path = work / "edit.brc"
    path.write_bytes(b"rule f(x:i32):i32{\ny:=x // keep\nreturn y\n}")
    fmt = output("fmt", path)
    assert fmt == b"rule f(x: i32): i32 {\n    y := x  // keep\n    return y\n}\n"
    path.write_bytes(fmt)
    assert output("fmt", path) == fmt
    path.write_bytes(b"/* { } */\n" + fmt)
    assert output("fmt", path) == path.read_bytes()
    # A raw nonblocking stdout can write a prefix or return None without raising.
    large = work / "large.brc"
    large.write_bytes(fmt + b"//" + b"x" * 20000 + b"\n")
    expected = output("fmt", large)
    reader, writer = os.pipe2(os.O_NONBLOCK)
    try:
        capacity = fcntl.fcntl(writer, fcntl.F_SETPIPE_SZ, 4096)
        assert 0 < capacity < len(expected)
        for args in (("fmt", large), ("limits", "--json")):
            proc = subprocess.run(
                [sys.executable, "-u", sdk / "bin/brownie", *args],
                stdout=writer,
                stderr=subprocess.PIPE,
                timeout=10,
                check=False,
            )
            assert proc.returncode == 2 and b"stdout" in proc.stderr, proc
        assert os.read(reader, capacity) == expected[:capacity]
    finally:
        os.close(writer)
        os.close(reader)
    print("PASS partial and blocked CLI output")
    bank = sdk / "benchmark.py"
    result = subprocess.check_output([sys.executable, "-B", bank, sdk, "--reference"])
    assert json.loads(result) == {
        "total": 200,
        "compiled": 200,
        "passed": 200,
        "failed": {},
    }
    prompts = work / "tasks.jsonl"
    export_args = [bank, sdk, "--export", prompts]
    limited = subprocess.run(
        [
            sys.executable,
            "-B",
            "-c",
            """import resource, runpy, sys
sys.argv.pop(0)
resource.setrlimit(resource.RLIMIT_FSIZE, (1024, 1024))
runpy.run_path(sys.argv[0], run_name='__main__')
""",
            *export_args,
        ],
        check=False,
        capture_output=True,
        timeout=10,
    )
    assert limited.returncode != 0 and b"Errno 27" in limited.stderr
    assert not prompts.exists()
    subprocess.run([sys.executable, "-B", bank, sdk, "--export", prompts], check=True)
    assert (
        len({json.loads(line)["id"] for line in prompts.read_text().splitlines()})
        == 200
    )
    complete = prompts.read_bytes()
    duplicate = subprocess.run(
        [sys.executable, "-B", *export_args], check=False, capture_output=True, timeout=10
    )
    assert duplicate.returncode != 0 and b"FileExistsError" in duplicate.stderr
    assert prompts.read_bytes() == complete
    print("PASS failed export cleanup, retry and existing file preservation")
    print(
        "PASS SDK spec, structured diagnostics, format, safe edits and 200 reference tasks"
    )
    for legacy in ["shipping-fee", "coupon-checkout", "record-checkout"]:
        converted = subprocess.run(
            [sdk / "bin/brownie", "migrate", ROOT / f"examples/{legacy}.brc"],
            capture_output=True,
            check=True,
        ).stdout
        assert converted.startswith(b"rule evaluate(") and b";" not in converted
        (work / "migrated.brc").write_bytes(converted)
        converted_files = prepare("migrated")
        if legacy == "shipping-fee":
            assert run(converted_files, {"order_total": 29999})["value"] == 3000
        elif legacy == "coupon-checkout":
            assert run(converted_files, {"order_total": 33333})["value"] == 30000
        else:
            assert (
                run(converted_files, {"subtotal": 31000, "member": 1, "coupon": 2000})[
                    "value"
                ]
                == 29000
            )
    call("migrate", ROOT / "examples/byte-sum.brc", reject=True)
    checkout = prepare("checkout")
    assert (
        run(checkout, {"subtotal": 31000, "member": True, "coupon": 2000})["value"]
        == 32000
    )
    denied = run(checkout, {"subtotal": -1, "member": True, "coupon": 0})
    assert (
        denied["outcome"] == "fail"
        and denied["reason"] == "InvalidSubtotal"
        and denied["value"] is None
    )
    run(checkout, {"subtotal": 31000, "member": 1, "coupon": 2000}, reject=True)
    ratio = prepare("ratio")
    assert run(ratio, {"n": 10, "d": 2})["value"] == 6
    assert run(ratio, {"n": 10, "d": 0})["reason"] == "InvalidRatio"
    assert run(prepare("arrays"), {"x": 37})["value"] == 42

    def analyze(name, size):
        return call("analyze", name + ".brc", "--input-bytes", str(size))

    data = bytes(range(256))
    proof = analyze("checksum", len(data))
    measured = run(prepare("checksum"), data)
    assert measured["value"] == sum(data) % 251
    assert proof["reductions"] == 1 and measured["fuel_used"] == proof["fuel_upper"]
    assert analyze("sum", 256)["slice_loops"] == 1
    for start, shift in [("data.len", 0), ("data.len + 1", 1)]:
        (work / "gap.brc").write_text(
            "rule gap(data: bytes): i32 { var n := 0\n"
            f"for i in {start}..5 {{ n += 1 }}\nreturn n }}"
        )
        gap = prepare("gap")
        bounds = analyze("gap", 6)
        assert bounds["range_loops"] == 1 and bounds["slice_loops"] == 0
        for length in (0, 2, 5 - shift, 6):
            event = run(gap, bytes(length))
            assert event["value"] == max(0, 5 - length - shift)
            assert event["fuel_used"] <= bounds["fuel_upper"]
    assert analyze("ledger", 128)["record_loops"] == 1
    assert analyze("ledger", 128)["status"] == "bounded"
    call("analyze", "sum.brc", "--input-bytes", "1048577", reject=True)
    call("analyze", "shipping.brc", "--input-bytes", "3", reject=True)

    nested = (
        "fn twice(x: i32): i32 { return x * 2 }\n"
        "rule loop(data: bytes): i32 { var total := 0\n"
        "for item in records[P](data) { for i in 2..5 { total += twice(i32(item.v)) } }\n"
        "return total }"
    )
    nested = "layout P { v: u8 }\n" + nested
    result = custom(nested, data)
    proof = analyze("test", 256)
    assert result["value"] == 6 * sum(data)
    assert proof["range_loops"] == proof["record_loops"] == 1
    assert result["fuel_used"] == proof["fuel_upper"]
    assert custom(nested, data, proof["fuel_upper"] - 1)["error"] == 8
    assert (
        custom(
            "rule loop(): i32 { var x := 0\nwhile x < 5 limit 3 { x += 1 }\nreturn x }",
            {},
        )["error"]
        == 41
    )
    assert analyze("test", 0)["bounded_loops"] == 1
    for stop, status in [("n", "unknown"), ("16000000", "over_budget")]:
        (work / "test.brc").write_text(
            "rule loop(n: index): i32 { for i in 0.." + stop + " {}\nreturn 0 }"
        )
        bound = analyze("test", 8)
        assert bound["status"] == status and bound["fuel_upper"] is None
        if status == "over_budget":
            high = call("analyze", "test.brc", "--compare-limits", "{}", '{"fuel":16000000}')
            assert high["after"]["first_limit"] == "FUEL_LIMIT_EXCEEDED"
            assert high["after"]["fits_fuel"] is False and high["fuel_upper_delta"] is None
    for kind, expr, want in [
        ("index", "count(x, 5)", 2),
        ("index", "find(x, 2)", 1),
        ("index", "find(x, 99)", 6),
        ("bool", "all_equal(x[0..0], 0)", True),
        ("bool", "equal(x[0..3], x[3..6])", True),
        ("bool", "equal(x, x[1..6])", False),
        ("u8", "min(x)", 2),
        ("u8", "max(x)", 9),
        ("u8", "min(x[0],x[1])", 2),
        ("i64", "sum(i64, x[1..4])", 16),
    ]:
        assert (
            custom(
                f"rule f(x: bytes): {kind} {{ return {expr} }}", bytes([5, 2, 9] * 2)
            )["value"]
            == want
        )
    # The lookahead scans 1023 or 1025 tokens, including both parentheses.
    for terms in (506, 507):
        span = "x[0.." + "0+" * terms + "x.len]"
        for op, expected in [("min", 2), ("max", 9)]:
            src = f"rule f(x: bytes): u8 {{ return {op}({span}) }}"
            assert custom(src, bytes([5, 2, 9]))["value"] == expected
            assert analyze("test", 3)["reductions"] == 1
    assert custom("rule f(x: bytes): u8 { return min(x) }", b"")["error"] == 14
    assert (
        custom("rule f(x: bytes): i32 { return sum(i32,x[1..0]) }", b"x")["error"] == 14
    )
    field = "layout P { a: u16le\nv: u16be } rule f(x: bytes): i64 { return sum(i64, records[P](x).v) }"
    assert custom(field, bytes([1, 2, 3, 4] * 17))["value"] == 772 * 17
    assert analyze("test", 68)["field_sums"] == 1
    assert custom(field, b"abc")["error"] == 14
    assert (
        custom(
            "fn count(x: i32): i32 { return x }\nrule t(): i32 { return count(9) }", {}
        )["value"]
        == 9
    )
    print("PASS structural Fuel bounds, nested calls, reductions and compare masks")
    wide_sum = "layout P { x: u32le } rule t(b: bytes): i64 { return sum(i64, records[P](b).x) }"
    assert custom(wide_sum, bytes([255] * 36))["value"] == 9 * (2**32 - 1)
    catalog = call("inspect", "ledger.brc", "--layouts")
    assert catalog["deployment_digest"] == call("check", "ledger.brc")["deployment_digest"]
    assert [x["name"] for x in catalog["layouts"]] == ["Header", "Item"]
    assert catalog["layouts"][0]["fields"][0]["wire"] == "u16be"
    assert catalog["layouts"][1]["size"] == 4
    assert catalog["layouts"][1]["fields"][2] == {
        "name": "price", "offset": 2, "wire": "u16le", "size": 2
    }
    assert call("inspect", "shipping.brc", "--layouts")["layouts"] == []
    ledger = prepare("ledger")

    def packet(items):
        body = b"FB\x01" + bytes([len(items) // 4]) + items
        return body + bytes([sum(body) % 251])

    full = call("analyze", "ledger.brc", "--explain")
    report = full["explanation"]
    assert report["admission_upper"] == 32769
    assert report["continuation_bytes"] == 261
    assert (
        report["recommended_fuel"]
        == full["fuel_upper"]
        == max(report["continuation_upper"], report["early_upper"])
    )
    assert full["fuel_upper"] < 33000
    assert [(e["kind"], e["count"]) for e in report["nodes"]] == [
        ("reduction_bytes", 260),
        ("records", 64),
    ]
    assert all(e["line"] > 0 and e["offset"] > 0 for e in report["nodes"])
    maximum = packet(b"".join(bytes([k, 2, 3, 0]) for k in range(1, 65)))
    normal = run(ledger, maximum)
    assert (
        normal["value"] == 384 and normal["fuel_used"] == report["continuation_upper"]
    )
    oversized = run(ledger, maximum.ljust(1048576, b"\0"))
    assert (
        oversized["reason"] == "InvalidLength"
        and oversized["fuel_used"] == report["early_upper"]
    )
    assert run(ledger, maximum[:-1])["reason"] == "InvalidLength"
    call(
        "prepare",
        "ledger.brc",
        "--output",
        "strict",
        "--require-proof",
        "--fuel",
        "3000",
        reject=True,
    )
    call(
        "prepare",
        "ledger.brc",
        "--output",
        "strict",
        "--require-proof",
        "--input-bytes",
        "261",
    )
    call(
        "prepare",
        "dynamic.brc",
        "--output",
        "strict_dynamic",
        "--fuel",
        "500",
        "--require-proof",
        reject=True,
    )
    dynamic = call("analyze", "dynamic.brc", "--explain")["explanation"]
    assert dynamic["reason"] == "UNPROVEN_RANGE" and dynamic["recommended_fuel"] is None
    # Call sites use the argument facts available before each call.
    (work / "walk.brc").write_text(
        "fn inner(x: index): index { for i in 0..x {}\nreturn x }\n"
        "fn relay(x: index): index { return inner(x) }\n"
        "rule walk(n: index): index { return relay(n) + relay(3) }"
    )
    dynamic_call = call("analyze", "walk.brc", "--explain")
    assert dynamic_call["status"] == "unknown"
    cause = dynamic_call["explanation"]["unbounded_ranges"][0]
    assert cause["parameter"] == "n" and cause["line"] == 1
    assert [x["line"] for x in cause["call_path"]] == [4, 3]
    for invalid in ({}, {"z": {"min": 0, "max": 1}}, {"n": {"min": 2, "max": 1}},
                    {"n": {"min": False, "max": 4}}, {"n": {"min": -1, "max": 4}}):
        save("ranges.json", invalid)
        call("analyze", "walk.brc", "--ranges", "ranges.json", reject=True)
    save("ranges.json", {"n": {"min": 1, "max": 7}})
    bounded = call("analyze", "walk.brc", "--ranges", "ranges.json", "--explain")
    assert bounded["status"] == "bounded" and bounded["fuel_upper"] == 115
    assert bounded["explanation"]["specializations"] == 4
    assert len(bounded["explanation"]["cost_path"]) == 3
    call("prepare", "walk.brc", "--ranges", "ranges.json", "--fuel", "114", reject=True)
    call("prepare", "walk.brc", "--ranges", "ranges.json")
    folder = work / "walk.prepared"
    policy = json.loads((folder / "policy.draft.json").read_text())["policy"]
    jsonschema.validate(policy, json.loads((sdk / "schemas/v5/policy.schema.json").read_bytes()))
    save("walk.policy.json", policy)
    files = {key: folder / f"{key}.json" for key in ("run", "deployment", "project")}
    files["policy"] = work / "walk.policy.json"
    for n in (1, 7):
        event = run(files, {"n": n})
        assert event["value"] == n + 3 and event["fuel_used"] <= 115
    for n in (0, 8):
        run(files, {"n": n}, reject=True)
    save(folder / "policy.json", policy)
    rows = work / "range.jsonl"
    rows.write_bytes(b'{"n":1}\n{"n":0}\n{"n":7}')
    partial = corpus(rows, folder, folder, rc=3)
    assert partial["matched"] == 2 and partial["incomparable"] == 1
    assert partial["samples"][0]["old"] == {"status": 4}
    assert partial["samples"][0]["same_result"] is None
    policy["ranges"]["n"]["max"] = 9
    save("walk.policy.json", policy)
    run(files, {"n": 1}, reject=True)
    (work / "fanout.brc").write_text(
        "fn walk(x: index): index { for i in 0..x {}\nreturn x }\n"
        "rule many(): index {\n"
        + "".join(f"x{i} := walk({i})\n" for i in range(260))
        + "return 1 }"
    )
    saturated = call("analyze", "fanout.brc", "--explain")
    assert saturated["status"] == "unknown"
    assert saturated["explanation"]["specializations"] == 256
    assert saturated["explanation"]["fallbacks"] == 4
    print("PASS helper contexts, call paths, range approval and conservative fallback")

    save("restricted.json", {"input_bytes": 261, "deadline_ms": 500})
    baseline_files = set(work.iterdir())
    limits = call("analyze", "ledger.json", "--compare-limits", "{}", "restricted.json", "--explain")
    assert limits["schema"] == "brownie.limit-comparison/1"
    assert limits["before"]["explanation"] == full["explanation"]
    assert limits["before"]["fuel_upper"] == 32806
    assert limits["after"]["fuel_upper"] == 2122
    assert limits["input_bytes_delta"] == 261 - 1048576
    assert limits["fuel_upper_delta"] == -30684 and limits["after"]["deadline_ms"] == 500
    assert limits["after"]["effective_fuel"] == 2122
    budget = call("analyze", "checkout.brc", "--compare-limits", '{"fuel":29}', '{"fuel":28}')
    assert budget["fuel_upper_delta"] == 0 and budget["before"]["fuel_upper"] == 29
    assert budget["before"]["fits_fuel"] is True and budget["before"]["first_limit"] is None
    assert budget["after"]["fits_fuel"] is False
    assert budget["after"]["first_limit"] == "REQUESTED_FUEL_TOO_LOW"
    assert "explanation" not in budget["before"]
    change = call("analyze", "walk.brc", "--compare-limits", '{"fuel":115}',
                  '{"ranges":{"n":{"min":1,"max":7}},"fuel":115}', "--explain")
    assert change["before"]["location"] == cause
    assert change["before"]["fits_fuel"] is None and change["fuel_upper_delta"] is None
    assert change["before"]["first_limit"] == "UNPROVEN_RANGE"
    assert change["after"]["fits_fuel"] is True and change["after"]["fuel_upper"] == 115
    assert change["after"]["explanation"] == bounded["explanation"]
    assert change["range_changes"] == {"n": {"before": None, "after": {"min": 1, "max": 7}}}
    fallback = call("analyze", "fanout.brc", "--compare-limits", "{}", "{}")
    assert fallback["after"]["fallbacks"] == 4 and fallback["after"]["location"] is None
    for invalid in ['{"fuel":true}', '{"fuel":0}', '{"fuel":16000001}', '{"x":3}',
                    '{"deadline_ms":60001}', '{"input_bytes":7}', '{"fuel":1,"fuel":2}',
                    '{"ranges":null}', '{"ranges":{"n":{"min":3,"max":1}}}']:
        call("analyze", "walk.brc", "--compare-limits", "{}", invalid, reject=True)
    call("analyze", "ledger.brc", "--compare-limits", '{"input_bytes":0}', "{}", reject=True)
    call("analyze", "ledger.brc", "--compare-limits", "{}", "{}", "--input-bytes", "261", reject=True)
    assert set(work.iterdir()) == baseline_files
    print("PASS limit comparison, draft-free analysis, unknown bounds and fallback attribution")

    strict = prepare("ledger", full["fuel_upper"])
    (work / "row").write_bytes(maximum)
    args = [
        "run",
        "ledger.json",
        "--deployment",
        strict["deployment"],
        "--policy",
        strict["policy"],
        "--run",
        strict["run"],
        "--input",
        "row",
        "--require-proof",
    ]
    assert call(*args)["value"] == 384
    prepare("ledger", full["fuel_upper"] - 1)
    call(*args, reject=True)
    ledger = prepare("ledger")
    print(
        "PASS ledger admission split, early rejection, strict approval and source costs"
    )
    sample = packet(bytes([1, 2, 44, 1, 2, 3, 10, 0]))
    assert run(ledger, sample)["value"] == 630
    assert run(ledger, packet(b""))["value"] == 0
    assert run(ledger, sample[:4])["reason"] == "Truncated"
    assert run(ledger, sample[:-1])["reason"] == "InvalidLength"
    assert run(ledger, b"X" + sample[1:])["reason"] == "InvalidMagic"
    assert run(ledger, sample[:-1] + b"\xff")["reason"] == "InvalidChecksum"
    assert run(ledger, packet(bytes([1, 2, 0, 1] * 2)))["reason"] == "InvalidOrder"
    assert run(ledger, packet(bytes(260)))["reason"] == "TooManyItems"
    assert run(ledger, packet(bytes([1, 0, 1, 0])))["reason"] == "InvalidQuantity"
    for width in (8, 16, 32, 64):
        for sign in ("i", "u"):
            kind = f"{sign}{width}"
            for order in ("little",) if width == 8 else ("little", "big"):
                suffix = "" if width == 8 else order[0] + "e"
                wire = kind + suffix
                code = f"rule get(b: bytes): {kind} {{ return read.{wire}(b, 1) }}"
                raw = bytes.fromhex("ff8123456789abcd")[: width // 8]
                data = b"!" + (raw if order == "big" else raw[::-1])
                expected = int.from_bytes(raw, "big", signed=sign == "i")
                (work / "test.brc").write_text(code)
                reader = prepare("test")
                assert run(reader, data)["value"] == expected, wire
                assert run(reader, data[:-1])["error"] == 14
    prefix = "layout Pair { a: u8\nb: i16be }\nrule get(x: bytes): i16 { "
    first = prefix + "for v in records[Pair](x) { return v.b }\nreturn 0 }"
    assert custom(first, b"\x01\x80\x00")["value"] == -32768
    assert custom(first, b"\x01\x80\x00!")["error"] == 14
    assert custom(first, b"")["value"] == 0
    for bounds in ("2..1", "0..6", "0..2"):
        assert custom(first.replace("(x)", f"(x[{bounds}])"), bytes(3))["error"] == 14
    assert custom(prefix + "v := read[Pair](x, 0)\nreturn 1 }", b"!")["error"] == 14
    assert custom(first, bytes(3), 3)["error"] == 8
    assert (
        custom("rule f(x: bytes): u8 { return read.u8(x, 0xffffffffffffffff) }", b"!")[
            "error"
        ]
        == 14
    )
    print("PASS packed layouts, endian reads, record preflight, ledger and Fuel")
    binary = prepare("sum")
    assert run(binary, b"")["value"] == 0
    assert run(binary, bytes(range(256)))["value"] == 32640
    assert run(prepare("shipping"), {"total": 30000})["value"] == 0
    stages = [binary, prepare("shipping")]
    frames = work / "frames"
    frames.write_bytes(bytes([2, 0, 0, 0, 10, 20, 0, 0, 0, 0]))
    cmd = [
        sdk / "bin/brownie",
        "stream",
        binary["project"],
        "--deployment",
        binary["deployment"],
        "--policy",
        binary["policy"],
        "--run",
        binary["run"],
        "--input",
        frames,
    ]
    result = subprocess.run(cmd, cwd=work, capture_output=True, check=True, text=True)
    assert [json.loads(line)["value"] for line in result.stdout.splitlines()] == [30, 0]
    frames.write_bytes(frames.read_bytes()[:-1])
    bad = subprocess.run(cmd, cwd=work, capture_output=True, text=True, check=False)
    assert (
        bad.returncode == 2
        and "truncated" in bad.stderr
        and json.loads(bad.stdout)["value"] == 30
    )
    def batched(size):
        return subprocess.run(
            [*cmd, "--batch-size", str(size)], cwd=work, capture_output=True,
            text=True, timeout=10, check=False,
        )

    truncated = batched(16)
    assert truncated.returncode == 2 and "truncated header 1" in truncated.stderr
    assert truncated.stdout == bad.stdout
    for size in (0, 4097):
        invalid = batched(size)
        assert invalid.returncode == 2 and "batch size" in invalid.stderr
    frames.write_bytes(b"")
    empty = batched(4096)
    assert empty.returncode == 0 and not empty.stdout

    def framed(data):
        return len(data).to_bytes(4, "little") + data

    valid = b"".join(framed(row) for row in (b"abc", b"", bytes(600000), bytes(500000), b"a\0b"))
    frames.write_bytes(valid)
    reference = batched(1)
    assert reference.returncode == 0 and len(reference.stdout.splitlines()) == 5
    for size in (2, 4096):
        ordered = batched(size)
        assert ordered.returncode == 0 and ordered.stdout == reference.stdout
    for suffix, error in [
        (framed(b"abc")[:-1], "truncated row 5"),
        ((1048577).to_bytes(4, "little"), "oversized frame 5"),
    ]:
        frames.write_bytes(valid + suffix)
        failed = batched(4)
        assert failed.returncode == 2 and error in failed.stderr
        assert failed.stdout == reference.stdout
    print("PASS shared deadline stream framing, payload cap and prefix publication")
    print("PASS migration candidates, framed rows and truncated EOF")
    manifest = {"schema": "brownie.pipeline/2", "stages": stages}
    validate("pipeline", manifest)
    save("chain.json", manifest)
    (work / "packet").write_bytes(b"abc")
    assert call("pipeline", "chain.json", "--input", "packet")["value"] == 3000
    gate = "rule gate(x: i32): i32 { if x < 0 { fail Negative }\nreturn 12 / x }"
    pipeline = []
    for name, source in [
        ("shift", "rule shift(x: i32): i32 { return x + 1 }"),
        ("gate", gate),
        ("finish", "rule finish(x: i32): i32 { return x + 100 }"),
    ]:
        (work / f"{name}.brc").write_text(source)
        pipeline.append(prepare(name))
    save("guarded.json", {"schema": "brownie.pipeline/2", "stages": pipeline})
    for x, outcome, error, reason, offset in [
        (-2, "fail", 40, "Negative", gate.index("Negative")),
        (-1, "trap", 7, None, gate.index("/")),
    ]:
        save("scalar", {"x": x})
        chain = call("pipeline", "guarded.json", "--input", "scalar")
        assert chain["failed_stage"] == 1 and chain["value"] is None
        first, failed = chain["stages"]
        assert first["outcome"] == "return" and first["error"] == 0
        assert failed["outcome"] == outcome and failed["error"] == error
        assert failed["reason"] == reason and failed["offset"] == offset
        for event, stage, arg in [(first, pipeline[0], x), (failed, pipeline[1], x + 1)]:
            single = run(stage, {"x": arg})
            del single["value"]
            assert event == single
    save("scalar", {"x": 2})
    chain = call("pipeline", "guarded.json", "--input", "scalar")
    assert chain["failed_stage"] is None and chain["value"] == 104
    assert [event["outcome"] for event in chain["stages"]] == ["return"] * 3
    print("PASS pipeline stops at named failures and traps with exact stage events")
    chain_frames = work / "guarded.frames"
    payload = b"".join(
        (8).to_bytes(4, "little") + x.to_bytes(8, "little", signed=True)
        for x in (-2, -1, 2)
    )
    expected = []
    for i, x in enumerate((-2, -1, 2)):
        save("scalar", {"x": x})
        expected.append(dict(index=i, **call("pipeline", "guarded.json", "--input", "scalar")))
    for capacity, suffix in [(1, b""), (3, b""), (2, b"x")]:
        chain_frames.write_bytes(payload + suffix)
        proc = subprocess.run(
            [sdk / "bin/brownie", "pipeline", "guarded.json", "--input", chain_frames,
             "--stream", "--batch-size", str(capacity)],
            cwd=work, capture_output=True, text=True, timeout=10, check=False,
        )
        assert proc.returncode == (2 if suffix else 0), proc.stderr
        assert [json.loads(line) for line in proc.stdout.splitlines()] == expected
        if suffix:
            assert "truncated header 3" in proc.stderr
    call("pipeline", "guarded.json", "--input", chain_frames, "--batch-size", "2", reject=True)
    print("PASS streamed pipeline stage events, backpressure and truncated suffix")
    for kind, value in [
        ("i64", -9223372036854775808),
        ("bool", False),
        ("u64", 2**64 - 1),
        ("index", 2**64 - 1),
    ]:
        (work / "pass.brc").write_text(
            f"rule identity(x: {kind}): {kind} {{ return x }}"
        )
        stage = prepare("pass")
        save("passchain.json", {"schema": "brownie.pipeline/2", "stages": [stage] * 8})
        save("scalar", {"x": value})
        assert call("pipeline", "passchain.json", "--input", "scalar")["value"] == value
    (work / "idx.brc").write_text("rule identity(x: index): index { return x }")
    idx = prepare("idx")
    boundaries = [0, 2**63 - 1, 2**63, 2**64 - 1]
    for value in boundaries:
        assert run(idx, {"x": value})["value"] == value
    for value in (-1, 2**64):
        run(idx, {"x": value}, reject=True)
    frames.write_bytes(b"".join(framed(x.to_bytes(8, "little")) for x in boundaries))
    for size in (1, 3):
        result = subprocess.run(
            [
                sdk / "bin/brownie", "stream", idx["project"],
                "--deployment", idx["deployment"], "--policy", idx["policy"],
                "--run", idx["run"], "--input", frames, "--batch-size", str(size),
            ],
            cwd=work, capture_output=True, text=True, timeout=10, check=True,
        )
        assert [json.loads(line)["value"] for line in result.stdout.splitlines()] == boundaries
    print("PASS unsigned index limits, scalar and batch streams, pipeline")
    stages.reverse()
    save("chain.json", manifest)
    call("pipeline", "chain.json", "--input", "packet", reject=True)
    save("checkout-run.json", {"schema": "brownie.run/3"})
    run(checkout, {}, reject=True)
    (work / "sum.brc").write_text("rule sum(data: bytes): i32 { return 0 }")
    run(binary, b"abc", reject=True)
    print(
        "PASS v4 contracts, pipeline/2, typed records, bytes, match, try, arrays, edit, stale identities"
    )
    for width in (8, 16, 32, 64):
        kind = f"i{width}"
        minimum = -(1 << (width - 1))
        source = f"rule rem(x: {kind}, y: {kind}): {kind} {{ return x % y }}"
        (work / "rem.brc").write_text(source)
        rem = prepare("rem")
        overflow = run(rem, {"x": minimum, "y": -1})
        assert overflow["outcome"] == "trap" and overflow["error"] == 6
        assert overflow["offset"] == source.index("%") and overflow["fuel_used"] == 7
        assert run(rem, {"x": minimum + 1, "y": -1})["value"] == 0
        assert run(rem, {"x": -7, "y": 3})["value"] == -1
        assert run(rem, {"x": minimum, "y": 0})["error"] == 7
    print("PASS checked signed remainder at each integer width")
    for wrapper, arg, arms in (
        ("maybe[i32]", "some(7)", "some(y) { return -y } none { return 0 }"),
        ("result[i32,i32]", "err(7)", "ok(y) { return 0 } err(z) { return -z }"),
    ):
        source = (
            f"fn f(x: {wrapper}): {wrapper} {{ return -x }}\n"
            f"rule check(): i32 {{ match f({arg}) {{ {arms} }} }}"
        )
        diag = issue(source.encode())
        assert diag["code"] == "E0003" and diag["offset"] == source.index("-x")
        assert custom(source.replace("-x", "x"), {})["value"] == -7
    print("PASS reject wrapper negation and allow signed payload negation")
    assert custom("rule tiny(x: i8): i8 { return x + 1 }", {"x": 127})["error"] == 6
    assert custom("rule tiny(): i16 { return -32768 }", {})["value"] == -32768
    assert (
        custom("rule big(): u64 { return 18446744073709551615 }", {})["value"]
        == 2**64 - 1
    )
    assert custom("rule neg(): i64 { return -9223372036854775808 }", {})["value"] == -(
        2**63
    )
    assert (
        custom("rule down(x: u32): u16 { return narrow[u16](x) }", {"x": 65536})[
            "error"
        ]
        == 6
    )
    assert (
        custom("rule wrap8(x: u8): u8 { return wrap.add(x, 1) }", {"x": 255})["value"]
        == 0
    )
    assert (
        custom("rule sat8(x: i8): i8 { return sat.add(x, -1) }", {"x": -128})["value"]
        == -128
    )
    assert (
        custom("rule branch(x: i32): bool { return x == 0 || 4 / x > 0 }", {"x": 0})[
            "value"
        ]
        is True
    )
    assert custom("rule byte(x: bytes): u8 { return x[0] }", b"")["error"] == 14
    assert (
        custom("rule loop(x: i32): i32 { while x > 0 limit 4 {}\nreturn x }", {"x": 1})[
            "error"
        ]
        == 41
    )
    assert custom("rule fuel(x: i32): i32 { return x + 1 }", {"x": 1}, 2)["error"] == 8
    assert (
        custom(
            "fn find(x: i32): maybe[i32] { if x < 0 { return none }\nreturn some(x) }\n"
            "rule test(x: i32): i32 { match find(x) { some(n) { return n } none { return 0 } } }",
            {"x": -3},
        )["value"]
        == 0
    )
    print(
        "PASS checked integer and signed codec edges, explicit overflow, short circuit, limits, maybe"
    )
    fields = "".join(f"k{i}: u64be\n" for i in range(512))
    declarations = "".join(f"layout T{i} {{ v: u8 }}\n" for i in range(64))
    assert (
        custom(
            "layout Wide {\n" + fields + "}\nrule width(): index { return size[Wide] }",
            {},
        )["value"]
        == 4096
    )
    assert (
        custom(declarations + "rule width(): index { return size[T63] }", {})["value"]
        == 1
    )
    for code in [
        "rule t(b: bytes): i8 { return sum(i8, b) }",
        "rule t(b: bytes): index { return count(b, 256) }",
        "rule t(b: bytes): index { return find(b, true) }",
        "rule t(x: i32): i32 { return sum(i32, x) }",
        "layout P { x: u64le } rule t(b: bytes): i64 { return sum(i64, records[P](b).x) }",
        "layout P { x: i8 } rule t(b: bytes): i32 { return sum(i32, records[P](b).x) }",
        "layout P { x: i8 } rule t(b: bytes): index { return count(records[P](b).x, u8(1)) }",
        "layout P { x: u16le } rule t(b: bytes): u8 { return max(records[P](b).x) }",
        "layout P { x: u8 } rule t(b: bytes): index { return find(records[P](b).y, 1) }",
        "layout Wide {\n" + fields + "extra: u8 }\nrule f(): i32 { return 1 }",
        declarations + "layout Extra { v: i8 }\nrule f(): i32 { return 1 }",
        "layout P {} rule f(): i32 { return 1 }",
        "layout P { x: u16 } rule f(): i32 { return 1 }",
        "layout P { x: u8le } rule f(): i32 { return 1 }",
        "layout P { x: u8\nx: i8 } rule f(): i32 { return 1 }",
        "layout P { x: u8 } layout P { y: i8 } rule f(): i32 { return 1 }",
        "rule f(x: i32): u8 { return read.u8(x, 0) }",
        "rule f(x: bytes): u16 { return read.u16(x, 0) }",
        "rule f(x: bytes): index { return size[Missing] }",
        prefix + "v := read[Pair](x, 0)\nreturn v.missing }",
        prefix + "var v := read[Pair](x, 0)\nreturn v.b }",
        prefix + "for v in records[Pair](x) {}\nreturn v.b }",
        "module main;fn i32 evaluate(i32 x){return x;}",
        "rule test(x: i32): i32 { return x; }",
        "rule test(x: i32): i32 { return x as i32 }",
        "rule test(x: i32): i32 { x = 3\nreturn x }",
        "rule test(x: i32): i32 { if true { x := 3 }\nreturn x }",
        "rule test(x: i32): i32 { while true {}\nreturn x }",
        "rule test(x: i32): i32 { if true { return x } }",
        "rule test(x: i32): i32 { return x + true }",
        "rule test(x: i32): i32 { return test(x) }",
        "rule test(x: i32): i32 { return x }\nrule duplicate(): i32 { return 1 }",
        "rule test(x: i32): i32 { return try x }",
        (
            "fn f(a: edit[i32], b: slice[i32]): i32 { return b[0] }\n"
            "rule test(): i32 { var v: [1]i32 = [1]\nreturn f(edit v, v) }"
        ),
    ]:
        (work / "bad.brc").write_text(code)
        call("check", "bad.brc", reject=True)

    def long_rule(n):
        return "rule large(): i32 {\nvar x: i32 = 0\n" + "x += 1\n" * n + "return x\n}"

    assert custom(long_rule(1300), {})["value"] == 1300
    (work / "bad.brc").write_text(long_rule(1400))
    call("check", "bad.brc", reject=True)
    funcs = "".join(f"fn f{i}(): i32 {{ return {i} }}\n" for i in range(127))
    assert custom(funcs + "rule end(): i32 { return f126() }", {})["value"] == 126
    assert custom("rule exact(): i32 { return 42 }".ljust(65536), {})["value"] == 42
    (work / "bad.brc").write_text("rule big(): i32 { return 1 }".ljust(65537))
    call("check", "bad.brc", reject=True)
    print("PASS grammar rejections, 3903 instructions, 128 functions and 64 KiB source")


def check_contract_publication(work):
    contracts = runpy.run_path(str(ROOT / "tools/abi5/contracts.py"))
    spec = contracts["SPEC"]
    matrix = contracts["target_matrix"]
    parity = json.loads((spec / "parity.json").read_bytes())
    contract = json.loads((spec / "contract.json").read_bytes())
    for missing in ("target", "profile", "unsupported", "type", "fixed_sources"):
        declaration = json.loads((spec / "targets.json").read_bytes())
        typed = declaration["interfaces"]["typed"]
        if missing == "target":
            del declaration["targets"]["worker"]
        elif missing == "profile":
            typed["profiles"].remove("checkout")
        elif missing == "unsupported":
            declaration["interfaces"]["movement"]["unsupported"].remove("u64")
        elif missing == "type":
            typed["scalars"].remove("bool")
        else:
            del declaration["targets"]["single-worker"]["fixed_sources"]
        try:
            matrix(declaration, parity, contract)
        except ValueError:
            continue
        raise AssertionError(f"accepted missing {missing} declaration")
    publish = contracts["publish"]
    first, new, last = (work / name for name in ("cli.py", "instructions.md", "ir.fy"))
    first.write_text("original")
    first.chmod(0o755)
    last.write_text("local edits")
    changes = {first: "updated", new: "generated", last: "updated"}
    replace = Path.replace

    def fail_last(path, target):
        if target == last:
            raise OSError(28, "disk full")
        return replace(path, target)

    with patch.dict(publish.__globals__, ROOT=work):
        with patch.object(Path, "replace", fail_last):
            try:
                publish(changes)
            except OSError as exc:
                assert exc.errno == 28
            else:
                raise AssertionError("failed contract publication reported success")
        assert first.read_text() == "original" and last.read_text() == "local edits"
        assert not new.exists() and not list(work.glob(".abi5-contracts-*"))
        middle = work / "host.c"
        middle.write_text("uncommitted edits")
        original = OSError(28, "disk full")
        backups = []

        def fail_publish_and_restore(path, target):
            if target == last:
                raise original
            if target == middle and middle.read_text() == "replacement":
                backups.append(path)
                raise OSError(5, "restore failed")
            return replace(path, target)

        with patch.object(Path, "replace", fail_publish_and_restore):
            try:
                publish({first: "updated", new: "generated", middle: "replacement", last: "updated"})
            except OSError as exc:
                assert exc is original
                notes = "\n".join(exc.__notes__)
            else:
                raise AssertionError("incomplete contract rollback reported success")

        # Rollback must continue past the failed restore, preserving the only
        # remaining copy of the local edits and identifying it for recovery.
        assert first.read_text() == "original" and not new.exists()
        assert last.read_text() == "local edits" and middle.read_text() == "replacement"
        backup, = backups
        assert "restore failed" in notes and str(backup) in notes and str(middle) in notes
        backup.replace(middle)
        assert middle.read_text() == "uncommitted edits"
        print("PASS incomplete contract rollback, error context and manual recovery")

        publish(changes)
        assert all(path.read_text() == text for path, text in changes.items())
        assert first.stat().st_mode & 0o777 == 0o755
    print("PASS contract rollback, retry and executable mode")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("sdk", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        check_contract_publication(work)
        sdk = work / "sdk"
        shutil.copytree(args.sdk, sdk, symlinks=True)
        fuel_baseline(sdk)
        print("PASS native tick Fuel admission, measured spend and atomic stops")
        for source in (
            "abi5.c",
            "abi5_cells.c",
            "abi5_bulk.c",
            "abi5_dispatch.c",
            "abi5_encoding.c",
            "abi5_move_x.c",
            "abi5_engine.c",
            "abi5_tick.c",
            "abi5_batch.c",
            "abi5_composition.c",
            "abi5_deadline.c",
            "abi5_revoke.c",
            "abi5_route.c",
            "abi5_extensions.c",
            "abi5_proof.c",
            "abi5_images.c",
        ):
            subprocess.run(
                [
                    "gcc",
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-I" + str(sdk / "include"),
                    *(["-I" + str(sdk / "examples")] if source == "abi5_move_x.c" else []),
                    *(["-pthread"] if source in ("abi5_revoke.c", "abi5_route.c") else []),
                    sdk / source if source == "abi5_engine.c" else ROOT / "tests/embed" / source,
                    "-L" + str(sdk / "lib"),
                    "-l:libbrownie.so.5",
                    "-o",
                    work / "test",
                ],
                check=True,
            )
            if source == "abi5_images.c":
                for name, limit in [
                    ("shipping", 4096),
                    ("checkout", 8192),
                    ("ledger", 16384),
                ]:
                    row = subprocess.check_output(
                        [work / "test", sdk / "examples" / (name + ".brc"), "128"],
                        env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")),
                        text=True,
                    )
                    stats = dict(item.split("=") for item in row.split())
                    assert 0 < int(stats["bytes/image"]) <= limit, row
                    print("PASS", name, row.strip())
                continue
            subprocess.run(
                [work / "test"],
                env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")),
                check=True,
            )
        subprocess.run(
            ["cargo", "test", "--locked", "--offline"],
            cwd=sdk / "bindings/rust-v5",
            env=dict(
                os.environ,
                LD_LIBRARY_PATH=str(sdk / "lib"),
                RUSTFLAGS=f"-L native={sdk}/lib",
                CARGO_TARGET_DIR=str(work / "rust"),
            ),
            check=True,
        )
        exercise(sdk, work)
        verify_tick_replay(sdk)


if __name__ == "__main__":
    main()
