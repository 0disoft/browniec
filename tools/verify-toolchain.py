"""Exercise native provisioning with isolated fixtures; no Brownie VM claims."""
import argparse
from datetime import datetime, timezone
import importlib.util
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('toolchain_setup', ROOT / 'tools/setup-toolchain.py')
SETUP = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SETUP)


def verify_timeout(work):
    started = work / 'command-child-started'
    resume = work / 'command-child-resume'
    completed = work / 'command-child-completed'
    child = '''
from pathlib import Path
import sys
import time
started, resume, completed = map(Path, sys.argv[1:])
started.touch()
for _ in range(200):
    if resume.exists():
        completed.touch()
        break
    time.sleep(0.05)
'''
    parent = '''
import subprocess
import sys
subprocess.run([sys.executable, '-B', '-c', *sys.argv[1:]], check=True)
'''
    try:
        SETUP.run([sys.executable, '-B', '-c', parent, child, started, resume, completed],
                  error='Cannot fetch fixture source', timeout=2)
    except SETUP.SetupError as exc:
        if str(exc) != 'Cannot fetch fixture source: timed out after 2 seconds.':
            raise
    else:
        raise SETUP.SetupError('A stalled toolchain command did not time out.')
    if not started.exists():
        raise SETUP.SetupError('The timeout fixture did not start the child process.')
    resume.touch()
    time.sleep(0.3)
    if completed.exists():
        raise SETUP.SetupError('A child of the timed-out toolchain command survived.')


def verify_receipt_rollback(root, compiler, previous=None, *, block_rollback=False):
    output = root / 'build/toolchain'
    output.mkdir(parents=True)
    destination = output / compiler.name
    if previous is not None:
        destination.write_bytes(previous)

    write_receipt = SETUP.write_receipt
    replace = os.replace

    def fail_success_receipt(path, receipt):
        if receipt['status'] == 'passed':
            if SETUP.digest(destination) != receipt['compilerSha256']:
                raise SETUP.SetupError('Fault injection did not reach the installed compiler.')
            raise PermissionError('injected receipt failure')
        write_receipt(path, receipt)

    def replace_file(source, target):
        if block_rollback and Path(source).name == 'previous-compiler':
            raise PermissionError('injected rollback failure')
        replace(source, target)

    try:
        with (patch.object(SETUP, 'write_receipt', side_effect=fail_success_receipt),
              patch.object(os, 'replace', side_effect=replace_file)):
            SETUP.setup(root, compiler_file=compiler)
    except SETUP.InstallRollbackError as exc:
        if not block_rollback or 'injected receipt failure' not in str(exc) or 'injected rollback failure' not in str(exc):
            raise
    except PermissionError as exc:
        if block_rollback or str(exc) != 'injected receipt failure':
            raise
    else:
        raise SETUP.SetupError('Installation accepted a failed success receipt.')

    if json.loads((output / 'setup-receipt.json').read_bytes()) != {'status': 'failed'}:
        raise SETUP.SetupError('The receipt did not record the failure.')
    scratch = list(output.glob('.setup-*'))
    if block_rollback:
        if len(scratch) != 1 or (scratch[0] / 'previous-compiler').read_bytes() != previous:
            raise SETUP.SetupError('The recovery copy was lost after a rollback failure.')
    elif scratch or (destination.read_bytes() if destination.exists() else None) != previous:
        raise SETUP.SetupError('Receipt failure left the compiler installation changed.')


def verify(source):
    config = SETUP.load_config(ROOT)
    target = SETUP.host_target()
    entry = config['platforms'][target]
    source_patch = SETUP.SOURCE_PATCHES[target]
    compiler = ROOT / 'build/toolchain' / entry['executable']
    SETUP.validate_compiler(compiler, config, target)
    output = (ROOT / 'build/toolchain-verification').resolve()
    if not output.is_relative_to(ROOT):
        raise SETUP.SetupError('Verification output must stay inside the repository.')
    output.mkdir(parents=True, exist_ok=True)
    receipt_path = output / 'receipt.json'
    SETUP.write_receipt(receipt_path, dict(status='incomplete'))
    scratch = Path(tempfile.mkdtemp(prefix='cases-', dir=output))
    cases = []

    def fixture(name):
        path = scratch / name
        (path / 'tools').mkdir(parents=True)
        for filename in ('toolchain.json', 'fairy.lock'):
            shutil.copyfile(ROOT / filename, path / filename)
        shutil.copyfile(ROOT / 'tools/setup-toolchain.py', path / 'tools/setup-toolchain.py')
        if 'sourcePatchSha256' in config['bootstrap']:
            shutil.copyfile(ROOT / source_patch, path / source_patch)
        return path

    def run(path, arguments, success, expected):
        result = subprocess.run([sys.executable, '-B', str(path / 'tools/setup-toolchain.py'), *map(str, arguments)],
                                capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=1200)
        if (result.returncode == 0) != success or expected not in result.stdout + result.stderr:
            raise SETUP.SetupError(f'Fixture failed ({path.name}): {result.stdout}{result.stderr}')
        if list((path / 'build/toolchain').glob('.setup-*')):
            raise SETUP.SetupError('Setup left a scratch directory behind.')

    def preserved(path):
        if SETUP.digest(path / 'build/toolchain' / entry['executable']) != entry['sha256']:
            raise SETUP.SetupError('Existing compiler was replaced by a rejected candidate.')

    def changed(path, edit):
        data = json.loads((path / 'toolchain.json').read_text())
        edit(data)
        (path / 'toolchain.json').write_text(json.dumps(data), encoding='utf-8')

    def wrong_version(compiler, recipe):
        actual = compiler['version']
        wrong = 'v0.0.0-wrong'
        compiler.update(version=wrong, tag=wrong)
        recipe['buildFlags'] = [flag.replace(f'Version={actual}', f'Version={wrong}')
                                for flag in recipe['buildFlags']]

    try:
        verify_timeout(scratch)
        cases.append('a stalled command and its child are stopped with a stage-specific timeout')
        installed = fixture('import')
        run(installed, ['--compiler-file', compiler], True, 'PASS: file')
        preserved(installed)
        cases.append('verified executable import')
        run(installed, [], True, 'PASS: existing')
        cases.append('existing compiler reuse')
        previous = b'previous compiler fixture'
        verify_receipt_rollback(fixture('restore-compiler'), compiler, previous)
        verify_receipt_rollback(fixture('remove-new-compiler'), compiler)
        verify_receipt_rollback(fixture('keep-recovery-compiler'), compiler, previous, block_rollback=True)
        cases.extend(('receipt failure restores the prior compiler',
                      'receipt failure on first install removes the candidate',
                      'rollback failure preserves the recovery copy and both errors'))
        bad = scratch / entry['executable']
        bad.write_text('Unverified input must never execute.', encoding='utf-8')
        with patch.object(SETUP, 'run', side_effect=AssertionError('Unverified compiler executed')):
            try:
                SETUP.validate_compiler(bad, config, target)
            except SETUP.SetupError as exc:
                if 'SHA-256 mismatch' not in str(exc):
                    raise
            else:
                raise SETUP.SetupError('Corrupt candidate accepted.')
        run(installed, ['--compiler-file', bad], False, 'SHA-256 mismatch')
        preserved(installed)
        cases.append('corrupt input rejected before execution; existing compiler preserved')
        if 'releaseArchive' in entry:
            with (patch.object(SETUP, 'urlopen', return_value=bad.open('rb')),
                  patch.object(SETUP, 'extract_release_compiler', side_effect=AssertionError('Unverified archive opened'))):
                try:
                    SETUP.setup(installed, from_release=True)
                except SETUP.SetupError as exc:
                    if 'release archive SHA-256 mismatch' not in str(exc):
                        raise
                else:
                    raise SETUP.SetupError('Corrupt release archive accepted.')
            preserved(installed)
            cases.append('corrupt release archive rejected before extraction; existing compiler preserved')
        def wrong_selected(c):
            selected = SETUP.platform_config(c, target)
            wrong_version(selected['compiler'], selected['bootstrap'])
        changed(installed, wrong_selected)
        run(installed, ['--compiler-file', compiler], False, 'Compiler identity mismatch')
        preserved(installed)
        cases.append('version metadata mismatch rejected; existing compiler preserved')
        overridden = fixture('platform-override')
        run(overridden, ['--compiler-file', compiler], True, 'PASS: file')
        def override_version(c):
            compiler, recipe = dict(config['compiler']), dict(config['bootstrap'])
            wrong_version(compiler, recipe)
            c['platforms'][target].update(compiler=compiler, bootstrap=recipe)
        changed(overridden, override_version)
        run(overridden, ['--compiler-file', compiler], False, 'Compiler identity mismatch')
        preserved(overridden)
        cases.append('host-specific identity overrides default; rejected override preserves compiler')
        changed(installed, lambda c: c['sdk'].update(version='incorrect-sdk'))
        run(installed, [], False, 'toolchain.json and fairy.lock disagree')
        cases.append('SDK lock mismatch rejected')
        tampered = fixture('tampered')
        (tampered / 'build/toolchain').mkdir(parents=True)
        shutil.copyfile(bad, tampered / 'build/toolchain' / entry['executable'])
        run(tampered, [], False, 'SHA-256 mismatch')
        cases.append('tampered cached compiler rejected before execution')
        if 'sourcePatchSha256' in config['bootstrap']:
            tampered_patch = fixture('tampered-patch')
            (tampered_patch / source_patch).write_bytes(b'unreviewed patch')
            run(tampered_patch, ['--from-source'], False, 'patch SHA-256 mismatch')
            cases.append('tampered compiler patch rejected before bootstrap')
        rebuilt = fixture('source')
        changed(rebuilt, lambda c: c['source'].update(localRepository=os.path.relpath(source, rebuilt)))
        (rebuilt / 'build/toolchain').mkdir(parents=True)
        shutil.copyfile(bad, rebuilt / 'build/toolchain' / entry['executable'])
        run(rebuilt, ['--from-source'], True, 'PASS: source-build')
        preserved(rebuilt)
        cases.append('explicit isolated source bootstrap replaces old install with the pinned SHA-256')
        changed(rebuilt, lambda c: SETUP.platform_config(c, target)['compiler'].update(revision='0' * 40))
        run(rebuilt, ['--source-repository', source], False, 'Cannot fetch the selected compiler commit')
        preserved(rebuilt)
        cases.append('unavailable source commit rejected; existing compiler preserved')
        if (SETUP.host_target('Windows', 'AMD64'), SETUP.host_target('Linux', 'x86_64')) != ('windows/amd64', 'linux/amd64'):
            raise SETUP.SetupError('Platform selection mismatch.')
        cases.append('Windows and Linux AMD64 platform selection (logic only)')
        for system, machine in [('Darwin', 'arm64'), ('Linux', 'aarch64'), ('Windows', 'ARM64')]:
            try:
                SETUP.host_target(system, machine)
            except SETUP.SetupError:
                pass
            else:
                raise SETUP.SetupError('Unsupported host accepted.')
        cases.append('unsupported OS and architecture rejected')
        inherited = os.environ.copy()
        with patch.dict(os.environ, {'GIT_WORK_TREE': 'untrusted', 'GIT_CONFIG_KEY_0': 'test', 'GOFLAGS': '-race'}):
            env = SETUP.child_environment(target)
            if 'GIT_WORK_TREE' in env or 'GIT_CONFIG_KEY_0' in env or env['GOFLAGS'] or env['GOTOOLCHAIN'] != 'local':
                raise SETUP.SetupError('Bootstrap environment was not sanitized.')
        if os.environ != inherited:
            raise SETUP.SetupError('Parent environment was modified.')
        cases.append('Git and Go overrides sanitized without mutating parent environment')
        receipt = dict(schema='browniec.toolchain-verification/v2', status='passed',
                       recordedAt=datetime.now(timezone.utc).isoformat(), platform=target,
                       pythonVersion=platform.python_version(), compilerSha256=entry['sha256'],
                       compilerRevision=config['compiler']['revision'], goVersion=config['bootstrap']['goVersion'],
                       cases=cases, count=len(cases), sourceSha256=[dict(path=p, sha256=SETUP.digest(ROOT / p))
                           for p in ['toolchain.json', 'fairy.lock', 'tools/setup-toolchain.py', 'tools/setup-toolchain.ps1',
                                     'tools/verify-toolchain.py', 'tools/verify-toolchain.ps1',
                                     *([source_patch.as_posix()] if 'sourcePatchSha256' in config['bootstrap'] else [])]],
                       limitations=['Native provisioning checks on the recorded host only; not a Brownie VM regression.',
                                    'Platform-selection logic does not establish Linux native execution.',
                                    'HTTPS acquisition, empty module caches and clean-machine setup were not exercised.'])
        SETUP.write_receipt(receipt_path, receipt)
        return receipt
    finally:
        SETUP.remove_scratch(scratch, output, 'cases-')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-repository', type=Path, default=ROOT.parent / 'fairyc')
    args = parser.parse_args()
    try:
        receipt = verify(args.source_repository.resolve())
    except (SETUP.SetupError, OSError, ValueError, KeyError, TypeError) as exc:
        parser.exit(1, f'toolchain verification: {exc}\n')
    print(f"PASS: {receipt['count']} provisioning cases; build/toolchain-verification/receipt.json")


if __name__ == '__main__':
    main()
