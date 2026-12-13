"""Count compact VM work in an isolated copy of a Linux ABI 3 build."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from embed_sdk_build import ROOT, LINUX_TARGET, emit, preview_bindings, write

CASES = ('valid', 'truncated', 'checksum', 'fuel', 'empty', 'constant')
# Fail on source drift. Never link instrumentation into the timed SDK.
HOOKS = {
    'constant_leaves': 'if(plan.mode>=3 && *remaining>=cost(plan.blocks[entry])){',
    'forwarded_entries': 'if(plan.mode==2 && *remaining>=cost(plan.blocks[pc])){',
    'direct_exits': 'if(*remaining>=leave){',
    'ordinary_blocks': 'let usize stop=pc+take;',
    'dispatches': 'while(pc<stop){',
    'field_entries': 'if(run>>56!=0){',
    'span_attempts': 'if(span==0){break;}',
    'direct_headers': 'if(span<64 || span>=128){continue;}',
    'guard_entries': 'if(run>>55==1){',
    'guard_attempts': 'if(run>>55!=1){break;}',
    'shortfalls': 'let usize full=cost(plan.blocks[pc]);',
}


def instrument(source):
    for index, (name, site) in enumerate(HOOKS.items()):
        if source.count(site) != 1:
            raise ValueError(f'Expected one probe site for {name}')
        source = source.replace(site, site + f'\n        unsafe{{bc3_count({index})}};')
    return source + '\nunsafe extern C fn void bc3_count(u32 kind);\n'


def probe(build, tmp):
    tools = ROOT/'tools/abi3'
    engine = tmp/'engine'
    shutil.copytree(build/'engine/src', engine/'src')
    shutil.copyfile(build/'engine/fairy.toml', engine/'fairy.toml')
    fast = engine/'src/byte_fast.fy'
    write(fast, instrument(fast.read_text()))
    compiler = ROOT/'build/toolchain/fairyc'
    target = json.loads((ROOT/'toolchain.json').read_bytes())['platforms']['linux/amd64']
    if sha256(compiler.read_bytes()).hexdigest() != target['sha256']:
        raise ValueError('Unexpected compiler')
    source = emit(compiler, engine, tmp/'generated.c', LINUX_TARGET)
    write(tmp/'bindings.h', preview_bindings(source, 'bc3_marker', 'V', 12))
    # The fixture runs one row in both single and serial bulk modes.
    write(tmp/'driver.c', f'''#define main original_benchmark
#include "bench_bytes.c"
#undef main
static uint64_t counts[{len(HOOKS)}];
void bc3_count(uint32_t kind){{counts[kind]++;}}
int main(void){{
    CHECK(!bc_get_api_v3(3,sizeof sdk,api) && api->size==sizeof sdk);
    for(int scenario=0;scenario<{len(CASES)};scenario++){{
        prepare(1,scenario);
        run(1,scenario,0,1);
        memset(counts,0,sizeof counts);
        run(1,scenario,1,1);
        CHECK(!memcmp(single,batch,sizeof *single));
        printf("counts");
        for(size_t i=0;i<sizeof counts/sizeof *counts;i++)printf(" %" PRIu64,counts[i]);
        puts("");
        CHECK(!api->release(plan) && !api->release(ctx));
    }}
    return 0;
}}
''')
    exe = tmp/'driver'
    subprocess.run(['gcc', '-std=gnu11', '-D_GNU_SOURCE', '-pthread', '-ffunction-sections',
                    '-fdata-sections', '-I', tmp, '-I', tools, '-I', ROOT/'native/runtime-engine',
                    '-I', build/'sdk/include', tools/'transport.c', tmp/'driver.c', build/'runtime.o',
                    build/'registry.o', '-Wl,--gc-sections', '-o', exe], check=True, timeout=300)
    output = subprocess.check_output([exe], cwd=build/'sdk', text=True, timeout=60)
    rows = [dict(zip(HOOKS, map(int, line.split()[1:]), strict=True))
            for line in output.splitlines() if line.startswith('counts ')]
    return dict(zip(CASES, rows, strict=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build', type=Path, help='original build-abi3.py output directory')
    parser.add_argument('--output', type=Path, help='write the counter report as JSON')
    args = parser.parse_args()
    build = args.build.resolve(strict=True)
    receipt = json.loads((build/'sdk/receipt.json').read_bytes())
    library = build/'sdk/lib/libbrownie.so.3'
    if sha256(library.read_bytes()).hexdigest() != receipt['librarySha256']:
        parser.error('SDK checksum mismatch')
    sizes = subprocess.check_output(['size', '-A', library], text=True)
    text_bytes = next(int(line.split()[1]) for line in sizes.splitlines() if line.startswith('.text '))
    with tempfile.TemporaryDirectory(dir=ROOT/'build') as tmp:
        cases = probe(build, Path(tmp))
    report = json.dumps(dict(library_sha256=receipt['librarySha256'], text_bytes=text_bytes,
                             bulk_per_row=cases), indent=2)
    if args.output:
        write(args.output, report+'\n')
    else:
        print(report)


if __name__ == '__main__':
    main()
