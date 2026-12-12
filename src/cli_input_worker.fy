module cli_input_worker;

import errors as errors;
import module_input_program as programs;
import runtime_input as inputs;
import source_snapshot as sources;
import standalone_tags as tags;
import value_program as tagged_program;
import worker_scalar_result as result;
import std::bytes as bytes;

@ffi_borrow(result) @ffi_borrow(length)
unsafe extern C fn u32 bc_linux_input_worker_begin(ptr mut u8 result,usize capacity,ptr mut usize length,u32 isolated);
@ffi_borrow(data)
unsafe extern C fn u32 bc_linux_input_worker_finish(ptr u8 data,usize length);
unsafe extern C fn u32 bc_cli_cancel_requested();

struct Worker { bool child; Option<i64> output; }

fn errors::Error unavailable(){return errors::absent(11,0);}
fn errors::Error worker_io(){return errors::absent(errors::worker_io_kind(),0);}

fn Result<Worker,errors::Error> start(result::Expected expected,bool isolated){
    var u8[256] payload=[0;256];
    var usize length=0;
    let u32 state=unsafe{bc_linux_input_worker_begin(ref mut payload[..] as ptr mut u8,256,
        ref mut length as ptr mut usize,if(isolated){1}else{0})};
    if(state==1 || state==4){return .ok(Worker{.child=state==1,.output=.none});}
    if(state==3){return .err(errors::absent(errors::cancelled_kind(),0));}
    if(state==6){return .err(errors::absent(errors::deadline_kind(),0));}
    if(state==0){return .err(unavailable());}
    if(state!=2 || length>256){return .err(worker_io());}
    let result::Outcome decoded=switch(result::parse(ref payload[..length],expected)){
        case .ok(v):{v}case .err(_):{return .err(worker_io());}
    };
    if(unsafe{bc_cli_cancel_requested()}!=0){return .err(errors::absent(errors::cancelled_kind(),0));}
    return if(result::is_completed(decoded)){
        .ok(Worker{.child=false,.output=.some(decoded.value)})
    }else{.err(decoded.error)};
}

fn Result<i64,errors::Error> finish(Worker worker,Result<i64,errors::Error> value,result::Expected expected){
    if(!worker.child){return value;}
    let result::Outcome outcome=switch(value){case .ok(v):{result::completed(v)}case .err(e):{result::failed(e)}};
    switch(result::encode(outcome,expected)){
        case .ok(buffer):{
            let ref u8[] wire=bytes::view(ref buffer);
            discard unsafe{bc_linux_input_worker_finish(wire as ptr u8,wire.len)};
        }
        case .err(_):{discard unsafe{bc_linux_input_worker_finish(null,0)};}
    };
    return .err(unavailable());
}

fn result::Expected request(usize source_bytes){
    return result::Expected{.run=true,.output=false,.source_bytes=source_bytes,.instructions=256};
}

pub fn Result<i64,errors::Error> retained(ref programs::Program program,ref inputs::Snapshot input,usize fuel,bool isolated){
    let result::Expected expected=request(sources::snapshot_bytes(programs::snapshot(program)));
    let Worker worker=start(expected,isolated)?;
    switch(worker.output){case .some(value):{return .ok(value);}case .none:{}};
    let Result<i64,errors::Error> value=switch(programs::run(program,input,fuel)){
        case .ok(v):{.ok(v.value)}case .err(e):{.err(e.code)}
    };
    return finish(worker,value,expected);
}

pub fn Result<i64,errors::Error> tagged(ref tagged_program::Program program,ref inputs::Snapshot input,
                                         usize fuel,usize source_bytes,bool isolated){
    let result::Expected expected=request(source_bytes);
    let Worker worker=start(expected,isolated)?;
    switch(worker.output){case .some(value):{return .ok(value);}case .none:{}};
    return finish(worker,tags::run_input(program,inputs::view(input),fuel),expected);
}
