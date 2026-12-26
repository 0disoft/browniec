#include "brownie_policy_v1.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bp_api api;
static bp_frame_api frame;
static bp_plan *plan;
static bp_proof proof;
static bp_session *s;
static void *memory;
static bp_report report;
static bc6_event event;
static bp_result out;
static bp_fact host={"d",BP_I32,1};
static const uint8_t packet[]={0,9,2,1,1,0x34,0x12,1,17,1,42};

static void start(void) {
    assert(!api.open(plan,&host,1,memory,proof.memory,&s));
    out.winner=999;
}
static unsigned feed(unsigned gen,const uint8_t *bytes,size_t n,int final,int ready) {
    unsigned rc=frame.step(s,gen,bytes,n,final,ready?&out:NULL,&event,&report);
    assert(report.spent<=proof.fuel && event.fuel_used==report.spent);
    assert(report.produced==event.produced);
    if (!event.produced) {
        assert(!report.matches && !report.details && out.winner==999);
    }
    return rc;
}

int main(void) {
    assert(!bc_get_policy_v1(1,sizeof api,&api));
    assert(!bc_get_frame_policy_v1(1,sizeof frame,&frame));
    const char *vote="rule seq(x: bool): i32 { if x { return 1 }\nreturn 0 }";
    const char *guard="rule guard(d: i32): i32 { return 1 / d }";
    bp_spec spec={.size=sizeof spec,.abi=6,.target=1,.fuel_version=5,.field_count=4,.node_count=2,
        .fields={{"present",BP_BOOL,0,1},{"d",BP_I32,0,1},{"seq",BP_U16,4660,4660},{"byte",BP_U8,42,42}}};
    spec.nodes[0]=(bp_node){.id=1,.source=(const uint8_t *)vote,.bytes=strlen(vote),.count=1,
        .edges={{"x","present",0}},.contract={.size=sizeof(bc6_contract),.abi=6,.target=1,
        .fuel_version=5,.wire=B6_CELLS,.features=3,.input_bytes=8,.decision=1,.allow_reason=1,.deny_reason=2}};
    spec.nodes[1]=(bp_node){.id=2,.source=(const uint8_t *)guard,.bytes=strlen(guard),.count=1,
        .edges={{"d","d",0}},.contract={.size=sizeof(bc6_contract),.abi=6,.target=1,
        .fuel_version=5,.wire=B6_CELLS,.features=1,.input_bytes=8}};
    bc6_packet limits={2,3,6,14};
    uint32_t slots[]={BP_KIND,BP_HOST,BP_SEQUENCE,BP_ITEM_BASE+2};
    bp_graph *graph;
    assert(frame.compile(&spec,&limits,slots,4,&graph,&proof)==BP_TYPE);
    slots[0]=BP_HAS_SEQUENCE;
    assert(!frame.compile(&spec,&limits,slots,4,&graph,&proof));
    bp_grant a={.generation=7,.fuel=proof.fuel,.memory=proof.memory,.deadline_ms=5000,.calls=5,.details=2};
    memcpy(a.digest,proof.digest,64);
    bp_graph *other;
    bp_proof p;
    slots[2]=BP_STATUS;
    assert(!frame.compile(&spec,&limits,slots,4,&other,&p));
    assert(api.approve(other,&a,&plan)==B6_DENIED);
    api.drop_graph(other);
    assert(!api.compile(&spec,&other,&p));
    assert(api.approve(other,&a,&plan)==B6_DENIED && proof.fuel==p.fuel+16);
    api.drop_graph(other);
    a.fuel--;
    assert(api.approve(graph,&a,&plan)==B6_LIMIT);
    a.fuel++; a.memory--;
    assert(api.approve(graph,&a,&plan)==B6_LIMIT);
    a.memory++;
    assert(!api.approve(graph,&a,&plan));
    api.drop_graph(graph);
    memory=malloc(proof.memory);
    bp_fact spoof={"present",BP_BOOL,1};
    assert(api.open(plan,&spoof,1,memory,proof.memory,&s)==B6_INPUT);
    uint64_t cost=0;
    for (size_t i=0;i<sizeof packet;i++) {
        start();
        assert(api.step(s,proof.fuel,0,&out,&report)==B6_ARGUMENT);
        assert(!feed(7,packet,i,0,1) && event.progress==B6_NEED_INPUT && !report.completed);
        assert(!feed(7,packet+i,sizeof packet-i,1,0) && event.progress==B6_NEED_OUTPUT);
        assert(report.completed==2 && event.consumed==sizeof packet-i);
        uint64_t spent=report.spent;
        assert(!feed(7,NULL,0,1,0) && report.spent==spent && !event.consumed);
        assert(!feed(7,NULL,0,1,1) && report.spent==spent+1 && event.produced==1);
        assert(out.winner==1 && out.decision.tag==B6_ALLOW && report.matches==1);
        if (i) assert(report.spent==cost);
        cost=report.spent;
        out.winner=999;
        assert(feed(7,NULL,0,1,1)==B6_STOPPED);
        api.close(s);
        start();
        assert(feed(7,packet,i,1,1)==B6_INPUT && event.error==B6_TRUNCATED && !report.completed);
        api.close(s);
    }
    /* Input waits and output retries share the same five-call allowance. */
    for (int ready=0;ready<=1;ready++) {
        start();
        assert(!feed(7,packet,1,0,1) && event.progress==B6_NEED_INPUT && event.consumed==1);
        assert(!feed(7,NULL,0,0,1) && event.progress==B6_NEED_INPUT && !event.consumed);
        assert(!feed(7,packet+1,sizeof packet-1,1,0) && event.progress==B6_NEED_OUTPUT);
        assert(report.completed==2 && report.spent+1==cost);
        assert(!feed(7,NULL,0,1,0) && event.progress==B6_NEED_OUTPUT && report.spent+1==cost);
        assert(!feed(7,NULL,0,1,ready));
        if (ready) {
            assert(event.progress==B6_COMPLETE && event.final && event.produced==1);
            assert(report.spent==cost && out.winner==1 && out.decision.tag==B6_ALLOW);
            out.winner=999;
        } else {
            assert(event.progress==B6_NEED_OUTPUT && !event.final && report.spent+1==cost);
            memset(&out,0xa5,sizeof out);
            out.winner=999;
            unsigned char before[sizeof out];
            memcpy(before,&out,sizeof out);
            assert(feed(7,NULL,0,1,1)==B6_LIMIT && event.progress==B6_HALTED && event.final);
            assert(!event.produced && !event.consumed && report.completed==2 && report.spent+1==cost);
            assert(!memcmp(before,&out,sizeof out));
        }
        assert(feed(7,NULL,0,1,1)==B6_STOPPED && event.final && !event.produced);
        assert(report.spent==cost-(ready?0:1));
        api.close(s);
    }
    uint8_t bad[sizeof packet];
    memcpy(bad,packet,sizeof packet);
    bad[9]=2;
    start();
    assert(feed(7,bad,sizeof bad,1,1)==B6_INPUT && event.error==B6_PARENT_END && !report.completed);
    api.close(s);
    bad[9]=1; bad[10]=41;
    start();
    assert(feed(7,bad,sizeof bad,1,1)==B6_INPUT && !report.completed);
    assert(event.error==B6_SLOT_RANGE && event.field_index==9 && event.absolute_offset==BC6_UNKNOWN);
    api.close(s);
    start();
    assert(feed(7,(uint8_t[]){0,3,1,1,0},5,1,1)==B6_INPUT && !report.completed);
    assert(event.error==B6_MISSING_SLOT && event.field_index==4 && event.absolute_offset==BC6_UNKNOWN);
    api.close(s);
    host.bits=0;
    start();
    host.bits=1;
    assert(feed(7,packet,sizeof packet,1,1)==B6_STOPPED && report.node==2 && report.completed==1);
    assert(report.guest==B6_TRAP);
    api.close(s);
    start();
    assert(!feed(7,packet,5,0,1));
    assert(feed(8,packet+5,sizeof packet-5,1,1)==B6_STALE && !report.completed);
    api.close(s);
    for (int revoke=0;revoke<=1;revoke++) {
        start();
        assert(!feed(7,packet,sizeof packet,1,0));
        if (revoke) assert(!api.revoke(plan));
        assert(feed(revoke?7:8,NULL,0,1,1)==B6_STALE);
        api.close(s);
    }
    free(memory);
    api.drop_plan(plan);

    /* The schema admits both flags, but the vote only accepts false. */
    slots[2]=BP_SEQUENCE;
    spec.nodes[0].contract.range_count=1;
    spec.nodes[0].contract.ranges[0]=(bc6_range){0,0,0};
    spec.nodes[1].contract.range_count=1;
    spec.nodes[1].contract.ranges[0]=(bc6_range){0,1,1};
    assert(!frame.compile(&spec,&limits,slots,4,&graph,&proof));
    memcpy(a.digest,proof.digest,64);
    a.fuel=proof.fuel;
    a.memory=proof.memory;
    assert(!api.approve(graph,&a,&plan));
    api.drop_graph(graph);
    memory=malloc(proof.memory);
    host.bits=0;
    assert(api.open(plan,&host,1,memory,proof.memory,&s)==B6_INPUT);
    host.bits=1;
    start();
    assert(feed(7,packet,sizeof packet,1,1)==B6_INPUT && !report.completed);

    assert(event.progress==B6_HALTED && event.guest==B6_INVALID && !event.produced);
    assert(event.error==B6_SLOT_RANGE && event.field_index==3);
    assert(event.relative_offset==BC6_UNKNOWN && event.absolute_offset==BC6_UNKNOWN);
    assert(event.required==BC6_UNKNOWN && event.available==BC6_UNKNOWN);
    api.close(s);
    free(memory);
    api.drop_plan(plan);
    puts("PASS combined packet policy, splits, budgets, traps, deferred publication and revocation");
}
