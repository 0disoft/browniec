#include "brownie_v6.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bc6_api api;
static bc6_contract cfg;
static bc6_proof proof;
static bc6_image *im;
static bc6_plan *p;
static bc6_session *s;
static bc6_approval a;
static bc6_output out;
static bc6_event e;
static void *mem;
static const uint64_t gen=UINT64_MAX-1;

static uint32_t load(const char *src) {
    return api.compile((const uint8_t *)src,strlen(src),&cfg,&im);
}
static void prepare(const char *src,unsigned frames) {
    unsigned rc=load(src);
    if (rc) fprintf(stderr,"compile %u: %s\n",rc,src);
    assert(!rc && !api.inspect(im,&proof));
    a=(bc6_approval){.abi=6,.size=sizeof a,.generation=gen,.frame_fuel=proof.frame_fuel,
        .memory=proof.session_bytes,.total_fuel=proof.frame_fuel*frames,
        .frames=frames,.feeds=32,.deadline_ms=5000};
    memcpy(a.digest,proof.digest,64);
    a.abi=5; assert(api.approve(im,&a,&p)==B6_DENIED); a.abi=6;
    a.digest[1]^=1; assert(api.approve(im,&a,&p)==B6_DENIED); a.digest[1]^=1;
    a.memory--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.memory++;
    a.frame_fuel--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.frame_fuel++;
    a.total_fuel--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.total_fuel++;
    assert(!api.approve(im,&a,&p));
    mem=malloc(a.memory);
    assert(api.open(p,mem,a.memory-1,&s)==B6_LIMIT);
}
static void start(void) {
    assert(!api.open(p,mem,a.memory,&s));
    out=(bc6_output){99,99,99};
}
static void finish(void) {
    api.drop_plan(p); api.drop_image(im); free(mem);
}
static void scalar(void) {
    const char *src="rule f(i: i32): i32 { return i }";
    cfg=(bc6_contract){.size=sizeof cfg,.abi=6,.target=1,.fuel_version=5,
        .features=1,.wire=B6_CELLS,.input_bytes=8};
    cfg.target=2; assert(load(src)==B6_UNSUPPORTED); cfg.target=1;
    cfg.features=9; assert(load(src)==B6_UNSUPPORTED); cfg.features=1;
    cfg.fuel_version=4; assert(load(src)==B6_UNSUPPORTED); cfg.fuel_version=5;
    assert(load("rule f(n: index): index { for i in 0..n {}\nreturn n }")==B6_UNPROVEN);
    cfg.range_count=1; cfg.ranges[0]=(bc6_range){0,0,2};
    prepare(src,1);
    bc6_approval value=a;
    for (uint64_t i=0;i<=3;i++) {
        start();
        unsigned rc=api.step(s,gen,(void *)&i,8,1,&out,&e);
        if (i==3) assert(rc==B6_INPUT && out.tag==99 && !e.produced);
        else assert(!rc && e.produced && out.tag==B6_VALUE && out.bits==i);
        assert(e.fuel_used<=proof.frame_fuel);
        api.close(s);
    }
    finish();
    cfg.decision=1; cfg.features=3; cfg.allow_reason=81; cfg.deny_reason=82;
    prepare(src,1);
    bc6_plan *other;
    assert(api.approve(im,&value,&other)==B6_DENIED);
    for (uint64_t i=0;i<=2;i++) {
        start();
        assert(!api.step(s,gen,(void *)&i,8,1,NULL,&e) && e.progress==B6_NEED_OUTPUT);
        uint64_t fuel=e.fuel_used;
        assert(!api.step(s,gen,NULL,0,0,NULL,&e) && e.fuel_used==fuel);
        assert(!api.step(s,gen,NULL,0,0,&out,&e) && e.fuel_used==fuel+1 && e.produced);
        assert(out.tag==(i==0?B6_DENY:i==1?B6_ALLOW:B6_NO_MATCH));
        assert(out.reason==(i==0?82:i==1?81:0));
        assert(api.step(s,gen,NULL,0,0,&out,&e)==B6_STOPPED && !e.produced);
        api.close(s);
    }
    finish();
    cfg.decision=cfg.allow_reason=cfg.deny_reason=cfg.range_count=0; cfg.features=1;
    prepare("rule f(i: i32): i32 { return 1 / i }",1);
    start(); uint64_t zero=0;
    assert(api.step(s,gen,(void *)&zero,8,1,&out,&e)==B6_STOPPED);
    assert(e.guest==B6_TRAP && e.source_offset!=BC6_UNKNOWN && !e.produced && out.tag==99);
    api.close(s); finish();
}
static void binary(void) {
    cfg=(bc6_contract){.size=sizeof cfg,.abi=6,.target=1,.fuel_version=5,
        .features=1,.wire=B6_FIXED,.input_bytes=3};
    const char *src="rule f(data: bytes): i32 { return sum(i32, data) }";
    uint8_t data[]={3,0,0,0,10,20,30,1,0,0,0,44};
    prepare(src,1); start();
    assert(!api.step(s,gen,data+4,3,1,&out,&e) && out.bits==60 && e.final);
    api.close(s); finish();
    cfg.wire=B6_U32LE; cfg.features=5; prepare(src,2);
    uint8_t big[]={4,0,0,0};
    start();
    assert(api.step(s,gen,big,4,0,&out,&e)==B6_INPUT && e.consumed==4 && !e.produced);
    api.close(s);
    start();
    for (unsigned i=0;i<a.feeds;i++) {
        assert(!api.step(s,gen,NULL,0,0,&out,&e));
        assert(e.progress==B6_NEED_INPUT && !e.fuel_used && !e.consumed);
    }
    assert(api.step(s,gen,data,7,1,&out,&e)==B6_LIMIT && !e.produced);
    api.close(s);
    start();
    assert(!api.step(s,gen,data,3,0,&out,&e));
    assert(api.step(s,gen-1,data+3,4,1,&out,&e)==B6_STALE && !e.consumed && out.tag==99);
    api.close(s);
    uint64_t expected=0;
    for (size_t split=0;split<=7;split++) {
        uint8_t copy[7]; memcpy(copy,data,7);
        start();
        assert(!api.step(s,gen,copy,split,0,NULL,&e) && e.consumed==split);
        memset(copy,0,7);
        if (split<7) {
            assert(e.progress==B6_NEED_INPUT);
            assert(!api.step(s,gen,data+split,7-split,0,NULL,&e));
        }
        assert(e.progress==B6_NEED_OUTPUT && !e.produced);
        assert(!api.step(s,gen,NULL,0,0,&out,&e) && out.bits==60 && !e.final);
        if (!split) expected=e.fuel_used;
        assert(e.fuel_used==expected && expected<=a.frame_fuel);
        assert(!api.step(s,gen,data+7,5,1,&out,&e) && out.bits==44 && e.final);
        assert(e.frame_index==1 && e.absolute_offset==12 && e.fuel_used<=a.total_fuel);
        api.close(s);
    }
    for (size_t n=0;n<7;n++) {
        start();
        assert(api.step(s,gen,data,n,1,&out,&e)==B6_INPUT && e.absolute_offset==n);
        assert(e.guest==B6_INVALID && !e.produced && out.tag==99);
        api.close(s);
    }
    start();
    assert(!api.step(s,gen,data,12,1,&out,&e) && e.consumed==7 && !e.final);
    assert(api.step(s,gen,data+7,4,1,&out,&e)==B6_INPUT && e.absolute_offset==11);
    assert(!e.produced && out.bits==60); api.close(s);
    start();
    assert(!api.step(s,gen,data,7,1,NULL,&e));
    assert(!api.cancel(s));
    assert(api.step(s,gen,NULL,0,1,&out,&e)==B6_CANCELLED && out.tag==99 && !e.produced);
    api.close(s);
    start();
    assert(api.step(s,gen-1,data,7,1,&out,&e)==B6_STALE && !e.consumed);
    api.close(s);
    start();
    assert(!api.step(s,gen,data,7,1,NULL,&e));
    assert(!api.revoke(im,gen));
    assert(api.step(s,gen,NULL,0,0,&out,&e)==B6_STALE && !e.produced && out.tag==99);
    api.close(s);
    assert(api.open(p,mem,a.memory,&s)==B6_STALE);
    bc6_plan *next;
    assert(api.approve(im,&a,&next)==B6_STALE);
    a.generation++;
    assert(!api.approve(im,&a,&next));
    assert(!api.open(next,mem,a.memory,&s));
    assert(!api.step(s,UINT64_MAX,data,7,1,&out,&e) && e.generation==UINT64_MAX);
    assert(out.bits==60 && e.produced);
    api.close(s); api.drop_plan(next);
    finish();
}
int main(void) {
    assert(bc_get_api_v6(5,sizeof api,&api)==B6_UNSUPPORTED);
    assert(bc_get_api_v6(6,sizeof api-1,&api)==B6_UNSUPPORTED);
    assert(!bc_get_api_v6(6,sizeof api,&api));
    scalar(); binary();
    puts("PASS ABI 6 proof, decisions, range bounds, splits, pressure, revoke, cancel");
}
