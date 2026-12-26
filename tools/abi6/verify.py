"""Exercise a relocated SDK using only its public ABI. Run with /usr/bin/python3."""
import errno
import hashlib
import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from jsonschema import Draft202012Validator

ROOT=Path(__file__).resolve().parents[2]
TEST=ROOT/"tests/abi6"

def run(*args,fail=False):
    p=subprocess.run(args,check=False,capture_output=True,text=True,timeout=60)
    if p.returncode not in ((1,2) if fail else (0,)):
        raise RuntimeError((args,p.returncode,p.stdout,p.stderr))
    return p.stdout.strip()

def consumers(sdk,tmp):
    lib=sdk/"lib"
    symbols=run("nm","-D","--defined-only",lib/"libbrownie.so.6")
    assert [x.split()[-1] for x in symbols.splitlines() if " T " in x]==["bc_get_api_v6@@BROWNIE_6","bc_get_cross_v1@@BROWNIE_6","bc_get_frame_policy_v1@@BROWNIE_6","bc_get_policy_v1@@BROWNIE_6","bc_get_review_v1@@BROWNIE_6","bc_get_segments_v1@@BROWNIE_6","bc_get_tag_table_v1@@BROWNIE_6"]
    for test in ("session","frames","packet","stream","policy","combined","table","segments"):
        run("gcc","-std=c11","-Wall","-Wextra","-Werror","-I",sdk/"include",TEST/(test+".c"),
            "-L",lib,"-Wl,-rpath,"+str(lib),"-lbrownie","-o",tmp/test)
        print(run(tmp/test,sdk/"segments.brc") if test=="segments" else run(tmp/test))
    old=ROOT/"build/sdk5"
    run("gcc","-std=c11","-Wall","-Wextra","-Werror","-I",sdk/"include","-I",old/"include",
        TEST/"parallel.c",lib/"libbrownie.so.6",old/"lib/libbrownie.so.5",
        "-Wl,-rpath,"+str(lib)+":"+str(old/"lib"),"-o",tmp/"parallel")
    print(run(tmp/"parallel"))
    run("rustc","--edition=2021","-Dwarnings","--crate-type=rlib","--crate-name=brownie6",
        sdk/"lib.rs","-o",tmp/"libbrownie6.rlib")
    run("rustc","--edition=2021","-Dwarnings",TEST/"consumer.rs","--extern",
        "brownie6="+str(tmp/"libbrownie6.rlib"),"-L",lib,"-C","link-arg=-Wl,-rpath,"+str(lib),"-o",tmp/"rs")
    print(run(tmp/"rs"))
    run("tsc","--strict","--noEmit",sdk/"brownie.d.ts")

def expect_write_failure(destination,limit,*command):
    before=set(destination.parent.iterdir())
    result=subprocess.run(["prlimit",f"--fsize={limit}","--",*command],
                          capture_output=True,text=True,timeout=60)
    assert result.returncode==2 and f"[Errno {errno.EFBIG}]" in result.stderr,result
    assert not result.stdout and not destination.exists()
    assert set(destination.parent.iterdir())==before

def exchange(sdk,tmp):
    cli=sdk/"bin/brownie"
    def read(p):
        return json.loads(p.read_bytes())
    validators={}
    for path in (sdk/"schemas").glob("*.schema.json"):
        schema=read(path)
        Draft202012Validator.check_schema(schema)
        validators[path.name.split(".")[0]]=Draft202012Validator(schema)
    assert len(validators)==6
    for case,wire,cap,payload,want in [
        ("frame","stream",30,"000401021234",dict(tag="value",bits="73")),
        ("packet","packet",30,"0006020101341200",dict(tag="value",bits="4660")),
        ("frame","span",30,"00060101011101aa",dict(tag="value",bits="191")),
        ("record","fixed",3,"010203",dict(tag="value",bits="770")),
        ("record","u32le",3,"03000000010203",dict(tag="value",bits="770")),
        ("access","cells",8,"00"*8,dict(tag="deny",reason=12)),
        ("access","cells",8,"01"+"00"*7,dict(tag="allow",reason=11)),
        ("access","cells",8,"02"+"00"*7,dict(tag="no_match"))]:
        src=ROOT/"examples/v4"/(case+".brc")
        target=tmp/(wire+want["tag"])
        params=[src,"--wire",wire,"--size",str(cap)]
        if wire=="span":
            params.extend(["--prefix","u16be","1","excludes","3","--field","4","u8le","1","excludes","0","6"])
        if case=="access":
            params.extend(["--decision","11","12"])
        if want["tag"]=="allow":
            # Permit the source and project but interrupt the final deployment file.
            expect_write_failure(target,320,cli,"migrate",*params,"--output",target)
            occupied=tmp/"occupied"
            occupied.mkdir()
            run(cli,"migrate",*params,"--output",occupied,fail=True)
            assert occupied.is_dir() and not list(occupied.iterdir())
        report=json.loads(run(cli,"migrate",*params,"--output",target))
        if want["tag"]=="allow":
            assert (target/"project.json").stat().st_size<=320<(target/"deployment.json").stat().st_size
        assert report["migration"]==("automatic" if wire=="fixed" else "review")
        run(cli,"migrate",*params,"--output",target,fail=True)
        assert (target/"rule.brc").read_bytes()==src.read_bytes()
        dep=read(target/"deployment.json")
        validators["deployment"].validate(dep)
        for mask in (2,4):
            assert not validators["deployment"].is_valid({**dep,"features":dep["features"]^mask})
        assert not validators["deployment"].is_valid({**dep,"inputs":[]})
        validators["project"].validate(read(target/"project.json"))
        grant=dict(schema="brownie.approval/1",digest=dep["digest"],generation=str(2**64-1),
                   frames="1",feeds="2",deadline_ms="5000",memory=dep["session_bytes"],
                   frame_fuel=dep["frame_fuel"],total_fuel=dep["frame_fuel"])
        validators["approval"].validate(grant)
        approval=target/"grant.json"
        command=[cli,"run",*params,"--approval",approval,"--hex",payload]
        for bad in (dict(schema="brownie.policy/5"),dict(generation=2**64-1),
                    dict(generation=str(2**64)),dict(generation="01"),dict(generation="0"),
                    dict(frame_fuel=str(int(grant["frame_fuel"])-1))):
            approval.write_text(json.dumps({**grant,**bad}))
            assert not run(*command,fail=True)
        for field in ("generation","memory","deadline_ms","frames","feeds","total_fuel","frame_fuel"):
            assert not validators["approval"].is_valid({**grant,field:"0"})
        for field,value in (("frames","4097"),("deadline_ms","60001")):
            assert not validators["approval"].is_valid({**grant,field:value})
        approval.write_text('{"generation":"0",'+json.dumps(grant)[1:])
        assert not run(*command,fail=True)
        approval.write_text(json.dumps(grant))
        evidence=target/"evidence.json"
        if want["tag"]=="allow":
            expect_write_failure(evidence,128,*command,"--evidence",evidence)
        text=run(*command,"--evidence",evidence)
        if want["tag"]=="allow":
            previous=evidence.read_bytes()
            assert len(previous)>128
            assert not run(*command,"--evidence",evidence,fail=True)
            assert evidence.read_bytes()==previous
        result=json.loads(text)
        validators["run"].validate(result)
        assert result["result"]==want and result["generation"]==grant["generation"]
        assert not validators["run"].is_valid({**result,"produced":0})
        validators["evidence"].validate(read(evidence))
        assert read(evidence)["run_sha256"]==hashlib.sha256(text.encode()).hexdigest()
        assert int(result["fuel_used"])<=int(grant["frame_fuel"])
        if wire=="stream":
            eof={**result,"progress":"complete","final":True,"produced":0,"result":None,
                 "guest":"none","consumed":"0","frame_index":"1"}
            validators["run"].validate(eof)
            assert not validators["run"].is_valid({**eof,"frame_index":"0"})
            assert dep["features"]==49 and dep["contract"]["projection"]=="body/1"
            changed=command.copy()
            changed[changed.index("stream")]="packet"
            assert not run(*changed,fail=True)
            assert not validators["deployment"].is_valid({**dep,"features":17})
        if wire=="packet":
            assert report["branches"]["items"]["frame_fuel"]==dep["frame_fuel"]
            assert report["branches"]["status"]["parse_failure_fuel"]=="7"
            assert dep["features"]==17 and dep["contract"]["fields"]==14
            assert not validators["deployment"].is_valid({**dep,"features":9})
            for payload,value in [("000401021234","4660"),("0003010100","0"),
                                  ("000b0101011106000102030405","6")]:
                decoded=json.loads(run(*command[:-1],payload))
                assert decoded["result"]==dict(tag="value",bits=value)
            bad=json.loads(run(*command[:-1],"00060101011102aa0003010100",fail=True))
            validators["run"].validate(bad)
            assert bad["relative_offset"]=="8" and bad["consumed"]=="7" and not bad["produced"]
            assert not run(*command,"--limits","2","2","6",fail=True)
        if wire=="span":
            assert dep["features"]==9
            assert not validators["deployment"].is_valid({**dep,"features":5})
            for raw,offset in [("00","1"),("0000","0"),("001f","0"),("00060101011102aa","8")]:
                bad=json.loads(run(*command[:-1],raw,fail=True))
                validators["run"].validate(bad)
                assert bad["status"]==10 and bad["result"] is None and bad["absolute_offset"]==offset
            run(*command[:-1],payload+payload,fail=True)
            changed=command.copy()
            changed[changed.index("u16be")]="u16le"
            assert not run(*changed,fail=True)
        if wire=="u32le":
            bad=json.loads(run(*command[:-1],payload[:-2],fail=True))
            validators["run"].validate(bad)
            assert bad["status"]==10 and bad["result"] is None and bad["absolute_offset"]=="6"
            run(*command[:-1],payload+"00",fail=True)
    # The 1 MiB body bound excludes framing bytes.
    binary=tmp/"maximum.bin"
    binary.write_bytes((1048576).to_bytes(4,"little")+bytes(1048576))
    length=tmp/"length.brc"
    length.write_text("rule length(x: bytes): i32 { return narrow[i32](x.len) }")
    params=[length,"--wire","u32le","--size","1048576"]
    dep=json.loads(run(cli,"migrate",*params,"--output",tmp/"large"))["deployment"]
    grant=dict(schema="brownie.approval/1",digest=dep["digest"],generation="1",
               frames="1",feeds="1",deadline_ms="5000",memory=dep["session_bytes"],
               frame_fuel=dep["frame_fuel"],total_fuel=dep["frame_fuel"])
    approval=tmp/"length-grant.json"
    approval.write_text(json.dumps(grant))
    accepted=json.loads(run(cli,"run",*params,"--approval",approval,"--input-file",binary))
    assert accepted["result"]==dict(tag="value",bits="1048576") and accepted["consumed"]=="1048580"
    src=tmp/"unbounded.brc"
    src.write_text("rule f(n: index): index { for i in 0..n {}\nreturn n }")
    report=json.loads(run(cli,"migrate",src,"--wire","cells","--size","8","--output",tmp/"stay",fail=True))
    assert report=={"migration":"stay","status":4} and not (tmp/"stay").exists()
    print("PASS TypeScript, six schemas, CLI migration, approval and evidence")

def policy(sdk,tmp):
    cli=sdk/"bin/brownie"
    source=ROOT/"examples/v4/access.json"
    proof=json.loads(run(cli,"policy-check",source))
    assert proof["order"]==[10,20]
    grant=dict(schema="brownie.policy-approval/1",digest=proof["digest"],generation="7",
               fuel=proof["fuel"],memory=proof["memory"],deadline_ms="5000",calls="1",
               details=0,safe_integer=True)
    approval=tmp/"approval.json"
    facts=tmp/"facts.json"
    approval.write_text(json.dumps(grant))
    command=[cli,"policy-run",source,"--approval",approval,"--facts",facts]
    for owner,suspended,expected in [(True,True,"deny"),(True,False,"allow"),(False,False,"no_match")]:
        facts.write_text(json.dumps(dict(owner=owner,suspended=suspended)))
        result=json.loads(run(*command))
        assert result["result"]["tag"]==expected and result["truncated"] and not result["steps"]
        assert int(result["spent"])<=int(proof["fuel"])
        if expected=="deny":
            assert [v["tag"] for v in result["matches"]]==["allow","deny"]
            assert result["result"]["reason"]==202
    for invalid in ['{"owner":1,"suspended":false}', '{"owner":true}',
                    '{"owner":true,"suspended":false,"owner":false}']:
        facts.write_text(invalid)
        assert not run(*command,fail=True)
    combined=ROOT/"examples/v4/packet-access.json"
    bound=json.loads(run(cli,"policy-check",combined))
    call=[cli,"policy-run",combined,"--approval",approval,"--facts",facts,"--hex"]
    facts.write_text('{"suspended":false}')
    assert not run(*call,"0003010100",fail=True)
    # Separately approved read-only parser + scalar graph as the migration oracle.
    src=tmp/"presence.brc"
    src.write_text("rule presence(data: bytes): i32 { return i32(data[3]) }")
    params=[src,"--wire","packet","--size","30"]
    target=tmp/"presence"
    run(cli,"migrate",*params,"--output",target)
    dep=json.loads((target/"deployment.json").read_text())
    parser_grant=target/"grant.json"
    parser_grant.write_text(json.dumps(dict(schema="brownie.approval/1",digest=dep["digest"],
        generation="7",frames="1",feeds="1",deadline_ms="5000",memory=dep["session_bytes"],
        frame_fuel=dep["frame_fuel"],total_fuel=dep["frame_fuel"])))
    for raw,expected in [("0003010100",False),("0006020101341200",True),("0006020101000000",True)]:
        parsed=json.loads(run(cli,"run",*params,"--approval",parser_grant,"--hex",raw))
        present=parsed["result"]["bits"]=="1"
        assert present==expected
        for suspended in (False,True):
            approval.write_text(json.dumps(grant))
            facts.write_text(json.dumps(dict(owner=present,suspended=suspended)))
            reference=json.loads(run(*command))
            approval.write_text(json.dumps(dict(grant,schema="brownie.frame-policy-approval/1",
                **{k:bound[k] for k in ("digest","fuel","memory")})))
            facts.write_text(json.dumps(dict(suspended=suspended)))
            actual=json.loads(run(*call,raw))
            assert actual["completed"]==2 and actual["frame"]["consumed"]==len(raw)//2
            assert actual["result"]==reference["result"] and actual["matches"]==reference["matches"]
    failed=json.loads(run(*call,"000602010134",fail=True))
    assert failed["completed"]==0 and failed["result"] is None and failed["frame"]["error"]
    assert not run(*call,"0003010100ff",fail=True)
    facts.write_text('{"sequenced":true,"suspended":false}')
    assert not run(*call,"0003010100",fail=True)
    print("PASS combined CLI and read-only scalar oracle")
    print("PASS isolated policy CLI, typed facts and capped diagnostics")

def segments(sdk,tmp):
    cli=sdk/"bin/brownie"
    spec=[sdk/"segments.brc","--wire","fixed","--size","65537"]
    dep=json.loads(run(cli,"migrate",*spec,"--output",tmp/"segments-project"))["deployment"]
    grant=dict(schema="brownie.approval/1",digest=dep["digest"],generation=str(2**53+1),
               frames="1",feeds="17",deadline_ms="5000",memory=dep["session_bytes"],
               frame_fuel=dep["frame_fuel"],total_fuel=dep["frame_fuel"])
    approval=tmp/"segments-grant.json"
    approval.write_text(json.dumps(grant))
    data=tmp/"frame.bin"
    command=[cli,"run",*spec,"--approval",approval,"--input-file",data]
    for tag,value in [(1,0x3412),(2,0x1234)]:
        data.write_bytes(bytes([tag])+b"\x12\x34"*32768)
        expected=json.loads(run(*command))
        actual=json.loads(run(*command,"--segment-size","4096"))
        assert actual==expected and actual["result"]["bits"]==str(value*32768)
        assert actual["consumed"]=="65537" and actual["generation"]==str(2**53+1)
    assert json.loads(run(*command,"--segment-size","256",fail=True))["status"]==5
    data.write_bytes(data.read_bytes()[:-1])
    assert run(*command,fail=True)==run(*command,"--segment-size","4096",fail=True)
    print("PASS segmented file CLI, exact results, truncation and feed cap")

def table(sdk,tmp):
    cli=sdk/"bin/brownie"
    source=ROOT/"examples/v4/tag-table.json"
    proof=json.loads(run(cli,"policy-check",source))
    assert proof["count"]==2 and int(proof["indexed_image"])==int(proof["image"])+int(proof["index_bytes"])
    grant=dict(schema="brownie.tag-approval/1",digest=proof["digest"],generation="8",
               fuel=proof["fuel"],memory=proof["memory"],image=proof["indexed_image"],
               cert_fuel=proof["cert_fuel"],deadline_ms="5000",indexed=True,details=2)
    approval=tmp/"table-approval.json"
    facts=tmp/"table-facts.json"
    approval.write_text(json.dumps(grant))
    command=[cli,"policy-run",source,"--approval",approval,"--facts",facts]
    for tag,decision,misses in [(7,"allow",1),(9,"deny",1),(255,"no_match",2)]:
        facts.write_text(json.dumps(dict(tag=tag)))
        indexed=json.loads(run(*command))
        sequential=json.loads(run(*command,"--sequential"))
        assert indexed.pop("skipped")==misses and sequential.pop("skipped")==0
        assert indexed==sequential and indexed["result"]["tag"]==decision
    approval.write_text(json.dumps(dict(grant,image=proof["image"])))
    assert not run(*command,fail=True)
    approval.write_text(json.dumps(dict(grant,image=proof["image"],indexed=False,cert_fuel="0")))
    assert json.loads(run(*command))["skipped"]==0
    facts.write_text('{"tag":256}')
    assert not run(*command,fail=True)
    doc=json.loads(source.read_text())
    doc["rules"][0]["source"]="rule fail_first(x: u8): i32 { if i32(x) == 7 { fail Blocked }\nreturn 2 }"
    candidate=tmp/"fail-table.json"
    candidate.write_text(json.dumps(doc))
    proof=json.loads(run(cli,"policy-check",candidate))
    approval.write_text(json.dumps(dict(grant,digest=proof["digest"],fuel=proof["fuel"],memory=proof["memory"],
                                        image=proof["indexed_image"],cert_fuel=proof["cert_fuel"])))
    facts.write_text('{"tag":7}')
    failed=json.loads(run(cli,"policy-run",candidate,*command[3:],fail=True))
    assert failed["result"] is None and failed["failure"]=="Blocked" and failed["node"]==10
    assert failed["source_offset"]==doc["rules"][0]["source"].index("Blocked")
    print("PASS tag table CLI, exact image approval and sequential rollback")

if __name__=="__main__":
    if not __debug__:
        raise RuntimeError("tests require assertions")
    with tempfile.TemporaryDirectory() as temp:
        tmp=Path(temp)
        sdk=tmp/"sdk"
        built=(ROOT/"build/sdk6").resolve(strict=True)
        shutil.copytree(built,sdk,symlinks=True)
        from cross_owner import fingerprints
        before=fingerprints(sdk)
        consumers(sdk,tmp)
        exchange(sdk,tmp)
        policy(sdk,tmp)
        table(sdk,tmp)
        segments(sdk,tmp)
        print(run("/usr/bin/python3","-B",TEST/"review.py",sdk))
        from verify_cross import verify
        receipt=verify(sdk,tmp)
        if before!=receipt["files"] or fingerprints(built)!=receipt["files"]:
            raise RuntimeError("SDK changed during verification")
        with tempfile.NamedTemporaryFile(dir=built,delete=False) as pending:
            pending.write((sdk/"cross-verified.json").read_bytes())
        Path(pending.name).replace(built/"cross-verified.json")
