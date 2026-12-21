"""Compare an interleaved three-step tick with the packaged native engine."""

import ctypes
import json
import struct
import sys
from pathlib import Path
from typing import TypedDict

from verify_tick_fuel import EVENT_SIZE, event


class Step(TypedDict):
    key: str
    args: list[int]
    cap: int


def session_cases(sdk):
    if not __debug__:
        raise RuntimeError("session verification requires assertions")
    lib = ctypes.CDLL(str(sdk / "lib/libbrownie.so.5"))
    data = bytearray(1024)
    arena = (ctypes.c_uint8 * len(data)).from_buffer(data)
    output = 96
    report = output + 3 * EVENT_SIZE
    handles = {}
    cases = []
    try:
        for key, name, signature in (
            ("move", "move_x_v1", b"\x01\x02\x06move_x\x01\x01x\x01\x02dx"),
            ("damage", "damage_v1", b"\x01\x02\x06damage\x01\x02hp\x01\x03hit"),
        ):
            source = (sdk / "examples" / (name + ".brc")).read_bytes()
            data[600 : 600 + len(source)] = source
            data[900 : 900 + len(signature)] = signature
            status = lib.bc5_engine_prepare(
                0,
                arena,
                len(data),
                600,
                len(source),
                900,
                len(signature),
                5,
                1000,
                16,
                output,
            )
            assert status == 0
            handles[key] = struct.unpack_from("<I", data, output)[0]
        for budget, cap, hp in [
            (15, 5, 80),
            (14, 5, 80),
            (15, 4, 80),
            (15, 5, -(2**31)),
            (0, 5, 80),
        ]:
            steps: list[Step] = [
                {"key": "move", "cap": 5, "args": [10, -3]},
                {"key": "damage", "args": [hp, 12], "cap": cap},
                {"key": "move", "cap": 5, "args": [30, 4]},
            ]
            for i, step in enumerate(steps):
                pos = 48 + i * 16
                struct.pack_into(
                    "<IIII",
                    data,
                    i * 16,
                    handles[step["key"]],
                    pos,
                    16,
                    step["cap"],
                )
                struct.pack_into("<qq", data, pos, *step["args"])
            sentinel = b"\xa5" * (3 * EVENT_SIZE)
            data[output:report] = sentinel
            status = lib.bc5_engine_tick(
                arena, len(data), 0, 3, ctypes.c_uint64(budget), output, report
            )
            assert status == 0
            state, index, status, unknown, spent = struct.unpack_from(
                "<IIIIQ", data, report
            )
            assert not status and not unknown and state in (0, 1, 2)
            events = []
            if state == 0:
                for i, step in enumerate(steps):
                    events.append(
                        event(data, output + i * EVENT_SIZE, handles[step["key"]])
                    )
            else:
                assert data[output:report] == sentinel
                handle = handles[steps[index]["key"]]
                assert struct.unpack_from("<I", data, report + 24)[0] == handle
                if state == 2:
                    events.append(event(data, report + 24, handle))
            cases.append(
                {
                    "steps": steps,
                    "budget": budget,
                    "spent": spent,
                    "index": index,
                    "events": events,
                }
            )
    finally:
        for handle in handles.values():
            status = lib.bc5_engine_release(handle)
            assert status == 0
    return cases


if __name__ == "__main__":
    print(json.dumps(session_cases(Path(sys.argv[1]))))
