#include "brownie_v3.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>

static bc3_api_12 ext;
static bc3_api api;
static uint64_t route,ctx,candidate;
static bc3_limits limits;
static bc3_progress progress;
static int64_t inputs[100000];
static bc3_event out[100000],reference[100000];

/* The wrapped entry is only armed during the one-lane prefix tests. */
static unsigned action,visits;
static uintptr_t forced;
uintptr_t __real_bc_runtime_engine_monotonic_ticks(void);
uintptr_t __wrap_bc_runtime_engine_monotonic_ticks(void){
    return forced?forced:__real_bc_runtime_engine_monotonic_ticks();
}
bc3_event __real_bc3_leaf(const void *,int64_t,uint64_t,uint64_t);
bc3_event __wrap_bc3_leaf(const void *p,int64_t x,uint64_t fuel,uint64_t until){
    if(action && ++visits==3){
        if(action==4 || action==5){
            /* Finish a real row in the second window before interrupting it. */
            bc3_event row=__real_bc3_leaf(p,x,fuel,until);
            assert(!row.error && row.fuel_used>0);
            if(action==4)assert(!api.revoke(route));
            else forced=UINTPTR_MAX;
            return row;
        }
        if(action==1)assert(!api.revoke(route));
        else if(action==2)forced=UINTPTR_MAX;
        else {
            uint64_t epoch;
            assert(!ext.previous.replace(route,1,candidate,BC3_DRAIN,&epoch) && epoch==2);
        }
    }
    return __real_bc3_leaf(p,x,fuel,until);
}
static uint64_t bind(const char *source){
    bc3_event diag;
    bc3_program p;
    assert(!api.compile((const uint8_t *)source,strlen(source),32,&p,&diag));
    bc3_approval approval={.generation=1,.fuel_ceiling=256,.deadline_ceiling_ms=1000};
    memcpy(approval.digest,p.digest,64);
    uint64_t id;
    assert(!api.plan(p.id,&approval,256,1000,&id));
    assert(!api.release(p.id));
    return id;
}
static uint32_t run(size_t n){
    return ext.bulk(ctx,route,inputs,n,&limits,out,n,&progress);
}
static void discarded_work(void){
    bc3_event untouched[6];
    memset(untouched,0x5a,sizeof untouched);
    const uint64_t charged=reference[0].fuel_used+reference[1].fuel_used+reference[2].fuel_used;
    assert(reference[2].fuel_used>0);
    for(action=4;action<=5;action++){
        route=bind("module main;fn i32 evaluate(i32 x){return 77/x;}");
        visits=0;
        memcpy(out,untouched,sizeof untouched);
        uint32_t status=run(6);
        forced=0;
        assert(status==(action==4?BC3_REVOKED:BC3_DEADLINE));
        assert(visits==3 && progress.completed==2);
        assert(progress.fuel_used==charged && charged<=progress.fuel_reserved);
        assert(!memcmp(out,reference,2*sizeof(*out)));
        assert(!memcmp(out+2,untouched+2,4*sizeof(*out)));
        assert(!api.release(route));
    }
    action=0;
}

int main(void){
    assert(!bc_get_api_v3(3,sizeof ext,&ext.previous.base));
    api=ext.previous.base;
    assert(api.size==sizeof ext && !api.context(&ctx));
    uint64_t id=bind("module main;fn i32 evaluate(i32 x){return 77/x;}");
    assert(!ext.previous.route(id,1,&route));
    assert(!api.release(id));
    for(int i=0;i<100000;i++)inputs[i]=(i%19)-9;
    limits=(bc3_limits){.workers=4,.chunk_rows=16384,.total_fuel=25600000,
        .workspace_bytes=128u<<20,.output_bytes=sizeof out,.deadline_ms=10000,
        .flags=BC3_REQUIRE_PROOF};
    assert(run(100000)==BC3_OK && progress.completed==100000 && progress.fast);
    assert(progress.workers>=1 && progress.workers<=4);
    assert(progress.workspace_bytes<=limits.workspace_bytes);
    assert(progress.fuel_used<=progress.fuel_reserved && progress.fuel_reserved<limits.total_fuel);
    uint64_t reserved=progress.fuel_reserved;
    for(int i=0;i<100000;i++){
        if(inputs[i])assert(!out[i].error && out[i].value==77/inputs[i]);
        else assert(out[i].error==7);
    }
    memcpy(reference,out,sizeof out);
    out[0].value=123;
    limits.total_fuel=reserved-1;
    assert(run(100000)==BC3_LIMIT && !progress.completed && out[0].value==123);
    limits.total_fuel=reserved;
    limits.output_bytes--;
    assert(run(100000)==BC3_LIMIT && !progress.completed && out[0].value==123);
    limits.output_bytes++;
    limits.workspace_bytes=1;
    assert(run(100000)==BC3_LIMIT && !progress.completed && out[0].value==123);
    limits.workspace_bytes=1024*1024;
    inputs[99999]=INT64_MAX;
    assert(run(100000)==BC3_ARGUMENT && !progress.completed && out[0].value==123);
    inputs[99999]=(99999%19)-9;
    limits.flags|=BC3_REFERENCE;
    assert(run(100000)==BC3_OK && progress.workers==1 && !progress.fast);
    assert(progress.fuel_reserved==reserved && !memcmp(reference,out,sizeof out));
    limits.flags=0;
    limits.workers=1;
    limits.chunk_rows=2;
    for(action=2;action;action--){
        visits=0;
        for(size_t i=0;i<6;i++)out[i].value=123;
        assert(run(6)==(action==2?BC3_DEADLINE:BC3_REVOKED));
        forced=0;
        assert(progress.completed==2 && progress.fuel_used<=progress.fuel_reserved);
        assert(!memcmp(out,reference,2*sizeof(*out)));
        for(size_t i=2;i<6;i++)assert(out[i].value==123);
    }
    assert(!api.release(route));
    discarded_work();
    id=bind("module main;fn i32 evaluate(i32 x){return x;}");
    candidate=bind("module main;fn i32 evaluate(i32 x){return x+1;}");
    assert(!ext.previous.route(id,1,&route) && !api.release(id));
    action=3;
    visits=0;
    assert(!run(6) && progress.completed==6);
    for(int i=0;i<6;i++)assert(out[i].value==inputs[i]);
    action=0;
    assert(!run(6));
    for(int i=0;i<6;i++)assert(out[i].value==inputs[i]+1);
    assert(!api.release(candidate) && !api.release(route));
    route=bind("module main;fn i32 evaluate(i32 x){while(x>0){}return x;}");
    limits.flags=BC3_REQUIRE_PROOF;
    assert(run(10)==BC3_DENIED && !progress.completed);
    limits.flags=0;
    assert(run(11)==BC3_OK && !progress.fast && progress.fuel_reserved==11*256);
    assert(out[10].error==8);
    assert(!api.release(route) && !api.release(ctx));
    puts("PASS 100000 ordered rows, proof and fallback, budgets, revoke and deadline prefixes");
}
