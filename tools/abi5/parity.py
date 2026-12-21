"""Run generated one-request ticks against packaged ABI 5 libraries."""

import ctypes
import json
import struct
import subprocess
from pathlib import Path


def library_rows(sdk, spec):
    lib = ctypes.CDLL(str(sdk / "lib/libbrownie.so.5"))
    rows = []
    previous = 0
    try:
        for vector in spec["vectors"]:
            profile = spec["profiles"][vector["profile"]]
            source = vector["source"].encode()
            signature = bytes.fromhex(profile["signature"])
            cells = b"".join(
                int(x).to_bytes(8, "little", signed=int(x) < 0) for x in vector["cells"]
            )
            fuel = vector["fuel"]
            # Request, cells, staged event and report precede the source.
            event, report, start = 96, 200, 328
            data = bytearray(start) + source + signature
            arena = (ctypes.c_uint8 * len(data)).from_buffer(data)
            status = lib.bc5_engine_prepare(
                previous,
                arena,
                len(data),
                start,
                len(source),
                start + len(source),
                len(signature),
                fuel,
                1000,
                len(cells),
                event,
            )
            if status:
                raise ValueError((vector["id"], "prepare", status))
            (handle,) = struct.unpack_from("<I", data, event)
            old, previous = previous, handle
            assert handle and handle != old
            if old:
                stale = lib.bc5_engine_execute(
                    old, arena, len(data), 16, len(cells), event
                )
                if stale != 4:
                    raise ValueError(
                        (vector["id"], "expected stale handle denial", stale)
                    )
            struct.pack_into("<IIII", data, 0, handle, 16, len(cells), fuel)
            data[16 : 16 + len(cells)] = cells
            sentinel = bytes([165]) * 104
            data[event:report] = sentinel
            status = lib.bc5_engine_tick(
                arena, len(data), 0, 1, ctypes.c_uint64(fuel), event, report
            )
            assert status == 0
            state, index, status, unknown, spent = struct.unpack_from(
                "<IIIIQ", data, report
            )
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
                    "generation_change": "replaced" if old else "initial",
                }
            )
    finally:
        if previous and lib.bc5_engine_release(previous):
            raise RuntimeError("parity plan release failed")
    return rows


def compare(spec, baseline, rows, supported):
    business = spec["business"]
    fields = business + spec["precision"]
    unsupported, differences = [], []
    first_business = None
    for number, (vector, left, right) in enumerate(
        zip(spec["vectors"], baseline, rows, strict=True), 1
    ):
        if vector["profile"] not in supported:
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


def check_comparison(spec, baseline):
    """Exercise same-outcome differences using actual engine events."""
    indexes = {v["id"]: i for i, v in enumerate(spec["vectors"])}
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
        report = compare(spec, baseline, changes, spec["profiles"])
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
    report = compare(spec, baseline, changes, spec["profiles"])
    assert report["first_strict"] == 1 and report["first_business"] == 2
    assert set(report["differences"][0]["fields"]) == {
        "offset",
        "committed",
        "completed",
        "generation_change",
    }
    try:
        compare(spec, baseline, [None, *baseline[1:]], spec["profiles"])
    except ValueError:
        pass
    else:
        raise AssertionError("missing supported row")


def verify(native, reference, web):
    path = Path("spec/parity.json")
    content = (native / path).read_bytes()
    assert (
        content
        == (reference / path).read_bytes()
        == (Path(__file__).parent / path).read_bytes()
    )
    spec = json.loads(content)
    baseline = library_rows(native, spec)
    check_comparison(spec, baseline)
    reports = {
        "reference": compare(
            spec, baseline, library_rows(reference, spec), spec["profiles"]
        )
    }
    if web:
        runner = Path(__file__).resolve().parents[1] / "web/verify.cjs"
        result = json.loads(
            subprocess.check_output(["node", runner, "--vectors", native], timeout=90)
        )
        reports["scalar"] = compare(
            spec, baseline, result["scalar"], {"move_x", "checkout", "i64", "bool"}
        )
        for target in ("direct", "worker"):
            reports[target] = compare(spec, baseline, result[target], {"move_x"})
    print(json.dumps(reports), flush=True)
    if any(report["differences"] for report in reports.values()):
        raise SystemExit("cross-platform result mismatch")
