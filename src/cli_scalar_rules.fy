module cli_scalar_rules;

import cli_scalar_report as summary;
import cli_input as input;
import cli_local_file as files;
import cli_route_report as report;
import cli_routes as routes;
import cli_project as projects;
import cli_scalar_project as scalar_project;
import compiler as compiler;
import errors as errors;
import fuel as meter;
import lexer as lexer;
import render as render;
import vm as vm;
import worker_scalar_broker as broker;
import std::io as io;
import std::num as num;
import std::process as process;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

fn Result<i64,usize> decimal(ref u8[] text,bool wide){
    let i64 n=switch(num::parse_i64_decimal(text)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    if(!wide && (n< -2147483648 || n>2147483647)){return .err(0);}
    return .ok(n);
}

fn Result<vm::EvalCase,usize> test_case(ref u8[] line,bool wide){
    if(line.len==0 || line.len>(if(wide){41}else{32})){return .err(0);}
    var usize comma=0;
    while(comma<line.len && line[comma]!=44){comma+=1;}
    if(comma==line.len){return .err(0);}
    let i64 argument=decimal(line[..comma],wide)?;
    let i64 expected=decimal(line[comma+1..],wide)?;
    return .ok(vm::EvalCase{.input=argument,.expected=expected});
}

fn Result<usize,usize> parse_cases(ref u8[] data,ref mut vm::EvalCase[] cases,bool wide){
    let usize limit=if(wide){42}else{33};
    var usize row=0;
    var usize start=0;
    while(start<data.len){
        if(row==cases.len){return .err(row+1);}
        var usize end=start;
        while(end<data.len && data[end]!=10 && end-start<=limit){end+=1;}
        if(end-start>limit){return .err(row+1);}
        let bool newline=end<data.len && data[end]==10;
        let usize content=if(newline && end>start && data[end-1]==13){end-1}else{end};
        cases[row]=switch(test_case(data[start..content],wide)){
            case .ok(v):{v} case .err(_):{return .err(row+1);}
        };
        row+=1;
        start=if(newline){end+1}else{end};
    }
    if(row==0){return .err(1);}
    return .ok(row);
}

struct ArgumentFailure { routes::Rejection reason; usize argument; bool json; }
struct Batch { usize fuel; bool isolated; bool json; }
struct Evaluation { usize fuel; i64 value; bool isolated; bool json; bool project; }

fn ArgumentFailure rejection(routes::Rejection reason,usize argument,bool json){
    return ArgumentFailure{.reason=reason,.argument=argument,.json=json};
}

fn Result<Batch,ArgumentFailure> batch_options(usize argc,usize first,bool wide){
    var usize next=first+3;
    if(argc<first+2){return .err(rejection(.MissingSource,1,false));}
    if(argc<next){return .err(rejection(.MissingCases,2,false));}
    var Batch batch=Batch{.fuel=meter::cli_default(),.isolated=false,.json=false};
    var bool fuel_seen=false;
    while(next<argc){
        if(!wide && !batch.json && report::requested(next,b"--json")){
            batch.json=true;
            next+=1;
        }else if(wide && !batch.isolated && report::requested(next,b"--isolated")){
            batch.isolated=true;
            next+=1;
        }else if(!fuel_seen && next+1<argc && report::requested(next,b"--fuel")){
            batch.fuel=switch(parse_fuel(next+1)){
                case .ok(v):{v}case .err(_):{return .err(rejection(.Fuel,next+1-first,batch.json));}
            };
            fuel_seen=true;
            next+=2;
        }else{return .err(rejection(.Flag,next-first,batch.json));}
    }
    return .ok(batch);
}

pub fn Result<i64,usize> eval_argument(usize index,bool wide){
    var u8[20] raw=[0;20];
    let usize count=switch(process::arg(index,ref mut raw)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    return decimal(ref raw[..count],wide);
}

pub fn Result<usize,usize> parse_fuel(usize index){
    return parse_fuel_limit(index,meter::cli_limit());
}
pub fn Result<usize,usize> parse_fuel_limit(usize index,usize maximum){
    let i64 n=eval_argument(index,false)?;
    let usize fuel=switch(num::usize_from_i64(n)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    if(fuel>maximum){return .err(0);}
    return .ok(fuel);
}

@effects(console)
fn bool row_prefix(usize row,bool wide){
    return io::write_stderr(if(wide){"test-i64: row "}else{"test-i32: row "}).is_ok &&
        io::write_stderr_usize(row).is_ok && io::write_stderr(": ").is_ok;
}

@effects(console)
fn i32 fail(errors::Error e){return render::eval_outcome(.Text,true,0,e);}

@effects(console,filesystem)
pub fn i32 test(usize argc,usize first,bool explain,bool windows,bool wide){
    let errors::Error usage=errors::absent(10,0);
    let Batch selected=switch(batch_options(argc,first,wide)){
        case .ok(v):{v}
        case .err(e):{return if(explain){report::reject(windows,e.reason,e.argument)}else{summary::early(e.json,"arguments",0,0,usage)};}
    };
    if(selected.isolated && !routes::scalar_isolation(.TestI64)){
        return if(explain){report::reject(windows,.PlatformOptions,0)}else{fail(errors::absent(11,0))};
    }
    if(explain){
        var routes::Request request=routes::request();
        request.isolated=selected.isolated;
        let ref u8[] route=if(selected.isolated){routes::scalar_worker_route(windows)}else{b"scalar-test"};
        return report::approve_named(windows,if(wide){b"test-i64"}else{b"test-i32"},route,ref request);
    }
    let files::File file=switch(files::open(first+2,if(wide){43000}else{34000},usage.kind)){
        case .ok(v):{v} case .err(e):{return summary::early(selected.json,"cases",0,0,e);}
    };
    var vm::EvalCase[1000] cases=[vm::EvalCase{.input=0,.expected=0};1000];
    let usize count=switch(parse_cases(files::view(ref file),ref mut cases,wide)){
        case .ok(v):{v}
        case .err(row):{
            if(!selected.json && !row_prefix(row,wide)){return 7;}
            return summary::early(selected.json,"cases",0,row,usage);
        }
    };
    if(selected.fuel>meter::cli_limit()/count){return summary::early(selected.json,"budget",count,0,usage);}
    let ref vm::EvalCase[] rows=ref cases[..count];
    if(selected.isolated){return run_isolated_cases(first+1,rows,selected.fuel);}
    return run_cases(first+1,rows,selected.fuel,wide,selected.json);
}

@effects(console,filesystem)
fn i32 run_isolated_cases(usize source_arg,ref vm::EvalCase[] cases,usize fuel){
    let input::Source source=switch(input::read_source(source_arg)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    if(unsafe{bc_cli_enable_cancel()}==0){return fail(errors::absent(11,0));}
    return report_cases(evaluate_isolated_rows(ref source,cases,fuel),cases,true);
}

fn Result<usize,vm::EvalFailure> evaluate_isolated_rows(ref input::Source source,ref vm::EvalCase[] cases,usize fuel){
    var usize i=0;
    while(i<cases.len){
        let Result<i64,errors::Error> evaluated=if(unsafe{bc_cli_cancel_requested()}!=0){
            .err(errors::absent(errors::cancelled_kind(),0))
        }else{broker::evaluate_i64(source,cases[i].input,fuel)};
        let i64 actual=switch(evaluated){
            case .ok(value):{value}
            case .err(e):{return .err(vm::EvalFailure{.row=i+1,.error=e,.actual=0});}
        };
        if(actual!=cases[i].expected){
            return .err(vm::EvalFailure{.row=i+1,.error=errors::absent(0,0),.actual=actual});
        }
        i+=1;
    }
    return .ok(i);
}

@effects(console,filesystem)
fn i32 run_cases(usize source_arg,ref vm::EvalCase[] cases,usize fuel,bool wide,bool json){
    let input::Source source=switch(input::read_source(source_arg)){
        case .ok(v):{v} case .err(e):{return summary::early(json,"source",cases.len,0,e);}
    };
    let ref u8[] view=ref source.data;
    let compiled=if(wide){compiler::compile_eval_i64(view[..source.length])}
        else{compiler::compile_eval_i32(view[..source.length])};
    let program=switch(compiled){
        case .ok(v):{v} case .err(e):{if(json){return summary::early(true,"compile",cases.len,0,e);}
            return render::source_failure(.Text,true,true,e,view[..source.length]);}
    };
    var vm::Mismatches misses=vm::mismatches(json);
    let Result<usize,vm::EvalFailure> checked=if(wide){vm::test_i64(ref program,cases,fuel)}
        else{vm::test_i32(ref program,cases,fuel,ref mut misses)};
    if(json){return summary::results(checked,cases,ref misses);}
    return report_cases(checked,cases,wide);
}

@effects(console)
fn i32 report_cases(Result<usize,vm::EvalFailure> checked,ref vm::EvalCase[] cases,bool wide){
    return switch(checked){
        case .ok(count):{
            if(!io::write_stderr(if(wide){"test-i64: "}else{"test-i32: "}).is_ok || !io::write_stderr_usize(count).is_ok ||
                !io::write_stderr(" cases passed\n").is_ok){return 7;}
            0
        }
        case .err(e):{
            if(e.row!=0 && !row_prefix(e.row,wide)){return 7;}
            if(e.error.kind!=0){return fail(e.error);}
            if(!io::write_stderr("expected ").is_ok ||
                !io::write_stderr_i64(cases[e.row-1].expected).is_ok ||
                !io::write_stderr(", got ").is_ok || !io::write_stderr_i64(e.actual).is_ok ||
                !io::write_stderr("\n").is_ok){return 7;}
            1
        }
    };
}

fn Result<Evaluation,ArgumentFailure> evaluation(usize argc,usize first){
    if(argc<first+2){return .err(rejection(.MissingSource,1,false));}
    let bool project=projects::selected(first+1);
    let usize value_arg=first+if(project){3}else{2};
    if(project && argc<value_arg){return .err(rejection(.MissingSource,2,false));}
    if(argc<=value_arg){return .err(rejection(.MissingScalarValue,value_arg-first,false));}
    var bool json=false;
    var bool fuel_seen=false;
    var bool isolated=false;
    var usize fuel=meter::cli_default();
    var usize next=value_arg+1;
    while(next<argc){
        var u8[16] option=[0;16];
        let usize size=switch(process::arg(next,ref mut option)){
            case .ok(v):{v}case .err(_):{return .err(rejection(.Flag,next-first,json));}
        };
        let ref u8[] name=ref option[..size];
        if(!json && (lexer::equal(name,b"--json") || lexer::equal(name,b"--json-v2"))){json=true;next+=1;}
        else if(!project && !isolated && lexer::equal(name,b"--isolated")){isolated=true;next+=1;}
        else if(!fuel_seen && lexer::equal(name,b"--fuel") && next+1<argc){
            fuel=switch(parse_fuel(next+1)){
                case .ok(v):{v}case .err(_):{return .err(rejection(.Fuel,next+1-first,json));}
            };
            fuel_seen=true;next+=2;
        }else{return .err(rejection(.Flag,next-first,json));}
    }
    let i64 value=switch(eval_argument(value_arg,true)){
        case .ok(v):{v}case .err(_):{return .err(rejection(.EvalI64Argument,value_arg-first,json));}
    };
    return .ok(Evaluation{.fuel=fuel,.value=value,.isolated=isolated,.json=json,.project=project});
}

@effects(console,filesystem)
pub fn i32 eval_i64(usize argc,usize first,bool explain,bool windows){
    let Evaluation selected=switch(evaluation(argc,first)){
        case .ok(v):{v}
        case .err(e):{
            if(explain){return report::reject(windows,e.reason,e.argument);}
            return render::eval_i64_outcome(e.json,0,errors::absent(routes::rejection_kind(e.reason),0));
        }
    };
    if(selected.project){
        if(explain){return report::approve_scalar_project(windows);}
        return scalar_project::run(first+2,selected.value,selected.fuel,selected.json);
    }
    if(selected.isolated && !routes::scalar_isolation(.EvalI64)){
        if(explain){return report::reject(windows,.PlatformOptions,0);}
        return render::eval_i64_outcome(selected.json,0,errors::absent(11,0));
    }
    if(explain){
        var routes::Request request=routes::request();
        request.isolated=selected.isolated;
        let ref u8[] route=if(!selected.isolated){b"evaluate"}
            else{routes::scalar_worker_route(windows)};
        return report::approve_named(windows,b"eval-i64",route,ref request);
    }
    return run_i64(first+1,selected.value,selected.fuel,selected.json,selected.isolated);
}

@effects(console,filesystem)
fn i32 run_i64(usize source_arg,i64 argument,usize fuel,bool json,bool isolated){
    let input::Source source=switch(input::read_source(source_arg)){
        case .ok(v):{v}case .err(e):{return render::eval_i64_outcome(json,0,e);}
    };
    let ref u8[] data=ref source.data;
    if(isolated){return broker::eval_i64(ref source,argument,fuel,json);}
    let program=switch(compiler::compile_eval_i64(data[..source.length])){
        case .ok(v):{v}case .err(e):{return render::eval_i64_outcome(json,0,e);}
    };
    return switch(vm::eval_i64(ref program,argument,fuel)){
        case .ok(v):{render::eval_i64_outcome(json,v,errors::absent(0,0))}
        case .err(e):{render::eval_i64_outcome(json,0,e)}
    };
}
