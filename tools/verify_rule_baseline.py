"""Compare a trusted Linux ABI 5 SDK against frozen 3.70 rule behavior."""

import argparse
import ctypes as c
import hashlib
import json
import os
import runpy
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory

from abi5.parity import library_rows

ROOT = Path(__file__).resolve().parents[1]
GOLD = ROOT / "tests/embed/abi5_rules_370.json"


def scalars(sdk):
    spec = json.loads((ROOT / "tools/abi5/spec/parity.json").read_bytes())
    vectors = [v for v in spec["vectors"] if "cells" in v]
    echo = next(v for v in vectors if v["id"] == "i64")
    for name, value in [("min", -(2**63)), ("max", 2**63 - 1)]:
        vectors.append(dict(echo, id="i64-" + name, cells=[str(value)]))
    spec["vectors"] = vectors
    rows = library_rows(sdk, spec)
    cases = {v["id"]: r for v, r in zip(vectors, rows, strict=True)}
    assert len(cases) == len(rows)
    inputs = {"vectors": vectors, "profiles": {
        v["profile"]: spec["profiles"][v["profile"]] for v in vectors
    }}
    canonical = json.dumps(inputs, sort_keys=True, separators=(",", ":")).encode()
    return {"inputs_sha256": hashlib.sha256(canonical).hexdigest(), "cases": cases}


def policy(cli, lib, api, stack, folder):
    src = folder / "policy.brc"
    src.write_text("rule next(x: i64): i64 { return x + 1 }")
    image, desc, dep = cli["compile_rule"](api, stack, src)
    strict = cli["AnalysisV2"].query(lib).approve_proven
    results = {}

    def approve(name, generation, fuel, digest, issue=strict):
        grant = cli["Approval"](digest, generation, cli["Limits"](fuel, 1000, 8))
        plan = c.c_void_p()
        status = issue(image, c.byref(grant), c.byref(plan))
        results[name] = status
        if not status:
            stack.callback(api.drop_plan, plan)
        return plan

    def execute(name, plan, cap):
        out = cli["Result"]()
        c.memset(c.byref(out), 165, c.sizeof(out))
        before = bytes(out)
        limits = cli["Limits"](cap, 1000, 8)
        status = api.execute(plan, c.byref(limits), (41).to_bytes(8, "little"), 8, c.byref(out))
        if status:
            assert bytes(out) == before
        results[name] = {"status": status, "event_published": not status,
                         "event": None if status else cli["describe_result"](out, dep)}

    approve("bad_digest", 7, 5, b"0" * 64)
    approve("below_bound", 7, 4, desc.digest)
    old = approve("at_bound", 7, 5, desc.digest)
    new = approve("successor", 8, 5, desc.digest)
    assert old and new
    execute("exact", old, 5)
    execute("short", old, 4)
    regular = approve("ordinary", 7, 5, desc.digest, api.approve)
    assert regular
    execute("exhausted", regular, 4)
    results["revoke"] = api.revoke(image, 7)
    approve("stale_approval", 7, 5, desc.digest)
    execute("stale", old, 5)
    execute("fresh", new, 5)
    return results


def linked(sdk, cli, lib, api, stack, folder):
    import tick_replay

    document, resolve, run = cli["replay_runtime"](lib, api, stack)
    plans = {}
    for name, body in [("add", "return x + dx"), ("sub", "return x - dx"),
                       ("block", "fail Blocked")]:
        src, dest = folder / (name + ".brc"), folder / name
        src.write_text(f"rule f(x: i32, dx: i32): i32 {{ {body} }}")
        subprocess.run([sdk / "bin/brownie", "prepare", src, "--output", dest,
                        "--require-proof", "--generation", "9007199254740993"],
                       check=True, stdout=subprocess.DEVNULL, timeout=15)
        draft = document(dest / "policy.draft.json")["policy"]
        assert draft["capabilities"] == []
        (dest / "policy.json").write_text(json.dumps(draft))
        plans[name] = resolve(dest)

    inputs = {"a": {"x": 41, "dx": 3}, "b": {"dx": 2}, "c": {"dx": 1}}
    paths = {}
    for name, sequence, fuel in [
        ("complete", ["add", "sub", "add"], 15),
        ("deferred", ["add", "sub", "add"], 9),
        ("active", ["add", "block", "add"], 15),
        ("candidate", ["sub", "block", "add"], 15),
    ]:
        steps = [{"plan": key, "input": row, "cap": 10,
                  "previous": None if row == "a" else "x"}
                 for key, row in zip(sequence, inputs, strict=True)]
        tick = {"schema": "brownie.tick/1", "steps": steps, "fuel": str(fuel)}
        tick_replay.validate_tick(tick, 3)
        events = []
        summary = tick_replay.execute(tick, plans, inputs, run, events)
        tick_replay.validate_observation(summary, tick)
        paths[name] = {"summary": summary, "events": events}
    return paths


def interruptions(sdk, folder):
    probe = folder / "interrupt"
    subprocess.run(["gcc", "-std=c11", "-Wall", "-Wextra", "-Werror",
                    "-I", sdk / "include", ROOT / "tests/embed/abi5_tick_interrupt.c",
                    "-L", sdk / "lib", "-l:libbrownie.so.5", "-o", probe], check=True)
    return json.loads(subprocess.check_output(
        [probe, "--json"], env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")), timeout=15
    ))


def observe(sdk):
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    digest = hashlib.sha256((sdk / "lib/libbrownie.so.5").read_bytes()).hexdigest()
    assert receipt["abiRevision"] == 5 and receipt["librarySha256"] == digest
    profile = receipt["profile"]
    assert profile in ("native", "scalar-reference")
    sys.path.insert(0, str(sdk / "bin"))
    cli = runpy.run_path(str(sdk / "bin/brownie"))
    lib, api = cli["open_sdk"](sdk)
    with TemporaryDirectory() as tmp, ExitStack() as stack:
        folder = Path(tmp)
        data = {"scalar": scalars(sdk), "policy": policy(cli, lib, api, stack, folder),
                "linked": linked(sdk, cli, lib, api, stack, folder)}
        if profile == "native":
            data["interrupt"] = interruptions(sdk, folder)
    return profile, digest, data


def differences(left, right, path=""):
    if type(left) is type(right) is dict:
        for key in sorted(left.keys() | right.keys()):
            if key not in left or key not in right:
                yield f"{path}/{key} missing or unexpected"
            else:
                yield from differences(left[key], right[key], f"{path}/{key}")
    elif type(left) is type(right) is list:
        if len(left) != len(right):
            yield f"{path} lengths {len(left)} != {len(right)}"
        for i, (a, b) in enumerate(zip(left, right)):
            yield from differences(a, b, f"{path}/{i}")
    elif type(left) is not type(right) or left != right:
        yield f"{path} expected {left!r}, observed {right!r}"


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Assertions required")
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("sdk", type=Path, nargs="?")
    source.add_argument("--observations", type=Path, help="compare a full native JSON capture")
    parser.add_argument("--dump", action="store_true", help="print observations only")
    args = parser.parse_args()
    if args.observations:
        if args.dump:
            parser.error("--dump requires an SDK")
        profile, digest = "offline", str(args.observations)
        data = json.loads(args.observations.read_bytes())
    else:
        profile, digest, data = observe(args.sdk.resolve())
    if args.dump:
        print(json.dumps(data, indent=2))
    else:
        expected = json.loads(GOLD.read_bytes())
        if profile == "scalar-reference":
            del expected["interrupt"]
        delta = list(differences(expected, data))
        if delta:
            sys.exit("\n".join(delta))
        print("PASS", profile, digest, *data)
