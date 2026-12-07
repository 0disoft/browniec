"""Run the Linux file, worker and result contract against an already built ELF."""

import argparse
import importlib
import json
import os
from pathlib import Path
import resource
import shutil
import signal
import subprocess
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


def expect_failure(code, raw, stderr, expected_code, kind):
    assert code == expected_code and not stderr and len(raw.splitlines()) == 1, (code, raw, stderr)
    row = json.loads(raw)
    assert row == {
        'schema': 'browniec.result/v2', 'profile': PROFILE, 'command': 'run',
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
        contract.check_option_preflight(exe, folder)
        contract.check_test_project(exe, folder)
        reject_unsafe_paths(exe, folder)
        worker_lifecycle(exe, folder)
        configured_output(exe, folder)
        if args.configured_isolation:
            isolated_configured_output(exe, folder)
        catalog = contract.make_host_check(folder)
        assert contract.check_json(exe, catalog, 0, version=2) is None
        replies = folder / 'host-replies.json'
        contract.check_host_reply_catalog_hash(exe, contract.make_host_run(catalog, replies), replies)
        contract.check_host_project(exe, *contract.make_host_project(folder / 'host-project'))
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
