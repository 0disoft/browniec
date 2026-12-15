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


def check_review(work, command):
    # Match against the installed host, including per-case error transitions.
    def rule(name, expr):
        source = work/(name+'.brc')
        source.write_text('module main;\nfn i32 evaluate(i32 x){return '+expr+';}')
        project = work/(name+'.json')
        save(project, command('migrate', source, '--bits', '32'))
        return project, identity(command('inspect', project))

    old, before = rule('old-rule', '10/x')
    new, after = rule('new-rule', '10/(x-1)')
    csv = work/'cases.csv'
    csv.write_text('0,-10\n1\n2,5\n')
    policy = work/'review.json'
    ref = dict(schema='brownie.review/1', previous=before, candidate=after, fuel=256, deadline_ms=1000)
    diff = ['diff', old, new, '--cases', csv]
    command(*diff, expected=2)
    diff += ['--review-policy', policy]
    for bad in (dict(candidate=before), dict(previous=after), dict(fuel=True),
                dict(capabilities=[]), dict(fuel=16_000_000)):
        save(policy, dict(ref, **bad))
        command(*diff, expected=2)
    save(policy, ref)
    result = command(*diff)
    report = result['cases']
    assert result['reapproval_required'] and report['count'] == 3
    assert report['new_errors'] == report['resolved_errors'] == report['value_changes'] == 1
    assert report['candidate_mismatches'] == 1 and report['fuel_increases'] == 3
    assert report['changes'][0]['before']['error'] == 7
    assert report['changes'][1]['after']['error'] == 7
    assert report['changes'][2]['after']['value'] == 10
    save(policy, dict(ref, candidate=before))
    csv.write_text('0\n1\n2\n')
    same = command('diff', old, old, '--cases', csv, '--review-policy', policy)
    assert same['cases']['changes'] == [] and not same['reapproval_required']
    save(policy, ref)
    for invalid in ('1,2,3', '0\n'*1025, '2147483648', 'x', '1.5'):
        csv.write_text(invalid)
        command(*diff, expected=2)

    limits = dict(deployment_digest=before, generation=1, limits=dict(fuel=256, deadline_ms=1000))
    save(work/'deployment.json', command('inspect', old))
    save(work/'policy.json', dict(limits, schema='brownie.policy/1', capabilities=[]))
    save(work/'run.json', dict(limits, schema='brownie.run/1'))
    args = ['--diagnostics', '--policy', 'policy.json', '--run', 'run.json',
            '--deployment', 'deployment.json']
    fault = command('eval', old, '0', *args, expected=3)['diagnostic']
    assert fault['error'] == 7 and fault['name'] == 'zero_divisor' and fault['stage'] == 'execute'
    assert fault['location']['file'] == 'old-rule.brc' and fault['location']['line'] == 2
    save(work/'faults.json', [0, 1])
    rows = command('bulk', old, 'faults.json', *args, '--total-fuel', '512',
                   '--deadline-ms', '1000', expected=3)['rows']
    assert rows[0]['diagnostic'] == fault and 'diagnostic' not in rows[1]
    print('PASS review-only CSV diffs, mismatches, policy refusals and scalar/bulk diagnostics')


def check_bytes(work, command):
    command('init', 'packet')
    project = work/'packet/project.json'
    path = work/'packet/packet.bin'
    dep = command('inspect', project)
    assert dep['schema'] == 'brownie.deployment/2' and dep['project']['input']['max_length'] == 261
    analysis = command('analyze', project)
    assert analysis['status'] == 'unknown' and analysis['execution_path'] == 'compact'
    command('analyze', project, '--explain', expected=2)
    save(work/'bytes.json', dep)
    args = ['--deployment', 'bytes.json', '--policy', 'allow.json', '--run', 'request.json']
    limits = dict(fuel=2000000, deadline_ms=1000, input_bytes=9)
    ref = dict(deployment_digest=identity(dep), generation=1, limits=limits)
    policy = dict(ref, schema='brownie.policy/2', capabilities=[])
    run = dict(ref, schema='brownie.run/2')
    save(work/'allow.json', policy)
    save(work/'request.json', run)
    evaluate = ['eval-bytes', project, path, *args]
    result = command(*evaluate)
    assert result['value'] == 42 and result['input_bytes'] == 9 and result['fuel_used'] > 9
    records = work/'packet/packets.bin'
    group = ['bulk-bytes', project, records, *args, '--workers', '2', '--chunk-rows', '3',
             '--deadline-ms', '3000', '--total-fuel', '8000000', '--total-input-bytes', '26']
    report = command(*group)
    assert report['completed'] == 4 and report['fuel_reserved'] == 8000000
    reference = command(*group, '--reference')
    assert report['fast'] and not reference['fast']
    assert report['rows'] == reference['rows'] and report['fuel_used'] == reference['fuel_used']
    assert [row['value'] for row in report['rows']] == [42, -2, -3, -1]
    assert report['rows'][0]['fuel_used'] == result['fuel_used']
    # 1.14 packet fixture, including nested calls and early returns.
    assert [row['fuel_used'] for row in report['rows']] == [1427890, 728562, 1078627, 727938]
    assert report['fuel_used'] == sum(row['fuel_used'] for row in report['rows'])
    auto = command(*group, '--auto')
    assert auto['automatic'] and auto['workers'] == 1 and auto['chunk_rows'] == 3
    assert auto['rows'] == report['rows'] and auto['fuel_used'] == report['fuel_used']
    tuning = ['tune-bytes', project, records, *args, '--max-workers', '2', '--deadline-ms', '3000',
              '--total-fuel', '136000000', '--total-input-bytes', '442']
    trial = command(*tuning, '--rows', '68')
    assert trial['schema'] == 'browniec.byte-tuning/1' and trial['execution_path'] == 'compact'
    assert trial['input_count'] == 4 and trial['rows'] == 68 and trial['input_bytes'] == 442
    candidates = trial['candidates']
    assert len({(t['workers'], t['chunk_rows']) for t in candidates}) == len(candidates) >= 2
    assert all(len(t['samples_ns']) == 3 and t['fuel_used'] == 17*report['fuel_used'] for t in candidates)
    best = min(candidates, key=lambda t: (t['median_ns'], t['workers'], t['chunk_rows']))
    assert trial['recommended'] == dict(workers=best['workers'], chunk_rows=best['chunk_rows'])
    general = command(*tuning, '--reference')
    assert general['execution_path'] == 'general' and general['rows'] == 4
    assert general['candidates'][0]['fuel_used'] == report['fuel_used']
    command(*tuning, '--rows', '68', '--total-input-bytes', '441', expected=2)
    command(*tuning, '--rows', '69', expected=2)
    command(*tuning, '--output-bytes', '1', expected=2)
    command(*tuning, '--workspace-bytes', '1', expected=2)
    command(*group[:-1], '25', expected=2)
    command(*group, '--total-fuel', '7999999', expected=2)
    for malformed in (b'', bytes(3), bytes([2,0,0,0,1]), bytes([10,0,0,0])+bytes(10)):
        records.write_bytes(malformed)
        command(*group, expected=2)
    save(work/'request.json', dict(run, limits=dict(limits, fuel=1000000)))
    exhausted = command(*evaluate, expected=3)
    assert exhausted['error'] == 8 and 9 < exhausted['fuel_used'] <= 1000000
    save(work/'request.json', run)
    command('eval', project, '1', *args, expected=2)
    for change in [dict(schema='brownie.policy/1'), dict(capabilities=['host.file.read']),
                   dict(generation=2), dict(require_proof=True),
                   dict(limits=dict(limits, input_bytes=8))]:
        save(work/'allow.json', dict(policy, **change))
        command(*evaluate, expected=2)
        command(*tuning, expected=2)
    save(work/'allow.json', policy)
    save(work/'request.json', dict(run, limits=dict(limits, fuel=8)))
    trap = command(*evaluate, '--diagnostics', expected=3)
    assert trap['error'] == 8 and trap['value'] is None and trap['fuel_used'] == 0
    save(work/'request.json', run)
    path.write_bytes(bytes(10))
    command(*evaluate, expected=2)
    path.write_bytes(b'')
    assert command(*evaluate)['value'] == -1
    manifest = dep['project']
    manifest['input']['max_length'] = 260
    save(project, manifest)
    assert command('inspect', project)['program_digest'] != dep['program_digest']
    command(*evaluate, expected=2)
    manifest['input']['max_length'] = True
    save(project, manifest)
    command('inspect', project, expected=2)
    print('PASS byte deployment identity, approval ceilings, empty input and Fuel')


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

    check_bytes(work, command)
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
    tuning = ['tune', project, 'coupon/inputs.json', *approval, '--rows', '1100',
              '--max-workers', '2', '--deadline-ms', '2000', '--total-fuel', '27500']
    report = command(*tuning)
    assert report['deployment_digest'] == digest and report['cost']['maximum_fuel'] == 25
    assert report['input_count'] == 3 and report['rows'] == 1100
    samples = report['candidates']
    assert {x['chunk_rows'] for x in samples} == {1024, 1100}
    assert all(x['workers'] <= min(2, report['available_cpus']) for x in samples)
    assert all(len(x['samples_ns']) == 3 and x['median_ns'] == sorted(x['samples_ns'])[1]
               for x in samples)
    assert len({x['fuel_used'] for x in samples}) == 1
    best = min(samples, key=lambda x: (x['median_ns'], x['workers'], x['chunk_rows']))
    assert report['recommended'] == dict(workers=best['workers'], chunk_rows=best['chunk_rows'])
    small = command(*tuning, '--workspace-bytes', '131072')
    assert all(x['workers'] == 1 for x in small['candidates'])
    command(*tuning, '--workspace-bytes', '1', expected=2)
    command(*tuning, '--output-bytes', str(1100*32-1), expected=2)
    command(*tuning[:-1], '27499', expected=2)
    save(work/'run.json', dict(ref, schema='brownie.run/1', generation=2))
    command(*tuning, expected=2)
    command('eval', project, '30000', *approval, expected=2)
    check_review(work, command)
    (work/'old-rule.brc').write_text('module main;\nfn i32 evaluate(i32 x){return missing;}')
    invalid = subprocess.run([cli, 'inspect', 'old-rule.json', '--diagnostics'], cwd=work,
                             capture_output=True, text=True, timeout=15)
    assert invalid.returncode == 2 and not invalid.stdout
    fault = json.loads(invalid.stderr)
    assert fault['stage'] == 'compile' and fault['location']['line'] == 2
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


def check_byte_benchmark(sdk):
    for case in ('valid', 'truncated', 'checksum', 'fuel', 'empty', 'constant'):
        extra = ['--probe'] if case == 'valid' else []
        report = call(sdk/'examples/bench_bytes.py', sdk, '--rows', '17', '--pairs', '2',
                      '--chunk-rows', '8', '--case', case, *extra)
        assert report['schema'] == 'browniec.byte-benchmark/1' and report['case'] == case
        assert [list(pair) for pair in report['samples']] == [['single','bulk'], ['bulk','single']]
        for pair in report['samples']:
            assert pair['single']['fuel'] == pair['bulk']['fuel'] > 0
        if extra:
            probe = report['probe']
            assert probe['prepare_peak_bytes'] >= probe['retained_bytes'] > 0
            for pair in probe['samples']:
                assert pair['single']['allocations'] == 0 and pair['bulk']['allocations'] == 0
                for row in pair.values():
                    assert 0 < row['vm_ns'] <= row['ns']
                    assert row['allocations'] >= 0 and row['extra_peak_bytes'] >= 0
    large = call(sdk/'examples/bench_bytes.py', sdk, '--rows', '17', '--pairs', '2',
                 '--chunk-rows', '17', '--case', 'valid', '--probe')
    for pair in large['probe']['samples']:
        assert pair['single']['allocations'] == 0 and pair['bulk']['allocations'] == 1
    print('PASS byte benchmark order, nested calls, malformed packets, Fuel and heap probe')


def verify(sdk, work):
    check_byte_benchmark(sdk)
    check_domains()
    check_installed_sdk(sdk, work)
    check_json_limits()
    check_output_budget(work)
    for source in [ROOT/'tests/embed/abi3_codec.c', sdk/'examples/abi3-commerce.c', ROOT/'tests/embed/abi3_bytes.c',
                   ROOT/'tests/embed/abi3_records.c', ROOT/'tests/embed/abi3_compact.c']:
        executable = work/source.stem
        subprocess.run(['gcc', '-std=c11', '-Wall', '-Wextra', '-Werror',
                        '-I'+str(sdk/'include'), source, '-L'+str(sdk), '-Wl,-rpath,'+str(sdk),
                        '-lbrownie', '-o', executable], check=True)
        subprocess.run([executable], cwd=sdk, timeout=15, check=True)
    loader = work/'loader'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_dlopen.c',
                    '-ldl', '-o', loader], check=True)
    subprocess.run([loader, sdk/'lib/libbrownie.so.3'], timeout=15, check=True)
    host = work/'host'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_host.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', host], check=True)
    subprocess.run([host], cwd=ROOT, timeout=20, check=True)
    explain = work/'explain'
    subprocess.run(['gcc', '-std=c11', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_explain.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', explain], check=True)
    subprocess.run([explain], timeout=10, check=True)
    deployment = work/'deployment'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_deployment.c',
                    '-L'+str(sdk), '-Wl,-rpath,'+str(sdk), '-lbrownie', '-o', deployment], check=True)
    subprocess.run([deployment], cwd=ROOT, timeout=20, check=True)
    revoke = work/'revoke'
    objects = [sdk.parent/(name+'.o') for name in ('transport','runtime','registry')]
    registers = work/'registers'
    subprocess.run(['gcc', '-std=c11', '-pthread', '-Wall', '-Wextra', '-Werror',
                    '-I'+str(sdk/'include'), '-I'+str(TOOLS),
                    ROOT/'tests/embed/abi3_compact.c', ROOT/'tests/embed/abi3_registers.c', *objects,
                    '-Wl,--wrap=main,--wrap=bc3_eval_bytes,--wrap=bc3_eval_serial,--wrap=memset,--gc-sections',
                    '-o', registers], check=True)
    subprocess.run([registers], timeout=15, check=True)
    workspace = work/'workspace'
    subprocess.run(['gcc','-std=c11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'), ROOT/'tests/embed/abi3_workspace.c', *objects,
                    '-Wl,--wrap=malloc,--gc-sections','-o',workspace],check=True)
    subprocess.run([workspace],timeout=30,check=True)
    subprocess.run(['gcc','-std=gnu11','-pthread','-Wall','-Wextra','-Werror',
                    '-I'+str(sdk/'include'),ROOT/'tests/embed/abi3_revoke.c', *objects,
                    '-Wl,--wrap=bc3_revoked,--wrap=clock_gettime,--wrap=bc3_eval_bytes,--wrap=bc3_eval_serial,--gc-sections','-o',revoke],check=True)
    subprocess.run([revoke],timeout=10,check=True)
    deadline = work/'deadline'
    optimized = json.loads((sdk/'receipt.json').read_bytes())['optimized']
    stack_flags = ['-DBC3_OPTIMIZED_BUILD'] if optimized else []
    subprocess.run(['gcc','-std=c11','-pthread','-Wall','-Wextra','-Werror',
                    *stack_flags,'-I'+str(sdk/'include'),'-I'+str(TOOLS),ROOT/'tests/embed/abi3_deadline.c', *objects,
                    '-Wl,--wrap=clock_gettime,--wrap=bc3_bind_serial,--gc-sections','-o',deadline],check=True)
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
        detail=call(*analysis,'--explain','--fuel','1')
        trace=detail.pop('explanation')
        assert detail==call(*analysis,'--fuel','1') and detail['status']=='exceeds'
        assert sum(trace['function_fuel'].values())==maximum
        assert trace['critical_path'][0]==trace['entry_pc'] and trace['unknown_reason'] is None
        assert sum(b['contribution'] for b in trace['blocks'])==maximum
        assert trace['block_count']==len(trace['blocks'])
        if profile!='coupon':
            assert {b['location']['file'] for b in trace['blocks']}=={'app.brc','math.brc'}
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
            cycle=call(sdk/'host.py','analyze','--library',library,candidate,'--explain')['explanation']
            assert cycle['unknown_reason']=='cycle' and cycle['unresolved_pc'] is not None
            assert not cycle['critical_path'] and cycle['function_fuel'] is None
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
