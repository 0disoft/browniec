module host_memory_adapter;

import host_catalog as catalog;
import host_exchange as host;
import host_adapter_frame as frames;
import host_program as programs;
import host_wire as wire;
import runtime_engine as engine;
import std::bytes as bytes;

// An explicit registration from the adapter owner's trusted catalog.
struct Signature {
    u32[8] digest;
    usize import_id;
    usize count;
    u8[32] arguments;
    u8 result;
}
pub resource Route { Signature signature; cleanup { } }
pub struct Error { u32 status; }

pub fn Error engine_failure(engine::Error failure){
    return Error{.status=failure.status};
}
pub fn Error unavailable(){return Error{.status=5};}
fn Error invalid(){return Error{.status=1};}
pub fn usize byte_limit(){return 4096;}

pub fn Result<Route,catalog::Error> register(ref catalog::Catalog imports,usize import_id){
    let u32[8] digest=catalog::digest(imports)?;
    return register_bound(imports,import_id,digest);
}

// The owner computes this digest once from the same immutable Catalog.
pub fn Result<Route,catalog::Error> register_bound(ref catalog::Catalog imports,usize import_id,u32[8] digest){
    let usize count=catalog::parameter_count(imports,import_id)?;
    let u8 result=catalog::result_tag(imports,import_id)?;
    var u8[32] arguments=[0;32];
    var usize i=0;
    while(i<count){
        arguments[i]=catalog::parameter_tag(imports,import_id,i)?;
        i+=1;
    }
    return .ok(Route{.signature=Signature{.digest=digest,.import_id=import_id,.count=count,.arguments=arguments,.result=result}});
}

fn bool valid_request(ref Signature signature,ref u8[] expected){
    let Signature facts=*signature;
    return wire::decode_request(expected,ref facts.arguments[..facts.count],byte_limit()).is_ok;
}
pub fn Result<wire::Request,wire::Error> request_fields(ref Route route,ref u8[] payload){
    let ref Signature signature=ref route.signature;
    return wire::decode_request(payload,ref signature.arguments[..signature.count],byte_limit());
}
pub fn usize route_id(ref Route route){return route.signature.import_id;}

fn engine::HostRequestInfo broker_info(ref Route route,usize run,usize request,usize payload){
    let Signature signature=route.signature;
    return engine::HostRequestInfo{.run=run,.request=request,.import_id=signature.import_id,.payload_bytes=payload,
        .catalog=host::Binding{.words=signature.digest},.deadline=0,.reply_limit=0};
}
pub fn Result<u8[64],Error> broker_header(ref Route route,usize run,usize request,ref u8[] payload){
    if(!valid_request(ref route.signature,payload)){return .err(invalid());}
    let engine::HostRequestInfo info=broker_info(route,run,request,payload.len);
    return .ok(frames::header(ref info,0,payload.len));
}
pub fn Result<usize,Error> broker_reply_size(ref Route route,usize run,usize request,ref u8[] header,usize limit){
    let engine::HostRequestInfo info=broker_info(route,run,request,0);
    return switch(frames::reply_size(ref info,header,bounded_reply_limit(limit))){
        case .ok(v):{.ok(v)}case .err(_):{.err(invalid())}
    };
}
pub fn Result<u8,Error> broker_reply_kind(ref Route route,usize run,usize request,ref u8[] frame,usize limit){
    let engine::HostRequestInfo info=broker_info(route,run,request,0);
    return switch(frames::reply_kind(ref info,route.signature.result,frame,bounded_reply_limit(limit))){
        case .ok(v):{.ok(v)}case .err(_):{.err(invalid())}
    };
}

pub fn bool valid_pair(ref Route route,ref u8[] expected,u8 kind,ref u8[] response){
    let Signature signature=route.signature;
    return valid_request(ref signature,expected) && wire::decode_reply(kind,signature.result,response,byte_limit()).is_ok;
}

// Detached request for an adapter that completes outside the Engine borrow.
pub resource Dispatch { engine::HostRequestInfo info; bytes::Buffer wire; u8 result; cleanup { } }
pub fn engine::HostRequestInfo dispatch_info(ref Dispatch request){return request.info;}
pub fn ref u8[] dispatch_bytes(ref Dispatch request){return bytes::view(ref request.wire);}
pub fn u8[64] dispatch_header(ref Dispatch request){
    return frames::header(ref request.info,0,request.info.payload_bytes);
}

fn usize bounded_reply_limit(usize limit){
    return if(limit<byte_limit()){limit}else{byte_limit()};
}

pub fn Result<usize,Error> frame_reply_size(ref Dispatch request,ref u8[] prefix,usize limit){
    return switch(frames::reply_size(ref request.info,prefix,bounded_reply_limit(limit))){
        case .ok(v):{.ok(v)}case .err(_):{.err(invalid())}
    };
}

// The transport keeps the Dispatch with its originating Engine session. A
// frame supplies bytes and a reply tag, never the target Instance handle.
pub fn Result<engine::Event,Error> deliver_frame(ref mut engine::Engine owner,
    ref Dispatch request,ref u8[] frame,usize limit){
    let u8 kind=switch(frames::reply_kind(ref request.info,request.result,frame,bounded_reply_limit(limit))){
        case .ok(v):{v}case .err(_):{return .err(invalid());}
    };
    return switch(engine::reply_scalar_host(owner,request.info.run,request.info.run,
        request.info.request,kind,frame[frames::header_size()..])){
        case .ok(v):{.ok(v)}case .err(e):{.err(engine_failure(e))}
    };
}

fn Result<engine::HostRequestInfo,Error> routed(ref engine::Engine owner,usize instance,ref Route route){
    let engine::HostRequestInfo info=switch(engine::host_request_info(owner,instance)){
        case .ok(v):{v}case .err(e):{return .err(engine_failure(e));}
    };
    let ref Signature signature=ref route.signature;
    if(info.import_id!=signature.import_id || !programs::same_digest(ref info.catalog.words,ref signature.digest)){
        return .err(unavailable());
    }
    return .ok(info);
}

pub fn Result<Dispatch,Error> claim_detached(ref mut engine::Engine owner,usize instance,ref Route route,usize limit){
    let engine::HostRequestInfo info=routed(owner,instance,route)?;
    if(info.payload_bytes>limit || info.payload_bytes>byte_limit()){return .err(invalid());}
    let bytes::Buffer owned=snapshot_request(owner,instance,route)?;
    switch(engine::claim_host_request(owner,instance,ref info)){
        case .ok(_):{}case .err(e):{return .err(engine_failure(e));}
    };
    return .ok(Dispatch{.info=info,.wire=owned,.result=route.signature.result});
}
fn Result<bytes::Buffer,Error> snapshot_request(ref engine::Engine owner,usize instance,ref Route route){
    let ref u8[] actual=switch(engine::host_request_payload(owner,instance)){
        case .ok(v):{v}case .err(e):{return .err(engine_failure(e));}
    };
    if(!valid_request(ref route.signature,actual)){return .err(invalid());}
    return switch(bytes::copy(actual)){
        case .ok(v):{.ok(v)}case .err(_):{.err(Error{.status=6})}
    };
}

// One synchronous, in-memory match. Only caller-owned bytes survive the
// Engine borrow. Neither a miss nor an invalid response claims the request.
pub fn Result<engine::Event,Error> dispatch(ref mut engine::Engine owner,usize instance,
    ref Route route,ref u8[] expected,u8 kind,ref u8[] response){
    let engine::HostRequestInfo info=routed(owner,instance,route)?;
    if(info.payload_bytes!=expected.len || !valid_pair(route,expected,kind,response)){return .err(invalid());}
    {
        let ref u8[] actual=switch(engine::host_request_payload(owner,instance)){
            case .ok(v):{v}case .err(e):{return .err(engine_failure(e));}
        };
        if(!bytes::equal(actual,expected)){return .err(invalid());}
    }
    switch(engine::claim_host_request(owner,instance,ref info)){
        case .ok(_):{}case .err(e):{return .err(engine_failure(e));}
    };
    return switch(engine::reply_scalar_host(owner,instance,info.run,info.request,kind,response)){
        case .ok(v):{.ok(v)}case .err(e):{.err(engine_failure(e))}
    };
}
