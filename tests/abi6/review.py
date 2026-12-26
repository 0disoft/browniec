"""Differential replay fixtures. The suite digest is approved only by this test host."""
import copy
import hashlib
import runpy
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from jsonschema import Draft202012Validator

ROOT=Path(__file__).resolve().parents[2]
sdk=Path(sys.argv[1]).resolve()
cli=sdk/"bin/brownie"

def grant(source,gen,details):
    proof=json.loads(subprocess.check_output([cli,"policy-check",source]))
    assert proof==json.loads(subprocess.check_output([cli,"policy-check",source,"--isolated"]))
    return dict(schema="brownie.frame-policy-approval/1",digest=proof["digest"],generation=str(gen),
                calls="1",deadline_ms="5000",details=details,safe_integer=True,
                memory=proof["memory"],fuel=proof["fuel"])

def review(a,b,*,limit=256,details=16,increase=0,invalid=None):
    left.write_text(json.dumps(a))
    right.write_text(json.dumps(b))
    old,new=grant(left,7,details),grant(right,8,details)
    new["fuel"]=str(int(new["fuel"])+increase)
    data=dict(schema="brownie.review-suite/1",baseline=old,candidate=new,probe_limit=limit,
              cases=[dict(facts={"suspended":True,"amount":987654321},hex=raw)
                     for raw in ["00090201013412011101ef","00060101011101ef"]])
    if invalid=="digest":
        new["digest"]="0"*64
    if invalid=="legacy":
        data["schema"]="brownie.tick/1"
    if invalid=="short":
        data["cases"][1]["hex"]="000601"
    suite.write_text(json.dumps(data))
    digest=hashlib.sha256(suite.read_bytes()).hexdigest()
    if invalid=="changed":
        suite.write_text(json.dumps(data)+" ")
    p=subprocess.run([cli,"policy-review",left,right,"--suite",suite,"--approved-sha256",digest],
                     capture_output=True,text=True,timeout=15)
    if invalid in (None,"changed") and not increase and details==16 and limit==256:
        isolated=subprocess.run([*p.args,"--isolated"],capture_output=True,text=True,timeout=40)
        assert isolated.returncode==p.returncode and isolated.stdout==p.stdout and not isolated.stderr,isolated.stderr
    assert not p.stderr and p.returncode in (0,1),p.stderr
    assert not any(secret in p.stdout for secret in ("987654321","987654322","1101ef","amount","suspended","rule "))
    result=json.loads(p.stdout)
    validator.validate(result)
    assert result["schema"]=="brownie.policy-review/1"
    if invalid or details<3 or limit<2:
        assert p.returncode==1 and result["status"]=="unreproducible" and result["evidence"] is None
        assert result["truncated"]==bool(details<3 or limit<2)
        return
    assert p.returncode==0 and result["cases"]==2 and not result["truncated"]
    e=result["evidence"]
    assert e["case"]==1
    for side in ("baseline","candidate"):
        record=e[side]
        assert record["decision"]==3 and record["reason"]==202
        assert record["probes"]>0 and record["probe_fuel"]>0
        assert all(node["sites"] for node in record["nodes"])
    return result

with tempfile.TemporaryDirectory() as directory:
    sandbox=runpy.run_path(str(sdk/"bin/brownie_isolate.py"))["command"]
    subprocess.run(sandbox(directory)+["-c","""
import os, resource, socket
assert not os.path.exists('/etc/passwd')
assert not os.path.exists('/proc/self')
assert not os.access('/input',os.W_OK)
assert {name for _,name in socket.if_nameindex()} <= {'lo'}
for limit,cap in [(resource.RLIMIT_AS,2**29),(resource.RLIMIT_CPU,12),
                  (resource.RLIMIT_FSIZE,2**20),(resource.RLIMIT_NOFILE,32)]:
    assert resource.getrlimit(limit)==(cap,cap)
"""],check=True,timeout=30)
    left,right,suite=[Path(directory)/name for name in ("left","right","suite")]
    validator=Draft202012Validator(json.loads((sdk/"schemas/policy-review.schema.json").read_bytes()))
    base=json.loads((ROOT/"examples/v4/packet-access.json").read_text())
    base["fields"].update(amount=dict(type="i32",min=0,max=1000000000),length=dict(type="u8",min=0,max=6))
    base["slots"].update(amount="host",length="item.0.length")
    base["nodes"].insert(0,dict(id=1,source="rule fee(x: i32, n: u8): i32 { return x + i32(n) }",
                                bind=dict(x="amount",n="length"),publish=False,reason=9,vote=None))
    base["nodes"][1].update(source="rule positive(v: i32): i32 { if v > 0 { return 1 }\nreturn 2 }",
                            bind={"v":1})
    same=review(base,base)
    trace=same["evidence"]["baseline"]["nodes"]
    assert trace[0]["inputs"]==[dict(field=2,slot="host"),dict(field=3,slot="item.0.length")]
    assert trace[1]["inputs"]==[dict(producer=1)]
    assert same["status"]=="equivalent" and same["evidence"]["first"] is None
    other=copy.deepcopy(base)
    other["nodes"][0]["source"]=other["nodes"][0]["source"].replace(" + "," - ")
    result=review(base,other)
    assert result["evidence"]["first"]==dict(kind="value_or_type",node=1,site=None)
    other=copy.deepcopy(base)
    other["slots"]["length"]="total"
    result=review(base,other)
    assert result["evidence"]["first"]["kind"]=="field_source" and "value_or_type" not in result["kinds"]
    # The winning deny masks a later allow reason after the producer ID changes.
    other=copy.deepcopy(base)
    other["nodes"][0]["id"]=2
    other["nodes"][1]["bind"]={"v":2}
    other["nodes"][1]["vote"]["allow"]=103
    result=review(base,other)
    assert result["evidence"]["first"]==dict(kind="order",node=1,site=None)
    assert {"order","binding","reason","identity"}<=set(result["kinds"])
    for kind in ("binding","reason"):
        assert dict(kind=kind,node=10,site=None) in result["evidence"]["changes"]
    result=review(base,base,increase=5)
    assert result["kinds"]==["approval_fuel"] and set(result["evidence"]["limits"])=={"fuel"}
    other=copy.deepcopy(base)
    other["nodes"][0]["source"]=other["nodes"][0]["source"].replace("i32(n)","i32(n) + 0")
    result=review(base,other)
    assert {"logical_site","fuel","bound"}<=set(result["kinds"])
    assert "value_or_type" not in result["kinds"]
    review(base,other,limit=1)
    review(base,other,details=1)
    for invalid in ("legacy","digest","changed","short"):
        review(base,other,invalid=invalid)
    print("PASS offline review, masked changes, length sources, Fuel, redaction and bounded evidence")
