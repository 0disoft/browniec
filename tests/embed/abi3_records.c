#include "brownie_v3.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

enum { N=1025, FUEL=2000000 };
static bc3_api_114 records;
static bc3_api_113 *typed=&records.previous;
static bc3_api *api=&records.previous.previous.previous.previous.base;
static bc3_event out[N],expected[N];
static uint8_t payload[2*N];
static uint32_t offsets[N+1];

int main(void){
    assert(!bc_get_api_v3(3,sizeof records,api) && api->size==sizeof records);
    const uint8_t src[]="module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}";
    bc3_program p;
    bc3_event diag;
    assert(!typed->compile_bytes(src,sizeof src-1,2,&p,&diag));
    bc3_approval a={.generation=1,.fuel_ceiling=FUEL,.deadline_ceiling_ms=5000};
    memcpy(a.digest,p.digest,64);
    bc3_handle ctx,plan,route;
    assert(!api->context(&ctx));
    assert(!api->plan(p.id,&a,FUEL,5000,&plan));
    assert(!typed->previous.previous.previous.route(plan,0,&route));
    assert(!api->release(plan) && !api->release(p.id));

    size_t n=0;
    uint64_t used=0;
    for(size_t i=0;i<N;i++){
        size_t length=i%3;
        if(length)payload[n]=(uint8_t)i;
        assert(!typed->eval_bytes(ctx,route,payload+n,length,&expected[i]));
        if(length)assert(!expected[i].error && expected[i].value==(uint8_t)i);
        else assert(expected[i].error==14);
        used+=expected[i].fuel_used;
        n+=length;
        offsets[i+1]=(uint32_t)n;
    }
    bc3_limits limits={.total_fuel=(uint64_t)N*FUEL,.deadline_ms=10000,
                       .workspace_bytes=64<<20,.output_bytes=sizeof out,.workers=4,.chunk_rows=127};
    bc3_progress progress;
#define RUN() records.bulk_bytes(ctx,route,payload,n,offsets,N,&limits,out,N,&progress)
    limits.flags=BC3_REFERENCE;
    assert(!RUN() && progress.completed==N && !progress.fast);
    assert(progress.fuel_used==used && !memcmp(out,expected,sizeof out));
    limits.flags=0;
    assert(!RUN() && progress.completed==N && progress.fast);
    assert(progress.fuel_reserved==limits.total_fuel && progress.fuel_used==used);
    assert(progress.workers>=1 && progress.workers<=4 && !memcmp(out,expected,sizeof out));
    limits.workers=1;
    assert(!RUN() && !memcmp(out,expected,sizeof out));
    bc3_api_144 policies;
    bc3_api *base=&policies.previous.previous.previous.previous.previous.previous.previous.base;
    assert(!bc_get_api_v3(3,sizeof policies,base) && base->size==sizeof policies);
#define POLICY(mode) policies.bulk_bytes_policy(ctx,route,payload,n,offsets,N,&limits,mode,out,N,&progress)
    for(unsigned mode=16;mode<=256;mode*=4){
        memset(out,0x55,sizeof out);
        assert(!POLICY(mode) && progress.completed==N && progress.fast);
        assert(progress.fuel_used==used && !memcmp(out,expected,sizeof out));
    }
    uint64_t single=progress.workspace_bytes;
    out[0].value=77;
    assert(POLICY(0)==BC3_ARGUMENT && !progress.completed);
    assert(POLICY(32)==BC3_ARGUMENT && !progress.fuel_used);
    limits.workers=2;
    assert(POLICY(BC3_DEADLINE_BALANCED)==BC3_ARGUMENT && !progress.completed);
    limits.workers=1;
    limits.flags=BC3_REFERENCE;
    assert(POLICY(BC3_DEADLINE_THROUGHPUT)==BC3_ARGUMENT && out[0].value==77);
    assert(!POLICY(BC3_DEADLINE_STRICT) && !progress.fast && !memcmp(out,expected,sizeof out));
    limits.flags=0;
#undef POLICY
    limits.workers=4;
    limits.workspace_bytes=single;
    assert(!RUN() && progress.workers==1 && progress.fuel_used==used);
    out[0].value=77;
    limits.workspace_bytes--;
    assert(RUN()==BC3_LIMIT && !progress.completed);
    bc3_api_119 adaptive;
    bc3_auto_progress chosen;
    assert(!bc_get_api_v3(3,sizeof adaptive,&adaptive.previous.previous.previous.previous.previous.previous.base));
    assert(!adaptive.bulk_bytes_auto(ctx,route,payload,n,offsets,N,&limits,out,N,&chosen));
    assert(chosen.chunk_rows==126 && chosen.progress.workers==1 && chosen.progress.completed==N);
    assert(chosen.progress.fuel_used==used && !memcmp(out,expected,sizeof out));
    out[0].value=77;
    limits.workspace_bytes++;
    limits.total_fuel--;
    assert(RUN()==BC3_LIMIT && !progress.completed);
    limits.total_fuel++;
    limits.flags=BC3_REQUIRE_PROOF;
    assert(RUN()==BC3_DENIED && !progress.completed);
    limits.flags=0;
    offsets[N-1]=offsets[N-2]-1;
    assert(RUN()==BC3_ARGUMENT && !progress.completed && !progress.fuel_used);
    assert(adaptive.bulk_bytes_auto(ctx,route,payload,n,offsets,N,&limits,out,N,&chosen)==BC3_ARGUMENT);
    assert(!chosen.progress.completed && !chosen.chunk_rows && out[0].value==77);
    offsets[N-1]=(uint32_t)n;
    offsets[N-3]=(uint32_t)n-3;
    offsets[N-2]=(uint32_t)n;
    assert(RUN()==BC3_ARGUMENT && !progress.completed);
    offsets[N-2]=(uint32_t)n-1;
    offsets[N-1]=(uint32_t)n-1;
    offsets[0]=1;
    assert(RUN()==BC3_ARGUMENT);
    assert(out[0].value==77);
    uint32_t empty[]={0,0,0};
    assert(!records.bulk_bytes(ctx,route,NULL,0,empty,2,&limits,out,N,&progress));
    assert(progress.completed==2 && out[0].error==14 && out[1].error==14);
    assert(records.bulk_bytes(ctx,route,NULL,1,empty,2,&limits,out,N,&progress)==BC3_ARGUMENT);
    assert(records.bulk_bytes(ctx,route,payload,n,NULL,N,&limits,out,N,&progress)==BC3_ARGUMENT);
    const uint8_t general[]="module main;pub fn i32 evaluate(ref u8[] x){"
                            "let ref u8[] tail=x[1..];return tail[0] as i32;}";
    assert(!typed->compile_bytes(general,sizeof general-1,2,&p,&diag));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,FUEL,5000,&plan));
    limits.workers=1;
    out[0].value=77;
    assert(policies.bulk_bytes_policy(ctx,plan,NULL,0,empty,2,&limits,64,out,N,&progress)==BC3_DENIED);
    assert(!progress.completed && !progress.fuel_used && out[0].value==77);
    assert(!api->release(plan) && !api->release(p.id));
    assert(!api->release(ctx) && !api->release(route));
    puts("PASS 1025 byte records, exact scalar events, worker budgets and offset preflight");
}
