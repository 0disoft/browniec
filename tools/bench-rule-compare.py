"""Compare the same integer checkout policy in fresh Linux C host processes."""
import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess
import tempfile

from cli_package import runtime_environment, sha256

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "tools/bench-rule-host.c"
CSV = ROOT / "examples/coupon-checkout.csv"
BRC = CSV.with_suffix(".brc")
LUA = ROOT / "examples/comparison/coupon-checkout.lua"
FLAGS = ["-std=c11", "-Wall", "-Wextra", "-Werror", "-O2", "-s"]


def digest(path):
    return sha256(path.read_bytes())


def build(cc, output, *extra):
    subprocess.run([cc, *FLAGS, HOST, *extra, "-o", output], check=True, timeout=60)


def sdk_info(sdk):
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    lib = sdk / "libbrownie.so.2"
    if receipt["profile"] != "optimized" or receipt["abiRevision"] != 2 or digest(lib) != receipt["librarySha256"]:
        raise ValueError("Expected the optimized ABI 2 library matching its receipt")
    for header, field in [("brownie.h", "header"), ("brownie_scalar_entry.h", "scalarHeader"),
                          ("brownie_compile_session.h", "sessionHeader")]:
        if digest(sdk / "include" / header) != receipt[field + "Sha256"]:
            raise ValueError(f"Header differs from receipt: {header}")
    return receipt


def summarize(samples):
    stats = {key: statistics.median(s[key] for s in samples) for key in samples[0]}
    stats["meanCallNs"] = stats["totalNs"] / stats["calls"]
    return {"median": stats, "maxRssBytes": max(s["peakRssBytes"] for s in samples),
            "samples": samples}


def trace_resources(cc, work, name, lib, flags, inputs):
    """Subtract two otherwise identical runs. Never use traced timings."""
    env = os.environ | {"LC_ALL": "C", "LD_LIBRARY_PATH": str(lib.parent)}
    totals = []
    for calls in (1, 101):
        exe = work / f"{name}-{calls}"
        build(cc, exe, f"-DBC_TRACE_CALLS={calls}", *flags)
        cmd = [exe, CSV, *inputs]
        experiment = exe.with_suffix(".er")
        traced = subprocess.run(["gprofng", "collect", "app", "-p", "off", "-H", "on",
                                 "-o", experiment, *cmd], check=True, env=env, cwd=work,
                                capture_output=True, timeout=60)
        if json.loads(traced.stdout.splitlines()[-1])["calls"] != calls:
            raise ValueError("Unexpected trace workload")
        table = subprocess.check_output(["gprofng", "display", "text", "-functions", experiment],
                                        env=env, cwd=work, text=True, timeout=60)
        match = re.search(r"^ *[0-9]+ +[0-9]+ +([0-9]+) +([0-9]+) +<Total> *$", table, re.M)
        if not match or "Bytes" not in table or "Allocations" not in table:
            raise ValueError(f"Unrecognized gprofng heap summary: {table[:400]}")
        trace = exe.with_suffix(".trace")
        subprocess.run(["strace", "-e", "trace=gettid", "-o", trace, *cmd], check=True,
                       env=env, cwd=work, stdout=subprocess.DEVNULL, timeout=30)
        lines = trace.read_text().splitlines()
        if not lines or not lines[-1].endswith("exited with 0 +++"):
            raise ValueError("Incomplete gettid trace")
        totals.append({"calls": calls, "allocatedBytes": int(match[1]), "allocations": int(match[2]),
                       "gettid": sum(line.startswith("gettid(") for line in lines)})
    delta = {key: (totals[1][key] - totals[0][key]) / 100 for key in ("allocatedBytes", "allocations", "gettid")}
    if any(v < 0 for v in delta.values()):
        raise ValueError(f"Inconsistent trace totals: {totals}")
    return {"perCall": delta, "totals": totals}


def measure(args, work):
    cc = args.cc
    empty = work / "empty"
    build(cc, empty)
    policy = args.sdk / "examples/policy-commerce.json"
    run = args.sdk / "examples/run-scalar.json"
    settings = json.loads(run.read_bytes())
    if settings["limits"]["fuel"] != 256 or settings["grants"] or settings["requires"]:
        raise ValueError("Expected the packaged 256 Fuel pure scalar run")
    libs = {"brownie": args.sdk / "libbrownie.so.2", "lua": args.lua_lib}
    if args.prepared:
        libs["prepared"] = libs["brownie"]
    if args.before:
        libs["before"] = args.before / "libbrownie.so.2"
    if args.sync:
        libs["sync"] = libs["brownie"]
    if args.before_prepared:
        libs["beforePrepared"] = libs["before"]
    if args.before_sync:
        libs["beforeSync"] = libs["before"]
    if args.batch_size:
        libs["batch"] = libs["brownie"]
    hosts, build_flags = {}, {}
    samples = {key: [] for key in libs}
    for name, lib in libs.items():
        exe = work / name
        if name == "lua":
            inputs = [LUA]
            info = {"api": "Lua 5.4", "headerSha256": digest(args.lua_include / "lua.h")}
            build_flags[name] = ["-DLUA", "-I" + str(args.lua_include), *("-I" + str(p) for p in args.extra_include), lib]
        else:
            inputs = [BRC, policy, run]
            info = sdk_info(lib.parent)
            build_flags[name] = ["-DBROWNIE", "-I" + str(lib.parent / "include"), lib]
            if name in ("prepared", "beforePrepared", "sync", "beforeSync", "batch"):
                build_flags[name].append("-DBC_PREPARED")
            if name == "batch":
                build_flags[name].append(f"-DBC_BATCH={args.batch_size}")
            if name in ("sync", "beforeSync"):
                build_flags[name].append("-DBC_SYNC")
        build(cc, exe, *build_flags[name])
        host_delta = exe.stat().st_size - empty.stat().st_size
        payload = sum(p.stat().st_size for p in inputs)
        stripped = work / (name + ".stripped")
        subprocess.run(["strip", "--strip-unneeded", "-o", stripped, lib], check=True, timeout=30)
        hosts[name] = {"identity": info, "strippedAddedBytes": stripped.stat().st_size + host_delta + payload, "librarySha256": digest(lib), "hostSha256": digest(exe),
                       "hostDeltaBytes": host_delta, "runtimeBytes": lib.stat().st_size,
                       "ruleAndConfigBytes": payload, "addedBytes": lib.stat().st_size + host_delta + payload}
    # Each host must reject a deliberately incorrect expectation before timing.
    wrong = work / "wrong.csv"
    wrong.write_text("33333,0\n", encoding="ascii")
    for name, lib in libs.items():
        env = runtime_environment(work) | {"LD_LIBRARY_PATH": str(lib.parent)}
        reject = subprocess.run([work / name, wrong, LUA if name == "lua" else BRC, policy, run],
                                capture_output=True, env=env, timeout=30)
        if (reject.returncode, reject.stdout, reject.stderr) != (1, b"", b"Failed: CSV result mismatch\n"):
            raise ValueError(f"{name} failed the negative control: {reject}")
    rows = len(CSV.read_bytes().splitlines())
    for i in range(args.samples):
        for name in (list(libs) if i % 2 == 0 else list(reversed(libs))):
            env = runtime_environment(work) | {"LD_LIBRARY_PATH": str(libs[name].parent)}
            result = subprocess.run([work / name, CSV, LUA if name == "lua" else BRC, policy, run],
                                    capture_output=True, env=env, timeout=30)
            if result.returncode or result.stderr:
                raise ValueError(f"{name} failed: {result}")
            data = json.loads(result.stdout)
            if data["rows"] != rows or data["calls"] != 10000 or rows == 0:
                raise ValueError(f"Unexpected batch: {data}")
            if name == "batch":
                expected_calls = (data["calls"] + args.batch_size - 1) // args.batch_size
                if data["batchSize"] != args.batch_size or data["batchCalls"] != expected_calls:
                    raise ValueError(f"Unexpected scalar group count: {data}")
            samples[name].append(data)
    for name, values in samples.items():
        hosts[name].update(summarize(values))
        if args.trace_resources:
            hosts[name]["trace"] = trace_resources(cc, work, name, libs[name], build_flags[name],
                                                   [LUA if name == "lua" else BRC, policy, run])
    return {"baselineHostBytes": empty.stat().st_size, "engines": hosts,
            "sha256": {p.name: digest(p) for p in (CSV, BRC, LUA, policy, run, HOST)}}


def cold_coupon(workflows, exe, work, samples):
    # The scalar route is single-shot. The reusable route below uses a different fixture.
    pairs = dict(tuple(map(int, line.split(","))) for line in CSV.read_text().splitlines())
    value = 33333
    expected = pairs[value]
    cmd = [exe, "eval-i32", BRC, str(value), "--isolated", "--fuel", "256", "--json"]
    elapsed, rss = [], []
    for memory, repeats in [(False, samples), (True, 3)]:
        for _ in range(repeats):
            proc, amount = workflows.cli_sample(cmd, work, runtime_environment(work), memory=memory)
            if proc.returncode or proc.stderr or json.loads(proc.stdout) != {
                    "schema": "browniec.result/v1", "profile": "brownie.m1-scalar/1",
                    "command": "eval-i32", "status": "completed", "return_i32": expected, "error": None}:
                raise ValueError(f"Cold coupon failed: {proc}")
            (rss if memory else elapsed).append(amount)
    return {"input": value, "expected": expected, "elapsed": workflows.summary(elapsed),
            "samplesNs": elapsed, "linuxPeakRssBytes": max(rss), "executableSha256": digest(exe)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk", type=Path, required=True)
    parser.add_argument("--before", type=Path, help="optional earlier optimized SDK for paired runs")
    parser.add_argument("--lua-include", type=Path, default=Path("/usr/include/lua5.4"))
    parser.add_argument("--extra-include", type=Path, action="append", default=[])
    parser.add_argument("--lua-lib", type=Path, default=Path("/usr/lib/x86_64-linux-gnu/liblua5.4.so.0"))
    parser.add_argument("--cc", default="cc")
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--prepared", action="store_true", help="also bind the scalar configuration once during prepare")
    parser.add_argument("--sync", action="store_true", help="also time synchronous prepared evaluation (v0.72+)")
    parser.add_argument("--before-sync", action="store_true", help="also time the previous synchronous SDK (v0.72+)")
    parser.add_argument("--batch-size", type=int, help="time ordered scalar batches of 1..64 rows (v0.73+)")
    parser.add_argument("--before-prepared", action="store_true",
                        help="also time a previous SDK with the scalar run API (v0.69+)")
    parser.add_argument("--trace-resources", action="store_true",
                        help="separate gprofng heap and strace gettid runs after collecting timings")
    parser.add_argument("--worker-exe", type=Path, help="also measure isolated project batches separately")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64" or not 1 <= args.samples <= 100:
        parser.error("Use Linux AMD64 and 1 to 100 processes per engine")
    if args.before_sync and not (args.before and args.sync):
        parser.error("--before-sync requires --before and --sync")
    if args.batch_size is not None and not 1 <= args.batch_size <= 64:
        parser.error("--batch-size must be in 1..64")
    if args.before_prepared and not (args.before and args.prepared):
        parser.error("--before-prepared requires --before and --prepared")
    if args.trace_resources and not all(shutil.which(tool) for tool in ("gprofng", "strace")):
        parser.error("--trace-resources requires gprofng and strace")
    if args.worker_exe and not Path("/usr/bin/time").is_file():
        parser.error("--worker-exe needs GNU time")
    args.sdk = args.sdk.resolve(strict=True)
    if args.before:
        args.before = args.before.resolve(strict=True)
    args.lua_lib = args.lua_lib.resolve(strict=True)
    if not (args.lua_lib.parent / "liblua5.4.so.0").samefile(args.lua_lib):
        parser.error("Lua 5.4 SONAME must resolve to the selected library")
    cpu = next(line.split(":", 1)[1].strip() for line in Path("/proc/cpuinfo").read_text().splitlines()
               if line.startswith("model name"))
    report = {"schema": "browniec.rule-comparison/v1", "cpu": cpu, "system": platform.platform(),
              "compiler": subprocess.check_output([args.cc, "--version"], text=True).splitlines()[0],
              "flags": FLAGS, "cpuAffinity": sorted(os.sched_getaffinity(0)),
              "lockSha256": digest(ROOT / "fairy.lock"),
              "driverSha256": digest(Path(__file__))}
    with tempfile.TemporaryDirectory(prefix="browniec-compare-") as folder:
        work = Path(folder)
        report["inProcess"] = measure(args, work)
        if args.worker_exe:
            workflows = import_module("bench-cli-workflows")
            exe = args.worker_exe.resolve(strict=True)
            report["isolatedCoupon"] = cold_coupon(workflows, exe, work, args.samples)
            report["isolatedProject"] = {
                "executableSha256": digest(exe),
                **workflows.measure_project_batches(exe, work, args.samples, True, False, (1, 16), timings=True)}
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
