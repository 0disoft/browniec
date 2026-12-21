module layouts;

import ir as ir;
import syntax as syntax;
import scalar as scalar;
import lexer as lex;
import errors as errors;
import cells as cells;
import emitter as emitter;

// Layouts are compile-time only. A record register holds an input offset,
// never an address. Its b operand identifies the layout during lowering.
pub fn Result<syntax::Field,errors::Error> wire(ref u8[] src,ref mut syntax::Parser s,ir::Name n,usize offset){
    let usize at=s.token.begin;
    var u8 t=syntax::type_id(src,s);
    var bool big=false;
    if(t!=3 && t!=10){
        if(s.token.end-at<5){return .err(errors::make(3,at));}
        let usize end=s.token.end;
        big=lex::equal(src[end-2..end],b"be");
        if(!big && !lex::equal(src[end-2..end],b"le")){return .err(errors::make(3,at));}
        s.token.end=end-2;
        t=syntax::type_id(src,s);
        s.token.end=end;
        if(t!=1 && t!=4 && t!=5 && t!=6 && t!=9 && t!=11){return .err(errors::make(3,at));}
    }
    discard syntax::take(src,s,2)?;
    return .ok(syntax::Field{.name=n,.offset=offset,.tag=t,.big=big});
}
fn usize layout_id(ref u8[] src,ref syntax::Parser s,ir::Name n){
    var usize i=0;
    while(i<s.types && !syntax::same(src,n,s.layouts[i].name)){i+=1;}
    return i;
}
fn Result<usize,errors::Error> layout_decl(ref u8[] src,ref mut syntax::Parser s){
    discard syntax::take(src,s,2)?;
    let ir::Name n=syntax::name(src,s)?;
    if(s.types>=64){return .err(errors::make(4,n.start));}
    if(layout_id(src,s,n)!=s.types){return .err(errors::make(3,n.start));}
    discard syntax::take(src,s,123)?;
    let usize first=s.fields_used;
    var usize width=0;
    while(s.token.kind!=125){
        if(s.fields_used>=512){return .err(errors::make(4,s.token.begin));}
        let ir::Name key=syntax::name(src,s)?;
        var usize i=first;
        while(i<s.fields_used){
            if(syntax::same(src,key,s.fields[i].name)){return .err(errors::make(3,key.start));}
            i+=1;
        }
        discard syntax::take(src,s,58)?;
        let syntax::Field field=wire(src,s,key,width)?;
        let usize slot=s.fields_used;
        s.fields[slot]=field;
        s.fields_used+=1;
        width+=scalar::bits(field.tag)/8;
        if(!s.newline && s.token.kind!=125){return .err(errors::make(2,s.token.begin));}
    }
    if(width==0){return .err(errors::make(3,n.start));}
    discard syntax::take(src,s,125)?;
    let usize id=s.types;
    let usize end=s.fields_used;
    s.layouts[id]=syntax::Layout{.name=n,.first=first,.end=end,.width=width};
    s.types+=1;
    return .ok(id);
}
pub fn Result<usize,errors::Error> layout_arg(ref u8[] src,ref mut syntax::Parser s){
    discard syntax::take(src,s,91)?;
    let ir::Name n=syntax::name(src,s)?;
    let usize id=layout_id(src,s,n);
    if(id==s.types){return .err(errors::make(3,n.start));}
    discard syntax::take(src,s,93)?;
    return .ok(id);
}
pub fn Result<usize,errors::Error> byte_input(ref u8[] src,ref mut syntax::Parser s,ref ir::Workspace p){
    discard syntax::take(src,s,40)?;
    let ir::Name n=syntax::name(src,s)?;
    let usize id=syntax::lookup(src,s,n);
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){
        return .err(errors::make(3,n.start));
    }
    return .ok(id);
}
pub fn Result<usize,errors::Error> load_field(ref mut ir::Workspace p,usize x,syntax::Field field,usize at){
    return emitter::add(p,if(field.big){55}else{57},field.tag,x,field.offset,at,0);
}
pub fn Result<usize,errors::Error> member(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize x){
    let syntax::Layout layout=s.layouts[p.code[x].b];
    discard syntax::take(src,s,46)?;
    let ir::Name key=syntax::name(src,s)?;
    var usize i=layout.first;
    while(i<layout.end){
        if(syntax::same(src,key,s.fields[i].name)){return load_field(p,x,s.fields[i],key.start);}
        i+=1;
    }
    return .err(errors::make(3,key.start));
}
pub fn Result<usize,errors::Error> record(ref mut ir::Workspace p,ref syntax::Parser s,usize id,usize offset,usize at){
    let i64 width=cells::pack(s.layouts[id].width,at)?;
    return emitter::add(p,54,8,offset,id,at,width);
}

pub fn syntax::Parser parser(){
    let syntax::Local unused=syntax::Local{.name=ir::blank(),.reg=0,.writable=false,.live=false};
    let syntax::Layout empty_layout=syntax::Layout{.name=ir::blank(),.first=0,.end=0,.width=0};
    let syntax::Field empty_field=syntax::Field{.name=ir::blank(),.offset=0,.tag=0,.big=false};
    return syntax::Parser{.layouts=[empty_layout;64],.types=0,.fields=[empty_field;512],.fields_used=0,.token=lex::empty(),.newline=false,.line_bound=false,.nesting=0,.locals=[unused;512],.count=0,.function=0,.rule=false};
}
pub fn Result<usize,errors::Error> prefix(ref u8[] src,ref mut syntax::Parser s){
    discard syntax::take(src,s,0)?;
    while(syntax::word(src,s,b"layout")){discard layout_decl(src,s)?;}
    return .ok(s.types);
}

// Reuse the verified image's source on demand. No field table is retained
// during execution. Each row carries a name span and three numeric values.
pub fn usize describe(ptr u8 data,usize length,ref mut usize[] words){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    var syntax::Parser s=parser();
    let usize count=switch(prefix(src,ref mut s)){case .ok(n):{n}case .err(_):{return 0;}};
    if(words.len<2+5*(count+s.fields_used)){return 0;}
    words[0]=count;words[1]=s.fields_used;
    var usize i=0;
    var usize pos=2;
    while(i<count){
        let syntax::Layout item=s.layouts[i];
        words[pos]=item.name.start;words[pos+1]=item.name.end;
        words[pos+2]=item.width;words[pos+3]=item.first;words[pos+4]=item.end-item.first;
        pos+=5;i+=1;
    }
    i=0;
    while(i<s.fields_used){
        let syntax::Field field=s.fields[i];
        words[pos]=field.name.start;words[pos+1]=field.name.end;
        words[pos+2]=field.offset;words[pos+3]=field.tag as usize;words[pos+4]=if(field.big){1}else{0};
        pos+=5;i+=1;
    }
    return pos;
}
