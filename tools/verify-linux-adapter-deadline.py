"""Verify that native Linux CLI isolation never launches an expired host request."""

import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
contract = import_module('check-cli-contract')


def verify(exe: Path, cc: str, folder: Path) -> None:
    preload = folder / 'delay.so'
    subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-shared', '-fPIC', '-O2',
                    '-I' + str(ROOT), ROOT / 'tests/native/linux_host_deadline_fixture.c',
                    '-ldl', '-o', preload], check=True, timeout=30)
    check, _ = contract.make_host_project(folder / 'project', bounded_transport=True)
    configuration = check[8]
    run = json.loads(configuration.read_bytes())
    run['limits']['deadline_ms'] = 500
    configuration.write_text(json.dumps(run), encoding='utf-8')

    adapter = folder / 'adapter'
    adapter.write_bytes(os.fsencode(f'#!{sys.executable}\n') +
                        (ROOT / 'tests/native/linux_adapter_fixture.py').read_bytes())
    adapter.chmod(0o700)
    log = folder / 'adapter-starts'
    args = [exe, 'run', *check[1:], '--isolated', '--host-adapter', '0', 'v1', adapter, '--json-v2']
    with open(os.devnull, 'rb') as sentinel:
        fd = sentinel.fileno()
        env = dict(os.environ, LD_PRELOAD=str(preload), BC_ADAPTER_TEST_MODE='success',
                   BC_ADAPTER_TEST_LOG=str(log), BC_ADAPTER_TEST_FD=str(fd))
        env.pop('BC_TEST_DELAY_HOST_REQUEST', None)
        baseline = subprocess.run(args, env=env, pass_fds=(fd,), capture_output=True, timeout=8)
        assert baseline.returncode == 0 and baseline.stderr == b'delayed=0 execs=1\n', baseline
        assert json.loads(baseline.stdout)['return_i32'] == 77
        starts = log.read_bytes()
        assert len(starts.splitlines()) == 1
        delayed = subprocess.run(args, env=env | {'BC_TEST_DELAY_HOST_REQUEST': '1'},
                                 pass_fds=(fd,), capture_output=True, timeout=8)

    assert delayed.returncode == 5 and delayed.stderr == b'delayed=1 execs=0\n', delayed
    result = json.loads(delayed.stdout)
    assert result['status'] == 'error' and result['return_i32'] is None
    assert result['error'] == {'kind': 'deadline', 'location': {'kind': 'none'}}
    assert log.read_bytes() == starts


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('--cc', default='cc')
    args = parser.parse_args()
    if sys.platform != 'linux':
        parser.error('Linux is required')
    with TemporaryDirectory(prefix='brownie-adapter-deadline-') as temporary:
        verify(args.executable.resolve(strict=True), args.cc, Path(temporary))
    print('PASS: isolated host request after the guest deadline never launches an adapter')


if __name__ == '__main__':
    main()
