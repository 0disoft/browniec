use lexer as lex
use errors as errors

// This reader is isolated from the rule grammar. It emits a candidate for
// review. The ABI host compiles it with the current front end before use.
export struct Candidate { buffer: [4096]u8
 used: usize
 error: usize
 offset: usize }
put(out: edit Candidate,text: view []u8) -> result[usize, errors.Error]{
    if(text.len>4096-out.used){return .err(errors.make(4,0))}
    var i: usize=0
    for(i<text.len){
        at: usize=out.used
        out.buffer[at]=text[i]
        out.used=at+1
i+=1
    }
    return .ok(i)
}
word(src: view []u8,s: view lex.State,key: view []u8) -> bool{
    return s.kind==2 && lex.equal(src[s.begin..s.end],key)
}
expect(src: view []u8,s: edit lex.State,kind: u8) -> result[usize, errors.Error]{
    if(s.kind!=kind){return .err(errors.make(2,s.begin))}
    return lex.next_raw(src,s)
}
integer(src: view []u8,s: edit lex.State) -> result[usize, errors.Error]{
    if(!word(src,s,b"i32") && !word(src,s,b"i64") && !word(src,s,b"bool")){
        return .err(errors.make(3,s.begin))
    }
    return expect(src,s,2)
}
named(src: view []u8,s: edit lex.State,out: edit Candidate) -> result[usize, errors.Error]{
    start: usize=s.begin
    end: usize=s.end
    discard try integer(src,s)
    discard try put(out,src[s.begin..s.end])
    discard try put(out,b": ")
    discard try put(out,src[start..end])
    return expect(src,s,2)
}
rewrite(src: view []u8,out: edit Candidate) -> result[usize, errors.Error]{
    var s: lex.State=lex.empty()
    discard try lex.next_raw(src,edit  s)
    if(!word(src,view s,b"module")){return .err(errors.make(2,s.begin))}
    discard try expect(src,edit  s,2)
    if(!word(src,view s,b"main")){return .err(errors.make(2,s.begin))}
    discard try expect(src,edit  s,2)
    discard try expect(src,edit  s,59)
    if(!word(src,view s,b"fn")){return .err(errors.make(2,s.begin))}
    discard try expect(src,edit  s,2)
    result: usize=s.begin
    end: usize=s.end
    discard try integer(src,edit  s)
    if(!word(src,view s,b"evaluate")){return .err(errors.make(2,s.begin))}
    discard try expect(src,edit  s,2)
    discard try expect(src,edit  s,40)
    discard try put(out,b"rule evaluate(")
    discard try named(src,edit  s,out)
    for(s.kind==44){
        discard try put(out,b", ")
        discard try expect(src,edit  s,44)
        discard try named(src,edit  s,out)
    }
    discard try expect(src,edit  s,41)
    discard try put(out,b"): ")
    discard try put(out,src[result..end])
    discard try put(out,b" ")
    if(s.kind!=123){return .err(errors.make(2,s.begin))}
    var depth: usize=0
    var start: bool=false
    var prev: u8=0
    for(s.kind!=0){
        kind: u8=s.kind
        if(kind==125){
            if(depth==0){return .err(errors.make(2,s.begin))}
            depth-=1
        }
        if(start){
            var i: usize=0
            for(i<depth){discard try put(out,b"    ")
i+=1}
        }
        if(word(src,view s,b"let") || word(src,view s,b"var")){
            if(word(src,view s,b"var")){discard try put(out,b"var ")}
            discard try expect(src,edit  s,2)
            discard try named(src,edit  s,out)
            start=false
        }else{
            if(!start && prev!=0 && prev!=40 && prev!=33 && kind!=41 && kind!=59 && kind!=44){
                discard try put(out,b" ")
            }
            if(kind!=59){discard try put(out,src[s.begin..s.end])}
            if(kind==123){depth+=1}
            discard try lex.next_raw(src,edit  s)
            start=kind==59 || kind==123 || kind==125
            if(start){discard try put(out,b"\n")}
            if(depth==0 && s.kind!=0){return .err(errors.make(2,s.begin))}
        }
        prev=kind
    }
    return .ok(out.used)
}
export convert(data: *const u8,length: usize,target: edit []u8) -> [3]usize{
    src: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    var out: Candidate=Candidate{buffer:[0 repeat 4096],used:0,error:0,offset:0}
    switch(rewrite(src,edit  out)){
        case .ok(_):{}
        case .err(e):{out.error=e.kind as usize
out.offset=e.offset}
    }
    var status: [3]usize=[0 repeat 3]
    status[0]=out.used
status[1]=out.error
status[2]=out.offset
    if(out.error==0 && out.used<=target.len){
        var i: usize=0
        for(i<out.used){target[i]=out.buffer[i]
i+=1}
    }
    return status
}
