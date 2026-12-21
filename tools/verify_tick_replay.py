"""Run the packaged tick recorder and verifier on reviewed test fixtures."""

import json
import subprocess
import tempfile
from pathlib import Path

import jsonschema


def verify_tick_replay(sdk):
    cli = sdk.resolve() / "bin/brownie"
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)

        def call(*args, reject=False):
            result = subprocess.run(
                [cli, *args],
                cwd=root,
                text=True,
                capture_output=True,
                timeout=15,
                check=False,
            )
            if reject:
                assert result.returncode == 2 and "error:" in result.stderr, result
                return None
            assert result.returncode == 0, result.stderr
            return json.loads(result.stdout)

        def save(path, data):
            (root / path).write_text(json.dumps(data))

        def prepare(folder, name, body, kind="i32"):
            (root / folder).mkdir(exist_ok=True)
            src = root / "rule.brc"
            src.write_text(f"rule f(x: {kind}, dx: {kind}): {kind} {{ {body} }}")
            dest = root / folder / name
            call(
                "prepare",
                src,
                "--output",
                dest,
                "--require-proof",
                "--generation",
                "9007199254740993",
            )
            policy = json.loads((dest / "policy.draft.json").read_text())["policy"]
            assert policy["capabilities"] == []
            save(dest / "policy.json", policy)

        def record(active="active"):
            result = call("tick-record", "tick.json", active, "--inputs", "inputs.json")
            save("case.json", result)
            return result

        def replay(candidate, active="active"):
            return call(
                "tick-replay", "case.json", active, candidate, "--inputs", "inputs.json"
            )

        for folder, first, second in [
            ("active", "return x + dx", "return x - dx"),
            ("value", "return x - dx", "return x - dx"),
            ("fuel", "return x + dx + 0", "return x - dx"),
            ("early", "fail Blocked", "return x - dx"),
            ("late", "return x + dx", "fail Blocked"),
        ]:
            prepare(folder, "a", first)
            prepare(folder, "b", second)
        prepare("different", "a", "return x + dx", "i64")
        prepare("different", "b", "return x - dx")
        tick = {
            "schema": "brownie.tick/1",
            "fuel": "20",
            "steps": [
                {"plan": "a", "input": "r0", "cap": 10, "previous": None},
                {"plan": "b", "input": "r1", "cap": 10, "previous": "x"},
            ],
        }
        data = {"r0": {"x": 123456789, "dx": 3}, "r1": {"dx": 2}}
        save("tick.json", tick)
        save("inputs.json", data)
        case = record()
        jsonschema.validate(
            case, json.loads((sdk / "schemas/v5/tick-replay.schema.json").read_bytes())
        )
        assert case["observed"]["values"] == ["123456792", "123456790"]
        assert case["plans"]["a"]["generation"] == "9007199254740993"
        assert "123456789" not in json.dumps(case)
        for folder, expected in [
            ("active", "equal"),
            ("value", "value_changed"),
            ("fuel", "fuel_only"),
            ("different", "incomparable"),
        ]:
            result = replay(folder)
            assert result["classification"] == expected and result["reproduced"], result
        assert (
            call("tick-replay", "case.json", "active", "value")["classification"]
            == "missing_input"
        )
        assert replay("active", "value")["reason"] == "active_changed"
        save("inputs.json", {**data, "r1": {"dx": 3}})
        assert replay("value")["classification"] == "input_changed"
        save("inputs.json", data)
        record("early")
        moved = replay("late", "early")
        assert moved["classification"] == "failure_moved"
        assert moved["active"]["index"] == 0 and moved["candidate"]["index"] == 1
        assert not moved["candidate"]["values"] and not moved["candidate"]["committed"]
        tick["fuel"] = "9"
        save("tick.json", tick)
        case = record()
        jsonschema.validate(
            case, json.loads((sdk / "schemas/v5/tick-replay.schema.json").read_bytes())
        )
        assert case["observed"]["index"] == 1 and case["observed"]["spent"] == 5
        assert replay("active")["classification"] == "budget_deferred"
        observed = {
            **case["observed"],
            "stop": "deadline",
            "error": 6,
            "unknown": True,
            "index": None,
        }
        save("observed.json", observed)
        save(
            "case.json",
            call("tick-record", "tick.json", "active", "--observed", "observed.json"),
        )
        result = call("tick-replay", "case.json", "absent", "absent")
        assert (
            result["classification"] == "observed_deadline" and not result["reproduced"]
        )
        assert result["observed"]["unknown"] and result["observed"]["spent"] == 5
        save("observed.json", {**observed, "committed": True})
        call(
            "tick-record",
            "tick.json",
            "active",
            "--observed",
            "observed.json",
            reject=True,
        )
        (root / "active/a/policy.json").unlink()
        call(
            "tick-record", "tick.json", "active", "--inputs", "inputs.json", reject=True
        )
        tick["steps"][0]["plan"] = "../active"
        save("tick.json", tick)
        call(
            "tick-record", "tick.json", "active", "--inputs", "inputs.json", reject=True
        )
        # Keep host refusal distinct from a guest bounds trap.
        (root / "packet.brc").write_text(
            "rule read_packet(packet: bytes): i32 { return i32(packet[0]) }"
        )
        for key, limit in [("small", 1), ("large", 8)]:
            dest = root / key / "read"
            dest.parent.mkdir()
            call(
                "prepare",
                "packet.brc",
                "--input-bytes",
                str(limit),
                "--require-proof",
                "--output",
                dest,
            )
            policy = json.loads((dest / "policy.draft.json").read_text())["policy"]
            assert policy["capabilities"] == []
            save(dest / "policy.json", policy)
        save(
            "tick.json",
            {
                "schema": "brownie.tick/1",
                "fuel": "100",
                "steps": [
                    {"plan": "read", "input": "packet", "cap": 100, "previous": None}
                ],
            },
        )
        save("inputs.json", {"packet": {"hex": "0102"}})
        result = record("small")
        assert result["observed"]["stop"] == "host" and result["observed"]["unknown"]
        assert replay("large", "small")["classification"] == "incomparable"
        save("inputs.json", {"packet": {"hex": ""}})
        result = record("small")
        assert (
            result["observed"]["stop"] == "trap" and result["observed"]["error"] == 14
        )
        assert replay("large", "small")["classification"] == "equal"
    print(
        "PASS selected tick replay, dependency, stage shift, Fuel, missing input and observed deadlines"
    )
