/* Catalog-backed project compilation uses the ordinary elected Engine owner. */
typedef __typeof__(P28((bc_engine *)NULL,NULL,0,0).p_0) host_compile_snapshot;
typedef __typeof__(H1(NULL,0).p_0) host_compile_catalog;
typedef __typeof__(H2((bc_engine *)NULL,(host_compile_snapshot *)NULL,(host_compile_catalog *)NULL,
    NULL,0,NULL,0,NULL,0).p_0) host_compile_admission;
typedef __typeof__(((host_compile_admission *)NULL)->f_0) host_compile_cursor;
typedef __typeof__(H4((host_compile_cursor *)NULL,(host_compile_snapshot){0},NULL).p_0) host_compile_index;
typedef __typeof__(H5().p_0) host_compile_image;
typedef __typeof__(H19((host_compile_cursor *)NULL)) host_compile_lowering;
typedef __typeof__(H7((bc_engine *)NULL,(host_compile_cursor *)NULL,(host_compile_image){0},
    (host_compile_catalog){0},NULL).p_0) host_compile_verified;

enum host_compile_owners {HOST_SNAPSHOT=1, HOST_CATALOG=2, HOST_ADMISSION=4, HOST_INDEX=8, HOST_IMAGE=16,
    HOST_VERIFIED=32};

typedef struct preview_host_compile {
    host_compile_snapshot snapshot;
    host_compile_catalog catalog;
    host_compile_admission admitted;
    host_compile_index index;
    host_compile_image image;
    host_compile_lowering lowering;
    host_compile_verified verified;
    size_t charge;
    unsigned live, phase;
} preview_host_compile;

static void discard_host_compile(preview_engine *owner,preview_host_compile *state){
    if(state->live&HOST_VERIFIED){H14(state->verified);}
    if(state->live&HOST_IMAGE){H13(state->image);}
    if(state->live&HOST_INDEX){H12(state->index);}
    if(state->live&HOST_ADMISSION){H11(state->admitted);}
    if(state->live&HOST_CATALOG){H10(state->catalog);}
    if(state->live&HOST_SNAPSHOT){P33(state->snapshot);}
    owner->staged_host_project=NULL;
    free_control(owner,state,state->charge);
}

typedef struct host_compile_location {size_t index,start,end;} host_compile_location;

#define HOST_COMPILE_FAILURE(result, at) \
    ((*(at)=(host_compile_location){(result).p_1.f_1.f_1.f_0,(result).p_1.f_1.f_1.f_1,(result).p_1.f_1.f_1.f_2}), \
     preview_status((result).p_1.f_0))

static uint32_t initialize_host_compile(preview_engine *owner,preview_host_compile *state,
    const bc_source *rows,uint32_t count,size_t total,bc_slice catalog,bc_slice run,bc_slice module,
    bc_slice function,host_compile_location *at){
    __typeof__(P28(&owner->engine,rows,count,total)) snapshot=P28(&owner->engine,rows,count,total);
    if(snapshot.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(snapshot,at);}
    state->snapshot=snapshot.p_0;
    state->live|=HOST_SNAPSHOT;
    __typeof__(H1(catalog.data,catalog.len)) parsed=H1(catalog.data,catalog.len);
    if(parsed.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(parsed,at);}
    state->catalog=parsed.p_0;
    state->live|=HOST_CATALOG;
    __typeof__(H2(&owner->engine,&state->snapshot,&state->catalog,run.data,run.len,
        module.data,module.len,function.data,function.len)) admitted=
        H2(&owner->engine,&state->snapshot,&state->catalog,run.data,run.len,
            module.data,module.len,function.data,function.len);
    if(admitted.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(admitted,at);}
    state->admitted=admitted.p_0;
    state->live|=HOST_ADMISSION;
    state->phase=BC_HOST_PROJECT_INDEX;
    return BC_OK;
}

static uint32_t BC_CALL host_session_begin(bc_handle engine,const bc_source *rows,uint32_t count,
    bc_slice catalog,bc_slice run,bc_slice module,bc_slice function,uint64_t *token,bc_diagnostic *diagnostic){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(token){*token=0;}
    uint32_t status;
    if(!token || !rows || !count || !catalog.data || !catalog.len || !run.data || !run.len ||
       !module.data || !module.len || !function.data || !function.len){
        status=BC_BAD_ARGUMENT;
    }else if(count>H16() || catalog.len>H18() || run.len>H18() || module.len>128 || function.len>64){
        status=BC_RESOURCE_LIMIT;
    }else{
        status=validate_compile_sources(rows,count,catalog);
    }
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    size_t total=0;
    for(size_t i=0;i<count;++i){
        if(rows[i].source_utf8.len>H17()){
            return compile_diagnostic(diagnostic,BC_RESOURCE_LIMIT,NULL,0,SIZE_MAX,0,0);
        }
        total+=rows[i].source_utf8.len;
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    status=enter_session(engine,0,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    host_compile_location at={SIZE_MAX,0,0};
    if(owner->staged_program){status=BC_BUSY;}
    else{
        /* Reserve the state and retained snapshot/JSON storage before parsing. */
        const size_t charge=sizeof(preview_host_compile)+total+catalog.len+run.len;
        preview_host_compile *state=allocate_control(owner,charge,false,&status);
        if(state){
            state->charge=charge;
            state->live=0;
            status=initialize_host_compile(owner,state,rows,count,total,catalog,run,module,function,&at);
            preview_child *program=status==BC_OK?new_program(owner,module,function,&status):NULL;
            if(program){
                *token=next_session_token();
                if(!*token){status=BC_RESOURCE_LIMIT;free_program(program);}
            }
            if(status==BC_OK){
                owner->staged_host_project=state;
                owner->staged_program=program;
                owner->staged_mode=STAGED_HOST_PROJECT;
                owner->staged_token=*token;
                owner->staged_source_count=(uint8_t)count;
                for(size_t i=0;i<count;++i){owner->staged_source_sizes[i]=(uint16_t)rows[i].source_utf8.len;}
            }else{discard_host_compile(owner,state);}
        }
    }
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,at.index,at.start,at.end);
}

static uint32_t advance_host_compile(preview_engine *owner,preview_host_compile *state,
    bc_abi_registry_admission *admission,bc_handle *visible,host_compile_location *at){
    host_compile_cursor *work=&state->admitted.f_0;
    switch(state->phase){
    case BC_HOST_PROJECT_INDEX:{
        __typeof__(H3(work,&state->snapshot)) advanced=H3(work,&state->snapshot);
        if(advanced.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(advanced,at);}
        if(advanced.p_0){state->phase=BC_HOST_PROJECT_BIND;}
        return BC_OK;
    }
    case BC_HOST_PROJECT_BIND:{
        state->live&=~HOST_SNAPSHOT;
        __typeof__(H4(work,state->snapshot,&state->admitted.f_1)) bound=H4(work,state->snapshot,&state->admitted.f_1);
        if(bound.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(bound,at);}
        state->index=bound.p_0;
        state->live|=HOST_INDEX;
        __typeof__(H5()) image=H5();
        if(image.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(image,at);}
        state->lowering=H19(work);
        state->image=image.p_0;
        state->live|=HOST_IMAGE;
        state->phase=BC_HOST_PROJECT_LOWER;
        return BC_OK;
    }
    case BC_HOST_PROJECT_LOWER:{
        __typeof__(H6(work,&state->index,&state->catalog,&state->image,&state->lowering)) advanced=
            H6(work,&state->index,&state->catalog,&state->image,&state->lowering);
        if(advanced.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(advanced,at);}
        if(advanced.p_0){state->phase=BC_HOST_PROJECT_VERIFY;}
        return BC_OK;
    }
    case BC_HOST_PROJECT_VERIFY:{
        H12(state->index);
        state->live&=~(HOST_INDEX|HOST_IMAGE|HOST_CATALOG);
        __typeof__(H7(&owner->engine,work,state->image,state->catalog,&state->admitted.f_1)) checked=
            H7(&owner->engine,work,state->image,state->catalog,&state->admitted.f_1);
        if(checked.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(checked,at);}
        state->verified=checked.p_0;
        state->live|=HOST_VERIFIED;
        state->phase=BC_HOST_PROJECT_PUBLISH;
        return BC_OK;
    }
    case BC_HOST_PROJECT_PUBLISH:{
        preview_child *program=owner->staged_program;
        state->live&=~HOST_VERIFIED;
        __typeof__(H8(&owner->engine,work,state->verified)) published=H8(&owner->engine,work,state->verified);
        if(published.tag!=FY_RESULT_OK){return HOST_COMPILE_FAILURE(published,at);}
        program->id=published.p_0;
        program->program.catalog_backed=true;
        __typeof__(P15(&owner->engine,program->id)) profile=P15(&owner->engine,program->id);
        if(profile.tag!=FY_RESULT_OK){preview_invariant();}
        program->program.input_kind=profile.p_0.f_0?BC_INPUT_BYTES:BC_INPUT_NONE;
        uint32_t status=host_capabilities(program,profile.p_0.f_2,profile.p_0.f_1!=0);
        if(status==BC_OK){status=bc_abi_registry_insert(admission,PROGRAM_HANDLE,(uintptr_t)program,visible);}
        if(status==BC_OK){++owner->children;}
        else if(P7(&owner->engine,program->id).tag!=FY_RESULT_OK){preview_invariant();}
        return status;
    }
    default: return BC_INTERNAL_ERROR;
    }
}

#undef HOST_COMPILE_FAILURE

static uint32_t BC_CALL host_session_step(bc_handle engine,uint64_t token,bc_compile_progress *progress,
    bc_host_project_compile_work *work,bc_diagnostic *diagnostic){
    if(!diagnostic || diagnostic->struct_size!=sizeof(*diagnostic)){return BC_BAD_ARGUMENT;}
    if(!token || !progress || progress->struct_size!=sizeof(*progress) || !work || work->struct_size!=sizeof(*work)){
        return compile_diagnostic(diagnostic,BC_BAD_ARGUMENT,NULL,0,SIZE_MAX,0,0);
    }
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return compile_diagnostic(diagnostic,status,NULL,0,SIZE_MAX,0,0);}
    if(owner->staged_mode!=STAGED_HOST_PROJECT){
        leave_preview(&admission);
        return compile_diagnostic(diagnostic,BC_INVALID_HANDLE,NULL,0,SIZE_MAX,0,0);
    }
    preview_host_compile *state=owner->staged_host_project;
    bc_source rows[PREVIEW_SOURCE_LIMIT]={0};
    const size_t count=owner->staged_source_count;
    for(size_t i=0;i<count;++i){rows[i].source_utf8.len=owner->staged_source_sizes[i];}
    const uint64_t before=H9(&state->admitted.f_0);
    bc_host_project_compile_work measurement={.struct_size=sizeof(measurement),.phase=state->phase,
        .compile_fuel_limit=before<H15()?before:H15()};
    bc_compile_progress next={.struct_size=sizeof(next),.kind=BC_COMPILE_PENDING,
        .batches=++owner->staged_preparation_batches};
    host_compile_location at={SIZE_MAX,0,0};
    status=advance_host_compile(owner,state,&admission,&next.program,&at);
    measurement.compile_fuel_used=before-H9(&state->admitted.f_0);
    if(status!=BC_OK || next.program){
        preview_child *program=owner->staged_program;
        next.kind=status==BC_OK?BC_COMPILE_READY:BC_COMPILE_FAILED;
        discard_host_compile(owner,state);
        clear_session(owner);
        if(status!=BC_OK){free_program(program);}
    }
    *progress=next;
    *work=measurement;
    leave_preview(&admission);
    return compile_diagnostic(diagnostic,status,rows,count,at.index,at.start,at.end);
}

static uint32_t BC_CALL host_session_cancel(bc_handle engine,uint64_t token){
    if(!token){return BC_BAD_ARGUMENT;}
    bc_abi_registry_admission admission;
    preview_engine *owner;
    uint32_t status=enter_session(engine,token,&admission,&owner);
    if(status!=BC_OK){return status;}
    if(owner->staged_mode!=STAGED_HOST_PROJECT){leave_preview(&admission);return BC_INVALID_HANDLE;}
    preview_child *program=owner->staged_program;
    discard_host_compile(owner,owner->staged_host_project);
    clear_session(owner);
    free_program(program);
    leave_preview(&admission);
    return BC_OK;
}

static uint32_t BC_CALL local_host_compile_api(bc_host_project_compile_session_api *out){
    *out=(bc_host_project_compile_session_api){.struct_size=sizeof(*out),.revision=BC_HOST_PROJECT_COMPILE_SESSION_REVISION,
        .max_source_files=(uint32_t)H16(),.max_file_bytes=(uint32_t)H17(),.max_json_bytes=(uint32_t)H18(),
        .begin=host_session_begin,.step=host_session_step,.cancel=host_session_cancel};
    return BC_OK;
}

#ifdef _WIN32
__declspec(dllexport) uint32_t BC_CALL bc_private_host_project_compile_session_owner_v1(
    bc_host_project_compile_session_api *out){
    return local_host_compile_api(out);
}
#pragma comment(linker, "/EXPORT:bc_get_host_project_compile_session_api_v1")
#endif

uint32_t BC_CALL bc_get_host_project_compile_session_api_v1(uint32_t revision,uint32_t capacity,
    bc_host_project_compile_session_api *out){
    if(revision!=BC_HOST_PROJECT_COMPILE_SESSION_REVISION || capacity<sizeof(*out)){return BC_ABI_MISMATCH;}
    if(!out){return BC_BAD_ARGUMENT;}
#ifdef _WIN32
    HMODULE module;
    const uint32_t status=session_owner_module(&module);
    if(status!=BC_OK){return status;}
    typedef uint32_t (BC_CALL *owner_query)(bc_host_project_compile_session_api *);
    owner_query query=(owner_query)GetProcAddress(module,"bc_private_host_project_compile_session_owner_v1");
    return query?query(out):BC_ABI_MISMATCH;
#else
    return local_host_compile_api(out);
#endif
}
