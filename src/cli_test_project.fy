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

struct Options { usize policy; usize run; usize catalog_file; usize replies_file; bool v2; }

fn Result<Options,usize> options(usize argc){
    if(argc!=8 && argc!=9 && argc!=11 && argc!=12 && argc!=13){return .err(0);}
    var Options selected=Options{.policy=0,.run=0,.catalog_file=0,.replies_file=0,.v2=false};
    var usize at=4;
    while(at<argc){
        var u8[16] arg=[0;16];
        let usize size=switch(process::arg(at,ref mut arg)){case .ok(v):{v}case .err(_):{return .err(0);}};
        let ref u8[] flag=ref arg[..size];
        if(!selected.v2 && lexer::equal(flag,b"--cases-v2")){
            selected.v2=true;at+=1;continue;
        }
        if(at+1>=argc){return .err(0);}
        if(selected.policy==0 && lexer::equal(flag,b"--policy")){selected.policy=at+1;}
        else if(selected.run==0 && lexer::equal(flag,b"--run")){selected.run=at+1;}
        else if(selected.catalog_file==0 && lexer::equal(flag,b"--catalog")){selected.catalog_file=at+1;}
        else if(selected.replies_file==0 && lexer::equal(flag,b"--host-replies")){selected.replies_file=at+1;}
        else{return .err(0);}
        at+=2;
    }
    if(selected.policy==0 || selected.run==0 || (selected.replies_file!=0 && selected.catalog_file==0) ||
       (!selected.v2 && selected.catalog_file!=0 && selected.replies_file==0)){return .err(0);}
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
    var bytes::Buffer decoded=bytes::empty();
    if(flags.v2){
        var usize error_row=0;
        switch(cases::parse_json(data,ref mut rows,ref mut decoded,ref mut error_row)){
            case .ok(_):{}
            case .err(e):{return if(error_row==0){failure(replies::problem(e))}else{case_failure(error_row,replies::problem(e))};}
        };
        var usize at=0;
        while(at<vec::len<cases::Case>(ref rows)){
            let ref cases::Case item=vec::at<cases::Case>(ref rows,at);
            let bool fixture=item.fixture.end!=item.fixture.begin;
            if((flags.catalog_file==0 && fixture) || (flags.catalog_file!=0 && !fixture && flags.replies_file==0)){
                return case_failure(at+1,usage);
            }
            at+=1;
        }
    }else{
        discard switch(cases::parse(data,ref mut rows)){
            case .ok(v):{v}case .err(row):{return if(row==0){failure(errors::absent(15,0))}else{case_failure(row,usage)};}
        };
    }
    let ref u8[] case_data=if(flags.v2){bytes::view(ref decoded)}else{data};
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
        if(flags.v2 && flags.replies_file==0){
            return run_host_v2(ref mut owner,ref project,ref mut root,ref run,case_data,ref rows,.none,ref imports,digest);
        }
        let replies::Replies table=switch(replies::read(flags.replies_file,ref imports,digest)){
            case .ok(v):{v}case .err(e):{return failure(e);}
        };
        if(flags.v2){return run_host_v2(ref mut owner,ref project,ref mut root,ref run,case_data,ref rows,
            .some(ref table),ref imports,digest);}
        let usize program=switch(engine::compile_anchored_project_host(ref mut owner,ref project,ref mut root,imports,ref digest,ref run)){
            case .ok(v):{v}case .err(e):{return hosts::project_failure(.Text,true,ref project,ref root,e);}
        };
        return run_cases(ref mut owner,program,ref run,case_data,ref rows,.some(ref table),.none,digest,false,false);
    }
    let usize program=switch(engine::compile_anchored_project_output(
        ref mut owner,ref project,ref mut root,ref run,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}
        case .err(e):{return configured::project_failure(.Text,true,ref project,ref root,configured::engine_error(e,true,0),e.diagnostic.at,0);}
    };
    let engine::PreviewEntry entry=switch(engine::preview_entry(ref owner,program)){
        case .ok(v):{v}case .err(e):{return failure(hosts::engine_error(e,false));}
    };
    return run_cases(ref mut owner,program,ref run,case_data,ref rows,.none,.none,[0;8],flags.v2,entry.tagged);
}

@effects(console,filesystem)
fn i32 run_host_v2(ref mut engine::Engine owner,ref manifest::Project project,ref mut anchored::Root root,
    ref runs::RunConfig run,ref u8[] data,ref vec::Vec<cases::Case> rows,Option<ref replies::Replies> table,
    ref catalog::Catalog imports,u32[8] digest){
    let catalog::Catalog compiler_imports=switch(catalog::snapshot(imports)){
        case .ok(v):{v}case .err(e):{return failure(configuration::catalog_failure(e));}
    };
    let usize program=switch(engine::compile_anchored_project_host(owner,project,root,compiler_imports,ref digest,run)){
        case .ok(v):{v}case .err(e):{return hosts::project_failure(.Text,true,project,root,e);}
    };
    return run_cases(owner,program,run,data,rows,table,.some(imports),digest,true,false);
}

@effects(console,filesystem)
fn i32 run_cases(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,
    ref vec::Vec<cases::Case> rows,Option<ref replies::Replies> table,Option<ref catalog::Catalog> imports,u32[8] digest,
    bool v2,bool tagged){
    var i32 code=0;
    let usize count=vec::len<cases::Case>(rows);
    if(unsafe{bc_cli_enable_cancel()}==0){code=failure(errors::absent(5,0));}
    else{
        var usize at=0;
        while(at<count){
            let ref cases::Case item=vec::at<cases::Case>(rows,at);
            code=run_selected_case(owner,program,run,data,item,at+1,table,imports,digest,v2,tagged);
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

@effects(console,filesystem)
fn i32 run_selected_case(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,
    ref cases::Case item,usize row,Option<ref replies::Replies> table,Option<ref catalog::Catalog> imports,u32[8] digest,
    bool v2,bool tagged){
    if(item.fixture.end!=item.fixture.begin){
        return switch(imports){
            case .some(binding):{
                let replies::Replies local=switch(replies::read_path(cases::view(data,item.fixture),binding,digest)){
                    case .ok(v):{v}case .err(e):{return case_failure(row,e);}
                };
                run_case(owner,program,run,data,item,row,.some(ref local),v2,tagged)
            }
            case .none:{case_failure(row,errors::absent(10,0))}
        };
    }
    return run_case(owner,program,run,data,item,row,table,v2,tagged);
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
    usize row,Option<ref replies::Replies> table,bool v2,bool tagged){
    let bool host=switch(table){case .some(_):{true}case .none:{false}};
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
    var i32 code=if(unsafe{bc_cli_cancel_requested()}!=0){case_failure(row,errors::absent(errors::cancelled_kind(),0))}
        else{compare(owner,instance,result,data,item,row)};
    if(code==1 && v2 && result.error==11){
        switch(table){
            case .some(responses):{
                if(!write_mismatch(replies::mismatch(responses,owner,instance),row)){code=7;}
            }
            case .none:{}
        };
    }
    if(!engine::destroy_instance(owner,instance).is_ok){return case_failure(row,errors::absent(5,0));}
    return code;
}

@effects(console)
fn bool write_mismatch(Option<replies::Mismatch> report,usize row){
    return switch(report){
        case .some(v):{write_difference(ref v,row)}
        case .none:{true}
    };
}

@effects(console)
fn bool write_difference(ref replies::Mismatch mismatch,usize row){
    if(!io::write_stderr("test-project: case ").is_ok || !io::write_stderr_usize(row).is_ok ||
       !io::write_stderr(": import ").is_ok || !io::write_stderr_usize(mismatch.import_id).is_ok){return false;}
    return switch(mismatch.difference){
        case .Import:{io::write_stderr(" has no fixture row\n").is_ok}
        case .Payload:{io::write_stderr(" request payload is invalid\n").is_ok}
        case .Argument:{io::write_stderr(" request argument ").is_ok &&
            io::write_stderr_usize(mismatch.argument).is_ok && io::write_stderr(" differs from the fixture\n").is_ok}
        case .Reply:{io::write_stderr(" matched response was rejected\n").is_ok}
    };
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
