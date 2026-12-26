"""Verify the complete closed profile on both Linux libraries and Chrome."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from cross_owner import Owner,digest,fingerprints

ROOT=Path(__file__).resolve().parents[2]
TEST=ROOT/"tests/abi6"
GEN=2**53+1

def run(*args,stdin=""):
    p=subprocess.run(args,input=stdin,text=True,capture_output=True,timeout=120)
    if p.returncode:
        raise RuntimeError((args,p.returncode,p.stderr[-1500:]))
    return p.stdout

def cases():
    good=bytes.fromhex("0006020101341200")
    full=bytes.fromhex("001e02010134120311060001020304051206060708090a0b13060c0d0e0f1011")
    rows=[(good,False,False,GEN),(good,True,False,GEN),(good,False,True,GEN),
          (good,False,False,GEN-1),(bytes.fromhex("0003010100"),False,False,GEN)]
    for raw in (full,good,bytes.fromhex("000401021234"),bytes.fromhex("000402010000")):
        for i in range(len(raw)+1):
            rows.append((raw[:i],False,False,GEN))
    for raw in ("0000","001f","0003030100","0003010300","000402018000","0003010104",
                "000c010101110700010203040506","000501021234ff","0003010100ff"):
        rows.append((bytes.fromhex(raw),False,False,GEN))
    rows.append((bytes.fromhex("0003010100"),True,False,GEN))
    return rows

def consumers(sdk,tmp,profile,rows):
    data="".join(f"{gen} {int(suspended)} {int(cancel)} {raw.hex() or '-'}\n"
                 for raw,suspended,cancel,gen in rows)
    run("rustc","--edition=2021","-Dwarnings","--crate-type=rlib","--crate-name=brownie6",
        sdk/"lib.rs","-o",tmp/"libbrownie6.rlib")
    baseline=None
    restored={}
    for target,folder in [(1,"lib"),(2,"reference")]:
        lib=sdk/folder
        run("gcc","-std=c11","-Wall","-Wextra","-Werror","-I",sdk/"include",TEST/"cross.c",
            "-L",lib,"-Wl,-rpath,"+str(lib),"-lbrownie","-o",tmp/"c")
        run("rustc","--edition=2021","-Dwarnings",TEST/"cross.rs","--extern",
            "brownie6="+str(tmp/"libbrownie6.rlib"),"-L",lib,"-C","link-arg=-Wl,-rpath,"+str(lib),"-o",tmp/"rs")
        for name in ("c","rs"):
            lines=[v.split() for v in run(tmp/name,stdin=data).splitlines()]
            proof=profile["targets"][target-1]
            assert lines.pop(0)==[str(proof[k]) for k in ("digest","target","fuel","memory")]
            if name=="c":
                restored[target]=lines.pop()
            assert len(lines)==len(rows)
            if baseline is None:
                baseline=lines
            assert lines==baseline
    assert [line[1:4] for line in baseline[:5]]==[
        ["0","2","101"],["0","3","202"],["12","0","0"],["7","0","0"],["0","4","0"]]
    assert all(e[1]=="10" and e[7:9]==["0","0"] for e in baseline[5:37])
    assert baseline[37][5]=="36" and baseline[37][8]=="1"
    assert all(e[0]==str(GEN) and int(e[5])<=proof["fuel"] for e in baseline)
    corpus=[[str(gen),suspended,cancel,list(raw)] for raw,suspended,cancel,gen in rows]
    web=json.loads(run("node",TEST/"cross.cjs",sdk/"web",stdin=json.dumps(corpus)))
    for i,(actual,expected) in enumerate(zip(web["events"],baseline,strict=True)):
        assert actual==expected,(i,actual,expected)
    return baseline,restored,web

def recovery(sdk,tmp,events,restored,web):
    receipt=digest(sdk/"cross-verified.json")
    path=tmp/"effects.sqlite"
    check=Owner(":memory:")
    check.activate(sdk,receipt,1,GEN,5000)
    for i,event in enumerate(events):
        assert check.publish(1,str(i),event)==(event[1]=="0")
    check.close()
    for start in (1,2):
        owner=Owner(path.with_suffix(f".{start}"))
        def deny(*args):
            try:
                owner.activate(sdk,*args)
            except ValueError:
                return
            raise AssertionError("unreviewed activation")
        deny("0"*64,start,GEN,5000)
        deny(receipt,4,GEN,5000)
        folder="lib" if start==1 else "reference"
        link=sdk/folder/"libbrownie.so"
        saved=tmp/("original-"+folder)
        link.rename(saved)
        try:
            deny(receipt,start,GEN,5000)
            link.symlink_to("../reference/libbrownie.so.6" if start==1 else "../lib/libbrownie.so.6")
            deny(receipt,start,GEN,5000)
            link.unlink()
            link.write_bytes(b"not the approved library")
            deny(receipt,start,GEN,5000)
            assert owner.db.execute("SELECT count(*) FROM active").fetchone()==(0,)
            link.write_bytes((sdk/folder/"libbrownie.so.6").read_bytes())
            assert fingerprints(sdk)==json.loads((sdk/"cross-verified.json").read_bytes())["files"]
        finally:
            saved.replace(link)
        module=sdk/"web/packet.wasm"
        original=module.read_bytes()
        try:
            module.write_bytes(original+b"changed")
            deny(receipt,3,GEN,5000)
        finally:
            module.write_bytes(original)
        owner.activate(sdk,receipt,start,GEN,5000)
        for index,value in ((0,float(GEN)),(0,"0"+str(GEN)),(2,2.9),(3,202),(8,True),(14,3)):
            malformed=events[0].copy()
            malformed[index]=value
            try:
                owner.publish(start,"one",malformed)
            except ValueError:
                continue
            raise AssertionError("malformed decision accepted")
        assert owner.publish(start,"one",events[0])
        assert not owner.publish(start,"halted",events[2])
        assert not owner.publish(start,"truncated",events[5])
        grant=owner.activate(sdk,receipt,3,GEN+1,5000)
        assert grant["generation"]==web["resumed"][0]
        assert not owner.publish(start,"late",events[0])
        assert not owner.publish(3,"one",web["resumed"])
        assert owner.publish(3,"two",web["resumed"])
        owner.close()
        owner=Owner(path.with_suffix(f".{start}"))
        deny(receipt,start,GEN,5000)
        deny(receipt,start,GEN+1,5000)
        assert owner.db.execute("SELECT target,generation FROM active").fetchall()==[(3,str(GEN+1))]
        # Isolate each fence with a fresh key and otherwise publishable events.
        assert not owner.publish(start,"wrong-target",web["resumed"])
        assert not owner.publish(3,"old-generation",web["events"][1])
        assert owner.db.execute("SELECT id,generation,tag,reason FROM published ORDER BY id").fetchall()==[
            ("one",str(GEN),2,101),("two",str(GEN+1),2,101)]
        owner.activate(sdk,receipt,start,GEN+2,5000)
        assert not owner.publish(start,"late-after-restore",events[0])
        assert not owner.publish(3,"wrong-after-restore",restored[start])
        assert not owner.publish(3,"three",web["resumed"])
        assert not owner.publish(start,"two",restored[start])
        assert owner.publish(start,"three",restored[start])
        assert owner.db.execute("SELECT count(*) FROM published").fetchone()==(3,)
        owner.close()

def verify(sdk,tmp):
    profile=json.loads((sdk/"web/profile.json").read_bytes())
    files=fingerprints(sdk)
    assert digest(sdk/"cross_owner.py")==digest(ROOT/"tools/abi6/cross_owner.py")
    checked=json.loads(run(sdk/"bin/brownie","policy-check",ROOT/"examples/v4/packet-access.json"))
    assert all(p["digest"]==checked["digest"] and p["fuel"]==int(checked["fuel"])
               and p["features"]==1 for p in profile["targets"])
    rows=cases()
    events,restored,web=consumers(sdk,tmp,profile,rows)
    assert files==fingerprints(sdk)
    receipt=dict(schema="brownie.cross-verification/1",verified=[1,2,3],files=files,
                 digest=profile["targets"][0]["digest"],cases=len(rows),chrome=web["browser"],
                 inputs=hashlib.sha256(json.dumps([[b.hex(),x,c,str(g)] for b,x,c,g in rows]).encode()).hexdigest(),
                 events=hashlib.sha256(json.dumps(events).encode()).hexdigest())
    (sdk/"cross-verified.json").write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n")
    recovery(sdk,tmp,events,restored,web)
    print(f"PASS cross C/Rust native + reference and Chrome {web['browser']}, {len(rows)} events, two-way recovery")
    return receipt

if __name__=="__main__":
    if not __debug__:
        raise RuntimeError("tests require assertions")
    import shutil
    with tempfile.TemporaryDirectory() as directory:
        tmp=Path(directory)
        shutil.copytree(ROOT/"build/sdk6",tmp/"sdk",symlinks=True)
        verify(tmp/"sdk",tmp)
