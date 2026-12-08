module cli_host_fixture;

import catalog_digest as hashes;
import cells as cells;
import cli_host_replies as replies;
import cli_local_file as files;
import cli_run_configuration as configuration;
import errors as errors;
import host_catalog as catalog;
import host_memory_adapter as adapter;
import host_wire as wire;
import render as render;
import runtime_policy_json as json;
import scalar_codec as scalar;
import std::bytes as bytes;
import std::io as io;
import std::num as num;

struct Value { u8 kind; json::Span source; json::Span blob; }
struct Request { Value[32] fields; usize count; usize start; }
struct Reply { u8 kind; Value value; }

fn Value empty(){
    let json::Span absent=json::Span{.begin=0,.end=0};
    return Value{.kind=0,.source=absent,.blob=absent};
}

fn Result<Value,json::Error> value(ref u8[] source,ref mut json::Cursor c,ref mut bytes::Buffer blob){
    let usize start=c.token.begin;
    let u8 kind=c.token.kind;
    if(kind==2 || kind==3 || kind==4){
        let usize end=c.token.end;
        discard json::next(source,c)?;
        return .ok(Value{.kind=kind,.source=json::Span{.begin=start,.end=end},.blob=json::Span{.begin=0,.end=0}});
    }
    if(kind!=91){return .err(json::error(.Value,start));}
    let usize begin=bytes::len(blob);
    discard json::take(source,c,91)?;
    if(c.token.kind!=93){while(true){
        if(bytes::len(blob)-begin==adapter::byte_limit()){return .err(json::error(.Limit,c.token.begin));}
        let usize n=json::integer(source,c,0,255)?;
        let i64 wide=switch(num::i64_from_usize(n)){case .ok(v):{v}case .err(_):{return .err(json::error(.Value,start));}};
        let u8 octet=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(json::error(.Value,start));}};
        let u8[1] single=[octet];
        if(!bytes::append(blob,ref single).is_ok){return .err(json::error(.Allocation,start));}
        if(c.token.kind==93){break;}
        discard json::take(source,c,44)?;
    }}
    let usize end=c.token.end;
    discard json::take(source,c,93)?;
    return .ok(Value{.kind=kind,.source=json::Span{.begin=start,.end=end},
        .blob=json::Span{.begin=begin,.end=bytes::len(blob)}});
}

fn Result<Request,json::Error> request(ref u8[] source,ref mut json::Cursor c,ref mut bytes::Buffer blob){
    var Request row=Request{.fields=[empty();32],.count=0,.start=c.token.begin};
    discard json::take(source,c,91)?;
    if(c.token.kind!=93){while(true){
        let usize i=row.count;
        if(i==32){return .err(json::error(.Limit,c.token.begin));}
        row.fields[i]=value(source,c,blob)?;
        row.count+=1;
        if(c.token.kind==93){break;}
        discard json::take(source,c,44)?;
    }}
    discard json::take(source,c,93)?;
    return .ok(row);
}

fn Result<Reply,json::Error> reply(ref u8[] source,ref mut json::Cursor c,ref mut bytes::Buffer blob){
    discard json::take(source,c,123)?;
    let usize selected=json::field(source,c,b"ok|err|fatal")?;
    let Value item=value(source,c,blob)?;
    if(selected==2 && item.kind!=3){return .err(json::error(.Value,item.source.begin));}
    discard json::take(source,c,125)?;
    return .ok(Reply{.kind=if(selected==0){0}else if(selected==1){1}else{2},.value=item});
}

fn Result<usize,json::Error> unsigned(ref u8[] digits,usize at){
    var usize result=0;
    var usize i=0;
    while(i<digits.len){
        let u8 ch=digits[i];
        if(ch<48 || ch>57){return .err(json::error(.Value,at));}
        let usize digit=(ch-48) as usize;
        if(result>(18446744073709551615-digit)/10){return .err(json::error(.Value,at));}
        result=result*10+digit;i+=1;
    }
    return .ok(result);
}

fn Result<wire::Field,json::Error> bind(ref u8[] source,Value item,u8 tag){
    let usize at=item.source.begin;
    let json::Error invalid=json::error(.Value,at);
    if(tag==7){
        if(item.kind!=91){return .err(invalid);}
        return .ok(wire::Field{.tag=tag,.scalar=0,.start=item.blob.begin,.length=item.blob.end-item.blob.begin});
    }
    var i64 cell=0;
    if(tag==1){
        if(item.kind!=3 && item.kind!=4){return .err(invalid);}
        cell=if(item.kind==3){1}else{0};
    }else{
        if(item.kind!=2){return .err(invalid);}
        let ref u8[] digits=source[at..item.source.end];
        if(tag==3 || tag==4){
            cell=switch(num::parse_i64_decimal(digits)){case .ok(v):{v}case .err(_):{return .err(invalid);}};
        }else{
            let usize n=unsigned(digits,at)?;
            cell=switch(cells::pack(n,at)){case .ok(v):{v}case .err(_):{return .err(invalid);}};
        }
        if(!scalar::fits(wire::scalar_tag(tag),cell)){return .err(invalid);}
    }
    return .ok(wire::Field{.tag=tag,.scalar=cell,.start=0,.length=0});
}

fn Result<usize,json::Error> hex(ref mut bytes::Buffer out,ref u8[] data){
    let ref u8[] digits=b"0123456789abcdef";
    var bytes::Buffer encoded=bytes::empty();
    if(!bytes::resize_zeroed(ref mut encoded,2*data.len).is_ok){return .err(json::error(.Allocation,0));}
    var usize i=0;
    {
        let ref mut u8[] scratch=bytes::view_mut(ref mut encoded);
        while(i<data.len){
            let usize octet=data[i] as usize;
            scratch[2*i]=digits[octet/16];scratch[2*i+1]=digits[octet%16];i+=1;
        }
    }
    return json::append(out,bytes::view(ref encoded));
}

fn Result<usize,json::Error> append_pair(ref mut bytes::Buffer out,usize id,ref u8[] source,ref Request call,
    Reply answer,ref catalog::Catalog catalog,ref u8[] blob){
    let json::Error invalid=json::error(.Value,call.start);
    let usize count=switch(catalog::parameter_count(catalog,id)){case .ok(v):{v}case .err(_):{return .err(invalid);}};
    if(call.count!=count){return .err(invalid);}
    var wire::Field[32] fields=[wire::empty_field();32];
    var usize i=0;
    while(i<count){
        let u8 tag=switch(catalog::parameter_tag(catalog,id,i)){case .ok(v):{v}case .err(_):{return .err(invalid);}};
        fields[i]=bind(source,call.fields[i],tag)?;i+=1;
    }
    let usize request_size=switch(wire::request_size(ref fields[..count],blob,adapter::byte_limit())){
        case .ok(v):{v}case .err(_):{return .err(json::error(.Limit,call.start));}
    };
    var u8[4096] request_data=[0;4096];
    if(!wire::encode_request(ref fields[..count],blob,ref mut request_data[..request_size],adapter::byte_limit()).is_ok){
        return .err(invalid);
    }
    let u8 result=switch(catalog::result_tag(catalog,id)){case .ok(v):{v}case .err(_):{return .err(invalid);}};
    let wire::Field field=if(answer.kind==2){wire::empty_field()}
        else{bind(source,answer.value,if(answer.kind==1){5}else{result})?};
    let usize length=if(answer.kind==2){0}else{8+if(field.tag==7){field.length}else{scalar::width(wire::scalar_tag(field.tag))}};
    var u8[4096] reply_data=[0;4096];
    if(length>adapter::byte_limit() ||
       !wire::encode_reply(answer.kind,result,field,blob,ref mut reply_data[..length],adapter::byte_limit()).is_ok){
        return .err(json::error(.Value,answer.value.source.begin));
    }
    discard json::append(out,b"{\"import_id\":")?;
    if(!bytes::append_usize(out,id).is_ok){return .err(json::error(.Allocation,0));}
    discard json::append(out,b",\"request_hex\":\"")?;
    discard hex(out,ref request_data[..request_size])?;
    discard json::append(out,b"\",\"kind\":")?;
    if(!bytes::append_usize(out,answer.kind as usize).is_ok){return .err(json::error(.Allocation,0));}
    discard json::append(out,b",\"reply_hex\":\"")?;
    discard hex(out,ref reply_data[..length])?;
    return json::append(out,b"\"}");
}

fn Result<usize,json::Error> row(ref u8[] source,ref mut json::Cursor c,ref mut bytes::Buffer out,ref catalog::Catalog imports){
    let usize start=c.token.begin;
    discard json::take(source,c,123)?;
    var bool[3] seen=[false;3];
    var usize id=0;
    var Request call=Request{.fields=[empty();32],.count=0,.start=start};
    var Reply answer=Reply{.kind=2,.value=empty()};
    var bytes::Buffer blob=bytes::empty();
    while(true){
        let usize at=c.token.begin;
        let usize field=json::field(source,c,b"import_id|request|reply")?;
        discard json::mark(ref mut seen,field,at)?;
        if(field==0){id=json::integer(source,c,0,catalog::import_limit()-1)?;}
        else if(field==1){call=request(source,c,ref mut blob)?;}
        else{answer=reply(source,c,ref mut blob)?;}
        if(c.token.kind==125){break;}
        discard json::take(source,c,44)?;
    }
    discard json::complete(ref seen,start)?;
    discard json::take(source,c,125)?;
    return append_pair(out,id,source,ref call,answer,imports,bytes::view(ref blob));
}

fn Result<bytes::Buffer,json::Error> convert(ref u8[] source,ref catalog::Catalog imports,u32[8] digest){
    var json::Cursor c=json::start(source)?;
    discard json::take(source,ref mut c,123)?;
    var bytes::Buffer out=bytes::empty();
    let u8[64] hash=hashes::hexadecimal(digest);
    discard json::append(ref mut out,b"{\"schema\":\"brownie.host-replies/1\",\"catalog_sha256\":\"")?;
    discard json::append(ref mut out,ref hash)?;
    discard json::append(ref mut out,b"\",\"replies\":[")?;
    var bool[2] seen=[false;2];
    while(true){
        let usize at=c.token.begin;
        let usize key=json::field(source,ref mut c,b"schema|replies")?;
        discard json::mark(ref mut seen,key,at)?;
        if(key==0){discard json::constant(source,ref mut c,b"brownie.host-replies.typed/1")?;}
        else{
            discard json::take(source,ref mut c,91)?;
            var usize count=0;
            if(c.token.kind!=93){while(true){
                if(count==64){return .err(json::error(.Limit,c.token.begin));}
                if(count!=0){discard json::append(ref mut out,b",")?;}
                discard row(source,ref mut c,ref mut out,imports)?;
                count+=1;
                if(c.token.kind==93){break;}
                discard json::take(source,ref mut c,44)?;
            }}
            discard json::take(source,ref mut c,93)?;
        }
        if(c.token.kind==125){break;}
        discard json::take(source,ref mut c,44)?;
    }
    discard json::complete(ref seen,c.token.begin)?;
    discard json::take(source,ref mut c,125)?;
    if(c.token.kind!=0){return .err(json::error(.Json,c.token.begin));}
    discard json::append(ref mut out,b"]}\n")?;
    return .ok(out);
}

@effects(console)
fn i32 failure(errors::Error error){return render::selected_outcome(.Text,false,true,0,error,0);}

@effects(console,filesystem)
pub fn i32 cli(usize argc){
    if(argc!=4){return failure(errors::absent(10,0));}
    let catalog::Catalog imports=switch(configuration::read_catalog(2)){case .ok(v):{v}case .err(e):{return failure(e);}};
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return failure(configuration::catalog_failure(e));}
    };
    let files::File file=switch(files::open(3,json::byte_limit(),10)){case .ok(v):{v}case .err(e):{return failure(e);}};
    let bytes::Buffer out=switch(convert(files::view(ref file),ref imports,digest)){
        case .ok(v):{v}case .err(e):{return failure(replies::problem(e));}
    };
    let ref u8[] result=bytes::view(ref out);
    // Reuse the replay parser's duplicate, digest and envelope checks before publishing JSON.
    switch(replies::parse(result,ref imports,digest)){
        case .ok(_):{} case .err(e):{return failure(replies::problem(e));}
    };
    return switch(io::write_bytes(result)){case .ok(n):{if(n==result.len){0}else{7}}case .err(_):{7}};
}
