"""Prepare Fairy C 1.9 native profiles on Linux without changing the source graph."""
from importlib import import_module
import json
from pathlib import Path
import subprocess
import sys


def lock_release(compiler: Path, source: Path) -> str:
    subprocess.run([compiler, "check", "--locked"], cwd=source, check=True, stdout=sys.stderr, timeout=600)
    path = source / "fairy.lock"
    original = json.loads(path.read_bytes())
    original.pop("native", None)
    # The lock command has a fixed deadline per compile. Retain the compiler's
    # own cache between attempts, including in disposable packaging directories.
    for attempt in range(1, 7):
        result = subprocess.run([compiler, "lock", "--native", "--release"], cwd=source,
                                capture_output=True, timeout=600)
        if result.returncode == 0:
            break
        if (attempt == 6 or b"partitioned C build" not in result.stderr
                or b"context deadline exceeded" not in result.stderr):
            raise RuntimeError(result.stderr.decode(errors="replace"))
        print(f"Native lock timed out on attempt {attempt}. Reusing completed partitions.", file=sys.stderr)
    locked = json.loads(path.read_bytes())
    native = locked.pop("native")
    if locked != original:
        raise ValueError("Source graph changed during native lock generation")
    return native["x86_64-linux-gnu/release"]


def main():
    root = Path(__file__).resolve().parents[1]
    setup = import_module("setup-toolchain")
    target = setup.host_target()
    if target != "linux/amd64":
        raise SystemExit("Linux AMD64 is required")
    config = setup.load_config(root)
    compiler = root / "build/toolchain/fairyc"
    setup.validate_compiler(compiler, config, target)
    print(lock_release(compiler, root))


if __name__ == "__main__":
    main()
