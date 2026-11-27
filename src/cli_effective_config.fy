module cli_effective_config;

import errors as errors;
import render as render;
import runtime_policy_limits as limits;
import runtime_run_config as runs;
import std::bytes as bytes;
import std::io as io;

fn Result<usize,errors::Error> append(ref mut bytes::Buffer output,ref u8[] data){
    return switch(bytes::append(output,data)){
        case .ok(n):{.ok(n)}case .err(_):{.err(errors::absent(15,0))}
    };
}

fn Result<usize,errors::Error> number(ref mut bytes::Buffer output,ref u8[] key,usize value){
    discard append(output,key)?;
    return switch(bytes::append_usize(output,value)){
        case .ok(n):{.ok(n)}case .err(_):{.err(errors::absent(15,0))}
    };
}

fn Result<bytes::Buffer,errors::Error> encode(ref runs::RunConfig run,usize input_bytes){
    let limits::RunLimits bounds=runs::run_limits(run);
    var bytes::Buffer output=bytes::empty();
    discard append(ref mut output,b"{\"schema\":\"browniec.effective-config/v1\",\"command\":\"check\",\"status\":\"checked\",\"entry\":{\"module\":\"")?;
    // RunConfig admits only ASCII identifiers, module paths and capability names.
    discard append(ref mut output,runs::module_name(run))?;
    discard append(ref mut output,b"\",\"function\":\"")?;
    discard append(ref mut output,runs::function_name(run))?;
    discard number(ref mut output,b"\"},\"limits\":{\"fuel\":",bounds.fuel)?;
    discard number(ref mut output,b",\"input_bytes\":",input_bytes)?;
    discard number(ref mut output,b",\"memory_bytes\":",bounds.memory_bytes)?;
    discard number(ref mut output,b",\"deadline_ms\":",bounds.deadline_ms)?;
    discard append(ref mut output,b"},\"grants\":[")?;
    var usize i=0;
    while(i<runs::grants_count(run)){
        let ref u8[] grant=switch(runs::grant(run,i)){
            case .ok(v):{v}case .err(_):{return .err(errors::absent(5,0));}
        };
        if(i!=0){discard append(ref mut output,b",")?;}
        discard append(ref mut output,b"\"")?;
        discard append(ref mut output,grant)?;
        discard append(ref mut output,b"\"")?;
        i+=1;
    }
    discard append(ref mut output,b"]}\n")?;
    return .ok(output);
}

@effects(console)
pub fn i32 publish(ref runs::RunConfig run,usize input_bytes){
    let bytes::Buffer output=switch(encode(run,input_bytes)){
        case .ok(v):{v}
        case .err(e):{return render::selected_outcome(.Json,false,true,0,e,8);}
    };
    let ref u8[] data=bytes::view(ref output);
    return switch(io::write_bytes(data)){case .ok(n):{if(n==data.len){0}else{7}}case .err(_):{7}};
}
