module main;

import errors as errors;
import bulk as bulk;
import lexer as lex;
import arithmetic as math;
import cells as cells;
import catalog_digest as sha;
import runtime_clock as clock;
import migration as migration;
import std::text as text;
import std::num as num;

unsafe extern C fn u32 bc5_stopped();
unsafe extern C fn void bc5_marker(u32 index);
@ffi_borrow(Result)
unsafe extern C fn ptr u8 bc5_witness();

// IDs are part of the typed ABI. Bytes are an immutable external view.
struct Name { usize start; usize end; }
// The VM fetches operands and price together. Error locations and
// immediates are indexed by the original PC only when needed.
struct Inst { u8 op; u8 tag; u8 price; u8 pair; usize a; usize b; }
struct Function { Name name; usize start; usize count; u8 result; }
struct Program {
    u8[64] digest; usize count; usize entry; usize functions;
    Function[128] fnlist; Inst[4096] code; usize[4096] sites; i64[4096] constants;
    u8[256] success; u8[256] failure; u8 next_type;
}
struct Event { i64 value; usize used; usize offset; usize error; usize detail; }
struct Local { Name name; usize reg; bool writable; bool live; }
struct Layout { Name name; usize first; usize end; usize width; }
struct Field { Name name; usize offset; u8 tag; bool big; }
struct Parser {
    Layout[64] layouts; usize types; Field[512] fields; usize fields_used;
    lex::State token; bool newline; usize nesting;
    Local[512] locals; usize count; usize function; bool rule;
}
fn Name blank(){return Name{.start=0,.end=0};}
fn Program empty(){
    let Function f=Function{.name=blank(),.start=0,.count=0,.result=0};
    let Inst inst=Inst{.op=0,.tag=0,.price=0,.pair=0,.a=0,.b=0};
    return Program{.digest=[0;64],.count=0,.entry=128,.functions=0,.fnlist=[f;128],.code=[inst;4096],.sites=[0;4096],.constants=[0;4096],.success=[0;256],.failure=[0;256],.next_type=16};
}
fn Event event(i64 value,usize used,usize at,usize error,usize detail){
    return Event{.value=value,.used=used,.offset=at,.error=error,.detail=detail};
}
fn bool same(ref u8[] src,Name a,Name b){
    return lex::equal(src[a.start..a.end],src[b.start..b.end]);
}
fn bool word(ref u8[] src,ref Parser s,ref u8[] key){
    return s.token.kind==2 && lex::equal(src[s.token.begin..s.token.end],key);
}
fn Result<usize,errors::Error> take(ref u8[] src,ref mut Parser s,u8 kind){
    let usize at=s.token.begin;
    if(s.token.kind!=kind){return .err(errors::make(2,at));}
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
        var usize magnitude=0;
        while(pos<src.len){
            let u8 c=src[pos];
            var usize digit=0;
            if(c>=48 && c<=57){digit=(c-48) as usize;}
            else if(c>=65 && c<=70){digit=(c-55) as usize;}
            else if(c>=97 && c<=102){digit=(c-87) as usize;}
            else{break;}
            if(pos-start>=16){return .err(errors::make(3,start));}
            magnitude=(magnitude<<4)|digit;
            pos+=1;
        }
        if(pos==start){return .err(errors::make(2,start));}
        s.token.cursor=pos;s.token.end=pos;
        s.token.value=cells::pack(magnitude,start)?;
        s.token.min_magnitude=magnitude==9223372036854775808;
    }
    s.newline=false;
    while(i<s.token.begin){
        if(src[i]==10 && s.nesting==0){s.newline=true;}
        i+=1;
    }
    return .ok(at);
}
fn u8 type_id(ref u8[] src,ref Parser s){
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
fn bool unsigned_type(u8 t){return t==5 || t==6 || t>=10;}
fn bool fits(i64 n,u8 t){
    if(t==1){return n>=-2147483648 && n<=2147483647;}
    if(t==2){return n==0 || n==1;}
    if(t==3){return n>=-128 && n<=127;}
    if(t==4){return n>=-32768 && n<=32767;}
    if(t==5){return n>=0 && n<=65535;}
    if(t==10){return n>=0 && n<=255;}
    if(t==11){return n>=0 && n<=4294967295;}
    return t==6 || t==9 || t==12;
}
fn Result<u8,errors::Error> read_type(ref u8[] src,ref mut Parser s){
    let u8 t=type_id(src,s);
    if(t==0){return .err(errors::make(3,s.token.begin));}
    discard take(src,s,2)?;
    return .ok(t);
}
// Intern structural wrapper types. Neither the call ABI nor user input
// can forge a tag. A zero failure type denotes the empty maybe variant.
fn Result<u8,errors::Error> declared(ref u8[] src,ref mut Parser s,ref mut Program p){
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
fn Result<Name,errors::Error> name(ref u8[] src,ref mut Parser s){
    let Name n=Name{.start=s.token.begin,.end=s.token.end};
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
fn Result<usize,errors::Error> add(ref mut Program p,u8 op,u8 tag,usize a,usize b,usize at,i64 value){
    let usize pc=p.count;
    if(pc>=4096){return .err(errors::make(4,at));}
    p.code[pc]=Inst{.op=op,.tag=tag,.price=price_of(op),.pair=0,.a=a,.b=b};
    p.sites[pc]=at;
    p.constants[pc]=value;
    p.count+=1;
    return .ok(pc);
}
fn usize lookup(ref u8[] src,ref Parser s,Name n){
    var usize i=0;
    while(i<s.count){
        if(same(src,n,s.locals[i].name)){return i;}
        i+=1;
    }
    return 512;
}
fn Result<usize,errors::Error> bind(ref u8[] src,ref mut Parser s,Name n,usize reg,bool writable){
    if(s.count==512){return .err(errors::make(4,n.start));}
    if(lookup(src,s,n)!=512){return .err(errors::make(3,n.start));}
    let usize pos=s.count;
    s.locals[pos]=Local{.name=n,.reg=reg,.writable=writable,.live=true};
    s.count+=1;
    return .ok(reg);
}
fn u8 operation(u8 k){
    if(k==43){return 2;}if(k==45){return 3;}if(k==42){return 4;}
    if(k==47){return 5;}if(k==37){return 6;}
    if(k==128){return 11;}if(k==129){return 12;}
    if(k==60){return 13;}if(k==130){return 14;}if(k==62){return 15;}if(k==131){return 16;}
    if(k==132){return 20;}if(k==133){return 21;}
    return 0;
}
fn u8 precedence(u8 op){
    if(op==0){return 0;}if(op==21){return 1;}if(op==20){return 2;}
    if(op>=11){return 3;}if(op<4){return 4;}return 5;
}
fn bool view(u8 tag){return tag>=13 && tag<=15;}
fn Result<usize,errors::Error> array_decl(ref u8[] src,ref mut Parser s,ref mut Program p,Name n,bool writable){
    discard take(src,s,91)?;
    let usize count=switch(cells::unpack(s.token.value,n.start)){case .ok(v):{v}case .err(e):{return .err(e);}};
    if(count==0 || count>1024){return .err(errors::make(4,n.start));}
    discard take(src,s,1)?;
    discard take(src,s,93)?;
    let u8 t=read_type(src,s)?;
    if(t==7){return .err(errors::make(3,n.start));}
    discard take(src,s,61)?;
    discard take(src,s,91)?;
    // Reserve one contiguous run of register cells. Each explicit store
    // charges Fuel and initializes a cell before the name becomes visible.
    let usize base=add(p,42,13,count,t as usize,n.start,0)?;
    var usize i=0;
    while(i<count){discard add(p,1,t,0,0,n.start,0)?;i+=1;}
    i=0;
    while(i<count){
        if(i!=0){discard take(src,s,44)?;}
        let usize item=expression(src,s,p,t,1,0)?;
        discard store(p,base+1+i,item,n.start)?;
        i+=1;
    }
    discard take(src,s,93)?;
    return bind(src,s,n,base,writable);
}
fn Result<usize,errors::Error> view_arg(ref u8[] src,ref mut Parser s,ref mut Program p,usize param){
    let bool edit=p.code[param].tag==15;
    if(edit){
        if(!word(src,s,b"edit")){return .err(errors::make(3,s.token.begin));}
        discard take(src,s,2)?;
    }
    let Name n=name(src,s)?;
    let usize id=lookup(src,s,n);
    if(id>=512 || !s.locals[id].live){return .err(errors::make(3,n.start));}
    let usize x=s.locals[id].reg;
    if(!view(p.code[x].tag) || p.code[x].b!=p.code[param].b || (edit && !s.locals[id].writable)){
        return .err(errors::make(3,n.start));
    }
    var usize lo=0;
    var usize hi=4096;
    if(s.token.kind==91){
        discard take(src,s,91)?;
        lo=cells::unpack(s.token.value,n.start)?;
        discard take(src,s,1)?;
        let usize dot=take(src,s,46)?;
        if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
        discard take(src,s,46)?;
        hi=cells::unpack(s.token.value,n.start)?;
        discard take(src,s,1)?;
        discard take(src,s,93)?;
        if(lo>hi || hi>1024){return .err(errors::make(3,n.start));}
    }
    let u8 t=p.code[param].tag;
    return add(p,45,t,x,lo*8192+hi,n.start,0);
}

// Layouts are compile-time only. A record register holds an input offset,
// never an address. Its b operand identifies the layout during lowering.
fn Result<Field,errors::Error> wire(ref u8[] src,ref mut Parser s,Name n,usize offset){
    let usize at=s.token.begin;
    var u8 t=type_id(src,s);
    var bool big=false;
    if(t!=3 && t!=10){
        if(s.token.end-at<5){return .err(errors::make(3,at));}
        let usize end=s.token.end;
        big=lex::equal(src[end-2..end],b"be");
        if(!big && !lex::equal(src[end-2..end],b"le")){return .err(errors::make(3,at));}
        s.token.end=end-2;
        t=type_id(src,s);
        s.token.end=end;
        if(t!=1 && t!=4 && t!=5 && t!=6 && t!=9 && t!=11){return .err(errors::make(3,at));}
    }
    discard take(src,s,2)?;
    return .ok(Field{.name=n,.offset=offset,.tag=t,.big=big});
}
fn usize layout_id(ref u8[] src,ref Parser s,Name n){
    var usize i=0;
    while(i<s.types && !same(src,n,s.layouts[i].name)){i+=1;}
    return i;
}
fn Result<usize,errors::Error> layout_decl(ref u8[] src,ref mut Parser s){
    discard take(src,s,2)?;
    let Name n=name(src,s)?;
    if(s.types>=64){return .err(errors::make(4,n.start));}
    if(layout_id(src,s,n)!=s.types){return .err(errors::make(3,n.start));}
    discard take(src,s,123)?;
    let usize first=s.fields_used;
    var usize width=0;
    while(s.token.kind!=125){
        if(s.fields_used>=512){return .err(errors::make(4,s.token.begin));}
        let Name key=name(src,s)?;
        var usize i=first;
        while(i<s.fields_used){
            if(same(src,key,s.fields[i].name)){return .err(errors::make(3,key.start));}
            i+=1;
        }
        discard take(src,s,58)?;
        let Field field=wire(src,s,key,width)?;
        let usize slot=s.fields_used;
        s.fields[slot]=field;
        s.fields_used+=1;
        width+=bits(field.tag)/8;
        if(!s.newline && s.token.kind!=125){return .err(errors::make(2,s.token.begin));}
    }
    if(width==0){return .err(errors::make(3,n.start));}
    discard take(src,s,125)?;
    let usize id=s.types;
    let usize end=s.fields_used;
    s.layouts[id]=Layout{.name=n,.first=first,.end=end,.width=width};
    s.types+=1;
    return .ok(id);
}
fn Result<usize,errors::Error> layout_arg(ref u8[] src,ref mut Parser s){
    discard take(src,s,91)?;
    let Name n=name(src,s)?;
    let usize id=layout_id(src,s,n);
    if(id==s.types){return .err(errors::make(3,n.start));}
    discard take(src,s,93)?;
    return .ok(id);
}
fn Result<usize,errors::Error> byte_input(ref u8[] src,ref mut Parser s,ref Program p){
    discard take(src,s,40)?;
    let Name n=name(src,s)?;
    let usize id=lookup(src,s,n);
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){
        return .err(errors::make(3,n.start));
    }
    return .ok(id);
}
fn Result<usize,errors::Error> index_expr(ref u8[] src,ref mut Parser s,ref mut Program p,usize depth){
    let usize x=expression(src,s,p,12,1,depth)?;
    if(p.code[x].tag!=12){return .err(errors::make(3,s.token.begin));}
    return .ok(x);
}
fn Result<usize,errors::Error> load_field(ref mut Program p,usize x,Field field,usize at){
    return add(p,if(field.big){55}else{57},field.tag,x,field.offset,at,0);
}
fn Result<usize,errors::Error> member(ref u8[] src,ref mut Parser s,ref mut Program p,usize x){
    let Layout layout=s.layouts[p.code[x].b];
    discard take(src,s,46)?;
    let Name key=name(src,s)?;
    var usize i=layout.first;
    while(i<layout.end){
        if(same(src,key,s.fields[i].name)){return load_field(p,x,s.fields[i],key.start);}
        i+=1;
    }
    return .err(errors::make(3,key.start));
}
fn Result<usize,errors::Error> record(ref mut Program p,ref Parser s,usize id,usize offset,usize at){
    let i64 width=cells::pack(s.layouts[id].width,at)?;
    return add(p,54,8,offset,id,at,width);
}
// Contextual operations preserve existing functions named read or size.
fn bool follows(ref u8[] src,ref Parser s,u8 kind){
    var lex::State token=s.token;
    token.tokens=0;
    return switch(lex::next_raw(src,ref mut token)){case .ok(_):{token.kind==kind}case .err(_):{false}};
}
// Contextual calls never steal an existing helper or scalar min/max.
fn u8 reduction(ref u8[] src,ref Parser s,ref Program p){
    if(!s.rule || s.token.kind!=2){return 0;}
    var u8 op=0;
    if(word(src,s,b"sum")){op=60;}
    else if(word(src,s,b"min")){op=61;}
    else if(word(src,s,b"max")){op=62;}
    else if(word(src,s,b"count")){op=63;}
    else if(word(src,s,b"find")){op=64;}
    else if(word(src,s,b"all_equal")){op=65;}
    else if(word(src,s,b"equal")){op=66;}
    else{return 0;}
    let Name n=Name{.start=s.token.begin,.end=s.token.end};
    if(lookup(src,s,n)!=512){return 0;}
    var usize f=0;
    while(f<s.function){if(same(src,n,p.fnlist[f].name)){return 0;}f+=1;}
    if(!follows(src,s,40)){return 0;}
    if(op==61 || op==62){
        var lex::State t=s.token;
        t.tokens=0;
        var usize level=0;
        while(true){
            discard switch(lex::next_raw(src,ref mut t)){case .err(_):{return 0;}case .ok(v):{v}};
            if(t.kind==0 || (t.kind==44 && level==1)){return 0;}
            if(t.kind==40 || t.kind==91){level+=1;}
            if(t.kind==41 || t.kind==93){
                if(level==0){return 0;}
                level-=1;
                if(level==0){break;}
            }
        }
    }
    return op;
}
fn Result<usize,errors::Error> span(ref u8[] src,ref mut Parser s,ref mut Program p,usize depth){
    let Name n=name(src,s)?;
    let usize id=lookup(src,s,n);
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){return .err(errors::make(3,n.start));}
    var usize lo=0;
    var usize hi=0;
    if(s.token.kind==91){
        discard take(src,s,91)?;
        lo=index_expr(src,s,p,depth+1)?;
        let usize dot=take(src,s,46)?;
        if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
        discard take(src,s,46)?;
        hi=index_expr(src,s,p,depth+1)?;
        discard take(src,s,93)?;
    }else{
        lo=add(p,1,12,0,0,n.start,0)?;
        hi=add(p,30,12,0,0,n.start,0)?;
    }
    return add(p,58,7,lo,hi,n.start,0);
}
fn Result<usize,errors::Error> reduce_expr(ref u8[] src,ref mut Parser s,ref mut Program p,u8 op,usize depth){
    let usize at=take(src,s,2)?;
    discard take(src,s,40)?;
    var u8 t=if(op<=62){10}else if(op<=64){12}else{2};
    if(op==60){
        t=read_type(src,s)?;
        if(t!=1 && t!=9){return .err(errors::make(3,at));}
        discard take(src,s,44)?;
        if(word(src,s,b"records") && lookup(src,s,Name{.start=s.token.begin,.end=s.token.end})==512){
            discard take(src,s,2)?;
            let usize id=layout_arg(src,s)?;
            let Layout layout=s.layouts[id];
            discard take(src,s,40)?;
            let usize x=span(src,s,p,depth)?;
            discard take(src,s,41)?;
            discard take(src,s,46)?;
            let Name key=name(src,s)?;
            discard take(src,s,41)?;
            var usize i=layout.first;
            while(i<layout.end && !same(src,key,s.fields[i].name)){i+=1;}
            if(t!=9 || i==layout.end || s.fields[i].tag!=5 || (layout.width!=2 && layout.width!=4)){
                return .err(errors::make(3,key.start));
            }
            let Field field=s.fields[i];
            return add(p,if(field.big){68}else{67},9,x,layout.width*8+field.offset,at,0);
        }
    }
    let usize a=span(src,s,p,depth)?;
    var usize b=0;
    if(op>=63){
        discard take(src,s,44)?;
        if(op==66){b=span(src,s,p,depth)?;}
        else{
            b=expression(src,s,p,10,1,depth+1)?;
            if(p.code[b].tag!=10){return .err(errors::make(3,at));}
        }
    }
    discard take(src,s,41)?;
    return add(p,op,t,a,b,at,0);
}
fn Result<usize,errors::Error> atom(ref u8[] src,ref mut Parser s,ref mut Program p,u8 hint,usize depth){
    let usize at=s.token.begin;
    let u8 k=s.token.kind;
    if(k==40){
        discard take(src,s,40)?;
        let usize x=expression(src,s,p,hint,1,depth+1)?;
        discard take(src,s,41)?;
        return .ok(x);
    }
    if(k==45 || k==33){
        discard take(src,s,k)?;
        if(k==45 && s.token.kind==1){
            let u8 t=if(hint==0 || hint==2){1}else{hint};
            let i64 raw=s.token.value;
            if(unsigned_type(t) || (raw<0 && !s.token.min_magnitude)){return .err(errors::make(3,at));}
            let i64 n=if(s.token.min_magnitude){-9223372036854775808}else{-raw};
            if(!fits(n,t)){return .err(errors::make(3,at));}
            discard take(src,s,1)?;
            return add(p,1,t,0,0,at,n);
        }
        if(depth>=48){return .err(errors::make(4,at));}
        let usize x=atom(src,s,p,hint,depth+1)?;
        let u8 t=p.code[x].tag;
        if((k==33 && t!=2) || (k==45 && (t==2 || unsigned_type(t)))){return .err(errors::make(3,at));}
        return add(p,if(k==33){10}else{7},t,x,0,at,0);
    }
    if(k==1){
        let i64 n=s.token.value;
        let u8 t=if(hint==0 || hint==2){1}else{hint};
        if(!fits(n,t) || (n<0 && !unsigned_type(t))){return .err(errors::make(3,at));}
        discard take(src,s,1)?;
        return add(p,1,t,0,0,at,n);
    }
    if(word(src,s,b"true") || word(src,s,b"false")){
        let bool yes=word(src,s,b"true");
        discard take(src,s,2)?;
        return add(p,1,2,0,0,at,if(yes){1}else{0});
    }
    if(word(src,s,b"try")){
        discard take(src,s,2)?;
        if(depth>=48){return .err(errors::make(4,at));}
        let usize x=atom(src,s,p,0,depth+1)?;
        let u8 t=p.code[x].tag;
        let u8 result=p.fnlist[s.function].result;
        if(t<16 || result<16 || p.failure[t as usize]!=p.failure[result as usize]){
            return .err(errors::make(3,at));
        }
        let usize test=add(p,36,2,x,0,at,0)?;
        let usize jump=add(p,21,0,test,0,at,0)?;
        discard add(p,8,result,x,0,at,0)?;
        let usize target=p.count;
        p.code[jump].b=target;
        let u8 good=p.success[t as usize];
        return add(p,37,good,x,0,at,0);
    }
    let bool good=word(src,s,b"some") || word(src,s,b"ok");
    if(good || word(src,s,b"none") || word(src,s,b"err")){
        let bool pair=word(src,s,b"ok") || word(src,s,b"err");
        if(hint<16 || pair!=(p.failure[hint as usize]!=0)){return .err(errors::make(3,at));}
        discard take(src,s,2)?;
        if(!good && !pair){return add(p,35,hint,0,0,at,0);}
        let u8 payload=if(good){p.success[hint as usize]}else{p.failure[hint as usize]};
        discard take(src,s,40)?;
        let usize x=expression(src,s,p,payload,1,depth+1)?;
        if(p.code[x].tag!=payload){return .err(errors::make(3,at));}
        discard take(src,s,41)?;
        return add(p,if(good){34}else{35},hint,x,1,at,0);
    }
    let u8 reduce=reduction(src,s,p);
    if(reduce!=0){return reduce_expr(src,s,p,reduce,depth);}
    let bool wrap=word(src,s,b"wrap");
    let bool sat=word(src,s,b"sat");
    let bool least=word(src,s,b"min");
    if(wrap || sat || least || word(src,s,b"max")){
        discard take(src,s,2)?;
        if(wrap || sat){
            discard take(src,s,46)?;
            if(!word(src,s,b"add")){return .err(errors::make(2,s.token.begin));}
            discard take(src,s,2)?;
        }
        discard take(src,s,40)?;
        let usize x=expression(src,s,p,hint,1,depth+1)?;
        let u8 t=p.code[x].tag;
        if(t==2 || t>=13){return .err(errors::make(3,at));}
        discard take(src,s,44)?;
        let usize y=expression(src,s,p,t,1,depth+1)?;
        if(p.code[y].tag!=t){return .err(errors::make(3,at));}
        discard take(src,s,41)?;
        let u8 op=if(wrap){50}else if(sat){51}else if(least){52}else{53};
        return add(p,op,t,x,y,at,0);
    }
    if(word(src,s,b"size") && follows(src,s,91) &&
       lookup(src,s,Name{.start=at,.end=s.token.end})==512){
        discard take(src,s,2)?;
        let usize id=layout_arg(src,s)?;
        let i64 width=cells::pack(s.layouts[id].width,at)?;
        return add(p,1,12,0,0,at,width);
    }
    if(word(src,s,b"read") && follows(src,s,46) &&
       lookup(src,s,Name{.start=at,.end=s.token.end})==512){
        discard take(src,s,2)?;
        discard take(src,s,46)?;
        let Field field=wire(src,s,blank(),0)?;
        discard byte_input(src,s,p)?;
        discard take(src,s,44)?;
        let usize pos=index_expr(src,s,p,depth+1)?;
        discard take(src,s,41)?;
        return load_field(p,pos,field,at);
    }
    let bool narrow=word(src,s,b"narrow");
    if(narrow || type_id(src,s)!=0){
        if(narrow){discard take(src,s,2)?;discard take(src,s,91)?;}
        let u8 t=read_type(src,s)?;
        if(narrow){discard take(src,s,93)?;}
        discard take(src,s,40)?;
        let usize x=expression(src,s,p,0,1,depth+1)?;
        discard take(src,s,41)?;
        let u8 from=p.code[x].tag;
        if(t==2 || t==7 || from>=16 || from==2 || (!narrow && !widens(from,t))){return .err(errors::make(3,at));}
        return add(p,26,t,x,0,at,0);
    }
    let Name n=name(src,s)?;
    if(s.token.kind==40){
        var usize f=0;
        while(f<s.function && !same(src,n,p.fnlist[f].name)){f+=1;}
        if(f==s.function || lookup(src,s,n)!=512){return .err(errors::make(3,at));}
        let Function target=p.fnlist[f];
        discard take(src,s,40)?;
        var usize[8] args=[0;8];
        var usize i=0;
        while(i<target.count){
            if(i!=0){discard take(src,s,44)?;}
            let u8 t=p.code[target.start+i].tag;
            var usize x=0;
            if(view(t)){
                x=view_arg(src,s,p,target.start+i)?;
                var usize j=0;
                while(j<i){
                    let Inst prior=p.code[args[j]];
                    if(view(prior.tag) && prior.a==p.code[x].a && (t==15 || prior.tag==15)){
                        return .err(errors::make(3,at));
                    }
                    j+=1;
                }
            }else{x=expression(src,s,p,t,1,depth+1)?;}
            if(p.code[x].tag!=t){return .err(errors::make(3,at));}
            args[i]=x;i+=1;
        }
        discard take(src,s,41)?;
        i=0;
        while(i<target.count){discard add(p,18,0,target.start+i,args[i],at,0)?;i+=1;}
        return add(p,9,target.result,f,0,at,0);
    }
    let usize id=lookup(src,s,n);
    if(id==512 || !s.locals[id].live){return .err(errors::make(3,at));}
    let usize x=s.locals[id].reg;
    if(p.code[x].tag==8){return member(src,s,p,x);}
    let bool sequence=view(p.code[x].tag);
    if(p.code[x].tag!=7 && !sequence){return .ok(x);}
    if(s.token.kind==46){
        discard take(src,s,46)?;
        if(!word(src,s,b"len")){return .err(errors::make(3,at));}
        discard take(src,s,2)?;
        return add(p,if(sequence){46}else{30},12,x,0,at,0);
    }
    discard take(src,s,91)?;
    let usize i=expression(src,s,p,12,1,depth+1)?;
    if(p.code[i].tag!=12){return .err(errors::make(3,at));}
    discard take(src,s,93)?;
    if(sequence){
        let i64 wide=cells::pack(p.code[x].b,at)?;
        let u8 t=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,at));}};
        return add(p,43,t,x,i,at,0);
    }
    return add(p,31,10,i,0,at,0);
}
fn usize bits(u8 t){
    if(t==3 || t==10){return 8;}if(t==4 || t==5){return 16;}
    if(t==1 || t==11){return 32;}return 64;
}
fn bool widens(u8 from,u8 to){
    return bits(to)>=bits(from) && (unsigned_type(from)==unsigned_type(to) ||
        (unsigned_type(from) && bits(to)>bits(from)));
}
fn Result<usize,errors::Error> expression(ref u8[] src,ref mut Parser s,ref mut Program p,u8 hint,u8 min,usize depth){
    if(depth>48){return .err(errors::make(4,s.token.begin));}
    var usize x=atom(src,s,p,hint,depth)?;
    while(!s.newline){
        let u8 k=s.token.kind;
        let u8 op=operation(k);
        let u8 level=precedence(op);
        if(level<min){break;}
        let usize at=take(src,s,k)?;
        let u8 t=p.code[x].tag;
        if(t>=16){return .err(errors::make(3,at));}
        if(op>=20){
            if(t!=2){return .err(errors::make(3,at));}
            let usize tmp=add(p,17,2,x,0,at,0)?;
            let usize jump=add(p,op,0,tmp,0,at,0)?;
            let usize y=expression(src,s,p,2,level+1,depth+1)?;
            if(p.code[y].tag!=2){return .err(errors::make(3,at));}
            discard add(p,18,0,tmp,y,at,0)?;
            let usize target=p.count;p.code[jump].b=target;
            x=tmp;
        }else{
            let usize y=expression(src,s,p,t,level+1,depth+1)?;
            if(p.code[y].tag!=t || (t==2 && op!=11 && op!=12)){return .err(errors::make(3,at));}
            x=add(p,op,if(op>=11){2}else{t},x,y,at,0)?;
        }
    }
    return .ok(x);
}

fn Result<usize,errors::Error> store(ref mut Program p,usize dst,usize value,usize at){
    if(p.code[dst].tag!=p.code[value].tag){return .err(errors::make(3,at));}
    return add(p,18,0,dst,value,at,0);
}
fn Result<usize,errors::Error> local(ref u8[] src,ref mut Parser s,ref mut Program p){
    let bool writable=word(src,s,b"var");
    if(writable){discard take(src,s,2)?;}
    let Name n=name(src,s)?;
    if(s.token.kind==91){
        let usize id=lookup(src,s,n);
        if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors::make(3,n.start));}
        let usize x=s.locals[id].reg;
        if(!view(p.code[x].tag)){return .err(errors::make(3,n.start));}
        let i64 wide=cells::pack(p.code[x].b,n.start)?;
        let u8 t=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,n.start));}};
        discard take(src,s,91)?;
        let usize i=expression(src,s,p,12,1,0)?;
        if(p.code[i].tag!=12){return .err(errors::make(3,n.start));}
        discard take(src,s,93)?;
        discard take(src,s,61)?;
        let usize value=expression(src,s,p,t,1,0)?;
        if(p.code[value].tag!=t){return .err(errors::make(3,n.start));}
        let i64 source=cells::pack(value,n.start)?;
        return add(p,44,t,x,i,n.start,source);
    }
    if(s.token.kind==58){
        let usize colon=take(src,s,58)?;
        if(s.token.kind==91){return array_decl(src,s,p,n,writable);}
        var u8 t=0;
        if(s.token.kind==61){
            if(s.token.begin!=colon+1){return .err(errors::make(2,colon));}
        }else{t=declared(src,s,p)?;}
        discard take(src,s,61)?;
        if(word(src,s,b"read") && follows(src,s,91) &&
           lookup(src,s,Name{.start=s.token.begin,.end=s.token.end})==512){
            if(writable || t!=0){return .err(errors::make(3,n.start));}
            let usize at=take(src,s,2)?;
            let usize layout=layout_arg(src,s)?;
            discard byte_input(src,s,p)?;
            discard take(src,s,44)?;
            let usize pos=index_expr(src,s,p,0)?;
            discard take(src,s,41)?;
            let usize reg=record(p,s,layout,pos,at)?;
            return bind(src,s,n,reg,false);
        }
        let usize value=expression(src,s,p,t,1,0)?;
        if(t!=0 && t!=p.code[value].tag){return .err(errors::make(3,n.start));}
        let u8 actual=p.code[value].tag;
        let usize reg=add(p,17,actual,value,0,n.start,0)?;
        return bind(src,s,n,reg,writable);
    }
    let usize id=lookup(src,s,n);
    if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors::make(3,n.start));}
    let usize dst=s.locals[id].reg;
    let u8 t=p.code[dst].tag;
    let u8 k=s.token.kind;
    if(k!=61 && (k<136 || k>140 || t>=16 || t==2)){return .err(errors::make(2,s.token.begin));}
    let usize at=take(src,s,k)?;
    var usize value=expression(src,s,p,t,1,0)?;
    if(t!=p.code[value].tag){return .err(errors::make(3,at));}
    if(k!=61){value=add(p,k-134,t,dst,value,at,0)?;}
    return store(p,dst,value,at);
}

fn Result<usize,errors::Error> loop_body(ref u8[] src,ref mut Parser s,ref mut Program p,usize depth){
    let bool bounded=word(src,s,b"while");
    let usize at=take(src,s,2)?;
    let usize scope=s.count;
    var usize cursor=0;
    var usize head=0;
    var usize branch=0;
    // Backedge metadata: range, slice, record or bounded while.
    var usize kind=1;
    var i64 bound=1;
    var i64 stride=1;
    if(bounded){
        cursor=add(p,1,12,0,0,at,0)?;
        head=p.count;
        let usize condition=expression(src,s,p,2,1,0)?;
        if(p.code[condition].tag!=2 || !word(src,s,b"limit")){return .err(errors::make(3,at));}
        discard take(src,s,2)?;
        let i64 limit=s.token.value;
        if(limit<1 || limit>16000000){return .err(errors::make(3,s.token.begin));}
        discard take(src,s,1)?;
        kind=4;bound=limit;
        branch=add(p,20,0,condition,0,at,0)?;
        discard add(p,32,0,cursor,0,at,limit)?;
    }else{
        let Name n=name(src,s)?;
        if(!word(src,s,b"in")){return .err(errors::make(2,s.token.begin));}
        discard take(src,s,2)?;
        var bool bytes=false;
        if(s.token.kind==2){
            let usize id=lookup(src,s,Name{.start=s.token.begin,.end=s.token.end});
            bytes=id<512 && s.locals[id].live && p.code[s.locals[id].reg].tag==7;
        }
        var usize stop=0;
        var usize layout=64;
        if(word(src,s,b"records") && follows(src,s,91) &&
           lookup(src,s,Name{.start=s.token.begin,.end=s.token.end})==512){
            discard take(src,s,2)?;
            layout=layout_arg(src,s)?;
            stride=cells::pack(s.layouts[layout].width,at)?;
            discard byte_input(src,s,p)?;
            if(s.token.kind==91){
                discard take(src,s,91)?;
                let usize lo=index_expr(src,s,p,0)?;
                cursor=add(p,17,12,lo,0,at,0)?;
                let usize dot=take(src,s,46)?;
                if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
                discard take(src,s,46)?;
                let usize hi=index_expr(src,s,p,0)?;
                stop=add(p,17,12,hi,0,at,0)?;
                discard take(src,s,93)?;
            }else{
                cursor=add(p,1,12,0,0,at,0)?;
                stop=add(p,30,12,0,0,at,0)?;
            }
            discard take(src,s,41)?;
            discard add(p,56,0,cursor,stop,at,stride)?;
        }else if(bytes){
            discard take(src,s,2)?;
            cursor=add(p,1,12,0,0,at,0)?;
            stop=add(p,30,12,0,0,at,0)?;
        }else{
            let usize start=expression(src,s,p,12,1,0)?;
            if(p.code[start].tag!=12){return .err(errors::make(3,at));}
            cursor=add(p,17,12,start,0,at,0)?;
            let usize dot=take(src,s,46)?;
            if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
            discard take(src,s,46)?;
            let usize end=expression(src,s,p,12,1,0)?;
            if(p.code[end].tag!=12){return .err(errors::make(3,at));}
            stop=add(p,17,12,end,0,at,0)?;
        }
        head=p.count;
        let usize condition=add(p,13,2,cursor,stop,at,0)?;
        branch=add(p,20,0,condition,0,at,0)?;
        var usize item=cursor;
        if(layout!=64){kind=3;bound=stride;}
        if(bytes){kind=2;}
        if(layout!=64){item=record(p,s,layout,cursor,at)?;}
        if(bytes){item=add(p,31,10,cursor,0,at,0)?;}
        discard bind(src,s,n,item,false)?;
    }
    discard block(src,s,p,depth+1)?;
    let usize step=add(p,1,12,0,0,at,stride)?;
    let usize increment=add(p,2,12,cursor,step,at,0)?;
    discard store(p,cursor,increment,at)?;
    discard add(p,19,0,head,kind,at,bound)?;
    let usize after=p.count;p.code[branch].b=after;
    if(s.count>scope){s.locals[scope].live=false;}
    return .ok(head);
}

fn Result<bool,errors::Error> match_block(ref u8[] src,ref mut Parser s,ref mut Program p,usize depth){
    let usize at=take(src,s,2)?;
    let usize x=expression(src,s,p,0,1,0)?;
    let u8 t=p.code[x].tag;
    if(t<16){return .err(errors::make(3,at));}
    let u8 bad=p.failure[t as usize];
    let u8 good=p.success[t as usize];
    discard take(src,s,123)?;
    let usize test=add(p,36,2,x,0,at,0)?;
    let usize jump=add(p,20,0,test,0,at,0)?;
    var usize arm=0;
    var usize done=0;
    var bool terminal=true;
    while(arm<2){
        let bool valid=if(arm==0){if(bad==0){word(src,s,b"some")}else{word(src,s,b"ok")}}
                        else if(bad==0){word(src,s,b"none")}else{word(src,s,b"err")};
        if(!valid){return .err(errors::make(2,s.token.begin));}
        discard take(src,s,2)?;
        let usize scope=s.count;
        let u8 tag=if(arm==0){good}else{bad};
        if(tag!=0){
            discard take(src,s,40)?;
            let Name n=name(src,s)?;
            discard take(src,s,41)?;
            let usize value=add(p,37,tag,x,0,n.start,0)?;
            discard bind(src,s,n,value,false)?;
        }
        let bool exits=block(src,s,p,depth+1)?;
        if(!exits){terminal=false;}
        if(tag!=0){s.locals[scope].live=false;}
        if(arm==0){
            done=add(p,19,0,0,0,at,0)?;
            let usize target=p.count;p.code[jump].b=target;
        }
        arm+=1;
    }
    discard take(src,s,125)?;
    let usize after=p.count;p.code[done].a=after;
    return .ok(terminal);
}

fn Result<bool,errors::Error> block(ref u8[] src,ref mut Parser s,ref mut Program p,usize depth){
    if(depth>32){return .err(errors::make(4,s.token.begin));}
    discard take(src,s,123)?;
    let usize scope=s.count;
    var bool terminal=false;
    while(s.token.kind!=125){
        let usize at=s.token.begin;
        if(terminal || s.token.kind!=2){return .err(errors::make(2,at));}
        if(word(src,s,b"return")){
            discard take(src,s,2)?;
            if(s.newline){return .err(errors::make(2,at));}
            let u8 t=p.fnlist[s.function].result;
            let usize x=expression(src,s,p,t,1,0)?;
            if(p.code[x].tag!=t){return .err(errors::make(3,at));}
            discard add(p,8,t,x,0,at,0)?;
            terminal=true;
        }else if(word(src,s,b"fail")){
            discard take(src,s,2)?;
            if(s.newline){return .err(errors::make(2,at));}
            let Name reason=name(src,s)?;
            discard add(p,33,0,reason.start,reason.end,at,0)?;
            terminal=true;
        }else if(word(src,s,b"match")){
            terminal=match_block(src,s,p,depth)?;
        }else if(word(src,s,b"if")){
            discard take(src,s,2)?;
            let usize condition=expression(src,s,p,2,1,0)?;
            if(p.code[condition].tag!=2){return .err(errors::make(3,at));}
            let usize jump=add(p,20,0,condition,0,at,0)?;
            let bool yes=block(src,s,p,depth+1)?;
            if(word(src,s,b"else")){
                discard take(src,s,2)?;
                let usize done=add(p,19,0,0,0,at,0)?;
                let usize target=p.count;p.code[jump].b=target;
                let bool no=block(src,s,p,depth+1)?;
                let usize exit_pc=p.count;p.code[done].a=exit_pc;
                terminal=yes && no;
            }else{let usize target=p.count;p.code[jump].b=target;}
        }else if(word(src,s,b"for") || word(src,s,b"while")){
            discard loop_body(src,s,p,depth)?;
        }else{discard local(src,s,p)?;}
        if(s.token.kind!=125 && !s.newline){return .err(errors::make(2,s.token.begin));}
    }
    discard take(src,s,125)?;
    var usize i=scope;
    while(i<s.count){s.locals[i].live=false;i+=1;}
    return .ok(terminal);
}

// Validate executable boundaries independently of control-flow patching.
// Registers are original instruction IDs. The only writes outside a
// function's own span are argument moves into an earlier callee.
fn Result<usize,errors::Error> verify(ref Program p,usize size){
    if(p.functions==0 || p.entry+1!=p.functions || p.count>4096){
        return .err(errors::make(5,0));
    }
    var usize f=0;
    while(f<p.functions){
        let Function fun=p.fnlist[f];
        let usize end=if(f+1==p.functions){p.count}else{p.fnlist[f+1].start};
        let usize start=fun.start+fun.count;
        if(start>=end || end>p.count || fun.count>8){return .err(errors::make(5,fun.name.start));}
        var usize pc=fun.start;
        while(pc<end){
            let Inst ins=p.code[pc];
            let u8 op=ins.op;
            let usize a=ins.a;
            let usize b=ins.b;
            let errors::Error bad=errors::make(5,p.sites[pc]);
            if(p.sites[pc]>=size || (op==0)!=(pc<start)){return .err(bad);}
            if(op==0){
                if(f==p.entry && (a>=b || b>size || b-a>64)){return .err(bad);}
            }else if(op==1 || op==30){
                if(op==1 && !fits(p.constants[pc],ins.tag)){return .err(bad);}
            }else if(op==9){
                if(a>=f){return .err(bad);}
                let Function callee=p.fnlist[a];
                if(callee.count>pc-start || callee.result!=ins.tag){return .err(bad);}
                var usize i=0;
                while(i<callee.count){
                    let Inst move_arg=p.code[pc-callee.count+i];
                    if(move_arg.op!=18 || move_arg.a!=callee.start+i){return .err(bad);}
                    i+=1;
                }
            }else if(op==19){
                if(a<pc && (b<1 || b>4 || p.constants[pc]<=0 || (b!=4 && p.code[a].op!=13))){return .err(bad);}
                // A terminal then arm can leave an unreachable jump to end.
                if(a<start || a>end || (a==end && (pc==start || (p.code[pc-1].op!=8 && p.code[pc-1].op!=33)))){
                    return .err(bad);
                }
            }else if(op==33){
                if(a>=b || b>size || b-a>64){return .err(bad);}
            }else if(op==42){
                if(a==0 || a>=end-pc){return .err(bad);}
            }else if(op==35 && b==0){
                if(ins.tag<16){return .err(bad);}
            }else{
                if(a>=pc || (a<fun.start && op!=18)){return .err(bad);}
                if(op==58 || (op>=60 && op<=68)){
                    if(f!=p.entry || fun.count!=1 || p.code[fun.start].tag!=7){return .err(bad);}
                    if(op==58){
                        if(ins.tag!=7 || b<fun.start || b>=pc || p.code[a].tag!=12 || p.code[b].tag!=12){return .err(bad);}
                    }else{
                        if(p.code[a].op!=58){return .err(bad);}
                        if(op==60 && ins.tag!=1 && ins.tag!=9){return .err(bad);}
                        if((op==61 || op==62) && ins.tag!=10){return .err(bad);}
                        if(op>=63 && op<=66){
                            if(b<fun.start || b>=pc || ins.tag!=if(op<=64){12}else{2}){return .err(bad);}
                            if((op==66 && p.code[b].op!=58) || (op!=66 && p.code[b].tag!=10)){return .err(bad);}
                        }
                        if(op>=67 && (ins.tag!=9 || (b!=16 && (b<32 || b>34)))){return .err(bad);}
                    }
                }else if(op>=54 && op<=57){
                    if(f!=p.entry || fun.count!=1 || p.code[fun.start].tag!=7){return .err(bad);}
                    let Inst origin=p.code[a];
                    if(op==54 || op==56){
                        if(origin.tag!=12 || p.constants[pc]<1 || p.constants[pc]>4096){return .err(bad);}
                        if(op==54 && (ins.tag!=8 || b>=64)){return .err(bad);}
                        if(op==56 && (ins.tag!=0 || b<start || b>=pc || p.code[b].tag!=12)){return .err(bad);}
                    }else{
                        if(!fits(0,ins.tag) || ins.tag==2 || ins.tag==12 || b>4096){return .err(bad);}
                        if(origin.op==54){
                            if(cells::pack(b+bits(ins.tag)/8,p.sites[pc])?>p.constants[a]){return .err(bad);}
                        }else if(origin.tag!=12 || b!=0){return .err(bad);}
                    }
                }else if(op==20 || op==21){
                    if(p.code[a].tag!=2 || b<start || b>=end){return .err(bad);}
                }else if(op==18 || (op>=2 && op<=6) || (op>=11 && op<=16) ||
                         op==43 || op==44 || (op>=50 && op<=53)){
                    if(b<fun.start || b>=pc){return .err(bad);}
                    if(op!=43 && op!=44 && p.code[a].tag!=p.code[b].tag &&
                       !(op==18 && view(p.code[a].tag) && view(p.code[b].tag))){return .err(bad);}
                }else if(op!=7 && op!=8 && op!=10 && op!=17 && op!=26 && op!=31 && op!=32 &&
                         op!=34 && op!=35 && op!=36 && op!=37 && op!=45 && op!=46){return .err(bad);}
            }
            pc+=1;
        }
        f+=1;
    }
    return .ok(p.count);
}

fn Result<usize,errors::Error> parse(ref u8[] src,ref mut Program p){
    let ref str valid=switch(text::validate_utf8(src)){case .ok(v):{v}case .err(_):{return .err(errors::make(1,0));}};
    let Local unused=Local{.name=blank(),.reg=0,.writable=false,.live=false};
    let Layout empty_layout=Layout{.name=blank(),.first=0,.end=0,.width=0};
    let Field empty_field=Field{.name=blank(),.offset=0,.tag=0,.big=false};
    var Parser s=Parser{.layouts=[empty_layout;64],.types=0,.fields=[empty_field;512],.fields_used=0,.token=lex::empty(),.newline=false,.nesting=0,.locals=[unused;512],.count=0,.function=0,.rule=false};
    discard take(src,ref mut s,0)?;
    while(word(src,ref s,b"layout")){discard layout_decl(src,ref mut s)?;}
    while(s.token.kind!=0){
        let usize f=p.functions;
        if(f>=128 || p.entry!=128){return .err(errors::make(4,s.token.begin));}
        s.function=f;
        s.count=0;
        s.rule=word(src,ref s,b"rule");
        if(!s.rule && !word(src,ref s,b"fn")){return .err(errors::make(2,s.token.begin));}
        discard take(src,ref mut s,2)?;
        let Name n=name(src,ref mut s)?;
        var usize i=0;
        while(i<f){if(same(src,n,p.fnlist[i].name)){return .err(errors::make(3,n.start));}i+=1;}
        if(s.rule){p.entry=f;}
        let usize start=p.count;
        discard take(src,ref mut s,40)?;
        var bool bytes=false;
        while(s.token.kind!=41){
            if(s.count>=8 || bytes){return .err(errors::make(4,s.token.begin));}
            if(s.count!=0){discard take(src,ref mut s,44)?;}
            let Name arg=name(src,ref mut s)?;
            discard take(src,ref mut s,58)?;
            var u8 t=0;
            var usize info=arg.end;
            if(word(src,ref s,b"slice") || word(src,ref s,b"edit")){
                if(s.rule){return .err(errors::make(3,arg.start));}
                t=if(word(src,ref s,b"edit")){15}else{14};
                discard take(src,ref mut s,2)?;
                discard take(src,ref mut s,91)?;
                let u8 element=read_type(src,ref mut s)?;
                if(element==7){return .err(errors::make(3,arg.start));}
                info=element as usize;
                discard take(src,ref mut s,93)?;
            }else{t=declared(src,ref mut s,p)?;}
            if(s.rule && t>=16){return .err(errors::make(3,n.start));}
            bytes=t==7;
            if(bytes && (!s.rule || s.count!=0)){return .err(errors::make(3,arg.start));}
            let usize reg=add(p,0,t,arg.start,info,arg.start,0)?;
            discard bind(src,ref mut s,arg,reg,t==15)?;
        }
        discard take(src,ref mut s,41)?;
        discard take(src,ref mut s,58)?;
        let u8 t=declared(src,ref mut s,p)?;
        if(s.rule && t>=16){return .err(errors::make(3,n.start));}
        if(t==7){return .err(errors::make(3,n.start));}
        p.fnlist[f]=Function{.name=n,.start=start,.count=s.count,.result=t};
        p.functions+=1;
        if(!block(src,ref mut s,p,0)?){return .err(errors::make(3,n.start));}
        if(s.token.kind!=0 && !s.newline){return .err(errors::make(2,s.token.begin));}
    }
    if(p.entry==128){return .err(errors::make(2,src.len));}
    discard verify(p,src.len)?;
    // Keep both PCs valid as independent jump targets. Fused pairs run
    // only when both original debits fit before the next polling point.
    var usize ip=0;
    while(ip+1<p.count){
        let Inst first=p.code[ip];
        let Inst next=p.code[ip+1];
        if(next.a==ip){
            if(first.op>=11 && first.op<=16 && (next.op==20 || next.op==21)){
                p.code[ip].pair=next.op;
            }
            if(first.op==17 && first.tag<13 && next.op==8){
                p.code[ip].pair=8;
            }
        }
        ip+=1;
    }
    let u8[64] hash=switch(sha::digest(src)){case .ok(v):{sha::hexadecimal(v)}case .err(_):{return .err(errors::make(4,0));}};
    let ref u8[] prefix=b"brownie.program/4|rule/3|pure|fuel/4|";
    var u8[128] framed=[0;128];
    var usize k=0;
    while(k<prefix.len){framed[k]=prefix[k];k+=1;}
    while(k<prefix.len+64){framed[k]=hash[k-prefix.len];k+=1;}
    p.digest=switch(sha::digest(ref framed[..k])){case .ok(v):{sha::hexadecimal(v)}case .err(_):{return .err(errors::make(4,0));}};
    return .ok(p.count);
}
fn Event compile(ref mut Program p,ptr u8 data,usize length){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(parse(src,p)){
        case .ok(_):{event(0,0,0,0,0)}
        case .err(e):{event(0,0,e.offset,e.kind as usize,0)}
    };
}

// One cell per instruction. A call can only target an earlier function,
// so simultaneous frames never share a register range.
fn Result<i64,errors::Error> calc(u8 op,i64 a,i64 b,u8 t,usize at){
    if(op==52 || op==53){
        let bool less=if(unsigned_type(t)){cells::unpack(a,at)?<cells::unpack(b,at)?}else{a<b};
        return .ok(if(less==(op==52)){a}else{b});
    }
    if(op==50 || op==51){
        let usize width=bits(t);
        let usize mask=18446744073709551615>>(64-width);
        let usize sign=mask/2+1;
        let usize left=cells::unpack(a,at)?&mask;
        let usize right=cells::unpack(b,at)?&mask;
        let bool carry=left>mask-right;
        var usize raw=if(carry){left-(mask-right)-1}else{left+right};
        if(unsigned_type(t)){
            if(op==51 && carry){raw=mask;}
        }else{
            if(op==51 && (left&sign)==(right&sign) && (left&sign)!=(raw&sign)){
                raw=if((left&sign)==0){sign-1}else{sign};
            }
            if(raw>=sign){raw|=18446744073709551615-mask;}
        }
        return cells::pack(raw,at);
    }
    if(op>=2 && op<=7){
        let i64 n=if(unsigned_type(t)){math::unsigned(op,a,b,t,at)?}else{math::signed(op,a,b,t,at)?};
        if(!fits(n,t)){return .err(errors::make(6,at));}
        return .ok(n);
    }
    if(op==10){return .ok(if(a==0){1}else{0});}
    if(op==11){return .ok(if(a==b){1}else{0});}
    if(op==12){return .ok(if(a!=b){1}else{0});}
    if(unsigned_type(t)){return math::ordering(op,a,b,at);}
    let bool yes=if(op==13){a<b}else if(op==14){a<=b}else if(op==15){a>b}else{a>=b};
    return .ok(if(yes){1}else{0});
}

fn u8 price_of(u8 op){
    return if(op==9){8}else if(op==5 || op==6){4}else if(op==31 || op==55 || op==57){2}else{1};
}
// 16000001 exceeds every grant. 16000002 denotes an unknown count.
fn usize plus_cost(usize a,usize b){
    if(a==16000002 || b==16000002){return 16000002;}
    if(a+b>16000000){return 16000001;}
    return a+b;
}
fn usize times_cost(usize a,usize b){
    if(a==0 || b==0){return 0;}
    if(a==16000002 || b==16000002){return 16000002;}
    if(a>16000000/b){return 16000001;}
    return a*b;
}
// Only unsigned values have an interval. The full domain also represents
// unknown values. Saturation widens arithmetic facts instead of wrapping.
struct Interval { usize low; usize high; }
fn usize top(){return 18446744073709551615;}
fn usize smaller(usize x,usize y){return if(x<y){x}else{y};}
fn usize larger(usize x,usize y){return if(x>y){x}else{y};}
fn usize magnitude(i64 x){
    return switch(cells::unpack(x,0)){case .ok(v):{v}case .err(_):{top()}};
}
fn usize sum_max(usize x,usize y){return if(x>top()-y){top()}else{x+y};}
fn usize product_max(usize x,usize y){return if(y!=0 && x>top()/y){top()}else{x*y};}
fn usize distance(usize hi,usize lo){return if(hi>lo){hi-lo}else{0};}
fn Interval domain(u8 tag){
    let usize high=if(tag==10){255}else if(tag==5){65535}else if(tag==11){4294967295}else{top()};
    return Interval{.low=0,.high=high};
}
fn Interval intersect(Interval a,Interval b){
    let usize lo=larger(a.low,b.low);
    let usize hi=smaller(a.high,b.high);
    if(lo>hi){return a;}
    return Interval{.low=lo,.high=hi};
}
fn bool equivalent(Inst x,Inst y){
    if(x.op==30 && y.op==30){return true;}
    // Record bindings are read-only. Repeated loads must agree on the
    // same record register, wire order, scalar type and field offset.
    return (x.op==55 || x.op==57) && x.op==y.op && x.tag==y.tag && x.a==y.a && x.b==y.b;
}
fn Interval derive(ref Program p,usize pc,usize n,ref Interval[] facts){
    let Inst x=p.code[pc];
    let Interval full=domain(x.tag);
    if(x.op==30){return Interval{.low=0,.high=n};}
    if(!unsigned_type(x.tag) || x.tag>=13){return full;}
    if(x.op==1){
        let usize v=magnitude(p.constants[pc]);
        return Interval{.low=v,.high=v};
    }
    if(x.op==17 || (x.op==26 && unsigned_type(p.code[x.a].tag))){
        return intersect(full,facts[x.a]);
    }
    if(x.op==2 || x.op==3 || x.op==4 || x.op==52 || x.op==53){
        let Interval a=facts[x.a];
        let Interval b=facts[x.b];
        var Interval out=full;
        if(x.op==2){out=Interval{.low=sum_max(a.low,b.low),.high=sum_max(a.high,b.high)};}
        if(x.op==3){out=Interval{.low=distance(a.low,b.high),.high=distance(a.high,b.low)};}
        if(x.op==4){out=Interval{.low=product_max(a.low,b.low),.high=product_max(a.high,b.high)};}
        if(x.op==52){out=Interval{.low=smaller(a.low,b.low),.high=smaller(a.high,b.high)};}
        if(x.op==53){out=Interval{.low=larger(a.low,b.low),.high=larger(a.high,b.high)};}
        return intersect(full,out);
    }
    return full;
}
// Only the false edge survives an unconditional rejection or return.
// A guard inside a bypassable block must never narrow the enclosing scope.
fn void narrow_guard(ref Program p,Inst cmp,ref mut Interval[] facts,ref bool[] written){
    let usize a=cmp.a;
    let usize b=cmp.b;
    if(cmp.op<12 || cmp.op>16 || !unsigned_type(p.code[a].tag) || p.code[a].tag>=13){return;}
    let Interval x=facts[a];
    let Interval y=facts[b];
    var Interval left=x;
    var Interval right=y;
    if(cmp.op==12){left=intersect(x,y);right=intersect(y,x);}
    if(cmp.op==15 || cmp.op==16){
        let usize delta=if(cmp.op==16){1}else{0};
        left.high=smaller(x.high,distance(y.high,delta));
        right.low=larger(y.low,sum_max(x.low,delta));
    }
    if(cmp.op==13 || cmp.op==14){
        let usize delta=if(cmp.op==14){1}else{0};
        left.low=larger(x.low,sum_max(y.low,delta));
        right.high=smaller(y.high,distance(x.high,delta));
    }
    if(!written[a]){facts[a]=intersect(x,left);}
    if(!written[b]){facts[b]=intersect(y,right);}
}
fn usize width_bound(ref Interval[] facts,usize lo,usize hi,usize n){
    return distance(smaller(n,facts[hi].high),facts[lo].low);
}
struct Split { usize stop; usize cap; }
fn Split infer(ref Program p,usize start,usize end,usize n,ref mut Interval[] facts,ref mut bool[] written){
    var usize pc=start;
    while(pc<end){
        let Inst x=p.code[pc];
        if(x.op==18 && x.a>=start){written[x.a]=true;}
        pc+=1;
    }
    var Split split=Split{.stop=0,.cap=n};
    var usize barrier=start;
    pc=start;
    while(pc<end){
        let Inst x=p.code[pc];
        var Interval v=domain(x.tag);
        if(!written[pc]){
            v=derive(p,pc,n,facts);
            if(x.op==30 || ((x.op==55 || x.op==57) && p.code[x.a].op==54)){
                var usize j=pc;
                while(j>start){
                    j-=1;
                    if(equivalent(x,p.code[j])){v=intersect(v,facts[j]);break;}
                }
            }
        }
        if(x.op==58){v.high=width_bound(facts,x.a,x.b,n);}
        // Save the initial cursor separately. Loop-carried registers must
        // keep their full domain for expressions in the body.
        if(x.op==19 && x.a<pc && x.b!=4){
            let Inst cmp=p.code[x.a];
            let Inst cursor=p.code[cmp.a];
            let usize lo=if(cursor.op==17){facts[cursor.a].low}else{0};
            let usize hi=if(x.b==1){facts[cmp.b].high}else{smaller(n,facts[cmp.b].high)};
            v.high=if(x.b==3){distance(hi,lo)/magnitude(p.constants[pc])}else{distance(hi,lo)};
        }
        facts[pc]=v;
        if(x.op==20 || x.op==21){
            if(pc>=barrier && x.op==20 && x.a+1==pc && x.b<=end &&
               ((x.b==pc+2 && (p.code[pc+1].op==33 || p.code[pc+1].op==8)) ||
                (x.b==pc+3 && p.code[pc+1].op==1 && p.code[pc+2].op==8))){
                let Inst cmp=p.code[x.a];
                narrow_guard(p,cmp,facts,written);
                if(cmp.op>=12 && cmp.op<=16){
                    if(p.code[cmp.a].op==30 && facts[cmp.a].high<split.cap){
                        split=Split{.stop=x.b,.cap=facts[cmp.a].high};
                    }
                    if(p.code[cmp.b].op==30 && facts[cmp.b].high<split.cap){
                        split=Split{.stop=x.b,.cap=facts[cmp.b].high};
                    }
                }
            }
            barrier=larger(barrier,x.b);
        }
        if(x.op==19 && x.a>pc){barrier=larger(barrier,x.a);}
        pc+=1;
    }
    return split;
}
fn usize iterations(ref Program p,usize pc,ref Interval[] facts){
    if(p.code[pc].b==4){return magnitude(p.constants[pc])+1;}
    let usize count=facts[pc].high;
    if(count==top()){return 16000002;}
    return smaller(count,16000001);
}
// One local summary per PC. Loop costs include nested work, so these
// explanations are not additive. A zero-length buffer requests totals only.
fn void explain(ref mut usize[] trace,usize pc,usize kind,usize at,usize count,usize cost){
    if(trace.len==0){return;}
    let usize i=pc*4;
    trace[i]=kind;trace[i+1]=at;trace[i+2]=count;trace[i+3]=cost;
}
fn usize region_cost(ref Program p,usize start,usize end,ref Interval[] facts,
    ref usize[] costs,ref mut usize[] suffix,ref mut usize[] trace,usize depth){
    if(depth>32){return 16000002;}
    var usize pc=end;
    var usize total=0;
    while(pc>start){
        pc-=1;
        let Inst ins=p.code[pc];
        if(ins.op==19 && ins.a<pc){
            if(ins.a<start){return 16000002;}
            let usize body=region_cost(p,ins.a,pc,facts,costs,suffix,trace,depth+1);
            let usize count=iterations(p,pc,facts);
            let usize work=times_cost(count,plus_cost(body,1));
            let usize cost=plus_cost(work,if(ins.b==4){0}else{2});
            explain(trace,pc,ins.b,p.sites[pc],count,cost);
            total=plus_cost(total,cost);
            pc=ins.a;
        }else{
            if(ins.op==8 || ins.op==33){total=0;}
            if(ins.op==19){total=if(ins.a>=end){0}else{suffix[ins.a]};}
            if((ins.op==20 || ins.op==21) && ins.b<end){total=larger(total,suffix[ins.b]);}
            var usize local_cost=ins.price as usize;
            if(ins.op==9){
                local_cost=plus_cost(local_cost,costs[ins.a]);
                explain(trace,pc,6,p.sites[pc],1,local_cost);
            }
            if(ins.op>=60 && ins.op<=68){
                let usize bytes=facts[ins.a].high;
                local_cost=plus_cost(local_cost,bytes);
                explain(trace,pc,5,p.sites[pc],bytes,local_cost);
            }
            total=plus_cost(total,local_cost);
        }
        suffix[pc]=total;
    }
    return total;
}
struct Proof { usize bound; usize ranges; usize slices; usize records; usize bounded; usize reductions; usize masks; usize fields; usize admission; usize cap; usize continuation; usize early; }
fn Proof analyze(ref Program p,usize n,ref mut usize[] trace){
    let Interval unknown=domain(0);
    var Interval[4096] facts=[unknown;4096];
    var bool[4096] written=[false;4096];
    var usize[4096] suffix=[0;4096];
    var Proof out=Proof{.bound=0,.ranges=0,.slices=0,.records=0,.bounded=0,.reductions=0,.masks=0,.fields=0,.admission=0,.cap=n,.continuation=0,.early=0};
    var usize[128] costs=[0;128];
    var usize f=0;
    while(f<p.functions){
        let Function fun=p.fnlist[f];
        let usize end=if(f+1==p.functions){p.count}else{p.fnlist[f+1].start};
        let Split split=infer(p,fun.start,end,n,ref mut facts[..],ref mut written[..]);
        // Oversized rows can only reach the rejecting prefix. Only charge
        // the full body alongside the surviving input ceiling.
        if(f==p.entry && split.stop!=0){
            out.cap=split.cap;
            let usize prefix=region_cost(p,fun.start+fun.count,split.stop,ref facts[..],ref costs[..],ref mut suffix[..],trace,0);
            out.early=plus_cost(1+(n+31)/32,prefix);
        }
        let usize cost=region_cost(p,fun.start+fun.count,end,ref facts[..],ref costs[..],ref mut suffix[..],trace,0);
        costs[f]=cost;
        f+=1;
    }
    let Function entry=p.fnlist[p.entry];
    let bool binary=entry.count==1 && p.code[entry.start].tag==7;
    let usize admission=1+if(binary){(n+31)/32}else{entry.count};
    out.admission=admission;
    let usize entry_fee=if(binary){1+(out.cap+31)/32}else{admission};
    out.continuation=plus_cost(entry_fee,costs[p.entry]);
    out.bound=larger(out.early,out.continuation);
    var usize i=0;
    while(i<p.count){
        let Inst ins=p.code[i];
        if(ins.op==19 && ins.a<i){
            if(ins.b==1){out.ranges+=1;}
            if(ins.b==2){out.slices+=1;}
            if(ins.b==3){out.records+=1;}
            if(ins.b==4){out.bounded+=1;}
        }
        if(ins.op>=60 && ins.op<=68){
            out.reductions+=1;
            if(ins.op>=63 && ins.op<=66){out.masks+=1;}
            if(ins.op>=67){out.fields+=1;}
        }
        i+=1;
    }
    return out;
}

fn Event execute(ref Program p,ptr u8 data,usize length,usize fuel,usize until,usize mode,
    ref mut i64[] r,ref mut usize[] base,ref mut usize[] lengths,ref mut u8[] present,ref mut usize[] stack){
    let ref u8[] input=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let Function entry=p.fnlist[p.entry];
    var usize depth=0;
    let bool binary=entry.count==1 && p.code[entry.start].tag==7;
    if(!binary && length!=entry.count*8){return event(0,0,0,10,0);}
    var usize used=1+if(binary){(length+31)/32}else{entry.count};
    if(used>fuel){return event(0,0,0,8,0);}
    var usize i=0;
    while(!binary && i<entry.count){
        var usize bits=0;
        var usize j=8;
        while(j>0){j-=1;bits=(bits<<8)|(input[i*8+j] as usize);}
        let i64 v=switch(cells::pack(bits,0)){case .ok(x):{x}case .err(_):{return event(0,0,0,10,0);}};
        if(!fits(v,p.code[entry.start+i].tag)){return event(0,0,0,10,i);}
        r[entry.start+i]=v;
        i+=1;
    }
    var usize pc=entry.start+entry.count;
    var usize ticks=0;
    while(pc<p.count){
        let Inst ins=p.code[pc];
        let u8 op=ins.op;
        if(ticks%16==0 && (clock::now()>=until || unsafe{bc5_stopped()}!=0)){return event(0,used,p.sites[pc],30,0);}
        ticks+=1;
        let usize price=ins.price as usize;
        if(fuel-used<price){return event(0,used,p.sites[pc],8,0);}
        used+=price;
        let usize a=ins.a;
        let usize b=ins.b;
        if(op==1){r[pc]=p.constants[pc];}
        else if(op==8 || (ins.pair==8 && ticks%16!=0 && used<fuel)){
            // A scalar copy immediately returned has no live destination.
            if(op!=8){used+=1;ticks+=1;}
            let i64 result=r[a];
            if(depth==0){return event(result,used,0,0,0);}
            depth-=1;
            pc=stack[depth];
            r[pc]=result;
            let u8 flag=present[a];present[pc]=flag;
        }else if(op==9){
            if(depth>=stack.len){return event(0,used,p.sites[pc],4,0);}
            stack[depth]=pc;
            depth+=1;
            pc=p.fnlist[a].start+p.fnlist[a].count;
            continue;
        }else if(op==17){let i64 x=r[a];r[pc]=x;let u8 flag=present[a];present[pc]=flag;}
        else if(op==18){let i64 x=r[b];r[a]=x;let u8 flag=present[b];present[a]=flag;
            if(view(p.code[a].tag)){
                let usize origin=base[b];let usize n=lengths[b];
                base[a]=origin;lengths[a]=n;
            }
        }
        else if(op==19){pc=a;continue;}
        else if(op==20 || op==21){
            if((r[a]==0)==(op==20)){pc=b;continue;}
        }else if(op==26){
            let i64 x=r[a];
            let bool sign=unsigned_type(p.code[a].tag)!=unsigned_type(ins.tag);
            if((x<0 && sign) || !fits(x,ins.tag)){return event(0,used,p.sites[pc],6,0);}
            r[pc]=x;
        }else if(op==30){
            r[pc]=switch(cells::pack(length,0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],4,0);}};
        }else if(op==31){
            let usize index=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],14,0);}};
            if(index>=length){return event(0,used,p.sites[pc],14,0);}
            r[pc]=input[index] as i64;
        }else if(op==58){
            let usize lo=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],14,0);}};
            let usize hi=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],14,0);}};
            if(hi<lo || hi>length){return event(0,used,p.sites[pc],14,0);}
            base[pc]=lo;lengths[pc]=hi-lo;
        }else if(op>=60 && op<=68){
            let usize n=lengths[a];
            if(((op==61 || op==62) && n==0) || (op>=67 && n%(b/8)!=0)){return event(0,used,p.sites[pc],14,0);}
            if(fuel-used<n){return event(0,used,p.sites[pc],8,0);}
            used+=n;
            var usize arg=0;
            if(op>=67){arg=b;}
            else if(op==66){arg=base[b];}
            else if(op>=63){arg=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],5,0);}};}
            let usize value=if(op==66 && n!=lengths[b]){0}else{bulk::reduce(data,length,base[a],n,op,arg,mode,until)};
            if(value==18446744073709551615){return event(0,used,p.sites[pc],30,0);}
            r[pc]=switch(cells::pack(value,0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],5,0);}};
        }else if(op>=54 && op<=57){
            let usize pos=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],14,0);}};
            if(pos>length){return event(0,used,p.sites[pc],14,0);}
            if(op==54 || op==56){
                let usize width=switch(cells::unpack(p.constants[pc],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],5,0);}};
                if(op==54){
                    if(width>length-pos){return event(0,used,p.sites[pc],14,0);}
                    let i64 origin=r[a];r[pc]=origin;
                }else{
                    let usize hi=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],14,0);}};
                    if(hi<pos || hi>length || (hi-pos)%width!=0){return event(0,used,p.sites[pc],14,0);}
                }
            }else{
                let usize width=bits(ins.tag)/8;
                if(b>length-pos || width>length-pos-b){return event(0,used,p.sites[pc],14,0);}
                let usize start=pos+b;
                var usize raw=0;
                var usize j=0;
                while(j<width){
                    let usize offset=if(op==55){j}else{width-1-j};
                    raw=(raw<<8)|(input[start+offset] as usize);
                    j+=1;
                }
                if(!unsigned_type(ins.tag) && width<8 && (raw>>(width*8-1))!=0){
                    let usize full=18446744073709551615;
                    raw|=full-(full>>(64-width*8));
                }
                r[pc]=switch(cells::pack(raw,0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],5,0);}};
            }
        }else if(op==32){
            if(r[a]>=p.constants[pc]){return event(0,used,p.sites[pc],41,0);}
        }else if(op==33){return event(0,used,a,40,b-a);}
        else if(op==42){
            base[pc]=pc+1;
            lengths[pc]=a;
        }else if(op==43 || op==44){
            let usize index=switch(cells::unpack(r[b],p.sites[pc])){case .ok(v):{v}case .err(_):{4096}};
            if(index>=lengths[a]){return event(0,used,p.sites[pc],14,0);}
            let usize pos=base[a]+index;
            if(op==43){let i64 v=r[pos];r[pc]=v;}
            else{
                let usize source=switch(cells::unpack(p.constants[pc],0)){case .ok(v):{v}case .err(_):{4096}};
                if(source>=p.count){return event(0,used,p.sites[pc],5,0);}
                let i64 v=r[source];r[pos]=v;
            }
        }else if(op==45){
            let usize lo=b/8192;
            let usize hi=if(b%8192==4096){lengths[a]}else{b%8192};
            if(hi>lengths[a]){return event(0,used,p.sites[pc],14,0);}
            let usize origin=base[a]+lo;
            base[pc]=origin;
            lengths[pc]=hi-lo;
        }else if(op==46){
            r[pc]=switch(cells::pack(lengths[a],0)){case .ok(x):{x}case .err(_):{return event(0,used,p.sites[pc],5,0);}};
        }
        else if(op==34 || op==35){
            let i64 payload=if(b==0){0}else{r[a]};
            r[pc]=payload;
            present[pc]=if(op==34){1}else{0};
        }else if(op==36){r[pc]=if(present[a]!=0){1}else{0};}
        else if(op==37){let i64 payload=r[a];r[pc]=payload;}
        else if((op>=2 && op<=7) || (op>=10 && op<=16) || (op>=50 && op<=53)){
            let i64 value=switch(calc(op,r[a],r[b],p.code[a].tag,p.sites[pc])){
                case .ok(v):{v}case .err(e):{return event(0,used,e.offset,e.kind as usize,0);}
            };
            r[pc]=value;
            if(ins.pair>=20 && ticks%16!=0 && used<fuel){
                used+=1;ticks+=1;
                pc+=1;
                if((value==0)==(ins.pair==20)){pc=p.code[pc].b;continue;}
            }
        }else{return event(0,used,p.sites[pc],5,0);}
        pc+=1;
    }
    return event(0,used,0,5,0);
}
fn i32 main(){
    unsafe{bc5_marker(1)};
    var Program p=empty();
    let ptr u8 data=unsafe{bc5_witness()};
    unsafe{bc5_marker(2)};
    discard compile(ref mut p,data,1);
    var i64[1] r=[0;1];
    var usize[1] base=[0;1];
    var usize[1] lengths=[0;1];
    var u8[1] present=[0;1];
    var usize[1] stack=[0;1];
    let ref mut i64[] r_view=ref mut r[..];
    let ref mut usize[] base_view=ref mut base[..];
    let ref mut usize[] lengths_view=ref mut lengths[..];
    let ref mut u8[] present_view=ref mut present[..];
    let ref mut usize[] stack_view=ref mut stack[..];
    unsafe{bc5_marker(3)};
    discard execute(ref p,data,1,1,1,0,r_view,base_view,lengths_view,present_view,stack_view);
    unsafe{bc5_marker(4)};
    discard migration::convert(data,1);
    var usize[1] trace=[0;1];
    let ref mut usize[] view_trace=ref mut trace[..0];
    unsafe{bc5_marker(5)};
    discard analyze(ref p,1,view_trace);
    return 0;
}
