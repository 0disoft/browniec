module cli_scalar_report;

import errors as errors;
import render as render;
import vm as vm;
import std::bytes as bytes;
import std::io as io;
import std::text as text;

fn Result<bytes::Buffer,bytes::BufferError> encode(ref str stage,i32 code,usize total,usize completed,
    usize row,u8 error,ref vm::EvalCase[] cases,ref vm::Mismatches misses){
    var bytes::Buffer out=bytes::with_capacity(512)?;
    discard bytes::append(ref mut out,b"{\"schema\":\"browniec.test-i32-report/v1\",\"stage\":\"")?;
    discard bytes::append(ref mut out,text::as_bytes(stage))?;
    discard bytes::append(ref mut out,b"\",\"exit_code\":")?;
    discard bytes::append_i64(ref mut out,code as i64)?;
    discard bytes::append(ref mut out,b",\"total\":")?;
    if(total==0){discard bytes::append(ref mut out,b"null")?;}
    else{discard bytes::append_usize(ref mut out,total)?;}
    discard bytes::append(ref mut out,b",\"passed\":")?;
    discard bytes::append_usize(ref mut out,completed-misses.count)?;
    discard bytes::append(ref mut out,b",\"failed\":")?;
    discard bytes::append_usize(ref mut out,misses.count+if(error!=0 && cases.len!=0 && row!=0){1}else{0})?;
    discard bytes::append(ref mut out,b",\"error\":")?;
    if(error==0){discard bytes::append(ref mut out,b"null")?;}
    else{
        discard bytes::append(ref mut out,b"\"")?;
        discard bytes::append(ref mut out,text::as_bytes(render::kind(error)))?;
        discard bytes::append(ref mut out,b"\"")?;
    }
    discard bytes::append(ref mut out,b",\"row\":")?;
    if(row==0){discard bytes::append(ref mut out,b"null")?;}
    else{discard bytes::append_usize(ref mut out,row)?;}
    discard bytes::append(ref mut out,b",\"mismatches\":[")?;
    var usize i=0;
    while(i<misses.count && i<misses.details.len){
        let vm::Mismatch detail=misses.details[i];
        let vm::EvalCase item=cases[detail.row-1];
        if(i!=0){discard bytes::append(ref mut out,b",")?;}
        discard bytes::append(ref mut out,b"{\"row\":")?;
        discard bytes::append_usize(ref mut out,detail.row)?;
        discard bytes::append(ref mut out,b",\"input\":")?;
        discard bytes::append_i64(ref mut out,item.input)?;
        discard bytes::append(ref mut out,b",\"expected\":")?;
        discard bytes::append_i64(ref mut out,item.expected)?;
        discard bytes::append(ref mut out,b",\"actual\":")?;
        discard bytes::append_i64(ref mut out,detail.actual)?;
        discard bytes::append(ref mut out,b"}")?;
        i+=1;
    }
    discard bytes::append(ref mut out,b"],\"omitted\":")?;
    discard bytes::append_usize(ref mut out,misses.count-i)?;
    discard bytes::append(ref mut out,b"}\n")?;
    return .ok(out);
}

@effects(console)
fn i32 emit(Result<bytes::Buffer,bytes::BufferError> result,i32 code){
    let bytes::Buffer out=switch(result){case .ok(v):{v}case .err(_):{return 7;}};
    let ref u8[] data=bytes::view(ref out);
    return switch(io::write_bytes(data)){case .ok(n):{if(n==data.len){code}else{7}}case .err(_):{7}};
}

@effects(console)
pub fn i32 early(bool json,ref str stage,usize total,usize row,errors::Error e){
    if(!json){return render::eval_outcome(.Text,true,0,e);}
    let i32 code=render::exit_code(e.kind);
    let vm::Mismatches misses=vm::mismatches(true);
    let vm::EvalCase[1] empty=[vm::EvalCase{.input=0,.expected=0};1];
    return emit(encode(stage,code,total,0,row,e.kind,ref empty[..0],ref misses),code);
}

@effects(console)
pub fn i32 results(Result<usize,vm::EvalFailure> checked,ref vm::EvalCase[] cases,ref vm::Mismatches misses){
    return switch(checked){
        case .ok(count):{
            let i32 code=if(misses.count==0){0}else{1};
            emit(encode("complete",code,cases.len,count,0,0,cases,misses),code)
        }
        case .err(failure):{
            let i32 code=render::exit_code(failure.error.kind);
            let usize completed=if(failure.row==0){0}else{failure.row-1};
            emit(encode(if(failure.row==0){"verify"}else{"execute"},code,cases.len,completed,
                failure.row,failure.error.kind,cases,misses),code)
        }
    };
}
