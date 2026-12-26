"""Host-side admission and publication ledger for a verified local SDK."""
import hashlib
import json
from pathlib import Path
import sqlite3

FILES={
    1:("lib/libbrownie.so.6","lib/libbc6frame.so","include/brownie_cross_v1.h","include/brownie_v6.h",
       "include/brownie_v6_tags.h","lib.rs","cross.rs","tags.rs"),
    2:("reference/libbrownie.so.6","lib/libbc6frame.so","include/brownie_cross_v1.h","include/brownie_v6.h",
       "include/brownie_v6_tags.h","lib.rs","cross.rs","tags.rs"),
    3:("web/profile.mjs","web/worker.mjs","web/scalar.mjs","web/scalar.wasm","web/packet.wasm"),
}

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def fingerprints(sdk):
    return {k:digest(sdk/k) for k in {"web/profile.json",*(file for files in FILES.values() for file in files)}}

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
        if hashlib.sha256(profile).hexdigest()!=hashes["web/profile.json"] or any(
            digest(sdk/path)!=hashes[path] for path in FILES[target]):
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
        if not isinstance(key,str) or not key or len(key)>256 or len(event)!=16:
            raise ValueError("invalid event")
        gen,status,tag,reason,_,_,_,completed,produced=map(int,event[:9])
        if status or produced!=1 or completed!=2 or tag not in (2,3,4):
            return False
        with self.db:
            result=self.db.execute("""INSERT OR IGNORE INTO published
                SELECT ?,generation,?,? FROM active WHERE singleton=1 AND target=? AND generation=?""",
                (key,tag,reason,target,str(gen)))
            return result.rowcount==1

    def close(self):
        self.db.close()
