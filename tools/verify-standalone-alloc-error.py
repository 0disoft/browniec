"""Inject a real SDK allocation failure during a tagged Buffer run on Windows."""
from hashlib import sha256
from importlib import import_module
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
RESERVE = '''module main;
fn i32 main(){
    var Buffer b=bytes::empty();
    _ = bytes::push(ref mut b,42);
    let Result<usize,AllocError> r=bytes::reserve(ref mut b,27008);
    switch(r){
        case .err(e):{_ = e;if(bytes::len(ref b)==1){return bytes::read(ref b,0) as i32;}return 1;}
        case .ok(_):{return 77;}
    }
}
'''

COPY = '''module main;
fn i32 main(){
    var Buffer b=bytes::empty();
    _ = bytes::reserve(ref mut b,512);
    var i32 i=0;while(i<300){_ = bytes::push(ref mut b,42);i+=1;}
    let Result<Buffer,AllocError> r=bytes::copy(ref b);
    switch(r){
        case .err(e):{_ = e;if(bytes::len(ref b)==300){return bytes::read(ref b,299) as i32;}return 1;}
        case .ok(c):{if(bytes::len(ref c)==300){return 77;}return 1;}
    }
}'''

DRIVER = '''module main;
import standalone_tags as tags;
@link_name("bc_probe_arm") unsafe extern C fn void arm(usize size);
@link_name("bc_probe_count") unsafe extern C fn usize failures();
fn i32 exercise(ref u8[] source,usize size){
    let program=switch(tags::compile(source)){case .ok(p):{p}case .err(_):{return 1;}};
    if(switch(tags::run(ref program,16000000)){case .ok(v):{v!=77}case .err(_):{true}}){return 2;}
    unsafe{arm(size);}
    if(switch(tags::run(ref program,16000000)){case .ok(v):{v!=42}case .err(_):{true}}){return 3;}
    return if(unsafe{failures()}==1){0}else{4};
}
fn i32 main(){
    let i32 reserve=exercise(b"RESERVE_GUEST",27008);
    if(reserve!=0){return reserve;}
    return exercise(b"COPY_GUEST",320);
}
'''
ALLOCATOR = '''
#include <stdint.h>
#include <stdlib.h>
static size_t denied, armed;
void bc_probe_arm(uintptr_t size) { denied = 0; armed = size; }
uintptr_t bc_probe_count(void) { return denied; }
static void *probe_malloc(size_t n) {
    if (armed && n == armed) { armed = 0; ++denied; return NULL; }
    return malloc(n);
}
#define FY_STD_SYSTEM_HEAP_MALLOC_V0(size) probe_malloc(size)
#define FY_STD_SYSTEM_HEAP_FREE_V0(ptr) free(ptr)
#define FY_STD_SYSTEM_HEAP_MAX_ALIGNMENT_V0 ((size_t)16)
'''


def main():
    config = json.loads((ROOT / 'toolchain.json').read_bytes())
    compiler = ROOT / 'build/toolchain/fairyc.exe'
    if sha256(compiler.read_bytes()).hexdigest() != config['platforms']['windows/amd64']['sha256']:
        raise ValueError('The fixture needs the pinned compiler.')
    contract = json.loads((ROOT / 'native/runtime-engine/transport.json').read_bytes())
    repository = ROOT / config['source']['localRepository']
    runtime = [ALLOCATOR]
    for row in contract['runtimeInputs']:
        raw = subprocess.check_output(['git', 'show', row['revision'] + ':' + row['path']], cwd=repository)
        if sha256(raw).hexdigest() != row['sha256']:
            raise ValueError(row['path'])
        source = raw.decode()
        if row['path'].endswith('stage0_scalar.c'):
            source = source.replace('@TRAP_EXIT_BASE@', '192').replace('@TRAP_RECEIPT_INCLUDE@', '').replace('@TRAP_RECEIPT_WRITE@', '')
        runtime.append(source)
    runtime.append((ROOT / 'native/runtime-engine/clock.inc').read_text())
    cl, env, _ = import_module('verify-runtime-store-probe').native_environment(subprocess.check_output)
    with TemporaryDirectory(dir=ROOT / 'build', prefix='tagged-alloc-') as temp:
        project = Path(temp)
        shutil.copyfile(ROOT / 'fairy.toml', project / 'fairy.toml')
        shutil.copytree(ROOT / 'src', project / 'src')
        fixture = DRIVER.replace('RESERVE_GUEST', ' '.join(RESERVE.split()))
        fixture = fixture.replace('COPY_GUEST', ' '.join(COPY.split()))
        (project / 'src/main.fy').write_text(fixture, encoding='utf-8', newline='\n')
        subprocess.run([compiler, 'check'], cwd=project, check=True)
        generated = subprocess.check_output([compiler, 'experimental', 'emit-workspace-c', '--target',
                                             'x86_64-windows-msvc', '--locked'], cwd=project)
        (project / 'guest.c').write_bytes(generated)
        (project / 'runtime.c').write_text('\n'.join(runtime), encoding='utf-8', newline='\n')
        for profile in ['/Od', '/O2']:
            subprocess.run([cl, '/nologo', '/std:c11', '/MT', '/Gy', profile, 'guest.c', 'runtime.c',
                            '/Feprobe.exe', '/link', '/OPT:REF'], cwd=project, env=env, check=True)
            subprocess.run([project / 'probe.exe'], cwd=project, check=True, timeout=60)
            print(f'PASS {profile}: reserve and copy each returned AllocError on injected failure; source contents preserved', flush=True)


if __name__ == '__main__':
    main()
