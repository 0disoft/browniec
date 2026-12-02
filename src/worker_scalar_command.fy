module worker_scalar_command;

import array_source as arrays;
import compiler as compiler;
import errors as errors;
import source_features as features;
import standalone_tags as tags;
import fuel as meter;
import scalar_codec as scalar;
import ir as ir;
import program_image as programs;
import static_image as images;
import verifier as verifier;
import vm as vm;
import worker_scalar_result as result;
import std::bytes as bytes;

unsafe extern C fn usize bc_scalar_worker_start(ptr mut u8 buffer,usize capacity);
unsafe extern C fn u32 bc_scalar_worker_finish(ptr u8 result,usize length);

// Private worker route. Native admission must succeed before a source byte is compiled.
pub fn i32 execute(){
    var bytes::Buffer request=switch(bytes::with_capacity(4105)){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    if(!bytes::resize_zeroed(ref mut request,4105).is_ok){return 4;}
    let usize size=unsafe{bc_scalar_worker_start(bytes::view_mut(ref mut request) as ptr mut u8,4105)};
    if(size<5 || size>4105){return 4;}
    let ref u8[] wire=bytes::view(ref request);
    if(wire[0]>2){return 4;}
    let bool eval=wire[0]==2;
    let usize header=if(eval){9}else{5};
    if(size<header || size-header>4096){return 4;}
    let bool run=wire[0]!=0;
    var usize fuel=0;
    var usize i=5;
    while(i>1){i-=1;fuel=fuel*256+wire[i] as usize;}
    if(fuel>meter::cli_limit() || (!run && fuel!=0)){return 4;}
    let ref u8[] source=wire[header..size];
    if(eval){
        let i64 argument=switch(scalar::decode(1,wire[5..9])){
            case .ok(v):{v}case .err(_):{return 4;}
        };
        return respond(source,true,compute_eval(source,argument,fuel));
    }
    return respond(source,run,compute(source,run,fuel));
}

fn result::Profiled uncompiled(errors::Error error){
    return result::Profiled{.outcome=result::failed(error),.profile=0};
}

fn result::Profiled compute(ref u8[] source,bool run,usize fuel){
    let bool tagged=switch(tags::selected(source)){
        case .ok(v):{v}case .err(e):{return uncompiled(e);}
    };
    if(tagged){return compute_tagged(source,run,fuel);}
    let bool retained=switch(features::retained(source)){
        case .ok(v):{v}case .err(e):{return uncompiled(e);}
    };
    if(retained){return compute_retained(source,run,fuel);}
    return compute_ordinary(source,run,fuel);
}

fn result::Profiled compute_tagged(ref u8[] source,bool run,usize fuel){
    let program=switch(tags::compile(source)){
        case .ok(v):{v}case .err(e):{return uncompiled(e);}
    };
    let result::Outcome outcome=if(run){
        switch(tags::run(ref program,fuel)){
            case .ok(v):{result::completed(v)}case .err(e):{result::failed(e)}
        }
    }else{result::checked()};
    return result::Profiled{.outcome=outcome,.profile=9};
}
// Keep the owning image and the ordinary compiler's IR in separate call frames.
fn result::Profiled compute_retained(ref u8[] source,bool run,usize fuel){
    let programs::ReferenceReturnProgram program=switch(compiler::compile_reference_returns(
        source,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return uncompiled(compiler::public_error(e));}
    };
    let result::Outcome outcome=if(run){
        switch(programs::run_public_references(ref program,fuel)){
            case .ok(value):{result::completed(value)}case .err(e):{result::failed(e)}
        }
    }else{result::checked()};
    return result::Profiled{.outcome=outcome,.profile=8};
}

fn result::Profiled compute_ordinary(ref u8[] source,bool run,usize fuel){
    let ir::Program program=switch(compiler::compile(source)){
        case .ok(v):{v}case .err(e):{return uncompiled(e);}
    };
    let u8 profile=arrays::profile(ref program);
    let result::Outcome outcome=if(run){
        switch(vm::run(ref program,fuel)){
            case .ok(value):{result::completed(value)}case .err(e):{result::failed(e)}
        }
    }else{
        switch(verifier::verify(ref program)){
            case .ok(_):{result::checked()}case .err(e):{result::failed(e)}
        }
    };
    return result::Profiled{.outcome=outcome,.profile=profile};
}

fn result::Profiled compute_eval(ref u8[] source,i64 argument,usize fuel){
    let ir::Program program=switch(compiler::compile_eval_i32(source)){
        case .ok(v):{v}case .err(e):{return uncompiled(e);}
    };
    let result::Outcome outcome=switch(vm::eval_i32(ref program,argument,fuel)){
        case .ok(value):{result::completed(value)}case .err(e):{result::failed(e)}
    };
    return result::Profiled{.outcome=outcome,.profile=0};
}

fn i32 respond(ref u8[] source,bool run,result::Profiled outcome){
    let result::Expected expected=result::Expected{.run=run,.output=false,.source_bytes=source.len,.instructions=256};
    let bytes::Buffer payload=switch(result::encode_profiled(outcome,expected)){
        case .ok(v):{v}case .err(_):{return 4;}
    };
    let ref u8[] data=bytes::view(ref payload);
    return if(unsafe{bc_scalar_worker_finish(data as ptr u8,data.len)}!=0){0}else{4};
}
