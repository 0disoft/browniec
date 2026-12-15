/* Registry-private Linux scheduler. No guest calls under guard. One pinned
   Plan per request, one disjoint VM store and contiguous row range per lane. */
#include <sched.h>

typedef struct {
    bc3_workspace work;
    const uint8_t *payload;
} byte_lane;

typedef struct {
    slot *plan;
    union { void *state; const uint32_t *offsets; };
    union { const int64_t *input; byte_lane *bytes; };
    bc3_event *rows;
    size_t count;
    uint64_t until, used;
    uint32_t fast, status;
} lane;

static uint32_t row_deadline(const slot *s,uint64_t limit,uint64_t duration,uint64_t *until){
    if(plan_revoked(s))return BC3_REVOKED;
    uint64_t now=bc_runtime_engine_monotonic_ticks();
    if(now>=limit)return BC3_DEADLINE;
    *until=duration<limit-now?now+duration:limit;
    return BC3_OK;
}

static void *run_lane(void *arg){
    lane *job=arg;
    slot *s=job->plan;
    slot local={.state=s->p->max_length?NULL:job->state};
    bc3_active=s;
    for(size_t i=0;i<job->count;i++){
        uint64_t until;
        job->status=row_deadline(s,job->until,s->terms.ms*10000,&until);
        if(job->status)break;
        bc3_event e;
        if(s->p->max_length){
            size_t start=job->offsets[i], length=job->offsets[i+1]-start;
            byte_lane *b=job->bytes;
            e=evaluate_bytes_row(s,&b->work,length?b->payload+start:NULL,length,until);
        }else e=evaluate_row(s,&local,job->input[i],until,job->fast);
        job->used+=e.fuel_used;
        job->rows[i]=e;
    }
    bc3_active=NULL;
    return NULL;
}

/* One team per bulk call. Only the caller advances the window, after all
   workers have finished writing their disjoint ranges. */
typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t work, done;
    unsigned next, round, lanes, pending, stop;
    lane jobs[BC3_WORKERS_MAX];
    pthread_t threads[BC3_WORKERS_MAX];
    unsigned launched;
} team;

static void *worker(void *arg){
    team *t=arg;
    pthread_mutex_lock(&t->lock);
    unsigned k=++t->next, seen=0;
    for(;;){
        while(!t->stop && seen==t->round){
            pthread_cond_wait(&t->work,&t->lock);
        }
        if(t->stop){
            break;
        }
        seen=t->round;
        if(k>=t->lanes){
            continue;
        }

        pthread_mutex_unlock(&t->lock);
        run_lane(&t->jobs[k]);
        pthread_mutex_lock(&t->lock);

        if(!--t->pending){
            pthread_cond_signal(&t->done);
        }
    }
    pthread_mutex_unlock(&t->lock);
    return NULL;
}

static uint32_t start_team(team *t,unsigned workers,const pthread_attr_t *attr){
    while(t->launched+1<workers){
        if(pthread_create(&t->threads[t->launched],attr,worker,t)){
            return BC3_LIMIT;
        }
        t->launched++;
    }
    return BC3_OK;
}

static void stop_team(team *t){
    if(t->launched){
        pthread_mutex_lock(&t->lock);
        t->stop=1;
        pthread_cond_broadcast(&t->work);
        pthread_mutex_unlock(&t->lock);
        for(unsigned k=0;k<t->launched;k++){
            pthread_join(t->threads[k],NULL);
        }
    }
    pthread_cond_destroy(&t->done);
    pthread_cond_destroy(&t->work);
    pthread_mutex_destroy(&t->lock);
}

static uint32_t run_window(team *t,unsigned lanes,uint64_t *used){
    lane *jobs=t->jobs;
    uint32_t status=BC3_OK;
    if(lanes>1){
        pthread_mutex_lock(&t->lock);
        t->lanes=lanes;
        t->pending=lanes-1;
        t->round++;
        pthread_cond_broadcast(&t->work);
        pthread_mutex_unlock(&t->lock);
    }
    run_lane(&jobs[0]);
    if(lanes>1){
        pthread_mutex_lock(&t->lock);
        while(t->pending){
            pthread_cond_wait(&t->done,&t->lock);
        }
        pthread_mutex_unlock(&t->lock);
    }
    for(unsigned k=0;k<lanes;k++){
        *used+=jobs[k].used;
        if(jobs[k].status)status=jobs[k].status;
    }
    return status;
}

static unsigned lane_limit(unsigned requested,size_t chunk){
    if(requested==1 || chunk==1)return 1;
    cpu_set_t cpus;
    unsigned n=sched_getaffinity(0,sizeof cpus,&cpus)==0?(unsigned)CPU_COUNT(&cpus):1;
    if(!n)n=1;
    if(n>requested)n=requested;
    if(n>chunk)n=(unsigned)chunk;
    return n;
}

typedef struct {
    const int64_t *inputs;
    const uint8_t *payload;
    const uint32_t *offsets;
    size_t length;
    uint32_t clock_mask;
} input_batch;

/* Revoke and commit serialize exactly as in the 64-row API. */
static uint32_t publish_window(slot *s,uint64_t until,bc3_event *out,const bc3_event *rows,
                               size_t n,bc3_progress *report,uint32_t status){
    pthread_mutex_lock(&guard);
    if(plan_revoked(s))status=BC3_REVOKED;
    else if(bc_runtime_engine_monotonic_ticks()>=until)status=BC3_DEADLINE;
    if(!status){
        memcpy(out+report->completed,rows,n*sizeof(*rows));
        report->completed+=n;
    }
    pthread_mutex_unlock(&guard);
    return status;
}

/* The pinned plan and context bank stay fixed across the entire window.
   Restore both TLS bindings before publication, including early stops. */
static void run_compact_window(lane *job,const bc3_serial *row){
    static const uint8_t empty=0;
    const slot *previous=bc3_active;
    bc3_workspace *workspace=bc3_current_workspace;
    const slot *s=job->plan;
    const uint64_t duration=s->terms.ms*10000;
    const uint8_t *payload=job->bytes->payload;
    const uint32_t *offsets=job->offsets;
    bc3_event *rows=job->rows;
    uint64_t used=job->used;
    bc3_active=s;
    bc3_current_workspace=&job->bytes->work;
    for(size_t i=0;i<job->count;i++){
        uint64_t until;
        job->status=row_deadline(s,job->until,duration,&until);
        if(job->status)break;
        size_t start=offsets[i], length=offsets[i+1]-start;
        const uint8_t *data=length?payload+start:&empty;
        bc3_eval_serial(&rows[i],row,data,length,until);
        finish_bytes_row(&rows[i],until);
        used+=rows[i].fuel_used;
    }
    job->used=used;
    bc3_current_workspace=workspace;
    bc3_active=previous;
}

/* No team, partitioning, thread creation or condition variables. Keep
   staging even for one lane so a rejected window cannot leak output. */
static uint32_t serial_windows(slot *s,slot *c,input_batch batch,size_t count,size_t window,
                               byte_lane *bytes,bc3_event *rows,bc3_event *out,
                               bc3_progress *report,uint64_t until){
    lane job={.plan=s,.rows=rows,.until=until,.fast=report->fast};
    bc3_serial row;
    if(batch.offsets && job.fast){
        row=bc3_bind_serial(s->p->image,bytes->work.bank,s->terms.fuel);
        row.program=s->p;
        row.generation=s->terms.generation;
        row.clock_mask=batch.clock_mask;
    }
    if(batch.offsets)job.bytes=bytes;
    else job.state=c->state;
    while(report->completed<count){
        size_t first=report->completed;
        job.count=count-first<window?count-first:window;
        if(batch.offsets)job.offsets=batch.offsets+first;
        else job.input=batch.inputs+first;
        if(batch.offsets && job.fast)run_compact_window(&job,&row);
        else run_lane(&job);
        report->fuel_used=job.used;
        uint32_t status=publish_window(s,until,out,rows,job.count,report,job.status);
        if(status)return status;
    }
    return BC3_OK;
}

/* A starting estimate, not a timing claim. Aim for at most 256 KiB of
   average payload per window. General VM rows need less work per lane
   to amortize startup. Never change the caller's explicit manual window. */
static unsigned auto_shape(size_t count,size_t payload,int compact,unsigned cap,
                           uint64_t row_capacity,size_t *window){
    size_t mean=(payload+count-1)/count;
    size_t target=compact?4096:1024;
    if(mean && target>(256u<<10)/mean)target=(256u<<10)/mean;
    if(!target)target=1;
    if(*window>target)*window=target;
    if(*window>row_capacity)*window=(size_t)row_capacity;
    size_t grain=compact?256:32;
    if(mean>=1024)grain/=4;
    size_t useful=count/grain;
    if(!useful)useful=1;
    return useful<cap?(unsigned)useful:cap;
}

static uint32_t chunks(slot *s,slot *c,input_batch batch,size_t count,
                       const bc3_limits *limits,bc3_event *out,bc3_progress *report,
                       uint64_t until,uint32_t *selected){
    const uint32_t *offsets=batch.offsets;
    const int64_t *inputs=batch.inputs;
    bc3_cost cost=offsets?(bc3_cost){.status=BC3_UNKNOWN}:bc3_bound(s->p->image,s->terms.fuel);
    if((limits->flags&BC3_REQUIRE_PROOF) && cost.status!=BC3_PROVEN)return BC3_DENIED;
    /* Unknown graphs and underfunded rows still have a hard runtime cap. */
    uint64_t per_row=cost.status==BC3_PROVEN?cost.maximum_fuel:s->terms.fuel;
    if(per_row>limits->total_fuel/count)return BC3_LIMIT;
    size_t window=limits->chunk_rows<count?limits->chunk_rows:count;
    /* The caller reuses its Context's register bank. Other lanes need a
       bank each. All row allocations except the encoded list are multiples
       of 16, so rounding the whole scratch charge covers its alignment gap. */
    const int reference=(limits->flags&BC3_REFERENCE)!=0;
    const size_t state=bc3_state_size();
    const int compact=offsets && !reference && bc3_byte_fast(s->p->image);
    if(batch.clock_mask && !compact)return BC3_DENIED;
    const size_t scratch=offsets && !compact?(bc3_byte_scratch(s->p->image)+15u)&~(size_t)15u:0;
    const size_t first_lane=offsets?scratch+sizeof(byte_lane):state;
    const size_t worker=offsets?first_lane+state:state;
    uint64_t fixed=first_lane+BC3_WORKERS_MAX*(sizeof(lane)+sizeof(pthread_t));
    if(fixed>limits->workspace_bytes)return BC3_LIMIT;
    uint64_t row_capacity=(limits->workspace_bytes-fixed)/sizeof(*out);
    unsigned cap=limits->workers;
    if(selected)cap=auto_shape(count,batch.length,compact,cap,row_capacity,&window);
    if(!window || window>row_capacity)return BC3_LIMIT;
    fixed+=window*sizeof(*out);
    for(size_t i=0;i<count;i++){
        if(offsets){
            if(offsets[i+1]<offsets[i] || offsets[i+1]>batch.length ||
               offsets[i+1]-offsets[i]>s->p->max_length)return BC3_ARGUMENT;
        }else if(s->p->bits==32 && (inputs[i]<INT32_MIN || inputs[i]>INT32_MAX))return BC3_ARGUMENT;
        if(!(i%1024) && bc_runtime_engine_monotonic_ticks()>=until)return BC3_DEADLINE;
    }
    unsigned workers=lane_limit(cap,window);
    uint64_t lane_bytes=0;
    pthread_attr_t attr;
    if(workers>1){
        size_t stack,guard_size;
        if(pthread_attr_init(&attr))return BC3_LIMIT;
        if(pthread_attr_getstacksize(&attr,&stack) || pthread_attr_getguardsize(&attr,&guard_size) ||
           stack>UINT64_MAX-worker || guard_size>UINT64_MAX-worker-stack){
            pthread_attr_destroy(&attr);
            return BC3_LIMIT;
        }
        lane_bytes=worker+stack+guard_size;
        uint64_t extra=(limits->workspace_bytes-fixed)/lane_bytes;
        if(workers-1>extra)workers=(unsigned)extra+1;
        if(workers==1)pthread_attr_destroy(&attr);
    }
    /* Small compact windows reuse private staging across chunks.
       Preserve the same workspace admission and publication boundary. */
    bc3_event local_rows[16];
    int local=workers==1 && offsets && compact && window<=16;
    bc3_event *rows=local?local_rows:malloc(window*sizeof(*rows));
    size_t arena=reference?0:scratch;
    size_t storage=workers*arena+(workers-1)*state;
    unsigned char *memory=storage?malloc(storage):NULL;
    if(!rows || (storage && !memory)){
        if(workers>1)pthread_attr_destroy(&attr);
        if(!local)free(rows);
        free(memory);
        return BC3_LIMIT;
    }
    /* Allocate once before dispatch, including for the final short chunk.
       Disjoint slices live until stop_team has joined all launched workers. */
    unsigned char *states=arena?memory+workers*arena:memory;
    byte_lane bytes[BC3_WORKERS_MAX];
    if(offsets){
        for(unsigned k=0;k<workers;k++){
            bytes[k]=(byte_lane){
                .payload=batch.payload,
                .work={.bank=k?states+(k-1)*state:c->state,
                       .arena=arena?memory+k*arena:NULL,
                       .capacity=arena,.reference=reference}
            };
        }
    }

    report->fuel_reserved=count*per_row;
    report->workers=workers;
    report->workspace_bytes=fixed+(workers-1)*lane_bytes;
    report->fast=offsets?compact:(!reference && bc3_leaf_eligible(s->p->image,s->terms.fuel));
    if(selected)*selected=(uint32_t)window;
    if(workers==1){
        uint32_t status=serial_windows(s,c,batch,count,window,bytes,rows,out,report,until);
        free(memory);
        if(!local)free(rows);
        return status;
    }
    team t={.lock=PTHREAD_MUTEX_INITIALIZER,.work=PTHREAD_COND_INITIALIZER,
            .done=PTHREAD_COND_INITIALIZER};
    uint32_t status=start_team(&t,workers,&attr);
    pthread_attr_destroy(&attr);
    while(report->completed<count && !status){
        size_t first=report->completed, n=count-first;
        if(n>window)n=window;
        unsigned lanes=n<workers?(unsigned)n:workers;
        lane *jobs=t.jobs;
        for(unsigned k=0;k<lanes;k++){
            size_t lo=n*k/lanes, hi=n*(k+1)/lanes;
            jobs[k]=(lane){.plan=s,.rows=rows+lo,.count=hi-lo,.until=until,.fast=report->fast};
            if(offsets){
                jobs[k].offsets=offsets+first+lo;
                jobs[k].bytes=&bytes[k];
            }else{
                jobs[k].input=inputs+first+lo;
                jobs[k].state=k?states+(k-1)*state:c->state;
            }
        }
        status=run_window(&t,lanes,&report->fuel_used);
        status=publish_window(s,until,out,rows,n,report,status);
    }
    stop_team(&t);
    free(memory);
    free(rows);
    return status;
}

static uint32_t schedule(uint64_t context_id,uint64_t plan_id,input_batch batch,
                     size_t count,const bc3_limits *limits,bc3_event *out,
                     size_t capacity,bc3_progress *report,uint32_t *selected){
    if(!report)return BC3_ARGUMENT;
    *report=(bc3_progress){0};
    if(!limits || (!batch.inputs && !batch.offsets) || !out ||
       !count || count>BC3_BULK_MAX || capacity<count ||
       !limits->workers || limits->workers>BC3_WORKERS_MAX ||
       !limits->chunk_rows || limits->chunk_rows>BC3_CHUNK_MAX ||
       !limits->deadline_ms || limits->deadline_ms>BC3_MS_MAX ||
       limits->reserved || (limits->flags&~(BC3_REFERENCE|BC3_REQUIRE_PROOF))){
        return BC3_ARGUMENT;
    }
    if(batch.offsets && ((!batch.payload && batch.length) || batch.length>BC3_BULK_BYTES_MAX ||
                         batch.offsets[0] || batch.offsets[count]!=batch.length))return BC3_ARGUMENT;
    if(count>limits->output_bytes/sizeof(*out))return BC3_LIMIT;
    uint64_t start=bc_runtime_engine_monotonic_ticks(), duration=limits->deadline_ms*10000;
    if(start>=UINT64_MAX-duration)return BC3_DEADLINE;
    pthread_mutex_lock(&guard);
    slot *s=resolve(plan_id), *c=lookup(context_id);
    /* Pin first, then check every input outside the registry lock. */
    uint32_t status=admit(c,s,batch.inputs,0);
    pthread_mutex_unlock(&guard);
    if(!status){
        status=chunks(s,c,batch,count,limits,out,report,start+duration,selected);
        pthread_mutex_lock(&guard);
        finish(c,s);
        pthread_mutex_unlock(&guard);
    }
    return status;
}

static uint32_t bulk(uint64_t ctx,uint64_t id,const int64_t *inputs,size_t count,
                     const bc3_limits *limits,bc3_event *out,size_t capacity,bc3_progress *report){
    return schedule(ctx,id,(input_batch){.inputs=inputs},count,limits,out,capacity,report,NULL);
}

static uint32_t bulk_bytes(uint64_t ctx,uint64_t id,const uint8_t *payload,size_t length,
                           const uint32_t *offsets,size_t count,const bc3_limits *limits,
                           bc3_event *out,size_t capacity,bc3_progress *report){
    input_batch batch={.payload=payload,.length=length,.offsets=offsets};
    return schedule(ctx,id,batch,count,limits,out,capacity,report,NULL);
}

static uint32_t bulk_bytes_auto(uint64_t ctx,uint64_t id,const uint8_t *payload,size_t length,
                                const uint32_t *offsets,size_t count,const bc3_limits *limits,
                                bc3_event *out,size_t capacity,bc3_auto_progress *report){
    if(!report)return BC3_ARGUMENT;
    *report=(bc3_auto_progress){0};
    input_batch batch={.payload=payload,.length=length,.offsets=offsets};
    return schedule(ctx,id,batch,count,limits,out,capacity,&report->progress,&report->chunk_rows);
}

static uint32_t bulk_bytes_policy(uint64_t ctx,uint64_t id,const uint8_t *payload,size_t length,
                                  const uint32_t *offsets,size_t count,const bc3_limits *limits,
                                  uint32_t policy,bc3_event *out,size_t capacity,bc3_progress *report){
    if(policy==BC3_DEADLINE_STRICT)
        return bulk_bytes(ctx,id,payload,length,offsets,count,limits,out,capacity,report);
    if(!report)return BC3_ARGUMENT;
    *report=(bc3_progress){0};
    if(!limits || limits->workers!=1 || (limits->flags&BC3_REFERENCE) ||
       (policy!=BC3_DEADLINE_BALANCED && policy!=BC3_DEADLINE_THROUGHPUT))return BC3_ARGUMENT;
    input_batch batch={.payload=payload,.length=length,.offsets=offsets,
                       .clock_mask=policy/BC3_DEADLINE_STRICT-1};
    return schedule(ctx,id,batch,count,limits,out,capacity,report,NULL);
}
