module cli_console;

import cli_run_configuration as config;
import errors as errors;
import host_catalog as catalog;
import host_memory_adapter as adapter;
import host_wire as wire;
import runtime_engine as engine;
import runtime_policy as policies;
import runtime_run_config as runs;
import std::num as num;
import std::text as utf8;

unsafe extern C fn u32 bc_cli_console_read(ptr mut u8 data,usize capacity,ptr mut usize length,usize deadline);
unsafe extern C fn u32 bc_cli_console_write(ptr u8 data,usize length,usize deadline);
unsafe extern C fn u32 bc_cli_cancel_requested();

// The interactive route is the sole caller that binds these imports and grants.
pub fn Result<catalog::Catalog,errors::Error> imports(){
    return switch(catalog::parse(b"{\"schema\":\"brownie.catalog/1\",\"imports\":[{\"id\":0,\"module\":\"host::console\",\"symbol\":\"read_i32\",\"parameters\":[],\"result\":\"Result<i32,u32>\",\"effect\":\"read\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"},{\"id\":1,\"module\":\"host::console\",\"symbol\":\"read_line\",\"parameters\":[],\"result\":\"Result<brownie::bytes::Buffer,u32>\",\"effect\":\"read\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"},{\"id\":2,\"module\":\"host::console\",\"symbol\":\"write\",\"parameters\":[\"ref u8[]\"],\"result\":\"Result<i32,u32>\",\"effect\":\"write\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"}]}")){
        case .ok(v):{.ok(v)}case .err(e):{.err(config::catalog_failure(e))}
    };
}
pub fn Result<policies::Policy,errors::Error> policy(){
    return config::parse_policy(b"{\"schema\":\"brownie.policy/0.3\",\"compile\":{\"source_bytes\":4096,\"modules\":1,\"depth\":128,\"tokens\":2048,\"functions\":16,\"types\":4096,\"instructions\":262144,\"registers_per_function\":1024,\"working_bytes\":67108864,\"fuel\":10000000,\"deadline_ms\":5000,\"diagnostics\":32},\"engine\":{\"memory_bytes\":134217728,\"control_bytes\":1048576,\"program_bytes\":8388608,\"total_program_bytes\":67108864,\"instances_bytes\":67108864,\"max_programs\":1,\"max_instances\":1,\"max_compiles\":1},\"run\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":60000},\"worker\":{\"memory_bytes\":201326592,\"user_cpu_time_ms\":5000,\"max_processes\":1,\"transport_bytes\":4194304,\"startup_ms\":2000,\"io_idle_ms\":1000,\"shutdown_grace_ms\":250,\"session_ms\":65000},\"capabilities\":[\"console.interactive\"]}");
}
pub fn Result<runs::RunConfig,errors::Error> run(ref policies::Policy ceiling,usize timeout_ms){
    return config::parse_console_run(b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"main\",\"function\":\"main\"},\"requires\":[\"console.interactive\"],\"grants\":[\"console.interactive\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":60000}}",ceiling,timeout_ms);
}

fn adapter::Error invalid(){return adapter::Error{.status=1};}
fn adapter::Error interrupted(){return adapter::Error{.status=11};}

// Inspect and copy the request before claiming it. Only the CLI-owned copy
// reaches the terminal; the Engine still validates the response and resumes it.
pub fn Result<engine::Event,adapter::Error> dispatch(ref mut engine::Engine owner,usize instance){
    let engine::HostRequestInfo info=switch(engine::host_request_info(owner,instance)){
        case .ok(v):{v}case .err(e):{return .err(adapter::engine_failure(e));}
    };
    let usize id=info.import_id;
    if(id>2){return .err(invalid());}
    var u8[4096] text=[0;4096];
    let usize length=copy_output(owner,instance,id,ref mut text)?;
    switch(engine::claim_host_request(owner,instance,ref info)){
        case .ok(_):{}case .err(e):{return .err(adapter::engine_failure(e));}
    };
    if(unsafe{bc_cli_cancel_requested()}!=0){return .err(interrupted());}
    if(id==2){
        let u32 state=if(length>4096 || !utf8::validate_utf8(ref text[..length]).is_ok){
            3
        }else{
            unsafe{bc_cli_console_write(ref text[..length] as ptr u8,length,info.deadline)}
        };
        if(state>=4){return .err(interrupted());}
        return reply(owner,instance,ref info,3,state,0,b"");
    }

    var usize size=0;
    let u32 state=unsafe{bc_cli_console_read(ref mut text[..256] as ptr mut u8,256,ref mut size as ptr mut usize,info.deadline)};
    if(state>=4){return .err(interrupted());}
    if(id==1){return reply(owner,instance,ref info,7,state,0,ref text[..size]);}
    if(state!=0){return reply(owner,instance,ref info,3,state,0,b"");}
    let i64 number=switch(num::parse_i64_decimal(ref text[..size])){
        case .ok(v):{v}case .err(_):{return reply(owner,instance,ref info,3,4,0,b"");}
    };
    if(number < -2147483648 || number > 2147483647){return reply(owner,instance,ref info,3,4,0,b"");}
    return reply(owner,instance,ref info,3,0,number,b"");
}

fn Result<usize,adapter::Error> copy_output(ref engine::Engine owner,usize instance,usize id,ref mut u8[] out){
    let ref u8[] payload=switch(engine::host_request_payload(owner,instance)){
        case .ok(v):{v}case .err(e):{return .err(adapter::engine_failure(e));}
    };
    let ref u8[] arguments=if(id==2){b"\x07"}else{b""};
    let wire::Request request=switch(wire::decode_request(payload,arguments,wire::payload_limit())){
        case .ok(v):{v}case .err(_):{return .err(invalid());}
    };
    if(id!=2){return .ok(0);}
    let wire::Field field=request.fields[0];
    if(field.length<=out.len){
        var usize i=0;
        while(i<field.length){out[i]=payload[field.start+i];i+=1;}
    }
    return .ok(field.length);
}

fn Result<engine::Event,adapter::Error> reply(ref mut engine::Engine owner,usize instance,
    ref engine::HostRequestInfo info,u8 tag,u32 status,i64 number,ref u8[] data){
    let u8 kind=if(status==0){0}else{1};
    let usize size=if(kind==0 && tag==7){data.len+8}else{12};
    let wire::Field field=wire::Field{.tag=if(kind==0){tag}else{5},
        .scalar=if(kind==0){number}else{status as i64},.start=0,.length=data.len};
    var u8[264] encoded=[0;264];
    if(!wire::encode_reply(kind,tag,field,data,ref mut encoded[..size],info.reply_limit).is_ok){return .err(invalid());}
    return switch(engine::reply_scalar_host(owner,instance,info.run,info.request,kind,ref encoded[..size])){
        case .ok(v):{.ok(v)}case .err(e):{.err(adapter::engine_failure(e))}
    };
}
