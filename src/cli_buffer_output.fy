module cli_buffer_output;

import buffer_growth as growth;
import cli_input as files;
import cli_project_input as binary;
import errors as errors;
import compile_type_budget as compile_types;
import runtime_clock as clock;
import render as render;
import runtime_input as input;
import value_invocation as invocation;
import value_program as programs;
import value_source as compiler;
import std::bytes as bytes;
import std::process as process;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

pub fn usize byte_limit(){return 65536;}
pub fn usize storage_limit(){return 1048576;}
pub fn usize compile_fuel_limit(){return 100000000;}
pub fn usize compile_type_limit(){return 64;}
pub fn usize compile_depth_limit(){return 128;}
pub fn usize compile_working_limit(){return 67108864;}
pub fn usize compile_deadline_ms(){return 2000;}

pub fn Result<usize,usize> output_limit(usize argument){
    var u8[5] raw=[0;5];
    let usize length=switch(process::arg(argument,ref mut raw)){
        case .ok(v):{v}case .err(_):{return .err(0);}
    };
    if(length==0){return .err(0);}
    var usize count=0;var usize i=0;
    while(i<length){
        let u8 digit=raw[i];
        if(digit<48 || digit>57){return .err(0);}
        count=count*10+(digit as usize)-48;i+=1;
    }
    if(count>byte_limit()){return .err(0);}
    return .ok(count);
}

@effects(console,filesystem)
pub fn i32 execute(render::Format format,bool run,usize fuel,binary::Selection selection,bool entry_input,usize limit,usize compile_fuel){
    let files::Source file=switch(files::read_source(2)){
        case .ok(v):{v}case .err(e):{return failure(format,run,e);}
    };
    let ref u8[] source=ref file.data[..file.length];
    let bool has_input=entry_input || binary::specified(selection);
    let programs::Program program=switch(compile(source,has_input,compile_fuel)){
        case .ok(v):{v}
        case .err(e):{
            let errors::Error diagnostic=if(e.kind==errors::compile_depth_kind()){errors::make(4,e.offset)}else{e};
            return render::source_profile_failure(format,run,false,diagnostic,source,render::buffer_output_profile());
        }
    };
    if(!run){return render::selected_outcome(format,false,false,0,errors::absent(0,0),render::buffer_output_profile());}
    if(unsafe{bc_cli_enable_cancel()}==0){return failure(format,true,errors::absent(5,0));}
    let input::Snapshot payload=switch(binary::read_with_limit(selection,byte_limit(),30000)){
        case .ok(v):{v}case .err(e):{return failure(format,true,e);}
    };
    return switch(execute_program(ref program,input::view(ref payload),fuel,limit)){
        case .ok(out):{render::published_output_profile(format,0,bytes::view(ref out),render::buffer_output_profile())}
        case .err(e):{failure(format,true,e)}
    };
}
fn Result<programs::Program,errors::Error> compile(ref u8[] source,bool has_input,usize allowance){
    let usize start=clock::now();
    let usize duration=compile_deadline_ms()*10000;
    if(start>18446744073709551615-duration){return .err(errors::absent(4,0));}
    let usize deadline=start+duration;
    var usize remaining=allowance;
    let unit=compiler::compile_buffer_output_limited(source,has_input,deadline,
        compile_depth_limit(),compile_working_limit(),ref mut remaining)?;
    if(!(compile_types::fits_values(ref unit,compile_type_limit(),deadline,ref mut remaining)?)){
        return .err(errors::absent(4,0));
    }
    return switch(programs::retain_buffer_output_metered(ref unit,has_input,deadline,ref mut remaining)){
        case .ok(v):{.ok(v)}case .err(e):{.err(e.code)}
    };
}
fn Result<bytes::Buffer,errors::Error> execute_program(ref programs::Program program,ref u8[] input,usize fuel,usize max_output){
    let growth::Limits limits=growth::Limits{.object=byte_limit(),.instance=storage_limit(),.engine=storage_limit()};
    var invocation::Invocation state=invocation::prepare_buffer(program,input,fuel,limits)?;
    var invocation::BufferReturn work=invocation::buffer_return(max_output);
    var bytes::Buffer result=bytes::empty();
    while(true){
        if(invocation::advance_buffer(ref mut state,ref mut work,ref mut result,program,unsafe{bc_cli_cancel_requested()}!=0)?){
            if(unsafe{bc_cli_cancel_requested()}!=0){return .err(cancelled());}
            return .ok(result);
        }
    }
    return .err(errors::absent(5,0));
}
fn errors::Error cancelled(){return errors::absent(errors::cancelled_kind(),0);}
@effects(console)
fn i32 failure(render::Format format,bool run,errors::Error e){
    return render::selected_outcome(format,run,true,0,e,render::buffer_output_profile());
}
