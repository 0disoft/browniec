#define _POSIX_C_SOURCE 200809L
#include "brownie_policy_v1.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static bp_api api;
static bp_spec spec;
static bp_fact facts[BP_MAX];
static bp_proof proof;
static bp_graph *graph;
static bp_grant grant;
static bp_plan *plan;
static bp_report report;
static bp_result result;
static void reset(void) {
    spec=(bp_spec){.size=sizeof spec,.abi=6,.target=1,.fuel_version=5};
    memset(facts,0,sizeof facts);
}
static void field(const char *name,unsigned type,uint64_t bits) {
    unsigned i=spec.field_count++;
    strcpy(facts[i].name,name);
    strcpy(spec.fields[i].name,name);
    facts[i].bits=bits;
    facts[i].type=spec.fields[i].type=type;
    spec.fields[i].min=type==BP_BOOL?0:(uint64_t)INT32_MIN;
    spec.fields[i].max=type==BP_BOOL?1:INT32_MAX;
}
static bp_node *node(unsigned id,const char *source,unsigned publish) {
    bp_node *n=&spec.nodes[spec.node_count++];
    n->source=(const uint8_t *)source;
    n->bytes=strlen(source); n->id=id; n->publish=publish; n->reason=id+100;
    n->contract=(bc6_contract){.size=sizeof(bc6_contract),.abi=6,.target=1,
        .fuel_version=5,.wire=B6_CELLS,.features=1};
    return n;
}
static void bind(bp_node *n,const char *arg,const char *name,unsigned from) {
    bp_edge *edge=&n->edges[n->count++];
    strcpy(edge->parameter,arg); strcpy(edge->field,name);
    edge->producer=from; n->contract.input_bytes+=8;
}
static void vote(unsigned id,const char *src,const char *name) {
    bp_node *n=node(id,src,0);
    n->contract.features=3; n->contract.decision=1;
    n->contract.allow_reason=id+10; n->contract.deny_reason=id+20;
    bind(n,"x",name,0);
}
static void prepare(unsigned details) {
    unsigned rc=api.compile(&spec,&graph,&proof);
    if (rc) fprintf(stderr,"compile error %u node %u arg %u\n",rc,proof.culprit,proof.argument);
    assert(!rc);
    grant=(bp_grant){.generation=7,.fuel=proof.fuel,.memory=proof.memory,
        .calls=16,.deadline_ms=5000,.details=details};
    memcpy(grant.digest,proof.digest,64);
    assert(!api.approve(graph,&grant,&plan));
}
typedef struct { bp_session *s; void *mem; } handle;
static handle acquire(bp_plan *target) {
    handle h={.mem=malloc(proof.memory)};
    assert(!api.open(target,facts,spec.field_count,h.mem,proof.memory,&h.s));
    return h;
}
static void close_handle(handle h) {
    api.close(h.s); free(h.mem);
}
static void finish(void) {
    api.drop_plan(plan); api.drop_graph(graph);
}
static unsigned execute(handle h,uint64_t slice,uint64_t cap) {
    memset(&result,0xa5,sizeof result);
    unsigned rc=api.step(h.s,slice,cap,&result,&report);
    assert(report.spent<=proof.fuel);
    if (rc) {
        assert(!report.produced);
        for (size_t i=0;i<sizeof result;i++) assert(((unsigned char *)&result)[i]==0xa5);
    } else assert(report.produced && report.completed==spec.node_count);
    return rc;
}
static unsigned run(void) {
    handle h=acquire(plan);
    unsigned rc=execute(h,UINT64_MAX,0);
    close_handle(h);
    return rc;
}

static void orders(void) {
    reset();
    field("subtotal",BP_I32,29999);
    bp_node *fee=node(30,"rule fee(total: i32): i32 { if total < 30000 { return 3000 }\nreturn 0 }",1);
    bind(fee,"total","subtotal",0);
    prepare(16);
    assert(!run() && result.values[0].bits==3000 && !result.decision.tag);
    facts[0].bits=30000;
    assert(!run() && result.values[0].bits==0 && result.count==1);
    finish();

    field("member",BP_BOOL,1); field("coupon",BP_I32,1000);
    bp_node *discount=node(10,"rule discount(n: i32, member: bool, amount: i32): i32 {\n"
        "if amount < 0 { fail InvalidCoupon }\nif member { return n - amount }\nreturn n }",0);
    bind(discount,"amount","coupon",0); bind(discount,"n","subtotal",0); bind(discount,"member","member",0);
    fee->publish=0;
    bind(node(50,"rule payment(n: i32, fee: i32): i32 { return n + fee }",1),"n","",10);
    bind(&spec.nodes[2],"fee","",30);
    fee->edges[0]=(bp_edge){.parameter="total",.producer=10};
    prepare(16);
    assert(!run() && result.count==1 && result.values[0].bits==32000);
    assert(report.trace[0].reason==110 && report.trace[1].reason==130);
    assert(report.completed==3 && report.trace[2].id==50);
    facts[1].bits=0;
    assert(!run() && result.values[0].bits==30000);
    facts[2].bits=UINT64_MAX;
    assert(run()==B6_STOPPED && report.guest==B6_FAIL && !strcmp(report.failure,"InvalidCoupon"));
    finish();
}
static void access_rules(void) {
    reset();
    field("owner",BP_BOOL,1); field("blocked",BP_BOOL,0);
    vote(1,"rule owner(x: bool): i32 { if x { return 1 }\nreturn 2 }","owner");
    vote(2,"rule blocked(x: bool): i32 { if x { return 0 }\nreturn 2 }","blocked");
}
static void access_cases(void) {
    access_rules(); prepare(16);
    assert(!run() && result.decision.tag==B6_ALLOW && result.winner==1 && report.matches==1);
    facts[1].bits=1;
    assert(!run() && result.decision.tag==B6_DENY && result.winner==2 && report.matches==2);
    bp_report first=report;
    bp_result first_result=result;
    bp_proof original=proof;
    finish();
    bp_node swap=spec.nodes[0]; spec.nodes[0]=spec.nodes[1]; spec.nodes[1]=swap;
    prepare(16);
    assert(!memcmp(original.digest,proof.digest,64));
    assert(!run() && !memcmp(&first,&report,sizeof first) && !memcmp(&first_result,&result,sizeof result));
    facts[0].bits=facts[1].bits=0;
    assert(!run() && result.decision.tag==B6_NO_MATCH && !result.winner && !result.decision.reason);
    finish();

    access_rules();
    vote(3,"rule also(x: bool): i32 { if x { return 0 }\nreturn 2 }","owner");
    facts[1].bits=1;
    prepare(0);
    assert(!run() && report.truncated && !report.details && report.matches==3);
    assert(result.decision.tag==B6_DENY && result.winner==2 && result.decision.reason==22);
    assert(report.match_tags[0]==B6_ALLOW && report.match_tags[1]==B6_DENY);
    finish();

    access_rules();
    field("divisor",BP_I32,0);
    bind(node(3,"rule guard(d: i32): i32 { return 1 / d }",0),"d","divisor",0);
    prepare(16);
    assert(run()==B6_STOPPED && report.guest==B6_TRAP && report.node==3);
    assert(report.known && report.spent && report.matches==1);
    bp_plan *brief;
    grant.deadline_ms=50;
    assert(!api.approve(graph,&grant,&brief));
    handle h=acquire(brief);
    assert(execute(h,proof.bounds[0],0)==BP_WAIT && report.matches==1);
    struct timespec delay={.tv_nsec=60000000};
    while (nanosleep(&delay,&delay)) {}
    assert(execute(h,UINT64_MAX,0)==B6_DEADLINE && report.known);
    close_handle(h); api.drop_plan(brief); finish();
}
static void validation(void) {
    access_rules();
    spec.nodes[1].id=1;
    assert(api.compile(&spec,&graph,&proof)==BP_DUPLICATE && proof.culprit==1);
    reset();
    bind(node(1,"rule one(v: i32): i32 {return v}",1),"v","",2);
    bind(node(2,"rule two(v: i32): i32 {return v}",0),"v","",1);
    assert(api.compile(&spec,&graph,&proof)==BP_CYCLE);
    spec.nodes[1]=*node(3,"rule flag(x: bool): bool { return x }",0);
    spec.node_count=2;
    spec.nodes[0].edges[0].producer=3;
    field("flag",BP_BOOL,1);
    bind(&spec.nodes[1],"x","flag",0);
    assert(api.compile(&spec,&graph,&proof)==BP_TYPE && proof.culprit==1);
    bind(&spec.nodes[1],"x","flag",0);
    assert(api.compile(&spec,&graph,&proof)==BP_DUPLICATE && proof.culprit==3);
    access_rules(); prepare(16);
    void *mem=malloc(proof.memory);
    bp_session *s;
    assert(api.open(plan,facts,1,mem,proof.memory,&s)==B6_INPUT);
    assert(api.open(plan,facts,3,mem,proof.memory,&s)==B6_INPUT);
    strcpy(facts[1].name,"other");
    assert(api.open(plan,facts,2,mem,proof.memory,&s)==B6_INPUT);
    strcpy(facts[1].name,"blocked");
    facts[0].type=BP_I32;
    assert(api.open(plan,facts,2,mem,proof.memory,&s)==B6_INPUT);
    free(mem);
    grant.safe_integer=1; grant.generation=UINT64_C(9007199254740993);
    bp_plan *bad;
    assert(api.approve(graph,&grant,&bad)==B6_DENIED);
    grant.safe_integer=0;
    assert(!api.approve(graph,&grant,&bad));
    api.drop_plan(bad);
    finish();
}
static void game(void) {
    reset();
    field("hp",BP_I32,10); field("hit",BP_I32,3);
    field("x",BP_I32,10); field("dx",BP_I32,3);
    bp_node *damage=node(10,"rule damage(hp: i32, hit: i32): i32 {return hp - hit}",1);
    bind(damage,"hp","hp",0); bind(damage,"hit","hit",0);
    bp_node *move=node(20,"rule move(x: i32, dx: i32): i32 {return x + dx}",1);
    bind(move,"x","x",0); bind(move,"dx","dx",0);
    prepare(16);
    handle h=acquire(plan);
    facts[2].bits=INT_MAX;
    assert(!execute(h,UINT64_MAX,0) && result.count==2);
    assert(result.values[0].bits==7 && result.values[1].bits==13);
    close_handle(h);
    facts[3].bits=1;
    assert(run()==B6_STOPPED && report.guest==B6_TRAP && report.node==20 && report.completed==1);
    assert(report.offset!=BC6_UNKNOWN);
    finish();
}
static void revisions(void) {
    reset();
    node(1,"rule first(): i32 {return 44}",0);
    bind(node(2,"rule stop(x: i32): i32 {fail Blocked}",1),"x","",1);
    prepare(16);
    bp_route *r;
    assert(!api.route(plan,&r));
    bp_plan *held;
    assert(!api.acquire(r,7,&held));
    handle a=acquire(held);
    assert(execute(a,UINT64_MAX,0)==B6_STOPPED && !strcmp(report.failure,"Blocked"));
    bp_plan *old=plan,*restored;
    bp_graph *original=graph;
    bp_grant back=grant; back.generation=9;
    assert(!api.approve(original,&back,&restored));
    spec.nodes[0].source=(const uint8_t *)"rule first(): i32 {return 38}";
    prepare(16); api.drop_plan(plan);
    grant.generation=8;
    assert(!api.approve(graph,&grant,&plan));
    handle b=acquire(plan);
    assert(execute(b,UINT64_MAX,0)==B6_STOPPED && !strcmp(report.failure,"Blocked"));
    bp_diff diff;
    assert(api.publish(r,7,plan,grant.digest)==BP_REVIEW);
    assert(!api.compare(r,a.s,b.s,&diff) && diff.different && diff.first_id==1);
    bp_plan *limited;
    grant.details=0;
    assert(!api.approve(graph,&grant,&limited));
    handle short_trace=acquire(limited);
    assert(execute(short_trace,UINT64_MAX,0)==B6_STOPPED && report.truncated);
    assert(api.compare(r,a.s,short_trace.s,&diff)==BP_REVIEW);
    assert(api.publish(r,7,plan,grant.digest)==BP_REVIEW);
    close_handle(short_trace); api.drop_plan(limited);
    assert(!api.compare(r,a.s,b.s,&diff) && diff.first_id==1);
    char wrong[64];
    memcpy(wrong,grant.digest,sizeof wrong);
    wrong[63]=wrong[63]=='0'?'1':'0';
    assert(api.publish(r,7,plan,wrong)==BP_REVIEW);

    /* Equal generation and digest do not transfer a review to another plan. */
    bp_plan *replacement,*active;
    grant.details=16;
    assert(!api.approve(graph,&grant,&replacement));
    assert(api.publish(r,7,replacement,grant.digest)==BP_REVIEW);
    handle shadow=acquire(replacement);
    assert(execute(shadow,UINT64_MAX,0)==B6_STOPPED && !strcmp(report.failure,"Blocked"));
    assert(!api.compare(r,a.s,shadow.s,&diff) && diff.first_id==1);
    assert(api.publish(r,7,plan,grant.digest)==BP_REVIEW);
    assert(!api.revoke(replacement));
    assert(api.publish(r,7,replacement,grant.digest)==B6_STALE);
    assert(!api.acquire(r,7,&active) && active==held);
    api.drop_plan(active);
    close_handle(shadow);
    api.drop_plan(replacement);

    assert(!api.compare(r,a.s,b.s,&diff) && diff.first_id==1);
    assert(api.publish(r,7,plan,NULL)==BP_REVIEW);
    assert(api.publish(r,6,plan,grant.digest)==B6_STALE);
    assert(!api.publish(r,7,plan,grant.digest));
    bp_plan *current;
    assert(api.acquire(r,7,&current)==B6_STALE);
    assert(!api.acquire(r,8,&current));
    handle h=acquire(held);
    assert(execute(h,UINT64_MAX,0)==B6_STOPPED && report.generation==7);
    close_handle(h);
    h=acquire(current);
    assert(execute(h,UINT64_MAX,0)==B6_STOPPED && report.generation==8);
    close_handle(h);
    h=acquire(restored);
    assert(execute(h,UINT64_MAX,0)==B6_STOPPED && report.generation==9);
    assert(!api.compare(r,b.s,h.s,&diff) && diff.first_id==1);
    assert(api.publish(r,8,old,back.digest)==B6_STALE);
    assert(!api.publish(r,8,restored,back.digest));
    api.drop_plan(current);
    assert(!api.acquire(r,9,&current));
    api.drop_plan(current); api.drop_route(r);
    close_handle(h); close_handle(a); close_handle(b);
    api.drop_plan(old); api.drop_plan(restored); api.drop_plan(held); api.drop_graph(original);
    finish();
}
static void budgets(void) {
    reset();
    node(1,"rule f(): i32 {return 1}",1);
    prepare(16);
    bp_plan *other;
    grant.fuel--; assert(api.approve(graph,&grant,&other)==B6_LIMIT); grant.fuel++;
    grant.memory--; assert(api.approve(graph,&grant,&other)==B6_LIMIT); grant.memory++;
    handle h=acquire(plan);
    assert(execute(h,4,0)==BP_WAIT && report.required==5 && !report.completed);
    assert(execute(h,5,0)==BP_WAIT && report.completed==1);
    assert(!execute(h,1,0) && result.values[0].bits==1 && report.spent==proof.fuel);
    close_handle(h);
    h=acquire(plan);
    assert(execute(h,UINT64_MAX,1)==B6_STOPPED && report.guest==B6_TRAP && report.error==8);
    close_handle(h);
    h=acquire(plan);
    assert(execute(h,5,0)==BP_WAIT && report.completed==1);
    assert(!api.revoke(plan));
    assert(execute(h,1,0)==B6_STALE);
    close_handle(h); finish();
    reset();
    field("n",BP_INDEX,2);
    spec.fields[0].min=0; spec.fields[0].max=UINT64_MAX;
    bind(node(1,"rule f(n: index): index { for i in 0..n {}\nreturn n }",1),"n","n",0);
    assert(api.compile(&spec,&graph,&proof)==B6_UNPROVEN);
}
int main(void) {
    assert(!bc_get_policy_v1(1,sizeof api,&api));
    orders(); access_cases(); validation(); game(); revisions(); budgets();
    puts("PASS policy R01-R08 and S01-S20");
}
