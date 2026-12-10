/* Measure the real native Engine dispatches exercised by the Fairy fixtures.
 * These assertions count SDK requests and explicit bridge memory operations.
 * Generated Fairy assignments and platform allocator internals are separate.
 */
#include <assert.h>
#include <stdio.h>

extern void probe_begin_compile_call(size_t);
extern void probe_end_compile_call(size_t *,size_t *,size_t *,size_t *);

enum { COMPILE_PHASES=19, COMPILE_BEGIN=19, COMPILE_CANCEL=20, COMPILE_DETACH=21,
       COMPILE_CALLS=22, COMPILE_MAX_FREES=40 };
typedef struct compile_call_metrics {
    size_t calls,allocations,requested,frees,cleared,copied;
    size_t bank_requests,requested_with_bank;
} compile_call_metrics;

static compile_call_metrics compile_metrics[COMPILE_CALLS];
static unsigned compile_phase;
static struct { size_t calls, rows, max_rows; } binding_rows[4];
static size_t compile_cleared,compile_copied;
static size_t scalar_condition_calls,scalar_condition_bytes;
static size_t conditional_projection_calls,conditional_projection_bytes;
static size_t conditional_record_calls,conditional_record_bytes;
static size_t unmetered_control_calls,unmetered_control_bytes;
static size_t nested_statement_calls,nested_statement_bytes;
static size_t partial_candidate_cancels;
static size_t conditional_clear_calls,conditional_clear_completions,partial_conditional_cancels;

uintptr_t bc_runtime_engine_test_conditional_cleared(const void *owner){
    const bc_engine *e=owner;
    const bc_compile_work *job=e->f_9.f_0;
    return e->f_9.f_3==1 && job->f_1==6?job->f_22:0;
}
static bool compile_measuring,compile_scalar_condition,compile_unmetered_control,compile_nested_statement;
static bool compile_conditional_projection,compile_conditional_record;

void bc_runtime_engine_test_binding_rows(uint8_t kind,size_t rows){
    if(!compile_measuring || compile_phase!=6)return;
    assert(kind<4 && rows<=64);
    binding_rows[kind].calls++;
    binding_rows[kind].rows+=rows;
    if(rows>binding_rows[kind].max_rows)binding_rows[kind].max_rows=rows;
}

static void *bc_compile_test_memset(void *destination,int value,size_t length){
    if(compile_measuring)compile_cleared+=length;
    return memset(destination,value,length);
}
static void *bc_compile_test_memcpy(void *destination,const void *source,size_t length){
    if(compile_measuring)compile_copied+=length;
    return memcpy(destination,source,length);
}
static void begin_compile_measurement(size_t match_size){
    assert(!compile_measuring);
    compile_cleared=compile_copied=0;
    compile_measuring=true;
    probe_begin_compile_call(match_size);
}
static size_t max_size(size_t a,size_t b){return a>b?a:b;}
static void end_compile_measurement(unsigned phase,size_t alloc_limit,size_t request_limit,
                                    size_t free_limit,size_t clear_limit,size_t copy_limit){
    size_t allocations,requested,frees,bank_requests;
    assert(compile_measuring&&phase<COMPILE_CALLS);
    probe_end_compile_call(&allocations,&requested,&frees,&bank_requests);
    compile_measuring=false;
    if(allocations>alloc_limit||requested>request_limit||frees>free_limit||
       compile_cleared>clear_limit||compile_copied>copy_limit){
        fprintf(stderr,"compile phase %u: alloc %zu/%zu bytes %zu/%zu free %zu/%zu memset %zu/%zu memcpy %zu/%zu\n",
                phase,allocations,alloc_limit,requested,request_limit,frees,free_limit,
                compile_cleared,clear_limit,compile_copied,copy_limit);
        abort();
    }
    compile_call_metrics *metrics=&compile_metrics[phase];
    metrics->calls++;
    metrics->allocations=max_size(metrics->allocations,allocations);
    metrics->requested=max_size(metrics->requested,requested);
    metrics->frees=max_size(metrics->frees,frees);
    metrics->cleared=max_size(metrics->cleared,compile_cleared);
    metrics->copied=max_size(metrics->copied,compile_copied);
    if(compile_scalar_condition){
        scalar_condition_calls++;
        scalar_condition_bytes=max_size(scalar_condition_bytes,requested);
        compile_scalar_condition=false;
    }
    if(compile_conditional_projection){
        conditional_projection_calls++;
        conditional_projection_bytes=max_size(conditional_projection_bytes,requested);
        compile_conditional_projection=false;
    }
    if(compile_conditional_record){
        conditional_record_calls++;
        conditional_record_bytes=max_size(conditional_record_bytes,requested);
        compile_conditional_record=false;
    }
    if(compile_unmetered_control){
        unmetered_control_calls++;
        unmetered_control_bytes=max_size(unmetered_control_bytes,requested);
        compile_unmetered_control=false;
    }
    if(compile_nested_statement){
        nested_statement_calls++;
        nested_statement_bytes=max_size(nested_statement_bytes,requested);
        compile_nested_statement=false;
    }
    if(bank_requests){
        metrics->bank_requests=max_size(metrics->bank_requests,bank_requests);
        metrics->requested_with_bank=max_size(metrics->requested_with_bank,requested);
    }
}
uint32_t bc_runtime_engine_begin_compile(void *owner,void *incoming,uintptr_t image_limit,uintptr_t deadline,uint32_t output){
    begin_compile_measurement(0);
    uint32_t status=bc_unmeasured_begin_compile(owner,incoming,image_limit,deadline,output);
    end_compile_measurement(COMPILE_BEGIN,0,0,0,0,0);
    return status;
}
uint32_t bc_runtime_engine_begin_compile_input(void *owner,void *incoming,uintptr_t image_limit,uintptr_t deadline,uint32_t mode){
    begin_compile_measurement(0);
    uint32_t status=bc_unmeasured_begin_compile_input(owner,incoming,image_limit,deadline,mode);
    end_compile_measurement(COMPILE_BEGIN,0,0,0,0,0);
    return status;
}
uint32_t bc_runtime_engine_step_compile(void *owner,uintptr_t id){
    const bc_engine *e=owner;
    const bc_compile_work *job=e->f_9.f_0;
    assert(e->f_9.f_3==1);
    const unsigned phase=job->f_1;
    assert(phase<COMPILE_PHASES);
    compile_phase=phase;
    const bool output=job->f_12!=0;
    size_t allocations=0,bytes=0,frees=COMPILE_MAX_FREES,cleared=0,copied=0;
    switch(phase){
    case 1:
        allocations=1;bytes=sizeof(bc_compile_candidate);cleared=BC_COMPILE_CANDIDATE_CLEAR_BYTES;break;
    case 2:
        allocations=1;bytes=output?sizeof(bc_compile_output_proof):sizeof(bc_compile_proof);break;
    case 6: {
        const bc_compile_conditional_level *level=NULL;
        allocations=2;bytes=sizeof(*level)+32*sizeof(bc_compile_conditional_slot);
        cleared=BC_COMPILE_CONDITIONAL_CLEAR_BYTES;
        copied=sizeof(level->f_0.f_0)+sizeof(level->f_0.f_1);
        break;
    }
    case 7:
        allocations=2;bytes=4096+8*sizeof(bc_output_image);break;
    case 12:
        if(!output){
            allocations=2;
            bytes=job->f_11?8*(sizeof(bc_input_stored)+sizeof(bc_input_program))
                          :8*(sizeof(bc_ordinary_stored)+sizeof(bc_ordinary_program));
        }
        break;
    case 15:
        allocations=2;bytes=8*(sizeof(bc_output_stored)+sizeof(bc_output_program));break;
    case 16:
        copied=1024;break;
    }
    if(phase==6 && e->f_11.f_3==1){
        const bc_compile_candidate *work=e->f_11.f_0;
        /* Reservation and work in parked levels have their own dispatch. */
        const bool parked=work->f_4.f_16!=0 || work->f_17.f_3.f_8==6 ||
            work->f_17.f_3.f_8==5 || work->f_19.f_5==12;
        compile_scalar_condition=work->f_4.f_15.f_3.f_8==6 && !parked;
        const uint8_t operand_phase=work->f_16.f_12;
        compile_conditional_projection=compile_scalar_condition && operand_phase>=4 && operand_phase<=8;
        compile_conditional_record=compile_scalar_condition && operand_phase==10;
        compile_unmetered_control=job->f_6==0 && job->f_13==UINTPTR_MAX && work->f_4.f_2==19;
        /* The parked child may reserve storage while its parent's statement
         * remains active. The body-wide phase row still counts that request. */
        compile_nested_statement=work->f_16.f_8 && work->f_16.f_4 && !parked;
    }
    const uintptr_t batches=job->f_4;
    const bool initializing=phase==1 && e->f_11.f_3==0;
    const uintptr_t candidate_cleared=job->f_22;
    const uintptr_t fuel=job->f_13;
    begin_compile_measurement(phase==6?COMPILE_BANK_REQUEST_BYTES:0);
    uint32_t status=bc_unmeasured_step_compile(owner,id);
    if(initializing && job->f_1==1){
        const size_t remaining=sizeof(bc_compile_candidate)-candidate_cleared;
        const size_t amount=remaining<BC_COMPILE_CANDIDATE_CLEAR_BYTES?remaining:BC_COMPILE_CANDIDATE_CLEAR_BYTES;
        assert(job->f_4==batches+1 && job->f_2==0);
        assert(job->f_22==candidate_cleared+amount && compile_cleared==amount);
        assert((e->f_11.f_3==1)==(remaining==0));
    }
    if(phase==6){
        assert(job->f_4>=batches && job->f_4-batches<=1);
        if(compile_cleared){
            assert(job->f_4==batches+1 && job->f_13==fuel);
            assert(job->f_22==candidate_cleared+compile_cleared && !compile_copied);
            conditional_clear_calls++;
            if(job->f_22==sizeof(bc_compile_conditional_level))conditional_clear_completions++;
        }
    }
    if(compile_scalar_condition || compile_unmetered_control || compile_nested_statement){assert(job->f_2==0);}
    end_compile_measurement(phase,allocations,bytes,frees,cleared,copied);
    return status;
}
uint32_t bc_runtime_engine_end_compile(void *owner,uintptr_t id,uint32_t detach){
    const bc_engine *e=owner;
    const bool partial=!detach && e->f_11.f_0 && e->f_11.f_3==0;
    const bc_compile_work *job=e->f_9.f_0;
    const bool partial_conditional=!detach && e->f_9.f_3==1 && job->f_1==6 &&
        job->f_22 && job->f_22<sizeof(bc_compile_conditional_level);
    begin_compile_measurement(0);
    uint32_t status=bc_unmeasured_end_compile(owner,id,detach);
    if(partial && !status){
        assert(!e->f_11.f_0 && e->f_11.f_3==0);
        partial_candidate_cancels++;
    }
    if(partial_conditional && !status)partial_conditional_cancels++;
    end_compile_measurement(detach?COMPILE_DETACH:COMPILE_CANCEL,0,0,detach?0:COMPILE_MAX_FREES,0,0);
    return status;
}
static void bc_write_compile_bounds(void){
    FILE *out=fopen("compile-call-bounds.json","wb");
    assert(out);
    assert(fprintf(out,"{\"candidateBytes\":%zu,\"candidateClearChunkBytes\":%zu,\"partialCandidateCancels\":%zu,"
        "\"proofBytes\":%zu,\"outputProofBytes\":%zu,"
        "\"conditionalLevelBytes\":%zu,\"conditionalDirectoryBytes\":%zu,\"bankRequestBytes\":%zu,"
        "\"conditionalClearCalls\":%zu,\"conditionalClearCompletions\":%zu,\"partialConditionalCancels\":%zu,"
        "\"scalarConditionCalls\":%zu,\"scalarConditionRequestedBytes\":%zu,"
        "\"conditionalProjectionCalls\":%zu,\"conditionalProjectionRequestedBytes\":%zu,"
        "\"conditionalRecordCalls\":%zu,\"conditionalRecordRequestedBytes\":%zu,"
        "\"unmeteredControlCalls\":%zu,\"unmeteredControlRequestedBytes\":%zu,"
        "\"nestedStatementCalls\":%zu,\"nestedStatementRequestedBytes\":%zu,\"bodyBindingRows\":{",
        sizeof(bc_compile_candidate),(size_t)BC_COMPILE_CANDIDATE_CLEAR_BYTES,partial_candidate_cancels,
        sizeof(bc_compile_proof),sizeof(bc_compile_output_proof),
        sizeof(bc_compile_conditional_level),32*sizeof(bc_compile_conditional_slot),COMPILE_BANK_REQUEST_BYTES,
        conditional_clear_calls,conditional_clear_completions,partial_conditional_cancels,
        scalar_condition_calls,scalar_condition_bytes,conditional_projection_calls,conditional_projection_bytes,
        conditional_record_calls,conditional_record_bytes,unmetered_control_calls,unmetered_control_bytes,
        nested_statement_calls,nested_statement_bytes)>0);
    const char *const binding_names[]={"saved","loaded","checkedPrefix","appendedSuffix"};
    for(unsigned i=0;i<4;i++){
        assert(fprintf(out,"%s\"%s\":{\"calls\":%zu,\"rows\":%zu,\"maxRows\":%zu}",
            i?",":"",binding_names[i],binding_rows[i].calls,binding_rows[i].rows,binding_rows[i].max_rows)>0);
    }
    assert(fputs("},\"phases\":[",out)!=EOF);
    for(unsigned i=0;i<COMPILE_CALLS;i++){
        const compile_call_metrics *row=&compile_metrics[i];
        assert(fprintf(out,"%s{\"phase\":%u,\"calls\":%zu,\"allocations\":%zu,"
            "\"requestedBytes\":%zu,\"frees\":%zu,\"clearedBytes\":%zu,\"copiedBytes\":%zu,"
            "\"bankSizedRequests\":%zu,\"requestedBytesWithBank\":%zu}",
            i?",":"",i,row->calls,row->allocations,row->requested,row->frees,row->cleared,row->copied,
            row->bank_requests,row->requested_with_bank)>0);
    }
    assert(fputs("]}\n",out)!=EOF);
    assert(fclose(out)==0);
}
