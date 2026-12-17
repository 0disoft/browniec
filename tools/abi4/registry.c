/* ABI 4 owns lifetimes and publication. The private engine transport is
   statically linked. It does not call or load the ABI 3 shared library. */
#include "brownie_v4.h"
#include "transport.h"
#include "plan_poll.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

enum kind { DOMAIN, IMAGE, PLAN, ROUTE, CALL, STREAM, PIPELINE };
enum input_mode { BORROW, SNAPSHOT, STREAMING };
typedef struct watermark {
    program key;
    struct watermark *next;
} watermark;
typedef struct {
    bc4_descriptor desc;
    void *body;
    size_t scratch;
    bc4_proof_info proof;
    bc4_node *nodes;
} image_data;
typedef struct {
    bc4_handle domain, image;
    bc4_approval approval;
    watermark *mark;
} plan_data;
typedef struct {
    bc4_handle plan;
    bc4_limits limits;
    uint64_t until, used;
    bc3_workspace work;
    const uint8_t *input;
    size_t size;
    _Atomic int cancelled;
    int busy, done, owned, leaf;
    union {
        int64_t argument;
        struct { uint32_t length, header_bytes; };
    };
} invocation;
typedef struct {
    bc4_handle stages[BC4_STAGE_MAX];
    size_t count;
    int busy, done;
} pipeline;
_Static_assert(sizeof(pipeline)<=sizeof(invocation),"preserve existing workspace ceilings");
struct bc4_object {
    enum kind kind;
    _Atomic size_t refs;
    union {
        watermark *marks;
        image_data image;
        plan_data plan;
        struct { bc4_handle plan; uint64_t epoch; } route;
        invocation call;
        pipeline chain;
    };
};

static pthread_mutex_t guard=PTHREAD_MUTEX_INITIALIZER;
_Thread_local const slot *bc3_active;
_Thread_local bc3_workspace *bc3_current_workspace;
static _Thread_local invocation *active_call;

int bc4_cancel_requested(void){
    return active_call && atomic_load(&active_call->cancelled);
}
uint32_t bc3_revoked(void){return active_revoked();}

static bc4_handle create(enum kind kind){
    bc4_handle h=calloc(1,sizeof(*h));
    if(h){h->kind=kind;atomic_init(&h->refs,1);}
    return h;
}
static bc4_handle retain(bc4_handle h){
    atomic_fetch_add(&h->refs,1);
    return h;
}
static uint32_t release(bc4_handle h){
    if(!h)return BC4_ARGUMENT;
    if(atomic_fetch_sub(&h->refs,1)!=1)return BC4_OK;
    switch(h->kind){
    case DOMAIN:
        while(h->marks){
            watermark *next=h->marks->next;
            free(h->marks);
            h->marks=next;
        }
        break;
    case IMAGE:
        if(h->image.body && h->image.desc.signature.input==BC4_BYTES)
            bc3_drop_bytes(h->image.body);
        free(h->image.body);
        free(h->image.nodes);
        break;
    case PLAN:
        release(h->plan.image);
        release(h->plan.domain);
        break;
    case ROUTE:
        release(h->route.plan);
        break;
    case PIPELINE:
        for(size_t i=0;i<h->chain.count;i++)release(h->chain.stages[i]);
        break;
    case STREAM:
    case CALL:
        if(h->call.owned)free((void *)h->call.input);
        free(h->call.work.bank);
        release(h->call.plan);
        break;
    }
    free(h);
    return BC4_OK;
}
static uint32_t domain(bc4_handle *out){
    if(!out)return BC4_ARGUMENT;
    bc4_handle h=create(DOMAIN);
    if(!h)return BC4_LIMIT;
    *out=h;
    return BC4_OK;
}
static uint32_t node_id(uint64_t pc){
    return pc==BC3_NO_PC?BC4_NO_NODE:(uint32_t)pc;
}
bc3_cost bc4_byte_bound(const void *,size_t,bc3_trace *);
static int capture_proof(image_data *im){
    bc3_trace t;
    bc3_cost bound;
    if(im->desc.signature.input==BC4_BYTES){
        bound=bc4_byte_bound(im->body,im->desc.signature.max_bytes,&t);
    }else{
        bc3_trace_copy(im->body,&t);
        bound=bc3_bound(im->body,BC4_FUEL_MAX);
    }
    size_t count=0;
    for(size_t i=0;i<BC3_NO_PC;i++)count+=t.blocks[i].cost!=0;
    im->proof=(bc4_proof_info){bound.maximum_fuel,bound.maximum_frames,count,
        bound.maximum_fuel?BC4_PROVEN:BC4_UNKNOWN,node_id(t.entry),t.reason,node_id(t.unresolved)};
    if(!count)return 1;
    im->nodes=calloc(count,sizeof(bc4_node));
    if(!im->nodes)return 0;
    size_t k=0;
    for(uint32_t i=0;i<BC3_NO_PC;i++){
        bc3_block b=t.blocks[i];
        if(b.cost)im->nodes[k++]=(bc4_node){b.cost,b.offset,b.visits,i,b.function_id,
                                             node_id(b.successor),node_id(b.callee)};
    }
    return 1;
}
void bc4_record_layout(const void *p,uint8_t fields[273]);

static uint32_t layout(bc4_handle h,bc4_field fields[8]){
    if(!h || h->kind!=IMAGE || h->image.desc.signature.input!=BC4_RECORD || !fields)
        return BC4_ARGUMENT;
    uint8_t raw[273];
    bc4_record_layout(h->image.body,raw);
    _Static_assert(sizeof(bc4_field)==34,"packed record field");
    memcpy(fields,raw,272);
    return BC4_OK;
}
static int same_layout(bc4_handle a,bc4_handle b){
    bc4_field x[8],y[8];
    return !layout(a,x) && !layout(b,y) && !memcmp(x,y,sizeof x);
}
static uint32_t compile(const bc4_signature *sig,const uint8_t *src,size_t len,
                        bc4_handle *out,bc4_result *diagnostic){
    if(!sig || !src || !len || !out || !diagnostic)return BC4_ARGUMENT;
    int bytes=sig->input==BC4_BYTES, project=sig->format==BC4_PROJECT;
    if((!project && sig->format!=BC4_SOURCE) ||
       len>(project?BC3_PROJECT_MAX:BC3_SOURCE_MAX))return BC4_ARGUMENT;
    int record=sig->input==BC4_RECORD;
    if(record){
        if(project || (sig->output!=BC4_I32 && sig->output!=BC4_I64) ||
           !sig->max_bytes || sig->max_bytes>64 || sig->max_bytes%4)return BC4_ARGUMENT;
    }else if(bytes){
        if(project || sig->output!=BC4_I32 || !sig->max_bytes ||
           sig->max_bytes>BC4_INPUT_MAX)return BC4_ARGUMENT;
    }else if((sig->input!=BC4_I32 && sig->input!=BC4_I64) ||
             sig->output!=sig->input || sig->max_bytes!=(sig->input==BC4_I32?4u:8u))
        return BC4_ARGUMENT;
    bc4_handle h=create(IMAGE);
    if(!h)return BC4_LIMIT;
    image_data *im=&h->image;
    im->desc.signature=*sig;
    im->desc.cost_revision=3;
    im->body=malloc(bytes?bc3_bytes_size():bc3_image_size());
    if(!im->body){release(h);return BC4_LIMIT;}
    bc3_event event;
    if(bytes){
        uint8_t frame[BC3_SOURCE_MAX+4];
        memcpy(frame,&sig->max_bytes,4);
        memcpy(frame+4,src,len);
        event=bc3_build_bytes(im->body,frame,len+4,im->desc.digest);
    }else{
        unsigned tag=record?(sig->output==BC4_I32?10:11):(sig->input==BC4_I32?1:9)+16*project;
        event=bc3_build(im->body,src,len,tag,im->desc.digest);
    }
    if(event.error){
        *diagnostic=(bc4_result){.error=event.error,.offset=event.offset,.state=BC4_FAILED};
        release(h);
        return BC4_COMPILE;
    }
    if(bytes){
        im->desc.compact=bc3_byte_fast(im->body);
        im->scratch=bc3_byte_scratch(im->body);
    }
    if(!capture_proof(im)){release(h);return BC4_LIMIT;}
    if(record){
        bc4_field fields[8];
        layout(h,fields);
        size_t width=0;
        for(size_t i=0;i<8 && fields[i].type;i++)width+=fields[i].type==BC4_I32?4:8;
        if(width!=sig->max_bytes){release(h);return BC4_ARGUMENT;}
    }
    im->desc.workspace_bytes=bc3_state_size()+im->scratch+sig->max_bytes+sizeof(*h);
    *out=h;
    return BC4_OK;
}
static uint32_t describe(bc4_handle h,bc4_descriptor *out){
    if(!h || h->kind!=IMAGE || !out)return BC4_ARGUMENT;
    *out=h->image.desc;
    return BC4_OK;
}
static uint32_t analyze(bc4_handle h,uint64_t fuel,bc4_proof_info *out,bc4_node *nodes,size_t n){
    if(!h || h->kind!=IMAGE || !out || (!nodes && n) || !fuel || fuel>BC4_FUEL_MAX)
        return BC4_ARGUMENT;
    *out=h->image.proof;
    if(out->fuel>fuel)out->status=BC4_EXCEEDS;
    if(!nodes || !out->count)return BC4_OK;
    if(n<out->count)return BC4_LIMIT;
    memcpy(nodes,h->image.nodes,out->count*sizeof(*nodes));
    return BC4_OK;
}

/* Marks live until the domain dies, even when every image is released. */
static watermark *lookup_mark(bc4_handle d,const char digest[64]){
    for(watermark *m=d->marks;m;m=m->next)
        if(!memcmp(m->key.digest,digest,64))return m;
    watermark *m=calloc(1,sizeof(*m));
    if(m){
        memcpy(m->key.digest,digest,64);
        atomic_init(&m->key.revoked,0);
        m->next=d->marks;
        d->marks=m;
    }
    return m;
}
static int revoked(bc4_handle p){
    return generation_revoked(&p->plan.mark->key,p->plan.approval.generation);
}
static uint32_t approve(bc4_handle d,bc4_handle image,const bc4_approval *a,bc4_handle *out){
    if(!d || d->kind!=DOMAIN || !image || image->kind!=IMAGE || !a || !out ||
       !a->generation || !a->fuel || a->fuel>BC4_FUEL_MAX ||
       !a->deadline_ms || a->deadline_ms>BC4_MS_MAX || !a->input_bytes ||
       (a->flags & ~(BC4_REQUIRE_PROOF|BC4_REFERENCE)))return BC4_ARGUMENT;
    bc4_descriptor *desc=&image->image.desc;
    if(memcmp(desc->digest,a->digest,64) || a->workspace_bytes<desc->workspace_bytes ||
       a->input_bytes>desc->signature.max_bytes ||
       (desc->signature.input!=BC4_BYTES && a->input_bytes!=desc->signature.max_bytes))
        return BC4_DENIED;
    if((a->flags&BC4_REQUIRE_PROOF) &&
       (!image->image.proof.fuel || image->image.proof.fuel>a->fuel))return BC4_DENIED;
    bc4_handle p=create(PLAN);
    if(!p)return BC4_LIMIT;
    pthread_mutex_lock(&guard);
    watermark *m=lookup_mark(d,a->digest);
    uint32_t status=!m?BC4_LIMIT:generation_revoked(&m->key,a->generation)?BC4_REVOKED:BC4_OK;
    if(!status){
        p->plan=(plan_data){retain(d),retain(image),*a,m};
        *out=p;
    }else free(p);
    pthread_mutex_unlock(&guard);
    return status;
}
static void advance(watermark *m,uint64_t through){
    if(through>atomic_load(&m->key.revoked))atomic_store(&m->key.revoked,through);
}
static uint32_t revoke(bc4_handle d,const char digest[64],uint64_t through){
    if(!d || d->kind!=DOMAIN || !digest || !through)return BC4_ARGUMENT;
    for(size_t i=0;i<64;i++)
        if(!((digest[i]>='0' && digest[i]<='9') || (digest[i]>='a' && digest[i]<='f')))
            return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    watermark *m=lookup_mark(d,digest);
    if(m)advance(m,through);
    pthread_mutex_unlock(&guard);
    return m?BC4_OK:BC4_LIMIT;
}
static uint32_t route(bc4_handle p,bc4_handle *out){
    if(!p || p->kind!=PLAN || !out)return BC4_ARGUMENT;
    if(revoked(p))return BC4_REVOKED;
    bc4_handle r=create(ROUTE);
    if(!r)return BC4_LIMIT;
    r->route.plan=retain(p);
    r->route.epoch=1;
    *out=r;
    return BC4_OK;
}
static uint32_t replace(bc4_handle r,uint64_t epoch,bc4_handle p,uint32_t mode,uint64_t *out){
    if(!r || r->kind!=ROUTE || !p || p->kind!=PLAN || !out || mode>BC4_REVOKE_OLD)
        return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    bc4_handle old=r->route.plan;
    bc4_signature a=old->plan.image->image.desc.signature,b=p->plan.image->image.desc.signature;
    uint32_t status=BC4_OK;
    if(epoch!=r->route.epoch)status=BC4_STALE;
    else if(epoch==UINT64_MAX)status=BC4_LIMIT;
    else if(revoked(p))status=BC4_REVOKED;
    else if(p->plan.domain!=old->plan.domain || a.input!=b.input || a.output!=b.output ||
            a.max_bytes!=b.max_bytes ||
            (a.input==BC4_RECORD && !same_layout(old->plan.image,p->plan.image)) ||
            (old->plan.approval.flags & BC4_REQUIRE_PROOF & ~p->plan.approval.flags) ||
            (old->plan.mark==p->plan.mark &&
             p->plan.approval.generation<=old->plan.approval.generation))status=BC4_DENIED;
    else{
        if(mode==BC4_REVOKE_OLD)advance(old->plan.mark,old->plan.approval.generation);
        r->route.plan=retain(p);
        *out=++r->route.epoch;
    }
    pthread_mutex_unlock(&guard);
    if(!status)release(old);
    return status;
}

// A private synchronous batch owns one invocation. Reload every guest
// register frame through the normal entry codec before starting a new row.
static uint32_t load_row(invocation *c,bc4_value value,int copy){
    image_data *im=&c->plan->plan.image->image;
    bc4_signature sig=im->desc.signature;
    if(sig.input==BC4_BYTES){
        static const uint8_t empty=0;
        c->input=value.size?value.data:&empty;
        c->size=value.size;
        if(copy && value.size){
            void *buffer=malloc(value.size);
            if(!buffer)return BC4_LIMIT;
            memcpy(buffer,value.data,value.size);
            c->input=buffer;
            c->owned=1;
        }
    }else if(sig.input==BC4_RECORD){
        uint8_t fields[273];
        bc4_record_layout(im->body,fields);
        bc3_begin(im->body,c->work.bank,0,c->limits.fuel);
        const uint8_t *row=value.data;
        for(size_t i=0;i<8 && fields[34*i];i++){
            int64_t cell;
            if(fields[34*i]==BC4_I32){
                int32_t small;
                memcpy(&small,row,4);
                cell=small;
                row+=4;
            }else{
                memcpy(&cell,row,8);
                row+=8;
            }
            memcpy((uint8_t *)c->work.bank+8*(fields[272]+i),&cell,8);
        }
    }else{
        int64_t arg;
        if(value.type==BC4_I32){
            int32_t small;
            memcpy(&small,value.data,4);
            arg=small;
        }else memcpy(&arg,value.data,8);
        if(c->leaf)c->argument=arg;
        else bc3_begin(im->body,c->work.bank,arg,c->limits.fuel);
    }
    return BC4_OK;
}

static uint32_t start(bc4_handle target,const bc4_limits *limits,bc4_value value,
                      enum input_mode mode,bc4_handle *out){
    if(!target || (target->kind!=PLAN && target->kind!=ROUTE) || !out || !limits ||
       limits->reserved || !limits->fuel || !limits->deadline_ms || !limits->input_bytes ||
       value.reserved || (value.size && !value.data))return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    bc4_handle p=retain(target->kind==PLAN?target:target->route.plan);
    pthread_mutex_unlock(&guard);
    image_data *im=&p->plan.image->image;
    bc4_approval *a=&p->plan.approval;
    bc4_signature sig=im->desc.signature;
    uint32_t status=BC4_OK;
    if(revoked(p))status=BC4_REVOKED;
    else if(mode!=STREAMING && (value.type!=sig.input || (sig.input!=BC4_BYTES && value.size!=sig.max_bytes)))
        status=BC4_ARGUMENT;
    else if((mode==STREAMING && sig.input!=BC4_BYTES && limits->input_bytes!=sig.max_bytes) ||
            limits->input_bytes>a->input_bytes || value.size>limits->input_bytes ||
            limits->fuel>a->fuel || limits->deadline_ms>a->deadline_ms ||
            ((a->flags&BC4_REQUIRE_PROOF) && limits->fuel<im->proof.fuel))status=BC4_DENIED;
    if(status){release(p);return status;}
    uint64_t now=bc_runtime_engine_monotonic_ticks(), duration=limits->deadline_ms*10000;
    if(now>=UINT64_MAX-duration){release(p);return BC4_DEADLINE;}
    bc4_handle h=create(mode==STREAMING?STREAM:CALL);
    if(!h){release(p);return BC4_LIMIT;}
    invocation *c=&h->call;
    c->plan=p;
    c->limits=*limits;
    c->until=now+duration;
    atomic_init(&c->cancelled,0);
    c->work.reference=!!(a->flags&BC4_REFERENCE);
    c->leaf=mode==BORROW && !c->work.reference && sig.input!=BC4_BYTES &&
            bc3_leaf_eligible(im->body,limits->fuel);
    size_t bank=bc3_state_size();
    if(!c->leaf || sig.input==BC4_RECORD){
        c->work.bank=malloc(bank+im->scratch);
        if(!c->work.bank){release(h);return BC4_LIMIT;}
    }
    if(im->scratch){
        c->work.arena=(uint8_t *)c->work.bank+bank;
        c->work.capacity=im->scratch;
    }
    if(mode==STREAMING){
        c->input=malloc(limits->input_bytes);
        if(!c->input){release(h);return BC4_LIMIT;}
        c->owned=1;
        c->length=c->header_bytes=0;
    }else{
        uint32_t loaded=load_row(c,value,mode==SNAPSHOT);
        if(loaded){release(h);return loaded;}
    }
    *out=h;
    return BC4_OK;
}
static uint32_t submit(bc4_handle p,const bc4_limits *limits,bc4_value value,bc4_handle *out){
    return start(p,limits,value,SNAPSHOT,out);
}
static uint32_t check_stop(invocation *c){
    if(atomic_load(&c->cancelled))return BC4_CANCELLED;
    if(revoked(c->plan))return BC4_REVOKED;
    if(bc_runtime_engine_monotonic_ticks()>=c->until)return BC4_DEADLINE;
    return BC4_OK;
}
static bc3_event run_guest(invocation *c,uint32_t quantum,const bc3_serial *serial){
    plan_data *p=&c->plan->plan;
    image_data *im=&p->image->image;
    bc4_signature sig=im->desc.signature;
    bc3_event e;
    slot pinned={.p=&p->mark->key,.terms={.generation=p->approval.generation}};
    bc3_active=&pinned;
    active_call=c;
    bc3_current_workspace=&c->work;
    if(serial)
        bc3_eval_serial(&e,serial,c->input,c->size,c->until);
    else if(sig.input==BC4_BYTES)
        e=bc3_eval_bytes(im->body,c->input,c->size,c->limits.fuel,c->until);
    else if(c->leaf && sig.input==BC4_RECORD)
        e=bc4_record_leaf(im->body,c->work.bank,c->limits.fuel,c->until);
    else if(c->leaf)e=bc3_leaf(im->body,c->argument,c->limits.fuel,c->until);
    else e=bc3_step(im->body,c->work.bank,c->limits.fuel,c->until,quantum);
    bc3_current_workspace=NULL;
    active_call=NULL;
    bc3_active=NULL;
    return e;
}

// Staged results belong to the batch until the guarded publication below.
// Its private invocation is never exposed to another driver or to cancel.
static uint32_t drive(invocation *c,uint32_t quantum,bc4_buffer buf,bc4_result *out,
                      int staged,const bc3_serial *serial){
    if(!staged)pthread_mutex_lock(&guard);
    if(c->done || c->busy){
        uint32_t status=c->done?BC4_STALE:BC4_BUSY;
        if(!staged)pthread_mutex_unlock(&guard);
        return status;
    }
    plan_data *p=&c->plan->plan;
    image_data *im=&p->image->image;
    bc4_signature sig=im->desc.signature;
    size_t width=sig.output==BC4_I32?4:8;
    bc4_result result={.type=sig.output,.generation=p->approval.generation,.fuel_used=c->used};
    uint32_t status=check_stop(c);
    if(!status && buf.capacity<width){
        result.state=BC4_WAIT_OUTPUT;
        result.output_bytes=width;
        *out=result;
        if(!staged)pthread_mutex_unlock(&guard);
        return BC4_NEED_OUTPUT;
    }
    bc3_event e={0};
    if(!status){
        c->busy=1;
        if(!staged)pthread_mutex_unlock(&guard);
        e=run_guest(c,quantum,serial);
        if(!staged)pthread_mutex_lock(&guard);
        c->busy=0;
        result.fuel_used=c->used=e.fuel_used;
        status=check_stop(c);
        if(!status && e.error==30)status=BC4_DEADLINE;
    }
    if(status)result.state=BC4_ABORTED;
    else if(e.error==255){
        result.state=BC4_PAUSED;
        status=BC4_YIELD;
    }else if(e.error){
        result.state=BC4_FAILED;
        result.error=e.error;
        result.offset=e.offset;
    }else{
        memcpy(buf.data,&e.value,width);
        result.output_bytes=width;
        result.state=BC4_COMPLETED;
    }
    c->done=status!=BC4_YIELD;
    *out=result;
    if(!staged)pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t resume(bc4_handle h,uint32_t quantum,bc4_buffer buf,bc4_result *out){
    if(!h || h->kind!=CALL || !quantum || quantum>4096 || !out ||
       (buf.capacity && !buf.data))return BC4_ARGUMENT;
    invocation *c=&h->call;
    return drive(c,quantum,buf,out,0,NULL);
}
static uint32_t cancel(bc4_handle h){
    if(h && h->kind==PIPELINE){
        pthread_mutex_lock(&guard);
        uint32_t status=h->chain.done?BC4_STALE:BC4_OK;
        if(!status){
            for(size_t i=0;i<h->chain.count;i++)
                atomic_store(&h->chain.stages[i]->call.cancelled,1);
        }
        pthread_mutex_unlock(&guard);
        return status;
    }
    if(!h || (h->kind!=CALL && h->kind!=STREAM))return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    invocation *c=&h->call;
    uint32_t status=c->done?BC4_STALE:BC4_OK;
    if(!status)atomic_store(&c->cancelled,1);
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t execute(bc4_handle p,const bc4_limits *limits,bc4_value value,
                        bc4_buffer buf,bc4_result *out){
    bc4_handle h;
    uint32_t status=start(p,limits,value,BORROW,&h);
    if(status)return status;
    do{status=resume(h,4096,buf,out);}while(status==BC4_YIELD);
    release(h);
    return status;
}
/* One acceptance and publication point per caller window. A replacement
   can drain an accepted plan but never switch programs between rows. */
static uint32_t batch(bc4_handle target,const bc4_limits *limits,const bc4_value *inputs,
                      const bc4_buffer *buffers,size_t count,bc4_result *out){
    if(!target || (target->kind!=PLAN && target->kind!=ROUTE) || !limits ||
       !inputs || !buffers || !count || count>BC4_BATCH_MAX || !out)return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    bc4_handle p=retain(target->kind==PLAN?target:target->route.plan);
    pthread_mutex_unlock(&guard);
    const bc4_signature sig=p->plan.image->image.desc.signature;
    const size_t width=sig.output==BC4_I32?4:8;
    uint32_t status=BC4_OK;
    for(size_t i=0;i<count;i++){
        if(!buffers[i].data || inputs[i].reserved || inputs[i].type!=sig.input ||
           (!inputs[i].data && inputs[i].size) ||
           (sig.input!=BC4_BYTES && inputs[i].size!=sig.max_bytes)){
            status=BC4_ARGUMENT;
            break;
        }
        if(inputs[i].size>limits->input_bytes){status=BC4_DENIED;break;}
        if(buffers[i].capacity<width){status=BC4_NEED_OUTPUT;break;}
    }
    bc4_result staged[BC4_BATCH_MAX];
    uint64_t values[BC4_BATCH_MAX];
    bc4_handle h=NULL;
    if(!status)status=start(p,limits,inputs[0],BORROW,&h);
    if(!status){
        invocation *c=&h->call;
        image_data *im=&p->plan.image->image;
        bc3_serial bound;
        const bc3_serial *serial=NULL;
        if(sig.input==BC4_BYTES && im->desc.compact && !c->work.reference &&
           im->proof.fuel && limits->fuel>=im->proof.fuel){
            bound=bc3_bind_serial(im->body,c->work.bank,limits->fuel);
            bound.program=&p->plan.mark->key;
            bound.generation=p->plan.approval.generation;
            serial=&bound;
        }
        for(size_t i=0;i<count && !status;i++){
            if(i){
                uint64_t now=bc_runtime_engine_monotonic_ticks(), duration=limits->deadline_ms*10000;
                if(now>=UINT64_MAX-duration){status=BC4_DEADLINE;break;}
                c->until=now+duration;
                c->done=0;
                c->used=0;
                status=load_row(c,inputs[i],0);
                if(status)break;
            }
            bc4_buffer tmp={&values[i],sizeof(values[i])};
            do{status=drive(c,4096,tmp,&staged[i],1,serial);}while(status==BC4_YIELD);
        }
        release(h);
    }
    if(!status){
        pthread_mutex_lock(&guard);
        if(revoked(p))status=BC4_REVOKED;
        else{
            for(size_t i=0;i<count;i++){
                if(!staged[i].error)memcpy(buffers[i].data,&values[i],width);
            }
            memcpy(out,staged,count*sizeof(*out));
        }
        pthread_mutex_unlock(&guard);
    }
    release(p);
    return status;
}
// Stream framing is a host codec. One little-endian length and one owned
// payload are sufficient even if the caller presents many frames at once.
static uint32_t stream_open(bc4_handle target,const bc4_limits *limits,bc4_handle *out){
    return start(target,limits,(bc4_value){0},STREAMING,out);
}

static int complete(const invocation *c){
    return c->header_bytes==4 && c->size==c->length;
}

static uint32_t pipeline_finish(bc4_handle h);
static uint32_t stream_finish(bc4_handle h){
    if(h && h->kind==PIPELINE)return pipeline_finish(h);
    if(!h || h->kind!=STREAM)return BC4_ARGUMENT;
    pthread_mutex_lock(&guard);
    invocation *c=&h->call;
    uint32_t status=c->busy?BC4_BUSY:c->done?BC4_STALE:check_stop(c);
    if(!status && c->header_bytes)status=complete(c)?BC4_NEED_OUTPUT:BC4_TRUNCATED;
    if(status!=BC4_BUSY && status!=BC4_NEED_OUTPUT)c->done=1;
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t stream_feed(bc4_handle h,const uint8_t *data,size_t len,size_t *consumed,
                            bc4_buffer buf,bc4_result *out){
    if(!h || h->kind!=STREAM || !consumed || !out || (len && !data) ||
       (buf.capacity && !buf.data))return BC4_ARGUMENT;
    *consumed=0;
    invocation *c=&h->call;
    pthread_mutex_lock(&guard);
    if(c->busy || c->done){
        uint32_t status=c->busy?BC4_BUSY:BC4_STALE;
        pthread_mutex_unlock(&guard);
        return status;
    }
    c->busy=1;
    pthread_mutex_unlock(&guard);
    plan_data *p=&c->plan->plan;
    const bc4_signature sig=p->image->image.desc.signature;
    size_t width=sig.output==BC4_I32?4:8;
    uint32_t status=check_stop(c);
    bc3_event e={0};
    if(!status){
        while(c->header_bytes<4 && *consumed<len){
            c->length|=(uint32_t)data[(*consumed)++]<<(8*c->header_bytes);
            c->header_bytes++;
        }
        if(c->header_bytes<4)status=BC4_NEED_INPUT;
        else if(c->length>c->limits.input_bytes)status=BC4_DENIED;
        else if(sig.input!=BC4_BYTES && c->length!=sig.max_bytes)status=BC4_BAD_FRAME;
        else{
            size_t n=c->length-c->size;
            if(n>len-*consumed)n=len-*consumed;
            if(n)memcpy((uint8_t *)c->input+c->size,data+*consumed,n);
            c->size+=n;
            *consumed+=n;
            if(!complete(c))status=BC4_NEED_INPUT;
            else if(buf.capacity<width)status=BC4_NEED_OUTPUT;
        }
    }
    if(!status){
        if(sig.input!=BC4_BYTES)
            status=load_row(c,(bc4_value){sig.input,0,c->input,c->size},0);
        while(!status){
            status=check_stop(c);
            if(status)break;
            e=run_guest(c,4096,NULL);
            if(e.error!=255)break;
        }
    }
    pthread_mutex_lock(&guard);
    uint32_t stop=check_stop(c);
    if(stop)status=stop;
    else if(e.error==30)status=BC4_DEADLINE;
    if(!status){
        *out=(bc4_result){.type=sig.output,.generation=p->approval.generation,
            .fuel_used=e.fuel_used,.error=e.error,.offset=e.offset,
            .state=e.error?BC4_FAILED:BC4_COMPLETED,.output_bytes=e.error?0:width};
        if(!e.error)memcpy(buf.data,&e.value,width);
        c->header_bytes=0;
        c->length=0;
        c->size=0;
    }else if(status==BC4_NEED_OUTPUT){
        *out=(bc4_result){.type=sig.output,.generation=p->approval.generation,
                          .state=BC4_WAIT_OUTPUT,.output_bytes=width};
    }else if(status!=BC4_NEED_INPUT)c->done=1;
    c->busy=0;
    pthread_mutex_unlock(&guard);
    return status;
}

/* Capture all routes under one lock, then allocate the private workspaces
   outside it. The first stream owns framing. Later stages only load scalars. */
static uint32_t pipeline_stop(const pipeline *chain){
    for(size_t i=0;i<chain->count;i++){
        uint32_t status=check_stop(&chain->stages[i]->call);
        if(status)return status;
    }
    return BC4_OK;
}

static uint32_t pipeline_open(const bc4_handle *targets,const bc4_limits *limits,
                              size_t count,bc4_handle *out){
    if(!targets || !limits || !out || count<2 || count>BC4_STAGE_MAX)return BC4_ARGUMENT;
    bc4_handle plans[BC4_STAGE_MAX]={0};
    uint32_t status=BC4_OK;
    uint64_t budget=0,now=bc_runtime_engine_monotonic_ticks(),until=UINT64_MAX;
    pthread_mutex_lock(&guard);
    for(size_t i=0;i<count;i++){
        bc4_handle t=targets[i];
        if(!t || (t->kind!=PLAN && t->kind!=ROUTE)){status=BC4_ARGUMENT;break;}
        bc4_handle p=t->kind==PLAN?t:t->route.plan;
        if(revoked(p)){status=BC4_REVOKED;break;}
        if(i && p->plan.domain!=plans[0]->plan.domain){status=BC4_DENIED;break;}
        if(i && plans[i-1]->plan.image->image.desc.signature.output!=
                p->plan.image->image.desc.signature.input){status=BC4_ARGUMENT;break;}
        if(!limits[i].fuel || !limits[i].deadline_ms || limits[i].deadline_ms>BC4_MS_MAX){
            status=BC4_ARGUMENT;break;
        }
        if(limits[i].fuel>BC4_FUEL_MAX-budget){status=BC4_LIMIT;break;}
        budget+=limits[i].fuel;
        uint64_t duration=limits[i].deadline_ms*10000;
        if(now>=UINT64_MAX-duration){status=BC4_DEADLINE;break;}
        if(now+duration<until)until=now+duration;
        plans[i]=retain(p);
    }
    pthread_mutex_unlock(&guard);
    bc4_handle h=NULL;
    if(!status && !(h=create(PIPELINE)))status=BC4_LIMIT;
    for(size_t i=0;i<count && !status;i++){
        bc4_handle stage;
        status=stream_open(plans[i],&limits[i],&stage);
        if(!status){
            stage->call.until=until;
            h->chain.stages[h->chain.count++]=stage;
        }
    }
    for(size_t i=0;i<count && plans[i];i++)release(plans[i]);
    if(!status)status=pipeline_stop(&h->chain);
    if(status){if(h)release(h);return status;}
    *out=h;
    return BC4_OK;
}

static uint32_t pipeline_finish(bc4_handle h){
    pipeline *chain=&h->chain;
    pthread_mutex_lock(&guard);
    uint32_t status=chain->busy?BC4_BUSY:chain->done?BC4_STALE:pipeline_stop(chain);
    invocation *first=&chain->stages[0]->call;
    if(!status && first->header_bytes)status=complete(first)?BC4_NEED_OUTPUT:BC4_TRUNCATED;
    if(status!=BC4_BUSY && status!=BC4_NEED_OUTPUT)chain->done=1;
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t pipeline_run(bc4_handle h,const bc4_value *direct,const uint8_t *data,
                             size_t len,size_t *consumed,bc4_buffer buf,bc4_report *out){
    if(!h || h->kind!=PIPELINE || !out || !consumed || (len && !data) ||
       (buf.capacity && !buf.data))return BC4_ARGUMENT;
    *consumed=0;
    pipeline *chain=&h->chain;
    pthread_mutex_lock(&guard);
    if(chain->busy || chain->done){
        uint32_t status=chain->busy?BC4_BUSY:BC4_STALE;
        pthread_mutex_unlock(&guard);
        return status;
    }
    chain->busy=1;
    pthread_mutex_unlock(&guard);
    invocation *first=&chain->stages[0]->call;
    const bc4_signature sig=first->plan->plan.image->image.desc.signature;
    const size_t width=sig.output==BC4_I32?4:8;
    bc4_report report={0};
    uint64_t value=0;
    bc4_buffer tmp={&value,sizeof value};
    uint32_t status=pipeline_stop(chain);
    if(!status && direct){
        if(first->header_bytes)status=BC4_BUSY;
        else if(direct->reserved || direct->type!=sig.input ||
                (sig.input!=BC4_BYTES && len!=sig.max_bytes))status=BC4_ARGUMENT;
        else if(len>first->limits.input_bytes)status=BC4_DENIED;
        else if(buf.capacity<width)status=BC4_NEED_OUTPUT;
        else{
            first->length=(uint32_t)len;
            first->header_bytes=4;
        }
    }
    if(!status){
        bc4_buffer dest=buf.capacity<width?(bc4_buffer){0}:tmp;
        status=stream_feed(chain->stages[0],data,len,consumed,dest,&report.events[0]);
    }
    if(!status){
        report.count=1;
        report.fuel_used=report.events[0].fuel_used;
        for(size_t i=1;i<chain->count && !report.events[i-1].error;i++){
            status=pipeline_stop(chain);
            if(status)break;
            invocation *c=&chain->stages[i]->call;
            c->done=0;
            c->used=0;
            bc4_value input={sig.output,0,&value,width};
            status=load_row(c,input,0);
            if(status)break;
            do{status=drive(c,4096,tmp,&report.events[i],1,NULL);}while(status==BC4_YIELD);
            if(status)break;
            report.count++;
            report.fuel_used+=report.events[i].fuel_used;
        }
    }
    pthread_mutex_lock(&guard);
    uint32_t stop=pipeline_stop(chain);
    if(stop)status=stop;
    if(!status){
        if(!report.events[report.count-1].error)memcpy(buf.data,&value,width);
        *out=report;
    }else if(status!=BC4_NEED_INPUT && status!=BC4_NEED_OUTPUT && status!=BC4_BUSY &&
             status!=BC4_ARGUMENT && !(direct && status==BC4_DENIED))chain->done=1;
    chain->busy=0;
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t pipeline_execute(bc4_handle h,bc4_value input,bc4_buffer buf,bc4_report *out){
    size_t consumed;
    return pipeline_run(h,&input,input.data,input.size,&consumed,buf,out);
}
static uint32_t pipeline_feed(bc4_handle h,const uint8_t *data,size_t len,size_t *consumed,
                              bc4_buffer buf,bc4_report *out){
    return pipeline_run(h,NULL,data,len,consumed,buf,out);
}

uint32_t bc_get_api_v4(uint32_t revision,size_t capacity,bc4_api *out){
    if(!out || revision!=BC4_REVISION || capacity<sizeof(*out))return BC4_ARGUMENT;
    *out=(bc4_api){BC4_REVISION,sizeof(*out),
        BC4_SCALAR|BC4_BYTE_INPUT|BC4_PROJECT_INPUT|BC4_BLOCK_RESUME|BC4_VARIABLE_TRACE|BC4_ORDERED_BATCH|BC4_BYTE_PROOF,
        domain,compile,describe,analyze,approve,revoke,route,replace,execute,submit,resume,cancel,release,batch};
    if(capacity>=sizeof(bc4_api_21)){
        bc4_api_21 *extended=(bc4_api_21 *)out;
        extended->layout=layout;
        out->size=sizeof(*extended);
        out->features|=BC4_RECORD_INPUT;
    }
    if(capacity>=sizeof(bc4_api_24)){
        bc4_api_24 *ext=(bc4_api_24 *)out;
        ext->stream_open=stream_open;
        ext->stream_feed=stream_feed;
        ext->stream_finish=stream_finish;
        out->size=sizeof(*ext);
        out->features|=BC4_STREAM;
    }
    if(capacity>=sizeof(bc4_api_25)){
        bc4_api_25 *ext=(bc4_api_25 *)out;
        ext->pipeline_open=pipeline_open;
        ext->pipeline_execute=pipeline_execute;
        ext->pipeline_feed=pipeline_feed;
        out->size=sizeof(*ext);
        out->features|=BC4_PIPELINE;
    }
    return BC4_OK;
}
