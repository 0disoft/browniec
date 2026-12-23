"""Stage and link the language 24 host without a verification SDK or migration step."""

import hashlib
import json
import shutil
import subprocess
from importlib import import_module
from pathlib import Path

from embed_sdk_build import LINUX_TARGET, ROOT, linux_stage, write

PROFILE = Path(__file__).resolve().parent
ABI = PROFILE.parent


def stage_host(engine, repository, revision):
    host = engine / "host"
    host.mkdir()
    descriptor = json.loads((engine / "fairy.host.json").read_bytes())
    runtime = ROOT / "native/runtime-engine"
    inputs = json.loads((runtime / "transport.json").read_bytes())["runtimeInputs"]
    generate = import_module("build-linux-c-sdk").runtime_source
    write(host / "runtime.c", generate(repository, revision, inputs))

    # These two bridge files must match the compiler, not the legacy C emitter.
    for name, source in (("fc5.h", "fc5.h"), ("bridge.inc", "bridge.c.inc")):
        data = linux_stage(
            "Fairy ABI 5 bridge",
            ["git", "show", f"{revision}:tools/dev/fairyc-brownie/{source}"],
            cwd=repository, stdout=subprocess.PIPE, timeout=30,
        )
        (host / name).write_bytes(data)

    for name in descriptor["headers"] + descriptor["sources"]:
        if name in ("runtime.c", "fc5.h", "bridge.inc"):
            continue
        if name in ("host.c", "lanes.h"):
            folder = PROFILE
        elif name == "compile_metrics.inc":
            folder = runtime
        elif name.startswith("brownie"):
            folder = ROOT / "include"
        else:
            folder = ABI
        shutil.copyfile(folder / name, host / name)


def compile_host(compiler, engine, lib):
    pin = json.loads((PROFILE / "toolchain.json").read_bytes())
    if hashlib.sha256(compiler.read_bytes()).hexdigest() != pin["linuxAmd64"]:
        raise ValueError("Expected the pinned Fairy C v4.38.0 Linux AMD64 compiler")
    config = json.loads((ROOT / "toolchain.json").read_bytes())
    repository = ROOT / config["source"]["localRepository"]
    engine.mkdir()
    for name in ("fairy.toml", "fairy.lock", "fairy.host.json"):
        shutil.copyfile(PROFILE / name, engine / name)
    shutil.copytree(PROFILE / "src", engine / "src")
    locked = (engine / "fairy.lock").read_bytes()
    graph = json.loads(locked)
    sdk = [p["id"] for p in graph["packages"] if p["role"] == "standard-library"]
    if (graph["language"] != "fairyc-language/24" or sdk != [pin["sdk"]]
            or not graph["native"].get(LINUX_TARGET + "/host-release")):
        raise ValueError("Unexpected language, SDK or native host lock")
    stage_host(engine, repository, pin["revision"])
    trace = linux_stage(
        "Fairy effects", [compiler, "effects", "--json", "--trace"],
        cwd=engine, stdout=subprocess.PIPE, timeout=120,
    )
    (engine.parent / "effects.json").write_bytes(trace)
    report = json.loads(trace)
    allocations = sorted(row["function"] for row in report["functions"]
                         if "alloc" in row["effects"])
    if (not report["accepted"] or report["diagnostics"]
            or report["language"] != graph["language"] or allocations != [
                "$p1::source_snapshot::duplicate", "$p1::source_snapshot::freeze_wide",
            ]):
        raise ValueError("Unreviewed ABI 5 execution effects")
    linux_stage(
        "Fairy locked ABI 5 host",
        [compiler, "build-lib", "--host-library", "--locked", "--release",
         "--output", "build/libbrownie.so.5"],
        cwd=engine, timeout=600,
    )
    if (engine / "fairy.lock").read_bytes() != locked:
        raise ValueError("Build changed the approved host lock")
    shutil.copy2(engine / "build/libbrownie.so.5", lib)
    return pin["revision"]
