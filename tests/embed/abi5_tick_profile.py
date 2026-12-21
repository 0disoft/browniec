"""Build a disposable, single-threaded phase probe from a staged native engine."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "tools/abi5"


def instrument(text, anchor, label, *, before=False):
    if text.count(anchor) != 1:
        raise ValueError(f"ambiguous profiling site: {anchor}")
    mark = f"\n    probe({label});\n    "
    return text.replace(anchor, mark + anchor if before else anchor + mark)


def build(engine, out):
    out.mkdir(parents=True, exist_ok=True)
    host = (SRC / "host.c").read_text()
    tick = (SRC / "engine.inc").read_text()
    tick = instrument(
        tick, "        bc5_plan *plan = engine_acquire(handle);", "START", before=True
    )
    tick = instrument(
        tick, "        bc5_plan *plan = engine_acquire(handle);", "ACQUIRE"
    )
    host = instrument(
        host,
        "    uint64_t storage[plan->image->scratch.words];\n    return run_row",
        "ADMIT",
        before=True,
    )
    host = instrument(
        host,
        "    struct meter *m=atomic_load_explicit(&plan->meter,memory_order_acquire);",
        "STACK",
        before=True,
    )
    host = instrument(host, "    __auto_type e=V3(", "BEFORE_VM", before=True)
    host = instrument(host, "    active=NULL;", "VM", before=True)
    tick = instrument(
        tick,
        "        status = bc5_execute_mode(0, plan, &limits, arena + input, length, &event);",
        "AFTER_VM",
    )
    tick = instrument(tick, "        spent += event.fuel_used;", "DROP")
    tick = instrument(
        tick, "        engine_write(staged + i * BC5_E_SIZE, handle, &event);", "WRITE"
    )
    tick = instrument(
        tick, "        memcpy(arena + events, staged, bytes);", "START", before=True
    )
    tick = instrument(tick, "        memcpy(arena + events, staged, bytes);", "COPY")
    (out / "engine.inc").write_text(tick)
    (out / "host.c").write_text(
        r"""
#include <stdint.h>
#include <time.h>
enum {START, ACQUIRE, ADMIT, STACK, BEFORE_VM, VM, AFTER_VM, DROP, WRITE, COPY};
uint64_t phases[10], hits[10];
static uint64_t last_mark;
static inline void probe(unsigned phase) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC_RAW,&t);
    uint64_t stamp = (uint64_t)t.tv_sec*1000000000 + t.tv_nsec;
    if (phase) { phases[phase] += stamp-last_mark; hits[phase]++; }
    last_mark = stamp;
}
"""
        + host
    )
    exports = out / "profile.map"
    exports.write_text(
        (SRC / "exports.map").read_text().replace("global:", "global: phases; hits;")
    )
    subprocess.run(
        [
            "gcc",
            "-std=gnu11",
            "-D_GNU_SOURCE",
            "-O2",
            "-fPIC",
            "-pthread",
            "-shared",
            "-ffunction-sections",
            "-fdata-sections",
            "-I" + str(ROOT / "include"),
            "-I" + str(engine),
            "-I" + str(SRC),
            "-I" + str(ROOT / "native/runtime-engine"),
            "-Wl,--gc-sections,-z,defs,--version-script=" + str(exports),
            out / "host.c",
            SRC / "reference_clock.c",
            engine / "runtime.c",
            "-o",
            out / "probe.so",
        ],
        check=True,
    )


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
