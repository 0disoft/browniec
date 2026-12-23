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


def shared_source(module):
    """Stage the raw scanner and signed guards without legacy metering."""
    source = (ROOT / f"src/{module}.fy").read_text()

    def replace_once(old, new):
        nonlocal source
        if source.count(old) != 1:
            raise ValueError(f"Review ABI 5 adapter for {module} near {old!r}")
        source = source.replace(old, new)

    if module == "arithmetic":
        source = source[: source.index("// M0 unsigned guards")]
        replace_once("import cells as cells;\n", "")
    elif module == "literal_source":
        source = source[
            : source.index("pub fn Result<Decoded,errors::Error> decode_raw")
        ]
        replace_once("import static_image as images;\n", "")
        replace_once("import literal_source_work as staged;\n", "")
    elif module == "lexer":
        # ABI 5 calls next_raw only. Exclude the CLI's staged lexer, clock
        # and pointer-sized metadata budget, including its unlimited sentinel.
        source = source[: source.index("// Lowering-source token adapter")]
        start = source.index("pub fn Result<bool,errors::Error> simple_with_budget")
        source = (
            source[:start]
            + source[source.index("fn Result<usize,errors::Error> qualified", start) :]
        )
        replace_once("import lexer_work as staged;\n", "")
        replace_once("import metadata_budget as budget;\n", "")
        replace_once("var usize magnitude=0;", "var i64 magnitude=0;")
        start = source.index("if (magnitude > 1844674407370955161")
        stop = source.index("s.cursor += 1;", start)
        source = (
            source[:start]
            + "magnitude = cells::decimal(magnitude,part,s.begin)?;\n            "
            + source[stop:]
        )
        replace_once(
            "magnitude == 9223372036854775808", "magnitude == -9223372036854775808"
        )
        replace_once("cells::pack(magnitude,s.begin)?", "magnitude")
    return source


def stage_engine(engine):
    """Stage identical manifest and sources for native emission and web review."""
    src = ROOT / "tools/abi5"
    (engine / "src").mkdir(parents=True)
    for module in (
        "errors",
        "catalog_digest",
        "arithmetic",
        "literal_source",
        "source_snapshot",
        "lexer",
    ):
        write(engine / f"src/{module}.fy", shared_source(module))
    for path in src.glob("*.fy"):
        shutil.copyfile(path, engine / "src" / path.name)
    shutil.copyfile(src / "fairy.toml", engine / "fairy.toml")


def compile_legacy(engine, out, lib, reference):
    src = ROOT / "tools/abi5"
    compiler = ROOT / "build/toolchain/fairyc"
    target = json.loads((ROOT / "toolchain.json").read_bytes())["platforms"][
        "linux/amd64"
    ]
    if hashlib.sha256(compiler.read_bytes()).hexdigest() != target["sha256"]:
        raise RuntimeError("Unexpected Fairy C compiler")
    stage_engine(engine)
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
    linux_stage(
        "ABI 5",
        [
            "gcc",
            "-std=gnu11",
            "-D_GNU_SOURCE",
            "-O2",
            "-fPIC",
            *(
                ["-DBC5_REFERENCE", "-fno-tree-vectorize"]
                if reference
                else ["-pthread"]
            ),
            "-shared",
            "-ffunction-sections",
            "-fdata-sections",
            "-I" + str(ROOT / "include"),
            "-I" + str(out),
            "-I" + str(ROOT / "native/runtime-engine"),
            "-Wl,--gc-sections,-z,defs,-soname,libbrownie.so.5,--version-script="
            + str(src / "exports.map"),
            src / "host.c",
            src / "reference_clock.c",
            out / "runtime.c",
            "-o",
            lib,
        ],
        timeout=300,
    )
    return target["compiler"]["revision"]


def build(reference=False, candidate=None, *, fairyc24=None):
    if fairyc24 is not None and (reference or candidate is None):
        raise ValueError("Fairy 24 requires a native --candidate build")
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise RuntimeError("Linux AMD64 required")
    import_module("abi5.contracts").generate()
    profile = "reference" if reference else "native"
    if candidate is None:
        out = Path(tempfile.mkdtemp(prefix="abi5-", dir=ROOT / "build"))
    else:
        candidate = candidate.resolve()
        out = candidate / ".build" / profile
        out.mkdir(parents=True)
    print(out, flush=True)
    engine = out / "engine"
    sdk = out / "sdk" if candidate is None else candidate / profile
    (sdk / "lib").mkdir(parents=True)
    lib = sdk / "lib/libbrownie.so.5"
    if fairyc24 is None:
        revision = compile_legacy(engine, out, lib, reference)
    else:
        from abi5.fc24.build import compile_host

        revision = compile_host(fairyc24.resolve(), engine, lib)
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
                "compilerRevision": revision,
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
    if candidate is not None:
        print(sdk)
        return
    current = out / "current"
    current.symlink_to(sdk)
    current.replace(ROOT / "build" / ("sdk5-reference" if reference else "sdk5"))
    print(sdk)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--reference",
        action="store_true",
        help="build the single-owner scalar SDK into build/sdk5-reference",
    )
    parser.add_argument(
        "--candidate",
        type=Path,
        help="stage in DIR without switching development links",
    )
    parser.add_argument(
        "--fairyc24", type=Path, metavar="COMPILER",
        help="build the pinned language 24 native host in a new --candidate directory",
    )
    args = parser.parse_args()
    if args.fairyc24 and (not args.candidate or args.reference):
        parser.error("--fairyc24 requires --candidate and excludes --reference")
    from abi5 import bundle

    if args.candidate is None and bundle.development_enabled():
        print(bundle.rebuild_development() / ("reference" if args.reference else "native"))
    else:
        build(args.reference, args.candidate, fairyc24=args.fairyc24)
