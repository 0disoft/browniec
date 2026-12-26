"""Host-side admission and publication ledger for a verified local SDK."""
import hashlib
import json
from pathlib import Path
import sqlite3
import re

FILES={
    1:("lib/libbrownie.so.6","lib/libbc6frame.so","include/brownie_cross_v1.h","include/brownie_v6.h",
       "include/brownie_v6_tags.h","lib.rs","cross.rs","tags.rs"),
    2:("reference/libbrownie.so.6","lib/libbc6frame.so","include/brownie_cross_v1.h","include/brownie_v6.h",
       "include/brownie_v6_tags.h","lib.rs","cross.rs","tags.rs"),
    3:("web/profile.mjs","web/worker.mjs","web/scalar.mjs","web/scalar.wasm","web/packet.wasm"),
}

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def target_files(sdk,target):
    files={}
    if target in (1,2):
        # Both gcc -lbrownie and Rust link through the unversioned name.
        folder="lib" if target==1 else "reference"
        name=folder+"/libbrownie.so"
        link=sdk/name
        library=name+".6"
        if link.is_symlink() and link.readlink()!=Path("libbrownie.so.6"):
            raise ValueError("unexpected SDK linker target")
        if (sdk/folder).is_symlink() or (sdk/library).is_symlink() or not link.is_file() or not (sdk/library).is_file():
            raise ValueError("invalid SDK library path")
        files[library]=digest(sdk/library)
        files[name]=digest(link)
        if files[name]!=files[library]:
            raise ValueError("SDK linker input differs from the runtime library")
    files.update({key:digest(sdk/key) for key in FILES[target] if key not in files})
    return files

def fingerprints(sdk):
    files={name:digest(sdk/name) for name in ("web/profile.json","cross_owner.py")}
    for target in FILES:
        files.update(target_files(sdk,target))
    return files

class Owner:
    """One local owner. Only trusted host code may submit runtime events."""
    def __init__(self,path):
        self.db=sqlite3.connect(path)
        self.db.executescript("""
            CREATE TABLE IF NOT EXISTS active(singleton INTEGER PRIMARY KEY, target INTEGER, generation TEXT);
            CREATE TABLE IF NOT EXISTS published(id TEXT PRIMARY KEY, generation TEXT, tag INTEGER, reason INTEGER);
        """)

    def activate(self,sdk,approved,target,generation,deadline_ms):
        sdk=Path(sdk)
        raw=(sdk/"cross-verified.json").read_bytes()
        if hashlib.sha256(raw).hexdigest()!=approved:
            raise ValueError("unapproved verification receipt")
        report=json.loads(raw)
        if (report["schema"]!="brownie.cross-verification/1" or type(target) is not int or
            target not in FILES or target not in report["verified"] or
            type(generation) is not int or not 0<generation<2**64 or
            type(deadline_ms) is not int or not 1<=deadline_ms<=60000):
            raise ValueError("unsupported activation")
        profile=(sdk/"web/profile.json").read_bytes()
        hashes=report["files"]
        if digest(sdk/"cross_owner.py")!=hashes["cross_owner.py"]:
            raise ValueError("owner changed")
        if hashlib.sha256(profile).hexdigest()!=hashes["web/profile.json"] or any(
            value!=hashes.get(path) for path,value in target_files(sdk,target).items()):
            raise ValueError("package changed")
        proof=json.loads(profile)["targets"][target-1]
        if proof["target"]!=target or proof["digest"]!=report["digest"] or proof["features"]!=1:
            raise ValueError("incompatible target")
        grant=dict(proof,generation=str(generation),deadline_ms=deadline_ms)
        if target==3:
            grant["profileHash"]=hashes["web/profile.json"]
        with self.db:
            self.db.execute("BEGIN IMMEDIATE")
            old=self.db.execute("SELECT generation FROM active WHERE singleton=1").fetchone()
            if old and int(old[0])>=generation:
                raise ValueError("stale generation")
            self.db.execute("INSERT OR REPLACE INTO active VALUES(1,?,?)",(target,str(generation)))
        return grant

    def publish(self,target,key,event):
        """Commit one terminal decision per host event ID, including across recovery."""
        if (type(target) is not int or target not in FILES or not isinstance(key,str) or
            not key or len(key)>256 or not isinstance(event,(tuple,list)) or len(event)!=16):
            raise ValueError("invalid event")
        # Never coerce rounded numbers, booleans or ambiguous strings to decisions.
        words=[]
        for word in event:
            if type(word) is str and re.fullmatch(r"0|[1-9][0-9]{0,19}",word):
                word=int(word)
            if type(word) is not int or not 0<=word<2**64:
                raise ValueError("expected lossless unsigned event fields")
            words.append(word)
        gen,status,tag,reason,winner,spent,consumed,completed,produced,error,field,offset,first,f1,second,f2=words
        if status or produced!=1 or completed!=2 or tag not in (2,3,4):
            return False
        # The pinned two-vote profile has exactly four terminal vote pairs.
        decision={(2,4):(2,101,10),(2,3):(3,202,20),(4,3):(3,202,20),(4,4):(4,0,0)}
        if (decision.get((first,second))!=(tag,reason,winner) or not gen or
            (f1,f2)!=(8,8) or not 25<=spent<=36 or error or field!=2**64-1 or
            not 5<=consumed<=32 or offset!=consumed):
            raise ValueError("inconsistent packet-access decision")
        with self.db:
            result=self.db.execute("""INSERT OR IGNORE INTO published
                SELECT ?,generation,?,? FROM active WHERE singleton=1 AND target=? AND generation=?""",
                (key,tag,reason,target,str(gen)))
            return result.rowcount==1

    def close(self):
        self.db.close()
