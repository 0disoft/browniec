#include "brownie_policy_v1.h"

extern int64_t fairy_bc6_policy_wins(int64_t,int64_t,int64_t,int64_t);

/* Edges are canonicalized into field or earlier-node slots. The fixed
   key contains neither pointers nor bytes from caller padding. */
typedef struct {
    uint32_t id, publish, reason, args[BP_ARGS];
    char digest[64];
} policy_key;
typedef struct {
    uint32_t version,abi,target,fuel_version,fields,nodes;
    bp_field schema[BP_MAX];
    policy_key order[BP_MAX];
} policy_identity;
typedef struct {
    bc6_packet limits;
    uint32_t sources[BP_MAX];
} frame_binding;
struct bp_graph {
    frame_binding frame;
    _Atomic size_t refs;
    policy_identity key;
    bp_proof proof;
    bc6_image *images[BP_MAX];
    int access;
};
struct bp_plan {
    _Atomic size_t refs;
    bp_graph *graph;
    bp_grant grant;
    bc6_plan *nodes[BP_MAX];
    pthread_mutex_t gate;
    int revoked;
};
struct bp_session {
    bp_plan *plan;
    uint64_t deadline,calls;
    _Atomic int busy;
    unsigned done,status;
    uint64_t facts[BP_MAX],values[BP_MAX];
    bp_report report;
    bp_result staged;
    uint64_t scratch[];
};
struct bp_route { bp_plan *active,*candidate; };

static int policy_name(const char *s) {
    return *s && memchr(s,0,65)!=NULL;
}
static void graph_drop(bp_graph *g) {
    if (!g || atomic_fetch_sub(&g->refs,1)!=1) return;
    for (unsigned i=0;i<g->key.nodes;i++) release_image(g->images[i]);
    free(g);
}
static int policy_digest(const void *key,size_t size,bp_proof *proof) {
    unsigned char hash[32];
    if (!SHA256(key,size,hash)) return 0;
    const char *hex="0123456789abcdef";
    for (unsigned i=0;i<32;i++) {
        proof->digest[2*i]=hex[hash[i]>>4];
        proof->digest[2*i+1]=hex[hash[i]&15];
    }
    return 1;
}
static uint32_t graph_compile(const bp_spec *spec,bp_graph **out,bp_proof *proof) {
    if (!spec || !proof || !out || spec->size!=sizeof *spec) return B6_ARGUMENT;
    *out=NULL;
    *proof=(bp_proof){0};
    if (spec->abi!=6 || spec->target!=BC6_LINUX_AMD64 || spec->fuel_version!=5)
        return B6_UNSUPPORTED;
    unsigned nf=spec->field_count,nn=spec->node_count;
    if (nf>BP_MAX || !nn || nn>BP_MAX) return B6_LIMIT;
    bp_graph *g=calloc(1,sizeof *g);
    if (!g) return B6_LIMIT;
    atomic_init(&g->refs,1);
    policy_identity *key=&g->key;
    key->version=1; key->abi=6; key->target=spec->target; key->fuel_version=5;
    key->fields=nf; key->nodes=nn;
    uint32_t rc=B6_ARGUMENT;
    for (unsigned i=0;i<nf;i++) {
        const bp_field *f=spec->fields+i;
        proof->argument=i;
        if (!policy_name(f->name) || f->type>BC5_INDEX ||
            !canonical_cell(f->type,f->min) || !canonical_cell(f->type,f->max) ||
            ordered(f->type,f->min)>ordered(f->type,f->max)) goto fail;
        for (unsigned j=0;j<i;j++) {
            if (!strcmp(f->name,key->schema[j].name)) {
                rc=BP_DUPLICATE;
                goto fail;
            }
        }
        bp_field *d=key->schema+i;
        strcpy(d->name,f->name);
        d->type=f->type; d->min=f->min; d->max=f->max;
    }
    uint32_t deps[BP_MAX]={0},slots[BP_MAX]={0},done=0;
    for (unsigned i=0;i<nn;i++) {
        const bp_node *node=spec->nodes+i;
        proof->culprit=node->id;
        if (!node->id || node->count>BP_ARGS || node->publish>1 ||
            node->contract.wire!=B6_CELLS || node->contract.size!=sizeof(bc6_contract) ||
            (node->contract.decision && node->publish)) goto fail;
        for (unsigned j=0;j<i;j++) {
            if (node->id==spec->nodes[j].id) {
                rc=BP_DUPLICATE;
                goto fail;
            }
        }
        for (unsigned a=0;a<node->count;a++) {
            const bp_edge *edge=node->edges+a;
            proof->argument=a;
            if (!policy_name(edge->parameter) || (!!edge->producer==!!edge->field[0]) ||
                (!edge->producer && !policy_name(edge->field))) {
                rc=BP_BINDING;
                goto fail;
            }
            for (unsigned b=0;b<a;b++) {
                if (!strcmp(edge->parameter,node->edges[b].parameter)) {
                    rc=BP_DUPLICATE;
                    goto fail;
                }
            }
            if (!edge->producer) continue;
            unsigned j=0;
            while (j<nn && spec->nodes[j].id!=edge->producer) j++;
            if (j==nn) {
                rc=BP_BINDING;
                goto fail;
            }
            deps[i]|=1u<<j;
        }
    }
    /* One charge per fact, one per completed node for trace and reduction,
       and one final publication. Individual proofs include diagnostics. */
    proof->fuel=nf+1;
    proof->count=nn;
    size_t workspace=0;
    unsigned outputs=0;
    for (unsigned i=0;i<nn;i++) {
        unsigned pick=nn;
        for (unsigned j=0;j<nn;j++) {
            if (done&(1u<<j) || (deps[j]&~done)) continue;
            if (pick==nn || spec->nodes[j].id<spec->nodes[pick].id) pick=j;
        }
        if (pick==nn) {
            for (unsigned j=0;j<nn;j++) {
                if (!(done&(1u<<j))) {
                    proof->culprit=spec->nodes[j].id;
                    break;
                }
            }
            rc=BP_CYCLE;
            goto fail;
        }
        const bp_node *node=spec->nodes+pick;
        proof->culprit=node->id;
        rc=compile6(node->source,node->bytes,&node->contract,&g->images[i]);
        if (rc) goto fail;
        bc6_image *im=g->images[i];
        bc5_descriptor *desc=&im->engine->desc;
        policy_key *k=key->order+i;
        k->id=node->id; k->publish=node->publish; k->reason=node->reason;
        memcpy(k->digest,im->proof.digest,64);
        if (node->count!=desc->count) {
            rc=BP_BINDING;
            goto fail;
        }
        for (unsigned a=0;a<node->count;a++) {
            unsigned b=0;
            proof->argument=a;
            while (b<node->count && strcmp(node->edges[b].parameter,desc->fields[a].name)) b++;
            if (b==node->count) {
                rc=BP_BINDING;
                goto fail;
            }
            const bp_edge *edge=node->edges+b;
            unsigned type;
            if (edge->producer) {
                unsigned j=0;
                while (spec->nodes[j].id!=edge->producer) j++;
                unsigned from=slots[j];
                if (g->images[from]->contract.decision) {
                    rc=BP_TYPE;
                    goto fail;
                }
                type=g->images[from]->proof.output;
                k->args[a]=BP_MAX+from;
            } else {
                unsigned j=0;
                while (j<nf && strcmp(edge->field,key->schema[j].name)) j++;
                if (j==nf) {
                    rc=BP_BINDING;
                    goto fail;
                }
                type=key->schema[j].type;
                k->args[a]=j;
            }
            if (type!=desc->fields[a].type) {
                rc=BP_TYPE;
                goto fail;
            }
        }
        slots[pick]=i;
        done|=1u<<pick;
        proof->order[i]=node->id;
        proof->bounds[i]=im->proof.frame_fuel;
        if (proof->fuel>=UINT64_MAX-proof->bounds[i]) {
            rc=B6_LIMIT;
            goto fail;
        }
        proof->fuel+=proof->bounds[i]+1;
        if (workspace<im->proof.session_bytes) workspace=im->proof.session_bytes;
        g->access|=im->contract.decision;
        outputs+=node->publish;
    }
    if ((!outputs && !g->access) || (outputs && g->access)) {
        rc=BP_BINDING;
        goto fail;
    }
    if (workspace>SIZE_MAX-sizeof(bp_session)) {
        rc=B6_LIMIT;
        goto fail;
    }
    proof->memory=sizeof(bp_session)+workspace;
    if (!policy_digest(key,sizeof *key,proof)) {
        rc=B6_LIMIT;
        goto fail;
    }
    proof->culprit=proof->argument=0;
    g->proof=*proof;
    *out=g;
    return B6_OK;
fail:
    graph_drop(g);
    return rc;
}

static void policy_drop(bp_plan *p) {
    if (!p || atomic_fetch_sub(&p->refs,1)!=1) return;
    for (unsigned i=0;i<p->graph->key.nodes;i++) release_plan(p->nodes[i]);
    graph_drop(p->graph);
    pthread_mutex_destroy(&p->gate);
    free(p);
}
static uint32_t approve_policy_rule(bc6_image *image,uint64_t generation,uint64_t deadline_ms,
                                    bc6_plan **out) {
    const bc6_proof *proof=&image->proof;
    bc6_approval inner={.size=sizeof inner,.abi=BC6_ABI,.generation=generation,
        .frame_fuel=proof->frame_fuel,.total_fuel=proof->frame_fuel,.memory=proof->session_bytes,
        .frames=1,.feeds=1,.deadline_ms=deadline_ms};
    memcpy(inner.digest,proof->digest,sizeof inner.digest);
    return approve6(image,&inner,out);
}
static uint32_t policy_approve(bp_graph *g,const bp_grant *grant,bp_plan **out) {
    if (!g || !out || !grant) return B6_ARGUMENT;
    *out=NULL;
    bp_grant a=*grant;
    if (!a.generation || a.safe_integer>1 || (a.safe_integer && a.generation>BP_SAFE_GENERATION) ||
        memcmp(a.digest,g->proof.digest,64)) return B6_DENIED;
    if (a.fuel<g->proof.fuel || a.memory<g->proof.memory || !a.deadline_ms ||
        a.deadline_ms>BC5_MS_MAX || !a.calls || a.details>BP_MAX) return B6_LIMIT;
    bp_plan *p=calloc(1,sizeof *p);
    if (!p) return B6_LIMIT;
    if (pthread_mutex_init(&p->gate,NULL)) { free(p); return B6_LIMIT; }
    atomic_init(&p->refs,1);
    atomic_fetch_add(&g->refs,1);
    p->graph=g;
    p->grant=a;
    for (unsigned i=0;i<g->key.nodes;i++) {
        uint32_t rc=approve_policy_rule(g->images[i],a.generation,a.deadline_ms,&p->nodes[i]);
        if (rc) { policy_drop(p); return rc; }
    }
    *out=p;
    return B6_OK;
}
static uint32_t binding_error(bc6_event *e,unsigned slot,unsigned error);
static uint32_t direct_ranges(const bp_session *s,const bp_graph *g,bc6_event *packet) {
    /* Reject direct fact range violations before the first guest starts. */
    for (unsigned i=0;i<g->key.nodes;i++) {
        const bc6_contract *c=&g->images[i]->contract;
        for (unsigned j=0;j<c->range_count;j++) {
            bc6_range bound=c->ranges[j];
            unsigned slot=g->key.order[i].args[bound.field];
            if (slot<BP_MAX && !!g->frame.sources[slot]==(packet!=NULL) &&
                 s->facts[slot]-bound.minimum>bound.maximum-bound.minimum)
                return packet?binding_error(packet,g->frame.sources[slot],B6_SLOT_RANGE):B6_INPUT;
        }
    }
    return B6_OK;
}
#include "combined.inc"

static uint32_t policy_open(bp_plan *p,const bp_fact *facts,size_t count,void *memory,
                            size_t bytes,bp_session **out) {
    if (!p || !out || !memory || (uintptr_t)memory%8 || (!facts && count)) return B6_ARGUMENT;
    *out=NULL;
    bp_graph *g=p->graph;
    if (bytes<g->proof.memory) return B6_LIMIT;
    unsigned hosts=0;
    for (unsigned i=0;i<g->key.fields;i++) hosts+=!g->frame.sources[i];
    if (count!=hosts) return B6_INPUT;
    bp_session *s=memory;
    memset(s,0,sizeof *s);
    uint32_t seen=0;
    for (unsigned i=0;i<count;i++) {
        const bp_fact *f=facts+i;
        if (!policy_name(f->name)) return B6_INPUT;
        unsigned j=0;
        while (j<g->key.fields && strcmp(g->key.schema[j].name,f->name)) j++;
        if (j==g->key.fields || g->frame.sources[j] || (seen&(1u<<j))) return B6_INPUT;
        const bp_field *field=g->key.schema+j;
        if (field->type!=f->type || !canonical_cell(field->type,f->bits) ||
            f->bits-field->min>field->max-field->min) return B6_INPUT;
        s->facts[j]=f->bits;
        seen|=1u<<j;
    }
    if (direct_ranges(s,g,NULL)) return B6_INPUT;
    if (g->frame.limits.depth) memset(s->scratch,0,sizeof(bc6_session)+PACKET_V42_BYTES);
    pthread_mutex_lock(&p->gate);
    if (p->revoked) { pthread_mutex_unlock(&p->gate); return B6_STALE; }
    atomic_fetch_add(&p->refs,1);
    s->plan=p;
    atomic_init(&s->busy,0);
    s->deadline=deadline_after(p->grant.deadline_ms);
    s->report=(bp_report){.generation=p->grant.generation,.known=1,.spent=g->key.fields+g->key.nodes,.offset=BC6_UNKNOWN};
    if (g->access) s->staged.decision.tag=B6_NO_MATCH;
    *out=s;
    pthread_mutex_unlock(&p->gate);
    return B6_OK;
}
static uint32_t policy_revoke(bp_plan *p) {
    if (!p) return B6_ARGUMENT;
    pthread_mutex_lock(&p->gate);
    p->revoked=1;
    pthread_mutex_unlock(&p->gate);
    return B6_OK;
}
static void policy_close(bp_session *s) {
    if (s) {
        bp_plan *p=s->plan;
        memset(s,0,p->graph->proof.memory);
        policy_drop(p);
    }
}
static void node_cells(const bp_session *s,unsigned i,uint64_t cells[BP_ARGS]) {
    const policy_key *key=s->plan->graph->key.order+i;
    const bc6_proof *proof=&s->plan->graph->images[i]->proof;
    for (unsigned j=0;j<proof->count;j++) {
        unsigned from=key->args[j];
        cells[j]=from<BP_MAX?s->facts[from]:s->values[from-BP_MAX];
    }
}
static uint32_t run_policy_cells(bc6_plan *node,void *scratch,uint64_t deadline,
                              const uint64_t *cells,uint64_t ceiling,bc6_event *event,
                              bc6_output *result,uint64_t *fuel) {
    /* The policy or table retains this private node for the entire call.
       Its exclusive workspace cannot escape, and run_row checks the shared
       deadline and generation before and after VM execution. */
    bc6_session *unit=scratch;
    const bc6_proof *proof=&node->image->proof;
    memset(unit,0,sizeof *unit);
    unit->plan=node;
    unit->deadline=deadline;
    uint32_t rc=receive(unit,(const uint8_t *)cells,proof->count*8,1,event,ceiling);
    *result=unit->staged;
    *fuel=unit->used+(!rc);
    memset(unit,0,proof->session_bytes);
    return rc;
}
static uint32_t evaluate_node(bp_session *s,unsigned i,uint64_t ceiling) {
    bp_plan *p=s->plan;
    const policy_key *key=p->graph->key.order+i;
    bc6_plan *node=p->nodes[i];
    bc6_proof *proof=&node->image->proof;
    uint64_t cells[BP_ARGS];
    node_cells(s,i,cells);
    bc6_event event={.source_offset=BC6_UNKNOWN,.fuel_known=1};
    bc6_output result={0};
    uint64_t fuel=0;
    uint32_t rc=run_policy_cells(node,s->scratch,s->deadline,cells,ceiling,&event,&result,&fuel);
    bp_report *r=&s->report;
    if (!event.fuel_known || fuel>proof->frame_fuel) {
        r->known=0;
        return rc?rc:B6_LIMIT;
    }
    r->spent+=fuel;
    if (r->details<p->grant.details) {
        r->trace[r->details++]=(bp_trace){key->id,result.tag,
            result.tag==B6_VALUE?key->reason:result.reason,rc?event.guest:B6_RETURN,
            event.error,fuel,event.source_offset};
    } else r->truncated=1;
    if (rc) {
        r->guest=event.guest;
        r->error=event.error;
        r->offset=event.source_offset;
        memcpy(r->failure,event.reason,sizeof r->failure);
        return rc;
    }
    bp_result *proposal=&s->staged;
    if (result.tag==B6_VALUE) {
        s->values[i]=result.bits;
        if (key->publish)
            proposal->values[proposal->count++]=(bp_value){key->id,proof->output,result.bits};
    } else if (result.tag!=B6_NO_MATCH) {
        r->match_ids[r->matches]=key->id;
        r->match_tags[r->matches]=result.tag;
        r->match_reasons[r->matches++]=result.reason;
        if (fairy_bc6_policy_wins(proposal->decision.tag,proposal->winner,result.tag,key->id)) {
            proposal->decision=result;
            proposal->winner=key->id;
        }
    }
    r->completed++;
    return B6_OK;
}
static void copy_report(bp_report *out,const bp_report *r,int hide_votes) {
    *out=*r;
    if (hide_votes) {
        out->matches=out->details=0;
        memset(out->match_ids,0,sizeof out->match_ids);
        memset(out->match_tags,0,sizeof out->match_tags);
        memset(out->match_reasons,0,sizeof out->match_reasons);
        memset(out->trace,0,sizeof out->trace);
    }
}
static uint32_t step_common(bp_session *s,uint64_t slice,uint64_t ceiling,
                            bp_result *out,bp_report *report,uint64_t generation,
                            const uint8_t *input,size_t n,unsigned final,bc6_event *frame) {
    if (!s || !report || (!frame && !out) ||
        !!s->plan->graph->frame.limits.depth!=!!frame) return B6_ARGUMENT;
    if (atomic_exchange(&s->busy,1)) return B6_BUSY;
    bp_plan *p=s->plan;
    bp_graph *g=p->graph;
    bp_report *r=&s->report;
    pthread_mutex_lock(&p->gate);
    if (frame) *frame=(bc6_event){.generation=r->generation,.field_index=BC6_UNKNOWN,
        .source_offset=BC6_UNKNOWN,.fuel_known=r->known,.fuel_used=r->spent,
        .final=s->done,.progress=B6_HALTED};
    if (s->done) {
        copy_report(report,r,frame!=NULL);
        report->produced=0;
        pthread_mutex_unlock(&p->gate);
        atomic_store(&s->busy,0);
        return B6_STOPPED;
    }
    uint32_t rc=0;
    r->required=0;
    if (s->calls==p->grant.calls) rc=B6_LIMIT;
    else s->calls++;
    if (frame && generation!=r->generation) rc=B6_STALE;
    int parsing=frame && !r->completed;
    for (;;) {
        if (p->revoked) rc=B6_STALE;
        if (!rc && bc_runtime_engine_monotonic_ticks()>=s->deadline) rc=B6_DEADLINE;
        if (rc) break;
        if (parsing) {
            parsing=0;
            frame->progress=0;
            rc=bind_packet(s,input,n,final,frame);
            if (rc || frame->progress==B6_NEED_INPUT) break;
            continue;
        }
        unsigned i=r->completed;
        if (i==g->key.nodes) {
            r->node=0;
            if (!slice || !out) { r->required=1; rc=BP_WAIT; break; }
            r->spent++;
            *out=s->staged;
            r->produced=1;
            break;
        }
        r->node=g->key.order[i].id;
        uint64_t need=g->proof.bounds[i];
        if (slice<need) { r->required=need; rc=BP_WAIT; break; }
        uint64_t before=r->spent;
        pthread_mutex_unlock(&p->gate);
        rc=evaluate_node(s,i,ceiling);
        pthread_mutex_lock(&p->gate);
        if (!rc && r->spent-before>need) rc=B6_LIMIT;
        if (!rc) slice-=r->spent-before;
    }
    s->done=rc!=BP_WAIT && !(frame && !rc && frame->progress==B6_NEED_INPUT);
    if (frame) {
        if (rc==BP_WAIT) {
            frame->progress=B6_NEED_OUTPUT;
            frame->required=sizeof *out;
            frame->available=0;
            rc=B6_OK;
        } else if (rc) frame->progress=B6_HALTED;
        else if (r->produced) {
            frame->progress=B6_COMPLETE;
            frame->produced=1;
            frame->guest=B6_RETURN;
        }
        frame->fuel_known=r->known;
        frame->fuel_used=r->spent;
        frame->final=s->done;
    }
    s->status=rc;
    copy_report(report,r,frame && !r->produced);
    pthread_mutex_unlock(&p->gate);
    atomic_store(&s->busy,0);
    return rc;
}

static uint32_t policy_step(bp_session *s,uint64_t slice,uint64_t ceiling,
                            bp_result *out,bp_report *report) {
    return step_common(s,slice,ceiling,out,report,0,NULL,0,0,NULL);
}
static uint32_t frame_step(bp_session *s,uint64_t generation,const uint8_t *input,
                           size_t n,uint32_t final,bp_result *out,bc6_event *event,bp_report *report) {
    if (!event || (n && !input) || final>1) return B6_ARGUMENT;
    return step_common(s,UINT64_MAX,0,out,report,generation,input,n,final,event);
}
uint32_t bc_get_frame_policy_v1(uint32_t version,size_t capacity,bp_frame_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
    *out=(bp_frame_api){1,sizeof *out,frame_compile,frame_step};
    return B6_OK;
}

/* One route owner supplies completed shadow sessions. No raw values leave
   the comparison. A change still requires an explicit reviewed digest. */
static uint32_t retain_live(bp_plan *p) {
    pthread_mutex_lock(&p->gate);
    int revoked=p->revoked;
    if (!revoked) atomic_fetch_add(&p->refs,1);
    pthread_mutex_unlock(&p->gate);
    return revoked?B6_STALE:B6_OK;
}
static uint32_t route_new6(bp_plan *initial,bp_route **out) {
    if (!initial || !out) return B6_ARGUMENT;
    *out=NULL;
    bp_route *r=calloc(1,sizeof *r);
    if (!r) return B6_LIMIT;
    if (retain_live(initial)) { free(r); return B6_STALE; }
    r->active=initial;
    *out=r;
    return B6_OK;
}
static uint32_t route_acquire6(bp_route *r,uint64_t expected,bp_plan **out) {
    if (!r || !out) return B6_ARGUMENT;
    *out=NULL;
    if (expected!=r->active->grant.generation || retain_live(r->active)) return B6_STALE;
    *out=r->active;
    return B6_OK;
}
static uint32_t compare6(bp_route *r,const bp_session *a,const bp_session *b,bp_diff *diff) {
    if (!r || !a || !b || !diff) return B6_ARGUMENT;
    policy_drop(r->candidate);
    r->candidate=NULL;
    const bp_report *x=&a->report,*y=&b->report;
    *diff=(bp_diff){.active=x->generation,.candidate=y->generation};
    if (a->plan!=r->active || y->generation<=x->generation) return B6_STALE;
    const policy_identity *left=&a->plan->graph->key,*right=&b->plan->graph->key;
    if (!a->done || !b->done || !x->known || !y->known || x->truncated || y->truncated ||
        (a->status && a->status!=B6_STOPPED) || (b->status && b->status!=B6_STOPPED) ||
        memcmp(&a->plan->graph->frame,&b->plan->graph->frame,sizeof(frame_binding)) ||
        left->fields!=right->fields || memcmp(left->schema,right->schema,sizeof left->schema) ||
        memcmp(a->facts,b->facts,sizeof a->facts)) return BP_REVIEW;
    for (unsigned i=0;i<x->details || i<y->details;i++) {
        const bp_trace *u=x->trace+i,*v=y->trace+i;
        if (i>=x->details || i>=y->details || u->id!=v->id || u->tag!=v->tag ||
            u->reason!=v->reason || u->guest!=v->guest || u->error!=v->error ||
            u->offset!=v->offset || u->fuel!=v->fuel || a->values[i]!=b->values[i] ||
            a->plan->graph->images[i]->proof.output!=b->plan->graph->images[i]->proof.output) {
            diff->first_id=u->id?u->id:v->id;
            diff->different=1;
            break;
        }
    }
    if (x->spent!=y->spent || strcmp(x->failure,y->failure) ||
        memcmp(&a->staged,&b->staged,sizeof a->staged)) {
        diff->different=1;
        if (!diff->first_id && strcmp(x->failure,y->failure)) diff->first_id=x->node;
    }
    if (retain_live(b->plan)) return B6_STALE;
    r->candidate=b->plan;
    return B6_OK;
}
static uint32_t publish6(bp_route *r,uint64_t expected,bp_plan *next,const char *reviewed) {
    if (!r || !next) return B6_ARGUMENT;
    if (r->active->grant.generation!=expected || next->grant.generation<=expected)
        return B6_STALE;
    if (r->candidate!=next || !reviewed || memcmp(reviewed,next->grant.digest,64))
        return BP_REVIEW;
    pthread_mutex_lock(&next->gate);
    if (next->revoked) { pthread_mutex_unlock(&next->gate); return B6_STALE; }
    bp_plan *old=r->active;
    r->active=next;
    r->candidate=NULL;
    pthread_mutex_unlock(&next->gate);
    policy_drop(old);
    return B6_OK;
}
static void route_drop6(bp_route *r) {
    if (!r) return;
    policy_drop(r->active);
    policy_drop(r->candidate);
    free(r);
}
uint32_t bc_get_policy_v1(uint32_t version,size_t capacity,bp_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
    *out=(bp_api){1,sizeof *out,graph_compile,policy_approve,policy_open,policy_step,
        policy_revoke,policy_close,policy_drop,graph_drop,route_new6,route_acquire6,
        compare6,publish6,route_drop6};
    return B6_OK;
}
