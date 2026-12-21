"""Build the experimental move_x archive and browser bundle from pinned inputs."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = ROOT / "build"
TARGET = json.loads((HERE / "target.json").read_bytes())


def run(*args, cwd, **kwargs):
    subprocess.run(args, cwd=cwd, check=True, timeout=300, **kwargs)


def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise ValueError(f"review upstream adapter change in {path.name}")
    path.write_text(text.replace(old, new))


def build():
    sdk = (BUILD / "sdk5").resolve(strict=True)
    engine = sdk.parent / "engine"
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
        or receipt["version"] != "3.30.0"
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
        adapter = root / "tools/dev/fairyc-brownie/main.go"
        # Replace the old snapshot in the isolated adapter, not the installed compiler.
        replace_once(
            adapter,
            "38975a95985b379b489edbe7e68e4c362192150d861417d70e348af1a00e93e8",
            TARGET["engineSHA256"],
        )
        work = root / "work"
        work.mkdir()
        run(
            "go",
            "run",
            "-mod=readonly",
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
            *example.glob("*.mjs"),
        ]:
            shutil.copy(path, work)
        shutil.copy(root / "internal/cdriver/browser_loader.mjs", work / "inspect.mjs")
        archive = "libbrownie_move.a"
        flags = ["-O1", "-fno-inline", "-std=gnu11"]
        shutil.copy(HERE / "brownie_move.h", work)
        run(
            "emcc",
            *flags,
            "-include",
            "brownie_move.h",
            "-c",
            *TARGET["sources"],
            cwd=work,
        )
        run(
            "emar",
            "rcs",
            archive,
            *(Path(s).with_suffix(".o") for s in TARGET["sources"]),
            cwd=work,
        )
        source_list = ",".join(map(json.dumps, TARGET["sources"]))
        replace_once(
            work / "build.mjs",
            source_list + ',\n    "--no-entry"',
            json.dumps(archive) + ',\n    "--no-entry"',
        )
        run(
            "node",
            "build.mjs",
            cwd=work,
            env=dict(
                os.environ,
                FAIRYC_WASM_MEMORY=str(TARGET["memoryBytes"]),
                FAIRYC_WASM_STACK=str(TARGET["stackBytes"]),
            ),
        )
        record = json.loads((work / "build.json").read_bytes())
        if record["imports"] or any(
            record[k] != TARGET[k]
            for k in (
                "target",
                "emcc",
                "engineSHA256",
                "language",
                "sdk",
                "memoryBytes",
                "stackBytes",
            )
        ):
            raise ValueError("unexpected browser module contract")
        run("sh", example / "compare.sh", sdk, work, cwd=root)
        out = root / "bundle"
        out.mkdir()
        for name in [
            archive,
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
        shutil.copy(ROOT / "docs/engineering/abi5-web.md", out / "README.md")
        for path in HERE.glob("*.mjs"):
            shutil.copy(path, out)
        record.update(
            fairyRevision=revision,
            brownie=receipt["version"],
            compileFlags=flags,
            nativeSHA256=receipt["librarySha256"],
        )
        for path in out.iterdir():
            record["sha256"][path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
        (out / "build.json").write_text(json.dumps(record, indent=2) + "\n")
        dest = Path(tempfile.mkdtemp(prefix="web5-", dir=BUILD))
        out.rename(dest / "sdk")
        link = dest / "current"
        link.symlink_to(dest / "sdk")
        link.replace(BUILD / "web5")
        print(dest / "sdk")


if __name__ == "__main__":
    build()
