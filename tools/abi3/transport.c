#include "cell_codec.h"
static uint32_t bc3_vm_stopped(uintptr_t token);
static inline __attribute__((always_inline)) uint32_t bc3_sum_stopped(uintptr_t token);
static uint32_t bc3_poll_seven(uintptr_t token);
#define main bc3_unused_driver
#include "generated.c"
#undef main
#include "bindings.h"
#include "transport.h"
#include "clock.inc"
#include "plan_poll.h"

/* V8 and V15 only forward this opaque token to the stop probe during
   a synchronous row. Never cache the value of the atomic watermark. */
typedef struct {
    const program *image;
    uint64_t generation, deadline;
    uint32_t mask, skip;
} row_poll;

/* The registry pins the plan for the row. Resolve the immutable
   program and generation once, then reload revocation at every poll. */
static inline row_poll begin_row_poll(uint64_t deadline,uint32_t mask){
    const slot *s=bc3_active;
    return (row_poll){.image=s?s->p:NULL,.generation=s?s->terms.generation:0,
                      .deadline=deadline,.mask=mask};
}

/* Keep the clock frame off the general VM skip path. Inline the
   clock in the byte reduction, which can poll once per byte. */
static inline __attribute__((always_inline)) uint32_t clock_expired(uint64_t deadline){
    struct timespec now;
    if(clock_gettime(CLOCK_BOOTTIME,&now)!=0)return 1;
    /* Comparing ns with 100 * deadline is exact even between ticks.
       Both 57-bit operands leave room for scaling and one second. */
    uint64_t base=(uint64_t)now.tv_sec*10000000;
    if((base|deadline)>>57)
        return base+(uint64_t)now.tv_nsec/100>=deadline;
    return base*100+(uint64_t)now.tv_nsec>=deadline*100;
}

static __attribute__((noinline)) uint32_t read_deadline(uint64_t deadline){
    return clock_expired(deadline);
}

static inline __attribute__((always_inline)) uint32_t poll_stopped(uintptr_t token,int sum){
    row_poll *poll=(row_poll *)token;
    if(!poll->image || generation_revoked(poll->image,poll->generation))return 1;
    /* First poll always reads BOOTTIME. The VM still visits this
       function at every original 16-PC boundary for all policies. */
    if(__builtin_expect(poll->skip!=0,1)){
        --poll->skip;
        return 0;
    }
    if(poll->mask)poll->skip=poll->mask;
    return sum?clock_expired(poll->deadline):read_deadline(poll->deadline);
}

static inline uint32_t bc3_sum_stopped(uintptr_t token){
    return poll_stopped(token,1);
}

/* Return the one-based first interrupted poll, or zero. Each poll
   reloads the generation and advances the same row clock schedule. */
static inline uint32_t bc3_poll_seven(uintptr_t token){
    row_poll *poll=(row_poll *)token;
    if(poll->skip>=7){
        /* No clock is due. Keep all seven atomic loads, but commit
           the skip counter once, including the prefix on revocation. */
        const program *image=poll->image;
        if(!image)return 1;
        const uint64_t generation=poll->generation;
        #pragma GCC unroll 7
        for(uint32_t i=0;i<7;++i){
            if(generation_revoked(image,generation)){
                poll->skip-=i;
                return i+1;
            }
        }
        poll->skip-=7;
        return 0;
    }
    for(uint32_t i=1;i<=7;++i)
        if(poll_stopped(token,1))return i;
    return 0;
}

/* Inline the shared check only for the tight byte reduction. Keeping
   the general call boundary avoids expanding every dispatch path. */
static uint32_t bc3_vm_stopped(uintptr_t token){
    return poll_stopped(token,0);
}

typedef __typeof__(V1()) image;
typedef __typeof__(V3()) state;
typedef __typeof__(V4((const image *)0,(state *)0,0,0,0)) event;
_Static_assert(sizeof(((image *)0)->f_2)==64,"digest width");
_Static_assert(sizeof(event)==32 && offsetof(event,f_3)==24,"event layout");
static bc3_event convert(event e){
    return (bc3_event){e.f_0,e.f_1,e.f_2,e.f_3,0};
}
size_t bc3_image_size(void){return sizeof(image);}
bc3_event bc3_build(void *storage,const uint8_t *data,size_t n,uint32_t tag,char digest[64]){
    image *p=storage;
    *p=V1();
    event e=V2(p,data,n,tag,bc_runtime_engine_monotonic_ticks()+20000000);
    if(!e.f_3) memcpy(digest,&p->f_2,64);
    return convert(e);
}
#ifdef BC_ABI4
void bc4_record_layout(const void *p,uint8_t fields[273]){
    const image *program=p;
    _Static_assert(sizeof(program->f_7)==273,"record layout");
    memcpy(fields,&program->f_7,273);
}
#endif
size_t bc3_state_size(void){return sizeof(state);}
void bc3_begin(const void *p,void *storage,int64_t value,uint64_t fuel){
    /* Proof depth includes the entry. All scalar frame addresses have a
       128-cell stride. Clear every reachable cell, including reused frames,
       plus the entire control tail read by the resumable interpreter. */
    const image *program=p;
    const uint64_t depth=program->f_3.f_1;
    _Static_assert(offsetof(state,f_0)==0 && sizeof(((state *)0)->f_0)==32*128*sizeof(int64_t),
                   "scalar register layout");
    _Static_assert(offsetof(state,f_1)==sizeof(((state *)0)->f_0),"control layout");
    if(!program->f_3.f_0 || !depth || depth>=32){
        memset(storage,0,sizeof(state));
    }else{
        memset(storage,0,depth*128*sizeof(int64_t));
        memset((uint8_t *)storage+offsetof(state,f_1),0,sizeof(state)-offsetof(state,f_1));
    }
    V6(p,storage,value,fuel);
}
bc3_event bc3_step(const void *p,void *storage,uint64_t fuel,uint64_t deadline,uint64_t quantum){
    return convert(V4(p,storage,fuel,deadline,quantum));
}

#ifdef BC_ABI4
bc3_event bc4_record_leaf(const void *p,void *storage,uint64_t fuel,uint64_t deadline){
    return convert(V17(p,storage,fuel,deadline));
}
#endif

/* Internal transport of the verifier-derived, immutable bound. */
bc3_cost bc3_bound(const void *storage,uint64_t budget){
    const image *p=storage;
    uint64_t fuel=p->f_3.f_0;
    return (bc3_cost){fuel,p->f_3.f_1,
        !fuel?BC3_UNKNOWN:(fuel>budget?BC3_EXCEEDS:BC3_PROVEN),0};
}

int bc3_leaf_eligible(const void *storage,uint64_t fuel){
    const image *p=storage;
    return p->f_4 && p->f_3.f_0<=fuel;
}
bc3_event bc3_leaf(const void *storage,int64_t input,uint64_t fuel,uint64_t deadline){
    return convert(V5(storage,input,fuel,deadline));
}

/* Fairy Trace and Block use contiguous Linux AMD64 usize fields. */
void bc3_trace_copy(const void *storage,bc3_trace *out){
    const image *p=storage;
    _Static_assert(sizeof(p->f_5)==sizeof(*out),"trace layout");
    _Static_assert(sizeof(p->f_5.f_0.data[0])==sizeof(bc3_block),"block layout");
    memcpy(out,&p->f_5,sizeof(*out));
}

typedef __typeof__(V7((event *)0,(const uint8_t *)0,0,0)) byte_image;
_Static_assert(sizeof(((byte_image *)0)->f_0)==64,"byte digest width");
size_t bc3_bytes_size(void){return sizeof(byte_image);}
bc3_event bc3_build_bytes(void *storage,const uint8_t *data,size_t n,char digest[64]){
    byte_image *p=storage;
    event e={0};
    *p=V7(&e,data,n,bc_runtime_engine_monotonic_ticks()+20000000);
    if(!e.f_3)memcpy(digest,&p->f_0,64);
    return convert(e);
}
#ifdef BC_ABI4
bc3_cost bc4_byte_bound(const void *storage,size_t limit,bc3_trace *trace){
    const __typeof__(V16(storage,limit)) proof=V16(storage,limit);
    _Static_assert(sizeof(proof.f_1)==sizeof(*trace),"byte trace layout");
    memcpy(trace,&proof.f_1,sizeof(*trace));
    return (bc3_cost){proof.f_0.f_0,proof.f_0.f_1,
                      proof.f_0.f_0?BC3_PROVEN:BC3_UNKNOWN,0};
}
#endif
bc3_serial bc3_bind_serial(const void *p,void *bank,uint64_t fuel){
    return (bc3_serial){.plan=V13(p),.body=V14(p),.bank=bank,.fuel=fuel};
}
void bc3_eval_serial(bc3_event *out,const bc3_serial *row,const uint8_t *input,size_t n,uint64_t deadline){
    // Only the pin is shared. Deadline and clock sampling start fresh.
    row_poll poll={.image=row->program,.generation=row->generation,
                   .deadline=deadline,.mask=row->clock_mask};
    *out=convert(V15(row->plan,row->body,row->bank,input,n,row->fuel,(uintptr_t)&poll));
}
bc3_event bc3_eval_bytes(const void *p,const uint8_t *input,size_t n,uint64_t fuel,uint64_t deadline){
    bc3_workspace *w=bc3_current_workspace;
    size_t cells=w->reference?4096:V11(p);
    _Static_assert(sizeof(((state *)0)->f_0)==4096*sizeof(int64_t),"byte register bank");
    /* V11 returns zero only for verified compact plans. Reference calls
       always start with a fresh bank, even on a compact-capable program. */
    if(cells)memset(w->bank,0,cells*sizeof(int64_t));
    w->used=0;
    row_poll poll=begin_row_poll(deadline,0);
    return convert(V8(p,w->bank,input,n,fuel,(uintptr_t)&poll,w->reference));
}
void bc3_drop_bytes(void *storage){V9(*(byte_image *)storage);}
size_t bc3_byte_scratch(const void *storage){return V10(storage);}
int bc3_byte_fast(const void *storage){return V12(storage)!=0;}
