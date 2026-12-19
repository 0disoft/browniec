#define _GNU_SOURCE
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static size_t completed;
static unsigned second_row_reads;
static int controlled;

// Only this test executable supplies the SDK boot clock. Keep the first
// row at t=100, admit the next at t=100 and hit its cutoff during execution.
int clock_gettime(clockid_t id, struct timespec *out){
    if(!controlled || id!=CLOCK_BOOTTIME)
        return (int)syscall(SYS_clock_gettime,id,out);
    out->tv_sec=100;
    out->tv_nsec=0;
    if(completed==1 && second_row_reads++>0)out->tv_sec=101;
    return 0;
}

int main(void){
    bc5_api api;
    bc5_execution_v3 timed;
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,3,sizeof timed,&timed));
    const uint8_t source[]="rule next(x: i64): i64 { return x + 1 }";
    bc5_image *image;
    bc5_descriptor d;
    bc5_result ref;
    assert(!api.compile(source,sizeof source-1,&image,&d,&ref));
    bc5_approval grant={.generation=7,.limits={100,5000,8}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(image,&grant,&plan));
    api.drop_image(image);

    int64_t x[]={41,42,43};
    bc5_row rows[3];
    for(size_t i=0;i<3;i++)rows[i]=(bc5_row){(const uint8_t *)&x[i],8};
    assert(!api.execute(plan,&grant.limits,rows[0].data,8,&ref));
    assert(ref.outcome==BC5_RETURN && ref.value==42);

    // Exercise both sides of min(shared deadline, per-row deadline).
    for(int shared=0;shared<2;shared++){
        bc5_limits limits=grant.limits;
        limits.deadline_ms=shared?5000:1000;
        bc5_result results[3],sentinel[2];
        memset(results,0xa5,sizeof results);
        memcpy(sentinel,results+1,sizeof sentinel);
        completed=0;
        second_row_reads=0;
        controlled=1;
        uint64_t deadline=timed.deadline_after(shared?1000:5000);
        uint32_t status=timed.execute_until(0,plan,&limits,rows,3,results,3,&completed,deadline);
        controlled=0;
        assert(status==BC5_DEADLINE && completed==1 && second_row_reads>=2);
        assert(results[0].outcome==BC5_RETURN && results[0].value==42);
        assert(results[0].generation==7 && results[0].fuel_used==ref.fuel_used);
        assert(results[0].error==0 && results[0].offset==0 && !results[0].reason[0]);
        assert(!memcmp(results+1,sentinel,sizeof sentinel));
        assert(!api.execute(plan,&limits,rows[1].data,8,&results[1]));
        assert(results[1].outcome==BC5_RETURN && results[1].value==43);
    }
    api.drop_plan(plan);
    puts("PASS in-flight batch deadlines preserve completed prefix and untouched suffix");
}
