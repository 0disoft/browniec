"""Two independent requests, measured with the packaged ABI 5 engine."""

import ctypes
import json
import struct
import sys
from pathlib import Path

# brownie_engine_v1.h: requests, two output events, report and input payload.
EVENT = 32
EVENT_SIZE = 104
REPORT = EVENT + 2 * EVENT_SIZE
INPUT = REPORT + 128
SENTINEL = b"\xa5" * (2 * EVENT_SIZE)


def event(data, offset, handle):
    key, kind, error, site, value, fuel = struct.unpack_from("<IIIIqQ", data, offset)
    assert key == handle and kind in (0, 1, 2)
    reason = data[offset + 32 : offset + 97].split(b"\0", 1)[0].decode()
    return {
        "outcome": ("return", "fail", "trap")[kind],
        "value": None if kind else str(value),
        "error": error,
        "offset": site,
        "reason": reason or None,
        "fuel_used": fuel,
    }


def measure(lib, sdk, profiles, name, rows, failure, bound):
    profile = profiles["move_x" if name == "move_x_v1" else name]
    source = (sdk / "examples" / (name + ".brc")).read_bytes()
    signature = bytes.fromhex(profile["signature"])
    width = len(rows[0]) * 8
    data = bytearray(INPUT + 2 * width) + source + signature
    arena = (ctypes.c_uint8 * len(data)).from_buffer(data)
    start = INPUT + 2 * width

    def prepare(grant):
        return lib.bc5_engine_prepare(
            0,
            arena,
            len(data),
            start,
            len(source),
            start + len(source),
            len(signature),
            grant,
            1000,
            width,
            EVENT,
        )

    # BC5_DENIED is distinct from an admitted plan with a zero tick budget.
    for grant in (0, bound - 1):
        status = prepare(grant)
        assert status == 4
    status = prepare(bound)
    assert status == 0
    handle = struct.unpack_from("<I", data, EVENT)[0]
    assert handle

    def put(i, row, cap):
        pos = INPUT + i * width
        struct.pack_into("<IIII", data, 16 * i, handle, pos, width, cap)
        struct.pack_into("<" + "q" * len(row), data, pos, *row)

    def single(row):
        put(0, row, bound)
        status = lib.bc5_engine_execute(handle, arena, len(data), INPUT, width, EVENT)
        assert status == 0
        return event(data, EVENT, handle)

    cases = {}

    def tick(
        label,
        budget,
        stop,
        index,
        spent,
        cap=None,
        last=None,
        host_status=0,
        unknown=False,
    ):
        put(0, rows[0], bound)
        put(1, rows[1] if last is None else last, bound if cap is None else cap)
        data[EVENT:REPORT] = SENTINEL
        data[REPORT:INPUT] = b"\xa5" * 128
        status = lib.bc5_engine_tick(
            arena, len(data), 0, 2, ctypes.c_uint64(budget), EVENT, REPORT
        )
        assert status == 0
        actual = struct.unpack_from("<IIIIQ", data, REPORT)
        state = {"complete": 0, "deferred": 1, "fail": 2, "trap": 2, "host": 3}[stop]
        expected = (state, index, host_status, int(unknown), spent)
        assert actual == expected, (name, label, actual, expected)
        if not state:
            assert [
                event(data, EVENT + i * EVENT_SIZE, handle) for i in range(2)
            ] == events
        else:
            assert data[EVENT:REPORT] == SENTINEL
            assert struct.unpack_from("<I", data, REPORT + 24)[0] == handle
            if state == 2:
                assert event(data, REPORT + 24, handle) == failed
        cases[label] = {
            "budget": str(budget),
            "cap": bound if cap is None else cap,
            "stop": stop,
            "status": host_status,
            "index": index,
            "spent": spent,
            "unknown": unknown,
            "committed": not state,
        }

    try:
        events = [single(row) for row in rows]
        assert all(e["outcome"] == "return" for e in events)
        f1, f2 = (e["fuel_used"] for e in events)
        total = f1 + f2
        assert 0 < f1 <= bound and 0 < f2 <= bound
        tick("zero", 0, "deferred", 0, 0)
        tick("firstOnly", f1, "deferred", int(f1 == bound), f1 if f1 == bound else 0)
        tick("capShort", 2**64 - 1, "deferred", 1, f1, cap=bound - 1)
        tick("capZero", 2 * bound, "deferred", 1, f1, cap=0)
        tick("capAboveGrant", 2**64 - 1, "complete", 2, total, cap=2**32 - 1)
        tick("belowAdmission", f1 + bound - 1, "deferred", 1, f1)
        tick("exactAdmission", f1 + bound, "complete", 2, total)
        if name == "move_x_v1":
            assert f1 == f2 == bound
            tick("sum", total, "complete", 2, total)
            tick("sumMinusOne", total - 1, "deferred", 1, f1)
            tick(
                "invalidCell",
                total,
                "host",
                1,
                f1,
                last=[2**32, 1],
                host_status=1,
                unknown=True,
            )
        else:
            assert f1 < bound and f2 < bound and total > bound
            tick("sum", total, "deferred", 1, f1)
            tick("sumMinusOne", total - 1, "deferred", 1, f1)
        failed = single(failure)
        outcome = "trap" if name == "move_x_v1" else "fail"
        assert failed["outcome"] == outcome and failed["fuel_used"] > 0
        tick("guest", 2 * bound, outcome, 1, f1 + failed["fuel_used"], last=failure)
        return {
            "bound": bound,
            "rows": rows,
            "failure": failure,
            "events": events,
            "failed": failed,
            "cases": cases,
        }
    finally:
        status = lib.bc5_engine_release(handle)
        assert status == 0


def fuel_baseline(sdk):
    if not __debug__:
        raise RuntimeError("Fuel verification requires assertions")
    lib = ctypes.CDLL(str(sdk / "lib/libbrownie.so.5"))
    spec = json.loads((sdk / "spec/parity.json").read_bytes())
    assert spec["cost_model"] == "brownie.fuel/4"
    profiles = spec["profiles"]
    return {
        "move_x_v1": measure(
            lib, sdk, profiles, "move_x_v1", [[10, -3], [20, 2]], [2147483647, 1], 5
        ),
        "checkout": measure(
            lib,
            sdk,
            profiles,
            "checkout",
            [[30000, False, 0], [28000, False, 0]],
            [-1, True, 0],
            29,
        ),
    }


if __name__ == "__main__":
    print(json.dumps(fuel_baseline(Path(sys.argv[1]))))
