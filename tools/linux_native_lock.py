"""Prepare Fairy C native profiles on Linux or Windows without changing the source graph."""
import json
import subprocess
import sys
from importlib import import_module
from pathlib import Path


def lock_release(compiler: Path, source: Path) -> str:
    subprocess.run([compiler, "check", "--locked"], cwd=source, check=True, stdout=sys.stderr, timeout=600)
    path = source / "fairy.lock"
    original = json.loads(path.read_bytes())
    previous = original.pop("native", {})
    prefix = "x86_64-windows-msvc" if sys.platform == "win32" else "x86_64-linux-gnu"
    # The lock command has a fixed deadline per compile. Retain the compiler's
    # own cache between attempts, including in disposable packaging directories.
    for attempt in range(1, 7):
        result = subprocess.run([compiler, "lock", "--native", "--release"], cwd=source,
                                capture_output=True, check=False, timeout=600)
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
    for key, value in previous.items():
        if not key.startswith(prefix + "/") and native.get(key) != value:
            raise ValueError("Another platform's native lock changed")
    return native[prefix + "/release"]


def main():
    root = Path(__file__).resolve().parents[1]
    setup = import_module("setup-toolchain")
    target = setup.host_target()
    config = setup.load_config(root)
    compiler = root / "build/toolchain" / config["platforms"][target]["executable"]
    setup.validate_compiler(compiler, config, target)
    print(lock_release(compiler, root))


if __name__ == "__main__":
    main()
