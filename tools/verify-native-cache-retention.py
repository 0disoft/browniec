"""Exercise the pinned Windows compiler's native object cache in disposable roots."""

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from time import time


ROOT = Path(__file__).resolve().parents[1]
COMPILER = ROOT / "build/toolchain/fairyc.exe"
MIB = 1024 * 1024
DIGEST = re.compile(r"[0-9a-f]{64}")


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def stamp(path, instant):
    os.utime(path, (instant, instant))


def seed(root, count, size):
    # The sweeper counts digest-shaped generations by name and length. The
    # synthetic data is only a retention fixture, never a link input.
    seeded = []
    for index in range(count):
        key = hashlib.sha256(f"retention-fixture-{index}".encode()).hexdigest()
        path = root / key / (key + ".json")
        path.parent.mkdir(parents=True)
        with path.open("xb") as record:
            record.truncate(size)
        stamp(path, 1700000000 + index)
        seeded.append(path)
    return seeded


def generations(root):
    return {path for path in root.glob("*/*.json")
            if DIGEST.fullmatch(path.parent.name) and DIGEST.fullmatch(path.stem)}


def inspect(root, seeded, evictions, entry_limit, byte_limit, record_limit):
    current = generations(root)
    survivors = set(seeded[evictions:])
    require(current.intersection(seeded) == survivors,
            f"{root.parent.name} evicted the wrong generations")
    fresh = current - survivors
    require(len(fresh) == 1, f"Expected one compiler-produced generation in {root}")
    record = fresh.pop()
    encoded = record.read_bytes()
    digest = hashlib.sha256(encoded).hexdigest()
    require(record.stem == digest and 0 < len(encoded) <= record_limit,
            f"Invalid generated record identity or length in {root}")
    total = sum(path.stat().st_size for path in current)
    require(len(current) <= entry_limit and total <= byte_limit,
            f"Retention bounds exceeded in {root}")
    return dict(seedCount=len(seeded), evicted=evictions, retainedCount=len(current),
                retainedBytes=total, generatedRecordSha256=digest)


def run(command, env, cwd):
    result = subprocess.run(command, env=env, cwd=cwd, capture_output=True, timeout=120)
    require(result.returncode == 0,
            f"{command[0]} exited {result.returncode}: {result.stderr.decode(errors='replace')}")
    return result


def verify(directory, release):
    project = directory / "project"
    scratch = directory / "scratch"
    cache_base = directory / "local-app-data"
    (project / "src").mkdir(parents=True)
    scratch.mkdir()
    environment = dict(os.environ, LOCALAPPDATA=str(cache_base), TEMP=str(scratch), TMP=str(scratch))
    runtime = cache_base / "fairyc/native-runtime-v1/v1"
    unit = cache_base / "fairyc/native-unit-v1/v1"
    count, size = (5, 14 * MIB) if release else (64, 1)
    runtime_seeds = seed(runtime, count, size)
    unit_seeds = seed(unit, 3, 1) if release else []
    expired = runtime_seeds[-1].with_name(".tmp-expired")
    recent = runtime_seeds[-1].with_name(".tmp-active")
    unknown = runtime.parent / "future/v1/notes.txt"
    unknown.parent.mkdir(parents=True)
    sentinels = {recent: b"active writer", unknown: b"unowned file"}
    for path, content in sentinels.items():
        path.write_bytes(content)
    expired.write_bytes(b"abandoned writer")
    stamp(expired, time() - 48 * 3600)

    (project / "fairy.toml").write_bytes(b'''schema = "fairyc.manifest/v1"
[package]
uid = "browniec.cache.retention.fixture"
name = "cache-probe"
version = "0.1.0"
language = "fairyc-language/20"
source = "src"
''')
    (project / "src/main.fy").write_bytes(b"module main; fn i32 main(){return 77;}\n")
    run([COMPILER, "check"], environment, project)
    lock = (project / "fairy.lock").read_bytes()
    build = [COMPILER, "build", "--locked"]
    if release:
        build.append("--release")
    run(build, environment, project)
    image = project / "build/cache-probe.exe"
    result = subprocess.run([image], cwd=project, env=environment, capture_output=True, timeout=15)
    require(result.returncode == 77 and result.stdout == result.stderr == b"", "Unexpected fixture result")
    require((project / "fairy.lock").read_bytes() == lock, "Locked build changed its lockfile")
    require(not expired.exists(), "Expired temporary file survived cache collection")
    require(all(path.read_bytes() == expected for path, expected in sentinels.items()),
            "Cache collection changed a live temporary or unowned file")
    require(not any(scratch.iterdir()), "Build left private invocation scratch")
    metrics = dict(runtime=inspect(runtime, runtime_seeds, 1, 64, 64 * MIB, 16 * MIB),
                   imageSha256=hashlib.sha256(image.read_bytes()).hexdigest(), fixtureExit=77,
                   expiredRemoved=True, activePreserved=True, unownedPreserved=True)
    if release:
        metrics["unit"] = inspect(unit, unit_seeds, 2, 2, 4 * MIB, 2 * MIB)
    else:
        require(not unit.parent.exists(), "Development build unexpectedly opened the unit store")
    return metrics


def main():
    require(os.name == "nt" and not {"CL", "_CL_", "LINK"}.intersection(k.upper() for k in os.environ),
            "Windows and default compiler/linker options are required")
    toolchain = json.loads((ROOT / "toolchain.json").read_bytes())
    compiler_sha = hashlib.sha256(COMPILER.read_bytes()).hexdigest()
    require(compiler_sha == toolchain["platforms"]["windows/amd64"]["sha256"], "Compiler does not match pin")
    receipt = dict(compilerSha256=compiler_sha, compilerRevision=toolchain["compiler"]["revision"], profiles={})
    for profile in ("development", "release"):
        with TemporaryDirectory(prefix="native-cache-", dir=ROOT / "build") as directory:
            receipt["profiles"][profile] = verify(Path(directory), profile == "release")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
