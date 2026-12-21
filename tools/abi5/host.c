#include "brownie_v5.h"
#include "cell_codec.h"
#include <stdlib.h>
#include <stdatomic.h>
#include "platform.h"
/* The Linux workspace slices still share uint64_t storage. */
_Static_assert(sizeof(uintptr_t)==8,"Linux workspace requires 64-bit slots");
_Static_assert(BC5_FUEL_MAX<=UINT32_MAX && BC5_SOURCE_MAX<=UINT32_MAX,"event metadata");
static inline uint32_t bc5_bounded_word(uintptr_t value){
    if(value>UINT32_MAX)abort();
    return (uint32_t)value;
}
#define main bc5_unused_driver
#include "generated.c"
#undef main
#include "bindings.h"

// ir::event transfers six u32 words in both compile and execute.
enum { VALUE_LOW, VALUE_HIGH, USED, OFFSET, ERROR_CODE, DETAIL };
typedef __typeof__(V1()) workspace;
typedef __typeof__(V8()) instruction;
typedef __typeof__(V9()) function_info;
_Static_assert(BC5_INSTRUCTION_MAX<=65536,"slot and destination indices must fit u16");
_Static_assert(sizeof(instruction)==24 && _Alignof(instruction)==_Alignof(uint32_t),
               "frozen instruction must occupy six aligned words");
struct bc5_image {
    _Atomic size_t refs;
    _Atomic uint64_t revoked;
    bc5_descriptor desc;
    fy_struct_slice code,functions;
    fy_i64_slice constants;
    fy_usize_slice sites;
    const uint8_t *source;
    size_t source_size;
    bc5_workspace_size scratch;
    size_t entry_base;
};
struct bc5_plan {
#ifndef BC5_REFERENCE
    _Atomic(struct meter *) meter;
#endif
    _Atomic size_t refs;
    bc5_image *image;
    bc5_approval grant;
    uint64_t minimum_fuel;
    size_t count;
    bc5_range ranges[BC5_PARAM_MAX];
};
#ifndef BC5_REFERENCE
#include "telemetry.inc"
#endif
static int canonical_cell(uint8_t type,uint64_t value);
static uint64_t ordered(uint8_t type,uint64_t v){
    return type==BC5_I8 || type==BC5_I16 || type==BC5_I32 || type==BC5_I64 ?
           v^(UINT64_C(1)<<63) : v;
}

static BC5_LOCAL const bc5_plan *active;
uint32_t bc5_stopped(void){
    return active && active->grant.generation<=atomic_load(&active->image->revoked);
}
static void drop_image(bc5_image *image){
    if(image && atomic_fetch_sub(&image->refs,1)==1)free(image);
}
static void drop_plan(bc5_plan *plan){
    if(plan && atomic_fetch_sub(&plan->refs,1)==1){
#ifndef BC5_REFERENCE
        meter_drop(atomic_load(&plan->meter));
#endif
        drop_image(plan->image);
        free(plan);
    }
}
/* Each array starts directly after the previous one for every element count. */
_Static_assert(_Alignof(bc5_image)%_Alignof(instruction)==0 &&
               _Alignof(bc5_image)%_Alignof(function_info)==0 &&
               sizeof(instruction)%_Alignof(function_info)==0 &&
               _Alignof(bc5_image)%_Alignof(int64_t)==0 &&
               sizeof(instruction)%_Alignof(int64_t)==0 &&
               sizeof(function_info)%_Alignof(int64_t)==0 &&
               _Alignof(int64_t)%_Alignof(uintptr_t)==0, "image slice alignment");
/* Only a verified compiler workspace reaches this boundary. A single
   allocation owns all four immutable slices and the original source. */
static bc5_image *freeze(const workspace *p,const uint8_t *source,size_t size){
    uintptr_t meta[30]={0};
    uint8_t digest[64];
    const size_t pool=V6(p,(fy_mut_usize_slice){meta,30},(fy_mut_byte_slice){digest,64});
    const size_t count=meta[0],functions=meta[1];
    if(!count || count>BC5_INSTRUCTION_MAX || !functions || functions>BC5_FUNCTION_MAX || pool>count || meta[2]>BC5_PARAM_MAX)
        return NULL;
    size_t bytes=sizeof(bc5_image)+count*(sizeof(instruction)+sizeof(uintptr_t))+
                 functions*sizeof(function_info)+pool*sizeof(int64_t)+size;
    bc5_image *image=calloc(1,bytes);
    if(!image)return NULL;
    atomic_init(&image->refs,1);
    atomic_init(&image->revoked,0);
    instruction *code=(instruction *)(image+1);
    function_info *fn=(function_info *)(code+count);
    int64_t *values=(int64_t *)(fn+functions);
    uintptr_t *sites=(uintptr_t *)(values+pool);
    uint8_t *src=(uint8_t *)(sites+count);
    uintptr_t sizes[4]={0};
    if(!V7(p,(fy_mut_struct_slice){code,count},(fy_mut_i64_slice){values,pool},
           (fy_mut_usize_slice){sites,count},(fy_mut_struct_slice){fn,functions},
           (fy_mut_usize_slice){sizes,4}) || !sizes[0] || sizes[0]>count ||
           sizes[1]>sizes[0] || sizes[2]>sizes[0] ||
           sizes[3]>sizes[0] || meta[2]>sizes[0]-sizes[3]){
        free(image);
        return NULL;
    }
    const size_t frames=functions-1;
    image->scratch=(bc5_workspace_size){
        sizes[0]+2*sizes[1]+frames+(sizes[2]+7)/8,sizes[0],sizes[1],sizes[2],frames
    };
    image->entry_base=sizes[3];
    image->code=(fy_struct_slice){code,count};
    image->functions=(fy_struct_slice){fn,functions};
    image->constants=(fy_i64_slice){values,pool};
    image->sites=(fy_usize_slice){sites,count};
    memcpy(src,source,size);
    image->source=src;
    image->source_size=size;
    bc5_descriptor *d=&image->desc;
    d->size=sizeof(*d);
    d->revision=5;
    d->cost_revision=4;
    d->instructions=count;
    d->functions=functions;
    d->count=meta[2];
    d->output=meta[3];
    memcpy(d->digest,digest,sizeof digest);
    memcpy(d->rule,src+meta[4],meta[5]-meta[4]);
    for(size_t i=0;i<d->count;i++){
        const uintptr_t *field=meta+6+3*i;
        d->fields[i].type=field[0];
        memcpy(d->fields[i].name,src+field[1],field[2]-field[1]);
    }
    return image;
}

static uint32_t compile(const uint8_t *source,size_t size,bc5_image **out,
                        bc5_descriptor *desc,bc5_result *error){
    if(!source || !size || !out || !desc || !error)return BC5_ARGUMENT;
    if(size>BC5_SOURCE_MAX)return BC5_LIMIT;
    workspace *p=malloc(sizeof(*p)+size);
    if(!p)return BC5_LIMIT;
    uint8_t *src=(uint8_t *)(p+1);
    memcpy(src,source,size);
    *p=V1();
    __auto_type e=V2(p,src,size);
    if(e.data[ERROR_CODE]){
        *error=(bc5_result){.offset=e.data[OFFSET],.error=e.data[ERROR_CODE],.outcome=BC5_TRAP};
        free(p);
        return BC5_COMPILE;
    }
    bc5_image *image=freeze(p,src,size);
    free(p);
    if(!image)return BC5_LIMIT;
    *desc=image->desc;
    *out=image;
    return BC5_OK;
}
static int valid(const bc5_descriptor *d,bc5_limits l){
    int bytes=d->count && d->fields[0].type==BC5_BYTES;
    return l.fuel && l.fuel<=BC5_FUEL_MAX && l.deadline_ms && l.deadline_ms<=BC5_MS_MAX &&
        (bytes?(l.input_bytes && l.input_bytes<=BC5_INPUT_MAX):l.input_bytes==BC5_CELL_BYTES*d->count);
}
static uint32_t approve(bc5_image *image,const bc5_approval *a,bc5_plan **out){
    if(!image || !a || !out || !a->generation)return BC5_ARGUMENT;
    if(bc5_busy() || !bc5_has_clock())return BC5_DENIED;
    if(memcmp(image->desc.digest,a->digest,64) || !valid(&image->desc,a->limits))return BC5_DENIED;
    if(a->generation<=atomic_load(&image->revoked))return BC5_REVOKED;
    bc5_plan *p=malloc(sizeof(*p));
    if(!p)return BC5_LIMIT;
    atomic_fetch_add(&image->refs,1);
    atomic_init(&p->refs,1);
#ifndef BC5_REFERENCE
    atomic_init(&p->meter,NULL);
#endif
    p->image=image;
    p->grant=*a;
    p->minimum_fuel=0;
    p->count=0;
    *out=p;
    return BC5_OK;
}
static uint32_t revoke(bc5_image *im,uint64_t through){
    if(bc5_busy())return BC5_DENIED;
    if(!im || !through)return BC5_ARGUMENT;
    uint64_t old=atomic_load(&im->revoked);
    while(old<through && !atomic_compare_exchange_weak(&im->revoked,&old,through)){}
    return BC5_OK;
}
static uint32_t admit(uint32_t mode,const bc5_plan *plan,const bc5_limits *l){
    if(bc5_busy())return BC5_DENIED;
    if(mode!=0 && mode!=1 && !((mode==16 || mode==32) && mode<=bc5_width()))return BC5_ARGUMENT;
    if(!plan || !l)return BC5_ARGUMENT;
    const bc5_limits max=plan->grant.limits;
    if(!valid(&plan->image->desc,*l) || l->fuel<plan->minimum_fuel || l->fuel>max.fuel ||
       l->deadline_ms>max.deadline_ms || l->input_bytes>max.input_bytes)return BC5_DENIED;
    return BC5_OK;
}

// All reads follow a definition, array initialization or frame push.
// Views have no scalar payload. Only wrappers access the presence plane.
static uint32_t workspace_size(const bc5_plan *plan,bc5_workspace_size *out){
    if(!plan || !out)return BC5_ARGUMENT;
    *out=plan->image->scratch;
    return BC5_OK;
}
static inline uint32_t evaluate_row(uint32_t mode,bc5_plan *plan,const bc5_limits *l,
        const uint8_t *input,size_t n,bc5_result *out,uint64_t *storage,uint64_t deadline){
    if(!input && n)return BC5_ARGUMENT;
    if(n>l->input_bytes)return BC5_DENIED;
    bc5_image *im=plan->image;
    const uint64_t generation=plan->grant.generation;
    if(generation<=atomic_load(&im->revoked))return BC5_REVOKED;
    uint64_t *cells=storage+im->entry_base;
    // Copy each unaligned wire cell once. Defer malformed-cell errors
    // until the VM has charged admission, after range-policy checks.
    size_t invalid=0;
    if(n && n==BC5_CELL_BYTES*im->desc.count && im->desc.fields[0].type!=BC5_BYTES){
        for(size_t i=0;i<im->desc.count;i++){
            uint64_t value;
            memcpy(&value,input+i*BC5_CELL_BYTES,sizeof value);
            cells[i]=value;
            if(!canonical_cell(im->desc.fields[i].type,value) && !invalid)invalid=i+1;
        }
    }
    if(plan->count){
        if(n!=BC5_CELL_BYTES*im->desc.count)return BC5_DENIED;
        for(size_t j=0;j<plan->count;j++){
            const bc5_range r=plan->ranges[j];
            const uint8_t t=im->desc.fields[r.field].type;
            uint64_t v=cells[r.field];
            if((invalid && !canonical_cell(t,v)) || ordered(t,v)<ordered(t,r.minimum) ||
               ordered(t,v)>ordered(t,r.maximum))return BC5_DENIED;
        }
    }
    uint64_t now=bc_runtime_engine_monotonic_ticks(),duration=l->deadline_ms*10000;
    if(now>=deadline || now>=UINT64_MAX-duration)return BC5_DEADLINE;
    const uint64_t until=now+duration<deadline?now+duration:deadline;
    static const uint8_t empty=0;
    const bc5_workspace_size *w=&im->scratch;
    uint64_t *bases=storage+w->values,*lengths=bases+w->views,*stack=lengths+w->views;
    uint8_t *tags=(uint8_t *)(stack+w->frames);
    active=plan;
    __auto_type e=V3(im->code,im->constants,im->sites,im->functions,n?input:&empty,n,l->fuel,bc5_bits(until),mode,invalid,
        (fy_mut_i64_slice){(int64_t *)storage,w->values},(fy_mut_usize_slice){bases,w->views},
        (fy_mut_usize_slice){lengths,w->views},(fy_mut_byte_slice){tags,w->flags},
        (fy_mut_usize_slice){stack,w->frames});
    active=NULL;
    if(generation<=atomic_load(&im->revoked))return BC5_REVOKED;
    if(e.data[ERROR_CODE]==30 || bc_runtime_engine_monotonic_ticks()>=until)return BC5_DEADLINE;
    if(e.data[ERROR_CODE]==10)return BC5_ARGUMENT;
    bc5_result result={.value=bc5_join_words(e.data[VALUE_LOW],e.data[VALUE_HIGH]),.fuel_used=e.data[USED],.offset=e.data[OFFSET],
        .generation=generation,.error=e.data[ERROR_CODE],.outcome=e.data[ERROR_CODE]==40?BC5_FAIL:e.data[ERROR_CODE]?BC5_TRAP:BC5_RETURN};
    if(e.data[ERROR_CODE]==40)memcpy(result.reason,im->source+e.data[OFFSET],e.data[DETAIL]);
    *out=result;
    return BC5_OK;
}
static inline uint32_t run_row(uint32_t mode,bc5_plan *plan,const bc5_limits *l,
        const uint8_t *input,size_t n,bc5_result *out,uint64_t *storage,uint64_t deadline){
#ifdef BC5_REFERENCE
    if(bc5_busy())return BC5_DENIED;
    executing=1;
    uint32_t status=evaluate_row(mode,plan,l,input,n,out,storage,deadline);
    executing=0;
#else
    struct meter *m=atomic_load_explicit(&plan->meter,memory_order_acquire);
    uint32_t status=evaluate_row(mode,plan,l,input,n,out,storage,deadline);
    if(m)record_event(m,status,out);
#endif
    return status;
}
uint32_t bc5_execute_mode(uint32_t mode,bc5_plan *plan,const bc5_limits *l,const uint8_t *input,size_t n,bc5_result *out){
    if(!out || (!input && n))return BC5_ARGUMENT;
    uint32_t status=admit(mode,plan,l);
    if(status)return status;
    uint64_t storage[plan->image->scratch.words];
    return run_row(mode,plan,l,input,n,out,storage,UINT64_MAX);
}
static uint64_t deadline_after(uint64_t milliseconds){
    uint64_t now=bc_runtime_engine_monotonic_ticks();
    if(now==UINT64_MAX || milliseconds>(UINT64_MAX-now)/10000)return 0;
    return now+milliseconds*10000;
}
static uint32_t execute_into(uint32_t mode,bc5_plan *plan,const bc5_limits *l,
        const bc5_row *rows,size_t count,bc5_result *out,size_t capacity,size_t *completed,uint64_t deadline,
        uint64_t *storage,size_t words){
    if(!completed)return BC5_ARGUMENT;
    *completed=0;
    if(count>BC5_BATCH_MAX || count>capacity)return BC5_LIMIT;
    if(count && (!rows || !out))return BC5_ARGUMENT;
    uint32_t status=admit(mode,plan,l);
    if(status || !count)return status;
    if(!storage || (uintptr_t)storage%_Alignof(uint64_t))return BC5_ARGUMENT;
    if(words<plan->image->scratch.words)return BC5_LIMIT;
    for(size_t i=0;i<count;i++){
        status=run_row(mode,plan,l,rows[i].data,rows[i].size,out+i,storage,deadline);
        if(status)return status;
        *completed=i+1;
    }
    return BC5_OK;
}
static uint32_t execute_until(uint32_t mode,bc5_plan *plan,const bc5_limits *l,
        const bc5_row *rows,size_t count,bc5_result *out,size_t capacity,size_t *completed,uint64_t deadline){
    const size_t words=plan && count?plan->image->scratch.words:1;
    uint64_t storage[words];
    return execute_into(mode,plan,l,rows,count,out,capacity,completed,deadline,storage,words);
}
static uint32_t execute_batch(uint32_t mode,bc5_plan *plan,const bc5_limits *l,
        const bc5_row *rows,size_t count,bc5_result *out,size_t capacity,size_t *completed){
    return execute_until(mode,plan,l,rows,count,out,capacity,completed,UINT64_MAX);
}
static uint32_t execute(bc5_plan *p,const bc5_limits *l,const uint8_t *input,size_t n,bc5_result *out){
    return bc5_execute_mode(0,p,l,input,n,out);
}
enum { TRACE_NODE_WORDS=4, TRACE_EXTRA_WORDS=130 };
_Static_assert(sizeof(bc5_cost_node)==TRACE_NODE_WORDS*sizeof(uintptr_t),"analysis node layout");
_Static_assert(sizeof(bc5_context)==(TRACE_NODE_WORDS+TRACE_EXTRA_WORDS)*sizeof(uintptr_t),
               "analysis context layout");
static uint32_t analyze_image(const bc5_image *im,size_t n,bc5_explanation *out,
                              bc5_cost_node *nodes,size_t capacity,const bc5_range *ranges,size_t count,
                              bc5_report *report,bc5_context *contexts){
    if(!im || !out || n>BC5_INPUT_MAX)return BC5_ARGUMENT;
    const bc5_descriptor *d=&im->desc;
    if(!(d->count && d->fields[0].type==BC5_BYTES) && n!=BC5_CELL_BYTES*d->count)return BC5_ARGUMENT;
    if(count>d->count || (count && !ranges))return BC5_ARGUMENT;
    int64_t bounds[3*BC5_PARAM_MAX]={0};
    for(size_t i=0;i<count;i++){
        const bc5_range r=ranges[i];
        if(r.field>=d->count || bounds[3*r.field])return BC5_ARGUMENT;
        const uint8_t t=d->fields[r.field].type;
        if(!canonical_cell(t,r.minimum) || !canonical_cell(t,r.maximum) ||
           ordered(t,r.minimum)>ordered(t,r.maximum))return BC5_ARGUMENT;
        bounds[3*r.field]=1;
        // The interval domain only represents the nonnegative half of signed inputs.
        const int sign=ordered(t,0)!=0;
        bounds[3*r.field+1]=sign && r.minimum>INT64_MAX?0:bc5_bits(r.minimum);
        bounds[3*r.field+2]=sign && r.maximum>INT64_MAX?0:bc5_bits(r.maximum);
    }
    if((nodes || contexts) && capacity<d->instructions)return BC5_LIMIT;
    const size_t node_words=(nodes || contexts)?TRACE_NODE_WORDS*d->instructions:0;
    const size_t words=node_words+(contexts?TRACE_EXTRA_WORDS*d->instructions:0);
    uintptr_t *scratch=words?calloc(words,sizeof *scratch):NULL;
    if(words && !scratch)return BC5_LIMIT;
    __auto_type v=V5(im->code,im->constants,im->sites,im->functions,n,
                     (fy_mut_usize_slice){scratch,words},(fy_i64_slice){bounds,count?3*d->count:0});
    *out=(bc5_explanation){{v.data[0],v.data[1],v.data[2],v.data[3],v.data[4],v.data[5],v.data[6],v.data[7],bc5_width()},
                           v.data[8],v.data[9],v.data[10],v.data[11],0};
    for(size_t pc=0;words && pc<d->instructions;pc++){
        size_t i=TRACE_NODE_WORDS*pc;
        if(!scratch[i])continue;
        bc5_cost_node node={scratch[i],scratch[i+1],scratch[i+2],scratch[i+3]};
        if(nodes)nodes[out->node_count]=node;
        if(contexts){
            const uintptr_t *extra=scratch+node_words+TRACE_EXTRA_WORDS*pc;
            bc5_context *c=contexts+out->node_count;
            *c=(bc5_context){.node=node,.field=extra[0],.depth=extra[1]};
            memcpy(c->calls,extra+2,c->depth*sizeof(uint64_t));
        }
        out->node_count++;
    }
    if(report)*report=(bc5_report){*out,v.data[12],v.data[13]};
    free(scratch);
    return BC5_OK;
}
uint32_t bc5_analyze(const bc5_image *im,size_t n,bc5_proof *out){
    if(!out)return BC5_ARGUMENT;
    bc5_explanation report;
    uint32_t status=analyze_image(im,n,&report,NULL,0,NULL,0,NULL,NULL);
    if(!status)*out=report.proof;
    return status;
}
static uint32_t explain(const bc5_image *im,size_t n,bc5_explanation *out,
                        bc5_cost_node *nodes,size_t capacity){
    if(!nodes)return BC5_ARGUMENT;
    return analyze_image(im,n,out,nodes,capacity,NULL,0,NULL,NULL);
}
static uint32_t analyze_ranges(const bc5_image *im,size_t n,const bc5_range *ranges,size_t count,
                               bc5_report *report,bc5_context *contexts,size_t capacity){
    if(!report)return BC5_ARGUMENT;
    bc5_explanation summary;
    return analyze_image(im,n,&summary,NULL,capacity,ranges,count,report,contexts);
}
static uint32_t approve_ranges(bc5_image *im,const bc5_approval *a,const bc5_range *ranges,
                               size_t count,bc5_plan **out){
    if(!im || !a || !out || count>BC5_PARAM_MAX || (count && !ranges))return BC5_ARGUMENT;
    bc5_range snapshot[BC5_PARAM_MAX];
    if(count)memcpy(snapshot,ranges,count*sizeof(*ranges));
    bc5_report report;
    uint32_t status=analyze_ranges(im,a->limits.input_bytes,snapshot,count,&report,NULL,0);
    if(status)return status;
    if(report.summary.proof.fuel_upper>a->limits.fuel)return BC5_DENIED;
    status=approve(im,a,out);
    if(!status){
        (*out)->minimum_fuel=report.summary.proof.fuel_upper;
        (*out)->count=count;
        if(count)memcpy((*out)->ranges,snapshot,count*sizeof(*ranges));
    }
    return status;
}
static uint32_t approve_proven(bc5_image *im,const bc5_approval *a,bc5_plan **out){
    if(!im || !a || !out)return BC5_ARGUMENT;
    bc5_proof proof;
    if(bc5_analyze(im,a->limits.input_bytes,&proof) || proof.fuel_upper>a->limits.fuel)
        return BC5_DENIED;
    uint32_t status=approve(im,a,out);
    if(!status)(*out)->minimum_fuel=proof.fuel_upper;
    return status;
}
static uint32_t migrate(const uint8_t *src,size_t n,uint8_t *out,size_t cap,size_t *written,bc5_result *diag){
    if(!src || !n || !out || !written || !diag)return BC5_ARGUMENT;
    if(n>4096)return BC5_LIMIT;
    uint8_t converted[4096];
    __auto_type candidate=V4(src,n,(fy_mut_byte_slice){converted,sizeof converted});
    if(candidate.data[1]){
        *diag=(bc5_result){.error=candidate.data[1],.offset=candidate.data[2]};
        return BC5_COMPILE;
    }
    if(candidate.data[0]>cap)return BC5_LIMIT;
    bc5_image *image;
    bc5_descriptor descriptor;
    uint32_t status=compile(converted,candidate.data[0],&image,&descriptor,diag);
    if(status)return status;
    drop_image(image);
    memcpy(out,converted,candidate.data[0]);
    *written=candidate.data[0];
    return BC5_OK;
}
uint32_t bc_get_api_v5(uint32_t revision,size_t size,bc5_api *api){
    if(!api || revision!=5 || size<sizeof(*api))return BC5_ARGUMENT;
    *api=(bc5_api){5,sizeof(*api),compile,approve,execute,revoke,drop_image,drop_plan,migrate};
    return BC5_OK;
}

static int canonical_cell(uint8_t type,uint64_t value){
    switch(type){
    case BC5_BOOL: return value<=1;
    case BC5_I8: return value<=INT8_MAX || value>=(uint64_t)INT8_MIN;
    case BC5_I16: return value<=INT16_MAX || value>=(uint64_t)INT16_MIN;
    case BC5_I32: return value<=INT32_MAX || value>=(uint64_t)INT32_MIN;
    case BC5_I64: return 1;
    case BC5_U8: return value<=UINT8_MAX;
    case BC5_U16: return value<=UINT16_MAX;
    case BC5_U32: return value<=UINT32_MAX;
    case BC5_U64: return 1;
    case BC5_INDEX: return 1;
    default: return 0;
    }
}

static uint32_t encode(const bc5_image *im,const bc5_named_cell *cells,size_t count,
                       uint8_t *out,size_t capacity){
    if(!im || count!=im->desc.count || (count && (!out || !cells)))return BC5_ARGUMENT;
    if(capacity<count*BC5_CELL_BYTES)return BC5_LIMIT;
    uint64_t row[BC5_PARAM_MAX];
    unsigned seen=0;
    for(size_t i=0;i<count;i++){
        const bc5_field *f=&cells[i].field;
        if(!canonical_cell(f->type,cells[i].value))return BC5_ARGUMENT;
        size_t slot=0;
        while(slot<count && strncmp(f->name,im->desc.fields[slot].name,sizeof f->name))slot++;
        if(slot==count || (seen & (1u<<slot)) || im->desc.fields[slot].type!=f->type)
            return BC5_ARGUMENT;
        row[slot]=cells[i].value;
        seen|=1u<<slot;
    }
    if(count)memcpy(out,row,count*BC5_CELL_BYTES); /* Linux AMD64 native cells are LE. */
    return BC5_OK;
}

static uint32_t describe_layouts(const bc5_image *im,bc5_catalog *out){
    if(!im || !out)return BC5_ARGUMENT;
    uintptr_t words[2+5*(64+512)];
    size_t used=V10(im->source,im->source_size,(fy_mut_usize_slice){words,sizeof words/sizeof *words});
    if(!used || words[0]>64 || words[1]>512 || used!=2+5*(words[0]+words[1]))return BC5_COMPILE;
    memset(out,0,sizeof *out);
    out->count=words[0];
    out->field_count=words[1];
    const uintptr_t *row=words+2;
    for(size_t i=0;i<out->count;i++,row+=5){
        bc5_layout *layout=out->layouts+i;
        memcpy(layout->name,im->source+row[0],row[1]-row[0]);
        layout->width=row[2];layout->first=row[3];layout->count=row[4];
    }
    for(size_t i=0;i<out->field_count;i++,row+=5){
        bc5_wire_field *field=out->fields+i;
        memcpy(field->name,im->source+row[0],row[1]-row[0]);
        field->offset=row[2];field->type=row[3];field->big_endian=row[4];
    }
    return BC5_OK;
}

#ifndef BC5_REFERENCE
#include "composition.inc"
#include "route.inc"
#include "shadow.inc"
#endif

#include "engine.inc"

uint32_t bc5_query_extension(uint32_t id,uint32_t version,size_t capacity,void *out){
    if(!out)return BC5_ARGUMENT;
    const int timed=bc5_has_clock();
    if(!timed && (id==BC5_EXT_EXECUTION || id==BC5_EXT_ENGINE_TICK))return BC5_DENIED;
    const uint64_t features=BC5_FEATURE(BC5_EXT_ANALYSIS)|(timed?(BC5_FEATURE(BC5_EXT_EXECUTION)|
                            BC5_FEATURE(BC5_EXT_ENGINE_TICK)):0)|
                            BC5_FEATURE(BC5_EXT_INPUT)|BC5_FEATURE(BC5_EXT_LAYOUTS)
#ifndef BC5_REFERENCE
                            |BC5_FEATURE(BC5_EXT_PIPELINE)|BC5_FEATURE(BC5_EXT_STREAM)|
                            BC5_FEATURE(BC5_EXT_ROUTE)|BC5_FEATURE(BC5_EXT_TELEMETRY)|
                            BC5_FEATURE(BC5_EXT_COMPATIBILITY)|BC5_FEATURE(BC5_EXT_PIPELINE_STREAM)|
                            BC5_FEATURE(BC5_EXT_SHADOW)
#endif
                            ;
    if(id==BC5_EXT_ANALYSIS && version==3){
        if(capacity<sizeof(bc5_analysis_v3))return BC5_LIMIT;
        const bc5_analysis_v3 ext={
            {{3,sizeof ext,features},bc5_analyze,explain,approve_proven},analyze_ranges,approve_ranges
        };
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_ANALYSIS && version==2){
        if(capacity<sizeof(bc5_analysis_v2))return BC5_LIMIT;
        const bc5_analysis_v2 ext={{2,sizeof ext,features},bc5_analyze,explain,approve_proven};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_EXECUTION && version==2){
        if(capacity<sizeof(bc5_execution_v2))return BC5_LIMIT;
        const bc5_execution_v2 ext={{2,sizeof ext,features},bc5_execute_mode,execute_batch};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_EXECUTION && version==4){
        if(capacity<sizeof(bc5_execution_v4))return BC5_LIMIT;
        const bc5_execution_v4 ext={
            {{{4,sizeof ext,features},bc5_execute_mode,execute_batch},deadline_after,execute_until},
            workspace_size,execute_into
        };
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_EXECUTION && version==3){
        if(capacity<sizeof(bc5_execution_v3))return BC5_LIMIT;
        const bc5_execution_v3 ext={
            {{3,sizeof ext,features},bc5_execute_mode,execute_batch},deadline_after,execute_until
        };
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(version!=1)return BC5_ARGUMENT;
#ifndef BC5_REFERENCE
    if(id==BC5_EXT_COMPATIBILITY){
        if(capacity<sizeof(bc5_compatibility_v1))return BC5_LIMIT;
        const bc5_compatibility_v1 ext={{1,sizeof ext,features},compare_images,stage_strict};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_SHADOW){
        if(capacity<sizeof(bc5_shadow_v1))return BC5_LIMIT;
        const bc5_shadow_v1 ext={{1,sizeof ext,features},shadow_acquire,shadow_execute,
                                 shadow_read,shadow_publish,shadow_close};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_ROUTE){
        if(capacity<sizeof(bc5_route_v1))return BC5_LIMIT;
        const bc5_route_v1 ext={{1,sizeof ext,features},route_create,route_stage,route_publish,
                                route_acquire,route_rollback,route_inspect,route_discard,route_close};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_TELEMETRY){
        if(capacity<sizeof(bc5_telemetry_v1))return BC5_LIMIT;
        const bc5_telemetry_v1 ext={{1,sizeof ext,features},telemetry_enable,telemetry_read,
                                    enable_stage,read_stage};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_PIPELINE){
        if(capacity<sizeof(bc5_pipeline_v1))return BC5_LIMIT;
        const bc5_pipeline_v1 ext={{1,sizeof ext,features},pipeline_open,pipeline_execute,pipeline_batch,pipeline_close};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_PIPELINE_STREAM){
        if(capacity<sizeof(bc5_pipeline_stream_v1))return BC5_LIMIT;
        const bc5_pipeline_stream_v1 ext={{1,sizeof ext,features},pipeline_stream_open,
                                          pipeline_stream_feed,stream_close};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(id==BC5_EXT_STREAM){
        if(capacity<sizeof(bc5_stream_v1))return BC5_LIMIT;
        const bc5_stream_v1 ext={{1,sizeof ext,features},stream_open,stream_feed,stream_close};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
#endif
#define PUBLISH(table,...) do { \
    if(capacity<sizeof(table))return BC5_LIMIT; \
    const table ext={{1,sizeof(table),features},__VA_ARGS__}; \
    memcpy(out,&ext,sizeof ext); return BC5_OK; \
} while(0)
    switch(id){
    case BC5_EXT_ANALYSIS: PUBLISH(bc5_analysis_v1,bc5_analyze);
    case BC5_EXT_EXECUTION: PUBLISH(bc5_execution_v1,bc5_execute_mode);
    case BC5_EXT_ENGINE_TICK: PUBLISH(bc5_engine_tick_v1,tick_workspace_size,engine_tick_into);
    case BC5_EXT_LAYOUTS: PUBLISH(bc5_layouts_v1,describe_layouts);
    case BC5_EXT_INPUT: PUBLISH(bc5_input_v1,encode);
    default: return BC5_ARGUMENT;
    }
#undef PUBLISH
}
