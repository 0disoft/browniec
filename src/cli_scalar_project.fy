module cli_scalar_project;

import cli_project as projects;
import cli_routes as routes;
import compiler as compiler;
import errors as errors;
import ir as ir;
import module_index as modules;
import project_manifest as manifest;
import render as render;
import runtime_engine as engine;
import source_error as diagnostics;
import source_snapshot as sources;
import std::bytes as bytes;
import std::process as process;
import vm as vm;

// C SDK v4 snapshots name members by module. Retain the loader's paths for
// diagnostics and build the compiler snapshot from the already acquired bytes.
fn Result<sources::Snapshot,errors::Error> module_snapshot(ref manifest::Project metadata,ref sources::Snapshot original){
    let errors::Error invalid=errors::absent(3,0);
    let errors::Error allocation=errors::absent(15,0);
    var sources::Builder builder=switch(sources::wide_builder(sources::name_limit())){
        case .ok(v):{v}case .err(_):{return .err(invalid);}
    };
    var bytes::Buffer payload=switch(bytes::with_capacity(sources::snapshot_bytes(original))){
        case .ok(v):{v}case .err(_):{return .err(allocation);}
    };
    var usize row=0;
    while(row<sources::count(original)){
        let ref u8[] name=switch(manifest::module_name(metadata,row)){
            case .ok(v):{v}case .err(_):{return .err(invalid);}
        };
        let sources::Span whole=switch(sources::whole(original,row)){
            case .ok(v):{v}case .err(_):{return .err(invalid);}
        };
        let ref u8[] data=switch(sources::view(original,whole)){
            case .ok(v):{v}case .err(_):{return .err(invalid);}
        };
        if(!bytes::append(ref mut payload,data).is_ok){return .err(allocation);}
        if(!sources::record_wide(ref mut builder,ref payload,name,data.len).is_ok){return .err(invalid);}
        row+=1;
    }
    return switch(sources::freeze_wide(ref builder,payload)){
        case .ok(v):{.ok(v)}case .err(_):{.err(invalid)}
    };
}

fn Result<engine::StagedProjectEval,diagnostics::Error> bind(ref projects::ProjectInput project){
    let ref manifest::Project metadata=projects::metadata(project);
    let sources::Snapshot snapshot=switch(module_snapshot(metadata,projects::snapshot(project))){
        case .ok(v):{v}case .err(e):{return .err(diagnostics::absent(e));}
    };
    var engine::ProjectPreparation prepared=engine::scalar_cli_preparation();
    while(engine::project_preparation_work(ref prepared,ref snapshot).phase!=5){
        switch(engine::advance_scalar_project_with_helpers(ref mut prepared,ref snapshot,true)){
            case .ok(_):{}case .err(e):{return .err(e.diagnostic);}
        };
    }
    return switch(engine::bind_staged_scalar_project(ref prepared,snapshot,manifest::entry_module(metadata),manifest::entry_function(metadata))){
        case .ok(v):{.ok(v)}case .err(e):{.err(e.diagnostic)}
    };
}

fn diagnostics::Error locate(ref sources::Snapshot snapshot,errors::Error error){
    if(error.location!=0){return diagnostics::absent(error);}
    return diagnostics::map_unscoped(snapshot,error);
}

fn Result<i64,diagnostics::Error> evaluate(ref engine::StagedProjectEval selected,i64 argument,usize fuel){
    let ref modules::Index index=engine::staged_project_index(selected);
    let ref sources::Snapshot snapshot=modules::snapshot(index);
    var usize fuel_compile=modules::compile_fuel(index);
    var ir::Program code=ir::empty();
    var compiler::EvalBody body=switch(compiler::begin_indexed_scalar_body(index,engine::staged_project_symbol(selected),
        ref mut code,0,ref mut fuel_compile,9)){
        case .ok(v):{v}case .err(e):{return .err(locate(snapshot,e));}
    };
    var bool done=false;
    while(!done){
        done=switch(compiler::advance_eval_body(sources::payload(snapshot),ref mut code,ref mut body,0,ref mut fuel_compile,true)){
            case .ok(v):{v}case .err(e):{return .err(locate(snapshot,e));}
        };
    }
    return switch(vm::eval_i64_project(ref code,argument,fuel,ref mut fuel_compile)){
        case .ok(v):{.ok(v)}case .err(e):{.err(locate(snapshot,e))}
    };
}

@effects(console,filesystem)
pub fn i32 run(usize path_arg,i64 argument,usize fuel,bool json){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(path_arg,ref mut path)){
        case .ok(v):{v}case .err(_):{return render::eval_i64_outcome(json,0,errors::absent(10,0));}
    };
    let routes::SourceLimits limits=routes::project_limits(.ScalarI64);
    let projects::ProjectInput project=switch(projects::acquire(ref path[..size],limits.files,true)){
        case .ok(v):{v}case .err(e):{return render::eval_i64_outcome(json,0,e);}
    };
    let ref sources::Snapshot snapshot=projects::snapshot(ref project);
    let engine::StagedProjectEval selected=switch(bind(ref project)){
        case .ok(v):{v}case .err(e):{return render::eval_i64_project_failure(json,e.code,snapshot,e.at);}
    };
    return switch(evaluate(ref selected,argument,fuel)){
        case .ok(v):{render::eval_i64_outcome(json,v,errors::absent(0,0))}
        case .err(e):{render::eval_i64_project_failure(json,e.code,snapshot,e.at)}
    };
}
