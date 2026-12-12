#include "clock.inc"
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#ifdef BC_SDK_COMPILE_METRICS
void bc_sdk_compile_memory(size_t bytes,int clear);
static void bc_bridge_measure_copy(void *destination,const void *source,size_t count){
    bc_sdk_compile_memory(count,0);
    memcpy(destination,source,count);
}
static void bc_bridge_measure_clear(void *destination,int value,size_t count){
    bc_sdk_compile_memory(count,1);
    memset(destination,value,count);
}
#define memcpy bc_bridge_measure_copy
#define memset bc_bridge_measure_clear
#endif
#ifdef __linux__
#include <unistd.h>
#endif

#ifdef BC_SCALAR_WORK_PROBE
#include "output_run_probe.h"
#ifdef _WIN32
static __declspec(thread) bc_output_work_probe *output_work;
#else
static _Thread_local bc_output_work_probe *output_work;
#endif

void bc_output_work_observe(bc_output_work_probe *work){output_work=work;}

typedef struct output_work_sample {
 size_t dispatches, metadata, copied;
 uint32_t phase;
} output_work_sample;

static output_work_sample sample_pending(const bc_pending_machine *owner){
 const __typeof__(((bc_pending_machine *)0)->f_7) *meta=&owner->f_7;
 /* Machine.meta.stats.dispatched, cursor.metadata.total, cursor.output.total,
    and lifecycle.phase. Read counters while the machine remains owned here. */
 return (output_work_sample){meta->f_1.f_2,meta->f_0.f_6.f_0,
                            meta->f_0.f_2.f_6,(uint32_t)meta->f_6.f_3};
}

static void record_pending(const bc_pending_machine *owner,output_work_sample before){
 const output_work_sample after=sample_pending(owner);
 output_work->dispatches+=after.dispatches-before.dispatches;
 output_work->metadata+=after.metadata-before.metadata;
 output_work->copied+=after.copied-before.copied;
 output_work->after=after.phase;
}
#endif

/* Called with the corresponding typed Vec locked by the Engine owner.
 * Same-type initialized rows exchange positions. Vec length, provenance,
 * and the destructor for each resource stay with the typed caller. */
static bool swap_owner_rows(void *data,size_t capacity,size_t count,size_t stride,
                            void *temporary,size_t width,size_t index){
 if(!data || !width || stride!=width || count>capacity/width || index>=count)return false;
 if(index==count-1)return true;
#ifdef BC_SCALAR_WORK_PROBE
 if(output_work){++output_work->owner_swaps;output_work->moved_bytes+=3*width;}
#endif
 unsigned char *head=(unsigned char *)data+index*width;
 unsigned char *tail=(unsigned char *)data+(count-1)*width;
 memcpy(temporary,head,width);
 memcpy(head,tail,width);
 memcpy(tail,temporary,width);
 return true;
}

uint32_t bc_runtime_engine_swap_owner_tail(void *rows,uint32_t kind,uintptr_t index){
 switch(kind){
 case 0:{
  bc_engine_outputs *v=rows;
  bc_engine_output temporary;
  return swap_owner_rows(v->f_0,v->f_1,v->f_3,v->f_4,&temporary,sizeof(temporary),index)?0:1;
 }
 case 1:{
  __typeof__(((bc_engine *)0)->f_4) *v=rows;
  bc_engine_bound_input temporary;
  return swap_owner_rows(v->f_0,v->f_1,v->f_3,v->f_4,&temporary,sizeof(temporary),index)?0:1;
 }
 case 2:{
  __typeof__(((bc_engine *)0)->f_1) *v=rows;
  bc_engine_program temporary;
  return swap_owner_rows(v->f_0,v->f_1,v->f_3,v->f_4,&temporary,sizeof(temporary),index)?0:1;
 }
 default:return 1;
 }
}

typedef struct bc_engine_ticket { bc_abi_thread_identity owner; uintptr_t epoch; } bc_engine_ticket;
uint32_t bc_runtime_engine_bind(void *raw){
 bc_engine *e=raw;bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 s=B1(&e->f_0,id.thread,id.lifetime);uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}
static uint32_t admission(bc_engine *e,bc_engine_ticket *ticket){
 bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 s=B2(&e->f_0,id.thread,id.lifetime,true);if(!s){ticket->epoch=e->f_0.f_3;ticket->owner=id;}
 uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}
static uint32_t finish(bc_engine *e,bc_engine_ticket ticket,uint32_t result){
 /* Admission already authenticated this synchronous no-callback operation.
    No second lock acquisition can strand an already committed operation. */
#ifdef __linux__
 if(!bc_abi_thread_matches(ticket.owner)){return 10;}
#else
 if((uint64_t)GetCurrentThreadId()!=ticket.owner.thread){return 10;}
#endif
 uint32_t s=B3(&e->f_0,&e->f_9,&e->f_10,&e->f_12,&e->f_11,&e->f_13,ticket.owner.thread,ticket.owner.lifetime,ticket.epoch);
 return s?s:result;
}
static void reset_closed(bc_engine *e,uint32_t operation,uint32_t status){
 if(!status && operation==4){e->f_1=B6(e->f_1);e->f_2=B6(e->f_2);e->f_3=B7(e->f_3);e->f_4=B12(e->f_4);e->f_5=B12(e->f_5);e->f_6=B17(e->f_6);e->f_7=B17(e->f_7);e->f_8=B37(e->f_8);e->f_10=B43(e->f_10);e->f_9=B46(e->f_9);e->f_12=B57(e->f_12);}
}
uint32_t bc_runtime_engine_compile(void *raw,void *incoming,uintptr_t limit,uintptr_t deadline){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B4(&e->f_0,&e->f_1,(bc_engine_input *)incoming,limit,deadline);return finish(e,ticket,s);
}
static int compile_has_input(const bc_engine *e){
 const bc_compile_work *job=e->f_9.f_0;
 return e->f_9.f_3==1 && job->f_11;
}
uint32_t bc_runtime_engine_step_compile(void *raw,uintptr_t id){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=compile_has_input(e) ? B55(&e->f_0,&e->f_1,&e->f_9,&e->f_12,&e->f_11,&e->f_13,&e->f_8,id)
                 : B42(&e->f_0,&e->f_1,&e->f_9,&e->f_10,&e->f_11,&e->f_13,id);
 return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_begin_compile(void *raw,void *incoming,uintptr_t limit,uintptr_t deadline,uint32_t output){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B44(&e->f_0,&e->f_9,&e->f_10,(bc_engine_input *)incoming,limit,deadline,output!=0);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_begin_compile_input(void *raw,void *incoming,uintptr_t limit,uintptr_t deadline,uint32_t mode){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B54(&e->f_0,&e->f_9,&e->f_12,(bc_engine_input_entry *)incoming,limit,deadline,mode);
 return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_end_compile(void *raw,uintptr_t id,uint32_t detach){
 bc_engine *e=raw;bc_abi_thread_identity id_owner;uint32_t s=bc_abi_guard_enter(&id_owner);if(s)return s;
 s=B2(&e->f_0,id_owner.thread,id_owner.lifetime,false);
 if(!s)s=compile_has_input(e) ? B56(&e->f_0,&e->f_9,&e->f_12,&e->f_11,&e->f_13,id,detach!=0)
                     : B45(&e->f_0,&e->f_9,&e->f_10,&e->f_11,&e->f_13,id,detach!=0);
 uint32_t end=bc_abi_guard_leave(id_owner);return end?end:s;
}
uint32_t bc_runtime_engine_advance_compile_literals(void *meta,const void *selected,void *raw,void *candidate,void *meter,uint32_t collecting){
 bc_compile_work *job=raw;
 bc_compile_candidate *work=candidate;
 return B48(meta,selected,&job->f_9,&job->f_10,&work->f_1,&work->f_3,meter,collecting!=0);
}
uint32_t bc_runtime_engine_advance_compile_body(void *meta,const void *selected,void *raw,void *candidate,void *meter,uintptr_t deadline){
 bc_compile_work *job=raw;
 bc_compile_candidate *work=candidate;
 return B49(meta,selected,&job->f_9,work->f_2,job->f_12!=0,&job->f_10,&work->f_3,&work->f_0,&work->f_4,&work->f_5,
     &work->f_6,&work->f_7,&work->f_8,&work->f_14,&work->f_15,&work->f_16,&work->f_17,&work->f_18,&work->f_19,
     &work->f_20,meter,deadline,&job->f_13,&work->f_21,&job->f_8,
     sizeof(bc_compile_conditional_level),sizeof(bc_compile_conditional_slot),&work->f_22,&job->f_22);
}
uint32_t bc_runtime_engine_advance_nested_record(const uint8_t *source,uintptr_t length,void *s,void *p,
    const void *signatures,void *flow,void *progress,void *raw,void *meter,uintptr_t deadline,void *fuel,void *failure){
 bc_compile_conditional_slot *slot=raw;
 bc_compile_conditional_level *level=slot->f_0.f_0;
 return B66((fy_byte_slice){source,length},s,p,signatures,flow,progress,&level->f_0,&level->f_1,&level->f_2,
     &level->f_3,&level->f_4,meter,deadline,fuel,failure);
}
void bc_runtime_engine_seed_conditional_slot(void *raw,const void *cursor,const void *join,
    uintptr_t at,uintptr_t depth,uintptr_t structure,uint8_t phase,uint8_t metered){
 bc_compile_conditional_slot *slot=raw;
 bc_compile_conditional_level *level=slot->f_0.f_0;
 memcpy(&level->f_0.f_0,cursor,sizeof(level->f_0.f_0));
 memcpy(&level->f_0.f_1,join,sizeof(level->f_0.f_1));
 level->f_0.f_2=1;
 level->f_0.f_9=at;
 level->f_0.f_12=phase;
 level->f_0.f_13=depth;
 level->f_0.f_14=structure;
 level->f_0.f_15=metered!=0;
 slot->f_0.f_3=1;
}
#define BC_COMPILE_CONDITIONAL_CLEAR_BYTES 4096
uintptr_t bc_runtime_engine_clear_conditional_slot(void *raw,uintptr_t cleared){
 bc_compile_conditional_slot *slot=raw;
 const size_t remaining=sizeof(bc_compile_conditional_level)-cleared;
 const size_t length=remaining<BC_COMPILE_CONDITIONAL_CLEAR_BYTES?remaining:BC_COMPILE_CONDITIONAL_CLEAR_BYTES;
 /* An unseeded level owns storage but has no live element to drop. */
 slot->f_0.f_3=0;
 memset((uint8_t *)slot->f_0.f_0+cleared,0,length);
 return cleared+length;
}
/* Reserve a single SDK-owned slot before Fairy initializes its value. */
struct fy_std_system_heap_block_v0 {
 void *data;
 size_t size, alignment;
};
extern uint32_t fy_std_system_heap_allocate_v0(size_t,size_t,struct fy_std_system_heap_block_v0 *);
extern uint32_t fy_std_system_heap_deallocate_v0(struct fy_std_system_heap_block_v0 *);
static uint32_t reserve_single_slot(void **data,uintptr_t *bytes,uintptr_t *alignment,size_t size,size_t align){
 struct fy_std_system_heap_block_v0 block={0};
 const uint32_t status=fy_std_system_heap_allocate_v0(size,align,&block);
 if(status)return status;
 *data=block.data;
 *bytes=block.size;
 *alignment=block.alignment;
 return 0;
}
uint32_t bc_runtime_engine_reserve_conditional_level(void *raw){
 bc_compile_conditional_vector *level=raw;
 const size_t size=sizeof(bc_compile_conditional_level),align=_Alignof(bc_compile_conditional_level);
 if(level->f_0 || level->f_1 || level->f_2 || level->f_3 || level->f_4!=size || level->f_5!=align)return 1;
 return reserve_single_slot(&level->f_0,&level->f_1,&level->f_2,size,align);
}
uintptr_t bc_runtime_engine_compile_proof_storage(const void *raw){
 return raw?sizeof(bc_compile_proof):0;
}
uint32_t bc_runtime_engine_advance_compile_proof(void *raw,const void *selected,void *meter,void *failure){
 bc_compile_candidate *work=raw;
 return B50(&work->f_0,&work->f_10,work->f_9.f_0,selected,meter,failure);
}
uint32_t bc_runtime_engine_begin_compile_proof(void *raw,uint32_t input){
 bc_compile_candidate *work=raw;
 if(work->f_9.f_0 || work->f_9.f_1 || work->f_9.f_2 || work->f_9.f_3 ||
     work->f_9.f_4!=sizeof(bc_compile_proof) || work->f_9.f_5!=_Alignof(bc_compile_proof))return 2;
 uint32_t status=reserve_single_slot(&work->f_9.f_0,&work->f_9.f_1,&work->f_9.f_2,
     sizeof(bc_compile_proof),_Alignof(bc_compile_proof));
 if(status)return 2;
 bc_compile_proof *proof=work->f_9.f_0;
 /* The Fairy seed initializes every proof field before the vector becomes live. */
 B53(proof,input!=0,work->f_2!=0);
 work->f_9.f_3=1;
 return 0;
}
uint32_t bc_runtime_engine_begin_ordinary_retention(void *raw){
 bc_compile_candidate *work=raw;
 if(work->f_9.f_3!=1 || !work->f_9.f_0)return 7;
 return B52(work->f_9.f_0,&work->f_13);
}
uint32_t bc_runtime_engine_begin_input_retention(void *raw){
 bc_compile_candidate *work=raw;
 if(work->f_9.f_3!=1 || !work->f_9.f_0)return 7;
 return B58(work->f_9.f_0,&work->f_12);
}
uintptr_t bc_runtime_engine_output_proof_storage(const void *raw){
 return raw?sizeof(bc_compile_output_proof):0;
}
uintptr_t bc_runtime_engine_compile_image_storage(const void *raw){
 const bc_compile_candidate *work=raw;
 if(!work || work->f_10.f_4>UINTPTR_MAX/8)return 0;
 return work->f_10.f_4*8;
}
uint32_t bc_runtime_engine_append_freeze(void *raw,const uint8_t *data,uintptr_t length){
 __typeof__(((bc_output_stored *)0)->f_2) *image=raw;
 return fy_std_buffer_append_v0(&image->f_0,data,length);
}
uint32_t bc_runtime_engine_step_compile_freeze(void *raw,void *freeze,uintptr_t limit,uintptr_t deadline,uintptr_t *fuel,void *failure){
 bc_compile_candidate *work=raw;
 return B59(&work->f_1,&work->f_10,freeze,limit,deadline,fuel,failure);
}
uint32_t bc_runtime_engine_begin_output_proof(void *raw,uint32_t input){
 bc_compile_candidate *work=raw;
 if(work->f_11.f_0 || work->f_11.f_1 || work->f_11.f_2 || work->f_11.f_3 ||
     work->f_11.f_4!=sizeof(bc_compile_output_proof) || work->f_11.f_5!=_Alignof(bc_compile_output_proof))return 2;
 const uint32_t status=reserve_single_slot(&work->f_11.f_0,&work->f_11.f_1,&work->f_11.f_2,
     sizeof(bc_compile_output_proof),_Alignof(bc_compile_output_proof));
 if(status)return 2;
 bc_compile_output_proof *proof=work->f_11.f_0;
 B60(&proof->f_0,&proof->f_1,input!=0);
 work->f_11.f_3=1;
 return 0;
}
uint32_t bc_runtime_engine_step_output_proof(void *raw,const void *snapshot,void *meter,void *failure,uintptr_t *fuel){
 bc_compile_candidate *work=raw;
 bc_compile_output_proof *proof=work->f_11.f_0;
 return B61(&work->f_0,&work->f_10,&proof->f_0,&proof->f_1,snapshot,meter,failure,fuel);
}
typedef __typeof__(((bc_engine_program *)0)->f_5) bc_output_program_vector;
typedef __typeof__(((bc_compile_candidate *)0)->f_10) bc_output_image_vector;
typedef __typeof__(((bc_output_program *)0)->f_0) bc_output_stored_vector;
typedef __typeof__(((bc_output_stored *)0)->f_2) bc_output_image;
typedef __typeof__(((bc_output_stored *)0)->f_0) bc_compile_source_snapshot;
#define BC_OUTPUT_RETENTION_BYTES (sizeof(((bc_output_stored *)0)->f_0)+sizeof(((bc_output_stored *)0)->f_1))

/* Only the two inline, heap-free fields may be written while Stored.len is zero. */
static bc_output_stored *output_retention_slot(bc_output_stored_vector *retained){
 if(retained->f_3!=0 || retained->f_4!=sizeof(bc_output_stored) ||
    retained->f_1<sizeof(bc_output_stored) || !retained->f_0)return NULL;
 return retained->f_0;
}
static bc_output_program *output_retention_owner(bc_output_program_vector *programs){
 if(programs->f_3!=1 || programs->f_4!=sizeof(bc_output_program) ||
    programs->f_1<sizeof(bc_output_program) || !programs->f_0)return NULL;
 return programs->f_0;
}
static uint32_t copy_retention_fields(void *saved_snapshot,size_t source_size,void *saved_code,size_t code_size,
 const void *snapshot,const void *code,uintptr_t *copied,bool stage_wide){
 /* A staged wide Snapshot receives its backing by ownership transfer at publication. */
 const bc_compile_source_snapshot *owner=snapshot;
 const bool wide=owner->f_1.f_0 || owner->f_1.f_1 || owner->f_1.f_2 || owner->f_1.f_3;
 if(wide && !stage_wide)return 2;
 const size_t total=source_size+code_size;
 if(*copied>=total)return 2;
 size_t offset=*copied,remaining;
 unsigned char *target;
 const unsigned char *source;
 if(offset<source_size){
  target=saved_snapshot;
  source=snapshot;
  remaining=source_size-offset;
  if(wide){
   const size_t prefix=offsetof(bc_compile_source_snapshot,f_1);
   if(offset<prefix)remaining=prefix-offset;
   else source=NULL;
  }
 }else{
  offset-=source_size;
  target=saved_code;
  source=code;
  remaining=code_size-offset;
 }
 const size_t amount=remaining<1024?remaining:1024;
 if(source)memcpy(target+offset,source+offset,amount);
 else memset(target+offset,0,amount);
 *copied+=amount;
 return *copied==total;
}
typedef __typeof__(((bc_compile_candidate *)0)->f_12) bc_input_program_vector;
#define BC_INPUT_RETENTION_BYTES (sizeof(((bc_input_stored *)0)->f_0)+sizeof(((bc_input_stored *)0)->f_1))
static bc_input_program *input_retention_owner(bc_input_program_vector *programs){
 if(programs->f_3!=1 || programs->f_4!=sizeof(bc_input_program) ||
    programs->f_1<sizeof(bc_input_program) || !programs->f_0)return NULL;
 bc_input_program *owner=programs->f_0;
 if(owner->f_0.f_3!=0 || owner->f_0.f_4!=sizeof(bc_input_stored) ||
    owner->f_0.f_1<sizeof(bc_input_stored) || !owner->f_0.f_0)return NULL;
 return owner;
}
uint32_t bc_runtime_engine_copy_input_retention(void *raw,const void *snapshot,uintptr_t *copied){
 bc_compile_candidate *work=raw;
 bc_input_program *owner=input_retention_owner(&work->f_12);
 if(!owner)return 2;
 bc_input_stored *stored=owner->f_0.f_0;
 return copy_retention_fields(&stored->f_0,sizeof(stored->f_0),&stored->f_1,sizeof(stored->f_1),
    snapshot,&work->f_0,copied,false);
}
uint32_t bc_runtime_engine_seal_input_retention(void *raw,uintptr_t copied){
 bc_compile_candidate *work=raw;
 bc_input_program *owner=input_retention_owner(&work->f_12);
 bc_output_image_vector *image=&work->f_10;
 if(!owner || copied!=BC_INPUT_RETENTION_BYTES || image->f_3!=1 || !image->f_0 ||
    image->f_4!=sizeof(bc_output_image) || image->f_1<sizeof(bc_output_image))return 7;
 bc_input_stored *stored=owner->f_0.f_0;
 stored->f_2=*(const bc_output_image *)image->f_0;
 image->f_3=0;
 owner->f_0.f_3=1;
 return 0;
}
void bc_runtime_engine_take_input_retention(void *raw,void *outgoing){
 bc_compile_candidate *work=raw;
 bc_input_program_vector *target=outgoing;
 const bc_input_program_vector previous=work->f_12;
 work->f_12=*target;
 *target=previous;
}
typedef __typeof__(((bc_compile_candidate *)0)->f_13) bc_ordinary_program_vector;
#define BC_ORDINARY_RETENTION_BYTES (sizeof(((bc_ordinary_stored *)0)->f_0)+sizeof(((bc_ordinary_stored *)0)->f_1.f_0.f_0))
static bc_ordinary_program *ordinary_retention_owner(bc_ordinary_program_vector *programs){
 if(programs->f_3!=1 || programs->f_4!=sizeof(bc_ordinary_program) ||
    programs->f_1<sizeof(bc_ordinary_program) || !programs->f_0)return NULL;
 bc_ordinary_program *owner=programs->f_0;
 if(owner->f_0.f_3!=0 || owner->f_0.f_4!=sizeof(bc_ordinary_stored) ||
    owner->f_0.f_1<sizeof(bc_ordinary_stored) || !owner->f_0.f_0)return NULL;
 return owner;
}
uint32_t bc_runtime_engine_copy_ordinary_retention(void *raw,const void *snapshot,uintptr_t *copied){
 bc_compile_candidate *work=raw;
 bc_ordinary_program *owner=ordinary_retention_owner(&work->f_13);
 if(!owner)return 2;
 bc_ordinary_stored *stored=owner->f_0.f_0;
 return copy_retention_fields(&stored->f_0,sizeof(stored->f_0),&stored->f_1.f_0.f_0,sizeof(stored->f_1.f_0.f_0),
    snapshot,&work->f_0,copied,false);
}
uint32_t bc_runtime_engine_seal_ordinary_retention(void *raw,uintptr_t copied){
 bc_compile_candidate *work=raw;
 bc_ordinary_program *owner=ordinary_retention_owner(&work->f_13);
 bc_output_image_vector *image=&work->f_10;
 if(!owner || copied!=BC_ORDINARY_RETENTION_BYTES || image->f_3!=1 || !image->f_0 ||
    image->f_4!=sizeof(bc_output_image) || image->f_1<sizeof(bc_output_image))return 7;
 bc_ordinary_stored *stored=owner->f_0.f_0;
 stored->f_1.f_0.f_1=*(const bc_output_image *)image->f_0;
 stored->f_1.f_1=work->f_2;
 image->f_3=0;
 owner->f_0.f_3=1;
 return 0;
}
void bc_runtime_engine_take_ordinary_retention(void *raw,void *outgoing){
 bc_compile_candidate *work=raw;
 bc_ordinary_program_vector *target=outgoing;
 const bc_ordinary_program_vector previous=work->f_13;
 work->f_13=*target;
 *target=previous;
}
uint32_t bc_runtime_engine_copy_direct_output_retention(const void *code,const void *snapshot,void *retained,uintptr_t *copied){
 bc_output_stored *stored=output_retention_slot(retained);
 if(!stored)return 2;
 return copy_retention_fields(&stored->f_0,sizeof(stored->f_0),&stored->f_1,sizeof(stored->f_1),
    snapshot,code,copied,false);
}
uint32_t bc_runtime_engine_copy_output_retention(const void *raw,const void *snapshot,void *outgoing,uintptr_t *copied){
 const bc_compile_candidate *work=raw;
 bc_output_program *owner=output_retention_owner(outgoing);
 if(!owner)return 2;
 bc_output_stored *stored=output_retention_slot(&owner->f_0);
 if(!stored)return 2;
 return copy_retention_fields(&stored->f_0,sizeof(stored->f_0),&stored->f_1,sizeof(stored->f_1),
    snapshot,&work->f_0,copied,true);
}
uint32_t bc_runtime_engine_transfer_output_source(void *raw,void *outgoing){
 bc_input_entry *input=raw;
 if(input->f_0.f_0.f_3!=1 || !input->f_0.f_0.f_0 || input->f_0.f_0.f_4!=sizeof(bc_source_index_stored) ||
    input->f_0.f_0.f_1<sizeof(bc_source_index_stored))return 1;
 bc_source_index_stored *index=input->f_0.f_0.f_0;
 bc_compile_source_snapshot *source=&index->f_0;
 bc_output_program *owner=output_retention_owner(outgoing);
 if(!owner || owner->f_0.f_3!=1 || !owner->f_0.f_0 || owner->f_0.f_4!=sizeof(bc_output_stored) ||
    owner->f_0.f_1<sizeof(bc_output_stored) || !source->f_1.f_0)return 1;
 bc_output_stored *stored=owner->f_0.f_0;
 if(stored->f_0.f_1.f_0 || stored->f_0.f_1.f_1 || stored->f_0.f_1.f_2 || stored->f_0.f_1.f_3)return 1;
 stored->f_0.f_1=source->f_1;
 memset(&source->f_1,0,sizeof(source->f_1));
 return 0;
}
static void fill_output_retention(bc_output_stored *stored,const bc_output_image *image,
 const bc_output_preparation *prepared,uint32_t input,uint32_t emits){
 stored->f_2=*image;
 stored->f_3=input!=0;
 stored->f_4=emits!=0;
 stored->f_5=*prepared;
}
uint32_t bc_runtime_engine_seal_output_retention(void *outgoing,void *images,const void *prepared,uintptr_t copied,uint32_t input,uint32_t emits){
 bc_output_program *owner=output_retention_owner(outgoing);
 bc_output_image_vector *image=images;
 if(!owner || copied!=BC_OUTPUT_RETENTION_BYTES || image->f_3!=1 || !image->f_0 ||
    image->f_4!=sizeof(bc_output_image) || image->f_1<sizeof(bc_output_image))return 1;
 bc_output_stored *stored=output_retention_slot(&owner->f_0);
 if(!stored)return 1;
 fill_output_retention(stored,image->f_0,prepared,input,emits);
 image->f_3=0;
 owner->f_0.f_3=1;
 return 0;
}
uint32_t bc_runtime_engine_seal_direct_output_retention(void *raw,void *raw_image,const void *empty,
 const void *prepared,uintptr_t copied,uint32_t input,uint32_t emits){
 bc_output_stored_vector *retained=raw;
 bc_output_image *image=raw_image;
 bc_output_stored *stored=output_retention_slot(retained);
 if(!stored || copied!=BC_OUTPUT_RETENTION_BYTES)return 1;
 fill_output_retention(stored,image,prepared,input,emits);
 /* The caller still owns its stack Image, now with an empty backing. */
 *image=*(const bc_output_image *)empty;
 retained->f_3=1;
 return 0;
}
uint32_t bc_runtime_engine_finish_output_proof(void *raw,const void *snapshot,uintptr_t deadline,uintptr_t copied,void *outgoing,void *failure,const void *plan,uint32_t emits){
 bc_compile_candidate *work=raw;
 return B62(&work->f_0,&work->f_10,work->f_11.f_0,snapshot,deadline,copied,outgoing,failure,plan,emits!=0);
}
/* Both addresses refer to initialized vectors of the reviewed Program.output type. */
void bc_runtime_engine_exchange_compile_output(void *staging,void *outgoing){
 bc_output_program_vector *source=staging,*target=outgoing;
 const bc_output_program_vector previous=*source;
 *source=*target;
 *target=previous;
}
#define BC_COMPILE_CANDIDATE_CLEAR_BYTES 4096
uint32_t bc_runtime_engine_reserve_compile_candidate(void *raw,uintptr_t entry,uint32_t references,uintptr_t *cleared){
 bc_compile_candidates *storage=raw;
 const size_t size=sizeof(bc_compile_candidate),align=_Alignof(bc_compile_candidate);
 if(storage->f_3 || storage->f_4!=size || storage->f_5!=align || *cleared>size)return 4;
 if(!storage->f_0){
  if(storage->f_1 || storage->f_2 || *cleared)return 4;
  const uint32_t status=reserve_single_slot(&storage->f_0,&storage->f_1,&storage->f_2,size,align);
  if(status)return status;
 }else if(storage->f_1!=size || storage->f_2!=align){return 4;}
 bc_compile_candidate *work=storage->f_0;
 if(*cleared<size){
  const size_t remaining=size-*cleared;
  const size_t length=remaining<BC_COMPILE_CANDIDATE_CLEAR_BYTES?remaining:BC_COMPILE_CANDIDATE_CLEAR_BYTES;
  memset((unsigned char *)work+*cleared,0,length);
  *cleared+=length;
  return 0;
 }
 /* These descriptors start empty. Their element types are pinned by the
    reviewed transport. Publication follows complete Fairy field seeding. */
 #define BC_INIT_CANDIDATE_VEC(field,element) \
     do { work->field.f_4=sizeof(element); work->field.f_5=_Alignof(element); } while(0)
 BC_INIT_CANDIDATE_VEC(f_9,bc_compile_proof);
 BC_INIT_CANDIDATE_VEC(f_10,bc_output_image);
 BC_INIT_CANDIDATE_VEC(f_11,bc_compile_output_proof);
 BC_INIT_CANDIDATE_VEC(f_12,bc_input_program);
 BC_INIT_CANDIDATE_VEC(f_13,bc_ordinary_program);
 BC_INIT_CANDIDATE_VEC(f_21,bc_compile_conditional_slot);
 #undef BC_INIT_CANDIDATE_VEC
 work->f_2=references!=0;
 /* The expression driver initializes each scratch member before reading it. */
 B65(&work->f_0,&work->f_1,&work->f_3,&work->f_4,&work->f_5,&work->f_6,&work->f_7,&work->f_8,entry,references!=0);
 storage->f_3=1;
 return 0;
}
uintptr_t bc_runtime_engine_compile_candidate_width(void){return sizeof(bc_compile_candidate);}
void bc_runtime_engine_dispose_compile_candidate(void *raw){
 bc_compile_candidates *candidate=raw;
 if(!candidate->f_0)return;
 if(candidate->f_3>1 || candidate->f_1!=sizeof(bc_compile_candidate) ||
     candidate->f_2!=_Alignof(bc_compile_candidate))abort();
 bc_compile_candidate *work=candidate->f_0;
 struct fy_std_system_heap_block_v0 block={work,candidate->f_1,candidate->f_2};
 if(candidate->f_3==1)B47(work->f_9,work->f_10,work->f_11,work->f_12,work->f_13,work->f_21);
 if(fy_std_system_heap_deallocate_v0(&block))abort();
 candidate->f_0=NULL;
 candidate->f_1=0;
 candidate->f_2=0;
 candidate->f_3=0;
}
uint32_t bc_runtime_engine_compile_input(void *raw,void *incoming,uintptr_t limit,uintptr_t deadline){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B9(&e->f_0,&e->f_1,(bc_engine_input_entry *)incoming,limit,deadline);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_execute_input(void *raw,uintptr_t instance,const void *input){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B10(&e->f_0,&e->f_1,&e->f_3,&e->f_4,instance,(const bc_engine_snapshot *)input,&e->f_6);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_instance_input(void *raw,uintptr_t program,void *incoming,uintptr_t budget){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B11(&e->f_0,&e->f_1,&e->f_3,&e->f_4,incoming,program,budget,&e->f_6);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_compile_output(void *raw,void *incoming,uintptr_t limit,uint32_t mode,uintptr_t deadline){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=mode>5?1:mode?B14(&e->f_0,&e->f_1,(bc_engine_input_entry *)incoming,limit,mode,deadline,&e->f_8):B13(&e->f_0,&e->f_1,(bc_engine_input *)incoming,limit,deadline,&e->f_8);
 return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_instance_output(void *raw,uintptr_t program,void *input,uintptr_t budget,uintptr_t limit,uint32_t allowed,uintptr_t deadline){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B15(&e->f_0,&e->f_1,&e->f_3,&e->f_4,input,program,budget,limit,allowed,deadline,&e->f_6);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_take_output(void *raw,uintptr_t instance,void *outgoing){
 bc_engine *e=raw;bc_engine_ticket ticket={0};bc_abi_thread_identity owner;
 uint32_t s=bc_abi_guard_enter(&owner);if(s)return s;
 s=B2(&e->f_0,owner.thread,owner.lifetime,true);
 if(s==8||s==14){
  /* Already-owned output extraction is bounded maintenance, not guest work. */
  s=B16(&e->f_0,&e->f_3,&e->f_6,&e->f_7,instance,(bc_engine_outputs *)outgoing,&e->f_1);
  uint32_t end=bc_abi_guard_leave(owner);return end?end:s;
 }
 if(!s){ticket.owner=owner;ticket.epoch=e->f_0.f_3;}
 uint32_t end=bc_abi_guard_leave(owner);if(end)return end;if(s)return s;
 s=B16(&e->f_0,&e->f_3,&e->f_6,&e->f_7,instance,(bc_engine_outputs *)outgoing,&e->f_1);return finish(e,ticket,s);
}
static uint32_t call_with_input(void *raw,uint32_t operation,uintptr_t id,uintptr_t argument,
                                uintptr_t deadline,fy_byte_slice input){
 bc_engine *e=raw;bc_engine_ticket ticket={0};bc_abi_thread_identity owner;
 uint32_t s=bc_abi_guard_enter(&owner);if(s)return s;
 if(operation==16){
  /* Typed lowering has released its scratch. Retain the observed peak without
     starting an execution epoch or changing the last operation result. */
  s=B2(&e->f_0,owner.thread,owner.lifetime,false);
  if(!s)s=B5(&e->f_0,&e->f_1,&e->f_2,&e->f_3,&e->f_4,&e->f_5,&e->f_6,&e->f_7,operation,id,argument,deadline,input);
  uint32_t end=bc_abi_guard_leave(owner);return end?end:s;
 }
 s=B2(&e->f_0,owner.thread,owner.lifetime,true);
 if(s==8||s==14){
  s=B8(&e->f_0,&e->f_1,&e->f_2,&e->f_3,&e->f_4,&e->f_5,&e->f_6,&e->f_7,
       &e->f_9,&e->f_10,&e->f_12,&e->f_11,&e->f_13,owner.thread,owner.lifetime,operation,id,argument);
  reset_closed(e,operation,s);uint32_t end=bc_abi_guard_leave(owner);return end?end:s;
 }
 if(!s){ticket.owner=owner;ticket.epoch=e->f_0.f_3;}
 uint32_t end=bc_abi_guard_leave(owner);if(end)return end;if(s)return s;
 s=B5(&e->f_0,&e->f_1,&e->f_2,&e->f_3,&e->f_4,&e->f_5,&e->f_6,&e->f_7,operation,id,argument,deadline,input);reset_closed(e,operation,s);
 return finish(e,ticket,s);
}

uint32_t bc_runtime_engine_call_until(void *raw,uint32_t operation,uintptr_t id,uintptr_t argument,uintptr_t deadline){
 return call_with_input(raw,operation,id,argument,deadline,(fy_byte_slice){NULL,0});
}
uint32_t bc_runtime_engine_prepare_value_input(void *raw,uintptr_t id,uintptr_t bytes,uintptr_t deadline,
                                               const uint8_t *data,uintptr_t length){
 return call_with_input(raw,15,id,bytes,deadline,(fy_byte_slice){data,length});
}

uint32_t bc_runtime_engine_call(void *raw,uint32_t operation,uintptr_t id,uintptr_t argument){
 return bc_runtime_engine_call_until(raw,operation,id,argument,0);
}

#ifndef BC_ENGINE_SCALAR_PREVIEW
uint32_t bc_runtime_engine_retain_values(void *raw,void *incoming,const void *empty,const void *host_empty,uintptr_t deadline,const void *binding){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 typedef __typeof__(((bc_engine_program *)0)->f_10) bc_value_program;
 bc_value_program *source=incoming;
 bc_value_program owned=*source;
 *source=*(const bc_value_program *)empty;
 /* The single typed snapshot vector holds all Program-owned heap backing. */
 typedef __typeof__(((bc_engine_program *)0)->f_9) bc_host_programs;
 typedef __typeof__(((bc_engine_program *)0)->f_8) bc_entry_binding;
 s=B38(&e->f_0,&e->f_1,*(const bc_host_programs *)host_empty,0,0,deadline,owned,owned.f_0.f_1,*(const bc_entry_binding *)binding);
 return finish(e,ticket,s);
}

uint32_t bc_runtime_engine_retain_host(void *raw,void *incoming,const void *empty,uintptr_t deadline,const void *values_empty){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 typedef __typeof__(((bc_engine_program *)0)->f_9) bc_host_programs;
 bc_host_programs *source=incoming;
 /* B38 consumes the vector even on denial. Restore the caller's empty owner. */
 bc_host_programs owned=*source;
 *source=*(const bc_host_programs *)empty;
 typedef __typeof__(((bc_engine_program *)0)->f_10) bc_value_program;
 __typeof__(((bc_engine_program *)0)->f_8) binding={0};
 s=B38(&e->f_0,&e->f_1,owned,sizeof(bc_host_program),sizeof(bc_host_ir),deadline,*(const bc_value_program *)values_empty,0,binding);return finish(e,ticket,s);
}
#endif

/* Private typed event copies for one synchronous scalar batch. The SDK
   publishes results only after the Engine has left its admission. */
enum { BC_ENGINE_BATCH_CAPACITY=64 };
typedef struct bc_engine_batch {
    uintptr_t count, fuel, peak;
    __typeof__(((bc_engine *)0)->f_0.f_8) events[BC_ENGINE_BATCH_CAPACITY];
} bc_engine_batch;

uint32_t bc_runtime_engine_store_batch_event(void *raw,uintptr_t index,const void *event,
                                             uintptr_t fuel,uintptr_t peak){
    bc_engine_batch *batch=raw;
    if(!batch || !event || index!=batch->count || index>=BC_ENGINE_BATCH_CAPACITY)return 1;
    memcpy(&batch->events[index],event,sizeof(batch->events[index]));
    batch->fuel=fuel;
    batch->peak=peak;
    ++batch->count;
    return 0;
}

uint32_t bc_runtime_engine_prepare_host(void *raw,uintptr_t program,const void *run,
 const uint8_t *data,uintptr_t length,uintptr_t selected){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B39(&e->f_0,&e->f_1,&e->f_3,&e->f_6,&e->f_8,run,program,sizeof(bc_host_exchange),(fy_byte_slice){data,length},selected,NULL);return finish(e,ticket,s);
}
#ifndef BC_ENGINE_SCALAR_PREVIEW
uint32_t bc_runtime_engine_prepare_policy_value(void *raw,uintptr_t program,const void *run,
 const uint8_t *data,uintptr_t length,uintptr_t selected){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 /* A zero exchange stride selects typed preparation with no host Exchange. */
 s=B39(&e->f_0,&e->f_1,&e->f_3,&e->f_6,&e->f_8,run,program,0,(fy_byte_slice){data,length},selected,NULL);return finish(e,ticket,s);
}
#endif
uint32_t bc_runtime_engine_reply_host(void *raw,uintptr_t instance,uintptr_t run,uintptr_t request,
 uint8_t kind,const uint8_t *data,uintptr_t length,uintptr_t total,uintptr_t offset){
 bc_engine *e=raw;bc_engine_ticket ticket;uint32_t s=admission(e,&ticket);if(s)return s;
 s=B40(&e->f_0,&e->f_1,&e->f_3,&e->f_6,&e->f_7,instance,run,request,kind,(fy_byte_slice){data,length},total,offset);return finish(e,ticket,s);
}
uint32_t bc_runtime_engine_drive_host(void *raw,uint32_t mode,uintptr_t quantum,uintptr_t run,uintptr_t request,
 uint8_t kind,const uint8_t *data,uintptr_t length,void *transition,uintptr_t offset){
 bc_engine_output *owner=raw;
 return B41(&owner->f_3,mode,quantum,run,request,kind,(fy_byte_slice){data,length},transition,offset);
}
uint32_t bc_runtime_engine_seal_host(void *raw){
 bc_engine_output *owner=raw;
 uint32_t status=0;
 owner->f_3=B63(owner->f_3,&owner->f_1.f_0,&owner->f_1.f_1,&status);
 return status;
}

_Static_assert(offsetof(bc_host_exchange,f_0)==0 && offsetof(bc_host_exchange,f_1)==32 &&
               sizeof(((bc_host_exchange *)0)->f_1)==32,"host Buffer slots");

uintptr_t bc_runtime_engine_policy_slot_bytes(void){return sizeof(bc_engine_policy);}

/* Only layout facts cross this bridge; capacities/quota arithmetic stay Fairy. */
uintptr_t bc_runtime_engine_control_layout(uint32_t kind){
 switch(kind){
 case 0:return sizeof(bc_engine);case 1:return sizeof(bc_engine_program);
 case 2:return sizeof(bc_engine_instance);case 3:return sizeof(bc_engine_bound_input);
 case 4:return sizeof(bc_engine_output);case 5:return sizeof(bc_ordinary_entry);
 case 6:return sizeof(bc_compile_work);case 7:return sizeof(bc_input_entry);default:return 0;
 }
}
uint32_t bc_runtime_engine_control_access(const void *raw){
 const bc_engine *e=raw;bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 /* Access-only mode reads the owner and epoch without starting an admission. */
 s=B2((void *)&e->f_0,id.thread,id.lifetime,false);uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}

uintptr_t bc_runtime_engine_program_layout(uint32_t kind){
 switch(kind){
 case 0:return sizeof(bc_ordinary_stored);case 1:return sizeof(bc_ordinary_program);
 case 2:return sizeof(bc_input_stored);case 3:return sizeof(bc_input_program);
 case 4:return sizeof(bc_output_stored);case 5:return sizeof(bc_output_program);
 case 6:return sizeof(bc_engine_snapshot);
 case 7:return sizeof(bc_host_ir);
 case 8:return sizeof(bc_host_program);
 default:return 0;
 }
}

/* Actual SDK byte counts and emitted type widths only; Fairy checks the sums.
   source is an authentic typed Fairy owner, never an arbitrary public pointer. */
uintptr_t bc_runtime_engine_compile_fact(const void *source,uint32_t kind,uint32_t fact){
 if(kind==2 && fact==0 && source){
  typedef __typeof__(((bc_engine_program *)0)->f_10) bc_value_program;
  return ((const bc_value_program *)source)->f_0.f_4; /* Vec<Snapshot>.element_size */
 }
 if(kind>1)return 0;
 if(fact==0)return kind?sizeof(bc_input_entry):sizeof(bc_ordinary_entry);
 if(fact==3)return 8*sizeof(bc_source_index_stored);
 if(!source)return 0;
 if(fact==2)return kind?((const bc_engine_input_entry *)source)->f_1:((const bc_engine_input *)source)->f_1;
 if(fact!=1)return 0;
 return kind?((const bc_input_entry *)source)->f_0.f_0.f_1:((const bc_ordinary_entry *)source)->f_0.f_0.f_1;
}
uint32_t bc_runtime_engine_compile_preflight(void *raw,uint32_t mode,const void *selected){
 bc_engine *e=raw;bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 s=B2(&e->f_0,id.thread,id.lifetime,false);
 if(!s)s=B21(&e->f_0,&e->f_1,mode,0,0);
 if(!s&&selected){
  uint32_t kind=mode==1||mode==3;
  s=B21(&e->f_0,&e->f_1,mode,bc_runtime_engine_compile_fact(selected,kind,1),bc_runtime_engine_compile_fact(selected,kind,0));
 }
 uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}
uint32_t bc_runtime_engine_input_preflight(void *raw,uintptr_t program,uintptr_t budget,
 const void *input,uint32_t output,uintptr_t limit,uint32_t allowed){
 bc_engine *e=raw;bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 s=B2(&e->f_0,id.thread,id.lifetime,false);
 if(!s)s=B23(&e->f_0,&e->f_1,&e->f_3,program,budget,(const bc_engine_snapshot *)input,output,limit,allowed,sizeof(bc_engine_snapshot),&e->f_4,&e->f_6);
 uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}
uintptr_t bc_runtime_engine_output_fact(const void *source,uint32_t fact){
 if(fact==0)return sizeof(bc_engine_output);
 if(fact==1&&source)return ((const bc_engine_outputs *)source)->f_1;
 return 0;
}
uint32_t bc_runtime_engine_output_preflight(void *raw,uintptr_t instance){
 bc_engine *e=raw;bc_abi_thread_identity id;uint32_t s=bc_abi_guard_enter(&id);if(s)return s;
 s=B2(&e->f_0,id.thread,id.lifetime,false);
 if(!s)s=B24(&e->f_0,&e->f_3,&e->f_6,instance,sizeof(bc_engine_output),&e->f_1);
 uint32_t end=bc_abi_guard_leave(id);return end?end:s;
}

/* The optional CALL plan and three frame banks share the Core allocation. */
enum { BC_REGISTERS_PER_FRAME = 128, BC_STATIC_WORDS_PER_FRAME = 16,
       BC_PENDING_FRAME_BYTES = BC_REGISTERS_PER_FRAME * sizeof(int64_t) +
          sizeof(uintptr_t) + BC_STATIC_WORDS_PER_FRAME * sizeof(uint32_t) };
_Static_assert(BC_PENDING_FRAME_BYTES==1096, "reviewed Windows x64 frame size");
_Static_assert(_Alignof(int64_t)>=_Alignof(uintptr_t) &&
               _Alignof(uintptr_t)>=_Alignof(uint32_t), "aligned frame banks");
_Static_assert(sizeof(bc_pending_core)%_Alignof(int64_t)==0, "aligned register tail");
_Static_assert(sizeof(bc_pending_core)%_Alignof(bc_call_copy_plan)==0, "aligned CALL plan");
_Static_assert(sizeof(bc_call_copy_plan)%_Alignof(int64_t)==0, "aligned registers after CALL plan");
uintptr_t bc_runtime_pending_copy_plan_stride(void){return sizeof(bc_call_copy_plan);}
uintptr_t bc_runtime_pending_core_stride(void){return sizeof(bc_pending_core);}
uintptr_t bc_runtime_pending_machine_stride(void){return sizeof(bc_pending_machine);}
uint32_t bc_runtime_pending_reserve_slots(void *raw,void *execution){
 __typeof__(((bc_engine_output *)0)->f_2) *storage=raw;
 __typeof__(((bc_engine_output *)0)->f_1) *run=execution;
 __typeof__(run->f_1) *published=&run->f_1;
 const size_t size=sizeof(bc_pending_machine),align=_Alignof(bc_pending_machine);
 if(storage->f_0 || storage->f_1 || storage->f_2 || storage->f_3 || storage->f_4!=size || storage->f_5!=align)return 1;
 if(published->f_0 || published->f_1 || published->f_2 || published->f_3 ||
    published->f_4!=72 || published->f_5!=_Alignof(uint64_t))return 1;
 /* Both vectors stay empty until typed pushes. Fairy owns each allocation
    immediately, including the first slot if the second reservation fails. */
 const uint32_t status=reserve_single_slot(&storage->f_0,&storage->f_1,&storage->f_2,size,align);
 if(status)return status;
 return reserve_single_slot(&published->f_0,&published->f_1,&published->f_2,published->f_4,published->f_5);
}
static uint32_t advance_pending_machine(bc_pending_machine *owner,const void *program,const void *input,uint32_t operation,uintptr_t quantum,uint32_t has_calls){
 if(operation==1 && owner->f_7.f_6.f_3<=2)
  return B34(program,input,&owner->f_7,&owner->f_0,&owner->f_1,&owner->f_2,&owner->f_3,&owner->f_4,&owner->f_5,&owner->f_6,quantum);
 bc_pending_core *c=owner->f_0.f_0;
 const uintptr_t length=owner->f_0.f_3;
 const size_t prefix=sizeof(*c)+(has_calls?sizeof(bc_call_copy_plan):0);
 if(!c || has_calls>1 || length<prefix+2*BC_PENDING_FRAME_BYTES || length>prefix+32*BC_PENDING_FRAME_BYTES ||
    length!=owner->f_0.f_1 || (length-prefix)%BC_PENDING_FRAME_BYTES!=0)return 5;
 if(operation==1 && owner->f_7.f_6.f_3==3)return B35(&owner->f_7,c,quantum);
 uint8_t *storage=owner->f_0.f_0;
 int64_t *registers=(int64_t *)(storage+prefix);
 fy_mut_struct_slice copy_plan={has_calls?storage+sizeof(*c):NULL,has_calls};
 const uintptr_t rows=(length-prefix)/BC_PENDING_FRAME_BYTES;
 const uintptr_t register_count=rows*BC_REGISTERS_PER_FRAME;
 uintptr_t *live=(uintptr_t *)(registers+register_count);
 uint32_t *words=(uint32_t *)(live+rows);
 return B26(program,input,&owner->f_7,&c->f_0,&c->f_1,
  (fy_mut_usize_slice){live,rows},(fy_mut_u32_slice){words,rows*BC_STATIC_WORDS_PER_FRAME},
  (fy_mut_i64_slice){registers,register_count},&c->f_2,copy_plan,
  &owner->f_1,&owner->f_2,&owner->f_3,&owner->f_4,&owner->f_5,&owner->f_6,operation,quantum);
}
uint32_t bc_runtime_pending_advance(void *raw,const void *program,const void *input,uint32_t operation,uintptr_t quantum,uint32_t has_calls){
 bc_pending_machine *owner=raw;
#ifdef BC_SCALAR_WORK_PROBE
 if(output_work){
  const output_work_sample before=sample_pending(owner);
  if(!output_work->advances && !output_work->cancels && !output_work->expires)output_work->before=before.phase;
  ++output_work->advances;
  const uint32_t status=advance_pending_machine(owner,program,input,operation,quantum,has_calls);
  record_pending(owner,before);
  return status;
 }
#endif
 return advance_pending_machine(owner,program,input,operation,quantum,has_calls);
}

static uint32_t maintain_pending_machine(bc_pending_machine *owner,uint32_t operation,void *outgoing){
 bc_pending_core *c=owner->f_0.f_0;
 return B27(&owner->f_7,&c->f_1,&owner->f_1,&owner->f_4,&owner->f_6,outgoing,operation,&c->f_2.f_1);
}

uint32_t bc_runtime_pending_maintenance(void *raw,uint32_t operation,void *outgoing){
 bc_pending_machine *owner=raw;
#ifdef BC_SCALAR_WORK_PROBE
 if(output_work){
  const output_work_sample before=sample_pending(owner);
  if(!output_work->advances && !output_work->cancels && !output_work->expires && !output_work->seals)output_work->before=before.phase;
  if(operation==0)++output_work->cancels;
  if(operation==1)++output_work->seals;
  if(operation==2)++output_work->expires;
  const uint32_t status=maintain_pending_machine(owner,operation,outgoing);
  record_pending(owner,before);
  return status;
 }
#endif
 return maintain_pending_machine(owner,operation,outgoing);
}

uint32_t bc_runtime_pending_initialize(void *raw,const void *state,uint32_t has_calls){
 bc_pending_machine *owner=raw;bc_pending_core *c=owner->f_0.f_0;
 uint8_t *storage=owner->f_0.f_0;
 fy_mut_struct_slice copy_plan={has_calls?storage+sizeof(*c):NULL,has_calls};
 B29(owner,c,state,copy_plan);return 0;
}
uint32_t bc_runtime_engine_step_output(void *raw,const void *program,const void *input,uintptr_t quantum,uintptr_t deadline){
 bc_engine_output *owner=raw;
 uint32_t status=B31(&owner->f_2,&owner->f_1.f_0,&owner->f_1.f_1,program,input,quantum,deadline);
 owner->f_2=B32(owner->f_2);
 owner->f_1.f_1=B36(owner->f_1.f_1,owner->f_2.f_3==0);
 return status;
}
uint32_t bc_runtime_engine_cancel_output(void *raw,uintptr_t deadline){
 bc_engine_output *owner=raw;return B33(&owner->f_2,deadline);
}
#ifdef BC_SDK_COMPILE_METRICS
#undef memcpy
#undef memset
#endif
