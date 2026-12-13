/* No link-time dependency on libbrownie. Threads created before dlopen
   must get their own registry and byte VM state on first use. */
#define _POSIX_C_SOURCE 200809L
#include "brownie_v3.h"
#include <assert.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

static pthread_barrier_t gate;
static bc3_api_113 typed;
static bc3_api *api=&typed.previous.previous.previous.base;
static bc3_handle plan,owner;

static void *worker(void *arg){
    const uint8_t *byte=arg;
    pthread_barrier_wait(&gate);
    bc3_handle ctx;
    assert(!api->context(&ctx));
    bc3_event event={.value=-1};
    assert(typed.eval_bytes(owner,plan,byte,1,&event)==BC3_WRONG_THREAD);
    assert(event.value==-1);
    for(int i=0;i<128;i++){
        assert(!typed.eval_bytes(ctx,plan,byte,1,&event));
        assert(!event.error && event.value==*byte && event.fuel_used);
    }
    assert(!api->release(ctx));
    return NULL;
}

int main(int argc,char **argv){
    assert(argc==2);
    pthread_t threads[3];
    uint8_t bytes[]={1,42,255};
    assert(!pthread_barrier_init(&gate,NULL,4));
    for(int i=0;i<2;i++)assert(!pthread_create(&threads[i],NULL,worker,&bytes[i]));
    void *lib=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);
    assert(lib);
    uint32_t (*query)(uint32_t,size_t,bc3_api *)=dlsym(lib,"bc_get_api_v3");
    assert(query && !query(BC3_REVISION,sizeof typed,api) && api->size==sizeof typed);
    const uint8_t src[]="module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}";
    bc3_program p;
    bc3_event diag;
    assert(!typed.compile_bytes(src,sizeof src-1,1,&p,&diag));
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=1000};
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,1000,&plan));
    assert(!api->release(p.id) && !api->context(&owner));
    assert(!pthread_create(&threads[2],NULL,worker,&bytes[2]));
    pthread_barrier_wait(&gate);
    for(int i=0;i<3;i++)assert(!pthread_join(threads[i],NULL));
    assert(!pthread_barrier_destroy(&gate));
    assert(!api->release(owner) && !api->release(plan));
    assert(!dlclose(lib));
    puts("PASS late SDK load, per-thread byte evaluation and context ownership");
}
