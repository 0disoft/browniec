module cli_console;

import cli_run_configuration as config;
import cli_local_file as files;
import errors as errors;
import host_catalog as catalog;
import host_memory_adapter as adapter;
import host_wire as wire;
import runtime_engine as engine;
import runtime_policy as policies;
import runtime_run_config as runs;
import project_names as names;
import std::bytes as bytes;
import std::num as num;
import std::process as process;
import std::text as utf8;

@ffi_borrow(data) @ffi_borrow(length)
unsafe extern C fn u32 bc_cli_console_read(ptr mut u8 data,usize capacity,ptr mut usize length,usize deadline);
@ffi_borrow(data)
unsafe extern C fn u32 bc_cli_console_write(ptr u8 data,usize length,usize deadline);
unsafe extern C fn u32 bc_cli_cancel_requested();
unsafe extern C fn usize bc_cli_scenario_limit();
@ffi_borrow(input) @ffi_borrow(expected)
unsafe extern C fn u32 bc_cli_scenario_begin(ptr u8 input,usize input_size,ptr u8 expected,usize expected_size);
unsafe extern C fn u32 bc_cli_scenario_active();
@ffi_borrow(data) @ffi_borrow(length)
unsafe extern C fn u32 bc_cli_scenario_read(ptr mut u8 data,usize capacity,ptr mut usize length);
@ffi_borrow(data)
unsafe extern C fn u32 bc_cli_scenario_write(ptr u8 data,usize length);
@ffi_borrow(offset)
unsafe extern C fn u32 bc_cli_scenario_end(ptr mut usize offset);

// Both console transports use the same imports and grants.
pub fn Result<catalog::Catalog,errors::Error> imports(){
    return switch(catalog::parse(b"{\"schema\":\"brownie.catalog/1\",\"imports\":[{\"id\":0,\"module\":\"host::console\",\"symbol\":\"read_i32\",\"parameters\":[],\"result\":\"Result<i32,u32>\",\"effect\":\"read\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"},{\"id\":1,\"module\":\"host::console\",\"symbol\":\"read_line\",\"parameters\":[],\"result\":\"Result<brownie::bytes::Buffer,u32>\",\"effect\":\"read\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"},{\"id\":2,\"module\":\"host::console\",\"symbol\":\"write\",\"parameters\":[\"ref u8[]\"],\"result\":\"Result<i32,u32>\",\"effect\":\"write\",\"capability\":\"console.interactive\",\"adapter_revision\":\"v1\"}]}")){
        case .ok(v):{.ok(v)}case .err(e):{.err(config::catalog_failure(e))}
    };
}
pub fn Result<policies::Policy,errors::Error> policy(bool project){
    var bytes::Buffer data=bytes::empty();
    let ref u8[] modules=if(project){b"16"}else{b"1"};
    // Project lowering meters each additional module and guest function.
    let ref u8[] fuel=if(project){b"100000000"}else{b"10000000"};
    if(!bytes::append(ref mut data,b"{\"schema\":\"brownie.policy/0.3\",\"compile\":{\"source_bytes\":4096,\"modules\":").is_ok ||
        !bytes::append(ref mut data,modules).is_ok ||
        !bytes::append(ref mut data,b",\"depth\":128,\"tokens\":2048,\"functions\":16,\"types\":4096,\"instructions\":262144,\"registers_per_function\":1024,\"working_bytes\":67108864,\"fuel\":").is_ok ||
        !bytes::append(ref mut data,fuel).is_ok ||
        !bytes::append(ref mut data,b",\"deadline_ms\":5000,\"diagnostics\":32},\"engine\":{\"memory_bytes\":134217728,\"control_bytes\":1048576,\"program_bytes\":8388608,\"total_program_bytes\":67108864,\"instances_bytes\":67108864,\"max_programs\":1,\"max_instances\":1,\"max_compiles\":1},\"run\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":60000},\"worker\":{\"memory_bytes\":201326592,\"user_cpu_time_ms\":5000,\"max_processes\":1,\"transport_bytes\":4194304,\"startup_ms\":2000,\"io_idle_ms\":1000,\"shutdown_grace_ms\":250,\"session_ms\":65000},\"capabilities\":[\"console.interactive\"]}").is_ok){
        return .err(errors::absent(15,0));
    }
    return config::parse_policy(bytes::view(ref data));
}
pub fn Result<runs::RunConfig,errors::Error> run(ref policies::Policy ceiling,usize timeout_ms,
    ref u8[] scope,ref u8[] entry){
    if(!names::module_name(scope) || !names::function_name(entry)){return .err(errors::absent(10,0));}
    var bytes::Buffer data=bytes::empty();
    if(!bytes::append(ref mut data,b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"").is_ok ||
        !bytes::append(ref mut data,scope).is_ok ||
        !bytes::append(ref mut data,b"\",\"function\":\"").is_ok ||
        !bytes::append(ref mut data,entry).is_ok ||
        !bytes::append(ref mut data,b"\"},\"requires\":[\"console.interactive\"],\"grants\":[\"console.interactive\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":60000}}").is_ok){
        return .err(errors::absent(15,0));
    }
    return config::parse_console_run(bytes::view(ref data),ceiling,timeout_ms);
}

pub fn Result<usize,errors::Error> timeout_argument(usize argument){
    let errors::Error usage=errors::absent(10,0);
    var u8[20] raw=[0;20];
    let usize size=switch(process::arg(argument,ref mut raw)){
        case .ok(n):{n}case .err(_):{return .err(usage);}
    };
    let i64 value=switch(num::parse_i64_decimal(ref raw[..size])){
        case .ok(n):{n}case .err(_):{return .err(usage);}
    };
    if(value<1 || value>4294967295){return .err(usage);}
    return switch(num::usize_from_i64(value)){
        case .ok(n):{.ok(n)}case .err(_):{.err(usage)}
    };
}

fn adapter::Error invalid(){return adapter::Error{.status=1};}
fn adapter::Error interrupted(){return adapter::Error{.status=11};}

@effects(filesystem)
pub fn Result<usize,errors::Error> begin_scenario(usize input_arg,usize expected_arg){
    let usize limit=unsafe{bc_cli_scenario_limit()};
    let files::File input=files::open(input_arg,limit,4)?;
    let files::File expected=files::open(expected_arg,limit,4)?;
    let ref u8[] script=files::view(ref input);
    let ref u8[] output=files::view(ref expected);
    if(unsafe{bc_cli_scenario_begin(script as ptr u8,script.len,output as ptr u8,output.len)}==0){
        return .err(errors::absent(5,0));
    }
    return .ok(0);
}

pub fn u32 end_scenario(ref mut usize offset){
    return unsafe{bc_cli_scenario_end(offset as ptr mut usize)};
}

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
    let bool scenario=unsafe{bc_cli_scenario_active()}!=0;
    if(id==2){
        let u32 state=if(length>4096 || !utf8::validate_utf8(ref text[..length]).is_ok){
            3
        }else if(scenario){
            unsafe{bc_cli_scenario_write(ref text[..length] as ptr u8,length)}
        }else{
            unsafe{bc_cli_console_write(ref text[..length] as ptr u8,length,info.deadline)}
        };
        if(state>=4){return .err(interrupted());}
        return reply(owner,instance,ref info,3,state,0,b"");
    }

    var usize size=0;
    let u32 state=if(scenario){
        unsafe{bc_cli_scenario_read(ref mut text[..256] as ptr mut u8,256,ref mut size as ptr mut usize)}
    }else{
        unsafe{bc_cli_console_read(ref mut text[..256] as ptr mut u8,256,ref mut size as ptr mut usize,info.deadline)}
    };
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
