module cli_buffer_output;

import buffer_growth as growth;
import cli_input as files;
import cli_project_input as binary;
import errors as errors;
import render as render;
import runtime_input as input;
import value_invocation as invocation;
import value_program as programs;
import value_source as compiler;
import std::bytes as bytes;
import std::process as process;

unsafe extern C fn u32 bc_cli_enable_cancel();
unsafe extern C fn u32 bc_cli_cancel_requested();

fn usize byte_limit(){return 65536;}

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
pub fn i32 execute(render::Format format,bool run,usize fuel,binary::Selection selection,bool entry_input,usize limit){
    let files::Source file=switch(files::read_source(2)){
        case .ok(v):{v}case .err(e):{return failure(format,run,e);}
    };
    let ref u8[] source=ref file.data[..file.length];
    let bool has_input=entry_input || binary::specified(selection);
    let programs::Program program=switch(compile(source,has_input)){
        case .ok(v):{v}
        case .err(e):{return render::source_profile_failure(format,run,false,e,source,render::buffer_output_profile());}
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
fn Result<programs::Program,errors::Error> compile(ref u8[] source,bool has_input){
    let unit=compiler::compile_buffer_output(source,has_input)?;
    return switch(programs::retain_buffer_output(ref unit,has_input)){
        case .ok(v):{.ok(v)}case .err(e):{.err(e.code)}
    };
}
fn Result<bytes::Buffer,errors::Error> execute_program(ref programs::Program program,ref u8[] input,usize fuel,usize max_output){
    let growth::Limits limits=growth::Limits{.object=byte_limit(),.instance=1048576,.engine=1048576};
    let Option<usize> input_length=if(programs::accepts_input(program)){.some(input.len)}else{.none};
    var invocation::Preparation plan=invocation::plan_entry(program,fuel,0,limits,input_length)?;
    discard invocation::admit_entry(program,ref mut plan)?;
    var bool cleanup_failed=false;
    var invocation::Invocation state=invocation::prepare_entry(program,plan,input,0,ref mut cleanup_failed)?;
    while(unsafe{bc_cli_cancel_requested()}==0){
        switch(invocation::advance_buffer(ref mut state,program,max_output)?){
            case .none:{}
            case .some(output):{
                if(unsafe{bc_cli_cancel_requested()}!=0){return .err(cancelled());}
                return .ok(output);
            }
        };
    }
    let invocation::Outcome closed=invocation::cancel(ref mut state,program);
    return .err(if(closed.cleanup_failed || closed.phase!=3){errors::absent(5,0)}else{cancelled()});
}
fn errors::Error cancelled(){return errors::absent(errors::cancelled_kind(),0);}
@effects(console)
fn i32 failure(render::Format format,bool run,errors::Error e){
    return render::selected_outcome(format,run,true,0,e,render::buffer_output_profile());
}
