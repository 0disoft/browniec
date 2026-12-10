/* The ordinary owner admission remains the authority for every operation.
 * Keep tokens unique within the elected image without adding an ABI 2 kind. */
#ifdef _WIN32
static volatile LONG64 last_session_token;
#else
static _Atomic(uint64_t) last_session_token;
#endif

static uint64_t next_session_token(void){
#ifdef _WIN32
    LONG64 prior=InterlockedCompareExchange64(&last_session_token,0,0);
    while(prior<INT64_MAX){
        LONG64 observed=InterlockedCompareExchange64(&last_session_token,prior+1,prior);
        if(observed==prior){return (uint64_t)(prior+1);}
        prior=observed;
    }
#else
    uint64_t prior=atomic_load_explicit(&last_session_token,memory_order_relaxed);
    while(prior<INT64_MAX){
        if(atomic_compare_exchange_weak_explicit(&last_session_token,&prior,prior+1,
                memory_order_relaxed,memory_order_relaxed)){return prior+1;}
    }
#endif
    return 0;
}

static uint32_t enter_session(bc_handle engine,uint64_t token,bc_abi_registry_admission *admission,
                              preview_engine **out){
    uint32_t status=bc_abi_registry_enter(engine,ENGINE_HANDLE,engine,admission);
    if(status!=BC_OK){return status;}
    preview_engine *owner=(preview_engine *)(uintptr_t)admission->object;
    if(owner->revision!=BC_ABI_REVISION ||
       (token && (!owner->staged_program || owner->staged_token!=token))){
        leave_preview(admission);
        return BC_INVALID_HANDLE;
    }
    *out=owner;
    return BC_OK;
}

typedef struct preview_preparation {
    __typeof__(P28((bc_engine *)NULL,NULL,0,0).p_0) snapshot;
    __typeof__(P29((bc_engine *)NULL,0,0).p_0) state;
    size_t charge;
} preview_preparation;

typedef struct preview_output_preparation {
    preview_preparation base;
    size_t output_limit;
} preview_output_preparation;

enum {SESSION_SOURCE, SESSION_PROJECT, SESSION_DEFERRED, SESSION_SCALAR_PROJECT, SESSION_SCALAR_PROJECT_V2, SESSION_SCALAR_PROJECT_V3,
    SESSION_SCALAR_PROJECT_V4, SESSION_PROJECT_OUTPUT};
enum {SCALAR_PROJECT_SOURCE_LIMIT=4, OUTPUT_PROJECT_SOURCE_LIMIT=4, OUTPUT_PROJECT_BYTE_LIMIT=4096};

static uint32_t begin_preparation(preview_engine *owner,const bc_source *rows,size_t count,size_t total,
                                  size_t output_limit,size_t *index,size_t *start,size_t *end){
    __typeof__(P29(&owner->engine,count,total)) configured=output_limit?
        P66(&owner->engine,count,total,output_limit):P29(&owner->engine,count,total);
    if(configured.tag!=FY_RESULT_OK){return preview_status(configured.p_1.f_0);}
    /* The only dynamic data retained here is the copied wide source buffer.
       Charge the storage before taking ownership from caller memory. */
    const size_t width=output_limit?sizeof(preview_output_preparation):sizeof(preview_preparation);
    const size_t charge=width+total;
    uint32_t status=preview_status(P19(&owner->engine,charge));
    if(status!=BC_OK){return status;}
    preview_preparation *prepared=preview_allocate(width,false);
    if(!prepared){refund_control(owner,charge);return BC_ALLOCATION_ERROR;}
    __typeof__(P28(&owner->engine,rows,count,total)) copied=P28(&owner->engine,rows,count,total);
    if(copied.tag!=FY_RESULT_OK){
        status=preview_status(copied.p_1.f_0);
        *index=copied.p_1.f_1.f_1.f_0;
        *start=copied.p_1.f_1.f_1.f_1;
        *end=copied.p_1.f_1.f_1.f_2;
        free_control(owner,prepared,charge);
        return status;
    }
    *prepared=(preview_preparation){.snapshot=copied.p_0,.state=configured.p_0,.charge=charge};
    if(output_limit){((preview_output_preparation *)prepared)->output_limit=output_limit;}
    SCALAR_WORK_COUNT(snapshot_bridge_bytes,width);
    owner->staged_preparation=prepared;
    return BC_OK;
}

static uint32_t begin_session_impl(bc_handle engine,const bc_source *rows,size_t count,bc_slice module,bc_slice function,
    uint64_t *token,bc_diagnostic *diagnostic,unsigned profile,size_t output_limit){
    if(token){*token=0;}
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_OK;
    bc_abi_registry_admission admission;
    preview_engine *owner=NULL;
    size_t index=SIZE_MAX,start=0,end=0;
    const size_t file_limit=P25(), total_limit=profile!=SESSION_SOURCE?P27():file_limit;
    const bool output=profile==SESSION_PROJECT_OUTPUT;
    const bool scalar=profile>=SESSION_SCALAR_PROJECT && !output;
    const size_t source_limit=output?OUTPUT_PROJECT_SOURCE_LIMIT:scalar?SCALAR_PROJECT_SOURCE_LIMIT:PREVIEW_SOURCE_LIMIT;
    if(!token || !rows || !count || !module.data || !module.len || !function.data || !function.len ||
       (output && !output_limit)){
        status=BC_BAD_ARGUMENT;
    }else if(count>source_limit || module.len>128 || function.len>64 || output_limit>OUTPUT_PROJECT_BYTE_LIMIT){
        status=BC_RESOURCE_LIMIT;
    }
    size_t total=0;
    for(size_t i=0;status==BC_OK && i<count;++i){
        SCALAR_WORK_COUNT(checked_rows,1);
        const bc_source row=rows[i];
        if(!row.module.data || !row.module.len || !row.source_utf8.data || !row.source_utf8.len){
            status=BC_BAD_ARGUMENT;
        }else if(row.module.len>128 || row.source_utf8.len>file_limit || row.source_utf8.len>total_limit-total){
            status=BC_RESOURCE_LIMIT;
        }else{total+=row.source_utf8.len;}
    }
    if(status==BC_OK){status=enter_session(engine,0,&admission,&owner);}
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,index,start,end);}
    if(owner->staged_program){status=BC_BUSY;}
    else{
        uint64_t identity=next_session_token();
        if(!identity){status=BC_RESOURCE_LIMIT;}
        else{
            preview_child *program=new_program(owner,module,function,&status);
            if(program){
                if(profile==SESSION_DEFERRED || scalar || output){
                    status=begin_preparation(owner,rows,count,total,output_limit,&index,&start,&end);
                }else{
                    __typeof__(P21(&owner->engine,rows)) started=profile==SESSION_PROJECT?
                        P26(&owner->engine,rows,count,total,program->program.module.data,module.len,
                            program->program.function.data,function.len):P21(&owner->engine,rows);
                    if(started.tag==FY_RESULT_OK){program->id=started.p_0;}
                    else{
                        status=preview_status(started.p_1.f_0);
                        index=started.p_1.f_1.f_1.f_0;
                        start=started.p_1.f_1.f_1.f_1;
                        end=started.p_1.f_1.f_1.f_2;
                    }
                }
                if(status==BC_OK){
                    owner->staged_program=program;
                    owner->staged_token=identity;
                    owner->staged_mode=output?STAGED_PROJECT_OUTPUT:
                        profile==SESSION_SCALAR_PROJECT_V4?STAGED_SCALAR_PROJECT_V4:
                        profile==SESSION_SCALAR_PROJECT_V3?STAGED_SCALAR_PROJECT_V3:
                        profile==SESSION_SCALAR_PROJECT_V2?STAGED_SCALAR_PROJECT_V2:
                        profile==SESSION_SCALAR_PROJECT?STAGED_SCALAR_PROJECT:
                        profile==SESSION_DEFERRED?STAGED_DEFERRED:STAGED_IMMEDIATE;
                    owner->staged_source_count=(uint8_t)count;
                    for(size_t i=0;i<count;++i){
                        owner->staged_source_sizes[i]=(uint16_t)rows[i].source_utf8.len;
                        SCALAR_WORK_COUNT(saved_rows,1);
                    }
                    *token=identity;
                }else{free_program(program);}
            }
        }
    }
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,index,start,end);
}

static uint32_t begin_session(bc_handle engine,const bc_source *rows,size_t count,bc_slice module,bc_slice function,
    uint64_t *token,bc_diagnostic *diagnostic,unsigned profile){
    return begin_session_impl(engine,rows,count,module,function,token,diagnostic,profile,0);
}

static uint32_t BC_CALL output_session_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint32_t output_bytes,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session_impl(engine,rows,count,module,function,token,diagnostic,SESSION_PROJECT_OUTPUT,output_bytes);
}

#ifdef BC_SCALAR_WORK_PROBE
uint32_t bc_scalar_work_control(bc_handle engine,size_t bytes,bool refund){
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,0,&admission,&owner);
    if(status==BC_OK){
        if(refund){refund_control(owner,bytes);}
        else{status=preview_status(P19(&owner->engine,bytes));}
        leave_preview(&admission);
    }
    return status;
}
#endif

static uint32_t BC_CALL session_begin(bc_handle engine,bc_slice source,uint64_t *token,bc_diagnostic *diagnostic){
    const bc_source row={main_name,source};
    return begin_session(engine,&row,1,main_name,main_name,token,diagnostic,SESSION_SOURCE);
}

static uint32_t BC_CALL project_session_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_PROJECT);
}

static uint32_t BC_CALL deferred_session_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_DEFERRED);
}

static void clear_session(preview_engine *owner){
    owner->staged_program=NULL;
    owner->staged_token=0;
    owner->staged_source_count=0;
    owner->staged_mode=STAGED_IMMEDIATE;
    owner->staged_preparation_batches=0;
}

static void discard_preparation(preview_engine *owner){
    preview_preparation *prepared=owner->staged_preparation;
    P33(prepared->snapshot);
    owner->staged_preparation=NULL;
    free_control(owner,prepared,prepared->charge);
}

static uint32_t step_preparation(preview_engine *owner,bc_compile_progress *progress,bc_project_compile_work *work,
                                 size_t *index,size_t *start,size_t *end){
    preview_preparation *prepared=owner->staged_preparation;
    preview_child *program=owner->staged_program;
    const bool output=owner->staged_mode==STAGED_PROJECT_OUTPUT;
    const bc_slice module=program->program.module,function=program->program.function;
    __typeof__(P30(&prepared->state,&prepared->snapshot)) report=P30(&prepared->state,&prepared->snapshot);
    *work=(bc_project_compile_work){.struct_size=sizeof(*work),.phase=report.f_0,
        .metadata_bound=(uint32_t)report.f_1,.read_bytes_bound=(uint32_t)report.f_2,.copied_bytes_bound=(uint32_t)report.f_3};
    *progress=(bc_compile_progress){.struct_size=sizeof(*progress),.kind=BC_COMPILE_PENDING,
        .batches=++owner->staged_preparation_batches};
    __typeof__(P31(&prepared->state,&prepared->snapshot)) result;
    if(report.f_0==BC_PROJECT_COMPILE_ENTRY){
        /* Transfer the buffer to the ordinary compile ledger under the same
           owner admission. The typed Fairy call consumes it even on failure. */
        owner->staged_preparation=NULL;
        refund_control(owner,prepared->charge);
        result=output?
            P68(&owner->engine,&prepared->state,prepared->snapshot,module.data,module.len,function.data,function.len):
            P32(&owner->engine,&prepared->state,prepared->snapshot,module.data,module.len,function.data,function.len);
        if(result.tag==FY_RESULT_OK){program->id=result.p_0;}
        preview_free(prepared);
    }else if(output){
        result=P67(&prepared->state,&prepared->snapshot,
            ((const preview_output_preparation *)prepared)->output_limit,module.data,module.len);
    }else{
        result=P31(&prepared->state,&prepared->snapshot);
    }
    if(result.tag==FY_RESULT_OK){return BC_OK;}
    if(owner->staged_preparation){discard_preparation(owner);}
    *index=result.p_1.f_1.f_1.f_0;
    *start=result.p_1.f_1.f_1.f_1;
    *end=result.p_1.f_1.f_1.f_2;
    progress->kind=BC_COMPILE_FAILED;
    clear_session(owner);
    free_program(program);
    return preview_status(result.p_1.f_0);
}

static uint32_t session_step_impl(bc_handle engine,uint64_t token,bc_compile_progress *progress,
                                  bc_project_compile_work *work,uint32_t *detail,bc_diagnostic *diagnostic,bool output){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!progress || progress->struct_size!=sizeof(*progress) || !token){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    if(owner->staged_mode==STAGED_HOST_PROJECT || owner->staged_mode==STAGED_SCALAR ||
       staged_scalar_project(owner->staged_mode) ||
       (owner->staged_mode==STAGED_PROJECT_OUTPUT)!=output ||
       (owner->staged_mode==STAGED_DEFERRED || output)!=(work!=NULL)){
        leave_preview(&admission);
        return compile_diagnostic(diagnostic,BC_INVALID_HANDLE,NULL,0,SIZE_MAX,0,0);
    }
    preview_child *program=owner->staged_program;
    bc_source rows[PREVIEW_SOURCE_LIMIT]={0};
    const size_t count=owner->staged_source_count;
    for(size_t i=0;i<count;++i){rows[i].source_utf8.len=owner->staged_source_sizes[i];}
    size_t index=SIZE_MAX,start=0,end=0;
    if(owner->staged_preparation){
        status=step_preparation(owner,progress,work,&index,&start,&end);
        leave_preview(&admission);
        return compile_diagnostic(diagnostic,status,rows,count,index,start,end);
    }
    if(detail){
        const bc_compile_work *job=owner->engine.f_9.f_0;
        switch(job->f_1){
        case 0: case 1: *detail=BC_COMPILE_INITIALIZE;break;
        case 6: *detail=BC_COMPILE_BODY;break;
        case 7: *detail=job->f_21.f_0==5?BC_COMPILE_VERIFY:BC_COMPILE_IMAGE;break;
        case 12: case 13: case 14: case 15: case 16: case 17: *detail=BC_COMPILE_IMAGE;break;
        case 18: *detail=BC_COMPILE_PUBLISH;break;
        default: *detail=BC_COMPILE_VERIFY;break;
        }
    }
    __typeof__(P22(&owner->engine,program->id)) stepped=P22(&owner->engine,program->id);
    if(stepped.tag!=FY_RESULT_OK){
        leave_preview(&admission);
        return compile_diagnostic(diagnostic,preview_status(stepped.p_1.f_0),rows,count,index,start,end);
    }
    bc_compile_progress next={.struct_size=sizeof(next),.kind=BC_COMPILE_PENDING,
        .batches=owner->staged_preparation_batches+stepped.p_0.f_1};
    if(work){*work=(bc_project_compile_work){.struct_size=sizeof(*work),.phase=BC_PROJECT_COMPILE_LOWER,
        .metadata_bound=4096};}
    if(stepped.p_0.f_0){
        clear_session(owner);
        program->id=stepped.p_0.f_2;
        if(program->id){
            __typeof__(P24(&owner->engine,program->id)) profile=P24(&owner->engine,program->id);
            if(profile.tag!=FY_RESULT_OK || (profile.p_0.f_1!=0)!=output || profile.p_0.f_2 ||
               (output && !profile.p_0.f_0)){preview_invariant();}
            program->program.input_kind=profile.p_0.f_0?BC_INPUT_BYTES:BC_INPUT_NONE;
            program->program.capabilities=output?(bc_slice){emit_capabilities,sizeof(emit_capabilities)-1}:
                (bc_slice){no_capabilities,sizeof(no_capabilities)-1};
            status=bc_abi_registry_insert(&admission,PROGRAM_HANDLE,(uintptr_t)program,&next.program);
            if(status==BC_OK){++owner->children;}
            else if(P7(&owner->engine,program->id).tag!=FY_RESULT_OK){preview_invariant();}
        }else{
            status=preview_status(stepped.p_0.f_3.f_0);
            if(status==BC_OK){status=BC_INTERNAL_ERROR;}
            index=stepped.p_0.f_3.f_1.f_1.f_0;
            start=stepped.p_0.f_3.f_1.f_1.f_1;
            end=stepped.p_0.f_3.f_1.f_1.f_2;
        }
        next.kind=status==BC_OK?BC_COMPILE_READY:BC_COMPILE_FAILED;
        if(status!=BC_OK){free_program(program);}
    }
    *progress=next;
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,index,start,end);
}

static uint32_t BC_CALL session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
                                    bc_diagnostic *diagnostic){
    return session_step_impl(engine,token,progress,NULL,NULL,diagnostic,false);
}

static uint32_t BC_CALL deferred_session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
                                             bc_project_compile_work *work,bc_diagnostic *diagnostic){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!work || work->struct_size!=sizeof(*work)){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    return session_step_impl(engine,token,progress,work,NULL,diagnostic,false);
}

static uint32_t session_cancel_impl(bc_handle engine,uint64_t token,bool output){
    if(!token){return BC_BAD_ARGUMENT;}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return status;}
    if(owner->staged_mode==STAGED_HOST_PROJECT || owner->staged_mode==STAGED_SCALAR ||
       staged_scalar_project(owner->staged_mode) ||
       (owner->staged_mode==STAGED_PROJECT_OUTPUT)!=output){
        leave_preview(&admission);return BC_INVALID_HANDLE;
    }
    preview_child *program=owner->staged_program;
    if(owner->staged_preparation){
        discard_preparation(owner);
        clear_session(owner);
        free_program(program);
        leave_preview(&admission);
        return BC_OK;
    }
    __typeof__(P23(&owner->engine,program->id)) stopped=P23(&owner->engine,program->id);
    if(stopped.tag==FY_RESULT_OK){
        clear_session(owner);
        free_program(program);
    }else{status=preview_status(stopped.p_1.f_0);}
    leave_preview(&admission);
    return status;
}

static uint32_t BC_CALL session_cancel(bc_handle engine,uint64_t token){
    return session_cancel_impl(engine,token,false);
}

static uint32_t BC_CALL local_session_api(bc_compile_session_api *out){
    *out=(bc_compile_session_api){.struct_size=sizeof(*out),.revision=BC_COMPILE_SESSION_REVISION,
        .max_source_bytes=(uint32_t)P25(),.begin=session_begin,.step=session_step,.cancel=session_cancel};
    return BC_OK;
}

static uint32_t BC_CALL local_project_api(bc_project_compile_session_api *out){
    *out=(bc_project_compile_session_api){.struct_size=sizeof(*out),.revision=BC_PROJECT_COMPILE_SESSION_REVISION,
        .max_source_bytes=(uint32_t)P27(),.max_source_files=PREVIEW_SOURCE_LIMIT,.max_file_bytes=(uint32_t)P25(),
        .begin=project_session_begin,.step=session_step,.cancel=session_cancel};
    return BC_OK;
}

static uint32_t BC_CALL local_deferred_api(bc_project_compile_session_api_v2 *out){
    *out=(bc_project_compile_session_api_v2){.struct_size=sizeof(*out),.revision=BC_PROJECT_COMPILE_SESSION_REVISION_V2,
        .max_source_bytes=(uint32_t)P27(),.max_source_files=PREVIEW_SOURCE_LIMIT,.max_file_bytes=(uint32_t)P25(),
        .begin=deferred_session_begin,.step=deferred_session_step,.cancel=session_cancel};
    return BC_OK;
}

void bc_sdk_compile_measure(bc_compile_step_work *work);
uint64_t bc_sdk_compile_clock(void);

static void finish_measurement(bc_compile_step_work *work,uint64_t start){
    bc_sdk_compile_measure(NULL);
    const uint64_t now=bc_sdk_compile_clock();
    work->elapsed_ns=start && now>=start?now-start:0;
}

static uint32_t measured_session_step_impl(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic,bool output){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!out || out->struct_size!=sizeof(*out)){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_project_compile_work bound={0};
    bc_compile_step_work work={.struct_size=sizeof(work)};
    const uint64_t start=bc_sdk_compile_clock();
    bc_sdk_compile_measure(&work);
    uint32_t status=session_step_impl(engine,token,progress,&bound,&work.phase,diagnostic,output);
    finish_measurement(&work,start);
    if(bound.struct_size){
        if(!work.phase){work.phase=bound.phase;}
        work.metadata_bound=bound.metadata_bound;
        work.preparation_read_bytes_bound=bound.read_bytes_bound;
        work.preparation_copy_bytes_bound=bound.copied_bytes_bound;
        *out=work;
    }
    return status;
}

static uint32_t measured_session_cancel_impl(bc_handle engine,uint64_t token,bc_compile_step_work *out,bool output){
    if(!out || out->struct_size!=sizeof(*out)){return BC_BAD_ARGUMENT;}
    bc_compile_step_work work={.struct_size=sizeof(work),.phase=BC_COMPILE_CLEANUP};
    const uint64_t start=bc_sdk_compile_clock();
    bc_sdk_compile_measure(&work);
    uint32_t status=session_cancel_impl(engine,token,output);
    finish_measurement(&work,start);
    if(status==BC_OK){*out=work;}
    return status;
}

static uint32_t BC_CALL measured_session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *work,bc_diagnostic *diagnostic){
    return measured_session_step_impl(engine,token,progress,work,diagnostic,false);
}
static uint32_t BC_CALL measured_session_cancel(bc_handle engine,uint64_t token,bc_compile_step_work *work){
    return measured_session_cancel_impl(engine,token,work,false);
}
static uint32_t BC_CALL output_session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *work,bc_diagnostic *diagnostic){
    return measured_session_step_impl(engine,token,progress,work,diagnostic,true);
}
static uint32_t BC_CALL output_session_cancel(bc_handle engine,uint64_t token,bc_compile_step_work *work){
    return measured_session_cancel_impl(engine,token,work,true);
}
static uint32_t BC_CALL local_output_api(bc_project_output_compile_session_api *out){
    *out=(bc_project_output_compile_session_api){.struct_size=sizeof(*out),.revision=BC_PROJECT_OUTPUT_COMPILE_SESSION_REVISION,
        .max_source_bytes=(uint32_t)P27(),.max_source_files=OUTPUT_PROJECT_SOURCE_LIMIT,.max_file_bytes=(uint32_t)P25(),
        .max_output_bytes=OUTPUT_PROJECT_BYTE_LIMIT,.begin=output_session_begin,.step=output_session_step,.cancel=output_session_cancel};
    return BC_OK;
}

static uint32_t BC_CALL local_measured_api(bc_project_compile_session_api_v3 *out){
    *out=(bc_project_compile_session_api_v3){.struct_size=sizeof(*out),.revision=BC_PROJECT_COMPILE_SESSION_REVISION_V3,
        .max_source_bytes=(uint32_t)P27(),.max_source_files=PREVIEW_SOURCE_LIMIT,.max_file_bytes=(uint32_t)P25(),
        .begin=deferred_session_begin,.step=measured_session_step,.cancel=measured_session_cancel};
    return BC_OK;
}

#ifdef _WIN32
/* The legacy Windows owner table keeps its original layout and protocol.
 * An earlier elected owner can serve ABI 2 calls while the extension is absent. */
__declspec(dllexport) uint32_t BC_CALL bc_private_compile_session_owner_v1(bc_compile_session_api *out){
    return local_session_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_compile_session_api_v1")
__declspec(dllexport) uint32_t BC_CALL bc_private_project_compile_session_owner_v1(bc_project_compile_session_api *out){
    return local_project_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_project_compile_session_api_v1")
__declspec(dllexport) uint32_t BC_CALL bc_private_project_compile_session_owner_v2(bc_project_compile_session_api_v2 *out){
    return local_deferred_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_project_compile_session_api_v2")
__declspec(dllexport) uint32_t BC_CALL bc_private_project_compile_session_owner_v3(bc_project_compile_session_api_v3 *out){
    return local_measured_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_project_compile_session_api_v3")
__declspec(dllexport) uint32_t BC_CALL bc_private_project_output_compile_session_owner_v1(bc_project_output_compile_session_api *out){
    return local_output_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_project_output_compile_session_api_v1")
static uint32_t session_owner_module(HMODULE *module){
    const bc_preview_dispatch *owner;
    const uint32_t status=get_process_owner(&owner);
    if(status!=BC_OK){return status;}
    return GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                              (LPCWSTR)owner,module)?BC_OK:BC_INTERNAL_ERROR;
}
#endif

uint32_t BC_CALL bc_get_compile_session_api_v1(uint32_t revision,uint32_t capacity,bc_compile_session_api *out){
    if(revision!=BC_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_session_api(out);
#endif
}

uint32_t BC_CALL bc_get_project_compile_session_api_v1(uint32_t revision,uint32_t capacity,bc_project_compile_session_api *out){
    if(revision!=BC_PROJECT_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_project_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_project_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_project_api(out);
#endif
}

uint32_t BC_CALL bc_get_project_compile_session_api_v2(uint32_t revision,uint32_t capacity,bc_project_compile_session_api_v2 *out){
    if(revision!=BC_PROJECT_COMPILE_SESSION_REVISION_V2 || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_project_compile_session_api_v2 *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_project_compile_session_owner_v2");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_deferred_api(out);
#endif
}

uint32_t BC_CALL bc_get_project_compile_session_api_v3(uint32_t revision,uint32_t capacity,bc_project_compile_session_api_v3 *out){
    if(revision!=BC_PROJECT_COMPILE_SESSION_REVISION_V3 || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_project_compile_session_api_v3 *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_project_compile_session_owner_v3");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_measured_api(out);
#endif
}

uint32_t BC_CALL bc_get_project_output_compile_session_api_v1(uint32_t revision,uint32_t capacity,
    bc_project_output_compile_session_api *out){
    if(revision!=BC_PROJECT_OUTPUT_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_project_output_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_project_output_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_output_api(out);
#endif
}
