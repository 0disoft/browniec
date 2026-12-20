#define _GNU_SOURCE
#include "brownie_v5.h"
#include "brownie_engine_v1.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static bc5_api api;
static bc5_image *image;
static size_t completed;
static _Thread_local int running_batch;
static unsigned second_row_reads;
static _Thread_local uint32_t release_during_call;

static void *release_engine(void *arg){
    assert(bc5_engine_release(*(uint32_t *)arg)==BC5_OK);
    return NULL;
}

static void *revoke_through_seven(void *unused){
    (void)unused;
    assert(api.revoke(image,7)==BC5_OK);
    return NULL;
}

// Synchronize on row two's first VM poll, after the host admission read.
// Only the executing thread uses synthetic time. The worker calls the real API.
int clock_gettime(clockid_t id,struct timespec *out){
    if(release_during_call && id==CLOCK_BOOTTIME){
        uint32_t handle=release_during_call;
        release_during_call=0;
        pthread_t worker;
        assert(!pthread_create(&worker,NULL,release_engine,&handle));
        assert(!pthread_join(worker,NULL));
    }
    if(!running_batch || id!=CLOCK_BOOTTIME)
        return (int)syscall(SYS_clock_gettime,id,out);
    if(completed==1 && ++second_row_reads==2){
        pthread_t worker;
        assert(!pthread_create(&worker,NULL,revoke_through_seven,NULL));
        assert(!pthread_join(worker,NULL));
    }
    *out=(struct timespec){.tv_sec=100};
    return 0;
}

static void engine_lifetime(void){
    uint8_t arena[256]="rule next(x: i64): i64 { return x + 1 }";
    const uint8_t sig[]={BC5_I64,1,4,'n','e','x','t',BC5_I64,1,'x'};
    memcpy(arena+64,sig,sizeof sig);
    assert(!bc5_engine_prepare(0,arena,sizeof arena,0,strlen((char *)arena),64,
                               sizeof sig,100,5000,8,128));
    uint32_t handle;
    memcpy(&handle,arena+128,4);
    release_during_call=handle;
    arena[96]=41;
    assert(!bc5_engine_execute(handle,arena,sizeof arena,96,8,128));
    uint64_t result;
    memcpy(&result,arena+128+BC5_E_VALUE,8);
    assert(!release_during_call && result==42);
    assert(bc5_engine_execute(handle,arena,sizeof arena,96,8,128)==BC5_DENIED);
    puts("PASS engine release during execution retains only the in-flight plan");
}

int main(void){
    engine_lifetime();
    bc5_execution_v2 batch;
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,2,sizeof batch,&batch));
    const uint8_t src[]="rule next(x: i64): i64 { return x + 1 }";
    bc5_descriptor d;
    bc5_result event;
    assert(!api.compile(src,sizeof src-1,&image,&d,&event));
    bc5_approval grant={.limits={100,5000,8}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plans[3];
    int64_t inputs[]={41,42,43};
    bc5_row rows[3];
    for(size_t i=0;i<3;i++){
        grant.generation=6+i;
        assert(!api.approve(image,&grant,&plans[i]));
        rows[i]=(bc5_row){(const uint8_t *)&inputs[i],8};
    }

    bc5_result results[3],untouched[2];
    memset(results,0xa5,sizeof results);
    memcpy(untouched,results+1,sizeof untouched);
    running_batch=1;
    uint32_t status=batch.execute_batch(0,plans[1],&grant.limits,rows,3,results,3,&completed);
    running_batch=0;
    assert(second_row_reads>=2 && status==BC5_REVOKED && completed==1);
    assert(results[0].generation==7 && results[0].outcome==BC5_RETURN && results[0].value==42);
    assert(!memcmp(results+1,untouched,sizeof untouched));

    // Neither a replay nor a late older cutoff can restore stale plans.
    assert(!api.revoke(image,7));
    assert(!api.revoke(image,6));
    for(size_t i=0;i<2;i++){
        grant.generation=6+i;
        bc5_plan *stale=NULL;
        assert(api.approve(image,&grant,&stale)==BC5_REVOKED);
        assert(api.execute(plans[i],&grant.limits,rows[i].data,8,&results[1])==BC5_REVOKED);
        assert(!memcmp(results+1,untouched,sizeof untouched));
    }
    assert(!batch.execute_batch(0,plans[2],&grant.limits,rows,3,results,3,&completed));
    assert(completed==3);
    for(size_t i=0;i<3;i++){
        assert(results[i].generation==8 && results[i].outcome==BC5_RETURN);
        assert(results[i].value==42+i);
        api.drop_plan(plans[i]);
    }
    api.drop_image(image);
    puts("PASS mid-batch revocation, monotonic cutoff and surviving generation");
}
