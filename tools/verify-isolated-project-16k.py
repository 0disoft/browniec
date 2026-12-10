"""Verify the opt-in input-only profile with real Windows and Linux workers."""

import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parent.parent
REFERENCE = ROOT / 'tools/runtime-policy/reference'
WIDE = 'configured-project-16k'
LEGACY = 'configured-project'
ENTRY = (b'module app; import helper1 as h; pub fn i32 main(ref u8[] data){'
         b'let i32 base=data[0] as i32; if(base>=65){return h::value();}else{return base;}}')
contract = import_module('check-cli-contract')


def write(path, document):
    path.write_text(json.dumps(document), encoding='utf-8')


def project(folder, size, count=5, *, first=None, entry=ENTRY):
    rows = [{'module': 'app', 'path': 'app.brc'}]
    sources = [entry]
    for i in range(1, count):
        rows.append({'module': f'helper{i}', 'path': f'helper{i}.brc'})
        sources.append(f'module helper{i}; pub fn i32 value(){{return 77;}}'.encode())
    # Give every source a separate byte budget so total and member boundaries
    # can be exercised independently.
    remaining = size if first is None else size - first
    pieces = count if first is None else count - 1
    width, extra = divmod(remaining, pieces)
    sizes = [width + (i < extra) for i in range(pieces)]
    if first is not None:
        sizes.insert(0, first)
    for row, body, length in zip(rows, sources, sizes, strict=True):
        assert length >= len(body), (row, length)
        (folder / row['path']).write_bytes(body.ljust(length))
    return {'schema': 'brownie.project/0.3', 'name': 'isolated-wide',
            'entry': {'module': 'app', 'function': 'main'}, 'sources': rows, 'requires': []}


def invoke(exe, args, status=0, *, error=None, value=None, data=None):
    result = contract.invoke(exe, args, status, input_bytes=data)
    assert not result.stderr, result
    report = json.loads(result.stdout)
    assert report['schema'] == 'browniec.result/v2' and report['command'] == 'run', report
    assert report['return_i32'] == value and 'output_b64' not in report, report
    assert (report['error']['kind'] if report['error'] else None) == error, report
    return report


def interrupted(exe, args, *, cancel):
    command = [exe, *args]
    if os.name == 'nt' and cancel:
        driver = ('import runpy,sys; runpy.run_path(sys.argv[1])["check_interrupted_worker"](sys.argv[2:])')
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, '-B', '-c', driver, Path(contract.__file__), *command],
                       startupinfo=startup, creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=15)
    else:
        contract.check_interrupted_worker(command, cancel=cancel, error='cancelled' if cancel else 'deadline')


def verify(exe, folder):
    manifest, policy, run, payload, destination = (
        folder / name for name in ('project.json', 'policy.json', 'run.json', 'payload.bin', 'preserve.bin'))
    ceiling = json.loads((REFERENCE / 'policy.pure.json').read_text(encoding='utf-8'))
    ceiling['compile'].update(fuel=128_000_000, deadline_ms=4000)
    ceiling['worker'].update(startup_ms=8000, io_idle_ms=5000, session_ms=15000)
    settings = json.loads((REFERENCE / 'run-base.json').read_text(encoding='utf-8'))
    settings['entry']['module'] = 'app'
    write(policy, ceiling)
    write(run, settings)
    payload.write_bytes(b'A' * 1048576)
    destination.write_bytes(b'original')
    base = ['run', '--project', manifest, '--policy', policy, '--run', run, '--json-v2']
    flags = ['--isolation-profile', WIDE]
    command = [*base, *flags, '--input', payload]
    legacy = [*base, '--isolation-profile', LEGACY, '--input', payload]
    for size in (4096, 4097, 16384, 16385):
        write(manifest, project(folder, size))
        if size == 4096:
            invoke(exe, legacy, value=77)
        else:
            invoke(exe, legacy, 3, error='compile_limit')
        if size <= 16384:
            invoke(exe, command, value=77)
        else:
            invoke(exe, command, 3, error='compile_limit')
    for size in (4096, 4097):
        write(manifest, project(folder, 8192, first=size))
        if size == 4096:
            invoke(exe, [*base, *flags, '--stdin'], value=77, data=b'A')
        else:
            invoke(exe, command, 3, error='compile_limit')

    largest = project(folder, 16384, count=16)
    write(manifest, largest)
    invoke(exe, command, value=77)
    invoke(exe, [*base, *flags, '--stdin'], value=64, data=b'@')
    output = invoke(exe, [*base, *flags, '--stdin'], 5, error='bounds', data=b'')
    assert output['error']['location']['path'] == 'app.brc', output
    write(manifest, project(folder, 16384, count=17))
    invoke(exe, command, 3, error='compile_limit')
    write(manifest, project(folder, 8192, entry=ENTRY.replace(b'module app;', b'module wrong;')))
    output = invoke(exe, command, 3, error='type')
    assert output['error']['location']['path'] == 'app.brc', output
    local_call = ENTRY.replace(b'let i32 base=data[0] as i32;', b'let i32 base=h::value();')
    write(manifest, project(folder, 4096, entry=local_call))
    invoke(exe, legacy, value=77)
    output = invoke(exe, command, 6, error='verification')
    assert output['error']['location']['offset'] == local_call.index(b'::'), output
    assert output['error']['location']['path'] == 'app.brc', output

    write(manifest, project(folder, 8192))
    for bounds in ({'source_bytes': 8191}, {'modules': 4}, {'working_bytes': 16384, 'source_bytes': 8192}):
        write(policy, ceiling | {'compile': ceiling['compile'] | bounds})
        invoke(exe, command, 3, error='compile_limit')
    write(policy, ceiling)
    missing = folder / 'missing'
    for conflict in (['--isolated'], ['--project-16k'], ['--project-32'], ['--catalog', missing],
                     ['--host-replies', missing], ['--output', destination]):
        invoke(exe, [*command, *conflict], 2, error='usage')
    invoke(exe, [*base, *flags], 2, error='usage')
    output_cap = ['brownie.output.emit']
    write(policy, ceiling | {'capabilities': output_cap})
    write(run, settings | {'requires': output_cap, 'grants': output_cap})
    invoke(exe, [*base, *flags, '--input', missing], 4, error='unavailable')
    write(run, settings)
    document = project(folder, 8192) | {'requires': output_cap}
    write(manifest, document)
    invoke(exe, [*base, *flags, '--input', missing], 4, error='unavailable')
    assert destination.read_bytes() == b'original'

    route = json.loads(contract.invoke(exe, ['inspect', '--route', '--', *command], 0).stdout)
    assert route['route'] == 'brokered-project' and route['project_profile'] == 'isolated-16k', route
    assert route['isolation_profile'] == WIDE, route
    assert route['limits'] == {'source_files': 16, 'total_source_bytes': 16384}, route

    write(manifest, project(folder, 16384, count=16))
    write(policy, ceiling)
    interrupted(exe, command, cancel=True)
    write(policy, ceiling | {'compile': ceiling['compile'] | {'deadline_ms': 1}})
    interrupted(exe, command, cancel=False)
    assert destination.read_bytes() == b'original'
    print('PASS isolated 16 KiB: old/new boundaries, diagnostics, quotas, authority, cancellation, deadline and reap')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('exe', type=Path)
    with TemporaryDirectory(prefix='browniec-isolated-16k-') as directory:
        verify(parser.parse_args().exe.resolve(strict=True), Path(directory))


if __name__ == '__main__':
    main()
