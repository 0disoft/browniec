module cli_scalar_rules;

import cli_input as input;
import cli_local_file as files;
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

fn Result<usize,usize> fuel_argument(usize argc){
    if(argc==4){return .ok(meter::cli_default());}
    if(argc!=6){return .err(0);}
    var u8[6] flag=[0;6];
    let usize size=switch(process::arg(4,ref mut flag)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    let ref u8[] option=ref flag;
    if(!lexer::equal(option[..size],b"--fuel")){return .err(0);}
    return parse_fuel(5);
}

fn Result<usize,usize> parse_fuel(usize index){
    var u8[20] raw=[0;20];
    let usize count=switch(process::arg(index,ref mut raw)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    let ref u8[] number=ref raw;
    let i64 n=decimal(number[..count],false)?;
    let usize fuel=switch(num::usize_from_i64(n)){
        case .ok(v):{v} case .err(_):{return .err(0);}
    };
    if(fuel>meter::cli_limit()){return .err(0);}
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
pub fn i32 test(usize argc,bool wide){
    let errors::Error usage=errors::absent(10,0);
    let usize fuel=switch(fuel_argument(argc)){case .ok(v):{v} case .err(_):{return fail(usage);}};
    let files::File file=switch(files::open(3,if(wide){43000}else{34000},usage.kind)){
        case .ok(v):{v} case .err(e):{return fail(e);}
    };
    var vm::EvalCase[1000] cases=[vm::EvalCase{.input=0,.expected=0};1000];
    let usize count=switch(parse_cases(files::view(ref file),ref mut cases,wide)){
        case .ok(v):{v}
        case .err(row):{if(!row_prefix(row,wide)){return 7;} return fail(usage);}
    };
    if(fuel>meter::cli_limit()/count){return fail(usage);}
    let ref vm::EvalCase[] rows=ref cases;
    return run_cases(rows[..count],fuel,wide);
}

@effects(console,filesystem)
fn i32 run_cases(ref vm::EvalCase[] cases,usize fuel,bool wide){
    let input::Source source=switch(input::read_source(2)){
        case .ok(v):{v} case .err(e):{return fail(e);}
    };
    let ref u8[] view=ref source.data;
    let compiled=if(wide){compiler::compile_eval_i64(view[..source.length])}
        else{compiler::compile_eval_i32(view[..source.length])};
    let program=switch(compiled){
        case .ok(v):{v} case .err(e):{return render::source_failure(.Text,true,true,e,view[..source.length]);}
    };
    let Result<usize,vm::EvalFailure> checked=if(wide){vm::test_i64(ref program,cases,fuel)}
        else{vm::test_i32(ref program,cases,fuel)};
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

@effects(console,filesystem)
pub fn i32 eval_i64(usize argc){
    let errors::Error usage=errors::absent(10,0);
    var bool json=false;
    var bool fuel_seen=false;
    var bool isolated=false;
    var usize fuel=meter::cli_default();
    var usize next=4;
    while(next<argc){
        var u8[16] option=[0;16];
        let usize size=switch(process::arg(next,ref mut option)){
            case .ok(v):{v}case .err(_):{return render::eval_i64_outcome(json,0,usage);}
        };
        let ref u8[] name=ref option[..size];
        if(!json && (lexer::equal(name,b"--json") || lexer::equal(name,b"--json-v2"))){json=true;next+=1;}
        else if(!isolated && lexer::equal(name,b"--isolated")){isolated=true;next+=1;}
        else if(!fuel_seen && lexer::equal(name,b"--fuel") && next+1<argc){
            fuel=switch(parse_fuel(next+1)){
                case .ok(v):{v}case .err(_):{return render::eval_i64_outcome(json,0,usage);}
            };
            fuel_seen=true;next+=2;
        }else{return render::eval_i64_outcome(json,0,usage);}
    }
    if(argc<4){return render::eval_i64_outcome(json,0,usage);}
    var u8[20] raw=[0;20];
    let usize size=switch(process::arg(3,ref mut raw)){
        case .ok(v):{v}case .err(_):{return render::eval_i64_outcome(json,0,usage);}
    };
    let i64 input_value=switch(decimal(ref raw[..size],true)){
        case .ok(v):{v}case .err(_):{return render::eval_i64_outcome(json,0,usage);}
    };
    return run_i64(input_value,fuel,json,isolated);
}

@effects(console,filesystem)
fn i32 run_i64(i64 argument,usize fuel,bool json,bool isolated){
    let input::Source source=switch(input::read_source(2)){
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
