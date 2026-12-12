static const bc_slice evaluate_name={(const uint8_t *)"evaluate",8};

static uint32_t compile_scalar_kind(bc_handle engine,bc_slice source,bc_handle *out,bc_diagnostic *diagnostic,uint8_t kind){
    if(out){*out=0;}
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(kind==BC_SCALAR_I64 && source.len>P25()){
        return compile_diagnostic(diagnostic,BC_RESOURCE_LIMIT,NULL,0,SIZE_MAX,0,0);
    }
    const bc_source row={main_name,source};
    return compile_program(engine,BC_ABI_REVISION,&row,1,(bc_slice){0},main_name,evaluate_name,out,diagnostic,kind);
}

static uint32_t BC_CALL scalar_entry_compile(bc_handle engine,bc_slice source,bc_handle *out,bc_diagnostic *diagnostic){
    return compile_scalar_kind(engine,source,out,diagnostic,BC_SCALAR_I32);
}

static uint32_t scalar_kind_info(bc_handle engine,bc_handle program,bc_scalar_entry_info *out,
    bc_diagnostic *diagnostic,uint8_t kind){
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out&&out->struct_size==sizeof(*out)){
        bc_abi_registry_admission admission;
        status=bc_abi_registry_enter(program,PROGRAM_HANDLE,engine,&admission);
        if(status==BC_OK){
            const preview_child *code=(const preview_child *)(uintptr_t)admission.object;
            if(code->owner->revision!=BC_ABI_REVISION){status=BC_INVALID_HANDLE;}
            else if(code->program.scalar_entry!=kind){status=BC_BAD_ARGUMENT;}
            else{
                *out=(bc_scalar_entry_info){sizeof(*out),BC_SCALAR_ENTRY_REVISION,kind,kind};
            }
            leave_preview(&admission);
        }
    }
    *diagnostic=diagnostic_result(status,status==BC_OK?"":"Scalar entry lookup failed");
    return status;
}

static uint32_t BC_CALL scalar_entry_info(bc_handle engine,bc_handle program,bc_scalar_entry_info *out,
    bc_diagnostic *diagnostic){
    return scalar_kind_info(engine,program,out,diagnostic,BC_SCALAR_I32);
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
            status=create_instance(engine,program,BC_ABI_REVISION,0,(bc_slice){bytes,sizeof(bytes)},config,NULL,out,BC_SCALAR_I32,0);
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

static uint32_t BC_CALL scalar_i64_compile(bc_handle engine,bc_slice source,bc_handle *out,bc_diagnostic *diagnostic){
    return compile_scalar_kind(engine,source,out,diagnostic,BC_SCALAR_I64);
}

static uint32_t BC_CALL scalar_i64_info(bc_handle engine,bc_handle program,bc_scalar_entry_info *out,
    bc_diagnostic *diagnostic){
    return scalar_kind_info(engine,program,out,diagnostic,BC_SCALAR_I64);
}

static uint32_t BC_CALL scalar_i64_create(bc_handle engine,bc_handle program,int64_t input,bc_slice config,
    bc_handle *out,bc_diagnostic *diagnostic){
    if(out){*out=0;}
    if(!diagnostic||diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out&&config.data&&config.len){
        if(config.len>65536){status=BC_RESOURCE_LIMIT;}
        else{
            uint64_t bits=(uint64_t)input;
            uint8_t encoded[8];
            for(size_t i=0;i<sizeof(encoded);++i){encoded[i]=(uint8_t)(bits>>(i*8));}
            status=create_instance(engine,program,BC_ABI_REVISION,0,(bc_slice){encoded,sizeof(encoded)},
                config,NULL,out,BC_SCALAR_I64,0);
        }
    }
    *diagnostic=diagnostic_result(status,status==BC_OK?"":"Scalar entry instance preparation failed");
    return status;
}

static bc_scalar_i64_event wide_event(bc_event event,int64_t value){
    return (bc_scalar_i64_event){.struct_size=sizeof(bc_scalar_i64_event),.kind=event.kind,.trap_code=event.trap_code,
            .return_i64=value,.fuel_used=event.fuel_used,.peak_accounted_bytes=event.peak_accounted_bytes,
            .elapsed_us=event.elapsed_us,.diagnostic=event.diagnostic};
}

static uint32_t BC_CALL scalar_i64_step(bc_handle instance,uint32_t quantum,bc_scalar_i64_event *out){
    if(!out || out->struct_size!=sizeof(*out)){return BC_BAD_ARGUMENT;}
    bc_event event;
    int64_t value=0;
    const uint32_t status=step_instance_event(instance,quantum,true,&event,&value);
    if(status==BC_OK){
        *out=wide_event(event,value);
    }
    return status;
}

static uint32_t BC_CALL local_scalar_i64_api(bc_scalar_i64_entry_api *out){
    *out=(bc_scalar_i64_entry_api){sizeof(*out),BC_SCALAR_I64_ENTRY_REVISION,(uint32_t)P25(),0,
        scalar_i64_compile,scalar_i64_info,scalar_i64_create,scalar_i64_step};
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_i64_entry_owner_v1(bc_scalar_i64_entry_api *out){
    return local_scalar_i64_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_i64_entry_api_v1")
#endif

uint32_t BC_CALL bc_get_scalar_i64_entry_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_i64_entry_api *out){
    if(revision!=BC_SCALAR_I64_ENTRY_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_i64_entry_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_i64_entry_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_i64_api(out);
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
            program->program.prepared=(prepared_slot){0};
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

typedef __typeof__(P42((bc_engine *)NULL,NULL,((preview_preparation *)NULL)->snapshot,NULL,0,NULL,0).p_0)
    staged_project_eval;
typedef __typeof__(P44((const bc_engine *)NULL,NULL,NULL,0,NULL).p_0) staged_project_proof;

typedef struct preview_scalar_project {
    staged_project_eval candidate;
    __typeof__(P48()) unit;
    __typeof__(P47((const staged_project_eval *)NULL,NULL,NULL).p_0) body;
    size_t charge, fuel;
    uint32_t phase;
} preview_scalar_project;

typedef struct preview_scalar_project_metadata {
    __typeof__(P49(false)) context;
    __typeof__(P51(0,false)) signatures;
} preview_scalar_project_metadata;

typedef struct preview_scalar_project_v1 {
    preview_scalar_project base;
    staged_project_proof proof;
} preview_scalar_project_v1;

typedef struct preview_scalar_project_metered {
    preview_scalar_project base;
    preview_scalar_project_metadata *metadata;
} preview_scalar_project_metered;

typedef struct preview_scalar_project_v2 {
    preview_scalar_project_metered base;
    staged_project_proof proof;
} preview_scalar_project_v2;

typedef struct preview_scalar_project_v3 {
    preview_scalar_project_metered base;
    __typeof__(P58()) graph;
    __typeof__(P60(NULL,NULL,NULL,0,NULL,false).p_0) cfg;
    __typeof__(P63(NULL,NULL,0,0).p_0) storage;
    uint8_t verify_stage, storage_stage;
} preview_scalar_project_v3;

static staged_project_proof *legacy_project_proof(preview_scalar_project *pending,unsigned revision){
    return revision==1?&((preview_scalar_project_v1 *)pending)->proof:
        &((preview_scalar_project_v2 *)pending)->proof;
}

static uint32_t BC_CALL scalar_project_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_SCALAR_PROJECT);
}

static uint32_t BC_CALL scalar_project_begin_v2(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_SCALAR_PROJECT_V2);
}

static uint32_t BC_CALL scalar_project_begin_v3(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_SCALAR_PROJECT_V3);
}

static uint32_t BC_CALL scalar_project_begin_v4(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    return begin_session(engine,rows,count,module,function,token,diagnostic,SESSION_SCALAR_PROJECT_V4);
}

static uint32_t enter_scalar_project(bc_handle engine,uint64_t token,bc_abi_registry_admission *admission,
    preview_engine **owner,unsigned revision){
    uint32_t status=enter_session(engine,token,admission,owner);
    if(status==BC_OK && scalar_project_revision((*owner)->staged_mode)!=revision){
        leave_preview(admission);
        return BC_INVALID_HANDLE;
    }
    return status;
}

static void discard_scalar_project(preview_engine *owner){
    if(preparing_scalar_project(owner->staged_mode)){
        if(owner->staged_preparation){discard_preparation(owner);}
    }else{
        preview_scalar_project *work=owner->staged_scalar_project;
        if(metered_scalar_project(owner->staged_mode)){
            preview_scalar_project_metered *measured=(preview_scalar_project_metered *)work;
            if(measured->metadata){free_control(owner,measured->metadata,sizeof(*measured->metadata));}
        }
        P46(work->candidate);
        free_control(owner,work,work->charge);
        owner->staged_scalar_project=NULL;
    }
    clear_session(owner);
}

static uint32_t cancel_scalar_project(bc_handle engine,uint64_t token,unsigned revision){
    if(!token){return BC_BAD_ARGUMENT;}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_scalar_project(engine,token,&admission,&owner,revision);
    if(status==BC_OK){
        preview_child *candidate=owner->staged_program;
        discard_scalar_project(owner);
        free_program(candidate);
        leave_preview(&admission);
    }
    return status;
}

static uint32_t BC_CALL scalar_project_cancel(bc_handle engine,uint64_t token){
    return cancel_scalar_project(engine,token,1);
}

static uint32_t BC_CALL scalar_project_cancel_v2(bc_handle engine,uint64_t token){
    return cancel_scalar_project(engine,token,2);
}

static uint32_t BC_CALL scalar_project_cancel_v3(bc_handle engine,uint64_t token){
    return cancel_scalar_project(engine,token,3);
}

static uint32_t BC_CALL scalar_project_cancel_v4(bc_handle engine,uint64_t token){
    return cancel_scalar_project(engine,token,4);
}

static uint32_t prepare_scalar_project(preview_engine *owner,bc_compile_step_work *work,staged_scalar_error *failure){
    preview_preparation *prepared=owner->staged_preparation;
    const __typeof__(P30(&prepared->state,&prepared->snapshot)) report=P30(&prepared->state,&prepared->snapshot);
    work->phase=report.f_0;
    work->metadata_bound=(uint32_t)report.f_1;
    work->preparation_read_bytes_bound=(uint32_t)report.f_2;
    work->preparation_copy_bytes_bound=(uint32_t)report.f_3;
    const unsigned revision=scalar_project_revision(owner->staged_mode);
    const bool helpers=revision>=3;
    if(work->phase!=BC_PROJECT_COMPILE_ENTRY){
        const __typeof__(P41(&prepared->state,&prepared->snapshot)) advanced=helpers?
            P57(&prepared->state,&prepared->snapshot,revision==4):P41(&prepared->state,&prepared->snapshot);
        if(advanced.tag==FY_RESULT_OK){return BC_OK;}
        *failure=advanced.p_1;
        return preview_status(failure->f_0);
    }
    const size_t bytes=prepared->charge-sizeof(*prepared);
    const bool metered=metered_scalar_project(owner->staged_mode);
    if(!metered){
        work->metadata_bound=0;
        work->preparation_read_bytes_bound=0;
    }
    uint32_t status;
    const size_t control_bytes=helpers?sizeof(preview_scalar_project_v3):
        metered?sizeof(preview_scalar_project_v2):sizeof(preview_scalar_project_v1);
    preview_scalar_project *next=allocate_control(owner,control_bytes,false,&status);
    if(!next){return status;}
    /* The called Fairy function consumes the snapshot even on failure. Its
       charge stays held across the transition to the indexed candidate. */
    owner->staged_preparation=NULL;
    refund_control(owner,sizeof(*prepared));
    next->charge=control_bytes+bytes;
    const bc_slice module=owner->staged_program->program.module,function=owner->staged_program->program.function;
    const __typeof__(P42(&owner->engine,&prepared->state,prepared->snapshot,module.data,module.len,function.data,function.len))
        indexed=P42(&owner->engine,&prepared->state,prepared->snapshot,module.data,module.len,function.data,function.len);
    preview_free(prepared);
    if(indexed.tag!=FY_RESULT_OK){
        *failure=indexed.p_1;
        free_control(owner,next,next->charge);
        return preview_status(failure->f_0);
    }
    next->candidate=indexed.p_0;
    work->bridge_copied_bytes+=sizeof(next->candidate);
    next->phase=BC_COMPILE_INITIALIZE;
    owner->staged_scalar_project=next;
    if(metered){
        preview_scalar_project_metered *measured=(preview_scalar_project_metered *)next;
        measured->metadata=NULL;
        if(helpers){
            preview_scalar_project_v3 *next_v3=(preview_scalar_project_v3 *)next;
            next_v3->verify_stage=0;
            next_v3->storage_stage=0;
            next_v3->graph=P58();
        }
        owner->staged_mode=revision==4?STAGED_SCALAR_PROJECT_BODY_V4:
            helpers?STAGED_SCALAR_PROJECT_BODY_V3:STAGED_SCALAR_PROJECT_BODY_V2;
    }else{owner->staged_mode=STAGED_SCALAR_PROJECT_BODY;}
    return BC_OK;
}

static uint32_t initialize_scalar_project(preview_scalar_project *pending,bc_compile_step_work *work,
    staged_scalar_error *failure){
    pending->unit=P48();
    work->bridge_copied_bytes+=sizeof(pending->unit);
    const __typeof__(P47(&pending->candidate,&pending->unit.f_0,&pending->fuel)) prepared=
        P47(&pending->candidate,&pending->unit.f_0,&pending->fuel);
    if(prepared.tag!=FY_RESULT_OK){*failure=prepared.p_1;return preview_status(failure->f_0);}
    pending->body=prepared.p_0;
    work->bridge_copied_bytes+=sizeof(pending->body);
    pending->phase=BC_COMPILE_BODY;
    return BC_OK;
}

static uint32_t advance_metered_scalar_preparation(preview_engine *owner,bc_compile_step_work *work,
    staged_scalar_error *failure){
    preview_scalar_project_metered *measured=(preview_scalar_project_metered *)owner->staged_scalar_project;
    preview_scalar_project *pending=&measured->base;
    staged_project_eval *candidate=&pending->candidate;
    preview_scalar_project_metadata *metadata=measured->metadata;
    if(!metadata){
        if(bc_runtime_engine_deadline_reached(candidate->f_2)){return BC_COMPILE_ERROR;}
        uint32_t status;
        metadata=allocate_control(owner,sizeof(*metadata),false,&status);
        if(!metadata){return status;}
        measured->metadata=metadata;
        metadata->context=P49(false);
        work->bridge_copied_bytes+=sizeof(metadata->context);
        pending->fuel=P54(&candidate->f_0);
        pending->phase=BC_SCALAR_PROJECT_COMPILE_CONTEXT;
        return BC_OK;
    }
    if(pending->phase==BC_SCALAR_PROJECT_COMPILE_CONTEXT || pending->phase==BC_SCALAR_PROJECT_COMPILE_SIGNATURES){
        /* Both Fairy scanners admit at most one metadata stage. A stage reads
           bounded name/token chunks or looks at a single declaration row. */
        work->metadata_bound=4096;
        work->preparation_read_bytes_bound=4096;
        if(pending->phase==BC_SCALAR_PROJECT_COMPILE_CONTEXT){
            const __typeof__(P50(candidate,&metadata->context,&pending->fuel)) step=
                P50(candidate,&metadata->context,&pending->fuel);
            if(step.tag!=FY_RESULT_OK){*failure=step.p_1;return preview_status(failure->f_0);}
            if(step.p_0){
                metadata->signatures=P51(candidate->f_1,false);
                work->bridge_copied_bytes+=sizeof(metadata->signatures);
                pending->phase=BC_SCALAR_PROJECT_COMPILE_SIGNATURES;
            }
        }else{
            const __typeof__(P52(candidate,&metadata->context,&metadata->signatures,&pending->fuel)) step=
                P52(candidate,&metadata->context,&metadata->signatures,&pending->fuel);
            if(step.tag!=FY_RESULT_OK){*failure=step.p_1;return preview_status(failure->f_0);}
            if(step.p_0){pending->phase=BC_COMPILE_INITIALIZE;}
        }
        return BC_OK;
    }
    pending->unit=P48();
    work->bridge_copied_bytes+=sizeof(pending->unit);
    const bool wide=scalar_project_revision(owner->staged_mode)==4;
    const __typeof__(P53(candidate,&metadata->signatures,&pending->unit.f_0,&pending->body,wide)) result=
        P53(candidate,&metadata->signatures,&pending->unit.f_0,&pending->body,wide);
    if(result.tag!=FY_RESULT_OK){*failure=result.p_1;return preview_status(failure->f_0);}
    free_control(owner,metadata,sizeof(*metadata));
    measured->metadata=NULL;
    pending->phase=BC_COMPILE_BODY;
    return BC_OK;
}

static uint32_t verify_scalar_project_v3(preview_engine *owner,preview_scalar_project_v3 *work,
    bc_compile_step_work *report,staged_scalar_error *failure){
    preview_scalar_project *pending=&work->base.base;
    staged_project_eval *candidate=&pending->candidate;
    const uintptr_t deadline=candidate->f_2;
    uintptr_t *fuel=&pending->fuel;
    const bool wide=scalar_project_revision(owner->staged_mode)==4;
    switch(work->verify_stage){
        case 0:{
            const __typeof__(P60(&owner->engine,&candidate->f_0,&pending->unit,deadline,fuel,wide)) init=
                P60(&owner->engine,&candidate->f_0,&pending->unit,deadline,fuel,wide);
            if(init.tag!=FY_RESULT_OK){*failure=init.p_1;break;}
            work->cfg=init.p_0;
            report->bridge_copied_bytes+=sizeof(work->cfg);
            work->verify_stage=1;
            return BC_OK;
        }
        case 1:{
            const __typeof__(P61(&candidate->f_0,&pending->unit,&work->cfg,deadline,fuel)) step=
                P61(&candidate->f_0,&pending->unit,&work->cfg,deadline,fuel);
            if(step.tag!=FY_RESULT_OK){*failure=step.p_1;break;}
            if(step.p_0){work->verify_stage=2;}
            return BC_OK;
        }
        case 2:{
            const __typeof__(P62(&candidate->f_0,&pending->unit,&work->cfg,deadline,fuel)) finish=
                P62(&candidate->f_0,&pending->unit,&work->cfg,deadline,fuel);
            if(finish.tag!=FY_RESULT_OK){*failure=finish.p_1;break;}
            work->verify_stage=3;
            return BC_OK;
        }
        default:{
            const __typeof__(P59(&candidate->f_0,&pending->unit,&work->graph,deadline,fuel)) graph=
                P59(&candidate->f_0,&pending->unit,&work->graph,deadline,fuel);
            if(graph.tag!=FY_RESULT_OK){*failure=graph.p_1;break;}
            if(graph.p_0){pending->phase=BC_COMPILE_PUBLISH;}
            return BC_OK;
        }
    }
    return preview_status(failure->f_0);
}

static uint32_t publish_scalar_project_v3(preview_engine *owner,preview_scalar_project_v3 *state,
    bc_compile_step_work *report,uintptr_t *published,staged_scalar_error *failure){
    preview_scalar_project *pending=&state->base.base;
    const staged_project_eval *candidate=&pending->candidate;
    const uintptr_t deadline=candidate->f_2;
    uintptr_t *fuel=&pending->fuel;
    if(state->storage_stage==0){
        const __typeof__(P63(&owner->engine,&candidate->f_0,candidate->f_1,deadline)) init=
            P63(&owner->engine,&candidate->f_0,candidate->f_1,deadline);
        if(init.tag!=FY_RESULT_OK){*failure=init.p_1;return preview_status(failure->f_0);}
        state->storage=init.p_0;
        report->bridge_copied_bytes+=sizeof(state->storage);
        state->storage_stage=1;
    }else if(state->storage_stage==1){
        const __typeof__(P64(&candidate->f_0,&pending->unit,&state->storage,deadline,fuel)) batch=
            P64(&candidate->f_0,&pending->unit,&state->storage,deadline,fuel);
        if(batch.tag!=FY_RESULT_OK){*failure=batch.p_1;return preview_status(failure->f_0);}
        if(batch.p_0){state->storage_stage=2;}
    }else{
        /* Validation stays owned by this candidate through graph checking,
           storage preparation, and the one final snapshot publication. */
        const __typeof__(P65(&owner->engine,&candidate->f_0,candidate->f_1,&pending->unit,&state->cfg,
            &state->storage,deadline,fuel)) sealed=P65(&owner->engine,&candidate->f_0,candidate->f_1,
                &pending->unit,&state->cfg,&state->storage,deadline,fuel);
        if(sealed.tag!=FY_RESULT_OK){*failure=sealed.p_1;return preview_status(failure->f_0);}
        *published=sealed.p_0;
        if(!*published){preview_invariant();}
    }
    return BC_OK;
}

static uint32_t advance_scalar_project(preview_engine *owner,bc_compile_step_work *work,
    uintptr_t *published,staged_scalar_error *failure){
    if(preparing_scalar_project(owner->staged_mode)){
        return prepare_scalar_project(owner,work,failure);
    }
    preview_scalar_project *pending=owner->staged_scalar_project;
    staged_project_eval *candidate=&pending->candidate;
    const uintptr_t deadline=candidate->f_2;
    uintptr_t *fuel=&pending->fuel;
    const unsigned revision=scalar_project_revision(owner->staged_mode);
    work->phase=pending->phase;
    if(metered_scalar_project(owner->staged_mode) && (work->phase==BC_COMPILE_INITIALIZE ||
        work->phase==BC_SCALAR_PROJECT_COMPILE_CONTEXT || work->phase==BC_SCALAR_PROJECT_COMPILE_SIGNATURES)){
        return advance_metered_scalar_preparation(owner,work,failure);
    }
    if(work->phase==BC_COMPILE_INITIALIZE){return initialize_scalar_project(pending,work,failure);}
    if(work->phase==BC_COMPILE_BODY){
        const bool helpers=revision>=3;
        __typeof__(P43(&candidate->f_0,&pending->unit.f_0,&pending->body,deadline,fuel,helpers)) advanced=
            P43(&candidate->f_0,&pending->unit.f_0,&pending->body,deadline,fuel,helpers);
        if(advanced.tag!=FY_RESULT_OK){*failure=advanced.p_1;}
        else{
            if(advanced.p_0){pending->phase=BC_COMPILE_VERIFY;}
            return BC_OK;
        }
    }else if(work->phase==BC_COMPILE_VERIFY){
        if(revision>=3){
            return verify_scalar_project_v3(owner,(preview_scalar_project_v3 *)pending,work,failure);
        }
        const __typeof__(P44(&owner->engine,&candidate->f_0,&pending->unit,deadline,fuel)) verified=
            P44(&owner->engine,&candidate->f_0,&pending->unit,deadline,fuel);
        if(verified.tag!=FY_RESULT_OK){*failure=verified.p_1;}
        else{
            staged_project_proof *proof=legacy_project_proof(pending,revision);
            *proof=verified.p_0;
            work->bridge_copied_bytes+=sizeof(*proof);
            pending->phase=BC_COMPILE_PUBLISH;
            return BC_OK;
        }
    }else{
        if(revision>=3){
            return publish_scalar_project_v3(owner,(preview_scalar_project_v3 *)pending,work,published,failure);
        }
        const staged_project_proof *proof=legacy_project_proof(pending,revision);
        __typeof__(P45(&owner->engine,&candidate->f_0,candidate->f_1,&pending->unit,*proof,deadline,fuel)) sealed=
            P45(&owner->engine,&candidate->f_0,candidate->f_1,&pending->unit,*proof,deadline,fuel);
        if(sealed.tag!=FY_RESULT_OK){*failure=sealed.p_1;}
        else{
            *published=sealed.p_0;
            if(!*published){preview_invariant();}
            return BC_OK;
        }
    }
    return preview_status(failure->f_0);
}

#ifdef BC_SCALAR_WORK_PROBE
/* Fingerprint the logical scalar IR just before dropping compiler state. */
static uint64_t scalar_project_ir_fingerprint(const preview_scalar_project *pending){
    __typeof__(pending->unit.f_0) *ir=&pending->unit.f_0;
    if(ir->f_19.f_1 || ir->f_20.f_3){preview_invariant();}
    uint64_t hash=UINT64_C(14695981039346656037);
    /* Hash fields individually so native struct padding cannot affect the comparison. */
#define MIX(field) do{ \
    const unsigned char *bytes=(const unsigned char *)&ir->field; \
    for(size_t i=0;i<sizeof(ir->field);++i){hash=(hash ^ bytes[i])*UINT64_C(1099511628211);} \
}while(0)
    MIX(f_0); MIX(f_1); MIX(f_2); MIX(f_3); MIX(f_4); MIX(f_5); MIX(f_6); MIX(f_7);
    MIX(f_8); MIX(f_9); MIX(f_10); MIX(f_11); MIX(f_12); MIX(f_13); MIX(f_14); MIX(f_15);
    MIX(f_16); MIX(f_17); MIX(f_18); MIX(f_21); MIX(f_22); MIX(f_23); MIX(f_24); MIX(f_25);
    MIX(f_26); MIX(f_27); MIX(f_28); MIX(f_29); MIX(f_30); MIX(f_31); MIX(f_32); MIX(f_33);
#undef MIX
    return hash;
}
#endif

static uint32_t step_scalar_project(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic,unsigned revision){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!token || !progress || progress->struct_size!=sizeof(*progress) || !out || out->struct_size!=sizeof(*out)){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_scalar_project(engine,token,&admission,&owner,revision);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    const size_t count=owner->staged_source_count;
    bc_source rows[SCALAR_PROJECT_SOURCE_LIMIT]={0};
    for(size_t row=0;row<count;++row){rows[row].source_utf8.len=owner->staged_source_sizes[row];}
    bc_compile_step_work work={.struct_size=sizeof(work)};
    bc_compile_progress next={.struct_size=sizeof(next),.kind=BC_COMPILE_PENDING,
        .batches=++owner->staged_preparation_batches};
    const uint64_t start=bc_sdk_compile_clock();
    bc_sdk_compile_measure(&work);
    staged_scalar_error failure={0};
    uintptr_t published=0;
#ifdef BC_SCALAR_WORK_PROBE
    /* Entry preparation switches the union arm. The first initialize call
       is also the one that seeds Fuel, so sample only an initialized cursor. */
    preview_scalar_project *pending=preparing_scalar_project(owner->staged_mode)?NULL:owner->staged_scalar_project;
    const bool count_fuel=scalar_work_probe && pending && pending->phase!=BC_COMPILE_INITIALIZE;
    const size_t fuel_before=count_fuel?pending->fuel:0;
#endif
    status=advance_scalar_project(owner,&work,&published,&failure);
#ifdef BC_SCALAR_WORK_PROBE
    if(count_fuel){
        if(pending->fuel>fuel_before){preview_invariant();}
        SCALAR_WORK_COUNT(compile_fuel,fuel_before-pending->fuel);
    }
    if(scalar_work_probe && published){scalar_work_probe->published_ir=scalar_project_ir_fingerprint(pending);}
#endif
    size_t index=SIZE_MAX,from=0,to=0;
    if(status!=BC_OK || published){
        preview_child *program=owner->staged_program;
        discard_scalar_project(owner);
        if(status==BC_OK){
            program->id=published;
            program->program.scalar_entry=revision==4?BC_SCALAR_I64:BC_SCALAR_I32;
            program->program.prepared=(prepared_slot){0};
            status=bc_abi_registry_insert(&admission,PROGRAM_HANDLE,(uintptr_t)program,&next.program);
            if(status==BC_OK){++owner->children;}
            else if(P7(&owner->engine,program->id).tag!=FY_RESULT_OK){preview_invariant();}
        }else if(failure.f_0){
            index=failure.f_1.f_1.f_0;from=failure.f_1.f_1.f_1;to=failure.f_1.f_1.f_2;
        }
        next.kind=status==BC_OK?BC_COMPILE_READY:BC_COMPILE_FAILED;
        if(status!=BC_OK){free_program(program);}
    }
    finish_measurement(&work,start);
    *progress=next;
    *out=work;
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,index,from,to);
}

static uint32_t BC_CALL scalar_project_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic){
    return step_scalar_project(engine,token,progress,out,diagnostic,1);
}

static uint32_t BC_CALL scalar_project_step_v2(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic){
    return step_scalar_project(engine,token,progress,out,diagnostic,2);
}

static uint32_t BC_CALL scalar_project_step_v3(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic){
    return step_scalar_project(engine,token,progress,out,diagnostic,3);
}

static uint32_t BC_CALL scalar_project_step_v4(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_compile_step_work *out,bc_diagnostic *diagnostic){
    return step_scalar_project(engine,token,progress,out,diagnostic,4);
}

static uint32_t BC_CALL local_scalar_project_api(bc_scalar_project_compile_session_api *out){
    *out=(bc_scalar_project_compile_session_api){.struct_size=sizeof(*out),
        .revision=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION,.max_source_bytes=(uint32_t)P27(),
        .max_source_files=SCALAR_PROJECT_SOURCE_LIMIT,.max_file_bytes=(uint32_t)P25(),
        .begin=scalar_project_begin,.step=scalar_project_step,.cancel=scalar_project_cancel};
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_project_compile_session_owner_v1(bc_scalar_project_compile_session_api *out){
    return local_scalar_project_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_project_compile_session_api_v1")
#endif

uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v1(uint32_t revision,uint32_t capacity,
    bc_scalar_project_compile_session_api *out){
    if(revision!=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_project_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_project_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_project_api(out);
#endif
}

static uint32_t BC_CALL local_scalar_project_api_v2(bc_scalar_project_compile_session_api_v2 *out){
    local_scalar_project_api(out);
    out->revision=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V2;
    out->begin=scalar_project_begin_v2;
    out->step=scalar_project_step_v2;
    out->cancel=scalar_project_cancel_v2;
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_project_compile_session_owner_v2(bc_scalar_project_compile_session_api_v2 *out){
    return local_scalar_project_api_v2(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_project_compile_session_api_v2")
#endif

uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v2(uint32_t revision,uint32_t capacity,
    bc_scalar_project_compile_session_api_v2 *out){
    if(revision!=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V2 || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_project_compile_session_api_v2 *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_project_compile_session_owner_v2");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_project_api_v2(out);
#endif
}

static uint32_t BC_CALL local_scalar_project_api_v3(bc_scalar_project_compile_session_api_v3 *out){
    local_scalar_project_api(out);
    out->revision=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3;
    out->begin=scalar_project_begin_v3;
    out->step=scalar_project_step_v3;
    out->cancel=scalar_project_cancel_v3;
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_project_compile_session_owner_v3(bc_scalar_project_compile_session_api_v3 *out){
    return local_scalar_project_api_v3(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_project_compile_session_api_v3")
#endif

uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v3(uint32_t revision,uint32_t capacity,
    bc_scalar_project_compile_session_api_v3 *out){
    if(revision!=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3 || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_project_compile_session_api_v3 *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_project_compile_session_owner_v3");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_project_api_v3(out);
#endif
}

static uint32_t BC_CALL local_scalar_project_api_v4(bc_scalar_project_compile_session_api_v4 *out){
    local_scalar_project_api(out);
    out->revision=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V4;
    out->begin=scalar_project_begin_v4;
    out->step=scalar_project_step_v4;
    out->cancel=scalar_project_cancel_v4;
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_project_compile_session_owner_v4(bc_scalar_project_compile_session_api_v4 *out){
    return local_scalar_project_api_v4(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_project_compile_session_api_v4")
#endif

uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v4(uint32_t revision,uint32_t capacity,
    bc_scalar_project_compile_session_api_v4 *out){
    if(revision!=BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V4 || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_project_compile_session_api_v4 *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_project_compile_session_owner_v4");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_project_api_v4(out);
#endif
}

/* Move the parsed Fairy resource into charged control storage. A failed
   admission drops the candidate without changing the slot or generation. */
static uint32_t bind_scalar_config(preview_child *code,bc_slice json){
    prepared_slot *slot=&code->program.prepared;
    if(slot->config){return BC_BUSY;}
    if(slot->generation==UINT64_MAX){return BC_RESOURCE_LIMIT;}
    preview_engine *owner=code->owner;
    __typeof__(P69(&owner->engine,code->id,json.data,json.len)) parsed=
        P69(&owner->engine,code->id,json.data,json.len);
    if(parsed.tag!=FY_RESULT_OK){return preview_status(parsed.p_1.f_0);}
    const size_t heap=P71(&parsed.p_0);
    if(heap>SIZE_MAX-sizeof(preview_config)){P72(parsed.p_0);return BC_RESOURCE_LIMIT;}
    /* Parsed strings already own heap bytes. Charge them once alongside the
       control block, but allocate only the descriptor here. */
    const size_t charge=sizeof(preview_config)+heap;
    uint32_t status=reserve_control(owner,charge);
    if(status!=BC_OK){P72(parsed.p_0);return status;}
    preview_config *config=preview_allocate(sizeof(*config),false);
    if(!config){
        P72(parsed.p_0);
        refund_control(owner,charge);
        return BC_ALLOCATION_ERROR;
    }
    *config=parsed.p_0;
    slot->config=config;
    ++slot->generation;
    return BC_OK;
}

static uint32_t BC_CALL scalar_run_prepare(bc_handle engine,bc_handle program,bc_slice json,
                                        bc_scalar_run *out,bc_diagnostic *diag){
    if(out){*out=(bc_scalar_run){0};}
    if(!diag||diag->struct_size!=sizeof(*diag)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out && json.data && json.len){
        bc_abi_registry_admission admission;
        status=json.len>65536?BC_RESOURCE_LIMIT:bc_abi_registry_enter(program,PROGRAM_HANDLE,engine,&admission);
        if(status==BC_OK){
            preview_child *code=(preview_child *)(uintptr_t)admission.object;
            if(code->owner->revision!=BC_ABI_REVISION){status=BC_INVALID_HANDLE;}
            else if(!code->program.scalar_entry){status=BC_BAD_ARGUMENT;}
            else{
                status=bind_scalar_config(code,json);
                if(status==BC_OK){*out=(bc_scalar_run){program,code->program.prepared.generation};}
            }
            leave_preview(&admission);
        }
    }
    *diag=diagnostic_result(status,status==BC_OK?"":"Scalar run configuration rejected");
    return status;
}

static uint32_t BC_CALL scalar_run_release(bc_handle engine,bc_scalar_run run){
    bc_abi_registry_admission admission;
    uint32_t status=bc_abi_registry_enter(run.program,PROGRAM_HANDLE,engine,&admission);
    if(status!=BC_OK){return status;}
    preview_child *code=(preview_child *)(uintptr_t)admission.object;
    if(code->owner->revision!=BC_ABI_REVISION || !code->program.scalar_entry ||
       !code->program.prepared.config || code->program.prepared.generation!=run.generation){
        status=BC_INVALID_HANDLE;
    }else{clear_prepared(code);}
    leave_preview(&admission);
    return status;
}

static uint32_t scalar_run_instance(bc_handle engine,bc_scalar_run run,uint64_t bits,uint8_t kind,
                                    bc_handle *out,bc_diagnostic *diag){
    if(out){*out=0;}
    if(!diag||diag->struct_size!=sizeof(*diag)){return BC_BAD_ARGUMENT;}
    uint32_t status=BC_BAD_ARGUMENT;
    if(out){
        uint8_t data[8];
        size_t n=kind==BC_SCALAR_I32?4:8;
        for(size_t i=0;i<n;++i){data[i]=(uint8_t)(bits>>(8*i));}
        status=!run.generation?BC_INVALID_HANDLE:create_instance(engine,run.program,BC_ABI_REVISION,
            0,(bc_slice){data,n},(bc_slice){0},NULL,out,kind,run.generation);
    }
    *diag=diagnostic_result(status,status==BC_OK?"":"Prepared scalar Instance rejected");
    return status;
}

static uint32_t BC_CALL prepared_i32(bc_handle engine,bc_scalar_run run,int32_t x,bc_handle *out,bc_diagnostic *diag){
    return scalar_run_instance(engine,run,(uint32_t)x,BC_SCALAR_I32,out,diag);
}
static uint32_t BC_CALL prepared_i64(bc_handle engine,bc_scalar_run run,int64_t x,bc_handle *out,bc_diagnostic *diag){
    return scalar_run_instance(engine,run,(uint64_t)x,BC_SCALAR_I64,out,diag);
}

static uint32_t local_scalar_run_api(bc_scalar_run_api *out){
    *out=(bc_scalar_run_api){sizeof(*out),BC_SCALAR_RUN_REVISION,scalar_run_prepare,
        prepared_i32,prepared_i64,scalar_run_release};
    return BC_OK;
}
#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_run_owner_v1(bc_scalar_run_api *out){
    return local_scalar_run_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_run_api_v1")
#endif
uint32_t BC_CALL bc_get_scalar_run_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_run_api *out){
    if(revision!=BC_SCALAR_RUN_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_run_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_run_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_run_api(out);
#endif
}

static uint32_t check_eval_token(const preview_child *code,bc_scalar_run token,uint8_t kind){
    if(code->owner->revision!=BC_ABI_REVISION){return BC_INVALID_HANDLE;}
    if(code->program.scalar_entry!=kind){return BC_BAD_ARGUMENT;}
    if(!code->program.prepared.config || code->program.prepared.generation!=token.generation){
        return BC_INVALID_HANDLE;
    }
    return BC_OK;
}

/* Hold a single Program admission from token validation through the copied
   terminal event. No scalar execution can emit a borrowed payload. */
static uint32_t eval_scalar(bc_handle engine,bc_scalar_run token,uint64_t bits,uint8_t kind,
                            bc_event *out,int64_t *wide){
    bc_abi_registry_admission admission;
    uint32_t status=bc_abi_registry_enter(token.program,PROGRAM_HANDLE,engine,&admission);
    if(status!=BC_OK){return status;}
    preview_child *code=(preview_child *)(uintptr_t)admission.object;
    preview_engine *owner=code->owner;
    status=check_eval_token(code,token,kind);
    if(status==BC_OK){
        uint8_t data[8];
        const size_t n=kind==BC_SCALAR_I32?4:8;
        for(size_t i=0;i<n;++i){data[i]=(uint8_t)(bits>>(8*i));}
        __typeof__(P73(&owner->engine,code->id,data,n,code->program.prepared.config,2)) result=
            P73(&owner->engine,code->id,data,n,code->program.prepared.config,kind==BC_SCALAR_I32?2:3);
        if(result.tag==FY_RESULT_OK){
            preview_run run={.child={.owner=owner,.fuel=result.p_0.f_1},.peak=result.p_0.f_2,
                .start=result.p_0.f_3,.scalar_entry=kind};
            *out=revision_two_event(&run,result.p_0.f_0);
            if(wide){*wide=run.scalar_result;}
        }else{
            status=result.p_1.f_0;
            if(status==BC_COMPILE_ERROR && result.p_1.f_1.f_0.f_0==8){status=BC_RESOURCE_LIMIT;}
        }
    }
    leave_preview(&admission);
    return preview_status(status);
}

static uint32_t BC_CALL eval_i32(bc_handle engine,bc_scalar_run token,int32_t x,bc_event *out){
    if(!out || out->struct_size!=sizeof(*out)){return BC_BAD_ARGUMENT;}
    return eval_scalar(engine,token,(uint32_t)x,BC_SCALAR_I32,out,NULL);
}

static uint32_t BC_CALL eval_i64(bc_handle engine,bc_scalar_run token,int64_t x,bc_scalar_i64_event *out){
    if(!out || out->struct_size!=sizeof(*out)){return BC_BAD_ARGUMENT;}
    bc_event event;
    int64_t value=0;
    uint32_t status=eval_scalar(engine,token,(uint64_t)x,BC_SCALAR_I64,&event,&value);
    if(status==BC_OK){*out=wide_event(event,value);}
    return status;
}

static uint32_t local_scalar_eval_api(bc_scalar_eval_api *out){
    *out=(bc_scalar_eval_api){sizeof(*out),BC_SCALAR_EVAL_REVISION,eval_i32,eval_i64};
    return BC_OK;
}
#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_eval_owner_v1(bc_scalar_eval_api *out){
    return local_scalar_eval_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_eval_api_v1")
#endif
uint32_t BC_CALL bc_get_scalar_eval_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_eval_api *out){
    if(revision!=BC_SCALAR_EVAL_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_eval_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_eval_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_eval_api(out);
#endif
}

_Static_assert(BC_SCALAR_BATCH_MAX==BC_ENGINE_BATCH_CAPACITY,"batch transport capacity");

/* Both supported SDK targets use little-endian signed integers. Hold the
   Program admission until all input bytes have been consumed. */
static uint32_t evaluate_rows(preview_child *code,const uint8_t *input,uint32_t count,
                              uint8_t kind,bc_engine_batch *batch){
    bc_engine *e=&code->owner->engine;
    const preview_config *config=code->program.prepared.config;
    const uintptr_t width=kind==BC_SCALAR_I32?4:8;
    bc_engine_ticket ticket;
    uint32_t status=admission(e,&ticket);
    if(status!=BC_OK){return status;}
    status=B39(&e->f_0,&e->f_1,&e->f_3,&e->f_6,&e->f_8,config,code->id,0,
               (fy_byte_slice){input,count*width},kind==BC_SCALAR_I32?6:7,batch);
    status=finish(e,ticket,status);
    if(status!=BC_OK){return status;}
    if(batch->count){return batch->count==count?BC_OK:BC_INTERNAL_ERROR;}

    /* No leaf rows were executed. Use the existing synchronous VM for calls
       and larger programs. Never retry a partially executed batch. */
    for(uint32_t i=0;i<count;++i){
        const uint8_t *data=input+i*width;
        __typeof__(P73(e,code->id,data,width,config,2)) row=
            P73(e,code->id,data,width,config,kind==BC_SCALAR_I32?2:3);
        if(row.tag!=FY_RESULT_OK){
            status=row.p_1.f_0;
            return status==BC_COMPILE_ERROR && row.p_1.f_1.f_0.f_0==8?BC_RESOURCE_LIMIT:status;
        }
        if(bc_runtime_engine_store_batch_event(batch,i,&row.p_0.f_0,row.p_0.f_1,row.p_0.f_2)){
            return BC_INTERNAL_ERROR;
        }
    }
    return BC_OK;
}

static bc_scalar_batch_result batch_result(const bc_engine_batch *batch,uint32_t index,uint8_t kind){
    const preview_vm_event event=batch->events[index];
    if(!event.f_4 || event.f_3>batch->fuel){preview_invariant();}
    bc_scalar_batch_result result={.fuel_used=batch->fuel-event.f_3,.peak_accounted_bytes=batch->peak,.source_index=UINT32_MAX};
    if(event.f_0==1){
        result.kind=BC_DONE;
        result.value=event.f_1;
    }else{
        preview_run run={.child={.fuel=batch->fuel},.peak=batch->peak,.scalar_entry=kind};
        const bc_event ev=revision_two_event(&run,event);
        result.kind=ev.kind;
        result.trap_code=ev.trap_code;
        result.diagnostic_code=ev.diagnostic.code;
        result.source_index=ev.diagnostic.source_index;
        result.byte_start=ev.diagnostic.byte_start;
        result.byte_end=ev.diagnostic.byte_end;
    }
    return result;
}

static uint32_t eval_batch(bc_handle engine,bc_scalar_run token,const void *inputs,uint32_t count,
                           bc_scalar_batch_result *out,uint32_t capacity,uint8_t kind){
    if(!inputs || !out || !count || capacity<count){return BC_BAD_ARGUMENT;}
    if(count>BC_SCALAR_BATCH_MAX){return BC_RESOURCE_LIMIT;}
    bc_abi_registry_admission guard;
    uint32_t status=bc_abi_registry_enter(token.program,PROGRAM_HANDLE,engine,&guard);
    if(status!=BC_OK){return status;}
    preview_child *code=(preview_child *)(uintptr_t)guard.object;
    status=check_eval_token(code,token,kind);
    if(status==BC_OK){
        bc_engine_batch batch;
        batch.count=0;
        status=evaluate_rows(code,inputs,count,kind,&batch);
        if(status==BC_OK){
            for(uint32_t i=0;i<count;++i){out[i]=batch_result(&batch,i,kind);}
        }
    }
    leave_preview(&guard);
    return preview_status(status);
}

static uint32_t BC_CALL batch_i32(bc_handle engine,bc_scalar_run token,const int32_t *input,
                                  uint32_t count,bc_scalar_batch_result *out,uint32_t capacity){
    return eval_batch(engine,token,input,count,out,capacity,BC_SCALAR_I32);
}
static uint32_t BC_CALL batch_i64(bc_handle engine,bc_scalar_run token,const int64_t *input,
                                  uint32_t count,bc_scalar_batch_result *out,uint32_t capacity){
    return eval_batch(engine,token,input,count,out,capacity,BC_SCALAR_I64);
}

static uint32_t local_scalar_batch_api(bc_scalar_batch_api *out){
    *out=(bc_scalar_batch_api){sizeof(*out),BC_SCALAR_BATCH_REVISION,BC_SCALAR_BATCH_MAX,
        sizeof(bc_scalar_batch_result),batch_i32,batch_i64};
    return BC_OK;
}
#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_scalar_batch_owner_v1(bc_scalar_batch_api *out){
    return local_scalar_batch_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_scalar_batch_api_v1")
#endif
uint32_t BC_CALL bc_get_scalar_batch_api_v1(uint32_t revision,uint32_t capacity,bc_scalar_batch_api *out){
    if(revision!=BC_SCALAR_BATCH_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_scalar_batch_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_scalar_batch_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_scalar_batch_api(out);
#endif
}
