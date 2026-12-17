"""Build the Linux AMD64 ABI 3 development SDK without modifying ABI 2."""
import argparse
from hashlib import sha256
from importlib import import_module
import json
from pathlib import Path
import platform
import shutil
import tempfile

from abi3.domains import BYTE_PREFIX, fairy_domains
from embed_sdk_build import ROOT, LINUX_TARGET, emit, linux_stage, preview_bindings, write


def package(sdk, version):
    tools = ROOT/'tools/abi3'
    lib = sdk/'lib'
    for directory in (sdk/'bin', lib/'pkgconfig', lib/'cmake/Brownie', sdk/'examples'):
        directory.mkdir(parents=True)
    (sdk/'libbrownie.so.3').rename(lib/'libbrownie.so.3')
    (lib/'libbrownie.so').symlink_to('libbrownie.so.3')
    (sdk/'libbrownie.so.3').symlink_to('lib/libbrownie.so.3')
    (sdk/'libbrownie.so').symlink_to('libbrownie.so.3')
    shutil.copyfile(ROOT/'include/brownie_v3.h', sdk/'include/brownie_v3.h')
    shutil.copytree(ROOT/'schemas/v1', sdk/'schemas')
    shutil.copytree(ROOT/'schemas/v2', sdk/'schemas/v2')
    shutil.copyfile(ROOT/'LICENSE', sdk/'LICENSE')
    for name in ('domains.py', 'host.py', 'migrate.py', 'review.py'):
        shutil.copyfile(tools/name, sdk/name)
    launcher = sdk/'bin/browniec-sdk'
    shutil.copyfile(tools/'sdk_cli.py', launcher)
    launcher.chmod(0o755)
    for name in ('coupon-checkout.brc', 'shipping-fee.brc'):
        shutil.copyfile(ROOT/'examples'/name, sdk/'examples'/name)
    packet = (ROOT/'examples/packet-ledger.brc').read_text()
    write(sdk/'examples/packet-evaluate.brc', packet.replace('pub fn i32 main(', 'pub fn i32 evaluate('))
    shutil.copyfile(ROOT/'examples/embed/abi3-commerce.c', sdk/'examples/abi3-commerce.c')
    for name in ('bench_bytes.py', 'bench_bytes.c'):
        shutil.copyfile(tools/name, sdk/'examples'/name)
    rust = ROOT/'bindings/rust-v3'
    target = sdk/'bindings/rust-v3'
    shutil.copytree(rust/'src', target/'src')
    for name in ('Cargo.toml', 'Cargo.lock'):
        shutil.copyfile(rust/name, target/name)
    shutil.copyfile(tools/'BrownieConfig.cmake', lib/'cmake/Brownie/BrownieConfig.cmake')
    template = (tools/'brownie.pc.in').read_text(encoding='utf-8')
    write(lib/'pkgconfig/brownie.pc', template.replace('@VERSION@', version))


def build():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--optimized', action='store_true')
    parser.add_argument('--abi', choices=(3, 4), type=int, default=3)
    args = parser.parse_args()
    abi = args.abi
    profile = ROOT/f'tools/abi{abi}'
    if platform.system() != 'Linux' or platform.machine() != 'x86_64':
        parser.error('Linux AMD64 required')
    pin = json.loads((ROOT/'toolchain.json').read_bytes())
    compiler = ROOT/'build/toolchain/fairyc'
    target = pin['platforms']['linux/amd64']
    if sha256(compiler.read_bytes()).hexdigest() != target['sha256']:
        raise ValueError('Unexpected compiler')
    contract = json.loads((ROOT/'native/runtime-engine/transport.json').read_bytes())
    revision = target['compiler']['revision']
    if revision != contract['linuxCompilerRevision']:
        raise ValueError('Unexpected runtime revision')
    out = Path(tempfile.mkdtemp(prefix=f'abi{abi}-', dir=ROOT/'build'))
    print(out, flush=True)
    engine = out/'engine'
    tools = ROOT/'tools/abi3'
    if fairy_domains().encode() not in (tools/'main.fy').read_bytes():
        raise ValueError('Stale seal() domains. Regenerate the prefix block with python3 tools/abi3/domains.py')
    if f'b"{BYTE_PREFIX}"' not in (tools/'byte_rules.fy').read_text():
        raise ValueError('Stale byte deployment domain')
    shutil.copytree(ROOT/'src', engine/'src')
    shutil.copyfile(tools/'main.fy', engine/'src/main.fy')
    shutil.copyfile(tools/'cells.fy', engine/'src/cells.fy')
    shutil.copyfile(tools/'byte_fast.fy', engine/'src/byte_fast.fy')
    shutil.copyfile(tools/'byte_plan.fy', engine/'src/byte_plan.fy')
    shutil.copyfile(tools/'byte_rules.fy', engine/'src/byte_rules.fy')
    shutil.copyfile(profile/'sdk_contract.fy', engine/'src/sdk_contract.fy')
    shutil.copyfile(profile/'fairy.toml', engine/'fairy.toml')
    source = emit(compiler, engine, out/'generated.c', LINUX_TARGET)
    write(out/'bindings.h', preview_bindings(source, 'bc3_marker', 'V', 17))
    runtime = import_module('build-linux-c-sdk').runtime_source
    write(out/'runtime.c', runtime(ROOT/pin['source']['localRepository'], revision, contract['runtimeInputs']))
    flags = ['gcc', '-std=gnu11', '-D_GNU_SOURCE', '-fPIC', '-pthread', '-ffunction-sections',
             '-fdata-sections', '-O2' if args.optimized else '-O0', '-I'+str(ROOT/'include'),
             '-I'+str(ROOT/'native/runtime-engine'), '-I'+str(out)]
    for name, path in [('transport', tools/'transport.c'), ('runtime', out/'runtime.c'),
                       ('registry', profile/'registry.c')]:
        extra = ['-Wall', '-Wextra', '-Werror'] if name == 'registry' else []
        # Use dynamic TLS descriptors for late-loaded SDKs. Keep the
        # embedded runtime and unoptimized builds on their existing flags.
        if args.optimized and name in ('transport', 'registry'):
            extra.extend(['-mtls-dialect=gnu2', '-fno-plt'])
        if name == 'transport' and args.optimized:
            extra.append('-fstack-usage')
        if abi == 4:
            extra.extend(['-DBC_ABI4', '-I'+str(tools)])
        if name == 'runtime':
            extra = ['-DBC3_BYTE_HEAP', '-I'+str(tools)]
        linux_stage(f'GCC compile {name}', [*flags,*extra,'-c',path,'-o',out/(name+'.o')],timeout=600)
    sdk = out/'sdk'
    (sdk/'include').mkdir(parents=True)
    lib = sdk/f'libbrownie.so.{abi}'
    linux_stage(f'GCC link ABI {abi}', ['gcc','-shared','-pthread','-Wl,--gc-sections,-z,defs,-z,nodelete',
                    f'-Wl,-soname,libbrownie.so.{abi}',f'-Wl,--version-script={profile}/exports.map',
                    out/'transport.o',out/'runtime.o',out/'registry.o','-o',lib],timeout=120)
    digest = sha256(lib.read_bytes()).hexdigest()
    version = json.loads((engine/'fairy.lock').read_bytes())
    root = next(p for p in version['packages'] if p['role']=='root')
    if abi == 3:
        package(sdk, root['version'])
    else:
        import_module('abi4.package').package(sdk, root['version'])
    write(sdk/'receipt.json', json.dumps({
        'version':root['version'], 'abiRevision':abi, 'compilerRevision':revision,
        'sourceDigest':root['sourceDigest'], 'librarySha256':digest,
        'optimized':args.optimized, 'target':LINUX_TARGET,
    },indent=2)+'\n')
    print(lib, digest, flush=True)


if __name__ == '__main__':
    build()
