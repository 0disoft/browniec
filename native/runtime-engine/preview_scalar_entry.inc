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
