#!/usr/bin/env python3
"""Trusted local operator CLI. All execution uses the public ABI 6 table."""
import argparse
import ctypes as C
import hashlib
import json
import re
from pathlib import Path

SDK=Path(__file__).resolve().parents[1]
U,L,P=C.c_uint32,C.c_uint64,C.c_void_p
MAX=(1<<64)-1
def struct(name,*fields):
    return type(name,(C.Structure,),{"_fields_":list(fields)})
def fields(t,keys):
    return [(k,t) for k in keys.split()]
Range=struct("Range",*fields(L,"field minimum maximum"))
Config=struct("Config",*fields(U,"size abi fuel target features wire input_bytes count decision allow deny reserved"),
              ("ranges",Range*8))
Proof=struct("Proof",("digest",C.c_char*64),("rule",C.c_char*65),("output",C.c_uint8),
             ("count",C.c_uint8),("types",C.c_uint8*8),*fields(L,"frame_fuel session_bytes"))
limits="generation frame_fuel total_fuel memory frames feeds deadline_ms".split()
Grant=struct("Grant",*fields(U,"size abi"),("digest",C.c_char*64),*fields(L," ".join(limits)))
Output=struct("Output",*fields(U,"tag reason"),("bits",L))
Event=struct("Event",*fields(U,"progress guest error produced fuel_known final"),
             *fields(L,"consumed required available generation frame_index relative_offset absolute_offset source_offset fuel_used field_index"),
             ("reason",C.c_char*65))
def fn(*args):
    return C.CFUNCTYPE(U,*args)
Api=struct("Api",*fields(U,"size abi features fuel"),("compile",fn(P,L,P,P)),("inspect",fn(P,P)),
           ("approve",fn(P,P,P)),("open",fn(P,P,L,P)),("step",fn(P,L,P,L,U,P,P)),
           ("cancel",fn(P)),("revoke",fn(P,L)),*fields(C.CFUNCTYPE(None,P),"close drop_plan drop_image"))
api=Api()
ref=C.byref
lib=SDK/"lib/libbrownie.so.6"
library=C.CDLL(str(lib))
if library.bc_get_api_v6(6,C.sizeof(api),ref(api)):
    raise RuntimeError("ABI mismatch")

def check(rc):
    if rc:
        raise ValueError(f"ABI 6 status {rc}")

def number(text):
    if not isinstance(text,str) or not re.fullmatch(r"0|[1-9][0-9]{0,19}",text) or int(text)>MAX:
        raise ValueError("expected canonical u64")
    return int(text)

def config(args):
    wire=["cells","fixed","u32le"].index(args.wire)+1
    if not 0<=args.size<=1048576 or len(args.range)>8:
        raise ValueError("invalid bound")
    allow,deny=args.decision or (0,0)
    if args.decision and not (0<allow<2**32 and 0<deny<2**32):
        raise ValueError("invalid reason")
    flags=1+2*bool(args.decision)+4*(wire==3)
    c=Config(C.sizeof(Config),6,5,1,flags,wire,args.size,len(args.range),bool(args.decision),allow,deny)
    ranges=[]
    for i,(field,lo,hi) in enumerate(args.range):
        c.ranges[i]=Range(number(field),number(lo),number(hi))
        ranges.append(dict(field=int(field),minimum=lo,maximum=hi))
    return c,dict(wire=args.wire,input_bytes=args.size,ranges=ranges,
                  decision=dict(allow=allow,deny=deny) if args.decision else None)

def write(path,data):
    path.write_text(json.dumps(data,indent=2)+"\n")

def emit(args,src,c,contract,proof):
    directory=args.output
    project=dict(source_sha256=hashlib.sha256(src).hexdigest(),inputs=list(proof.types[:proof.count]),contract=contract)
    dep=dict(schema="brownie.deployment/5",**project,target="linux-amd64",features=c.features,
             abi=6,language=24,fuel=5,digest=proof.digest.decode(),rule=proof.rule.decode(),
             output=proof.output,frame_fuel=str(proof.frame_fuel),session_bytes=str(proof.session_bytes))
    directory.mkdir()
    (directory/"rule.brc").write_bytes(src)
    write(directory/"project.json",dict(schema="brownie.project/5",**project))
    write(directory/"deployment.json",dep)
    print(json.dumps(dict(migration="review" if c.decision or c.wire==3 else "automatic",deployment=dep)))

def run(args,image,proof):
    g=json.loads(args.approval.read_bytes())
    if (not isinstance(g,dict) or set(g)!={"schema","digest",*limits} or g["schema"]!="brownie.approval/1"
            or g["digest"]!=proof.digest.decode()):
        raise ValueError("incompatible approval")
    a=Grant(C.sizeof(Grant),6,proof.digest,*(number(g[k]) for k in limits))
    plan=P()
    check(api.approve(image,ref(a),ref(plan)))
    try:
        mem=C.create_string_buffer(proof.session_bytes)
        session=P()
        check(api.open(plan,mem,len(mem),ref(session)))
        try:
            raw=bytes.fromhex(args.hex)
            # The CLI is a single-unit consumer. It cannot silently discard a tail.
            if args.wire=="u32le" and len(raw)>=4 and len(raw)>4+int.from_bytes(raw[:4],"little"):
                raise ValueError("expected exactly one u32le frame")
            out,e=Output(),Event()
            status=api.step(session,a.generation,raw,len(raw),1,ref(out),ref(e))
            result=None
            if e.produced:
                tag=json.loads((SDK/"tags.json").read_text())[out.tag-1]
                result=dict(tag=tag)
                if tag=="value":
                    result["bits"]=str(out.bits)
                elif out.reason:
                    result["reason"]=out.reason
            report=dict(schema="brownie.run/5",status=status,guest=["none","return","fail","trap","invalid"][e.guest],
                        progress=["ready","need_input","need_output","complete","halted"][e.progress],
                        final=bool(e.final),produced=e.produced,error=e.error,reason=e.reason.decode(),
                        fuel_used=str(e.fuel_used) if e.fuel_known else None,result=result,
                        **{k:str(getattr(e,k)) for k in "generation frame_index consumed required available".split()},
                        **{k:None if getattr(e,k)==MAX else str(getattr(e,k))
                           for k in "relative_offset absolute_offset source_offset field_index".split()})
            text=json.dumps(report,sort_keys=True)
            if args.evidence:
                with args.evidence.open("x") as f:
                    json.dump(dict(schema="brownie.evidence/1",digest=g["digest"],
                                   library=hashlib.sha256(lib.read_bytes()).hexdigest(),
                                   input_sha256=hashlib.sha256(raw).hexdigest(),
                                   run_sha256=hashlib.sha256(text.encode()).hexdigest()),f)
            print(text)
            return int(bool(status))
        finally:
            api.close(session)
    finally:
        api.drop_plan(plan)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--version",action="version",version="Brownie C 4.0.0 ABI 6 Fuel 5")
    cmds=parser.add_subparsers(required=True,dest="cmd")
    for op in ("migrate","run"):
        sub=cmds.add_parser(op)
        sub.add_argument("source",type=Path)
        sub.add_argument("--wire",choices=["cells","fixed","u32le"],required=True)
        sub.add_argument("--size",type=int,required=True)
        sub.add_argument("--range",nargs=3,action="append",default=[])
        sub.add_argument("--decision",nargs=2,type=int)
        if op=="migrate":
            sub.add_argument("--output",type=Path,required=True)
        else:
            sub.add_argument("--approval",type=Path,required=True)
            sub.add_argument("--hex",required=True)
            sub.add_argument("--evidence",type=Path)
    args=parser.parse_args()
    try:
        c,contract=config(args)
        with args.source.open("rb") as f:
            src=f.read(65537)
        image=P()
        rc=api.compile(src,len(src),ref(c),ref(image))
        if rc and args.cmd=="migrate":
            print(json.dumps(dict(migration="stay",status=rc)))
            return 1
        check(rc)
        try:
            proof=Proof()
            check(api.inspect(image,ref(proof)))
            if args.cmd=="migrate":
                emit(args,src,c,contract,proof)
                return 0
            return run(args,image,proof)
        finally:
            api.drop_image(image)
    except (ValueError,OSError,TypeError,KeyError) as e:
        parser.error(str(e))

if __name__=="__main__":
    raise SystemExit(main())
