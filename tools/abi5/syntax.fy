module syntax;

import ir as ir;
import lexer as lex;
import cells as cells;
import errors as errors;

pub struct Local { ir::Name name; usize reg; bool writable; bool live; }
pub struct Layout { ir::Name name; usize first; usize end; usize width; }
pub struct Field { ir::Name name; usize offset; u8 tag; bool big; }
pub struct Parser {
    Layout[64] layouts; usize types; Field[512] fields; usize fields_used;
    lex::State token; bool newline; bool line_bound; usize nesting;
    Local[512] locals; usize count; usize function; bool rule;
}
pub fn bool same(ref u8[] src,ir::Name a,ir::Name b){
    return lex::equal(src[a.start..a.end],src[b.start..b.end]);
}
pub fn bool word(ref u8[] src,ref Parser s,ref u8[] key){
    return s.token.kind==2 && lex::equal(src[s.token.begin..s.token.end],key);
}
pub fn Result<usize,errors::Error> take(ref u8[] src,ref mut Parser s,u8 kind){
    let usize at=s.token.begin;
    if(s.token.kind!=kind || (s.line_bound && s.newline)){return .err(errors::make(2,at));}
    if(kind==40 || kind==91){s.nesting+=1;}
    if(kind==41 || kind==93){
        if(s.nesting==0){return .err(errors::make(2,at));}
        s.nesting-=1;
    }
    var usize i=s.token.end;
    // The source cap and instruction limits bound the whole parse.
    s.token.tokens=0;
    discard lex::next_raw(src,ref mut s.token)?;
    if(s.token.kind==1 && s.token.end==s.token.begin+1 && s.token.value==0 &&
       s.token.end<src.len && src[s.token.end]==120){
        var usize pos=s.token.end+1;
        let usize start=pos;
        var i64 magnitude=0;
        while(pos<src.len){
            let u8 c=src[pos];
            var usize digit=0;
            if(c>=48 && c<=57){digit=(c-48) as usize;}
            else if(c>=65 && c<=70){digit=(c-55) as usize;}
            else if(c>=97 && c<=102){digit=(c-87) as usize;}
            else{break;}
            if(pos-start>=16){return .err(errors::make(3,start));}
            magnitude=cells::add(cells::mul(magnitude,16),cells::size(digit));
            pos+=1;
        }
        if(pos==start){return .err(errors::make(2,start));}
        s.token.cursor=pos;s.token.end=pos;
        s.token.value=magnitude;
        s.token.min_magnitude=magnitude == -9223372036854775808;
    }
    s.newline=false;
    while(i<s.token.begin){
        if(src[i]==10 && s.nesting==0){s.newline=true;}
        i+=1;
    }
    return .ok(at);
}
pub fn u8 type_id(ref u8[] src,ref Parser s){
    if(word(src,s,b"i32")){return 1;}
    if(word(src,s,b"bool")){return 2;}
    if(word(src,s,b"i8")){return 3;}
    if(word(src,s,b"i16")){return 4;}
    if(word(src,s,b"u16")){return 5;}
    if(word(src,s,b"u64")){return 6;}
    if(word(src,s,b"bytes")){return 7;}
    if(word(src,s,b"i64")){return 9;}
    if(word(src,s,b"u8")){return 10;}
    if(word(src,s,b"u32")){return 11;}
    if(word(src,s,b"index")){return 12;}
    return 0;
}
pub fn Result<u8,errors::Error> read_type(ref u8[] src,ref mut Parser s){
    let u8 t=type_id(src,s);
    if(t==0){return .err(errors::make(3,s.token.begin));}
    discard take(src,s,2)?;
    return .ok(t);
}
// Intern structural wrapper types. Neither the call ABI nor user input
// can forge a tag. A zero failure type denotes the empty maybe variant.
pub fn Result<u8,errors::Error> declared(ref u8[] src,ref mut Parser s,ref mut ir::Workspace p){
    let bool pair=word(src,s,b"result");
    if(!pair && !word(src,s,b"maybe")){return read_type(src,s);}
    let usize at=take(src,s,2)?;
    discard take(src,s,91)?;
    let u8 good=read_type(src,s)?;
    var u8 bad=0;
    if(pair){discard take(src,s,44)?;bad=read_type(src,s)?;}
    discard take(src,s,93)?;
    if(good==7 || bad==7){return .err(errors::make(3,at));}
    var u8 id=16;
    while(id<p.next_type){
        if(p.success[id as usize]==good && p.failure[id as usize]==bad){return .ok(id);}
        id+=1;
    }
    if(id==255){return .err(errors::make(4,at));}
    p.success[id as usize]=good;
    p.failure[id as usize]=bad;
    p.next_type+=1;
    return .ok(id);
}
pub fn Result<ir::Name,errors::Error> name(ref u8[] src,ref mut Parser s){
    let ir::Name n=ir::Name{.start=s.token.begin,.end=s.token.end};
    if(n.end-n.start>64 || type_id(src,s)!=0 || word(src,s,b"if") || word(src,s,b"else") ||
       word(src,s,b"var") || word(src,s,b"return") || word(src,s,b"rule") || word(src,s,b"fn") ||
       word(src,s,b"for") || word(src,s,b"in") || word(src,s,b"while") || word(src,s,b"limit") ||
       word(src,s,b"fail") || word(src,s,b"true") || word(src,s,b"false") || word(src,s,b"let") ||
       word(src,s,b"min") || word(src,s,b"max") || word(src,s,b"wrap") || word(src,s,b"sat") ||
       word(src,s,b"slice") || word(src,s,b"edit") || word(src,s,b"maybe") || word(src,s,b"result") || word(src,s,b"none") ||
       word(src,s,b"some") || word(src,s,b"ok") || word(src,s,b"err") ||
       word(src,s,b"match") || word(src,s,b"try") || word(src,s,b"narrow")){
        return .err(errors::make(2,n.start));
    }
    discard take(src,s,2)?;
    return .ok(n);
}
pub fn usize lookup(ref u8[] src,ref Parser s,ir::Name n){
    var usize i=0;
    while(i<s.count){
        if(same(src,n,s.locals[i].name)){return i;}
        i+=1;
    }
    return 512;
}
pub fn Result<usize,errors::Error> bind(ref u8[] src,ref mut Parser s,ir::Name n,usize reg,bool writable){
    if(s.count==512){return .err(errors::make(4,n.start));}
    if(lookup(src,s,n)!=512){return .err(errors::make(3,n.start));}
    let usize pos=s.count;
    s.locals[pos]=Local{.name=n,.reg=reg,.writable=writable,.live=true};
    s.count+=1;
    return .ok(reg);
}
pub fn u8 operation(u8 k){
    if(k==43){return 2;}if(k==45){return 3;}if(k==42){return 4;}
    if(k==47){return 5;}if(k==37){return 6;}
    if(k==128){return 11;}if(k==129){return 12;}
    if(k==60){return 13;}if(k==130){return 14;}if(k==62){return 15;}if(k==131){return 16;}
    if(k==132){return 20;}if(k==133){return 21;}
    return 0;
}
pub fn u8 precedence(u8 op){
    if(op==0){return 0;}if(op==21){return 1;}if(op==20){return 2;}
    if(op>=11){return 3;}if(op<4){return 4;}return 5;
}
