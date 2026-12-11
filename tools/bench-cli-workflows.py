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
CONTRACT = import_module("check-cli-contract")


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


def cli_sample(argv, directory, env, payload=None, *, memory=False, windows_rss=False,
               timeout=ledger.TIMEOUT_SECONDS):
    if memory and windows_rss:
        return windows_memory_sample(argv, directory, env, payload, timeout=timeout)
    rss = directory / "rss.txt"
    prefix = ("/usr/bin/time", "-q", "-f", "%M", "-o", rss, "--") if memory else ()
    started = perf_counter_ns()
    result = subprocess.run([*prefix, *argv], cwd=directory, env=env, input=payload,
                            stdin=subprocess.DEVNULL if payload is None else None,
                            capture_output=True, timeout=timeout)
    elapsed = perf_counter_ns() - started
    return result, int(rss.read_text(encoding="ascii")) * 1024 if memory else elapsed


def fixture_hashes(directory):
    return {path.name: sha256(path.read_bytes()) for path in sorted(directory.iterdir()) if path.is_file()}


def measure(exe, directory, samples, linux_rss, linux_isolated, windows_rss, configured_isolated,
            host_replay):
    source = directory / "packet-ledger.brc"
    source.write_bytes((ROOT / "examples/packet-ledger.brc").read_bytes())
    data = ledger.packet([(i, 1 + i % 5, 50 * i) for i in range(1, 65)])
    expected = ledger.expected_value(data)
    path = directory / "packet.bin"
    path.write_bytes(data)
    chunks = (data[:2], data[2:4], data[4:8], data[8:-1], data[-1:])
    policy, csv, cases = SHIPPING.shipping_cases(directory)
    env = runtime_environment(directory)
    if sys.platform == "win32" and (configured_isolated or host_replay):
        # AppContainer resolves the current user's profile directories.
        env.update({name: os.environ[name] for name in ("LOCALAPPDATA", "USERPROFILE")})

    version = [exe, "--version"]
    check = [exe, "check", source.name, "--entry-input", "--json-v2"]
    run = [exe, "run", source.name, "--fuel", "16000000", "--json-v2"]
    file = [*run, "--input", path.name]
    stdin = [*run, "--stdin"]
    batch = [exe, "test-i32", policy.name, csv.name, "--fuel", str(SHIPPING.FUEL)]
    batch_message = f"test-i32: {len(cases)} cases passed\n".encode("ascii")
    isolated = None
    if configured_isolated:
        project = directory / "configured"
        shutil.copytree(ROOT / "examples/projects/configured-output", project)
        input_data = b"A\x00"
        isolated = [exe, "run", "--project", project / "project.json", "--policy", project / "policy.json",
                    "--run", project / "run.json", "--isolation-profile", "configured-project", "--stdin", "--json-v2"]

    def invoke(argv, payload=None, *, memory=False):
        return cli_sample(argv, directory, env, payload, memory=memory, windows_rss=windows_rss)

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

    def host_sample(arguments, *, memory=False):
        result, sample = cli_sample([exe, *arguments, "--json-v2"], directory, env, memory=memory,
                                    windows_rss=windows_rss, timeout=20)
        checking = arguments[0] == "check"
        profile = "brownie.m2-reference/1" if "--isolation-profile" in arguments else "brownie.m1-scalar/1"
        expected = {"schema": "browniec.result/v2", "profile": profile,
                    "command": arguments[0], "status": "checked" if checking else "completed",
                    "return_i32": None if checking else 77, "error": None}
        if (result.returncode or result.stderr or result.stdout.count(b"\n") != 1
                or json.loads(result.stdout) != expected):
            raise ValueError(f"Unexpected host replay result: {result}")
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
    host_probes = {}
    if host_replay:
        host_dir = directory / "host-replay"
        host_check, host_run = CONTRACT.make_host_project(host_dir, bounded_transport=True)
        host_policy = host_check[host_check.index("--policy") + 1]
        ceiling = json.loads(host_policy.read_bytes())
        ceiling["worker"].update(startup_ms=8000, io_idle_ms=3000, session_ms=15000, shutdown_grace_ms=1000)
        host_policy.write_text(json.dumps(ceiling), encoding="utf-8")
        host_probes = {"host_project_check": host_check, "host_project_fixture": host_run,
                       "host_project_isolated_replay": [*host_run, "--isolation-profile", "configured-project-replay"]}
        probes.update({name: (lambda argv=argv: host_sample(argv)) for name, argv in host_probes.items()})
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
            "files": fixture_hashes(project),
        }
    if host_probes:
        fixture = json.loads(host_run[-1].read_bytes())
        result["hostReplay"] = {"catalogSha256": fixture["catalog_sha256"], "expectedI32": 77,
                                "hostCalls": len(fixture["replies"]), "files": fixture_hashes(host_dir)}
    if linux_rss or windows_rss:
        memory = {
            "ledger_check": ledger_sample(check, None, memory=True),
            "ledger_file": ledger_sample(file, expected, memory=True),
            "shipping_batch_1000": batch_sample(memory=True),
        }
        if isolated:
            memory["configured_isolated_stdin"] = isolated_sample(memory=True)
        memory.update({name: host_sample(argv, memory=True) for name, argv in host_probes.items()})
        result["linuxPeakRssBytes" if linux_rss else "windowsParentPeakWorkingSetBytes"] = memory
    return result


def measure_project_batches(exe, directory, samples, linux_rss, windows_rss, row_counts,
                            *, reuse_only=False, timings=False, input_bytes=2):
    project = directory / "project-batches"
    shutil.copytree(ROOT / "examples/projects/configured-output", project)
    case_file = project / "cases.tsv"
    payload = project / "row.bin"
    payload.write_bytes(b"A\x00" + bytes(input_bytes - 2))
    if input_bytes != 2:
        # Keep the output comparison fixed while varying input transfer size.
        (project / "app.brc").write_bytes(
            b"module app; pub fn i32 transform(ref u8[] data){"
            b"let ref u8[] prefix=data[0..2]; output::emit(ref prefix); return 77;}")
    env = runtime_environment(directory)
    if sys.platform == "win32":
        env.update({name: os.environ[name] for name in ("LOCALAPPDATA", "USERPROFILE")})
    policy_file = project / "policy.json"
    policy = json.loads(policy_file.read_bytes())
    policy["worker"].update(startup_ms=8000, io_idle_ms=5000, session_ms=20000, shutdown_grace_ms=1000)
    policy_file.write_text(json.dumps(policy), encoding="utf-8")
    common = [exe, "test-project", project / "project.json", case_file, "--policy", policy_file,
              "--run", project / "run.json", "--isolated", "--report-json-v2", "--batch-metrics"]
    result = {"samplesPerWorkflow": samples, "rows": {}, "fixture": {
        "files": fixture_hashes(project), "expectedI32": 77, "expectedOutputHex": "4100",
    }}

    phase_keys = ("start_pack_ticks", "startup_compile_ticks", "input_pack_ticks", "row_roundtrip_ticks")
    result["fixture"]["inputBytes"] = input_bytes

    def sample(argv, count, mode, launches, *, memory=False):
        process, amount = cli_sample(argv, project, env, memory=memory, windows_rss=windows_rss, timeout=60)
        if process.returncode or not process.stdout.endswith(b"\n") or not process.stderr.endswith(b"\n"):
            raise ValueError(f"Project batch failed: {process}")
        records = [json.loads(line) for line in process.stdout.splitlines()]
        metrics = json.loads(process.stderr)
        schema = "browniec.test-project-report/v2"
        expected = [{"schema": schema, "row": row, "stage": "pass", "exit_code": 0,
                     "error": None, "location": None, "observed": {"return_i32": 77, "error": None}}
                    for row in range(1, count + 1)]
        expected.append({"schema": schema, "passed": count})
        expected_metrics = {"schema": "browniec.test-project-batch-metrics/v1", "mode": mode,
                            "worker_starts": launches, "compiles_observed": launches, "failure_stage": None}
        if timings and mode == "reused":
            expected_metrics["schema"] = "browniec.test-project-batch-timings/v1"
            for key in phase_keys:
                ticks = metrics.pop(key, None)
                if type(ticks) is not int or ticks < 0:
                    raise ValueError(f"Invalid {key}: {ticks}")
                if not memory:
                    phases[key].append(ticks * 100)
        if records != expected or metrics != expected_metrics:
            raise ValueError(f"Unexpected project batch output: {process}")
        return amount

    for count in row_counts:
        case_bytes = b"file:row.bin\treturn\t77\t4100\n" * count
        case_file.write_bytes(case_bytes)
        reused = [*common[:-1], "--reuse-worker", "--batch-timings" if timings else "--batch-metrics"]
        modes = [] if reuse_only else [("perRow", common, count)]
        modes.append(("reused", reused, 1))
        phases = {key: [] for key in phase_keys}
        clocks = {mode: [] for mode, _, _ in modes}
        for _ in range(samples):
            for mode, argv, launches in modes:
                clocks[mode].append(sample(argv, count, "per_row" if mode == "perRow" else mode, launches))
        entry = {mode: {"elapsed": summary(clocks[mode]), "workerStarts": starts, "compilesObserved": starts}
                 for mode, _, starts in modes}
        if timings:
            entry["reused"]["phases"] = {key.removesuffix("_ticks"): summary(values)
                                         for key, values in phases.items()}
        entry["casesSha256"] = sha256(case_bytes)
        if linux_rss or windows_rss:
            key = "linuxPeakRssBytes" if linux_rss else "windowsParentPeakWorkingSetBytes"
            for mode, argv, launches in modes:
                metric_mode = "per_row" if mode == "perRow" else mode
                entry[mode][key] = max(sample(argv, count, metric_mode, launches, memory=True) for _ in range(3))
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
    parser.add_argument("--host-replay", action="store_true", help="measure host project check, fixture run and worker replay")
    parser.add_argument("--isolated-project-batches", action="store_true",
                        help="compare per-row and reused workers on project batches of 1, 16 and 64 rows")
    parser.add_argument("--reuse-only", action="store_true", help="measure only the reused project worker")
    parser.add_argument("--batch-timings", action="store_true", help="measure parent-observed reused batch phases")
    parser.add_argument("--batch-input-bytes", type=int, default=2, help="2 to 4096 bytes per project row")
    parser.add_argument("--batch-rows", type=int, nargs="+", help="select project batch sizes, from 1 to 64 rows")
    args = parser.parse_args()
    if not 20 <= args.samples <= 1000:
        parser.error("use 20–1,000 samples per workflow")
    if args.linux_rss and (sys.platform != "linux" or not Path("/usr/bin/time").is_file()):
        parser.error("--linux-rss requires Linux and /usr/bin/time")
    if args.linux_isolated and sys.platform != "linux":
        parser.error("--linux-isolated requires Linux")
    if args.windows_rss and sys.platform != "win32":
        parser.error("--windows-rss requires Windows")
    if not 2 <= args.batch_input_bytes <= 4096:
        parser.error("--batch-input-bytes requires 2 to 4096 bytes")
    if (args.reuse_only or args.batch_timings or args.batch_input_bytes != 2) and not args.isolated_project_batches:
        parser.error("batch options require --isolated-project-batches")
    if args.batch_rows is not None and (not args.isolated_project_batches
                                        or not all(1 <= count <= 64 for count in args.batch_rows)
                                        or len(set(args.batch_rows)) != len(args.batch_rows)):
        parser.error("--batch-rows requires --isolated-project-batches and distinct sizes from 1 to 64")
    if args.host_replay and args.isolated_project_batches:
        parser.error("--host-replay measures single runs and cannot be combined with --isolated-project-batches")

    exe = args.exe.resolve(strict=True)
    digest = sha256(exe.read_bytes())
    info_path = exe.parent / "BUILD-INFO.json"
    info = json.loads(info_path.read_bytes()) if info_path.is_file() else None
    if info is not None and info["executableSha256"] != digest:
        raise ValueError("Executable does not match its BUILD-INFO.json")
    with TemporaryDirectory(prefix="browniec-workflow-bench-") as work:
        if args.isolated_project_batches:
            result = measure_project_batches(exe, Path(work), args.samples, args.linux_rss, args.windows_rss,
                                             args.batch_rows or (1, 16, 64), reuse_only=args.reuse_only,
                                             timings=args.batch_timings, input_bytes=args.batch_input_bytes)
        else:
            result = measure(exe, Path(work), args.samples, args.linux_rss, args.linux_isolated,
                             args.windows_rss, args.configured_isolated, args.host_replay)
    print(json.dumps({"schema": "browniec.workflow-benchmark/v1", "artifact": info,
                      "executableSha256": digest, "platform": platform.platform(), **result}, indent=2))


if __name__ == "__main__":
    main()
