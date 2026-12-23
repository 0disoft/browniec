"""Build the isolated Linux ABI 5 SDK from the verified Fairy C 4.38 host profile."""

import argparse
import hashlib
import json
import platform
import shutil
import subprocess
from importlib import import_module
from pathlib import Path

from abi5.package import package

PROFILE = Path(__file__).resolve().parent / "abi5/fc24"
MANIFEST = "c203170550709080f8d600faa66a4409a11d2e3dde35a120540dd9f818e1ea14"
TARGET = "x86_64-linux-gnu"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def authenticate(kit):
    manifest = kit / "manifest.json"
    if sha(manifest) != MANIFEST:
        raise ValueError("Expected the published v4.38.0 verification SDK")
    data = json.loads(manifest.read_bytes())
    expected = dict(data["files"])
    for path in kit.rglob("*"):
        if path.is_symlink():
            raise ValueError(f"Unexpected link: {path}")
        if path.is_file() and path != manifest:
            if sha(path) != expected.pop(path.relative_to(kit).as_posix(), None):
                raise ValueError(f"Unexpected SDK input: {path}")
    if expected or sha(kit / "bin/fairyc") != data["compiler"]["sha256"]:
        raise ValueError("Incomplete verification SDK or compiler mismatch")
    return data


def stage(kit, out):
    """Keep the ABI 5 sources shared. Only migrate an exact reviewed staging tree."""
    source = out / "language21"
    import_module("build-abi5").stage_engine(source)
    inputs = kit / "inputs"
    shutil.copyfile(inputs / "engine/fairy.lock", source / "fairy.lock")
    engine = out / "engine"
    # The pinned migrator checks every input, --plan-effects and both alloc
    # declarations before accepting the plan hash. It also verifies the result.
    result = subprocess.run(
        ["node", kit / "tools/brownie-baseline/migrate24.mjs", kit / "bin/fairyc",
         inputs / "control.json", source, engine],
        check=True, stdout=subprocess.PIPE, timeout=300,
    )
    (out / "effects.json").write_bytes(result.stdout)
    shutil.copytree(inputs / "host", engine / "host")
    if sha(PROFILE / "fairy.host.json") != sha(inputs / "fairy.host.json"):
        raise ValueError("Unreviewed host profile")
    shutil.copyfile(PROFILE / "fairy.host.json", engine / "fairy.host.json")
    lock = json.loads((PROFILE / "fairy.lock").read_bytes())
    graph = dict(lock)
    if not graph.pop("native").get(TARGET + "/host-release"):
        raise ValueError("Missing native release lock")
    if graph != json.loads((engine / "fairy.lock").read_bytes()):
        raise ValueError("Migrated dependency graph changed")
    shutil.copyfile(PROFILE / "fairy.lock", engine / "fairy.lock")
    return lock


def build(kit, out):
    if (platform.system(), platform.machine()) != ("Linux", "x86_64"):
        raise RuntimeError("Linux AMD64 required")
    info = authenticate(kit)
    if out.is_relative_to(kit):
        raise ValueError("Keep output outside the verification SDK")
    out.mkdir(parents=True)
    lock = stage(kit, out)
    engine = out / "engine"
    lib = engine / "build/libbrownie.so.5"
    subprocess.run(
        [kit / "bin/fairyc", "build-lib", "--host-library", "--locked",
         "--release", "--output", "build/libbrownie.so.5"],
        cwd=engine, check=True, timeout=600,
    )
    if sha(engine / "fairy.lock") != sha(PROFILE / "fairy.lock"):
        raise ValueError("Compiler modified the reviewed lock")
    root = next(p for p in lock["packages"] if p["id"] == lock["root"])
    sdk = out / "native"
    (sdk / "lib").mkdir(parents=True)
    shutil.copy2(lib, sdk / "lib" / lib.name)
    receipt = dict(version=root["version"], abiRevision=5,
                   compilerRevision=info["compiler"]["revision"],
                   sourceDigest=root["sourceDigest"], librarySha256=sha(lib),
                   target=TARGET, profile="native")
    (sdk / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    package(sdk)
    print(sdk)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("verification_sdk", type=Path)
    parser.add_argument("new_output", type=Path)
    args = parser.parse_args()
    build(args.verification_sdk.resolve(), args.new_output.resolve())
