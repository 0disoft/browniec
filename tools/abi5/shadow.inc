/* One session per host worker and generation pair. Only snapshots and
   aggregate counters survive a call. Publication remains explicit. */
struct bc5_shadow {
    bc5_pipeline *active,*candidate;
    bc5_shadow_report report;
};

static uint32_t shadow_acquire(bc5_route *r,uint64_t active_gen,uint64_t candidate_gen,bc5_shadow **out){
    if(!r || !out || !active_gen || !candidate_gen)return BC5_ARGUMENT;
    bc5_shadow *s=calloc(1,sizeof *s);
    if(!s)return BC5_LIMIT;
    uint32_t status=BC5_OK;
    pthread_mutex_lock(&r->mutex);
    if(generation_of(r->active)!=active_gen || generation_of(r->candidate)!=candidate_gen)
        status=BC5_DENIED;
    else if(revoked_mask(r->active) || revoked_mask(r->candidate))status=BC5_REVOKED;
    else{
        s->active=r->active;
        s->candidate=r->candidate;
        atomic_fetch_add(&s->active->refs,1);
        atomic_fetch_add(&s->candidate->refs,1);
    }
    pthread_mutex_unlock(&r->mutex);
    if(status){free(s);return status;}
    s->report.active=active_gen;
    s->report.candidate=candidate_gen;
    *out=s;
    return BC5_OK;
}

static void shadow_close(bc5_shadow *s){
    if(!s)return;
    pipeline_close(s->active);
    pipeline_close(s->candidate);
    free(s);
}

static uint32_t shadow_read(const bc5_shadow *s,bc5_shadow_report *out){
    if(!s || !out)return BC5_ARGUMENT;
    *out=s->report;
    return BC5_OK;
}

static uint64_t thread_cpu_ns(void){
    struct timespec now;
    if(clock_gettime(CLOCK_THREAD_CPUTIME_ID,&now))return UINT64_MAX;
    return (uint64_t)now.tv_sec*1000000000+now.tv_nsec;
}

static void compare_events(bc5_shadow_report *report,const bc5_pipeline_result *a,
                           const bc5_pipeline_result *b){
    const bc5_result *x=&a->stages[a->count-1],*y=&b->stages[b->count-1];
    size_t left=x->outcome==BC5_RETURN?0:a->count;
    size_t right=y->outcome==BC5_RETURN?0:b->count;
    if(left!=right)report->failure_stage_changes++;
    // Route admission guarantees equal final output types. Offsets,
    // generation and Fuel are outside the compare/1 result identity.
    if(x->outcome==y->outcome && x->error==y->error && !strcmp(x->reason,y->reason) &&
       (x->outcome!=BC5_RETURN || x->value==y->value))report->matched++;
    else report->different++;
}

static uint32_t shadow_execute(bc5_shadow *s,const uint8_t *data,size_t n,bc5_deliver deliver,void *context){
    if(!s || !deliver || (!data && n))return BC5_ARGUMENT;
    bc5_pipeline_result first,second;
    bc5_shadow_report *report=&s->report;
    uint32_t status=pipeline_execute(s->active,data,n,&first);
    if(status){
        report->incomparable++;
        report->active_errors++;
        return status;
    }
    uint64_t ms=deliver(context,&first);
    if(!ms){report->skipped++;return BC5_OK;}
    const bc5_pipeline *p=s->candidate;
    if(ms>p->milliseconds)ms=p->milliseconds;
    uint64_t start=thread_cpu_ns();
    uint64_t until=deadline_after(ms);
    uint64_t scratch[p->words];
    status=revoked_mask(p)?BC5_REVOKED:
        pipeline_row(p,(bc5_row){data,n},&second,scratch,until);
    uint64_t end=thread_cpu_ns();
    if(end==UINT64_MAX || end<start)report->clock_errors++;
    else report->candidate_cpu_ns+=end-start;
    if(status){
        report->incomparable++;
        if(status==BC5_DEADLINE)report->candidate_deadlines++;
        if(status==BC5_REVOKED)report->candidate_revocations++;
    }else compare_events(report,&first,&second);
    return BC5_OK;
}

static uint32_t shadow_publish(bc5_route *r,const bc5_shadow *s){
    if(!s)return BC5_ARGUMENT;
    return publish_pair(r,s->report.active,s->report.candidate,s->candidate);
}
