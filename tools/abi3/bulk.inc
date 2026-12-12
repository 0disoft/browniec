/* Registry-private Linux scheduler. No guest calls under guard. One pinned
   Plan per request, one disjoint VM store and contiguous row range per lane. */
#include <sched.h>

typedef struct {
    slot *plan;
    void *state;
    const int64_t *input;
    bc3_event *rows;
    size_t count;
    uint64_t until, used;
    uint32_t fast, status;
} lane;

static void *run_lane(void *arg){
    lane *job=arg;
    slot *s=job->plan;
    slot local={.state=job->state};
    active=s;
    for(size_t i=0;i<job->count;i++){
        if(bc3_revoked()){
            job->status=BC3_REVOKED;
            break;
        }
        uint64_t now=bc_runtime_engine_monotonic_ticks();
        if(now>=job->until){
            job->status=BC3_DEADLINE;
            break;
        }
        uint64_t duration=s->terms.ms*10000;
        uint64_t until=duration<job->until-now?now+duration:job->until;
        bc3_event e=evaluate_row(s,&local,job->input[i],until,job->fast);
        job->used+=e.fuel_used;
        job->rows[i]=e;
    }
    active=NULL;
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
    cpu_set_t cpus;
    unsigned n=sched_getaffinity(0,sizeof cpus,&cpus)==0?(unsigned)CPU_COUNT(&cpus):1;
    if(!n)n=1;
    if(n>requested)n=requested;
    if(n>chunk)n=(unsigned)chunk;
    return n;
}

static uint32_t chunks(slot *s,slot *c,const int64_t *inputs,size_t count,
                       const bc3_limits *limits,bc3_event *out,bc3_progress *report,
                       uint64_t until,pthread_attr_t *attr){
    bc3_cost cost=bc3_bound(s->p->image,s->terms.fuel);
    if((limits->flags&BC3_REQUIRE_PROOF) && cost.status!=BC3_PROVEN)return BC3_DENIED;
    /* Unknown graphs and underfunded rows still have a hard runtime cap. */
    uint64_t per_row=cost.status==BC3_PROVEN?cost.maximum_fuel:s->terms.fuel;
    if(per_row>limits->total_fuel/count)return BC3_LIMIT;
    size_t window=limits->chunk_rows<count?limits->chunk_rows:count;
    size_t stack,guard_size;
    if(pthread_attr_getstacksize(attr,&stack) || pthread_attr_getguardsize(attr,&guard_size))
        return BC3_LIMIT;
    size_t state=bc3_state_size();
    uint64_t fixed=window*sizeof(*out)+state+BC3_WORKERS_MAX*(sizeof(lane)+sizeof(pthread_t));
    if(fixed>limits->workspace_bytes ||
       stack>UINT64_MAX-state ||
       guard_size>UINT64_MAX-state-stack){
        return BC3_LIMIT;
    }
    uint64_t lane_bytes=state+stack+guard_size;
    uint64_t extra=(limits->workspace_bytes-fixed)/lane_bytes;
    unsigned workers=lane_limit(limits->workers,window);
    if(workers-1>extra)workers=(unsigned)extra+1;
    for(size_t i=0;i<count;i++){
        if(s->p->bits==32 && (inputs[i]<INT32_MIN || inputs[i]>INT32_MAX))return BC3_ARGUMENT;
        if(!(i%1024) && bc_runtime_engine_monotonic_ticks()>=until)return BC3_DEADLINE;
    }
    bc3_event *rows=malloc(window*sizeof(*rows));
    unsigned char *states=workers>1?malloc((workers-1)*state):NULL;
    if(!rows || (workers>1 && !states)){
        free(rows);
        free(states);
        return BC3_LIMIT;
    }

    report->fuel_reserved=count*per_row;
    report->workers=workers;
    report->workspace_bytes=fixed+(workers-1)*lane_bytes;
    report->fast=!(limits->flags&BC3_REFERENCE) && bc3_leaf_eligible(s->p->image,s->terms.fuel);
    team t={.lock=PTHREAD_MUTEX_INITIALIZER,.work=PTHREAD_COND_INITIALIZER,
            .done=PTHREAD_COND_INITIALIZER};
    uint32_t status=start_team(&t,workers,attr);
    while(report->completed<count && !status){
        size_t first=report->completed, n=count-first;
        if(n>window)n=window;
        unsigned lanes=n<workers?(unsigned)n:workers;
        lane *jobs=t.jobs;
        for(unsigned k=0;k<lanes;k++){
            size_t lo=n*k/lanes, hi=n*(k+1)/lanes;
            jobs[k]=(lane){.plan=s,.state=k?states+(k-1)*state:c->state,
                           .input=inputs+first+lo,.rows=rows+lo,.count=hi-lo,
                           .until=until,.fast=report->fast};
        }
        status=run_window(&t,lanes,&report->fuel_used);
        /* Revoke and commit serialize exactly as in the 64-row API. */
        pthread_mutex_lock(&guard);
        if(plan_revoked(s)){
            status=BC3_REVOKED;
        }else if(bc_runtime_engine_monotonic_ticks()>=until){
            status=BC3_DEADLINE;
        }
        if(!status){
            memcpy(out+first,rows,n*sizeof(*rows));
            report->completed+=n;
        }
        pthread_mutex_unlock(&guard);
    }
    stop_team(&t);
    free(states);
    free(rows);
    return status;
}

static uint32_t bulk(uint64_t context_id,uint64_t plan_id,const int64_t *inputs,
                     size_t count,const bc3_limits *limits,bc3_event *out,
                     size_t capacity,bc3_progress *report){
    if(!report)return BC3_ARGUMENT;
    *report=(bc3_progress){0};
    if(!limits || !inputs || !out ||
       !count || count>BC3_BULK_MAX || capacity<count ||
       !limits->workers || limits->workers>BC3_WORKERS_MAX ||
       !limits->chunk_rows || limits->chunk_rows>BC3_CHUNK_MAX ||
       !limits->deadline_ms || limits->deadline_ms>BC3_MS_MAX ||
       limits->reserved || (limits->flags&~(BC3_REFERENCE|BC3_REQUIRE_PROOF))){
        return BC3_ARGUMENT;
    }
    if(count>limits->output_bytes/sizeof(*out))return BC3_LIMIT;
    uint64_t start=bc_runtime_engine_monotonic_ticks(), duration=limits->deadline_ms*10000;
    if(start>=UINT64_MAX-duration)return BC3_DEADLINE;
    pthread_attr_t attr;
    if(pthread_attr_init(&attr))return BC3_LIMIT;
    pthread_mutex_lock(&guard);
    slot *s=resolve(plan_id), *c=lookup(context_id);
    /* Pin first, then check every input outside the registry lock. */
    uint32_t status=admit(c,s,inputs,0);
    pthread_mutex_unlock(&guard);
    if(!status){
        status=chunks(s,c,inputs,count,limits,out,report,start+duration,&attr);
        pthread_mutex_lock(&guard);
        finish(c,s);
        pthread_mutex_unlock(&guard);
    }
    pthread_attr_destroy(&attr);
    return status;
}
