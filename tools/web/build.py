"""Build the experimental movement and scalar browser modules from pinned inputs."""

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import tomllib
from importlib import import_module
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = ROOT / "build"
TARGET = json.loads((HERE / "target.json").read_bytes())


def run(*args, cwd, **kwargs):
    subprocess.run(args, cwd=cwd, check=True, timeout=300, **kwargs)


def snapshot(engine):
    """Match Fairy's ordered checksum list. Normalize only the package version for review."""
    manifest = engine / "fairy.toml"
    data = manifest.read_bytes()
    version = tomllib.loads(data.decode())["package"]["version"]
    marker = f'version = "{version}"'.encode()
    if data.splitlines().count(marker) != 1:
        raise ValueError("expected one canonical package version")
    full = hashlib.sha256()
    source = hashlib.sha256()
    for path in [manifest, *sorted((engine / "src").glob("*.fy"))]:
        raw = path.read_bytes()
        name = path.relative_to(engine).as_posix()
        for digest in (full, source):
            content = raw
            if digest is source and path == manifest:
                content = raw.replace(marker, b'version = ""', 1)
            digest.update(f"{hashlib.sha256(content).hexdigest()}  {name}\n".encode())
    return {
        "version": version,
        "engineSHA256": full.hexdigest(),
        "versionIndependentSHA256": source.hexdigest(),
    }


def review(actual, target):
    if actual["versionIndependentSHA256"] != target["versionIndependentSHA256"]:
        return "engine-source-or-manifest-changed"
    if actual["engineSHA256"] != target["engineSHA256"]:
        return "version-only"
    return "matched"


def stage_current(engine):
    # Use exactly the same shared-source transformations as the native builder.
    sys.path.insert(0, str(ROOT / "tools"))
    try:
        import_module("build-abi5").stage_engine(engine)
    finally:
        sys.path.pop(0)
    return snapshot(engine)


def adapter_digest(root):
    folder = root / "tools/dev/fairyc-brownie"
    digest = hashlib.sha256()
    for name in ("main.go", "profile.go"):
        content = (folder / name).read_bytes()
        digest.update(f"{hashlib.sha256(content).hexdigest()}  {name}\n".encode())
    return digest.hexdigest()


def patch_adapter(root, target):
    if adapter_digest(root) != target["adapterSHA256"]:
        raise ValueError("unreviewed Fairy adapter")
    patch = HERE / (target["fairyRevision"] + ".patch")
    run(
        "patch",
        "--silent",
        "--batch",
        "--forward",
        "--fuzz=0",
        "-p1",
        "-i",
        patch,
        cwd=root,
    )
    if adapter_digest(root) != target["patchedAdapterSHA256"]:
        raise ValueError("unexpected patched Fairy adapter")


def check_profile(work, version):
    profile = json.loads((work / "engine-profile.json").read_bytes())
    fields = (
        "target",
        "engineSHA256",
        "language",
        "sdk",
        "emcc",
        "sources",
        "compileFlags",
        "linkFlags",
        "exports",
    )
    if (
        profile["schema"] != "fairyc.brownie-engine/v1"
        or profile["version"] != version
        or profile["compiledSDK"] != (work / "sdk.instance").read_text().strip()
        or any(profile[key] != TARGET[key] for key in fields)
    ):
        raise ValueError("Fairy engine profile mismatch")
    hashes = {
        name: hashlib.sha256((work / name).read_bytes()).hexdigest()
        for name in ["engine.c", *TARGET["sources"]]
    }
    if hashes != profile["inputs"]:
        raise ValueError("Fairy engine input mismatch")


def link_module(work, archive, *, scalar=False, probe=False):
    memory, stack = TARGET["memoryBytes"], TARGET["stackBytes"]
    if not (65536 <= stack < memory <= 2**31 and stack % 65536 == memory % 65536 == 0):
        raise ValueError("invalid fixed memory or stack")
    exports = TARGET["scalarExports"] if scalar else TARGET["exports"]
    if probe:
        exports = [*exports, "probe_entries", "probe_fuel"]
    args = [
        archive,
        *TARGET["compileFlags"],
        *TARGET["linkFlags"],
        f"-sINITIAL_MEMORY={memory}",
        f"-sSTACK_SIZE={stack}",
        "-sEXPORTED_FUNCTIONS=_" + ",_".join(exports),
        "-o",
        "fairyc.wasm",
    ]
    run("emcc", *args, cwd=work)
    api = exports + [
        "emscripten_stack_init",
        "emscripten_stack_get_free",
        "emscripten_stack_get_base",
        "emscripten_stack_get_end",
        "emscripten_stack_get_current",
        "__set_stack_limits",
    ]
    pages = memory // 65536
    prefix = (
        f"const api={json.dumps(api, separators=(',', ':'))}, pages={pages}, "
        f"maxPages={pages}, stackBytes={stack};\n"
    )
    loader = (work / "inspect.mjs").read_text()
    if scalar:
        # Reuse Fairy's complete fetch and inspection path before instantiation.
        for marker, replacement in (
            ("./fairyc.wasm", "./scalar.wasm"),
            ("export async function load(", "async function loadVerifiedModule("),
            ("return openModule(module);", "return module;"),
        ):
            if loader.count(marker) != 1:
                raise ValueError("unexpected browser loader")
            loader = loader.replace(marker, replacement)
        # Keep scalar.mjs self-contained for direct hosts.
        loader += "\n" + (HERE / "typed-cells.mjs").read_text()
    (work / "fairyc.mjs").write_text(
        prefix
        + loader
        + "\n"
        + (
            (HERE / "scalar-session.js") if scalar else (work / "session.mjs")
        ).read_text()
    )
    run(
        "node",
        "--input-type=module",
        "-e",
        """
        import {readFileSync,writeFileSync} from "node:fs";
        import {inspect} from "./fairyc.mjs";
        const m = await inspect(readFileSync("fairyc.wasm"));
        writeFileSync("module.json", JSON.stringify({
            imports: WebAssembly.Module.imports(m), exports: WebAssembly.Module.exports(m)
        }));
    """,
        cwd=work,
    )
    module = json.loads((work / "module.json").read_bytes())
    if module["imports"]:
        raise ValueError("unexpected Wasm imports")
    if scalar:
        return {
            **module,
            "args": args,
            "hostSHA256": hashlib.sha256(
                (work.parent / "scalar.c").read_bytes()
            ).hexdigest(),
        }
    record = {
        key: TARGET[key]
        for key in (
            "target",
            "emcc",
            "engineSHA256",
            "versionIndependentSHA256",
            "language",
            "sdk",
            "memoryBytes",
            "stackBytes",
            "adapterSHA256",
            "patchedAdapterSHA256",
        )
    }
    hashes = {
        name: hashlib.sha256((work / name).read_bytes()).hexdigest()
        for name in [
            "engine-profile.json",
            archive,
            "engine.c",
            *TARGET["sources"],
            "fairyc.wasm",
            "fairyc.mjs",
            "worker.mjs",
            "client.mjs",
            "movement.mjs",
        ]
    }
    record.update(module, args=args, sha256=hashes)
    return record


def build_scalar(work, output, *, probe=False):
    flags = TARGET["compileFlags"]
    defines = ["-DBC5_VERIFY_FUEL"] if probe else []
    run(
        "emcc",
        *flags,
        *defines,
        "-include",
        "brownie_move.h",
        "-c",
        "scalar.c",
        "-o",
        output / "scalar.o",
        cwd=work,
    )
    for name in ("abi5_runtime.o", "stage0_text_view.o", "inspect.mjs"):
        shutil.copy(work / name, output)
    run(
        "emar",
        "rcs",
        "scalar.a",
        "scalar.o",
        "abi5_runtime.o",
        "stage0_text_view.o",
        cwd=output,
    )
    return link_module(output, "scalar.a", scalar=True, probe=probe)


def build(candidate=None, *, verify_fuel=False):
    with tempfile.TemporaryDirectory() as temp:
        actual = stage_current(Path(temp) / "engine")
    change = review(actual, TARGET)
    if change != "matched":
        raise ValueError(f"unreviewed snapshot ({change}). Run build.py --review")
    if candidate is None:
        sdk = (BUILD / "sdk5").resolve(strict=True)
        engine = sdk.parent / "engine"
    else:
        candidate = candidate.resolve(strict=True)
        sdk = candidate / "native"
        engine = candidate / ".build/native/engine"
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    config = json.loads((ROOT / "toolchain.json").read_bytes())
    revision = TARGET["fairyRevision"]
    if (
        hashlib.sha256((sdk / "lib/libbrownie.so.5").read_bytes()).hexdigest()
        != receipt["librarySha256"]
    ):
        raise ValueError("native library does not match its receipt")
    if (
        config["platforms"]["linux/amd64"]["compiler"]["revision"] != revision
        or receipt["compilerRevision"] != revision
        or receipt["version"] != actual["version"]
        or snapshot(engine) != actual
        or config["language"] != f"fairyc-language/{TARGET['language']}"
        or config["sdk"]["version"] != TARGET["sdk"]
        or receipt["profile"] != "native"
    ):
        raise ValueError("rebuild the matching Linux SDK first")
    if (
        f" {TARGET['emcc']} "
        not in subprocess.check_output(["emcc", "--version"], text=True).splitlines()[0]
    ):
        raise ValueError("expected Emscripten " + TARGET["emcc"])
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
        root = Path(tmp)
        source = ROOT / config["source"]["localRepository"]
        run("git", "archive", revision, "-o", root / "src.tar", cwd=source)
        run("tar", "xf", "src.tar", cwd=root)
        patch_adapter(root, TARGET)
        work = root / "work"
        work.mkdir()
        run(
            "go",
            "run",
            "-mod=readonly",
            "-ldflags",
            "-X main.reviewed="
            + TARGET["engineSHA256"]
            + " -X main.reviewedLabel="
            + actual["version"],
            "./tools/dev/fairyc-brownie",
            engine,
            work,
            cwd=root,
        )
        if (work / "engine.sha256").read_text().strip() != TARGET["engineSHA256"]:
            raise ValueError("engine snapshot mismatch")
        example = root / "examples/brownie_engine"
        for path in [
            example / "host.c",
            root / "internal/cstdlib/stage0_text_view.c",
            *(p for p in example.glob("*.mjs") if p.name != "build.mjs"),
        ]:
            shutil.copy(path, work)
        check_profile(work, actual["version"])
        shutil.copy(root / "internal/cdriver/browser_loader.mjs", work / "inspect.mjs")
        run("patch", "--batch", "--fuzz=0", "-i", HERE / "movement.patch", cwd=work)
        shutil.copy(HERE / "deadline.mjs", work)
        archive = "libbrownie_move.a"
        flags = TARGET["compileFlags"]
        shutil.copy(HERE / "brownie_move.h", work)
        scalar = work / "scalar"
        scalar.mkdir()
        shutil.copy(HERE / "scalar.c", work)
        commands = []
        objects = []
        for source_name in TARGET["sources"]:
            obj = str(Path(source_name).with_suffix(".o"))
            command = [
                *flags,
                "-include",
                "brownie_move.h",
                "-c",
                source_name,
                "-o",
                obj,
            ]
            run("emcc", *command, cwd=work)
            commands.append(command)
            objects.append(obj)
        archive_args = ["rcsD", archive, *objects]
        run("emar", *archive_args, cwd=work)
        record = link_module(work, archive)
        profile = json.loads((work / "engine-profile.json").read_bytes())
        record.update(
            engineVersion=profile["version"],
            compiledSDK=profile["compiledSDK"],
            mode="archive",
            compile=commands,
            archiveArgs=archive_args,
        )
        (work / "build.json").write_text(json.dumps(record, indent=2) + "\n")
        record["scalar"] = build_scalar(work, scalar)
        if verify_fuel:
            probe = work / "probe"
            probe.mkdir()
            build_scalar(work, probe, probe=True)
            run("node", HERE / "verify-fuel-entry.cjs", sdk, cwd=probe)
        run("sh", example / "compare.sh", sdk, work, cwd=root)
        out = root / "bundle"
        out.mkdir()
        for ext in ("wasm", "mjs"):
            shutil.copy(scalar / f"fairyc.{ext}", out / f"scalar.{ext}")
        shutil.copy(sdk / "examples/checkout.brc", out)
        shutil.copy(sdk / "examples/ledger.brc", out)
        for name in [
            archive,
            "engine-profile.json",
            "brownie_move.h",
            "fairyc.wasm",
            "fairyc.mjs",
            "worker.mjs",
            "client.mjs",
            "movement.mjs",
            "benchmark.mjs",
            *[p.name for p in work.glob("verify*.mjs")],
        ]:
            shutil.copy(work / name, out)
        for name in (
            "LICENSE",
            "LICENSE-LLVM-EXCEPTION",
            "NOTICE",
            "THIRD_PARTY_NOTICES.md",
        ):
            shutil.copy(ROOT / name, out)
        for name in (
            "LICENSE",
            "NOTICE",
            "THIRD_PARTY_NOTICES.md",
            "LICENSING.md",
            "GO-LICENSE.txt",
        ):
            shutil.copy(root / name, out / ("FAIRYC-" + name))
        shutil.copy(sdk / "examples/move_x_v1.brc", out)
        shutil.copy(sdk / "examples/damage_v1.brc", out)
        shutil.copy(ROOT / "tests/fixtures/sprite_batch_v2.json", out)
        for schema in sorted((sdk / "schemas/v5").glob("*.schema.json")):
            shutil.copy(schema, out)
        for suffix in ("ts", "mts"):
            for module in ("typed-client", "typed-replay"):
                shutil.copy(HERE / f"{module}.d.ts", out / f"{module}.d.{suffix}")
        for name in ("parity.json", "targets.json", "target-matrix.json", "diagnostics.json"):
            shutil.copy(sdk / "spec" / name, out)
        shutil.copy(ROOT / "docs/engineering/abi5-web.md", out / "README.md")
        for path in HERE.glob("*.mjs"):
            shutil.copy(path, out)
        record.update(
            fairyRevision=revision,
            brownie=receipt["version"],
            compileFlags=flags,
            nativeSHA256=receipt["librarySha256"],
        )
        for path in sorted(out.iterdir()):
            record["sha256"][path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
        (out / "build.json").write_text(json.dumps(record, indent=2) + "\n")
        if candidate is not None:
            shutil.copytree(out, candidate / "web")
            print(candidate / "web")
            return
        dest = Path(tempfile.mkdtemp(prefix="web5-", dir=BUILD))
        out.rename(dest / "sdk")
        link = dest / "current"
        link.symlink_to(dest / "sdk")
        link.replace(BUILD / "web5")
        print(dest / "sdk")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--review",
        action="store_true",
        help="print engine hashes without building or changing pins",
    )
    parser.add_argument(
        "--candidate", type=Path, help="use staged native SDK and leave web5 untouched"
    )
    parser.add_argument(
        "--verify-fuel",
        action="store_true",
        help="also build and exercise a disposable VM entry counter module",
    )
    args = parser.parse_args()
    sys.path.insert(0, str(ROOT / "tools"))
    from abi5 import bundle

    if args.candidate is None and bundle.development_enabled():
        if args.review or args.verify_fuel:
            parser.error("legacy review and fuel probes require a language 21 workspace")
        print(bundle.rebuild_development() / "web")
    elif args.review:
        with tempfile.TemporaryDirectory() as temp:
            current = stage_current(Path(temp) / "engine")
        print(json.dumps(dict(current, change=review(current, TARGET)), indent=2))
    else:
        build(args.candidate, verify_fuel=args.verify_fuel)
