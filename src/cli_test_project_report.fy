module cli_test_project_report;

import errors as errors;
import render as render;
import source_snapshot as sources;
import std::bytes as bytes;
import std::io as io;
import std::text as text;

pub enum Mode { Text; JsonV1; JsonV2; }
pub struct Observation { i64 value; u8 error; }

pub fn bool enabled(Mode mode){return switch(mode){case .Text:{false}case .JsonV1:{true}case .JsonV2:{true}};}
pub fn bool v2(Mode mode){return switch(mode){case .Text:{false}case .JsonV1:{false}case .JsonV2:{true}};}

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

fn Result<bytes::Buffer,bytes::BufferError> encode_report(Mode mode,usize row,ref str stage,i32 exit,ref str kind,
    errors::Error e,sources::Span span,Option<usize> output_byte,Option<Observation> observed){
    var bytes::Buffer out=bytes::with_capacity(256)?;
    discard bytes::append(ref mut out,b"{\"schema\":\"browniec.test-project-report/v")?;
    discard bytes::append(ref mut out,if(v2(mode)){b"2"}else{b"1"})?;
    discard bytes::append(ref mut out,b"\",\"row\":")?;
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
    if(v2(mode)){
        switch(observed){
            case .some(result):{discard append_observation(ref mut out,result)?;}
            case .none:{}
        };
    }
    discard bytes::append(ref mut out,b"}\n")?;
    return .ok(out);
}

fn Result<usize,bytes::BufferError> append_observation(ref mut bytes::Buffer out,Observation result){
    discard bytes::append(out,b",\"observed\":{\"return_i32\":")?;
    if(result.error==0){discard bytes::append_i64(out,result.value)?;}
    else{discard bytes::append(out,b"null")?;}
    discard bytes::append(out,b",\"error\":")?;
    if(result.error==0){discard bytes::append(out,b"null")?;}
    else{
        discard bytes::append(out,b"\"")?;
        discard bytes::append(out,text::as_bytes(render::kind(result.error)))?;
        discard bytes::append(out,b"\"")?;
    }
    return bytes::append(out,b"}");
}

@effects(console)
pub fn i32 write(Mode mode,usize row,ref str stage,i32 exit,ref str kind,errors::Error e,sources::Span span,
    Option<usize> output_byte,Option<Observation> observed){
    let bytes::Buffer report=switch(encode_report(mode,row,stage,exit,kind,e,span,output_byte,observed)){
        case .ok(v):{v}case .err(_):{return 7;}
    };
    let ref u8[] view=bytes::view(ref report);
    return switch(io::write_bytes(view)){case .ok(n):{if(n==view.len){exit}else{7}}case .err(_):{7}};
}

@effects(console)
pub fn i32 summary(Mode mode,usize count){
    return if(io::write("{\"schema\":\"browniec.test-project-report/v").is_ok && io::write(if(v2(mode)){"2"}else{"1"}).is_ok &&
        io::write("\",\"passed\":").is_ok && io::write_usize(count).is_ok && io::write("}\n").is_ok){0}else{7};
}

pub struct Timing { bool enabled; usize pack; usize ready; usize input; usize rows; }

fn Result<bytes::Buffer,bytes::BufferError> encode_metrics(usize starts,usize compiles,ref u8[] stage,bool reuse,i32 status,Timing timing){
    var bytes::Buffer out=bytes::with_capacity(192)?;
    discard bytes::append(ref mut out,if(timing.enabled){b"{\"schema\":\"browniec.test-project-batch-timings/v1\",\"mode\":\""}
        else{b"{\"schema\":\"browniec.test-project-batch-metrics/v1\",\"mode\":\""})?;
    discard bytes::append(ref mut out,if(reuse){b"reused"}else{b"per_row"})?;
    discard bytes::append(ref mut out,b"\",\"worker_starts\":")?;
    discard bytes::append_usize(ref mut out,starts)?;
    discard bytes::append(ref mut out,b",\"compiles_observed\":")?;
    discard bytes::append_usize(ref mut out,compiles)?;
    discard bytes::append(ref mut out,b",\"failure_stage\":")?;
    if(status==0){discard bytes::append(ref mut out,b"null")?;}
    else{
        discard bytes::append(ref mut out,b"\"")?;
        discard bytes::append(ref mut out,stage)?;
        discard bytes::append(ref mut out,b"\"")?;
    }
    if(timing.enabled){
        discard bytes::append(ref mut out,b",\"start_pack_ticks\":")?;
        discard bytes::append_usize(ref mut out,timing.pack)?;
        discard bytes::append(ref mut out,b",\"startup_compile_ticks\":")?;
        discard bytes::append_usize(ref mut out,timing.ready)?;
        discard bytes::append(ref mut out,b",\"input_pack_ticks\":")?;
        discard bytes::append_usize(ref mut out,timing.input)?;
        discard bytes::append(ref mut out,b",\"row_roundtrip_ticks\":")?;
        discard bytes::append_usize(ref mut out,timing.rows)?;
    }
    discard bytes::append(ref mut out,b"}\n")?;
    return .ok(out);
}

@effects(console)
pub fn bool write_metrics(usize starts,usize compiles,ref u8[] stage,bool reuse,i32 status,Timing timing){
    let bytes::Buffer encoded=switch(encode_metrics(starts,compiles,stage,reuse,status,timing)){
        case .ok(v):{v}case .err(_):{return false;}
    };
    let ref u8[] data=bytes::view(ref encoded);
    return switch(io::write_stderr_bytes(data)){case .ok(n):{n==data.len}case .err(_):{false}};
}
