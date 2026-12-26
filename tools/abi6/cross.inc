#include "brownie_cross_v1.h"
#include "access_source.h"
#ifdef BC5_REFERENCE
#define CROSS_TARGET BX_REFERENCE
#else
#define CROSS_TARGET BX_NATIVE
#endif
struct bx_plan { bp_plan *policy; uint64_t workspace[]; };

static uint32_t cross_compile(bp_graph **graph,bx_proof *out) {
    bp_spec spec={.size=sizeof spec,.abi=6,.target=BC6_LINUX_AMD64,.fuel_version=5,
        .field_count=2,.node_count=2,.fields={{"sequenced",BP_BOOL,0,1},{"suspended",BP_BOOL,0,1}}};
    for (unsigned i=0;i<2;i++) {
        bp_node *n=spec.nodes+i;
        n->id=access_rules[i].id;
        n->source=access_rules[i].source;
        n->bytes=access_rules[i].bytes;
        n->count=1;
        strcpy(n->edges[0].parameter,"x");
        strcpy(n->edges[0].field,spec.fields[i].name);
        n->contract=(bc6_contract){.size=sizeof(bc6_contract),.abi=6,.fuel_version=5,.target=1,
            .features=3,.wire=B6_CELLS,.input_bytes=8,.decision=1,
            .allow_reason=access_rules[i].allow,.deny_reason=access_rules[i].deny};
    }
    const uint32_t slots[]={BP_HAS_SEQUENCE,BP_HOST};
    const bc6_packet packet={2,3,6,14};
    bp_proof q;
    uint32_t rc=frame_compile(&spec,&packet,slots,2,graph,&q);
    if (rc) return rc;
    *out=(bx_proof){.target=CROSS_TARGET,.features=BX_PACKET_ACCESS,
                    .fuel=q.fuel,.memory=q.memory+sizeof(bx_plan)};
    memcpy(out->digest,q.digest,64);
    return B6_OK;
}
static uint32_t cross_inspect(uint64_t features,bx_proof *out) {
    if (!out) return B6_ARGUMENT;
    if (features!=BX_PACKET_ACCESS) return B6_UNSUPPORTED;
    bp_graph *g=NULL;
    uint32_t rc=cross_compile(&g,out);
    graph_drop(g);
    return rc;
}
static uint32_t cross_approve(const bx_grant *a,bx_plan **out) {
    if (!a || !out) return B6_ARGUMENT;
    *out=NULL;
    if (a->proof.features!=BX_PACKET_ACCESS || a->proof.target!=CROSS_TARGET) return B6_UNSUPPORTED;
    bp_graph *g=NULL;
    bx_proof q;
    uint32_t rc=cross_compile(&g,&q);
    if (rc) return rc;
    if (memcmp(q.digest,a->proof.digest,64)) rc=B6_DENIED;
    else if (a->proof.fuel!=q.fuel || a->proof.memory!=q.memory) rc=B6_LIMIT;
    if (rc) { graph_drop(g); return rc; }
    bx_plan *p=calloc(1,q.memory);
    if (!p) { graph_drop(g); return B6_LIMIT; }
    bp_grant grant={.generation=a->generation,.deadline_ms=a->deadline_ms,.calls=1,
        .details=2,.fuel=q.fuel,.memory=g->proof.memory};
    memcpy(grant.digest,q.digest,64);
    rc=policy_approve(g,&grant,&p->policy);
    graph_drop(g);
    if (rc) { free(p); return rc; }
    *out=p;
    return B6_OK;
}
static uint32_t cross_run(bx_plan *p,uint64_t generation,const uint8_t *data,size_t n,
                          uint32_t suspended,uint32_t cancelled,bx_event *out) {
    if (!p || !out || (!data && n)) return B6_ARGUMENT;
    bp_plan *policy=p->policy;
    *out=(bx_event){.generation=policy->grant.generation,.field=BC6_UNKNOWN};
    if (generation!=out->generation || policy->revoked) out->status=B6_STALE;
    else if (cancelled>1 || suspended>1 || n>32 ||
             (n>=2 && n>2u+((unsigned)data[0]<<8)+data[1])) out->status=B6_INPUT;
    else if (cancelled) out->status=B6_CANCELLED;
    else {
        bp_fact fact={"suspended",BP_BOOL,suspended};
        bp_session *session;
        uint32_t rc=policy_open(policy,&fact,1,p->workspace,policy->graph->proof.memory,&session);
        if (rc) { out->status=rc; return rc; }
        bp_result result={0};
        bc6_event frame={0};
        bp_report r={0};
        rc=frame_step(session,generation,data,n,1,&result,&frame,&r);
        policy_close(session);
        out->status=rc;
        out->error=frame.error;
        out->field=frame.field_index;
        out->offset=frame.absolute_offset;
        out->consumed=frame.consumed;
        out->spent=r.spent;
        out->completed=r.completed;
        if (!rc && r.produced) {
            out->produced=1;
            out->tag=result.decision.tag;
            out->winner=result.winner;
            out->reason=result.decision.reason;
            out->first_tag=r.trace[0].tag;
            out->first_fuel=r.trace[0].fuel;
            out->second_tag=r.trace[1].tag;
            out->second_fuel=r.trace[1].fuel;
        }
    }
    return out->status;
}
static uint32_t cross_revoke(bx_plan *p) {
    return p?policy_revoke(p->policy):B6_ARGUMENT;
}
static void cross_drop(bx_plan *p) {
    if (p) { policy_drop(p->policy); free(p); }
}
#ifdef BC5_REFERENCE
/* The retained scalar reference uses process-local clock and execution
   guards. Serialize independent callers as well as per-plan owners. */
static pthread_mutex_t reference_gate=PTHREAD_MUTEX_INITIALIZER;
static uint32_t ref_inspect(uint64_t features,bx_proof *out) {
    pthread_mutex_lock(&reference_gate);
    uint32_t rc=cross_inspect(features,out);
    pthread_mutex_unlock(&reference_gate);
    return rc;
}
static uint32_t ref_approve(const bx_grant *g,bx_plan **out) {
    pthread_mutex_lock(&reference_gate);
    uint32_t rc=cross_approve(g,out);
    pthread_mutex_unlock(&reference_gate);
    return rc;
}
static uint32_t ref_run(bx_plan *p,uint64_t generation,const uint8_t *data,size_t n,
                        uint32_t suspended,uint32_t cancelled,bx_event *out) {
    pthread_mutex_lock(&reference_gate);
    uint32_t rc=cross_run(p,generation,data,n,suspended,cancelled,out);
    pthread_mutex_unlock(&reference_gate);
    return rc;
}
#endif
uint32_t bc_get_cross_v1(uint32_t version,size_t capacity,bx_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
#ifdef BC5_REFERENCE
    *out=(bx_api){1,sizeof *out,ref_inspect,ref_approve,ref_run,cross_revoke,cross_drop};
#else
    *out=(bx_api){1,sizeof *out,cross_inspect,cross_approve,cross_run,cross_revoke,cross_drop};
#endif
    return B6_OK;
}
