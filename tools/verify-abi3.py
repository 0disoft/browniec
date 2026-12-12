"""Run native ABI 3 tests and deployment admission checks on Ubuntu."""
import argparse
import ctypes
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from abi3.host import Event, bulk_request, deployment, identity, parse, snapshot

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT/'tools/abi3'


def call(*args, expected=0):
    result = subprocess.run([sys.executable, '-B', *args], capture_output=True,
                            cwd=ROOT, text=True, timeout=15)
    assert result.returncode == expected, (args, result)
    if expected == 2:
        assert not result.stdout, result
        return
    return json.loads(result.stdout)


def save(path, obj):
    path.write_text(json.dumps(obj), encoding='utf-8')


def check_json_limits():
    # Valid punctuation and escaped quotes inside strings do not add depth.
    obj = {'project': {'sources': [{'path': 'x"[[[[]]]],\\'}]}}
    assert parse(json.dumps(obj).encode()) == obj
    full = b'[' + b'0,' * 16383 + b'0]'
    assert len(parse(full, bulk=True)) == 16384
    for raw, bulk, reason in (
        (b'[[[[[0]]]]]', False, 'JSON depth outside profile'),
        (b'[[0]]', True, 'JSON depth outside profile'),
        (full[:-1] + b',0]', True, 'expected 1..16384 rows'),
    ):
        try:
            parse(raw, bulk=bulk)
        except ValueError as exc:
            assert str(exc) == reason, exc
        else:
            raise AssertionError('out-of-profile JSON decoded')


def check_output_budget(work):
    inputs = work/'output-budget.json'
    save(inputs, [1, 2])
    required = 2 * ctypes.sizeof(Event)
    args = argparse.Namespace(inputs=inputs, total_fuel=512, deadline_ms=1000,
                              workers=1, chunk_rows=2, workspace_bytes=1 << 20,
                              output_bytes=required - 1)
    try:
        bulk_request(args, 1 << 31, False)
    except ValueError as exc:
        assert str(exc) == 'bulk output budget exceeded', exc
    else:
        raise AssertionError('undersized event budget admitted by the file host')
    args.output_bytes = required
    values, limits = bulk_request(args, 1 << 31, False)
    assert list(values) == [1, 2] and limits.output_bytes == required


def check_installed_sdk(sdk, work):
    relocated = work/'relocated sdk'
    shutil.copytree(sdk, relocated, symlinks=True)
    cli = relocated/'bin/browniec-sdk'

    def command(*args, expected=0):
        result = subprocess.run([cli, *args], cwd=work, capture_output=True, text=True, timeout=15)
        assert result.returncode == expected, result
        if expected == 2:
            assert not result.stdout, result
            return
        return json.loads(result.stdout)

    info = command('doctor')
    assert info['status'] == 'ok' and info['abiRevision'] == 3
    assert info['version'] == json.loads((sdk/'receipt.json').read_bytes())['version']
    assert info['version'] in (relocated/'bindings/rust-v3/Cargo.toml').read_text()
    assert command('init', 'coupon')['project'] == 'coupon/project.json'
    command('init', 'coupon', expected=2)
    command('init', 'shipping', 'other')
    assert command('analyze', 'other/project.json')['status'] == 'proven'
    project = Path('coupon/project.json')
    assert command('migrate', 'coupon/coupon-checkout.brc', '--bits', '32') == json.loads(
        (work/project).read_bytes())
    dep = command('inspect', project)
    digest = 'a58fcca08db16bd50ea000a425833cb4864059914a1683f5338cbda5c432fec9'
    assert identity(dep) == digest
    assert command('analyze', project)['maximum_fuel'] == 25
    assert not command('diff', project, project)['changes']
    command('eval', project, '30000', expected=2)
    ref = dict(deployment_digest=digest, generation=1, limits=dict(fuel=256, deadline_ms=1000))
    save(work/'deployment.json', dep)
    save(work/'policy.json', dict(ref, schema='brownie.policy/1', capabilities=[]))
    save(work/'run.json', dict(ref, schema='brownie.run/1'))
    approval = ['--deployment', 'deployment.json', '--policy', 'policy.json', '--run', 'run.json']
    assert command('eval', project, '30000', *approval)['value'] == 30000
    result = command('bulk', project, 'coupon/inputs.json', *approval,
                     '--total-fuel', '768', '--deadline-ms', '1000')
    assert [row['value'] for row in result['rows']] == [32999, 30000, 30001]
    save(work/'run.json', dict(ref, schema='brownie.run/1', generation=2))
    command('eval', project, '30000', *approval, expected=2)
    receipt = relocated/'receipt.json'
    save(receipt, dict(json.loads(receipt.read_bytes()), librarySha256='0'*64))
    command('doctor', expected=2)
    print('PASS relocated SDK, doctor, templates, legacy deployment, approval and bulk')


def check_domains():
    # Captured from 1.2.0-dev.1 before the domain definitions were shared.
    vectors = {
        (32, False): '740a32586affde68dedd3d66d19fbe9156a34f77e9d1aebc141050c0cd2c4b6d',
        (32, True): '159e61e8f49207c504ee23e520a94ee398f28b5b321a466d9ac2f2123e71d436',
        (64, False): 'fc45fbec827730351bef6f25dedfe96af7939e900636adac5d60055e3f554f58',
        (64, True): '1d5b71a3982450c5a85ac60391451d71d5ae4ea766b3d0283465e622a7b61e31',
    }
    for (bits, multi), expected in vectors.items():
        project = dict(bits=bits, sources=[]) if multi else dict(bits=bits)
        assert deployment(project, b'profile-vector')['program_digest'] == expected


def verify(sdk, work):
    check_domains()
    check_installed_sdk(sdk, work)
    check_json_limits()
    check_output_budget(work)
    host = work/'host'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_host.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', host], check=True)
    subprocess.run([host], cwd=ROOT, timeout=20, check=True)
    deployment = work/'deployment'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_deployment.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', deployment], check=True)
    subprocess.run([deployment], cwd=ROOT, timeout=20, check=True)
    revoke = work/'revoke'
    objects = [sdk.parent/(name+'.o') for name in ('transport','runtime','registry')]
    subprocess.run(['gcc','-std=gnu11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'),ROOT/'tests/embed/abi3_revoke.c', *objects,
                    '-Wl,--wrap=bc3_revoked,--gc-sections','-o',revoke],check=True)
    subprocess.run([revoke],timeout=10,check=True)
    deadline = work/'deadline'
    subprocess.run(['gcc','-std=c11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'),ROOT/'tests/embed/abi3_deadline.c', *objects,
                    '-Wl,--wrap=clock_gettime,--gc-sections','-o',deadline],check=True)
    subprocess.run([deadline],timeout=10,check=True)
    bulk = work/'bulk'
    subprocess.run(['gcc','-std=c11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'),ROOT/'tests/embed/abi3_bulk.c', *objects,
                    '-Wl,--wrap=bc3_leaf,--wrap=bc_runtime_engine_monotonic_ticks,--gc-sections',
                    '-o',bulk],check=True)
    subprocess.run([bulk],timeout=30,check=True)
    library = sdk/'libbrownie.so.3'
    manifest, deployed, policy, run = (work/f'{name}.json' for name in ('project','deployment','policy','run'))
    inspect = [TOOLS/'host.py','inspect','--library',library,manifest]
    evaluate = [TOOLS/'host.py','eval','--library',library,manifest,'30000',
                '--policy',policy,'--run',run,'--deployment',deployed]
    rule = work/'coupon-checkout.brc'
    rule.write_bytes((ROOT/'examples/coupon-checkout.brc').read_bytes())
    save(manifest, call(TOOLS/'migrate.py',rule,'--bits','32'))
    for profile in ['coupon','project32','project64']:
        if profile!='coupon':
            tag='i'+profile[-2:]
            (work/'math.brc').write_text(f'module math; pub fn {tag} bump({tag} n){{return n+1;}}')
            (work/'app.brc').write_text(f'module app; import math as m; pub fn {tag} price({tag} n){{return m::bump(n);}}')
            old=dict(schema='brownie.project/0.3',name='sample',entry=dict(module='app',function='price'),
                     requires=[],sources=[dict(module=x,path=x+'.brc') for x in ['app','math']])
            save(work/'old.json',old)
            save(manifest,call(TOOLS/'migrate.py',work/'old.json','--bits',profile[-2:]))
            old['requires']=['brownie.output.emit']
            save(work/'old.json',old)
            call(TOOLS/'migrate.py',work/'old.json','--bits',profile[-2:],expected=2)
        dep=call(*inspect)
        save(deployed,dep)
        reference=dict(deployment_digest=identity(dep),generation=4,limits=dict(fuel=256,deadline_ms=1000))
        save(policy,dict(reference,schema='brownie.policy/1',capabilities=[]))
        request=dict(reference,schema='brownie.run/1')
        save(run,request)
        analysis=[sdk/'host.py','analyze','--library',library,deployed]
        report=call(*analysis,'--fuel','256')
        maximum=report['maximum_fuel']
        assert report['status']=='proven' and maximum>1 and report['maximum_host_calls']==0
        assert report['maximum_frames']==(1 if profile=='coupon' else 2)
        assert call(*analysis,'--fuel',str(maximum-1))['status']=='exceeds'
        assert call(*analysis,'--fuel',str(maximum))['status']=='proven'
        if profile=='coupon':
            assert maximum==25,report
            diff=[sdk/'host.py','diff','--library',library,deployed]
            assert not call(*diff,manifest)['reapproval_required']
            candidate=work/'candidate.json'
            save(candidate,dict(dep['project'],source='new.brc'))
            (work/'new.brc').write_text('module main; fn i32 evaluate(i32 x){while(x>0){}return x;}')
            change=call(*diff,candidate)
            assert change['proof_lost'] and change['reapproval_required']
            assert change['candidate_status']=='unknown' and change['cost_increased'] is None
            (work/'new.brc').write_text('module main;fn i32 evaluate(i32 x){return x;}')
            change=call(sdk/'host.py','diff','--library',library,candidate,deployed)
            assert change['cost_increased'] and change['reapproval_required']
        strict=dict(reference,schema='brownie.policy/1',capabilities=[],require_proof=True)
        save(policy,strict)
        result=call(*evaluate)
        assert result['fuel_used']<=maximum
        inputs=work/'inputs.json'
        save(inputs,[30000]*71)
        group=[sdk/'host.py','bulk','--library',library,manifest,inputs,
               '--policy',policy,'--run',run,'--deployment',deployed,
               '--workers','2','--chunk-rows','33','--deadline-ms','5000','--total-fuel']
        if profile=='coupon':
            for invalid in ([[1]], [0]*16385):
                save(inputs,invalid)
                call(*group,str(maximum*16385),expected=2)
            save(inputs,[30000]*71)
            required = 71 * ctypes.sizeof(Event)
            call(*group,str(maximum*71),'--output-bytes',str(required-1),expected=2)
            exact=call(*group,str(maximum*71),'--output-bytes',str(required))
            assert exact['completed']==71 and exact['status']==0
        summary=call(*group,str(maximum*71))
        assert summary['completed']==71 and summary['fuel_reserved']==maximum*71
        assert summary['fuel_used']==result['fuel_used']*71
        assert all(r['value']==result['value'] for r in summary['rows'])
        call(*group,str(maximum*71-1),expected=2)
        # Equal numeric values can have different canonical deployment hashes.
        altered=dict(dep,project=dict(dep['project'],bits=float(dep['project']['bits'])))
        assert identity(altered)!=identity(dep)
        save(deployed,altered)
        call(*evaluate,expected=2)
        call(*group,str(maximum*71),expected=2)
        deployed.write_text(json.dumps(dep,sort_keys=True,indent=2),encoding='utf-8')
        assert call(*evaluate)==result
        assert result['value']==(30000 if profile=='coupon' else 30001),result
        save(run,dict(request,limits=dict(fuel=1,deadline_ms=1000)))
        call(*evaluate,expected=2)
        save(policy,dict(strict,require_proof=1))
        call(*evaluate,expected=2)
        save(policy,dict(reference,schema='brownie.policy/1',capabilities=[]))
        assert call(*evaluate,expected=3)['error']==8
        for bad in [dict(generation=3),dict(generation=True),dict(grants=[]),
                    dict(limits=dict(fuel=257,deadline_ms=50)),dict(deployment_digest='0'*64)]:
            save(run,dict(request,**bad))
            call(*evaluate,expected=2)
        run.write_text('{"generation":4,'+json.dumps(request)[1:])
        call(*evaluate,expected=2)
        save(run,request)
        save(deployed,dict(dep,cost_model='brownie.fuel/1'))
        call(*evaluate,expected=2)
        save(deployed,dep)
        member=rule if profile=='coupon' else work/'math.brc'
        original=member.read_bytes()
        member.write_bytes(original+b' ')
        call(*analysis,expected=2)
        call(*evaluate,expected=2)
        member.write_bytes(b'module main; fn i32 evaluate(i32 x){return missing;}')
        call(*inspect,expected=2)
        member.unlink()
        member.symlink_to('project.json')
        call(*inspect,expected=2)
        member.unlink()
        member.mkdir()
        # Keep all failed reads in this process so leaked descriptors remain visible.
        descriptors = Path('/proc/self/fd')
        before = set(descriptors.iterdir())
        for _ in range(4):
            try:
                snapshot(manifest)
            except IsADirectoryError:
                pass
            else:
                raise AssertionError('directory accepted as source')
        assert set(descriptors.iterdir()) == before
        member.rmdir()
        member.write_bytes(original)
        print('PASS',profile,'migration, Fuel, deployment and policy admission')


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sdk',type=Path)
    with TemporaryDirectory() as directory:
        verify(parser.parse_args().sdk.resolve(strict=True),Path(directory))
