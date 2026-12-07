"""Exercise the native opt-in project profile through the public CLI."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import statistics
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter_ns


OPTION = '--project-16k'
HEADER = b'module app; import price as p; import fees as f;\n'
SCALAR = b'pub fn i32 main(){return p::amount()+f::fee();}\n'
INPUT = (b'pub fn i32 main(ref u8[] data){let ref u8[] marker=b"*";'
         b'return p::amount()+f::fee()+data[0] as i32-marker[0] as i32;}\n')
TAGGED = (b'pub fn i32 main(){let Option<i64> amount=.some(42); _=amount;'
          b'return p::amount()+f::fee();}\n')
SOURCES = {
    'price': b'module price; pub fn i32 amount(){return 51;}\n',
    'fees': b'module fees; pub fn i32 fee(){return 26;}\n',
}


def manifest(folder, names, requirements=()):
    path = folder / 'project.json'
    path.write_text(json.dumps({
        'schema': 'brownie.project/0.3', 'name': 'trusted-profile',
        'entry': {'module': 'app', 'function': 'main'},
        'sources': [{'module': name, 'path': f'{name}.brc'} for name in names],
        'requires': list(requirements),
    }), encoding='utf-8')
    return path


def project(folder, width, body=SCALAR):
    for name, contents in SOURCES.items():
        (folder / f'{name}.brc').write_bytes(contents)
    comment = '// fixed pricing rule for 지역 orders\n'.encode()
    space = width - len(HEADER) - len(body) - sum(map(len, SOURCES.values()))
    count, rest = divmod(space, len(comment))
    (folder / 'app.brc').write_bytes(HEADER + comment * count + b' ' * rest + body)
    return manifest(folder, (*SOURCES, 'app'))


def invoke(exe, path, command, *flags, status=0, error=None, value=None, data=None):
    args = [exe, command, '--project', path, '--json-v2', *flags]
    start = perf_counter_ns()
    result = subprocess.run(args, input=data, capture_output=True, timeout=20)
    elapsed = perf_counter_ns() - start
    assert result.returncode == status and not result.stderr, (args, result)
    output = json.loads(result.stdout)
    assert output['schema'] == 'browniec.result/v2' and output['command'] == command, output
    assert output['return_i32'] == value, output
    if error:
        assert output['error']['kind'] == error, output
    else:
        assert output['error'] is None, output
    return output, elapsed


def verify(exe, folder, samples):
    for size in (4096, 4097, 10240, 16384, 16385):
        path = project(folder, size)
        for action in ('check', 'run'):
            value = 77 if action == 'run' else None
            for old in ([], ['--project-32']):
                if size == 4096:
                    invoke(exe, path, action, *old, value=value)
                else:
                    invoke(exe, path, action, *old, status=3, error='compile_limit')
            if size <= 16384:
                invoke(exe, path, action, OPTION, value=value)
            else:
                invoke(exe, path, action, OPTION, status=3, error='compile_limit')

    path = project(folder, 10240, INPUT)
    binary = folder / 'input.bin'
    binary.write_bytes(b'*')
    invoke(exe, path, 'check', OPTION, '--entry-input')
    invoke(exe, path, 'run', OPTION, '--input', binary, '--fuel', '16000000', value=77)
    invoke(exe, path, 'run', OPTION, '--stdin', '--fuel', '16000000', value=77, data=b'*')

    report = subprocess.run([exe, 'check', '--project', path, OPTION, '--entry-input',
                             '--source-manifest', '--json'], capture_output=True, timeout=20)
    assert report.returncode == 0 and not report.stderr, report
    recorded = json.loads(report.stdout)
    assert recorded['schema'] == 'browniec.source-manifest/v1', recorded
    assert recorded['sources'] == [
        {'module': name, 'path': f'{name}.brc',
         'sha256': sha256((folder / f'{name}.brc').read_bytes()).hexdigest()}
        for name in sorted((*SOURCES, 'app'))
    ], recorded

    path = project(folder, 10240, TAGGED)
    checked, _ = invoke(exe, path, 'check', OPTION)
    executed, _ = invoke(exe, path, 'run', OPTION, '--fuel', '16000000', value=77)
    assert checked['profile'] == executed['profile'] == 'brownie.m2-tagged/1', (checked, executed)

    path = project(folder, 10240, SCALAR.replace(b'p::amount', b'p::absent'))
    output, _ = invoke(exe, path, 'check', OPTION, status=3, error='type')
    code = (folder / 'app.brc').read_bytes()
    location = output['error']['location']
    assert location['path'] == 'app.brc' and location['source_index'] == 2, location
    start = location['offset']
    assert start > 9000 and code[start:start + len(b'p::absent')] == b'p::absent', location

    missing = folder / 'missing.json'
    for flags in (['--project-32'], ['--isolated'], ['--policy', missing, '--run', missing],
                  ['--catalog', missing], [OPTION]):
        invoke(exe, missing, 'check', OPTION, *flags, status=2, error='usage')
    path = manifest(folder, ('app', *(f'extra{i}' for i in range(16))))
    invoke(exe, path, 'check', OPTION, status=3, error='compile_limit')
    path = manifest(folder, ('app',), ('brownie.output.emit',))
    invoke(exe, path, 'check', OPTION, status=4, error='unavailable')
    print('PASS trusted project ceilings, cross-module execution, binary input, source manifest, '
          'source location and route preflight')

    if samples:
        path = project(folder, 10240)
        timings = sorted(invoke(exe, path, 'check', OPTION)[1] / 1e6 for _ in range(samples))
        p95 = timings[(95 * samples + 99) // 100 - 1]
        print(f'10 KiB CLI check, milliseconds, n={samples}, median={statistics.median(timings):.3f}, '
              f'p95={p95:.3f}, max={max(timings):.3f}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('exe', type=Path)
    parser.add_argument('--samples', type=int, default=0)
    options = parser.parse_args()
    if options.samples < 0:
        parser.error('--samples must be nonnegative')
    with TemporaryDirectory(prefix='browniec-trusted-') as directory:
        verify(options.exe.resolve(), Path(directory), options.samples)


if __name__ == '__main__':
    main()
