"""Run the Linux file, worker and result contract against an already built ELF."""

import argparse
import base64
import importlib
import json
import os
from pathlib import Path
import resource
import shutil
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic, sleep


contract = importlib.import_module('check-cli-contract')
PROFILE = 'brownie.m2-reference/1'


def reject_unsafe_paths(exe, folder):
    source = folder / 'bounded.brc'
    source.write_bytes(b'module main; pub fn i32 main(ref u8[] b){return b[0] as i32;}')
    payload = folder / 'payload.bin'
    payload.write_bytes(b'abc')
    fifo = folder / 'fifo'
    os.mkfifo(fifo)
    linked_fifo = folder / 'fifo-link.brc'
    linked_fifo.symlink_to(fifo)
    for name in (folder, fifo, linked_fifo):
        for args in (['check', name], ['eval-i64', name, '1'], ['inspect', name, '--ir']):
            result = contract.invoke(exe, [*args, '--json'], 7, cwd=folder)
            assert not result.stderr and json.loads(result.stdout)['error']['kind'] == 'input_io', result
    ordinary = folder / 'rule.brc'
    ordinary.write_bytes(b'module main; fn i32 main(){return 77;}')
    linked_source = folder / 'rule-link.brc'
    linked_source.symlink_to(ordinary)
    result = contract.invoke(exe, ['run', linked_source, '--json'], 0, cwd=folder)
    assert not result.stderr and json.loads(result.stdout)['return_i32'] == 77, result
    ordinary.write_bytes(ordinary.read_bytes().ljust(4096))
    contract.invoke(exe, ['check', linked_source, '--json'], 0, cwd=folder)
    ordinary.write_bytes(ordinary.read_bytes() + b' ')
    result = contract.invoke(exe, ['check', linked_source, '--json'], 3, cwd=folder)
    assert not result.stderr and json.loads(result.stdout)['error']['kind'] == 'compile_limit', result

    symbolic_payload = folder / 'payload-link.bin'
    symbolic_payload.symlink_to(payload)
    for name in (folder, fifo, symbolic_payload):
        error = contract.check_json(exe, ['run', source, '--input', name], 7, version=2, profile=PROFILE)
        assert error == {'kind': 'input_io', 'location': {'kind': 'none'}}, error

    project = folder / 'project.json'
    manifest = {
        'schema': 'brownie.project/0.3', 'name': 'links',
        'entry': {'module': 'main', 'function': 'main'},
        'sources': [{'module': 'main', 'path': 'sub/member.brc'}], 'requires': [],
    }
    project.write_text(json.dumps(manifest), encoding='utf-8')
    member_dir = folder / 'sub'
    member_dir.mkdir()
    link = member_dir / 'member.brc'
    for make in (lambda: link.symlink_to(source), lambda: os.link(source, link)):
        make()
        args = ['run', '--project', project, '--input', payload]
        error = contract.check_json(exe, args, 7, version=2)
        assert error == {'kind': 'input_io', 'location': {'kind': 'none'}}, error
        link.unlink()


def expect_failure(code, raw, stderr, expected_code, kind, *, command='run', profile=PROFILE):
    assert code == expected_code and not stderr and len(raw.splitlines()) == 1, (code, raw, stderr)
    row = json.loads(raw)
    assert row == {
        'schema': 'browniec.result/v2', 'profile': profile, 'command': command,
        'status': 'error', 'return_i32': None,
        'error': {'kind': kind, 'location': {'kind': 'none'}},
    }, row


def observe_child(parent):
    children = Path(f'/proc/{parent.pid}/task/{parent.pid}/children')
    deadline = monotonic() + 5
    while parent.poll() is None and monotonic() < deadline:
        ids = children.read_text(encoding='ascii').split()
        if ids:
            assert len(ids) == 1, ids
            return int(ids[0])
        sleep(0.001)
    raise AssertionError('Native Brownie input worker did not start')


def worker_lifecycle(exe, folder):
    source = folder / 'worker.brc'
    source.write_bytes(
        b'module main; pub fn i32 main(ref u8[] bytes){var i32 i=0; '
        b'while(i<16000000){i=i+1;}return bytes[0] as i32;}'
    )
    payload = folder / 'worker.bin'
    payload.write_bytes(b'M')
    args = [exe, 'run', source, '--input', payload, '--fuel', '16000000', '--json-v2']

    def limit_descriptors():
        # Opens of the source and input can proceed serially. socketpair needs two slots.
        resource.setrlimit(resource.RLIMIT_NOFILE, (4, 4))

    limited = subprocess.run(args, preexec_fn=limit_descriptors, capture_output=True, timeout=10)
    expect_failure(limited.returncode, limited.stdout, limited.stderr, 4, 'unavailable')
    for cancelled in (True, False):
        with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as parent:
            try:
                worker = observe_child(parent)
                if cancelled:
                    parent.send_signal(signal.SIGINT)
                else:
                    os.kill(worker, signal.SIGKILL)
                out, err = parent.communicate(timeout=5)
                exit_code, kind = (5, 'cancelled') if cancelled else (7, 'worker_io')
                expect_failure(parent.returncode, out, err, exit_code, kind)
                assert not Path(f'/proc/{worker}').exists(), f'Unreaped worker {worker}'
            finally:
                if parent.poll() is None:
                    parent.kill()


def scalar_i32_lifecycle(exe, folder):
    source = folder / 'worker-i32.brc'
    source.write_bytes(b'module main; fn i32 evaluate(i32 x){var i32 i=0; '
                       b'while(i<16000000){i=i+1;}return x;}')
    command = 'eval-i32'
    profile = 'brownie.m1-scalar/1'
    args = [exe, command, source, '41', '--isolated', '--fuel', '16000000', '--json-v2']

    for kind, exit_code in (('cancelled', 5), ('deadline', 5), ('worker_io', 7)):
        with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as parent:
            try:
                worker = observe_child(parent)
                if kind == 'cancelled':
                    parent.send_signal(signal.SIGINT)
                elif kind == 'deadline':
                    # Hold the actual child through the scalar worker's wall deadline.
                    os.kill(worker, signal.SIGSTOP)
                else:
                    os.kill(worker, signal.SIGKILL)
                out, err = parent.communicate(timeout=10)
                expect_failure(parent.returncode, out, err, exit_code, kind, command=command, profile=profile)
                assert not Path(f'/proc/{worker}').exists(), f'Unreaped worker {worker}'
            finally:
                if parent.poll() is None:
                    parent.kill()
    print('PASS: Linux isolated eval-i32 cancellation, deadline, worker loss and reaping')


def isolated_input(exe, folder):
    source = folder / 'isolated.brc'
    source.write_bytes(b'module main; pub fn i32 main(ref u8[] b){return b[0] as i32;}')
    payload = folder / 'isolated.bin'
    payload.write_bytes(b'M')
    args = ['run', source, '--input', payload, '--isolated', '--fuel', '1000000']
    assert contract.check_json(exe, args, 0, version=2, profile=PROFILE, value=77) is None
    command = [exe, 'run', source, '--stdin', '--isolated', '--fuel', '1000000', '--json-v2']
    piped = subprocess.run(command, input=b'M', capture_output=True, timeout=10, check=True)
    assert not piped.stderr and json.loads(piped.stdout)['return_i32'] == 77, piped
    error = contract.check_json(exe, ['run', source, '--isolated'], 4, version=2)
    assert error['kind'] == 'unavailable', error
    print('PASS: Linux isolation with file and pipe input, and unsupported routes')


def configured_output(exe, folder):
    project = folder / 'configured'
    shutil.copytree(contract.CONFIGURED, project)
    payload = folder / 'configured-input.bin'
    payload.write_bytes(b'\x00\xff')
    destination = folder / 'configured-output.bin'
    command = contract.configured_arguments(project)
    check = ['check', *command[1:]]
    assert contract.check_json(exe, check, 0, version=2, profile=PROFILE) is None
    effective = contract.invoke(exe, [*check, '--effective-config', '--json'], 0)
    assert json.loads(effective.stdout)['schema'] == 'browniec.effective-config/v1'
    args = [*command, '--input', payload, '--output', destination]
    assert contract.check_json(exe, args, 0, version=2, profile=PROFILE, value=77) is None
    assert destination.read_bytes() == b'\x00\xff'
    payload.write_bytes(b'different')
    error = contract.check_json(exe, args, 7, version=2, profile=PROFILE)
    assert error == {'kind': 'output_io', 'location': {'kind': 'none'}}, error
    assert destination.read_bytes() == b'\x00\xff'
    assert not list(folder.glob('.browniec-*'))
    request = project / 'run.json'
    settings = json.loads(request.read_bytes())
    settings['limits']['deadline_ms'] = 100
    request.write_text(json.dumps(settings), encoding='utf-8')
    args = [exe, *contract.configured_arguments(project), '--stdin', '--json-v2']
    with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as pending:
        # Retain the writer so the reader can only complete by reaching its deadline.
        try:
            pending.wait(timeout=5)
            out, err = pending.communicate(timeout=5)
            expect_failure(pending.returncode, out, err, 5, 'deadline')
        finally:
            if pending.poll() is None:
                pending.kill()


def isolated_configured_output(exe, folder):
    project = folder / 'isolated-configured'
    shutil.copytree(contract.CONFIGURED, project)
    payload = folder / 'isolated-configured-input.bin'
    data = bytes(range(256)) * 256
    payload.write_bytes(data)
    destination = folder / 'isolated-configured-output.bin'
    command = [*contract.configured_arguments(project), '--isolated']
    args = [*command, '--input', payload, '--output', destination]
    assert contract.check_json(exe, args, 0, version=2, profile=PROFILE, value=77) is None
    assert destination.read_bytes() == data
    error = contract.check_json(exe, args, 7, version=2, profile=PROFILE)
    assert error['kind'] == 'output_io' and destination.read_bytes() == data
    text = folder / 'isolated-configured.txt'
    piped = [*command, '--stdin', '--output-text', text]
    utf8 = '고객'.encode()
    assert contract.check_json(exe, piped, 0, version=2, profile=PROFILE, value=77,
                               input_bytes=utf8) is None
    assert text.read_bytes() == utf8
    assert contract.check_json(exe, [*command, '--stdin'], 0, profile=PROFILE, value=77,
                               input_bytes=b'M', output_b64='TQ==') is None
    invalid = folder / 'isolated-invalid.txt'
    error = contract.check_json(exe, [*command, '--stdin', '--output-text', invalid],
                                7, version=2, profile=PROFILE, input_bytes=b'\xff')
    assert error['kind'] == 'output_encoding' and not invalid.exists()
    assert contract.check_json(exe, command, 4, version=2)['kind'] == 'unavailable'

    request = project / 'run.json'
    settings = json.loads(request.read_bytes())
    denied = dict(settings, grants=[])
    request.write_text(json.dumps(denied), encoding='utf-8')
    # This input cannot be opened. Authority must fail before data acquisition.
    target = folder / 'isolated-failed.bin'
    for sink in ([], ['--output', target]):
        error = contract.check_json(exe, [*command, '--input', folder / 'absent', *sink],
                                    4, version=2)
        assert error['kind'] == 'unavailable' and not target.exists()
    request.write_text(json.dumps(settings), encoding='utf-8')

    source = project / 'app.brc'
    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);return b[b.len] as i32;}')
    args = [*command, '--input', payload, '--output', target]
    error = contract.check_json(exe, args, 5, version=2, profile=PROFILE)
    assert error['location']['path'] == 'app.brc' and not target.exists(), error
    assert not list(folder.glob('.browniec-*'))

    source.write_bytes(b'module app;pub fn i32 transform(ref u8[] b){output::emit(ref b);'
                       b'var i32 i=0;while(i<100000000){i=i+1;}return 77;}')
    ceiling_path = project / 'policy.json'
    ceiling = json.loads(ceiling_path.read_bytes())
    for limits in (ceiling['run'], settings['limits']):
        limits['fuel'] = 16_000_000
    request.write_text(json.dumps(settings), encoding='utf-8')
    ceiling_path.write_text(json.dumps(ceiling), encoding='utf-8')
    for signal_to in ('parent', 'worker', None):
        if signal_to is None:
            settings['limits']['deadline_ms'] = 10
            request.write_text(json.dumps(settings), encoding='utf-8')
        with subprocess.Popen([exe, *args, '--json-v2'], stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as parent:
            try:
                worker = observe_child(parent)
                if signal_to == 'parent':
                    parent.send_signal(signal.SIGINT)
                elif signal_to == 'worker':
                    os.kill(worker, signal.SIGKILL)
                out, err = parent.communicate(timeout=5)
                code, kind = {None: (5, 'deadline'), 'parent': (5, 'cancelled'),
                              'worker': (7, 'worker_io')}[signal_to]
                expect_failure(parent.returncode, out, err, code, kind)
                assert not target.exists() and not Path(f'/proc/{worker}').exists()
            finally:
                if parent.poll() is None:
                    parent.kill()
    print('PASS: Linux configured isolation, bounded binary and UTF-8 output, denial, trap, deadline and reap')


def process_adapter(exe, folder):
    check, _ = contract.make_host_project(folder / 'adapter-project', bounded_transport=True)
    executable = folder / 'binary adapter'
    fixture = contract.ROOT / 'tests/native/linux_adapter_fixture.py'
    executable.write_bytes(os.fsencode(f'#!{sys.executable}\n') + fixture.read_bytes())
    executable.chmod(0o700)
    log = folder / 'adapter-starts'
    log.touch()
    policy, config_path = check[6], check[8]
    config = json.loads(config_path.read_bytes())
    args = ['run', *check[1:], '--host-adapter', '0', 'v1', executable]

    def pids():
        return [int(row) for row in log.read_text(encoding='ascii').splitlines()]

    with open(os.devnull, 'rb') as sentinel:
        fd = sentinel.fileno()

        def environment(mode):
            return os.environ | {'BC_ADAPTER_TEST_LOG': str(log), 'BC_ADAPTER_TEST_MODE': mode,
                                 'BC_ADAPTER_TEST_FD': str(fd)}

        def run(arguments, mode, code, *, error=None, value=None, launched=True, version=2,
                input_bytes=None, expected_output=None):
            before = pids()
            result = subprocess.run([exe, *arguments, '--json' if version == 1 else '--json-v2'],
                                    env=environment(mode), pass_fds=(fd,), cwd=folder, input=input_bytes,
                                    capture_output=True, timeout=8)
            assert result.returncode == code and not result.stderr, result
            row = json.loads(result.stdout)
            assert row['return_i32'] == value, row
            assert row.get('output_b64') == expected_output, row
            assert row['schema'] == f'browniec.result/v{version}', row
            assert (row['error']['kind'] if row['error'] else None) == error, row
            after = pids()
            assert len(after) == len(before) + int(launched), (before, after, result)
            if launched:
                assert not Path(f'/proc/{after[-1]}').exists(), f'Unreaped adapter {after[-1]}'

        for version in (1, 2):
            run(args, 'success', 0, value=77, version=version)
            run([*args, '--isolated'], 'success', 0, value=77, version=version)
        for mode in ('correlation', 'binding', 'short', 'oversized', 'nonzero', 'duplicate'):
            run(args, mode, 4, error='unavailable')
            run([*args, '--isolated'], mode, 4, error='unavailable')

        run([*args[:-1], executable.name], 'success', 4, error='unavailable', launched=False)
        run([*args[:-1], folder / 'nonexistent'], 'success', 4, error='unavailable', launched=False)
        run([*args[:-2], 'v2', executable], 'success', 4, error='unavailable', launched=False)
        run([*args[:-3], '1', 'v1', executable], 'success', 4, error='unavailable', launched=False)
        run([*args[:-2], 'v2', executable, '--isolated'], 'success', 4, error='unavailable', launched=False)
        run([*args, '--isolated', '--host-replies', 'missing'], 'success', 4, error='unavailable', launched=False)
        run([*args, '--host-replies', 'missing'], 'success', 4, error='unavailable', launched=False)
        config_path.write_text(json.dumps(config | {'grants': []}), encoding='utf-8')
        run(args, 'success', 4, error='unavailable', launched=False)
        run([*args, '--isolated'], 'success', 4, error='unavailable', launched=False)

        short = config['limits'] | {'deadline_ms': 250}
        config_path.write_text(json.dumps(config | {'limits': short}), encoding='utf-8')
        run(args, 'slow', 5, error='deadline')
        run([*args, '--isolated'], 'slow', 5, error='deadline')
        ceiling = json.loads(policy.read_bytes())
        cancel_limits = config['limits'] | {'deadline_ms': 5000}
        config_path.write_text(json.dumps(config | {'limits': cancel_limits}), encoding='utf-8')
        policy.write_text(json.dumps(ceiling | {'run': cancel_limits}), encoding='utf-8')
        for route in (args, [*args, '--isolated']):
            before = pids()
            with subprocess.Popen([exe, *route, '--json-v2'], env=environment('cancel'), pass_fds=(fd,),
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
                try:
                    until = monotonic() + 3
                    while pids() == before and process.poll() is None and monotonic() < until:
                        sleep(0.005)
                    after = pids()
                    assert len(after) == len(before) + 1, after
                    process.send_signal(signal.SIGINT)
                    out, err = process.communicate(timeout=4)
                    row = json.loads(out)
                    assert process.returncode == 5 and not err and row['error']['kind'] == 'cancelled', (out, err)
                    assert pids() == after and not Path(f'/proc/{after[-1]}').exists(), after
                finally:
                    if process.poll() is None:
                        process.kill()
        project_path = check[2]
        project_data = json.loads(project_path.read_bytes())
        requirements = [*config['requires'], 'brownie.output.emit']
        for path, data, extra in (
            (project_path, project_data, {'requires': requirements}),
            (policy, ceiling, {'capabilities': requirements}),
            (config_path, config, {'requires': requirements, 'grants': requirements}),
        ):
            path.write_text(json.dumps(data | extra), encoding='utf-8')
        (project_path.parent / 'app.brc').write_bytes(
            b'module app; import helpers as service; pub fn i32 start(ref u8[] data){'
            b'output::emit(ref data); return service::calculate()+35;}'
        )
        payload = b'A\x00\xff'
        input_file = folder / 'adapter-input.bin'
        input_file.write_bytes(payload)
        encoded = base64.b64encode(payload).decode('ascii')
        run([*args, '--input', input_file], 'success', 0, value=77, expected_output=encoded)
        run([*args, '--stdin'], 'success', 0, value=77, input_bytes=payload, expected_output=encoded)
        run([*args, '--isolated', '--input', input_file], 'success', 0, value=77, expected_output=encoded)
        run([*args, '--isolated', '--stdin'], 'success', 0, value=77, input_bytes=payload, expected_output=encoded)
        output = folder / 'adapter-unpublished.bin'
        run([*args, '--stdin', '--output', output], 'duplicate', 4, error='unavailable', input_bytes=payload)
        assert not output.exists(), output
        run([*args, '--isolated', '--stdin', '--output', output], 'duplicate', 4, error='unavailable', input_bytes=payload)
        assert not output.exists(), output
    print('PASS: trusted and isolated Linux adapter framing, authority, one-shot launch, deadline, cancellation and reap')
    contract.check_multiple_process_adapters(exe, executable, folder / 'multiple-adapters')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('--configured-isolation', action='store_true',
                        help='Require the configured Linux project worker in this executable')
    args = parser.parse_args()
    exe = args.executable.resolve(strict=True)
    with exe.open('rb') as image:
        assert image.read(4) == b'\x7fELF', exe
    with TemporaryDirectory(prefix='brownie-linux-cli-') as work:
        folder = Path(work)
        isolated_input(exe, folder)
        contract.check_source_input(exe, folder)
        contract.check_project_input(exe, folder)
        contract.check_project_input_entry(exe, folder)
        contract.check_project_source_limit(exe, folder)
        contract.check_capabilities(exe, folder, linux_configured_isolation=args.configured_isolation)
        contract.check_scalar_i64(exe, folder)
        contract.check_scalar_i64_project(exe, folder)
        contract.check_isolated_i32(exe, folder)
        scalar_i32_lifecycle(exe, folder)
        contract.check_isolated_i64(exe, folder)
        contract.check_isolated_i64_batch(exe, folder)
        source = folder / 'isolated-i64.brc'
        source.write_bytes(b'module main; fn i64 evaluate(i64 x){return x;}')

        def limit_scalar_descriptors():
            resource.setrlimit(resource.RLIMIT_NOFILE, (4, 4))

        denied = subprocess.run([exe, 'eval-i64', source, '5', '--isolated', '--json'],
                                preexec_fn=limit_scalar_descriptors, capture_output=True, timeout=10)
        assert denied.returncode == 4 and not denied.stderr, denied
        report = json.loads(denied.stdout)
        assert report['status'] == 'error' and report['return_i64'] is None and report['error']['kind'] == 'unavailable', report
        batch_source = folder / 'snapshot-i64.brc'
        batch_cases = folder / 'snapshot-i64.csv'
        batch_source.write_bytes(source.read_bytes().ljust(4096, b' '))
        batch_cases.write_bytes(b'5,5\n' * 40)
        batch = [exe, 'test-i64', batch_source, batch_cases, '--isolated']
        denied_batch = subprocess.run(batch, preexec_fn=limit_scalar_descriptors, capture_output=True, timeout=10)
        assert (denied_batch.returncode, denied_batch.stdout, denied_batch.stderr) == (
            4, b'', b'test-i64: row 1: browniec: unavailable\n'), denied_batch
        with subprocess.Popen(batch, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as parent:
            try:
                child = observe_child(parent)
                # Later workers must see the snapshot even after the source path disappears.
                batch_source.unlink()
                out, err = parent.communicate(timeout=10)
                assert (parent.returncode, out, err) == (0, b'', b'test-i64: 40 cases passed\n'), (out, err)
                assert not Path(f'/proc/{child}').exists(), child
            finally:
                if parent.poll() is None:
                    parent.kill()
        print('PASS: Linux isolated scalar batch uses one snapshot and fails closed on worker launch')
        contract.check_option_preflight(exe, folder)
        contract.check_route_preflight(exe, folder)
        contract.check_test_project(exe, folder)
        contract.check_host_fixture_authoring(exe, folder)
        reject_unsafe_paths(exe, folder)
        worker_lifecycle(exe, folder)
        configured_output(exe, folder)
        if args.configured_isolation:
            isolated_configured_output(exe, folder)
            contract.check_common_isolation(exe, folder)
            contract.check_isolated_replay(exe, folder)
            contract.check_isolated_test_project(exe, folder)
        catalog = contract.make_host_check(folder)
        assert contract.check_json(exe, catalog, 0, version=2) is None
        replies = folder / 'host-replies.json'
        contract.check_host_reply_catalog_hash(exe, contract.make_host_run(catalog, replies), replies)
        contract.check_host_project(exe, *contract.make_host_project(folder / 'host-project'))
        process_adapter(exe, folder)
        version = json.loads(contract.invoke(exe, ['--version', '--json'], 0).stdout)
        assert version['restricted_scalar'] is False and version['isolated_tagged_values'] is False
        for flags in (['--isolated'], ['--host-adapter', '1', '1', 'missing']):
            error = contract.check_json(exe, ['run', 'missing.brc', *flags], 4, version=2)
            assert error == {'kind': 'unavailable', 'location': {'kind': 'none'}}, error
        direct = contract.invoke(exe, ['worker'], 4)
        assert not direct.stdout and not direct.stderr, direct
    print('PASS: Linux workers and cleanup, configured output, host replies and Windows-only delivery gates')


if __name__ == '__main__':
    main()
