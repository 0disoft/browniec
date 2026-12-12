"""Run native ABI 3 tests and deployment admission checks on Ubuntu."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from abi3.host import identity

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


def verify(sdk, work):
    host = work/'host'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_host.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', host], check=True)
    subprocess.run([host], cwd=ROOT, timeout=20, check=True)
    revoke = work/'revoke'
    objects = [sdk.parent/(name+'.o') for name in ('transport','runtime','registry')]
    subprocess.run(['gcc','-std=gnu11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'),ROOT/'tests/embed/abi3_revoke.c', *objects,
                    '-Wl,--wrap=bc3_revoked,--gc-sections','-o',revoke],check=True)
    subprocess.run([revoke],timeout=10,check=True)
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
        result=call(*evaluate)
        assert result['value']==(30000 if profile=='coupon' else 30001),result
        save(run,dict(request,limits=dict(fuel=1,deadline_ms=1000)))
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
        call(*evaluate,expected=2)
        member.write_bytes(b'module main; fn i32 evaluate(i32 x){return missing;}')
        call(*inspect,expected=2)
        member.unlink()
        member.symlink_to('project.json')
        call(*inspect,expected=2)
        member.unlink()
        member.write_bytes(original)
        print('PASS',profile,'migration, Fuel, deployment and policy admission')


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sdk',type=Path)
    with TemporaryDirectory() as directory:
        verify(parser.parse_args().sdk.resolve(strict=True),Path(directory))
