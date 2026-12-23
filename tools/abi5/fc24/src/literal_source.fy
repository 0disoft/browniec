use errors as errors
use std.text as utf8
use std.num as num
use source_snapshot as sources

// Compiler-owned scratch only. Raw spans include the prefix and both quotes;
// only data[..length] is payload. No view into this temporary may escape.
export struct Decoded { data: [4096]u8
 begin: usize
 end: usize
 length: usize
 text: bool }
struct Token { end: usize
 length: usize
 text: bool }
invalid(at: usize) -> errors.Error{return errors.make(1,at)}
limit(at: usize) -> errors.Error{return errors.make(4,at)}
export kind(source: view []u8,begin: usize) -> u8{
    if(begin>=source.len){return 0}
    if(source[begin]==34){return 4}
    if(source[begin]==98 && begin+1<source.len && source[begin+1]==34){return 3}
    return 0
}
hex(value: u8,at: usize) -> result[usize, errors.Error]{
    if(value>=48 && value<=57){return .ok((value-48) as usize)}
    if(value>=65 && value<=70){return .ok((value-65) as usize+10)}
    if(value>=97 && value<=102){return .ok((value-97) as usize+10)}
    return .err(invalid(at))
}
octet(value: usize,at: usize) -> result[u8, errors.Error]{
    wide: i64=switch(num.i64_from_usize(value)){
        case .ok(v):{v}case .err(_):{return .err(invalid(at))}
    }
    return switch(num.u8_from_i64(wide)){case .ok(v):{.ok(v)}case .err(_):{.err(invalid(at))}}
}
append(data: edit []u8,used: usize,value: u8,at: usize) -> result[usize, errors.Error]{
    if(used>=data.len){return .err(limit(at))}data[used]=value
return .ok(used+1)
}
scalar(data: edit []u8,used: usize,value: usize,at: usize) -> result[usize, errors.Error]{
    if(value>1114111 || (value>=55296 && value<=57343)){return .err(invalid(at))}
    count: usize=if(value<=127){1}else if(value<=2047){2}else if(value<=65535){3}else{4}
    if(used>data.len || count>data.len-used){return .err(limit(at))}
    var encoded: [4]u8=[0 repeat 4]
    if(count==1){encoded[0]=try octet(value,at)}
    else if(count==2){
        encoded[0]=try octet(192+value/64,at)
encoded[1]=try octet(128+value%64,at)
    }else if(count==3){
        encoded[0]=try octet(224+value/4096,at)
encoded[1]=try octet(128+(value/64)%64,at)
        encoded[2]=try octet(128+value%64,at)
    }else{
        encoded[0]=try octet(240+value/262144,at)
encoded[1]=try octet(128+(value/4096)%64,at)
        encoded[2]=try octet(128+(value/64)%64,at)
encoded[3]=try octet(128+value%64,at)
    }
    var i: usize=0
for(i<count){data[used+i]=encoded[i]
i+=1}return .ok(used+count)
}
// Private staging may contain partial bytes on error. Callers publish nothing
// until this returns successfully, including complete source/cooked UTF-8 checks.
read(source: view []u8,begin: usize,data: edit []u8,ceiling: usize) -> result[Token, errors.Error]{
    if(source.len>ceiling){return .err(limit(ceiling))}
    tag: u8=kind(source,begin)
if(tag==0){return .err(invalid(begin))}
    text: bool=tag==4
var at: usize=begin+if(text){1}else{2}
var used: usize=0
    for(at<source.len){
        value: u8=source[at]
        if(value==34){
            end: usize=at+1
            if(!utf8.validate_utf8(source[begin..end]).is_ok ||
                (text && !utf8.validate_utf8(data[..used]).is_ok)){return .err(invalid(begin))}
            return .ok(Token{end:end,length:used,text:text})
        }
        if(value==0 || value==10 || value==13 ||
            (value==239 && source.len-at>=3 && source[at+1]==187 && source[at+2]==191)){
            return .err(invalid(at))
        }
        if(value!=92){used=try append(data,used,value,at)
at+=1
continue}
        escaped: usize=at
        if(source.len-at<2){return .err(invalid(escaped))}
        code: u8=source[at+1]
var decoded: u8=0
        if(code==117){
            if(!text || source.len-at<3 || source[at+2]!=123){return .err(invalid(escaped))}
            at+=3
var digits: usize=0
var point: usize=0
            for(at<source.len && source[at]!=125){
                if(digits==6){return .err(invalid(escaped))}
                point=point*16+try hex(source[at],escaped)
digits+=1
at+=1
            }
            if(digits==0 || at==source.len){return .err(invalid(escaped))}
            used=try scalar(data,used,point,escaped)
at+=1
continue
        }
        if(code==120){
            if(source.len-at<4){return .err(invalid(escaped))}
            high: usize=try hex(source[at+2],escaped)
low: usize=try hex(source[at+3],escaped)
            decoded=try octet(high*16+low,escaped)
at+=4
        }else{
            if(code==92 || code==34){decoded=code}
            else if(code==110){decoded=10}else if(code==114){decoded=13}
            else if(code==116){decoded=9}else if(code==48){decoded=0}
            else{return .err(invalid(escaped))}
            at+=2
        }
        used=try append(data,used,decoded,escaped)
    }
    return .err(invalid(begin))
}
// Lexing needs only the raw end. Keep decoded scratch out of lexer::State.
export scan(source: view []u8,begin: usize) -> result[usize, errors.Error]{
    var data: [4096]u8=[0 repeat 4096]
token: Token=try read(source,begin,edit  data,sources.wide_limit())
    return .ok(token.end)
}
