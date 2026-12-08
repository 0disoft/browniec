"""Prepare the shared Fairy C transport and smoke fixture for native C SDK builds."""

import hashlib
from importlib import import_module
import json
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


def emit(compiler: Path, project: Path, destination: Path, target: str) -> str:
    subprocess.run([compiler, 'check'], cwd=project, check=True)
    with destination.open('wb') as stream:
        subprocess.run([compiler, 'experimental', 'emit-workspace-c', '--target', target, '--locked'],
                       cwd=project, stdout=stream, check=True)
    return destination.read_text(encoding='utf-8')


def preview_bindings(source: str) -> str:
    markers = re.findall(r'bc_embed_binding\(UINT32_C\((\d+)\)\);\s+'
                         r'goto (fy_b_\d+);\s*\2:\n(?:    [^\n]+\n)*?    [^\n]*\b(fy_fn_\d+)\(', source)
    if [int(number) for number, _, _ in markers] != list(range(1, 28)):
        raise RuntimeError('Unrecognized scalar preview transport')
    return ''.join(f'#define P{number} {symbol}\n' for number, _, symbol in markers)


def prepare_engine(compiler: Path, out: Path, contract, target: str) -> None:
    engine = out / 'engine'
    shutil.copytree(ROOT / 'src', engine / 'src')
    shutil.copyfile(ROOT / 'tools/embed-preview/main.fy', engine / 'src/main.fy')
    shutil.copyfile(ROOT / 'fairy.toml', engine / 'fairy.toml')
    source = emit(compiler, engine, out / 'generated.c', target)
    project_layouts(source, contract)
    write(out / 'bindings.h', bindings_header(contract) + preview_bindings(source))
    write(out / 'preview.c', '#define main bc_preview_unused_main\n#include "generated.c"\n#undef main\n'
          '#include "abi_thread_identity.h"\n#include "bindings.h"\n'
          '#include "bridge.inc"\n#define BC_VALUE_TRANSPORT\n#define BC_VALUE_ENGINE_OWNER\n'
          '#include "windows-value-invocation.c"\n#include "preview.inc"\n')


def prepare_registry(compiler: Path, out: Path, target: str) -> None:
    registry = out / 'registry'
    (registry / 'src').mkdir(parents=True)
    registry_tool = import_module('build-abi-registry')
    write(registry / 'fairy.toml', registry_tool.MANIFEST)
    shutil.copyfile(ROOT / 'src/abi_handles.fy', registry / 'src/abi_handles.fy')
    shutil.copyfile(ROOT / 'tools/abi-registry/main.fy', registry / 'src/main.fy')
    generated = out / 'abi_registry_generated.c'
    emit(compiler, registry, generated, target)
    reviewed = json.loads((ROOT / 'tools/abi-registry/transport.json').read_bytes())
    if hashlib.sha256(generated.read_bytes()).hexdigest() != reviewed[REGISTRY_TRANSPORT_KEYS[target]]:
        raise RuntimeError('Review the Fairy registry transport before using it in the preview')


def verify_rule_replacement(example: Path, folder: Path, *, staged=True, project=True) -> None:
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
        verify_staged_project(example, folder, policy, run)


def verify_staged_project(example: Path, folder: Path, policy, run, *, env=None) -> None:
    # Stage admission prepays compiler Fuel. The padded 16 KiB case takes
    # more stages than the default policy allows.
    policy['compile']['fuel'] = 100_000_000
    run['entry'] = {'module': 'app', 'function': 'solve'}
    write(folder / 'policy-project-session.json', json.dumps(policy, separators=(',', ':')))
    write(folder / 'run-project-session.json', json.dumps(run, separators=(',', ':')))
    subprocess.run([example, 'staged-project', 'policy-project-session.json', 'run-project-session.json'],
                   cwd=folder, env=env, check=True, timeout=30)
