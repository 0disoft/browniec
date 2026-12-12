module worker_project_broker;

import anchored_source_loader as anchored;
import cli_local_file as files;
import cli_host_process as child;
import host_process_adapter as procs;
import cli_project as cli;
import cli_buffer_output as buffers;
import cli_routes as routes;
import cli_project_input as binary;
import cli_configured_project as configured;
import cli_run_configuration as configuration;
import errors as errors;
import fuel as meter;
import host_wire as le;
import host_catalog as catalog;
import cli_host_replies as replies;
import host_memory_adapter as adapters;
import runtime_engine as engine;
import project_manifest as manifest;
import project_source_loader as loader;
import json_tokens as json;
import render as render;
import runtime_input as input;
import runtime_policy as policy;
import runtime_policy_limits as limits;
import runtime_run_config as runs;
import source_snapshot as sources;
import worker_project_wire as wire;
import std::bytes as bytes;
import std::process as process;
import std::vec as vec;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();
@ffi_borrow(request) @ffi_borrow(lengths) @ffi_borrow(configuration) @ffi_borrow(host_limits) @ffi_borrow(imports) @ffi_borrow(host_run) @ffi_borrow(responses) @ffi_borrow(routes) @ffi_borrow(reply) @ffi_borrow(reply_length) @ffi_borrow(starts)
unsafe extern C fn u32 bc_project_broker_invoke(ptr u8 request,usize request_length,u32 run,
    ptr u8 lengths,usize lengths_count,ptr u8 configuration,usize config_size,
    u32 output,usize output_limit,ptr u8 host_limits,ptr void imports,ptr void host_run,ptr void responses,
    ptr void routes,usize route_slots,
    ptr mut u8 reply,usize capacity,ptr mut usize reply_length,ptr mut usize starts);
@ffi_borrow(table) @ffi_retain(route) @ffi_retain(path)
unsafe extern C fn void bc_project_broker_store_route(ptr mut void table,usize id,ptr void route,ptr u8 path,
    usize length,usize capacity);

pub fn usize respond_host(ref catalog::Catalog imports,ref runs::RunConfig run,ref replies::Replies responses,
    ptr u8 request,usize length,ptr mut u8 reply,usize size){
    var usize capacity=size;
    if(request==null || reply==null || length<4 || length-4>adapters::byte_limit() ||
        capacity==0 || capacity-1>adapters::byte_limit()){return 0;}
    let ref u8[] raw=unsafe{byte_slice::from_raw_parts(ref length,request,length)};
    let usize import_id=le::read_u32(raw[..4]);
    let ref u8[] capability=switch(catalog::capability(imports,import_id)){
        case .ok(v):{v}case .err(_):{return 0;}
    };
    if(!runs::declares(run,capability) || !runs::grants(run,capability)){return 0;}
    let ref mut u8[] response=unsafe{byte_slice::from_raw_parts_mut(ref mut capacity,reply,size)};
    return replies::copy_reply(responses,import_id,raw[4..],response);
}

fn bool authorized_import(ref catalog::Catalog imports,ref runs::RunConfig run,usize id){
    return switch(catalog::capability(imports,id)){
        case .ok(name):{runs::declares(run,name) && runs::grants(run,name)}case .err(_):{false}
    };
}
fn u32 process_header(ref procs::Route route,usize run,usize request,ptr u8 data,usize length,ptr mut u8 out){
    if(data==null || out==null || length<4 || length-4>adapters::byte_limit()){return 0;}
    let ref u8[] raw=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize id=le::read_u32(raw[..4]);
    let ref adapters::Route selected=procs::signature(route);
    if(adapters::route_id(selected)!=id){return 0;}
    let u8[64] header=switch(adapters::broker_header(selected,run,request,raw[4..])){
        case .ok(v):{v}case .err(_):{return 0;}
    };
    var usize capacity=64;
    let ref mut u8[] result=unsafe{byte_slice::from_raw_parts_mut(ref mut capacity,out,64)};
    var usize i=0;
    while(i<64){result[i]=header[i];i+=1;}
    return 1;
}

fn usize process_reply_size(ref procs::Route route,usize run,usize request,ptr u8 data,usize length,usize limit){
    if(data==null || length!=64){return 0;}
    let ref u8[] raw=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(adapters::broker_reply_size(procs::signature(route),run,request,raw,limit)){
        case .ok(n):{n+1}case .err(_):{0}
    };
}

fn usize process_reply(ref procs::Route route,usize run,usize request,ptr u8 data,usize length,
    ptr mut u8 out,usize size){
    if(out==null){return process_reply_size(route,run,request,data,length,size);}
    if(data==null || length<64 || length-64>adapters::byte_limit() ||
        size==0 || length-64>=size){return 0;}
    let ref u8[] raw=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let u8 kind=switch(adapters::broker_reply_kind(procs::signature(route),run,request,raw,size-1)){
        case .ok(v):{v}case .err(_):{return 0;}
    };
    var usize capacity=size;
    let ref mut u8[] result=unsafe{byte_slice::from_raw_parts_mut(ref mut capacity,out,size)};
    result[0]=kind;
    var usize i=64;
    while(i<length){result[i-63]=raw[i];i+=1;}
    return length-63;
}

pub struct HostSelection { usize catalog_arg; usize reply_arg; usize[64] adapter_args; usize adapter_count; }

pub struct Selection { render::Format format; bool run; bool wide; usize fuel; usize source_bytes; usize modules; binary::Selection input; usize input_limit; usize input_deadline_ms; bool output; usize output_limit; usize output_file; bool output_text; }

pub resource Reply { wire::Outcome outcome; bytes::Buffer data; usize output_start; bool has_output; bool compile_observed; cleanup {} }
pub fn wire::Outcome outcome(ref Reply reply){return reply.outcome;}
pub fn bool compile_observed(ref Reply reply){return reply.compile_observed;}
pub fn ref u8[] output(ref Reply reply){return bytes::view(ref reply.data)[reply.output_start..];}

fn u32 validate_result(ptr u8 data,usize length,u32 run,ptr u8 bounds,usize count,u32 output,usize output_limit){
    if(data==null || length==0 || length>wire::reply_capacity(output==1,output_limit) || run>1 || output>1 ||
       bounds==null || count==0 || count>32 || count%2!=0){return 0;}
    let ref u8[] payload=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let ref u8[] lengths=unsafe{byte_slice::from_raw_parts(ref count,bounds,count)};
    return if(wire::parse_frame(payload,run==1,lengths,output==1,output_limit).is_ok){1}else{0};
}

@effects(console,filesystem)
pub fn i32 execute(bool configured,bool input_file,bool host,bool external){
    var u8[8] operation=[0;8];
    let usize size=switch(process::arg(2,ref mut operation)){
        case .ok(v):{v}case .err(_):{return failure(false,errors::absent(10,0));}
    };
    let ref u8[] op=ref operation[..size];
    let bool run=bytes::equal(op,b"run");
    if(!run && (input_file || !bytes::equal(op,b"check"))){return failure(false,errors::absent(10,0));}
    if(!configured){return execute_managed(.JsonV2,run,meter::cli_default());}
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(run,errors::absent(10,0));}
    };
    let usize argc=process::arg_count();
    let usize host_args=if(run){if(input_file){9}else{8}}else{7};
    if(external && (!run || argc>200 || (argc-7)%3>1) || (host && !external && argc!=host_args)){
        return failure(run,errors::absent(10,0));
    }
    let binary::Selection input=binary::Selection{.argument=if(input_file){argc-1}else{0},.stdin=false};
    let configured::Selection settings=configured::Selection{.policy_file=4,.run_file=5,.output_file=0,.output_text=false};
    let usize count=if(external){(argc-7)/3}else{0};
    var usize[64] arguments=[0;64];
    var usize i=0;
    while(i<count){arguments[i]=7+3*i;i+=1;}
    let HostSelection routes=HostSelection{.catalog_arg=if(host){6}else{0},
        .reply_arg=if(host && run && !external){7}else{0},.adapter_args=arguments,.adapter_count=count};
    return configured_project(ref path[..length],.JsonV2,run,input,settings,routes,false);
}

@effects(console,filesystem)
pub fn i32 execute_managed(render::Format format,bool run,usize fuel){
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return render::selected_outcome(format,run,true,0,errors::absent(10,0),0);}
    };
    let Selection selection=Selection{.format=format,.run=run,.wide=false,.fuel=if(run){fuel}else{0},
        .source_bytes=sources::source_limit(),.modules=sources::file_limit(),.input=binary::Selection{.argument=0,.stdin=false},.input_limit=0,.input_deadline_ms=0,
        .output=false,.output_limit=0,.output_file=0,.output_text=false};
    return acquire(ref path[..length],selection,b"",b"",b"",b"",b"",b"",.none,.none,.none,null,0);
}

@effects(console,filesystem)
pub fn i32 execute_configured(render::Format format,bool run,configured::Selection settings,binary::Selection input,HostSelection routes,bool wide){
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return render::selected_outcome(format,run,true,0,errors::absent(10,0),0);}
    };
    return configured_project(ref path[..length],format,run,input,settings,routes,wide);
}

@effects(console,filesystem)
fn i32 configured_project(ref u8[] path,render::Format format,bool run,binary::Selection input,
    configured::Selection settings,HostSelection routes,bool wide){
    let files::File policy_file=switch(files::open(settings.policy_file,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,run,true,0,e,0);}
    };
    let ref u8[] policy_bytes=files::view(ref policy_file);
    let policy::Policy ceiling=switch(configuration::parse_policy(policy_bytes)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,run,true,0,e,0);}
    };
    let files::File run_file=switch(files::open(settings.run_file,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,run,true,0,e,0);}
    };
    let ref u8[] run_bytes=files::view(ref run_file);
    let runs::RunConfig request=switch(configuration::parse_run(run_bytes,ref ceiling)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,run,true,0,e,0);}
    };
    let bool host=routes.catalog_arg!=0;
    let Selection selected=switch(selection(format,run,settings,input,ref ceiling,ref request,host,wide)){
        case .ok(v):{v}
        case .err(e):{return render::selected_outcome(format,run,true,0,e,if(e.kind==19){8}else{0});}
    };
    let u8[28] worker=worker_configuration(policy::worker_limits(ref ceiling));
    if(host){return catalog_project(path,selected,ref worker,policy_bytes,run_bytes,request,routes);}
    return acquire(path,selected,runs::module_name(ref request),runs::function_name(ref request),
        ref worker,policy_bytes,run_bytes,b"",.none,.none,.none,null,0);
}

pub fn Result<Selection,errors::Error> selection(render::Format format,bool run,configured::Selection settings,
    binary::Selection input,ref policy::Policy ceiling,ref runs::RunConfig request,bool host,bool wide){
    if(wide && (runs::requires_count(request)!=0 || runs::grants_count(request)!=0)){
        return .err(errors::absent(11,0));
    }
    let bool output=if(host){runs::declares(request,b"brownie.output.emit") && runs::grants(request,b"brownie.output.emit")}
        else{wire::output_granted(request)};
    if(!host && !output && (runs::requires_count(request)!=0 || runs::grants_count(request)!=0)){
        return .err(errors::absent(11,0));
    }
    if(settings.output_file!=0 && !output){
        return .err(errors::absent(19,0));
    }
    let limits::CompileLimits compile=policy::compile_limits(ceiling);
    let limits::RunLimits runtime=runs::run_limits(request);
    let usize fuel=if(runtime.fuel<meter::cli_limit()){runtime.fuel}else{meter::cli_limit()};
    let usize source_ceiling=if(wide){sources::wide_limit()}else{sources::source_limit()};
    let usize source=if(compile.source_bytes<source_ceiling){compile.source_bytes}else{source_ceiling};
    let usize count=if(compile.modules<sources::file_limit()){compile.modules}else{sources::file_limit()};
    let usize input_limit=if(runtime.input_bytes<runtime.memory_bytes){runtime.input_bytes}else{runtime.memory_bytes};
    if(host && run && runtime.fuel!=fuel){return .err(errors::absent(11,0));}
    return .ok(Selection{.format=format,.run=run,.wide=wide,.fuel=if(run){fuel}else{0},.source_bytes=source,.modules=count,
        .input=input,.input_limit=input_limit,.input_deadline_ms=runtime.deadline_ms,.output=output,.output_limit=if(run && output){runtime.output_bytes}else{0},
        .output_file=settings.output_file,.output_text=settings.output_text});
}

@effects(console,filesystem)
fn i32 process_project(ref u8[] path,Selection selected,ref u8[] worker,ref u8[] policy_bytes,
    ref u8[] run_bytes,ref u8[] raw,ref runs::RunConfig run,ref catalog::Catalog imports,u32[8] digest,HostSelection routes){
    let usize count=routes.adapter_count;
    var vec::Vec<procs::Route> registered=vec::empty<procs::Route>();
    let usize slots=switch(vec::reserve<procs::Route>(ref mut registered,count)){
        case .ok(v):{v}case .err(_):{return selected_failure(selected,errors::absent(15,0));}
    };
    var bool[64] used=[false;64];
    var usize i=0;
    while(i<count){
        let procs::Route route=switch(child::read(routes.adapter_args[i],imports,digest)){
            case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
        };
        let usize id=adapters::route_id(procs::signature(ref route));
        if(id>=64 || used[id] || !authorized_import(imports,run,id)){
            return selected_failure(selected,errors::absent(11,0));
        }
        used[id]=true;
        if(!vec::push<procs::Route>(ref mut registered,route).is_ok){return selected_failure(selected,errors::absent(15,0));}
        i+=1;
    }
    // Four native words per catalog ID. Route and path borrows stay live through invoke.
    var usize[256] bindings=[0;256];
    i=0;
    while(i<count){
        let ref procs::Route route=vec::at<procs::Route>(ref registered,i);
        let usize id=adapters::route_id(procs::signature(route));
        let ref u8[] executable=procs::executable(route);
        unsafe{bc_project_broker_store_route(ref mut bindings as ptr mut void,id,
            route as ptr void,executable as ptr u8,executable.len,procs::executable_capacity(route))};
        i+=1;
    }
    return acquire(path,selected,runs::module_name(run),runs::function_name(run),worker,
        policy_bytes,run_bytes,raw,.some(run),.none,.none,unsafe{ref bindings as ptr void},slots);
}

@effects(console,filesystem)
fn i32 catalog_project(ref u8[] path,Selection selected,ref u8[] worker,ref u8[] policy_bytes,
    ref u8[] run_bytes,runs::RunConfig run,HostSelection routes){
    let files::File file=switch(files::open(routes.catalog_arg,catalog::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    let ref u8[] raw=files::view(ref file);
    let catalog::Catalog imports=switch(catalog::parse(raw)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,configuration::catalog_failure(e));}
    };
    if(!selected.run){
        return acquire(path,selected,runs::module_name(ref run),runs::function_name(ref run),
            worker,policy_bytes,run_bytes,raw,.some(ref run),.none,.none,null,0);
    }
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,configuration::catalog_failure(e));}
    };
    if(routes.adapter_count!=0){
        return process_project(path,selected,worker,policy_bytes,run_bytes,raw,ref run,ref imports,digest,routes);
    }
    let replies::Replies responses=switch(replies::read(routes.reply_arg,ref imports,digest)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    return acquire(path,selected,runs::module_name(ref run),runs::function_name(ref run),
        worker,policy_bytes,run_bytes,raw,.some(ref run),.some(ref imports),.some(ref responses),null,0);
}

pub fn u8[28] worker_configuration(limits::WorkerLimits worker){
    var u8[28] packed=[0;28];
    le::write_le(worker.memory_bytes,ref mut packed[0..4]);
    le::write_le(worker.user_cpu_time_ms,ref mut packed[4..8]);
    le::write_le(worker.startup_ms,ref mut packed[8..12]);
    le::write_le(worker.io_idle_ms,ref mut packed[12..16]);
    le::write_le(worker.shutdown_grace_ms,ref mut packed[16..20]);
    le::write_le(worker.session_ms,ref mut packed[20..24]);
    le::write_le(worker.transport_bytes,ref mut packed[24..28]);
    return packed;
}

@effects(console,filesystem)
fn i32 acquire(ref u8[] path,Selection selected,ref u8[] module_name,ref u8[] function_name,ref u8[] worker,
    ref u8[] policy_bytes,ref u8[] run_bytes,ref u8[] imports,Option<ref runs::RunConfig> host,
    Option<ref catalog::Catalog> binding,Option<ref replies::Replies> responses,ptr void bindings,usize route_slots){
    let bool run=selected.run;
    var bytes::Buffer data=bytes::empty();
    var anchored::Root root=switch(cli::open_manifest(path,ref mut data)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    let ref u8[] raw=bytes::view(ref data);
    let manifest::Project project=switch(cli::parse_manifest(ref root,raw)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    let sources::Snapshot snapshot=switch(prepare_route(ref project,ref mut root,selected,module_name,function_name,worker.len!=0,host)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    let ref u8[] project_bytes=raw[..anchored::manifest_bytes(ref root)];
    if(!selected.input.stdin && selected.input.argument==0){
        return invoke(project_bytes,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,imports,host,binding,responses,bindings,route_slots,b"");
    }
    let usize limit=if(selected.input_limit<input::hard_limit()){selected.input_limit}else{input::hard_limit()};
    let files::File file=switch(if(selected.input.stdin){
        files::open_stdin(limit,render::input_limit_kind(),selected.input_deadline_ms)
    }else{
        files::open(selected.input.argument,limit,render::input_limit_kind())
    }){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    return invoke(project_bytes,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,imports,host,binding,responses,bindings,route_slots,files::view(ref file));
}

fn Result<usize,errors::Error> authorize_project(ref manifest::Project project,
    Selection selected,ref u8[] module_name,ref u8[] function_name,bool configured,Option<ref runs::RunConfig> host){
    let bool authorized=switch(host){
        case .some(route):{engine::project_host_authority(project,route)}
        case .none:{wire::project_authorized(project,selected.output)}
    };
    if(!authorized || (configured &&
       (!bytes::equal(manifest::entry_module(project),module_name) ||
        !bytes::equal(manifest::entry_function(project),function_name)))){
        return .err(errors::absent(11,0));
    }
    if(manifest::count(project)>selected.modules){return .err(errors::absent(4,0));}
    return .ok(0);
}

@effects(filesystem)
pub fn Result<sources::Snapshot,errors::Error> prepare(ref manifest::Project project,ref mut anchored::Root root,
    Selection selected,ref u8[] module_name,ref u8[] function_name,bool configured,Option<ref runs::RunConfig> host){
    discard authorize_project(project,selected,module_name,function_name,configured,host)?;
    return switch(loader::load_from(project,root,selected.source_bytes)){
        case .ok(v):{.ok(v)}case .err(e):{.err(errors::absent(cli::acquisition_kind(e),0))}
    };
}

@effects(filesystem)
fn Result<sources::Snapshot,errors::Error> prepare_route(ref manifest::Project project,ref mut anchored::Root root,
    Selection selected,ref u8[] module_name,ref u8[] function_name,bool configured,Option<ref runs::RunConfig> host){
    if(!selected.wide){return prepare(project,root,selected,module_name,function_name,configured,host);}
    discard authorize_project(project,selected,module_name,function_name,configured,host)?;
    return switch(loader::load_wide(project,root,selected.source_bytes,sources::source_limit(),0)){
        case .ok(v):{.ok(v)}case .err(e):{.err(errors::absent(cli::acquisition_kind(e),0))}
    };
}

@effects(console,filesystem)
fn i32 invoke(ref u8[] manifest_bytes,ref manifest::Project project,ref sources::Snapshot snapshot,
    Selection selected,ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,
    ref u8[] imports,Option<ref runs::RunConfig> host_run,Option<ref catalog::Catalog> binding,
    Option<ref replies::Replies> responses,ptr void bindings,usize route_slots,ref u8[] payload){
    let Reply reply=switch(invoke_worker(manifest_bytes,project,snapshot,selected,worker,policy_bytes,run_bytes,
        imports,host_run,binding,responses,bindings,route_slots,selected.input.stdin || selected.input.argument!=0,payload)){
        case .ok(v):{v}case .err(e):{return selected_failure(selected,e);}
    };
    let wire::Outcome outcome=reply.outcome;
    if(reply.has_output){
        return configured::publish_payload(selected.format,outcome.value.value,output(ref reply),
            selected.output_file,selected.output_text,outcome.profile);
    }
    return switch(outcome.value.status){
        case .Checked:{render::selected_outcome(selected.format,false,false,0,errors::absent(0,0),outcome.profile)}
        case .Completed:{render::selected_outcome(selected.format,true,false,outcome.value.value,errors::absent(0,0),outcome.profile)}
        case .Failed:{render::project_failure(selected.format,selected.run,outcome.value.error,snapshot,outcome.span,outcome.profile)}
    };
}

pub fn Result<Reply,errors::Error> invoke_case(ref mut bytes::Buffer frame,ref mut wire::BatchLayout batch,ref u8[] raw,
    ref manifest::Project project,ref sources::Snapshot snapshot,Selection selected,ref u8[] worker,
    ref u8[] policy_bytes,ref u8[] run_bytes,ref u8[] imports,ref runs::RunConfig run,
    Option<ref catalog::Catalog> binding,Option<ref replies::Replies> responses,bool has_input,ref u8[] payload,ref mut usize starts){
    switch(wire::pack_case(frame,batch,raw,project,snapshot,selected.fuel,policy_bytes,run_bytes,imports,has_input,payload)){
        case .ok(_):{}
        case .err(e):{return .err(pack_failure(e));}
    };
    return invoke_packed(bytes::view(frame),wire::batch_lengths(batch),selected,worker,
        if(imports.len==0){.none}else{.some(run)},binding,responses,null,0,unsafe{starts as ptr mut usize},false);
}

@effects(console,filesystem)
pub fn i32 execute_buffer(render::Format format,usize fuel,binary::Selection selection,usize limit,usize compile_fuel){
    let u8 profile=render::buffer_output_profile();
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return render::selected_outcome(format,true,true,0,errors::absent(10,0),profile);}
    };
    let routes::SourceLimits bounds=routes::project_limits(.BufferProject);
    var bytes::Buffer raw=bytes::empty();
    let cli::ProjectInput project=switch(cli::acquire_raw(ref path[..size],bounds.files,false,ref mut raw)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,true,true,0,e,profile);}
    };
    let Selection selected=Selection{.format=format,.run=true,.wide=false,.fuel=fuel,
        .source_bytes=bounds.bytes,.modules=bounds.files,.input=selection,.input_limit=buffers::byte_limit(),
        .input_deadline_ms=30000,.output=true,.output_limit=limit,.output_file=0,.output_text=false};
    let Reply reply=switch(invoke_buffer(bytes::view(ref raw),ref project,selected,compile_fuel)){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,true,true,0,e,profile);}
    };
    let wire::Outcome result=outcome(ref reply);
    if(!reply.has_output){
        return render::project_failure(format,true,result.value.error,cli::snapshot(ref project),result.span,profile);
    }
    if(unsafe{bc_cli_cancel_requested()}!=0){
        return render::selected_outcome(format,true,true,0,errors::absent(errors::cancelled_kind(),0),profile);
    }
    return render::published_output_profile(format,0,output(ref reply),profile);
}

@effects(filesystem)
fn Result<Reply,errors::Error> invoke_buffer(ref u8[] raw,ref cli::ProjectInput project,Selection selected,usize compile_fuel){
    if(unsafe{bc_cli_enable_cancel()}==0){return .err(errors::absent(5,0));}
    let input::Snapshot payload=binary::read_with_limit(selected.input,selected.input_limit,selected.input_deadline_ms)?;
    let ref sources::Snapshot snapshot=cli::snapshot(project);
    var u8[8] lengths=[0;8];
    let usize count=2*sources::count(snapshot);
    let bytes::Buffer frame=switch(wire::pack_buffer(raw,cli::metadata(project),snapshot,selected.fuel,
        compile_fuel,selected.output_limit,input::view(ref payload),ref mut lengths[..count])){
        case .ok(v):{v}case .err(e):{return .err(pack_failure(e));}
    };
    let u8[28] worker=worker_configuration(limits::WorkerLimits{.memory_bytes=268435456,.user_cpu_time_ms=5000,
        .max_processes=1,.transport_bytes=262144,.startup_ms=1000,.io_idle_ms=5000,.shutdown_grace_ms=500,.session_ms=5000});
    return invoke_packed(bytes::view(ref frame),ref lengths[..count],selected,ref worker,.none,.none,.none,null,0,null,true);
}

fn errors::Error pack_failure(wire::Error error){
    return errors::absent(switch(error){case .Shape:{11}case .Limit:{4}case .Allocation:{15}},0);
}

fn Result<Reply,errors::Error> invoke_worker(ref u8[] manifest_bytes,ref manifest::Project project,ref sources::Snapshot snapshot,
    Selection selected,ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,
    ref u8[] imports,Option<ref runs::RunConfig> host_run,Option<ref catalog::Catalog> binding,
    Option<ref replies::Replies> responses,ptr void bindings,usize route_slots,bool has_input,ref u8[] payload){
    let bool run=selected.run;
    var u8[32] limits=[0;32];
    let usize limit_bytes=2*sources::count(snapshot);
    let bytes::Buffer request=switch(if(selected.wide){wire::pack_wide(manifest_bytes,project,snapshot,
        selected.fuel,policy_bytes,run_bytes,payload,ref mut limits[..limit_bytes])}
        else{wire::pack(manifest_bytes,project,snapshot,run,selected.fuel,policy_bytes,run_bytes,
            imports,has_input,payload,ref mut limits[..limit_bytes])}){
        case .ok(v):{v}
        case .err(e):{return .err(pack_failure(e));}
    };
    return invoke_packed(bytes::view(ref request),ref limits[..limit_bytes],
        selected,worker,host_run,binding,responses,bindings,route_slots,null,false);
}

fn Result<Reply,errors::Error> invoke_packed(ref u8[] input,ref u8[] bounds,Selection selected,ref u8[] worker,
    Option<ref runs::RunConfig> host_run,Option<ref catalog::Catalog> binding,Option<ref replies::Replies> responses,
    ptr void bindings,usize route_slots,ptr mut usize starts,bool buffer){
    let bool run=selected.run;
    let bool output=run && selected.output;
    let usize capacity=wire::reply_capacity(output,selected.output_limit);
    var bytes::Buffer reply=switch(bytes::with_capacity(capacity)){
        case .ok(v):{v}case .err(_):{return .err(errors::absent(15,0));}
    };
    if(!bytes::resize_zeroed(ref mut reply,capacity).is_ok){return .err(errors::absent(15,0));}
    var usize length=0;
    var u8[20] host=[0;20];
    var usize parent_heap=0;
    var ptr void run_ref=null;
    switch(host_run){
        case .some(route):{
            let limits::RunLimits limits=runs::run_limits(route);
            let usize cap=adapters::byte_limit();
            le::write_le(limits.host_calls,ref mut host[..4]);
            le::write_le(4+if(limits.host_request_bytes<cap){limits.host_request_bytes}else{cap},ref mut host[4..8]);
            le::write_le(1+if(limits.host_response_bytes<cap){limits.host_response_bytes}else{cap},ref mut host[8..12]);
            if(bindings!=null){le::write_le(limits.deadline_ms,ref mut host[16..20]);}
            parent_heap=runs::heap_bytes(route);
            run_ref=unsafe{route as ptr void};
        }
        case .none:{}
    };
    let ptr void catalog_ref=switch(binding){
        case .some(v):{parent_heap+=catalog::heap_bytes(v);unsafe{v as ptr void}}
        case .none:{null}
    };
    let ptr void reply_ref=switch(responses){
        case .some(v):{
            le::write_le(parent_heap+replies::wire_capacity(v),ref mut host[12..16]);
            le::write_le(replies::row_capacity(v),ref mut host[16..20]);
            unsafe{v as ptr void}
        }
        case .none:{null}
    };
    let u32 status=unsafe{bc_project_broker_invoke(input as ptr u8,input.len,if(run){1}else{0},
        bounds as ptr u8,bounds.len,worker as ptr u8,worker.len,
        if(output){1}else{0},selected.output_limit,ref host[..] as ptr u8,catalog_ref,
        if(catalog_ref==null){null}else{run_ref},reply_ref,bindings,route_slots,
        bytes::view_mut(ref mut reply) as ptr mut u8,capacity,ref mut length as ptr mut usize,starts)};
    if(status!=1 || length==0 || length>capacity){
        let u8 kind=if(status==2){errors::deadline_kind()}else if(status==3){errors::cancelled_kind()}else{11};
        return .err(errors::absent(kind,0));
    }
    let wire::ResultFrame frame=switch(wire::parse_reply(bytes::view(ref reply)[..length],run,bounds,output,selected.output_limit,buffer)){
        case .ok(v):{v}case .err(_):{return .err(errors::absent(11,0));}
    };
    if(!bytes::resize_zeroed(ref mut reply,length).is_ok){return .err(errors::absent(15,0));}
    return .ok(Reply{.outcome=frame.outcome,.data=reply,.output_start=frame.output_start,.has_output=frame.has_output,.compile_observed=frame.compile_observed});
}

@effects(console)
fn i32 selected_failure(Selection selected,errors::Error error){
    return render::selected_outcome(selected.format,selected.run,true,0,error,0);
}

@effects(console)
fn i32 failure(bool run,errors::Error error){
    return render::selected_outcome(.JsonV2,run,true,0,error,0);
}
