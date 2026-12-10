"""Measure validated Brownie CLI workflows against a native release binary."""

import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import platform
import shutil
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


def windows_memory_sample(argv, directory, env, payload, *, timeout=ledger.TIMEOUT_SECONDS):
    import ctypes as ct
    from ctypes import wintypes as win

    class Counters(ct.Structure):
        _fields_ = [("cb", win.DWORD), ("page_faults", win.DWORD), ("peak_working_set", ct.c_size_t),
                    ("remaining", ct.c_size_t * 7)]

    kernel = ct.WinDLL("kernel32", use_last_error=True)
    query = kernel.K32GetProcessMemoryInfo
    query.argtypes = (win.HANDLE, ct.POINTER(Counters), win.DWORD)
    query.restype = win.BOOL
    with subprocess.Popen(argv, cwd=directory, env=env, stdin=subprocess.DEVNULL if payload is None
                          else subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
        try:
            stdout, stderr = process.communicate(payload, timeout=timeout)
        except subprocess.TimeoutExpired:
            process.kill()
            process.communicate()
            raise
        counters = Counters()
        counters.cb = ct.sizeof(counters)
        # CPython still owns the CreateProcess handle until Popen is released.
        if not query(int(process._handle), ct.byref(counters), counters.cb):
            raise ct.WinError(ct.get_last_error())
        return subprocess.CompletedProcess(argv, process.returncode, stdout, stderr), counters.peak_working_set


def measure(exe, directory, samples, linux_rss, linux_isolated, windows_rss, configured_isolated):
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
    isolated = None
    if configured_isolated:
        if sys.platform == "win32":
            # AppContainer resolves the current user's profile directories.
            env.update({name: os.environ[name] for name in ("LOCALAPPDATA", "USERPROFILE")})
        project = directory / "configured"
        shutil.copytree(ROOT / "examples/projects/configured-output", project)
        input_data = b"A\x00"
        isolated = [exe, "run", "--project", project / "project.json", "--policy", project / "policy.json",
                    "--run", project / "run.json", "--isolation-profile", "configured-project", "--stdin", "--json-v2"]

    def invoke(argv, payload=None, *, memory=False):
        if memory and windows_rss:
            return windows_memory_sample(argv, directory, env, payload)
        rss = directory / "rss.txt"
        wrapper = ("/usr/bin/time", "-f", "%M", "-o", rss, "--") if memory else ()
        start = perf_counter_ns()
        result = subprocess.run([*wrapper, *argv], cwd=directory, env=env, input=payload,
                                stdin=subprocess.DEVNULL if payload is None else None,
                                capture_output=True, timeout=ledger.TIMEOUT_SECONDS)
        elapsed = perf_counter_ns() - start
        return result, int(rss.read_text(encoding="ascii")) * 1024 if memory else elapsed

    def version_sample():
        result, elapsed = invoke(version)
        if result.returncode or result.stderr or not result.stdout.startswith(b"Brownie C experimental:"):
            raise ValueError(f"Unexpected version result: {result}")
        return elapsed

    def ledger_sample(argv, value, payload=None, *, memory=False):
        result, sample = invoke(argv, payload, memory=memory)
        ledger.validate_result(argv, value, str(argv[-1]), result.returncode, result.stdout, result.stderr)
        return sample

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

    def batch_sample(*, memory=False):
        result, elapsed = invoke(batch, memory=memory)
        if result.returncode or result.stdout or result.stderr != batch_message:
            raise ValueError(f"Unexpected shipping-rule batch: {result}")
        return elapsed

    def isolated_sample(*, memory=False):
        result, sample = invoke(isolated, input_data, memory=memory)
        expected = {"schema": "browniec.result/v2", "profile": "brownie.m2-reference/1", "command": "run",
                    "status": "completed", "return_i32": 77, "output_b64": "QQA=", "error": None}
        if result.returncode or result.stderr or json.loads(result.stdout) != expected:
            raise ValueError(f"Unexpected configured isolation result: {result}")
        return sample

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
    if isolated:
        probes["configured_isolated_stdin"] = isolated_sample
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
    if isolated:
        result["configuredIsolation"] = {
            "fixtureSha256": sha256(input_data), "expectedI32": 77, "expectedOutputB64": "QQA=",
            "files": {p.name: sha256(p.read_bytes()) for p in sorted(project.iterdir()) if p.is_file()},
        }
    if linux_rss or windows_rss:
        memory = {
            "ledger_check": ledger_sample(check, None, memory=True),
            "ledger_file": ledger_sample(file, expected, memory=True),
            "shipping_batch_1000": batch_sample(memory=True),
        }
        if isolated:
            memory["configured_isolated_stdin"] = isolated_sample(memory=True)
        result["linuxPeakRssBytes" if linux_rss else "windowsParentPeakWorkingSetBytes"] = memory
    return result


def measure_project_batches(exe, directory, samples, linux_rss, windows_rss):
    project = directory / "project-batches"
    shutil.copytree(ROOT / "examples/projects/configured-output", project)
    case_file = project / "cases.tsv"
    payload = project / "row.bin"
    payload.write_bytes(b"A\x00")
    env = runtime_environment(directory)
    if sys.platform == "win32":
        env.update({name: os.environ[name] for name in ("LOCALAPPDATA", "USERPROFILE")})
    policy_file = project / "policy.json"
    policy = json.loads(policy_file.read_bytes())
    policy["worker"].update(startup_ms=8000, io_idle_ms=5000, session_ms=20000, shutdown_grace_ms=1000)
    policy_file.write_text(json.dumps(policy), encoding="utf-8")
    common = [exe, "test-project", project / "project.json", case_file, "--policy", policy_file,
              "--run", project / "run.json", "--isolated", "--report-json-v2", "--batch-metrics"]
    result = {"samplesPerWorkflow": samples, "rows": {}}

    def sample(argv, count, *, memory=False):
        memory_file = directory / "project-rss.txt"
        if memory and windows_rss:
            process, amount = windows_memory_sample(argv, directory, env, None, timeout=60)
        else:
            prefix = ["/usr/bin/time", "-f", "%M", "-o", memory_file, "--"] if memory else []
            started = perf_counter_ns()
            process = subprocess.run([*prefix, *argv], cwd=directory, env=env, stdin=subprocess.DEVNULL,
                                     capture_output=True, timeout=60)
            duration = perf_counter_ns() - started
            amount = int(memory_file.read_text(encoding="ascii")) * 1024 if memory else duration
        if process.returncode:
            raise ValueError(f"Project batch failed: {process}")
        records = [json.loads(line) for line in process.stdout.splitlines()]
        metrics = json.loads(process.stderr)
        if ([record["observed"] for record in records[:-1]] != [{"return_i32": 77, "error": None}] * count
                or records[-1]["passed"] != count or metrics["failure_stage"] is not None):
            raise ValueError(f"Unexpected project batch output: {process}")
        return amount, metrics

    for count in (1, 16, 64):
        case_file.write_text(f"file:{payload}\treturn\t77\t4100\n" * count, encoding="utf-8")
        modes = (("perRow", common, count), ("reused", [*common, "--reuse-worker"], 1))
        clocks = {mode: [] for mode, _, _ in modes}
        for _ in range(samples):
            for mode, argv, launches in modes:
                duration, metrics = sample(argv, count)
                assert metrics["worker_starts"] == launches and metrics["compiles_observed"] == launches, metrics
                clocks[mode].append(duration)
        entry = {mode: {"elapsed": summary(clocks[mode]), "workerStarts": starts, "compilesObserved": starts}
                 for mode, _, starts in modes}
        if linux_rss or windows_rss:
            key = "linuxPeakRssBytes" if linux_rss else "windowsParentPeakWorkingSetBytes"
            for mode, argv, _ in modes:
                entry[mode][key] = max(sample(argv, count, memory=True)[0] for _ in range(3))
        result["rows"][str(count)] = entry
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--samples", type=int, default=21)
    parser.add_argument("--linux-rss", action="store_true", help="take separate RSS samples using GNU time")
    parser.add_argument("--linux-isolated", action="store_true", help="also measure the Linux isolated worker")
    parser.add_argument("--windows-rss", action="store_true", help="sample the CLI parent's peak working set")
    parser.add_argument("--configured-isolated", action="store_true", help="measure the common configured worker route")
    parser.add_argument("--isolated-project-batches", action="store_true",
                        help="compare per-row and reused workers on project batches of 1, 16 and 64 rows")
    args = parser.parse_args()
    if not 20 <= args.samples <= 1000:
        parser.error("use 20–1,000 samples per workflow")
    if args.linux_rss and (sys.platform != "linux" or not Path("/usr/bin/time").is_file()):
        parser.error("--linux-rss requires Linux and /usr/bin/time")
    if args.linux_isolated and sys.platform != "linux":
        parser.error("--linux-isolated requires Linux")
    if args.windows_rss and sys.platform != "win32":
        parser.error("--windows-rss requires Windows")

    exe = args.exe.resolve(strict=True)
    digest = sha256(exe.read_bytes())
    info_path = exe.parent / "BUILD-INFO.json"
    info = json.loads(info_path.read_bytes()) if info_path.is_file() else None
    if info is not None and info["executableSha256"] != digest:
        raise ValueError("Executable does not match its BUILD-INFO.json")
    with TemporaryDirectory(prefix="browniec-workflow-bench-") as work:
        if args.isolated_project_batches:
            result = measure_project_batches(exe, Path(work), args.samples, args.linux_rss, args.windows_rss)
        else:
            result = measure(exe, Path(work), args.samples, args.linux_rss, args.linux_isolated,
                             args.windows_rss, args.configured_isolated)
    print(json.dumps({"schema": "browniec.workflow-benchmark/v1", "artifact": info,
                      "executableSha256": digest, "platform": platform.platform(), **result}, indent=2))


if __name__ == "__main__":
    main()
