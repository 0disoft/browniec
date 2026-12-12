/* Link the production transport with --wrap=bc3_revoked to pause the
   second VM block precisely, without a sleep or a production test hook. */
#include "brownie_v3.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

static pthread_barrier_t barrier;
static bc3_api api;
static bc3_handle plan;
static unsigned polls;
uint32_t __real_bc3_revoked(void);
uint32_t __wrap_bc3_revoked(void){
    if(++polls==2){
        pthread_barrier_wait(&barrier);
        pthread_barrier_wait(&barrier);
    }
    return __real_bc3_revoked();
}
static void *run(void *unused){
    (void)unused;
    bc3_handle ctx;
    bc3_event e={.value=77};
    assert(!api.context(&ctx));
    assert(api.eval(ctx,plan,1,&e)==BC3_REVOKED && e.value==77);
    assert(!api.release(ctx));
    return NULL;
}
int main(void){
    const char src[]="module main; fn i32 evaluate(i32 x){while(x>0){}return x;}";
    assert(!bc_get_api_v3(3,sizeof api,&api));
    bc3_program p;
    bc3_event diagnostic;
    assert(!api.compile((const uint8_t *)src,strlen(src),32,&p,&diagnostic));
    bc3_approval approval={.generation=3,.fuel_ceiling=256,.deadline_ceiling_ms=1000};
    memcpy(approval.digest,p.digest,64);
    assert(!api.plan(p.id,&approval,256,1000,&plan));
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
    assert(polls==2);
    assert(!api.release(plan));
    puts("PASS in-flight generation revocation before publication");
}
