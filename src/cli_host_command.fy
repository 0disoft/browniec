module cli_host_command;

import cli_input as source_input;
import cli_configured_project as configured;
import cli_project_input as binary;
import runtime_input as input;
import runtime_policy_limits as limits;
import cli_project as projects;
import anchored_source_loader as anchored;
import project_manifest as manifest;
import source_snapshot as sources;
import source_error as diagnostics;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import cli_host_replies as replies;
import cli_host_process as child;
import cli_console as console;
import cli_routes as routes;
import cli_route_report as route_report;
import lexer as lexer;
import host_process_adapter as adapters;
import host_memory_adapter as adapter;
import cli_run_configuration as configuration;
import errors as errors;
import host_catalog as catalog;
import render as render;
import runtime_engine as engine;
import runtime_policy as policies;
import runtime_run_config as runs;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

pub enum Dispatch { Pure; Replay; Process; Console; }

fn bool pure(Dispatch route){
    return switch(route){case .Pure:{true}case .Replay:{false}case .Process:{false}case .Console:{false}};
}

@effects(console,filesystem)
pub fn i32 execute(render::Format format,configured::Selection settings,usize catalog_file,usize reply_file,usize adapter_arg,bool project,
    binary::Selection selection){
    let bool running=reply_file!=0 || adapter_arg!=0;
    let policies::Policy ceiling=switch(configuration::read_policy(settings.policy_file)){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    let runs::RunConfig run=switch(configuration::read_run(settings.run_file,ref ceiling)){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    let catalog::Catalog imports=switch(configuration::read_catalog(catalog_file)){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return failure(format,running,configuration::catalog_failure(e));}
    };
    let Option<replies::Replies> responses=if(reply_file!=0){
        switch(replies::read(reply_file,ref imports,digest)){
            case .ok(v):{.some(v)}case .err(e):{return failure(format,true,e);}
        }
    }else{.none};
    let Option<adapters::Route> executable=if(adapter_arg!=0){
        switch(child::read(adapter_arg,ref imports,digest)){
            case .ok(v):{.some(v)}case .err(e):{return failure(format,true,e);}
        }
    }else{.none};
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return failure(format,running,engine_error(e,true));}
    };
    if(project){
        return execute_project(format,running,ref mut owner,ref run,imports,ref digest,responses,executable,selection,settings);
    }
    let usize program=switch(compile_source(ref mut owner,ref run,imports,ref digest,2)){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    return complete_command(format,running,ref mut owner,program,ref run,responses,executable,selection,settings,.none,0,false);
}

struct ConsoleOptions { usize source_arg; usize timeout_ms; bool running; bool scripted; }

@effects(console,filesystem)
pub fn i32 execute_console(usize timeout_ms,bool project){
    let ConsoleOptions options=ConsoleOptions{.source_arg=if(project){3}else{2},
        .timeout_ms=timeout_ms,.running=true,.scripted=false};
    return if(project){console_project(options)}else{console_source(options)};
}

@effects(console)
fn i32 console_options_failure(bool explain,bool windows,routes::Rejection reason,usize argument){
    return if(explain){route_report::reject(windows,reason,argument)}else{failure(.Text,false,errors::absent(10,0))};
}

@effects(console,filesystem)
pub fn i32 console_command(usize argc,usize first,bool explain,bool windows){
    if(argc<first+3 || argc>first+6){return console_options_failure(explain,windows,.ConsoleOptions,0);}
    let bool project=route_report::requested(first+2,b"--project");
    let usize arg=first+if(project){3}else{2};
    let bool scripted=route_report::requested(first+1,b"test");
    let bool checking=route_report::requested(first+1,b"check");
    let bool live=route_report::requested(first+1,b"run");
    let usize expected=arg+1;
    var usize timeout=0;
    if(live && argc==expected+2 && route_report::requested(expected,b"--timeout-ms")){
        timeout=switch(console::timeout_argument(expected+1)){
            case .ok(v):{v}case .err(_):{return console_options_failure(explain,windows,.Timeout,expected+1-first);}
        };
    }else if(!((checking || live) && argc==expected || scripted && argc==expected+2)){
        return console_options_failure(explain,windows,.ConsoleOptions,0);
    }
    if(explain){
        var routes::Request request=routes::request();
        request.project=project;
        let ref u8[] action=if(checking){b"console-check"}else if(scripted){b"console-test"}else{b"console-run"};
        return route_report::approve(windows,action,.Interactive,ref request);
    }
    let ConsoleOptions options=ConsoleOptions{.source_arg=arg,.timeout_ms=timeout,.running=!checking,.scripted=scripted};
    return if(project){console_project(options)}else{console_source(options)};
}

fn Result<engine::Engine,errors::Error> console_owner(policies::Policy ceiling){
    return switch(engine::create_with_policy(ceiling)){
        case .ok(v):{.ok(v)}case .err(e):{.err(engine_error(e,true))}
    };
}

fn Result<u32[8],errors::Error> console_digest(ref catalog::Catalog imports){
    return switch(catalog::digest(imports)){
        case .ok(v):{.ok(v)}case .err(e):{.err(configuration::catalog_failure(e))}
    };
}

@effects(console,filesystem)
fn i32 console_source(ConsoleOptions options){
    let policies::Policy ceiling=switch(console::policy(false)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let runs::RunConfig run=switch(console::run(ref ceiling,options.timeout_ms,b"main",b"main")){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let catalog::Catalog imports=switch(console::imports()){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let u32[8] digest=switch(console_digest(ref imports)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    var engine::Engine owner=switch(console_owner(ceiling)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let usize program=switch(compile_source(ref mut owner,ref run,imports,ref digest,options.source_arg)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    return console_ready(options,ref mut owner,program,ref run,.none,0);
}

@effects(console,filesystem)
fn i32 console_project(ConsoleOptions options){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(options.source_arg,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(.Text,options.running,errors::absent(10,0));}
    };
    var bytes::Buffer data=bytes::empty();
    var anchored::Root root=switch(projects::open_manifest(ref path[..size],ref mut data)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let manifest::Project project=switch(projects::parse_manifest(ref root,bytes::view(ref data))){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let policies::Policy ceiling=switch(console::policy(true)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let runs::RunConfig run=switch(console::run(ref ceiling,options.timeout_ms,manifest::entry_module(ref project),manifest::entry_function(ref project))){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let catalog::Catalog imports=switch(console::imports()){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let u32[8] digest=switch(console_digest(ref imports)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    var engine::Engine owner=switch(console_owner(ceiling)){
        case .ok(v):{v}case .err(e):{return failure(.Text,options.running,e);}
    };
    let usize program=switch(engine::compile_anchored_project_host(ref mut owner,ref project,ref mut root,imports,ref digest,ref run)){
        case .ok(v):{v}case .err(e):{return project_failure(.Text,options.running,ref project,ref root,e);}
    };
    return console_ready(options,ref mut owner,program,ref run,.some(ref root),manifest::count(ref project));
}

@effects(console,filesystem)
fn i32 console_ready(ConsoleOptions options,ref mut engine::Engine owner,usize program,ref runs::RunConfig run,
    Option<ref anchored::Root> root,usize count){
    let bool running=options.running;
    let bool scripted=options.scripted;
    let errors::Error check=switch(engine::preview_host_entry(owner,program)){
        case .ok(entry):{errors::absent(if(entry.input || entry.emits){10}else{0},0)}
        case .err(e):{engine_error(e,true)}
    };
    if(!running || check.kind!=0){
        if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
            return failure(.Text,running,errors::absent(5,0));
        }
        return render::selected_outcome(.Text,running,check.kind!=0,0,check,0);
    }
    if(scripted){
        switch(console::begin_scenario(options.source_arg+1,options.source_arg+2)){
            case .ok(_):{}
            case .err(e):{
                discard engine::release_program(owner,program);
                discard engine::destroy(owner);
                return failure(.Text,true,e);
            }
        };
    }
    let binary::Selection selection=binary::Selection{.argument=0,.stdin=false};
    let configured::Selection settings=configured::Selection{.policy_file=0,.run_file=0,.output_file=0,.output_text=false};
    let i32 result=complete_command(.Text,true,owner,program,run,.none,.none,selection,settings,root,count,true);
    if(!scripted){return result;}
    var usize offset=0;
    let u32 comparison=console::end_scenario(ref mut offset);
    if(result!=0){return result;}
    if(comparison==0){return if(io::write("PASS console scenario\n").is_ok){0}else{7};}
    let ref str label=if(comparison==1){"browniec: console output differs at byte "}else{"browniec: unused console input at byte "};
    return if(io::write_stderr(label).is_ok && io::write_stderr_usize(offset).is_ok && io::write_stderr("\n").is_ok){1}else{7};
}

@effects(filesystem)
fn Result<usize,errors::Error> compile_source(ref mut engine::Engine owner,ref runs::RunConfig run,
    catalog::Catalog imports,ref u32[] digest,usize source_arg){
    let source_input::Source source=source_input::read_source(source_arg)?;
    return switch(engine::compile_scalar_host(owner,ref source.data[..source.length],imports,digest,run)){
        case .ok(v):{.ok(v)}case .err(e):{.err(engine_error(e,true))}
    };
}

@effects(console,filesystem)
fn i32 execute_project(render::Format format,bool running,ref mut engine::Engine owner,ref runs::RunConfig run,
    catalog::Catalog imports,ref u32[] digest,Option<replies::Replies> responses,
    Option<adapters::Route> executable,binary::Selection selection,configured::Selection settings){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(format,running,errors::absent(10,0));}
    };
    var bytes::Buffer data=bytes::empty();
    var anchored::Root root=switch(projects::open_manifest(ref path[..size],ref mut data)){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    let manifest::Project project=switch(projects::parse_manifest(ref root,bytes::view(ref data))){
        case .ok(v):{v}case .err(e):{return failure(format,running,e);}
    };
    let usize program=switch(engine::compile_anchored_project_host(owner,ref project,ref mut root,imports,digest,run)){
        case .ok(v):{v}
        case .err(e):{return project_failure(format,running,ref project,ref root,e);}
    };
    return complete_command(format,running,owner,program,run,responses,executable,selection,settings,.some(ref root),manifest::count(ref project),false);
}

@effects(console)
pub fn i32 project_failure(render::Format format,bool running,ref manifest::Project project,ref anchored::Root root,
    engine::Error failure_info){
    let errors::Error problem=if(failure_info.status==1){errors::absent(9,0)}else{engine_error(failure_info,true)};
    return located_failure(format,running,root,manifest::count(project),problem,failure_info.diagnostic.at);
}

@effects(console)
fn i32 located_failure(render::Format format,bool running,ref anchored::Root root,usize count,
    errors::Error problem,sources::Span at){
    if(at.source>=count || problem.location!=0){return failure(format,running,problem);}
    let sources::Snapshot snapshot=switch(anchored::copy_collected(
        root,count,sources::source_limit(),sources::name_limit())){
        case .ok(v):{v}case .err(_):{return failure(format,running,problem);}
    };
    return render::project_failure(format,running,problem,ref snapshot,at,0);
}

@effects(console,filesystem)
fn i32 complete_command(render::Format format,bool running,ref mut engine::Engine owner,usize program,
    ref runs::RunConfig run,Option<replies::Replies> responses,Option<adapters::Route> executable,
    binary::Selection selection,configured::Selection settings,Option<ref anchored::Root> root,usize source_count,bool interactive){
    var i64 value=0;
    var sources::Span at=sources::no_source();
    var errors::Error problem=errors::absent(0,0);
    let Result<Option<engine::Output>,errors::Error> execution=switch(responses){
        case .some(table):{switch(executable){
            case .none:{run_selected(owner,program,run,.Replay,.some(ref table),.none,selection,settings,format,ref mut value,ref mut at)}
            case .some(_):{.err(errors::absent(10,0))}
        }}
        case .none:{switch(executable){
            case .some(route):{run_selected(owner,program,run,.Process,.none,.some(ref route),selection,settings,format,ref mut value,ref mut at)}
            case .none:{if(interactive){
                run_selected(owner,program,run,.Console,.none,.none,selection,settings,format,ref mut value,ref mut at)
            }else{.ok(.none)}}
        }}
    };
    let Option<engine::Output> publish=switch(execution){
        case .ok(v):{v}case .err(e):{problem=e;.none}
    };
    if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
        return failure(format,running,errors::absent(5,0));
    }
    if(problem.kind!=0){
        return switch(root){
            case .some(project_root):{located_failure(format,running,project_root,source_count,problem,at)}
            case .none:{failure(format,running,problem)}
        };
    }
    return switch(publish){
        case .some(output):{configured::publish(format,value,ref output,settings,0)}
        case .none:{if(interactive){0}else{render::selected_outcome(format,running,false,value,errors::absent(0,0),0)}}
    };
}

@effects(filesystem)
fn Result<Option<engine::Output>,errors::Error> run_selected(ref mut engine::Engine owner,usize program,
    ref runs::RunConfig run,Dispatch route,Option<ref replies::Replies> responses,Option<ref adapters::Route> executable,
    binary::Selection selection,
    configured::Selection settings,render::Format format,ref mut i64 value,ref mut sources::Span at){
    let bool emits=switch(engine::host_program_emits(owner,program)){
        case .ok(v):{v}case .err(e):{return .err(engine_error(e,false));}
    };
    if(emits && render::text_mode(format)){return .err(errors::absent(10,0));}
    if(settings.output_file!=0 && !emits){return .err(errors::absent(19,0));}
    if(unsafe{bc_cli_enable_cancel()}==0){return .err(errors::absent(5,0));}
    let usize instance=prepare_guest(owner,program,run,selection)?;
    var errors::Error problem=errors::absent(0,0);
    let Option<engine::Output> publish=switch(complete(owner,instance,route,responses,executable)){
        case .ok(v):{*value=v;switch(detach_output(owner,instance,emits)){
            case .ok(output):{output}case .err(e):{problem=e;.none}
        }}
        case .err(e):{problem=e.code;*at=e.at;.none}
    };
    if(!engine::destroy_instance(owner,instance).is_ok){return .err(errors::absent(5,0));}
    if(problem.kind!=0){return .err(problem);}
    return .ok(publish);
}

fn Result<Option<engine::Output>,errors::Error> detach_output(ref mut engine::Engine owner,usize instance,bool emits){
    if(!emits){return .ok(.none);}
    return switch(engine::take_output(owner,instance)){
        case .ok(output):{.ok(.some(output))}
        case .err(e):{.err(engine_error(e,false))}
    };
}

@effects(filesystem)
fn Result<usize,errors::Error> prepare_guest(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,
    binary::Selection selection){
    if(!binary::specified(selection)){
        return switch(engine::prepare_scalar_host(owner,program,run)){
            case .ok(v):{.ok(v)}case .err(e):{.err(engine_error(e,false))}
        };
    }
    let limits::RunLimits bounds=runs::run_limits(run);
    let usize limit=if(bounds.input_bytes<bounds.memory_bytes){bounds.input_bytes}else{bounds.memory_bytes};
    let input::Snapshot payload=binary::read_with_limit(selection,limit,bounds.deadline_ms)?;
    return switch(engine::prepare_input_host(owner,program,run,ref payload)){
        case .ok(v):{.ok(v)}
        case .err(e):{.err(if(e.status==1){errors::absent(10,0)}else{engine_error(e,false)})}
    };
}

pub fn Result<i64,diagnostics::Error> complete(ref mut engine::Engine owner,usize instance,Dispatch route,
    Option<ref replies::Replies> responses,Option<ref adapters::Route> executable){
    while(true){
        let engine::Event event=switch(next(owner,instance,route,responses,executable)){
            case .ok(v):{v}case .err(e):{return .err(diagnostics::absent(e));}
        };
        if(event.kind==0 || (pure(route) && event.kind==4)){continue;}
        if(event.kind==1){return .ok(event.value);}
        if(event.kind==3){return .err(diagnostics::absent(errors::absent(errors::cancelled_kind(),0)));}
        if(event.diagnostic.code.kind!=0){return .err(event.diagnostic);}
        return .err(diagnostics::absent(errors::absent(11,0)));
    }
    return .err(diagnostics::absent(errors::absent(5,0)));
}

fn Result<engine::Event,errors::Error> next(ref mut engine::Engine owner,usize instance,Dispatch route,
    Option<ref replies::Replies> responses,Option<ref adapters::Route> executable){
    let engine::Event state=step(owner,instance)?;
    if(state.kind!=4 || pure(route)){return .ok(state);}
    if(unsafe{bc_cli_cancel_requested()}!=0){return step(owner,instance);}
    return switch(route){
        case .Pure:{.ok(state)}
        case .Replay:{switch(responses){
            case .some(table):{
                let Result<engine::Event,adapter::Error> result=replies::dispatch(table,owner,instance);
                finish_dispatch(owner,instance,result)
            }
            case .none:{.err(errors::absent(11,0))}
        }}
        case .Process:{switch(executable){
            case .some(process_route):{child::dispatch(owner,instance,process_route)}
            case .none:{.err(errors::absent(11,0))}
        }}
        case .Console:{
            let Result<engine::Event,adapter::Error> result=console::dispatch(owner,instance);
            finish_dispatch(owner,instance,result)
        }
    };
}

fn Result<engine::Event,errors::Error> finish_dispatch(ref mut engine::Engine owner,usize instance,
    Result<engine::Event,adapter::Error> result){
    let u32 status=switch(result){
        case .ok(v):{return .ok(v);}case .err(e):{e.status}
    };
    // The read or claim can observe expiry before the next step records it.
    if(status==11 || status==5){
        let engine::Event checked=step(owner,instance)?;
        if(checked.kind!=4){return .ok(checked);}
    }
    return .err(status_error(status,false));
}

fn Result<engine::Event,errors::Error> step(ref mut engine::Engine owner,usize instance){
    let Result<engine::Event,engine::Error> action=if(unsafe{bc_cli_cancel_requested()}!=0){
        engine::cancel_ready(owner,instance)
    }else{
        engine::step_instance(owner,instance,4096)
    };
    return switch(action){case .ok(v):{.ok(v)}case .err(e):{.err(engine_error(e,false))}};
}

pub fn errors::Error engine_error(engine::Error problem,bool compiling){
    if(problem.diagnostic.code.kind!=0){return problem.diagnostic.code;}
    return status_error(problem.status,compiling);
}
fn errors::Error status_error(u32 status,bool compiling){
    if(status==5 || status==11){return errors::absent(11,0);}
    if(status==6){return errors::absent(15,0);}
    if(status==8){return errors::absent(if(compiling){4}else{errors::memory_limit_kind()},0);}
    return errors::absent(5,0);
}

@effects(console)
fn i32 failure(render::Format format,bool running,errors::Error error){
    return render::selected_outcome(format,running,true,0,error,0);
}
