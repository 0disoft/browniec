"""Trusted Linux CLI for bounded policy manifests. Only the native host evaluates rules."""
import ctypes as C
from contextlib import contextmanager
import json
import re

U,L,P=C.c_uint32,C.c_uint64,C.c_void_p
Name=C.c_char*65
Digest=C.c_char*64
TYPES={"i32":1,"bool":2,"i8":3,"i16":4,"u16":5,"u64":6,"i64":9,"u8":10,"u32":11,"index":12}
MASK=2**64-1

def layout(name,*entries):
    return type(name,(C.Structure,),{"_fields_":[(key,t) for t,keys in entries for key in keys.split()]})

Field=layout("Field",(Name,"name"),(U,"type"),(L,"minimum maximum"))
Fact=layout("Fact",(Name,"name"),(U,"type"),(L,"bits"))
Edge=layout("Edge",(Name,"parameter field"),(U,"producer"))
Proof=layout("Proof",(Digest,"digest"),(L,"fuel memory"),(L*16,"bounds"),
             (U,"count"),(U*16,"order"),(U,"culprit argument"))
Grant=layout("Grant",(Digest,"digest"),(L,"generation fuel memory deadline_ms calls"),(U,"details safe"))
Trace=layout("Trace",(U,"id tag reason guest error"),(L,"fuel offset"))
Report=layout("Report",(L,"generation spent required offset"),
              (U,"produced completed node guest error known truncated details"),
              (Name,"failure"),(U,"matches"),(U*16,"ids reasons tags"),(Trace*16,"trace"))
Value=layout("Value",(U,"id type"),(L,"bits"))
Result=layout("Result",(U,"tag reason"),(L,"bits"),(U,"winner count"),(Value*16,"values"))
Api=layout("Api",(U,"version size"),(C.CFUNCTYPE(U,P,P,P),"compile approve"),
           (C.CFUNCTYPE(U,P,P,L,P,L,P),"open"),(C.CFUNCTYPE(U,P,L,L,P,P),"step"),
           (P,"revoke"),(C.CFUNCTYPE(None,P),"close drop_plan drop_graph"),
           (P,"route acquire compare publish drop_route"))

def require(ok,message="invalid policy document"):
    if not ok:
        raise ValueError(message)

def unique(pairs):
    require(len(dict(pairs))==len(pairs),"duplicate key")
    return dict(pairs)

def load(path):
    with path.open("rb") as f:
        raw=f.read(2**21+1)
    require(len(raw)<=2**21,"JSON document exceeds 2 MiB")
    doc=json.loads(raw,object_pairs_hook=unique)
    require(type(doc) is dict)
    return doc

def name(s):
    require(type(s) is str and re.fullmatch("[A-Za-z_][A-Za-z_0-9]{0,63}",s))
    return s.encode()

def integer(n,low=0,high=2**32-1):
    require(type(n) is int and low<=n<=high,"invalid integer")
    return n

def bits(t,v):
    if t=="bool":
        require(type(v) is bool,"boolean required")
        return int(v)
    require(t in TYPES)
    width=64 if t=="index" else int(t[1:])
    if width==64:
        require(type(v) is str and re.fullmatch(r"0|-?[1-9][0-9]{0,19}",v))
        v=int(v)
    signed=t.startswith("i") and t!="index"
    return integer(v,-(1<<(width-1)) if signed else 0,(1<<(width-signed))-1)&MASK

FrameApi=layout("FrameApi",(U,"version size"),(C.CFUNCTYPE(U,P,P,P,L,P,P),"compile"),
                (C.CFUNCTYPE(U,P,L,P,L,U,P,P,P),"step"))
SLOTS={k:i for i,k in enumerate("host version kind flags has_sequence sequence status count total".split())}
for item in range(3):
    for index,part in enumerate(["tag","length",*[f"data.{j}" for j in range(6)]]):
        SLOTS[f"item.{item}.{part}"]=10+8*item+index

def execute(args,library,Config,Event,number,check):
    if args.cmd=="policy-review":
        import brownie_review
        return brownie_review.review(args,library,Config,Event,number,check)
    with operation(args,library,Config,Event,number,check) as status:
        return status

@contextmanager
def operation(args,library,Config,Event,number,check,*,snapshot=None):
    Node=layout("Node",(U,"id publish reason count"),(C.c_char_p,"source"),(L,"bytes"),
                (Config,"contract"),(Edge*8,"edges"))
    Spec=layout("Spec",(U,"size abi target fuel fields nodes"),(Field*16,"schema"),(Node*16,"rules"))
    doc=load(args.source) if snapshot is None else snapshot[0]
    if snapshot is None and doc.get("schema")=="brownie.tag-table/1":
        import brownie_table
        yield brownie_table.run(args,doc,library,number,check)
        return
    require(not getattr(args,"sequential",False),"--sequential requires a tag table")
    framed=doc.get("schema")=="brownie.frame-policy/1"
    if framed:
        require(set(doc)=={"schema","fields","nodes","packet","slots"})
    else:
        require(set(doc)=={"schema","fields","nodes"} and doc["schema"]=="brownie.policy-graph/1")
        require(getattr(args,"hex",None) is None)
    schema,nodes=doc["fields"],doc["nodes"]
    require(type(schema) is dict and type(nodes) is list and len(schema)<=16 and 1<=len(nodes)<=16)
    spec=Spec(C.sizeof(Spec),6,1,5,len(schema),len(nodes))
    for i,(key,field) in enumerate(schema.items()):
        require(type(field) is dict and set(field)=={"type","min","max"})
        t=field["type"]
        require(type(t) is str and t in TYPES,"unknown policy field type")
        spec.schema[i]=Field(name(key),TYPES[t],bits(t,field["min"]),bits(t,field["max"]))
    for i,node in enumerate(nodes):
        require(type(node) is dict and set(node)=={"id","source","bind","publish","reason","vote"})
        require(type(node["source"]) is str and type(node["publish"]) is bool)
        raw=node["source"].encode()
        bind,vote=node["bind"],node["vote"]
        require(type(bind) is dict and len(bind)<=8 and 0<len(raw)<=65536)
        require(vote is None or (type(vote) is dict and set(vote)=={"allow","deny"}))
        rule=spec.rules[i]
        rule.id=integer(node["id"],1)
        rule.publish=node["publish"]
        rule.reason=integer(node["reason"])
        rule.count=len(bind)
        rule.source=raw
        rule.bytes=len(raw)
        rule.contract=Config(C.sizeof(Config),6,5,1,3 if vote else 1,1,8*len(bind),0,
                             bool(vote),integer(vote["allow"],1) if vote else 0,
                             integer(vote["deny"],1) if vote else 0)
        for j,(arg,source) in enumerate(bind.items()):
            rule.edges[j]=(Edge(name(arg),name(source),0) if type(source) is str
                           else Edge(name(arg),b"",integer(source,1)))
    api=Api()
    check(library.bc_get_policy_v1(1,C.sizeof(api),C.byref(api)))
    proof,graph,plan,session=Proof(),P(),P(),P()
    hosts=set(schema)
    if framed:
        packet,slots=doc["packet"],doc["slots"]
        keys=["depth","items","data_bytes","fields"]
        require(type(packet) is dict and set(packet)==set(keys))
        require(type(slots) is dict and slots.keys()==schema.keys())
        limits=(U*4)(*(integer(packet[k]) for k in keys))
        require(all(type(v) is str and v in SLOTS for v in slots.values()),"unknown packet slot")
        sources=(U*len(schema))(*(SLOTS[slots[k]] for k in schema))
        hosts={k for k in schema if slots[k]=="host"}
        frame=FrameApi()
        check(library.bc_get_frame_policy_v1(1,C.sizeof(frame),C.byref(frame)))
        rc=frame.compile(C.byref(spec),limits,sources,len(schema),C.byref(graph),C.byref(proof))
    else:
        rc=api.compile(C.byref(spec),C.byref(graph),C.byref(proof))
    if rc:
        meaning={20:"duplicate declaration",21:"dependency cycle",22:"invalid binding",
                 23:"incompatible type",24:"insufficient step budget",25:"review required"}
        if rc not in meaning:
            check(rc)
        raise ValueError(f"policy status {rc} ({meaning[rc]}), rule {proof.culprit}, argument {proof.argument}")
    try:
        digest=proof.digest.decode()
        if args.cmd=="policy-check":
            print(json.dumps(dict(digest=digest,fuel=str(proof.fuel),memory=str(proof.memory),
                                  order=list(proof.order[:proof.count]),bounds=list(map(str,proof.bounds[:proof.count])))))
            yield 0
            return
        a=load(args.approval) if snapshot is None else snapshot[1]
        limits="generation fuel memory deadline_ms calls".split()
        require(set(a)=={"schema","digest","details","safe_integer",*limits}
                and a["schema"]==("brownie.frame-policy-approval/1" if framed else "brownie.policy-approval/1") and a["digest"]==digest
                and type(a["safe_integer"]) is bool,"invalid policy approval")
        grant=Grant(proof.digest,*(number(a[k]) for k in limits),integer(a["details"],0,16),a["safe_integer"])
        check(api.approve(graph,C.byref(grant),C.byref(plan)))
        values=load(args.facts) if snapshot is None else snapshot[2]
        require(values.keys()==hosts,"fact set differs")
        facts=(Fact*16)()
        for i,(key,v) in enumerate(values.items()):
            t=schema[key]["type"]
            facts[i]=Fact(name(key),TYPES[t],bits(t,v))
        memory=C.create_string_buffer(proof.memory)
        check(api.open(plan,facts,len(values),memory,len(memory),C.byref(session)))
        output,report=Result(),Report()
        extra={}
        if framed:
            require(args.hex is not None and re.fullmatch(r"(?:[0-9a-fA-F]{2}){0,32}",args.hex),
                    "expected one hex packet")
            raw=bytes.fromhex(args.hex)
            require(len(raw)<=2+int.from_bytes(raw[:2],"big"),"unexpected packet tail")
            e=Event()
            rc=frame.step(session,grant.generation,raw,len(raw),1,C.byref(output),C.byref(e),C.byref(report))
            extra=dict(completed=report.completed,frame=dict(progress=e.progress,consumed=e.consumed,
                       error=e.error,offset=None if e.absolute_offset==MASK else e.absolute_offset,field=None if e.field_index==MASK else e.field_index))
        else:
            rc=api.step(session,proof.fuel,0,C.byref(output),C.byref(report))
        if snapshot is not None:
            yield session,proof,report,output,rc
            return
        result=None
        if report.produced:
            if output.tag:
                result=dict(tag={2:"allow",3:"deny",4:"no_match"}[output.tag],
                            winner=output.winner or None,reason=output.reason or None)
            else:
                result=[dict(id=v.id,type=v.type,bits=str(v.bits)) for v in output.values[:output.count]]
        print(json.dumps(dict(**extra,status=rc,generation=str(report.generation),spent=str(report.spent),
            known=bool(report.known),result=result,node=report.node or None,error=report.error,
            failure=report.failure.decode(),guest=report.guest,
            offset=None if report.offset==MASK else report.offset,
            matches=[dict(id=report.ids[i],tag={2:"allow",3:"deny"}[report.tags[i]],
                          reason=report.reasons[i]) for i in range(report.matches)],
            truncated=bool(report.truncated),steps=[dict(id=t.id,tag=t.tag,reason=t.reason,fuel=str(t.fuel))
                for t in report.trace[:report.details]])))
        yield int(bool(rc))
    finally:
        if session: api.close(session)
        if plan: api.drop_plan(plan)
        api.drop_graph(graph)
