/* Pause the second scalar revocation check or compact clock read.
   The next compact poll must see revocation before reading the clock. */
#include "brownie_v3.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static pthread_barrier_t barrier;
static bc3_api api;
static bc3_api_113 typed;
static bc3_api_114 records;
static int binary;
static bc3_api_144 policies;
static uint64_t prefix;
static bc3_handle plan;
static unsigned polls;
/* In the byte sum, pause after 256 original PCs under every policy.
   Revocation must stop at PC 272, even when that clock is skipped. */
static const unsigned modes[]={16,64,256};
static unsigned pause_at(void){
    if(binary>=6)return 1+256/modes[binary-6];
    return binary>=3?1:2;
}
uint32_t __real_bc3_revoked(void);
uint32_t __wrap_bc3_revoked(void){
    if(!binary && ++polls==2){
        pthread_barrier_wait(&barrier);
        pthread_barrier_wait(&barrier);
    }
    return __real_bc3_revoked();
}
static _Thread_local int in_compact;
int __real_clock_gettime(clockid_t,struct timespec *);
int __wrap_clock_gettime(clockid_t clock,struct timespec *out){
    if(in_compact && clock==CLOCK_BOOTTIME && ++polls==pause_at()){
        pthread_barrier_wait(&barrier);
        pthread_barrier_wait(&barrier);
    }
    return __real_clock_gettime(clock,out);
}
bc3_event __real_bc3_eval_bytes(const void *,const uint8_t *,size_t,uint64_t,uint64_t);
bc3_event __wrap_bc3_eval_bytes(const void *p,const uint8_t *data,size_t n,uint64_t fuel,uint64_t until){
    in_compact=binary==1;
    bc3_event e=__real_bc3_eval_bytes(p,data,n,fuel,until);
    in_compact=0;
    if(binary==1)assert(e.error==30 && polls==2);
    return e;
}
struct bc3_serial;
bc3_event __real_bc3_eval_serial(const struct bc3_serial *,const uint8_t *,size_t,uint64_t);
bc3_event __wrap_bc3_eval_serial(const struct bc3_serial *row,const uint8_t *data,size_t n,uint64_t until){
    if(binary>=3){
        in_compact=1;
        bc3_event stopped=__real_bc3_eval_serial(row,data,n,until);
        in_compact=0;
        assert(stopped.error==30 && polls==pause_at());
        if(binary==3 || binary==6)prefix=stopped.fuel_used;
        else assert(stopped.fuel_used==prefix);
        return stopped;
    }
    assert(binary==2);
    bc3_event e=__real_bc3_eval_serial(row,data,n,until);
    if(++polls==2){
        pthread_barrier_wait(&barrier);
        pthread_barrier_wait(&barrier);
    }
    return e;
}
static void *run(void *unused){
    (void)unused;
    bc3_handle ctx;
    bc3_event e={.value=77};
    assert(!api.context(&ctx));
    const uint8_t input=1;
    if(binary>=3){
        const uint8_t bytes[65]={1};
        uint32_t offsets[]={0,binary>=6?sizeof bytes:1};
        bc3_progress progress;
        bc3_limits limits={.total_fuel=BC3_FUEL_MAX,.deadline_ms=5000,.workspace_bytes=1<<20,
                           .output_bytes=sizeof e,.workers=1,.chunk_rows=1};
        assert(policies.bulk_bytes_policy(ctx,plan,bytes,offsets[1],offsets,1,&limits,modes[binary%3],
                                          &e,1,&progress)==BC3_REVOKED);
        assert(!progress.completed && progress.fuel_used==prefix && prefix && e.value==77);
        assert(!api.release(ctx));
        return NULL;
    }
    if(binary==2){
        uint32_t offsets[]={0,0,0};
        bc3_event out[2]={e,e};
        bc3_progress progress;
        bc3_limits limits={.total_fuel=2*BC3_FUEL_MAX,.deadline_ms=5000,.workspace_bytes=1<<20,
                           .output_bytes=sizeof out,.workers=1,.chunk_rows=1};
        assert(records.bulk_bytes(ctx,plan,NULL,0,offsets,2,&limits,out,2,&progress)==BC3_REVOKED);
        assert(progress.completed==1 && !out[0].error && out[0].value==0 && out[1].value==77);
        assert(progress.fuel_used==2*out[0].fuel_used && out[0].fuel_used);
        assert(!api.release(ctx));
        return NULL;
    }
    uint32_t status=binary?typed.eval_bytes(ctx,plan,&input,1,&e):api.eval(ctx,plan,1,&e);
    assert(status==BC3_REVOKED && e.value==77);
    assert(!api.release(ctx));
    return NULL;
}
static void exercise(int bytes){
    polls=0;
    binary=bytes;
    const char *src=binary?"module main;pub fn i32 evaluate(ref u8[] x){while(x.len>0){}return 0;}"
                          :"module main; fn i32 evaluate(i32 x){while(x>0){}return x;}";
    if(binary>=6)src="module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
                     "for(var usize i=0;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}";
    bc3_program p;
    bc3_event diagnostic;
    uint64_t fuel=binary?BC3_FUEL_MAX:256;
    if(binary)assert(!typed.compile_bytes((const uint8_t *)src,strlen(src),binary>=6?65:1,&p,&diagnostic));
    else assert(!api.compile((const uint8_t *)src,strlen(src),32,&p,&diagnostic));
    bc3_approval approval={.generation=3,.fuel_ceiling=fuel,.deadline_ceiling_ms=1000};
    memcpy(approval.digest,p.digest,64);
    assert(!api.plan(p.id,&approval,fuel,1000,&plan));
    assert(!pthread_barrier_init(&barrier,NULL,2));
    pthread_t thread;
    assert(!pthread_create(&thread,NULL,run,NULL));
    pthread_barrier_wait(&barrier);
    assert(api.release(plan)==BC3_BUSY);
    assert(!api.release(p.id));
    assert(!api.revoke(plan));
    pthread_barrier_wait(&barrier);
    assert(!pthread_join(thread,NULL));
    assert(!pthread_barrier_destroy(&barrier));
    assert(polls==pause_at());
    assert(!api.release(plan));
}
int main(void){
    assert(!bc_get_api_v3(3,sizeof api,&api));
    assert(!bc_get_api_v3(3,sizeof typed,&typed.previous.previous.previous.base));
    assert(!bc_get_api_v3(3,sizeof records,&records.previous.previous.previous.previous.base));
    exercise(0);
    exercise(1);
    exercise(2);
    assert(!bc_get_api_v3(3,sizeof policies,&policies.previous.previous.previous.previous.previous.previous.previous.base));
    exercise(3);
    exercise(4);
    exercise(5);
    exercise(6);
    exercise(7);
    exercise(8);
    puts("PASS scalar and byte in-flight generation revocation before publication");
}
