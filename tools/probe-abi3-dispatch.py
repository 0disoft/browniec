"""Count compact VM work in an isolated copy of a Linux ABI 3 build."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from embed_sdk_build import ROOT, LINUX_TARGET, emit, preview_bindings, write

CASES = ('valid', 'truncated', 'checksum', 'fuel', 'empty', 'constant', 'valid_261', 'valid_5', 'valid_13')
# Fail on source drift. Never link instrumentation into the timed SDK.
HOOKS = {
    'loop_setups': 'let usize header=pc+setup;',
    'record_entries': 'if(span>=68 && start<limit){',
    'records_completed': 'pos+=step;',
    'byte_sum_entries': 'if(span==72){',
    'byte_sum_exits': '*remaining-=exit_debit;',
    'linked_checksums': 'let usize site=hdr.args+2;',
    'single_records': 'registers[base+(plan.code[end+2].a as usize)]=value;',
    'checksum_exits': 'let bool valid=sum%modulus==input[count] as i64;',
    'call_continuations': '*remaining-=layout::cost(plan.blocks[site+1]);',
    'validation_branches': 'if(action>1){',
    'byte_sum_cycles': 'while(stop-cursor>=8){',
    'byte_sum_polls': 'while(cursor<stop){',
    'byte_sum_pairs': 'if(credit>=steps && cursor<stop){',
    'serial_leaves': 'if(fuel>=input_cost+plan.minimum && fuel>=start+leaf.yes_cost && fuel>=start+leaf.no_cost){',
    'forwarded_entries': 'if(plan.mode==2 && *remaining>=layout::cost(plan.blocks[pc])){',
    'direct_exits': 'if(*remaining>=leave){',
    'ordinary_blocks': 'let usize stop=pc+take;',
    'dispatches': 'while(pc<stop){',
    'field_entries': 'if(run>>56!=0){',
    'span_attempts': 'if(span==0){break;}',
    'direct_headers': 'if(span<64 || span>=128){continue;}',
    'guard_exits': 'if(*remaining>=total){',
    'empty_record_calls': 'let usize steps=setup+5;',
    'loop_initializers': 'while(pc<header){',
    'guard_entries': 'if(run>>55==1){',
    'prepared_headers': 'let usize m=hdr.first;',
    'guard_attempts': 'if(run>>55!=1){break;}',
    'shortfalls': 'let usize full=layout::cost(plan.blocks[pc]);',
}


def instrument(src):
    sources = {path: path.read_text() for path in (src/'byte_fast.fy', src/'main.fy')}
    for index, (name, site) in enumerate(HOOKS.items()):
        if sum(source.count(site) for source in sources.values()) != 1:
            raise ValueError(f'Expected one probe site for {name}')
        path = next(path for path, source in sources.items() if site in source)
        sources[path] = sources[path].replace(site, site + f'\n        unsafe{{bc3_count({index})}};')
    for path, source in sources.items():
        write(path, source + '\nunsafe extern C fn void bc3_count(u32 kind);\n')


def probe(build, tmp):
    tools = ROOT/'tools/abi3'
    engine = tmp/'engine'
    shutil.copytree(build/'engine/src', engine/'src')
    shutil.copyfile(build/'engine/fairy.toml', engine/'fairy.toml')
    instrument(engine/'src')
    compiler = ROOT/'build/toolchain/fairyc'
    target = json.loads((ROOT/'toolchain.json').read_bytes())['platforms']['linux/amd64']
    if sha256(compiler.read_bytes()).hexdigest() != target['sha256']:
        raise ValueError('Unexpected compiler')
    source = emit(compiler, engine, tmp/'generated.c', LINUX_TARGET)
    write(tmp/'bindings.h', preview_bindings(source, 'bc3_marker', 'V', 15))
    transport = (tools/'transport.c').read_text()
    for index, site in enumerate(('if(!poll->image', 'if(clock_gettime(CLOCK_BOOTTIME')):
        if transport.count(site) != 1:
            raise ValueError('Expected a unique VM poll site')
        transport = transport.replace(site, f'bc3_poll_count({index});\n    ' + site)
    fast_poll = 'if(generation_revoked(image,generation))'
    if transport.count(fast_poll) != 1:
        raise ValueError('Expected a unique grouped poll site')
    transport = transport.replace(fast_poll, 'bc3_poll_count(0);\n            ' + fast_poll)
    write(tmp/'transport.c', '#include <stdint.h>\nvoid bc3_poll_count(uint32_t);\n' + transport)
    # Count only VM reads. The row and publication clocks are independent.
    write(tmp/'driver.c', f'''#define main original_benchmark
#include "bench_bytes.c"
#undef main
static uint64_t counts[{len(HOOKS)}];
void bc3_count(uint32_t kind){{counts[kind]++;}}
static uint64_t probes[2];
void bc3_poll_count(uint32_t kind){{probes[kind]++;}}
int main(void){{
    CHECK(!bc_get_api_v3(3,sizeof sdk,api) && api->size==sizeof sdk);
    bc3_api_144 policies;
    bc3_api *base=&policies.previous.previous.previous.previous.previous.previous.previous.base;
    CHECK(!bc_get_api_v3(3,sizeof policies,base) && base->size==sizeof policies);
    bc3_limits limits={{.total_fuel=FUEL,.deadline_ms=60000,.workspace_bytes=1<<20,
                       .output_bytes=sizeof *batch,.workers=1,.chunk_rows=1}};
    for(int scenario=0;scenario<{len(CASES)};scenario++){{
        prepare(1,scenario);
        if(scenario>=6){{
            unsigned records=scenario==6?64:scenario==7?0:2;
            payload[3]=records;
            for(unsigned i=0;i<records;i++){{
                payload[4+4*i]=i+1;
                payload[5+4*i]=2;
                payload[6+4*i]=1;
                payload[7+4*i]=0;
            }}
            unsigned sum=0,end=4+4*records;
            for(unsigned i=0;i<end;i++)sum+=payload[i];
            payload[end]=sum%251;
            offsets[1]=end+1;
        }}
        CHECK(!typed->eval_bytes(ctx,plan,payload,offsets[1],single));
        if(scenario>=6)CHECK(!single->error && single->value==2*payload[3]);
        memset(counts,0,sizeof counts);
        if(scenario>=6){{
            bc3_progress r;
            CHECK(!sdk.bulk_bytes(ctx,plan,payload,offsets[1],offsets,1,&limits,batch,1,&r));
        }}else run(1,scenario,1,1);
        CHECK(!memcmp(single,batch,sizeof *single));
        printf("counts");
        for(size_t i=0;i<sizeof counts/sizeof *counts;i++)printf(" %" PRIu64,counts[i]);
        puts("");
        uint64_t strict=0;
        for(unsigned mode=16;mode<=256;mode*=4){{
            bc3_progress r;
            memset(probes,0,sizeof probes);
            CHECK(!policies.bulk_bytes_policy(ctx,plan,payload,offsets[1],offsets,1,
                                               &limits,mode,batch,1,&r));
            CHECK(r.completed==1 && r.fast && !memcmp(single,batch,sizeof *single));
            if(mode==16)strict=probes[0];
            unsigned stride=mode/16;
            CHECK(strict && strict==probes[0] && probes[1]==(strict+stride-1)/stride);
            printf("poll %d %u %" PRIu64 " %" PRIu64 "\\n",scenario,mode,probes[0],probes[1]);
        }}
        CHECK(!api->release(plan) && !api->release(ctx));
    }}
    return 0;
}}
''')
    exe = tmp/'driver'
    subprocess.run(['gcc', '-std=gnu11', '-D_GNU_SOURCE', '-pthread', '-ffunction-sections',
                    '-fdata-sections', '-I', tmp, '-I', tools, '-I', ROOT/'native/runtime-engine',
                    '-I', build/'sdk/include', tmp/'transport.c', tmp/'driver.c', build/'runtime.o',
                    build/'registry.o', '-Wl,--gc-sections', '-o', exe], check=True, timeout=300)
    output = subprocess.check_output([exe], cwd=build/'sdk', text=True, timeout=60)
    rows = [dict(zip(HOOKS, map(int, line.split()[1:]), strict=True))
            for line in output.splitlines() if line.startswith('counts ')]
    policies = {case: {} for case in CASES}
    for line in output.splitlines():
        if line.startswith('poll '):
            _, case, mode, checks, reads = line.split()
            policies[CASES[int(case)]][mode] = dict(revocation_checks=int(checks),
                                                    clock_reads=int(reads),
                                                    max_extra_pcs=int(mode)-16)
    return dict(zip(CASES, rows, strict=True)), policies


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
        cases, policies = probe(build, Path(tmp))
    report = json.dumps(dict(library_sha256=receipt['librarySha256'], text_bytes=text_bytes,
                             bulk_per_row=cases, vm_polls=policies), indent=2)
    if args.output:
        write(args.output, report+'\n')
    else:
        print(report)


if __name__ == '__main__':
    main()
