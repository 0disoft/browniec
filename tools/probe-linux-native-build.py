"""Record each C compiler invocation from a locked Linux AMD64 workspace build."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parents[1]
PARTITION = re.compile(r"part_\d+\.c\Z")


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
    item = {"pid": os.getpid(), "phase": "compile" if source else "link",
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
    args = parser.parse_args()
    if sys.platform != "linux":
        parser.error("run the probe from Linux")
    compiler = shutil.which(args.cc)
    if compiler is None:
        parser.error(f"{args.cc} is missing from PATH")
    fairyc = args.fairyc.resolve(strict=True)
    folder = (ROOT / args.report).resolve()
    if not folder.is_relative_to(ROOT / "build") or folder == ROOT / "build":
        parser.error("--report must be a new directory below build/")
    folder.mkdir(parents=True)
    log = folder / "compiler.jsonl"
    wrapper = folder / args.cc
    wrapper.write_text(
        f"#!{sys.executable}\nimport sys\n"
        f"sys.path.insert(0, {str(Path(__file__).parent)!r})\n"
        f"probe = __import__({Path(__file__).stem!r})\n"
        f"raise SystemExit(probe.compiler_call({compiler!r}, {str(log)!r}, sys.argv[1:]))\n",
        encoding="utf-8",
    )
    wrapper.chmod(0o700)
    env = dict(os.environ, PATH=f"{folder}{os.pathsep}{os.environ['PATH']}", PYTHONDONTWRITEBYTECODE="1")
    output = (folder / "browniec").relative_to(ROOT)
    flags = ["experimental", "build-workspace", "--target", "x86_64-linux-gnu", "--cc",
             args.cc, "--profile", args.profile, "--locked", "--output", output.as_posix()]
    locked = (ROOT / "fairy.lock").read_bytes()
    start = time.monotonic_ns()
    run = subprocess.run([fairyc, *flags], cwd=ROOT, env=env, timeout=900)
    elapsed = time.monotonic_ns() - start
    if (ROOT / "fairy.lock").read_bytes() != locked:
        raise RuntimeError("Build modified fairy.lock")
    events = [json.loads(row) for row in log.read_bytes().splitlines()] if log.exists() else []
    starts = {event["pid"]: event for event in events if event["event"] == "start"}
    ends = {event["pid"]: event for event in events if event["event"] == "exit"}
    origin = min((event["timeNs"] for event in starts.values()), default=start)
    calls = [dict(row, startedSeconds=(row["timeNs"] - origin) / 1e9,
                  durationSeconds=(ends[pid]["timeNs"] - row["timeNs"]) / 1e9 if pid in ends else None,
                  status=ends[pid]["status"] if pid in ends else None)
             for pid, row in starts.items()]
    data = {"fairycSha256": hashlib.sha256(fairyc.read_bytes()).hexdigest(),
            "lockSha256": hashlib.sha256(locked).hexdigest(), "compiler": compiler,
            "flags": flags, "status": run.returncode, "buildSeconds": elapsed / 1e9,
            "compilerSpanSeconds": (max((row["timeNs"] for row in events), default=origin) - origin) / 1e9,
            "calls": calls}
    if run.returncode == 0:
        data["executableSha256"] = hashlib.sha256((ROOT / output).read_bytes()).hexdigest()
    report = folder / "report.json"
    report.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(report, flush=True)
    return run.returncode


if __name__ == "__main__":
    raise SystemExit(main())
