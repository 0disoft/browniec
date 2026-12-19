#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static bc5_api api;
static uint8_t data[BC5_INPUT_MAX+1];
static const unsigned modes[]={1,16,32,0};

static void same(bc5_result a,bc5_result b){
    assert(a.value==b.value && a.fuel_used==b.fuel_used && a.offset==b.offset);
    assert(a.generation==b.generation && a.outcome==b.outcome && a.error==b.error);
    assert(!strcmp(a.reason,b.reason));
}

static void check(const char *src,int benchmark){
    bc5_image *im;
    bc5_descriptor d;
    bc5_result e;
    assert(!api.compile((const uint8_t *)src,strlen(src),&im,&d,&e));
    bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,5000,BC5_INPUT_MAX}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(im,&grant,&plan));
    bc5_proof proof;
    assert(!bc5_analyze(im,BC5_INPUT_MAX,&proof));
    assert(proof.reductions==1 && proof.fuel_upper<=BC5_FUEL_MAX);
    assert(bc5_execute_mode(8,plan,&grant.limits,data,0,&e)==BC5_ARGUMENT);
    size_t sizes[]={0,1,2,3,4,15,16,17,20,31,32,33,36,63,64,65,255,256,257,4097,BC5_INPUT_MAX};
    for(size_t i=0;i<sizeof sizes/sizeof *sizes;i++){
        size_t n=sizes[i];
        const uint8_t *row=data+1;
        assert(!bc5_analyze(im,n,&proof));
        bc5_result ref;
        assert(!bc5_execute_mode(1,plan,&grant.limits,row,n,&ref));
        assert(ref.fuel_used<=proof.fuel_upper);
        uint64_t budgets[]={1,ref.fuel_used-1,ref.fuel_used,BC5_FUEL_MAX};
        for(unsigned j=0;j<4;j++){
            bc5_limits limit=grant.limits;
            limit.fuel=budgets[j];
            assert(!bc5_execute_mode(1,plan,&limit,row,n,&e));
            if(j==1)assert(e.outcome==BC5_TRAP && e.error==8);
            if(j==2)same(ref,e);
            for(unsigned k=1;k<4;k++){
                if(modes[k]>proof.max_lane_bytes)continue;
                bc5_result got;
                assert(!bc5_execute_mode(modes[k],plan,&limit,row,n,&got));
                same(e,got);
            }
        }
    }
    if(benchmark){
        for(unsigned k=0;k<4;k++){
            if(modes[k]>proof.max_lane_bytes)continue;
            struct timespec start,stop;
            clock_gettime(CLOCK_MONOTONIC,&start);
            for(unsigned i=0;i<100;i++){
                assert(!bc5_execute_mode(modes[k],plan,&grant.limits,data,65536,&e));
                assert(!e.outcome && e.value==8355840);
            }
            clock_gettime(CLOCK_MONOTONIC,&stop);
            double ns=(stop.tv_sec-start.tv_sec)*1e9+stop.tv_nsec-start.tv_nsec;
            printf("64 KiB sum mode %u: %.1f us/call, fuel %llu\n",modes[k],ns/1e5,
                   (unsigned long long)e.fuel_used);
        }
    }
    api.drop_plan(plan);
    api.drop_image(im);
}

int main(int argc,char **argv){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    for(size_t i=0;i<sizeof data;i++)data[i]=(uint8_t)(i*73);
    check("rule s(x: bytes): i32 { return sum(i32,x) }",argc==2 && !strcmp(argv[1],"--bench"));
    check("rule s(x: bytes): i64 { return sum(i64,x[1..x.len]) }",0);
    check("rule s(x: bytes): u8 { return min(x) }",0);
    check("rule s(x: bytes): u8 { return max(x) }",0);
    check("rule s(x: bytes): index { return count(x, 0) }",0);
    check("rule s(x: bytes): index { return find(x, 0) }",0);
    check("rule s(x: bytes): bool { return all_equal(x, 73) }",0);
    check("rule s(x: bytes): bool { return equal(x[0..x.len], x) }",0);
    check("rule s(x: bytes): bool { return equal(x[0..32],x[1..33]) }",0);
    check("layout P { v: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { a: u8\nv: u16be\nb: u8 } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { a: u16be\nv: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { v: u16be\nb: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    memset(data,255,sizeof data);
    check("layout P { v: u16be } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    memset(data,73,sizeof data);
    check("rule s(x: bytes): bool { return all_equal(x,73) }",0);
    check("rule s(x: bytes): index { return count(x,73) }",0);
    puts("PASS scalar, supported vector widths and auto, tails, fuel and offsets");
}
