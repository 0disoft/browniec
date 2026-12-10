"""Build the Windows x64 trusted scalar preview DLL with the pinned Fairy compiler."""

import argparse
import hashlib
from importlib import import_module
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import mkdtemp

from cli_package import checked_release_source
from embed_sdk_build import ROOT, WINDOWS_TARGET, prepare_engine, prepare_registry, runtime_chunk, verify_rule_replacement, write


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--profile', choices=['development', 'optimized', 'all'], default='all')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--scalar-work-probe', action='store_true',
                      help='run the standalone scalar project work verifier')
    mode.add_argument('--release-source', action='store_true', help='record the clean source revision')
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
    for name in ('brownie.h', 'brownie_preview.h', 'brownie_compile_session.h', 'brownie_scalar_entry.h'):
        data = (ROOT / 'include' / name).read_bytes()
        (headers / name).write_bytes(data)
        header_hashes[name] = hashlib.sha256(data).hexdigest()

    prepare_engine(compiler, out, contract, WINDOWS_TARGET)
    prepare_registry(compiler, out, WINDOWS_TARGET)

    sdk = (ROOT / toolchain['source']['localRepository']).resolve()
    # Fairy C's Windows x64 runtime uses MSVC's 16-byte malloc alignment.
    runtime = ['#define FY_STD_SYSTEM_HEAP_MAX_ALIGNMENT_V0 ((size_t)16)']
    for row in contract['runtimeInputs']:
        data = subprocess.check_output(['git', 'show', f"{row['revision']}:{row['path']}"], cwd=sdk)
        if hashlib.sha256(data).hexdigest() != row['sha256']:
            raise RuntimeError(f"Pinned runtime changed: {row['path']}")
        text = data.decode('utf-8')
        runtime.append(runtime_chunk(row['path'], text.replace('@TRAP_EXIT_BASE@', '192')
                                     .replace('@TRAP_RECEIPT_INCLUDE@', '').replace('@TRAP_RECEIPT_WRITE@', '')))
    write(out / 'runtime.c', '\n'.join(runtime))

    probe = import_module('verify-runtime-store-probe')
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
        probe_flag = ['/DBC_SCALAR_WORK_PROBE'] if args.scalar_work_probe else []
        for name, path, extra in sources:
            obj = folder / (name + '.obj')
            native(*flags, *extra, *(probe_flag if name in {'preview', 'runtime'} else []),
                   '/Brepro', '/c', path, '/Fo' + obj.name)
            objects.append(obj)
        if args.scalar_work_probe:
            host = folder / 'scalar-work-probe.exe'
            native(*flags, *probe_flag, '/W4', '/WX', ROOT/'tests/embed/scalar_entry_host.c',
                   *(obj.name for obj in objects), '/Fe' + str(host),
                   '/link', '/INCREMENTAL:NO', '/OPT:REF', 'bcrypt.lib', 'ntdll.lib')
            shutil.copyfile(ROOT/'tools/runtime-policy/reference/policy.pure.json', folder/'policy.json')
            shutil.copyfile(ROOT / 'tools/runtime-policy/reference/policy.output.json', folder / 'policy-output.json')
            subprocess.run([host], cwd=folder, check=True, timeout=90)
            continue
        dll = folder / 'brownie-preview.dll'
        native('/nologo', *(obj.name for obj in objects), '/LD', '/Fe' + dll.name,
               '/link', '/INCREMENTAL:NO', '/OPT:REF', '/Brepro', 'bcrypt.lib', 'ntdll.lib')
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
        host_session = folder / 'host-compile-session.exe'
        native(*flags, '/W4', '/WX', ROOT/'tests/embed/host_compile_session.c', '/Fe' + str(host_session),
               '/link', folder/'brownie-preview.lib')
        subprocess.run([host_session, 'policy-host.json', 'run-host.json', 'run.json'],
                       cwd=folder, check=True, timeout=30)
        scalar_host = folder / 'scalar-entry-host.exe'
        native(*flags, '/W4', '/WX', ROOT/'tests/embed/scalar_entry_host.c', '/Fe' + str(scalar_host),
               '/link', folder/'brownie-preview.lib')
        subprocess.run([scalar_host], cwd=folder, check=True, timeout=30)
        sample = folder / 'sdk-host.exe'
        native(*flags, '/W4', '/WX', ROOT/'examples/embed/sdk-host.c', '/Fe' + str(sample),
               '/link', folder/'brownie-preview.lib')
        verify_rule_replacement(sample, folder, measured=True)
        process_test = ROOT / 'tests/embed/preview_process_host.c'
        shutil.copyfile(dll, folder / 'brownie-preview-copy.dll')
        fixture = folder / 'incompatible-owner.dll'
        native(*flags, '/W4', '/WX', '/DBC_INCOMPATIBLE_OWNER_FIXTURE', process_test,
               '/LD', '/Fe' + str(fixture))
        process_host = folder / 'preview-process-host.exe'
        native(*flags, '/W4', '/WX', process_test, '/Fe' + str(process_host))
        for arguments in ([], ['incompatible']):
            subprocess.run([process_host, *arguments], cwd=folder, check=True, timeout=30)
        results[profile] = hashlib.sha256(dll.read_bytes()).hexdigest()
        library_hashes[profile] = hashlib.sha256((folder / 'brownie-preview.lib').read_bytes()).hexdigest()
    if args.scalar_work_probe:
        return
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
