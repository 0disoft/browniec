#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "brownie_compile_session.h"

enum {MAX_COMPILE_STEPS=4096};

#define TEXT(s) ((bc_slice){(const uint8_t *)(s),sizeof(s)-1})

static bc_slice fixture(const char *path,uint8_t *buffer,size_t capacity){
    FILE *file=fopen(path,"rb");
    assert(file);
    size_t length=fread(buffer,1,capacity,file);
    assert(length && length<capacity && feof(file) && !ferror(file));
    assert(!fclose(file));
    return (bc_slice){buffer,length};
}

static uint32_t step(bc_host_project_compile_session_api api,bc_handle engine,uint64_t token,
    bc_compile_progress *progress,bc_host_project_compile_work *work,bc_diagnostic *diag){
    uint32_t status=api.step(engine,token,progress,work,diag);
    assert(work->compile_fuel_used<=work->compile_fuel_limit && work->compile_fuel_limit<=262144);
    return status;
}

static bc_event next_event(bc_handle instance){
    bc_event event={.struct_size=sizeof(event)};
    for(unsigned i=0;i<64;++i){
        assert(bc_step(instance,64,&event)==BC_OK);
        if(event.kind!=BC_YIELD){return event;}
    }
    assert(0 && "Guest failed to reach an event");
    return event;
}

static uint64_t begin(bc_host_project_compile_session_api api,bc_handle engine,
    const bc_source *rows,uint32_t count,bc_slice catalog,bc_slice run,bc_diagnostic *diag){
    uint64_t token=0;
    assert(api.begin(engine,rows,count,catalog,run,TEXT("main"),TEXT("main"),&token,diag)==BC_OK && token);
    return token;
}

int main(int argc,char **argv){
    static const char valid[]="module main;import host::example as api;"
        "pub fn i32 main(){return api::check(41)+35;}";
    static const char bad[]="module main;import host::example as api;"
        "pub fn i32 main(){return unknown;}";
    static const char catalog_json[]="{\"schema\":\"brownie.catalog/1\",\"imports\":["
        "{\"id\":0,\"module\":\"host::example\",\"symbol\":\"check\",\"parameters\":[\"i32\"],"
        "\"result\":\"Result<i32,u32>\",\"effect\":\"read\",\"capability\":\"host.example.check\","
        "\"adapter_revision\":\"v1\"}]}";
    uint8_t policy_data[4096],run_data[4096],denied_data[4096];
    assert(argc==4);
    bc_slice policy=fixture(argv[1],policy_data,sizeof(policy_data));
    bc_slice run=fixture(argv[2],run_data,sizeof(run_data));
    bc_slice denied=fixture(argv[3],denied_data,sizeof(denied_data));
    const bc_slice catalog=TEXT(catalog_json);
    bc_source rows[]={{TEXT("main"),TEXT(valid)},
        {TEXT("helper"),TEXT("module helper;pub fn i32 value(){return 9;}")}};
    bc_host_project_compile_session_api api={0};
    assert(bc_get_host_project_compile_session_api_v1(2,sizeof(api),&api)==BC_ABI_MISMATCH);
    assert(bc_get_host_project_compile_session_api_v1(1,sizeof(api)-1,&api)==BC_ABI_MISMATCH);
    assert(!api.struct_size);
    assert(bc_get_host_project_compile_session_api_v1(1,sizeof(api),NULL)==BC_BAD_ARGUMENT);
    assert(bc_get_host_project_compile_session_api_v1(1,sizeof(api),&api)==BC_OK);
    assert(api.struct_size==sizeof(api) && api.revision==1 && api.max_source_files==4 &&
        api.max_file_bytes==1024 && api.max_json_bytes==4096 && !api.reserved);
    bc_compile_session_api legacy={0};
    assert(bc_get_compile_session_api_v1(1,sizeof(legacy),&legacy)==BC_OK);
    bc_diagnostic diag={.struct_size=sizeof(diag)};
    bc_handle engine=0,reference=0;
    assert(bc_engine_create(2,policy,&engine,&diag)==BC_OK);
    assert(bc_compile(engine,rows,2,catalog,&reference,&diag)==BC_OK && reference);
    uint64_t ordinary=0;
    assert(legacy.begin(engine,TEXT("module main;pub fn i32 main(){return 1;}"),&ordinary,&diag)==BC_OK);
    assert(api.cancel(engine,ordinary)==BC_INVALID_HANDLE);
    assert(legacy.cancel(engine,ordinary)==BC_OK);
    uint64_t token=0;
    assert(api.begin(engine,rows,2,catalog,run,TEXT("main"),TEXT("other"),&token,&diag)==BC_POLICY_ERROR);
    assert(!token);
    assert(api.begin(engine,rows,api.max_source_files+1,catalog,run,TEXT("main"),TEXT("main"),&token,&diag)
        ==BC_RESOURCE_LIMIT && !token);
    for(uint32_t phase=BC_HOST_PROJECT_INDEX;phase<BC_HOST_PROJECT_PUBLISH;++phase){
        token=begin(api,engine,rows,2,catalog,run,&diag);
        assert(legacy.cancel(engine,token)==BC_INVALID_HANDLE);
        assert(bc_engine_destroy(engine)==BC_BUSY);
        bc_compile_progress progress={.struct_size=sizeof(progress)};
        bc_host_project_compile_work work={.struct_size=sizeof(work)};
        for(unsigned i=0;work.phase!=phase;++i){
            assert(i<MAX_COMPILE_STEPS && step(api,engine,token,&progress,&work,&diag)==BC_OK);
            assert(progress.kind==BC_COMPILE_PENDING && !progress.program);
        }
        assert(api.cancel(engine,token)==BC_OK);
        assert(api.cancel(engine,token)==BC_INVALID_HANDLE);
    }
    const bc_source broken={TEXT("main"),TEXT(bad)};
    bc_handle rejected=0;
    assert(bc_compile(engine,&broken,1,catalog,&rejected,&diag)==BC_COMPILE_ERROR && !rejected);
    const bc_diagnostic baseline=diag;
    token=begin(api,engine,&broken,1,catalog,run,&diag);
    bc_compile_progress progress={.struct_size=sizeof(progress)};
    bc_host_project_compile_work work={.struct_size=sizeof(work)};
    for(unsigned i=0;progress.kind!=BC_COMPILE_FAILED;++i){
        assert(i<MAX_COMPILE_STEPS);
        uint32_t status=step(api,engine,token,&progress,&work,&diag);
        assert(status==(uint32_t)(progress.kind==BC_COMPILE_FAILED?BC_COMPILE_ERROR:BC_OK) && !progress.program);
    }
    assert(diag.source_index==0 && diag.source_index==baseline.source_index &&
        diag.byte_start==baseline.byte_start && diag.byte_end==baseline.byte_end);
    assert(api.cancel(engine,token)==BC_INVALID_HANDLE);
    token=begin(api,engine,rows,2,catalog,denied,&diag);
    progress.kind=0;
    for(unsigned i=0;progress.kind!=BC_COMPILE_FAILED;++i){
        assert(i<MAX_COMPILE_STEPS);
        uint32_t status=step(api,engine,token,&progress,&work,&diag);
        assert(status==(uint32_t)(progress.kind==BC_COMPILE_FAILED?BC_POLICY_ERROR:BC_OK) && !progress.program);
    }
    assert(work.phase==BC_HOST_PROJECT_VERIFY);

    char source_copy[sizeof(valid)],catalog_copy[sizeof(catalog_json)];
    uint8_t run_copy[4096];
    memcpy(source_copy,valid,sizeof(valid));
    memcpy(catalog_copy,catalog_json,sizeof(catalog_json));
    memcpy(run_copy,run.data,run.len);
    rows[0].source_utf8=TEXT(source_copy);
    token=begin(api,engine,rows,2,TEXT(catalog_copy),(bc_slice){run_copy,run.len},&diag);
    memset(source_copy,0,sizeof(source_copy));
    memset(catalog_copy,0,sizeof(catalog_copy));
    memset(run_copy,0,sizeof(run_copy));
    bc_entry_info info={.struct_size=sizeof(info)};
    assert(bc_program_entry_info(engine,reference,TEXT("main"),TEXT("main"),&info,&diag)==BC_OK);
    assert(legacy.step(engine,token,&progress,&diag)==BC_INVALID_HANDLE);
    uint64_t second=0;
    rows[0].source_utf8=TEXT(valid);
    assert(api.begin(engine,rows,2,catalog,run,TEXT("main"),TEXT("main"),&second,&diag)==BC_BUSY && !second);
    progress.kind=0;
    uint32_t phases=0;
    uint64_t peak=0;
    for(unsigned i=0;progress.kind!=BC_COMPILE_READY;++i){
        assert(i<MAX_COMPILE_STEPS && step(api,engine,token,&progress,&work,&diag)==BC_OK);
        assert((progress.kind==BC_COMPILE_READY)==(progress.program!=0));
        assert(progress.batches==i+1 && work.phase>=BC_HOST_PROJECT_INDEX && work.phase<=BC_HOST_PROJECT_PUBLISH);
        if(work.compile_fuel_used>peak){peak=work.compile_fuel_used;}
        phases|=1u<<work.phase;
    }
    assert(phases==62 && work.phase==BC_HOST_PROJECT_PUBLISH && peak);
    const uint64_t successful_steps=progress.batches;
    assert(api.cancel(engine,token)==BC_INVALID_HANDLE);
    const bc_handle program=progress.program;
    assert(bc_program_entry_info(engine,program,TEXT("main"),TEXT("main"),&info,&diag)==BC_OK);
    assert(info.input_kind==BC_INPUT_NONE);
    bc_handle instance=0;
    assert(bc_instance_create(engine,program,(bc_slice){0},run,&instance,&diag)==BC_OK);
    const bc_event request=next_event(instance);
    static const uint8_t reply[]={3,0,0,0,4,0,0,0,42,0,0,0};
    assert(request.kind==BC_HOST_REQUEST && request.request_id);
    assert(bc_host_reply(instance,request.request_id,BC_REPLY_OK,(bc_slice){reply,sizeof(reply)},&diag)==BC_OK);
    const bc_event done=next_event(instance);
    assert(done.kind==BC_DONE && done.return_i32==77);
    assert(bc_instance_destroy(instance)==BC_OK);
    assert(bc_program_release(engine,program)==BC_OK && bc_program_release(engine,reference)==BC_OK);
    assert(bc_engine_destroy(engine)==BC_OK);
    policy_data[policy.len]=0;
    char *fuel=strstr((char *)policy_data,"10000000");
    assert(fuel);
    memcpy(fuel,"100     ",8);
    assert(bc_engine_create(2,policy,&engine,&diag)==BC_OK);
    token=begin(api,engine,rows,2,catalog,run,&diag);
    assert(step(api,engine,token,&progress,&work,&diag)==BC_COMPILE_ERROR);
    assert(progress.kind==BC_COMPILE_FAILED && !progress.program && work.phase==BC_HOST_PROJECT_INDEX &&
        work.compile_fuel_limit==100);
    assert(api.cancel(engine,token)==BC_INVALID_HANDLE && bc_engine_destroy(engine)==BC_OK);
    printf("PASS staged host project: %llu steps, peak metered Fuel %llu, host reply returned 77\n",
        (unsigned long long)successful_steps,(unsigned long long)peak);
    return 0;
}
