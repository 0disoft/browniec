module cli_test_project;

import anchored_source_loader as anchored;
import cli_engine_diagnostics as engine_diagnostics;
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
import runtime_policy_json as json;
import runtime_policy_limits as limits;
import runtime_run_config as runs;
import source_snapshot as sources;
import static_image as images;
import worker_project_broker as broker;
import worker_project_wire as wire;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import std::text as text;
import std::vec as vec;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

struct Options { usize policy; usize run; usize catalog_file; usize replies_file; bool v2; bool isolated; bool report; }

fn Result<Options,usize> options(usize argc){
    if(argc<8 || argc>15){return .err(0);}
    var Options selected=Options{.policy=0,.run=0,.catalog_file=0,.replies_file=0,.v2=false,.isolated=false,.report=false};
    var usize at=4;
    while(at<argc){
        var u8[16] arg=[0;16];
        let usize size=switch(process::arg(at,ref mut arg)){case .ok(v):{v}case .err(_):{return .err(0);}};
        let ref u8[] flag=ref arg[..size];
        if(!selected.v2 && lexer::equal(flag,b"--cases-v2")){
            selected.v2=true;at+=1;continue;
        }
        if(!selected.isolated && lexer::equal(flag,b"--isolated")){
            selected.isolated=true;at+=1;continue;
        }
        if(!selected.report && lexer::equal(flag,b"--report-json")){
            selected.report=true;at+=1;continue;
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
       (!selected.v2 && selected.catalog_file!=0 && selected.replies_file==0) ||
       (selected.report && !selected.isolated)){return .err(0);}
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
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"cases",e);}
    };
    let ref u8[] data=files::view(ref case_file);
    var vec::Vec<cases::Case> rows=vec::empty<cases::Case>();
    var bytes::Buffer decoded=bytes::empty();
    if(flags.v2){
        var usize error_row=0;
        switch(cases::parse_json(data,ref mut rows,ref mut decoded,ref mut error_row)){
            case .ok(_):{}
            case .err(e):{return report_error(flags.report,error_row,"cases",replies::problem(e));}
        };
        var usize at=0;
        while(at<vec::len<cases::Case>(ref rows)){
            let ref cases::Case item=vec::at<cases::Case>(ref rows,at);
            let bool fixture=item.fixture.end!=item.fixture.begin;
            if((flags.catalog_file==0 && fixture) || (flags.catalog_file!=0 && !fixture && flags.replies_file==0)){
                return report_error(flags.report,at+1,"cases",usage);
            }
            at+=1;
        }
    }else{
        discard switch(cases::parse(data,ref mut rows)){
            case .ok(v):{v}case .err(row):{return report_error(flags.report,row,"cases",if(row==0){errors::absent(15,0)}else{usage});}
        };
    }
    let ref u8[] case_data=if(flags.v2){bytes::view(ref decoded)}else{data};
    if(flags.isolated){return isolated_batch(flags,case_data,ref rows);}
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
        case .ok(v):{v}case .err(e):{return failure(engine_diagnostics::host_error(e,false));}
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
        case .err(e):{return configured::project_failure(.Text,true,ref project,ref root,engine_diagnostics::configured_error(e,true,0),e.diagnostic.at,0);}
    };
    let engine::PreviewEntry entry=switch(engine::preview_entry(ref owner,program)){
        case .ok(v):{v}case .err(e):{return failure(engine_diagnostics::host_error(e,false));}
    };
    return run_cases(ref mut owner,program,ref run,case_data,ref rows,.none,.none,[0;8],flags.v2,entry.tagged);
}

@effects(console,filesystem)
fn i32 isolated_batch(Options flags,ref u8[] data,ref vec::Vec<cases::Case> rows){
    let files::File policy_file=switch(files::open(flags.policy,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let ref u8[] policy_bytes=files::view(ref policy_file);
    let policies::Policy policy=switch(configuration::parse_policy(policy_bytes)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let files::File run_file=switch(files::open(flags.run,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let ref u8[] run_bytes=files::view(ref run_file);
    let runs::RunConfig run=switch(configuration::parse_run(run_bytes,ref policy)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let bool host=flags.catalog_file!=0;
    let broker::Selection selected=switch(broker::selection(.Text,true,
        configured::Selection{.policy_file=flags.policy,.run_file=flags.run,.output_file=0,.output_text=false},
        binary::Selection{.argument=0,.stdin=false},ref policy,ref run,host)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let u8[28] worker=broker::worker_configuration(policies::worker_limits(ref policy));
    if(!host){return isolated_rows(flags.report,selected,ref worker,policy_bytes,run_bytes,b"",data,rows,ref run,.none,.none,[0;8]);}
    let files::File catalog_file=switch(files::open(flags.catalog_file,catalog::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    let ref u8[] raw=files::view(ref catalog_file);
    let catalog::Catalog imports=switch(catalog::parse(raw)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",configuration::catalog_failure(e));}
    };
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",configuration::catalog_failure(e));}
    };
    if(flags.replies_file==0){
        return isolated_rows(flags.report,selected,ref worker,policy_bytes,run_bytes,raw,data,rows,ref run,.some(ref imports),.none,digest);
    }
    let replies::Replies table=switch(replies::read(flags.replies_file,ref imports,digest)){
        case .ok(v):{v}case .err(e):{return report_error(flags.report,0,"prepare",e);}
    };
    return isolated_rows(flags.report,selected,ref worker,policy_bytes,run_bytes,raw,data,rows,ref run,.some(ref imports),.some(ref table),digest);
}

@effects(console,filesystem)
fn i32 isolated_rows(bool report,broker::Selection selected,ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,
    ref u8[] imports,ref u8[] data,ref vec::Vec<cases::Case> rows,ref runs::RunConfig run,
    Option<ref catalog::Catalog> binding,Option<ref replies::Replies> table,u32[8] digest){
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(2,ref mut path)){
        case .ok(v):{v}case .err(_):{return report_error(report,0,"prepare",errors::absent(10,0));}
    };
    var bytes::Buffer metadata=bytes::empty();
    var anchored::Root root=switch(projects::open_manifest(ref path[..length],ref mut metadata)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let ref u8[] raw=bytes::view(ref metadata)[..anchored::manifest_bytes(ref root)];
    let manifest::Project project=switch(projects::parse_manifest(ref root,raw)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let sources::Snapshot snapshot=switch(broker::prepare(ref project,ref mut root,selected,runs::module_name(run),
        runs::function_name(run),true,if(imports.len==0){.none}else{.some(run)})){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    if(unsafe{bc_cli_enable_cancel()}==0){return report_error(report,0,"prepare",errors::absent(5,0));}
    let usize count=vec::len<cases::Case>(rows);
    var bytes::Buffer frame=bytes::empty();
    var wire::BatchLayout batch=wire::empty_batch();
    var usize i=0;
    while(i<count){
        let usize row=i+1;
        if(unsafe{bc_cli_cancel_requested()}!=0){return report_error(report,row,"worker",errors::absent(errors::cancelled_kind(),0));}
        let ref cases::Case item=vec::at<cases::Case>(rows,i);
        var i32 code=0;
        if(item.fixture.end!=item.fixture.begin){
            code=switch(binding){
                case .some(v):{
                    let replies::Replies local=switch(replies::read_path(cases::view(data,item.fixture),v,digest)){
                        case .ok(v):{v}case .err(e):{return report_error(report,row,"fixture",e);}
                    };
                    isolated_case(report,ref mut frame,ref mut batch,raw,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,
                        imports,data,item,row,run,binding,.some(ref local))
                }
                case .none:{report_error(report,row,"fixture",errors::absent(10,0))}
            };
        }else{
            code=isolated_case(report,ref mut frame,ref mut batch,raw,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,
                imports,data,item,row,run,binding,table);
        }
        if(code!=0){return code;}
        i+=1;
    }
    return if(report){report_summary(count)}else{passed(count)};
}

@effects(console,filesystem)
fn i32 isolated_case(bool report,ref mut bytes::Buffer frame,ref mut wire::BatchLayout batch,ref u8[] raw,ref manifest::Project project,ref sources::Snapshot snapshot,broker::Selection selected,
    ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,ref u8[] imports,ref u8[] data,
    ref cases::Case item,usize row,ref runs::RunConfig run,Option<ref catalog::Catalog> binding,
    Option<ref replies::Replies> table){
    let bool input_selected=has_input(item);
    if(imports.len==0 && !input_selected){return report_error(report,row,"input",errors::absent(10,0));}
    let input::Snapshot payload=switch(read_payload(data,item,selected.input_limit,selected.input_deadline_ms)){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"input",e);}
    };
    let broker::Reply reply=switch(broker::invoke_case(frame,batch,raw,project,snapshot,selected,worker,policy_bytes,run_bytes,
        imports,run,binding,table,input_selected,input::view(ref payload))){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"worker",e);}
    };
    let wire::Outcome result=broker::outcome(ref reply);
    let errors::Error e=result.value.error;
    if(unsafe{bc_cli_cancel_requested()}!=0 || e.kind==errors::cancelled_kind()){
        return report_error(report,row,"worker",errors::absent(errors::cancelled_kind(),0));
    }
    if(report){return report_comparison(item,data,broker::output(ref reply),row,result);}
    if(e.kind==errors::deadline_kind()){return case_failure(row,e);}
    if(e.kind!=0 && result.profile==0){
        if(!row_prefix(row)){return 7;}
        return render::project_failure(.Text,true,e,snapshot,result.span,result.profile);
    }
    let i32 code=compare_result(Outcome{.value=result.value.value,.error=e.kind},item,row);
    if(code!=0){
        if(code==1 && e.kind!=0 && e.location!=errors::absent_location() &&
           render::project_failure(.Text,true,e,snapshot,result.span,result.profile)==7){return 7;}
        return code;
    }
    if(e.kind!=0 || !item.check_output){return 0;}
    return compare_output(cases::view(data,item.output),broker::output(ref reply),row);
}

fn Result<usize,bytes::BufferError> report_location(ref mut bytes::Buffer out,errors::Error e,sources::Span span){
    if(span.source!=sources::no_source().source){
        discard bytes::append(out,b"{\"source_index\":")?;
        discard bytes::append_usize(out,span.source)?;
        discard bytes::append(out,b",\"start\":")?;
        discard bytes::append_usize(out,span.start)?;
        discard bytes::append(out,b",\"end\":")?;
        discard bytes::append_usize(out,span.end)?;
        return bytes::append(out,b"}");
    }
    if(e.location==errors::instruction_location()){
        discard bytes::append(out,b"{\"instruction_index\":")?;
        discard bytes::append_usize(out,e.offset)?;
        return bytes::append(out,b"}");
    }
    if(e.location!=errors::absent_location()){
        discard bytes::append(out,b"{\"byte_offset\":")?;
        discard bytes::append_usize(out,e.offset)?;
        return bytes::append(out,b"}");
    }
    return bytes::append(out,b"null");
}

fn Result<bytes::Buffer,bytes::BufferError> encode_report(usize row,ref str stage,i32 exit,ref str kind,
    errors::Error e,sources::Span span,Option<usize> output_byte){
    var bytes::Buffer out=bytes::with_capacity(256)?;
    discard bytes::append(ref mut out,b"{\"schema\":\"browniec.test-project-report/v1\",\"row\":")?;
    if(row==0){discard bytes::append(ref mut out,b"null")?;}
    else{discard bytes::append_usize(ref mut out,row)?;}
    discard bytes::append(ref mut out,b",\"stage\":\"")?;
    discard bytes::append(ref mut out,text::as_bytes(stage))?;
    discard bytes::append(ref mut out,b"\",\"exit_code\":")?;
    discard bytes::append_i64(ref mut out,exit as i64)?;
    discard bytes::append(ref mut out,b",\"error\":")?;
    if(kind.len==0){discard bytes::append(ref mut out,b"null")?;}
    else{
        discard bytes::append(ref mut out,b"\"")?;
        discard bytes::append(ref mut out,text::as_bytes(kind))?;
        discard bytes::append(ref mut out,b"\"")?;
    }
    discard bytes::append(ref mut out,b",\"location\":")?;
    discard report_location(ref mut out,e,span)?;
    switch(output_byte){
        case .some(offset):{
            discard bytes::append(ref mut out,b",\"output_byte\":")?;
            discard bytes::append_usize(ref mut out,offset)?;
        }
        case .none:{}
    };
    discard bytes::append(ref mut out,b"}\n")?;
    return .ok(out);
}

@effects(console)
fn i32 write_report(usize row,ref str stage,i32 exit,ref str kind,errors::Error e,sources::Span span,
    Option<usize> output_byte){
    let bytes::Buffer report=switch(encode_report(row,stage,exit,kind,e,span,output_byte)){
        case .ok(v):{v}case .err(_):{return 7;}
    };
    let ref u8[] view=bytes::view(ref report);
    return switch(io::write_bytes(view)){case .ok(n):{if(n==view.len){exit}else{7}}case .err(_):{7}};
}

@effects(console)
fn i32 report_error(bool enabled,usize row,ref str stage,errors::Error e){
    if(!enabled){return if(row==0){failure(e)}else{case_failure(row,e)};}
    return write_report(row,stage,render::exit_code(e.kind),render::kind(e.kind),e,sources::no_source(),.none);
}

@effects(console)
fn i32 report_summary(usize count){
    return if(io::write("{\"schema\":\"browniec.test-project-report/v1\",\"passed\":").is_ok &&
        io::write_usize(count).is_ok && io::write("}\n").is_ok){0}else{7};
}

@effects(console)
fn i32 report_comparison(ref cases::Case item,ref u8[] data,ref u8[] output,usize row,wire::Outcome outcome){
    let errors::Error e=outcome.value.error;
    if(e.kind!=0 && (outcome.compile_failure || outcome.profile==0 || e.kind==errors::deadline_kind())){
        let ref str stage=if(outcome.compile_failure){"compile"}else{"worker"};
        return write_report(row,stage,render::exit_code(e.kind),render::kind(e.kind),e,outcome.span,.none);
    }
    if(!result_matches(Outcome{.value=outcome.value.value,.error=e.kind},item)){
        let ref str kind=if(e.kind==0){"result_mismatch"}else{render::kind(e.kind)};
        return write_report(row,"result",1,kind,e,outcome.span,.none);
    }
    let errors::Error absent=errors::absent(0,0);
    if(e.kind==0 && item.check_output){
        let ref u8[] expected=cases::view(data,item.output);
        let usize offset=cases::output_prefix(expected,output);
        if(offset!=expected.len/2 || offset!=output.len){
            return write_report(row,"output",1,"output_mismatch",absent,sources::no_source(),.some(offset));
        }
    }
    return write_report(row,"pass",0,"",absent,sources::no_source(),.none);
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
    return passed(count);
}

@effects(console)
fn i32 passed(usize count){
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
    let limits::RunLimits bounds=runs::run_limits(run);
    return read_payload(data,item,configured::input_ceiling(bounds),bounds.deadline_ms);
}

fn bool has_input(ref cases::Case item){return switch(item.input){case .None:{false}case .File:{true}case .Stdin:{true}};}

@effects(filesystem)
fn Result<input::Snapshot,errors::Error> read_payload(ref u8[] data,ref cases::Case item,usize limit,usize deadline){
    return switch(item.input){
        case .None:{binary::snapshot(b"",limit)}
        case .File:{
            let files::File file=files::open_path(cases::view(data,item.path),limit,render::input_limit_kind())?;
            binary::snapshot(files::view(ref file),limit)
        }
        case .Stdin:{binary::read_with_limit(binary::Selection{.argument=0,.stdin=true},limit,deadline)}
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
    let bool selected=has_input(item);
    let usize instance=switch(prepare(owner,program,run,value,selected,host,tagged)){
        case .ok(v):{v}case .err(e):{return case_failure(row,engine_diagnostics::host_error(e,false));}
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
    let i32 code=compare_result(result,item,row);
    if(code!=0 || result.error!=0 || !item.check_output){return code;}
    let ref u8[] actual=switch(engine::preview_output(owner,instance)){
        case .ok(v):{v}case .err(e):{return case_failure(row,engine_diagnostics::host_error(e,false));}
    };
    return compare_output(cases::view(data,item.output),actual,row);
}

fn bool result_matches(Outcome result,ref cases::Case item){
    if(item.error==0){return result.error==0 && result.value==item.value;}
    return result.error!=0 &&
        lexer::equal(text::as_bytes(render::kind(result.error)),text::as_bytes(render::kind(item.error)));
}

@effects(console)
fn i32 compare_result(Outcome result,ref cases::Case item,usize row){
    if(!result_matches(result,item)){
        if(!row_prefix(row) || !io::write_stderr("expected ").is_ok || !write_result(item.value,item.error) ||
            !io::write_stderr(", got ").is_ok || !write_result(result.value,result.error) ||
            !io::write_stderr("\n").is_ok){return 7;}
        return 1;
    }
    return 0;
}

@effects(console)
fn i32 compare_output(ref u8[] expected,ref u8[] actual,usize row){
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
