"""Local ABI 5 release sets. The only mutable deployment pointer is current."""

import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
ROOT = TOOLS.parent
PARTS = ("native", "reference", "web")
CHECKS = ("build_contract", "sdk", "chrome", "parity")
MANIFEST = "bundle.json"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_bytes())


@contextmanager
def exclusive(folder):
    fd = os.open(folder, os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(fd)


def run(*args):
    proc = subprocess.run(
        args,
        cwd=ROOT,
        env={**os.environ, "PYTHONOPTIMIZE": "", "PYTHONDONTWRITEBYTECODE": "1"},
        stdout=subprocess.PIPE,
        text=True,
        timeout=900,
        check=True,
    )
    return proc.stdout


DEV = ROOT / "build/abi5-dev"


def development_enabled():
    return DEV.is_symlink() or DEV.exists()


def rebuild_development():
    """Publish all three development views through a single SDK pointer."""
    root = DEV.resolve(strict=True)
    with exclusive(root):
        work = Path(tempfile.mkdtemp(prefix="rebuild-", dir=root))
        sdk = work / "bundle"
        build(sdk, root / "kit")
        describe(sdk)
        link = work / "current"
        link.symlink_to(sdk)
        link.replace(root / "sdk")
        return sdk


def build(folder, kit=None):
    if kit is None and development_enabled():
        kit = DEV / "kit"
    if kit is not None:
        from .fc24.integrated import build as build24

        return build24(folder, kit.resolve(strict=True))
    folder.mkdir(parents=True)
    for flags in ([], ["--reference"]):
        print(
            run(
                sys.executable,
                "-B",
                TOOLS / "build-abi5.py",
                "--candidate",
                folder,
                *flags,
            ),
            file=sys.stderr,
        )
    print(
        run(sys.executable, "-B", TOOLS / "web/build.py", "--candidate", folder),
        file=sys.stderr,
    )
    return {"candidate": str(folder)}


def inventory(folder):
    files = {}
    for part in PARTS:
        base = folder / part
        require(base.is_dir() and not base.is_symlink(), f"missing directory: {part}")
        for path in sorted(base.rglob("*")):
            name = path.relative_to(folder).as_posix()
            if path.is_symlink():
                target = os.readlink(path)
                require(
                    part != "web"
                    and name == f"{part}/lib/libbrownie.so"
                    and target == "libbrownie.so.5",
                    f"unexpected link: {name}",
                )
                files[name] = {"link": target}
            elif not path.is_dir():
                require(path.is_file(), f"unexpected entry: {name}")
                files[name] = {
                    "sha256": digest(path),
                    "mode": path.stat().st_mode & 0o7777,
                }
    return files


def fingerprint():
    paths = [
        TOOLS / "abi5-bundle.py",
        Path(__file__),
        TOOLS / "abi5/parity.py",
        TOOLS / "abi5/contracts.py",
        TOOLS / "abi5/worker_snapshot.py",
        TOOLS / "web/typed-client.d.ts",
        TOOLS / "web/typed-replay.d.ts",
        TOOLS / "abi5/tick_replay.py",
        TOOLS / "abi5/tick_suite.py",
        TOOLS / "web/worker-example.mjs",
        *sorted((TOOLS / "abi5/spec").glob("*.json")),
        TOOLS / "build-abi5.py",
        *(p for p in sorted((TOOLS / "abi5/fc24").rglob("*"))
          if p.is_file() and p.suffix in (".py", ".json", ".fy", ".lock", ".toml", ".h", ".c")),
        TOOLS / "web/cells.c",
        TOOLS / "web/scalar.c",
        TOOLS / "web/scalar-session.js",
        *sorted((TOOLS / "web").glob("typed-*.mjs")),
        TOOLS / "abi5/cell_codec.h",
        *sorted((ROOT / "schemas").glob("v[45]/*.json")),
        TOOLS / "verify-abi5.py",
        TOOLS / "verify_tick_replay.py",
        TOOLS / "verify_tick_fuel.py",
        TOOLS / "verify_tick_session.py",
        ROOT / "tests/embed/abi5_fuel_350.json",
        ROOT / "tests/fixtures/sprite_batch_v2.json",
        TOOLS / "verify-abi5-reference.py",
        TOOLS / "verify-abi5-consumers.py",
        ROOT / "tests/consumers/browser.cjs",
        ROOT / "tests/consumers/main.rs",
        TOOLS / "web/target.json",
        TOOLS / "web/build.py",
        TOOLS / "web/verify-build.py",
        *sorted((TOOLS / "web").glob("verify*.cjs")),
        *sorted((ROOT / "tests/embed").glob("abi5*.c")),
    ]
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


def describe(folder):
    files = inventory(folder)
    receipts = {}
    for name, profile in [("native", "native"), ("reference", "scalar-reference")]:
        receipt = read(folder / name / "receipt.json")
        require(
            receipt["profile"] == profile
            and receipt["abiRevision"] == 5
            and receipt["librarySha256"]
            == files[f"{name}/lib/libbrownie.so.5"]["sha256"],
            "invalid SDK receipt",
        )
        receipts[name] = receipt
    native = receipts["native"]
    require(
        all(
            native[k] == receipts["reference"][k]
            for k in ("version", "target", "compilerRevision", "sourceDigest")
        ),
        "different SDK builds",
    )
    for path in (ROOT / "schemas").glob("v[45]/*.json"):
        name = path.relative_to(ROOT).as_posix()
        require(
            all(
                files[f"{part}/{name}"]["sha256"] == digest(path) for part in PARTS[:2]
            ),
            f"stale schema: {name}",
        )
    for path in (ROOT / "schemas/v5").glob("*.schema.json"):
        require(
            files["web/" + path.name]["sha256"] == digest(path),
            f"stale web schema: {path.name}",
        )
    examples = {
        "sprite_batch_v2.json": ROOT / "tests/fixtures/sprite_batch_v2.json",
        "worker-example.mjs": TOOLS / "web/worker-example.mjs",
        **{
            f"{name}.d.{suffix}": TOOLS / f"web/{name}.d.ts"
            for name in ("typed-client", "typed-replay")
            for suffix in ("ts", "mts")
        },
    }
    for name, src in examples.items():
        for part in ("native/examples", "reference/examples", "web"):
            require(
                files[f"{part}/{name}"]["sha256"] == digest(src),
                f"stale SDK example: {name}",
            )
    web = read(folder / "web/build.json")
    if web.get("language") == 24:
        from .fc24.integrated import PIN

        target = dict(fairyRevision=PIN["revision"], engineSHA256=PIN["engineSHA256"])
        require("verificationOnly" not in web, "verification-only package")
    else:
        target = read(TOOLS / "web/target.json")
    require(
        web["brownie"] == native["version"]
        and web["nativeSHA256"] == native["librarySha256"]
        and web["fairyRevision"]
        == native["compilerRevision"]
        == target["fairyRevision"]
        and web["engineSHA256"] == target["engineSHA256"],
        "web/native mismatch",
    )
    for name, entry in files.items():
        if name.startswith("web/") and name != "web/build.json":
            require(
                web["sha256"].get(name[4:]) == entry["sha256"],
                f"web hash mismatch: {name}",
            )
    for path in (TOOLS / "web").glob("*.mjs"):
        require(
            files["web/" + path.name]["sha256"] == digest(path),
            f"stale module: {path.name}",
        )
    return {
        "schema": "brownie.bundle/1",
        "version": native["version"],
        "receipts": receipts,
        "web_build": files["web/build.json"]["sha256"],
        "files": files,
        "verifiers": fingerprint(),
    }


def checks(folder):
    native, reference, web = (folder / p for p in PARTS)
    return {
        "build_contract": [
            sys.executable,
            "-B",
            TOOLS / "web/verify-build.py",
            "--candidate",
            folder,
        ],
        "sdk": ["/usr/bin/python3", "-B", TOOLS / "verify-abi5.py", native],
        "chrome": ["node", TOOLS / "web/verify.cjs", "--sdk", native, "--web-dir", web],
        "parity": [
            sys.executable,
            "-B",
            TOOLS / "verify-abi5-reference.py",
            native,
            reference,
            "--web-dir",
            web,
        ],
    }


def target_evidence(matrix, comparisons):
    require(
        set(comparisons) == {
            "reference", "scalar", "typed-worker", "direct", "worker", "single-worker"
        }
        and set(matrix) - {"_modes"} == {"native", *comparisons},
        "missing or unexpected parity runner",
    )
    evidence = {}
    for name, cases in matrix.items():
        if name == "_modes":
            continue
        supported = [key for key, status in cases.items() if status == "supported"]
        unsupported = [key for key, status in cases.items() if status == "unsupported"]
        require(
            len(supported) + len(unsupported) == len(cases), "invalid target status"
        )
        # Native provides the baseline for every successful comparison.
        measured = name == "native" or name in comparisons
        if name in comparisons:
            result = comparisons[name]
            require(
                not result["differences"]
                and result["compared"] == len(supported)
                and result["unsupported"] == unsupported,
                f"incomplete parity: {name}",
            )
        evidence[name] = {
            "verified": supported if measured else [],
            "unsupported": unsupported,
            "unverified": [] if measured else supported,
        }
    return evidence


def verify(folder):
    with exclusive(folder):
        require(
            (folder / ".build/native/engine").is_dir(), "expected a staged candidate"
        )
        manifest = folder / MANIFEST
        manifest.unlink(missing_ok=True)
        info = describe(folder)
        results = {}
        for name, cmd in checks(folder).items():
            print("Checking", name, file=sys.stderr, flush=True)
            output = run(*cmd)
            results[name] = {
                "passed": True,
                "log_sha256": hashlib.sha256(output.encode()).hexdigest(),
            }
            if name == "chrome":
                report = json.loads(output)
                results[name]["browser"] = report["chrome"]
                results[name]["tick_fuel_baseline"] = report["tickFuelBaseline"]
                results[name]["plan_session"] = report["planSession"]
                results[name]["snapshot_preflight"] = report["snapshotPreflight"]
                results[name]["tick_diagnostics"] = report["diagnostics"]
                results[name]["typed_replay"] = report["typedReplay"]
                results[name]["linked_stops"] = report["linkedStops"]
                require(
                    "linked" in report["snapshotPreflight"]["verified"]
                    and {"linked", "linkedShort", "linkedSuccess"}.issubset(report["typedReplay"]["reproduced"])
                    and report["linkedStops"] == ["complete", "host", "deferred", "trap"],
                    "linked Worker verification incomplete",
                )
                results[name]["sprite_batch_v2"] = report["sprite_batch_v2"]
                require(
                    report["planSession"]["cancelAfterFirst"]
                    and report["planSession"]["preparations"]["repeated"] == 0
                    and report["sprite_batch_v2"]["session"]["overflow"]["unchanged"],
                    "ordered tick integration failed",
                )
                require(
                    report["singleWorker"]["requests"] == 1,
                    "single Worker check failed",
                )
            elif name == "parity":
                comparisons = json.loads(output.splitlines()[0])
                results[name]["comparisons"] = comparisons
            else:
                results[name]["passed_checks"] = sum(
                    line.startswith("PASS ") for line in output.splitlines()
                )
                require(results[name]["passed_checks"], f"empty check: {name}")
        if info["receipts"]["native"]["compilerRevision"] == read(TOOLS / "abi5/fc24/toolchain.json")["revision"]:
            from .fc24.integrated import check, PIN

            check(folder / "web/build.json", PIN["webManifest"])
        print("Checking unpacked consumers", file=sys.stderr, flush=True)
        external = run(
            "/usr/bin/python3", "-B", TOOLS / "verify-abi5-consumers.py", folder
        )
        require("PASS extracted Worker" in external, "missing consumer evidence")
        results["sdk"]["unpacked"] = external.strip()
        require(describe(folder) == info, "candidate changed during verification")
        declarations = read(folder / "native/spec/targets.json")
        matrix = read(folder / "native/spec/target-matrix.json")
        require(
            report["bytesProfile"]["capacity"]
            == declarations["interfaces"]["typed"]["bytes_capacity"],
            "incorrect browser capacity",
        )
        info.update(
            target_declarations=declarations,
            target_verification=target_evidence(matrix, comparisons),
            verified_at=datetime.now(UTC).isoformat(),
            checks=results,
            capabilities={
                "native": "abi5",
                "reference": "scalar",
                "web": declarations["web_features"],
                "web_bytes": report["bytesProfile"]["capacity"],
                "web_unsupported": comparisons["scalar"]["unsupported"],
            },
        )
        with tempfile.TemporaryDirectory(dir=folder) as temp:
            path = Path(temp) / MANIFEST
            path.write_text(json.dumps(info, indent=2, sort_keys=True) + "\n")
            path.replace(manifest)
        return {
            "version": info["version"],
            "manifest": str(manifest),
            "sha256": digest(manifest),
            "checks": results,
        }


def validate(folder, approved, *, fresh):
    path = folder / MANIFEST
    require(not path.is_symlink() and digest(path) == approved, "unreviewed manifest")
    info = read(path)
    require(
        info["schema"] == "brownie.bundle/1"
        and set(info["checks"]) == set(CHECKS)
        and all(info["checks"][k]["passed"] is True for k in CHECKS),
        "verification incomplete",
    )
    require(inventory(folder) == info["files"], "bundle differs from verified files")
    if fresh:
        require(info["verifiers"] == fingerprint(), "verification is stale")
    return info


def current(root):
    link = root / "current"
    if not link.is_symlink():
        require(not link.exists(), "current is not a deployment link")
        return None
    target = os.readlink(link)
    require(
        re.fullmatch(r"releases/session-[a-zA-Z0-9_-]+", target),
        "unexpected deployment link",
    )
    folder = root / target
    require(not folder.is_symlink(), "invalid session")
    state = read(folder / "session.json")
    require(state["path"] == target, "session mismatch")
    return state


def switch(root, approved, candidate=None, *, guard=None, prepare=None):
    root.mkdir(parents=True, exist_ok=True)
    with exclusive(root):
        releases = root / "releases"
        releases.mkdir(exist_ok=True)
        require(not releases.is_symlink(), "invalid release directory")
        old = current(root)
        if guard is not None:
            guard(old)
        if candidate is None:
            require(old and old["previous"], "no previous release")
            previous = old["previous"]
            require(
                previous["sha256"] == approved
                and re.fullmatch(r"releases/session-[a-zA-Z0-9_-]+", previous["path"]),
                "unreviewed rollback",
            )
            source = root / previous["path"]
        else:
            source = candidate
            require(
                (source / ".build/native/engine").is_dir(),
                "expected a staged candidate",
            )
        require(
            not source.is_symlink() and not root.is_relative_to(source),
            "invalid deployment source",
        )
        with exclusive(source):
            fresh = candidate is not None
            validate(source, approved, fresh=fresh)
            dest = Path(tempfile.mkdtemp(dir=releases, prefix="session-"))
            try:
                for part in PARTS:
                    shutil.copytree(source / part, dest / part, symlinks=True)
                shutil.copyfile(source / MANIFEST, dest / MANIFEST)
                info = validate(dest, approved, fresh=fresh)
                state = {
                    "path": dest.relative_to(root).as_posix(),
                    "version": info["version"],
                    "sha256": approved,
                    "previous": {k: old[k] for k in ("path", "version", "sha256")}
                    if old
                    else None,
                }
                if prepare is not None:
                    prepare(dest, state)
                (dest / "session.json").write_text(json.dumps(state, indent=2) + "\n")
                pointer = dest / ".next"
                pointer.symlink_to(state["path"])
                pointer.replace(root / "current")
            except Exception:
                shutil.rmtree(dest)
                raise
            return state
