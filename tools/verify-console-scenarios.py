"""Exercise compile-only and deterministic console routes through the native CLI."""

import argparse
from hashlib import file_digest
from importlib import import_module
import json
import os
from shutil import copytree
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / 'examples/take-stones.brc'
PROJECT = ROOT / 'examples/projects/interactive-stones/project.json'
INTRO = b'Take the last stone to win.\n'
FIRST = b'7 left. Take 1-3 (0 quits): '
WIN = INTRO + FIRST + b'Computer takes 1.\n3 left. Take 1-3 (0 quits): You win!\n'
QUIT = INTRO + FIRST + b'\nGoodbye.\n'
INVALID_THEN_QUIT = INTRO + FIRST + b'Choose an available count from 1 to 3.\n' + FIRST + b'\nGoodbye.\n'


def invoke(exe, args, status, *, stdout=b'', stderr=b''):
    run = subprocess.run([exe, *args], stdin=subprocess.DEVNULL, capture_output=True, timeout=8)
    assert run.returncode == status and run.stdout == stdout and stderr in run.stderr, run
    if not stderr:
        assert not run.stderr, run
    return run.stderr


def verify(exe, folder):
    script, expected = (folder / name for name in ('input', 'expected'))
    command = ['console', 'test', GAME, script, expected]
    invoke(exe, ['console', 'check', GAME], 0, stderr=b'checked\n')
    invoke(exe, ['console', 'check', GAME, '--isolated'], 2, stderr=b'usage')
    invoke(exe, ['console', 'test', GAME, script], 2, stderr=b'usage')
    invalid = folder / 'invalid.brc'
    invalid.write_bytes(b'module main; fn i32 main(){return ;}')
    diagnostic = invoke(exe, ['console', 'check', invalid], 3, stderr=b'browniec:')
    assert diagnostic == invoke(exe, ['console', 'test', invalid, script, expected], 3, stderr=b'browniec:')

    for content, output in [
        (b'3\n3\n', WIN), (b'3\r\n3', WIN), (b'', QUIT), (b'0\n', QUIT),
        (b'x' * 4093 + b'\n0\n', INVALID_THEN_QUIT),
    ]:
        script.write_bytes(content)
        expected.write_bytes(output)
        invoke(exe, command, 0, stdout=b'PASS console scenario\n')

    script.write_bytes(b'0\r\nmore\n')
    expected.write_bytes(QUIT)
    invoke(exe, command, 1, stderr=b'unused console input at byte 3\n')
    script.write_bytes(b'0\n')
    for output, offset in [(b'!' + QUIT[1:], 0), (QUIT[:-1], len(QUIT) - 1), (QUIT + b'!', len(QUIT))]:
        expected.write_bytes(output)
        invoke(exe, command, 1, stderr=f'console output differs at byte {offset}\n'.encode())

    for file in (script, expected):
        script.write_bytes(b'0\n')
        expected.write_bytes(QUIT)
        file.write_bytes(b'x' * 4097)
        invoke(exe, command, 3, stderr=b'compile_limit')
    script.unlink()
    invoke(exe, command, 7, stderr=b'io')


def verify_project(exe, folder):
    source = folder / 'stones'
    copytree(PROJECT.parent, source)
    project = source / 'project.json'
    script, expected = (folder / name for name in ('project-input', 'project-expected'))
    check = ['console', 'check', '--project', project]
    test = ['console', 'test', '--project', project, script, expected]
    invoke(exe, check, 0, stderr=b'checked\n')
    for content, output in [(b'3\n3\n', WIN), (b'3\r\n3', WIN), (b'', QUIT)]:
        script.write_bytes(content)
        expected.write_bytes(output)
        invoke(exe, test, 0, stdout=b'PASS console scenario\n')
    expected.write_bytes(b'wrong')
    invoke(exe, test, 1, stderr=b'console output differs at byte 0\n')
    for args in (['console', 'run', '--project', project],
                 ['run', '--project', project, '--interactive']):
        run = subprocess.run([exe, *args], input=b'3\n3\n', capture_output=True, timeout=8)
        assert (run.returncode, run.stdout, run.stderr) == (0, WIN, b''), run
    invoke(exe, ['console', 'run', '--project', project, '--timeout-ms', '0'], 2, stderr=b'usage')
    invoke(exe, ['console', 'run', '--project', project, '--isolated'], 2, stderr=b'usage')
    rules = source / 'rules.brc'
    rules.write_bytes(b'module rules; pub fn i32 computer(i32 stones){return ;}')
    diagnostic = invoke(exe, check, 3, stderr=b'rules.brc')
    assert diagnostic == invoke(exe, test, 3, stderr=b'rules.brc')

    # The console cannot supply shared-byte input to the entry. Check and run
    # reject that signature before starting a guest or reading a scenario.
    rules.write_bytes(b'module rules; pub fn i32 computer(i32 stones){return 1;}')
    (source / 'stones.brc').write_bytes(
        b'module stones; pub fn i32 play(ref u8[] data){return 7;}')
    script.unlink()
    invoke(exe, check, 2, stderr=b'usage')
    invoke(exe, test, 2, stderr=b'usage')

    # A project requiring another capability is denied before opening a member.
    rules.unlink()
    metadata = json.loads(project.read_bytes())
    metadata['requires'] = ['console.interactive', 'brownie.output.emit']
    project.write_text(json.dumps(metadata), encoding='utf-8')
    invoke(exe, check, 4, stderr=b'unavailable')


def verify_windows_profiles(images):
    executables = [(profile, (images / profile / 'browniec.exe').resolve(strict=True))
                   for profile in ('development', 'release')]
    hashes = []
    for _, exe in executables:
        with exe.open('rb') as image:
            hashes.append(file_digest(image, 'sha256').digest())
    if hashes[0] == hashes[1]:
        raise ValueError('Development and release must be distinct Windows builds')

    contract = import_module('check-cli-contract')
    for profile, exe in executables:
        with TemporaryDirectory(prefix='brownie-console-', dir=exe.parent) as temporary:
            folder = Path(temporary)
            verify(exe, folder)
            verify_project(exe, folder)
            contract.check_host_project(exe, *contract.make_host_project(folder / 'catalog-project'))
        print(f'PASS Windows {profile}: live and scripted console, catalog check and replay')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path, nargs='?')
    parser.add_argument('--windows-profiles', type=Path,
                        help='test both development/browniec.exe and release/browniec.exe from this directory')
    args = parser.parse_args()
    if (args.executable is None) == (args.windows_profiles is None):
        parser.error('pass one executable or --windows-profiles')
    if args.windows_profiles:
        if os.name != 'nt':
            parser.error('--windows-profiles requires Windows')
        verify_windows_profiles(args.windows_profiles.resolve(strict=True))
        return
    exe = args.executable.resolve(strict=True)
    with TemporaryDirectory(prefix='brownie-console-scenario-') as temporary:
        verify(exe, Path(temporary))
        verify_project(exe, Path(temporary))
    print('PASS single-file and project console checks, scripted play, EOF, CRLF, mismatch positions and file limits')


if __name__ == '__main__':
    main()
