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

        def call(*args, reject=False, blocked=False):
            result = subprocess.run(
                [cli, *args],
                cwd=root,
                text=True,
                capture_output=True,
                timeout=90 if "--suite" in args else 15,
                check=False,
            )
            if reject:
                assert result.returncode == 2 and "error:" in result.stderr, result
                return None
            assert result.returncode == (3 if blocked else 0), (
                result.stderr,
                result.stdout[:600],
            )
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

        def trace(candidate, active="active", *, values=False):
            return call(
                "tick-replay",
                "case.json",
                active,
                candidate,
                "--inputs",
                "inputs.json",
                "--trace",
                *(["--show-values"] if values else []),
            )

        for folder, first, second in [
            ("active", "return x + dx", "return x - dx"),
            ("value", "return x - dx", "return x - dx"),
            ("fuel", "return x + dx + 0", "return x - dx"),
            ("early", "fail Blocked", "return x - dx"),
            ("late", "return x + dx", "fail Blocked"),
            ("hidden", "return x - dx", "fail Blocked"),
            ("reason", "return x + dx", "  fail Denied"),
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
        save("observed.json", case["observed"])
        imported = call(
            "tick-record",
            "tick.json",
            "active",
            "--observed",
            "observed.json",
            "--inputs",
            "inputs.json",
        )
        assert imported == case
        # Binding an observation must not overwrite it with an offline execution.
        save("observed.json", {**case["observed"], "spent": 1})
        altered = call(
            "tick-record",
            "tick.json",
            "active",
            "--observed",
            "observed.json",
            "--inputs",
            "inputs.json",
        )
        assert altered["observed"]["spent"] == 1
        assert altered["input_digest"] == case["input_digest"]
        target = (
            "native"
            if json.loads((sdk / "receipt.json").read_text())["profile"] == "native"
            else "reference"
        )
        entry = {
            "id": "first",
            "case": "case.json",
            "inputs": "inputs.json",
            "required": True,
            "expected": [],
            "max_fuel_delta": 0,
        }

        def suite(
            candidate="active",
            active="active",
            *,
            cases=None,
            targets=None,
            swap=False,
            strict=False,
            blocked=False,
        ):
            save(
                "suite.json",
                {
                    "schema": "brownie.tick-suite/1",
                    **({"profile": "strict"} if strict else {}),
                    "required_targets": targets or [target],
                    "cases": cases or [entry],
                },
            )
            report = call(
                "tick-replay",
                "--suite",
                "suite.json",
                active,
                candidate,
                *(["--candidate-sdk", sdk.resolve()] if swap else []),
                blocked=blocked,
            )
            assert report["eligible"] is not blocked
            assert "12345678" not in json.dumps(report)
            return report

        def strict_entry(candidate, baseline):
            return {**entry, "input_digest": baseline["input_digest"],
                    "candidate_digest": candidate["candidate_digest"]}

        many = suite(cases=[{**entry, "id": str(i)} for i in range(1000)])
        assert many["denominator"] == 1000 and many["counts"] == {"matched": 1000}
        assert many["preparations"] == 2 and many["mode"] == "rules"
        reviewed = strict_entry(many["results"][0], case)
        strict = suite(strict=True, cases=[reviewed], swap=True)
        assert strict["results"][0]["trace_source"] == "offline_replay"
        for field in ("input_digest", "candidate_digest"):
            save("suite.json", {
                "schema": "brownie.tick-suite/1", "profile": "strict",
                "required_targets": [target],
                "cases": [{k: v for k, v in reviewed.items() if k != field}],
            })
            call("tick-replay", "--suite", "suite.json", "active", "active", reject=True)
            wrong = {**reviewed, field: "0" * 64}
            suite(strict=True, cases=[wrong], blocked=True)
        save("case.json", {**case, "input_digest": None})
        assert suite(strict=True, cases=[reviewed], blocked=True)["counts"] == {"missing_input": 1}
        save("case.json", case)
        fuel = suite("fuel", blocked=True)["first_blocker"]
        allowance = strict_entry(fuel, case)
        assert suite("fuel", strict=True, cases=[allowance], blocked=True)["first_blocker"]["max_fuel_delta"] == 2
        suite("fuel", strict=True, cases=[{**allowance, "max_fuel_delta": 2}])
        both = suite(swap=True)
        assert both["mode"] == "sdk" and both["preparations"] == 4
        assert suite("value", swap=True, blocked=True)["counts"] == {"incomparable": 1}
        assert (
            suite(targets=[target, "web"], blocked=True)["first_blocker"]["status"]
            == "target_unavailable"
        )
        changed = suite("value", blocked=True)
        assert changed["first_blocker"]["changes"] == ["0.value", "1.value"]
        accepted = suite("value", cases=[{**entry, "expected": ["0.value", "1.value"]}])
        assert accepted["bindings"]["allowances"] != changed["bindings"]["allowances"]
        pinned = {
            **entry,
            "expected": ["0.value", "1.value"],
            "candidate_digest": changed["first_blocker"]["candidate_digest"],
        }
        suite("value", cases=[pinned])
        suite("value", cases=[{**pinned, "candidate_digest": "0" * 64}], blocked=True)
        print(
            "PASS offline suite approval, 1000 cases / 2 plans, isolated SDK comparison and exact candidate digest"
        )
        assert accepted["sha256"] != changed["sha256"]
        assert suite("fuel", blocked=True)["first_blocker"]["max_fuel_delta"] == 2
        suite("fuel", cases=[{**entry, "max_fuel_delta": 2}])
        absent = {**entry, "id": "absent", "inputs": "missing.json"}
        assert (
            suite(cases=[entry, absent], blocked=True)["first_blocker"]["id"]
            == "absent"
        )
        assert suite(cases=[entry, {**absent, "required": False}])["counts"] == {
            "matched": 1,
            "missing_input": 1,
        }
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
        assert "trace" not in replay("active") and "trace" not in case
        call(
            "tick-replay", "case.json", "active", "value", "--show-values", reject=True
        )
        same = trace("active")["trace"]
        assert same["first_difference"] is None and not same["changes"]
        assert same["comparable"] == {"start": 0, "end_exclusive": 2}
        result = trace("value")
        assert result["classification"] == "value_changed"
        assert result["trace"]["source"] == "offline_replay"
        assert result["trace"]["schema"] == "brownie.tick-trace/1"
        assert not result["trace"]["values_included"]
        assert result["trace"]["first_difference"] == {"index": 0, "plan": "a"}
        for side in ("observed", "active", "candidate"):
            assert "values" not in result[side]
        assert "12345678" not in json.dumps(result) and "12345679" not in json.dumps(
            result
        )
        first, second = result["trace"]["changes"]
        assert first["fields"] == second["fields"] == ["value"]
        assert (
            second["previous"] == "x" and second["index"] == 1 and second["plan"] == "b"
        )
        detailed = trace("value", values=True)
        assert detailed["trace"]["values_included"]
        assert detailed["trace"]["changes"][1]["candidate"]["value"] == "123456784"
        assert detailed["observed"] == case["observed"]
        assert "123456789" not in json.dumps(detailed)
        assert trace("fuel")["trace"]["changes"][0]["fields"] == ["fuel_used"]
        missing = call("tick-replay", "case.json", "absent", "absent", "--trace")
        assert (
            missing["classification"] == "missing_input"
            and missing["trace"]["comparable"] is None
        )
        assert "values" not in missing["observed"] and "candidate" not in missing
        assert trace("different")["trace"]["comparable"] is None
        altered = {**case, "observed": {**case["observed"], "spent": 1}}
        save("case.json", altered)
        mismatch = trace("absent")
        assert (
            mismatch["reason"] == "active_not_reproduced"
            and "candidate" not in mismatch
        )
        assert (
            "values" not in mismatch["active"]
            and mismatch["trace"]["comparable"] is None
        )
        save("case.json", case)
        save("inputs.json", {**data, "r1": {"dx": 3}})
        assert replay("value")["classification"] == "input_changed"
        assert suite(blocked=True)["counts"] == {"input_changed": 1}
        assert trace("value")["trace"]["comparable"] is None
        save("inputs.json", data)
        record("late")
        hidden = trace("hidden", "late")
        assert hidden["classification"] == "equal"
        assert suite("hidden", "late", blocked=True)["first_blocker"]["changes"] == [
            "0.value"
        ]
        assert hidden["trace"]["first_difference"] == {"index": 0, "plan": "a"}
        assert not hidden["trace"]["summary_changes"]
        assert "123456" not in json.dumps(hidden)
        revealed = trace("hidden", "late", values=True)
        assert revealed["active"]["values"] == revealed["candidate"]["values"] == []
        assert revealed["trace"]["changes"][0]["active"] == {"value": "123456792"}
        changed = trace("reason", "late")["trace"]
        assert changed["first_difference"] == {"index": 1, "plan": "b"}
        assert changed["changes"][0]["fields"] == ["reason", "offset"]
        assert changed["changes"][0]["candidate"]["reason"] == "Denied"
        record("early")
        moved = replay("late", "early")
        assert moved["classification"] == "failure_moved"
        assert moved["active"]["index"] == 0 and moved["candidate"]["index"] == 1
        assert not moved["candidate"]["values"] and not moved["candidate"]["committed"]
        shifted = trace("late", "early")["trace"]
        assert shifted["active_events"] == 1 and shifted["candidate_events"] == 2
        assert shifted["comparable"]["end_exclusive"] == 1
        assert {"index", "spent"} <= set(shifted["summary_changes"])
        assert {"outcome", "fuel_used", "error", "reason", "offset"} <= set(
            shifted["changes"][0]["fields"]
        )
        # A malformed dependency would raise if either side executed past its stop.
        save("inputs.json", {**data, "r1": None})
        record("early")
        stopped = trace("early", "early")
        assert (
            stopped["classification"] == "equal"
            and stopped["trace"]["candidate_events"] == 1
        )
        save("inputs.json", data)
        tick["fuel"] = "9"
        save("tick.json", tick)
        case = record()
        jsonschema.validate(
            case, json.loads((sdk / "schemas/v5/tick-replay.schema.json").read_bytes())
        )
        assert case["observed"]["index"] == 1 and case["observed"]["spent"] == 5
        assert replay("active")["classification"] == "budget_deferred"
        assert suite(blocked=True)["counts"] == {"budget_deferred": 1}
        assert suite(strict=True, cases=[reviewed], blocked=True)["counts"] == {"budget_deferred": 1}
        deferred = trace("active")["trace"]
        assert (
            deferred["comparable"]["end_exclusive"] == 1
            and deferred["first_difference"] is None
        )
        boundary = trace("late")["trace"]
        assert boundary["first_difference"] == {"index": 1, "plan": "b"}
        assert not boundary["changes"] and "stop" in boundary["summary_changes"]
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
        timeout = call("tick-replay", "case.json", "absent", "absent", "--trace")
        assert timeout["classification"] == "observed_deadline"
        assert suite(blocked=True)["counts"] == {"observation_only": 1}
        save("case.json", call("tick-record", "tick.json", "active", "--observed",
                               "observed.json", "--inputs", "inputs.json"))
        assert suite(strict=True, cases=[reviewed], blocked=True)["counts"] == {"observation_only": 1}
        assert timeout["trace"]["comparable"] is None and timeout["observed"]["unknown"]
        assert "active" not in timeout and "candidate" not in timeout
        save("observed.json", {**observed, "committed": True})
        call(
            "tick-record",
            "tick.json",
            "active",
            "--observed",
            "observed.json",
            reject=True,
        )
        # A full-size tick with one difference at the final event.
        last = tick["steps"][0]
        save(
            "tick.json",
            {
                **tick,
                "fuel": str(4096 * 5),
                "steps": [{**last, "plan": "b"}] * 4095 + [last],
            },
        )
        record()
        final = trace("value")["trace"]
        assert final["first_difference"] == {"index": 4095, "plan": "a"}
        assert (
            final["comparable"]["end_exclusive"] == 4096 and len(final["changes"]) == 1
        )
        save("tick.json", tick)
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
        record("large")
        refused = trace("small", "large")
        assert (
            refused["classification"] == "incomparable"
            and refused["candidate"]["unknown"]
        )
        assert refused["trace"]["comparable"] == {"start": 0, "end_exclusive": 0}
        assert refused["trace"]["first_difference"] == {"index": 0, "plan": "read"}
        assert (
            not refused["trace"]["changes"]
            and "unknown" in refused["trace"]["summary_changes"]
        )
        save("inputs.json", {"packet": {"hex": ""}})
        result = record("small")
        assert (
            result["observed"]["stop"] == "trap" and result["observed"]["error"] == 14
        )
        assert replay("large", "small")["classification"] == "equal"
    print(
        "PASS offline trace, hidden prefix, concurrent changes, redaction and stop boundaries"
    )
    print(
        "PASS selected tick replay, dependency, stage shift, Fuel, missing input and observed deadlines"
    )
