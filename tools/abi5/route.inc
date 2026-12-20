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
static uint32_t input_changes(const bc5_descriptor *x,const bc5_descriptor *y){
    if(x->count!=y->count)return BC5_CHANGED_INPUTS;
    for(size_t i=0;i<x->count;i++)
        if(x->fields[i].type!=y->fields[i].type || strcmp(x->fields[i].name,y->fields[i].name))
            return BC5_CHANGED_INPUTS;
    return 0;
}
static uint32_t interface_changes(const bc5_pipeline *a,const bc5_pipeline *b){
    return input_changes(&a->stages[0].plan->image->desc,&b->stages[0].plan->image->desc) |
        (a->stages[a->count-1].plan->image->desc.output!=b->stages[b->count-1].plan->image->desc.output
            ?BC5_CHANGED_OUTPUT:0);
}
static int by_layout_name(const void *a,const void *b){
    return strcmp(((const bc5_layout *)a)->name,((const bc5_layout *)b)->name);
}
static int same_layouts(bc5_catalog *a,bc5_catalog *b){
    if(a->count!=b->count || a->field_count!=b->field_count)return 0;
    qsort(a->layouts,a->count,sizeof(bc5_layout),by_layout_name);
    qsort(b->layouts,b->count,sizeof(bc5_layout),by_layout_name);
    for(size_t i=0;i<a->count;i++){
        const bc5_layout *x=a->layouts+i,*y=b->layouts+i;
        if(strcmp(x->name,y->name) || x->width!=y->width || x->count!=y->count)return 0;
        for(size_t j=0;j<x->count;j++){
            const bc5_wire_field *u=a->fields+x->first+j,*v=b->fields+y->first+j;
            if(strcmp(u->name,v->name) || u->offset!=v->offset ||
               u->type!=v->type || u->big_endian!=v->big_endian)return 0;
        }
    }
    return 1;
}
/* Missing stages have an empty catalog. Allocate only during review. */
static uint32_t compare_layouts(const bc5_image *a,const bc5_image *b,uint32_t *changes){
    if(a==b)return BC5_OK;
    bc5_catalog *pair=calloc(2,sizeof *pair);
    if(!pair)return BC5_LIMIT;
    uint32_t status=a?describe_layouts(a,pair):BC5_OK;
    if(!status && b)status=describe_layouts(b,pair+1);
    if(!status && !same_layouts(pair,pair+1))*changes|=BC5_CHANGED_LAYOUTS;
    free(pair);
    return status;
}
static uint32_t compare_images(const bc5_image *a,const bc5_image *b,uint32_t *changes){
    if(!a || !b || !changes)return BC5_ARGUMENT;
    *changes=input_changes(&a->desc,&b->desc) | (a->desc.output!=b->desc.output?BC5_CHANGED_OUTPUT:0);
    return compare_layouts(a,b,changes);
}
static int same_limits(bc5_limits a,bc5_limits b){
    return a.fuel==b.fuel && a.deadline_ms==b.deadline_ms && a.input_bytes==b.input_bytes;
}
static int same_policy(const bc5_stage *a,const bc5_stage *b){
    const bc5_plan *x=a->plan,*y=b->plan;
    if(!same_limits(a->limits,b->limits) || !same_limits(x->grant.limits,y->grant.limits) ||
       !!x->minimum_fuel!=!!y->minimum_fuel || x->count!=y->count)return 0;
    for(size_t i=0;i<x->count;i++){
        bc5_range r=x->ranges[i];
        size_t j=0;
        while(j<y->count && y->ranges[j].field!=r.field)j++;
        if(j==y->count || y->ranges[j].minimum!=r.minimum || y->ranges[j].maximum!=r.maximum)return 0;
    }
    return 1;
}
static uint32_t snapshot_changes(const bc5_pipeline *a,const bc5_pipeline *b,uint32_t *changes){
    *changes=interface_changes(a,b);
    for(size_t i=0;i<a->count || i<b->count;i++){
        const bc5_stage *x=i<a->count?a->stages+i:NULL,*y=i<b->count?b->stages+i:NULL;
        if(!x || !y || !same_policy(x,y))*changes|=BC5_CHANGED_POLICY;
        uint32_t status=compare_layouts(x?x->plan->image:NULL,y?y->plan->image:NULL,changes);
        if(status)return status;
    }
    return BC5_OK;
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
static int can_stage(const bc5_route *r,uint64_t expected,const bc5_pipeline *next){
    return expected==generation_of(r->active) && !r->candidate && generation_of(next)>r->latest;
}
static uint32_t stage_checked(bc5_route *r,uint64_t expected,const bc5_stage *stages,size_t count,
                              uint32_t *changes){
    if(!r)return BC5_ARGUMENT;
    bc5_pipeline *next,*base=NULL;
    uint32_t status=snapshot_open(stages,count,&next);
    if(status)return status;
    pthread_mutex_lock(&r->mutex);
    if(changes && can_stage(r,expected,next)){
        base=r->active;
        atomic_fetch_add(&base->refs,1);
        pthread_mutex_unlock(&r->mutex);
        status=snapshot_changes(base,next,changes);
        pthread_mutex_lock(&r->mutex);
    }
    if(!can_stage(r,expected,next)){
        status=BC5_DENIED;
        if(changes)*changes=0;
    }else if(!status){
        uint32_t flags=changes?*changes:interface_changes(r->active,next);
        if(flags & (BC5_CHANGED_INPUTS|BC5_CHANGED_OUTPUT|BC5_CHANGED_LAYOUTS))status=BC5_ARGUMENT;
        else if(revoked_mask(next))status=BC5_REVOKED;
        else{
            r->candidate=next;
            r->latest=generation_of(next);
        }
    }
    pthread_mutex_unlock(&r->mutex);
    pipeline_close(base);
    if(status)pipeline_close(next);
    return status;
}
static uint32_t route_stage(bc5_route *r,uint64_t expected,const bc5_stage *stages,size_t count){
    return stage_checked(r,expected,stages,count,NULL);
}
static uint32_t stage_strict(bc5_route *r,uint64_t expected,const bc5_stage *stages,size_t count,
                             uint32_t *changes){
    if(!changes)return BC5_ARGUMENT;
    *changes=0;
    return stage_checked(r,expected,stages,count,changes);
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
