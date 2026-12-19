module migration;

import lexer as lex;
import errors as errors;

// This reader is isolated from the rule grammar. It emits a candidate for
// review. The ABI host compiles it with the current front end before use.
pub struct Candidate { u8[4096] buffer; usize used; usize error; usize offset; }
fn Result<usize,errors::Error> put(ref mut Candidate out,ref u8[] text){
    if(text.len>4096-out.used){return .err(errors::make(4,0));}
    var usize i=0;
    while(i<text.len){
        let usize at=out.used;
        out.buffer[at]=text[i];
        out.used=at+1;i+=1;
    }
    return .ok(i);
}
fn bool word(ref u8[] src,ref lex::State s,ref u8[] key){
    return s.kind==2 && lex::equal(src[s.begin..s.end],key);
}
fn Result<usize,errors::Error> expect(ref u8[] src,ref mut lex::State s,u8 kind){
    if(s.kind!=kind){return .err(errors::make(2,s.begin));}
    return lex::next_raw(src,s);
}
fn Result<usize,errors::Error> integer(ref u8[] src,ref mut lex::State s){
    if(!word(src,s,b"i32") && !word(src,s,b"i64") && !word(src,s,b"bool")){
        return .err(errors::make(3,s.begin));
    }
    return expect(src,s,2);
}
fn Result<usize,errors::Error> named(ref u8[] src,ref mut lex::State s,ref mut Candidate out){
    let usize start=s.begin;
    let usize end=s.end;
    discard integer(src,s)?;
    discard put(out,src[s.begin..s.end])?;
    discard put(out,b": ")?;
    discard put(out,src[start..end])?;
    return expect(src,s,2);
}
fn Result<usize,errors::Error> rewrite(ref u8[] src,ref mut Candidate out){
    var lex::State s=lex::empty();
    discard lex::next_raw(src,ref mut s)?;
    if(!word(src,ref s,b"module")){return .err(errors::make(2,s.begin));}
    discard expect(src,ref mut s,2)?;
    if(!word(src,ref s,b"main")){return .err(errors::make(2,s.begin));}
    discard expect(src,ref mut s,2)?;
    discard expect(src,ref mut s,59)?;
    if(!word(src,ref s,b"fn")){return .err(errors::make(2,s.begin));}
    discard expect(src,ref mut s,2)?;
    let usize result=s.begin;
    let usize end=s.end;
    discard integer(src,ref mut s)?;
    if(!word(src,ref s,b"evaluate")){return .err(errors::make(2,s.begin));}
    discard expect(src,ref mut s,2)?;
    discard expect(src,ref mut s,40)?;
    discard put(out,b"rule evaluate(")?;
    discard named(src,ref mut s,out)?;
    while(s.kind==44){
        discard put(out,b", ")?;
        discard expect(src,ref mut s,44)?;
        discard named(src,ref mut s,out)?;
    }
    discard expect(src,ref mut s,41)?;
    discard put(out,b"): ")?;
    discard put(out,src[result..end])?;
    discard put(out,b" ")?;
    if(s.kind!=123){return .err(errors::make(2,s.begin));}
    var usize depth=0;
    var bool start=false;
    var u8 prev=0;
    while(s.kind!=0){
        let u8 kind=s.kind;
        if(kind==125){
            if(depth==0){return .err(errors::make(2,s.begin));}
            depth-=1;
        }
        if(start){
            var usize i=0;
            while(i<depth){discard put(out,b"    ")?;i+=1;}
        }
        if(word(src,ref s,b"let") || word(src,ref s,b"var")){
            if(word(src,ref s,b"var")){discard put(out,b"var ")?;}
            discard expect(src,ref mut s,2)?;
            discard named(src,ref mut s,out)?;
            start=false;
        }else{
            if(!start && prev!=0 && prev!=40 && prev!=33 && kind!=41 && kind!=59 && kind!=44){
                discard put(out,b" ")?;
            }
            if(kind!=59){discard put(out,src[s.begin..s.end])?;}
            if(kind==123){depth+=1;}
            discard lex::next_raw(src,ref mut s)?;
            start=kind==59 || kind==123 || kind==125;
            if(start){discard put(out,b"\n")?;}
            if(depth==0 && s.kind!=0){return .err(errors::make(2,s.begin));}
        }
        prev=kind;
    }
    return .ok(out.used);
}
pub fn usize[3] convert(ptr u8 data,usize length,ref mut u8[] target){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    var Candidate out=Candidate{.buffer=[0;4096],.used=0,.error=0,.offset=0};
    switch(rewrite(src,ref mut out)){
        case .ok(_):{}
        case .err(e):{out.error=e.kind as usize;out.offset=e.offset;}
    };
    var usize[3] status=[0;3];
    status[0]=out.used;status[1]=out.error;status[2]=out.offset;
    if(out.error==0 && out.used<=target.len){
        var usize i=0;
        while(i<out.used){target[i]=out.buffer[i];i+=1;}
    }
    return status;
}
