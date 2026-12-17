#ifndef BC3_TRANSPORT_H
#define BC3_TRANSPORT_H
#include "brownie_v3.h"

typedef struct {
    void *bank;
    uint8_t *arena;
    size_t capacity, used;
    int reference;
} bc3_workspace;
/* Stack-only descriptor. The pinned image and context own all storage. */
typedef struct bc3_serial {
    const void *plan, *body;
    void *bank;
    uint64_t fuel;
    const void *program;
    uint64_t generation;
    uint32_t clock_mask;
} bc3_serial;
bc3_serial bc3_bind_serial(const void *,void *,uint64_t);
void bc3_eval_serial(bc3_event *out,const bc3_serial *,const uint8_t *,size_t,uint64_t);
extern _Thread_local bc3_workspace *bc3_current_workspace;

void bc3_trace_copy(const void *,bc3_trace *);
bc3_cost bc3_bound(const void *,uint64_t);
int bc3_byte_fast(const void *);
size_t bc3_byte_scratch(const void *);
size_t bc3_bytes_size(void);
bc3_event bc3_build_bytes(void *,const uint8_t *,size_t,char *);
void bc3_drop_bytes(void *);
bc3_event bc3_eval_bytes(const void *,const uint8_t *,size_t,uint64_t,uint64_t);
size_t bc3_image_size(void);
bc3_event bc3_build(void *,const uint8_t *,size_t,uint32_t,char *);
int bc3_leaf_eligible(const void *,uint64_t);
bc3_event bc3_leaf(const void *,int64_t,uint64_t,uint64_t);
#ifdef BC_ABI4
bc3_event bc4_record_leaf(const void *,void *,uint64_t,uint64_t);
#endif
size_t bc3_state_size(void);
void bc3_begin(const void *,void *,int64_t,uint64_t);
bc3_event bc3_step(const void *,void *,uint64_t,uint64_t,uint64_t);
uintptr_t bc_runtime_engine_monotonic_ticks(void);

uint32_t bc3_revoked(void);
#endif
