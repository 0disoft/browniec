"""Run generated one-request ticks against packaged ABI 5 libraries."""

import ctypes
import json
import struct
import subprocess
from pathlib import Path

from abi5.contracts import target_matrix


def library_rows(sdk, spec, *, fixed=False):
    lib = ctypes.CDLL(str(sdk / "lib/libbrownie.so.5"))
    rows = []
    handles = {}
    try:
        for vector in spec["vectors"]:
            profile = spec["profiles"][vector["profile"]]
            source = vector["source"].encode()
            signature = bytes.fromhex(profile["signature"])
            cells = (
                bytes.fromhex(vector["hex"]) * vector.get("repeat", 1)
                if "hex" in vector
                else b"".join(
                    int(x).to_bytes(8, "little", signed=int(x) < 0)
                    for x in vector["cells"]
                )
            )
            fuel = vector["fuel"]
            # Request, cells, staged event and report precede the source.
            event, report, start = 96, 200, 328
            limit = vector.get("input_bytes", len(cells))
            payload = start + len(source) + len(signature)
            data = bytearray(start) + source + signature + cells
            arena = (ctypes.c_uint8 * len(data)).from_buffer(data)
            # Movement keeps one approved engine per source instead of
            # replacing a single slot on every row.
            key = (source, signature, limit) if fixed else None
            old = handles.get(key, 0)
            if fixed and old:
                handle = old
                change = "retained"
            else:
                status = lib.bc5_engine_prepare(
                    old, arena, len(data), start, len(source), start + len(source),
                    len(signature), 5 if fixed else fuel, 1000, limit, event,
                )
                if status:
                    raise ValueError((vector["id"], "prepare", status))
                (handle,) = struct.unpack_from("<I", data, event)
                assert handle and handle not in handles.values()
                handles[key] = handle
                change = "replaced" if old else "initial"
                if old:
                    stale = lib.bc5_engine_execute(
                        old, arena, len(data), payload, len(cells), event
                    )
                    if stale != 4:
                        raise ValueError(
                            (vector["id"], "expected stale handle denial", stale)
                        )
            struct.pack_into("<IIII", data, 0, handle, payload, len(cells), fuel)
            sentinel = bytes([165]) * 104
            data[event:report] = sentinel
            status = lib.bc5_engine_tick(
                arena, len(data), 0, 1, ctypes.c_uint64(fuel), event, report
            )
            assert status == 0
            state, index, status, unknown, spent = struct.unpack_from(
                "<IIIIQ", data, report
            )
            if len(cells) > limit:
                assert (state, index, status, unknown, spent) == (3, 0, 4, 1, 0)
                assert data[event:report] == sentinel
                rows.append(
                    {
                        "output": profile["output"],
                        "outcome": "denied",
                        "value": None,
                        "error": status,
                        "reason": None,
                        "fuel_used": None,
                        "offset": None,
                        "completed": 0,
                        "committed": False,
                        "generation_change": change,
                    }
                )
                continue
            assert state in (0, 2) and not status and not unknown
            committed = state == 0
            if not committed:
                assert data[event:report] == sentinel
                event = report + 24
            observed, outcome, error, offset, bits, used = struct.unpack_from(
                "<IIII8sQ", data, event
            )
            assert observed == handle and spent == used
            kind = profile["output"]
            value = int.from_bytes(bits, "little", signed=kind.startswith("i"))
            reason = data[event + 32 : event + 97].split(b"\0", 1)[0].decode()
            rows.append(
                {
                    "output": kind,
                    "outcome": ["return", "fail", "trap"][outcome],
                    "value": None if outcome else str(value),
                    "error": error,
                    "reason": reason or None,
                    "fuel_used": str(used),
                    "offset": offset,
                    "completed": index + int(not committed),
                    "committed": committed,
                    "generation_change": change,
                }
            )
    finally:
        statuses = [lib.bc5_engine_release(h) for h in handles.values()]
        if any(statuses):
            raise RuntimeError("parity plan release failed")
    return rows


def compare(spec, baseline, rows, eligibility):
    if set(eligibility) != {v["id"] for v in spec["vectors"]} or not set(
        eligibility.values()
    ) <= {"supported", "unsupported"}:
        raise ValueError("incomplete or invalid eligibility")
    business = spec["business"]
    fields = business + spec["precision"]
    unsupported, differences = [], []
    first_business = None
    for number, (vector, left, right) in enumerate(
        zip(spec["vectors"], baseline, rows, strict=True), 1
    ):
        if eligibility[vector["id"]] == "unsupported":
            if right is not None:
                raise ValueError(vector["id"])
            unsupported.append(vector["id"])
            continue
        if (
            not isinstance(right, dict)
            or set(right) != set(fields)
            or set(left) != set(fields)
        ):
            raise ValueError(f"invalid event at row {number}")
        delta = {
            k: [left[k], right[k]]
            for k in fields
            if type(left[k]) is not type(right[k]) or left[k] != right[k]
        }
        if delta:
            changed = [k for k in business if k in delta]
            if changed and first_business is None:
                first_business = number
            differences.append(
                {
                    "row": number,
                    "id": vector["id"],
                    "business": changed,
                    "fields": delta,
                }
            )
    return {
        "compared": len(rows) - len(unsupported),
        "unsupported_count": len(unsupported),
        "unsupported": unsupported,
        "first_business": first_business,
        "first_strict": differences[0]["row"] if differences else None,
        "differences": differences,
    }


def check_comparison(spec, baseline, eligibility):
    """Exercise same-outcome differences using actual engine events."""
    indexes = {v["id"]: i for i, v in enumerate(spec["vectors"])}
    for name, reason in [
        ("empty", "Truncated"),
        ("short-header", "Truncated"),
        ("checksum", "InvalidChecksum"),
        ("duplicate", "InvalidOrder"),
        ("too-many", "TooManyItems"),
        ("partial", "InvalidLength"),
        ("rule-length", "InvalidLength"),
    ]:
        event = baseline[indexes[name]]
        assert event["outcome"] == "fail" and event["reason"] == reason
        assert (
            event["offset"]
            == spec["vectors"][indexes[name]]["source"].index("fail " + reason) + 5
        )
    assert baseline[indexes["ledger-ok"]]["value"] == "18640"
    assert baseline[indexes["full"]]["value"] == "596480"
    assert baseline[indexes["host-limit"]]["outcome"] == "denied"
    assert baseline[indexes["web-limit"]]["value"] == str(65536 * 255)
    trap = baseline[indexes["bounds-trap"]]
    assert trap["outcome"] == "trap" and trap["error"] == 14 and trap["offset"] > 0
    for kind in ("i64", "u64"):
        i = indexes[kind]
        assert baseline[i]["value"] == spec["vectors"][i]["cells"][0]
    for name, other, field in [
        ("add", "subtract", "value"),
        ("blocked", "denied", "reason"),
        ("overflow", "zero-divisor", "error"),
        ("add", "extra-work", "fuel_used"),
    ]:
        i = indexes[name]
        left, right = baseline[i], baseline[indexes[other]]
        assert left["outcome"] == right["outcome"]
        changes = baseline.copy()
        changes[i] = {**left, field: right[field]}
        report = compare(spec, baseline, changes, eligibility)
        assert report["first_strict"] == i + 1
        assert report["first_business"] == (None if field == "fuel_used" else i + 1)
        assert list(report["differences"][0]["fields"]) == [field]
    changes = baseline.copy()
    changes[0] = {
        **changes[0],
        "offset": 1,
        "committed": False,
        "completed": 0,
        "generation_change": "retained",
    }
    changes[1] = {**changes[1], "output": "i64"}
    report = compare(spec, baseline, changes, eligibility)
    assert report["first_strict"] == 1 and report["first_business"] == 2
    assert set(report["differences"][0]["fields"]) == {
        "offset",
        "committed",
        "completed",
        "generation_change",
    }
    first = spec["vectors"][0]["id"]
    incomplete = eligibility.copy()
    del incomplete[first]
    for rows, statuses in (
        ([None, *baseline[1:]], eligibility),
        (baseline, incomplete),
        (baseline, {**eligibility, first: "unsupported"}),
        (baseline, {**eligibility, first: "error"}),
    ):
        try:
            compare(spec, baseline, rows, statuses)
        except ValueError:
            continue
        raise AssertionError("accepted missing event or invalid target status")


def movement_baseline(native, spec, baseline, eligibility):
    vectors = [v for v in spec["vectors"] if eligibility[v["id"]] == "supported"]
    if not {"add", "subtract", "overflow"} <= {v["id"] for v in vectors}:
        raise ValueError("incomplete fixed movement coverage")
    events = library_rows(native, {**spec, "vectors": vectors}, fixed=True)
    fixed = {v["id"]: e for v, e in zip(vectors, events, strict=True)}
    expected = []
    for vector, original in zip(spec["vectors"], baseline, strict=True):
        event = fixed.get(vector["id"], original)
        if event != {**original, "generation_change": event["generation_change"]}:
            raise ValueError(f"fixed native event differs: {vector['id']}")
        expected.append(event)
    return expected


def verify(native, reference, web, web_dir=None):
    def load(name):
        path = Path("spec") / name
        content = (native / path).read_bytes()
        if (
            content != (reference / path).read_bytes()
            or content != (Path(__file__).parent / path).read_bytes()
        ):
            raise ValueError(f"inconsistent SDK {name}")
        return json.loads(content)

    spec = load("parity.json")
    matrix = load("target-matrix.json")

    if matrix != target_matrix(load("targets.json"), spec, load("contract.json")):
        raise ValueError("stale target matrix")
    baseline = library_rows(native, spec)
    check_comparison(spec, baseline, matrix["native"])
    reports = {
        "reference": compare(
            spec, baseline, library_rows(reference, spec), matrix["reference"]
        )
    }
    if web:
        runner = Path(__file__).resolve().parents[1] / "web/verify.cjs"
        command = ["node", runner, "--vectors", native, "--sdk", native]
        if web_dir is not None:
            command.extend(["--web-dir", web_dir])
        # Supplemental probes keep the published parity IDs stable.
        echo = next(v for v in spec["vectors"] if v["id"] == "u64")
        values = [
            0,
            2**53 - 1,
            2**53,
            2**53 + 1,
            2**63 - 1,
            2**63,
            2**63 + 1,
            2**64 - 1,
        ]
        extra = [{**echo, "id": f"unsigned-{x}", "cells": [str(x)]} for x in values]
        extra.append(
            {
                **echo,
                "id": "unsigned-overflow",
                "source": "rule echo(x: u64): u64 { return x + x }",
            }
        )
        extended = {**spec, "vectors": spec["vectors"] + extra}
        observed = library_rows(native, extended)
        assert observed[: len(baseline)] == baseline
        assert [e["value"] for e in observed[len(baseline) : -1]] == [
            str(x) for x in values
        ]
        assert observed[-1]["outcome"] == "trap" and observed[-1]["error"] == 6
        result = json.loads(
            subprocess.check_output(
                [*command, "--wide-vectors"],
                input=json.dumps(extra).encode(),
                timeout=90,
            )
        )
        for target in ("scalar", "typed-worker", "direct", "worker", "single-worker"):
            rows = result[target]
            if target in ("scalar", "typed-worker"):
                if rows[len(baseline) :] != observed[len(baseline) :]:
                    raise ValueError(f"{target}: unsigned boundary mismatch")
                rows = rows[: len(baseline)]
            expected = baseline
            if target == "single-worker":
                expected = movement_baseline(native, spec, baseline, matrix[target])
            reports[target] = compare(spec, expected, rows, matrix[target])
    print(json.dumps(reports), flush=True)
    if any(report["differences"] for report in reports.values()):
        raise SystemExit("cross-platform result mismatch")
