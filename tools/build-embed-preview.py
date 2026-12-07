"""Build the Windows x64 trusted scalar preview DLL with the pinned Fairy compiler."""

import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import mkdtemp

from cli_package import checked_release_source
from runtime_engine_transport import bindings_header, project_layouts

ROOT = Path(__file__).resolve().parents[1]


def verify_rule_replacement(example, folder):
    policy = json.loads((folder / 'policy.json').read_bytes())
    policy['engine']['max_programs'] = 2
    write(folder / 'policy-replace.json', json.dumps(policy, separators=(',', ':')))
    subprocess.run([example, 'replace', 'policy-replace.json', 'run.json'],
                   cwd=folder, check=True, timeout=30)
WINDOWS_TARGET = 'x86_64-windows-msvc'


def load_tool(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'tools' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def emit(compiler, project, destination, target=WINDOWS_TARGET):
    subprocess.run([compiler, 'check'], cwd=project, check=True)
    with destination.open('wb') as stream:
        subprocess.run([compiler, 'experimental', 'emit-workspace-c', '--target', target, '--locked'],
                       cwd=project, stdout=stream, check=True)
    return destination.read_text(encoding='utf-8')


def preview_bindings(source):
    markers = re.findall(r'bc_embed_binding\(UINT32_C\((\d+)\)\);\s+'
                         r'goto (fy_b_\d+);\s*\2:\n(?:    [^\n]+\n)*?    [^\n]*\b(fy_fn_\d+)\(', source)
    if [int(number) for number, _, _ in markers] != list(range(1, 21)):
        raise RuntimeError('Unrecognized scalar preview transport')
    return ''.join(f'#define P{number} {symbol}\n' for number, _, symbol in markers)


def write(path, content):
    path.write_text(content, encoding='utf-8', newline='\n')


def prepare_engine(compiler, out, contract, target=WINDOWS_TARGET):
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


def prepare_registry(compiler, out, target=WINDOWS_TARGET):
    registry = out / 'registry'
    (registry / 'src').mkdir(parents=True)
    registry_tool = load_tool('build-abi-registry')
    write(registry / 'fairy.toml', registry_tool.MANIFEST)
    shutil.copyfile(ROOT / 'src/abi_handles.fy', registry / 'src/abi_handles.fy')
    shutil.copyfile(ROOT / 'tools/abi-registry/main.fy', registry / 'src/main.fy')
    generated = out / 'abi_registry_generated.c'
    emit(compiler, registry, generated, target)
    reviewed = json.loads((ROOT / 'tools/abi-registry/transport.json').read_bytes())
    expected = reviewed['transportSha256'] if target == WINDOWS_TARGET else reviewed['linuxTransportSha256']
    if hashlib.sha256(generated.read_bytes()).hexdigest() != expected:
        raise RuntimeError('Review the Fairy registry transport before using it in the preview')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--profile', choices=['development', 'optimized', 'all'], default='all')
    parser.add_argument('--release-source', action='store_true', help='record the clean source revision')
    args = parser.parse_args()
    if os.name != 'nt' or {key.upper() for key in os.environ} & {'CL', '_CL_', 'LINK'}:
        raise RuntimeError('Windows x64 and the default MSVC compiler/linker environment are required')
    compiler = ROOT / 'build/toolchain/fairyc.exe'
    contract = json.loads((ROOT / 'native/runtime-engine/transport.json').read_bytes())
    toolchain = json.loads((ROOT / 'toolchain.json').read_bytes())
    digest = hashlib.sha256(compiler.read_bytes()).hexdigest()
    if digest != contract['compilerSha256'] or digest != toolchain['platforms']['windows/amd64']['sha256']:
        raise RuntimeError('Pinned Fairy compiler differs from the Engine transport contract')
    release = checked_release_source(ROOT, 'windows/amd64') if args.release_source else {}
    out = Path(mkdtemp(prefix='embed-preview-', dir=ROOT / 'build'))
    print(f'Artifacts: {out}', flush=True)
    headers = out / 'include'
    headers.mkdir()
    fixtures = []
    for name in ('projected_reference', 'projected_record_reference',
                 'borrowed_buffer_views', 'borrowed_buffer_view_conflict'):
        source = (ROOT / 'tests/embed' / (name.replace('_', '-') + '.brc')).read_bytes()
        literals = ', '.join(str(byte) for byte in source)
        fixtures.append(f'static const uint8_t {name}_fixture[] = {{{literals}, 0}};\n')
    write(out / 'tagged_input_fixtures.h', ''.join(fixtures))
    header_hashes = {}
    for name in ('brownie.h', 'brownie_preview.h'):
        data = (ROOT / 'include' / name).read_bytes()
        (headers / name).write_bytes(data)
        header_hashes[name] = hashlib.sha256(data).hexdigest()

    prepare_engine(compiler, out, contract)
    prepare_registry(compiler, out)

    sdk = (ROOT / toolchain['source']['localRepository']).resolve()
    # Fairy C's Windows x64 runtime uses MSVC's 16-byte malloc alignment.
    runtime = ['#define FY_STD_SYSTEM_HEAP_MAX_ALIGNMENT_V0 ((size_t)16)']
    for row in contract['runtimeInputs']:
        data = subprocess.check_output(['git', 'show', f"{row['revision']}:{row['path']}"], cwd=sdk)
        if hashlib.sha256(data).hexdigest() != row['sha256']:
            raise RuntimeError(f"Pinned runtime changed: {row['path']}")
        text = data.decode('utf-8')
        runtime.append(text.replace('@TRAP_EXIT_BASE@', '192').replace('@TRAP_RECEIPT_INCLUDE@', '')
                       .replace('@TRAP_RECEIPT_WRITE@', ''))
    write(out / 'runtime.c', '\n'.join(runtime))

    probe = load_tool('verify-runtime-store-probe')
    cl, env, _ = probe.native_environment(subprocess.check_output)
    includes = ['/I' + str(path) for path in (ROOT, ROOT/'native', headers,
                                             ROOT/'native/runtime-engine', out)]
    sources = [('preview', out/'preview.c', []), ('runtime', out/'runtime.c', []),
               ('registry', ROOT/'native/abi_registry.c', ['/Dfy_runtime_trap=bc_registry_trap',
                                                          '/Dfy_runtime_trap_at_v0=bc_registry_trap_at']),
               ('thread', ROOT/'native/abi_thread_identity.c', ['/DBC_ABI_WAIT_FOR_METADATA']),
               ('project', ROOT/'native/windows-project-cli.c', []),
               ('input', ROOT/'native/runtime_input_reader.c', []),
               ('adapter', ROOT/'native/host_adapter_process.c', [])]
    profiles = ['development', 'optimized'] if args.profile == 'all' else [args.profile]
    results = {}
    library_hashes = {}
    for profile in profiles:
        folder = out / profile
        folder.mkdir()
        flags = ['/nologo', '/std:c11', '/MT', '/Gy', '/Od' if profile == 'development' else '/O2', *includes]

        def native(*argv):
            subprocess.run([cl, *argv], cwd=folder, env=env, check=True, timeout=900)

        objects = []
        for name, path, extra in sources:
            obj = folder / (name + '.obj')
            native(*flags, *extra, '/c', path, '/Fo' + str(obj))
            objects.append(obj)
        dll = folder / 'brownie-preview.dll'
        native('/nologo', *objects, '/LD', '/Fe' + str(dll), '/link', '/OPT:REF', 'bcrypt.lib', 'ntdll.lib')
        host = folder / 'preview-host.exe'
        native(*flags, '/W4', '/WX', ROOT/'tests/embed/preview_host.c', '/Fe' + str(host),
               '/link', folder/'brownie-preview.lib')
        shutil.copyfile(ROOT/'tools/runtime-policy/reference/policy.pure.json', folder/'policy.json')
        shutil.copyfile(ROOT/'tools/runtime-policy/reference/run-base.json', folder/'run.json')
        shutil.copyfile(ROOT/'tools/runtime-policy/reference/policy.output.json', folder/'policy-output.json')
        output_run = json.loads((folder/'run.json').read_bytes())
        output_run['requires'] = output_run['grants'] = ['brownie.output.emit']
        output_run['limits']['output_bytes'] = 2
        write(folder/'run-output.json', json.dumps(output_run, separators=(',', ':')))
        host_policy = json.loads((folder/'policy.json').read_bytes())
        host_policy['capabilities'] = ['host.example.check']
        write(folder/'policy-host.json', json.dumps(host_policy, separators=(',', ':')))
        host_run = json.loads((folder/'run.json').read_bytes())
        host_run['requires'] = host_run['grants'] = host_policy['capabilities']
        write(folder/'run-host.json', json.dumps(host_run, separators=(',', ':')))
        subprocess.run([host], cwd=folder, check=True, timeout=30)
        sample = folder / 'sdk-host.exe'
        native(*flags, '/W4', '/WX', ROOT/'examples/embed/sdk-host.c', '/Fe' + str(sample),
               '/link', folder/'brownie-preview.lib')
        verify_rule_replacement(sample, folder)
        process_test = ROOT / 'tests/embed/preview_process_host.c'
        shutil.copyfile(dll, folder / 'brownie-preview-copy.dll')
        fixture = folder / 'incompatible-owner.dll'
        native(*flags, '/W4', '/WX', '/DBC_INCOMPATIBLE_OWNER_FIXTURE', process_test,
               '/LD', '/Fe' + str(fixture))
        process_host = folder / 'preview-process-host.exe'
        native(*flags, '/W4', '/WX', process_test, '/Fe' + str(process_host))
        for args in ([], ['incompatible']):
            subprocess.run([process_host, *args], cwd=folder, check=True, timeout=30)
        results[profile] = hashlib.sha256(dll.read_bytes()).hexdigest()
        library_hashes[profile] = hashlib.sha256((folder / 'brownie-preview.lib').read_bytes()).hexdigest()
    if release and release != checked_release_source(ROOT, 'windows/amd64'):
        raise RuntimeError('Windows SDK source changed during the build')
    write(out / 'receipt.json', json.dumps({
        **({'release': release} if release else {}),
        'compilerSha256': digest,
        'dllSha256': results,
        'importLibrarySha256': library_hashes,
        'headerSha256': header_hashes,
    }, indent=2) + '\n')


if __name__ == '__main__':
    main()
