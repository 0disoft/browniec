module worker_project_command;

import errors as errors;
import cli_buffer_output as buffers;
import cli_routes as routes;
import render as render;
import module_program as programs;
import module_entry as entries;
import module_index as modules;
import standalone_tags as tags;
import project_manifest as manifest;
import project_sources as binding;
import runtime_engine as engine;
import runtime_policy as policies;
import runtime_run_config as runs;
import fuel as meter;
import host_catalog as catalog;
import host_memory_adapter as adapters;
import host_wire as le;
import source_error as diagnostics;
import source_snapshot as sources;
import static_image as images;
import worker_project_wire as wire;
import worker_scalar_result as scalar;
import std::bytes as bytes;

unsafe extern C fn usize bc_project_worker_begin();
@ffi_borrow(buffer)
unsafe extern C fn u32 bc_project_worker_read(ptr mut u8 buffer,usize length);
unsafe extern C fn void bc_project_worker_compile_begin();
unsafe extern C fn void bc_project_worker_compile_end();
@ffi_borrow(request) @ffi_borrow(reply) @ffi_borrow(reply_length)
unsafe extern C fn u32 bc_project_worker_host(ptr u8 request,usize request_length,
    ptr mut u8 reply,usize capacity,ptr mut usize reply_length,usize deadline);
@ffi_borrow(result)
unsafe extern C fn u32 bc_scalar_worker_finish(ptr u8 result,usize length);

pub fn i32 execute(){
    let usize length=unsafe{bc_project_worker_begin()};
    if(length==0 || length>1+wire::request_limit()){return 4;}
    var bytes::Buffer request=switch(bytes::with_capacity(length)){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    if(!bytes::resize_zeroed(ref mut request,length).is_ok ||
       unsafe{bc_project_worker_read(bytes::view_mut(ref mut request) as ptr mut u8,length)}==0){return 4;}
    let ref u8[] data=bytes::view(ref request);
    if(data[0]==wire::buffer_version()){
        return switch(buffer_run(data)){case .ok(v):{finish_reply(ref v)}case .err(_):{4}};
    }
    let bool batch=data[0]==wire::batch_version();
    return respond(if(batch){data[1..]}else{data},batch);
}

fn i32 respond(ref u8[] request,bool batch){
    let wire::Header header=switch(wire::header(request)){case .ok(v):{v}case .err(_):{return 4;}};
    if(batch && (header.wide || !header.run || header.input_start!=request.len || header.manifest_end==header.policy_end)){return 4;}
    let manifest::Project project=switch(manifest::parse(request[header.manifest_start..header.manifest_end])){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    let sources::Snapshot snapshot=switch(wire::unpack(request[header.catalog_end..header.input_start],ref project,header.wide)){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    let Result<bytes::Buffer,wire::Error> encoded=if(header.policy_end==header.manifest_end){
        if(!wire::project_authorized(ref project,false)){return 4;}
        wire::encode_result(compute(ref project,snapshot,header),header.run,false)
    }else{
        configured(ref project,snapshot,header,request[header.manifest_end..header.policy_end],
            request[header.policy_end..header.run_end],request[header.run_end..header.catalog_end],
            request[header.input_start..request.len],batch)
    };
    let bytes::Buffer payload=switch(encoded){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    return finish_reply(ref payload);
}

fn Result<bytes::Buffer,wire::Error> buffer_run(ref u8[] data){
    if(data.len<22 || data[13]!=3){return .err(.Shape);}
    let usize compile_fuel=le::read_u32(data[1..5]);
    let usize limit=le::read_u32(data[5..9]);
    let usize size=le::read_u32(data[9..13]);
    if(compile_fuel>buffers::compile_fuel_limit() || limit>buffers::byte_limit() ||
       size>buffers::byte_limit() || size>data.len-22){return .err(.Limit);}
    let usize end=data.len-size;
    let ref u8[] request=data[13..end];
    let wire::Header header=wire::header(request)?;
    let manifest::Project project=switch(manifest::parse(request[header.manifest_start..header.manifest_end])){
        case .ok(v):{v}case .err(_):{return .err(.Shape);}
    };
    let routes::SourceLimits bounds=routes::project_limits(.BufferProject);
    if(manifest::count(ref project)>bounds.files || !wire::project_authorized(ref project,false)){return .err(.Shape);}
    let sources::Snapshot snapshot=wire::unpack(request[header.manifest_end..],ref project,false)?;
    let u8 profile=render::buffer_output_profile();
    unsafe{bc_project_worker_compile_begin();}
    let compiled=buffers::prepare_project(ref project,ref snapshot,compile_fuel);
    unsafe{bc_project_worker_compile_end();}
    let program=switch(compiled){
        case .ok(v):{v}
        case .err(e):{return wire::encode_result(failed(e,profile),true,true);}
    };
    let bytes::Buffer output=switch(buffers::execute_program(ref program,data[end..],header.fuel,limit)){
        case .ok(v):{v}
        case .err(e):{return wire::encode_result(failed(buffers::mapped(ref snapshot,e),profile),true,true);}
    };
    if(bytes::len(ref output)>limit){return .err(.Limit);}
    return wire::encode_output(success(scalar::completed(0),profile),bytes::view(ref output));
}

fn i32 finish_reply(ref bytes::Buffer payload){
    let ref u8[] data=bytes::view(payload);
    return if(unsafe{bc_scalar_worker_finish(data as ptr u8,data.len)}!=0){0}else{4};
}

fn Result<bytes::Buffer,wire::Error> configured(ref manifest::Project project,sources::Snapshot snapshot,wire::Header header,
    ref u8[] policy,ref u8[] request,ref u8[] imports,ref u8[] input,bool batch){
    let policies::Policy ceiling=switch(policies::parse(policy)){
        case .ok(v):{v}case .err(_):{return wire::encode_result(denied(),header.run,false);}
    };
    let runs::RunConfig run=switch(runs::parse(request,ref ceiling)){
        case .ok(v):{v}case .err(_):{return wire::encode_result(denied(),header.run,false);}
    };
    let bool host=imports.len!=0;
    let bool output=if(host){runs::declares(ref run,b"brownie.output.emit") && runs::grants(ref run,b"brownie.output.emit")}
        else{wire::output_granted(ref run)};
    if(header.wide && output){return wire::encode_result(denied(),true,false);}
    if(!host && (!wire::project_authorized(project,output) || !bytes::equal(manifest::entry_module(project),runs::module_name(ref run)) ||
       !bytes::equal(manifest::entry_function(project),runs::function_name(ref run)) ||
       (!output && (runs::requires_count(ref run)!=0 || runs::grants_count(ref run)!=0)))){
        return wire::encode_result(denied(),header.run,false);
    }
    let usize fuel=runs::run_limits(ref run).fuel;
    if(header.run && ((host && fuel>meter::cli_limit()) || header.fuel!=(if(fuel<meter::cli_limit()){fuel}else{meter::cli_limit()}))){
        return wire::encode_result(denied(),header.run,false);
    }
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return wire::encode_result(engine_failure(e,true),header.run,output);}
    };
    if(host){return execute_host(ref mut owner,project,snapshot,header,ref run,imports,input,output,batch);}
    return execute_configured(ref mut owner,project,snapshot,header,ref run,input,output,batch);
}

fn Result<bytes::Buffer,wire::Error> execute_host(ref mut engine::Engine owner,ref manifest::Project project,
    sources::Snapshot snapshot,wire::Header header,ref runs::RunConfig run,ref u8[] imports,ref u8[] input,bool output,bool batch){
    let catalog::Catalog selected=switch(catalog::parse(imports)){
        case .ok(v):{v}case .err(_):{return wire::encode_result(denied(),header.run,output);}
    };
    let u32[8] digest=switch(catalog::digest(ref selected)){
        case .ok(v):{v}case .err(_):{return wire::encode_result(denied(),header.run,output);}
    };
    unsafe{bc_project_worker_compile_begin();}
    let Result<usize,engine::Error> compiled=engine::compile_project_snapshot_host(owner,project,snapshot,selected,ref digest,run);
    unsafe{bc_project_worker_compile_end();}
    let usize program=switch(compiled){
        case .ok(v):{v}case .err(e):{return wire::encode_result(compile_failure(e,8),header.run,output);}
    };
    let Result<bytes::Buffer,wire::Error> encoded=switch(engine::preview_host_entry(owner,program)){
        case .ok(profile):{
            if(profile.emits!=output){wire::encode_result(denied(),header.run,output)}
            else if(batch){batch_instances(owner,program,run,header,output,true,8)}
            else if(header.run){
                let Result<usize,engine::Error> prepared=engine::prepare_project_snapshot_host(owner,program,run,header.has_input,input);
                finish_instance(owner,prepared,output,true,8)
            }else{wire::encode_result(success(scalar::checked(),8),false,output)}
        }
        case .err(e):{wire::encode_result(engine_failure(e,true),header.run,output)}
    };
    var bytes::Buffer result=encoded?;
    if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
        return wire::encode_result(denied(),header.run,output);
    }
    if(!batch){wire::mark_compiled(ref mut result);}
    return .ok(result);
}

fn Result<bytes::Buffer,wire::Error> execute_configured(ref mut engine::Engine owner,ref manifest::Project project,
    sources::Snapshot snapshot,wire::Header header,ref runs::RunConfig run,ref u8[] input,bool output,bool batch){
    unsafe{bc_project_worker_compile_begin();}
    let usize limit=images::metadata_charge()+images::byte_limit();
    let Result<usize,engine::Error> compiled=if(header.wide){compile_wide(owner,snapshot,run,limit)}
        else{engine::compile_project_snapshot_output(owner,project,snapshot,run,limit)};
    unsafe{bc_project_worker_compile_end();}
    let usize program=switch(compiled){
        case .ok(v):{v}case .err(e):{return wire::encode_result(compile_failure(e,0),header.run,output);}
    };
    let engine::PreviewEntry profile=switch(engine::preview_entry(owner,program)){
        case .ok(v):{v}case .err(e):{return wire::encode_result(engine_failure(e,true),header.run,output);}
    };
    let Result<bytes::Buffer,wire::Error> encoded=if(profile.emits!=output){
        wire::encode_result(denied(),header.run,false)
    }else if(batch){batch_instances(owner,program,run,header,output,false,if(profile.tagged){9}else{8})}
    else if(header.run){run_instance(owner,program,run,header,input,output,if(profile.tagged){9}else{8})}
    else{wire::encode_result(success(scalar::checked(),if(profile.tagged){9}else{8}),false,output)};
    var bytes::Buffer result=encoded?;
    if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
        return wire::encode_result(denied(),header.run,false);
    }
    if(!batch){wire::mark_compiled(ref mut result);}
    return .ok(result);
}

fn Result<usize,engine::Error> begin_wide(ref mut engine::Engine owner,sources::Snapshot snapshot,
    ref runs::RunConfig run,usize image_limit){
    var engine::ProjectPreparation prepared=engine::prepare_preview_project(owner,sources::count(ref snapshot),
        sources::snapshot_bytes(ref snapshot))?;
    while(engine::project_preparation_work(ref prepared,ref snapshot).phase!=5){
        discard engine::advance_preview_project(ref mut prepared,ref snapshot)?;
    }
    return engine::lower_prepared_preview_project(owner,ref prepared,snapshot,
        runs::module_name(run),runs::function_name(run),image_limit);
}

fn Result<usize,engine::Error> compile_wide(ref mut engine::Engine owner,sources::Snapshot snapshot,
    ref runs::RunConfig run,usize image_limit){
    let usize job=begin_wide(owner,snapshot,run,image_limit)?;
    while(true){
        let engine::CompileStatus step=switch(engine::step_compile(owner,job)){
            case .ok(v):{v}
            case .err(e):{
                discard engine::cancel_compile(owner,job);
                discard engine::detach_compile(owner,job);
                return .err(e);
            }
        };
        switch(step.state){
            case .Completed:{discard engine::detach_compile(owner,job)?;return .ok(step.program);}
            case .Failed:{discard engine::detach_compile(owner,job)?;return .err(step.failure);}
            case .Cancelled:{discard engine::detach_compile(owner,job)?;return .err(step.failure);}
            case .Preparing:{}case .Prepared:{}case .Lowering:{}case .Lowered:{}case .Proving:{}
        };
    }
    return .err(transport_error());
}

// Row requests share the existing framed broker transport. The parent
// first acknowledges compilation, then accepts one result before supplying
// the next row's owned input. The VM never sees the batch protocol.
fn Result<bytes::Buffer,wire::Error> batch_instances(ref mut engine::Engine owner,usize program,
    ref runs::RunConfig run,wire::Header base,bool output,bool host,u8 profile){
    var bytes::Buffer request=switch(bytes::with_capacity(wire::batch_request_limit())){
        case .ok(v):{v}case .err(_):{return .err(.Allocation);}
    };
    var bytes::Buffer response=switch(bytes::with_capacity(1+wire::batch_payload_limit())){
        case .ok(v):{v}case .err(_):{return .err(.Allocation);}
    };
    if(!bytes::resize_zeroed(ref mut response,1+wire::batch_payload_limit()).is_ok){return .err(.Allocation);}
    var bytes::Buffer result=bytes::empty();
    let u8[4] next=[wire::batch_next(),0,0,0];
    while(true){
        if(!bytes::clear(ref mut request).is_ok || !bytes::append(ref mut request,ref next).is_ok ||
           !bytes::append(ref mut request,bytes::view(ref result)).is_ok){return .err(.Allocation);}
        let ref u8[] raw=bytes::view(ref request);
        var usize count=0;
        let u32 status=unsafe{bc_project_worker_host(raw as ptr u8,raw.len,bytes::view_mut(ref mut response) as ptr mut u8,
            1+wire::batch_payload_limit(),ref mut count as ptr mut usize,18446744073709551615)};
        if(status!=1 || count==0 || count>1+wire::batch_payload_limit()){return .err(.Shape);}
        let ref u8[] row=bytes::view(ref response)[..count];
        if(row[0]==0 && count==1){return wire::batch_finished();}
        if(!((row[0]==1 && count==1 && host) || row[0]==2)){return .err(.Shape);}
        var wire::Header header=base;
        header.has_input=row[0]==2;
        result=if(host){
            let Result<usize,engine::Error> prepared=engine::prepare_project_snapshot_host(owner,program,run,
                header.has_input,row[1..]);
            finish_instance(owner,prepared,output,true,profile)?
        }else{run_instance(owner,program,run,header,row[1..],output,profile)?};
        if(bytes::len(ref result)>wire::batch_request_limit()-4){return .err(.Limit);}
    }
    return .err(.Shape);
}

fn Result<bytes::Buffer,wire::Error> run_instance(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,
    wire::Header header,ref u8[] input,bool output,u8 profile){
    let Result<usize,engine::Error> prepared=engine::prepare_project_snapshot_instance(owner,program,run,header.fuel,header.has_input,input);
    return finish_instance(owner,prepared,output,false,profile);
}

fn Result<bytes::Buffer,wire::Error> finish_instance(ref mut engine::Engine owner,
    Result<usize,engine::Error> prepared,bool output,bool host,u8 profile){
    let usize instance=switch(prepared){
        case .ok(v):{v}case .err(e):{return wire::encode_result(with_profile(engine_failure(e,false),profile),true,output);}
    };
    let wire::Outcome outcome=with_profile(step_instance(owner,instance,host),profile);
    let Result<bytes::Buffer,wire::Error> encoded=if(output && scalar::is_completed(outcome.value)){
        switch(engine::preview_output(owner,instance)){
            case .ok(payload):{wire::encode_output(outcome,payload)}
            case .err(e):{wire::encode_result(engine_failure(e,false),true,output)}
        }
    }else{wire::encode_result(outcome,true,output)};
    var bytes::Buffer result=encoded?;
    if(!engine::destroy_instance(owner,instance).is_ok){return wire::encode_result(denied(),true,false);}
    return .ok(result);
}

fn wire::Outcome step_instance(ref mut engine::Engine owner,usize instance,bool host){
    while(true){
        let engine::Event event=switch(engine::step_instance(owner,instance,4096)){
            case .ok(v):{v}case .err(e):{return engine_failure(e,false);}
        };
        if(event.kind==0 || (!host && event.kind==4)){continue;}
        if(host && event.kind==4){
            let Result<engine::Event,engine::Error> resumed=exchange(owner,instance);
            switch(resumed){
                case .ok(reply):{if(reply.kind==0){continue;}return terminal(reply);}
                case .err(e):{return engine_failure(e,false);}
            };
        }
        return terminal(event);
    }
    return denied();
}

fn wire::Outcome terminal(engine::Event event){
        if(event.kind==3){return success(scalar::failed(errors::absent(errors::cancelled_kind(),0)),8);}
        if(event.kind==1){return success(scalar::completed(event.value),8);}
        if(event.diagnostic.code.kind!=0){return failed(event.diagnostic,8);}
        return denied();
}

fn Result<engine::Event,engine::Error> exchange(ref mut engine::Engine owner,usize instance){
    let engine::HostRequestInfo info=engine::host_request_info(owner,instance)?;
    let usize max=adapters::byte_limit();
    if(info.payload_bytes>max){return .err(transport_error());}
    let usize request_size=4+info.payload_bytes;
    let usize cap=1+if(info.reply_limit<max){info.reply_limit}else{max};
    var bytes::Buffer request=bytes::empty();
    var bytes::Buffer response=bytes::empty();
    if(!bytes::resize_zeroed(ref mut request,request_size).is_ok || !bytes::resize_zeroed(ref mut response,cap).is_ok){
        return .err(engine::Error{.status=6,.diagnostic=diagnostics::absent(errors::absent(0,0))});
    }
    {
        let ref mut u8[] packed=bytes::view_mut(ref mut request);
        le::write_le(info.import_id,packed[..4]);
        let ref u8[] payload=engine::host_request_payload(owner,instance)?;
        var usize i=0;
        while(i<payload.len){packed[4+i]=payload[i];i+=1;}
    }
    discard engine::claim_host_request(owner,instance,ref info)?;
    let ref u8[] packed=bytes::view(ref request);
    var usize length=0;
    let u32 status=unsafe{bc_project_worker_host(packed as ptr u8,packed.len,
        bytes::view_mut(ref mut response) as ptr mut u8,cap,ref mut length as ptr mut usize,info.deadline)};
    if(status==2){return engine::cancel_ready(owner,instance);}
    if(status!=1 || length==0 || length>cap){return .err(transport_error());}
    let ref u8[] reply=bytes::view(ref response);
    return engine::receive_host_reply(owner,instance,info.run,info.request,reply[0],length-1,0,reply[1..length]);
}

fn engine::Error transport_error(){
    return engine::Error{.status=5,.diagnostic=diagnostics::absent(errors::absent(errors::host_failure_kind(),0))};
}

fn wire::Outcome with_profile(wire::Outcome outcome,u8 profile){
    return wire::Outcome{.value=outcome.value,.profile=profile,.span=outcome.span,.compile_failure=outcome.compile_failure};
}
fn wire::Outcome compile_failure(engine::Error error,u8 profile){
    let wire::Outcome outcome=engine_failure(error,true);
    return wire::Outcome{.value=outcome.value,.profile=profile,.span=outcome.span,.compile_failure=true};
}
fn wire::Outcome denied(){return success(scalar::failed(errors::absent(11,0)),0);}
fn wire::Outcome engine_failure(engine::Error error,bool compiling){
    if(error.diagnostic.code.kind!=0){return failed(error.diagnostic,8);}
    let u8 kind=if(error.status==5){11}else if(error.status==6){15}else if(error.status==8){
        if(compiling){4}else{errors::memory_limit_kind()}
    }else{5};
    return success(scalar::failed(errors::absent(kind,0)),8);
}

fn wire::Outcome compute(ref manifest::Project project,sources::Snapshot snapshot,wire::Header header){
    unsafe{bc_project_worker_compile_begin();}
    let entries::Entry entry=switch(binding::select(project,snapshot)){
        case .ok(v):{v}case .err(e):{unsafe{bc_project_worker_compile_end();}return failed(diagnostics::Error{.code=diagnostics::binding(e),.at=e.at},0);}
    };
    let bool tagged=switch(tags::selected_project(ref entry)){
        case .ok(v):{v}case .err(e):{unsafe{bc_project_worker_compile_end();}return failed(e,0);}
    };
    if(tagged){return compute_tagged(ref entry,header);}
    let Result<programs::Program,diagnostics::Error> compiled=programs::compile(entry,images::metadata_charge()+images::byte_limit());
    unsafe{bc_project_worker_compile_end();}
    let programs::Program program=switch(compiled){
        case .ok(v):{v}case .err(e):{return failed(e,0);}
    };
    let u8 profile=programs::profile(ref program);
    if(!header.run){return success(scalar::checked(),profile);}
    return switch(programs::run(ref program,header.fuel)){
        case .ok(v):{success(scalar::completed(v),profile)}case .err(e):{failed(e,profile)}
    };
}

fn wire::Outcome compute_tagged(ref entries::Entry entry,wire::Header header){
    let compiled=tags::compile_project(entry);
    unsafe{bc_project_worker_compile_end();}
    let program=switch(compiled){case .ok(v):{v}case .err(e):{return failed(e,0);}};
    if(!header.run){return success(scalar::checked(),9);}
    return switch(tags::run(ref program,header.fuel)){
        case .ok(v):{success(scalar::completed(v),9)}
        case .err(e):{
            let mapped=if(e.location==0){diagnostics::map_unscoped(modules::snapshot(entries::index(entry)),e)}else{diagnostics::absent(e)};
            failed(mapped,9)
        }
    };
}
fn wire::Outcome success(scalar::Outcome value,u8 profile){
    return wire::Outcome{.value=value,.profile=profile,.span=sources::no_source(),.compile_failure=false};
}

fn wire::Outcome failed(diagnostics::Error error,u8 profile){
    if(error.code.location==errors::instruction_location()){return success(scalar::failed(error.code),profile);}
    if(error.at.source==sources::no_source().source){
        return success(scalar::failed(errors::absent(error.code.kind,0)),profile);
    }
    return wire::Outcome{.value=scalar::failed(errors::make(error.code.kind,error.at.start)),
        .profile=profile,.span=error.at,.compile_failure=false};
}
