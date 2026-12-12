/* Supply the same deterministic BOOTTIME to the registry and the Fairy VM.
   The fixture links the real SDK objects, including the production clock codec. */
#define _GNU_SOURCE
#include "brownie_v3.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static uint64_t ticks;
int __real_clock_gettime(clockid_t, struct timespec *);
int __wrap_clock_gettime(clockid_t clock, struct timespec *out){
    if(clock!=CLOCK_BOOTTIME || !ticks)return __real_clock_gettime(clock,out);
    out->tv_sec=(time_t)(ticks/10000000);
    out->tv_nsec=(long)(ticks%10000000)*100;
    return 0;
}

int main(void){
    bc3_api api;
    assert(!bc_get_api_v3(3,sizeof api,&api) && api.size==sizeof api);
    const char source[]="module main; fn i32 inc(i32 x){return x+1;}"
                        "fn i32 evaluate(i32 x){return inc(x);}";
    bc3_program program;
    bc3_event diag;
    assert(!api.compile((const uint8_t *)source,strlen(source),32,&program,&diag));
    bc3_approval approval={.generation=1,.fuel_ceiling=256,.deadline_ceiling_ms=1000};
    memcpy(approval.digest,program.digest,64);
    bc3_handle plan,ctx;
    assert(!api.plan(program.id,&approval,256,10,&plan));
    assert(!api.release(program.id) && !api.context(&ctx));

    ticks=10000000;
    bc3_event full;
    assert(!api.eval(ctx,plan,76,&full) && !full.error && full.value==77);
    const uint64_t duration=10*10000; /* 10 ms in 100 ns ticks */
    uint64_t previous_charge=0;
    for(unsigned boundary=0;boundary<3;++boundary){
        const uint64_t start=ticks+duration;
        ticks=start;
        assert(!api.begin(ctx,plan,76));
        bc3_event event;
        memset(&event,0x5a,sizeof event);
        bc3_event original;
        memcpy(&original,&event,sizeof event);
        ticks=start+duration/2;
        assert(api.step(ctx,1,&event)==BC3_YIELD);
        assert(!memcmp(&event,&original,sizeof event));
        assert(api.release(plan)==BC3_BUSY);
        ticks=start+duration-1+boundary;
        assert(!api.step(ctx,32,&event));
        if(boundary==0){
            assert(!memcmp(&event,&full,sizeof event));
        }else{
            assert(event.error==30 && event.value==0);
            assert(event.fuel_used>0 && event.fuel_used<full.fuel_used);
            if(boundary==1)previous_charge=event.fuel_used;
            else assert(event.fuel_used==previous_charge);
        }
        memcpy(&original,&event,sizeof event);
        assert(api.step(ctx,1,&event)==BC3_INVALID);
        assert(!memcmp(&event,&original,sizeof event));
        assert(api.cancel(ctx)==BC3_INVALID);
        assert(!api.eval(ctx,plan,76,&event) && !memcmp(&event,&full,sizeof event));
    }
    assert(!api.release(plan) && !api.release(ctx));
    puts("PASS yielded invocation preserves absolute deadline and releases terminal state");
}
