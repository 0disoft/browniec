"""Build and execute the real Engine through the standard Windows build path."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import mkdtemp

ROOT = Path(__file__).resolve().parent.parent
COMPILER = ROOT / 'build/toolchain/fairyc.exe'


def verify():
    assert __debug__ and os.name == 'nt'
    assert not {'CL', '_CL_', 'LINK'}.intersection(key.upper() for key in os.environ)
    pin = json.loads((ROOT / 'toolchain.json').read_bytes())['platforms']['windows/amd64']['sha256']
    assert hashlib.sha256(COMPILER.read_bytes()).hexdigest() == pin
    project = Path(mkdtemp(prefix='windows-engine-build-', dir=ROOT / 'build'))
    for folder in ('src', 'native'):
        shutil.copytree(ROOT / folder, project / folder)
    shutil.copyfile(ROOT / 'fairy.toml', project / 'fairy.toml')
    shutil.copyfile(ROOT / 'tools/windows-engine-build/main.fy', project / 'src/main.fy')
    lookup = (ROOT / 'tests/m2/value_view_lookup.fy').read_bytes()
    declaration = b'@test fn void shutdown_matches_original_for_all_pool_sizes_faults_partial_progress_and_retirement('
    assert lookup.count(declaration) == 1
    (project / 'src/value_view_shutdown_tests.fy').write_bytes(
        lookup.replace(b'module tests::m2::value_view_lookup;', b'module value_view_shutdown_tests;')
        .replace(declaration, declaration.replace(b'@test', b'pub'))
        .replace(b'@test ', b''))

    def write(name, value):
        (project / name).write_text(json.dumps(value) + '\n', encoding='utf-8', newline='\n')

    source = 'native/windows-runtime-engine.c'
    engine_source = project / source
    clock = (ROOT / 'tools/windows-engine-build/test-clock.inc').read_bytes()
    engine_source.write_bytes(clock + engine_source.read_bytes())
    invocation = project / 'src/value_invocation.fy'
    invocation_source = invocation.read_bytes()
    anchor = b'    *result=switch(drained){'
    prepare_anchor = b'        *cleanup_failed=!prepared_cleanup.is_ok;'
    assert invocation_source.count(anchor) == invocation_source.count(prepare_anchor) == 1
    helper = (
        b'\nunsafe extern C fn u32 bc_typed_test_take_cleanup_fault();\n'
        b'fn Result<i64,errors::Error> observe_test_cleanup(Result<i64,errors::Error> drained){\n'
        b'    if(unsafe{bc_typed_test_take_cleanup_fault()}!=0){discard drained;return .err(errors::make(5,0));}\n'
        b'    return drained;\n'
        b'}\n'
    )
    invocation.write_bytes(invocation_source.replace(anchor,
        b'    *result=switch(observe_test_cleanup(drained)){').replace(prepare_anchor,
        b'        *cleanup_failed=!observe_test_cleanup(prepared_cleanup).is_ok;') + helper)

    bindings = re.findall(r'^#define B\d+ fy_private_fn_([0-9a-f]+) /\* (\S+) \*/$',
                          (ROOT / 'native/runtime-engine/application.inc').read_text(encoding='utf-8'), re.MULTILINE)
    assert len(bindings) == len({name for _, name in bindings})
    assert all(bytes.fromhex(encoded).decode('utf-8') == name for encoded, name in bindings)
    manifest = json.loads((ROOT / 'fairy.windows.json').read_bytes())
    assert source in manifest['sources']
    engine_bindings = [name for name in manifest['privateFunctions']
                       if not name.startswith(('worker_scalar_', 'worker_project_'))]
    assert engine_bindings == [name for _, name in bindings] + ['value_invocation::drive_inner']
    write('fairy.windows.json', manifest)

    policy = json.loads((ROOT / 'tools/runtime-policy/reference/policy.output.json').read_bytes())
    capabilities = ['brownie.output.emit']
    entry = {'module': 'app', 'function': 'chosen'}
    write('policy.json', policy)
    write('token-policy.json', {**policy, 'compile': {**policy['compile'], 'tokens': 18}})
    write('type-policy.json', {**policy, 'compile': {**policy['compile'], 'types': 3}})
    write('fuel-policy.json', {**policy, 'compile': {**policy['compile'], 'fuel': 4096}})
    # Leave room for the multiple compound annotations in the depth fixture.
    write('depth-policy.json', {**policy, 'compile': {**policy['compile'], 'depth': 3, 'fuel': 20000000}})
    write('leaf-depth-policy.json', {**policy, 'compile': {**policy['compile'], 'depth': 1}})
    write('register-policy.json', {**policy, 'compile': {**policy['compile'], 'registers_per_function': 1}})
    branch_working = 8 * 2336
    diagnostic_working = 8 * (15008 + 7432) + 3 * branch_working
    for profile, working in [
        ('loop', branch_working + 8 * 272), ('branch', branch_working),
        ('diagnostic', diagnostic_working), ('block', 2 * branch_working),
        ('terminal-loop', diagnostic_working), ('binary', 3 * branch_working),
        ('call-diagnostic', diagnostic_working + 2 * branch_working),
    ]:
        for case, limit in [('exact', working), ('short', working - 1)]:
            compile_policy = {**policy['compile'], 'source_bytes': 256, 'working_bytes': limit}
            if profile == 'call-diagnostic':
                # Leave Fuel for the remaining argument checks in the diagnostic fork.
                compile_policy['fuel'] = 20000000
            write(f'{profile}-working-{case}.json', {
                **policy, 'compile': compile_policy,
            })
    write('run.json', {
        'schema': 'brownie.run/0.3', 'entry': entry, 'requires': capabilities,
        'grants': capabilities, 'limits': policy['run'],
    })
    write('typed-run.json', {
        'schema': 'brownie.run/0.3', 'entry': {'module': 'main', 'function': 'main'},
        'requires': [], 'grants': [],
        'limits': {**policy['run'], 'memory_bytes': 4194304, 'input_bytes': 1,
                   'fuel': 4000000, 'deadline_ms': 750},
    })
    write('project.json', {
        'schema': 'brownie.project/0.3', 'name': 'fixture', 'entry': entry,
        'sources': [{'module': 'app', 'path': 'output.brc'}], 'requires': capabilities,
    })
    (project / 'output.brc').write_bytes(
        b'module app; pub fn i32 chosen(ref u8[] data){output::emit(ref data);return 77;}')

    def run(label, *args, timeout=900):
        result = subprocess.run(args, cwd=project, capture_output=True, timeout=timeout)
        (project / f'{label}.stdout').write_bytes(result.stdout)
        (project / f'{label}.stderr').write_bytes(result.stderr)
        assert result.returncode == 0 and not result.stderr, (args, project, result)

    run('check', COMPILER, 'check')
    for profile, flags in [('development', []), ('release', ['--release'])]:
        run(f'{profile}-build', COMPILER, 'build', '--locked', *flags)
        exe = project / 'build/browniec.exe'
        run(f'{profile}-run', exe, 'policy.json', 'run.json', 'project.json', 'typed-run.json',
            'token-policy.json', 'type-policy.json', 'fuel-policy.json', 'depth-policy.json',
            'leaf-depth-policy.json', 'register-policy.json', 'loop-working-exact.json',
            'loop-working-short.json', 'branch-working-exact.json', 'branch-working-short.json',
            'diagnostic-working-exact.json', 'diagnostic-working-short.json',
            'block-working-exact.json', 'block-working-short.json',
            'terminal-loop-working-exact.json', 'terminal-loop-working-short.json',
            'binary-working-exact.json', 'binary-working-short.json',
            'call-diagnostic-working-exact.json', 'call-diagnostic-working-short.json', timeout=30)
        print(f'PASS {profile}: typed compile token, depth, type and Fuel limits, compile and execution deadlines, Instance preparation, Engine return 77 and sealed bytes A\\0 ({project})', flush=True)


if __name__ == '__main__':
    verify()
