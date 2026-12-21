"""Exercise activation, broken inputs and rollback only under a temporary root."""

import argparse
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from unittest.mock import patch

from abi5 import bundle


def rejected(action):
    try:
        action()
    except (ValueError, OSError):
        return
    raise AssertionError("unexpected activation")


def smoke(folder):
    # Start independent browser sessions, each with newly prepared plans.
    output = bundle.run(
        "node",
        bundle.TOOLS / "web/verify.cjs",
        "--sdk",
        folder / "native",
        "--web-dir",
        folder / "web",
    )
    assert json.loads(output)["singleWorker"]["requests"] == 1


def rehearse(candidate, previous, root):
    deployment = root / "deployment"
    deployment.mkdir()
    # Seed a previously verified installation, which may predate these verifiers.
    seed = deployment / "releases/session-seed"
    seed.mkdir(parents=True)
    old_hash = bundle.digest(previous / bundle.MANIFEST)
    old = bundle.validate(previous, old_hash, fresh=False)
    for part in bundle.PARTS:
        shutil.copytree(previous / part, seed / part, symlinks=True)
    shutil.copyfile(previous / bundle.MANIFEST, seed / bundle.MANIFEST)
    prior = {
        "version": old["version"],
        "path": "releases/session-seed",
        "sha256": old_hash,
        "previous": None,
    }
    (seed / "session.json").write_text(json.dumps(prior))
    link = deployment / "current"
    link.symlink_to(prior["path"])
    sha = bundle.digest(candidate / bundle.MANIFEST)
    new = bundle.validate(candidate, sha, fresh=True)
    copy = root / "copy"
    shutil.copytree(candidate, copy, symlinks=True)

    def activate():
        return bundle.switch(deployment, sha, copy)

    rejected(lambda: bundle.switch(deployment, "0" * 64, copy))
    for name in (
        "web/worker.mjs",
        "web/typed-worker.mjs",
        "web/fairyc.wasm",
        "web/scalar.wasm",
        "native/receipt.json",
        "reference/schemas/v5/tick-replay.schema.json",
    ):
        path = copy / name
        original = path.read_bytes()
        incoming = (seed / name).read_bytes() if (seed / name).exists() else b""
        path.write_bytes(incoming if incoming != original else original + b"\n")
        rejected(activate)
        assert link.resolve() == seed
        path.write_bytes(original)
    with patch.object(bundle, "fingerprint", return_value={}):
        rejected(activate)
    with patch.object(Path, "replace", side_effect=OSError("pointer failure")):
        rejected(activate)
    assert list((deployment / "releases").iterdir()) == [seed]
    assert bundle.current(deployment) == prior
    print("PASS mixed files, stale verification and interrupted activation", flush=True)

    state = activate()
    active = link.resolve(strict=True)
    assert active != seed and state["version"] == new["version"]
    assert bundle.current(deployment) == state
    assert bundle.validate(active, sha, fresh=True) == new
    assert bundle.validate(seed, old_hash, fresh=False) == old
    smoke(active)
    rejected(lambda: bundle.switch(deployment, "0" * 64))
    assert link.resolve() == active
    restored = bundle.switch(deployment, old_hash)
    fresh = link.resolve(strict=True)
    assert fresh not in (active, seed) and restored["previous"]["path"] == state["path"]
    assert bundle.validate(fresh, old_hash, fresh=False) == old
    assert bundle.validate(active, sha, fresh=True) == new
    smoke(fresh)
    print(
        "PASS new sessions",
        prior["version"],
        "->",
        state["version"],
        "->",
        restored["version"],
        flush=True,
    )

    # Model a build with consistent packaging hashes but a Worker that fails at startup.
    worker = copy / "web/worker.mjs"
    worker.write_text('throw Error("Worker startup failure fixture");\n')
    record = copy / "web/build.json"
    obj = bundle.read(record)
    obj["sha256"]["worker.mjs"] = bundle.digest(worker)
    record.write_text(json.dumps(obj))
    try:
        bundle.verify(copy)
    except subprocess.CalledProcessError as exc:
        assert exc.cmd[0] == "node" and Path(exc.cmd[1]).name == "verify.cjs", exc
    else:
        raise AssertionError("broken Worker passed Chrome")
    assert not (copy / bundle.MANIFEST).exists()
    rejected(activate)
    assert link.resolve() == fresh
    print("PASS failed Chrome invalidates approval and preserves current")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--previous", type=Path)
    args = parser.parse_args()
    candidate = args.candidate.resolve(strict=True)
    previous = args.previous.resolve(strict=True) if args.previous else candidate
    links = [
        bundle.ROOT / "build" / name for name in ("sdk5", "sdk5-reference", "web5")
    ]
    before = [os.readlink(p) if p.is_symlink() else None for p in links]
    with tempfile.TemporaryDirectory() as tmp:
        rehearse(candidate, previous, Path(tmp))
    assert before == [os.readlink(p) if p.is_symlink() else None for p in links]


if __name__ == "__main__":
    main()
