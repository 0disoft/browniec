"""Build three external consumers from a trusted native + web SDK archive."""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path

FIXTURES = Path(__file__).resolve().parents[1] / "tests/consumers"
NOTICES = ("LICENSE", "LICENSE-LLVM-EXCEPTION", "NOTICE", "THIRD_PARTY_NOTICES.md")
WEB_NOTICES = (
    "FAIRYC-LICENSE",
    "FAIRYC-LICENSING.md",
    "FAIRYC-NOTICE",
    "FAIRYC-THIRD_PARTY_NOTICES.md",
    "FAIRYC-GO-LICENSE.txt",
)
MODULES = (
    "brownie.mjs",
    "typed-client.mjs",
    "typed-worker.mjs",
    "typed-batch.mjs",
    "typed-cells.mjs",
    "scalar.mjs",
    "scalar.wasm",
    "deadline.mjs",
)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_payload(root):
    native, web = root / "native", root / "web"
    for folder, files in (
        (
            native,
            (
                *NOTICES,
                "include/brownie_v5.h",
                "include/brownie_engine_v1.h",
                "examples/move_x_v1.h",
                "bindings/rust-v5/Cargo.toml",
            ),
        ),
        (web, (*NOTICES, *WEB_NOTICES, *MODULES)),
    ):
        for name in files:
            path = folder / name
            if not path.is_file() or not path.stat().st_size:
                raise ValueError(f"missing or empty {folder.name}/{name}")
    for name in (*NOTICES, "move_x_v1.brc"):
        src = native / "examples" if name.endswith(".brc") else native
        if digest(src / name) != digest(web / name):
            raise ValueError(f"mismatched {name}")
    receipt = json.loads((native / "receipt.json").read_bytes())
    record = json.loads((web / "build.json").read_bytes())
    lib = digest(native / "lib/libbrownie.so.5")
    if not (
        receipt["profile"] == "native"
        and receipt["abiRevision"] == 5
        and receipt["version"] == record["brownie"]
        and receipt["compilerRevision"] == record["fairyRevision"]
        and receipt["librarySha256"] == record["nativeSHA256"] == lib
    ):
        raise ValueError("SDK identity mismatch")
    # The web manifest also records generated build inputs, absent by design.
    inputs = {"engine.c", "abi5_runtime.c", "stage0_text_view.c", "host.c"}
    for name, expected in record["sha256"].items():
        if name in inputs:
            continue
        if Path(name).name != name or digest(web / name) != expected:
            raise ValueError(f"invalid browser payload {name}")
    if not {*NOTICES, *WEB_NOTICES, *MODULES}.issubset(record["sha256"]):
        raise ValueError("incomplete browser manifest")
    print(
        "PASS packaged headers, modules and notices",
        receipt["version"],
        lib,
        flush=True,
    )


def consume(root):
    check_payload(root)
    env = {
        k: os.environ[k]
        for k in ("PATH", "HOME", "RUSTUP_HOME", "NODE_PATH", "LANG")
        if k in os.environ
    }
    env.update(
        LD_LIBRARY_PATH=str(root / "native/lib"),
        CARGO_HOME=str(root / "cargo-home"),
        CARGO_TARGET_DIR=str(root / "target"),
        RUSTFLAGS=f"-Lnative={root}/native/lib",
        PYTHONDONTWRITEBYTECODE="1",
        TMPDIR=str(root),
    )

    def run(*args):
        return subprocess.check_output(args, cwd=root, env=env, text=True, timeout=90)

    run(
        "gcc",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-Inative/include",
        "native/examples/move_x_v1.c",
        "-Lnative/lib",
        "-lbrownie",
        "-o",
        "move",
    )
    rule = "native/examples/move_x_v1.brc"
    events = [json.loads(line) for line in run("./move", rule).splitlines()]
    vectors = json.loads((root / "native/examples/move_x_v1.json").read_bytes())
    if len(events) != 2 or events != [v["expected"] for v in vectors]:
        raise ValueError("C movement results differ from packaged vectors")
    print("PASS external C example", flush=True)
    (root / "Cargo.toml").write_text(
        '[package]\nname = "consumer"\nversion = "0.1.0"\nedition = "2021"\n'
        '[dependencies]\nbrownie-embed = { path = "native/bindings/rust-v5" }\n'
    )
    run("cargo", "generate-lockfile", "--offline")
    print(run("cargo", "run", "--offline", "--locked", "--quiet"), end="", flush=True)
    run(
        "native/bin/brownie",
        "prepare",
        rule,
        "--require-proof",
        "--fuel",
        "5",
        "--output",
        "grant",
    )
    print(run("node", "browser.cjs"), end="", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "bundle",
        type=Path,
        help="trusted bundle directory or tar.gz containing native/ and web/",
    )
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="brownie-consumer-", dir="/tmp") as tmp:
        root = Path(tmp)
        archive = args.bundle.resolve(strict=True)
        if archive.is_dir():
            source = archive
            archive = root / "sdk.tar.gz"
            with tarfile.open(archive, "w:gz") as out:
                for part in ("native", "web"):
                    out.add((source / part).resolve(strict=True), arcname=part)
        with tarfile.open(archive, "r:gz") as src:
            for item in src:
                if (
                    Path(item.name).parts[:1] not in (("native",), ("web",))
                    or ".." in Path(item.name).parts
                    or not (
                        item.isfile()
                        or item.isdir()
                        or (
                            item.issym()
                            and item.name == "native/lib/libbrownie.so"
                            and item.linkname == "libbrownie.so.5"
                        )
                    )
                ):
                    raise ValueError(f"unexpected SDK entry {item.name}")
                src.extract(item, root, filter="data")
        (root / "src").mkdir()
        shutil.copyfile(FIXTURES / "main.rs", root / "src/main.rs")
        shutil.copyfile(FIXTURES / "browser.cjs", root / "browser.cjs")
        consume(root)


if __name__ == "__main__":
    main()
