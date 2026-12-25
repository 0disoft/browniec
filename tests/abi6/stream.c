#define _POSIX_C_SOURCE 200809L
#include "brownie_v6.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>


static const uint8_t t03[]={0,11,1,1,1,17,6,0,1,2,3,4,5};
static const uint8_t t10[]={0,6,2,1,1,52};
static const uint8_t t12[]={0,4,1,2,18,52};
static const uint8_t t17[]={0,30,2,1,1,52,18,3,17,6,0,1,2,3,4,5,
    18,6,6,7,8,9,10,11,19,6,12,13,14,15,16,17};

static bc6_api api;
static bc6_image *image;
static bc6_session *session;
static bc6_approval approval;
static bc6_plan *plan;
static uint8_t *memory;
static bc6_event event;
static bc6_output result;

static void start(void) {
    memset(memory,0xa5,approval.memory);
    assert(!api.open(plan,memory,approval.memory,&session));
    result=(bc6_output){99,0,0};
}
static unsigned feed(const uint8_t *data,size_t n,int final,int publish) {
    unsigned rc=api.step(session,7,data,n,final,publish?&result:NULL,&event);
    assert(event.consumed<=n && event.produced<=1);
    assert(event.fuel_known && event.fuel_used<=approval.total_fuel);
    if (rc) assert(!event.produced);
    return rc;
}
static uint64_t complete(const uint8_t *data,size_t n) {
    assert(!feed(data,n,1,1) && event.final && event.produced && event.consumed==n);
    assert(result.tag==B6_VALUE);
    return result.bits;
}
static void splits(void) {
    start();
    uint64_t expected=complete(t17,sizeof t17),cost=event.fuel_used;
    assert(expected==1+2+1+52+18+3+17+18+19+18+153 && cost<=approval.frame_fuel);
    api.close(session);
    for (size_t i=1;i<sizeof t17;i++) {
        start();
        assert(!feed(t17,i,0,1) && event.progress==B6_NEED_INPUT && event.consumed==i);
        assert(!event.produced && result.tag==99);
        assert(complete(t17+i,sizeof t17-i)==expected && event.fuel_used==cost);
        api.close(session);
    }
    start();
    for (size_t i=0;i<sizeof t17;i++) {
        uint8_t byte=t17[i];
        assert(!feed(&byte,1,i+1==sizeof t17,1) && event.consumed==1);
        assert(event.produced==(i+1==sizeof t17));
    }
    assert(event.fuel_used==cost && result.bits==expected);
    assert(feed(NULL,0,1,1)==B6_STOPPED);
    api.close(session);
}
static void pressure(void) {
    uint8_t pair[sizeof t03+sizeof t12];
    memcpy(pair,t03,sizeof t03);
    memcpy(pair+sizeof t03,t12,sizeof t12);
    start();
    assert(!feed(pair,sizeof pair,1,0) && event.progress==B6_NEED_OUTPUT);
    assert(!event.produced && event.consumed==sizeof t03 && result.tag==99);
    uint64_t spent=event.fuel_used;
    memset(pair,0xff,sizeof t03);
    assert(!feed(pair+sizeof t03,sizeof t12,1,1));
    assert(!event.consumed && event.produced && !event.final && event.fuel_used==spent+1);
    assert(result.bits==12345);
    assert(complete(pair+sizeof t03,sizeof t12)==73 && event.frame_index==1);
    api.close(session);

    start();
    assert(!feed(t12,sizeof t12,0,1) && event.produced);
    assert(feed(t10,sizeof t10,1,1)==B6_INPUT && event.frame_index==1);
    assert(event.relative_offset==6 && event.absolute_offset==12);
    assert(event.required==2 && event.available==1 && result.bits==73);
    api.close(session);

    start();
    assert(!feed(t12,sizeof t12,0,1) && event.produced);
    spent=event.fuel_used;
    assert(!feed(NULL,0,1,1) && event.final && !event.produced && event.fuel_used==spent);
    api.close(session);
}
static void custody(void) {
    start();
    assert(complete(t03,sizeof t03)==12345);
    /* The last 35 bytes are prefix, raw retention area and cursor.
       A complete borrowed body must leave the entire retention area untouched. */
    for (size_t i=0;i<30;i++) assert(memory[approval.memory-33+i]==0xa5);
    uint64_t cost=event.fuel_used;
    api.close(session);
    uint8_t copy[sizeof t03];
    for (size_t i=1;i<sizeof t03;i++) {
        start();
        memcpy(copy,t03,sizeof copy);
        assert(!feed(copy,i,0,1) && event.consumed==i);
        memset(copy,0xff,i);
        assert(complete(copy+i,sizeof copy-i)==12345 && event.fuel_used==cost);
        api.close(session);
    }
}
static void interrupt(void) {
    start();
    assert(!feed(t17,sizeof t17,1,0) && event.progress==B6_NEED_OUTPUT);
    uint64_t spent=event.fuel_used;
    for (unsigned i=0;i<8;i++) {
        assert(!feed(NULL,0,0,0) && event.progress==B6_NEED_OUTPUT && !event.produced);
        assert(event.fuel_used==spent);
    }
    assert(!api.revoke(image,7));
    assert(feed(NULL,0,0,1)==B6_STALE && event.fuel_used==spent && result.tag==99);
    api.close(session);
}
int main(void) {
    assert(!bc_get_api_v6(6,sizeof api,&api) && (api.features&BC6_STREAM_FEATURE));
    bc6_packet_contract c={
        .base={.size=sizeof c,.abi=6,.fuel_version=5,.target=1,.features=49,
               .wire=B6_STREAM,.input_bytes=30},.packet={2,3,6,14}};
    const uint8_t src[]="rule f(b: bytes): i32 {\n"
        "if b.len == 11 {\n"
        "if b[5] != 0 || b[6] != 1 || b[7] != 2 || b[8] != 3 || b[9] != 4 || b[10] != 5 { fail Data }\n"
        "return 12345 }\nreturn sum(i32, b) }";
    assert(!api.compile(src,sizeof src-1,&c.base,&image));
    bc6_proof proof;
    assert(!api.inspect(image,&proof));
    approval=(bc6_approval){.size=sizeof approval,.abi=6,.generation=7,.memory=proof.session_bytes,
        .frame_fuel=proof.frame_fuel,.total_fuel=proof.frame_fuel*2,.frames=2,.feeds=40,.deadline_ms=3000};
    memcpy(approval.digest,proof.digest,64);
    approval.memory--; assert(api.approve(image,&approval,&plan)==B6_LIMIT); approval.memory++;
    assert(!api.approve(image,&approval,&plan));
    memory=malloc(approval.memory);
    assert(api.open(plan,memory,approval.memory-1,&session)==B6_LIMIT);
    splits(); pressure(); custody(); interrupt();
    free(memory); api.drop_plan(plan); api.drop_image(image);
    puts("PASS stream T21-T24, T27-T28: splits, backpressure, custody, revoke and bounds");
}
