"""Provision the reviewed native Fairy C compiler without shell dependencies."""
import argparse
from datetime import datetime, timezone
import hashlib
from http.client import HTTPException
import json
import os
from pathlib import Path
import platform
import re
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
from time import monotonic
from urllib.parse import urlsplit
from urllib.request import urlopen
import zipfile


SOURCE_PATCHES = {
    'windows/amd64': Path('tools/fairyc-windows-release.patch'),
    'linux/amd64': Path('tools/fairyc-linux-release.patch'),
}
LOCAL_TIMEOUT_SECONDS = 30
FETCH_TIMEOUT_SECONDS = 180
BUILD_TIMEOUT_SECONDS = 900
MAX_RELEASE_BYTES = 64 * 1024 * 1024


class SetupError(Exception):
    pass


class CommandFailed(SetupError):
    def __init__(self, message, returncode):
        super().__init__(message)
        self.returncode = returncode


class InstallRollbackError(SetupError):
    pass


def digest(path):
    result = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(block)
    return result.hexdigest()


def host_target(system=None, machine=None):
    system = system or platform.system()
    machine = (machine or platform.machine()).lower()
    if system not in ('Windows', 'Linux') or machine not in ('amd64', 'x86_64'):
        raise SetupError('Supported hosts are Windows/AMD64 and Linux/AMD64.')
    return ('windows' if system == 'Windows' else 'linux') + '/amd64'


def platform_config(config, target):
    selected = dict(config)
    entry = config['platforms'][target]
    for key in ('compiler', 'sdk', 'bootstrap'):
        selected[key] = entry.get(key, config[key])
    return selected


def load_config(root):
    config = json.loads((root / 'toolchain.json').read_text(encoding='utf-8-sig'))
    lock = json.loads((root / 'fairy.lock').read_text(encoding='utf-8-sig'))
    if config.get('schema') != 'browniec.toolchain/v2':
        raise SetupError('Unsupported toolchain manifest.')
    expected_names = {'windows/amd64': 'fairyc.exe', 'linux/amd64': 'fairyc'}
    for target, item in config['platforms'].items():
        if target not in expected_names or item['executable'] != expected_names[target] or not re.fullmatch('[0-9a-f]{64}', item['sha256']):
            raise SetupError('Unsupported platform or invalid compiler identity.')
    target = host_target()
    if target not in config['platforms']:
        raise SetupError(f'No reviewed compiler identity for {target}.')
    config = platform_config(config, target)
    compiler = config['compiler']
    if not re.fullmatch('[0-9a-f]{40}', compiler['revision']):
        raise SetupError('Invalid compiler revision.')
    tag = compiler.get('tag')
    if tag is not None and (tag != compiler['version'] or not re.fullmatch(r'v[0-9]+[.][0-9]+[.][0-9]+(?:-[A-Za-z0-9.]+)?', tag)):
        raise SetupError('Invalid compiler tag.')
    archive = config['platforms'][target].get('releaseArchive')
    if archive:
        suffix = 'zip' if target.startswith('windows/') else 'tar.gz'
        if (not isinstance(archive.get('candidate', False), bool) or tag is None or not re.fullmatch(r'[0-9]+[.][0-9]+[.][0-9]+', compiler.get('bundledSdkVersion', ''))
                or not re.fullmatch(r'[a-z0-9][a-z0-9-]*[.]' + re.escape(suffix), archive['name'])
                or not re.fullmatch('[0-9a-f]{64}', archive['sha256'])):
            raise SetupError('Invalid release archive identity.')
    std = [p for p in lock['packages'] if p['role'] == 'standard-library']
    if len(std) != 1 or lock['language'] != config['language'] or any(
        std[0][key] != value for key, value in (
            ('sdkIdentity', config['sdk']['identity']), ('version', config['sdk']['version']),
            ('runtimeAbi', config['runtimeAbi']), ('sourceDigest', config['sdk']['sourceDigest']))):
        raise SetupError('toolchain.json and fairy.lock disagree; adopt the SDK and language together.')
    recipe = config['bootstrap']
    recipes = (
        ['-mod=readonly', '-trimpath', '-buildvcs=true'],
        ['-mod=readonly', '-trimpath', '-ldflags=-s -w'],
    )
    if archive:
        recipes = (['-mod=readonly', '-trimpath',
                    f'-ldflags=-s -w -X github.com/0disoft/fairyc/internal/releaseidentity.Version={tag}'],)
    if recipe['package'] != './cmd/fairyc' or recipe['buildFlags'] not in recipes:
        raise SetupError('Unsupported bootstrap build recipe.')
    base_tag = config['platforms'][target].get('bootstrapBaseTag')
    if base_tag is not None and (not archive or not re.fullmatch(r'v[0-9]+[.][0-9]+[.][0-9]+', base_tag)
                                 or base_tag == tag):
        raise SetupError('Invalid bootstrap base tag.')
    if recipe.get('embeddedSourceCrLf', []) not in ([], [
            'internal/cstdlib/stage0_linux_directory.c',
            'internal/cstdlib/stage0_linux_directory_paths.c']):
        raise SetupError('Unsupported embedded source line endings.')
    if not isinstance(recipe.get('taggedRelease', False), bool) or (recipe.get('taggedRelease') and not archive):
        raise SetupError('A tagged release build requires a pinned release archive.')
    local_tag = recipe.get('localVersionTag', False)
    if not isinstance(local_tag, bool) or (local_tag and (tag is None or 'sourcePatchSha256' not in recipe)):
        raise SetupError('A local version tag requires a patched compiler and an explicit tag name.')
    if 'sourcePatchSha256' in recipe:
        patch_sha = recipe['sourcePatchSha256']
        if not re.fullmatch('[0-9a-f]{64}', patch_sha):
            raise SetupError('Invalid release compiler patch identity.')
        if digest(root / SOURCE_PATCHES[target]) != patch_sha:
            raise SetupError('Release compiler patch SHA-256 mismatch.')
    return config


def child_environment(target):
    env = os.environ.copy()
    for key in list(env):
        if key.upper().startswith('GIT_'):
            del env[key]
    env.update(GOENV='off', GOWORK='off', GOTOOLCHAIN='local', GOFLAGS='', GOEXPERIMENT='',
               CGO_ENABLED='0', GOOS=target.split('/')[0], GOARCH='amd64', GOAMD64='v1',
               GIT_TERMINAL_PROMPT='0', GCM_INTERACTIVE='never', GIT_CONFIG_COUNT='0',
               GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)
    return env


def stop_command(process):
    if os.name == 'nt':
        if process.poll() is None:
            taskkill = Path(os.environ['SystemRoot']) / 'System32' / 'taskkill.exe'
            try:
                subprocess.run([taskkill, '/PID', str(process.pid), '/T', '/F'], check=True, timeout=10,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except (OSError, subprocess.SubprocessError):
                process.kill()
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait()


def run(arguments, *, cwd=None, env=None, error='Command failed', timeout=LOCAL_TIMEOUT_SECONDS):
    try:
        # Redirect to files so a descendant holding stdout or stderr cannot keep the parent waiting for EOF.
        with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
            with subprocess.Popen([str(a) for a in arguments], cwd=cwd, env=env, stdout=stdout, stderr=stderr,
                                  start_new_session=os.name != 'nt') as process:
                try:
                    code = process.wait(timeout=timeout)
                except subprocess.TimeoutExpired as exc:
                    stop_command(process)
                    raise SetupError(f'{error}: timed out after {timeout} seconds.') from exc
                except KeyboardInterrupt:
                    stop_command(process)
                    raise
            stdout.seek(0)
            stderr.seek(0)
            output = stdout.read().decode('utf-8', errors='replace').strip()
            if code:
                details = stderr.read().decode('utf-8', errors='replace').strip()
                raise CommandFailed(f'{error}: {details or output or f"exit status {code}"}', code)
    except OSError as exc:
        raise SetupError(f'{error}: {exc.strerror}') from exc
    return output


def build_source(config, root, scratch, target, source_repository=None):
    config = platform_config(config, target)
    env = child_environment(target)
    version = run(['go', 'env', 'GOVERSION'], env=env, error='Cannot identify Go')
    if version != config['bootstrap']['goVersion']:
        raise SetupError(f"Source bootstrap requires {config['bootstrap']['goVersion']}; install it separately or supply --compiler-file.")
    tag = config['compiler'].get('tag')
    local_tag = config['bootstrap'].get('localVersionTag', False)
    # An unpublished candidate has a release identity but no public Git tag.
    # Fetch the exact revision and the module base tag, then check the binary digest.
    if config['platforms'][target].get('releaseArchive', {}).get('candidate'):
        tag = None
    if source_repository:
        source = Path(source_repository).resolve()
        if not source.is_dir():
            raise SetupError('Source repository must be an existing local directory.')
    else:
        local = (root / config['source']['localRepository']).resolve()
        source = local if local.is_dir() else config['source']['repository']
        if isinstance(source, Path) and tag and not local_tag:
            try:
                run(['git', '-C', local, 'rev-parse', '--verify', '--quiet', f'refs/tags/{tag}^{{commit}}'],
                    env=env, error='Cannot check the adjacent compiler tag')
            except CommandFailed as exc:
                if exc.returncode != 1:
                    raise
                # The adjacent checkout may predate the public tag.
                source = config['source']['repository']
        if isinstance(source, str):
            url = urlsplit(source)
            if url.scheme != 'https' or not url.hostname or url.username or url.password or url.query or url.fragment:
                raise SetupError('Remote source must use HTTPS without embedded credentials.')
    checkout = scratch / 'source'
    template = scratch / 'empty-git-template'
    template.mkdir()
    run(['git', '-c', 'core.autocrlf=false', 'init', '--quiet', f'--template={template}', checkout], env=env,
        error='Cannot initialize isolated compiler source')
    for key, value in [('core.autocrlf', 'false'), ('core.longpaths', 'true')]:
        run(['git', '-C', checkout, 'config', key, value], env=env, error='Cannot configure isolated compiler source')
    entry = config['platforms'][target]
    archive = entry.get('releaseArchive')
    base_tag = entry.get('bootstrapBaseTag')
    shallow = [] if base_tag else ['--depth=1']
    fetch = ['git', '-C', checkout, 'fetch', '--quiet', '--no-tags', *shallow, '--', source]
    run([*fetch, config['compiler']['revision']], env=env, error='Cannot fetch the selected compiler commit',
        timeout=FETCH_TIMEOUT_SECONDS)
    if tag and not local_tag:
        reference = f'refs/tags/{tag}'
        # Go embeds the module version. Older archives predate their public tag.
        hide_tag = archive and not config['bootstrap'].get('taggedRelease')
        verified = 'refs/brownie/compiler-release' if hide_tag else reference
        run([*fetch, f'{reference}:{verified}'], env=env,
            error='Cannot fetch the selected compiler tag', timeout=FETCH_TIMEOUT_SECONDS)
        tagged = run(['git', '-C', checkout, 'rev-parse', verified + '^{commit}'], env=env)
        if tagged != config['compiler']['revision']:
            raise SetupError('Compiler tag does not match the selected revision.')
    if base_tag:
        reference = f'refs/tags/{base_tag}'
        run([*fetch, f'{reference}:{reference}'], env=env, error='Cannot fetch the compiler bootstrap base tag',
            timeout=FETCH_TIMEOUT_SECONDS)
        run(['git', '-C', checkout, 'merge-base', '--is-ancestor', reference, config['compiler']['revision']],
            env=env, error='Compiler bootstrap base tag is outside the release history')
    run(['git', '-C', checkout, 'checkout', '--quiet', '--detach', config['compiler']['revision']], env=env,
        error='Cannot check out the selected compiler commit')
    revision = run(['git', '-C', checkout, 'rev-parse', 'HEAD'], env=env)
    dirty = run(['git', '-C', checkout, 'status', '--porcelain', '--untracked-files=all'], env=env)
    if revision != config['compiler']['revision'] or dirty:
        raise SetupError('Compiler source identity mismatch or dirty isolated checkout.')
    if local_tag:
        # Reproduce the Go module version of the pinned patched build. The public
        # release tag is independent of this source pin. Only this scratch ref is written.
        run(['git', '-C', checkout, 'update-ref', f'refs/tags/{tag}', revision],
            env=env, error='Cannot create the pinned compiler build version tag')
    # These distribution inputs are embedded as raw bytes. Reproduce their
    # reviewed CRLF while proving the normalized Git content remains unchanged.
    embedded = config['bootstrap'].get('embeddedSourceCrLf', [])
    if embedded:
        for name in embedded:
            path = checkout / name
            content = path.read_bytes().replace(bytes((13, 10)), bytes((10,)))
            path.write_bytes(content.replace(bytes((10,)), bytes((13, 10))))
        run(['git', '-C', checkout, 'add', '--renormalize', '--', *embedded], env=env)
        run(['git', '-C', checkout, 'diff', '--cached', '--exit-code'], env=env,
            error='Embedded source normalization changed the pinned Git content')
        if run(['git', '-C', checkout, 'status', '--porcelain', '--untracked-files=all'], env=env):
            raise SetupError('Embedded source normalization left a dirty isolated checkout.')
    if 'sourcePatchSha256' in config['bootstrap']:
        patch = root / SOURCE_PATCHES[target]
        if digest(patch) != config['bootstrap']['sourcePatchSha256']:
            raise SetupError('Release compiler patch SHA-256 mismatch.')
        run(['git', '-C', checkout, 'apply', '--index', '--whitespace=error', '--', patch],
            env=env, error='Cannot apply the pinned Windows release compiler patch')
    candidate = scratch / config['platforms'][target]['executable']
    run(['go', 'build', *config['bootstrap']['buildFlags'], '-o', candidate, config['bootstrap']['package']],
        cwd=checkout, env=env, error='Compiler source build failed', timeout=BUILD_TIMEOUT_SECONDS)
    return candidate


def copy_release_bytes(source, destination):
    deadline = monotonic() + FETCH_TIMEOUT_SECONDS
    remaining = MAX_RELEASE_BYTES
    with destination.open('wb') as output:
        while block := source.read(1024 * 1024):
            remaining -= len(block)
            if remaining < 0 or monotonic() >= deadline:
                raise SetupError('Compiler release exceeded its size or time limit.')
            output.write(block)


def extract_release_compiler(archive, candidate, target):
    # Copy only the pinned root executable. No archive paths are extracted.
    if target.startswith('windows/'):
        with zipfile.ZipFile(archive) as package:
            members = [item for item in package.infolist() if item.filename == candidate.name]
            if len(members) != 1 or members[0].is_dir() or members[0].file_size > MAX_RELEASE_BYTES:
                raise SetupError('Invalid compiler executable in the release archive.')
            with package.open(members[0]) as executable:
                copy_release_bytes(executable, candidate)
    else:
        with tarfile.open(archive, 'r:gz') as package:
            members = [item for item in package if item.name == candidate.name]
            if len(members) != 1 or not members[0].isfile() or members[0].size > MAX_RELEASE_BYTES:
                raise SetupError('Invalid compiler executable in the release archive.')
            executable = package.extractfile(members[0])
            if executable is None:
                raise SetupError('Cannot read the compiler executable from the release archive.')
            with executable:
                copy_release_bytes(executable, candidate)


def download_release(config, scratch, target):
    entry = config['platforms'][target]
    release = entry['releaseArchive']
    source = config['source']['repository']
    repo = re.fullmatch(r'(https://github[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)[.]git', source)
    if repo is None:
        raise SetupError('Release acquisition requires a GitHub HTTPS source repository.')
    url = f"{repo[1]}/releases/download/{config['compiler']['tag']}/{release['name']}"
    archive = scratch / release['name']
    candidate = scratch / entry['executable']
    try:
        with urlopen(url, timeout=LOCAL_TIMEOUT_SECONDS) as response:
            copy_release_bytes(response, archive)
        if digest(archive) != release['sha256']:
            raise SetupError('Compiler release archive SHA-256 mismatch.')
        extract_release_compiler(archive, candidate, target)
    except (OSError, HTTPException, EOFError, tarfile.TarError, zipfile.BadZipFile) as exc:
        raise SetupError(f'Cannot acquire the pinned compiler release: {exc}') from exc
    return candidate


def validate_compiler(path, config, target, invoke=run):
    config = platform_config(config, target)
    entry = config['platforms'][target]
    if digest(path) != entry['sha256']:
        raise SetupError('Compiler SHA-256 mismatch; no executable was run or installed.')
    if target.startswith('linux/'):
        path.chmod(0o755)
    compiler = config['compiler']
    lines = invoke([path, '--version'], error='Cannot identify the verified compiler').splitlines()
    patched = 'sourcePatchSha256' in config['bootstrap']
    sdk_version = compiler.get('bundledSdkVersion', config['sdk']['version'])
    expected = [f"sdk: {config['sdk']['identity']} {sdk_version}",
                f"language: {config['language']}", f"runtime: {config['runtimeAbi']}",
                f"revision: {compiler['revision']}", f'modified: {str(patched).lower()}']
    if 'releaseArchive' in entry:
        release = invoke([path, '--release-version'], error='Cannot identify the compiler release')
        if release != compiler['version']:
            raise SetupError(f"Compiler identity mismatch: release {compiler['version']}")
    else:
        expected.append(f"compiler: {compiler['version']}" + ('+dirty' if patched else ''))
    for line in expected:
        if line not in lines:
            raise SetupError(f'Compiler identity mismatch: {line}')
    return lines


def write_receipt(path, data):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
    os.replace(temporary, path)


def publish_install(candidate, destination, receipt_path, receipt):
    previous = candidate.with_name('previous-compiler') if os.path.lexists(destination) else None
    if previous is not None:
        shutil.copy2(destination, previous, follow_symlinks=False)
    os.replace(candidate, destination)
    try:
        write_receipt(receipt_path, receipt)
    except (OSError, KeyboardInterrupt) as failure:
        try:
            if previous is None:
                destination.unlink()
            else:
                os.replace(previous, destination)
        except OSError as rollback_failure:
            recovery = f' Previous compiler preserved at {previous}.' if previous is not None else ''
            reason = str(failure) or 'setup cancelled'
            raise InstallRollbackError(
                f'Cannot publish the installation receipt ({reason}). '
                f'Compiler rollback failed ({rollback_failure}).{recovery}') from rollback_failure
        raise


def remove_scratch(path, parent, prefix):
    if path.is_symlink() or path.resolve().parent != parent.resolve() or not re.fullmatch(re.escape(prefix) + r'[a-zA-Z0-9_-]+', path.name):
        raise SetupError('Refusing cleanup outside the owned scratch directory.')

    def writable_retry(function, filename, error):
        if not isinstance(error, PermissionError):
            raise error
        # Git marks packed objects read-only on Windows.
        os.chmod(filename, stat.S_IREAD | stat.S_IWRITE)
        function(filename)

    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=writable_retry)
    else:
        shutil.rmtree(path, onerror=lambda fn, name, info: writable_retry(fn, name, info[1]))


def setup(root, compiler_file=None, source_repository=None, from_source=False, from_release=False):
    root = Path(root).resolve()
    if sum(map(bool, (compiler_file, source_repository, from_source, from_release))) > 1:
        raise SetupError('Choose one of --compiler-file, --source-repository, --from-source, or --from-release.')
    config = load_config(root)
    target = host_target()
    if target not in config['platforms']:
        raise SetupError(f'No reviewed compiler identity for {target}.')
    output = (root / 'build/toolchain').resolve()
    if not output.is_relative_to(root):
        raise SetupError('Toolchain output must stay inside the repository.')
    output.mkdir(parents=True, exist_ok=True)
    receipt_path = output / 'setup-receipt.json'
    write_receipt(receipt_path, dict(status='incomplete'))
    entry = config['platforms'][target]
    destination = output / entry['executable']
    scratch = None
    failure_reason = None
    try:
        mode = 'existing'
        candidate = None
        if not (compiler_file or source_repository or from_source or from_release) and destination.exists():
            version = validate_compiler(destination, config, target)
        else:
            scratch = Path(tempfile.mkdtemp(prefix='.setup-', dir=output))
            if compiler_file:
                mode = 'file'
                candidate = scratch / config['platforms'][target]['executable']
                shutil.copyfile(Path(compiler_file).resolve(), candidate)
            elif from_release or ('releaseArchive' in entry and not entry['releaseArchive'].get('candidate')
                                  and not (from_source or source_repository)):
                if 'releaseArchive' not in entry:
                    raise SetupError('No pinned compiler release for this host.')
                mode = 'release'
                candidate = download_release(config, scratch, target)
            else:
                mode = 'source-build'
                candidate = build_source(config, root, scratch, target, source_repository)
            version = validate_compiler(candidate, config, target)
        receipt = dict(schema='browniec.toolchain-setup/v2', status='passed', mode=mode, platform=target,
                       recordedAt=datetime.now(timezone.utc).isoformat(),
                       manifestSha256=digest(root / 'toolchain.json'), compilerSha256=digest(candidate or destination),
                       compilerVersion=version, artifact=destination.relative_to(root).as_posix())
        if candidate is None:
            write_receipt(receipt_path, receipt)
        else:
            publish_install(candidate, destination, receipt_path, receipt)
        return receipt
    except (SetupError, OSError, KeyboardInterrupt) as failure:
        if isinstance(failure, InstallRollbackError):
            # The scratch directory may hold the only remaining copy of the previous compiler.
            scratch = None
        failure_reason = str(failure) or 'Setup cancelled'
        # Diagnostics may contain private checkout paths. Keep them on stderr.
        try:
            write_receipt(receipt_path, dict(status='failed'))
        except OSError as receipt_failure:
            failure_reason += f'. Cannot record the failure receipt ({receipt_failure}).'
            raise SetupError(failure_reason) from failure
        raise
    finally:
        if scratch is not None:
            try:
                remove_scratch(scratch, output, '.setup-')
            except (SetupError, OSError) as cleanup_failure:
                if failure_reason is None:
                    raise
                raise SetupError(
                    f'{failure_reason} / Cannot clean up setup directory: {cleanup_failure}'
                ) from cleanup_failure


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument('--compiler-file')
    choice.add_argument('--source-repository')
    choice.add_argument('--from-source', action='store_true', help='rebuild even when a compiler is installed')
    choice.add_argument('--from-release', action='store_true', help='download the pinned compiler even when installed')
    args = parser.parse_args()
    try:
        receipt = setup(Path(__file__).resolve().parent.parent, args.compiler_file, args.source_repository, args.from_source, args.from_release)
    except (SetupError, OSError, ValueError, KeyError, TypeError) as exc:
        parser.exit(1, f'toolchain setup: {exc}\n')
    print(f"PASS: {receipt['mode']}; {receipt['artifact']}")


if __name__ == '__main__':
    main()
