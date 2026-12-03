"""Exercise qualified tagged values and original source spans through the CLI."""
import argparse
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--isolated', action='store_true')
    parser.add_argument('--deadline-probe', action='store_true', help='Verify opt-in worker deadline diagnostics')
    parser.add_argument('--startup-metrics', action='store_true', help='Measure Windows worker startup with the normal policy')
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    with TemporaryDirectory(dir=Path(__file__).resolve().parents[1] / 'build') as directory:
        root = Path(directory)
        app = root / 'app.brc'
        helper = root / 'points.brc'
        manifest = root / 'project.json'
        manifest.write_text(json.dumps({
            'schema': 'brownie.project/0.3', 'name': 'points',
            'entry': {'module': 'app', 'function': 'start'}, 'requires': [],
            'sources': [{'module': 'app', 'path': app.name}, {'module': 'points', 'path': helper.name}],
        }))
        caller = ('module app;import points as m;struct Point{bool x;}pub fn i32 start(){'
                  'let Result<m::Point,AllocError> r=m::make();switch(r){'
                  'case .ok(p):{return p.x;}case .err(_):{return 0;}}}')
        library = 'module points;pub struct Point{i32 x;}pub fn Result<Point,AllocError> make(){return .ok(Point{.x=42});}'
        app.write_bytes(caller.encode())
        helper.write_bytes(library.encode())

        def invoke(command, code, *flags):
            result = subprocess.run([exe, command, '--project', manifest, *flags, '--json-v2'],
                                    capture_output=True, timeout=30)
            assert result.returncode == code and not result.stderr, result
            return json.loads(result.stdout)

        if args.isolated:
            invoke('check', 0, '--isolated')
            assert invoke('run', 0, '--isolated', '--fuel', '16000000')['return_i32'] == 42
        invoke('check', 0)
        assert invoke('run', 0, '--fuel', '16000000')['return_i32'] == 42
        for original, changed, path, expected_path, offset in [
            (caller, caller.replace('Result<m::Point', 'Result<Point'), app, app.name, 110),
            (library, library.replace('.x=42', '.x=true'), helper, helper.name, 101),
            (library, library.replace('pub fn Result', 'fn Result'), helper, app.name, caller.index('m::make')),
        ]:
            path.write_bytes(changed.encode())
            report = invoke('check', 3)
            assert report['error']['kind'] == 'type', report
            location = report['error']['location']
            assert (location['path'], location['offset']) == (expected_path, offset), report
            path.write_bytes(original.encode())
        app.write_bytes(b'module app;import points as bytes;pub fn i32 start(){return bytes::answer();}')
        helper.write_bytes(b'module points;pub fn i32 answer(){return 42;}')
        report = invoke('run', 0, '--fuel', '16000000')
        assert report['return_i32'] == 42 and report['profile'] == 'brownie.m1-scalar/1', report
        app.write_bytes(b'module app;pub fn i32 start(){var Buffer b=bytes::empty();'
                        b'_ = brownie::bytes::push(ref mut b,42);return bytes::read(ref b,0) as i32;}')
        assert invoke('run', 0, '--fuel', '16000000')['return_i32'] == 42
        app.write_bytes(b'module app;import points as m;pub fn i32 start(ref u8[] data){'
                        b'switch(m::choose(ref data)){case .ok(a):{return a[0];}case .err(_):{return 77;}}}')
        helper.write_bytes(b'module points;pub fn Result<i32[1],bool> choose(ref u8[] b){'
                           b'if(b.len==0){return .err(true);}return .ok([b[0] as i32]);}')
        invoke('check', 0, '--entry-input')
        data = root / 'input.bin'
        for raw, expected in [(b'', 77), (b'\xff', 255)]:
            data.write_bytes(raw)
            assert invoke('run', 0, '--input', str(data), '--fuel', '16000000')['return_i32'] == expected
        check_policy(root, manifest, data, invoke, args.isolated, caller, library)
        if args.startup_metrics:
            check_startup_timing(exe, root, manifest, data)
        if args.deadline_probe:
            check_deadline_trace(exe, root, manifest, app)
        print('PASS: qualified Result, named byte entry, both variants and configured limits')


def check_policy(root, manifest, data, invoke, isolated, caller, library):
    repo = Path(__file__).resolve().parents[1]
    policy = json.loads((repo / 'tools/runtime-policy/reference/policy.pure.json').read_text())
    run = json.loads((repo / 'examples/projects/configured-output/run.json').read_text())
    run.update(entry={'module': 'app', 'function': 'start'}, requires=[], grants=[])
    policy['compile']['fuel'] = 100000000
    policy_file, run_file = root / 'policy.json', root / 'run.json'
    flags = ('--policy', policy_file, '--run', run_file)

    def save():
        policy_file.write_text(json.dumps(policy))
        run_file.write_text(json.dumps(run))

    save()
    def compare(command, code, *extra):
        report = invoke(command, code, *flags, *extra)
        if isolated:
            worker = invoke(command, code, *flags, *extra, '--isolated')
            assert worker == report, (worker, report)
        return report

    checked = compare('check', 0)
    assert checked['profile'] == 'brownie.m2-tagged/1', checked
    for raw, expected in [(b'', 77), (bytes([255]), 255)]:
        data.write_bytes(raw)
        report = compare('run', 0, '--input', data)
        assert report['return_i32'] == expected and report['profile'] == checked['profile'], report
    for limits, key, cap, command, code, kind in [
        (policy['compile'], 'fuel', 1, 'check', 3, 'compile_limit'),
        (policy['compile'], 'working_bytes', 512, 'check', 5, 'memory_limit'),
        (run['limits'], 'fuel', 1, 'run', 5, 'fuel'),
        (run['limits'], 'memory_bytes', 65536, 'run', 5, 'memory_limit'),
    ]:
        original = limits.copy()
        limits[key] = cap
        if key == 'working_bytes':
            policy['compile']['source_bytes'] = cap
        if key == 'memory_bytes':
            for field in ('object_bytes', 'input_bytes', 'output_bytes', 'host_request_bytes', 'host_response_bytes'):
                run['limits'][field] = cap
        save()
        report = compare(command, code, *(('--input', data) if command == 'run' else ()))
        assert report['error']['kind'] == kind, report
        limits.update(original)

    (root / 'app.brc').write_bytes(caller.encode())
    (root / 'points.brc').write_bytes(library.encode())
    save()
    assert compare('run', 0)['return_i32'] == 42

    (root / 'points.brc').write_bytes(
        b'module points;pub struct Point{i32 x;}pub fn ref Point same(ref Point p){return ref p;}')
    (root / 'app.brc').write_bytes(
        b'module app;import points as m;pub fn i32 start(){var m::Point p=m::Point{.x=42};'
        b'let ref m::Point alias=m::same(ref p);return alias.x;}')
    assert compare('run', 0)['return_i32'] == 42

    # Match the revision-2 C host's element loan and root-conflict controls.
    app = root / 'app.brc'
    app.write_bytes(
        b'module app;fn void set(ref mut i32 v,i32 n){v=n;}fn i32 read(ref i32 v){return v;}'
        b'pub fn i32 start(ref u8[] input){var i32[1] a=[0];set(ref mut a[0],input[0] as i32);'
        b'return read(ref a[0]);}')
    data.write_bytes(bytes([255]))
    assert invoke('run', 0, '--input', data, '--fuel', '16000000')['return_i32'] == 255
    assert compare('run', 0, '--input', data)['return_i32'] == 255
    app.write_bytes(app.read_bytes().replace(b'input[0] as i32', b'a[0]'))
    normal = invoke('check', 3, '--entry-input')['error']
    assert normal['kind'] == 'type' and compare('check', 3)['error'] == normal

    source = (Path(__file__).resolve().parents[1] / 'tests/embed/projected-reference.brc').read_bytes()
    app.write_bytes(source)
    for payload in (b'\x01', b'\x00\x00'):
        data.write_bytes(payload)
        assert invoke('run', 0, '--input', data, '--fuel', '16000000')['return_i32'] == 42
        assert compare('run', 0, '--input', data)['return_i32'] == 42
    data.write_bytes(b'\x02')
    control = invoke('run', 5, '--input', data, '--fuel', '16000000')['error']
    assert control['kind'] == 'bounds' and control['location']['offset'] == source.index(b'a[i]'), control
    configured = compare('run', 5, '--input', data)['error']
    assert configured == control, (configured, control)


    app.write_bytes(b'module app;fn ref u8[] view(ref Buffer b){return brownie::bytes::view(ref b);}'
                    b'pub fn i32 start(ref u8[] data){var Buffer b=bytes::empty();'
                    b'_ = bytes::push(ref mut b,data[0]);let ref u8[] v=view(ref b);return v[0] as i32;}')
    data.write_bytes(b'\x2a')
    ordinary = invoke('run', 0, '--input', data, '--fuel', '16000000')
    assert ordinary['return_i32'] == 42 and compare('run', 0, '--input', data) == ordinary

    # Load the same single guest module as the revision-2 C host.
    project = json.loads(manifest.read_bytes())
    project['sources'] = [source for source in project['sources'] if source['module'] == 'app']
    manifest.write_text(json.dumps(project))
    source = (repo / 'tests/embed/projected-record-reference.brc').read_bytes()
    app.write_bytes(source)
    for payload, expected in [(b'\x00', 7), (b'\x01', 42)]:
        data.write_bytes(payload)
        ordinary = invoke('run', 0, '--input', data, '--fuel', '16000000')
        assert ordinary['return_i32'] == expected and compare('run', 0, '--input', data) == ordinary
    data.write_bytes(b'')
    ordinary = invoke('run', 5, '--input', data, '--fuel', '16000000')
    error = ordinary['error']
    assert error['kind'] == 'bounds' and error['location']['offset'] == source.index(b'[0]'), error
    assert compare('run', 5, '--input', data) == ordinary

    check_buffer_views(repo, app, data, invoke, compare)
    app.write_bytes(source)


def check_buffer_views(repo, app, data, invoke, compare):
    source = (repo / 'tests/embed/borrowed-buffer-views.brc').read_bytes()
    app.write_bytes(source)
    ordinary = invoke('check', 0, '--entry-input')
    assert compare('check', 0) == ordinary
    for mode in (0, 1, 2):
        data.write_bytes(bytes([mode]))
        exit_code = 5 if mode == 2 else 0
        ordinary = invoke('run', exit_code, '--input', data, '--fuel', '16000000')
        if exit_code:
            error = ordinary['error']
            assert error['kind'] == 'bounds' and error['location']['source_index'] == 0, error
            assert error['location']['offset'] == source.index(b'brownie::bytes::read'), error
        else:
            assert ordinary['return_i32'] == 42, ordinary
        assert compare('run', exit_code, '--input', data) == ordinary

    source = (repo / 'tests/embed/borrowed-buffer-view-conflict.brc').read_bytes()
    app.write_bytes(source)
    ordinary = invoke('check', 3, '--entry-input')['error']
    assert ordinary['kind'] == 'type' and ordinary['location']['source_index'] == 0, ordinary
    assert ordinary['location']['offset'] == source.index(b'bytes::push(ref mut b, saved)'), ordinary
    assert compare('check', 3)['error'] == ordinary


def worker_startup_metrics(stderr):
    prefix = b'browniec worker startup '
    line, = (line for line in stderr.splitlines() if line.startswith(prefix))
    fields = dict(item.split('=', 1) for item in line[len(prefix):].decode().split())
    assert set(fields) == {'pipes_us', 'prepare_us', 'create_process_us', 'ready_wait_us',
                           'prepared', 'resumed', 'ready', 'reaped'}, fields
    metrics = {key: int(value) for key, value in fields.items()}
    assert metrics['prepare_us'] >= metrics['create_process_us'] >= 0, metrics
    return metrics


def check_startup_timing(exe, root, manifest, data):
    args = [exe, 'run', '--project', manifest, '--policy', root / 'policy.json',
            '--run', root / 'run.json', '--input', data, '--isolated', '--json-v2']
    data.write_bytes(bytes([1]))
    env = os.environ.copy()
    env.pop('BROWNIE_WORKER_DIAGNOSTICS', None)
    env.pop('BROWNIE_WORKER_STARTUP_TIMING', None)
    quiet = subprocess.run(args, capture_output=True, timeout=30, env=env)
    env['BROWNIE_WORKER_STARTUP_TIMING'] = '1'
    traced = subprocess.run(args, capture_output=True, timeout=30, env=env)
    assert quiet.returncode == traced.returncode == 0 and not quiet.stderr, (quiet, traced)
    assert quiet.stdout == traced.stdout and json.loads(traced.stdout)['return_i32'] == 42, (quiet, traced)
    metrics = worker_startup_metrics(traced.stderr)
    assert metrics['prepared'] == metrics['resumed'] == metrics['ready'] == metrics['reaped'] == 1, metrics
    print(traced.stderr.decode().strip())


def check_deadline_trace(exe, root, manifest, app):
    policy_path = root / 'policy.json'
    original_policy = policy_path.read_bytes()
    policy = json.loads(original_policy)
    policy['worker']['startup_ms'] = 1
    policy_path.write_text(json.dumps(policy))
    app.write_bytes(b'module app;pub fn i32 start(){return 42;}')
    args = [exe, 'check', '--project', manifest, '--policy', policy_path,
            '--run', root / 'run.json', '--isolated', '--json-v2']
    env = os.environ.copy()
    env.pop('BROWNIE_WORKER_DIAGNOSTICS', None)
    env.pop('BROWNIE_WORKER_STARTUP_TIMING', None)
    quiet = subprocess.run(args, capture_output=True, timeout=30, env=env)
    env['BROWNIE_WORKER_DIAGNOSTICS'] = '1'
    traced = subprocess.run(args, capture_output=True, timeout=30, env=env)
    assert quiet.returncode == traced.returncode == 5, (quiet, traced)
    assert not quiet.stderr and quiet.stdout == traced.stdout, (quiet, traced)
    report = json.loads(traced.stdout)
    assert report['schema'] == 'browniec.result/v2' and report['command'] == 'check', report
    assert report['status'] == 'error' and report['return_i32'] is None, report
    assert report['error'] == {'kind': 'deadline', 'location': {'kind': 'none'}}, report
    assert traced.stderr.startswith(b'browniec worker deadline stage=launch'), traced
    metrics = worker_startup_metrics(traced.stderr)
    assert metrics['prepared'] == metrics['reaped'] == 1, metrics
    assert metrics['resumed'] == metrics['ready'] == metrics['ready_wait_us'] == 0, metrics
    assert metrics['create_process_us'] > 0, metrics
    print(traced.stderr.decode().strip())
    policy_path.write_bytes(original_policy)
    env.pop('BROWNIE_WORKER_DIAGNOSTICS')
    recovery = subprocess.run(args, capture_output=True, timeout=30, env=env)
    assert recovery.returncode == 0 and not recovery.stderr, recovery
    assert json.loads(recovery.stdout)['status'] == 'checked', recovery


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run without -O to check assertions.')
    main()
