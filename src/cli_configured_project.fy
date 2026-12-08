module cli_configured_project;

import anchored_source_loader as anchored;
import cli_project_input as binary;
import cli_local_file as files;
import cli_effective_config as effective;
import cli_run_configuration as configuration;
import errors as errors;
import host_wire as le;
import project_manifest as manifest;
import render as render;
import runtime_clock as clock;
import runtime_engine as engine;
import runtime_input as input;
import runtime_policy as policies;
import runtime_policy_json as json;
import runtime_policy_limits as limits;
import runtime_run_config as runs;
import source_error as diagnostics;
import source_snapshot as sources;
import static_image as images;
import worker_project_wire as wire;
import worker_scalar_result as scalar;
import std::bytes as bytes;
import std::text as text;

pub struct Selection { usize policy_file; usize run_file; usize output_file; bool output_text; }
unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();
unsafe extern C fn u32 bc_linux_project_worker_begin(ptr mut u8 result,usize capacity,ptr mut usize length,
    usize memory,usize cpu,usize transport,usize startup,usize idle,usize shutdown,usize session,usize deadline);
unsafe extern C fn u32 bc_linux_input_worker_finish(ptr u8 data,usize length);

@effects(console,filesystem)
pub fn i32 execute(render::Format format,bool execute_guest,Selection selected,binary::Selection selection,
    ref manifest::Project project,ref mut anchored::Root root,bool effective_config,bool isolated){
    let files::File policy=switch(files::open(selected.policy_file,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return failure(format,execute_guest,e,0);}
    };
    let policies::Policy ceiling=switch(configuration::parse_policy(files::view(ref policy))){
        case .ok(v):{v}case .err(e):{return failure(format,execute_guest,e,0);}
    };
    let runs::RunConfig run=switch(configuration::read_run(selected.run_file,ref ceiling)){
        case .ok(v):{v}case .err(e):{return failure(format,execute_guest,e,0);}
    };
    let limits::WorkerLimits worker=policies::worker_limits(ref ceiling);
    let usize compile_ms=policies::compile_limits(ref ceiling).deadline_ms;
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return failure(format,execute_guest,engine_error(e,false,0),0);}
    };
    let usize program=switch(engine::compile_anchored_project_output(
        ref mut owner,project,root,ref run,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}
        case .err(e):{return project_failure(format,execute_guest,project,root,engine_error(e,true,0),e.diagnostic.at,0);}
    };
    let entry=switch(engine::preview_entry(ref owner,program)){case .ok(v):{v}case .err(e):{return failure(format,execute_guest,engine_error(e,false,0),0);}};
    let u8 profile=if(entry.tagged){9}else{8};
    if(isolated && (entry.tagged || !entry.accepts_input)){
        return failure(format,execute_guest,errors::absent(11,0),profile);
    }
    if(!execute_guest){
        if(!finish_check(ref mut owner,program)){
            return failure(format,false,errors::absent(5,0),profile);
        }
        if(effective_config){return effective::publish(ref run,input_ceiling(runs::run_limits(ref run)));}
        return render::selected_outcome(format,false,false,0,errors::absent(0,0),profile);
    }
    if((selected.output_file!=0 || (isolated && entry.emits)) && !runs::grants(ref run,b"brownie.output.emit")){
        return failure(format,true,errors::absent(19,0),profile);
    }
    let limits::RunLimits bounds=runs::run_limits(ref run);
    let usize limit=input_ceiling(bounds);
    if(unsafe{bc_cli_enable_cancel()}==0){return failure(format,true,errors::absent(5,0),profile);}
    let input::Snapshot payload=switch(binary::read_with_limit(selection,limit,bounds.deadline_ms)){
        case .ok(v):{v}case .err(e):{return failure(format,true,e,profile);}
    };
    if(entry.tagged){
        let usize instance=switch(engine::prepare_policy_value_instance(ref mut owner,program,ref run,binary::specified(selection),input::view(ref payload))){
            case .ok(v):{v}case .err(e):{return project_failure(format,true,project,root,engine_error(e,false,profile),e.diagnostic.at,profile);}
        };
        return complete(format,ref mut owner,program,instance,selected,project,root,profile);
    }
    if(isolated){
        if(!engine::release_program(ref mut owner,program).is_ok || !engine::destroy(ref mut owner).is_ok){
            return failure(format,true,errors::absent(5,0),profile);
        }
        return complete_isolated(format,selected,project,root,entry.emits,bounds.output_bytes,worker,
            compile_ms+bounds.deadline_ms,files::view(ref policy),ref run,payload);
    }
    let usize instance=switch(engine::prepare_granted_instance(ref mut owner,program,ref run,payload)){
        case .ok(v):{v}
        case .err(e):{return project_failure(format,true,project,root,engine_error(e,false,profile),e.diagnostic.at,profile);}
    };
    return complete(format,ref mut owner,program,instance,selected,project,root,profile);
}

pub fn bool finish_check(ref mut engine::Engine owner,usize program){
    return engine::release_program(owner,program).is_ok && engine::destroy(owner).is_ok;
}

fn wire::Outcome isolated_outcome(ref mut engine::Engine owner,usize instance){
    while(true){
        let engine::Event event=switch(engine::step_instance(owner,instance,4096)){
            case .ok(v):{v}
            case .err(e):{return wire::Outcome{.value=scalar::failed(engine_error(e,false,8)),.profile=8,.compile_failure=false,.span=e.diagnostic.at};}
        };
        if(event.kind==0 || event.kind==4){continue;}
        if(event.kind==1){
            return wire::Outcome{.value=scalar::completed(event.value),.profile=8,.compile_failure=false,.span=sources::no_source()};
        }
        let errors::Error problem=if(event.diagnostic.code.kind!=0){event.diagnostic.code}
            else if(event.kind==3){errors::absent(errors::cancelled_kind(),0)}else{errors::absent(5,0)};
        return wire::Outcome{.value=scalar::failed(problem),.profile=8,.compile_failure=false,.span=event.diagnostic.at};
    }
    return wire::Outcome{.value=scalar::failed(errors::absent(5,0)),.profile=8,.compile_failure=false,.span=sources::no_source()};
}

fn Result<bytes::Buffer,wire::Error> isolated_error(engine::Error error,bool compiling,bool output){
    let wire::Outcome outcome=wire::Outcome{.value=scalar::failed(engine_error(error,compiling,8)),.profile=8,.compile_failure=false,.span=error.diagnostic.at};
    return wire::encode_result(outcome,true,output);
}

fn Result<bytes::Buffer,wire::Error> isolated_result(ref manifest::Project project,ref sources::Snapshot snapshot,
    ref u8[] policy,ref runs::RunConfig run,input::Snapshot input,bool output){
    let policies::Policy ceiling=switch(configuration::parse_policy(policy)){
        case .ok(v):{v}case .err(e):{
            return wire::encode_result(wire::Outcome{.value=scalar::failed(e),.profile=8,.compile_failure=false,.span=sources::no_source()},true,output);
        }
    };
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return isolated_error(e,false,output);}
    };
    let sources::Snapshot owned=switch(sources::duplicate(snapshot)){
        case .ok(v):{v}case .err(_):{return isolated_error(engine::Error{.status=6,
            .diagnostic=diagnostics::absent(errors::make(15,0))},true,output);}
    };
    let usize program=switch(engine::compile_project_snapshot_output(
        ref mut owner,project,owned,run,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return isolated_error(e,true,output);}
    };
    let usize instance=switch(engine::prepare_granted_instance(ref mut owner,program,run,input)){
        case .ok(v):{v}case .err(e):{return isolated_error(e,false,output);}
    };
    let wire::Outcome outcome=isolated_outcome(ref mut owner,instance);
    if(output && scalar::is_completed(outcome.value)){
        return switch(engine::preview_output(ref owner,instance)){
            case .ok(payload):{wire::encode_output(outcome,payload)}case .err(e):{isolated_error(e,false,output)}
        };
    }
    return wire::encode_result(outcome,true,output);
}

@effects(console,filesystem)
fn i32 complete_isolated(render::Format format,Selection selected,ref manifest::Project project,ref anchored::Root root,
    bool output,usize output_limit,limits::WorkerLimits worker,usize timeout,ref u8[] policy,
    ref runs::RunConfig run,input::Snapshot input){
    let usize start=clock::now();
    let usize duration=timeout*10000;
    if(start>18446744073709551615-duration){
        return failure(format,true,errors::absent(errors::deadline_kind(),0),8);
    }
    let usize deadline=start+duration;
    let usize count=manifest::count(project);
    let sources::Snapshot snapshot=switch(anchored::copy_collected(root,count,sources::source_limit(),sources::name_limit())){
        case .ok(v):{v}case .err(_):{return failure(format,true,errors::absent(15,0),8);}
    };
    var u8[32] sizes=[0;32];
    var usize i=0;
    while(i<count){
        let sources::Span span=switch(sources::whole(ref snapshot,i)){
            case .ok(v):{v}case .err(_):{return failure(format,true,errors::absent(5,0),8);}
        };
        le::write_le(span.end,ref mut sizes[2*i..2*i+2]);
        i+=1;
    }
    let usize capacity=wire::reply_capacity(output,output_limit);
    var bytes::Buffer reply=bytes::empty();
    if(!bytes::resize_zeroed(ref mut reply,capacity).is_ok){return failure(format,true,errors::absent(15,0),8);}
    var usize length=0;
    let u32 status=unsafe{bc_linux_project_worker_begin(bytes::view_mut(ref mut reply) as ptr mut u8,
        capacity,ref mut length as ptr mut usize,worker.memory_bytes,worker.user_cpu_time_ms,
        worker.transport_bytes,worker.startup_ms,worker.io_idle_ms,worker.shutdown_grace_ms,worker.session_ms,deadline)};
    if(status==1){
        switch(isolated_result(project,ref snapshot,policy,run,input,output)){
            case .ok(encoded):{
                let ref u8[] data=bytes::view(ref encoded);
                discard unsafe{bc_linux_input_worker_finish(data as ptr u8,data.len)};
            }
            case .err(_):{discard unsafe{bc_linux_input_worker_finish(null,0)};}
        };
        return 7;
    }
    if(status!=2){
        let u8 kind=if(status==0){11}else if(status==3){errors::cancelled_kind()}
            else if(status==6){errors::deadline_kind()}else{errors::worker_io_kind()};
        return failure(format,true,errors::absent(kind,0),8);
    }
    if(length==0 || length>capacity){return failure(format,true,errors::absent(errors::worker_io_kind(),0),8);}
    let ref u8[] data=bytes::view(ref reply)[..length];
    let wire::ResultFrame frame=switch(wire::parse_frame(data,true,ref sizes[..2*count],output,output_limit)){
        case .ok(v):{v}case .err(_):{return failure(format,true,errors::absent(errors::worker_io_kind(),0),8);}
    };
    let wire::Outcome outcome=frame.outcome;
    if(outcome.profile!=8){return failure(format,true,errors::absent(errors::worker_io_kind(),0),8);}
    if(unsafe{bc_cli_cancel_requested()}!=0){return failure(format,true,errors::absent(errors::cancelled_kind(),0),8);}
    if(clock::expired(deadline)){return failure(format,true,errors::absent(errors::deadline_kind(),0),8);}
    if(frame.has_output){
        return publish_payload(format,outcome.value.value,data[frame.output_start..],selected.output_file,selected.output_text,8);
    }
    if(scalar::is_completed(outcome.value)){
        return publish_payload(format,outcome.value.value,b"",selected.output_file,selected.output_text,8);
    }
    return render::project_failure(format,true,outcome.value.error,ref snapshot,outcome.span,8);
}

pub fn usize input_ceiling(limits::RunLimits bounds){
    let usize hard=input::hard_limit();
    let usize configured=if(bounds.input_bytes<bounds.memory_bytes){bounds.input_bytes}else{bounds.memory_bytes};
    return if(configured<hard){configured}else{hard};
}

@effects(console,filesystem)
fn i32 complete(render::Format format,ref mut engine::Engine owner,usize program,usize instance,Selection selected,
    ref manifest::Project project,ref anchored::Root root,u8 profile){
    var i64 value=0;
    while(true){
        let Result<engine::Event,engine::Error> action=if(unsafe{bc_cli_cancel_requested()}!=0){
            engine::cancel_ready(owner,instance)
        }else{
            engine::step_instance(owner,instance,4096)
        };
        let engine::Event event=switch(action){
            case .ok(v):{v}
            case .err(e):{return project_failure(format,true,project,root,engine_error(e,false,profile),e.diagnostic.at,profile);}
        };
        if(event.kind==4 || event.kind==0){continue;}
        if(event.kind==3){
            if(!dispose(owner,program,instance)){return failure(format,true,errors::absent(5,0),profile);}
            return failure(format,true,errors::absent(errors::cancelled_kind(),0),profile);
        }
        if(event.kind!=1){
            let diagnostics::Error diagnostic=event.diagnostic;
            let errors::Error problem=if(diagnostic.code.kind==0){errors::absent(5,0)}else{diagnostic.code};
            return project_failure(format,true,project,root,problem,diagnostic.at,profile);
        }
        value=event.value;
        break;
    }
    if(profile==9){
        if(!dispose(owner,program,instance)){return failure(format,true,errors::absent(5,0),profile);}
        return render::selected_outcome(format,true,false,value,errors::absent(0,0),profile);
    }
    let engine::Output output=switch(engine::take_output(owner,instance)){
        case .ok(v):{v}case .err(e):{return failure(format,true,engine_error(e,false,profile),profile);}
    };
    if(!dispose(owner,program,instance)){return failure(format,true,errors::absent(5,0),profile);}
    return publish(format,value,ref output,selected,profile);
}

@effects(console,filesystem)
pub fn i32 publish(render::Format format,i64 value,ref engine::Output output,Selection selected,u8 profile){
    let bool available=engine::output_available(output);
    if(available || selected.output_file!=0){
        let ref u8[] payload=if(available){engine::output_view(output)}else{b""};
        return publish_payload(format,value,payload,selected.output_file,selected.output_text,profile);
    }
    return render::selected_outcome(format,true,false,value,errors::absent(0,0),profile);
}

@effects(console,filesystem)
pub fn i32 publish_payload(render::Format format,i64 value,ref u8[] payload,usize output_file,bool output_text,u8 profile){
    if(output_file!=0){
        if(output_text && !text::validate_utf8(payload).is_ok){
            return failure(format,true,errors::absent(errors::output_encoding_kind(),0),profile);
        }
        if(!files::write_output(output_file,payload)){
            return failure(format,true,errors::absent(errors::output_io_kind(),0),profile);
        }
        return render::selected_outcome(format,true,false,value,errors::absent(0,0),profile);
    }
    return render::published_output_profile(format,value,payload,profile);
}

fn bool dispose(ref mut engine::Engine owner,usize program,usize instance){
    return engine::destroy_instance(owner,instance).is_ok && engine::release_program(owner,program).is_ok &&
        engine::destroy(owner).is_ok;
}

pub fn errors::Error engine_error(engine::Error error,bool compiling,u8 profile){
    if(error.diagnostic.code.kind!=0){return error.diagnostic.code;}
    if(error.status==5){return errors::absent(11,0);}
    if(error.status==6){return errors::absent(15,0);}
    if(compiling && error.status==1){return errors::absent(9,0);}
    if(error.status==8){return errors::absent(if(compiling){4}else{errors::memory_limit_kind()},0);}
    if(profile==0 && error.status==1){return errors::absent(10,0);}
    return errors::absent(5,0);
}

@effects(console)
fn i32 failure(render::Format format,bool run,errors::Error error,u8 profile){
    return render::selected_outcome(format,run,true,0,error,profile);
}

@effects(console)
pub fn i32 project_failure(render::Format format,bool run,ref manifest::Project project,ref anchored::Root root,
    errors::Error error,sources::Span span,u8 profile){
    if(span.source>=manifest::count(project) || error.location!=0){return failure(format,run,error,profile);}
    let sources::Snapshot snapshot=switch(anchored::copy_collected(
        root,manifest::count(project),sources::source_limit(),sources::name_limit())){
        case .ok(v):{v}case .err(_):{return failure(format,run,error,profile);}
    };
    return render::project_failure(format,run,error,ref snapshot,span,profile);
}
