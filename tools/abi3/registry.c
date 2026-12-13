/* ABI 3 lifetime and OS synchronization shim. All guest work is in Fairy C. */
#include "transport.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

enum { PROGRAM=1, PLAN, CONTEXT, ROUTE, SNAPSHOT, CAPACITY=1024 };
typedef struct {
    void *image;
    char digest[64];
    uint32_t bits, refs, max_length;
    _Atomic uint64_t revoked;
} program;
typedef struct {
    uint64_t generation, fuel, ms;
} plan_terms;
typedef struct {
    uint64_t id;
    plan_terms terms;
    uint64_t owner;
    program *p;
    void *state;
    uint64_t pending, until;
    uint64_t current, epoch;
    unsigned kind, busy, strict, retired;
} slot;
static slot slots[CAPACITY];
static pthread_mutex_t guard=PTHREAD_MUTEX_INITIALIZER;
static uint64_t next=1, thread_serial=1;
static _Thread_local uint64_t thread_id;
static _Thread_local const slot *active;
_Thread_local bc3_workspace *bc3_current_workspace;

static int generation_revoked(const program *p,uint64_t generation){
    return generation<=atomic_load(&p->revoked);
}
static int plan_revoked(const slot *s){
    return generation_revoked(s->p,s->terms.generation);
}
uint32_t bc3_revoked(void){
    return !active || plan_revoked(active);
}

/* All metadata changes and result publication use guard. Never hold it
   while compiling or running a guest. IDs and thread lifetimes never wrap. */
static slot *lookup(uint64_t id){
    slot *s=&slots[id%CAPACITY];
    return id && s->id==id?s:NULL;
}
static slot *reserve(unsigned kind){
    for(unsigned i=0;i<CAPACITY && next<UINT64_MAX;++i){
        uint64_t id=next++;
        slot *s=&slots[id%CAPACITY];
        if(!s->id){
            *s=(slot){.id=id,.kind=kind};
            return s;
        }
    }
    return NULL;
}
static void drop(program *p){
    if(!--p->refs){
        if(p->max_length)bc3_drop_bytes(p->image);
        free(p->image);
        free(p);
    }
}

static uint32_t compile_snapshot(unsigned project,uint32_t max_length,const uint8_t *data,size_t n,uint32_t bits,bc3_program *out,bc3_event *diag){
    if(!data || !n || n>(project?BC3_PROJECT_MAX:BC3_SOURCE_MAX) || (bits!=32 && bits!=64) || !out || !diag)
        return BC3_ARGUMENT;
    program *p=calloc(1,sizeof(*p));
    if(!p)return BC3_LIMIT;
    p->bits=bits;
    p->refs=1;
    atomic_init(&p->revoked,0);
    p->max_length=max_length;
    p->image=malloc(max_length?bc3_bytes_size():bc3_image_size());
    if(!p->image){
        free(p);
        return BC3_LIMIT;
    }
    uint8_t snapshot[BC3_PROJECT_MAX];
    bc3_event result;
    if(max_length){
        _Static_assert(BC3_PROJECT_MAX>=BC3_SOURCE_MAX+4,"byte source frame");
        for(unsigned i=0;i<4;i++)snapshot[i]=(uint8_t)(max_length>>(8*i));
        memcpy(snapshot+4,data,n);
        result=bc3_build_bytes(p->image,snapshot,n+4,p->digest);
    }else{
        memcpy(snapshot,data,n);
        result=bc3_build(p->image,snapshot,n,(bits==32?1:9)+16*project,p->digest);
    }
    if(result.error){
        *diag=result;
        drop(p);
        return BC3_COMPILE;
    }
    pthread_mutex_lock(&guard);
    slot *s=reserve(PROGRAM);
    if(s){
        s->p=p;
        out->id=s->id;
        memcpy(out->digest,p->digest,64);
    }else drop(p);
    pthread_mutex_unlock(&guard);
    return s?BC3_OK:BC3_LIMIT;
}

static uint32_t compile(const uint8_t *data,size_t n,uint32_t bits,bc3_program *out,bc3_event *diag){
    return compile_snapshot(0,0,data,n,bits,out,diag);
}
static uint32_t compile_project(const uint8_t *data,size_t n,uint32_t bits,bc3_program *out,bc3_event *diag){
    return compile_snapshot(1,0,data,n,bits,out,diag);
}

static uint32_t compile_bytes(const uint8_t *data,size_t n,uint32_t limit,bc3_program *out,bc3_event *diag){
    if(!limit || limit>BC3_INPUT_MAX)return BC3_ARGUMENT;
    return compile_snapshot(0,limit,data,n,32,out,diag);
}

static slot *reserve_execution(unsigned kind,program *p,plan_terms terms){
    slot *t=reserve(kind);
    if(t){
        t->p=p;
        ++p->refs;
        t->terms=terms;
    }
    return t;
}

static uint32_t plan(uint64_t id,const bc3_approval *a,uint64_t fuel,uint64_t ms,uint64_t *out){
    if(!a || !out || !a->generation || !fuel || !ms)return BC3_ARGUMENT;
    if(fuel>a->fuel_ceiling || ms>a->deadline_ceiling_ms ||
       a->fuel_ceiling>BC3_FUEL_MAX || a->deadline_ceiling_ms>BC3_MS_MAX)return BC3_DENIED;
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind==PROGRAM){
        program *p=s->p;
        if(memcmp(p->digest,a->digest,64))status=BC3_DENIED;
        else if(generation_revoked(p,a->generation))status=BC3_REVOKED;
        else {
            plan_terms terms={.generation=a->generation,.fuel=fuel,.ms=ms};
            slot *t=reserve_execution(PLAN,p,terms);
            status=t?BC3_OK:BC3_LIMIT;
            if(t)*out=t->id;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t analyze(uint64_t id,uint64_t budget,bc3_cost *out){
    if(!budget || budget>BC3_FUEL_MAX || !out)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind==PROGRAM){
        *out=s->p->max_length?(bc3_cost){.status=BC3_UNKNOWN}:bc3_bound(s->p->image,budget);
        status=BC3_OK;
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t byte_path(uint64_t id,uint32_t *out){
    if(!out)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind==PROGRAM){
        if(!s->p->max_length)status=BC3_MISMATCH;
        else{
            *out=bc3_byte_fast(s->p->image)?BC3_BYTE_COMPACT:BC3_BYTE_GENERAL;
            status=BC3_OK;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t explain(uint64_t id,bc3_trace *out){
    if(!out)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind==PROGRAM){
        if(s->p->max_length)status=BC3_MISMATCH;
        else{
            bc3_trace_copy(s->p->image,out);
            status=BC3_OK;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t describe(uint32_t stage,const bc3_event *e,const uint8_t *src,
                         size_t length,bc3_diagnostic *out){
    if(stage>BC3_RUNNING || !e || !out || (!src && length) || length>BC3_SOURCE_MAX)
        return BC3_ARGUMENT;
    static const struct {const char *name,*message;} labels[]={
        [0]={"ok","No error"},
        [1]={"lexical","Invalid token"},
        [2]={"syntax","Invalid syntax"},
        [3]={"type","Invalid type or declaration"},
        [4]={"compile_limit","Compilation limit reached"},
        [5]={"verification","Program verification failed"},
        [6]={"overflow","Arithmetic overflow"},
        [7]={"zero_divisor","Division or remainder by zero"},
        [8]={"fuel","Insufficient Fuel for the next block"},
        [10]={"usage","Invalid program input"},
        [12]={"frame_limit","Call frame limit reached"},
        [14]={"bounds","Index out of bounds"},
        [18]={"must_use_result","Result must be used"},
        [30]={"deadline","Execution deadline reached"},
        [33]={"cancelled","Execution cancelled"},
    };
    uint32_t code=e->error;
    bc3_diagnostic d={.name="unknown",.message="Unknown diagnostic",.stage=stage,.error=code};
    if(code<sizeof(labels)/sizeof(labels[0]) && labels[code].name){
        d.name=labels[code].name;
        d.message=labels[code].message;
    }
    int located=stage==BC3_COMPILING ? (code==1 || code==2 || code==3 || code==18)
                                    : (code==6 || code==7 || code==8 || code==12 || code==14);
    if(located && length && e->offset<=length){
        d.line=d.byte_column=1;
        for(size_t i=0;i<e->offset;i++){
            if(src[i]=='\n'){d.line++;d.byte_column=1;}
            else d.byte_column++;
        }
    }
    *out=d;
    return BC3_OK;
}

/* Only the route and admitted Contexts may address a snapshot. Snapshot
   contents are immutable until both the route and all readers let go. */
static slot *resolve(uint64_t id){
    slot *s=lookup(id);
    if(s && s->kind==ROUTE)return lookup(s->current);
    return s && s->kind==PLAN?s:NULL;
}
static void retire(slot *s){
    s->retired=1;
    if(!s->busy){
        drop(s->p);
        *s=(slot){0};
    }
}
static void revoke_generation(slot *s){
    if(!plan_revoked(s))
        atomic_store(&s->p->revoked,s->terms.generation);
}
static uint32_t install(slot *r,slot *candidate,uint32_t mode){
    if(!candidate || candidate->kind!=PLAN)return BC3_INVALID;
    slot *old=lookup(r->current);
    if(old && (old->p->bits!=candidate->p->bits || old->p->max_length!=candidate->p->max_length))return BC3_MISMATCH;
    if(plan_revoked(candidate))return BC3_REVOKED;
    if(r->strict && (candidate->p->max_length || bc3_bound(candidate->p->image,candidate->terms.fuel).status!=BC3_PROVEN))
        return BC3_DENIED;
    if(old && mode==BC3_REVOKE_OLD && old->p==candidate->p &&
       candidate->terms.generation<=old->terms.generation)return BC3_DENIED;
    if(r->epoch==UINT64_MAX)return BC3_LIMIT;
    slot *t=reserve_execution(SNAPSHOT,candidate->p,candidate->terms);
    if(!t)return BC3_LIMIT;
    r->current=t->id;
    ++r->epoch;
    if(old){
        if(mode==BC3_REVOKE_OLD)revoke_generation(old);
        retire(old);
    }
    return BC3_OK;
}
static uint32_t route(uint64_t plan_id,uint32_t strict,uint64_t *out){
    if(!out || strict>1)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *r=reserve(ROUTE);
    uint32_t status=BC3_LIMIT;
    if(r){
        r->strict=strict;
        status=install(r,lookup(plan_id),BC3_DRAIN);
        if(status)*r=(slot){0};
        else *out=r->id;
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t replace(uint64_t id,uint64_t epoch,uint64_t plan_id,uint32_t mode,uint64_t *out){
    if(!out || !epoch || mode>BC3_REVOKE_OLD)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *r=lookup(id);
    uint32_t status=BC3_INVALID;
    if(r && r->kind==ROUTE){
        status=r->epoch==epoch?install(r,lookup(plan_id),mode):BC3_MISMATCH;
        if(!status)*out=r->epoch;
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t context(uint64_t *out){
    if(!out)return BC3_ARGUMENT;
    void *state=malloc(bc3_state_size());
    if(!state)return BC3_LIMIT;
    pthread_mutex_lock(&guard);
    if(!thread_id && thread_serial<UINT64_MAX)thread_id=thread_serial++;
    slot *s=thread_id?reserve(CONTEXT):NULL;
    if(s){
        s->owner=thread_id;
        s->state=state;
        *out=s->id;
    }
    pthread_mutex_unlock(&guard);
    if(!s)free(state);
    return s?BC3_OK:BC3_LIMIT;
}

static uint64_t deadline(const slot *s){
    uint64_t start=bc_runtime_engine_monotonic_ticks(), duration=s->terms.ms*10000;
    return start>=UINT64_MAX-duration?0:start+duration;
}
static uint32_t admit(slot *c,slot *s,const int64_t *inputs,size_t n){
    if(!c || !s || c->kind!=CONTEXT)return BC3_INVALID;
    if(c->owner!=thread_id)return BC3_WRONG_THREAD;
    if(c->busy || active)return BC3_BUSY;
    if(plan_revoked(s))return BC3_REVOKED;
    if(s->p->max_length){
        if(inputs)return BC3_MISMATCH;
        if(n>s->p->max_length)return BC3_ARGUMENT;
    }else if(!inputs)return BC3_MISMATCH;
    else if(s->p->bits==32){
        for(size_t i=0;i<n;i++){
            if(inputs[i]<INT32_MIN || inputs[i]>INT32_MAX)return BC3_ARGUMENT;
        }
    }
    ++s->busy;
    c->busy=1;
    c->pending=s->id;
    return BC3_OK;
}
static void finish(slot *c,slot *s){
    --s->busy;
    if(s->retired && !s->busy)retire(s);
    c->busy=0;
    c->pending=0;
}
static bc3_event finish_bytes_row(bc3_event e,uint64_t until){
    if(e.error==30 || bc_runtime_engine_monotonic_ticks()>=until)
        return (bc3_event){.error=30,.fuel_used=e.fuel_used};
    return e;
}
static bc3_event evaluate_bytes_row(slot *s,bc3_workspace *workspace,const uint8_t *input,size_t length,uint64_t until){
    static const uint8_t empty=0;
    if(!until)return (bc3_event){.error=30};
    bc3_current_workspace=workspace;
    bc3_event e=bc3_eval_bytes(s->p->image,input?input:&empty,length,s->terms.fuel,until);
    bc3_current_workspace=NULL;
    return finish_bytes_row(e,until);
}
static uint32_t eval_bytes(uint64_t ctx,uint64_t id,const uint8_t *input,size_t length,bc3_event *out){
    if(!out || (!input && length))return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *s=resolve(id), *c=lookup(ctx);
    uint32_t status=admit(c,s,NULL,length);
    if(!status){
        active=s;
        pthread_mutex_unlock(&guard);
        bc3_workspace work={.bank=c->state};
        bc3_event e=evaluate_bytes_row(s,&work,input,length,deadline(s));
        pthread_mutex_lock(&guard);
        if(bc3_revoked())status=BC3_REVOKED;
        else *out=e;
        active=NULL;
        finish(c,s);
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static bc3_event advance(slot *s,slot *c,uint64_t until,uint64_t blocks){
    if(!until)return (bc3_event){.error=30};
    bc3_event e=bc3_step(s->p->image,c->state,s->terms.fuel,until,blocks);
    if(bc_runtime_engine_monotonic_ticks()>=until)
        return (bc3_event){.error=30,.fuel_used=e.fuel_used};
    return e;
}
static bc3_event evaluate_row(slot *s,slot *c,int64_t input,uint64_t until,int fast){
    if(!fast){
        bc3_begin(s->p->image,c->state,input,s->terms.fuel);
        return advance(s,c,until,s->terms.fuel+1);
    }
    if(!until)return (bc3_event){.error=30};
    bc3_event e=bc3_leaf(s->p->image,input,s->terms.fuel,until);
    if(bc_runtime_engine_monotonic_ticks()>=until)
        return (bc3_event){.error=30,.fuel_used=e.fuel_used};
    return e;
}

static uint32_t batch(uint64_t ctx,uint64_t id,const int64_t *inputs,size_t count,
                      bc3_event *out,size_t capacity){
    if(!out || !inputs || !count || count>BC3_BATCH_MAX || count>capacity)return BC3_ARGUMENT;
    bc3_event rows[BC3_BATCH_MAX];
    pthread_mutex_lock(&guard);
    slot *s=resolve(id), *c=lookup(ctx);
    uint32_t status=admit(c,s,inputs,count);
    if(!status){
        active=s;
        pthread_mutex_unlock(&guard);
        int fast=bc3_leaf_eligible(s->p->image,s->terms.fuel);
        for(size_t i=0;i<count && !bc3_revoked();i++)
            rows[i]=evaluate_row(s,c,inputs[i],deadline(s),fast);
        pthread_mutex_lock(&guard);
        if(bc3_revoked()){
            status=BC3_REVOKED;
        }else{
            memcpy(out,rows,count*sizeof(*out));
        }
        active=NULL;
        finish(c,s);
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t eval(uint64_t ctx,uint64_t id,int64_t input,bc3_event *out){
    return batch(ctx,id,&input,1,out,1);
}
static uint32_t begin(uint64_t ctx,uint64_t id,int64_t input){
    pthread_mutex_lock(&guard);
    slot *s=resolve(id), *c=lookup(ctx);
    uint32_t status=admit(c,s,&input,1);
    if(!status){
        c->until=deadline(s);
        bc3_begin(s->p->image,c->state,input,s->terms.fuel);
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t resume_or_cancel(uint64_t ctx,uint32_t blocks,bc3_event *out){
    pthread_mutex_lock(&guard);
    slot *c=lookup(ctx);
    uint32_t status=BC3_INVALID;
    if(c && c->kind==CONTEXT && c->pending){
        slot *s=lookup(c->pending);
        if(c->owner!=thread_id){
            status=BC3_WRONG_THREAD;
        }else if(active){
            status=BC3_BUSY;
        }else if(!blocks){
            finish(c,s);
            status=BC3_OK;
        }else{
            active=s;
            pthread_mutex_unlock(&guard);
            bc3_event e=advance(s,c,c->until,blocks);
            pthread_mutex_lock(&guard);

            if(bc3_revoked()){
                status=BC3_REVOKED;
            }else if(e.error==255){
                status=BC3_YIELD;
            }else{
                *out=e;
                status=BC3_OK;
            }
            active=NULL;
            if(status!=BC3_YIELD){
                finish(c,s);
            }
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t step(uint64_t ctx,uint32_t blocks,bc3_event *out){
    if(!blocks || blocks>4096 || !out)return BC3_ARGUMENT;
    return resume_or_cancel(ctx,blocks,out);
}
static uint32_t cancel(uint64_t ctx){return resume_or_cancel(ctx,0,NULL);}

static uint32_t revoke(uint64_t id){
    pthread_mutex_lock(&guard);
    slot *s=resolve(id);
    uint32_t status=BC3_INVALID;
    if(s){
        revoke_generation(s);
        status=BC3_OK;
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t release(uint64_t id){
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind!=SNAPSHOT){
        if(s->kind==CONTEXT && s->owner!=thread_id){
            status=BC3_WRONG_THREAD;
        }else if(s->busy){
            status=BC3_BUSY;
        }else{
            if(s->kind==ROUTE){
                retire(lookup(s->current));
            }
            if(s->p){
                drop(s->p);
            }
            free(s->state);
            *s=(slot){0};
            status=BC3_OK;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

#include "bulk.inc"

uint32_t bc_get_api_v3(uint32_t revision,size_t capacity,bc3_api *out){
    if(revision!=BC3_REVISION || capacity<sizeof(*out))return BC3_MISMATCH;
    if(!out)return BC3_ARGUMENT;
    bc3_api base={BC3_REVISION,sizeof(*out),compile,plan,context,eval,revoke,release,compile_project,batch,begin,step,cancel};
    if(capacity>=sizeof(bc3_api_11)){
        base.size=sizeof(bc3_api_11);
        bc3_api_11 table={base,analyze,route,replace};
        if(capacity>=sizeof(bc3_api_12)){
            table.base.size=sizeof(bc3_api_12);
            bc3_api_12 full={table,bulk};
            if(capacity>=sizeof(bc3_api_111)){
                full.previous.base.size=sizeof(bc3_api_111);
                bc3_api_111 details={full,explain,describe};
                if(capacity>=sizeof(bc3_api_113)){
                    details.previous.previous.base.size=sizeof(bc3_api_113);
                    bc3_api_113 typed={details,compile_bytes,eval_bytes};
                    if(capacity>=sizeof(bc3_api_114)){
                        typed.previous.previous.previous.base.size=sizeof(bc3_api_114);
                        bc3_api_114 records={typed,bulk_bytes};
                        if(capacity>=sizeof(bc3_api_118)){
                            records.previous.previous.previous.previous.base.size=sizeof(bc3_api_118);
                            bc3_api_118 paths={records,byte_path};
                            if(capacity>=sizeof(bc3_api_119)){
                                paths.previous.previous.previous.previous.previous.base.size=sizeof(bc3_api_119);
                                bc3_api_119 adaptive={paths,bulk_bytes_auto};
                                memcpy(out,&adaptive,sizeof(adaptive));
                            }else memcpy(out,&paths,sizeof(paths));
                        }else memcpy(out,&records,sizeof(records));
                    }else memcpy(out,&typed,sizeof(typed));
                }else memcpy(out,&details,sizeof(details));
            }else memcpy(out,&full,sizeof(full));
        }else memcpy(out,&table,sizeof(table));
    }else *out=base;
    return BC3_OK;
}
