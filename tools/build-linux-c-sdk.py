"""Build the Linux AMD64 trusted-host C SDK with the pinned Fairy C toolchain."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
from tempfile import mkdtemp

import packet_ledger
from cli_package import checked_release_source
from embed_sdk_build import LINUX_TARGET as TARGET
from embed_sdk_build import ROOT, linux_stage, prepare_engine, prepare_registry, runtime_chunk, verify_rule_replacement, write


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def runtime_source(repository, revision, inputs):
    # Match the glibc AMD64 allocator alignment used by Fairy's native build.
    runtime = ['#define FY_STD_SYSTEM_HEAP_MAX_ALIGNMENT_V0 ((size_t)16)']
    for row in inputs:
        if 'windows' in row['path']:
            continue
        data = linux_stage(f'Git runtime input {row["path"]}', ['git', 'show', f'{revision}:{row["path"]}'],
                           cwd=repository, stdout=subprocess.PIPE, timeout=30)
        if hashlib.sha256(data).hexdigest() != row['sha256']:
            raise RuntimeError(f'Pinned runtime changed: {row["path"]}')
        text = data.decode('utf-8').replace('@TRAP_EXIT_BASE@', '192')
        runtime.append(runtime_chunk(row['path'], text.replace('@TRAP_RECEIPT_INCLUDE@', '')
                                     .replace('@TRAP_RECEIPT_WRITE@', '')))
    return '\n'.join(runtime)


RULE_FILES = ('shipping-fee.brc', 'shipping-fee.csv', 'coupon-checkout.brc', 'coupon-checkout.csv')
HOST_FILES = ('commerce-host.c', 'ledger-header.brc', 'ledger-checksum.brc', 'ledger-total.brc')
COMMERCE_FILES = (*RULE_FILES, *HOST_FILES, 'ledger-cases.h', 'policy-commerce.json',
                  'run-scalar.json', 'run-denied.json', 'run-granted.json')


def commerce_examples(examples, reference):
    for name in RULE_FILES:
        shutil.copyfile(ROOT / 'examples' / name, examples / name)
    for name in HOST_FILES:
        shutil.copyfile(ROOT / 'examples/embed' / name, examples / name)

    # Preserve the CLI oracle, including the exact record with only its checksum removed.
    cases = packet_ledger.fixed_cases()
    good = next(c.data for c in cases if c.name == 'single-record')
    cases.append(packet_ledger.Case('missing-last-byte', good[:-1], packet_ledger.expected_value(good[:-1])))
    rows = ['/* Generated from tools/packet_ledger.py. */']
    for case in cases:
        data = ','.join(str(b) for b in case.data) or '0'
        rows.append(f'{{"{case.name}", {case.expected}, {len(case.data)}, {{{data}}}}},')
    write(examples / 'ledger-cases.h', '\n'.join(rows) + '\n')

    policy = json.loads((reference / 'policy.pure.json').read_bytes())
    policy['capabilities'] = ['host.file.read']
    write(examples / 'policy-commerce.json', json.dumps(policy, indent=2) + '\n')
    for mode in ('scalar', 'denied', 'granted'):
        run = json.loads((reference / 'run-base.json').read_bytes())
        if mode == 'scalar':
            run['entry']['function'] = 'evaluate'
            run['limits'].update(fuel=256, input_bytes=0, output_bytes=0, host_calls=0)
        else:
            run['requires'] = policy['capabilities']
            if mode == 'granted':
                run['grants'] = run['requires']
        write(examples / f'run-{mode}.json', json.dumps(run, indent=2) + '\n')


def package_examples(sdk):
    examples = sdk / 'examples'
    examples.mkdir()
    reference = ROOT / 'tools/runtime-policy/reference'
    commerce_examples(examples, reference)
    shutil.copyfile(ROOT / 'examples/embed/sdk-host.c', examples / 'sdk-host.c')
    shutil.copyfile(reference / 'policy.output.json', examples / 'policy-output.json')
    shutil.copyfile(reference / 'policy.host-test.json', examples / 'policy-host.json')
    shutil.copyfile(reference / 'policy.pure.json', examples / 'policy-staged.json')
    shutil.copyfile(reference / 'run-base.json', examples / 'run-staged.json')
    for name, capability in (('output', 'brownie.output.emit'), ('host', 'host.example.check')):
        run = json.loads((reference / 'run-base.json').read_bytes())
        run['requires'] = run['grants'] = [capability]
        if name == 'output':
            run['limits']['output_bytes'] = 2
        write(examples / f'run-{name}.json', json.dumps(run, separators=(',', ':')) + '\n')


def verify_sdk(cc, work, sdk):
    tests = work / 'sdk-checks'
    tests.mkdir()
    identity = tests / 'linux-abi-identity'
    subprocess.run([cc, '-std=c11', '-D_GNU_SOURCE', '-DBC_ABI_WAIT_FOR_METADATA', '-pthread',
                    '-Wall', '-Wextra', '-Werror', '-I' + str(ROOT / 'native'),
                    ROOT / 'tests/native/linux_abi_identity.c', '-o', identity], check=True, timeout=120)
    subprocess.run([identity], check=True, timeout=30)
    shutil.copyfile(ROOT / 'tools/runtime-policy/reference/policy.pure.json', tests / 'policy.json')
    shutil.copyfile(ROOT / 'tools/runtime-policy/reference/run-base.json', tests / 'run.json')
    shutil.copyfile(ROOT / 'tools/runtime-policy/reference/policy.output.json', tests / 'policy-output.json')
    (tests / 'examples').symlink_to(sdk / 'examples', target_is_directory=True)
    clients = ((sdk / 'examples/sdk-host.c', 'sdk-host', [('bytes',), ('host',)]),
               (ROOT / 'tests/embed/compatibility_host.c', 'compatibility-host', [()]),
               (ROOT / 'tests/embed/linux_sdk_host.c', 'linux-sdk-host', [()]))
    if (sdk / 'examples/commerce-host.c').is_file():
        clients += ((sdk / 'examples/commerce-host.c', 'commerce-host', [()]),)
    if (sdk / 'include/brownie_scalar_entry.h').is_file():
        clients += ((ROOT / 'tests/embed/scalar_entry_host.c', 'scalar-entry-host', [()]),)
    session_header = sdk / 'include/brownie_compile_session.h'
    if session_header.is_file() and b'BC_HOST_PROJECT_COMPILE_SESSION_REVISION' in session_header.read_bytes():
        clients += ((ROOT / 'tests/embed/host_compile_session.c', 'host-compile-session',
                     [('examples/policy-host.json', 'examples/run-host.json', 'run.json')]),)
    for source, name, cases in clients:
        exe = tests / name
        subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-pthread',
                        '-I' + str(sdk / 'include'), source, '-L' + str(sdk), '-lbrownie',
                        '-Wl,-rpath,' + str(sdk), '-o', exe], check=True, timeout=120)
        for arguments in cases:
            subprocess.run([exe, *arguments], cwd=tests, check=True, timeout=30)
        if name == 'sdk-host':
            session = sdk / 'include/brownie_compile_session.h'
            staged = session.is_file()
            header = session.read_bytes() if staged else b''
            verify_rule_replacement(exe, tests, staged=staged, project=b'BC_PROJECT_COMPILE_SESSION_REVISION' in header,
                                    deferred=b'BC_PROJECT_COMPILE_SESSION_REVISION_V2' in header,
                                    measured=b'BC_PROJECT_COMPILE_SESSION_REVISION_V3' in header)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'build/toolchain/fairyc')
    parser.add_argument('--fairyc-repository', type=Path)
    parser.add_argument('--cc', default=os.environ.get('CC', 'cc'))
    parser.add_argument('--profile', choices=['development', 'optimized'], default='optimized')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--rule-phase-probe', action='store_true',
                      help='time scalar preparation and dispatch in a standalone coupon host')
    mode.add_argument('--scalar-work-probe', action='store_true',
                      help='run the standalone scalar project work verifier')
    mode.add_argument('--release-source', action='store_true', help='record the clean source revision')
    args = parser.parse_args()
    if sys.platform != 'linux' or platform.machine() != 'x86_64':
        parser.error('Linux AMD64 is required')
    toolchain = json.loads((ROOT / 'toolchain.json').read_bytes())
    contract = json.loads((ROOT / 'native/runtime-engine/transport.json').read_bytes())
    compiler = args.compiler.resolve()
    if digest(compiler) != toolchain['platforms']['linux/amd64']['sha256']:
        raise RuntimeError('Fairy C compiler differs from the pinned Linux toolchain')
    release = checked_release_source(ROOT, 'linux/amd64') if args.release_source else {}
    repository = (args.fairyc_repository or ROOT / toolchain['source']['localRepository']).resolve()
    revision = contract.get('linuxCompilerRevision', contract['compilerRevision'])
    selected = toolchain['platforms']['linux/amd64'].get('compiler', toolchain['compiler'])
    if revision != selected['revision']:
        raise RuntimeError('Linux compiler and Engine runtime revision disagree')
    (ROOT / 'build').mkdir(exist_ok=True)
    work = Path(mkdtemp(prefix='linux-c-sdk-', dir=ROOT / 'build'))
    print(f'Artifacts: {work}', flush=True)
    sdk = work / 'sdk'
    (sdk / 'include').mkdir(parents=True)
    header = sdk / 'include/brownie.h'
    shutil.copyfile(ROOT / 'include/brownie.h', header)
    session_header = sdk / 'include/brownie_compile_session.h'
    shutil.copyfile(ROOT / 'include/brownie_compile_session.h', session_header)
    scalar_header = sdk / 'include/brownie_scalar_entry.h'
    shutil.copyfile(ROOT / 'include/brownie_scalar_entry.h', scalar_header)
    instrument = None
    if args.rule_phase_probe:
        from rule_phase_probe import instrument
    prepare_engine(compiler, work, contract, TARGET, instrument=instrument)
    prepare_registry(compiler, work, TARGET)
    write(work / 'runtime.c', runtime_source(repository, revision, contract['runtimeInputs']))
    names = ('preview', 'runtime', 'abi_registry', 'thread')
    flags = [args.cc, '-std=gnu11', '-D_GNU_SOURCE', '-fPIC', '-pthread', '-ffunction-sections',
             '-fdata-sections', '-O0' if args.profile == 'development' else '-O2',
             *['-I' + str(path) for path in (ROOT, ROOT/'native', ROOT/'include',
                                            ROOT/'native/runtime-engine', work)]]
    sources = (work/'preview.c', work/'runtime.c', ROOT/'native/abi_registry.c', work/'thread.c')
    write(sources[-1], '#define BC_ABI_WAIT_FOR_METADATA\n#include "linux-abi-thread-identity.inc"\n')
    objects = []
    for name, source in zip(names, sources):
        obj = work / (name + '.o')
        extra = ['-Dfy_runtime_trap=bc_registry_trap', '-Dfy_runtime_trap_at_v0=bc_registry_trap_at'] \
            if name == 'abi_registry' else []
        if args.scalar_work_probe and name in {'preview', 'runtime'}:
            extra = ['-DBC_SCALAR_WORK_PROBE']
        subprocess.run([*flags, *extra, '-c', source, '-o', obj], check=True, timeout=900)
        objects.append(obj)
    if args.rule_phase_probe:
        host = work / 'rule-phase-probe'
        package_examples(sdk)
        subprocess.run([*flags, '-DBROWNIE', '-DBC_RULE_PHASE_PROBE', '-Wall', '-Wextra', '-Werror',
                        ROOT/'tools/bench-rule-host.c', *objects, '-o', host], check=True, timeout=120)
        fixtures = sdk / 'examples'
        subprocess.run([host, fixtures/'coupon-checkout.csv', fixtures/'coupon-checkout.brc',
                        fixtures/'policy-commerce.json', fixtures/'run-scalar.json'], check=True, timeout=30)
        return
    if args.scalar_work_probe:
        host = work / 'scalar-work-probe'
        subprocess.run([*flags, '-DBC_SCALAR_WORK_PROBE', '-Wall', '-Wextra', '-Werror',
                        ROOT/'tests/embed/scalar_entry_host.c', *objects, '-o', host],
                       check=True, timeout=120)
        shutil.copyfile(ROOT/'tools/runtime-policy/reference/policy.pure.json', work/'policy.json')
        shutil.copyfile(ROOT / 'tools/runtime-policy/reference/policy.output.json', work / 'policy-output.json')
        subprocess.run([host], cwd=work, check=True, timeout=90)
        return
    library = sdk / 'libbrownie.so.2'
    symbol_map = ROOT / 'native/runtime-engine/linux-sdk.map'
    subprocess.run([args.cc, '-shared', '-pthread', '-Wl,--gc-sections,-z,defs,-z,nodelete',
                    '-Wl,-soname,libbrownie.so.2', f'-Wl,--version-script={symbol_map}',
                    *objects, '-o', library], check=True, timeout=120)
    (sdk / 'libbrownie.so').symlink_to(library.name)
    package_examples(sdk)
    verify_sdk(args.cc, work, sdk)
    if release and release != checked_release_source(ROOT, 'linux/amd64'):
        raise RuntimeError('Linux SDK source changed during the build')
    write(sdk / 'receipt.json', json.dumps({
        **({'release': release, 'cc': subprocess.check_output([args.cc, '--version'], text=True,
                                                               timeout=15).splitlines()[0]} if release else {}),
        'target': TARGET, 'profile': args.profile, 'abiRevision': 2, 'compilerRevision': revision,
        'compilerSha256': digest(compiler), 'librarySha256': digest(library),
        'headerSha256': digest(header), 'sessionHeaderSha256': digest(session_header),
        'scalarHeaderSha256': digest(scalar_header),
    }, indent=2) + '\n')


if __name__ == '__main__':
    main()
