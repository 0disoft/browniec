static const bc_slice evaluate_name={(const uint8_t *)"evaluate",8};

static uint32_t BC_CALL scalar_entry_compile(bc_handle engine,bc_slice source,bc_handle *out,bc_diagnostic *diagnostic){
    if(out){*out=0;}
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    const bc_source row={main_name,source};
    return compile_program(engine,BC_ABI_REVISION,&row,1,(bc_slice){0},main_name,evaluate_name,out,diagnostic,true);
}

static uint32_t BC_CALL scalar_entry_info(bc_handle engine,bc_handle program,bc_scalar_entry_info *out,
    bc_diagnostic *diagnostic){
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out&&out->struct_size==sizeof(*out)){
        bc_abi_registry_admission admission;
        status=bc_abi_registry_enter(program,PROGRAM_HANDLE,engine,&admission);
        if(status==BC_OK){
            const preview_child *code=(const preview_child *)(uintptr_t)admission.object;
            if(code->owner->revision!=BC_ABI_REVISION){status=BC_INVALID_HANDLE;}
            else if(!code->program.scalar_entry){status=BC_BAD_ARGUMENT;}
            else{
                *out=(bc_scalar_entry_info){sizeof(*out),BC_SCALAR_ENTRY_REVISION,BC_SCALAR_I32,BC_SCALAR_I32};
            }
            leave_preview(&admission);
        }
    }
    *diagnostic=diagnostic_result(status,status==BC_OK?"":"Scalar entry lookup failed");
    return status;
}

static uint32_t BC_CALL scalar_entry_create(bc_handle engine,bc_handle program,int32_t input,bc_slice config,
    bc_handle *out,bc_diagnostic *diagnostic){
    if(out){*out=0;}
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out&&config.data&&config.len){
        if(config.len>65536){status=BC_RESOURCE_LIMIT;}
        else{
            const uint32_t bits=(uint32_t)input;
            const uint8_t bytes[4]={(uint8_t)bits,(uint8_t)(bits>>8),(uint8_t)(bits>>16),(uint8_t)(bits>>24)};
            status=create_instance(engine,program,BC_ABI_REVISION,0,(bc_slice){bytes,sizeof(bytes)},config,NULL,out,true);
        }
    }
    *diagnostic=diagnostic_result(status,status==BC_OK?"":"Scalar entry instance preparation failed");
    return status;
}

static uint32_t BC_CALL local_scalar_entry_api(bc_scalar_entry_api *out){
    *out=(bc_scalar_entry_api){sizeof(*out),BC_SCALAR_ENTRY_REVISION,(uint32_t)P25(),0,
        scalar_entry_compile,scalar_entry_info,scalar_entry_create};
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_entry_owner_v1(bc_scalar_entry_api *out){
    return local_scalar_entry_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_entry_api_v1")
#endif

uint32_t BC_CALL bc_get_scalar_entry_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_entry_api *out){
    if(revision!=BC_SCALAR_ENTRY_REVISION||capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_entry_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_entry_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_entry_api(out);
#endif
}

typedef struct preview_scalar_compile {
    __typeof__(P37((bc_engine *)NULL,NULL,0,0).p_0) state;
    __typeof__(P39((const bc_engine *)NULL,NULL,0,0,NULL).p_0) proof;
    size_t length, charge;
    uint64_t batches;
    uint32_t phase;
    uint8_t source[];
} preview_scalar_compile;

static void discard_scalar_session(preview_engine *owner){
    preview_scalar_compile *work=owner->staged_scalar;
    owner->staged_preparation=NULL;
    clear_session(owner);
    free_control(owner,work,work->charge);
}

static uint32_t BC_CALL scalar_session_begin(bc_handle engine,bc_slice source,uint64_t *token,bc_diagnostic *diagnostic){
    if(token){*token=0;}
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!token || !source.data || !source.len){return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);}
    if(source.len>P25()){return compile_diagnostic(diagnostic,BC_RESOURCE_LIMIT,NULL,0,SIZE_MAX,0,0);}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,0,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    if(owner->staged_program){status=BC_BUSY;}
    else{
        __typeof__(P36(&owner->engine,source.data,source.len)) admitted=P36(&owner->engine,source.data,source.len);
        if(admitted.tag!=FY_RESULT_OK){status=preview_status(admitted.p_1.f_0);}
        else{
            const uint64_t identity=next_session_token();
            if(!identity){status=BC_RESOURCE_LIMIT;}
            else{
                preview_child *program=new_program(owner,main_name,evaluate_name,&status);
                if(program){
                    const size_t charge=sizeof(preview_scalar_compile)+source.len;
                    preview_scalar_compile *work=allocate_control(owner,charge,false,&status);
                    if(work){
                        work->length=source.len;work->charge=charge;work->state.f_3=admitted.p_0;
                        work->batches=0;work->phase=BC_PROJECT_COMPILE_INDEX;
                        memcpy(work->source,source.data,source.len);
                        owner->staged_program=program;
                        owner->staged_scalar=work;
                        owner->staged_mode=STAGED_SCALAR;
                        owner->staged_token=identity;
                        *token=identity;
                    }else{free_program(program);}
                }
            }
        }
    }
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);
}

static uint32_t enter_scalar_session(bc_handle engine,uint64_t token,bc_abi_registry_admission *admission,
                                     preview_engine **owner){
    uint32_t status=enter_session(engine,token,admission,owner);
    if(status==BC_OK && (*owner)->staged_mode!=STAGED_SCALAR){leave_preview(admission);return BC_INVALID_HANDLE;}
    return status;
}

static uint32_t BC_CALL scalar_session_cancel(bc_handle engine,uint64_t token){
    if(!token){return BC_BAD_ARGUMENT;}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_scalar_session(engine,token,&admission,&owner);
    if(status==BC_OK){
        preview_child *program=owner->staged_program;
        discard_scalar_session(owner);
        free_program(program);
        leave_preview(&admission);
    }
    return status;
}

typedef __typeof__(P36((const bc_engine *)NULL,NULL,0).p_1) staged_scalar_error;

static bool advance_scalar_session(preview_engine *owner,preview_scalar_compile *work,
                                   uintptr_t *published,staged_scalar_error *failure){
    switch(work->phase){
    case BC_PROJECT_COMPILE_INDEX: {
        __typeof__(P37(&owner->engine,work->source,work->length,work->state.f_3)) indexed=
            P37(&owner->engine,work->source,work->length,work->state.f_3);
        if(indexed.tag!=FY_RESULT_OK){*failure=indexed.p_1;return false;}
        work->state=indexed.p_0;
        work->phase=BC_COMPILE_BODY;
        return true;
    }
    case BC_COMPILE_BODY: {
        __typeof__(P38(&work->state.f_0.f_0,&work->state.f_1,work->source,work->length,work->state.f_3,&work->state.f_2)) lowered=
            P38(&work->state.f_0.f_0,&work->state.f_1,work->source,work->length,work->state.f_3,&work->state.f_2);
        if(lowered.tag!=FY_RESULT_OK){*failure=lowered.p_1;return false;}
        if(lowered.p_0){work->phase=BC_COMPILE_VERIFY;}
        return true;
    }
    case BC_COMPILE_VERIFY: {
        __typeof__(P39(&owner->engine,&work->state.f_0,work->length,work->state.f_3,&work->state.f_2)) verified=
            P39(&owner->engine,&work->state.f_0,work->length,work->state.f_3,&work->state.f_2);
        if(verified.tag!=FY_RESULT_OK){*failure=verified.p_1;return false;}
        work->proof=verified.p_0;
        work->phase=BC_COMPILE_PUBLISH;
        return true;
    }
    case BC_COMPILE_PUBLISH: {
        __typeof__(P40(&owner->engine,&work->state.f_0,work->proof,work->length,work->state.f_3,&work->state.f_2)) sealed=
            P40(&owner->engine,&work->state.f_0,work->proof,work->length,work->state.f_3,&work->state.f_2);
        if(sealed.tag!=FY_RESULT_OK){*failure=sealed.p_1;return false;}
        *published=sealed.p_0;
        if(!*published){preview_invariant();}
        return true;
    }
    default:preview_invariant();
    }
}

static uint32_t BC_CALL scalar_session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
                                           bc_compile_step_work *out,bc_diagnostic *diagnostic){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!token || !progress || progress->struct_size!=sizeof(*progress) || !out || out->struct_size!=sizeof(*out)){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_scalar_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    preview_scalar_compile *pending=owner->staged_scalar;
    preview_child *program=owner->staged_program;
    const bc_source row={main_name,{NULL,pending->length}};
    bc_compile_step_work work={.struct_size=sizeof(work),.phase=pending->phase};
    if(work.phase==BC_PROJECT_COMPILE_INDEX){work.preparation_read_bytes_bound=(uint32_t)(64*pending->length+4096);}
    const uint64_t start=bc_sdk_compile_clock();
    bc_sdk_compile_measure(&work);
    bc_compile_progress next={.struct_size=sizeof(next),.kind=BC_COMPILE_PENDING,.batches=++pending->batches};
    staged_scalar_error failure;
    uintptr_t published=0;
    size_t index=SIZE_MAX,from=0,to=0;
    const bool succeeded=advance_scalar_session(owner,pending,&published,&failure);
    if(!succeeded || published){
        discard_scalar_session(owner);
        if(succeeded){
            program->id=published;
            program->program.scalar_entry=true;
            program->program.capabilities=(bc_slice){no_capabilities,sizeof(no_capabilities)-1};
            status=bc_abi_registry_insert(&admission,PROGRAM_HANDLE,(uintptr_t)program,&next.program);
            if(status==BC_OK){++owner->children;}
            else if(P7(&owner->engine,program->id).tag!=FY_RESULT_OK){preview_invariant();}
        }else{
            status=preview_status(failure.f_0);
            if(status==BC_OK){status=BC_INTERNAL_ERROR;}
            index=failure.f_1.f_1.f_0;from=failure.f_1.f_1.f_1;to=failure.f_1.f_1.f_2;
        }
        next.kind=status==BC_OK?BC_COMPILE_READY:BC_COMPILE_FAILED;
        if(status!=BC_OK){free_program(program);}
    }
    finish_measurement(&work,start);
    *progress=next;
    *out=work;
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,&row,1,index,from,to);
}

static uint32_t BC_CALL local_scalar_session_api(bc_scalar_compile_session_api *out){
    *out=(bc_scalar_compile_session_api){.struct_size=sizeof(*out),.revision=BC_SCALAR_COMPILE_SESSION_REVISION,
        .max_source_bytes=(uint32_t)P25(),.begin=scalar_session_begin,.step=scalar_session_step,.cancel=scalar_session_cancel};
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_compile_session_owner_v1(bc_scalar_compile_session_api *out){
    return local_scalar_session_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_compile_session_api_v1")
#endif

uint32_t BC_CALL bc_get_scalar_compile_session_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_compile_session_api *out){
    if(revision!=BC_SCALAR_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_session_api(out);
#endif
}
