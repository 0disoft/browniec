/* Host orchestration only. Each stage and frame uses the same approved
   row path, including ranges, revocation, Fuel and absolute deadlines. */
struct bc5_pipeline {
    _Atomic size_t refs;
    size_t count,words;
    uint64_t milliseconds;
    bc5_stage stages[BC5_STAGE_MAX];
};

static uint32_t stage_status(const bc5_plan *plan,const bc5_limits *limits){
    uint32_t status=admit(0,plan,limits);
    if(status)return status;
    return plan->grant.generation<=atomic_load(&plan->image->revoked)?BC5_REVOKED:BC5_OK;
}
static uint32_t open_stages(const bc5_stage *stages,size_t count,bc5_pipeline **out){
    if(!stages || !out || !count || count>BC5_STAGE_MAX)return BC5_ARGUMENT;
    bc5_pipeline spec={.count=count,.milliseconds=BC5_MS_MAX};
    uint64_t fuel=0;
    for(size_t i=0;i<count;i++){
        bc5_stage s=stages[i];
        uint32_t status=stage_status(s.plan,&s.limits);
        if(status)return status;
        const bc5_image *im=s.plan->image;
        if(i && (im->desc.count!=1 ||
                 im->desc.fields[0].type!=spec.stages[i-1].plan->image->desc.output))
            return BC5_ARGUMENT;
        fuel+=s.limits.fuel;
        if(fuel>BC5_FUEL_MAX)return BC5_LIMIT;
        if(s.limits.deadline_ms<spec.milliseconds)spec.milliseconds=s.limits.deadline_ms;
        if(im->scratch.words>spec.words)spec.words=im->scratch.words;
        spec.stages[i]=s;
    }
    bc5_pipeline *p=malloc(sizeof *p);
    if(!p)return BC5_LIMIT;
    *p=spec;
    atomic_init(&p->refs,1);
    for(size_t i=0;i<count;i++)atomic_fetch_add(&p->stages[i].plan->refs,1);
    *out=p;
    return BC5_OK;
}
static uint32_t pipeline_open(const bc5_stage *stages,size_t count,bc5_pipeline **out){
    if(count<2)return BC5_ARGUMENT;
    return open_stages(stages,count,out);
}
static void pipeline_close(bc5_pipeline *p){
    if(!p || atomic_fetch_sub(&p->refs,1)!=1)return;
    for(size_t i=0;i<p->count;i++)drop_plan(p->stages[i].plan);
    free(p);
}
static uint32_t pipeline_batch(const bc5_pipeline *p,const bc5_row *rows,size_t count,
        bc5_pipeline_result *out,size_t capacity,size_t *completed){
    if(!completed)return BC5_ARGUMENT;
    *completed=0;
    if(!p || (count && (!rows || !out)))return BC5_ARGUMENT;
    if(count>capacity || count>BC5_BATCH_MAX)return BC5_LIMIT;
    if(!count)return BC5_OK;
    const uint64_t until=deadline_after(p->milliseconds);
    uint64_t scratch[p->words];
    for(size_t i=0;i<count;i++){
        bc5_row row=rows[i];
        bc5_pipeline_result result={0};
        for(size_t j=0;j<p->count;j++){
            const bc5_stage *stage=p->stages+j;
            bc5_result *event=result.stages+j;
            uint32_t status=run_row(0,stage->plan,&stage->limits,row.data,row.size,event,scratch,until);
            if(status)return status;
            result.count++;
            if(event->outcome!=BC5_RETURN)break;
            row=(bc5_row){(const uint8_t *)&event->value,BC5_CELL_BYTES};
        }
        out[i]=result;
        *completed=i+1;
    }
    return BC5_OK;
}
static uint32_t pipeline_execute(const bc5_pipeline *p,const uint8_t *data,size_t n,bc5_pipeline_result *out){
    bc5_row row={data,n};
    size_t done;
    return pipeline_batch(p,&row,1,out,1,&done);
}

struct bc5_stream {
    bc5_plan *plan;
    bc5_limits limits;
    uint64_t until,index;
    uint32_t state,detail,status;
    size_t header_bytes,size,filled;
    uint8_t header[4];
    uint64_t storage[];
};
static uint32_t stream_open(bc5_plan *plan,const bc5_limits *limits,bc5_stream **out){
    if(!out)return BC5_ARGUMENT;
    uint32_t status=stage_status(plan,limits);
    if(status)return status;
    uint64_t until=deadline_after(limits->deadline_ms);
    if(!until)return BC5_DEADLINE;
    bc5_stream *s=malloc(sizeof *s+plan->image->scratch.words*sizeof(uint64_t)+limits->input_bytes);
    if(!s)return BC5_LIMIT;
    *s=(bc5_stream){.plan=plan,.limits=*limits,.until=until};
    atomic_fetch_add(&plan->refs,1);
    *out=s;
    return BC5_OK;
}
static void stream_close(bc5_stream *s){
    if(s){drop_plan(s->plan);free(s);}
}
static uint32_t stream_progress(bc5_stream *s,bc5_progress *p,uint32_t state,
                                uint32_t status,uint32_t detail){
    p->index=s->index;
    p->state=s->state=state;
    p->detail=s->detail=detail;
    return s->status=status;
}
static uint32_t stream_feed(bc5_stream *s,const uint8_t *data,size_t n,uint32_t final,
        bc5_result *out,size_t capacity,bc5_progress *p){
    if(!p)return BC5_ARGUMENT;
    *p=(bc5_progress){0};
    if(!s || (!data && n) || (!out && capacity) || final>1)return BC5_ARGUMENT;
    if(capacity>BC5_BATCH_MAX)return BC5_LIMIT;
    if(s->state==BC5_COMPLETE || s->state==BC5_STOPPED){
        stream_progress(s,p,s->state,s->status,s->detail);
        return s->state==BC5_COMPLETE && n?BC5_ARGUMENT:s->status;
    }
    uint8_t *payload=(uint8_t *)(s->storage+s->plan->image->scratch.words);
    for(;;){
        if(bc_runtime_engine_monotonic_ticks()>=s->until)
            return stream_progress(s,p,BC5_STOPPED,BC5_DEADLINE,0);
        if(s->plan->grant.generation<=atomic_load(&s->plan->image->revoked))
            return stream_progress(s,p,BC5_STOPPED,BC5_REVOKED,0);
        if(s->header_bytes<4){
            while(s->header_bytes<4 && p->consumed<n)
                s->header[s->header_bytes++]=data[p->consumed++];
            if(s->header_bytes<4){
                if(!final)return stream_progress(s,p,BC5_NEED_INPUT,BC5_OK,0);
                if(s->header_bytes)return stream_progress(s,p,BC5_STOPPED,BC5_ARGUMENT,BC5_SHORT_HEADER);
                return stream_progress(s,p,BC5_COMPLETE,BC5_OK,0);
            }
            uint32_t size;
            memcpy(&size,s->header,sizeof size); /* Linux AMD64, little endian */
            if(size>s->limits.input_bytes)
                return stream_progress(s,p,BC5_STOPPED,BC5_LIMIT,BC5_OVERSIZED);
            s->size=size;
        }
        size_t take=s->size-s->filled;
        if(take>n-p->consumed)take=n-p->consumed;
        if(take){
            memcpy(payload+s->filled,data+p->consumed,take);
            s->filled+=take;
            p->consumed+=take;
        }
        if(s->filled<s->size){
            if(final)return stream_progress(s,p,BC5_STOPPED,BC5_ARGUMENT,BC5_SHORT_PAYLOAD);
            return stream_progress(s,p,BC5_NEED_INPUT,BC5_OK,0);
        }
        if(p->produced==capacity)return stream_progress(s,p,BC5_NEED_OUTPUT,BC5_OK,0);
        uint32_t status=run_row(0,s->plan,&s->limits,payload,s->size,out+p->produced,s->storage,s->until);
        if(status)return stream_progress(s,p,BC5_STOPPED,status,0);
        p->produced++;
        s->index++;
        s->header_bytes=s->filled=s->size=0;
    }
}
