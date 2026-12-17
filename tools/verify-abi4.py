"""Exercise a relocated Linux SDK. Use Ubuntu python3-jsonschema."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import jsonschema
from referencing import Registry, Resource

ROOT = Path(__file__).resolve().parents[1]


def exercise(sdk, work):
    def invoke(*args, reject=False):
        proc = subprocess.run([sdk/'bin/browniec-sdk', *args], cwd=work,
                              capture_output=True, text=True)
        if reject:
            assert proc.returncode == 2 and 'error:' in proc.stderr, proc
            return {}
        assert proc.returncode == 0, proc.stderr
        return json.loads(proc.stdout)

    def save(name, obj):
        (work/name).write_text(json.dumps(obj))

    schemas = sdk/'schemas/v3'
    registry = Registry().with_resources(
        (p.as_uri(), Resource.from_contents(json.loads(p.read_text())))
        for p in schemas.glob('*.schema.json')
    )

    def validate(name, obj):
        path = sdk/'schemas/v3'/f'{name}.schema.json'
        schema = json.loads(path.read_text())
        schema['$id'] = path.as_uri()
        jsonschema.validate(obj, schema, registry=registry)

    shutil.copy(sdk/'examples/shipping-fee.brc', work)
    shutil.copy(sdk/'examples/packet-ledger.brc', work)
    (work/'empty').write_bytes(b'')
    (work/'wide.brc').write_text('module main;fn i64 evaluate(i64 x){return x;}')
    (work/'math.brc').write_text('module math; pub fn i32 bump(i32 x){return x+1;}')
    (work/'app.brc').write_text('module app; import math as m; pub fn i32 price(i32 x){return m::bump(x);}')
    for binary, bits, name, arg, expected in [
        (False, 32, 'shipping-fee', '29999', 3000),
        (False, 64, 'wide', str(-(2**63)), -(2**63)),
        (False, 32, 'multi', '10', 11),
        (True, 32, 'packet-ledger', 'empty', -1),
    ]:
        old: dict[str, object] = dict(name=name, source=name+'.brc', entry='main::evaluate', requires=[])
        if binary:
            old.update(schema='brownie.project/2', input=dict(type='bytes', max_length=261),
                       output=dict(type='i32'))
        else:
            old.update(schema='brownie.project/1', bits=bits)
        if name == 'multi':
            del old['source']
            old.update(entry=dict(module='app', function='price'),
                       sources=[dict(module=m, path=m+'.brc') for m in ('app', 'math')])
        save('old.json', old)
        invoke('inspect', 'old.json', reject=True)
        project = invoke('migrate', 'old.json')
        validate('project', project)
        save('p.json', project)
        dep = invoke('inspect', 'p.json')
        validate('deployment', dep)
        save('d.json', dep)
        review = invoke('review', 'p.json', 'p.json')
        validate('review', review)
        assert review['previous'] == review['candidate'] == dep
        proof = invoke('analyze', 'p.json')
        limits = dict(fuel=16000000, deadline_ms=5000, input_bytes=261 if binary else bits//8)
        run = dict(schema='brownie.run/3', generation=1,
                   deployment_digest=proof['deployment_digest'], limits=limits)
        policy = dict(run, schema='brownie.policy/3', capabilities=[], require_proof=not binary,
                      limits=dict(limits, workspace_bytes=proof['workspace_bytes']))
        validate('run', run)
        validate('policy', policy)
        save('policy.json', policy)
        save('run.json', run)
        args = ('run', 'p.json', '--deployment', 'd.json', '--policy', 'policy.json',
                '--run', 'run.json', '--input', arg)
        result = invoke(*args)
        assert result['value'] == expected and not result['error'] and result['fuel_used']
        save('run.json', dict(run, generation=2))
        invoke(*args, reject=True)
        save('run.json', run)
        save('policy.json', dict(policy, capabilities=['file']))
        invoke(*args, reject=True)
        save('policy.json', policy)
        save('d.json', dict(dep, program_digest='0'*64))
        invoke(*args, reject=True)
    shutil.copy(sdk/'examples/record-checkout.brc', work)
    project = json.loads((sdk/'examples/record-checkout.json').read_text())
    validate('project', project)
    save('p.json', project)
    dep = invoke('inspect', 'p.json')
    validate('deployment', dep)
    save('d.json', dep)
    proof = invoke('analyze', 'p.json')
    assert proof['proof'] == 'proven'
    limits = dict(fuel=proof['maximum_fuel'], deadline_ms=5000, input_bytes=20)
    run = dict(schema='brownie.run/3', generation=1,
               deployment_digest=proof['deployment_digest'], limits=limits)
    policy = dict(run, schema='brownie.policy/3', capabilities=[], require_proof=True,
                  limits=dict(limits, workspace_bytes=proof['workspace_bytes']))
    save('run.json', run)
    save('policy.json', policy)
    record_args = ('run', 'p.json', '--deployment', 'd.json', '--policy', 'policy.json',
                   '--run', 'run.json', '--input', 'row.json')
    for subtotal, expected in [(29999, 29999), (30000, 27000), (2**63-1, 2**63-3001)]:
        save('row.json', dict(coupon=3000, member=1, subtotal=subtotal))
        assert invoke(*record_args)['value'] == expected
    for bad in [dict(member=1), dict(member=True, subtotal=1, coupon=1),
                dict(member=2**31, subtotal=1, coupon=1), dict(member=1, subtotal=1, coupon=1, extra=1)]:
        save('row.json', bad)
        invoke(*record_args, reject=True)
    (work/'row.json').write_text('{"member":1,"member":0,"subtotal":30000,"coupon":20}')
    invoke(*record_args, reject=True)
    project['signature']['fields'].reverse()
    save('p.json', project)
    invoke('inspect', 'p.json', reject=True)
    print('PASS named record checkout, exact proof, input bounds and mismatched layout')
    for name in ('byte-sum.json', 'byte-sum.brc'):
        shutil.copy(sdk/'examples'/name, work)
    project = json.loads((work/'byte-sum.json').read_text())
    validate('project', project)
    save('p.json', project)
    dep = invoke('inspect', 'p.json')
    save('d.json', dep)
    proof = invoke('analyze', 'p.json', '--trace')
    bound = proof['maximum_fuel']
    assert proof['reason'] == 'finite' and proof['proof'] == 'proven'
    assert proof['maximum_frames'] == 1 and len(proof['trace']) == proof['nodes']
    assert sum(n['cost']*n['visits'] for n in proof['trace']) == bound
    assert max(n['visits'] for n in proof['trace']) == 66
    assert invoke('analyze', 'p.json', '--fuel', str(bound-1))['proof'] == 'exceeds'
    invoke('analyze', 'p.json', '--fuel', '0', reject=True)
    limits = dict(fuel=bound, deadline_ms=5000, input_bytes=65)
    run = dict(schema='brownie.run/3', generation=1,
               deployment_digest=proof['deployment_digest'], limits=limits)
    policy = dict(run, schema='brownie.policy/3', capabilities=[], require_proof=True,
                  limits=dict(limits, workspace_bytes=proof['workspace_bytes']))
    save('run.json', run)
    save('policy.json', policy)
    (work/'row.bin').write_bytes(bytes(range(65)))
    byte_args = (*record_args[:-1], 'row.bin')
    result = invoke(*byte_args)
    assert result['value'] == sum(range(65)) and result['fuel_used'] == bound
    # Split a body at the CLI read boundary, then retain a well-formed
    # prefix when the next frame ends early.
    stream_args = [sdk/'bin/browniec-sdk', 'stream', *byte_args[1:-1], 'frames.bin']
    frame = (65).to_bytes(4, 'little') + bytes(range(65))
    frames = frame*1000 + bytes(4)
    (work/'frames.bin').write_bytes(frames)
    proc = subprocess.run(stream_args, cwd=work, text=True, capture_output=True, check=True)
    rows = [json.loads(line) for line in proc.stdout.splitlines()]
    assert len(rows) == 1001 and rows[-1]['value'] == 0 and rows[-1]['index'] == 1000
    assert all(row == dict(result, index=i) for i, row in enumerate(rows[:-1]))
    (work/'frames.bin').write_bytes(frame + frame[:-1])
    proc = subprocess.run(stream_args, cwd=work, text=True, capture_output=True)
    assert proc.returncode == 2 and 'truncated frame 1' in proc.stderr
    assert json.loads(proc.stdout) == dict(result, index=0)
    (work/'frames.bin').write_bytes((66).to_bytes(4, 'little'))
    proc = subprocess.run(stream_args, cwd=work, text=True, capture_output=True)
    assert proc.returncode == 2 and not proc.stdout and 'frame 0' in proc.stderr
    print('PASS framed CLI, 1001 ordered rows, chunk boundary, partial EOF and length rejection')
    save('run.json', dict(run, limits=dict(limits, fuel=bound-1)))
    invoke(*byte_args, reject=True)
    project['signature']['input']['max_length'] = 1048576
    save('p.json', project)
    large = invoke('analyze', 'p.json', '--trace')
    assert large['proof'] == 'exceeds' and large['maximum_fuel'] > 16000000
    assert large['deployment_digest'] != proof['deployment_digest']
    print('PASS byte sum proof, visit counts, strict policy, budget and declared input limit')
    for name in ('record-checkout.json', 'checkout-pipeline.json', 'checkout-total.brc', 'checkout-total.json'):
        shutil.copy(sdk/'examples'/name, work)
    manifest = json.loads((work/'checkout-pipeline.json').read_text())
    validate('pipeline', manifest)
    for i, stage in enumerate(manifest['stages']):
        dep = invoke('inspect', stage['project'])
        save(stage['deployment'], dep)
        proof = invoke('analyze', stage['project'])
        limits = dict(fuel=proof['maximum_fuel'], deadline_ms=5000, input_bytes=[20, 8][i])
        run = dict(schema='brownie.run/3', generation=i+1,
                   deployment_digest=proof['deployment_digest'], limits=limits)
        policy = dict(run, schema='brownie.policy/3', capabilities=[], require_proof=True,
                      limits=dict(limits, workspace_bytes=proof['workspace_bytes']))
        save(stage['run'], run)
        save(stage['policy'], policy)
    args = ('pipeline', 'checkout-pipeline.json', '--input', 'cart.json')
    save('cart.json', dict(subtotal=31000, member=1, coupon=2000))
    result = invoke(*args)
    assert result['value'] == 32000 and result['failed_stage'] is None
    assert [e['generation'] for e in result['stages']] == [1, 2]
    assert result['fuel_used'] == sum(e['fuel_used'] for e in result['stages'])
    save('cart.json', dict(subtotal=2**63-1, member=0, coupon=0))
    trap = invoke(*args)
    assert trap['value'] is None and trap['failed_stage'] == 1 and trap['stages'][1]['error'] == 6
    save('cart.json', dict(subtotal=-1, member=1, coupon=1))
    assert invoke(*args)['value'] == -1
    row = (31000).to_bytes(8, 'little') + (1).to_bytes(4, 'little') + (2000).to_bytes(8, 'little')
    (work/'rows.bin').write_bytes(((20).to_bytes(4, 'little') + row)*2)
    proc = subprocess.run([sdk/'bin/browniec-sdk', *args[:-1], 'rows.bin', '--framed'],
                          cwd=work, capture_output=True, text=True, check=True)
    assert [json.loads(line) for line in proc.stdout.splitlines()] == [dict(result, index=i) for i in range(2)]
    manifest['stages'].reverse()
    save('checkout-pipeline.json', manifest)
    invoke(*args, reject=True)
    manifest['stages'].reverse()
    save('checkout-pipeline.json', manifest)
    save('total-run.json', dict(run, generation=10))
    invoke(*args, reject=True)
    print('PASS checkout pipeline, signed record to i64, framed rows, order and stale approval')
    print('PASS migration, five schemas, identity, approval, runs and denials')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('sdk', type=Path)
    parser.add_argument('--previous', type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        sdk = work/'sdk'
        shutil.copytree(args.sdk, sdk, symlinks=True)
        lib = sdk/'lib'
        paths = [str(lib)]
        cmd = ['gcc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-pthread',
               '-I'+str(sdk/'include'), str(ROOT/'tests/embed/abi4.c'), '-L'+str(lib),
               '-l:libbrownie.so.4', '-o', str(work/'test')]
        if args.previous:
            prev = args.previous.resolve()
            paths.append(str(prev/'lib'))
            cmd.extend(['-DCOMPARE_ABI3', '-I'+str(prev/'include'), '-L'+str(prev/'lib'),
                        '-l:libbrownie.so.3'])
        subprocess.run(cmd, check=True)
        env = dict(os.environ, LD_LIBRARY_PATH=':'.join(paths), RUSTFLAGS=f'-L native={lib}')
        subprocess.run([work/'test'], cwd=sdk, env=env, check=True)
        subprocess.run(['cargo', 'test', '--offline', '--locked'], cwd=sdk/'bindings/rust-v4',
                       env=env, check=True)
        exercise(sdk, work)


if __name__ == '__main__':
    main()
