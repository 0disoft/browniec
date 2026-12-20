"""Build the native Brownie 3 rule SDK for Linux AMD64."""

import argparse
import hashlib
import json
import platform
import shutil
import tempfile
from importlib import import_module
from pathlib import Path

from embed_sdk_build import (
    LINUX_TARGET,
    ROOT,
    emit,
    linux_stage,
    preview_bindings,
    write,
)


def build(reference=False):
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise RuntimeError("Linux AMD64 required")
    import_module("abi5.contracts").generate()
    compiler = ROOT / "build/toolchain/fairyc"
    target = json.loads((ROOT / "toolchain.json").read_bytes())["platforms"][
        "linux/amd64"
    ]
    if hashlib.sha256(compiler.read_bytes()).hexdigest() != target["sha256"]:
        raise RuntimeError("Unexpected Fairy C compiler")
    out = Path(tempfile.mkdtemp(prefix="abi5-", dir=ROOT / "build"))
    print(out, flush=True)
    src = ROOT / "tools/abi5"
    engine = out / "engine"
    (engine / "src").mkdir(parents=True)
    for module in (
        "errors",
        "catalog_digest",
        "arithmetic",
        "source_utf8_work",
        "literal_source",
        "source_snapshot",
        "literal_source_work",
        "literal_scan_work",
        "runtime_clock",
        "lexer_work",
        "metadata_budget",
        "static_image",
        "lexer",
    ):
        shutil.copyfile(ROOT / f"src/{module}.fy", engine / f"src/{module}.fy")
    shutil.copyfile(ROOT / "tools/abi3/cells.fy", engine / "src/cells.fy")
    for path in src.glob("*.fy"):
        shutil.copyfile(path, engine / "src" / path.name)
    shutil.copyfile(src / "fairy.toml", engine / "fairy.toml")
    source = emit(compiler, engine, out / "generated.c", LINUX_TARGET)
    write(out / "bindings.h", preview_bindings(source, "bc5_marker", "V", 10))
    contract = json.loads((ROOT / "native/runtime-engine/transport.json").read_bytes())
    pin = json.loads((ROOT / "toolchain.json").read_bytes())
    runtime = import_module("build-linux-c-sdk").runtime_source
    write(
        out / "runtime.c",
        runtime(
            ROOT / pin["source"]["localRepository"],
            target["compiler"]["revision"],
            contract["runtimeInputs"],
        ),
    )
    sdk = out / "sdk"
    (sdk / "lib").mkdir(parents=True)
    lib = sdk / "lib/libbrownie.so.5"
    linux_stage(
        "ABI 5",
        [
            "gcc",
            "-std=gnu11",
            "-D_GNU_SOURCE",
            "-O2",
            "-fPIC",
            *(["-DBC5_REFERENCE", "-fno-tree-vectorize"] if reference else ["-pthread"]),
            "-shared",
            "-ffunction-sections",
            "-fdata-sections",
            "-I" + str(ROOT / "include"),
            "-I" + str(out),
            "-I" + str(ROOT / "tools/abi3"),
            "-I" + str(ROOT / "native/runtime-engine"),
            "-Wl,--gc-sections,-z,defs,-soname,libbrownie.so.5,--version-script="
            + str(src / "exports.map"),
            src / "host.c",
            *([src / "reference_clock.c"] if reference else []),
            out / "runtime.c",
            "-o",
            lib,
        ],
        timeout=300,
    )
    root = next(
        p
        for p in json.loads((engine / "fairy.lock").read_bytes())["packages"]
        if p["role"] == "root"
    )
    write(
        sdk / "receipt.json",
        json.dumps(
            {
                "version": root["version"],
                "abiRevision": 5,
                "compilerRevision": target["compiler"]["revision"],
                "sourceDigest": root["sourceDigest"],
                "librarySha256": hashlib.sha256(lib.read_bytes()).hexdigest(),
                "target": LINUX_TARGET,
                "profile": "scalar-reference" if reference else "native",
            },
            indent=2,
        )
        + "\n",
    )
    from abi5.package import package

    package(sdk)
    current = out / "current"
    current.symlink_to(sdk)
    current.replace(ROOT / "build" / ("sdk5-reference" if reference else "sdk5"))
    print(sdk)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference", action="store_true",
                        help="build the single-owner scalar SDK into build/sdk5-reference")
    build(parser.parse_args().reference)
