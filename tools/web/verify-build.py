"""Exercise review and rejection against disposable inputs, including the real adapter."""

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from build import check_profile

ROOT = Path(__file__).resolve().parents[2]


def verify_profile(work, target, version):
    inputs = {}
    for name in ["engine.c", *target["sources"]]:
        data = name.encode()
        (work / name).write_bytes(data)
        inputs[name] = hashlib.sha256(data).hexdigest()
    (work / "sdk.instance").write_text("test-sdk\n")
    profile = dict(
        target,
        schema="fairyc.brownie-engine/v1",
        version=version,
        compiledSDK="test-sdk",
        inputs=inputs,
    )
    path = work / "engine-profile.json"
    path.write_text(json.dumps(profile))
    check_profile(work, version)
    for change in [{"compiledSDK": "other"}, {"exports": []}, {"inputs": {}}]:
        path.write_text(json.dumps({**profile, **change}))
        try:
            check_profile(work, version)
        except ValueError:
            continue
        raise AssertionError(f"accepted changed engine profile: {change}")


def verify(root, candidate=None):
    config = json.loads((ROOT / "toolchain.json").read_bytes())
    config["source"]["localRepository"] = str(
        (ROOT / config["source"]["localRepository"]).resolve()
    )
    (root / "toolchain.json").write_text(json.dumps(config))
    tools = root / "tools"
    for name in ["web", "abi5"]:
        shutil.copytree(ROOT / "tools" / name, tools / name)
    for path in (ROOT / "tools").glob("*.py"):
        shutil.copy(path, tools)
    (root / "src").symlink_to(ROOT / "src")
    build = root / "build"
    sdk = build / "sdk5"
    (sdk / "lib").mkdir(parents=True)
    if candidate is None:
        native = (ROOT / "build/sdk5").resolve(strict=True)
        engine = native.parent / "engine"
    else:
        native = candidate / "native"
        engine = candidate / ".build/native/engine"
    shutil.copy(native / "receipt.json", sdk)
    shutil.copy(native / "lib/libbrownie.so.5", sdk / "lib")
    shutil.copytree(engine, build / "engine")
    previous = build / "previous"
    previous.mkdir()
    (previous / "marker").write_bytes(b"previous")
    active = build / "web5"
    active.symlink_to(previous)
    command = [sys.executable, "-B", tools / "web/build.py"]

    def review():
        return json.loads(
            subprocess.check_output([*command, "--review"], cwd=root, timeout=30)
        )

    def reject(message):
        result = subprocess.run(
            command, cwd=root, capture_output=True, text=True, check=False, timeout=60
        )
        assert result.returncode and message in result.stderr, result
        assert (
            active.resolve() == previous
            and (active / "marker").read_bytes() == b"previous"
        )

    baseline = review()
    assert baseline["change"] == "matched"
    manifest = tools / "abi5/fairy.toml"
    text = manifest.read_text()
    manifest.write_text(
        text.replace(f'version = "{baseline["version"]}"', 'version = "999.0.0"')
    )
    changed = review()
    assert changed["change"] == "version-only"
    assert changed["engineSHA256"] != baseline["engineSHA256"]
    assert changed["versionIndependentSHA256"] == baseline["versionIndependentSHA256"]
    reject("unreviewed snapshot (version-only)")
    manifest.write_text(text)
    extra = tools / "abi5/extra.fy"
    extra.write_text("module extra;\n")
    assert review()["change"] == "engine-source-or-manifest-changed"
    reject("unreviewed snapshot (engine-source-or-manifest-changed)")
    extra.unlink()
    receipt = sdk / "receipt.json"
    receipt.write_text(
        json.dumps(dict(json.loads(receipt.read_bytes()), version="0.0.0"))
    )
    reject("rebuild the matching Linux SDK")
    shutil.copy(native / "receipt.json", sdk)
    stale = build / "engine/src/vm.fy"
    stale.write_bytes(stale.read_bytes() + b"\n")
    reject("rebuild the matching Linux SDK")
    shutil.copy(engine / "src/vm.fy", stale)
    spec = tools / "web/target.json"
    target = json.loads(spec.read_bytes())
    verify_profile(root, target, baseline["version"])
    for field, error in [
        ("adapterSHA256", "unreviewed Fairy adapter"),
        ("patchedAdapterSHA256", "unexpected patched Fairy adapter"),
    ]:
        spec.write_text(json.dumps({**target, field: "0" * 64}))
        reject(error)
    print(
        "PASS version, engine, receipt, staged source and both adapter checks preserve web5"
    )


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        parser = argparse.ArgumentParser()
        parser.add_argument("--candidate", type=Path)
        candidate = parser.parse_args().candidate
        if candidate is None and (ROOT / "build/abi5-dev").is_symlink():
            candidate = (ROOT / "build/abi5-dev/sdk").resolve(strict=True)
        if candidate and json.loads((candidate / "web/build.json").read_bytes()).get("language") == 24:
            sys.path.insert(0, str(ROOT / "tools"))
            from abi5.fc24.integrated import verify_contract

            verify_contract(candidate)
            print("PASS matched language 24 engines, native and reference objects and WebAssembly")
        else:
            verify(Path(tmp), candidate)
