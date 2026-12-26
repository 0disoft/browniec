#include <pthread.h>
/* Reuse the pinned Fairy engine and private host helpers in one translation
   unit. Only versioned API getters are public. */
#include "brownie_v6.h"
#include "host.c"
extern unsigned char *SHA256(const unsigned char *, size_t, unsigned char *);

struct bc6_image {
    bc5_image *engine;
    bc6_contract contract;
    bc6_frame frame;
    bc6_packet packet;
    bc6_proof proof;
    pthread_mutex_t gate;
    _Atomic size_t refs;
};
struct bc6_plan {
    bc6_image *image;
    bc5_plan *engine;
    bc6_approval grant;
    _Atomic size_t refs;
};
struct bc6_session {
    bc6_plan *plan;
    _Atomic int busy;
    int cancelled, pending, done, final;
    uint64_t deadline, frames, feeds, used, bytes, filled, width;
    bc6_output staged;
    uint64_t storage[];
};

static void release_image(bc6_image *im) {
    if (im && atomic_fetch_sub(&im->refs,1)==1) {
        drop_image(im->engine);
        pthread_mutex_destroy(&im->gate);
        free(im);
    }
}
static void release_plan(bc6_plan *p) {
    if (p && atomic_fetch_sub(&p->refs,1)==1) {
        drop_plan(p->engine);
        release_image(p->image);
        free(p);
    }
}
#include "frame.inc"
#include "packet.inc"
#include "segments.inc"

static size_t prefix(const bc6_image *im) {
    if (packet_wire(im->contract.wire)) return 2;
    return im->contract.wire==B6_U32LE ? 4 : im->frame.prefix.width;
}
static uint64_t overhead(const bc6_image *im) {
    return 2 + im->contract.decision + (prefix(im)!=0) + (im->frame.field.width!=0) + im->packet.fields;
}
static void ranges(const bc6_contract *c,bc5_range *r) {
    for (size_t i=0;i<c->range_count;i++)
        r[i]=(bc5_range){c->ranges[i].field,c->ranges[i].minimum,c->ranges[i].maximum};
}
static uint32_t compile6(const uint8_t *src,size_t n,const bc6_contract *cfg,bc6_image **out) {
    if (!out || !cfg || (cfg->size!=sizeof *cfg && cfg->size!=sizeof(bc6_frame_contract) &&
        cfg->size!=sizeof(bc6_packet_contract))) return B6_ARGUMENT;
    *out=NULL;
    bc6_contract c=*cfg;
    bc6_frame frame={0};
    bc6_packet packet={0};
    if (c.wire==B6_SPAN) {
        if (c.size!=sizeof(bc6_frame_contract)) return B6_ARGUMENT;
        frame=((const bc6_frame_contract *)cfg)->frame;
        if (!valid_frame(&frame,c.input_bytes)) return B6_ARGUMENT;
    } else if (packet_wire(c.wire)) {
        if (c.size!=sizeof(bc6_packet_contract) || c.input_bytes!=30) return B6_ARGUMENT;
        packet=((const bc6_packet_contract *)cfg)->packet;
        if (!valid_packet(&packet)) return B6_ARGUMENT;
    } else if (c.size!=sizeof c) return B6_ARGUMENT;
    unsigned feature=c.wire==B6_STREAM?(BC6_STREAM_FEATURE|BC6_PACKET_FEATURE):
                     c.wire==B6_PACKET?BC6_PACKET_FEATURE:
                     c.wire==B6_SPAN?BC6_SPAN_FEATURE:c.wire==B6_U32LE?4u:0u;
    if (c.abi!=6 || c.fuel_version!=5 || c.target!=BC6_LINUX_AMD64 ||
        c.features!= (1u | (c.decision?2u:0u) | feature) ||
        c.wire<B6_CELLS || c.wire>B6_STREAM || c.reserved || c.decision>1)
        return B6_UNSUPPORTED;
    if (c.input_bytes>BC5_INPUT_MAX || c.range_count>8 ||
        (c.wire!=B6_CELLS && (!c.input_bytes || c.range_count)) ||
        (c.decision ? (!c.allow_reason || !c.deny_reason || c.allow_reason==c.deny_reason)
                    : (c.allow_reason || c.deny_reason))) return B6_ARGUMENT;
    for (size_t i=c.range_count;i<8;i++) c.ranges[i]=(bc6_range){0};
    bc6_image *im=calloc(1,sizeof *im);
    if (!im) return B6_LIMIT;
    if (pthread_mutex_init(&im->gate,NULL)) { free(im); return B6_LIMIT; }
    atomic_init(&im->refs,1);
    bc5_descriptor d;
    bc5_result err;
    uint32_t rc=B6_COMPILE;
    if (compile(src,n,&im->engine,&d,&err)) goto fail;
    rc=B6_ARGUMENT;
    if ((c.wire==B6_CELLS) != !(d.count && d.fields[0].type==BC5_BYTES) ||
        (c.decision && d.output!=BC5_I32)) goto fail;
    bc5_range r[8];
    ranges(&c,r);
    bc5_report report;
    if (analyze_ranges(im->engine,c.wire==B6_PACKET?PROJECTION_BYTES:c.input_bytes,r,c.range_count,&report,NULL,0)) goto fail;
    uint64_t cost=report.summary.proof.fuel_upper;
    rc=B6_UNPROVEN;
    if (cost==BC5_UNKNOWN_BOUND) goto fail;
    rc=B6_LIMIT;
    if (!cost || cost>BC5_FUEL_MAX) goto fail;
    im->contract=c;
    im->frame=frame;
    im->packet=packet;
    bc6_proof *p=&im->proof;
    memcpy(p->rule,d.rule,sizeof p->rule);
    p->count=d.count;
    p->output=d.output;
    for (size_t i=0;i<d.count;i++) p->types[i]=d.fields[i].type;
    p->frame_fuel=cost+overhead(im);
    size_t fixed=sizeof(bc6_session)+prefix(im)+c.input_bytes;
    if (packet_wire(c.wire)) fixed+=sizeof(packet_state);
    if (c.wire==B6_PACKET) fixed+=PROJECTION_BYTES;
    if (im->engine->scratch.words>(SIZE_MAX-fixed)/8) goto fail;
    p->session_bytes=fixed+im->engine->scratch.words*8;
    /* Fixed Linux LE encoding. No padding or caller addresses in the key. */
    _Static_assert(sizeof(bc6_contract)==240,"contract encoding");
    _Static_assert(sizeof(bc6_frame)==56,"frame encoding");
    unsigned char key[64+sizeof c+16+sizeof frame], hash[32];
    memcpy(key,d.digest,64);
    memcpy(key+64,&c,sizeof c);
    memcpy(key+64+sizeof c,&p->frame_fuel,8);
    memcpy(key+72+sizeof c,&p->session_bytes,8);
    size_t length=sizeof key-sizeof frame;
    if (c.wire==B6_SPAN) {
        memcpy(key+length,&frame,sizeof frame);
        length+=sizeof frame;
    } else if (packet_wire(c.wire)) {
        memcpy(key+length,&packet,sizeof packet);
        length+=sizeof packet;
    }
    if (!SHA256(key,length,hash)) goto fail;
    const char *hex="0123456789abcdef";
    for (size_t i=0;i<32;i++) {
        p->digest[2*i]=hex[hash[i]>>4];
        p->digest[2*i+1]=hex[hash[i]&15];
    }
    *out=im;
    return B6_OK;
fail:
    release_image(im);
    return rc;
}
static uint32_t inspect6(const bc6_image *im,bc6_proof *out) {
    if (!im || !out) return B6_ARGUMENT;
    *out=im->proof;
    return B6_OK;
}
static uint32_t approve6(bc6_image *im,const bc6_approval *grant,bc6_plan **out) {
    if (!im || !grant || !out || grant->size!=sizeof *grant) return B6_ARGUMENT;
    *out=NULL;
    const bc6_approval a=*grant;
    const bc6_contract *c=&im->contract;
    const bc6_proof *p=&im->proof;
    if (a.abi!=6 || !a.generation || memcmp(a.digest,p->digest,64)) return B6_DENIED;
    if (a.memory<p->session_bytes || a.frame_fuel<p->frame_fuel ||
        !a.frames || a.frames>BC5_BATCH_MAX || (!prefix(im) && a.frames!=1) ||
        a.total_fuel/a.frames<p->frame_fuel || a.feeds<a.frames ||
        !a.deadline_ms || a.deadline_ms>BC5_MS_MAX) return B6_LIMIT;
    bc6_plan *plan=calloc(1,sizeof *plan);
    if (!plan) return B6_LIMIT;
    bc5_approval inner={.generation=a.generation,
        .limits={p->frame_fuel-overhead(im),a.deadline_ms,c->wire==B6_PACKET?PROJECTION_BYTES:c->input_bytes}};
    memcpy(inner.digest,im->engine->desc.digest,64);
    bc5_range r[8];
    ranges(c,r);
    uint32_t rc=approve_ranges(im->engine,&inner,r,c->range_count,&plan->engine);
    if (rc) { free(plan); return rc==BC5_REVOKED?B6_STALE:B6_DENIED; }
    plan->image=im;
    plan->grant=a;
    atomic_init(&plan->refs,1);
    atomic_fetch_add(&im->refs,1);
    *out=plan;
    return B6_OK;
}

static uint32_t live(bc6_session *s) {
    if (s->cancelled) return B6_CANCELLED;
    if (s->plan->grant.generation<=atomic_load(&s->plan->image->engine->revoked)) return B6_STALE;
    if (bc_runtime_engine_monotonic_ticks()>=s->deadline) return B6_DEADLINE;
    return B6_OK;
}
static uint32_t open6(bc6_plan *p,void *mem,size_t n,bc6_session **out) {
    if (!p || !mem || !out || (uintptr_t)mem%8) return B6_ARGUMENT;
    *out=NULL;
    if (n<p->image->proof.session_bytes) return B6_LIMIT;
    bc6_session *s=mem;
    memset(s,0,sizeof *s);
    atomic_init(&s->busy,0);
    s->plan=p;
    s->deadline=deadline_after(p->grant.deadline_ms);
    pthread_mutex_lock(&p->image->gate);
    uint32_t rc=live(s);
    if (!rc) {
        atomic_fetch_add(&p->refs,1);
        *out=s;
    }
    pthread_mutex_unlock(&p->image->gate);
    return rc;
}
static uint32_t cancel6(bc6_session *s) {
    if (!s) return B6_ARGUMENT;
    pthread_mutex_lock(&s->plan->image->gate);
    s->cancelled=1;
    pthread_mutex_unlock(&s->plan->image->gate);
    return B6_OK;
}
static uint32_t revoke6(bc6_image *im,uint64_t generation) {
    if (!im || !generation) return B6_ARGUMENT;
    pthread_mutex_lock(&im->gate);
    uint32_t rc=revoke(im->engine,generation);
    pthread_mutex_unlock(&im->gate);
    return rc?B6_BUSY:B6_OK;
}

static uint32_t stage_row_result(bc6_session *s,bc6_event *e,uint32_t rc,const bc5_result *result) {
    const bc6_plan *p=s->plan;
    const bc6_contract *c=&p->image->contract;
    if (rc==BC5_DENIED || rc==BC5_ARGUMENT) { e->guest=B6_INVALID; return B6_INPUT; }
    if (rc) { e->fuel_known=0; return rc==BC5_REVOKED?B6_STALE:B6_DEADLINE; }
    if (result->fuel_used>p->engine->grant.limits.fuel) { e->fuel_known=0; return B6_LIMIT; }
    s->used+=result->fuel_used+1+c->decision;
    if (result->outcome!=BC5_RETURN) {
        s->used++;
        e->guest=result->outcome==BC5_FAIL?B6_FAIL:B6_TRAP;
        e->source_offset=result->offset;
        e->error=result->error;
        memcpy(e->reason,result->reason,sizeof e->reason);
        return B6_STOPPED;
    }
    if (!c->decision) s->staged=(bc6_output){B6_VALUE,0,result->value};
    else switch (result->value) {
        case 0: s->staged=(bc6_output){B6_DENY,c->deny_reason,0}; break;
        case 1: s->staged=(bc6_output){B6_ALLOW,c->allow_reason,0}; break;
        case 2: s->staged=(bc6_output){B6_NO_MATCH,0,0}; break;
        default: s->used++; e->guest=B6_TRAP; return B6_STOPPED;
    }
    s->pending=1;
    return B6_OK;
}

enum row_mode { ROW_SCALAR, ROW_AUTOMATIC, ROW_SEGMENTED };

static uint32_t execute_body(bc6_session *s,bc6_event *e,const uint8_t *body,size_t bytes,
                             uint64_t ceiling,enum row_mode mode,bc6_segment_stats *stats) {
    bc6_plan *p=s->plan;
    bc5_result result={0};
    bc5_limits limits=p->engine->grant.limits;
    if (ceiling && ceiling<limits.fuel) limits.fuel=ceiling;
    /* The exact reviewed rule has one tag branch and one reduction.
       Execute the branch on its empty record set. The only varying costs
       are admission blocks (ir.admission_cost) and the projected byte count
       (vm.execute). Invalid tags or lengths always take the original VM. */
    int automatic=mode==ROW_AUTOMATIC;
    int segmented=mode==ROW_SEGMENTED;
    uint32_t rc=run_row(automatic?0:1,p->engine,&limits,body,segmented?1:bytes,
                        &result,s->storage,s->deadline);
    if (!rc && segmented) {
        if (result.outcome!=BC5_RETURN || result.value) { e->fuel_known=0; return B6_LIMIT; }
        result.value=s->width-1;
        result.fuel_used+=bytes-1+(bytes-1)/32;
    }
    if (!rc && stats && !segmented && result.outcome==BC5_RETURN) {
        unsigned width=automatic?bc5_width():1;
        stats->vector_bytes=width>1?(bytes-1)/width*width:0;
        stats->scalar_bytes=bytes-1-stats->vector_bytes;
    }
    return stage_row_result(s,e,rc,&result);
}

static uint32_t receive_mode(bc6_session *s,const uint8_t *in,size_t n,int final,bc6_event *e,
                             uint64_t ceiling,uint32_t flags,bc6_segment_stats *stats) {
    bc6_plan *p=s->plan;
    const bc6_contract *c=&p->image->contract;
    const size_t head=prefix(p->image);
    uint8_t *buf=(uint8_t *)(s->storage+p->image->engine->scratch.words);
    size_t target=head ? (s->filled<head?head:s->width+head) : c->input_bytes;
    size_t max_header=c->wire==B6_SPAN?8:4;
    if (n>(BC5_INPUT_MAX+max_header)*BC5_BATCH_MAX) return B6_LIMIT;
    if (!head && n>target-s->filled) {
        e->required=target; e->available=s->filled+n;
        e->relative_offset=target; e->absolute_offset=s->bytes+target;
        e->guest=B6_INVALID;
        return B6_INPUT;
    }
    const uint8_t *body=buf+head;
    int profile=stats && target>=129 && (target&1);
    int segmented=profile &&
        (s->width ||
         ((flags&(B6_BORROW|B6_COPY_SEGMENTS)) && !s->filled && n &&
          fairy_bc6_segment_width(in[0],0,0,0)));
    if (segmented) {
        uint32_t status=segment_feed(s,buf,in,n,flags,stats);
        if (status) {
            e->fuel_known=0;
            return status;
        }
        s->filled+=n;
        e->consumed=n;
        e->relative_offset=e->absolute_offset=e->available=s->filled;
        e->required=target;
        if (s->filled<target) {
            if (final) {
                e->guest=B6_INVALID;
                return B6_INPUT;
            }
            e->progress=B6_NEED_INPUT;
            return B6_OK;
        }
    } else if (packet_wire(c->wire)) {
        uint32_t status=read_packet(s,&p->image->packet,c->wire==B6_PACKET,buf,in,n,final,e,&body);
        if (status || e->progress==B6_NEED_INPUT) return status;
        target=head+(c->wire==B6_PACKET?PROJECTION_BYTES:s->width);
    } else if (c->wire==B6_SPAN) {
        uint32_t status=read_frame(s,buf,in,n,final,e);
        if (status || e->progress==B6_NEED_INPUT) return status;
        target=head+s->width;
    } else {
        for (;;) {
            size_t take=target-s->filled;
            if (take>n-e->consumed) take=n-e->consumed;
            /* A complete byte body lives through run_row. Only its staged
               result can survive this call. Preserve explicit copy modes. */
            if (!stats && (c->wire==B6_FIXED || c->wire==B6_U32LE) &&
                s->filled==head && take==target-head && take) {
                body=in+e->consumed;
            } else if (take) {
                memcpy(buf+s->filled,in+e->consumed,take);
            }
            if (stats) stats->copied+=take;
            s->filled+=take;
            e->consumed+=take;
            e->relative_offset=s->filled;
            e->absolute_offset=s->bytes+s->filled;
            e->available=s->filled;
            e->required=target;
            if (s->filled<target) {
                if (final) {
                    e->guest=B6_INVALID;
                    return B6_INPUT;
                }
                e->progress=B6_NEED_INPUT;
                return B6_OK;
            }
            if (!head || target!=head || s->width) break;
            uint32_t size;
            memcpy(&size,buf,4);
            s->used++;
            if (size>c->input_bytes) {
                e->required=size; e->available=c->input_bytes;
                e->relative_offset=0; e->absolute_offset=s->bytes;
                e->guest=B6_INVALID;
                return B6_INPUT;
            }
            s->width=size;
            target=head+size;
            if (!size) break;
        }
    }
    s->final=final && e->consumed==n;
    if (!head || s->frames+1==p->grant.frames) s->final=1;
    if (!head && c->wire==B6_CELLS) {
        for (size_t i=0;i<p->image->proof.count;i++) {
            uint64_t v;
            memcpy(&v,body+8*i,8);
            if (!canonical_cell(p->image->proof.types[i],v)) {
                e->field_index=i; e->relative_offset=e->absolute_offset=8*i;
                e->guest=B6_INVALID;
                return B6_INPUT;
            }
        }
    }
    enum row_mode mode=ROW_SCALAR;
    if (segmented) mode=ROW_SEGMENTED;
    else if (profile && (flags&B6_LANES) && (body[0]==1 || body[0]==2)) mode=ROW_AUTOMATIC;
    return execute_body(s,e,body,target-head,ceiling,mode,stats);
}

static uint32_t receive(bc6_session *s,const uint8_t *in,size_t n,int final,bc6_event *e,uint64_t ceiling) {
    return receive_mode(s,in,n,final,e,ceiling,0,NULL);
}

static uint32_t step_mode(bc6_session *s,uint64_t gen,const uint8_t *in,size_t n,uint32_t final,
                          bc6_output *out,bc6_event *e,uint32_t flags,bc6_segment_stats *stats) {
    if (!s || !e || (n && !in) || final>1) return B6_ARGUMENT;
    if (atomic_exchange(&s->busy,1)) return B6_BUSY;
    bc6_plan *p=s->plan;
    pthread_mutex_t *gate=&p->image->gate;
    *e=(bc6_event){.generation=p->grant.generation,.frame_index=s->frames,
        .source_offset=BC6_UNKNOWN,.field_index=BC6_UNKNOWN,.relative_offset=s->filled,
        .absolute_offset=s->bytes+s->filled,.fuel_known=1};
    pthread_mutex_lock(gate);
    uint32_t rc=live(s);
    if (!rc && gen!=p->grant.generation) rc=B6_STALE;
    if (!rc && s->done) rc=B6_STOPPED;
    if (!rc && s->feeds==p->grant.feeds) rc=B6_LIMIT;
    if (!rc && !n && final && !s->filled && s->frames &&
        p->image->contract.wire==B6_STREAM) {
        /* EOF after a previously published frame cannot publish it again. */
        s->feeds++;
        s->done=1;
        e->progress=B6_COMPLETE;
    } else if (!rc && !s->pending) {
        s->feeds++;
        pthread_mutex_unlock(gate);
        bc6_segment_stats ignored={0};
        if (!stats && p->image->contract.wire==B6_FIXED && s->width) stats=&ignored;
        rc=receive_mode(s,in,n,final,e,0,flags,stats);
        pthread_mutex_lock(gate);
        uint32_t after=live(s);
        if (after) rc=after;
    } else if (!rc) s->feeds++;
    if (!rc && s->pending) {
        if (!out) {
            e->progress=B6_NEED_OUTPUT;
            e->required=sizeof *out;
            e->available=0;
        } else {
            *out=s->staged;
            s->used++;
            e->produced=1;
            e->guest=B6_RETURN;
            e->progress=B6_COMPLETE;
            s->frames++;
            s->bytes+=s->filled;
            s->filled=s->width=s->pending=0;
            s->done=s->final || (p->image->contract.wire==B6_STREAM && final && !n);
        }
    }
    if (rc) { s->pending=0; s->done=1; e->progress=B6_HALTED; }
    e->final=s->done;
    e->fuel_used=s->used;
    pthread_mutex_unlock(gate);
    atomic_store(&s->busy,0);
    return rc;
}
static uint32_t step6(bc6_session *s,uint64_t gen,const uint8_t *in,size_t n,uint32_t final,
                      bc6_output *out,bc6_event *e) {
    return step_mode(s,gen,in,n,final,out,e,0,NULL);
}
static uint32_t step_segments(bc6_session *s,uint64_t gen,const uint8_t *in,size_t n,uint32_t final,
                              bc6_output *out,bc6_event *e,uint32_t flags,bc6_segment_stats *stats) {
    if (!s || !stats || flags>5) return B6_ARGUMENT;
    *stats=(bc6_segment_stats){0};
    if (!segment_profile(s->plan->image)) return B6_UNSUPPORTED;
    return step_mode(s,gen,in,n,final,out,e,flags,stats);
}
uint32_t bc_get_segments_v1(uint32_t version,size_t capacity,bc6_segment_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
    *out=(bc6_segment_api){1,sizeof *out,step_segments};
    return B6_OK;
}
static void close6(bc6_session *s) {
    if (s) {
        bc6_plan *p=s->plan;
        memset(s,0,p->image->proof.session_bytes);
        release_plan(p);
    }
}
uint32_t bc_get_api_v6(uint32_t abi,size_t size,bc6_api *api) {
    if (abi!=6 || size<sizeof *api || !api) return B6_UNSUPPORTED;
    *api=(bc6_api){sizeof *api,6,BC6_FEATURES,5,compile6,inspect6,approve6,open6,
                   step6,cancel6,revoke6,close6,release_plan,release_image};
    return B6_OK;
}

#include "policy.inc"
#include "review.inc"
#include "table.inc"
#include "cross.inc"
