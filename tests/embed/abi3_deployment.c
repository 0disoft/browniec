/* Exercise the optional 1.1 extension and old table in the same process. */
#include "brownie_v3.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

static bc3_api_11 ext;
static bc3_api api;
static uint64_t route, newer;
static bc3_program compile(const char *source, unsigned bits){
    bc3_program p;
    bc3_event diag;
    assert(!api.compile((const uint8_t *)source,strlen(source),bits,&p,&diag));
    return p;
}
static uint64_t plan(bc3_program p,uint64_t fuel,uint64_t generation){
    bc3_approval a={.fuel_ceiling=fuel,.deadline_ceiling_ms=10000,.generation=generation};
    memcpy(a.digest,p.digest,64);
    uint64_t id;
    assert(!api.plan(p.id,&a,fuel,10000,&id));
    return id;
}
static int64_t eval(uint64_t ctx){
    bc3_event e;
    assert(!api.eval(ctx,route,5,&e) && !e.error);
    return e.value;
}
static void *swap(void *unused){
    (void)unused;
    uint64_t epoch, ctx;
    assert(!ext.replace(route,1,newer,BC3_DRAIN,&epoch) && epoch==2);
    assert(!api.context(&ctx) && eval(ctx)==7);
    assert(!api.release(ctx));
    return NULL;
}

int main(void){
    assert(!bc_get_api_v3(3,sizeof api,&api) && api.size==sizeof api);
    assert(!bc_get_api_v3(3,sizeof ext,&ext.base) && ext.base.size==sizeof ext);
    bc3_program a=compile("module main;fn i32 inc(i32 x){return x+1;}"
                          "fn i32 evaluate(i32 x){return inc(x);}",32);
    bc3_program b=compile("module main;fn i32 evaluate(i32 x){return x+2;}",32);
    bc3_program loop=compile("module main;fn i32 evaluate(i32 x){while(x>0){}return x;}",32);
    bc3_program wide=compile("module main;fn i64 evaluate(i64 x){return x;}",64);
    bc3_cost cost;
    assert(!ext.analyze(loop.id,256,&cost) && cost.status==BC3_UNKNOWN && !cost.maximum_fuel);
    assert(!ext.analyze(a.id,256,&cost) && cost.status==BC3_PROVEN && cost.maximum_frames==2);
    const uint64_t limit=cost.maximum_fuel;
    assert(limit>1 && !ext.analyze(a.id,limit-1,&cost) && cost.status==BC3_EXCEEDS);
    uint64_t ctx,epoch=777,old=plan(a,limit,1),low=plan(a,limit-1,2);
    uint64_t dynamic=plan(loop,256,1),wrong=plan(wide,256,1);
    newer=plan(b,256,1);
    assert(ext.route(dynamic,1,&epoch)==BC3_DENIED && epoch==777);
    assert(!ext.route(dynamic,0,&route));
    assert(!api.context(&ctx));
    bc3_event e={.value=77};
    assert(!api.eval(ctx,route,1,&e) && e.error==8);
    assert(!api.release(route));
    assert(!ext.route(old,1,&route));
    assert(ext.replace(route,1,low,BC3_DRAIN,&epoch)==BC3_DENIED && epoch==777);
    assert(ext.replace(route,1,wrong,BC3_DRAIN,&epoch)==BC3_MISMATCH);
    assert(ext.replace(route,1,dynamic,BC3_REVOKE_OLD,&epoch)==BC3_DENIED);
    assert(eval(ctx)==6);
    assert(!api.begin(ctx,route,5) && api.step(ctx,1,&e)==BC3_YIELD);
    pthread_t worker;
    assert(!pthread_create(&worker,NULL,swap,NULL) && !pthread_join(worker,NULL));
    assert(!api.step(ctx,32,&e) && !e.error && e.value==6 && e.fuel_used==limit);
    assert(ext.replace(route,1,old,BC3_DRAIN,&epoch)==BC3_MISMATCH && epoch==777);
    assert(eval(ctx)==7);
    assert(!ext.replace(route,2,old,BC3_DRAIN,&epoch) && epoch==3 && eval(ctx)==6);
    assert(!api.begin(ctx,route,5) && api.step(ctx,1,&e)==BC3_YIELD);
    assert(!ext.replace(route,3,newer,BC3_REVOKE_OLD,&epoch) && epoch==4);
    e.value=77;
    assert(api.step(ctx,32,&e)==BC3_REVOKED && e.value==77);
    assert(ext.replace(route,4,old,BC3_DRAIN,&epoch)==BC3_REVOKED && epoch==4);
    assert(!api.release(newer) && !api.release(b.id) && eval(ctx)==7);
    assert(!api.revoke(route) && api.eval(ctx,route,5,&e)==BC3_REVOKED);
    uint64_t fresh=plan(a,limit,3);
    assert(!ext.replace(route,4,fresh,BC3_DRAIN,&epoch) && epoch==5);
    assert(!api.begin(ctx,route,5) && !api.release(route));
    assert(!api.step(ctx,32,&e) && e.value==6);
    uint64_t ids[]={ctx,old,low,dynamic,wrong,fresh,a.id,loop.id,wide.id};
    for(size_t i=0;i<sizeof ids/sizeof *ids;i++)assert(!api.release(ids[i]));
    puts("PASS cost, proof gate, cross-thread swap, stale epoch, drain, revoke and rollback");
}
