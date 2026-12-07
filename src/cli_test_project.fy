module cli_test_project;

import anchored_source_loader as anchored;
import cli_host_command as hosts;
import cli_host_replies as replies;
import cli_configured_project as configured;
import cli_local_file as files;
import cli_project as projects;
import cli_project_input as binary;
import cli_run_configuration as configuration;
import cli_test_project_cases as cases;
import errors as errors;
import host_catalog as catalog;
import lexer as lexer;
import project_manifest as manifest;
import render as render;
import runtime_engine as engine;
import runtime_input as input;
import runtime_policy as policies;
import runtime_run_config as runs;
import static_image as images;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import std::text as text;
import std::vec as vec;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

struct Options { usize policy; usize run; usize catalog_file; usize replies_file; }

fn Result<Options,usize> options(usize argc){
    if(argc!=8 && argc!=12){return .err(0);}
    var Options selected=Options{.policy=0,.run=0,.catalog_file=0,.replies_file=0};
    var usize at=4;
    while(at<argc){
        var u8[16] arg=[0;16];
        let usize size=switch(process::arg(at,ref mut arg)){case .ok(v):{v}case .err(_):{return .err(0);}};
        let ref u8[] flag=ref arg[..size];
        if(selected.policy==0 && lexer::equal(flag,b"--policy")){selected.policy=at+1;}
        else if(selected.run==0 && lexer::equal(flag,b"--run")){selected.run=at+1;}
        else if(selected.catalog_file==0 && lexer::equal(flag,b"--catalog")){selected.catalog_file=at+1;}
        else if(selected.replies_file==0 && lexer::equal(flag,b"--host-replies")){selected.replies_file=at+1;}
        else{return .err(0);}
        at+=2;
    }
    if(selected.policy==0 || selected.run==0 || ((selected.catalog_file==0)!=(selected.replies_file==0))){return .err(0);}
    return .ok(selected);
}

@effects(console)
fn i32 failure(errors::Error e){return render::selected_outcome(.Text,true,true,0,e,0);}

@effects(console)
fn bool row_prefix(usize row){
    return io::write_stderr("test-project: row ").is_ok && io::write_stderr_usize(row).is_ok &&
        io::write_stderr(": ").is_ok;
}

@effects(console)
fn i32 case_failure(usize row,errors::Error e){
    if(!row_prefix(row)){return 7;}
    return failure(e);
}

@effects(console,filesystem)
pub fn i32 cli(usize argc){
    let errors::Error usage=errors::absent(10,0);
    let Options flags=switch(options(argc)){case .ok(v):{v}case .err(_):{return failure(usage);}};
    let files::File case_file=switch(files::open(3,65536,usage.kind)){
        case .ok(v):{v}case .err(e):{return failure(e);}
    };
    let ref u8[] data=files::view(ref case_file);
    var vec::Vec<cases::Case> rows=vec::empty<cases::Case>();
    discard switch(cases::parse(data,ref mut rows)){
        case .ok(v):{v}case .err(row):{return if(row==0){failure(errors::absent(15,0))}else{case_failure(row,usage)};}
    };
    let policies::Policy ceiling=switch(configuration::read_policy(flags.policy)){
        case .ok(v):{v}case .err(e):{return failure(e);}
    };
    let runs::RunConfig run=switch(configuration::read_run(flags.run,ref ceiling)){
        case .ok(v):{v}case .err(e):{return failure(e);}
    };
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(2,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(usage);}
    };
    var bytes::Buffer metadata=bytes::empty();
    var anchored::Root root=switch(projects::open_manifest(ref path[..length],ref mut metadata)){
        case .ok(v):{v}case .err(e):{return failure(e);}
    };
    let manifest::Project project=switch(projects::parse_manifest(ref root,bytes::view(ref metadata))){
        case .ok(v):{v}case .err(e):{return failure(e);}
    };
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return failure(hosts::engine_error(e,false));}
    };
    if(flags.catalog_file!=0){
        let catalog::Catalog imports=switch(configuration::read_catalog(flags.catalog_file)){
            case .ok(v):{v}case .err(e):{return failure(e);}
        };
        let u32[8] digest=switch(catalog::digest(ref imports)){
            case .ok(v):{v}case .err(e):{return failure(configuration::catalog_failure(e));}
        };
        let replies::Replies table=switch(replies::read(flags.replies_file,ref imports,digest)){
            case .ok(v):{v}case .err(e):{return failure(e);}
        };
        let usize program=switch(engine::compile_anchored_project_host(ref mut owner,ref project,ref mut root,imports,ref digest,ref run)){
            case .ok(v):{v}case .err(e):{return hosts::project_failure(.Text,true,ref project,ref root,e);}
        };
        return run_cases(ref mut owner,program,ref run,data,ref rows,.some(ref table),false);
    }
    let usize program=switch(engine::compile_anchored_project_output(
        ref mut owner,ref project,ref mut root,ref run,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}
        case .err(e):{return configured::project_failure(.Text,true,ref project,ref root,configured::engine_error(e,true,0),e.diagnostic.at,0);}
    };
    let engine::PreviewEntry entry=switch(engine::preview_entry(ref owner,program)){
        case .ok(v):{v}case .err(e):{return failure(hosts::engine_error(e,false));}
    };
    return run_cases(ref mut owner,program,ref run,data,ref rows,.none,entry.tagged);
}

@effects(console,filesystem)
fn i32 run_cases(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,
    ref vec::Vec<cases::Case> rows,Option<ref replies::Replies> table,bool tagged){
    var i32 code=0;
    let usize count=vec::len<cases::Case>(rows);
    let bool host=switch(table){case .some(_):{true}case .none:{false}};
    if(unsafe{bc_cli_enable_cancel()}==0){code=failure(errors::absent(5,0));}
    else{
        var usize at=0;
        while(at<count){
            code=run_case(owner,program,run,data,vec::at<cases::Case>(rows,at),at+1,table,host,tagged);
            if(code!=0){break;}
            at+=1;
        }
    }
    if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
        return failure(errors::absent(5,0));
    }
    if(code!=0){return code;}
    return if(io::write_stderr("test-project: ").is_ok && io::write_stderr_usize(count).is_ok &&
        io::write_stderr(" cases passed\n").is_ok){0}else{7};
}

@effects(filesystem)
fn Result<input::Snapshot,errors::Error> payload(ref runs::RunConfig run,ref u8[] data,ref cases::Case item){
    let usize limit=configured::input_ceiling(runs::run_limits(run));
    return switch(item.input){
        case .None:{binary::snapshot(b"",limit)}
        case .File:{
            let files::File file=files::open_path(cases::view(data,item.path),limit,render::input_limit_kind())?;
            binary::snapshot(files::view(ref file),limit)
        }
        case .Stdin:{binary::read_with_limit(binary::Selection{.argument=0,.stdin=true},limit,runs::run_limits(run).deadline_ms)}
    };
}

fn Result<usize,engine::Error> prepare(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,
    input::Snapshot value,bool selected,bool host,bool tagged){
    if(host){
        if(selected){return engine::prepare_input_host(owner,program,run,ref value);}
        return engine::prepare_scalar_host(owner,program,run);
    }
    if(tagged){return engine::prepare_policy_value_instance(owner,program,run,selected,input::view(ref value));}
    return engine::prepare_granted_instance(owner,program,run,value);
}

struct Outcome { i64 value; u8 error; }

@effects(console,filesystem)
fn i32 run_case(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,ref cases::Case item,
    usize row,Option<ref replies::Replies> table,bool host,bool tagged){
    let input::Snapshot value=switch(payload(run,data,item)){
        case .ok(v):{v}case .err(e):{return case_failure(row,e);}
    };
    let bool selected=switch(item.input){case .None:{false}case .File:{true}case .Stdin:{true}};
    let usize instance=switch(prepare(owner,program,run,value,selected,host,tagged)){
        case .ok(v):{v}case .err(e):{return case_failure(row,hosts::engine_error(e,false));}
    };
    let hosts::Dispatch dispatch=if(host){.Replay}else{.Pure};
    let Outcome result=switch(hosts::complete(owner,instance,dispatch,table,.none)){
        case .ok(v):{Outcome{.value=v,.error=0}}
        case .err(e):{Outcome{.value=0,.error=e.code.kind}}
    };
    let i32 code=if(unsafe{bc_cli_cancel_requested()}!=0){case_failure(row,errors::absent(errors::cancelled_kind(),0))}
        else{compare(owner,instance,result,data,item,row)};
    if(!engine::destroy_instance(owner,instance).is_ok){return case_failure(row,errors::absent(5,0));}
    return code;
}

@effects(console)
fn i32 compare(ref engine::Engine owner,usize instance,Outcome result,ref u8[] data,
    ref cases::Case item,usize row){
    let bool matched=if(item.error==0){result.error==0 && result.value==item.value}
        else{result.error!=0 && lexer::equal(text::as_bytes(render::kind(result.error)),text::as_bytes(render::kind(item.error)))};
    if(!matched){
        if(!row_prefix(row) || !io::write_stderr("expected ").is_ok || !write_result(item.value,item.error) ||
            !io::write_stderr(", got ").is_ok || !write_result(result.value,result.error) ||
            !io::write_stderr("\n").is_ok){return 7;}
        return 1;
    }
    if(result.error!=0){return 0;}
    if(!item.check_output){return 0;}
    let ref u8[] actual=switch(engine::preview_output(owner,instance)){
        case .ok(v):{v}case .err(e):{return case_failure(row,hosts::engine_error(e,false));}
    };
    let ref u8[] expected=cases::view(data,item.output);
    let usize prefix=cases::output_prefix(expected,actual);
    if(prefix==expected.len/2 && prefix==actual.len){return 0;}
    if(!row_prefix(row) || !io::write_stderr("output differs at byte ").is_ok || !io::write_stderr_usize(prefix).is_ok ||
        !io::write_stderr("\n").is_ok){return 7;}
    return 1;
}

@effects(console)
fn bool write_result(i64 value,u8 error){
    if(error!=0){return io::write_stderr("error ").is_ok && io::write_stderr(render::kind(error)).is_ok;}
    return io::write_stderr("return ").is_ok && io::write_stderr_i64(value).is_ok;
}
