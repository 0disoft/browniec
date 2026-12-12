/* ABI 3 lifetime and OS synchronization shim. All guest work is in Fairy C. */
#include "brownie_v3.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

size_t bc3_image_size(void);
bc3_event bc3_build(void *,const uint8_t *,size_t,uint32_t,char *);
bc3_event bc3_execute(const void *,int64_t,uint64_t,uint64_t);
uintptr_t bc_runtime_engine_monotonic_ticks(void);

enum { PROGRAM=1, PLAN, CONTEXT, CAPACITY=1024 };
typedef struct {
    void *image;
    char digest[64];
    uint32_t bits, refs;
    _Atomic uint64_t revoked;
} program;
typedef struct {
    uint64_t id, generation, fuel, ms, owner;
    program *p;
    unsigned kind, busy;
} slot;
static slot slots[CAPACITY];
static pthread_mutex_t guard=PTHREAD_MUTEX_INITIALIZER;
static uint64_t next=1, thread_serial=1;
static _Thread_local uint64_t thread_id;
static _Thread_local const slot *active;

uint32_t bc3_revoked(void){
    return !active || atomic_load(&active->p->revoked)>=active->generation;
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
    if(!--p->refs){free(p->image);free(p);}
}

static uint32_t compile_snapshot(unsigned project,const uint8_t *data,size_t n,uint32_t bits,bc3_program *out,bc3_event *diag){
    if(!data || !n || n>(project?BC3_PROJECT_MAX:BC3_SOURCE_MAX) || (bits!=32 && bits!=64) || !out || !diag)
        return BC3_ARGUMENT;
    program *p=calloc(1,sizeof(*p));
    if(!p)return BC3_LIMIT;
    p->bits=bits;
    p->refs=1;
    atomic_init(&p->revoked,0);
    p->image=malloc(bc3_image_size());
    if(!p->image){free(p);return BC3_LIMIT;}
    uint8_t snapshot[BC3_PROJECT_MAX];
    memcpy(snapshot,data,n);
    bc3_event result=bc3_build(p->image,snapshot,n,(bits==32?1:9)+16*project,p->digest);
    if(result.error){*diag=result;drop(p);return BC3_COMPILE;}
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
    return compile_snapshot(0,data,n,bits,out,diag);
}
static uint32_t compile_project(const uint8_t *data,size_t n,uint32_t bits,bc3_program *out,bc3_event *diag){
    return compile_snapshot(1,data,n,bits,out,diag);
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
        else if(a->generation<=atomic_load(&p->revoked))status=BC3_REVOKED;
        else {
            slot *t=reserve(PLAN);
            status=t?BC3_OK:BC3_LIMIT;
            if(t){
                t->p=p;
                ++p->refs;
                t->generation=a->generation;
                t->fuel=fuel;
                t->ms=ms;
                *out=t->id;
            }
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t context(uint64_t *out){
    if(!out)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    if(!thread_id && thread_serial<UINT64_MAX)thread_id=thread_serial++;
    slot *s=thread_id?reserve(CONTEXT):NULL;
    if(s){s->owner=thread_id;*out=s->id;}
    pthread_mutex_unlock(&guard);
    return s?BC3_OK:BC3_LIMIT;
}

static uint32_t eval(uint64_t ctx,uint64_t id,int64_t input,bc3_event *out){
    if(!out)return BC3_ARGUMENT;
    pthread_mutex_lock(&guard);
    slot *s=lookup(id), *c=lookup(ctx);
    uint32_t status=BC3_INVALID;
    if(s && c && s->kind==PLAN && c->kind==CONTEXT){
        if(c->owner!=thread_id)status=BC3_WRONG_THREAD;
        else if(c->busy || active)status=BC3_BUSY;
        else if(s->generation<=atomic_load(&s->p->revoked))status=BC3_REVOKED;
        else if(s->p->bits==32 && (input<INT32_MIN || input>INT32_MAX))status=BC3_ARGUMENT;
        else {
            ++s->busy;
            c->busy=1;
            active=s;
            pthread_mutex_unlock(&guard);
            uint64_t start=bc_runtime_engine_monotonic_ticks(), duration=s->ms*10000;
            uint64_t until=start>=UINT64_MAX-duration?0:start+duration;
            bc3_event e=until?bc3_execute(s->p->image,input,s->fuel,until):(bc3_event){.error=30};
            pthread_mutex_lock(&guard);
            if(bc3_revoked())status=BC3_REVOKED;
            else {
                if(!until || bc_runtime_engine_monotonic_ticks()>=until)
                    e=(bc3_event){.error=30,.fuel_used=e.fuel_used};
                *out=e;
                status=BC3_OK;
            }
            active=NULL;
            --s->busy;
            c->busy=0;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

static uint32_t revoke(uint64_t id){
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s && s->kind==PLAN){
        if(s->generation>atomic_load(&s->p->revoked))
            atomic_store(&s->p->revoked,s->generation);
        status=BC3_OK;
    }
    pthread_mutex_unlock(&guard);
    return status;
}
static uint32_t release(uint64_t id){
    pthread_mutex_lock(&guard);
    slot *s=lookup(id);
    uint32_t status=BC3_INVALID;
    if(s){
        if(s->kind==CONTEXT && s->owner!=thread_id)status=BC3_WRONG_THREAD;
        else if(s->busy)status=BC3_BUSY;
        else {
            if(s->p)drop(s->p);
            *s=(slot){0};
            status=BC3_OK;
        }
    }
    pthread_mutex_unlock(&guard);
    return status;
}

uint32_t bc_get_api_v3(uint32_t revision,size_t capacity,bc3_api *out){
    if(revision!=BC3_REVISION || capacity<sizeof(*out))return BC3_MISMATCH;
    if(!out)return BC3_ARGUMENT;
    *out=(bc3_api){BC3_REVISION,sizeof(*out),compile,plan,context,eval,revoke,release,compile_project};
    return BC3_OK;
}
