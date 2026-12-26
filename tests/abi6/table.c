#define _POSIX_C_SOURCE 200809L
#include "brownie_policy_v1.h"
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static bt_api api;
static bt_rule rules[BP_TAGS];
static char sources[BP_TAGS][160];
static bt_proof proof;
static bt_image *image;
static bt_plan *plan;
static bt_grant grant;
static bt_report a,b;
static bt_result x,y;
static void *scratch;
static int bench;
static uint64_t now(void) {
    struct timespec ts;
    assert(!clock_gettime(CLOCK_MONOTONIC,&ts));
    return (uint64_t)ts.tv_sec*1000000000+ts.tv_nsec;
}
static void row(unsigned pos,unsigned id,unsigned key,unsigned vote) {
    int n=snprintf(sources[pos],sizeof sources[pos],
        "rule select_tag(x: u8): i32 { if i32(x) == %u { return %u }\nreturn 2 }",key,vote);
    assert(n>0 && (size_t)n<sizeof sources[pos]);
    rules[pos]=(bt_rule){id,key,id+1000,id+2000,(const uint8_t *)sources[pos],(size_t)n};
}
static void prepare(unsigned n) {
    unsigned rc=api.compile(rules,n,&image,&proof);
    if (rc) fprintf(stderr,"table compile %u at %u\n",rc,proof.culprit);
    assert(!rc && proof.count==n);
    grant=(bt_grant){.generation=7,.fuel=proof.fuel,.memory=proof.memory,
        .image=proof.image+proof.index_bytes,.cert_fuel=proof.cert_fuel,
        .deadline_ms=5000,.details=n,.indexed=1};
    memcpy(grant.digest,proof.digest,64);
    scratch=malloc(grant.memory);
    assert(scratch);
}
static void finish(void) {
    api.drop_plan(plan);
    api.drop_image(image);
    free(scratch);
}
static uint32_t run(unsigned key,unsigned mode,uint64_t ceiling,bt_result *out,bt_report *r) {
    return api.run(plan,7,key,mode,ceiling,scratch,grant.memory,out,r);
}
static void compare(unsigned key,uint64_t ceiling,unsigned expected) {
    x=y=(bt_result){.winner=999};
    assert(run(key,0,ceiling,&x,&a)==expected);
    assert(run(key,1,ceiling,&y,&b)==expected);
    assert(a.known && a.spent<=grant.fuel && a.produced==!expected && !a.skipped);
    assert(x.winner==y.winner && x.decision.tag==y.decision.tag &&
           x.decision.reason==y.decision.reason && x.decision.bits==y.decision.bits);
    if (expected) assert(x.winner==999);
    unsigned skipped=b.skipped;
    b.skipped=0;
    assert(!memcmp(&a,&b,sizeof a));
    b.skipped=skipped;
}
static int cmp(const void *a,const void *b) {
    uint64_t x=*(const uint64_t *)a,y=*(const uint64_t *)b;
    return (x>y)-(x<y);
}
static void measure(unsigned n,unsigned pct,unsigned hits,uint64_t prep) {
    enum { SAMPLES=11 };
    unsigned loops=16000/n;
    uint64_t elapsed[2][SAMPLES];
    for (unsigned i=0;i<=SAMPLES;i++) for (unsigned j=0;j<2;j++) {
        unsigned mode=(i+j)%2;
        uint64_t start=now();
        for (unsigned k=0;k<loops;k++) assert(!run(7,mode,0,&x,&a));
        uint64_t ns=now()-start;
        if (i) elapsed[mode][i-1]=ns;
    }
    for (unsigned i=0;i<2;i++) qsort(elapsed[i],SAMPLES,sizeof(uint64_t),cmp);
    double seq=(double)elapsed[0][SAMPLES/2]/loops,idx=(double)elapsed[1][SAMPLES/2]/loops;
    printf("%u,%u,%u,%.1f,%.1f,%.2f,%.1f\n",n,pct,hits,seq,idx,100*(1-idx/seq),prep/1000.);
    fflush(stdout);
}
static void matrix(unsigned n,unsigned pct) {
    unsigned hits=(n*pct+50)/100;
    for (unsigned i=0;i<n;i++) row(n-1-i,i+1,i<hits?7:255,!(i%2));
    prepare(n);
    uint64_t start=now();
    assert(!api.approve(image,&grant,&plan));
    uint64_t prep=now()-start;
    compare(7,0,0);
    assert(b.skipped==n-hits && b.completed==n && b.details==n);
    assert(x.decision.tag==(hits>1?B6_DENY:hits?B6_ALLOW:B6_NO_MATCH));
    assert(x.winner==(hits>1?2:hits));
    for (unsigned i=0;i<n;i++) assert(b.trace[i].id==i+1);
    if (bench) measure(n,pct,hits,prep);
    else for (unsigned tag=0;tag<256;tag++) compare(tag,0,0);
    finish();
}
static void boundaries(void) {
    row(0,4,1,1); row(1,4,1,1);
    assert(api.compile(rules,2,&image,&proof)==BP_DUPLICATE);
    assert(api.compile(rules,257,&image,&proof)==B6_LIMIT);
    row(1,3,0,1);
    rules[1].equals=1; /* false hint, tag zero must still allow */
    row(2,2,2,0);
    row(3,1,3,1);
    rules[3].equals=BP_ALWAYS;
    prepare(4);
    grant.image--;
    assert(api.approve(image,&grant,&plan)==B6_LIMIT);
    grant.image++; grant.cert_fuel--;
    assert(api.approve(image,&grant,&plan)==B6_LIMIT);
    grant.cert_fuel++; grant.fuel--;
    assert(api.approve(image,&grant,&plan)==B6_LIMIT);
    grant.fuel++; grant.memory--;
    assert(api.approve(image,&grant,&plan)==B6_LIMIT);
    grant.memory++; grant.digest[0]^=1;
    assert(api.approve(image,&grant,&plan)==B6_DENIED);
    grant.digest[0]^=1;
    grant.indexed=0;
    grant.image=proof.image;
    assert(!api.approve(image,&grant,&plan));
    assert(run(0,1,0,&x,&a)==B6_DENIED);
    assert(!run(0,0,0,&x,&a) && x.winner==3);
    api.drop_plan(plan);
    grant.indexed=1; grant.image+=proof.index_bytes;
    grant.details=1;
    assert(!api.approve(image,&grant,&plan));
    compare(0,0,0);
    assert(x.winner==3 && b.skipped==2 && b.truncated && b.details==1);
    compare(0,1,B6_STOPPED);
    assert(!b.skipped && b.stop.error==8 && b.node==1);
    for (unsigned ceiling=2;ceiling<=16;ceiling++) {
        unsigned rc=run(0,0,ceiling,&x,&a);
        assert(rc==0 || rc==B6_STOPPED);
        compare(0,ceiling,rc);
        assert(!b.skipped);
    }
    assert(run(256,1,0,&x,&a)==B6_INPUT);
    assert(api.run(plan,8,0,1,0,scratch,grant.memory,&x,&a)==B6_STALE);
    assert(api.run(plan,7,0,1,0,scratch,grant.memory-1,&x,&a)==B6_LIMIT);
    assert(!api.revoke(plan) && run(0,1,0,&x,&a)==B6_STALE && !a.produced);
    finish();
    /* All misses have the same vote but two different logical costs. */
    row(0,1,7,1);
    const char *variable="rule variable(x: u8): i32 { if i32(x) == 7 { return 1 }\n"
                         "if i32(x) == 9 { return 2 }\nif i32(x) == 8 { return 2 }\nreturn 2 }";
    rules[0].source=(const uint8_t *)variable;
    rules[0].bytes=strlen(variable);
    prepare(1);
    assert(!api.approve(image,&grant,&plan));
    compare(9,0,0);
    assert(!b.skipped && x.decision.tag==B6_NO_MATCH);
    uint64_t early=a.spent;
    compare(8,0,0);
    assert(!b.skipped && a.spent!=early);
    finish();
    row(0,1,8,1); row(1,2,5,0);
    const char *fail="rule fail_first(x: u8): i32 { if i32(x) == 7 { fail Blocked }\nreturn 2 }";
    rules[1].source=(const uint8_t *)fail;
    rules[1].bytes=strlen(fail);
    rules[2]=rules[1]; rules[2].id=3;
    row(3,4,8,0);
    prepare(4);
    assert(!api.approve(image,&grant,&plan));
    compare(7,0,B6_STOPPED);
    assert(b.skipped==1 && b.node==2 && b.completed==1 && b.stop.guest==B6_FAIL && !strcmp(b.failure,"Blocked"));
    finish();
}
int main(int argc,char **argv) {
    assert(!bc_get_tag_table_v1(1,sizeof api,&api));
    bench=argc==2 && !strcmp(argv[1],"--bench");
    if (bench) puts("rules,target_pct,hits,sequential_ns,indexed_ns,saving_pct,approval_us");
    else boundaries();
    unsigned sizes[]={1,8,64,256},pct[]={0,1,50,100};
    for (unsigned i=0;i<4;i++) for (unsigned j=0;j<4;j++) matrix(sizes[i],pct[j]);
    if (!bench) puts("PASS tag index, 4096 paired domain cases, budgets, conflict, failure and ceiling order");
}
