#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static bc5_api api;

// Frozen ABI 5 traces from SDK 3.2.0. Each position is the source byte
// of the instruction that cannot be charged at that Fuel budget.
static const unsigned fee_low[]={0,31,29,24,46,39};
static const unsigned fee_high[]={0,31,29,24,60,53};
static const unsigned call[]={0,71,71,71,71,71,71,71,71,71,31,29,22,33,66,78};
static const unsigned loop[]={0,29,45,36,48,36,36,36,57,54,54,36,36,36,36,36,36};

static void sample(const char *source,int64_t x,int64_t want,int timed,const unsigned *trace){

    bc5_image *image;
    bc5_descriptor d;
    bc5_result result;
    assert(!api.compile((const uint8_t *)source,strlen(source),&image,&d,&result));
    assert(!strcmp(d.fields[0].name,"x"));
    bc5_approval grant={.generation=1,.limits={10000,1000,8}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(image,&grant,&plan));
    const uint8_t *row=(const uint8_t *)&x;
    assert(!api.execute(plan,&grant.limits,row,8,&result));
    assert(!result.outcome && result.value==(uint64_t)want);
    uint64_t fuel=result.fuel_used;
    assert(fuel==(trace==loop?91:trace==call?17:7));
    for(uint64_t i=1;i<fuel;i++){
        bc5_limits limits=grant.limits;
        limits.fuel=i;
        assert(!api.execute(plan,&limits,row,8,&result));
        uint64_t used=i==1?0:trace==call && i>=3 && i<=10?3:i;
        unsigned at=trace==loop && i>=9?(i==90?61:loop[8+(i-9)%9]):trace[i-1];
        assert(result.outcome==BC5_TRAP && result.error==8);
        assert(result.fuel_used==used && result.offset==at);
    }
    if(timed){
        struct timespec a,b,cpu_start,cpu_stop;
        clock_gettime(CLOCK_THREAD_CPUTIME_ID,&cpu_start);
        clock_gettime(CLOCK_MONOTONIC,&a);
        for(unsigned i=0;i<100000;i++){
            assert(!api.execute(plan,&grant.limits,row,8,&result));
            assert(!result.outcome && result.fuel_used==fuel && result.value==(uint64_t)want);
        }
        clock_gettime(CLOCK_MONOTONIC,&b);
        clock_gettime(CLOCK_THREAD_CPUTIME_ID,&cpu_stop);
        printf("cpu_ns %.1f\n",((cpu_stop.tv_sec-cpu_start.tv_sec)*1e9+cpu_stop.tv_nsec-cpu_start.tv_nsec)/100000);
        printf("ns %.1f\n",((b.tv_sec-a.tv_sec)*1e9+b.tv_nsec-a.tv_nsec)/100000);
    }
    api.drop_plan(plan);
    api.drop_image(image);
}

int main(int argc,char **argv){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    int timed=argc==2 && !strcmp(argv[1],"--bench");
    const char *fee="rule fee(x: i32): i32 { if x < 30000 { return 3000 }\nreturn 0 }";
    sample(fee,29999,3000,timed,fee_low);
    sample(fee,30000,0,timed,fee_high);
    sample("fn inc(n: i32): i32 { y := n + 1\nreturn y }\n"
           "rule f(x: i32): i32 { z := inc(x)\nreturn z }",-3,-2,timed,call);
    sample("rule loop(x: i32): i32 { var n := x\nfor k in 0..9 { n += 2 }\nreturn n }",4,22,timed,loop);
    puts("PASS branch, call, return and loop budget boundaries");
}
