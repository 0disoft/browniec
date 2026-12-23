"""Build the three Linux ABI 5 profiles from one reviewed language 24 tree."""
import hashlib
import json
import shutil
import subprocess
import sys

from abi5.fc24.build import PROFILE
from abi5.package import package
from embed_sdk_build import ROOT, linux_stage

PIN = json.loads((PROFILE / "toolchain.json").read_bytes())
WEB = ROOT / "tools/web"


def require(value, message):
    if not value:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_bytes())


def check(path, expected):
    require(not path.is_symlink() and digest(path) == expected, f"unexpected input: {path}")


def emit(folder, kit):
    adapter = kit / "bin/fairyc-brownie"
    base = kit / "share/brownie"
    check(adapter, PIN["adapter"])
    check(base / "web370-24.json", PIN["review"])
    check(base / "web370.json", PIN["baseReview"])
    work = folder / ".build"
    engine = work / "adapter-engine"
    engine.mkdir(parents=True)
    shutil.copytree(PROFILE / "src", engine / "src")
    shutil.copyfile(PROFILE / "fairy.toml", engine / "fairy.toml")
    # The adapter approves a source graph. The separate native build must
    # retain its additional host-release entry and check it with --locked.
    graph = read(PROFILE / "fairy.lock")
    del graph["native"]
    (engine / "fairy.lock").write_text(json.dumps(graph, indent=2) + "\n")
    host = work / "native/engine/host"
    host_inputs = "".join(digest(f) + "  " + f.name + "\n" for f in sorted(host.iterdir()))
    require(hashlib.sha256(host_inputs.encode()).hexdigest() == PIN["hostInputs"],
            "staged host inputs changed")
    check(engine / "fairy.lock", PIN["adapterLock"])
    linux_stage("reference", [adapter, "--reference", engine, work / "reference"], timeout=600)
    inputs = work / "web-inputs"
    inputs.mkdir()
    for name, expected in read(base / "web370.json")["brownie"].items():
        check(WEB / name, expected)
        shutil.copyfile(WEB / name, inputs / name)
    linux_stage("web", [adapter, "--web", base / "web370-24.json", PIN["review"],
                        engine, inputs, work / "web"], timeout=600)


def build(folder, kit):
    folder.mkdir(parents=True)
    linux_stage("native", [sys.executable, "-B", ROOT / "tools/build-abi5.py",
                            "--fairyc24", kit / "bin/fairyc", "--candidate", folder],
                stdout=subprocess.PIPE, timeout=900)
    emit(folder, kit)
    assemble(folder)
    verify_contract(folder)
    check(folder / "web/build.json", PIN["webManifest"])
    return {"candidate": str(folder)}


def build_reference(folder, receipt):
    work = folder / ".build"
    obj = work / "reference"
    host = work / "native/engine/host"
    info = read(obj / "fc5.json")
    for field, value in (("revision", PIN["revision"]), ("profile", "reference"),
                         ("adapter", PIN["adapter"]), ("sdk", PIN["sdk"]),
                         ("engine", PIN["engineSHA256"]), ("lock", PIN["adapterLock"])):
        require(info[field] == value, f"reference mismatch: {field}")
    check(obj / "fc5.h", digest(host / "fc5.h"))
    check(obj / "fc5.o", info["object"])
    sdk = folder / "reference"
    lib = sdk / "lib/libbrownie.so.5"
    lib.parent.mkdir(parents=True)
    linux_stage("link reference", [
        "gcc", "-std=gnu11", "-D_GNU_SOURCE", "-O2", "-fPIC", "-DBC5_REFERENCE",
        "-fno-tree-vectorize", "-shared", "-ffunction-sections", "-fdata-sections",
        "-Wl,--gc-sections,-z,defs,-soname,libbrownie.so.5,--version-script="
        + str(PROFILE.parent / "exports.map"),
        host / "host.c", host / "reference_clock.c", host / "runtime.c", obj / "fc5.o",
        "-o", lib,
    ], timeout=300)
    data = dict(receipt, librarySha256=digest(lib), profile="scalar-reference")
    (sdk / "receipt.json").write_text(json.dumps(data, indent=2) + "\n")
    package(sdk)


def build_web(folder, receipt):
    src = folder / ".build/web"
    sdk = folder / "native"
    out = folder / "web"
    out.mkdir()
    check(src / "web-build.json", PIN["webReport"])
    record = read(src / "web-build.json")
    for name, expected in record["sha256"].items():
        check(src / name, expected)
        shutil.copyfile(src / name, out / name)
    shutil.copyfile(src / "web-build.json", out / "web-build.json")
    repository = ROOT / read(ROOT / "toolchain.json")["source"]["localRepository"]

    def from_tag(name, dest):
        data = linux_stage("Fairy web support", ["git", "show", PIN["revision"] + ":" + name],
                           cwd=repository, stdout=subprocess.PIPE, timeout=30)
        (out / dest).write_bytes(data)

    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md", "LICENSE-LLVM-EXCEPTION"):
        shutil.copyfile(ROOT / name, out / name)
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md", "LICENSING.md", "GO-LICENSE.txt"):
        from_tag(name, "FAIRYC-" + name)
    for name in ("benchmark.mjs", "verify-batch.mjs", "verify-movement.mjs", "verify-worker.mjs", "verify.mjs"):
        from_tag("examples/brownie_engine/" + name, name)
    for path in WEB.glob("*.mjs"):
        if (out / path.name).exists():
            check(out / path.name, digest(path))
        else:
            shutil.copyfile(path, out / path.name)
    for name in ("move_x_v1.brc", "damage_v1.brc", "ledger.brc", "checkout.brc", "sprite_batch_v2.json"):
        shutil.copyfile(sdk / "examples" / name, out / name)
    for path in [*(sdk / "schemas/v5").glob("*.schema.json"), *(sdk / "examples").glob("typed-*.d.*")]:
        shutil.copyfile(path, out / path.name)
    for name in ("parity.json", "targets.json", "target-matrix.json", "diagnostics.json"):
        shutil.copyfile(sdk / "spec" / name, out / name)
    shutil.copyfile(ROOT / "docs/engineering/abi5-web.md", out / "README.md")
    profile = read(out / "engine-profile.json")
    data = dict(record["movement"], nativeSHA256=receipt["librarySha256"],
                fairyRevision=receipt["compilerRevision"], brownie=receipt["version"],
                engineSHA256=record["engine"], engineVersion=profile["version"],
                versionIndependentSHA256=PIN["normalizedEngine"],
                review=record["review"], webAdapterSHA256=record["adapter"],
                mode="archive", scalar=record["scalar"], compile=record["compile"][:3],
                sha256={path.name: digest(path) for path in sorted(out.iterdir())})
    for key in ("language", "sdk", "compiledSDK", "emcc", "target", "compileFlags"):
        data[key] = profile[key]
    for key in ("memoryBytes", "stackBytes"):
        data[key] = record[key]
    (out / "build.json").write_text(json.dumps(data, indent=2) + "\n")


def assemble(folder):
    receipt = read(folder / "native/receipt.json")
    build_reference(folder, receipt)
    build_web(folder, receipt)


def verify_contract(folder):
    """Verify staged inputs independently of the packager's inventory."""
    from web.build import snapshot

    work = folder / ".build"
    engine = work / "native/engine"
    web = folder / "web"
    record = read(web / "build.json")
    require("verificationOnly" not in record, "rehearsal payload")
    for path in (engine, work / "adapter-engine", PROFILE):
        identity = snapshot(path)
        for key in ("engineSHA256", "versionIndependentSHA256"):
            expected = PIN["normalizedEngine" if key == "versionIndependentSHA256" else key]
            require(identity[key] == expected == record[key], f"unexpected {key}")
    host = engine / "host"
    host_inputs = "".join(digest(f) + "  " + f.name + "\n" for f in sorted(host.iterdir()))
    require(hashlib.sha256(host_inputs.encode()).hexdigest() == PIN["hostInputs"],
            "staged host inputs changed")
    check(engine / "fairy.lock", digest(PROFILE / "fairy.lock"))
    check(engine / "fairy.host.json", digest(PROFILE / "fairy.host.json"))
    check(work / "adapter-engine/fairy.lock", PIN["adapterLock"])
    check(work / "reference/fc5.json", PIN["referenceReport"])
    ref = read(work / "reference/fc5.json")
    check(work / "reference/fc5.o", ref["object"])
    check(work / "reference/fc5.h", ref["header"])
    check(web / "web-build.json", PIN["webReport"])
    check(work / "web/web-build.json", PIN["webReport"])
    report = read(web / "web-build.json")
    for name, expected in report["sha256"].items():
        check(work / "web" / name, expected)
    for module in ("scalar.wasm", "fairyc.wasm", "engine-profile.json", "libbrownie_move.a"):
        check(web / module, report["sha256"][module])
    require(record["language"] == 24 and record["webAdapterSHA256"] == PIN["adapter"]
            and record["review"] == PIN["review"] and record["compiledSDK"] == report["sdk"]
            and record["memoryBytes"] == report["memoryBytes"]
            and record["stackBytes"] == report["stackBytes"], "invalid web contract")
    graph = read(engine / "fairy.lock")
    root = next(row for row in graph["packages"] if row["id"] == graph["root"])
    for profile in ("native", "reference"):
        check(folder / profile / "lib/libbrownie.so.5", PIN[profile + "Library"])
        receipt = read(folder / profile / "receipt.json")
        require(receipt["sourceDigest"] == root["sourceDigest"]
                and receipt["compilerRevision"] == PIN["revision"]
                and receipt["version"] == root["version"], "unexpected host receipt")
