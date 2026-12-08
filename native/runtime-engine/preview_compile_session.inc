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

static uint32_t begin_session(bc_handle engine,const bc_source *rows,size_t count,bc_slice module,bc_slice function,
                              uint64_t *token,bc_diagnostic *diagnostic,bool project){
    if(token){*token=0;}
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_OK;
    bc_abi_registry_admission admission;
    preview_engine *owner=NULL;
    size_t index=SIZE_MAX,start=0,end=0;
    const size_t file_limit=P25(), total_limit=project?P27():file_limit;
    if(!token || !rows || !count || !module.data || !module.len || !function.data || !function.len){
        status=BC_BAD_ARGUMENT;
    }else if(count>PREVIEW_SOURCE_LIMIT || module.len>128 || function.len>64){status=BC_RESOURCE_LIMIT;}
    size_t total=0;
    for(size_t i=0;status==BC_OK && i<count;++i){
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
                __typeof__(P21(&owner->engine,rows)) started=project?
                    P26(&owner->engine,rows,count,total,program->program.module.data,module.len,
                        program->program.function.data,function.len):P21(&owner->engine,rows);
                if(started.tag==FY_RESULT_OK){
                    program->id=started.p_0;
                    owner->staged_program=program;
                    owner->staged_token=identity;
                    owner->staged_source_count=(uint8_t)count;
                    for(size_t i=0;i<count;++i){owner->staged_source_sizes[i]=(uint16_t)rows[i].source_utf8.len;}
                    *token=identity;
                }else{
                    status=preview_status(started.p_1.f_0);
                    index=started.p_1.f_1.f_1.f_0;
                    start=started.p_1.f_1.f_1.f_1;
                    end=started.p_1.f_1.f_1.f_2;
                    free_program(program);
                }
            }
        }
    }
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,index,start,end);
}

static uint32_t BC_CALL session_begin(bc_handle engine,bc_slice source,uint64_t *token,bc_diagnostic *diagnostic){
    const bc_source row={main_name,source};
    return begin_session(engine,&row,1,main_name,main_name,token,diagnostic,false);
}

static uint32_t BC_CALL project_session_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,true);
}

static void clear_session(preview_engine *owner){
    owner->staged_program=NULL;
    owner->staged_token=0;
    owner->staged_source_count=0;
}

static uint32_t BC_CALL session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
                                    bc_diagnostic *diagnostic){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!progress || progress->struct_size!=sizeof(*progress) || !token){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    preview_child *program=owner->staged_program;
    bc_source rows[PREVIEW_SOURCE_LIMIT]={0};
    const size_t count=owner->staged_source_count;
    for(size_t i=0;i<count;++i){rows[i].source_utf8.len=owner->staged_source_sizes[i];}
    size_t index=SIZE_MAX,start=0,end=0;
    __typeof__(P22(&owner->engine,program->id)) stepped=P22(&owner->engine,program->id);
    if(stepped.tag!=FY_RESULT_OK){
        leave_preview(&admission);
        return compile_diagnostic(diagnostic,preview_status(stepped.p_1.f_0),rows,count,index,start,end);
    }
    bc_compile_progress next={.struct_size=sizeof(next),.kind=BC_COMPILE_PENDING,.batches=stepped.p_0.f_1};
    if(stepped.p_0.f_0){
        clear_session(owner);
        program->id=stepped.p_0.f_2;
        if(program->id){
            __typeof__(P24(&owner->engine,program->id)) profile=P24(&owner->engine,program->id);
            if(profile.tag!=FY_RESULT_OK || profile.p_0.f_1 || profile.p_0.f_2){preview_invariant();}
            program->program.input_kind=profile.p_0.f_0?BC_INPUT_BYTES:BC_INPUT_NONE;
            program->program.capabilities=(bc_slice){no_capabilities,sizeof(no_capabilities)-1};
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

static uint32_t BC_CALL session_cancel(bc_handle engine,uint64_t token){
    if(!token){return BC_BAD_ARGUMENT;}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return status;}
    preview_child *program=owner->staged_program;
    __typeof__(P23(&owner->engine,program->id)) stopped=P23(&owner->engine,program->id);
    if(stopped.tag==FY_RESULT_OK){
        clear_session(owner);
        free_program(program);
    }else{status=preview_status(stopped.p_1.f_0);}
    leave_preview(&admission);
    return status;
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
