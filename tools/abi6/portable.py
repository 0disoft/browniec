"""Build the closed packet-access intersection from verified SDK inputs."""
import ctypes as C
from itertools import product
import json
from pathlib import Path
import shutil
import subprocess

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]

def sources(out,digest):
    source=ROOT/"examples/v4/packet-access.json"
    if digest(source)!="a1351754e91ccd80b0b8860f2d5fe1fd9c8f60be324394bd24d015728ef2b940":
        raise ValueError("review the packet access profile before changing its closure")
    doc=json.loads(source.read_bytes())
    rules=[]
    for node in doc["nodes"]:
        raw=node["source"].encode()
        rules.append('{%d,0,%d,%d,(const uint8_t *)%s,%d}'%(node["id"],node["vote"]["allow"],
                     node["vote"]["deny"],json.dumps(node["source"]),len(raw)))
    (out/"access_source.h").write_text("static const bt_rule access_rules[]={"+",".join(rules)+"};\n")
    return doc

class Proof(C.Structure):
    _fields_=[("digest",C.c_char*64)]+[(k,C.c_uint64) for k in ("target","features","fuel","memory")]

def inspect(path):
    lib=C.CDLL(str(path))
    class Api(C.Structure):
        _fields_=[("version",C.c_uint32),("size",C.c_uint32),
                  ("inspect",C.CFUNCTYPE(C.c_uint32,C.c_uint64,C.POINTER(Proof))),("rest",C.c_void_p*4)]
    api,q=Api(),Proof()
    if lib.bc_get_cross_v1(1,C.sizeof(api),C.byref(api)) or api.inspect(1,C.byref(q)):
        raise ValueError("portable profile rejected")
    return dict(digest=q.digest.decode(),features=q.features,target=q.target,fuel=q.fuel,memory=q.memory)

def package(out,sdk,doc,frame,digest):
    native=inspect(out/"lib/libbrownie.so.6")
    reference=inspect(out/"reference/libbrownie.so.6")
    if native["target"]!=1 or reference!={**native,"target":2}:
        raise ValueError("incompatible reference proof")
    lib=C.CDLL(str(frame))
    advance=lib.fairy_bc6_advance
    advance.argtypes=[C.c_int64]*7
    advance.restype=C.c_int64
    table=bytes(advance(f,v,version,v if f==2 else k,more,3,6)
                for f,v,version,k,more in product(range(1,10),range(256),range(3),range(3),range(2)))
    header=out/"access_transitions.h"
    header.write_text("static const unsigned char transitions[]={"+",".join(map(str,table))+"};\n")
    web=out/"web"
    web.mkdir()
    subprocess.run(["clang-19","--target=wasm32","-fuse-ld="+shutil.which("wasm-ld"),"-O2","-mbulk-memory","-nostdlib",
        "-I",out/"include","-I",out,HERE/"packet_wasm.c","-Wl,--no-entry,--export=staging,--export=parse",
        "-Wl,--initial-memory=131072,--max-memory=131072","-o",web/"packet.wasm"],check=True)
    header.unlink()
    pinned=sdk/".build/web"
    shutil.copyfile(pinned/"scalar.wasm",web/"scalar.wasm")
    (web/"scalar.mjs").write_bytes((pinned/"scalar.mjs").read_bytes()+b"\nexport {openModule};\n")
    for name in ("worker.mjs","profile.mjs"):
        shutil.copyfile(HERE/name,web/name)
    worker={**native,"target":3,"memory":2*256*65536+131072}
    profile=dict(schema="brownie.cross/1",policy=doc,targets=[native,reference,worker],
                 wasm={name:digest(web/name) for name in ("packet.wasm","scalar.wasm")})
    (web/"profile.json").write_text(json.dumps(profile,indent=2)+"\n")
