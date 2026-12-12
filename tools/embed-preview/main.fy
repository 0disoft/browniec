module main;

import abi_bootstrap as abi;
import module_entry as entries;
import module_index as modules;
import runtime_engine as engine;
import verifier as verifier;
import value_program as value_programs;
import standalone_tags as tags;
import source_snapshot as sources;
import source_error as diagnostics;
import errors as errors;
import static_image as images;
import fuel as fuel;
import runtime_policy as policies;
import host_catalog as catalog;
import host_program as host_program;
import runtime_run_config as runs;
import std::vec as vec;
import host_exchange as host;
import staged_compile_profile as staged_profile;
import compiler as compiler;
import ir as ir;
import function_scan_work as function_scan;
import module_source_work as module_source;
import value_ir as value_ir;
import std::bytes as bytes;

unsafe extern C fn void bc_embed_host_binding(u32 id);
unsafe extern C fn void bc_embed_binding(u32 id);
@ffi_borrow(Result)
unsafe extern C fn ptr u8 bc_embed_witness_source();
@ffi_borrow(rows) @ffi_borrow(Result)
unsafe extern C fn ptr u8 bc_embed_source_data(ptr void rows,usize row,u32 module_name);
@ffi_borrow(rows)
unsafe extern C fn usize bc_embed_source_size(ptr void rows,usize row,u32 module_name);

fn engine::Error failed(u32 status){
    return engine::Error{.status=status,.diagnostic=diagnostics::absent(errors::absent(0,0))};
}

fn engine::Error binding_failure(modules::Error error){
    let errors::Error code=diagnostics::binding(error);
    return engine::Error{.status=if(code.kind==15){6}else if(code.kind==4){8}else{4},
        .diagnostic=diagnostics::Error{.code=code,.at=error.at}};
}

fn Result<engine::Engine,engine::Error> create(){
    return engine::create(engine::Limits{.programs=8,.instances=16,.fuel=fuel::cli_limit()});
}

fn Result<engine::Engine,engine::Error> create_configured(ptr u8 data,usize length,usize extra_control){
    let usize lifetime=length;
    let ref u8[] source=unsafe{byte_slice::from_raw_parts(ref lifetime,data,length)};
    let policies::Policy policy=switch(policies::parse(source)){
        case .ok(v):{v}
        case .err(e):{
            return .err(failed(switch(e.kind){
                case .Allocation:{6}case .Limit:{8}
                case .Json:{5}case .Unknown:{5}case .Duplicate:{5}case .Missing:{5}
                case .Value:{5}case .Relation:{5}case .Authority:{5}case .Bounds:{5}
            }));
        }
    };
    return engine::create_with_policy_control(policy,extra_control);
}

fn Result<usize,engine::Error> add_source(ref mut sources::Builder builder,ptr void rows,usize row){
    let usize length=unsafe{bc_embed_source_size(rows,row,0)};
    let usize name_length=unsafe{bc_embed_source_size(rows,row,1)};
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,bc_embed_source_data(rows,row,0),length)};
    let ref u8[] name=unsafe{byte_slice::from_raw_parts(ref name_length,bc_embed_source_data(rows,row,1),name_length)};
    return switch(sources::add(builder,name,data)){
        case .ok(v):{.ok(v)}
        case .err(reason):{
            let sources::Span at=sources::Span{.source=row,.start=0,.end=0};
            .err(switch(reason){
                case .Limit:{failed(8)}
                case .Duplicate:{binding_failure(modules::Error{.kind=.Duplicate,.at=at})}
                case .Utf8:{binding_failure(modules::Error{.kind=.Lexical,.at=at})}
                case .Name:{failed(1)}
                case .State:{failed(7)}
                case .Bounds:{failed(7)}
            })
        }
    };
}

fn Result<sources::Snapshot,engine::Error> source_snapshot(ref engine::Engine owner,ptr void rows,usize count){
    if(count>engine::source_module_limit(owner)){return .err(failed(8));}
    var sources::Builder builder=switch(sources::builder(engine::source_byte_limit(owner),sources::name_limit())){
        case .ok(v):{v}case .err(_):{return .err(failed(7));}
    };
    var usize row=0;
    while(row<count){discard add_source(ref mut builder,rows,row)?;row+=1;}
    return switch(sources::freeze(ref builder)){
        case .ok(v):{.ok(v)}case .err(_):{.err(failed(7))}
    };
}

struct Compiled { usize program; bool accepts_input; bool emits; }
fn Result<Compiled,engine::Error> compile(ref mut engine::Engine owner,ptr void rows,usize count,bool configured,
    ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    let sources::Snapshot snapshot=source_snapshot(owner,rows,count)?;
    let usize image_limit=images::metadata_charge()+images::byte_limit();
    let usize program=if(configured){
        engine::compile_preview_output(owner,snapshot,module_name,function_name,image_limit)?
    }else{
        let modules::Index index=switch(modules::build(snapshot)){
            case .ok(v):{v}case .err(e):{return .err(binding_failure(e));}
        };
        switch(modules::match_source_names(ref index)){
            case .ok(_):{}case .err(e):{return .err(binding_failure(e));}
        };
        let entries::Entry selected=switch(entries::select_i32(index,module_name,function_name)){
            case .ok(v):{v}case .err(e):{return .err(binding_failure(e));}
        };
        let bool tagged=switch(tags::selected_project(ref selected)){
            case .ok(v):{v}case .err(e):{return .err(engine::Error{.status=4,.diagnostic=e});}
        };
        if(tagged){
            let proved=switch(tags::compile_project(ref selected)){
                case .ok(v):{v}case .err(e):{return .err(engine::Error{.status=if(e.code.kind==15){6}else{4},.diagnostic=e});}
            };
            let usize id=engine::retain_values(owner,proved)?;
            return .ok(Compiled{.program=id,.accepts_input=false,.emits=false});
        }
        engine::compile_output(owner,selected,image_limit)?
    };
    let engine::PreviewEntry profile=switch(engine::preview_entry(owner,program)){
        case .ok(v):{v}
        case .err(e):{let usize released=engine::release_program(owner,program)?;return .err(e);}
    };
    if(!configured && profile.emits){
        let usize released=engine::release_program(owner,program)?;
        return .err(failed(5));
    }
    return .ok(Compiled{.program=program,.accepts_input=profile.accepts_input,.emits=profile.emits});
}

fn Result<usize,engine::Error> instance(ref mut engine::Engine owner,usize program,usize fuel){
    let bool typed=engine::has_value_program(owner,program)?;
    let usize run=if(typed){engine::create_instance(owner,program,fuel)?}else{engine::create_output_instance(owner,program,fuel,0,false)?};
    let prepared=if(typed){engine::prepare_value_instance(owner,run,1048576)}else{engine::prepare_instance(owner,run)};
    return switch(prepared){
        case .ok(_):{.ok(run)}
        case .err(e):{
            let usize removed=engine::destroy_instance(owner,run)?;
            .err(e)
        }
    };
}

fn Result<engine::Event,engine::Error> step(ref mut engine::Engine owner,usize run,usize quantum){
    return switch(engine::step_instance(owner,run,quantum)){
        case .ok(v):{.ok(v)}
        case .err(e):{if(e.status==11 || e.status==14){engine::observe(owner,run)}else{.err(e)}}
    };
}

fn Result<engine::ScalarPreparation,engine::Error> instance_configured(ref mut engine::Engine owner,usize program,
    ptr u8 bytes,usize size,ptr u8 data,usize length,bool catalog_backed,
    ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let usize lifetime=length;
    let ref u8[] configuration=unsafe{byte_slice::from_raw_parts(ref lifetime,data,length)};
    let usize input_lifetime=size;
    let ref u8[] input=if(size==0){b""}else{unsafe{byte_slice::from_raw_parts(ref input_lifetime,bytes,size)}};
    if(catalog_backed){return engine::prepare_host_preview(owner,program,input,configuration);}
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    return engine::prepare_scalar_preview(owner,program,input,configuration,module_name,function_name);
}

struct OutputSlice { ptr u8 data; usize length; }
fn Result<OutputSlice,engine::Error> output_slice(ref engine::Engine owner,usize instance){
    let ref u8[] data=engine::preview_output(owner,instance)?;
    return .ok(OutputSlice{.data=if(data.len==0){null}else{unsafe{data as ptr u8}},.length=data.len});
}

fn Result<catalog::Catalog,engine::Error> parse_host_catalog(ptr u8 catalog_data,usize catalog_size){
    let usize catalog_lifetime=catalog_size;
    let ref u8[] json=unsafe{byte_slice::from_raw_parts(ref catalog_lifetime,catalog_data,catalog_size)};
    return switch(catalog::parse(json)){
        case .ok(v):{.ok(v)}case .err(e):{
            return .err(failed(switch(e.kind){
                case .Allocation:{6}case .Limit:{8}
                case .Json:{5}case .Unknown:{5}case .Duplicate:{5}case .Missing:{5}
                case .Value:{5}case .Order:{5}case .Bounds:{5}
            }));
        }
    };
}

fn Result<engine::HostProjectAdmission,engine::Error> plan_host_session(ref engine::Engine owner,
    ref sources::Snapshot snapshot,ref catalog::Catalog imports,ptr u8 data,usize length,
    ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let ref u8[] config=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    let engine::HostProjectAdmission admitted=engine::plan_host_project_compile(owner,snapshot,imports,config)?;
    let ref runs::RunConfig run=engine::host_project_run(ref admitted);
    if(!bytes::equal(runs::module_name(run),module_name) || !bytes::equal(runs::function_name(run),function_name)){
        return .err(failed(5));
    }
    return .ok(admitted);
}

fn void drop_host_catalog(catalog::Catalog owned){}
fn void drop_host_admission(engine::HostProjectAdmission owned){}
fn void drop_host_index(modules::Index owned){}
fn void drop_host_image(vec::Vec<ir::Program> owned){}
fn void drop_host_verified(host_program::Program owned){}

fn Result<usize,engine::Error> witness_host_session(ref mut engine::Engine owner,ptr u8 source){
    let sources::Snapshot snapshot=staged_project_snapshot(owner,null,0,0)?;
    unsafe{bc_embed_host_binding(15)};discard engine::host_project_step_fuel();
    unsafe{bc_embed_host_binding(16)};discard engine::host_project_file_limit();
    unsafe{bc_embed_host_binding(17)};discard engine::host_project_member_bytes();
    unsafe{bc_embed_host_binding(18)};discard engine::host_project_json_bytes();
    unsafe{bc_embed_host_binding(1)};
    let catalog::Catalog imports=parse_host_catalog(source,1)?;
    if(source==null){unsafe{bc_embed_host_binding(10)};drop_host_catalog(imports);return .ok(0);}
    unsafe{bc_embed_host_binding(2)};
    let engine::HostProjectAdmission admitted=plan_host_session(owner,ref snapshot,ref imports,
        source,1,source,1,source,1)?;
    if(source==null){unsafe{bc_embed_host_binding(11)};drop_host_admission(admitted);return .ok(0);}
    var engine::HostProjectCompile work=engine::host_project_work(ref admitted);
    let ref runs::RunConfig run=engine::host_project_run(ref admitted);
    unsafe{bc_embed_host_binding(3)};
    discard engine::advance_host_project_index(ref mut work,ref snapshot)?;
    unsafe{bc_embed_host_binding(4)};
    let modules::Index index=engine::bind_host_project(ref mut work,snapshot,run)?;
    if(source==null){unsafe{bc_embed_host_binding(12)};drop_host_index(index);return .ok(0);}
    unsafe{bc_embed_host_binding(19)};
    var compiler::HostProjectLowering lowering=engine::host_project_lowering(ref work);
    unsafe{bc_embed_host_binding(5)};
    var vec::Vec<ir::Program> image=engine::host_project_image()?;
    if(source==null){unsafe{bc_embed_host_binding(13)};drop_host_image(image);return .ok(0);}
    unsafe{bc_embed_host_binding(6)};
    discard engine::advance_host_project_lower(ref mut work,ref index,ref imports,ref mut image,ref mut lowering)?;
    unsafe{bc_embed_host_binding(7)};
    let host_program::Program verified=engine::verify_host_project(owner,ref mut work,image,imports,run)?;
    if(source==null){unsafe{bc_embed_host_binding(14)};drop_host_verified(verified);return .ok(0);}
    unsafe{bc_embed_host_binding(9)};
    discard engine::host_project_fuel(ref work);
    unsafe{bc_embed_host_binding(8)};
    return engine::publish_host_project(owner,ref mut work,verified);
}

fn Result<usize,engine::Error> compile_host(ref mut engine::Engine owner,ptr void rows,usize count,
    ptr u8 catalog_data,usize catalog_size,
    ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    let catalog::Catalog imports=parse_host_catalog(catalog_data,catalog_size)?;
    let sources::Snapshot snapshot=source_snapshot(owner,rows,count)?;
    return engine::compile_preview_host(owner,snapshot,imports,module_name,function_name);
}

fn Result<OutputSlice,engine::Error> host_capability(ref engine::Engine owner,usize program,usize index){
    let ref u8[] name=engine::preview_host_capability(owner,program,index)?;
    return .ok(OutputSlice{.data=unsafe{name as ptr u8},.length=name.len});
}
struct RequestView { usize request; usize import_id; ptr u8 data; usize length; }
fn Result<RequestView,engine::Error> host_request(ref engine::Engine owner,usize instance){
    let ref host::Exchange exchange=engine::preview_host_exchange(owner,instance)?;
    let host::Observation state=host::observe(exchange);
    let ref u8[] payload=switch(host::request_bytes(exchange)){
        case .ok(v):{v}case .err(_):{return .err(failed(7));}
    };
    return .ok(RequestView{.request=state.request,.import_id=state.import_id,
        .data=unsafe{payload as ptr u8},.length=payload.len});
}
fn Result<engine::Event,engine::Error> host_reply(ref mut engine::Engine owner,usize instance,usize request,
    u8 kind,ptr u8 data,usize length,usize total,usize offset){
    let usize lifetime=length;
    let ref u8[] chunk=if(length==0){b""}else{unsafe{byte_slice::from_raw_parts(ref lifetime,data,length)}};
    return engine::receive_host_reply(owner,instance,instance,request,kind,total,offset,chunk);
}

fn Result<usize,engine::Error> begin_staged(ref mut engine::Engine owner,ptr void source){
    let sources::Snapshot snapshot=source_snapshot(owner,source,1)?;
    return engine::begin_preview_staged(owner,snapshot,images::metadata_charge()+images::byte_limit());
}

fn Result<sources::Snapshot,engine::Error> staged_project_snapshot(ref engine::Engine owner,ptr void rows,usize count,usize total){
    if(count>engine::source_module_limit(owner)){return .err(failed(8));}
    var sources::Builder builder=switch(sources::wide_builder(sources::name_limit())){
        case .ok(v):{v}case .err(_):{return .err(failed(7));}
    };
    var bytes::Buffer payload=switch(bytes::with_capacity(total)){
        case .ok(v):{v}case .err(_):{return .err(failed(6));}
    };
    var usize row=0;
    while(row<count){
        let usize length=unsafe{bc_embed_source_size(rows,row,0)};
        let usize name_length=unsafe{bc_embed_source_size(rows,row,1)};
        let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,bc_embed_source_data(rows,row,0),length)};
        let ref u8[] name=unsafe{byte_slice::from_raw_parts(ref name_length,bc_embed_source_data(rows,row,1),name_length)};
        if(!bytes::append(ref mut payload,data).is_ok){return .err(failed(6));}
        switch(sources::record_wide(ref mut builder,ref payload,name,length)){
            case .ok(_):{}
            case .err(reason):{
                let sources::Span at=sources::Span{.source=row,.start=0,.end=0};
                return .err(switch(reason){
                    case .Limit:{failed(8)}
                    case .Duplicate:{binding_failure(modules::Error{.kind=.Duplicate,.at=at})}
                    case .Utf8:{binding_failure(modules::Error{.kind=.Lexical,.at=at})}
                    case .Name:{failed(1)}
                    case .State:{failed(7)}
                    case .Bounds:{failed(7)}
                });
            }
        };
        row+=1;
    }
    return switch(sources::freeze_wide(ref builder,payload)){
        case .ok(v):{.ok(v)}case .err(_):{.err(failed(7))}
    };
}

fn Result<usize,engine::Error> begin_staged_project(ref mut engine::Engine owner,ptr void rows,usize count,usize total,
    ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let sources::Snapshot snapshot=staged_project_snapshot(owner,rows,count,total)?;
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    return engine::begin_preview_staged_project(owner,snapshot,module_name,function_name,images::metadata_charge()+images::byte_limit());
}

fn Result<usize,engine::Error> lower_project(ref mut engine::Engine owner,ref engine::ProjectPreparation state,
    sources::Snapshot snapshot,ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    return engine::lower_prepared_preview_project(owner,state,snapshot,module_name,function_name,
        images::metadata_charge()+images::byte_limit());
}

fn Result<usize,engine::Error> advance_output_project(ref mut engine::ProjectPreparation state,
    ref sources::Snapshot snapshot,usize maximum,ptr u8 module_data,usize module_size){
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    return engine::advance_preview_output_project(state,snapshot,maximum,module_name);
}

fn Result<usize,engine::Error> lower_output_project(ref mut engine::Engine owner,ref engine::ProjectPreparation state,
    sources::Snapshot snapshot,ptr u8 module_data,usize module_size,ptr u8 function_data,usize function_size){
    let ref u8[] module_name=unsafe{byte_slice::from_raw_parts(ref module_size,module_data,module_size)};
    let ref u8[] function_name=unsafe{byte_slice::from_raw_parts(ref function_size,function_data,function_size)};
    return engine::lower_prepared_preview_output_project(owner,state,snapshot,module_name,function_name,
        images::metadata_charge()+images::byte_limit());
}

fn usize drop_project_snapshot(sources::Snapshot snapshot){return sources::snapshot_bytes(ref snapshot);}

struct StagedProgress { bool terminal; usize batches; usize program; engine::Error failure; }
fn Result<StagedProgress,engine::Error> step_staged(ref mut engine::Engine owner,usize job){
    let engine::CompileStatus progress=engine::step_compile(owner,job)?;
    let bool terminal=switch(progress.state){
        case .Completed:{true}case .Failed:{true}case .Cancelled:{true}
        case .Preparing:{false}case .Prepared:{false}case .Lowering:{false}
        case .Lowered:{false}case .Proving:{false}
    };
    if(terminal){discard engine::detach_compile(owner,job)?;}
    return .ok(StagedProgress{.terminal=terminal,.batches=progress.batches,.program=progress.program,
        .failure=progress.failure});
}

fn Result<usize,engine::Error> cancel_staged(ref mut engine::Engine owner,usize job){
    discard engine::cancel_compile(owner,job)?;
    discard engine::detach_compile(owner,job)?;
    return .ok(0);
}

fn Result<usize,engine::Error> compile_scalar_entry(ref mut engine::Engine owner,ptr u8 source,usize length){
    let ref u8[] bytes=unsafe{byte_slice::from_raw_parts(ref length,source,length)};
    return engine::compile_eval_i32(owner,bytes);
}
fn Result<engine::ScalarPreparation,engine::Error> prepare_scalar_entry(ref mut engine::Engine owner,usize program,
    ptr u8 input,usize length,ptr u8 config,usize config_length){
    let ref u8[] bytes=unsafe{byte_slice::from_raw_parts(ref length,input,length)};
    let ref u8[] options=unsafe{byte_slice::from_raw_parts(ref config_length,config,config_length)};
    return engine::prepare_eval_i32(owner,program,bytes,options);
}

fn Result<runs::RunConfig,engine::Error> bind_run(ref engine::Engine owner,usize program,ptr u8 config,usize length){
    let ref u8[] options=unsafe{byte_slice::from_raw_parts(ref length,config,length)};
    return engine::bind_scalar_run(owner,program,options);
}
fn Result<engine::ScalarPreparation,engine::Error> apply_run(ref mut engine::Engine owner,usize program,
    ptr u8 input,usize length,ref runs::RunConfig run,usize selection){
    let ref u8[] bytes=unsafe{byte_slice::from_raw_parts(ref length,input,length)};
    return engine::apply_scalar_run(owner,program,bytes,run,selection);
}
fn Result<engine::ScalarEvaluation,engine::Error> eval_run(ref mut engine::Engine owner,usize program,
    ptr u8 input,usize length,ref runs::RunConfig run,usize selection){
    let ref u8[] bytes=unsafe{byte_slice::from_raw_parts(ref length,input,length)};
    return engine::evaluate_scalar_run(owner,program,bytes,run,selection);
}
fn usize drop_run(runs::RunConfig run){return runs::heap_bytes(ref run);}

fn Result<usize,engine::Error> compile_scalar_i64(ref mut engine::Engine owner,ptr u8 source,usize length){
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,source,length)};
    return engine::compile_eval_i64(owner,data);
}

fn Result<engine::ScalarPreparation,engine::Error> prepare_scalar_i64(ref mut engine::Engine owner,usize program,
    ptr u8 input,usize size,ptr u8 config,usize length){
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref size,input,size)};
    let ref u8[] options=unsafe{byte_slice::from_raw_parts(ref length,config,length)};
    return engine::prepare_eval_i64(owner,program,data,options);
}

fn Result<usize,engine::Error> begin_scalar_session(ref engine::Engine owner,ptr u8 source,usize length){
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,source,length)};
    return engine::begin_staged_eval_i32(owner,data);
}
fn Result<engine::StagedEval,engine::Error> index_scalar_session(ref mut engine::Engine owner,
    ptr u8 source,usize length,usize deadline){
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,source,length)};
    return engine::index_staged_eval_i32(owner,data,deadline);
}
fn Result<bool,engine::Error> lower_scalar_session(ref mut ir::Program unit,ref mut compiler::EvalBody work,
    ptr u8 source,usize length,usize deadline,ref mut usize remaining){
    let ref u8[] data=unsafe{byte_slice::from_raw_parts(ref length,source,length)};
    return engine::lower_staged_eval_i32(unit,work,data,deadline,remaining);
}

fn Result<engine::StagedProjectEval,engine::Error> index_scalar_project(ref mut engine::Engine owner,
    ref engine::ProjectPreparation prepared,sources::Snapshot snapshot,ptr u8 module_name,usize module_len,
    ptr u8 function,usize function_len){
    let ref u8[] scope=unsafe{byte_slice::from_raw_parts(ref module_len,module_name,module_len)};
    let ref u8[] name=unsafe{byte_slice::from_raw_parts(ref function_len,function,function_len)};
    return engine::index_staged_scalar_project(owner,prepared,snapshot,scope,name);
}

fn usize drop_scalar_project(engine::StagedProjectEval work){return 0;}

// Retain only the generated bindings. The DLL never invokes this root driver.
fn i32 main(){
    engine::retain_native_bindings();
    unsafe{bc_embed_binding(1)};
    var engine::Engine owner=switch(create()){case .ok(v):{v}case .err(_):{return 1;}};
    let ptr u8 source=unsafe{bc_embed_witness_source()};
    unsafe{bc_embed_binding(69)};
    switch(bind_run(ref owner,1,source,1)){
        case .ok(run):{
            unsafe{bc_embed_binding(70)};discard apply_run(ref mut owner,1,source,4,ref run,2);
            unsafe{bc_embed_binding(71)};discard runs::heap_bytes(ref run);
            unsafe{bc_embed_binding(73)};discard eval_run(ref mut owner,1,source,4,ref run,2);
            unsafe{bc_embed_binding(72)};discard drop_run(run);
        }
        case .err(_):{}
    };
    unsafe{bc_embed_binding(34)};discard compile_scalar_entry(ref mut owner,source,1);
    unsafe{bc_embed_binding(35)};discard prepare_scalar_entry(ref mut owner,1,source,1,source,1);
    unsafe{bc_embed_binding(55)};discard compile_scalar_i64(ref mut owner,source,1);
    unsafe{bc_embed_binding(56)};discard prepare_scalar_i64(ref mut owner,1,source,1,source,1);
    unsafe{bc_embed_binding(36)};discard begin_scalar_session(ref owner,source,1);
    unsafe{bc_embed_binding(37)};
    switch(index_scalar_session(ref mut owner,source,1,0)){
        case .ok(state):{
            var ir::Program unit=state.unit.body;
            var compiler::EvalBody body=state.body;
            var usize remaining=state.fuel;
            unsafe{bc_embed_binding(38)};
            discard lower_scalar_session(ref mut unit,ref mut body,source,1,0,ref mut remaining);
            unsafe{bc_embed_binding(39)};
            switch(engine::verify_staged_eval_i32(ref owner,ref state.unit,1,0,ref mut remaining)){
                case .ok(proof):{
                    unsafe{bc_embed_binding(40)};
                    discard engine::publish_staged_eval_i32(ref mut owner,ref state.unit,proof,1,0,ref mut remaining);
                }
                case .err(_):{}
            };
        }
        case .err(_):{}
    };
    discard witness_host_session(ref mut owner,source);
    unsafe{bc_embed_binding(2)};discard compile(ref mut owner,null,1,true,source,1,source,1);
    unsafe{bc_embed_binding(3)};discard instance(ref mut owner,1,1);
    unsafe{bc_embed_binding(4)};discard step(ref mut owner,1,1);
    unsafe{bc_embed_binding(5)};discard engine::cancel_ready(ref mut owner,1);
    unsafe{bc_embed_binding(6)};discard engine::destroy_instance(ref mut owner,1);
    unsafe{bc_embed_binding(7)};discard engine::release_program(ref mut owner,1);
    unsafe{bc_embed_binding(8)};discard engine::destroy(ref mut owner);
    unsafe{bc_embed_binding(9)};discard create_configured(source,1,1);
    unsafe{bc_embed_binding(10)};discard abi::validate(2,32,true);
    unsafe{bc_embed_binding(11)};discard instance_configured(ref mut owner,1,source,1,source,1,true,source,1,source,1);
    unsafe{bc_embed_binding(12)};discard engine::observe(ref mut owner,1);
    unsafe{bc_embed_binding(13)};discard output_slice(ref owner,1);
    unsafe{bc_embed_binding(14)};discard compile_host(ref mut owner,null,1,source,1,source,1,source,1);
    unsafe{bc_embed_binding(15)};discard engine::preview_host_entry(ref owner,1);
    unsafe{bc_embed_binding(16)};discard host_capability(ref owner,1,1);
    unsafe{bc_embed_binding(17)};discard host_request(ref owner,1);
    unsafe{bc_embed_binding(18)};discard host_reply(ref mut owner,1,1,0,source,1,1,0);
    unsafe{bc_embed_binding(19)};discard engine::reserve_embedding_control(ref mut owner,1);
    unsafe{bc_embed_binding(20)};discard engine::release_embedding_control(ref mut owner,1);
    unsafe{bc_embed_binding(21)};discard begin_staged(ref mut owner,null);
    unsafe{bc_embed_binding(22)};discard step_staged(ref mut owner,1);
    unsafe{bc_embed_binding(23)};discard cancel_staged(ref mut owner,1);
    unsafe{bc_embed_binding(24)};discard engine::preview_entry(ref owner,1);
    unsafe{bc_embed_binding(25)};discard staged_profile::source_bytes();
    unsafe{bc_embed_binding(26)};discard begin_staged_project(ref mut owner,null,1,1,source,1,source,1);
    unsafe{bc_embed_binding(27)};discard sources::wide_limit();
    unsafe{bc_embed_binding(28)};discard staged_project_snapshot(ref owner,null,1,1);
    unsafe{bc_embed_binding(29)};discard engine::prepare_preview_project(ref mut owner,1,1);
    unsafe{bc_embed_binding(66)};discard engine::prepare_preview_output_project(ref mut owner,1,1,1);
    // The C adapter calls these only with the owning value from binding 28.
    switch(staged_project_snapshot(ref owner,null,1,1)){
        case .ok(snapshot):{
            switch(engine::prepare_preview_project(ref mut owner,1,1)){
                case .ok(v):{
                    var engine::ProjectPreparation state=v;
                    unsafe{bc_embed_binding(30)};discard engine::project_preparation_work(ref state,ref snapshot);
                    unsafe{bc_embed_binding(31)};discard engine::advance_preview_project(ref mut state,ref snapshot);
                    if(source!=null){
                        unsafe{bc_embed_binding(32)};discard lower_project(ref mut owner,ref state,snapshot,source,1,source,1);
                        return 0;
                    }
                    unsafe{bc_embed_binding(67)};discard advance_output_project(ref mut state,ref snapshot,1,source,1);
                    if(unsafe{bc_embed_witness_source()}!=source){
                        unsafe{bc_embed_binding(68)};discard lower_output_project(ref mut owner,ref state,snapshot,source,1,source,1);
                        return 0;
                    }
                    unsafe{bc_embed_binding(41)};discard engine::advance_scalar_project(ref mut state,ref snapshot);
                    unsafe{bc_embed_binding(57)};discard engine::advance_scalar_project_with_helpers(ref mut state,ref snapshot,true);
                    unsafe{bc_embed_binding(42)};
                    switch(index_scalar_project(ref mut owner,ref state,snapshot,source,1,source,1)){
                        case .ok(candidate):{
                            unsafe{bc_embed_binding(48)};let value_ir::Program unit=engine::empty_eval_unit();
                            let ref modules::Index index=engine::staged_project_index(ref candidate);
                            let usize selected=engine::staged_project_symbol(ref candidate);
                            let usize deadline=engine::staged_project_deadline(ref candidate);
                            var ir::Program code=unit.body;
                            var usize fuel=0;
                            unsafe{bc_embed_binding(49)};var module_source::State context=module_source::begin(false);
                            unsafe{bc_embed_binding(50)};discard engine::advance_scalar_project_context(ref candidate,ref mut context,ref mut fuel);
                            unsafe{bc_embed_binding(51)};var function_scan::State signatures=function_scan::indexed(selected,false);
                            unsafe{bc_embed_binding(52)};discard engine::advance_scalar_project_signatures(ref candidate,ref context,ref mut signatures,ref mut fuel);
                            unsafe{bc_embed_binding(54)};discard modules::compile_fuel(index);
                            unsafe{bc_embed_binding(47)};
                            switch(engine::prepare_staged_scalar_project(ref candidate,ref mut code,ref mut fuel)){
                                case .ok(prepared):{
                                    var compiler::EvalBody body=prepared;
                                    unsafe{bc_embed_binding(53)};discard engine::finish_scalar_project_signatures(
                                        ref candidate,ref signatures,ref mut code,ref mut body,true);
                                    unsafe{bc_embed_binding(43)};discard engine::lower_staged_scalar_project(index,
                                        ref mut code,ref mut body,deadline,ref mut fuel,true);
                                    unsafe{bc_embed_binding(58)};
                                    var verifier::ScalarGraphWork graph=verifier::scalar_graph_work();
                                    unsafe{bc_embed_binding(59)};discard engine::advance_staged_scalar_graph(
                                        index,ref unit,ref mut graph,deadline,ref mut fuel);
                                    unsafe{bc_embed_binding(60)};
                                    switch(engine::begin_staged_scalar_validation(ref owner,index,ref unit,deadline,ref mut fuel,true)){
                                        case .ok(validation):{
                                            var verifier::Validation work=validation;
                                            unsafe{bc_embed_binding(61)};discard engine::advance_staged_scalar_validation(
                                                index,ref unit,ref mut work,deadline,ref mut fuel);
                                            unsafe{bc_embed_binding(62)};discard engine::finish_staged_scalar_validation(
                                                index,ref unit,ref work,deadline,ref mut fuel);
                                            unsafe{bc_embed_binding(63)};
                                            switch(engine::begin_staged_eval_storage(ref owner,index,selected,deadline)){
                                                case .ok(storage):{
                                                    var value_programs::EvalStorageWork placement=storage;
                                                    unsafe{bc_embed_binding(64)};discard engine::advance_staged_eval_storage(
                                                        index,ref unit,ref mut placement,deadline,ref mut fuel);
                                                    unsafe{bc_embed_binding(65)};discard engine::seal_staged_eval_project(
                                                        ref mut owner,index,selected,ref unit,ref work,ref placement,deadline,ref mut fuel);
                                                }
                                                case .err(_):{}
                                            };
                                        }
                                        case .err(_):{}
                                    };
                                    unsafe{bc_embed_binding(44)};
                                    switch(engine::verify_staged_scalar_project(ref owner,index,ref unit,deadline,ref mut fuel)){
                                        case .ok(proof):{
                                            unsafe{bc_embed_binding(45)};discard engine::publish_staged_scalar_project(ref mut owner,
                                                index,selected,ref unit,proof,deadline,ref mut fuel);
                                        }
                                        case .err(_):{}
                                    };
                                }
                                case .err(_):{}
                            };
                            unsafe{bc_embed_binding(46)};discard drop_scalar_project(candidate);
                        }
                        case .err(_):{}
                    };
                }
                case .err(_):{unsafe{bc_embed_binding(33)};discard drop_project_snapshot(snapshot);}
            };
        }
        case .err(_):{}
    };
    return 0;
}
