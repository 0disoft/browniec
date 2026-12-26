"""Operator CLI for the closed u8 decision table extension."""
import ctypes as C
import json

from brownie_policy import U,L,P,MASK,Digest,Trace,Name,layout,require,integer,load

Rule=layout("Rule",(U,"id equals allow deny"),(C.c_char_p,"source"),(L,"bytes"))
Proof=layout("Proof",(Digest,"digest"),(L,"fuel memory image index_bytes cert_fuel"),(U,"count culprit"))
Grant=layout("Grant",(Digest,"digest"),(L,"generation fuel memory image cert_fuel deadline_ms"),(U,"details indexed"))
Result=layout("Result",(U,"tag reason"),(L,"bits"),(U,"winner"))
Report=layout("Report",(L,"generation spent"),(U,"produced completed node known details truncated skipped"),
              (Trace,"stop"),(Trace*256,"trace"),(Name,"failure"))
Api=layout("Api",(U,"version size"),(C.CFUNCTYPE(U,P,L,P,P),"compile"),
           (C.CFUNCTYPE(U,P,P,P),"approve"),(C.CFUNCTYPE(U,P,L,U,U,L,P,L,P,P),"run"),
           (P,"revoke"),(C.CFUNCTYPE(None,P),"drop_plan drop_image"))

def run(args,doc,library,number,check):
    require(set(doc)=={"schema","rules"} and type(doc["rules"]) is list and 1<=len(doc["rules"])<=256)
    rules=(Rule*len(doc["rules"]))()
    for i,row in enumerate(doc["rules"]):
        require(type(row) is dict and set(row)=={"id","equals","allow","deny","source"})
        require(type(row["source"]) is str)
        raw=row["source"].encode()
        key=256 if row["equals"] is None else integer(row["equals"],0,255)
        rules[i]=Rule(integer(row["id"],1),key,integer(row["allow"],1),integer(row["deny"],1),raw,len(raw))
    api=Api()
    check(library.bc_get_tag_table_v1(1,C.sizeof(api),C.byref(api)))
    proof,image,plan=Proof(),P(),P()
    rc=api.compile(rules,len(rules),C.byref(image),C.byref(proof))
    require(not rc,f"table status {rc}, rule {proof.culprit}")
    try:
        digest=proof.digest.decode()
        if args.cmd=="policy-check":
            print(json.dumps(dict(digest=digest,count=proof.count,fuel=str(proof.fuel),
                memory=str(proof.memory),image=str(proof.image),index_bytes=str(proof.index_bytes),
                indexed_image=str(proof.image+proof.index_bytes),cert_fuel=str(proof.cert_fuel))))
            return 0
        require(args.hex is None)
        a=load(args.approval)
        limits="generation fuel memory image cert_fuel deadline_ms".split()
        require(set(a)=={"schema","digest","details","indexed",*limits} and
                a["schema"]=="brownie.tag-approval/1" and a["digest"]==digest and type(a["indexed"]) is bool)
        grant=Grant(proof.digest,*(number(a[k]) for k in limits),integer(a["details"],0,256),a["indexed"])
        facts=load(args.facts)
        require(set(facts)=={"tag"})
        tag=integer(facts["tag"],0,255)
        check(api.approve(image,C.byref(grant),C.byref(plan)))
        scratch=C.create_string_buffer(proof.memory)
        out,r=Result(),Report()
        indexed=grant.indexed and not args.sequential
        rc=api.run(plan,grant.generation,tag,indexed,0,scratch,len(scratch),C.byref(out),C.byref(r))
        decision=None
        if r.produced:
            decision=dict(tag={2:"allow",3:"deny",4:"no_match"}[out.tag],winner=out.winner or None,
                          reason=out.reason or None)
        print(json.dumps(dict(status=rc,generation=str(r.generation),result=decision,
              spent=str(r.spent) if r.known else None,completed=r.completed,node=r.node or None,
              failure=r.failure.decode(),source_offset=None if not r.stop.guest or r.stop.offset==MASK else r.stop.offset,
              skipped=r.skipped,truncated=bool(r.truncated),error=r.stop.error,guest=r.stop.guest,
              steps=[dict(id=t.id,tag=t.tag,reason=t.reason,fuel=str(t.fuel)) for t in r.trace[:r.details]])))
        return int(bool(rc))
    finally:
        if plan: api.drop_plan(plan)
        api.drop_image(image)
