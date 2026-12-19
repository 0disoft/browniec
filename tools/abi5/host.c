#include "brownie_v5.h"
#include "cell_codec.h"
#include "lanes.h"
#include <stdlib.h>
#include <stdatomic.h>
#define main bc5_unused_driver
#include "generated.c"
#undef main
#include "bindings.h"
#include "clock.inc"

typedef __typeof__(V1()) program;
struct bc5_image {
    _Atomic size_t refs;
    _Atomic uint64_t revoked;
    bc5_descriptor desc;
    program body;
    uint8_t source[];
};
struct bc5_plan { bc5_image *image; bc5_approval grant; uint64_t minimum_fuel; };

static _Thread_local const bc5_plan *active;
uint32_t bc5_stopped(void){
    return active && active->grant.generation<=atomic_load(&active->image->revoked);
}
static void drop_image(bc5_image *image){
    if(image && atomic_fetch_sub(&image->refs,1)==1)free(image);
}
static void drop_plan(bc5_plan *plan){
    if(plan){drop_image(plan->image);free(plan);}
}
static uint32_t compile(const uint8_t *source,size_t size,bc5_image **out,
                        bc5_descriptor *desc,bc5_result *error){
    if(!source || !size || !out || !desc || !error)return BC5_ARGUMENT;
    if(size>BC5_SOURCE_MAX)return BC5_LIMIT;
    bc5_image *image=calloc(1,sizeof(*image)+size);
    if(!image)return BC5_LIMIT;
    atomic_init(&image->refs,1);
    atomic_init(&image->revoked,0);
    memcpy(image->source,source,size);
    program *p=&image->body;
    *p=V1();
    __auto_type e=V2(p,image->source,size);
    if(e.f_3){
        *error=(bc5_result){.offset=e.f_2,.error=e.f_3,.outcome=BC5_TRAP};
        drop_image(image);
        return BC5_COMPILE;
    }
    const __auto_type entry=p->f_4.data[p->f_2];
    bc5_descriptor *d=&image->desc;
    d->size=sizeof(*d);
    d->revision=5;
    d->cost_revision=4;
    d->instructions=p->f_1;
    d->functions=p->f_3;
    d->output=entry.f_3;
    d->count=entry.f_2;
    memcpy(d->digest,p->f_0.data,64);
    memcpy(d->rule,image->source+entry.f_0.f_0,entry.f_0.f_1-entry.f_0.f_0);
    for(size_t i=0;i<d->count;i++){
        const __auto_type field=p->f_5.data[entry.f_1+i];
        memcpy(d->fields[i].name,image->source+field.f_4,field.f_5-field.f_4);
        d->fields[i].type=field.f_1;
    }
    *desc=*d;
    *out=image;
    return BC5_OK;
}
static int valid(const bc5_descriptor *d,bc5_limits l){
    int bytes=d->count && d->fields[0].type==BC5_BYTES;
    return l.fuel && l.fuel<=BC5_FUEL_MAX && l.deadline_ms && l.deadline_ms<=BC5_MS_MAX &&
        (bytes?(l.input_bytes && l.input_bytes<=BC5_INPUT_MAX):l.input_bytes==8*d->count);
}
static uint32_t approve(bc5_image *image,const bc5_approval *a,bc5_plan **out){
    if(!image || !a || !out || !a->generation)return BC5_ARGUMENT;
    if(memcmp(image->desc.digest,a->digest,64) || !valid(&image->desc,a->limits))return BC5_DENIED;
    if(a->generation<=atomic_load(&image->revoked))return BC5_REVOKED;
    bc5_plan *p=malloc(sizeof(*p));
    if(!p)return BC5_LIMIT;
    atomic_fetch_add(&image->refs,1);
    p->image=image;
    p->grant=*a;
    p->minimum_fuel=0;
    *out=p;
    return BC5_OK;
}
static uint32_t revoke(bc5_image *im,uint64_t through){
    if(!im || !through)return BC5_ARGUMENT;
    uint64_t old=atomic_load(&im->revoked);
    while(old<through && !atomic_compare_exchange_weak(&im->revoked,&old,through)){}
    return BC5_OK;
}
uint32_t bc5_execute_mode(uint32_t mode,bc5_plan *plan,const bc5_limits *l,const uint8_t *input,size_t n,bc5_result *out){
    if(mode!=0 && mode!=1 && mode!=16 && !(mode==32 && bc5_width()==32))return BC5_ARGUMENT;
    if(!plan || !l || (!input && n) || !out)return BC5_ARGUMENT;
    bc5_image *im=plan->image;
    bc5_approval a=plan->grant;
    if(!valid(&im->desc,*l) || l->fuel<plan->minimum_fuel || l->fuel>a.limits.fuel || l->deadline_ms>a.limits.deadline_ms ||
       l->input_bytes>a.limits.input_bytes || n>l->input_bytes)return BC5_DENIED;
    if(a.generation<=atomic_load(&im->revoked))return BC5_REVOKED;
    uint64_t now=bc_runtime_engine_monotonic_ticks(),duration=l->deadline_ms*10000;
    if(now>=UINT64_MAX-duration)return BC5_DEADLINE;
    static const uint8_t empty=0;
    // Verified programs concatenate each function's actual register span.
    // Acyclic calls require at most one active frame per function.
    const size_t slots=im->desc.instructions, frames=im->desc.functions;
    int64_t values[slots];
    uintptr_t bases[slots],lengths[slots],stack[frames];
    uint8_t tags[slots];
    memset(values,0,sizeof values);
    memset(tags,0,sizeof tags);
    memset(bases,0,sizeof bases);
    memset(lengths,0,sizeof lengths);
    active=plan;
    __auto_type e=V3(&im->body,n?input:&empty,n,l->fuel,now+duration,mode,
        (fy_mut_i64_slice){values,slots},(fy_mut_usize_slice){bases,slots},
        (fy_mut_usize_slice){lengths,slots},(fy_mut_byte_slice){tags,slots},
        (fy_mut_usize_slice){stack,frames});
    active=NULL;
    if(a.generation<=atomic_load(&im->revoked))return BC5_REVOKED;
    if(e.f_3==30 || bc_runtime_engine_monotonic_ticks()>=now+duration)return BC5_DEADLINE;
    if(e.f_3==10)return BC5_ARGUMENT;
    bc5_result result={.value=(uint64_t)e.f_0,.fuel_used=e.f_1,.offset=e.f_2,
        .generation=a.generation,.error=e.f_3,.outcome=e.f_3==40?BC5_FAIL:e.f_3?BC5_TRAP:BC5_RETURN};
    if(e.f_3==40)memcpy(result.reason,im->source+e.f_2,e.f_4);
    *out=result;
    return BC5_OK;
}
static uint32_t execute(bc5_plan *p,const bc5_limits *l,const uint8_t *input,size_t n,bc5_result *out){
    return bc5_execute_mode(0,p,l,input,n,out);
}
static uint32_t analyze_image(const bc5_image *im,size_t n,bc5_explanation *out,
                              bc5_cost_node *nodes,size_t capacity){
    if(!im || !out || n>BC5_INPUT_MAX)return BC5_ARGUMENT;
    const bc5_descriptor *d=&im->desc;
    if(!(d->count && d->fields[0].type==BC5_BYTES) && n!=8*d->count)return BC5_ARGUMENT;
    if(nodes && capacity<d->instructions)return BC5_LIMIT;
    size_t words=nodes?4*d->instructions:0;
    uintptr_t *scratch=nodes?calloc(words,sizeof *scratch):NULL;
    if(nodes && !scratch)return BC5_LIMIT;
    __auto_type v=V5(&im->body,n,(fy_mut_usize_slice){scratch,words});
    *out=(bc5_explanation){{v.f_0,v.f_1,v.f_2,v.f_3,v.f_4,v.f_5,v.f_6,v.f_7,bc5_width()},
                           v.f_8,v.f_9,v.f_10,v.f_11,0};
    for(size_t i=0;i<words;i+=4){
        if(scratch[i])nodes[out->node_count++]=(bc5_cost_node){
            scratch[i],scratch[i+1],scratch[i+2],scratch[i+3]};
    }
    free(scratch);
    return BC5_OK;
}
uint32_t bc5_analyze(const bc5_image *im,size_t n,bc5_proof *out){
    if(!out)return BC5_ARGUMENT;
    bc5_explanation report;
    uint32_t status=analyze_image(im,n,&report,NULL,0);
    if(!status)*out=report.proof;
    return status;
}
static uint32_t explain(const bc5_image *im,size_t n,bc5_explanation *out,
                        bc5_cost_node *nodes,size_t capacity){
    if(!nodes)return BC5_ARGUMENT;
    return analyze_image(im,n,out,nodes,capacity);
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
    __auto_type candidate=V4(src,n);
    if(candidate.f_2){
        *diag=(bc5_result){.error=candidate.f_2,.offset=candidate.f_3};
        return BC5_COMPILE;
    }
    if(candidate.f_1>cap)return BC5_LIMIT;
    bc5_image *image;
    bc5_descriptor descriptor;
    uint32_t status=compile(candidate.f_0.data,candidate.f_1,&image,&descriptor,diag);
    if(status)return status;
    drop_image(image);
    memcpy(out,candidate.f_0.data,candidate.f_1);
    *written=candidate.f_1;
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
    case BC5_U8: return value<=UINT8_MAX;
    case BC5_U16: return value<=UINT16_MAX;
    case BC5_U32: return value<=UINT32_MAX;
    case BC5_I8: return value<=INT8_MAX || value>=(uint64_t)INT8_MIN;
    case BC5_I16: return value<=INT16_MAX || value>=(uint64_t)INT16_MIN;
    case BC5_I32: return value<=INT32_MAX || value>=(uint64_t)INT32_MIN;
    case BC5_I64: case BC5_U64: case BC5_INDEX: return 1;
    default: return 0;
    }
}

static uint32_t encode(const bc5_image *im,const bc5_named_cell *cells,size_t count,
                       uint8_t *out,size_t capacity){
    if(!im || count!=im->desc.count || (count && (!out || !cells)))return BC5_ARGUMENT;
    if(capacity<count*8)return BC5_LIMIT;
    uint64_t row[8];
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
    if(count)memcpy(out,row,count*8); /* Linux AMD64 native cells are LE. */
    return BC5_OK;
}

uint32_t bc5_query_extension(uint32_t id,uint32_t version,size_t capacity,void *out){
    if(!out)return BC5_ARGUMENT;
    const uint64_t features=BC5_FEATURE(BC5_EXT_ANALYSIS)|BC5_FEATURE(BC5_EXT_EXECUTION)|
                            BC5_FEATURE(BC5_EXT_INPUT);
    if(id==BC5_EXT_ANALYSIS && version==2){
        if(capacity<sizeof(bc5_analysis_v2))return BC5_LIMIT;
        const bc5_analysis_v2 ext={{2,sizeof ext,features},bc5_analyze,explain,approve_proven};
        memcpy(out,&ext,sizeof ext);
        return BC5_OK;
    }
    if(version!=1)return BC5_ARGUMENT;
#define PUBLISH(table,fn) do { \
    if(capacity<sizeof(table))return BC5_LIMIT; \
    const table ext={{1,sizeof(table),features},fn}; \
    memcpy(out,&ext,sizeof ext); return BC5_OK; \
} while(0)
    switch(id){
    case BC5_EXT_ANALYSIS: PUBLISH(bc5_analysis_v1,bc5_analyze);
    case BC5_EXT_EXECUTION: PUBLISH(bc5_execution_v1,bc5_execute_mode);
    case BC5_EXT_INPUT: PUBLISH(bc5_input_v1,encode);
    default: return BC5_ARGUMENT;
    }
#undef PUBLISH
}
