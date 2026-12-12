"""Check the public scalar CLI contract using an already built executable."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import base64
import hashlib
import json
import os
import re
import signal
from pathlib import Path
import shutil
import subprocess
import sys
from time import monotonic, sleep
from tempfile import TemporaryDirectory
import tomllib
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
CONFIGURED = ROOT / 'examples/projects/configured-output'
I64_VECTORS = (-(1 << 63), (1 << 63) - 1, 9007199254740993)


def invoke(exe, args, exit_code, *, cwd=None, input_bytes=None, stdin=None):
    command = [str(exe), *map(str, args)]
    trace = (sys.platform == 'win32' and os.environ.get('BROWNIE_CONTRACT_WORKER_TRACE') == '1'
             and any('isolated' in value for value in command[1:] if value.startswith('--')))
    env = None
    if trace:
        env = os.environ | {'BROWNIE_WORKER_DIAGNOSTICS': '1'}
        if args[0] == 'eval-i64':
            env['BROWNIE_WORKER_STARTUP_TIMING'] = '1'
    try:
        ran = subprocess.run(command, cwd=cwd, input=input_bytes, stdin=stdin, env=env,
                             capture_output=True, timeout=15 if trace else 10)
    except subprocess.TimeoutExpired as error:
        if trace:
            worker_diagnostics(error.stderr or b'', args[0])
        raise
    if trace:
        ran.stderr = worker_diagnostics(ran.stderr, args[0])
    assert ran.returncode == exit_code, (args, exit_code, ran)
    return ran


def worker_diagnostics(stderr, command):
    remaining = []
    for line in stderr.splitlines(keepends=True):
        if line.startswith(b'browniec worker startup '):
            phase = 'lifecycle'
        elif line.startswith(b'browniec worker deadline '):
            match = re.search(rb' stage=(\w+) phase=(-?\d+)', line)
            stage, native = (match[1], int(match[2])) if match else (b'', -1)
            if stage in (b'stage_open', b'launch') or 1 <= native <= 3:
                phase = 'startup'
            elif stage == b'stage_finish' or 8 <= native <= 16:
                phase = 'shutdown'
            elif 4 <= native <= 7:
                phase = 'response'
            else:
                phase = 'unknown'
        else:
            remaining.append(line)
            continue
        print(f'{command} isolated worker [{phase}]: {line.decode("ascii").rstrip()}',
              file=sys.stderr, flush=True)
    return b''.join(remaining)


def check_json(exe, args, exit_code, *, version=1, value=None, profile='brownie.m1-scalar/1',
               input_bytes=None, stdin=None, output_b64=None):
    flag = '--json' if version == 1 else '--json-v2'
    ran = invoke(exe, [*args, flag], exit_code, input_bytes=input_bytes, stdin=stdin)
    assert not ran.stderr and len(ran.stdout.splitlines()) == 1, ran
    assert ran.stdout.endswith(b'\n'), ran
    result = json.loads(ran.stdout)
    error = result.pop('error')
    expected = {
        'schema': f'browniec.result/v{version}',
        'profile': profile,
        'command': args[0],
        'status': 'error' if exit_code else 'checked' if args[0] == 'check' else 'completed',
        'return_i32': value,
    }
    if output_b64 is not None:
        expected['output_b64'] = output_b64
    assert result == expected and type(result['return_i32']) is type(value), (args, result)
    return error


def check_diagnostic(exe, path, code, kind, location, text):
    args = ['check', path]
    ran = invoke(exe, args, code)
    assert not ran.stdout and ran.stderr.splitlines() == [text], (args, ran)
    legacy = check_json(exe, args, code)
    assert legacy == {'kind': kind, 'byte_offset': 0}, legacy
    assert type(legacy['byte_offset']) is int, legacy
    v2 = check_json(exe, args, code, version=2)
    assert v2 == {'kind': kind, 'location': location}, v2
    if 'offset' in location:
        assert type(v2['location']['offset']) is int, v2


def check_scalar_mismatch(exe, args, source, at, related, declaration, actual='u32'):
    def position(offset):
        return {
            'line': source.count(b'\n', 0, offset) + 1,
            'byte_column': offset - source.rfind(b'\n', 0, offset),
        }

    def described(offset):
        point = position(offset)
        return f"byte {offset} (line {point['line']}, byte column {point['byte_column']})"

    ran = invoke(exe, args, 3)
    assert not ran.stdout and ran.stderr.splitlines() == [
        (f'browniec: type at {described(at)}, expected i32, got {actual}, '
         f'{declaration} declared at {described(related)}').encode()
    ], ran
    assert check_json(exe, args, 3) == {'kind': 'type', 'byte_offset': at}
    assert check_json(exe, args, 3, version=2) == {
        'kind': 'type', 'location': {'kind': 'source_byte', 'offset': at, **position(at)},
        'expected_type': 'i32', 'actual_type': actual,
        'related_location': {'kind': 'source_byte', 'offset': related, **position(related)},
    }


def check_argument_types(exe, directory):
    path = directory / 'argument-types.brc'
    declaration = b'module main;\nfn i32 price(i32 cents) { return cents; }\n'
    for command, entry in (('check', b'main()'), ('eval-i32', b'evaluate(i32 ignored)')):
        args = [command, path, *([0] if command == 'eval-i32' else [])]
        body = b'fn i32 ' + entry + ' { let u32 cost = 1; return /* 배송 */ price(cost); }\n'.encode()
        source = declaration + body
        if command == 'eval-i32':
            source = source.replace(b'\n', b'\r\n')
        path.write_bytes(source)
        call = source.index(b'price(cost)')
        formal = source.index(b'cents')
        check_scalar_mismatch(exe, args, source, call, formal, 'parameter')

    source = declaration + b'fn i32 main() { return price(); }\n'
    path.write_bytes(source)
    error = check_json(exe, ['check', path], 3, version=2)
    assert error == {'kind': 'type', 'location': {'kind': 'source_byte', 'offset': source.index(b'price()')}}
    print('PASS: scalar call argument types and declaration in text and JSON v2 with JSON v1 compatibility')


def check_return_types(exe, directory):
    path = directory / 'return-types.brc'
    source = ('module main;\nfn i32 price() { let u32 cost = 1; /* 배송 */ return cost; }\n'
              'fn i32 main() { return price(); }\n').encode()
    path.write_bytes(source)
    for command in ('check', 'run'):
        check_scalar_mismatch(exe, [command, path], source, source.index(b'return cost'),
                              source.index(b'price()'), 'function')
    source = 'module main;\r\nfn i32 evaluate(i32 cents) { /* 배송 */ return cents < 30000; }\r\n'.encode()
    path.write_bytes(source)
    check_scalar_mismatch(exe, ['eval-i32', path, 0], source, source.index(b'return cents'),
                          source.index(b'evaluate'), 'function', actual='bool')
    print('PASS: scalar return types and function declaration in text and JSON v2 with JSON v1 compatibility')


def check_initializer_types(exe, directory):
    path = directory / 'initializer-types.brc'
    source = ('module main;\nfn i32 main() { let u32 cost = 1; '
              'let /* 배송 */ i32 fee = cost; return fee; }\n').encode()
    path.write_bytes(source)
    for command in ('check', 'run'):
        check_scalar_mismatch(exe, [command, path], source, source.index(b'fee'),
                              source.index(b'i32 fee'), 'local type')
    source = ('module main;\r\nfn i32 evaluate(i32 cents) { '
              'var /* 배송 */ i32 fee = cents < 30000; return fee; }\r\n').encode()
    path.write_bytes(source)
    check_scalar_mismatch(exe, ['eval-i32', path, 0], source, source.index(b'fee'),
                          source.index(b'i32 fee'), 'local type', actual='bool')
    print('PASS: scalar initializer types and local type annotation with JSON v1 compatibility')


def check_output_table(exe, identity, host_check, host_run, project_host_check, project_host_run,
                       adapter):
    subprocess.run([sys.executable, '-B', str(ROOT / 'tools/sync-cli-output.py'), '--check'],
                   check=True, timeout=10)
    answer = ROOT / 'examples/answer.brc'
    project = ROOT / 'examples/projects/hello/project.json'
    shipping = ROOT / 'examples/shipping-fee.brc'
    sources = {'check': [answer], 'run': [answer], 'eval-i32': [identity, 41],
               'test-i32': [shipping, shipping.with_suffix('.csv')],
               'catalog-diff': [host_check[3], host_check[3], '--deny-new-write']}
    tokens = {'--version': b'Brownie C experimental:', 'check': b'checked',
              'run': b'return_i32=77', 'eval-i32': b'return_i32=41',
              'test-i32': b'test-i32: 2 cases passed',
              'catalog-diff': b'no new write declarations',
              'inspect': b'Brownie C private IR diagnostics;'}
    rows = json.loads((ROOT / 'docs-site/cli-output.json').read_bytes())
    for row in rows:
        command = row['command']
        adapter_row = '--host-adapter' in row['arguments']
        if command == 'catalog-diff' and row['arguments'] == 'OLD NEW':
            args = [host_check[3], host_check[3]]
        elif command == 'inspect':
            args = [answer, row['arguments'].split()[-1]]
        elif adapter_row:
            if adapter is None:
                continue
            request = project_host_check if row['arguments'].startswith('--project ') else host_check
            args = [*request[1:], '--host-adapter', '0', 'v1', adapter]
        elif row['arguments'].startswith('--project FILE --catalog'):
            args = (project_host_run if command == 'run' else project_host_check)[1:]
        elif '--host-replies' in row['arguments']:
            args = host_run[1:]
        elif '--catalog' in row['arguments']:
            args = host_check[1:]
        elif '--policy' in row['arguments']:
            args = configured_arguments(CONFIGURED)[1:]
            if '--effective-config' in row['arguments']:
                args.append('--effective-config')
            if '--isolated' in row['arguments'] and command == 'run':
                args.extend(['--input', answer])
        elif '--isolated' in row['arguments']:
            args = ['--project', project] if row['arguments'].startswith('--project ') else sources[command]
        elif row['arguments'].startswith('--project '):
            args = ['--project', project]
            if '--source-manifest' in row['arguments']:
                args.append('--source-manifest')
        else:
            args = sources.get(command, [])
        if '--isolated' in row['arguments']:
            args = [*args, '--isolated']
        for mode in row['formats']:
            option = mode['option']
            fixture_environment = {'BC_ENGINE_ADAPTER_FIXTURE': 'g'} if adapter_row else {}
            with patch.dict(os.environ, fixture_environment):
                ran = invoke(exe, [command, *args, *([option] if option else [])], 0)
            written = getattr(ran, mode['channel'])
            other = ran.stderr if mode['channel'] == 'stdout' else ran.stdout
            assert written and not other, (row, mode, ran)
            schema = mode['schema']
            if schema is None:
                legacy_project = command == 'run' and args[0] == '--project' and '--catalog' not in args
                expected = b'return_i32=42' if legacy_project else tokens[command]
                assert written.startswith(expected), (row, mode, ran)
            else:
                assert len(written.splitlines()) == 1 and written.endswith(b'\n'), ran
                obj = json.loads(written)
                assert type(obj) is dict and obj['schema'] == schema, (mode, obj)
                if command != '--version':
                    assert obj['command'] == command, obj
    print('PASS: documented CLI channels and schemas match native output')
    if adapter is None:
        print('SKIP: documented process-adapter output requires --adapter-exe')


def make_host_check(folder):
    source = folder / 'host-check.brc'
    source.write_bytes(b'module main; import host::example as api; '
                       b'fn i32 main(){return api::check(41)+35;}')
    policy = folder / 'host-policy.json'
    run = folder / 'host-run.json'
    catalog = folder / 'host-catalog.json'
    capability = 'host.example.check'
    ceiling = json.loads((CONFIGURED / 'policy.json').read_bytes())
    ceiling['capabilities'] = [capability]
    config = {'schema': 'brownie.run/0.3', 'entry': {'module': 'main', 'function': 'main'},
              'requires': [capability], 'grants': [capability], 'limits': ceiling['run']}
    imports = {'schema': 'brownie.catalog/1', 'imports': [
        {'id': 0, 'module': 'host::example', 'symbol': 'check', 'parameters': ['i32'],
         'result': 'Result<i32,u32>', 'effect': 'read', 'capability': capability,
         'adapter_revision': 'v1'},
    ]}
    for path, data in ((policy, ceiling), (run, config), (catalog, imports)):
        path.write_text(json.dumps(data), encoding='utf-8')
    return ['check', source, '--catalog', catalog, '--policy', policy, '--run', run]


def make_host_run(check_args, path):
    entries = json.loads(check_args[3].read_bytes())['imports']

    def size(value):
        return value.to_bytes(4, 'little')

    def string(value):
        raw = value.encode('ascii')
        return size(len(raw)) + raw

    canonical = bytearray(b'BRC-CATALOG-1\n' + size(len(entries)))
    for entry in entries:
        canonical.extend(size(entry['id']))
        for field in ('module', 'symbol', 'result', 'effect', 'capability', 'adapter_revision'):
            canonical.extend(string(entry[field]))
        canonical.extend(size(len(entry['parameters'])))
        canonical.extend(b''.join(map(string, entry['parameters'])))
    row = {'import_id': 0, 'request_hex': '0100030000000400000029000000',
           'kind': 0, 'reply_hex': '03000000040000002a000000'}
    table = {'schema': 'brownie.host-replies/1',
             'catalog_sha256': hashlib.sha256(canonical).hexdigest(), 'replies': [row]}
    path.write_text(json.dumps(table), encoding='utf-8')
    return ['run', *check_args[1:], '--host-replies', path]


def check_host_reply_catalog_hash(exe, args, response):
    original = response.read_bytes()
    table = json.loads(original)
    digest = table['catalog_sha256'].encode('ascii')
    fixture = json.dumps(table, indent=2).encode('utf-8')
    begin = fixture.index(digest)

    def different_digit(index):
        return ord('1') if digest[index] == ord('0') else ord('0')

    variants = [
        ('wrong first word', {0: different_digit(0)}, 0),
        ('wrong final word', {63: different_digit(63)}, 0),
        ('invalid final digit', {63: ord('G')}, 63),
        ('earlier mismatch', {0: different_digit(0), 63: ord('G')}, 0),
        ('invalid digit within a mismatched word', {56: different_digit(56), 63: ord('G')}, 63),
        ('first invalid digit', {9: ord('F'), 63: ord('G')}, 9),
    ]
    try:
        response.write_bytes(fixture)
        assert check_json(exe, args, 0, version=2, value=77) is None
        for name, changes, offset in variants:
            malformed = bytearray(fixture)
            for index, byte in changes.items():
                malformed[begin + index] = byte
            response.write_bytes(malformed)
            at = begin + offset
            v1 = check_json(exe, args, 2)
            v2 = check_json(exe, args, 2, version=2)
            assert v1 == {'kind': 'usage', 'byte_offset': at}, (name, v1)
            assert v2 == {'kind': 'usage', 'location': {'kind': 'source_byte', 'offset': at}}, (name, v2)
    finally:
        response.write_bytes(original)


def check_host_run(exe, check_args, args):
    source, run, response = args[1], args[7], args[9]
    for version in (1, 2):
        assert check_json(exe, args, 0, version=version, value=77) is None
    check_host_reply_catalog_hash(exe, args, response)
    for invalid in ([*args, '--fuel', 256], [*args, '--stdin'],
                    [*args, '--host-replies', response], args[:-2],
                    [*check_args, '--host-replies', response]):
        invoke(exe, invalid, 2)

    config = json.loads(run.read_bytes())
    run.write_text(json.dumps(config | {'requires': []}), encoding='utf-8')
    assert check_json(exe, args, 4, version=2)['kind'] == 'unavailable'
    run.write_text(json.dumps(config), encoding='utf-8')

    table = json.loads(response.read_bytes())
    row = table['replies'][0]
    for bad in (table | {'catalog_sha256': '0' * 64},
                table | {'replies': [row, row]},
                table | {'replies': [row | {'request_hex': '0aXz'}]},
                table | {'replies': [row | {'request_hex': '00'}]},
                table | {'replies': [row | {'import_id': 1}]},
                table | {'replies': [row | {'kind': 1}]},
                table | {'replies': [row | {'reply_hex': row['reply_hex'] + '00'}]}):
        response.write_text(json.dumps(bad), encoding='utf-8')
        assert check_json(exe, args, 2, version=2)['kind'] == 'usage'
    serialized = json.dumps(table)
    for bad in (serialized + ' {}', serialized[:-1] + ', "replies": []}'):
        response.write_text(bad, encoding='utf-8')
        assert check_json(exe, args, 2, version=2)['kind'] == 'usage'

    for entries in ([], [row | {'request_hex': '0100030000000400000028000000'}],
                    [row | {'kind': 2, 'reply_hex': ''}]):
        response.write_text(json.dumps(table | {'replies': entries}), encoding='utf-8')
        assert check_json(exe, args, 4, version=2)['kind'] == 'unavailable'

    original = source.read_bytes()
    response.write_text(json.dumps(table | {'replies': [
        row | {'kind': 1, 'reply_hex': '0500000004000000ffffffff'}]}), encoding='utf-8')
    assert check_json(exe, args, 4, version=2) == {
        'kind': 'unavailable', 'location': {'kind': 'none'},
    }
    source.write_bytes(b'module main; fn i32 main(){return switch(host::example::check(41)){'
                       b'case .ok(n): { n } case .err(_): { -7 } };}')
    assert check_json(exe, args, 0, version=2, value=-7) is None
    source.write_bytes(original)
    response.write_text(serialized, encoding='utf-8')

    run.write_text(json.dumps(config | {'limits': config['limits'] | {'fuel': 1}}), encoding='utf-8')
    assert check_json(exe, args, 5, version=2)['kind'] == 'fuel'
    run.write_text(json.dumps(config), encoding='utf-8')
    print('PASS: configured host run, typed Result arms, exact matching, fail-closed replies and Fuel')


def make_host_project(folder, *, bounded_transport=False):
    folder.mkdir()
    base = make_host_check(folder)
    app = folder / 'app.brc'
    helper = folder / 'helper.brc'
    project = folder / 'project.json'
    app.write_bytes(b'module app; import helpers as service; pub fn i32 start(){return service::calculate()+35;}')
    helper.write_bytes(b'module helpers; import host::example as service; pub fn i32 calculate(){return service::check(41);}')
    run = base[7]
    config = json.loads(run.read_bytes())
    config['entry'] = {'module': 'app', 'function': 'start'}
    if bounded_transport:
        # The broker reserves worst-case wire bytes for all admitted calls.
        config['limits'].update(host_calls=1, host_request_bytes=14, host_response_bytes=12)
    run.write_text(json.dumps(config), encoding='utf-8')
    project.write_text(json.dumps({
        'schema': 'brownie.project/0.3', 'name': 'host-project', 'entry': config['entry'],
        'sources': [{'module': 'app', 'path': app.name}, {'module': 'helpers', 'path': helper.name}],
        'requires': config['requires'],
    }), encoding='utf-8')
    run_args = make_host_run(base, folder / 'replies.json')
    return ['check', '--project', project, *base[2:]], ['run', '--project', project, *run_args[2:]]


def check_process_adapter(exe, adapter, folder):
    check_args = make_host_check(folder)
    args = ['run', *check_args[1:], '--host-adapter', '0', 'v1', adapter]
    _, project_run = make_host_project(folder / 'adapter-project', bounded_transport=True)
    project_policy = project_run[project_run.index('--policy') + 1]
    policy = json.loads(project_policy.read_bytes())
    # This fixture tests registration. A real cold AppContainer launch took over five seconds.
    policy['worker']['startup_ms'] = 8000
    project_policy.write_text(json.dumps(policy), encoding='utf-8')
    project_args = [*project_run[:-2], *args[-4:]]
    isolated_args = [*project_args, '--isolated']
    assert b'--host-adapter ID REVISION EXE' in invoke(exe, ['--help'], 0).stdout
    with patch.dict(os.environ, {'BC_ENGINE_ADAPTER_FIXTURE': 'g'}):
        for version in (1, 2):
            assert check_json(exe, args, 0, version=version, value=77) is None
        assert check_json(exe, project_args, 0, version=2, value=77) is None
        assert check_json(exe, isolated_args, 0, version=2, value=77,
                          profile='brownie.m2-reference/1') is None
        bad_revision = [*project_args[:-2], 'v2', adapter, '--isolated']
        assert check_json(exe, bad_revision, 4, version=2)['kind'] == 'unavailable'
        for invalid in ([*args, '--host-replies', folder/'missing.json'], args[:-1],
                        [*check_args, *args[-4:]], [*args[:-3], '-1', 'v1', adapter]):
            invoke(exe, invalid, 2)
        for denied in ([*args[:-3], '1', 'v1', adapter], [*args[:-2], 'v2', adapter],
                       [*args[:-1], adapter.name]):
            assert check_json(exe, denied, 4, version=2)['kind'] == 'unavailable'
        run = check_args[7]
        original = json.loads(run.read_bytes())
        run.write_text(json.dumps(original | {'grants': []}), encoding='utf-8')
        assert check_json(exe, args, 4, version=2)['kind'] == 'unavailable'
        run.write_text(json.dumps(original), encoding='utf-8')
    with patch.dict(os.environ, {'BC_ENGINE_ADAPTER_FIXTURE': 'x'}):
        assert check_json(exe, args, 4, version=2)['kind'] == 'unavailable'
    with patch.dict(os.environ, {'BC_ENGINE_ADAPTER_FIXTURE': 'b'}):
        for route in (args, project_args, isolated_args):
            assert check_json(exe, route, 4, version=2)['kind'] == 'unavailable'
    with patch.dict(os.environ, {'BC_ENGINE_ADAPTER_FIXTURE': 's'}):
        run.write_text(json.dumps(original | {'limits': original['limits'] | {'deadline_ms': 150}}),
                       encoding='utf-8')
        assert check_json(exe, args, 5, version=2)['kind'] == 'deadline'
    print('PASS: Windows process adapters for source and both project routes, revision, authority, reply binding and expiry')
    check_multiple_process_adapters(exe, adapter, folder / 'multiple')


def check_multiple_process_adapters(exe, fixture, folder):
    windows = os.name == 'nt'
    check, _ = make_host_project(folder, bounded_transport=True)
    manifest, catalog, policy, run_config = (check[index] for index in (2, 4, 6, 8))
    imports = json.loads(catalog.read_bytes())
    imports['imports'].append(imports['imports'][0] | {
        'id': 1, 'symbol': 'other', 'capability': 'host.example.other', 'adapter_revision': 'v2',
    })
    catalog.write_text(json.dumps(imports), encoding='utf-8')
    project = json.loads(manifest.read_bytes())
    ceiling = json.loads(policy.read_bytes())
    config = json.loads(run_config.read_bytes())
    capabilities = [*config['requires'], 'host.example.other', 'brownie.output.emit']
    project['requires'] = capabilities
    ceiling['capabilities'] = capabilities
    ceiling['worker'].update(startup_ms=8000, session_ms=12000)
    config.update(requires=capabilities, grants=capabilities)
    config['limits'].update(host_calls=3, deadline_ms=5000, output_bytes=64)
    ceiling['run']['deadline_ms'] = 10000
    manifest.write_text(json.dumps(project), encoding='utf-8')
    policy.write_text(json.dumps(ceiling), encoding='utf-8')
    (folder / 'app.brc').write_bytes(
        b'module app; import helpers as h; pub fn i32 start(ref u8[] data){'
        b'output::emit(ref data); let i32 a=h::calculate(); let i32 b=h::other();'
        b'let i32 c=h::calculate(); return a+b+c;}'
    )
    (folder / 'helper.brc').write_bytes(
        b'module helpers; import host::example as api; pub fn i32 calculate(){return api::check(41);}'
        b'pub fn i32 other(){return api::other(41);}'
    )
    paths = [folder / f'adapter {i}{".exe" if windows else ""}' for i in range(2)]
    for path in paths:
        shutil.copy2(fixture, path)
    first, second = (['--host-adapter', str(i), revision, path]
                     for i, (revision, path) in enumerate(zip(('v1', 'v2'), paths)))
    payload = folder / 'payload.bin'
    payload.write_bytes(b'ok')
    isolated = ['run', *check[1:], '--isolated']
    base = [*isolated, '--stdin']
    args = [*base, *first, '--json-v2', *second]
    destination = folder / 'output.bin'
    log = folder / 'launches'
    output = ['--output', destination]

    def write_config(data):
        run_config.write_text(json.dumps(data), encoding='utf-8')

    def launches():
        return [tuple(map(int, row.split())) for row in log.read_text(encoding='ascii').splitlines()]

    def expect_reaped(routes):
        entries = launches()
        assert [route for route, _ in entries] == routes, entries
        if entries:
            active = set(windows_children(None)) if windows else None
            for _, pid in entries:
                assert (pid not in active if windows else not Path(f'/proc/{pid}').exists()), entries

    def run(arguments, code, launched, *, kind=None, mode='binding'):
        log.write_text('', encoding='ascii')
        env = {'BC_ADAPTER_MULTI_LOG': str(log),
               'BC_ENGINE_ADAPTER_FIXTURE': {'binding': 'b', 'success': 'g', 'slow': 's'}[mode],
               'BC_ADAPTER_TEST_MODE': mode}
        with patch.dict(os.environ, env):
            result = invoke(exe, arguments, code, input_bytes=b'ok' if '--stdin' in arguments else None)
        assert not result.stderr, result
        row = json.loads(result.stdout)
        version = 1 if '--json' in arguments else 2
        assert row['schema'] == f'browniec.result/v{version}' and row['command'] == 'run', row
        assert row['status'] == ('error' if code else 'completed'), row
        assert row['return_i32'] == (167 if code == 0 else None), row
        assert (row['error']['kind'] if row['error'] else None) == kind, row
        expect_reaped(launched)
        if code:
            assert not destination.exists() and 'output_b64' not in row, row
        return row

    write_config(config)
    success = run(args, 0, [0, 1, 0], mode='success')
    assert success['output_b64'] == 'b2s='
    run([*base, *second, '--json', *first, *output], 0, [0, 1, 0], mode='success')
    assert destination.read_bytes() == b'ok'
    destination.unlink()
    extra_imports = [imports['imports'][0] | {'id': i, 'symbol': f'unused{i:02d}'} for i in range(2, 64)]
    catalog.write_text(json.dumps({'schema': imports['schema'], 'imports': [*imports['imports'], *extra_imports]}),
                       encoding='utf-8')
    extra_routes = [value for i in range(2, 64) for value in ('--host-adapter', str(i), 'v1', paths[0])]
    run([*args, *extra_routes], 0, [0, 1, 0], mode='success')
    catalog.write_text(json.dumps(imports), encoding='utf-8')
    run([*args, *output], 4, [0, 1], kind='unavailable')
    run([*base, *first, '--json-v2', *output], 4, [0], kind='unavailable', mode='success')
    for invalid in (first, [*second[:2], 'v1', paths[1]], [*second[:1], '63', 'v2', paths[1]],
                    [*second[:-1], paths[1].name]):
        run([*base, *first, '--json-v2', *invalid], 4, [], kind='unavailable')
    run([*args, '--host-replies', folder / 'unused.json'], 2 if windows else 4, [],
        kind='usage' if windows else 'unavailable')
    trusted = ['run', *check[1:], *first, '--json-v2', *second]
    run(trusted, 2, [], kind='usage')
    preflight = ['inspect', '--route', '--', *base, '--json-v2', *(first * 64)]
    preview = invoke(exe, preflight, 0)
    assert not preview.stderr and json.loads(preview.stdout)['route'] == 'brokered-project', preview
    crowded = [*base, '--json-v2', *(first * 65)]
    run(crowded, 2, [], kind='usage')
    write_config(config | {'grants': [cap for cap in capabilities if cap != 'host.example.other']})
    run(args, 4, [], kind='unavailable')
    write_config(config | {'limits': config['limits'] | {'host_calls': 2}})
    run([*args, *output], 5, [0, 1], kind='allocation', mode='success')

    # Both brokers reserve the aggregate cost of all calls before launch,
    # with the full BCA1 request and reply allowances on top of worker framing.
    # The two limits use equal-length decimal fields in the packed request.
    for calls, code in ((252, 0), (253, 4)):
        write_config(config | {'limits': config['limits'] | {
            'host_calls': calls, 'host_request_bytes': 4096, 'host_response_bytes': 4096,
        }})
        run(args, code, [0, 1, 0] if not code else [],
            kind='unavailable' if code else None, mode='success')

    write_config(config | {'limits': config['limits'] | {'deadline_ms': 750}})
    run([*args, *output], 5, [0, 1], kind='deadline', mode='slow')
    write_config(config)
    log.write_text('', encoding='ascii')
    if windows:
        with patch.dict(os.environ, {'BC_ADAPTER_MULTI_LOG': str(log)}):
            check_console_cancellation(exe, [*isolated, *first, *second, '--input', payload, *output],
                                       folder / 'ready', destination)
    else:
        env = os.environ | {'BC_ADAPTER_MULTI_LOG': str(log), 'BC_ADAPTER_TEST_MODE': 'cancel'}
        command = [*isolated, *first, *second, '--input', payload, '--json-v2', *output]
        with subprocess.Popen([str(exe), *map(str, command)], env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as parent:
            try:
                deadline = monotonic() + 4
                while len(launches()) < 2 and parent.poll() is None and monotonic() < deadline:
                    sleep(0.01)
                assert len(launches()) == 2, launches()
                parent.send_signal(signal.SIGINT)
                out, err = parent.communicate(timeout=5)
                assert parent.returncode == 5 and not err and json.loads(out)['error']['kind'] == 'cancelled', (out, err)
            finally:
                if parent.poll() is None:
                    parent.kill()
    expect_reaped([0, 1])
    assert not destination.exists()
    print('PASS: isolated multi-adapter selection, registration, shared wire limit, expiry, cancellation and reap')


def check_host_project(exe, check_args, run_args):
    help_text = invoke(exe, ['--help'], 0)
    assert not help_text.stderr
    usage = help_text.stdout.splitlines()
    flags = b' --catalog FILE --policy FILE --run FILE'
    formats = b' [--json|--json-v2]'
    assert b'browniec check --project FILE' + flags + formats in usage
    assert (b'browniec run --project FILE' + flags + b' --host-replies FILE [--input FILE|--stdin] [--output FILE|--output-text FILE]'
            + formats in usage)
    project = check_args[2]
    helper = project.parent / 'helper.brc'
    run_file = check_args[8]
    assert check_json(exe, check_args, 0, version=2) is None
    assert check_json(exe, run_args, 0, version=2, value=77) is None
    policy_file = check_args[6]
    original_policy = policy_file.read_bytes()
    policy = json.loads(original_policy)
    try:
        # Two Fuel cover the app match and the first candidate for helper.brc.
        for limit, expected_path in (({'fuel': 2}, helper.name), ({'functions': 1}, None)):
            policy_file.write_text(json.dumps(policy | {'compile': policy['compile'] | limit}),
                                   encoding='utf-8')
            for args in (check_args, run_args):
                error = check_json(exe, args, 3, version=2)
                assert error['kind'] == 'compile_limit', error
                if expected_path:
                    assert error['location']['path'] == expected_path, error
                    assert error['location']['source_index'] == 1, error
                else:
                    assert error['location'] == {'kind': 'none'}, error
    finally:
        policy_file.write_bytes(original_policy)
    config = json.loads(run_file.read_bytes())
    for change in ({'requires': []}, {'entry': {'module': 'app', 'function': 'wrong'}}):
        run_file.write_text(json.dumps(config | change), encoding='utf-8')
        assert check_json(exe, check_args, 4, version=2)['kind'] == 'unavailable'
    run_file.write_text(json.dumps(config), encoding='utf-8')

    original = helper.read_bytes()
    absolute = b'module helpers; pub fn i32 calculate(){return host /* scope */ :: example::check(41);}'
    helper.write_bytes(absolute)
    assert check_json(exe, run_args, 0, version=2, value=77) is None
    helper.write_bytes(original.replace(b'host::example', b'host::unknown'))
    error = check_json(exe, check_args, 3, version=2)
    assert error['kind'] == 'type' and error['location']['path'] == 'helper.brc', error
    assert error['location']['source_index'] == 1, error
    helper.write_bytes(original.replace(b'check(41)', b'check(true)'))
    error = check_json(exe, check_args, 3, version=2)
    assert error['kind'] == 'type' and error['location']['path'] == 'helper.brc', error
    helper.write_bytes(original.replace(b'pub fn', b'fn'))
    assert check_json(exe, check_args, 3, version=2)['kind'] == 'type'
    helper.write_bytes(original)

    overflowing = original.replace(b'return service::check(41);',
                                   b'\n    return service::check(41) + 2147483647;\n')
    offset = overflowing.index(b'+')
    helper.write_bytes(overflowing)
    check_located_result(exe, run_args, 5, 'overflow', 1, helper.name, overflowing, offset, offset + 1)
    helper.write_bytes(original)

    manifest = json.loads(project.read_bytes())
    project.write_text(json.dumps(manifest | {'requires': []}), encoding='utf-8')
    helper.unlink()
    assert check_json(exe, check_args, 4, version=2)['kind'] == 'unavailable'
    project.write_text(json.dumps(manifest), encoding='utf-8')
    assert check_json(exe, check_args, 7, version=2)['kind'] == 'input_io'
    helper.write_bytes(original)
    print('PASS: catalog-backed project calls, compile Fuel and function limits, locations, and authority-before-file-read')


def check_host_project_input(exe, check_args, run_args):
    project = check_args[2]
    source = project.parent / 'app.brc'
    catalog = check_args[4]
    run = check_args[8]
    replies = run_args[-1]
    payload = project.parent / 'input.bin'
    original_run = json.loads(run.read_bytes())
    imports = json.loads(catalog.read_bytes())
    imports['imports'][0]['parameters'] = ['ref u8[]']
    (project.parent / 'helper.brc').write_bytes(b'module helpers; pub fn i32 calculate(){return 35;}')
    catalog.write_text(json.dumps(imports), encoding='utf-8')
    make_host_run(check_args[1:], replies)
    table = json.loads(replies.read_bytes())
    row = table['replies'][0]

    def request(data, result):
        return row | {
            'request_hex': (b'\x01\x00\x07\x00\x00\x00' + len(data).to_bytes(4, 'little') + data).hex(),
            'reply_hex': (b'\x03\x00\x00\x00\x04\x00\x00\x00' + result.to_bytes(4, 'little')).hex(),
        }

    message = b'A\x00\xff'
    payload.write_bytes(message)
    replies.write_text(json.dumps(table | {'replies': [request(message, 42), request(b'', 7)]}),
                       encoding='utf-8')
    source.write_bytes(b'module app; import host::example as service; '
                       b'pub fn i32 start(ref u8[] data){return service::check(ref data)+35;}')
    assert check_json(exe, check_args, 0, version=2) is None
    assert check_json(exe, [*run_args, '--input', payload], 0, version=2, value=77) is None
    assert check_json(exe, [*run_args, '--stdin'], 0, value=77, input_bytes=message) is None
    assert check_json(exe, run_args, 0, version=2, value=42) is None
    assert check_json(exe, [*run_args, '--stdin'], 4, version=2, input_bytes=b'B\x00\xff')['kind'] == 'unavailable'
    error = check_json(exe, [*run_args, '--input', project.parent / 'missing.bin'], 7, version=2)
    assert error['kind'] == 'input_io', error
    run.write_text(json.dumps(original_run | {'limits': original_run['limits'] | {'input_bytes': 2}}),
                   encoding='utf-8')
    assert check_json(exe, [*run_args, '--input', payload], 5, version=2)['kind'] == 'input_limit'
    run.write_text(json.dumps(original_run), encoding='utf-8')

    source.write_bytes(b'module app; pub fn i32 start(){return 77;}')
    assert check_json(exe, [*run_args, '--stdin'], 2, input_bytes=b'')['kind'] == 'usage'
    for signature in (b'ref mut u8[]', b'ref i32[]', b'i32'):
        source.write_bytes(b'module app; pub fn i32 start(' + signature + b' data){return 77;}')
        error = check_json(exe, check_args, 3, version=2)
        assert error['kind'] == 'type' and error['location']['path'] == 'app.brc', error
    print('PASS: project guest bytes reach catalog-bound requests from files, stdin and empty input')


def check_catalog_hash(exe, folder):
    reference = ROOT / 'tools/host-catalog/reference'
    fixture = reference / 'host-catalog.example.json'
    vector = json.loads((reference / 'catalog-vector.json').read_bytes())
    expected = vector['sha256'].encode() + b'\n'
    assert b'browniec catalog-hash FILE' in invoke(exe, ['--help'], 0).stdout

    def digest(path):
        result = invoke(exe, ['catalog-hash', path], 0)
        assert not result.stderr and re.fullmatch(rb'[0-9a-f]{64}\n', result.stdout), result
        return result.stdout

    assert digest(fixture) == expected
    original = json.loads(fixture.read_bytes())
    modified = folder / 'catalog-hash.json'
    modified.write_text(json.dumps(original, indent=4, sort_keys=True), encoding='utf-8')
    assert digest(modified) == expected

    entry = original['imports'][0]
    for changes in ({'parameters': ['i64', *entry['parameters'][1:]]}, {'adapter_revision': '2'}):
        modified.write_text(json.dumps(original | {'imports': [entry | changes]}), encoding='utf-8')
        assert digest(modified) != expected

    modified.write_bytes(b'module main; fn i32 main(){return 42;}')
    missing = folder / 'absent-catalog.json'
    for args, code, label in (
        (['catalog-hash', modified], 2, b'usage'),
        (['catalog-hash', missing], 7, b'input_io'),
        (['catalog-hash'], 2, b'usage'),
        (['catalog-hash', fixture, '--host-adapter', '0', '1', missing], 2, b'usage'),
    ):
        result = invoke(exe, args, code)
        assert not result.stdout and label in result.stderr, result
    print('PASS: catalog-hash canonical vector, JSON normalization, changes in signature and revision, and failure exits')


def check_catalog_diff(exe, catalog, folder):
    original = json.loads(catalog.read_bytes())
    read = original['imports'][0]
    old = folder / 'catalog-old.json'
    new = folder / 'catalog-new.json'
    args = ['catalog-diff', old, new, '--deny-new-write']
    clear = b'no new write declarations\n'
    finding = b'host::example::check\n'

    def write(path, entries):
        imports = [dict(entry, id=index) for index, entry in enumerate(entries)]
        path.write_text(json.dumps(dict(original, imports=imports)), encoding='utf-8')

    def expect(code, stdout):
        ran = invoke(exe, args, code)
        assert ran.stdout == stdout and not ran.stderr, ran

    write(old, [read])
    new.write_text(json.dumps(original, indent=4).replace('"check"', r'"\u0063heck"'), encoding='utf-8')
    expect(0, clear)
    write(new, [dict(read, effect='write')])
    expect(4, finding)
    write(old, [])
    expect(4, finding)

    writer = dict(read, effect='write')
    earlier = dict(read, module='host::example0', symbol='added')
    write(old, [writer])
    write(new, [earlier, writer])
    expect(0, clear)
    write(old, [])
    write(new, [dict(earlier, effect='write'), writer])
    expect(4, b'host::example0::added\n' + finding)
    write(new, [read])
    expect(0, clear)

    new.write_bytes(b'{}')
    invalid = invoke(exe, args, 2)
    assert not invalid.stdout and b'usage' in invalid.stderr, invalid
    new.unlink()
    missing = invoke(exe, args, 7)
    assert not missing.stdout and b'input_io' in missing.stderr, missing
    for bad in (args[:-1], [*args, '--json']):
        invalid = invoke(exe, bad, 2)
        assert not invalid.stdout and b'usage' in invalid.stderr, invalid
    print('PASS: catalog write changes by decoded name, stable across reassigned IDs')

    def declaration(entry):
        return {k: v for k, v in entry.items() if k not in ('module', 'symbol')}

    def review():
        result = invoke(exe, [*args[:-1], '--json'], 0)
        assert not result.stderr and result.stdout.count(b'\n') == 1 and result.stdout.endswith(b'\n'), result
        report = json.loads(result.stdout)
        assert report['schema'] == 'browniec.catalog-diff/v1' and report['command'] == 'catalog-diff', report
        for label, path in (('old', old), ('new', new)):
            digest = invoke(exe, ['catalog-hash', path], 0).stdout.decode().strip()
            assert report[label + '_sha256'] == digest, report
        names = [row['name'] for row in report['changes']]
        assert names == sorted(set(names)), names
        writes = [row['name'] for row in report['changes'] if row['new_write']]
        assert report['new_write_count'] == len(writes), report
        expect(4 if writes else 0, ''.join(name + '\n' for name in writes).encode() if writes else clear)
        return report

    write(old, [read])
    new.write_text(json.dumps(original, indent=2, sort_keys=True).replace('"check"', r'"\u0063heck"'), encoding='utf-8')
    same = review()
    assert same['old_sha256'] == same['new_sha256'] and same['changes'] == []
    write(new, [earlier, read])
    assert review()['changes'] == [dict(name='host::example0::added', reasons=['added'], new_write=False,
                                       before=None, after=declaration(earlier))]
    updated = dict(writer, capability='host.example.update', parameters=['u8', 'ref u8[]'],
                   result='Result<u32,u32>', adapter_revision='v2')
    write(new, [updated])
    fields = ['effect', 'capability', 'parameters', 'result', 'adapter_revision']
    assert review()['changes'] == [dict(name='host::example::check', reasons=fields, new_write=True,
                                       before=declaration(read), after=declaration(updated))]
    write(old, [writer])
    for field in fields:
        changed = dict(writer, **{field: read[field] if field == 'effect' else updated[field]})
        write(new, [changed])
        assert review()['changes'] == [dict(name='host::example::check', reasons=[field], new_write=False,
                                           before=declaration(writer), after=declaration(changed))]
    write(old, [updated])
    write(new, [dict(updated, parameters=list(reversed(updated['parameters'])))])
    assert review()['changes'][0]['reasons'] == ['parameters']
    write(new, [dict(earlier, effect='write')])
    assert [r['reasons'] for r in review()['changes']] == [['added'], ['removed']]
    write(old, [dict(read, symbol=f'a{i:02d}') for i in range(64)])
    write(new, [dict(writer, symbol=f'b{i:02d}') for i in range(64)])
    full = review()
    assert len(full['changes']) == 128 and full['new_write_count'] == 64
    new.write_bytes(b'{}')
    assert not invoke(exe, [*args[:-1], '--json'], 2).stdout
    new.unlink()
    assert not invoke(exe, [*args[:-1], '--json'], 7).stdout

    # Even a revision-only edit invalidates a previously bound reply fixture.
    fixture_dir = folder / 'catalog-review'
    fixture_dir.mkdir()
    check = make_host_check(fixture_dir)
    replies = fixture_dir / 'replies.json'
    run = make_host_run(check, replies)
    example = ROOT / 'examples/catalog-review'
    shutil.copyfile(example / 'before.json', old)
    shutil.copyfile(example / 'after.json', new)
    report = review()
    assert [r['reasons'] for r in report['changes']] == [['adapter_revision']], report
    assert json.loads(replies.read_bytes())['catalog_sha256'] == report['old_sha256']
    run[3] = new
    assert check_json(exe, run, 2, version=2)['kind'] == 'usage'
    typed = example / 'typed-replies.json'
    replies.write_bytes(invoke(exe, ['host-fixture', new, typed], 0).stdout)
    assert json.loads(replies.read_bytes())['catalog_sha256'] == report['new_sha256']
    assert check_json(exe, run, 0, version=2, value=77) is None
    print('PASS: catalog JSON reasons, canonical digests, 128 changes and reply fixture rebinding')


def check_host_catalog(exe, args):
    _, source, _, catalog, _, policy, _, run = args
    for version in (1, 2):
        assert check_json(exe, args, 0, version=version) is None
    # The ordinary run and compiler never inherit a catalog or grant.
    invoke(exe, ['run', *args[1:]], 2)
    invoke(exe, ['check', source], 3)
    for invalid in (args[:-2], [*args, '--catalog', catalog], [*args, '--stdin']):
        invoke(exe, invalid, 2)

    config = json.loads(run.read_bytes())
    for change in ({'requires': []}, {'requires': [], 'grants': []},
                   {'entry': {'module': 'main', 'function': 'wrong'}}):
        run.write_text(json.dumps(config | change), encoding='utf-8')
        denied = check_json(exe, args, 4, version=2)
        assert denied == {'kind': 'unavailable', 'location': {'kind': 'none'}}, denied
    run.write_text(json.dumps(config), encoding='utf-8')

    ceiling = json.loads(policy.read_bytes())
    policy.write_text(json.dumps(ceiling | {'capabilities': []}), encoding='utf-8')
    assert check_json(exe, args, 4, version=2)['kind'] == 'unavailable'
    policy.write_text(json.dumps(ceiling), encoding='utf-8')

    source.write_bytes(b'module main; fn i32 helper(){return 41;} fn i32 main(){return helper();}')
    # 25 source tokens, four instructions, and one register in each of two functions.
    exact = ceiling['compile'] | {'tokens': 25, 'functions': 2, 'instructions': 4,
                                  'registers_per_function': 1}
    policy.write_text(json.dumps(ceiling | {'compile': exact}), encoding='utf-8')
    assert check_json(exe, args, 0, version=2) is None
    for field in ('tokens', 'functions', 'instructions'):
        bounds = exact | {field: exact[field] - 1}
        policy.write_text(json.dumps(ceiling | {'compile': bounds}), encoding='utf-8')
        assert check_json(exe, args, 3, version=2)['kind'] == 'compile_limit'

    source.write_bytes(b'module main; fn i32 main(){return 1+2;}')
    for registers, status in ((3, 0), (2, 3)):
        bounds = ceiling['compile'] | {'registers_per_function': registers}
        policy.write_text(json.dumps(ceiling | {'compile': bounds}), encoding='utf-8')
        error = check_json(exe, args, status, version=2)
        assert (error and error['kind']) == (None if status == 0 else 'compile_limit'), error
    policy.write_text(json.dumps(ceiling), encoding='utf-8')

    source.write_bytes(b'module main; fn i32 main(){return host::example::check(true);}')
    bad = check_json(exe, args, 3, version=2)
    assert bad['kind'] == 'type' and bad['location']['kind'] == 'source_byte', bad

    # Invalid and missing catalogs take precedence over a missing source path.
    source.unlink()
    for malformed in (b'{"schema": "brownie.catalog/1", "imports": [], "imports": []}',
                      b' ' * 16385):
        catalog.write_bytes(malformed)
        assert check_json(exe, args, 2, version=2)['kind'] == 'usage'
    catalog.unlink()
    missing = check_json(exe, args, 7, version=2)
    assert missing == {'kind': 'input_io', 'location': {'kind': 'none'}}, missing
    print('PASS: explicit host catalog, grants, typed imports and exact compiler policy limits')


def configured_arguments(folder):
    return ['run', '--project', folder / 'project.json', '--policy', folder / 'policy.json',
            '--run', folder / 'run.json']


def check_common_isolation(exe, folder):
    project = folder / 'common-isolation'
    shutil.copytree(CONFIGURED, project)
    policy = project / 'policy.json'
    ceiling = json.loads(policy.read_bytes())
    ceiling['worker'].update(startup_ms=8000, io_idle_ms=3000, shutdown_grace_ms=1000, session_ms=15000)
    policy.write_text(json.dumps(ceiling), encoding='utf-8')
    command = [*configured_arguments(project), '--isolation-profile', 'configured-project']
    profile = 'brownie.m2-reference/1'
    for bad in ([], ['--stdin', '--isolated'], ['--stdin', '--catalog', 'missing']):
        assert check_json(exe, [*command, *bad], 2, version=2)['kind'] == 'usage'
    assert check_json(exe, [*command, '--stdin'], 0, version=2, value=77, profile=profile,
                      input_bytes=b'A\x00', output_b64='QQA=') is None
    payload = project / 'input.bin'
    payload.write_bytes(b'A\x00')
    sink = project / 'output.bin'
    with_file = [*command, '--input', payload, '--output', sink]
    assert check_json(exe, with_file, 0, version=2, value=77, profile=profile) is None
    assert sink.read_bytes() == b'A\x00'
    sink.unlink()
    run = project / 'run.json'
    settings = json.loads(run.read_bytes())
    run.write_text(json.dumps(settings | {'grants': []}), encoding='utf-8')
    error = check_json(exe, [*command, '--input', 'missing', '--output', sink], 4, version=2)
    assert error['kind'] == 'unavailable' and not sink.exists(), error
    run.write_text(json.dumps(settings), encoding='utf-8')
    source = project / 'app.brc'
    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);return b[b.len] as i32;}')
    error = check_json(exe, with_file, 5, version=2, profile=profile)
    assert error['location'].get('path') == 'app.brc' and not sink.exists(), error
    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);'
                       b'var i32 i=0;while(i<100000000){i+=1;}return 77;}')
    limits = settings['limits'] | {'deadline_ms': 1}
    run.write_text(json.dumps(settings | {'limits': limits}), encoding='utf-8')
    result = invoke(exe, [*with_file, '--json-v2'], 5)
    outcome = json.loads(result.stdout)
    assert not result.stderr and outcome['error']['kind'] == 'deadline', result
    assert outcome['return_i32'] is None and 'output_b64' not in outcome and not sink.exists(), outcome
    assert not list(project.glob('.browniec-*'))
    print('PASS: common configured project worker, grants before input, binary publication, trap and deadline')


def check_isolated_replay(exe, folder):
    root = folder / 'common-isolated-replay'
    check, run = make_host_project(root, bounded_transport=True)
    arguments = [*run, '--isolation-profile', 'configured-project-replay']
    project, policy, config, replies = check[2], check[6], check[8], run[-1]
    manifest, limits, settings, fixture = (json.loads(path.read_bytes()) for path in (project, policy, config, replies))

    def write(path, data):
        path.write_text(json.dumps(data), encoding='utf-8')

    limits['worker'].update(startup_ms=8000, io_idle_ms=3000, shutdown_grace_ms=1000, session_ms=15000)
    write(policy, limits)
    assert check_json(exe, arguments, 0, version=2, value=77, profile='brownie.m2-reference/1') is None
    for extra in (['--isolated'], ['--host-adapter', '0', 'v1', 'missing']):
        assert check_json(exe, [*arguments, *extra], 2, version=2)['kind'] == 'usage'

    output = root / 'result.bin'
    output.write_bytes(b'previous')
    caps = [*settings['requires'], 'brownie.output.emit']
    write(project, manifest | {'requires': caps})
    write(policy, limits | {'capabilities': caps})
    settings |= {'requires': caps, 'grants': caps}
    write(config, settings)
    source = root / 'app.brc'
    source.write_bytes(b'module app; import helpers as h; pub fn i32 start(ref u8[] data){'
                       b'output::emit(ref data); let i32 n=h::calculate(); output::emit(b"!"); return n+35;}')
    command = [*arguments, '--stdin', '--output', output]
    write(config, settings | {'grants': ['brownie.output.emit']})
    error = check_json(exe, [*arguments, '--input', root/'never-open', '--output', output], 4, version=2)
    assert error['kind'] == 'unavailable' and output.read_bytes() == b'previous', error
    write(config, settings)
    wrong = fixture['replies'][0] | {'request_hex': fixture['replies'][0]['request_hex'][:-8] + '2a000000'}
    write(replies, fixture | {'replies': [wrong]})
    assert check_json(exe, command, 4, version=2, input_bytes=b'A\x00')['kind'] == 'unavailable'
    assert output.read_bytes() == b'previous'
    write(replies, fixture | {'catalog_sha256': '0' * 64})
    assert check_json(exe, command, 2, version=2, input_bytes=b'A\x00')['kind'] == 'usage'
    assert output.read_bytes() == b'previous'
    write(replies, fixture)
    output.unlink()
    assert check_json(exe, command, 0, version=2, value=77,
                      profile='brownie.m2-reference/1', input_bytes=b'A\x00') is None
    assert output.read_bytes() == b'A\x00!' and not list(root.glob('.browniec-*'))
    source.write_bytes(b'module app; import helpers as h; pub fn i32 start(ref u8[] data){'
                       b'output::emit(ref data); let i32 n=h::calculate();'
                       b'var i32 i=0;while(i<100000000){i+=1;}return n+35;}')
    limits['run']['fuel'] = settings['limits']['fuel'] = 16_000_000
    write(policy, limits | {'capabilities': caps})
    write(config, settings)
    payload = root / 'input.bin'
    payload.write_bytes(b'A\x00')
    cancelled = root / 'cancelled.bin'
    args = [exe, *arguments, '--input', payload, '--output', cancelled, '--json-v2']
    if os.name == 'nt':
        code = ('import runpy,sys; '
                'runpy.run_path(sys.argv[1])["cancel_replay_worker"](sys.argv[2:])')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, '-B', '-c', code, __file__, *map(str,args)], startupinfo=startup,
                       creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=15)
    else:
        cancel_replay_worker(args)
    assert not cancelled.exists() and not list(root.glob('.browniec-*'))
    print('PASS: common isolated replay, reply binding, authority before input, cancellation/reap, and atomic output')


def windows_children(parent):
    import ctypes
    from ctypes import wintypes
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)

    class Entry(ctypes.Structure):
        _fields_ = [('size', wintypes.DWORD), ('usage', wintypes.DWORD), ('process', wintypes.DWORD),
                    ('heap', ctypes.c_size_t), ('module', wintypes.DWORD), ('threads', wintypes.DWORD),
                    ('parent', wintypes.DWORD), ('priority', wintypes.LONG), ('flags', wintypes.DWORD),
                    ('executable', wintypes.WCHAR * 260)]

    snapshot = kernel.CreateToolhelp32Snapshot
    snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    snapshot.restype = wintypes.HANDLE
    handle = snapshot(2, 0)
    if handle == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        entry = Entry()
        entry.size = ctypes.sizeof(entry)
        first, following = kernel.Process32FirstW, kernel.Process32NextW
        for operation in (first, following):
            operation.argtypes = [wintypes.HANDLE, ctypes.POINTER(Entry)]
        found = first(handle, ctypes.byref(entry))
        result = []
        while found:
            if parent is None or entry.parent == parent:
                result.append(entry.process)
            found = following(handle, ctypes.byref(entry))
        return result
    finally:
        kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        kernel.CloseHandle(handle)


def check_interrupted_worker(args, *, batch_error=None, batch_command='test-project', batch_row=1, cancel=True,
                             error='cancelled'):
    windows = os.name == 'nt'
    with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if windows else 0) as parent:
        worker = None
        try:
            until = monotonic() + 8
            while parent.poll() is None and monotonic() < until:
                if windows:
                    children = windows_children(parent.pid)
                else:
                    children = [int(pid) for pid in
                                Path(f'/proc/{parent.pid}/task/{parent.pid}/children').read_text().split()]
                if children:
                    assert len(children) == 1, children
                    if windows:
                        import _winapi
                        worker = _winapi.OpenProcess(_winapi.SYNCHRONIZE, False, children[0])
                    else:
                        worker = Path(f'/proc/{children[0]}')
                    break
                sleep(0.005 if windows else 0.0002)
            if worker is None:
                out, err = parent.communicate(timeout=2)
                raise AssertionError(('The isolated worker did not start', parent.returncode, out, err))
            if cancel:
                parent.send_signal(signal.CTRL_BREAK_EVENT if windows else signal.SIGINT)
            out, err = parent.communicate(timeout=5)
            assert parent.returncode == 5, (parent.returncode, out, err)
            if batch_error is not None:
                row = str(batch_row) if batch_row is not None else r'[1-9][0-9]*'
                message = f'{batch_command}: row {row}: browniec: {batch_error}\n'
                assert not out and re.fullmatch(message.encode(), err), (out, err)
            else:
                assert not err, err
                row = json.loads(out)
                assert row['error'] == {'kind': error, 'location': {'kind': 'none'}}, row
                assert row['return_i32'] is None and 'output_b64' not in row, row
            if windows:
                assert _winapi.WaitForSingleObject(worker, 0) == _winapi.WAIT_OBJECT_0
            else:
                assert not worker.exists(), worker
        finally:
            if parent.poll() is None:
                parent.kill()
            if windows and worker is not None:
                _winapi.CloseHandle(worker)


def cancel_replay_worker(args):
    check_interrupted_worker(args)


def check_isolated_test_project(exe, folder):
    root = folder / 'isolated-batch'
    shutil.copytree(CONFIGURED, root)
    project, policy, run = (root / name for name in ('project.json', 'policy.json', 'run.json'))
    source = root / 'app.brc'
    rows = root / 'cases.tsv'
    data = root / 'data.bin'
    data.write_bytes(b'A\x00\xff')
    empty = root / 'empty.bin'
    empty.write_bytes(b'')
    settings = json.loads(run.read_bytes())
    ceiling = json.loads(policy.read_bytes())
    ceiling['worker'].update(startup_ms=8000, io_idle_ms=3000, shutdown_grace_ms=1000, session_ms=15000)
    policy.write_text(json.dumps(ceiling), encoding='utf-8')
    source.write_bytes(b'module app; pub fn i32 transform(ref u8[] data){'
                       b'output::emit(ref data); return 77/(data[0] as i32);}')
    args = ['test-project', project, rows, '--policy', policy, '--run', run]
    rows.write_text(f'file:{data}\treturn\t1\t4100ff\nfile:{empty}\terror\tbounds\nstdin\treturn\t1\t4100ff\n',
                    encoding='utf-8')
    expected = b'test-project: 3 cases passed\n'
    report_schema = 'browniec.test-project-report/v1'

    def report(args, exit_status, input_bytes=None):
        result = invoke(exe, [*args, '--report-json'], exit_status, input_bytes=input_bytes)
        assert not result.stderr and result.stdout.endswith(b'\n'), result
        records = [json.loads(line) for line in result.stdout.splitlines()]
        assert records and all(row['schema'] == report_schema for row in records), result
        return records

    success = report([*args, '--isolated'], 0, data.read_bytes())
    assert success == [dict(schema=report_schema, row=i, stage='pass', exit_code=0,
                            error=None, location=None) for i in range(1, 4)] + [dict(schema=report_schema, passed=3)]
    assert not invoke(exe, [*args, '--report-json'], 2).stdout
    for flags in ([], ['--isolated']):
        result = invoke(exe, [*args, *flags], 0, input_bytes=data.read_bytes())
        assert not result.stdout and result.stderr == expected, result
    rows.write_text(f'file:{data}\treturn\t1\t4110ff\nfile:must-not-open.bin\treturn\t1\n', encoding='utf-8')
    result = invoke(exe, [*args, '--isolated'], 1)
    assert not result.stdout and result.stderr == b'test-project: row 1: output differs at byte 1\n', result
    assert report([*args, '--isolated'], 1) == [
        dict(schema=report_schema, row=1, stage='output', exit_code=1,
             error='output_mismatch', location=None, output_byte=1)]
    rows.write_text(f'file:{empty}\treturn\t1\n', encoding='utf-8')
    route = [*configured_arguments(root), '--isolation-profile', 'configured-project', '--input', empty]
    deployed = check_json(exe, route, 5, version=2, profile='brownie.m2-reference/1')
    result = invoke(exe, [*args, '--isolated'], 1)
    loc = deployed['location']
    assert not result.stdout and deployed['kind'] == 'bounds' and loc['path'] == 'app.brc', deployed
    location = f"browniec: bounds at {loc['path']}:{loc['line']}:{loc['byte_column']}\n".encode()
    assert result.stderr == b'test-project: row 1: expected return 1, got error bounds\n' + location, result
    assert report([*args, '--isolated'], 1) == [
        dict(schema=report_schema, row=1, stage='result', exit_code=1, error='bounds',
             location=dict(source_index=0, start=loc['offset'], end=loc['end_offset']))]
    rows.write_text('none\treturn\t1\n', encoding='utf-8')
    denied = invoke(exe, [*args, '--isolated'], 2)
    assert not denied.stdout and b'row 1:' in denied.stderr, denied
    assert report([*args, '--isolated'], 2)[0]['stage'] == 'input'
    malformed = root / 'bad-cases.tsv'
    malformed.write_bytes(b'bad case\n')
    assert report(['test-project', project, malformed, *args[3:], '--isolated'], 2)[0]['stage'] == 'cases'
    assert report(['test-project', project, rows, '--policy', root / 'no-policy.json',
                   '--run', run, '--isolated'], 7)[0]['stage'] == 'prepare'

    _, replay = make_host_project(root / 'replay', bounded_transport=True)
    replay_policy = replay[replay.index('--policy')+1]
    settings_replay = json.loads(replay_policy.read_bytes())
    settings_replay['worker'].update(ceiling['worker'] | {'transport_bytes': settings_replay['worker']['transport_bytes']})
    replay_policy.write_text(json.dumps(settings_replay), encoding='utf-8')
    fixture = replay[-1]
    recorded = json.loads(fixture.read_bytes())
    override = fixture.with_name('override.json')
    entry = recorded['replies'][0]
    assert entry['reply_hex'].endswith('2a000000'), entry
    override.write_text(json.dumps(recorded | {'replies': [entry | {
        'reply_hex': entry['reply_hex'][:-8] + '2b000000'}]}), encoding='utf-8')
    empty_reply = fixture.with_name('no-match.json')
    empty_reply.write_text(json.dumps(recorded | {'replies': []}), encoding='utf-8')
    rows = root / 'cases.json'
    sample = {'schema': 'brownie.test-project/2', 'cases': [
        {'input': 'none', 'expect_return': 77},
        {'input': 'none', 'expect_return': 78, 'host_replies': str(override)},
        {'input': 'none', 'expect_return': 77},
    ]}
    rows.write_text(json.dumps(sample), encoding='utf-8')
    replay_args = ['test-project', replay[2], rows, *replay[3:], '--cases-v2', '--isolated']
    result = invoke(exe, replay_args, 0)
    assert not result.stdout and result.stderr == expected, result
    sample['cases'][1] = {'input': 'none', 'expect_error': 'unavailable', 'host_replies': str(empty_reply)}
    rows.write_text(json.dumps(sample), encoding='utf-8')
    result = invoke(exe, replay_args, 4)
    assert not result.stdout and result.stderr == b'test-project: row 2: browniec: unavailable\n', result
    replay_failure = report(replay_args, 4)
    assert [(r['row'], r['stage'], r['error']) for r in replay_failure] == [
        (1, 'pass', None), (2, 'worker', 'unavailable')], replay_failure

    host_project = replay[2]
    host_source = host_project.parent / json.loads(host_project.read_bytes())['sources'][0]['path']
    original = host_source.read_bytes()
    # A located hosted compile error used to have the ordinary runtime
    # profile. The report must classify it from the worker's actual stage.
    host_source.write_bytes(original.replace(b'return ', b'return missing + ', 1))
    try:
        compile_report = report(replay_args, 3)
        failure = compile_report[0]
        assert len(compile_report) == 1 and failure['row'] == 1 and failure['stage'] == 'compile', compile_report
        assert failure['location']['source_index'] == 0, compile_report
    finally:
        host_source.write_bytes(original)

    rows = root / 'cases.tsv'
    rows.write_text(f'file:{data}\treturn\t77\nfile:must-not-open.bin\treturn\t77\n', encoding='utf-8')
    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);'
                       b'var i32 i=0;while(i<100000000){i+=1;}return 77;}')
    ceiling['run']['fuel'] = settings['limits']['fuel'] = 16_000_000
    policy.write_text(json.dumps(ceiling), encoding='utf-8')
    run.write_text(json.dumps(settings), encoding='utf-8')
    cancel_args = [exe, *args, '--isolated']
    if os.name == 'nt':
        code = ('import runpy,sys; runpy.run_path(sys.argv[1])["check_interrupted_worker"]('
                'sys.argv[2:],batch_error="cancelled")')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, '-B', '-c', code, __file__, *map(str, cancel_args)],
                       startupinfo=startup, creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=15)
    else:
        check_interrupted_worker(cancel_args, batch_error='cancelled')
    settings['limits']['deadline_ms'] = 1
    run.write_text(json.dumps(settings), encoding='utf-8')
    check_interrupted_worker(cancel_args, batch_error='deadline', cancel=False)
    timeout = report([*args, '--isolated'], 5)
    assert len(timeout) == 1 and timeout[0]['row'] == 1 and timeout[0]['error'] == 'deadline', timeout
    print('PASS: isolated project batches, JSON report, fixture overrides, output and locations, deadline, cancellation and reap')


def check_console_cancellation(exe, args, ready, destination, profile='brownie.m1-scalar/1'):
    # The helper owns a separate console. Target only the test CLI process group.
    driver = r"""
import signal
import subprocess
import sys
import time
from pathlib import Path

ready = Path(sys.argv[1]) if sys.argv[1] else None
with subprocess.Popen(sys.argv[2:], stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0,
                      stdin=None if ready else subprocess.PIPE,
                      creationflags=subprocess.CREATE_NEW_PROCESS_GROUP) as guest:
    try:
        if ready:
            deadline = time.monotonic() + 8
            while not ready.exists():
                assert guest.poll() is None, guest.communicate()
                assert time.monotonic() < deadline, 'Adapter did not receive the request'
                time.sleep(0.01)
        else:
            # Larger than the pipe buffer, so this returns only after input starts.
            assert guest.stdin.write(b'A' * 65536) == 65536
        guest.send_signal(signal.CTRL_BREAK_EVENT)
        # Keep the stdin writer open until cancellation has actually ended the run.
        guest.wait(timeout=5)
        out, err = guest.communicate(timeout=5)
        assert guest.returncode == 5, (guest.returncode, out, err)
    finally:
        if guest.poll() is None:
            guest.kill()
    sys.stdout.buffer.write(out)
    sys.stderr.buffer.write(err)
"""
    startup = subprocess.STARTUPINFO()
    startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = subprocess.SW_HIDE
    env = os.environ | ({'BC_ENGINE_ADAPTER_FIXTURE': 'c', 'BC_ENGINE_ADAPTER_READY': str(ready)} if ready else {})
    run = subprocess.run([sys.executable, '-B', '-c', driver, str(ready) if ready else '', str(exe),
                          *map(str, args), '--json-v2'],
                         creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=startup,
                         capture_output=True, timeout=15, env=env)
    assert run.returncode == 0 and not run.stderr and len(run.stdout.splitlines()) == 1, run
    assert json.loads(run.stdout) == {
        'schema': 'browniec.result/v2', 'command': 'run', 'status': 'error',
        'profile': profile, 'return_i32': None,
        'error': {'kind': 'cancelled', 'location': {'kind': 'none'}},
    }, run.stdout
    assert not destination.exists()


def check_host_project_output(exe, folder, adapter):
    check, run = make_host_project(folder)
    manifest, policy, config, replies = check[2], check[6], check[8], run[-1]
    source = folder / 'app.brc'
    source.write_bytes(b'module app; import helpers as h; pub fn i32 start(ref u8[] data){'
                       b'output::emit(ref data); let i32 n=h::calculate(); output::emit(b"!"); return n+35;}')
    assert check_json(exe, check, 4, version=2)['kind'] == 'unavailable'
    config_obj = json.loads(config.read_bytes())
    caps = [*config_obj['requires'], 'brownie.output.emit']
    for path, fields in ((manifest, {'requires': caps}), (policy, {'capabilities': caps}),
                         (config, {'requires': caps, 'grants': caps})):
        path.write_text(json.dumps(json.loads(path.read_bytes()) | fields), encoding='utf-8')
    allowed = json.loads(config.read_bytes())
    message = b'X' * 4096 + b'\x00'
    args = [*run, '--stdin']
    assert check_json(exe, check, 0, version=2) is None
    assert check_json(exe, args, 0, value=77, input_bytes=message,
                      output_b64=base64.b64encode(message+b'!').decode('ascii')) is None
    for flag in ('--output', '--output-text'):
        destination = folder / (flag[2:] + '.txt')
        assert check_json(exe, [*args, flag, destination], 0, version=2, value=77,
                          input_bytes=message) is None
        assert destination.read_bytes() == message+b'!'
    destination = folder / 'unpublished.bin'
    file_run = [*args, '--output', destination]
    config.write_text(json.dumps(allowed | {'limits': allowed['limits'] | {'output_bytes': len(message)}}),
                      encoding='utf-8')
    assert check_json(exe, file_run, 5, version=2, input_bytes=message)['kind'] == 'output_limit'
    assert not destination.exists()
    config.write_text(json.dumps(allowed), encoding='utf-8')
    replies.write_text(json.dumps(json.loads(replies.read_bytes()) | {'replies': []}), encoding='utf-8')
    assert check_json(exe, file_run, 4, version=2, input_bytes=message)['kind'] == 'unavailable'
    assert not destination.exists()
    if adapter:
        payload = folder / 'payload.bin'
        payload.write_bytes(message)
        ready = folder / 'adapter-ready'
        limits = allowed['limits'] | {'deadline_ms': 10000}
        config.write_text(json.dumps(allowed | {'limits': limits}), encoding='utf-8')
        policy.write_text(json.dumps(json.loads(policy.read_bytes()) | {'run': limits}), encoding='utf-8')
        adapter_args = [*run[:-2], '--host-adapter', '0', 'v1', adapter,
                        '--input', payload, '--output', destination]
        check_console_cancellation(exe, adapter_args, ready, destination)
        print('PASS: Windows CTRL+BREAK cancels configured execution without publishing output')
    else:
        print('SKIP: console cancellation requires --adapter-exe')
    print('PASS: catalog project emits across host suspension, with exact file/JSON output and failure rollback')


def check_unframe_example(exe, folder):
    args = ['run', '--project', CONFIGURED / 'unframe.json', '--policy', CONFIGURED / 'policy.json',
            '--run', CONFIGURED / 'run.json']
    profile = 'brownie.m2-reference/1'
    assert check_json(exe, ['check', *args[1:]], 0, version=2, profile=profile) is None
    source = folder / 'unframe-input.bin'
    for data, value, output in ((b'\x01\x00\xff\x0a', 1, 'AP8K'), (b'', 0, ''),
                                (b'\x01', 0, ''), (b'\x02\x00\xff\x0a', 0, '')):
        source.write_bytes(data)
        assert check_json(exe, [*args, '--input', source], 0, version=2, value=value,
                          profile=profile, output_b64=output) is None
    print('PASS: unframe example strips the version byte and rejects incomplete or unsupported frames')


def check_effective_config(exe, folder):
    project = folder / 'effective-config'
    shutil.copytree(CONFIGURED, project)
    run_args = configured_arguments(project)
    ordinary = ['check', *run_args[1:]]
    command = [*ordinary, '--effective-config']
    policy_file, run_file = run_args[4], run_args[6]
    policy = json.loads(policy_file.read_bytes())
    policy['run']['fuel'] = 256
    policy_file.write_text(json.dumps(policy), encoding='utf-8')
    config = json.loads(run_file.read_bytes())
    config['limits'].update(fuel=128, input_bytes=513, deadline_ms=750)
    run_file.write_text(json.dumps(config), encoding='utf-8')
    before = {p.name: p.read_bytes() for p in project.iterdir()}
    checked = invoke(exe, [*command, '--json'], 0, stdin=subprocess.DEVNULL)
    assert not checked.stderr and len(checked.stdout.splitlines()) == 1, checked
    assert json.loads(checked.stdout) == {
        'schema': 'browniec.effective-config/v1', 'command': 'check', 'status': 'checked',
        'entry': {'module': 'app', 'function': 'transform'},
        'limits': {'fuel': 128, 'input_bytes': 513, 'memory_bytes': 16777216, 'deadline_ms': 750},
        'grants': ['brownie.output.emit'],
    }, checked
    assert {p.name: p.read_bytes() for p in project.iterdir()} == before
    assert check_json(exe, ordinary, 0, profile='brownie.m2-reference/1') is None
    # The same configuration cannot fund execution, even with empty input.
    destination = folder / 'must-not-publish.bin'
    failed = invoke(exe, [*run_args, '--json', '--output', destination], 5)
    assert json.loads(failed.stdout)['error']['kind'] == 'fuel', failed
    assert not destination.exists()

    config['limits']['fuel'] = 257
    run_file.write_text(json.dumps(config), encoding='utf-8')
    assert check_json(exe, command, 4) == check_json(exe, ordinary, 4) == {
        'kind': 'unavailable', 'byte_offset': 0,
    }
    missing = folder / 'must-not-open.json'
    for args in (
        command, [*command, '--json-v2'], [*command, '--json', '--isolated'],
        [*command, '--json', '--catalog', missing], [*command, '--json', '--effective-config'],
        [*command, '--json', '--output', missing], [*command, '--json', '--stdin'],
        ['check', '--project', missing, '--effective-config', '--json'],
        ['run', *command[1:], '--json'],
    ):
        invoke(exe, args, 2)
    assert not missing.exists()
    print('PASS: admitted project limits and grants, unchanged check errors, no guest output')


def check_configured_output(exe, folder):
    project = folder / 'configured'
    shutil.copytree(CONFIGURED, project)
    args = configured_arguments(project)
    check = ['check', *args[1:]]
    source = project / 'app.brc'
    original = source.read_bytes()
    payload = project / 'payload.bin'
    payload.write_bytes(b'A\x00')
    run_file = project / 'run.json'
    config = json.loads(run_file.read_bytes())

    policy_file = project / 'policy.json'
    policy_data = policy_file.read_bytes()
    policy = json.loads(policy_data)
    denied_output = project / 'compile-denied.bin'
    try:
        for bounds, location_kind in (({'fuel': 1}, 'source_byte'), ({'types': 1}, 'none')):
            restricted = policy | {'compile': policy['compile'] | bounds}
            policy_file.write_text(json.dumps(restricted), encoding='utf-8')
            for command in (check, [*args, '--input', payload, '--output', denied_output]):
                error = check_json(exe, command, 3, version=2)
                assert error['kind'] == 'compile_limit', error
                assert error['location']['kind'] == location_kind, error
                if location_kind == 'source_byte':
                    assert error['location']['path'] == source.name and error['location']['offset'] == 0, error
            assert not denied_output.exists()
    finally:
        policy_file.write_bytes(policy_data)

    def update(**overrides):
        run_file.write_text(json.dumps(config | overrides), encoding='utf-8')

    profile = 'brownie.m2-reference/1'
    for version in (1, 2):
        assert check_json(exe, check, 0, version=version, profile=profile) is None
        assert check_json(exe, [*args, '--input', payload], 0, value=77, version=version,
                          profile=profile, output_b64='QQA=') is None
    stalled = project / 'stalled-stdin.bin'
    for flags, failure_profile in [([], profile), (['--isolated'], 'brownie.m1-scalar/1')]:
        stdin_args = [*args, *flags, '--stdin']
        assert check_json(exe, stdin_args, 0, value=77, version=2, profile=profile,
                          input_bytes=b'A\x00', output_b64='QQA=') is None
        # The unrestricted path also exercises suppression of a requested file sink.
        if not flags:
            stdin_args.extend(['--output', stalled])
        pipe_command = [str(exe), *map(str, [*stdin_args, '--json-v2'])]
        with subprocess.Popen(pipe_command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as guest:
            try:
                guest.stdin.write(b'A\x00')
                guest.stdin.flush()
                assert guest.wait(timeout=5) == 5
                assert not guest.stderr.read()
                result = json.loads(guest.stdout.read())
                assert result['return_i32'] is None and 'output_b64' not in result, result
                assert result['error'] == {'kind': 'deadline', 'location': {'kind': 'none'}}, result
            finally:
                if guest.poll() is None:
                    guest.kill()
        assert not stalled.exists()
        check_console_cancellation(exe, stdin_args, None, stalled, failure_profile)
    assert check_json(exe, args, 0, value=77, version=2, profile=profile, output_b64='') is None
    empty_sink = project / 'empty.bin'
    assert check_json(exe, [*args, '--output', empty_sink], 0, value=77, profile=profile) is None
    assert empty_sink.read_bytes() == b''
    sink = project / '출력.bin'
    file_run = [*args, '--input', payload, '--output', sink]
    assert check_json(exe, file_run, 0, value=77, version=2, profile=profile) is None
    assert sink.read_bytes() == b'A\x00'
    output_error = {'kind': 'output_io', 'location': {'kind': 'none'}}
    assert check_json(exe, [*args, '--output', sink], 7, version=2, profile=profile) == output_error
    assert sink.read_bytes() == b'A\x00'
    isolated = [*args, '--isolated']
    isolated_sink = project / 'isolated.bin'
    assert check_json(exe, [*isolated, '--input', payload, '--output', isolated_sink],
                      0, value=77, version=2, profile=profile) is None
    assert isolated_sink.read_bytes() == b'A\x00'
    assert check_json(exe, [*isolated, '--input', payload, '--output', isolated_sink],
                      7, version=2, profile=profile) == output_error
    assert isolated_sink.read_bytes() == b'A\x00'
    other = folder / 'other-project'
    shutil.copytree(CONFIGURED, other)
    destinations = folder / 'contested-output'
    destinations.mkdir()
    first_input = project / 'contender.bin'
    second_input = other / 'contender.bin'
    first_input.write_bytes(b'A\x00')
    second_input.write_bytes(b'B\xff')

    def contender(root, incoming, destination, flags):
        command = [str(exe), *map(str, [*configured_arguments(root), *flags, '--input', incoming,
                                       '--output', destination, '--json-v2'])]
        return subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    for name, flags in [('contested.bin', []), ('isolated-contested.bin', ['--isolated'])]:
        contested = destinations / name
        with contender(project, first_input, contested, flags) as first:
            with contender(other, second_input, contested, flags) as second:
                candidates = [(first, b'A\x00'), (second, b'B\xff')]
                codes = []
                for guest, data in candidates:
                    stdout, stderr = guest.communicate(timeout=10)
                    assert not stderr and len(stdout.splitlines()) == 1, (stdout, stderr)
                    result = json.loads(stdout)
                    codes.append(guest.returncode)
                    if guest.returncode == 0:
                        assert result['return_i32'] == 77 and contested.read_bytes() == data, result
                    else:
                        assert result['error'] == output_error, (flags, guest.args, result)
                assert sorted(codes) == [0, 7], (flags, codes)
    assert not list(folder.rglob('.browniec-*'))
    assert check_json(exe, [*args, '--output', folder / 'missing' / 'result.bin'],
                      7, version=2, profile=profile) == output_error
    assert check_json(exe, [*args, '--output', f'{sink}:extra'],
                      7, version=2, profile=profile) == output_error
    assert sink.read_bytes() == b'A\x00'
    text_sink = project / 'output.txt'
    utf8 = '한😀\x00\r\n'.encode()
    assert check_json(exe, [*args, '--stdin', '--output-text', text_sink], 0, value=77,
                      version=2, profile=profile, input_bytes=utf8) is None
    assert text_sink.read_bytes() == utf8
    isolated_text = project / 'isolated.txt'
    assert check_json(exe, [*isolated, '--stdin', '--output-text', isolated_text], 0, value=77,
                      version=2, profile=profile, input_bytes=utf8) is None
    assert isolated_text.read_bytes() == utf8
    invalid_isolated = project / 'isolated-invalid.txt'
    assert check_json(exe, [*isolated, '--stdin', '--output-text', invalid_isolated], 7,
                      version=2, profile=profile, input_bytes=b'\xff') == {
        'kind': 'output_encoding', 'location': {'kind': 'none'},
    }
    assert not invalid_isolated.exists()
    assert check_json(exe, [*args, '--output-text', text_sink], 7,
                      version=2, profile=profile) == output_error
    assert text_sink.read_bytes() == utf8
    empty_text = project / 'empty.txt'
    assert check_json(exe, [*args, '--output-text', empty_text], 0, value=77, profile=profile) is None
    assert empty_text.read_bytes() == b''
    invalid_text = project / 'invalid.txt'
    for malformed in (b'\xff', b'\xc0\x80', b'\xf0\x9f'):
        assert check_json(exe, [*args, '--stdin', '--output-text', invalid_text], 7,
                          version=2, profile=profile, input_bytes=malformed) == {
            'kind': 'output_encoding', 'location': {'kind': 'none'},
        }
        assert not invalid_text.exists()
    binary_sink = project / 'non-utf8.bin'
    assert check_json(exe, [*args, '--stdin', '--output', binary_sink], 0, value=77,
                      profile=profile, input_bytes=b'\xff') is None
    assert binary_sink.read_bytes() == b'\xff'
    invoke(exe, [*args, '--json-v2', '--output', invalid_text, '--output-text', text_sink], 2)
    assert not invalid_text.exists()
    unpublished = project / 'unpublished.bin'
    file_run = [*args, '--input', payload, '--output', unpublished]
    for invalid in (['check', *args[1:]], ['run', *args[1:3]]):
        invoke(exe, [*invalid, '--json-v2', '--output', unpublished], 2)
    assert not unpublished.exists()
    for invalid in (args, [*args[:-2], '--json'], [*args, '--fuel', 1, '--json'],
                    [*args, '--run', run_file, '--json']):
        invoke(exe, invalid, 2)
    for invalid in (check[:-2], [*check, '--input', payload], [*check, '--stdin'],
                    [*check, '--fuel', 1], [*check, '--policy', project / 'policy.json']):
        invoke(exe, [*invalid, '--json'], 2)

    for field, limit, expected in (('input_bytes', 1, 'input_limit'),
                                   ('output_bytes', 1, 'output_limit')):
        update(limits=config['limits'] | {field: limit})
        error = check_json(exe, [*args, '--input', payload], 5, version=2, profile=profile)
        assert error['kind'] == expected, error
    update()

    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] data){'
                       b'output::emit(ref data);let i32 z=data[0] as i32;return 1/(z-z);}')
    assert check_json(exe, check, 0, version=2, profile=profile) is None
    error = check_json(exe, [*args, '--input', payload], 5, version=2, profile=profile)
    assert error['kind'] == 'zero_divisor' and error['location']['path'] == 'app.brc', error
    assert check_json(exe, [*file_run, '--isolated'], 5, version=2, profile=profile) == error
    assert not unpublished.exists()
    assert check_json(exe, file_run, 5, version=2, profile=profile) == error
    assert not unpublished.exists()

    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] data){'
                       b'output::emit(ref data);while(true){}return 77;}')
    update(limits=config['limits'] | {'deadline_ms': 1})
    error = check_json(exe, [*args, '--input', payload], 5, version=2, profile=profile)
    assert error == {'kind': 'deadline', 'location': {'kind': 'none'}}, error
    assert check_json(exe, file_run, 5, version=2, profile=profile) == error
    assert not unpublished.exists()

    update()

    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] data){return true;}')
    error = check_json(exe, [*args, '--input', folder / 'missing.bin'], 3, version=2)
    assert error['kind'] == 'type' and error['location']['path'] == 'app.brc', error
    assert check_json(exe, check, 3, version=2) == error
    source.unlink()
    for overrides in ({'entry': {'module': 'app', 'function': 'wrong'}}, {'grants': []}):
        update(**overrides)
        error = check_json(exe, [*args, '--input', folder / 'missing.bin'], 4, version=2)
        assert error == {'kind': 'unavailable', 'location': {'kind': 'none'}}, error
        assert check_json(exe, check, 4, version=2) == error
    update()
    source.write_bytes(original)
    no_requirements = json.loads((project / 'project.json').read_bytes()) | {'requires': []}
    (project / 'project.json').write_text(json.dumps(no_requirements), encoding='utf-8')
    update(requires=[], grants=[])
    error = check_json(exe, [*args, '--input', folder / 'missing.bin'], 4, version=2)
    assert error == {'kind': 'unavailable', 'location': {'kind': 'none'}}, error
    assert check_json(exe, check, 4, version=2) == error
    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] data){return 77;}')
    assert check_json(exe, args, 0, value=77, version=2, profile=profile, output_b64='') is None
    assert check_json(exe, file_run, 4, version=2, profile=profile) == {
        'kind': 'output_denied', 'location': {'kind': 'none'},
    }
    assert not unpublished.exists()
    print('PASS: configured checks, grants, Base64 and binary/UTF-8 file sinks, quotas, diagnostics and deadline')


def check_project_location(exe, manifest, command, code, kind, index, name, source, offset, end):
    check_located_result(exe, [command, '--project', manifest], code, kind, index, name, source, offset, end)


def check_located_result(exe, args, code, kind, index, name, source, offset, end):
    line = source[:offset].count(b'\n') + 1
    column = offset - source.rfind(b'\n', 0, offset)
    expected = {
        'kind': 'source_byte', 'offset': offset, 'end_offset': end,
        'path': name, 'source_index': index, 'line': line, 'byte_column': column,
    }
    assert check_json(exe, args, code, version=2) == {'kind': kind, 'location': expected}
    assert check_json(exe, args, code) == {'kind': kind, 'byte_offset': offset}
    ran = invoke(exe, args, code)
    assert not ran.stdout and ran.stderr == f'browniec: {kind} at {name}:{line}:{column}\n'.encode(), ran


def check_project(exe, folder):
    help_text = invoke(exe, ['--help'], 0)
    assert b'check --project FILE' in help_text.stdout and b'run --project FILE' in help_text.stdout
    project = folder / '프로젝트'
    project.mkdir()
    manifest = project / 'rules.json'
    main = project / 'app.brc'
    helper = project / 'helper.brc'
    config = {
        'schema': 'brownie.project/0.3', 'name': 'fixture',
        'entry': {'module': 'app', 'function': 'chosen'},
        'sources': [{'module': 'app', 'path': main.name}, {'module': 'helper', 'path': helper.name}],
        'requires': [],
    }

    def write():
        manifest.write_text(json.dumps(config), encoding='utf-8')

    args = ['run', '--project', manifest]
    main.write_bytes(b'module app; import helper as h; pub fn i32 chosen(){return h::answer()+35;}')
    helper.write_bytes(b'module helper; pub fn i32 answer(){return 42;}')
    write()
    assert not invoke(exe, [*args, '--json'], 0, cwd=folder).stderr
    assert check_json(exe, args, 0, value=77) is None
    assert check_json(exe, args, 0, version=2, value=77) is None
    relative = invoke(exe, ['run', '--project', manifest.name], 0, cwd=project)
    assert not relative.stdout and relative.stderr.strip() == b'return_i32=77', relative
    assert check_json(exe, ['check', '--project', manifest], 0) is None
    assert check_json(exe, [*args, '--fuel', '0'], 5)['kind'] == 'fuel'

    main.write_bytes(b'module app; pub fn i32 chosen(){return 1/0;}')
    assert check_json(exe, ['check', '--project', manifest], 0) is None
    assert check_json(exe, args, 5)['kind'] == 'zero_divisor'

    helper_path = 'lib/helper-file.brc'
    library = project / helper_path
    library.parent.mkdir()
    config['sources'][1]['path'] = helper_path
    write()
    library.write_bytes(helper.read_bytes())
    main.write_bytes(b'@')
    check_project_location(exe, manifest, 'check', 3, 'lexical', 0, main.name, b'@', 0, 1)

    main.write_bytes(b'module app;import helper as h;pub fn i32 chosen(){return h::answer();}')
    for command, code, kind, suffix, token in (
        ('check', 3, 'type', b'true;}', b'return'),
        ('run', 5, 'zero_divisor', b'1/0;}', b'/0'),
    ):
        source = 'module helper;\r\npub fn i32 answer(){/* 한 */ return '.encode() + suffix
        library.write_bytes(source)
        offset = source.index(token)
        check_project_location(exe, manifest, command, code, kind, 1, helper_path, source, offset, offset + 1)

    config['sources'][1]['path'] = 'lib/invalid\npath.brc'
    write()
    invalid = check_json(exe, args, 2, version=2)
    assert invalid['kind'] == 'usage' and 'path' not in invalid['location'], invalid

    config['sources'][1]['path'] = 'absent.brc'
    config['requires'] = ['host.demo.read']
    write()
    denied = check_json(exe, args, 4, version=2)
    assert denied == {'kind': 'unavailable', 'location': {'kind': 'none'}}, denied
    config['requires'] = []
    write()
    assert check_json(exe, args, 7)['kind'] == 'input_io'

    config['sources'][1]['path'] = '../helper.brc'
    write()
    assert check_json(exe, args, 2)['kind'] == 'usage'
    config['sources'][1]['path'] = helper.name
    write()
    alias = folder / 'outside.brc'
    alias.hardlink_to(helper)
    assert check_json(exe, args, 7)['kind'] == 'input_io'
    alias.unlink()
    alias.hardlink_to(manifest)
    assert check_json(exe, args, 7)['kind'] == 'input_io'
    alias.unlink()

    manifest.write_bytes(b' ' * 65537)
    assert check_json(exe, args, 2)['kind'] == 'usage'
    assert not invoke(exe, ['run', '--project'], 2).stdout
    print('PASS: project entry, rooted files, checks without execution, Fuel, and denial paths')


def check_project_source_limit(exe, folder):
    project = folder / 'source-limit.json'
    config = {
        'schema': 'brownie.project/0.3', 'name': 'source-limit',
        'entry': {'module': 'app', 'function': 'chosen'}, 'requires': [],
    }
    names = ['app', *(f'm{i}' for i in range(1, 33))]
    for name in names[:16]:
        source = f'module {name};'
        if name == 'app':
            source += 'pub fn i32 chosen(){return 42;}'
        (folder / f'{name}.brc').write_text(source, encoding='utf-8')

    def manifest(count, first='app.brc'):
        config['sources'] = [{'module': name, 'path': f'{name}.brc'} for name in names[:count]]
        config['sources'][0]['path'] = first
        project.write_text(json.dumps(config), encoding='utf-8')

    check = ['check', '--project', project]
    manifest(16)
    assert check_json(exe, check, 0, version=2) is None
    assert check_json(exe, ['run', '--project', project], 0, value=42) is None
    manifest(16, 'absent-first.brc')
    assert check_json(exe, check, 7, version=2)['kind'] == 'input_io'
    for count in (17, 32):
        manifest(count, 'absent-first.brc')
        assert check_json(exe, check, 3, version=2) == {
            'kind': 'compile_limit', 'location': {'kind': 'none'},
            'limit': {'kind': 'project_sources', 'maximum': 16, 'actual': count},
        }
        assert check_json(exe, check, 3) == {'kind': 'compile_limit', 'byte_offset': 0}
        plain = invoke(exe, check, 3)
        assert not plain.stdout and plain.stderr.strip() == (
            f'browniec: compile_limit (project_sources, maximum=16, actual={count})'.encode())
    manifest(33, 'absent-first.brc')
    assert check_json(exe, check, 2, version=2)['kind'] == 'usage'
    print('PASS: 16 project sources, detailed loader limit at 17 and 32, and format limit at 33')

    # The entry is source index 16. Its alias targets 31, which imports index 0.
    entry = folder / 'm16.brc'
    last = folder / 'm31.brc'
    config['entry'] = {'module': 'm16', 'function': 'chosen'}
    for name in names[:32]:
        (folder / f'{name}.brc').write_bytes(f'module {name};'.encode())
    (folder / 'app.brc').write_bytes(b'module app;pub fn i32 base(){return 40;}')
    scalar = b'module m16;import m31 as end;pub fn i32 chosen(){return end::last();}'
    library = b'module m31;import app as first;pub fn i32 last(){return first::base()+2;}'
    entry.write_bytes(scalar)
    last.write_bytes(library)
    manifest(32)
    expanded = ['--project', project, '--project-32']
    assert check_json(exe, ['check', *expanded], 0, version=2) is None
    assert check_json(exe, ['run', *expanded], 0, value=42) is None
    source_map = json.loads(invoke(exe, ['check', *expanded, '--source-manifest', '--json'], 0).stdout)
    assert len(source_map['sources']) == 32 and {row['module'] for row in source_map['sources']} == set(names[:32])

    last.write_bytes(library + b'@')
    failure = check_json(exe, ['check', *expanded], 3, version=2)
    assert failure['location']['path'] == last.name and failure['location']['offset'] == len(library), failure
    total = sum((folder / f'{name}.brc').stat().st_size for name in names[:31]) + len(library)
    padded = library + b' ' * (4096 - total)
    last.write_bytes(padded)
    assert check_json(exe, ['check', *expanded], 0, version=2) is None
    last.write_bytes(padded + b' ')
    assert check_json(exe, ['check', *expanded], 3, version=2)['kind'] == 'compile_limit'

    last.write_bytes(library)
    entry.write_bytes(b'module m16;import m31 as end;pub fn i32 chosen(ref u8[] data){'
                      b'return data[0] as i32+end::last();}')
    payload = folder / 'expanded.bin'
    payload.write_bytes(b'!')
    profile = 'brownie.m2-reference/1'
    assert check_json(exe, ['check', *expanded, '--entry-input'], 0, version=2, profile=profile) is None
    for selection, data in ((['--input', payload], None), (['--stdin'], b'!')):
        assert check_json(exe, ['run', *expanded, *selection, '--fuel', 16000000], 0,
                          version=2, profile=profile, value=75, input_bytes=data) is None
    manifest(33, 'absent-first.brc')
    assert check_json(exe, ['check', *expanded], 2, version=2)['kind'] == 'usage'
    missing = folder / 'missing-project.json'
    for unsupported in (['--isolated'], ['--policy', 'file', '--run', 'file'], ['--project-32']):
        rejected = invoke(exe, ['check', '--project', missing, '--json-v2', '--project-32', *unsupported], 2)
        assert json.loads(rejected.stdout)['error']['kind'] == 'usage', rejected
    print('PASS: opt-in 32 sources, cross-module calls, original path and offset, 4 KiB and byte input')


def check_project_input(exe, folder):
    assert b'[--input FILE|--stdin]' in invoke(exe, ['--help'], 0).stdout
    manifest = folder / 'binary-project.json'
    source = folder / 'binary.brc'
    payload = folder / '입력.bin'
    config = {
        'schema': 'brownie.project/0.3', 'name': 'binary',
        'entry': {'module': 'app', 'function': 'chosen'},
        'sources': [{'module': 'app', 'path': source.name}], 'requires': [],
    }
    manifest.write_text(json.dumps(config), encoding='utf-8')
    source.write_bytes(
        b'module app;pub fn i32 chosen(ref u8[] data){if(data.len==0){return 0;}'
        b'if(data[0]!=0){return -1;}let i32 last=data[data.len-1] as i32;'
        b'if(data.len==3){return last+1;}if(data.len==4097){return last+2;}'
        b'if(data.len==1048576){return last+3;}return -1;}'
    )
    args = ['run', '--project', manifest, '--input', payload, '--fuel', 16000000]
    stdin_args = ['run', '--project', manifest, '--stdin', '--fuel', 16000000]
    profile = 'brownie.m2-reference/1'
    for length, value in ((0, 0), (3, 256), (4097, 257), (1048576, 258)):
        binary = bytes(length-1) + bytes([255]) if length else b''
        payload.write_bytes(binary)
        for version in (1, 2):
            assert check_json(exe, args, 0, value=value, version=version, profile=profile) is None
            assert check_json(exe, stdin_args, 0, value=value, version=version,
                              profile=profile, input_bytes=binary) is None
    with payload.open('rb') as redirected:
        assert check_json(exe, stdin_args, 0, value=258, version=2,
                          profile=profile, stdin=redirected) is None
    ran = invoke(exe, ['run', '--project', manifest.name, '--input', payload.name, '--fuel', 16000000],
                 0, cwd=folder)
    assert not ran.stdout and ran.stderr == b'return_i32=258\n', ran

    payload.write_bytes(bytes(1048577))
    assert check_json(exe, args, 5, version=2, profile=profile) == {
        'kind': 'input_limit', 'location': {'kind': 'none'},
    }
    assert check_json(exe, stdin_args, 5, version=2, profile=profile,
                      input_bytes=bytes(1048577)) == {
        'kind': 'input_limit', 'location': {'kind': 'none'},
    }
    assert check_json(exe, stdin_args, 7, version=2, profile=profile, stdin=subprocess.DEVNULL) == {
        'kind': 'input_io', 'location': {'kind': 'none'},
    }
    payload.unlink()
    assert check_json(exe, args, 7, version=2, profile=profile) == {
        'kind': 'input_io', 'location': {'kind': 'none'},
    }
    payload.write_bytes(b'\x00\xff')
    assert check_json(exe, [*args[:-1], 0], 5, version=2, profile=profile)['kind'] == 'fuel'
    for rejected in (
        ['check', '--project', manifest, '--input', payload],
        ['run', '--project', manifest, '--input'],
        [*args, '--input', payload],
        [*args, '--stdin'],
        [*stdin_args, '--input', payload],
        [*stdin_args, '--stdin'],
        ['check', '--project', manifest, '--stdin'],
    ):
        invoke(exe, rejected, 2)
    invoke(exe, ['run', '--project', manifest], 3)

    payload.unlink()
    source.write_bytes(b'module app;pub fn i32 chosen(ref u8[] data){return true;}')
    bad = check_json(exe, args, 3, version=2)
    assert bad['kind'] == 'type' and bad['location']['path'] == source.name, bad
    stdin_bad = check_json(exe, stdin_args, 3, version=2, stdin=subprocess.DEVNULL)
    assert stdin_bad == bad, stdin_bad
    config['requires'] = ['host.demo.read']
    manifest.write_text(json.dumps(config), encoding='utf-8')
    source.unlink()
    assert check_json(exe, args, 4, version=2) == {
        'kind': 'unavailable', 'location': {'kind': 'none'},
    }
    assert check_json(exe, stdin_args, 4, version=2, stdin=subprocess.DEVNULL) == {
        'kind': 'unavailable', 'location': {'kind': 'none'},
    }
    print('PASS: project file/pipe input, disk stdin, 0/3/4097/1048576-byte boundaries, Fuel and denials')


def check_project_input_entry(exe, folder):
    manifest = folder / 'entry-input.json'
    source = folder / 'entry-input.brc'
    manifest.write_text(json.dumps({
        'schema': 'brownie.project/0.3', 'name': 'binary',
        'entry': {'module': 'app', 'function': 'chosen'},
        'sources': [{'module': 'app', 'path': source.name}], 'requires': [],
    }), encoding='utf-8')
    ordinary = ['check', '--project', manifest]
    entry_input = [*ordinary, '--entry-input']
    profile = 'brownie.m2-reference/1'
    assert b'check --project FILE [--entry-input]' in invoke(exe, ['--help'], 0).stdout
    source.write_bytes(b'module app;pub fn i32 chosen(ref u8[] data){return data[0] as i32;}')
    assert check_json(exe, entry_input, 0, version=2, profile=profile, stdin=subprocess.DEVNULL) is None
    assert check_json(exe, entry_input, 0, profile=profile) is None
    assert check_json(exe, ordinary, 3, version=2)['kind'] == 'type'
    assert check_json(exe, ['run', '--project', manifest, '--stdin', '--fuel', 16000000],
                      5, version=2, profile=profile, input_bytes=b'')['kind'] == 'bounds'
    for rejected in ([*entry_input, '--entry-input'], [*entry_input, '--isolated'],
                     [*entry_input, '--policy', 'missing.json'],
                     [*entry_input, '--input', 'missing.bin'], [*entry_input, '--stdin'],
                     ['run', '--project', manifest, '--entry-input']):
        result = invoke(exe, rejected, 2)
        assert not result.stdout and b'browniec: usage' in result.stderr, result

    for signature in (b'()', b'(ref mut u8[] data)'):
        source.write_bytes(b'module app;pub fn i32 chosen' + signature + b'{return 77;}')
        assert check_json(exe, entry_input, 3, version=2)['kind'] == 'type'
    source.write_bytes(b'module app;pub fn i32 chosen(){return 77;}')
    assert check_json(exe, ordinary, 0) is None
    print('PASS: project shared-byte entry compiled without input acquisition or guest execution')


def check_source_manifest(exe, folder):
    app = b'module app;import util::math as math;pub fn i32 start(){return math::divide(0);}\r\n'
    math = b'module util::math;pub fn i32 divide(i32 by){return 42/by;} // x\r\n'
    rows = [{'module': 'app', 'path': 'src/app.brc'},
            {'module': 'util::math', 'path': 'src/math.brc'}]
    config = {'schema': 'brownie.project/0.3', 'name': 'manifest',
              'entry': {'module': 'app', 'function': 'start'}, 'sources': rows, 'requires': []}
    projects = []
    for index, name in enumerate(('first', 'relocated')):
        root = folder / name
        (root / 'src').mkdir(parents=True)
        (root / 'src/app.brc').write_bytes(app)
        (root / 'src/math.brc').write_bytes(math)
        manifest = root / 'project.json'
        manifest.write_text(json.dumps(config | {'sources': rows[::1 if index == 0 else -1]}),
                            encoding='utf-8')
        projects.append(manifest)

    def read(project, *flags):
        args = ['check', '--project', project, '--source-manifest', '--json', *flags]
        observed = invoke(exe, args, 0)
        assert not observed.stderr and observed.stdout.endswith(b'\n'), observed
        assert len(observed.stdout.splitlines()) == 1, observed
        return observed.stdout, json.loads(observed.stdout)

    expected = {'schema': 'browniec.source-manifest/v1', 'command': 'check', 'status': 'checked',
                'sources': [row | {'sha256': hashlib.sha256(source).hexdigest()}
                            for row, source in zip(rows, (app, math))]}
    original, record = read(projects[0])
    assert record == expected and read(projects[1])[0] == original
    assert check_json(exe, ['run', '--project', projects[0], '--fuel', 16000000],
                      5)['kind'] == 'zero_divisor'

    member = projects[1].parent / 'src/math.brc'
    modified = math.replace(b'// x', b'// y')
    member.write_bytes(modified)
    expected['sources'][1]['sha256'] = hashlib.sha256(modified).hexdigest()
    assert read(projects[1])[1] == expected
    member.write_bytes(b'module util::math;pub fn i32 divide(i32 by){return true;}')
    args = ['check', '--project', projects[1], '--source-manifest']
    assert check_json(exe, args, 3)['kind'] == 'type'
    member.unlink()
    assert check_json(exe, args, 7)['kind'] == 'input_io'

    (projects[0].parent / 'src/app.brc').write_bytes(
        b'module app;pub fn i32 start(ref u8[] data){return data[0] as i32;}')
    assert read(projects[0], '--entry-input')[1]['sources'][0]['sha256'] == hashlib.sha256(
        (projects[0].parent / 'src/app.brc').read_bytes()).hexdigest()
    for flags in ([], ['--isolated'], ['--policy', 'missing.json'], ['--source-manifest']):
        assert b'browniec: usage' in invoke(exe, [*args, *flags], 2).stderr
    assert check_json(exe, args, 2, version=2)['kind'] == 'usage'
    print('PASS: checked source manifest is deterministic, hashes original bytes and omits failed projects')


def inspect_json(exe, source, *options, exit_code=0, schema='browniec.limits/v1'):
    ran = invoke(exe, ['inspect', source, *options], exit_code)
    assert not ran.stderr and len(ran.stdout.splitlines()) == 1 and ran.stdout.endswith(b'\n'), ran
    obj = json.loads(ran.stdout)
    assert type(obj) is dict and obj['schema'] == schema and obj['command'] == 'inspect', obj
    return obj


def check_host_fixture_authoring(exe, folder):
    root = folder / 'typed-project-fixtures'
    check, run = make_host_project(root)
    catalog, policy, config = check[4], check[6], check[8]
    typed = root / 'typed.json'

    def save(path, value):
        path.write_text(json.dumps(value, separators=(',', ':')), encoding='utf-8')

    def convert(rows, catalog_file=catalog, code=0):
        save(typed, {'replies': rows, 'schema': 'brownie.host-replies.typed/1'})
        result = invoke(exe, ['host-fixture', catalog_file, typed], code)
        if code:
            assert not result.stdout and result.stderr, result
            return None
        assert not result.stderr and result.stdout.endswith(b'\n'), result
        assert json.loads(result.stdout)['schema'] == 'brownie.host-replies/1'
        return result.stdout

    def row(argument, answer):
        return {'reply': answer, 'request': [argument], 'import_id': 0}

    first = root / 'first.json'
    second = root / 'second.json'
    wrong = root / 'wrong.json'
    first.write_bytes(convert([row(41, {'ok': 42})]))
    assert json.loads(first.read_bytes()) == json.loads(run[-1].read_bytes())
    second.write_bytes(convert([row(41, {'ok': 43})]))
    wrong.write_bytes(convert([row(99, {'ok': 42})]))
    for invalid in ([row(True, {'ok': 42})], [row(41, {'err': -1})],
                    [row(41, {'fatal': False})], [row(41, {'ok': 2147483648})],
                    [row(41, {'ok': 42}), row(41, {'ok': 43})]):
        convert(invalid, code=2)

    edge_catalog = root / 'edge-catalog.json'
    definition = json.loads(catalog.read_bytes())
    definition['imports'][0].update(parameters=['bool', 'u8', 'i32', 'i64', 'u32', 'usize', 'ref u8[]'],
                                    result='Result<brownie::bytes::Buffer,u32>')
    save(edge_catalog, definition)
    fields = [True, 255, -(1 << 31), -(1 << 63), (1 << 32) - 1, (1 << 64) - 1, [0, 200, 255]]
    alternate = [False, *fields[1:]]
    edge_rows = [{'import_id': 0, 'request': request, 'reply': reply}
                 for request, reply in ((fields, {'ok': [0, 255]}),
                                        (alternate, {'err': (1 << 32) - 1}),
                                        ([True, 0, *fields[2:]], {'fatal': True}))]
    encoded = json.loads(convert(edge_rows, edge_catalog))['replies']

    def tlv(tag, payload):
        return bytes([tag, 0, 0, 0]) + len(payload).to_bytes(4, 'little') + payload

    expected = b'\x07\x00' + b''.join(tlv(tag, payload) for tag, payload in enumerate(
        (b'\x01', b'\xff', b'\x00\x00\x00\x80', b'\x00'*7+b'\x80',
         b'\xff'*4, b'\xff'*8, b'\x00\xc8\xff'), 1))
    assert bytes.fromhex(encoded[0]['request_hex']) == expected, encoded
    for result, kind, reply in zip(encoded, (0, 1, 2), (tlv(7,b'\x00\xff'), tlv(5,b'\xff'*4), b'')):
        assert result['kind'] == kind and bytes.fromhex(result['reply_hex']) == reply, result
    convert([edge_rows[0] | {'request': [*fields[:5], 1 << 64, fields[6]]}], edge_catalog, code=2)

    cases = root / 'cases.json'
    before = {'input': 'none', 'expect_return': 77, 'host_replies': first.name}
    after = {'input': 'none', 'expect_return': 78, 'host_replies': second.name}
    command = ['test-project', check[2], cases, '--cases-v2', '--policy', policy, '--run', config, '--catalog', catalog]

    def run_cases(rows, code, *flags):
        save(cases, {'schema': 'brownie.test-project/2', 'cases': rows})
        result = invoke(exe, [*command, *flags], code, cwd=root)
        assert not result.stdout, result
        return result.stderr

    assert run_cases([before, after], 0) == b'test-project: 2 cases passed\n'
    assert run_cases([before, {'input': 'none', 'expect_return': 78}], 0, '--host-replies', second) == b'test-project: 2 cases passed\n'
    assert b'case 2: import 0 request argument 1 differs' in run_cases([before, after | {'host_replies': wrong.name}], 1)
    assert run_cases([before, {'input': 'none', 'expect_error': 'unavailable', 'host_replies': wrong.name}], 0) == b'test-project: 2 cases passed\n'
    assert b'test-project: row 2:' in run_cases([before, after | {'host_replies': 'missing.json'}], 7)
    assert b'test-project: row 2:' in run_cases([before, {'input': 'none', 'expect_return': 78}], 2)
    payload = root / 'sample.bin'
    payload.write_bytes(b'A\x00')
    project = root / 'pure'
    shutil.copytree(CONFIGURED, project)
    save(cases, {'schema': 'brownie.test-project/2', 'cases': [
        {'input': f'file:{payload.name}', 'expect_return': 77, 'output_hex': '4100'}]})
    pure = invoke(exe, ['test-project', project/'project.json', cases, '--cases-v2',
                        '--policy', project/'policy.json', '--run', project/'run.json'], 0, cwd=root)
    assert not pure.stdout and pure.stderr == b'test-project: 1 cases passed\n', pure
    print('PASS: typed fixture encoding, independent wire vectors, per-case replay, and argument diagnostics')


def check_test_project(exe, folder):
    project = folder / 'batch'
    shutil.copytree(CONFIGURED, project)
    fixture = folder / 'cases.tsv'
    payload = folder / 'payload data.bin'
    payload.write_bytes(b'A\x00\xff')
    (folder / 'empty.bin').write_bytes(b'')
    (project / 'app.brc').write_bytes(
        b'module app; pub fn i32 transform(ref u8[] data){'
        b'output::emit(ref data); return 77/(data[0] as i32);}'
    )
    args = ['test-project', project / 'project.json', fixture,
            '--policy', project / 'policy.json', '--run', project / 'run.json']
    fixture.write_bytes(b'file:payload data.bin\treturn\t1\t4100ff\r\n'
                        b'file:empty.bin\terror\tbounds\n'
                        b'stdin\treturn\t1\t4100ff')
    result = invoke(exe, args, 0, cwd=folder, input_bytes=payload.read_bytes())
    assert not result.stdout and result.stderr == b'test-project: 3 cases passed\n', result

    for row, message in (
        (b'file:payload data.bin\treturn\t3', b'expected return 3, got return 1'),
        (b'file:payload data.bin\terror\tbounds', b'expected error bounds, got return 1'),
        (b'file:empty.bin\treturn\t1', b'expected return 1, got error bounds'),
        (b'file:payload data.bin\treturn\t1\t4110ff', b'output differs at byte 1'),
        (b'file:payload data.bin\treturn\t1\t4100', b'output differs at byte 2'),
    ):
        fixture.write_bytes(b'file:empty.bin\terror\tbounds\n' + row +
                            b'\nfile:must-not-open.bin\treturn\t1\n')
        result = invoke(exe, args, 1, cwd=folder)
        assert not result.stdout and result.stderr == b'test-project: row 2: ' + message + b'\n', result

    fixture.write_bytes(b'file:missing.bin\terror\tinput_io\n')
    result = invoke(exe, args, 7, cwd=folder)
    assert b'test-project: row 1:' in result.stderr and b'input_io' in result.stderr, result

    for content, number in (
        (b'stdin\treturn\t1\nstdin\treturn\t1', 2),
        (b'none\treturn\t2147483648', 1),
        (b'none\treturn\t0\tAa', 1),
        (b'none\terror\tunknown', 1),
        (b'none\terror\tbounds\t', 1),
        (b'none\treturn\t0\n' * 65, 65),
    ):
        fixture.write_bytes(content)
        result = invoke(exe, [args[0], 'unopened.json', *args[2:]], 2, cwd=folder)
        assert not result.stdout and f'test-project: row {number}:'.encode() in result.stderr, result
    fixture.write_bytes(b'x' * 65537)
    invoke(exe, args, 2, cwd=folder)
    invoke(exe, [*args[:3], '--catalog', 'missing'], 2, cwd=folder)

    _, host_args = make_host_project(folder / 'batch-host', bounded_transport=True)
    host = ['test-project', host_args[2], fixture, *host_args[3:]]
    fixture.write_bytes(b'none\treturn\t77\t\n' * 64)
    result = invoke(exe, host, 0, cwd=folder)
    assert not result.stdout and result.stderr == b'test-project: 64 cases passed\n', result
    replies = host[-1]
    replies.write_text(json.dumps(json.loads(replies.read_bytes()) | {'replies': []}), encoding='utf-8')
    fixture.write_bytes(b'none\terror\tunavailable\n')
    result = invoke(exe, host, 0, cwd=folder)
    assert not result.stdout and result.stderr == b'test-project: 1 cases passed\n', result
    print('PASS: project batches, binary file and stdin, fresh host instances, limits and first mismatch')


def check_capabilities(exe, folder, *, linux_configured_isolation=False):
    windows = os.name == 'nt'
    report = invoke(exe, ['inspect', '--capabilities', '--json'], 0, cwd=folder)
    assert not report.stderr and report.stdout.endswith(b'\n') and len(report.stdout.splitlines()) == 1, report
    assert json.loads(report.stdout) == {
        'schema': 'browniec.capabilities/v1', 'command': 'inspect',
        'platform': 'windows' if windows else 'linux',
        'project': {'manifest_sources': 32, 'ordinary_sources': 16, 'ordinary_source_bytes': 4096},
        'byte_input': {'ordinary_source': True, 'ordinary_project': True, 'configured_project': True,
                       'catalog_project': True, 'catalog_source': False},
        'output': {'configured_project_file': True, 'grant_required': True},
        'project_buffer_output': {
            'check': True, 'run': True, 'scope': 'trusted-project', 'input_required': True,
            'max_source_files': 4, 'max_source_bytes': 4096, 'isolated_run': not windows,
        },
        'buffer_output': {
            'check': True, 'run': True, 'scope': 'trusted-single-file', 'option': '--buffer-output',
            'max_source_bytes': 4096, 'max_input_bytes': 65536, 'max_output_bytes': 65536,
            'max_storage_bytes': 1048576, 'max_compile_fuel': 100000000,
            'max_compile_types': 64, 'max_compile_depth': 128,
            'max_compile_working_bytes': 67108864, 'compile_deadline_ms': 2000,
        },
        'host': {'replies': True, 'process_adapter': True},
        'isolation': {'available': True, 'ordinary_byte_input': not windows,
                      'configured_project_byte_input': windows or linux_configured_isolation,
                      'common_configured_project': True,
                      'configured_project_replay': True, 'configured_project_16k': True,
                      'project_process_adapter': True,
                      'eval_i64': True, 'eval_i32': True,
                      'test_i32': False, 'test_i64': True,
                      'unavailable_reason': None},
    }, report
    profiles = invoke(exe, ['inspect', '--project-profiles', '--json'], 0, cwd=folder)
    assert not profiles.stderr and profiles.stdout.endswith(b'\n') and len(profiles.stdout.splitlines()) == 1, profiles
    assert json.loads(profiles.stdout) == {
        'schema': 'browniec.project-profiles/v1', 'command': 'inspect',
        'profiles': [
            {'id': 'ordinary', 'option': None, 'source_files': 16, 'total_source_bytes': 4096},
            {'id': 'expanded', 'option': '--project-32', 'source_files': 32, 'total_source_bytes': 4096},
            {'id': 'trusted-16k', 'option': '--project-16k', 'source_files': 16, 'total_source_bytes': 16384},
        ],
    }, profiles
    invoke(exe, ['inspect', '--project-profiles', '--json-v2'], 2, cwd=folder)
    package_version = tomllib.loads((ROOT / 'fairy.toml').read_text(encoding='utf-8'))['package']['version']
    release = invoke(exe, ['inspect', '--release', '--json'], 0, cwd=folder)
    assert not release.stderr and len(release.stdout.splitlines()) == 1, release
    assert json.loads(release.stdout) == {
        'schema': 'browniec.release/v1', 'version': package_version,
        'capabilities': json.loads(report.stdout), 'project_profiles': json.loads(profiles.stdout)['profiles'],
        'interactive_console': True,
        'console_commands': ['check', 'test', 'run'],
        'console_projects': True,
        'c_sdk': {'abi_revision': 2, 'separate_package': True, 'trusted_host_only': True},
    }, release
    if tuple(map(int, package_version.split('.'))) >= (0, 39, 0):
        discovery = invoke(exe, ['inspect', '--release', '--json-v2'], 0, cwd=folder)
        assert not discovery.stderr and len(discovery.stdout.splitlines()) == 1, discovery
        target = 'windows' if windows else 'linux'
        commands = ['--help', '--version', 'catalog-diff', 'catalog-hash', 'check', 'check-session',
                    'console', 'eval-i32', 'eval-i64', 'host-fixture', 'inspect', 'run', 'test-i32',
                    'test-i64', 'test-project']
        runtimes = ([{'os': 'Windows 11 Pro', 'build': '26300', 'environment': 'native'}] if windows else [
            {'os': 'Debian 13.8', 'kernel': '6.12.121+deb13-cloud-amd64', 'glibc': '2.41',
             'page_bytes': 4096, 'filesystem': 'ext4', 'environment': 'QEMU/KVM'},
            {'os': 'Ubuntu 26.04.1', 'kernel': '6.18.58.1-microsoft-standard-WSL2', 'glibc': '2.43',
             'page_bytes': 4096, 'filesystem': 'ext4', 'environment': 'WSL2'},
        ])
        assert json.loads(discovery.stdout) == {
            **json.loads(release.stdout), 'schema': 'browniec.release/v2',
            'package': {'id': target + '-cli', 'target': target + '/amd64', 'commands': commands},
            'verified_runtimes': runtimes,
        }, discovery
        invoke(exe, ['inspect', '--release', '--json-v2', '--json'], 2, cwd=folder)
    else:
        invoke(exe, ['inspect', '--release', '--json-v2'], 2, cwd=folder)
    invoke(exe, ['inspect', '--capabilities', '--json-v2'], 2, cwd=folder)
    help_text = invoke(exe, ['--help'], 0)
    assert b'browniec inspect --capabilities --json\n' in help_text.stdout, help_text
    assert b'browniec inspect --project-profiles --json\n' in help_text.stdout, help_text
    assert b'browniec inspect --release --json\n' in help_text.stdout, help_text
    assert b'browniec inspect --release --json-v2\n' in help_text.stdout, help_text
    buffer = json.loads(report.stdout)['buffer_output']
    assert (b'run --project FILE --isolated --buffer-output LIMIT' in help_text.stdout) == (not windows)
    maximum = buffer['max_output_bytes']
    assert f"--compile-fuel N: 0..{buffer['max_compile_fuel']}".encode() in help_text.stdout
    assert f'--buffer-output LIMIT: trusted local sources, 0..{maximum} bytes'.encode() in help_text.stdout
    for command, limit in [('check', 0), ('run', maximum), ('run', maximum + 1)]:
        assert f'browniec {command} --project FILE --buffer-output LIMIT'.encode() in help_text.stdout
        assert f'browniec {command} SOURCE --buffer-output LIMIT'.encode() in help_text.stdout
        args = ['inspect', '--route', '--', command, 'missing.brc', '--json-v2', buffer['option'], limit]
        route = json.loads(invoke(exe, args, 0 if limit <= maximum else 2, cwd=folder).stdout)
        if limit <= maximum:
            assert route['route'] == 'buffer-output' and route['limits']['total_source_bytes'] == buffer['max_source_bytes']
        else:
            assert route['error']['reason'] == 'output_options'
    assert b'--isolation-profile configured-project' in help_text.stdout, help_text
    eval_i32_help = b'browniec eval-i32 SOURCE N [--isolated]'
    assert eval_i32_help in help_text.stdout, help_text
    assert b'browniec eval-i64 SOURCE N [--isolated]' in help_text.stdout, help_text
    assert b'browniec test-i32 SOURCE CASES [--fuel N] [--json]\n' in help_text.stdout, help_text
    assert b'browniec test-i64 SOURCE CASES [--fuel N] [--isolated]\n' in help_text.stdout, help_text
    adapter_lines = [line for line in help_text.stdout.splitlines() if b'--host-adapter' in line]
    assert any(line.startswith(b'browniec run --project ') for line in adapter_lines), help_text
    assert any(line.startswith(b'browniec run --project FILE --isolated ') for line in adapter_lines), help_text
    assert any(line.startswith(b'browniec run SOURCE ') for line in adapter_lines) == windows, help_text
    assert (b'browniec check SOURCE --isolated' in help_text.stdout) == windows, help_text
    assert (b'browniec run SOURCE --isolated (--input FILE|--stdin)' in help_text.stdout) != windows, help_text

    # The new invocation needs neither a path nor a project. The same token
    # remains a source filename when the original IR grammar is selected.
    (folder / '--capabilities').write_bytes(b'module main; fn i32 main(){ return 77; }')
    named = invoke(exe, ['inspect', '--capabilities', '--ir', '--json'], 0, cwd=folder)
    assert not named.stderr and json.loads(named.stdout)['schema'] == 'browniec.ir/v1', named
    print('PASS: file-free CLI capability report, platform gates and original inspect grammar')


def check_option_preflight(exe, folder):
    missing = folder / 'missing-preflight'
    source = [missing]
    project = ['--project', missing]
    settings = ['--policy', missing, '--run', missing]
    catalog = ['--catalog', missing]
    replies = ['--host-replies', missing]
    adapter = ['--host-adapter', '1', '1', missing]
    cases = (
        (['check', *project, '--entry-input', '--isolated'], 2),
        (['check', *project, '--effective-config', '--source-manifest', *settings], 2),
        (['run', *source, *settings], 2),
        (['run', *source, *settings, *catalog, *replies, '--stdin'], 2),
        (['run', *project, *settings, *catalog, *replies, '--fuel', '256'], 2),
        (['run', *project, *settings, *catalog, *replies, *adapter], 2 if os.name == 'nt' else 4),
        (['run', *project, '--isolated', '--policy', missing], 2 if os.name == 'nt' else 4),
        (['run', *project, '--isolated', '--input', missing], 4),
    )
    for args, code in cases:
        kind = 'usage' if code == 2 else 'unavailable'
        assert check_json(exe, args, code) == {'kind': kind, 'byte_offset': 0}, args
        assert check_json(exe, args, code, version=2) == {'kind': kind, 'location': {'kind': 'none'}}, args
    print('PASS: CLI option diagnostics precede source, policy and payload acquisition')


def check_route_preflight(exe, folder):
    missing = folder / 'missing-route'
    output = folder / 'route-output'
    output.write_bytes(b'do not replace')
    platform = 'windows' if os.name == 'nt' else 'linux'
    header = {'schema': 'browniec.route/v1', 'platform': platform}
    project = ['--project', missing]
    settings = ['--policy', missing, '--run', missing]
    isolation = ['--isolation-profile', 'configured-project']
    replay = ['--isolation-profile', 'configured-project-replay']
    host = ['--catalog', missing, '--host-replies', missing]

    def inspect(args, status=0):
        ran = invoke(exe, ['inspect', '--route', '--', *args], status,
                     cwd=folder, stdin=subprocess.DEVNULL)
        assert not ran.stderr and ran.stdout.endswith(b'\n') and len(ran.stdout.splitlines()) == 1, ran
        return json.loads(ran.stdout)

    cases = (
        (['check', missing], 'check', 'source', None, None, 1, 4096),
        (['check', missing, '--entry-input'], 'check', 'source-input', None, None, 1, 4096),
        (['check', *project], 'check', 'project', 'ordinary', None, 16, 4096),
        (['check-session', *project], 'check-session', 'check-session', 'ordinary', None, 16, 4096),
        (['check-session', *project, '--cache-entries', '4'],
         'check-session', 'check-session', 'ordinary', None, 16, 4096),
        (['check', *project, '--project-32'], 'check', 'project', 'expanded', None, 32, 4096),
        (['run', *project, '--project-16k', '--stdin', '--json-v2'],
         'run', 'project', 'trusted-16k', None, 16, 16384),
        (['run', *project, *settings, *isolation, '--input', missing, '--output', output, '--json-v2'],
         'run', 'brokered-project', 'ordinary', 'configured-project', 16, 4096),
        (['run', *project, *settings, *replay, *host, '--json-v2'],
         'run', 'brokered-project', 'ordinary', 'configured-project-replay', 16, 4096),
        (['run', missing, '--interactive'], 'run', 'console', None, None, 1, 4096),
        (['console', 'check', *project], 'console-check', 'console', 'ordinary', None, 16, 4096),
        (['console', 'test', *project, missing, missing], 'console-test', 'console', 'ordinary', None, 16, 4096),
        (['console', 'run', missing, '--timeout-ms', '20'], 'console-run', 'console', None, None, 1, 4096),
        (['eval-i32', missing, '2147483647'], 'eval-i32', 'evaluate', None, None, 1, 4096),
        (['eval-i64', missing, str(I64_VECTORS[0]), '--json-v2', '--fuel', '0'],
         'eval-i64', 'evaluate', None, None, 1, 4096),
        (['eval-i64', *project, '9007199254740993', '--json'],
         'eval-i64', 'evaluate-project', 'scalar-i64', None, 4, 16384),
        (['eval-i64', missing, str(I64_VECTORS[1]), '--isolated'],
         'eval-i64', f'{platform}-scalar-worker', None, 'legacy', 1, 4096),
        (['test-i32', missing, missing], 'test-i32', 'scalar-test', None, None, 1, 4096),
        (['test-i32', missing, missing, '--json'], 'test-i32', 'scalar-test', None, None, 1, 4096),
        (['test-i64', missing, missing, '--fuel', '16000000'],
         'test-i64', 'scalar-test', None, None, 1, 4096),
        (['test-i64', missing, missing, '--isolated', '--fuel', '16000000'],
         'test-i64', f'{platform}-scalar-worker', None, 'legacy', 1, 4096),
    )
    isolated_i32 = ['eval-i32', missing, '1', '--isolated', '--json-v2']
    route_i32 = 'evaluate' if platform == 'windows' else 'linux-scalar-worker'
    cases += ((isolated_i32, 'eval-i32', route_i32, None, 'legacy', 1, 4096),)
    for args, command, route, profile, worker, files, byte_limit in cases:
        assert inspect(args) == {
            **header, 'status': 'accepted', 'command': command, 'route': route,
            'source_kind': 'project' if profile else 'source', 'project_profile': profile,
            'isolation_profile': worker, 'limits': {'source_files': files, 'total_source_bytes': byte_limit},
        }, args

    rejections = (
        (['run', *project, '--project-32', '--project-16k'], 2, 'project_16k_options', None),
        (['run', *project, *settings, *isolation, '--stdin', '--catalog', missing],
         2, 'configured_project_isolation_options', None),
        (['run', *project, *settings, *replay, '--stdin', '--json-v2'],
         2, 'configured_project_isolation_options', None),
        (['run', missing, '--interactive', '--json-v2'], 2, 'interactive_options', None),
        (['run', missing, '--timeout-ms', '20'], 2, 'interactive_options', None),
        (['run', missing, '--timeout-ms', '0'], 2, 'invalid_timeout', 3),
        (['run', missing, '--fuel', '-1'], 2, 'invalid_fuel', 3),
        (['check', missing, '--unknown'], 2, 'invalid_or_conflicting_option', 2),
        (['check', '--project'], 2, 'missing_source', 2),
        (['check-session'], 2, 'missing_source', 1),
        (['check-session', missing], 2, 'invalid_or_conflicting_option', 1),
        (['check-session', '--project'], 2, 'missing_source', 2),
        (['check-session', *project, '--json'], 2, 'invalid_or_conflicting_option', 3),
        (['check-session', *project, '--cache-entries'], 2, 'invalid_or_conflicting_option', 4),
        (['check-session', *project, '--cache-entries', '0'], 2, 'invalid_or_conflicting_option', 4),
        (['check-session', *project, '--cache-entries', '5'], 2, 'invalid_or_conflicting_option', 4),
        (['check-session', *project, '--cache-entries', '11'], 2, 'invalid_or_conflicting_option', 4),
        (['check-session', *project, '--cache-entries', '2', '--cache-entries', '3'],
         2, 'invalid_or_conflicting_option', 5),
        (['eval-i32', missing, '2147483648'], 2, 'invalid_i32', 2),
        (['eval-i64'], 2, 'missing_source', 1),
        (['eval-i64', missing], 2, 'missing_scalar_value', 2),
        (['eval-i64', '--project'], 2, 'missing_source', 2),
        (['eval-i64', *project], 2, 'missing_scalar_value', 3),
        (['eval-i64', *project, 'invalid'], 2, 'invalid_i64', 3),
        (['eval-i64', *project, '1', '--isolated'], 2, 'invalid_or_conflicting_option', 4),
        (['eval-i64', missing, str(I64_VECTORS[1] + 1)], 2, 'invalid_i64', 2),
        (['eval-i64', missing, 'bad', '--json-v2', '--fuel', '-1'], 2, 'invalid_fuel', 5),
        (['eval-i64', missing, 'bad', '--unknown', '--json'], 2, 'invalid_or_conflicting_option', 3),
        (['eval-i64', missing, '1', '--isolated', '--isolated'], 2, 'invalid_or_conflicting_option', 4),
        (['eval-i64', missing, '1', '--json', '--json-v2'], 2, 'invalid_or_conflicting_option', 4),
        (['test-i32'], 2, 'missing_source', 1),
        (['test-i64', missing], 2, 'missing_cases', 2),
        (['test-i32', missing, missing, '--fuel'], 2, 'invalid_or_conflicting_option', 3),
        (['test-i64', missing, missing, '--fuel', '16000001'], 2, 'invalid_fuel', 4),
        (['test-i64', missing, missing, '--isolated', '--fuel', '16000001'], 2, 'invalid_fuel', 5),
        (['test-i64', missing, missing, '--isolated', '--isolated'], 2, 'invalid_or_conflicting_option', 4),
        (['test-i32', missing, missing, '--isolated'], 2, 'invalid_or_conflicting_option', 3),
        (['test-i32', missing, missing, '--fuel', '1', '--fuel', '2'], 2, 'invalid_or_conflicting_option', 5),
        (['console', 'run', *project, '--timeout-ms', '0'], 2, 'invalid_timeout', 5),
        (['run', *project, '--isolated', '--input', missing], 4, 'unavailable_on_platform', None),
    )
    for args, status, reason, argument in rejections:
        kind = 'usage' if status == 2 else 'unavailable'
        assert inspect(args, status) == {
            **header, 'status': 'rejected', 'error': {'kind': kind, 'reason': reason, 'argument': argument},
        }, args
        if args[0] == 'check-session':
            invoke(exe, args, status, cwd=folder, stdin=subprocess.DEVNULL)

    direct_i32 = check_json(exe, isolated_i32[:-1], 7, version=2)
    assert direct_i32['kind'] == 'input_io', direct_i32

    text_failures = (
        ['eval-i64', missing, 'bad', '--unknown', '--json'],
        ['test-i32', missing, missing, '--fuel'],
        ['test-i64', missing, missing, '--fuel', '16000001'],
        ['test-i64', missing, missing, '--isolated', '--isolated'],
    )
    for args in text_failures:
        ran = invoke(exe, args, 2, cwd=folder)
        assert not ran.stdout and ran.stderr == b'browniec: usage\n', ran
    ran = invoke(exe, ['eval-i64', missing, 'bad', '--json-v2', '--fuel', '-1'], 2, cwd=folder)
    assert not ran.stderr and json.loads(ran.stdout) == {
        'schema': 'browniec.scalar-result/v1', 'command': 'eval-i64', 'status': 'error',
        'return_i64': None, 'error': {'kind': 'usage', 'location': {'kind': 'none'}},
    }, ran

    with subprocess.Popen([exe, 'inspect', '--route', '--', 'check-session', *project],
                          cwd=folder, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as probe:
        try:
            # Keep stdin open and empty until preflight exits.
            assert probe.wait(timeout=15) == 0
            assert json.loads(probe.stdout.read()) == inspect(['check-session', *project])
            assert probe.stderr.read() == b''
        finally:
            if probe.poll() is None:
                probe.kill()

    old_error = check_json(exe, rejections[-1][0], 4, version=2)
    assert old_error == {'kind': 'unavailable', 'location': {'kind': 'none'}}, old_error
    assert not missing.exists() and output.read_bytes() == b'do not replace'
    print('PASS: route preflight shares live option and platform checks without opening files or stdin')


def check_inspection_limits(exe, folder):
    path = folder / 'limits.brc'
    ceilings = {'source_bytes': 4096, 'instructions': 256, 'functions': 16, 'registers': 128}
    for count in (15, 16, 17):
        raw = ('module main; fn i32 main(){ return 1/0; }\n' +
               ''.join(f'fn i32 helper{i}(){{ return {i}; }}\n' for i in range(count - 1))).encode()
        if count == 16:
            raw = raw.ljust(4096, b' ')
        path.write_bytes(raw)
        if count == 17:
            obj = inspect_json(exe, path, '--limits', '--json', exit_code=3)
            assert obj['status'] == 'error' and obj['error']['kind'] == 'compile_limit', obj
            assert 'limits' not in obj, obj
            continue
        result = inspect_json(exe, path, '--json', '--limits')
        ir = inspect_json(exe, path, '--ir', '--json', schema='browniec.ir/v1')
        used = {'source_bytes': len(raw), 'instructions': ir['instruction_count'],
                'functions': len(ir['functions']), 'registers': ir['register_count']}
        assert used['functions'] == count
        expected = {key: {'used': value, 'limit': ceilings[key], 'remaining': ceilings[key] - value}
                    for key, value in used.items()}
        assert result['status'] == 'inspected' and result['error'] is None and result['limits'] == expected, result
        assert result['profile'] == ir['profile'], result
        # The divide by zero is reachable only when the VM executes the guest.
        invoke(exe, ['run', path], 5)

    path.write_bytes(b' ' * 4097)
    too_large = inspect_json(exe, path, '--limits', '--json', exit_code=3)
    assert too_large['error'] == {'kind': 'compile_limit', 'byte_offset': 4096}, too_large
    path.write_bytes(b'module main; fn i32 main(){ return b"abc"[0] as i32; }')
    retained = inspect_json(exe, path, '--limits', '--json')
    assert retained['profile'] == 'brownie.m2-reference/1' and retained['limits']['functions']['used'] == 1, retained
    for invalid in (('--limits', '--limits'), ('--limits', '--ir'), ('--limits', '--fuel', '1')):
        obj = inspect_json(exe, path, '--json', *invalid, exit_code=2)
        assert obj['error']['kind'] == 'usage', obj
    text = invoke(exe, ['inspect', path, '--limits'], 2)
    assert not text.stdout and b'usage' in text.stderr, text
    print('PASS: limits at 15/16/17 functions, 4096/4097 source bytes, and retained IR')


def check_stdin_deadlines(exe, folder):
    source = folder / 'stdin.brc'
    manifest = folder / 'stdin-project.json'
    manifest.write_text(json.dumps({
        'schema': 'brownie.project/0.3', 'name': 'stdin-test',
        'entry': {'module': 'main', 'function': 'main'},
        'sources': [{'module': 'main', 'path': source.name}], 'requires': [],
    }), encoding='utf-8')
    source.write_bytes(b'module main;pub fn i32 main(ref u8[] data){if(data.len==0){return 0;}return 2;}')
    commands = [
        ['run', source, '--stdin', '--fuel', 16000000],
        ['run', '--project', manifest, '--stdin', '--fuel', 16000000],
    ]
    profile = 'brownie.m2-reference/1'
    for args in commands:
        for data, length in ((b'', 0), (b'A\x00', 2)):
            assert check_json(exe, args, 0, version=2, profile=profile,
                              value=length, input_bytes=data) is None

    def open_pipe(args, timeout, partial=False):
        start = monotonic()
        command = [str(exe), *map(str, args), '--json-v2']
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as guest:
            try:
                if partial:
                    assert guest.stdin.write(b'A\x00') == 2
                    guest.stdin.flush()
                code = guest.wait(timeout=timeout)
                elapsed = monotonic() - start
                stdout = guest.stdout.read()
                stderr = guest.stderr.read()
            finally:
                if guest.poll() is None:
                    guest.kill()
        assert not stderr and stdout.endswith(b'\n') and len(stdout.splitlines()) == 1, (args, stdout, stderr)
        return code, json.loads(stdout), elapsed

    # Share the 30-second wall-clock wait while keeping both writers open.
    with ThreadPoolExecutor(max_workers=2) as pool:
        pending = [pool.submit(open_pipe, args, 45, True) for args in commands]
        for result in pending:
            code, obj, elapsed = result.result()
            assert elapsed >= 29 and code == 5 and obj == {
                'schema': 'browniec.result/v2', 'profile': profile, 'command': 'run',
                'status': 'error', 'return_i32': None,
                'error': {'kind': 'deadline', 'location': {'kind': 'none'}},
            }, (code, obj, elapsed)

    source.write_bytes(b'module main;pub fn i32 main(ref u8[] data){return true;}')
    for args in commands:
        code, obj, _ = open_pipe(args, 10)
        assert code == 3 and obj['return_i32'] is None and obj['error']['kind'] == 'type', (code, obj)
    print('PASS: both stdin routes enforce a deadline, accept EOF and report compile errors first')


def check_source_input(exe, folder):
    source = folder / 'source-input.brc'
    payload = folder / 'source-input.bin'
    profile = 'brownie.m2-reference/1'
    entry_input = ['check', source, '--entry-input']
    source.write_bytes(b'module main; pub fn i32 main(ref u8[] data){return data[0] as i32;}')
    assert check_json(exe, entry_input, 0, version=2, profile=profile, stdin=subprocess.DEVNULL) is None
    source.write_bytes(b'module main; pub fn i32 main(){return 77;}')
    assert check_json(exe, entry_input, 3, version=2)['kind'] == 'type'

    original = (b'module main; pub fn i32 main(ref u8[] data) {'
                b'if(data.len==0){return 0;}return data[data.len-1] as i32;}')
    source.write_bytes(original)
    payload.write_bytes(b'\x00\xff')
    args = ['run', source, '--fuel', 16000000]
    assert check_json(exe, [*args, '--input', payload], 0, value=255, profile=profile) is None
    assert check_json(exe, [*args, '--stdin'], 0, version=2, value=255, profile=profile,
                      input_bytes=b'\x00\xff') is None
    assert check_json(exe, [*args, '--stdin'], 0, version=2, value=0, profile=profile,
                      input_bytes=b'') is None
    invoke(exe, [*args, '--input', payload, '--stdin'], 2)
    invoke(exe, ['check', source, '--stdin'], 2)
    invoke(exe, ['eval-i32', source, 0, '--stdin'], 2)

    payload.unlink()
    missing = check_json(exe, [*args, '--input', payload], 7, version=2, profile=profile)
    assert missing == {'kind': 'input_io', 'location': {'kind': 'none'}}, missing
    source.write_bytes(b'module main; pub fn i32 main(ref u8[] data){return true;}')
    bad = check_json(exe, [*args, '--input', payload], 3, version=2)
    assert bad['kind'] == 'type' and bad['location']['kind'] == 'source_byte', bad
    source.write_bytes(b'\xff')
    lexical = check_json(exe, [*args, '--input', payload], 3, version=2)
    assert lexical == {'kind': 'lexical', 'location': {'kind': 'source_byte', 'offset': 0}}, lexical
    print('PASS: source-mode input entry check, binary file and pipe input, empty input and compile-first diagnostics')


def check_test_i32(exe, directory, identity, shipping):
    path = directory / 'scalar-cases.csv'
    args = ['test-i32', identity, path]

    def batch(cases, code, expected, *options, command=args):
        path.write_bytes(cases)
        ran = invoke(exe, [*command, *options], code)
        assert not ran.stdout and ran.stderr.splitlines() == [expected], ran

    batch(b'-2147483648,-2147483648\r\n2147483647,2147483647', 0,
          b'test-i32: 2 cases passed')
    cases = b'29999,3000\n30000,0\n' * 500
    shipping_args = ['test-i32', shipping, path]
    batch(cases, 0, b'test-i32: 1000 cases passed', '--fuel', 16000, command=shipping_args)
    batch(cases, 2, b'browniec: usage', '--fuel', 16001, command=shipping_args)
    batch(b'1,1\n2,1\n3,3\n', 1, b'test-i32: row 2: expected 1, got 2')
    for invalid in (b'', b'\n', b'2147483648,0', b'0,-2147483649', b'1,1,1',
                    b'0,0\x00', b'0,0' + b'0' * 30):
        batch(invalid, 2, b'test-i32: row 1: browniec: usage',
              command=['test-i32', directory / 'missing.brc', path])
    batch(b'1,1\n' * 1001, 2, b'test-i32: row 1001: browniec: usage')
    batch(b'0' * 34001, 2, b'browniec: usage')

    # Compare the exact guest exit and diagnostic across the first successful Fuel.
    for fuel in range(10):
        single = subprocess.run([str(exe), 'eval-i32', str(identity), '1', '--fuel', str(fuel)],
                                capture_output=True, timeout=10)
        if single.returncode == 0:
            assert single.stderr.splitlines() == [b'return_i32=1'], single
            batch(b'1,1\n2,2', 0, b'test-i32: 2 cases passed', '--fuel', fuel)
            assert fuel > 0
            break
        assert single.returncode == 5 and single.stderr.startswith(b'browniec: fuel'), single
        batch(b'1,1\n2,2', 5, b'test-i32: row 1: ' + single.stderr.rstrip(b'\r\n'),
              '--fuel', fuel)
    else:
        raise AssertionError('identity rule did not complete within 9 Fuel')

    trap = directory / 'scalar-trap.brc'
    trap.write_bytes(b'module main; fn i32 evaluate(i32 x) { return 12 / x; }\n')
    single = invoke(exe, ['eval-i32', trap, 0], 5)
    assert single.stderr.startswith(b'browniec: zero_divisor'), single
    batch(b'2,6\n0,0\n', 5, b'test-i32: row 2: ' + single.stderr.rstrip(b'\r\n'),
          command=['test-i32', trap, path])
    def report(data, code, *flags, source=identity):
        path.write_bytes(data)
        ran = invoke(exe, ['test-i32', source, path, '--json', *flags], code)
        assert not ran.stderr, ran
        result = json.loads(ran.stdout)
        assert result['schema'] == 'browniec.test-i32-report/v1' and result['exit_code'] == code, result
        return result

    coupon = ROOT / 'examples/coupon-checkout.brc'
    vectors = coupon.with_suffix('.csv').read_bytes()
    count = len(vectors.splitlines())
    assert report(vectors, 0, source=coupon) == {
        'schema': 'browniec.test-i32-report/v1', 'exit_code': 0, 'stage': 'complete',
        'passed': count, 'total': count, 'failed': 0, 'mismatches': [], 'omitted': 0,
        'row': None, 'error': None}
    mixed = report(b'-1,-1\n2,0\n3,3\n-4,1', 1)
    assert (mixed['passed'], mixed['failed'], mixed['error']) == (2, 2, None), mixed
    assert mixed['mismatches'] == [
        {'row': 2, 'input': 2, 'expected': 0, 'actual': 2},
        {'row': 4, 'input': -4, 'expected': 1, 'actual': -4}], mixed
    capped = report(b'-2147483648,2147483647\n' * 1000, 1)
    assert capped['failed'] == 1000 and capped['omitted'] == 984, capped
    assert [m['row'] for m in capped['mismatches']] == list(range(1, 17)), capped
    stopped = report(b'2,5\n3,4\n0,0\n1,12', 5, source=trap)
    assert (stopped['row'], stopped['error'], stopped['stage']) == (3, 'zero_divisor', 'execute'), stopped
    assert (stopped['total'], stopped['passed'], stopped['failed']) == (4, 1, 2), stopped
    assert stopped['mismatches'] == [{'row': 1, 'input': 2, 'expected': 5, 'actual': 6}], stopped
    invalid = report(b'1,1\nbad', 2)
    assert invalid['row'] == 2 and invalid['total'] is None and invalid['failed'] == 0, invalid
    assert report(b'1,1', 5, '--fuel', 0)['error'] == 'fuel'
    assert report(cases, 2, '--fuel', 16001)['stage'] == 'budget'
    assert report(b'1,1', 2, '--json')['stage'] == 'arguments'
    assert report(b'1,1', 7, source=directory / 'missing.brc')['stage'] == 'source'
    broken = directory / 'broken-scalar.brc'
    broken.write_bytes(b'module main; fn i32 evaluate(')
    assert report(b'1,1', 3, source=broken)['stage'] == 'compile'
    print('PASS: test-i32 batch, bounded CSV and Fuel, mismatches and guest diagnostics')


def check_scalar_batch_frames(exe, folder, bits):
    source = folder / f'scalar-frames-i{bits}.brc'
    cases = source.with_suffix('.csv')
    if bits == 32:
        source.write_bytes(b'module main; fn i32 helper(i32 x) { return x * 3; } '
                           b'fn i32 evaluate(i32 x) { '
                           b'if (x > 0) { return helper(x) + helper(x + 1); } return x - 7; }')
        cases.write_bytes(b'4,27\n-3,-10\n2,15\n0,-7\n' * 250)
    else:
        source.write_bytes(b'module main; fn i64 evaluate(i64 x) { return x + 1; }')
        cases.write_bytes(b'9007199254740993,9007199254740994\n-3,-2\n' * 500)
    command = f'test-i{bits}'
    ran = invoke(exe, [command, source, cases], 0)
    assert not ran.stdout and ran.stderr == f'{command}: 1000 cases passed\n'.encode('ascii'), ran


def check_scalar_i64(exe, folder):
    source = folder / 'scalar-i64.brc'
    prefix = b'module main; fn i64 evaluate(i64 x){'
    source.write_bytes(prefix + b'return x;}')
    minimum, maximum = -(1 << 63), (1 << 63) - 1
    schema = 'browniec.scalar-result/v1'
    for option, value in (('--json', minimum), ('--json-v2', maximum), ('--json', 9007199254740993)):
        ran = invoke(exe, ['eval-i64', source, value, option], 0)
        assert not ran.stderr
        assert json.loads(ran.stdout) == {
            'schema': schema, 'command': 'eval-i64', 'status': 'completed',
            'return_i64': str(value), 'error': None,
        }
    ran = invoke(exe, ['eval-i64', source, minimum], 0)
    assert not ran.stdout and ran.stderr.rstrip() == f'return_i64={minimum}'.encode()
    ran = invoke(exe, ['eval-i64', folder / 'missing.brc', maximum + 1, '--json'], 2)
    assert json.loads(ran.stdout)['error']['kind'] == 'usage'

    source.write_bytes(prefix + b'return x+1;}')
    for flags, value, kind in (([], maximum, 'overflow'), (['--fuel', '0'], 1, 'fuel')):
        ran = invoke(exe, ['eval-i64', source, value, '--json', *flags], 5)
        payload = json.loads(ran.stdout)
        assert payload['schema'] == schema and payload['status'] == 'error'
        assert payload['return_i64'] is None and payload['error']['kind'] == kind
        if kind == 'overflow':
            location = payload['error']['location']
            assert location['kind'] == 'source_byte'
            assert location['offset'] == len(prefix + b'return x'), location

    source.write_bytes(prefix + b'return x;}')
    cases = folder / 'scalar-i64.csv'
    args = ['test-i64', source, cases]
    for data, status, expected in (
        (f'{minimum},{minimum}\r\n{maximum},{maximum}'.encode(), 0, b'test-i64: 2 cases passed'),
        (f'1,1\n{maximum},0\n'.encode(), 1, f'test-i64: row 2: expected 0, got {maximum}'.encode()),
        (f'{maximum + 1},0\n'.encode(), 2, b'test-i64: row 1: browniec: usage'),
        (b'1,1\n' * 1001, 2, b'test-i64: row 1001: browniec: usage'),
    ):
        cases.write_bytes(data)
        ran = invoke(exe, args, status)
        assert not ran.stdout and ran.stderr.rstrip() == expected
    print('PASS: eval-i64 exact decimal results and trap locations, test-i64 batch and input limits')


def check_scalar_i64_project(exe, folder):
    root = folder / 'scalar-project'
    members = root / 'rules'
    members.mkdir(parents=True)
    manifest = root / 'rules.json'
    config = {
        'schema': 'brownie.project/0.3', 'name': 'scalar-project',
        'entry': {'module': 'app', 'function': 'chosen'},
        'sources': [
            {'module': name, 'path': f'rules/{name}.brc'}
            for name in ('core', 'app', 'part', 'tail')
        ],
        'requires': [],
    }
    sources = {
        'app': b'module app; import part as p; pub fn i64 chosen(i64 x){return local(x);}'
               b' fn i64 local(i64 x){return p::apply(x);}',
        'part': b'module part; import core as c; pub fn i64 apply(i64 x){return local(x);}'
                b' fn i64 local(i64 x){return c::apply(x);}',
        'core': b'module core; import tail as t; pub fn i64 apply(i64 x){return local(x);}'
                b' fn i64 local(i64 x){return t::apply(x);}',
        'tail': b'module tail; pub fn i64 apply(i64 x){return local(x);}'
                b' fn i64 local(i64 x){return x;}',
    }

    def write_manifest():
        manifest.write_text(json.dumps(config), encoding='utf-8')

    def run(value, status=0, *options):
        result = invoke(exe, ['eval-i64', '--project', manifest, value, *options], status, cwd=folder)
        assert not result.stderr, result
        envelope = json.loads(result.stdout)
        assert envelope['schema'] == 'browniec.scalar-result/v1' and envelope['command'] == 'eval-i64'
        assert envelope['status'] == ('completed' if status == 0 else 'error'), envelope
        if status:
            assert envelope['return_i64'] is None, envelope
            return envelope['error']
        assert envelope['return_i64'] == str(value) and envelope['error'] is None, envelope

    write_manifest()
    for name, source in sources.items():
        (members / f'{name}.brc').write_bytes(source.ljust(4096, b' '))

    for value, option in ((-(1 << 63), '--json'), ((1 << 63) - 1, '--json-v2'), (9007199254740993, '--json')):
        run(value, 0, option)
    text = invoke(exe, ['eval-i64', '--project', manifest, 9007199254740993], 0)
    assert not text.stdout and text.stderr.rstrip() == b'return_i64=9007199254740993', text
    assert run(1, 5, '--json', '--fuel', 0)['kind'] == 'fuel'

    tail = members / 'tail.brc'
    original = sources['tail']
    overflowing = original.replace(b'return x;', b'return x+1;')
    tail.write_bytes(overflowing)
    error = run((1 << 63) - 1, 5, '--json')
    offset = overflowing.index(b'+')
    assert error == {'kind': 'overflow', 'location': {
        'kind': 'source_byte', 'offset': offset, 'path': 'rules/tail.brc', 'source_index': 3,
        'end_offset': offset + 1, 'line': 1, 'byte_column': offset + 1,
    }}, error

    tail.write_bytes(original.replace(b'return x;', b'return apply(x);'))
    error = run(1, 3, '--json')
    assert error['kind'] == 'type' and error['location']['path'] == 'rules/tail.brc', error
    tail.write_bytes(original)
    config['sources'][3]['module'] = 'other'
    write_manifest()
    error = run(1, 3, '--json')
    assert error['kind'] == 'type' and error['location']['path'] == 'rules/tail.brc', error
    config['sources'][3]['module'] = 'tail'
    write_manifest()
    (members / 'app.brc').write_bytes(sources['app'])
    tail.write_bytes(original.ljust(4097, b' '))
    assert run(1, 3, '--json')['kind'] == 'compile_limit'
    tail.write_bytes(original)

    config['entry']['function'] = 'local'
    write_manifest()
    assert run(1, 3, '--json')['kind'] == 'type'
    config['entry']['function'] = 'chosen'
    config['sources'].append({'module': 'extra', 'path': 'does-not-exist.brc'})
    write_manifest()
    error = run(1, 3, '--json')
    assert error == {'kind': 'compile_limit', 'location': {'kind': 'none'},
                     'limit': {'kind': 'project_sources', 'maximum': 4, 'actual': 5}}, error

    config['sources'].pop()
    config['requires'] = ['host.read']
    write_manifest()
    assert run(1, 4, '--json')['kind'] == 'unavailable'
    manifest.unlink()
    assert run(1, 2, '--json', '--isolated')['kind'] == 'usage'
    assert run(1, 7, '--json')['kind'] == 'input_io'
    print('PASS: eval-i64 project named entry, 4 x 4 KiB and 8 calls, limits and source locations')


def check_isolated_i32(exe, folder):
    source = folder / 'isolated-i32.brc'
    prefix = b'module main; fn i32 evaluate(i32 x){'
    source.write_bytes((prefix + b'return x;}').ljust(4096, b' '))
    for value in (-(1 << 31), 0, (1 << 31) - 1):
        args = ['eval-i32', source, value]
        for flags in ([], ['--json'], ['--json-v2']):
            trusted = invoke(exe, [*args, *flags], 0)
            isolated = invoke(exe, [*args, *flags, '--isolated'], 0)
            assert (isolated.stdout, isolated.stderr) == (trusted.stdout, trusted.stderr), isolated
            if flags:
                result = json.loads(isolated.stdout)['return_i32']
                assert type(result) is int and result == value, isolated

    source.write_bytes(prefix + b'return x+1;}')
    for value, flags, kind in (((1 << 31) - 1, [], 'overflow'), (7, ['--fuel', 0], 'fuel')):
        args = ['eval-i32', source, value, *flags, '--json-v2']
        isolated = invoke(exe, [*args, '--isolated'], 5)
        assert not isolated.stderr and isolated.stdout == invoke(exe, args, 5).stdout, isolated
        error = json.loads(isolated.stdout)['error']
        assert error['kind'] == kind, error
        if kind == 'overflow':
            assert error['location'] == {'kind': 'source_byte', 'offset': len(prefix + b'return x')}, error

    source.write_bytes(b'module main; fn i64 evaluate(i64 x){return x;}')
    args = ['eval-i32', source, 1, '--json-v2']
    isolated = invoke(exe, [*args, '--isolated'], 3)
    assert not isolated.stderr and isolated.stdout == invoke(exe, args, 3).stdout, isolated
    assert json.loads(isolated.stdout)['error']['kind'] == 'type', isolated
    source.write_bytes(b'module main; import host::example as api; '
                       b'fn i32 evaluate(i32 x){return api::check(x);}')
    denied = check_json(exe, ['eval-i32', source, 1, '--isolated'], 3, version=2)
    assert denied == {'kind': 'syntax', 'location': {'kind': 'source_byte', 'offset': 13}}, denied
    missing = folder / 'missing-i32.brc'
    for invalid in (-(1 << 31) - 1, 1 << 31):
        assert check_json(exe, ['eval-i32', missing, invalid, '--isolated'], 2, version=2)['kind'] == 'usage'
    assert check_json(exe, ['eval-i32', missing, 1, '--isolated'], 7, version=2)['kind'] == 'input_io'
    denied = invoke(exe, ['eval-i32', missing, 1, '--isolated', '--json-v2', '--host-replies', missing], 2)
    assert not denied.stderr and json.loads(denied.stdout)['error']['kind'] == 'usage', denied
    assert not invoke(exe, ['worker'], 4).stdout
    print('PASS: isolated eval-i32 input and return bounds, text and JSON, diagnostic locations and pure entry')


def check_isolated_i64(exe, folder):
    source = folder / 'isolated-i64.brc'
    prefix = b'module main; fn i64 evaluate(i64 x){'
    source.write_bytes((prefix + b'return x;}').ljust(4096, b' '))
    for value in I64_VECTORS:
        args = ['eval-i64', source, value, '--json']
        trusted = invoke(exe, args, 0)
        isolated = invoke(exe, [*args, '--isolated'], 0)
        assert not isolated.stderr and isolated.stdout == trusted.stdout, isolated
        assert json.loads(isolated.stdout)['return_i64'] == str(value)

    source.write_bytes(prefix + b'return x+1;}')
    for value, flags, kind, location in (
        ((1 << 63) - 1, [], 'overflow', {'kind': 'source_byte', 'offset': len(prefix + b'return x')}),
        (3, ['--fuel', 0], 'fuel', None),
    ):
        args = ['eval-i64', source, value, '--json-v2', *flags]
        isolated = invoke(exe, [*args, '--isolated'], 5)
        assert not isolated.stderr and isolated.stdout == invoke(exe, args, 5).stdout
        error = json.loads(isolated.stdout)['error']
        assert error['kind'] == kind and (location is None or error['location'] == location), error

    source.write_bytes(b'module main; fn i32 evaluate(i32 x){return x;}')
    args = ['eval-i64', source, 1, '--json']
    assert invoke(exe, [*args, '--isolated'], 6).stdout == invoke(exe, args, 6).stdout
    args = ['eval-i64', folder / 'missing.brc', 1, '--json', '--isolated']
    assert json.loads(invoke(exe, args, 7).stdout)['error']['kind'] == 'input_io'
    assert json.loads(invoke(exe, [*args, '--isolated'], 2).stdout)['error']['kind'] == 'usage'
    assert not invoke(exe, ['worker'], 4).stdout
    print('PASS: isolated eval-i64 boundary values, failure locations, option ordering and direct worker denial')


def check_isolated_i64_batch(exe, folder):
    source = folder / 'isolated-batch-i64.brc'
    cases = folder / 'isolated-batch-i64.csv'
    identity = b'module main; fn i64 evaluate(i64 x){return x;}'
    source.write_bytes(identity.ljust(4096, b' '))
    base = ['test-i64', source, cases]
    isolated = [*base, '--isolated']
    cases.write_bytes('\r\n'.join(f'{n},{n}' for n in I64_VECTORS).encode())
    local = invoke(exe, base, 0)
    assert not local.stdout and local.stderr == b'test-i64: 3 cases passed\n'

    def compare(args, status, message, workers):
        if os.name == 'nt':
            result = subprocess.run([exe, *map(str, args)], capture_output=True, timeout=15,
                                    env=os.environ | {'BROWNIE_WORKER_STARTUP_TIMING': '1'})
            lines = result.stderr.splitlines(keepends=True)
            traces = [line for line in lines if line.startswith(b'browniec worker startup ')]
            assert len(traces) == workers and all(line.rstrip(b'\r\n').endswith(b' reaped=1') for line in traces), result
            stderr = b''.join(line for line in lines if not line.startswith(b'browniec worker startup '))
        else:
            result = invoke(exe, args, status)
            stderr = result.stderr
        assert result.returncode == status and not result.stdout and stderr == message, result

    compare([*base, '--fuel', 256, '--isolated'], 0, local.stderr, 3)
    cases.write_text('0,0\n9007199254740993,0\n2,2\n', encoding='ascii')
    compare([*isolated, '--fuel', 256], 1,
            b'test-i64: row 2: expected 0, got 9007199254740993\n', 2)

    divide = identity.replace(b'return x;', b'return 1/x;')
    source.write_bytes(divide)
    cases.write_text('1,1\n0,0\n-1,-1\n', encoding='ascii')
    for args, message, workers in (
        (isolated, f'test-i64: row 2: browniec: zero_divisor at byte {divide.index(b"/")}\n'.encode(), 2),
        ([*isolated, '--fuel', 0], invoke(exe, [*base, '--fuel', 0], 5).stderr, 1),
    ):
        compare(args, 5, message, workers)

    source.write_bytes(identity.replace(b"i64", b"i32"))
    invalid = invoke(exe, ['eval-i64', source, 1], 6)
    compare(isolated, 6, b'test-i64: row 1: ' + invalid.stderr, 1)
    compare([*isolated, '--fuel', 8000001], 2, b'browniec: usage\n', 0)
    cases.write_text('1,1\ninvalid,1\n', encoding='ascii')
    compare(['test-i64', folder / 'missing.brc', cases, '--isolated'], 2,
            b'test-i64: row 2: browniec: usage\n', 0)
    cases.write_bytes(b'1,1\n' * 1001)
    compare(isolated, 2, b'test-i64: row 1001: browniec: usage\n', 0)

    source.write_bytes(identity.ljust(4096, b' '))
    cases.write_bytes(b'1,1\n' * 32)
    cancel_args = [exe, *map(str, isolated)]
    if os.name == 'nt':
        driver = ('import runpy,sys; runpy.run_path(sys.argv[1])["check_interrupted_worker"]('
                  'sys.argv[2:],batch_error="cancelled",batch_command="test-i64",batch_row=None)')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, '-B', '-c', driver, __file__, *map(str, cancel_args)],
                       startupinfo=startup, creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=15)
    else:
        check_interrupted_worker(cancel_args, batch_error='cancelled', batch_command='test-i64', batch_row=None)
    print('PASS: isolated test-i64 vectors, first failure, Fuel, cancellation and reap')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--adapter-exe', type=Path, help='Built tools/runtime-engine/adapter-fixture.c')
    parser.add_argument('--stdin-deadline-only', action='store_true',
                        help='Run the two ordinary Windows stdin routes with the real 30-second default')
    parser.add_argument('--catalog-diff-only', action='store_true', help='Test catalog reports, write checks and fixture rebinding')
    parser.add_argument('--catalog-hash-only', action='store_true', help='Test canonical catalog digests')
    parser.add_argument('--test-i32-only', action='store_true', help='Test scalar CSV batches and JSON reports')
    parser.add_argument('--scalar-i64-only', action='store_true', help='Test trusted 64-bit rules')
    parser.add_argument('--project-source-limit-only', action='store_true', help='Test the local project source count')
    parser.add_argument('--worker-lifecycle-only', action='store_true',
                        help='Test configured worker, fixture replay and isolated scalar lifecycles')
    settings = parser.parse_args()
    exe = settings.exe.resolve(strict=True)
    adapter = settings.adapter_exe.resolve(strict=True) if settings.adapter_exe else None
    print(f'CLI SHA-256: {hashlib.sha256(exe.read_bytes()).hexdigest()}', flush=True)

    if settings.worker_lifecycle_only:
        with TemporaryDirectory(prefix='browniec-worker-lifecycle-') as temp:
            folder = Path(temp)
            check_common_isolation(exe, folder)
            check_isolated_replay(exe, folder)
            check_isolated_i32(exe, folder)
            if sys.platform == 'win32':
                check_isolated_i64(exe, folder)
        return

    if settings.scalar_i64_only:
        with TemporaryDirectory(prefix='browniec-i64-') as temp:
            check_scalar_i64(exe, Path(temp))
            check_scalar_batch_frames(exe, Path(temp), 64)
            check_scalar_i64_project(exe, Path(temp))
            check_isolated_i64(exe, Path(temp))
            check_isolated_i64_batch(exe, Path(temp))
        return

    if settings.project_source_limit_only:
        with TemporaryDirectory(prefix='browniec-project-limit-') as temp:
            check_project_source_limit(exe, Path(temp))
        return

    if settings.catalog_hash_only:
        with TemporaryDirectory(prefix='browniec-catalog-hash-') as temp:
            check_catalog_hash(exe, Path(temp))
        return

    if settings.catalog_diff_only:
        with TemporaryDirectory(prefix='browniec-catalog-') as temp:
            folder = Path(temp)
            check_catalog_diff(exe, make_host_check(folder)[3], folder)
        return

    if settings.stdin_deadline_only:
        with TemporaryDirectory(prefix='browniec-stdin-') as temp:
            check_stdin_deadlines(exe, Path(temp))
        return

    shipping = ROOT / 'examples/shipping-fee.brc'
    with TemporaryDirectory(prefix='browniec-cli-') as temp:
        source_zero = Path(temp) / 'source-zero.brc'
        source_zero.write_bytes(b'\xff')
        missing = Path(temp) / 'missing.brc'
        identity = Path(temp) / 'identity.brc'
        identity.write_bytes(b'module main; fn i32 evaluate(i32 x) { return x; }\n')

        if settings.test_i32_only:
            check_test_i32(exe, Path(temp), identity, shipping)
            return

        host_check = make_host_check(Path(temp))
        host_run = make_host_run(host_check, Path(temp) / 'host-replies.json')
        project_host_check, project_host_run = make_host_project(Path(temp) / 'host-project', bounded_transport=True)
        check_output_table(exe, identity, host_check, host_run, project_host_check, project_host_run, adapter)
        check_host_run(exe, host_check, host_run)
        if adapter:
            adapter_dir = Path(temp) / 'process-adapter'
            adapter_dir.mkdir()
            check_process_adapter(exe, adapter, adapter_dir)
        check_catalog_diff(exe, host_check[3], Path(temp))
        check_catalog_hash(exe, Path(temp))
        check_host_catalog(exe, host_check)
        check_host_project(exe, project_host_check, project_host_run)
        check_host_project_input(exe, project_host_check, project_host_run)
        check_host_project_output(exe, Path(temp) / 'host-output', adapter)
        check_project(exe, Path(temp))
        check_project_source_limit(exe, Path(temp))
        check_project_input(exe, Path(temp))
        check_project_input_entry(exe, Path(temp))
        check_source_manifest(exe, Path(temp))
        check_source_input(exe, Path(temp))
        check_effective_config(exe, Path(temp))
        check_configured_output(exe, Path(temp))
        check_common_isolation(exe, Path(temp))
        check_isolated_replay(exe, Path(temp))
        check_host_fixture_authoring(exe, Path(temp))
        check_unframe_example(exe, Path(temp))
        check_capabilities(exe, Path(temp))
        check_option_preflight(exe, Path(temp))
        check_route_preflight(exe, Path(temp))
        check_test_project(exe, Path(temp))
        check_isolated_test_project(exe, Path(temp))
        check_inspection_limits(exe, Path(temp))
        check_diagnostic(exe, source_zero, 3, 'lexical',
                         {'kind': 'source_byte', 'offset': 0}, b'browniec: lexical at byte 0')
        check_diagnostic(exe, missing, 7, 'input_io',
                         {'kind': 'none'}, b'browniec: input_io')
        print('PASS: source byte zero and absent location in text, JSON v1 and JSON v2')
        check_argument_types(exe, Path(temp))
        check_return_types(exe, Path(temp))
        check_initializer_types(exe, Path(temp))

        for source, number, expected in (
            (shipping, 29999, 3000), (shipping, 30000, 0),
            (identity, -2147483648, -2147483648), (identity, 2147483647, 2147483647),
        ):
            error = check_json(exe, ['eval-i32', source, number], 0, value=expected)
            assert error is None, (number, error)

        # A missing source would give exit 7 if the CLI tried to open it first.
        for invalid in ('not-a-number', '-2147483649', '2147483648'):
            error = check_json(exe, ['eval-i32', missing, invalid], 2)
            assert error == {'kind': 'usage', 'byte_offset': 0}, (invalid, error)
            assert type(error['byte_offset']) is int, error
        fuel = check_json(exe, ['eval-i32', shipping, 29999, '--fuel', 0], 5)
        assert set(fuel) == {'kind', 'byte_offset'} and fuel['kind'] == 'fuel', fuel
        assert type(fuel['byte_offset']) is int and fuel['byte_offset'] >= 0, fuel
        print('PASS: eval-i32 shipping and i32 boundaries (0), invalid input (2), Fuel exhaustion (5)')
        check_test_i32(exe, Path(temp), identity, shipping)
        check_scalar_i64(exe, Path(temp))
        for bits in (32, 64):
            check_scalar_batch_frames(exe, Path(temp), bits)
        check_scalar_i64_project(exe, Path(temp))
        check_isolated_i32(exe, Path(temp))
        check_isolated_i64(exe, Path(temp))
        check_isolated_i64_batch(exe, Path(temp))


if __name__ == '__main__':
    main()
