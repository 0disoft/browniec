"""Read-only offline review. Only the operator supplies the approved suite digest."""
import ctypes as C
import hashlib
import json
from types import SimpleNamespace

from brownie_policy import P,U,layout,load,operation,require,unique,integer

Site=layout("Site",(U,"node offset spent"))
PathTrace=layout("PathTrace",(U,"count truncated probes fuel"),
                 (U*16,"counts"),((U*8)*16,"bindings"),(Site*256,"sites"))
Review=layout("Review",(U,"version size"),(C.CFUNCTYPE(U,P,U,P),"path"),
              (C.CFUNCTYPE(U,P,P,P),"changes"))

def approved(args):
    with args.suite.open("rb") as f:
        raw=f.read(2**21+1)
    require(len(raw)<=2**21 and hashlib.sha256(raw).hexdigest()==args.approved_sha256)
    suite=json.loads(raw,object_pairs_hook=unique)
    require(type(suite) is dict and set(suite)=={"schema","baseline","candidate","cases","probe_limit"})
    require(suite["schema"]=="brownie.review-suite/1")
    cases=suite["cases"]
    require(type(cases) is list and 1<=len(cases)<=32)
    integer(suite["probe_limit"],0,256)
    docs=(load(args.baseline),load(args.candidate))
    require(docs[0]["schema"]==docs[1]["schema"])
    framed=docs[0]["schema"]=="brownie.frame-policy/1"
    for case in cases:
        require(type(case) is dict and set(case)==({"facts","hex"} if framed else {"facts"}))
        require(type(case["facts"]) is dict)
        if framed:
            require(type(case["hex"]) is str)
    return suite,docs

def describe(api,doc,grant,run,limit):
    session,proof,r,out,rc=run
    if r.truncated:
        raise OverflowError
    require(not rc and r.produced and r.known and r.details==proof.count)
    path=PathTrace()
    require(not api.path(session,limit,C.byref(path)))
    if path.truncated:
        raise OverflowError
    fields=list(doc["fields"])
    order=list(proof.order[:proof.count])
    nodes=[]
    for i,t in enumerate(r.trace[:r.details]):
        inputs=[]
        for origin in path.bindings[i][:path.counts[i]]:
            if origin>=16:
                inputs.append(dict(producer=order[origin-16]))
            else:
                inputs.append(dict(field=origin,slot=doc.get("slots",{}).get(fields[origin],"host")))
        sites=[dict(offset=s.offset,spent=s.spent) for s in path.sites[:path.count] if s.node==t.id]
        nodes.append(dict(id=t.id,inputs=inputs,sites=sites,tag=t.tag,reason=t.reason,
                          spent=str(t.fuel),bound=str(proof.bounds[i])))
    require([n["id"] for n in nodes]==order)
    return dict(digest=proof.digest.decode(),generation=grant["generation"],
                packet=doc.get("packet"),nodes=nodes,decision=out.tag,winner=out.winner,
                reason=out.reason,spent=str(r.spent),fuel=str(proof.fuel),memory=str(proof.memory),
                probes=path.probes,probe_fuel=path.fuel)

def differences(docs,a,b,mask,grants):
    changes=[]
    def add(kind,node=None,site=None):
        changes.append(dict(kind=kind,node=node,site=site))
    if a["packet"]!=b["packet"]:
        add("packet_limits")
    if docs[0].get("slots")!=docs[1].get("slots"):
        add("field_source")
    if list(docs[0]["fields"].items())!=list(docs[1]["fields"].items()):
        add("field_contract")
    for i,(x,y) in enumerate(zip(a["nodes"],b["nodes"])):
        node=x["id"]
        if node!=y["id"]:
            add("order",node)
            continue
        if x["inputs"]!=y["inputs"]:
            add("binding",node)
        if x["sites"]!=y["sites"]:
            left,right=x["sites"],y["sites"]
            site=next((j for j,(u,v) in enumerate(zip(left,right)) if u!=v),min(len(left),len(right)))
            add("logical_site",node,site)
        if mask&(1<<i):
            add("value_or_type",node)
        for key in ("tag","reason","spent","bound"):
            if x[key]!=y[key]:
                add(key,node)
    if len(a["nodes"])!=len(b["nodes"]):
        add("node_count")
    for key in ("decision","winner","reason","spent","fuel","memory"):
        if a[key]!=b[key]:
            add(key)
    limits={}
    for k in ("fuel","memory","deadline_ms","calls","details","safe_integer"):
        before,after=grants[0][k],grants[1][k]
        if before!=after:
            limits[k]=[before,after]
            add("approval_"+k)
    if a["digest"]!=b["digest"]:
        add("identity")
    return changes,limits

def evaluate(args,library,Config,Event,number,check):
    suite,docs=approved(args)
    api=Review()
    check(library.bc_get_review_v1(1,C.sizeof(api),C.byref(api)))
    grants=suite["baseline"],suite["candidate"]
    best=None
    kinds=set()
    for index,case in enumerate(suite["cases"]):
        opts=SimpleNamespace(cmd="policy-review",hex=case.get("hex"))
        def replay(i):
            return operation(opts,library,Config,Event,number,check,
                             snapshot=(docs[i],grants[i],case["facts"]))
        with replay(0) as left,replay(1) as right:
            a,b=[describe(api,docs[i],grants[i],run,suite["probe_limit"])
                 for i,run in enumerate((left,right))]
            mask=U()
            check(api.changes(left[0],right[0],C.byref(mask)))
            changes,limits=differences(docs,a,b,mask.value,grants)
        kinds.update(c["kind"] for c in changes)
        # Prefer a witnessed behavioral difference over identity-only drift.
        behavioral=any(c["kind"] in {"value_or_type","decision","winner","reason","tag"} for c in changes)
        rank=(not behavioral,not changes,len(opts.hex or "")//2+8*len(case["facts"]),index)
        if best is None or rank<best[0]:
            best=(rank,dict(case=index,first=changes[0] if changes else None,changes=changes,
                            limits=limits,baseline=a,candidate=b))
    return dict(status="different" if kinds else "equivalent",truncated=False,
                cases=len(suite["cases"]),kinds=sorted(kinds),evidence=best[1])

def review(*args):
    try:
        result=evaluate(*args)
    except (KeyError,TypeError,ValueError,OSError,RecursionError,OverflowError) as error:
        # Never echo untrusted fields, source text or input values in diagnostics.
        result=dict(status="unreproducible",truncated=isinstance(error,OverflowError),
                    cases=0,kinds=[],evidence=None)
    print(json.dumps(dict(schema="brownie.policy-review/1",**result)))
    return int(result["status"]=="unreproducible")
