#include "brownie_v6.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const uint8_t rule[]="rule f(data: bytes): i32 { return sum(i32, data) }";
static bc6_api api;
static bc6_image *im;
static bc6_plan *plan;
static bc6_proof proof;
static bc6_session *session;
static void *mem;
static bc6_event e;
static bc6_output out;

static unsigned compile(bc6_frame_contract *c) {
    return api.compile(rule,sizeof rule-1,&c->base,&im);
}
static void setup(bc6_frame_contract *c) {
    assert(!compile(c) && !api.inspect(im,&proof));
    bc6_approval a={.size=sizeof a,.abi=6,.generation=7,.frame_fuel=proof.frame_fuel,
        .total_fuel=proof.frame_fuel*2,.memory=proof.session_bytes,.frames=2,.feeds=128,.deadline_ms=5000};
    memcpy(a.digest,proof.digest,64);
    a.frame_fuel--; assert(api.approve(im,&a,&plan)==B6_LIMIT); a.frame_fuel++;
    a.memory--; assert(api.approve(im,&a,&plan)==B6_LIMIT); a.memory++;
    assert(!api.approve(im,&a,&plan));
    mem=malloc(a.memory);
}
static void start(void) {
    assert(!api.open(plan,mem,proof.session_bytes,&session));
    out=(bc6_output){99,0,0};
}
static unsigned step(const uint8_t *data,size_t n,int final,int ready) {
    unsigned rc=api.step(session,7,data,n,final,ready?&out:NULL,&e);
    assert(e.fuel_known && e.fuel_used<=(1+e.frame_index)*proof.frame_fuel);
    if (rc) assert(e.progress==B6_HALTED && !e.produced && e.guest==B6_INVALID);
    return rc;
}
static void finish(void) {
    free(mem); api.drop_plan(plan); api.drop_image(im);
}
static void splits(const uint8_t *bytes,size_t n,uint64_t value) {
    uint64_t cost=0;
    for (size_t i=0;i<=n;i++) {
        start();
        assert(!step(bytes,i,0,0) && e.consumed==i);
        if (i<n) {
            assert(e.progress==B6_NEED_INPUT);
            uint64_t spent=e.fuel_used;
            assert(!step(NULL,0,0,0) && e.fuel_used==spent);
            assert(!step(bytes+i,n-i,1,0) && e.consumed==n-i);
        }
        assert(e.progress==B6_NEED_OUTPUT && !e.produced);
        assert(!step(NULL,0,0,1) && e.produced && out.tag==B6_VALUE && out.bits==value);
        if (!i) cost=e.fuel_used;
        assert(cost==e.fuel_used);
        api.close(session);
    }
}

int main(void) {
    assert(!bc_get_api_v6(6,sizeof api,&api) && (api.features&BC6_SPAN_FEATURE));
    bc6_frame_contract c={
        .base={.size=sizeof c,.abi=6,.fuel_version=5,.target=1,.features=9,.wire=B6_SPAN,.input_bytes=30},
        .frame={.prefix={2,B6_BE,1,0,3,30}}
    };
    c.frame.prefix.unit_bytes=0; assert(compile(&c)==B6_ARGUMENT); c.frame.prefix.unit_bytes=1;
    c.base.features=1; assert(compile(&c)==B6_UNSUPPORTED); c.base.features=9;
    setup(&c);
    const uint8_t two[]={0,3,1,1,0,0,3,2,2,1};
    splits(two,5,2);
    start();
    assert(!step(two,1,0,1) && e.progress==B6_NEED_INPUT && e.relative_offset==1);
    assert(step(NULL,0,1,1)==B6_INPUT && e.error==B6_TRUNCATED && e.absolute_offset==1);
    assert(e.required==2 && e.available==1 && e.field_index==0 && e.fuel_used==1);
    api.close(session);
    for (unsigned raw=0;raw<=65535;raw++) {
        uint8_t input[]={raw>>8,raw,0,3,1,1,0};
        start();
        if (raw<3 || raw>30) {
            assert(step(input,sizeof input,0,1)==B6_INPUT && e.consumed==2 && !e.relative_offset);
            assert(e.error==(raw<3?B6_BELOW_MIN:B6_ABOVE_MAX) && e.fuel_used==2 && out.tag==99);
        } else {
            assert(!step(input,2,0,1) && e.progress==B6_NEED_INPUT && e.required==raw);
        }
        api.close(session);
    }
    start();
    assert(!step(two,10,1,1) && out.bits==2 && e.consumed==5 && !e.final);
    assert(!step(two+5,5,1,1) && out.bits==5 && e.consumed==5 && e.final);
    assert(e.absolute_offset==10 && e.frame_index==1);
    api.close(session);
    start();
    assert(!step(two,5,0,1));
    assert(step((const uint8_t[]){0,31},2,1,1)==B6_INPUT && e.absolute_offset==5);
    assert(!e.relative_offset && e.frame_index==1 && out.bits==2);
    api.close(session);
    bc6_proof plain=proof;
    finish();

    c.frame.field_offset=4;
    c.frame.field=(bc6_length){1,B6_LE,1,0,0,6};
    setup(&c);
    assert(memcmp(plain.digest,proof.digest,64) && proof.frame_fuel==plain.frame_fuel+1);
    const uint8_t valid[]={0,6,1,1,1,17,1,170};
    splits(valid,sizeof valid,191);
    const uint8_t short_child[]={0,6,1,1,1,17,2,170,0,3,1,1,0};
    start();
    assert(step(short_child,sizeof short_child,0,1)==B6_INPUT && e.error==B6_PARENT_END);
    assert(e.absolute_offset==8 && e.required==2 && e.available==1 && e.consumed==7);
    assert(e.fuel_used==3 && e.field_index==1);
    api.close(session);
    start();
    assert(step((const uint8_t[]){0,6,1,1,1,17,0},7,0,1)==B6_INPUT && e.error==B6_TRAILING);
    assert(e.absolute_offset==7);
    api.close(session);
    start();
    assert(step((const uint8_t[]){0,12,1,1,1,17,7},7,0,1)==B6_INPUT && e.error==B6_ABOVE_MAX);
    assert(e.absolute_offset==6 && e.field_index==1);
    api.close(session);
    finish();
    c.frame.field_offset=30; assert(compile(&c)==B6_ARGUMENT);
    c.frame=(bc6_frame){.prefix={2,B6_LE,2,1,0,30}};
    setup(&c);
    splits((const uint8_t[]){3,0,1,2,3,4},6,10);
    splits((const uint8_t[]){1,0},2,0);
    start();
    assert(step((const uint8_t[]){0,0},2,0,1)==B6_INPUT && e.error==B6_LENGTH_ARITHMETIC);
    api.close(session); finish();
    c.frame.prefix=(bc6_length){8,B6_BE,2,0,0,30};
    setup(&c);
    start();
    assert(step((const uint8_t[]){128,0,0,0,0,0,0,1},8,0,1)==B6_INPUT);
    assert(e.error==B6_LENGTH_ARITHMETIC && e.consumed==8);
    api.close(session); finish();
    c.base.input_bytes=1048576;
    c.frame.prefix=(bc6_length){4,B6_LE,1,1,0,1048576};
    setup(&c);
    start();
    assert(!step((const uint8_t[]){4,0,16,0},4,0,1));
    assert(e.progress==B6_NEED_INPUT && e.required==1048576 && e.available==0);
    api.close(session);
    start();
    assert(step((const uint8_t[]){5,0,16,0},4,0,1)==B6_INPUT);
    assert(e.error==B6_ABOVE_MAX && e.required==1048577 && !e.relative_offset);
    api.close(session); finish();
    c.frame.prefix=(bc6_length){2,B6_BE,2,0,0,30};
    c.base.input_bytes=30;
    c.frame.field=(bc6_length){1,B6_LE,2,0,0,6};
    assert(compile(&c)==B6_ARGUMENT); /* even body cannot contain 1 + 2n bytes */
    puts("PASS T05-07, 65536 prefixes, consecutive frames, split Fuel, fields and length arithmetic");
}
