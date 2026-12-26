"""Link the reviewed Fairy C 4.43 scalar engine into a separate Linux SDK."""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent))
from abi5.fc24.integrated import verify_contract, PIN, digest

def build():
    sdk = (ROOT / "build/abi5-dev/sdk").resolve(strict=True)
    verify_contract(sdk)
    work = sdk / ".build"
    host = work / "native/engine/host"
    obj = work / "reference/fc5.o"
    out = Path(tempfile.mkdtemp(prefix="abi6-", dir=ROOT / "build"))
    for name in ("include", "lib", "bin"):
        (out / name).mkdir()
    shutil.copy(ROOT / "include/brownie_v6.h", out / "include")
    shutil.copy(ROOT / "include/brownie_policy_v1.h", out / "include")
    import portable
    doc=portable.sources(out,digest)
    shutil.copy(ROOT/"include/brownie_cross_v1.h",out/"include")
    from contracts import generate
    generate(out)
    shutil.copyfile(ROOT / "docs/embedding/abi6.md",out / "README.md")
    if digest(out/"include/brownie_v6_tags.h") != digest(ROOT/"include/brownie_v6_tags.h"):
        raise ValueError("stale ABI 6 result tags")
    for notice in ("LICENSE","NOTICE","LICENSE-LLVM-EXCEPTION","THIRD_PARTY_NOTICES.md"):
        shutil.copyfile(sdk/"native"/notice, out/notice)
    shutil.copyfile(HERE / "lib.rs",out / "lib.rs")
    shutil.copyfile(HERE / "cross.rs",out / "cross.rs")
    shutil.copyfile(HERE / "cross_owner.py",out / "cross_owner.py")
    shutil.copyfile(HERE / "cli.py",out / "bin/brownie")
    shutil.copyfile(HERE / "policy.py",out / "bin/brownie_policy.py")
    shutil.copyfile(HERE / "review.py",out / "bin/brownie_review.py")
    shutil.copyfile(HERE / "isolate.py",out / "bin/brownie_isolate.py")
    shutil.copyfile(HERE / "table.py",out / "bin/brownie_table.py")
    (out / "bin/brownie").chmod(0o755)
    # Specialization is tied to this audited source, never just a rule name.
    profile=ROOT/"examples/v4/segments.brc"
    if digest(profile)!="4036a2d3e112f14603efb7ab5ac1bfa5706844a123a9b93b42f82f7e487ab59a":
        raise ValueError("segment profile needs a new equivalence review")
    shutil.copyfile(profile,out/"segments.brc")
    (out/"segment_source.h").write_text("static const uint8_t segment_source[]={"+
        ",".join(map(str,profile.read_bytes()))+"};\n")
    compiler=ROOT/"build/abi5-dev/kit/bin/fairyc"
    if digest(compiler)!=PIN["linuxAmd64"]:
        raise ValueError("expected the pinned Fairy C 4.43 compiler")
    frame=out/"lib/libbc6frame.so"
    with tempfile.TemporaryDirectory() as temp:
        stage=Path(temp)/"frame"
        shutil.copytree(HERE/"frame",stage,ignore=shutil.ignore_patterns("build"))
        subprocess.run([compiler,"build-lib","--host-library","--release","--locked",
                        "--output","build/libbc6frame.so"],cwd=stage,check=True)
        shutil.copyfile(stage/"build/libbc6frame.so",frame)
    lib = out / "lib/libbrownie.so.6"
    command=["gcc", "-std=gnu11", "-D_GNU_SOURCE", "-O2", "-fPIC", "-shared",
                    "-pthread", "-ffunction-sections", "-fdata-sections",
                    "-Wl,--gc-sections,-z,defs,-soname,libbrownie.so.6,--version-script=" + str(HERE/"exports.map"),
                    "-I", out/"include", "-I", out, "-I", host, HERE/"session.c", host/"reference_clock.c",
                    host/"runtime.c", obj, "-L", out/"lib", "-lbc6frame", "-l:libcrypto.so.3"]
    subprocess.run([*command,"-Wl,-rpath,$ORIGIN","-o",lib],check=True)
    (out/"reference").mkdir()
    ref=[str(arg).replace("exports.map","reference.map") for arg in command]
    subprocess.run([*ref,"-DBC5_REFERENCE","-fno-tree-vectorize","-Wl,-rpath,$ORIGIN/../lib",
                    "-o",out/"reference/libbrownie.so.6"],check=True)
    (out/"reference/libbrownie.so").symlink_to("libbrownie.so.6")
    (out/"access_source.h").unlink()
    portable.package(out,sdk,doc,frame,digest)
    (out/"segment_source.h").unlink()
    (out/"lib/libbrownie.so").symlink_to(lib.name)
    (out/"receipt.json").write_text(json.dumps(dict(version="4.9.0", frame=digest(frame), abi=6, fuel=5,
        compilerRevision=PIN["revision"], engine=digest(obj), library=digest(lib)),indent=2)+"\n")
    link = out/"current"
    link.symlink_to(out)
    link.replace(ROOT/"build/sdk6")
    print(out)

if __name__ == "__main__":
    build()
