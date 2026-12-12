"""Prepare the shared Fairy C transport and smoke fixture for native C SDK builds."""

import hashlib
import json
import os
import signal
from importlib import import_module
from pathlib import Path
import re
import shutil
import subprocess

from runtime_engine_transport import bindings_header, project_layouts

ROOT = Path(__file__).resolve().parents[1]
WINDOWS_TARGET = 'x86_64-windows-msvc'
LINUX_TARGET = 'x86_64-linux-gnu'
REGISTRY_TRANSPORT_KEYS = {
    WINDOWS_TARGET: 'transportSha256',
    LINUX_TARGET: 'linuxTransportSha256',
}


def write(path: Path, content: str) -> None:
    path.write_text(content, encoding='utf-8', newline='\n')


def runtime_chunk(path, source):
    if path.endswith('/stage0_system_heap.c'):
        return ('#include "compile_metrics.inc"\n' + source +
                '\n#undef FY_STD_SYSTEM_HEAP_MALLOC_V0\n#undef FY_STD_SYSTEM_HEAP_FREE_V0\n')
    return source


def linux_stage(stage, args, *, timeout, cwd=None, stdout=None):
    """Bound the entire Linux command group, including compiler subprocesses."""
    with subprocess.Popen(args, cwd=cwd, stdout=stdout, start_new_session=True) as process:
        try:
            output, _ = process.communicate(timeout=timeout)
        except (subprocess.TimeoutExpired, KeyboardInterrupt) as failure:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
            if isinstance(failure, KeyboardInterrupt):
                raise
            raise RuntimeError(f'{stage} timed out after {timeout} seconds') from failure
        if process.returncode:
            raise subprocess.CalledProcessError(process.returncode, args, output=output)
        return output


def emit(compiler: Path, project: Path, destination: Path, target: str) -> str:
    if target == LINUX_TARGET:
        linux_stage('Fairy C lock', [compiler, 'lock'], cwd=project, timeout=600)
        lock = json.loads((project / 'fairy.lock').read_bytes())
        pin = json.loads((ROOT / 'toolchain.json').read_bytes())
        std = [p for p in lock['packages'] if p['role'] == 'standard-library']
        expected = 1 if project.name == 'engine' else 0
        if len(std) != expected or lock['language'] != pin['language'] or any(
                p['sdkIdentity'] != pin['sdk']['identity'] or p['runtimeAbi'] != pin['runtimeAbi']
                or p['version'] != pin['sdk']['version'] or p['sourceDigest'] != pin['sdk']['sourceDigest']
                for p in std):
            raise RuntimeError('Generated workspace differs from the Linux language or SDK pin')
    else:
        subprocess.run([compiler, 'check'], cwd=project, check=True)
    with destination.open('wb') as stream:
        command = [compiler, 'experimental', 'emit-workspace-c', '--target', target, '--locked']
        if target == LINUX_TARGET:
            linux_stage('Fairy C emission', command, cwd=project, stdout=stream, timeout=600)
        else:
            subprocess.run(command, cwd=project, stdout=stream, check=True)
    return destination.read_text(encoding='utf-8')


def preview_bindings(source: str, marker='bc_embed_binding', prefix='P', count=73) -> str:
    markers = re.findall(rf'{marker}\(UINT32_C\((\d+)\)\);\s+'
                         r'goto (fy_b_\d+);', source)
    if sorted(int(number) for number, _ in markers) != list(range(1, count + 1)):
        raise RuntimeError(f'Unrecognized preview transport {marker}')
    # Block labels repeat across functions. All markers must be in the same
    # owner, but branch targets can be emitted out of marker order.
    first = source.index(f'{marker}(UINT32_C(')
    owner = source[source.rfind('\n}', 0, first):source.index('\n}', first)]
    blocks = dict(re.findall(r'^(fy_b_\d+):\n((?:    [^\n]*\n)+)', owner, re.MULTILINE))
    result = []
    for number, label in markers:
        calls = re.findall(r'\b(fy_fn_\d+)\(', blocks.get(label, ''))
        if len(calls) != 1:
            raise RuntimeError(f'Unrecognized preview binding {prefix}{number}')
        result.append(f'#define {prefix}{number} {calls[0]}\n')
    return ''.join(result)


def prepare_engine(compiler: Path, out: Path, contract, target: str, *, instrument=None) -> None:
    engine = out / 'engine'
    shutil.copytree(ROOT / 'src', engine / 'src')
    shutil.copyfile(ROOT / 'tools/embed-preview/main.fy', engine / 'src/main.fy')
    shutil.copyfile(ROOT / 'fairy.toml', engine / 'fairy.toml')
    if instrument:
        instrument(engine / 'src')
    source = emit(compiler, engine, out / 'generated.c', target)
    project_layouts(source, contract)
    write(out / 'bindings.h', bindings_header(contract) + preview_bindings(source) +
          preview_bindings(source, 'bc_embed_host_binding', 'H', 19))
    write(out / 'preview.c', '#define main bc_preview_unused_main\n#include "generated.c"\n#undef main\n'
          '#include "abi_thread_identity.h"\n#include "bindings.h"\n'
          '#define BC_SDK_COMPILE_METRICS\n#include "bridge.inc"\n#define BC_VALUE_TRANSPORT\n#define BC_VALUE_ENGINE_OWNER\n'
          '#include "windows-value-invocation.c"\n#include "preview.inc"\n')


def prepare_registry(compiler: Path, out: Path, target: str) -> None:
    registry = out / 'registry'
    (registry / 'src').mkdir(parents=True)
    registry_tool = import_module('build-abi-registry')
    manifest = registry_tool.MANIFEST
    if target == LINUX_TARGET:
        language = json.loads((ROOT / 'toolchain.json').read_bytes())['language']
        manifest = manifest.replace('fairyc-language/20', language)
    write(registry / 'fairy.toml', manifest)
    shutil.copyfile(ROOT / 'src/abi_handles.fy', registry / 'src/abi_handles.fy')
    shutil.copyfile(ROOT / 'tools/abi-registry/main.fy', registry / 'src/main.fy')
    generated = out / 'abi_registry_generated.c'
    emit(compiler, registry, generated, target)
    reviewed = json.loads((ROOT / 'tools/abi-registry/transport.json').read_bytes())
    if hashlib.sha256(generated.read_bytes()).hexdigest() != reviewed[REGISTRY_TRANSPORT_KEYS[target]]:
        raise RuntimeError('Review the Fairy registry transport before using it in the preview')


def verify_rule_replacement(example: Path, folder: Path, *, staged=True, project=True, deferred=True, measured=False) -> None:
    policy = json.loads((folder / 'policy.json').read_bytes())
    policy['engine']['max_programs'] = 2
    write(folder / 'policy-replace.json', json.dumps(policy, separators=(',', ':')))
    subprocess.run([example, 'replace', 'policy-replace.json', 'run.json'],
                   cwd=folder, check=True, timeout=30)
    if not staged:
        return
    result = subprocess.run([example, 'staged', 'policy-replace.json', 'run.json'],
                            cwd=folder, check=True, timeout=30, capture_output=True)
    if b'PASS staged replacement:' not in result.stdout:
        raise RuntimeError(f'Staged SDK discovery fell back to synchronous compilation: {result.stdout!r}')
    print(result.stdout.decode().strip(), flush=True)
    if project:
        run = json.loads((folder / 'run.json').read_bytes())
        verify_staged_project(example, folder, policy, run, deferred=deferred, measured=measured)


def verify_staged_project(example: Path, folder: Path, policy, run, *, env=None, deferred=False, measured=False) -> None:
    # Stage admission prepays compiler Fuel. The padded 16 KiB case takes
    # more stages than the default policy allows.
    policy['compile']['fuel'] = 100_000_000
    if deferred:
        write(folder / 'run-original-session.json', json.dumps(run, separators=(',', ':')))
    run['entry'] = {'module': 'app', 'function': 'solve'}
    write(folder / 'policy-project-session.json', json.dumps(policy, separators=(',', ':')))
    write(folder / 'run-project-session.json', json.dumps(run, separators=(',', ':')))
    subprocess.run([example, 'staged-project', 'policy-project-session.json', 'run-project-session.json'],
                   cwd=folder, env=env, check=True, timeout=30)
    if deferred:
        subprocess.run([example, 'staged-deferred', 'policy-project-session.json', 'run-project-session.json',
                        'run-original-session.json'], cwd=folder, env=env, check=True, timeout=30)
        subprocess.run([example, 'staged-scalar-rules', 'policy-project-session.json',
                        'run-original-session.json'], cwd=folder, env=env, check=True, timeout=30)
    if measured:
        subprocess.run([example, 'staged-measured', 'policy-project-session.json', 'run-project-session.json'],
                       cwd=folder, env=env, check=True, timeout=30)
