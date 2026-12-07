"""Measure validated Brownie CLI workflows against a native release binary."""

import argparse
from importlib import import_module
import json
from pathlib import Path
import platform
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory, TemporaryFile
from time import perf_counter_ns

from cli_package import runtime_environment, sha256
import packet_ledger as ledger


ROOT = Path(__file__).resolve().parents[1]
SHIPPING = import_module("bench-cli-test-i32")


def summary(timings):
    ordered = sorted(timings)
    return {"p50Ns": median(ordered), "p95Ns": ordered[(95 * len(ordered) + 99) // 100 - 1],
            "maxNs": ordered[-1]}


def measure(exe, directory, samples, linux_rss, linux_isolated):
    source = directory / "packet-ledger.brc"
    source.write_bytes((ROOT / "examples/packet-ledger.brc").read_bytes())
    data = ledger.packet([(i, 1 + i % 5, 50 * i) for i in range(1, 65)])
    expected = ledger.expected_value(data)
    path = directory / "packet.bin"
    path.write_bytes(data)
    chunks = (data[:2], data[2:4], data[4:8], data[8:-1], data[-1:])
    policy, csv, cases = SHIPPING.shipping_cases(directory)
    env = runtime_environment(directory)

    version = [exe, "--version"]
    check = [exe, "check", source.name, "--entry-input", "--json-v2"]
    run = [exe, "run", source.name, "--fuel", "16000000", "--json-v2"]
    file = [*run, "--input", path.name]
    stdin = [*run, "--stdin"]
    batch = [exe, "test-i32", policy.name, csv.name, "--fuel", str(SHIPPING.FUEL)]
    batch_message = f"test-i32: {len(cases)} cases passed\n".encode("ascii")

    def invoke(argv, payload=None, *, wrapper=()):
        start = perf_counter_ns()
        result = subprocess.run([*wrapper, *argv], cwd=directory, env=env, input=payload,
                                stdin=subprocess.DEVNULL if payload is None else None,
                                capture_output=True, timeout=ledger.TIMEOUT_SECONDS)
        return result, perf_counter_ns() - start

    def version_sample():
        result, elapsed = invoke(version)
        if result.returncode or result.stderr or not result.stdout.startswith(b"Brownie C experimental:"):
            raise ValueError(f"Unexpected version result: {result}")
        return elapsed

    def ledger_sample(argv, value, payload=None):
        result, elapsed = invoke(argv, payload)
        ledger.validate_result(argv, value, str(argv[-1]), result.returncode, result.stdout, result.stderr)
        return elapsed

    def split_sample():
        with TemporaryFile() as stdout, TemporaryFile() as stderr:
            start = perf_counter_ns()
            code, early_close = ledger.run_split_stdin(stdin, chunks, stdout, stderr, cwd=directory, env=env)
            elapsed = perf_counter_ns() - start
            stdout.seek(0)
            stderr.seek(0)
            ledger.validate_result(stdin, expected, "split stdin", code, stdout.read(4096), stderr.read(4096),
                                   early_close=early_close)
        return elapsed

    def batch_sample():
        result, elapsed = invoke(batch)
        if result.returncode or result.stdout or result.stderr != batch_message:
            raise ValueError(f"Unexpected shipping-rule batch: {result}")
        return elapsed

    first_version = version_sample()
    probes = {
        "cli_version": version_sample,
        "ledger_check": lambda: ledger_sample(check, None),
        "ledger_file": lambda: ledger_sample(file, expected),
        "ledger_stdin": lambda: ledger_sample(stdin, expected, data),
        "ledger_split_stdin": split_sample,
        "shipping_batch_1000": batch_sample,
    }
    if linux_isolated:
        probes["ledger_isolated_file"] = lambda: ledger_sample([*file, "--isolated"], expected)
        probes["ledger_isolated_stdin"] = lambda: ledger_sample([*stdin, "--isolated"], expected, data)
    timings = {name: [] for name in probes}
    for _ in range(samples):
        for name, probe in probes.items():
            timings[name].append(probe())

    result = {
        "samplesPerWorkflow": samples, "firstVersionNs": first_version,
        "ledger": {"fixtureSha256": sha256(data), "sourceSha256": sha256(source.read_bytes()),
                   "bytes": len(data), "expectedI32": expected, "splitChunkSizes": list(map(len, chunks))},
        "shipping": {"cases": len(cases), "fuelPerCase": SHIPPING.FUEL,
                     "sourceSha256": sha256(policy.read_bytes()), "csvSha256": sha256(csv.read_bytes())},
        "elapsed": {name: summary(values) for name, values in timings.items()},
    }
    if linux_rss:
        rss = directory / "rss.txt"
        wrapper = ("/usr/bin/time", "-f", "%M", "-o", rss, "--")
        file_run, _ = invoke(file, wrapper=wrapper)
        ledger.validate_result(file, expected, "RSS ledger file", file_run.returncode, file_run.stdout, file_run.stderr)
        file_rss = int(rss.read_text(encoding="ascii")) * 1024
        batch_run, _ = invoke(batch, wrapper=wrapper)
        if batch_run.returncode or batch_run.stdout or batch_run.stderr != batch_message:
            raise ValueError(f"Unexpected RSS shipping-rule batch: {batch_run}")
        result["linuxPeakRssBytes"] = {
            "ledger_file": file_rss, "shipping_batch_1000": int(rss.read_text(encoding="ascii")) * 1024,
        }
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--samples", type=int, default=21)
    parser.add_argument("--linux-rss", action="store_true", help="take separate RSS samples using GNU time")
    parser.add_argument("--linux-isolated", action="store_true", help="also measure the Linux isolated worker")
    args = parser.parse_args()
    if not 20 <= args.samples <= 1000:
        parser.error("use 20–1,000 samples per workflow")
    if args.linux_rss and (sys.platform != "linux" or not Path("/usr/bin/time").is_file()):
        parser.error("--linux-rss requires Linux and /usr/bin/time")
    if args.linux_isolated and sys.platform != "linux":
        parser.error("--linux-isolated requires Linux")

    exe = args.exe.resolve(strict=True)
    digest = sha256(exe.read_bytes())
    info_path = exe.parent / "BUILD-INFO.json"
    info = json.loads(info_path.read_bytes()) if info_path.is_file() else None
    if info is not None and info["executableSha256"] != digest:
        raise ValueError("Executable does not match its BUILD-INFO.json")
    with TemporaryDirectory(prefix="browniec-workflow-bench-") as work:
        result = measure(exe, Path(work), args.samples, args.linux_rss, args.linux_isolated)
    print(json.dumps({"schema": "browniec.workflow-benchmark/v1", "artifact": info,
                      "executableSha256": digest, "platform": platform.platform(), **result}, indent=2))


if __name__ == "__main__":
    main()
