"""Measure trusted Ubuntu AMD64 SDK bundles without changing their contents."""

import argparse
import csv
import hashlib
import json
import math
import os
import platform
import shutil
import subprocess
from collections import defaultdict
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
HISTORY = HERE.parent / "docs/engineering/abi5-370-native-baseline.csv"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def identity(root):
    sdk = root / "native"
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    if (receipt["profile"] != "native" or receipt["abiRevision"] != 5
            or digest(sdk / "lib/libbrownie.so.5") != receipt["librarySha256"]):
        raise ValueError("native ABI 5 library mismatch")
    files = sorted((root / "engine/src").glob("*.fy"))
    if not files:
        raise ValueError("missing staged engine")
    receipt["engineFiles"] = {f.name: digest(f) for f in files}
    receipt["header"] = digest(sdk / "include/brownie_v5.h")
    receipt["webModule"] = digest(root / "web/scalar.wasm")
    receipt["bytes"] = {
        name: sum(f.stat().st_size for f in (root / name).rglob("*")
                  if f.is_file() and not f.is_symlink())
        for name in ("native", "reference", "web")
    }
    for name in ("native/bin/brownie", "native/lib/libbrownie.so.5", "web/scalar.wasm"):
        receipt["bytes"][name] = (root / name).stat().st_size
    return receipt


def check_axis(a, b, axis):
    same = a["compilerRevision"] == b["compilerRevision"]
    unchanged = a["engineFiles"] == b["engineFiles"]
    identical = a["librarySha256"] == b["librarySha256"]
    if a["header"] != b["header"]:
        raise ValueError("different public ABI headers")
    if not {"control": identical and same and unchanged,
            "toolchain": not same and unchanged and not identical,
            "brownie": same and not identical,
            "migration": not same and not unchanged and not identical}[axis]:
        raise ValueError("comparison axis conflicts with SDK identities")


def stats(seq):
    xs = sorted(seq)
    return {"n": len(xs), **{f"p{p}": xs[math.ceil(len(xs)*p/100)-1] for p in (50, 95, 99)}}


def summarize(out):
    groups = defaultdict(list)
    with (out / "latency.csv").open() as f:
        for row in csv.DictReader(f):
            key = row["phase"]
            if int(row["sample"]) != len(groups[key]):
                raise ValueError(key)
            groups[key].append(int(row["ns"]) / (4096 if key in ("add", "chain", "range") else 1))
    for name in ("clock", "compile", "approve", "first", "repeat", "approve_range",
                 "range_denied", "add", "chain", "range", "sum_auto", "sum_scalar"):
        if len(groups[name]) != 201:
            raise ValueError(name)
    for key, scale in [("chain", 8), ("range", 1)]:
        groups[key+"_delta"] = [(a-b)/scale for a, b in zip(groups[key], groups["add"], strict=True)]
    with (out / "imports.csv").open() as f:
        counts = {r["phase"]: r for r in csv.DictReader(f)}
    if not int(counts["compile"]["allocations"]) or not int(counts["compile"]["copy_bytes"]):
        raise ValueError("unobserved allocator or copy imports")
    return {"ns": {k: stats(v) for k, v in groups.items() if len(v) == 201},
            "MiB_per_s": {k: 1e9/median(v) for k, v in groups.items() if k.startswith("sum_")}}


def pairs(tmp, base, candidate, out, build):
    with HISTORY.open() as f:
        keys = [(r["suite"], r["case"], int(r["pair"])) for r in csv.DictReader(f)]
    if len(keys) != 880 or len(set(keys)) != 880:
        raise ValueError("invalid history")
    examples = base / "native/examples"
    libs = [root / "native/lib/libbrownie.so.5" for root in (base, candidate)]
    if libs[0].samefile(libs[1]):
        libs[1] = shutil.copyfile(libs[1], tmp / "copy.so")
    ratios = defaultdict(list)
    records = []
    for suite, driver, args in [
        ("rules", "scalars", [examples / (name+".brc") for name in ("shipping","checkout","ratio")]),
        ("packets", "packets", []),
    ]:
        exe = build(driver, ["-ldl"])
        lines = subprocess.check_output([exe, *libs, *args], text=True, timeout=90)
        for line in lines.splitlines():
            key, a, b = line.split()
            ratios[key].append(float(b)/float(a))
            records.append((suite, key, len(ratios[key]), a, b))
    if [r[:3] for r in records] != keys:
        raise ValueError("workloads differ from 3.70 history")
    with (out / "pairs.csv").open("x") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(["suite", "case", "pair", "base_ns", "candidate_ns"])
        writer.writerows(records)
    return {k: median(v) for k, v in ratios.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--candidate", type=Path)
    parser.add_argument("--axis", choices=["control", "toolchain", "brownie", "migration"], default="control")
    parser.add_argument("--cpu", type=int, default=2)
    args = parser.parse_args()
    base = args.base.resolve()
    candidate = (args.candidate or base).resolve()
    a, b = identity(base), identity(candidate)
    check_axis(a, b, args.axis)
    os.sched_setaffinity(0, {args.cpu})
    out = args.output
    out.mkdir()
    report = dict(base=a, candidate=b, axis=args.axis, cpu=args.cpu, system=platform.platform(),
                  model=next(line.split(":")[1].strip() for line in Path("/proc/cpuinfo").read_text().splitlines()
                             if line.startswith("model name")),
                  gcc=subprocess.check_output(["gcc", "-dumpfullversion"], text=True).strip(),
                  history=digest(HISTORY))
    with TemporaryDirectory() as work:
        tmp = Path(work)
        def build(name, flags):
            exe = tmp / name
            src = HERE / f"bench-abi5-{name}.c"
            report[src.name] = digest(src)
            subprocess.run(["gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                            "-I", base / "native/include", src, *flags, "-o", exe], check=True)
            return exe

        lib = candidate / "native/lib"
        for name, flags in [("imports", ["-DCOUNT_IMPORTS", "-fno-builtin"]), ("latency", [])]:
            exe = build("phases", [*flags, "-L", lib, "-l:libbrownie.so.5"])
            with (out / (name+".csv")).open("x") as f:
                subprocess.run([exe], check=True, stdout=f, timeout=60,
                               env=dict(os.environ, LD_LIBRARY_PATH=str(lib)))
        report.update(summarize(out))
        report["paired_candidate_over_base"] = pairs(tmp, base, candidate, out, build)
    (out / "summary.json").write_text(json.dumps(report, indent=2)+"\n")


if __name__ == "__main__":
    main()
