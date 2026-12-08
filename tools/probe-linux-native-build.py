"""Record each C compiler invocation from a locked Linux AMD64 workspace build."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parents[1]
PARTITION = re.compile(r"part_\d+\.[ci]\Z")
PROBE_LOG = "BROWNIEC_BUILD_PROBE_LOG"


def append_event(path, event):
    data = (json.dumps(event) + "\n").encode()
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        os.write(fd, data)
    finally:
        os.close(fd)


def compiler_call(compiler, log, args):
    source = next((arg for arg in args if PARTITION.fullmatch(arg)), None)
    link = "@objects.rsp" in args
    if source is None and not link:
        os.execv(compiler, [compiler, *args])
    start = time.monotonic_ns()
    phase = ("preprocess" if "-E" in args else "compile") if source else "link"
    item = {"pid": os.getpid(), "phase": phase,
            "file": source, "arguments": args}
    if source:
        path = Path(source)
        item["sourceBytes"] = path.stat().st_size
        item["headerBytes"] = Path("fy_bootstrap.h").stat().st_size
    append_event(log, dict(item, event="start", timeNs=start))
    process = subprocess.run([compiler, *args])
    append_event(log, dict(item, event="exit", timeNs=time.monotonic_ns(),
                           status=process.returncode))
    return process.returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fairyc", type=Path, required=True)
    parser.add_argument("--cc", choices=("clang", "gcc"), required=True)
    parser.add_argument("--profile", choices=("low", "optimized"), required=True)
    parser.add_argument("--report", type=Path, required=True,
                        help="new report directory below build/")
    parser.add_argument("--cache", choices=("ambient", "cold", "warm"), default="ambient")
    parser.add_argument("--cache-dir", type=Path, help="private cache directory shared by cold and warm builds")
    args = parser.parse_args()
    if sys.platform != "linux":
        parser.error("run the probe from Linux")
    import fcntl
    compiler = shutil.which(args.cc)
    if compiler is None:
        parser.error(f"{args.cc} is missing from PATH")
    if bool(args.cache_dir) != (args.cache != "ambient"):
        parser.error("--cache-dir is required for cold and warm builds only")
    fairyc = args.fairyc.resolve(strict=True)
    folder = (ROOT / args.report).resolve()
    if not folder.is_relative_to(ROOT / "build") or folder == ROOT / "build":
        parser.error("--report must be a new directory below build/")
    cache = args.cache_dir.resolve() if args.cache_dir else None
    if args.cache == "cold":
        cache.mkdir(parents=True)
        (cache / "xdg").mkdir()
    if args.cache == "warm" and not (cache / "xdg").is_dir():
        parser.error("warm build requires the private cache from a prior cold build")
    folder.mkdir(parents=True)
    log = (cache or folder) / "compiler.jsonl"
    wrapper = (cache or folder) / args.cc
    wrapper_source = (
        f"#!{sys.executable}\nimport os, sys\n"
        f"sys.path.insert(0, {str(Path(__file__).parent)!r})\n"
        f"probe = __import__({Path(__file__).stem!r})\n"
        f"raise SystemExit(probe.compiler_call({compiler!r}, os.environ[{PROBE_LOG!r}], sys.argv[1:]))\n"
    )
    if args.cache == "warm":
        if not wrapper.is_file() or wrapper.read_text(encoding="utf-8") != wrapper_source:
            parser.error("warm build must reuse the same compiler wrapper")
    else:
        wrapper.write_text(wrapper_source, encoding="utf-8")
        wrapper.chmod(0o700)
    env = dict(os.environ, PATH=f"{wrapper.parent}{os.pathsep}{os.environ['PATH']}", PYTHONDONTWRITEBYTECODE="1")
    env[PROBE_LOG] = str(log)
    if cache:
        env["XDG_CACHE_HOME"] = str(cache / "xdg")
    output = (folder / "browniec").relative_to(ROOT)
    flags = ["experimental", "build-workspace", "--target", "x86_64-linux-gnu", "--cc",
             args.cc, "--profile", args.profile, "--locked", "--output", output.as_posix()]
    locked = (ROOT / "fairy.lock").read_bytes()
    # Fairy C includes the whole environment in its cache key. The wrapper
    # and log path must stay fixed, even as the report destination changes.
    with (cache or folder).joinpath("probe.lock").open("wb") as lock_file:
        fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        log.write_bytes(b"")
        start = time.monotonic_ns()
        run = subprocess.run([fairyc, *flags], cwd=ROOT, env=env, timeout=900)
        elapsed = time.monotonic_ns() - start
        raw = log.read_bytes()
        if cache:
            (folder / "compiler.jsonl").write_bytes(raw)
    if (ROOT / "fairy.lock").read_bytes() != locked:
        raise RuntimeError("Build modified fairy.lock")
    events = [json.loads(row) for row in raw.splitlines()]
    starts = {event["pid"]: event for event in events if event["event"] == "start"}
    ends = {event["pid"]: event for event in events if event["event"] == "exit"}
    origin = min((event["timeNs"] for event in starts.values()), default=start)
    calls = [dict(row, startedSeconds=(row["timeNs"] - origin) / 1e9,
                  durationSeconds=(ends[pid]["timeNs"] - row["timeNs"]) / 1e9 if pid in ends else None,
                  status=ends[pid]["status"] if pid in ends else None)
             for pid, row in starts.items()]
    phases = {}
    for phase in ("preprocess", "compile", "link"):
        phase_calls = [row for row in calls if row["phase"] == phase]
        phase_events = [row["timeNs"] for row in events if row["phase"] == phase]
        phases[phase] = {
            "calls": len(phase_calls),
            "unfinished": sum(row["durationSeconds"] is None for row in phase_calls),
            "observedSpanSeconds": (max(phase_events) - min(phase_events)) / 1e9 if phase_events else None,
        }
    data = {"fairycSha256": hashlib.sha256(fairyc.read_bytes()).hexdigest(),
            "lockSha256": hashlib.sha256(locked).hexdigest(), "compiler": compiler,
            "compilerVersion": subprocess.check_output([compiler, "--version"], text=True, timeout=15).splitlines()[0],
            "platform": platform.platform(), "libc": "/".join(platform.libc_ver()), "cache": args.cache,
            "flags": flags, "status": run.returncode, "buildSeconds": elapsed / 1e9,
            "beforeFirstPartitionOrLinkSeconds": (origin - start) / 1e9 if starts else None,
            "compilerSpanSeconds": (max((row["timeNs"] for row in events), default=origin) - origin) / 1e9,
            "phases": phases, "calls": calls}
    if run.returncode == 0:
        data["executableSha256"] = hashlib.sha256((ROOT / output).read_bytes()).hexdigest()
    report = folder / "report.json"
    report.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(report, flush=True)
    return run.returncode


if __name__ == "__main__":
    raise SystemExit(main())
