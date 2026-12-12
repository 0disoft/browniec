/* Link the actual SDK objects. The caller and worker threads share only
   the allocation counter, not their scratch slices. */
#include "brownie_v3.h"
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

static atomic_uint requests;
static unsigned fail_at;
void *__real_malloc(size_t n);
void *__wrap_malloc(size_t n){
    unsigned number=atomic_fetch_add(&requests,1)+1;
    return number==fail_at?NULL:__real_malloc(n);
}

enum { N=259 };
static bc3_api_114 table;
static bc3_api *api=&table.previous.previous.previous.previous.base;
static bc3_handle ctx,plan;
static uint8_t input[N*2];
static uint32_t offsets[N+1];
static bc3_event expected[N],out[N];
static bc3_limits limits={.total_fuel=(uint64_t)N*BC3_FUEL_MAX,.deadline_ms=10000,
    .workspace_bytes=64<<20,.output_bytes=sizeof out,.workers=1,.chunk_rows=9};
static bc3_progress report;

static uint32_t run(unsigned flags,unsigned failure){
    limits.flags=flags;
    fail_at=failure;
    atomic_store(&requests,0);
    uint32_t status=table.bulk_bytes(ctx,plan,input,sizeof input,offsets,N,&limits,out,N,&report);
    fail_at=0;
    return status;
}

int main(void){
    assert(!bc_get_api_v3(3,sizeof table,api) && api->size==sizeof table);
    const uint8_t source[]=
        "module main;fn i32 pick(ref u8[] x){"
        "var u8[3] a=[1,2,3];a[x[0] as usize]=x[1];return a[1] as i32;}"
        "pub fn i32 evaluate(ref u8[] x){return pick(ref x);}";
    bc3_program program;
    bc3_event diag={0};
    assert(!table.previous.compile_bytes(source,sizeof source-1,2,&program,&diag));
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=5000};
    memcpy(a.digest,program.digest,64);
    assert(!api->plan(program.id,&a,BC3_FUEL_MAX,5000,&plan));
    assert(!api->release(program.id) && !api->context(&ctx));
    for(unsigned i=0;i<N;i++){
        input[2*i]=i%4;
        input[2*i+1]=(uint8_t)(i+17);
        offsets[i+1]=2*(i+1);
    }

    /* Fresh storage and full register reset are the compatibility oracle. */
    assert(!run(BC3_REFERENCE,0) && report.completed==N);
    assert(atomic_load(&requests)>N);
    memcpy(expected,out,sizeof out);
    uint64_t used=report.fuel_used;
    for(unsigned i=0;i<N;i++){
        if(i%4==3)assert(expected[i].error==14);
        else assert(!expected[i].error && expected[i].value==(i%4==1?input[2*i+1]:2));
    }
    for(unsigned failed=1;failed<=2;failed++){
        out[0].value=77;
        assert(run(0,failed)==BC3_LIMIT);
        assert(!report.completed && !report.fuel_used && out[0].value==77);
    }
    for(unsigned workers=1;workers<=4;workers*=2){
        limits.workers=workers;
        for(unsigned chunk=1;chunk<=128;chunk*=8){
            limits.chunk_rows=chunk;
            memset(out,0xff,sizeof out);
            assert(!run(0,0) && !report.fast && report.completed==N && report.fuel_used==used);
            assert(atomic_load(&requests)==2);
            assert(!memcmp(out,expected,sizeof out));
        }
    }
    /* A subsequent standalone call must not depend on the released team. */
    bc3_event e;
    assert(!table.previous.eval_bytes(ctx,plan,input+2,2,&e) && !memcmp(&e,expected+1,sizeof e));
    assert(!api->release(ctx) && !api->release(plan));
    puts("PASS byte workspace reuse, array traps, worker isolation and allocation rollback");
}
