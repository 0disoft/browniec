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
static uint64_t revoked_mask(const bc5_pipeline *p){
    uint64_t mask=0;
    for(size_t i=0;i<p->count;i++){
        const bc5_plan *plan=p->stages[i].plan;
        if(plan->grant.generation<=atomic_load(&plan->image->revoked))mask|=UINT64_C(1)<<i;
    }
    return mask;
}
static uint32_t pipeline_row(const bc5_pipeline *p,bc5_row row,bc5_pipeline_result *out,
                              uint64_t *scratch,uint64_t until){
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
    *out=result;
    return BC5_OK;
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
        uint32_t status=pipeline_row(p,rows[i],out+i,scratch,until);
        if(status)return status;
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
    bc5_pipeline *pipeline;
    bc5_plan *plan;
    bc5_limits limits;
    uint64_t until,index;
    uint32_t state,detail,status;
    size_t header_bytes,size,filled;
    uint8_t header[4];
    uint64_t storage[];
};
static uint32_t open_frames(bc5_pipeline *pipeline,bc5_plan *plan,const bc5_limits *limits,bc5_stream **out){
    size_t words=pipeline?pipeline->words:plan->image->scratch.words;
    uint64_t until=deadline_after(pipeline?pipeline->milliseconds:limits->deadline_ms);
    if(!until)return BC5_DEADLINE;
    bc5_stream *s=malloc(sizeof *s+words*sizeof(uint64_t)+limits->input_bytes);
    if(!s)return BC5_LIMIT;
    *s=(bc5_stream){.pipeline=pipeline,.plan=plan,.limits=*limits,.until=until};
    if(pipeline)atomic_fetch_add(&pipeline->refs,1);
    else atomic_fetch_add(&plan->refs,1);
    *out=s;
    return BC5_OK;
}
static uint32_t stream_open(bc5_plan *plan,const bc5_limits *limits,bc5_stream **out){
    if(!out)return BC5_ARGUMENT;
    uint32_t status=stage_status(plan,limits);
    if(status)return status;
    return open_frames(NULL,plan,limits,out);
}
static uint32_t pipeline_stream_open(bc5_pipeline *p,bc5_stream **out){
    if(!p || !out)return BC5_ARGUMENT;
    if(revoked_mask(p))return BC5_REVOKED;
    return open_frames(p,p->stages[0].plan,&p->stages[0].limits,out);
}
static void stream_close(bc5_stream *s){
    if(!s)return;
    if(s->pipeline)pipeline_close(s->pipeline);
    else drop_plan(s->plan);
    free(s);
}
static uint32_t stream_progress(bc5_stream *s,bc5_progress *p,uint32_t state,
                                uint32_t status,uint32_t detail){
    p->index=s->index;
    p->state=s->state=state;
    p->detail=s->detail=detail;
    return s->status=status;
}
static int disjoint_buffers(const void *a,size_t n,const void *b,size_t m){
    uintptr_t x=(uintptr_t)a,y=(uintptr_t)b;
    return x<=y ? y-x>=n : x-y>=m;
}
static uint32_t feed_frames(bc5_stream *s,const uint8_t *data,size_t n,uint32_t final,
        void *out,size_t capacity,bc5_progress *p,int pipeline){
    if(!p)return BC5_ARGUMENT;
    *p=(bc5_progress){0};
    if(!s || !!s->pipeline!=pipeline || (!data && n) || (!out && capacity) || final>1)return BC5_ARGUMENT;
    if(capacity>BC5_BATCH_MAX)return BC5_LIMIT;
    if(s->state==BC5_COMPLETE || s->state==BC5_STOPPED){
        stream_progress(s,p,s->state,s->status,s->detail);
        return s->state==BC5_COMPLETE && n?BC5_ARGUMENT:s->status;
    }
    const size_t output_size=capacity*(pipeline?sizeof(bc5_pipeline_result):sizeof(bc5_result));
    const int borrow=capacity && disjoint_buffers(data,n,out,output_size);
    uint8_t *payload=(uint8_t *)(s->storage+(pipeline?s->pipeline->words:s->plan->image->scratch.words));
    for(;;){
        if(bc_runtime_engine_monotonic_ticks()>=s->until)
            return stream_progress(s,p,BC5_STOPPED,BC5_DEADLINE,0);
        if(pipeline?revoked_mask(s->pipeline):s->plan->grant.generation<=atomic_load(&s->plan->image->revoked))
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
        // Only a complete body dispatched in this call may borrow input.
        const uint8_t *body=payload;
        if(take){
            if(borrow && p->produced<capacity && !s->filled && take==s->size)
                body=data+p->consumed;
            else
                memcpy(payload+s->filled,data+p->consumed,take);
            s->filled+=take;
            p->consumed+=take;
        }
        if(s->filled<s->size){
            if(final)return stream_progress(s,p,BC5_STOPPED,BC5_ARGUMENT,BC5_SHORT_PAYLOAD);
            return stream_progress(s,p,BC5_NEED_INPUT,BC5_OK,0);
        }
        if(p->produced==capacity)return stream_progress(s,p,BC5_NEED_OUTPUT,BC5_OK,0);
        uint32_t status=pipeline?
            pipeline_row(s->pipeline,(bc5_row){body,s->size},(bc5_pipeline_result *)out+p->produced,
                         s->storage,s->until):
            run_row(0,s->plan,&s->limits,body,s->size,(bc5_result *)out+p->produced,s->storage,s->until);
        if(status)return stream_progress(s,p,BC5_STOPPED,status,0);
        p->produced++;
        s->index++;
        s->header_bytes=s->filled=s->size=0;
    }
}
static uint32_t stream_feed(bc5_stream *s,const uint8_t *data,size_t n,uint32_t final,
        bc5_result *out,size_t capacity,bc5_progress *p){
    return feed_frames(s,data,n,final,out,capacity,p,0);
}
static uint32_t pipeline_stream_feed(bc5_stream *s,const uint8_t *data,size_t n,uint32_t final,
        bc5_pipeline_result *out,size_t capacity,bc5_progress *p){
    return feed_frames(s,data,n,final,out,capacity,p,1);
}
