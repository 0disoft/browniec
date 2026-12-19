/* Publication is serialized per route. Never hold the route mutex across
   execution, proof analysis, allocation or destruction of a snapshot. */
struct bc5_route {
    pthread_mutex_t mutex;
    bc5_pipeline *active,*candidate,*previous;
    uint64_t latest;
};

static uint64_t generation_of(const bc5_pipeline *p){
    return p?p->stages[0].plan->grant.generation:0;
}
static uint64_t revoked_mask(const bc5_pipeline *p){
    uint64_t mask=0;
    for(size_t i=0;i<p->count;i++){
        const bc5_plan *plan=p->stages[i].plan;
        if(plan->grant.generation<=atomic_load(&plan->image->revoked))mask|=UINT64_C(1)<<i;
    }
    return mask;
}
static uint32_t snapshot_open(const bc5_stage *stages,size_t count,bc5_pipeline **out){
    if(!count || count>BC5_STAGE_MAX || !stages || !stages[0].plan)return BC5_ARGUMENT;
    for(size_t i=1;i<count;i++){
        if(!stages[i].plan || stages[i].plan->grant.generation!=stages[0].plan->grant.generation)
            return BC5_ARGUMENT;
    }
    return open_stages(stages,count,out);
}
static int compatible(const bc5_pipeline *a,const bc5_pipeline *b){
    const bc5_descriptor *x=&a->stages[0].plan->image->desc,*y=&b->stages[0].plan->image->desc;
    if(x->count!=y->count || a->stages[a->count-1].plan->image->desc.output!=
       b->stages[b->count-1].plan->image->desc.output)return 0;
    for(size_t i=0;i<x->count;i++)
        if(x->fields[i].type!=y->fields[i].type || strcmp(x->fields[i].name,y->fields[i].name))return 0;
    return 1;
}
static uint32_t route_create(const bc5_stage *stages,size_t count,bc5_route **out){
    if(!out)return BC5_ARGUMENT;
    bc5_pipeline *initial;
    uint32_t status=snapshot_open(stages,count,&initial);
    if(status)return status;
    bc5_route *r=calloc(1,sizeof *r);
    if(!r || pthread_mutex_init(&r->mutex,NULL)){
        free(r);
        pipeline_close(initial);
        return BC5_LIMIT;
    }
    r->active=initial;
    r->latest=generation_of(initial);
    *out=r;
    return BC5_OK;
}
static void route_close(bc5_route *r){
    if(!r)return;
    pipeline_close(r->active);
    pipeline_close(r->candidate);
    pipeline_close(r->previous);
    pthread_mutex_destroy(&r->mutex);
    free(r);
}
static uint32_t route_stage(bc5_route *r,uint64_t expected,const bc5_stage *stages,size_t count){
    if(!r)return BC5_ARGUMENT;
    bc5_pipeline *next;
    uint32_t status=snapshot_open(stages,count,&next);
    if(status)return status;
    pthread_mutex_lock(&r->mutex);
    if(expected!=generation_of(r->active) || r->candidate || generation_of(next)<=r->latest)
        status=BC5_DENIED;
    else if(!compatible(r->active,next))status=BC5_ARGUMENT;
    else if(revoked_mask(next))status=BC5_REVOKED;
    else{
        r->candidate=next;
        r->latest=generation_of(next);
    }
    pthread_mutex_unlock(&r->mutex);
    if(status)pipeline_close(next);
    return status;
}
static uint32_t route_discard(bc5_route *r,uint64_t candidate){
    if(!r || !candidate)return BC5_ARGUMENT;
    pthread_mutex_lock(&r->mutex);
    bc5_pipeline *drop=NULL;
    if(generation_of(r->candidate)==candidate){
        drop=r->candidate;
        r->candidate=NULL;
    }
    pthread_mutex_unlock(&r->mutex);
    if(!drop)return BC5_DENIED;
    pipeline_close(drop);
    return BC5_OK;
}
static uint32_t route_publish(bc5_route *r,uint64_t expected,uint64_t candidate){
    if(!r || !candidate)return BC5_ARGUMENT;
    uint32_t status=BC5_OK;
    bc5_pipeline *drop=NULL;
    pthread_mutex_lock(&r->mutex);
    if(generation_of(r->active)!=expected || generation_of(r->candidate)!=candidate)status=BC5_DENIED;
    else if(revoked_mask(r->candidate))status=BC5_REVOKED;
    else{
        drop=r->previous;
        r->previous=r->active;
        r->active=r->candidate;
        r->candidate=NULL;
    }
    pthread_mutex_unlock(&r->mutex);
    pipeline_close(drop);
    return status;
}
static uint32_t route_acquire(bc5_route *r,bc5_pipeline **out){
    if(!r || !out)return BC5_ARGUMENT;
    pthread_mutex_lock(&r->mutex);
    uint32_t status=revoked_mask(r->active)?BC5_REVOKED:BC5_OK;
    if(!status){
        atomic_fetch_add(&r->active->refs,1);
        *out=r->active;
    }
    pthread_mutex_unlock(&r->mutex);
    return status;
}
static void revision_info(const bc5_pipeline *p,bc5_revision *out){
    if(!p)return;
    out->generation=generation_of(p);
    out->count=p->count;
    out->revoked_mask=revoked_mask(p);
    for(size_t i=0;i<p->count;i++)memcpy(out->digests[i],p->stages[i].plan->grant.digest,64);
}
static uint32_t route_inspect(bc5_route *r,bc5_route_info *out){
    if(!r || !out)return BC5_ARGUMENT;
    memset(out,0,sizeof *out);
    pthread_mutex_lock(&r->mutex);
    revision_info(r->active,&out->active);
    revision_info(r->candidate,&out->candidate);
    revision_info(r->previous,&out->previous);
    out->latest=r->latest;
    pthread_mutex_unlock(&r->mutex);
    return BC5_OK;
}
static uint32_t route_rollback(bc5_route *r,uint64_t expected,const bc5_approval *grants,size_t count){
    if(!r || !grants || !count || count>BC5_STAGE_MAX)return BC5_ARGUMENT;
    pthread_mutex_lock(&r->mutex);
    bc5_pipeline *old=r->previous;
    if(generation_of(r->active)!=expected || r->candidate || !old ||
       old->count!=count || grants[0].generation<=r->latest){
        pthread_mutex_unlock(&r->mutex);
        return BC5_DENIED;
    }
    atomic_fetch_add(&old->refs,1);
    pthread_mutex_unlock(&r->mutex);

    bc5_stage stages[BC5_STAGE_MAX]={0};
    uint32_t status=BC5_OK;
    for(size_t i=0;i<count;i++){
        const bc5_stage *s=old->stages+i;
        bc5_plan *prior=s->plan;
        stages[i].limits=s->limits;
        if(prior->minimum_fuel)
            status=approve_ranges(prior->image,grants+i,prior->ranges,prior->count,&stages[i].plan);
        else status=approve(prior->image,grants+i,&stages[i].plan);
        if(status)break;
    }
    bc5_pipeline *next=NULL;
    if(!status)status=snapshot_open(stages,count,&next);
    for(size_t i=0;i<count;i++)drop_plan(stages[i].plan);
    if(!status){
        pthread_mutex_lock(&r->mutex);
        if(generation_of(r->active)!=expected || r->candidate || r->previous!=old ||
           generation_of(next)<=r->latest)status=BC5_DENIED;
        else if(revoked_mask(next))status=BC5_REVOKED;
        else{
            r->previous=r->active;
            r->active=next;
            r->latest=generation_of(next);
        }
        pthread_mutex_unlock(&r->mutex);
        if(status)pipeline_close(next);
        else pipeline_close(old); /* former route reference */
    }
    pipeline_close(old); /* local reference */
    return status;
}

static uint32_t enable_stage(const bc5_pipeline *p,size_t index){
    if(!p || index>=p->count)return BC5_ARGUMENT;
    return telemetry_enable(p->stages[index].plan);
}
static uint32_t read_stage(const bc5_pipeline *p,size_t index,bc5_counters *out){
    if(!p || index>=p->count)return BC5_ARGUMENT;
    return telemetry_read(p->stages[index].plan,out);
}
