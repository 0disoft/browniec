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
import cli_test_project_report as reports;
import errors as errors;
import host_catalog as catalog;
import host_wire as le;
import lexer as lexer;
import project_manifest as manifest;
import render as render;
import runtime_engine as engine;
import runtime_clock as clock;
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
@ffi_borrow(data) @ffi_borrow(reply)
unsafe extern C fn usize bc_project_batch_input(ptr u8 data,usize length,ptr mut u8 reply,usize capacity);
@ffi_borrow(request) @ffi_borrow(configuration) @ffi_borrow(bounds) @ffi_borrow(state) @ffi_borrow(active) @ffi_borrow(cases) @ffi_borrow(run) @ffi_borrow(binding) @ffi_borrow(fallback) @ffi_borrow(snapshot) @ffi_borrow(data) @ffi_borrow(result) @ffi_borrow(written) @ffi_borrow(starts)
unsafe extern C fn u32 bc_project_batch_invoke(ptr u8 request,usize length,ptr u8 configuration,
    ptr u8 bounds,usize bound_count,u32 output,usize output_limit,usize rows,ptr mut void state,
    ptr mut void active,ptr void cases,ptr void run,ptr void binding,ptr void fallback,ptr void snapshot,
    ptr u8 data,ptr mut u8 result,usize capacity,ptr mut usize written,ptr mut usize starts);


const u8 stage_cases=0;
const u8 stage_prepare=1;
const u8 stage_fixture=2;
const u8 stage_input=3;
const u8 stage_worker=4;
const u8 stage_compile=5;
const u8 stage_run=6;
const u8 stage_result=7;
const u8 stage_output=8;

struct BatchStats { usize starts; usize compiles; u8 stage; reports::Timing timing; }

fn BatchStats batch_stats(bool timed){
    return BatchStats{.starts=0,.compiles=0,.stage=stage_cases,
        .timing=reports::Timing{.enabled=timed,.pack=0,.ready=0,.input=0,.rows=0}};
}
fn usize elapsed(usize start){
    let usize end=clock::now();
    return if(end>=start){end-start}else{0};
}

struct Options { usize policy; usize run; usize catalog_file; usize replies_file; bool v2; bool isolated; bool reuse; bool metrics; bool timed; u8 report; }

fn Result<Options,usize> options(usize argc){
    if(argc<8 || argc>17){return .err(0);}
    var Options selected=Options{.policy=0,.run=0,.catalog_file=0,.replies_file=0,.v2=false,.isolated=false,.reuse=false,.metrics=false,.timed=false,.report=0};
    var usize at=4;
    while(at<argc){
        var u8[24] arg=[0;24];
        let usize size=switch(process::arg(at,ref mut arg)){case .ok(v):{v}case .err(_):{return .err(0);}};
        let ref u8[] flag=ref arg[..size];
        if(!selected.v2 && lexer::equal(flag,b"--cases-v2")){
            selected.v2=true;at+=1;continue;
        }
        if(!selected.isolated && lexer::equal(flag,b"--isolated")){
            selected.isolated=true;at+=1;continue;
        }
        if(!selected.reuse && lexer::equal(flag,b"--reuse-worker")){
            selected.reuse=true;at+=1;continue;
        }
        if(!selected.metrics && lexer::equal(flag,b"--batch-timings")){
            selected.metrics=true;selected.timed=true;at+=1;continue;
        }
        if(!selected.metrics && lexer::equal(flag,b"--batch-metrics")){
            selected.metrics=true;at+=1;continue;
        }
        if(selected.report==0 && lexer::equal(flag,b"--report-json")){
            selected.report=1;at+=1;continue;
        }
        if(selected.report==0 && lexer::equal(flag,b"--report-json-v2")){
            selected.report=2;at+=1;continue;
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
       ((selected.report==1 || selected.reuse || selected.metrics) && !selected.isolated) ||
       (selected.timed && !selected.reuse) || (selected.metrics && selected.report!=2)){return .err(0);}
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
    var BatchStats stats=batch_stats(flags.timed);
    let i32 status=execute(flags,ref mut stats);
    if(flags.metrics){
        let u8 code=stats.stage;
        let ref u8[] stage=if(code==stage_cases){b"cases"}else if(code==stage_prepare){b"prepare"}
            else if(code==stage_fixture){b"fixture"}else if(code==stage_input){b"input"}
            else if(code==stage_worker){b"worker"}else if(code==stage_compile){b"compile"}
            else if(code==stage_run){b"run"}else if(code==stage_output){b"output"}else{b"result"};
        if(!reports::write_metrics(stats.starts,stats.compiles,stage,flags.reuse,status,stats.timing)){return 7;}
    }
    return status;
}

@effects(console,filesystem)
fn i32 execute(Options flags,ref mut BatchStats stats){
    let errors::Error usage=errors::absent(10,0);
    let reports::Mode report=if(flags.report==1){.JsonV1}else if(flags.report==2){.JsonV2}else{.Text};
    let files::File case_file=switch(files::open(3,65536,usage.kind)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"cases",e);}
    };
    let ref u8[] data=files::view(ref case_file);
    var vec::Vec<cases::Case> rows=vec::empty<cases::Case>();
    var bytes::Buffer decoded=bytes::empty();
    if(flags.v2){
        var usize error_row=0;
        switch(cases::parse_json(data,ref mut rows,ref mut decoded,ref mut error_row)){
            case .ok(_):{}
            case .err(e):{return report_error(report,error_row,"cases",replies::problem(e));}
        };
        var usize at=0;
        while(at<vec::len<cases::Case>(ref rows)){
            let ref cases::Case item=vec::at<cases::Case>(ref rows,at);
            let bool fixture=item.fixture.end!=item.fixture.begin;
            if((flags.catalog_file==0 && fixture) || (flags.catalog_file!=0 && !fixture && flags.replies_file==0)){
                return report_error(report,at+1,"cases",usage);
            }
            at+=1;
        }
    }else{
        discard switch(cases::parse(data,ref mut rows)){
            case .ok(v):{v}case .err(row):{return report_error(report,row,"cases",if(row==0){errors::absent(15,0)}else{usage});}
        };
    }
    let ref u8[] case_data=if(flags.v2){bytes::view(ref decoded)}else{data};
    if(flags.isolated){
        stats.stage=stage_prepare;
        return isolated_batch(flags,case_data,ref rows,report,stats);
    }
    let policies::Policy ceiling=switch(configuration::read_policy(flags.policy)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let runs::RunConfig run=switch(configuration::read_run(flags.run,ref ceiling)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(2,ref mut path)){
        case .ok(v):{v}case .err(_):{return report_error(report,0,"prepare",usage);}
    };
    var bytes::Buffer metadata=bytes::empty();
    var anchored::Root root=switch(projects::open_manifest(ref path[..length],ref mut metadata)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let manifest::Project project=switch(projects::parse_manifest(ref root,bytes::view(ref metadata))){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",engine_diagnostics::host_error(e,false));}
    };
    if(flags.catalog_file!=0){
        let catalog::Catalog imports=switch(configuration::read_catalog(flags.catalog_file)){
            case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
        };
        let u32[8] digest=switch(catalog::digest(ref imports)){
            case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",configuration::catalog_failure(e));}
        };
        let Option<replies::Replies> fallback=if(flags.replies_file==0){.none}else{
            switch(replies::read(flags.replies_file,ref imports,digest)){
                case .ok(v):{.some(v)}case .err(e):{return report_error(report,0,"prepare",e);}
            }
        };
        let usize program=switch(engine::compile_anchored_project_host(ref mut owner,ref project,ref mut root,imports,ref digest,ref run)){
            case .ok(v):{v}case .err(e):{return compile_failure(report,ref project,ref root,e,true);}
        };
        return switch(fallback){
            case .none:{run_cases(ref mut owner,program,ref run,case_data,ref rows,.none,digest,flags.v2,false,report)}
            case .some(table):{run_cases(ref mut owner,program,ref run,case_data,ref rows,.some(ref table),digest,flags.v2,false,report)}
        };
    }
    let usize program=switch(engine::compile_anchored_project_output(
        ref mut owner,ref project,ref mut root,ref run,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}
        case .err(e):{return compile_failure(report,ref project,ref root,e,false);}
    };
    let engine::PreviewEntry entry=switch(engine::preview_entry(ref owner,program)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",engine_diagnostics::host_error(e,false));}
    };
    return run_cases(ref mut owner,program,ref run,case_data,ref rows,.none,[0;8],flags.v2,entry.tagged,report);
}

@effects(console)
fn i32 compile_failure(reports::Mode report,ref manifest::Project project,ref anchored::Root root,
    engine::Error e,bool host){
    let errors::Error problem=if(host){hosts::project_compile_error(e)}else{engine_diagnostics::configured_error(e,true,0)};
    if(!reports::enabled(report)){
        return configured::project_failure(.Text,true,project,root,problem,e.diagnostic.at,0);
    }
    let sources::Span span=if(e.diagnostic.at.source<manifest::count(project) && problem.location==0){
        e.diagnostic.at
    }else{sources::no_source()};
    return reports::write(report,0,"compile",render::exit_code(problem.kind),render::kind(problem.kind),
        problem,span,.none,.none);
}

@effects(console,filesystem)
fn i32 isolated_batch(Options flags,ref u8[] data,ref vec::Vec<cases::Case> rows,reports::Mode report,
    ref mut BatchStats stats){
    let files::File policy_file=switch(files::open(flags.policy,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let ref u8[] policy_bytes=files::view(ref policy_file);
    let policies::Policy policy=switch(configuration::parse_policy(policy_bytes)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let files::File run_file=switch(files::open(flags.run,json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let ref u8[] run_bytes=files::view(ref run_file);
    let runs::RunConfig run=switch(configuration::parse_run(run_bytes,ref policy)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let bool host=flags.catalog_file!=0;
    let broker::Selection selected=switch(broker::selection(.Text,true,
        configured::Selection{.policy_file=flags.policy,.run_file=flags.run,.output_file=0,.output_text=false},
        binary::Selection{.argument=0,.stdin=false},ref policy,ref run,host,false)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let u8[28] worker=broker::worker_configuration(policies::worker_limits(ref policy));
    if(!host){return isolated_rows(report,flags.reuse,selected,ref worker,policy_bytes,run_bytes,b"",data,rows,ref run,.none,.none,[0;8],stats);}
    let files::File catalog_file=switch(files::open(flags.catalog_file,catalog::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    let ref u8[] raw=files::view(ref catalog_file);
    let catalog::Catalog imports=switch(catalog::parse(raw)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",configuration::catalog_failure(e));}
    };
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",configuration::catalog_failure(e));}
    };
    if(flags.replies_file==0){
        return isolated_rows(report,flags.reuse,selected,ref worker,policy_bytes,run_bytes,raw,data,rows,ref run,.some(ref imports),.none,digest,stats);
    }
    let replies::Replies table=switch(replies::read(flags.replies_file,ref imports,digest)){
        case .ok(v):{v}case .err(e):{return report_error(report,0,"prepare",e);}
    };
    return isolated_rows(report,flags.reuse,selected,ref worker,policy_bytes,run_bytes,raw,data,rows,ref run,.some(ref imports),.some(ref table),digest,stats);
}

@effects(console,filesystem)
fn i32 isolated_rows(reports::Mode report,bool reuse,broker::Selection selected,ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,
    ref u8[] imports,ref u8[] data,ref vec::Vec<cases::Case> rows,ref runs::RunConfig run,
    Option<ref catalog::Catalog> binding,Option<ref replies::Replies> table,u32[8] digest,ref mut BatchStats stats){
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
    if(reuse){return reused_rows(report,selected,worker,raw,ref project,ref snapshot,policy_bytes,
        run_bytes,imports,data,rows,run,binding,table,digest,stats);}
    let usize count=vec::len<cases::Case>(rows);
    var bytes::Buffer frame=bytes::empty();
    var wire::BatchLayout batch=wire::empty_batch();
    var usize i=0;
    while(i<count){
        let usize row=i+1;
        stats.stage=stage_worker;
        if(unsafe{bc_cli_cancel_requested()}!=0){return report_error(report,row,"worker",errors::absent(errors::cancelled_kind(),0));}
        let ref cases::Case item=vec::at<cases::Case>(rows,i);
        var i32 code=0;
        if(item.fixture.end!=item.fixture.begin){
            stats.stage=stage_fixture;
            code=switch(binding){
                case .some(v):{
                    let replies::Replies local=switch(replies::read_path(cases::view(data,item.fixture),v,digest)){
                        case .ok(v):{v}case .err(e):{return report_error(report,row,"fixture",e);}
                    };
                    isolated_case(report,ref mut frame,ref mut batch,raw,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,
                        imports,data,item,row,run,binding,.some(ref local),stats)
                }
                case .none:{report_error(report,row,"fixture",errors::absent(10,0))}
            };
        }else{
            code=isolated_case(report,ref mut frame,ref mut batch,raw,ref project,ref snapshot,selected,worker,policy_bytes,run_bytes,
                imports,data,item,row,run,binding,table,stats);
        }
        if(code!=0){return code;}
        i+=1;
    }
    return if(reports::enabled(report)){reports::summary(report,count)}else{passed(count)};
}

@effects(console,filesystem)
fn i32 isolated_case(reports::Mode report,ref mut bytes::Buffer frame,ref mut wire::BatchLayout batch,ref u8[] raw,ref manifest::Project project,ref sources::Snapshot snapshot,broker::Selection selected,
    ref u8[] worker,ref u8[] policy_bytes,ref u8[] run_bytes,ref u8[] imports,ref u8[] data,
    ref cases::Case item,usize row,ref runs::RunConfig run,Option<ref catalog::Catalog> binding,
    Option<ref replies::Replies> table,ref mut BatchStats stats){
    stats.stage=stage_input;
    let bool input_selected=has_input(item);
    if(imports.len==0 && !input_selected){return report_error(report,row,"input",errors::absent(10,0));}
    let input::Snapshot payload=switch(read_payload(data,item,selected.input_limit,selected.input_deadline_ms)){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"input",e);}
    };
    stats.stage=stage_worker;
    var usize starts=0;
    let Result<broker::Reply,errors::Error> invoked=broker::invoke_case(frame,batch,raw,project,snapshot,selected,
        worker,policy_bytes,run_bytes,imports,run,binding,table,input_selected,input::view(ref payload),ref mut starts);
    stats.starts+=starts;
    let broker::Reply reply=switch(invoked){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"worker",e);}
    };
    if(broker::compile_observed(ref reply)){stats.compiles+=1;}
    return isolated_result(report,snapshot,data,item,row,broker::outcome(ref reply),broker::output(ref reply),ref mut stats.stage);
}

@effects(console)
fn i32 isolated_result(reports::Mode report,ref sources::Snapshot snapshot,ref u8[] data,
    ref cases::Case item,usize row,wire::Outcome result,ref u8[] actual_output,ref mut u8 stage){
    *stage=stage_worker;
    let errors::Error e=result.value.error;
    if(unsafe{bc_cli_cancel_requested()}!=0 || e.kind==errors::cancelled_kind()){
        return report_error(report,row,"worker",errors::absent(errors::cancelled_kind(),0));
    }
    if(reports::enabled(report)){
        if(e.kind!=0 && (result.compile_failure || result.profile==0 ||
           (!reports::v2(report) && e.kind==errors::deadline_kind()))){
            return isolated_worker_failure(report,snapshot,row,result,stage);
        }
        let Outcome actual=Outcome{.value=result.value.value,.error=e.kind};
        let Option<usize> difference=if(compare_bytes(actual,item)){
            cases::output_difference(cases::view(data,item.output),actual_output)
        }else{.none};
        *stage=if(!result_matches(actual,item)){
            if(e.kind!=0){stage_run}else{stage_result}
        }else{switch(difference){case .some(_):{stage_output}case .none:{stage_result}}};
        return report_comparison(report,item,row,actual,e,result.span,difference);
    }
    if(e.kind==errors::deadline_kind()){return case_failure(row,e);}
    if(e.kind!=0 && result.profile==0){
        return isolated_worker_failure(report,snapshot,row,result,stage);
    }
    let i32 code=compare_result(Outcome{.value=result.value.value,.error=e.kind},item,row);
    if(code!=0){
        if(code==1 && e.kind!=0 && e.location!=errors::absent_location() &&
           render::project_failure(.Text,true,e,snapshot,result.span,result.profile)==7){return 7;}
        return code;
    }
    if(e.kind!=0 || !item.check_output){return 0;}
    return compare_output(cases::view(data,item.output),actual_output,row);
}

@effects(console)
fn i32 isolated_worker_failure(reports::Mode report,ref sources::Snapshot snapshot,usize row,
    wire::Outcome result,ref mut u8 stage){
    let errors::Error error=result.value.error;
    if(result.compile_failure){*stage=stage_compile;}
    if(reports::enabled(report)){
        return reports::write(report,row,if(result.compile_failure){"compile"}else{"worker"},
            render::exit_code(error.kind),render::kind(error.kind),error,result.span,.none,.none);
    }
    if(!row_prefix(row)){return 7;}
    return render::project_failure(.Text,true,error,snapshot,result.span,result.profile);
}

struct BatchProgress {
    reports::Mode report; broker::Selection selected; u32[8] digest;
    u8[32] bounds; usize bound_count; usize data_bytes;
    usize row; bool hosted; bool compiled; bool stopped; i32 code; u8 stage;
    bool timed; usize sent; usize ready; usize input_ticks; usize row_ticks;
}

@effects(console,filesystem)
fn usize batch_exchange(ref mut BatchProgress step,ref mut vec::Vec<replies::Replies> active,
    ref vec::Vec<cases::Case> rows,ref runs::RunConfig run,ref catalog::Catalog binding,
    ref replies::Replies fallback,ref sources::Snapshot snapshot,ptr u8 case_data,
    ptr u8 request,usize length,ptr mut u8 response,usize capacity){
    if(step.stopped || length<4 || length>wire::batch_request_limit() || capacity!=1+wire::batch_payload_limit()){
        return 0;
    }
    let ref u8[] raw=unsafe{byte_slice::from_raw_parts(ref length,request,length)};
    if(le::read_u32(raw[..4])!=wire::batch_next() as usize){
        if(step.row==0 || !step.hosted){return 0;}
        let limits::RunLimits limits=runs::run_limits(run);
        if(length-4>limits.host_request_bytes){return 0;}
        let usize reply_limit=if(limits.host_response_bytes<capacity-1){1+limits.host_response_bytes}else{capacity};
        let ref replies::Replies table=if(vec::len<replies::Replies>(active)!=0){
            vec::at<replies::Replies>(active,0)
        }else{fallback};
        return broker::respond_host(binding,run,table,request,length,response,reply_limit);
    }
    let usize data_bytes=step.data_bytes;
    let ref u8[] data=if(data_bytes==0){b""}else{unsafe{byte_slice::from_raw_parts(ref data_bytes,case_data,data_bytes)}};
    // Measure in the parent. Host callbacks fall inside their row's round trip.
    if(step.timed){
        if(step.compiled){step.row_ticks+=elapsed(step.sent);}
        else{step.ready=elapsed(step.sent);}
    }
    if(!step.compiled){
        if(length!=4){return 0;}
        step.compiled=true;
    }else{
        if(step.row==0){return 0;}
        let u8[32] bounds=step.bounds;
        let usize count=step.bound_count;
        let wire::ResultFrame frame=switch(wire::parse_frame(raw[4..],true,ref bounds[..count],
            step.selected.output,step.selected.output_limit)){
            case .ok(v):{v}case .err(_):{return 0;}
        };
        if(frame.outcome.compile_failure){return 0;}
        let usize row=step.row;
        var u8 stage=step.stage;
        let i32 code=isolated_result(step.report,snapshot,data,vec::at<cases::Case>(rows,row-1),row,
            frame.outcome,raw[4+frame.output_start..],ref mut stage);
        step.stage=stage;
        step.code=code;
    }
    var usize available=capacity;
    let ref mut u8[] reply=unsafe{byte_slice::from_raw_parts_mut(ref mut available,response,capacity)};
    if(step.code!=0 || step.row==vec::len<cases::Case>(rows)){return stop_batch(step,reply);}
    let usize row=step.row+1;
    let ref cases::Case item=vec::at<cases::Case>(rows,row-1);
    discard vec::pop<replies::Replies>(active);
    if(step.hosted && item.fixture.end!=item.fixture.begin){
        step.stage=stage_fixture;
        let replies::Replies table=switch(replies::read_path(cases::view(data,item.fixture),binding,step.digest)){
            case .ok(v):{v}
            case .err(e):{
                step.code=report_error(step.report,row,"fixture",e);
                return stop_batch(step,reply);
            }
        };
        if(!vec::push<replies::Replies>(active,table).is_ok){
            step.code=report_error(step.report,row,"fixture",errors::absent(15,0));
            return stop_batch(step,reply);
        }
    }
    step.stage=stage_input;
    if(!step.hosted && !has_input(item)){
        step.code=report_error(step.report,row,"input",errors::absent(10,0));
        return stop_batch(step,reply);
    }
    let usize started=if(step.timed){clock::now()}else{0};
    let usize limit=step.selected.input_limit;
    let usize size=switch(pack_input(data,item,if(limit<wire::batch_payload_limit()){limit}else{wire::batch_payload_limit()},
        step.selected.input_deadline_ms,reply)){
        case .ok(v):{v}
        case .err(e):{
            step.code=report_error(step.report,row,"input",e);
            return stop_batch(step,reply);
        }
    };
    if(size==0){return 0;}
    step.row=row;
    if(step.timed){
        step.input_ticks+=elapsed(started);
        step.sent=clock::now();
    }
    return size;
}

// File already owns a bounded snapshot. Only the worker needs an Instance input.
@effects(filesystem)
fn Result<usize,errors::Error> pack_input(ref u8[] data,ref cases::Case item,usize limit,usize deadline,ref mut u8[] reply){
    if(!has_input(item)){reply[0]=1;return .ok(1);}
    let bool stdin=switch(item.input){case .None:{false}case .File:{false}case .Stdin:{true}};
    let files::File file=(if(stdin){files::open_stdin(limit,render::input_limit_kind(),deadline)}
        else{files::open_path(cases::view(data,item.path),limit,render::input_limit_kind())})?;
    let ref u8[] payload=files::view(ref file);
    if(payload.len>limit){return .err(errors::absent(render::input_limit_kind(),0));}
    return .ok(unsafe{bc_project_batch_input(payload as ptr u8,payload.len,reply as ptr mut u8,reply.len)});
}

fn usize stop_batch(ref mut BatchProgress step,ref mut u8[] reply){
    step.stopped=true;
    reply[0]=0;
    return 1;
}

@effects(console,filesystem)
fn i32 reused_rows(reports::Mode report,broker::Selection selected,ref u8[] worker,ref u8[] raw,
    ref manifest::Project project,ref sources::Snapshot snapshot,ref u8[] policy,ref u8[] run_bytes,
    ref u8[] imports,ref u8[] data,ref vec::Vec<cases::Case> rows,ref runs::RunConfig run,
    Option<ref catalog::Catalog> binding,Option<ref replies::Replies> fallback,u32[8] digest,
    ref mut BatchStats stats){
    let usize count=vec::len<cases::Case>(rows);
    let usize bound_count=2*sources::count(snapshot);
    var u8[32] bounds=[0;32];
    let usize packing=if(stats.timing.enabled){clock::now()}else{0};
    let bytes::Buffer frame=switch(wire::pack_reused_start(raw,project,snapshot,selected.fuel,policy,run_bytes,imports,
        ref mut bounds[..bound_count])){
        case .ok(v):{v}case .err(_):{return report_error(report,0,"prepare",errors::absent(15,0));}
    };
    let usize packed=if(stats.timing.enabled){elapsed(packing)}else{0};
    let usize capacity=wire::reply_capacity(selected.output,wire::batch_payload_limit());
    var bytes::Buffer result=bytes::empty();
    if(!bytes::resize_zeroed(ref mut result,capacity).is_ok){
        return report_error(report,0,"prepare",errors::absent(15,0));
    }
    var BatchProgress step=BatchProgress{.report=report,.selected=selected,.digest=digest,.bounds=bounds,
        .bound_count=bound_count,.data_bytes=data.len,.row=0,.hosted=imports.len!=0,.compiled=false,.stopped=false,.code=0,.stage=stage_worker,
        .timed=stats.timing.enabled,.sent=0,.ready=0,.input_ticks=0,.row_ticks=0};
    var vec::Vec<replies::Replies> active=vec::empty<replies::Replies>();
    var usize written=0;
    var usize starts=0;
    let catalog::Catalog empty_catalog=switch(catalog::parse(b"{\"schema\":\"brownie.catalog/1\",\"imports\":[]}")){
        case .ok(v):{v}case .err(_):{return report_error(report,0,"prepare",errors::absent(15,0));}
    };
    let replies::Replies empty_replies=replies::empty();
    let ref catalog::Catalog selected_catalog=switch(binding){case .some(v):{v}case .none:{ref empty_catalog}};
    let ref replies::Replies selected_replies=switch(fallback){case .some(v):{v}case .none:{ref empty_replies}};
    let ref u8[] request=bytes::view(ref frame);
    if(step.timed){step.sent=clock::now();}
    let u32 status=unsafe{bc_project_batch_invoke(request as ptr u8,request.len,worker as ptr u8,
        ref bounds[..bound_count] as ptr u8,bound_count,if(selected.output){1}else{0},selected.output_limit,count,
        ref mut step as ptr mut void,ref mut active as ptr mut void,rows as ptr void,run as ptr void,
        selected_catalog as ptr void,selected_replies as ptr void,snapshot as ptr void,data as ptr u8,
        bytes::view_mut(ref mut result) as ptr mut u8,capacity,ref mut written as ptr mut usize,ref mut starts as ptr mut usize)};
    stats.timing=reports::Timing{.enabled=step.timed,.pack=packed,.ready=step.ready,.input=step.input_ticks,.rows=step.row_ticks};
    stats.stage=step.stage;
    if(step.compiled){stats.compiles+=1;}
    stats.starts+=starts;
    if(step.code!=0){return step.code;}
    stats.stage=stage_worker;
    if(status!=1 || written==0 || written>capacity){
        let u8 kind=if(status==2){errors::deadline_kind()}else if(status==3){errors::cancelled_kind()}else{11};
        return report_error(report,if(step.row==0){1}else{step.row},"worker",errors::absent(kind,0));
    }
    let ref u8[] end=bytes::view(ref result)[..written];
    if(!step.compiled){
        let wire::ResultFrame failure=switch(wire::parse_frame(end,true,ref bounds[..bound_count],selected.output,selected.output_limit)){
            case .ok(v):{v}case .err(_):{return report_error(report,1,"worker",errors::absent(11,0));}
        };
        if(failure.compile_observed){stats.compiles+=1;}
        if(failure.outcome.value.error.kind!=0){
            return isolated_worker_failure(report,snapshot,1,failure.outcome,ref mut stats.stage);
        }
    }
    if(!step.stopped || step.row!=count || end.len!=1 || end[0]!=wire::batch_version()){
        return report_error(report,if(step.row==0){1}else{step.row},"worker",errors::absent(11,0));
    }
    return if(reports::enabled(report)){reports::summary(report,count)}else{passed(count)};
}

@effects(console)
fn i32 report_error(reports::Mode mode,usize row,ref str stage,errors::Error e){
    if(!reports::enabled(mode)){return if(row==0){failure(e)}else{case_failure(row,e)};}
    return reports::write(mode,row,stage,render::exit_code(e.kind),render::kind(e.kind),e,sources::no_source(),.none,.none);
}

@effects(console)
fn i32 report_comparison(reports::Mode mode,ref cases::Case item,usize row,
    Outcome actual,errors::Error e,sources::Span span,Option<usize> difference){
    let Option<reports::Observation> observed=.some(reports::Observation{.value=actual.value,.error=actual.error});
    if(!result_matches(actual,item)){
        let ref str kind=if(e.kind==0){"result_mismatch"}else{render::kind(e.kind)};
        let ref str stage=if(reports::v2(mode) && e.kind!=0){"run"}else{"result"};
        return reports::write(mode,row,stage,1,kind,e,span,.none,observed);
    }
    let errors::Error absent=errors::absent(0,0);
    switch(difference){
        case .some(_):{return reports::write(mode,row,"output",1,"output_mismatch",absent,sources::no_source(),difference,observed);}
        case .none:{}
    };
    return reports::write(mode,row,"pass",0,"",absent,sources::no_source(),.none,observed);
}

@effects(console,filesystem)
fn i32 run_cases(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,
    ref vec::Vec<cases::Case> rows,Option<ref replies::Replies> table,u32[8] digest,
    bool v2,bool tagged,reports::Mode report){
    var i32 code=0;
    let usize count=vec::len<cases::Case>(rows);
    if(unsafe{bc_cli_enable_cancel()}==0){code=report_error(report,0,"prepare",errors::absent(5,0));}
    else{
        var usize at=0;
        while(at<count){
            let ref cases::Case item=vec::at<cases::Case>(rows,at);
            code=run_selected_case(owner,program,run,data,item,at+1,table,digest,v2,tagged,report);
            if(code!=0){break;}
            at+=1;
        }
    }
    if(!engine::release_program(owner,program).is_ok || !engine::destroy(owner).is_ok){
        if(code!=0 && reports::enabled(report)){return code;}
        return report_error(report,0,"cleanup",errors::absent(5,0));
    }
    if(code!=0){return code;}
    return if(reports::enabled(report)){reports::summary(report,count)}else{passed(count)};
}

@effects(console)
fn i32 passed(usize count){
    return if(io::write_stderr("test-project: ").is_ok && io::write_stderr_usize(count).is_ok &&
        io::write_stderr(" cases passed\n").is_ok){0}else{7};
}

@effects(console,filesystem)
fn i32 run_selected_case(ref mut engine::Engine owner,usize program,ref runs::RunConfig run,ref u8[] data,
    ref cases::Case item,usize row,Option<ref replies::Replies> table,u32[8] digest,
    bool v2,bool tagged,reports::Mode report){
    if(reports::enabled(report) && unsafe{bc_cli_cancel_requested()}!=0){
        return report_error(report,row,"run",errors::absent(errors::cancelled_kind(),0));
    }
    if(item.fixture.end!=item.fixture.begin){
        let replies::Replies local=switch(read_case_fixture(owner,program,cases::view(data,item.fixture),digest)){
            case .ok(v):{v}case .err(e):{return report_error(report,row,"fixture",e);}
        };
        return run_case(owner,program,run,data,item,row,.some(ref local),v2,tagged,report);
    }
    return run_case(owner,program,run,data,item,row,table,v2,tagged,report);
}

@effects(filesystem)
fn Result<replies::Replies,errors::Error> read_case_fixture(ref engine::Engine owner,usize program,ref u8[] path,u32[8] digest){
    let ref catalog::Catalog binding=switch(engine::preview_host_catalog(owner,program)){
        case .ok(v):{v}case .err(e):{return .err(engine_diagnostics::host_error(e,false));}
    };
    return replies::read_path(path,binding,digest);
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
    usize row,Option<ref replies::Replies> table,bool v2,bool tagged,reports::Mode report){
    let bool host=switch(table){case .some(_):{true}case .none:{false}};
    let input::Snapshot value=switch(payload(run,data,item)){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"input",e);}
    };
    let bool selected=has_input(item);
    let usize instance=switch(prepare(owner,program,run,value,selected,host,tagged)){
        case .ok(v):{v}case .err(e):{return report_error(report,row,"prepare",engine_diagnostics::host_error(e,false));}
    };
    let hosts::Dispatch dispatch=if(host){.Replay}else{.Pure};
    var errors::Error problem=errors::absent(0,0);
    var sources::Span span=sources::no_source();
    let Outcome result=switch(hosts::complete(owner,instance,dispatch,table,.none)){
        case .ok(v):{Outcome{.value=v,.error=0}}
        case .err(e):{problem=e.code;span=e.at;Outcome{.value=0,.error=problem.kind}}
    };
    let bool cancelled=unsafe{bc_cli_cancel_requested()}!=0;
    if(reports::enabled(report)){
        var errors::Error output_problem=errors::absent(0,0);
        let Option<usize> difference=switch(report_output(owner,instance,result,data,item,cancelled)){
            case .ok(v):{v}case .err(e):{output_problem=e;.none}
        };
        if(!engine::destroy_instance(owner,instance).is_ok){return report_error(report,row,"cleanup",errors::absent(5,0));}
        if(output_problem.kind!=0){
            let ref str stage=if(output_problem.kind==errors::cancelled_kind()){"run"}else{"output"};
            return report_error(report,row,stage,output_problem);
        }
        return report_comparison(report,item,row,result,problem,span,difference);
    }
    var i32 code=if(cancelled){case_failure(row,errors::absent(errors::cancelled_kind(),0))}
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

fn bool compare_bytes(Outcome result,ref cases::Case item){
    return result.error==0 && item.check_output && result_matches(result,item);
}

fn Result<Option<usize>,errors::Error> report_output(ref engine::Engine owner,usize instance,Outcome result,
    ref u8[] data,ref cases::Case item,bool cancelled){
    if(cancelled || result.error==errors::cancelled_kind()){return .err(errors::absent(errors::cancelled_kind(),0));}
    if(!compare_bytes(result,item)){return .ok(.none);}
    let ref u8[] actual=switch(engine::preview_output(owner,instance)){
        case .ok(v):{v}case .err(e):{return .err(engine_diagnostics::host_error(e,false));}
    };
    return .ok(cases::output_difference(cases::view(data,item.output),actual));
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
    return switch(cases::output_difference(expected,actual)){
        case .none:{0}
        case .some(offset):{
            if(row_prefix(row) && io::write_stderr("output differs at byte ").is_ok && io::write_stderr_usize(offset).is_ok &&
                io::write_stderr("\n").is_ok){1}else{7}
        }
    };
}

@effects(console)
fn bool write_result(i64 value,u8 error){
    if(error!=0){return io::write_stderr("error ").is_ok && io::write_stderr(render::kind(error)).is_ok;}
    return io::write_stderr("return ").is_ok && io::write_stderr_i64(value).is_ok;
}
