#!/usr/bin/env python3
"""Trusted local operator CLI. All execution uses the public ABI 6 table."""
import argparse
from contextlib import contextmanager
import ctypes as C
import hashlib
import json
import os
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode=True
from brownie_policy import load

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
Length=struct("Length",*fields(U,"width order unit_bytes includes_prefix minimum maximum"))
class Packet(Config):
    _fields_=fields(U,"depth items data_bytes field_count")

class Framed(Config):
    _fields_=[("prefix",Length),("field",Length),("field_offset",U),("padding",U)]

def length(params):
    fmt,unit,mode,minimum,maximum=params
    match=re.fullmatch(r"u(8|16|32|64)(le|be)",fmt)
    if not match or mode not in ("includes","excludes"):
        raise ValueError("expected unsigned width and byte order, unit bytes, includes/excludes and bounds")
    unit,minimum,maximum=map(int,(unit,minimum,maximum))
    if not (1<=unit<=1048576 and 0<=minimum<=maximum<=1048576):
        raise ValueError("invalid length domain")
    descriptor=Length(int(match[1])//8,1 if match[2]=="le" else 2,unit,mode=="includes",minimum,maximum)
    return descriptor,dict(format=fmt,unit_bytes=unit,includes_prefix=mode=="includes",
                           minimum=minimum,maximum=maximum)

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

ERRORS={1:"invalid contract, input size or option",2:"unsupported target, wire or feature set",
        3:"rule did not compile",4:"could not prove a finite execution bound",
        5:"resource limit exceeded (check Fuel, memory, frame, feed and deadline limits)",
        6:"grant digest or generation rejected",7:"generation is stale or revoked",
        8:"session is busy",9:"session stopped",10:"input violates the approved contract",
        11:"deadline expired",12:"execution cancelled"}

def check(rc):
    if rc:
        raise ValueError(f"ABI 6 status {rc} ({ERRORS.get(rc,'unknown status')})")

def number(text):
    if not isinstance(text,str) or not re.fullmatch(r"0|[1-9][0-9]{0,19}",text) or int(text)>MAX:
        raise ValueError("expected canonical u64")
    return int(text)

def config(args):
    wire=["cells","fixed","u32le","span","packet","stream"].index(args.wire)+1
    if not 0<=args.size<=1048576 or len(args.range)>8:
        raise ValueError("invalid bound")
    allow,deny=args.decision or (0,0)
    if args.decision and not (0<allow<2**32 and 0<deny<2**32):
        raise ValueError("invalid reason")
    if wire in (5,6):
        if args.size!=30 or args.prefix or args.field or args.range:
            raise ValueError("packet requires size 30 and its own length and field descriptors")
        depth,items,data=args.limits or (2,3,6)
        if depth!=2 or not 1<=items<=3 or not 0<=data<=6:
            raise ValueError("expected packet limits: depth 2, items 1..3, data 0..6")
        c=Packet(C.sizeof(Packet),6,5,1,17+32*(wire==6)+2*bool(args.decision),wire,30,0,
                 bool(args.decision),allow,deny)
        c.depth,c.items,c.data_bytes,c.field_count=depth,items,data,5+3*items
        return c,dict(wire=args.wire,input_bytes=30,depth=depth,items=items,
                      data_bytes=data,fields=c.field_count,projection="packet/1" if wire==5 else "body/1",
                      decision=dict(allow=allow,deny=deny) if args.decision else None)
    if args.limits:
        raise ValueError("--limits requires --wire packet or stream")
    flags=1+2*bool(args.decision)+4*(wire==3)+8*(wire==4)
    cls=Framed if wire==4 else Config
    c=cls(C.sizeof(cls),6,5,1,flags,wire,args.size,len(args.range),bool(args.decision),allow,deny)
    ranges=[]
    for i,(field,lo,hi) in enumerate(args.range):
        c.ranges[i]=Range(number(field),number(lo),number(hi))
        ranges.append(dict(field=int(field),minimum=lo,maximum=hi))
    if wire==4:
        if not args.prefix or args.range:
            raise ValueError("span requires --prefix and rejects scalar ranges")
        c.prefix,header=length([*args.prefix,args.size])
        child=None
        if args.field:
            offset=int(args.field[0])
            if not 0<=offset<=args.size:
                raise ValueError("field offset outside body")
            c.field_offset=offset
            c.field,child=length(args.field[1:])
            child["offset"]=offset
        return c,dict(wire="span",prefix=header,field=child,input_bytes=args.size,ranges=[],
                      decision=dict(allow=allow,deny=deny) if args.decision else None)
    if args.prefix or args.field:
        raise ValueError("length descriptors require --wire span")
    return c,dict(wire=args.wire,input_bytes=args.size,ranges=ranges,
                  decision=dict(allow=allow,deny=deny) if args.decision else None)

def write(path,data):
    path.write_text(json.dumps(data,indent=2)+"\n")

@contextmanager
def staged_output(destination):
    # A sibling keeps publication on one filesystem. Plain rename could
    # replace a directory created by a different writer, even if empty.
    with tempfile.TemporaryDirectory(dir=destination.parent,prefix=".brownie-") as tmp:
        staged=Path(tmp)/"output"
        yield staged
        rename=getattr(C.CDLL(None,use_errno=True),"renameat2",None)
        if rename is None:
            raise OSError("atomic publication requires renameat2")
        rename.argtypes=(C.c_int,C.c_char_p,C.c_int,C.c_char_p,C.c_uint)
        rename.restype=C.c_int
        at_fdcwd,no_replace=-100,1
        if rename(at_fdcwd,os.fsencode(staged),at_fdcwd,os.fsencode(destination),no_replace):
            error=C.get_errno()
            raise OSError(error,os.strerror(error),destination)

def emit(args,src,c,contract,proof):
    project=dict(source_sha256=hashlib.sha256(src).hexdigest(),inputs=list(proof.types[:proof.count]),contract=contract)
    dep=dict(schema="brownie.deployment/5",**project,target="linux-amd64",features=c.features,
             abi=6,language=24,fuel=5,digest=proof.digest.decode(),rule=proof.rule.decode(),
             output=proof.output,frame_fuel=str(proof.frame_fuel),session_bytes=str(proof.session_bytes))
    with staged_output(args.output) as directory:
        directory.mkdir()
        (directory/"rule.brc").write_bytes(src)
        write(directory/"project.json",dict(schema="brownie.project/5",**project))
        write(directory/"deployment.json",dep)
    report=dict(migration="review" if c.decision or c.wire>=3 else "automatic",deployment=dep)
    if c.wire in (5,6):
        # One shared session reservation covers both alternatives.
        report["branches"]={}
        for kind,fields in [("items",c.field_count),("status",5)]:
            report["branches"][kind]=dict(
                frame_fuel=str(proof.frame_fuel-c.field_count+fields),
                parse_failure_fuel=str(1+fields+1),
                session_bytes=str(proof.session_bytes))
    print(json.dumps(report))

def run_segments(session,generation,raw,chunk,out,e):
    stats=struct("Stats",*fields(L,"copied borrowed vector_bytes scalar_bytes"))()
    extension=struct("Segments",*fields(U,"version size"),("step",fn(P,L,P,L,U,P,P,U,P)))()
    check(library.bc_get_segments_v1(1,C.sizeof(extension),ref(extension)))
    pos=0
    while True:
        part=raw[pos:pos+chunk]
        final=pos+len(part)==len(raw)
        status=extension.step(session,generation,part,len(part),final,ref(out),ref(e),3,ref(stats))
        if status or final:
            e.consumed+=pos
            return status
        if e.progress!=1 or e.consumed!=len(part):
            raise ValueError("expected one segmented frame")
        pos+=e.consumed

def run(args,image,proof,header=0):
    g=load(args.approval)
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
            if args.input_file is not None:
                with args.input_file.open("rb") as stream:
                    raw=stream.read(1048576+header+1)
                if len(raw)>1048576+header:
                    raise ValueError("input exceeds 1 MiB plus the framing prefix")
            else:
                raw=bytes.fromhex(args.hex)
            # The CLI is a single-unit consumer. It cannot silently discard a tail.
            if args.wire=="u32le" and len(raw)>=4 and len(raw)>4+int.from_bytes(raw[:4],"little"):
                raise ValueError("expected exactly one u32le frame")
            out,e=Output(),Event()
            if args.segment_size is None:
                status=api.step(session,a.generation,raw,len(raw),1,ref(out),ref(e))
            else:
                if args.wire!="fixed" or len(raw)>args.size or not 1<=args.segment_size<=1048576:
                    raise ValueError("expected one fixed frame and a positive segment size up to 1 MiB")
                status=run_segments(session,a.generation,raw,args.segment_size,out,e)
                if status==2:
                    raise ValueError("unsupported segment profile")
            if args.wire in ("span","packet","stream") and status==0 and e.consumed!=len(raw):
                raise ValueError("expected exactly one frame")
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
                with staged_output(args.evidence) as staged, staged.open("x") as f:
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
    parser.add_argument("--version",action="version",version="Brownie C 4.9.0 ABI 6 Fuel 5")
    cmds=parser.add_subparsers(required=True,dest="cmd")
    for op in ("migrate","run"):
        sub=cmds.add_parser(op)
        sub.add_argument("source",type=Path)
        sub.add_argument("--wire",choices=["cells","fixed","u32le","span","packet","stream"],required=True)
        sub.add_argument("--size",type=int,required=True)
        sub.add_argument("--limits",nargs=3,type=int,metavar=("DEPTH","ITEMS","DATA_BYTES"))
        sub.add_argument("--prefix",nargs=4,metavar=("FORMAT","UNIT_BYTES","INCLUSION","MIN"))
        sub.add_argument("--field",nargs=6,metavar=("OFFSET","FORMAT","UNIT_BYTES","INCLUSION","MIN","MAX"))
        sub.add_argument("--range",nargs=3,action="append",default=[])
        sub.add_argument("--decision",nargs=2,type=int)
        if op=="migrate":
            sub.add_argument("--output",type=Path,required=True)
        else:
            sub.add_argument("--approval",type=Path,required=True)
            inputs=sub.add_mutually_exclusive_group(required=True)
            inputs.add_argument("--hex")
            inputs.add_argument("--input-file",type=Path)
            sub.add_argument("--segment-size",type=int)
            sub.add_argument("--evidence",type=Path)
    for command in ("policy-check","policy-run"):
        sub=cmds.add_parser(command)
        sub.add_argument("source",type=Path)
        if command=="policy-check":
            sub.add_argument("--isolated",action="store_true",help="compile external sources in a bounded Linux process")
        if command=="policy-run":
            sub.add_argument("--approval",type=Path,required=True)
            sub.add_argument("--facts",type=Path,required=True)
            sub.add_argument("--hex")
            sub.add_argument("--sequential",action="store_true",help="disable the approved tag index")
    review=cmds.add_parser("policy-review")
    review.add_argument("--isolated",action="store_true",
                        help="require a bounded Linux process for external rule review")
    review.add_argument("baseline",type=Path)
    review.add_argument("candidate",type=Path)
    review.add_argument("--suite",type=Path,required=True)
    review.add_argument("--approved-sha256",required=True)
    args=parser.parse_args()
    try:
        if getattr(args,"isolated",False):
            import brownie_isolate
            return brownie_isolate.review(args)
        if args.cmd.startswith("policy-"):
            import brownie_policy
            return brownie_policy.execute(args,library,Config,Event,number,check)
        c,contract=config(args)
        with args.source.open("rb") as f:
            src=f.read(65537)
        image=P()
        rc=api.compile(src,len(src),ref(c),ref(image))
        if rc and args.cmd=="migrate":
            print(json.dumps(dict(migration="stay",status=rc)))
            print(ERRORS.get(rc,"unsupported migration"),file=sys.stderr)
            return 1
        check(rc)
        try:
            proof=Proof()
            check(api.inspect(image,ref(proof)))
            if args.cmd=="migrate":
                emit(args,src,c,contract,proof)
                return 0
            return run(args,image,proof,c.prefix.width if args.wire=="span" else 4 if args.wire=="u32le" else 0)
        finally:
            api.drop_image(image)
    except RecursionError:
        parser.error("input document nesting exceeds the decoder limit")
    except (ValueError,OSError,TypeError,KeyError) as e:
        parser.error(str(e))

if __name__=="__main__":
    raise SystemExit(main())
