"""Create a private copy for the 3.65 fixed-input experiment."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def stage(root):
    original = root / "web"
    dest = root / "experiment"
    record = json.loads((original / "build.json").read_bytes())
    if record["brownie"] != "3.65.0" or dest.exists():
        raise ValueError("expected a clean 3.65.0 candidate")
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        source = Path(__file__).resolve().parents[3]
        tree = Path(tmp) / "experiment"
        shutil.copytree(source / "tools", tree / "tools")
        (tree / "tests").symlink_to(source / "tests")
        modules = tree / "tools/web"
        work = tree / "web"
        shutil.copytree(original, work)
        # The build receipt also lists four compiler inputs outside the web SDK.
        sources = {"host.c", "abi5_runtime.c", "stage0_text_view.c", "engine.c"}
        assets = set(record["sha256"]) - sources
        if assets != {p.name for p in work.iterdir()} - {"build.json"}:
            raise ValueError("unexpected SDK inventory")
        for name in assets:
            digest = record["sha256"][name]
            if hashlib.sha256((work / name).read_bytes()).hexdigest() != digest:
                raise ValueError("stale SDK file " + name)
        patch = Path(__file__).resolve().with_name("fixed-inputs.patch")
        session = (modules / "scalar-session.js").read_bytes()
        scalar = (work / "scalar.mjs").read_bytes()
        if not scalar.endswith(session):
            raise ValueError("different scalar adapter")
        for name in ("typed-batch.mjs", "typed-worker.mjs"):
            if (work / name).read_bytes() != (modules / name).read_bytes():
                raise ValueError("different Worker source")
        subprocess.run(["patch", "--batch", "--fuzz=0", "-p1", "-i", patch], cwd=modules, check=True)
        (work / "scalar.mjs").write_bytes(scalar[:-len(session)] + (modules / "scalar-session.js").read_bytes())
        for name in ("typed-batch.mjs", "typed-worker.mjs"):
            shutil.copy(modules / name, work / name)
        for name in ("typed-batch.mjs", "typed-worker.mjs", "scalar.mjs"):
            record["sha256"][name] = hashlib.sha256((work / name).read_bytes()).hexdigest()
        record["experiment"] = "fixed-inputs"
        (work / "build.json").write_text(json.dumps(record, indent=2) + "\n")
        tree.rename(dest)


if __name__ == "__main__":
    stage(Path(sys.argv[1]).resolve())
