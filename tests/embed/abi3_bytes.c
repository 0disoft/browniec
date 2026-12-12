#include "brownie_v3.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>

static bc3_api_113 typed;
static bc3_api_11 *ext=&typed.previous.previous.previous;
static bc3_api *api=&typed.previous.previous.previous.base;

int main(void){
    assert(!bc_get_api_v3(3,sizeof typed,api) && api->size==sizeof typed);
    const uint8_t source[]="module main;pub fn i32 evaluate(ref u8[] x){if(x.len==1048576){return x[1048575] as i32;}return 7;}";
    const uint8_t wrong[]="module main;pub fn i32 evaluate(i32 x){return x;}";
    bc3_program p,q;
    bc3_event e={0};
    assert(typed.compile_bytes(source,sizeof source-1,0,&p,&e)==BC3_ARGUMENT);
    assert(typed.compile_bytes(source,sizeof source-1,BC3_INPUT_MAX+1,&p,&e)==BC3_ARGUMENT);
    assert(typed.compile_bytes(wrong,sizeof wrong-1,2,&p,&e)==BC3_COMPILE && e.error);
    assert(!typed.compile_bytes(source,sizeof source-1,2,&p,&e));
    assert(!typed.compile_bytes(source,sizeof source-1,BC3_INPUT_MAX,&q,&e));
    assert(memcmp(p.digest,q.digest,64));
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=1000};
    memcpy(a.digest,p.digest,64);
    bc3_handle plan,other,route,ctx,epoch=77;
    assert(api->plan(q.id,&a,BC3_FUEL_MAX,1000,&other)==BC3_DENIED);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,1000,&plan));
    memcpy(a.digest,q.digest,64);
    assert(!api->plan(q.id,&a,BC3_FUEL_MAX,1000,&other));
    bc3_cost cost;
    bc3_trace trace;
    assert(!ext->analyze(p.id,100,&cost) && cost.status==BC3_UNKNOWN);
    assert(typed.previous.explain(p.id,&trace)==BC3_MISMATCH);
    assert(ext->route(plan,1,&route)==BC3_DENIED);
    assert(!ext->route(plan,0,&route));
    assert(ext->replace(route,1,other,BC3_DRAIN,&epoch)==BC3_MISMATCH && epoch==77);
    assert(!api->release(p.id) && !api->release(q.id) && !api->release(plan));
    assert(!api->context(&ctx));
    static const uint8_t data[BC3_INPUT_MAX]={0,255,[BC3_INPUT_MAX-1]=81};
    assert(!typed.eval_bytes(ctx,route,data,2,&e) && !e.error && e.value==7);
    uint64_t fuel=e.fuel_used;
    assert(!typed.eval_bytes(ctx,route,NULL,0,&e) && !e.error && e.value==7 && e.fuel_used+2==fuel);
    assert(!typed.eval_bytes(ctx,other,data,sizeof data,&e) && !e.error && e.value==81);
    assert(e.fuel_used>=BC3_INPUT_MAX);
    assert(typed.eval_bytes(ctx,route,NULL,1,&e)==BC3_ARGUMENT);
    assert(typed.eval_bytes(ctx,route,data,3,&e)==BC3_ARGUMENT);
    assert(api->begin(ctx,route,1)==BC3_MISMATCH);
    assert(api->eval(ctx,route,1,&e)==BC3_MISMATCH);
    assert(!api->revoke(route));
    assert(typed.eval_bytes(ctx,route,data,2,&e)==BC3_REVOKED && e.value==81);
    assert(!api->release(ctx) && !api->release(route) && !api->release(other));
    puts("PASS byte limits, Fuel, profile separation, route and revocation");
}
