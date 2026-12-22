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
    "worker-example.mjs",
    "worker-compat.mjs",
    "typed-replay.mjs",
    "typed-client.d.ts",
    "typed-client.d.mts",
    "typed-replay.d.ts",
    "typed-replay.d.mts",
    "sprite_batch_v2.json",
    "damage_v1.brc",
    "ledger.brc",
    "checkout.brc",
    "targets.json",
    "target-matrix.json",
    "parity.json",
    "diagnostics.json",
    "worker-snapshot.schema.json",
    "worker-bindings.schema.json",
    "tick-diagnostic.schema.json",
    "tick-replay.schema.json",
    "policy.schema.json",
    "typed-worker.mjs",
    "typed-batch.mjs",
    "typed-inputs.mjs",
    "typed-cells.mjs",
    "scalar.mjs",
    "scalar.wasm",
    "deadline.mjs",
)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_payload(root):
    native, web = root / "native", root / "web"
    receipt = json.loads((native / "receipt.json").read_bytes())
    modules = set(MODULES)
    if receipt["version"] == "3.60.0":
        modules.remove("typed-inputs.mjs")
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
        (web, (*NOTICES, *WEB_NOTICES, *modules)),
    ):
        for name in files:
            path = folder / name
            if not path.is_file() or not path.stat().st_size:
                raise ValueError(f"missing or empty {folder.name}/{name}")
    for name in (*NOTICES, "move_x_v1.brc"):
        src = native / "examples" if name.endswith(".brc") else native
        if digest(src / name) != digest(web / name):
            raise ValueError(f"mismatched {name}")
    for name in modules:
        if name.endswith(".schema.json"):
            src = native / "schemas/v5"
        elif name.endswith((".brc", ".d.ts", ".d.mts")) or name in (
            "worker-example.mjs",
            "sprite_batch_v2.json",
        ):
            src = native / "examples"
        elif name.endswith(".json"):
            src = native / "spec"
        else:
            continue
        if digest(src / name) != digest(web / name):
            raise ValueError(f"mismatched {name}")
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
    if not {*NOTICES, *WEB_NOTICES, *modules}.issubset(record["sha256"]):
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
    run(
        "native/bin/brownie",
        "prepare",
        "native/examples/damage_v1.brc",
        "--require-proof",
        "--fuel",
        "5",
        "--output",
        "damage",
    )
    run(
        "tsc",
        "--strict",
        "--noEmit",
        "--target",
        "es2022",
        "--module",
        "nodenext",
        "--allowJs",
        "--checkJs",
        "web/worker-example.mjs",
        "web/typed-replay.d.mts",
    )
    print(run("node", "browser.cjs"), end="", flush=True)
    for name in ("grant", "damage"):
        folder = root / name
        policy = json.loads((folder / "policy.draft.json").read_bytes())["policy"]
        if policy["capabilities"]:
            raise ValueError("unexpected example capabilities")
        (folder / "policy.json").write_text(json.dumps(policy))
    run(
        "/usr/bin/python3",
        "-B",
        "-c",
        """
import json, jsonschema
from pathlib import Path
for name,doc in [("tick-diagnostic","diagnostic"),("worker-snapshot","request"),("worker-bindings","bindings")]:
    schema=json.loads(Path("web/"+name+".schema.json").read_bytes())
    jsonschema.validate(json.loads(Path(doc+".json").read_bytes()),schema)
""",
    )
    run(
        "native/bin/brownie",
        "preflight",
        ".",
        "--target",
        "typed-worker",
        "--snapshot",
        "request.json",
        "--json",
    )
    case = run(
        "native/bin/brownie",
        "tick-record",
        "tick.json",
        ".",
        "--observed",
        "observed.json",
        "--bindings",
        "bindings.json",
        "--inputs",
        "inputs.json",
    )
    (root / "case.json").write_text(case)
    replay = json.loads(
        run(
            "native/bin/brownie",
            "tick-replay",
            "case.json",
            ".",
            ".",
            "--inputs",
            "inputs.json",
            "--trace",
        )
    )
    if (
        not replay["reproduced"]
        or replay["classification"] != "equal"
        or replay["trace"]["first_difference"]
    ):
        raise ValueError("external Worker replay failed")
    print(
        "PASS extracted Worker declarations, schemas, preflight and replay", flush=True
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "bundle",
        type=Path,
        help="trusted bundle directory or tar.gz containing native/ and web/",
    )
    parser.add_argument("--previous", type=Path, help="rehearse 3.60.0, candidate, 3.60.0")
    parser.add_argument("--report", type=Path, help="save archive hashes and Chrome samples")
    args = parser.parse_args()
    if args.previous and args.previous.is_dir():
        raise ValueError("use immutable tar.gz files for handoff")
    if args.previous and args.bundle.is_dir():
        raise ValueError("use immutable tar.gz files for handoff")
    runs = []
    phases = [("candidate", args.bundle)]
    if args.previous:
        phases = [("before", args.previous), *phases, ("rollback", args.previous)]
    for phase, source in phases:
        result = unpack(source)
        if args.previous:
            expected = "3.70.0" if phase == "candidate" else "3.60.0"
            if result["version"] != expected:
                raise ValueError(f"expected {expected} for {phase}")
        runs.append({"phase": phase, **result})
    if args.previous and runs[0]["sha256"] != runs[-1]["sha256"]:
        raise ValueError("rollback archive changed")
    if args.report:
        args.report.write_text(json.dumps(runs, indent=2) + "\n")


def unpack(source):
    with tempfile.TemporaryDirectory(prefix="brownie-consumer-", dir="/tmp") as tmp:
        root = Path(tmp)
        archive = source.resolve(strict=True)
        if archive.is_dir():
            source = archive
            archive = root / "sdk.tar.gz"
            with tarfile.open(archive, "w:gz") as out:
                for part in ("native", "web"):
                    out.add((source / part).resolve(strict=True), arcname=part)
        sha = digest(archive)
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
        if digest(archive) != sha:
            raise ValueError("archive changed during verification")
        return {"sha256": sha, **json.loads((root / "samples.json").read_bytes())}


if __name__ == "__main__":
    main()
