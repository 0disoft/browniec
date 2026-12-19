module compiler;

import ir as ir;
import syntax as syntax;
import verifier as verifier;
import scalar as scalar;
import lexer as lex;
import errors as errors;
import cells as cells;
import std::text as text;
import std::num as num;
import catalog_digest as sha;
import emitter as emitter;
import layouts as layouts;
import expressions as expressions;
import optimize as optimize;

fn Result<usize,errors::Error> array_decl(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,ir::Name n,bool writable){
    discard syntax::take(src,s,91)?;
    let usize count=switch(cells::unpack(s.token.value,n.start)){case .ok(v):{v}case .err(e):{return .err(e);}};
    if(count==0 || count>1024){return .err(errors::make(4,n.start));}
    discard syntax::take(src,s,1)?;
    discard syntax::take(src,s,93)?;
    let u8 t=syntax::read_type(src,s)?;
    if(t==7){return .err(errors::make(3,n.start));}
    discard syntax::take(src,s,61)?;
    discard syntax::take(src,s,91)?;
    // Reserve one contiguous run of register cells. Each explicit store
    // charges Fuel and initializes a cell before the name becomes visible.
    let usize base=emitter::add(p,42,13,count,t as usize,n.start,0)?;
    var usize i=0;
    while(i<count){discard emitter::add(p,1,t,0,0,n.start,0)?;i+=1;}
    i=0;
    while(i<count){
        if(i!=0){discard syntax::take(src,s,44)?;}
        let usize item=expressions::expression(src,s,p,t,1,0)?;
        discard emitter::store(p,base+1+i,item,n.start)?;
        i+=1;
    }
    discard syntax::take(src,s,93)?;
    return syntax::bind(src,s,n,base,writable);
}
fn Result<usize,errors::Error> local(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p){
    let bool writable=syntax::word(src,s,b"var");
    if(writable){discard syntax::take(src,s,2)?;}
    let ir::Name n=syntax::name(src,s)?;
    if(s.token.kind==91){
        let usize id=syntax::lookup(src,s,n);
        if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors::make(3,n.start));}
        let usize x=s.locals[id].reg;
        if(!scalar::view(p.code[x].tag)){return .err(errors::make(3,n.start));}
        let i64 wide=cells::pack(p.code[x].b,n.start)?;
        let u8 t=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,n.start));}};
        discard syntax::take(src,s,91)?;
        let usize i=expressions::expression(src,s,p,12,1,0)?;
        if(p.code[i].tag!=12){return .err(errors::make(3,n.start));}
        discard syntax::take(src,s,93)?;
        discard syntax::take(src,s,61)?;
        let usize value=expressions::expression(src,s,p,t,1,0)?;
        if(p.code[value].tag!=t){return .err(errors::make(3,n.start));}
        let i64 source=cells::pack(value,n.start)?;
        return emitter::add(p,44,t,x,i,n.start,source);
    }
    if(s.token.kind==58){
        let usize colon=syntax::take(src,s,58)?;
        if(s.token.kind==91){return array_decl(src,s,p,n,writable);}
        var u8 t=0;
        if(s.token.kind==61){
            if(s.token.begin!=colon+1){return .err(errors::make(2,colon));}
        }else{t=syntax::declared(src,s,p)?;}
        discard syntax::take(src,s,61)?;
        if(syntax::word(src,s,b"read") && expressions::follows(src,s,91) &&
           syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
            if(writable || t!=0){return .err(errors::make(3,n.start));}
            let usize at=syntax::take(src,s,2)?;
            let usize layout=layouts::layout_arg(src,s)?;
            discard layouts::byte_input(src,s,p)?;
            discard syntax::take(src,s,44)?;
            let usize pos=expressions::index_expr(src,s,p,0)?;
            discard syntax::take(src,s,41)?;
            let usize reg=layouts::record(p,s,layout,pos,at)?;
            return syntax::bind(src,s,n,reg,false);
        }
        let usize value=expressions::expression(src,s,p,t,1,0)?;
        if(t!=0 && t!=p.code[value].tag){return .err(errors::make(3,n.start));}
        let u8 actual=p.code[value].tag;
        let usize reg=emitter::add(p,17,actual,value,0,n.start,0)?;
        return syntax::bind(src,s,n,reg,writable);
    }
    let usize id=syntax::lookup(src,s,n);
    if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors::make(3,n.start));}
    let usize dst=s.locals[id].reg;
    let u8 t=p.code[dst].tag;
    let u8 k=s.token.kind;
    if(k!=61 && (k<136 || k>140 || t>=16 || t==2)){return .err(errors::make(2,s.token.begin));}
    let usize at=syntax::take(src,s,k)?;
    var usize value=expressions::expression(src,s,p,t,1,0)?;
    if(t!=p.code[value].tag){return .err(errors::make(3,at));}
    if(k!=61){value=emitter::add(p,k-134,t,dst,value,at,0)?;}
    return emitter::store(p,dst,value,at);
}

fn Result<usize,errors::Error> loop_body(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let bool bounded=syntax::word(src,s,b"while");
    let usize at=syntax::take(src,s,2)?;
    let usize scope=s.count;
    var usize cursor=0;
    var usize head=0;
    var usize branch=0;
    // Backedge metadata: range, slice, record or bounded while.
    var usize kind=1;
    var i64 bound=1;
    var i64 stride=1;
    if(bounded){
        cursor=emitter::add(p,1,12,0,0,at,0)?;
        head=p.count;
        let usize condition=expressions::expression(src,s,p,2,1,0)?;
        if(p.code[condition].tag!=2 || !syntax::word(src,s,b"limit")){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        let i64 limit=s.token.value;
        if(limit<1 || limit>ir::loop_max()){return .err(errors::make(3,s.token.begin));}
        discard syntax::take(src,s,1)?;
        kind=4;bound=limit;
        branch=emitter::add(p,20,0,condition,0,at,0)?;
        discard emitter::add(p,32,0,cursor,0,at,limit)?;
    }else{
        let ir::Name n=syntax::name(src,s)?;
        if(!syntax::word(src,s,b"in")){return .err(errors::make(2,s.token.begin));}
        discard syntax::take(src,s,2)?;
        var bool bytes=false;
        if(s.token.kind==2){
            let usize id=syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end});
            bytes=id<512 && s.locals[id].live && p.code[s.locals[id].reg].tag==7 && expressions::follows(src,s,123);
        }
        var usize stop=0;
        var usize layout=64;
        if(syntax::word(src,s,b"records") && expressions::follows(src,s,91) &&
           syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
            discard syntax::take(src,s,2)?;
            layout=layouts::layout_arg(src,s)?;
            stride=cells::pack(s.layouts[layout].width,at)?;
            discard layouts::byte_input(src,s,p)?;
            if(s.token.kind==91){
                discard syntax::take(src,s,91)?;
                let usize lo=expressions::index_expr(src,s,p,0)?;
                cursor=emitter::add(p,17,12,lo,0,at,0)?;
                let usize dot=syntax::take(src,s,46)?;
                if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
                discard syntax::take(src,s,46)?;
                let usize hi=expressions::index_expr(src,s,p,0)?;
                stop=emitter::add(p,17,12,hi,0,at,0)?;
                discard syntax::take(src,s,93)?;
            }else{
                cursor=emitter::add(p,1,12,0,0,at,0)?;
                stop=emitter::add(p,30,12,0,0,at,0)?;
            }
            discard syntax::take(src,s,41)?;
            discard emitter::add(p,56,0,cursor,stop,at,stride)?;
        }else if(bytes){
            discard syntax::take(src,s,2)?;
            cursor=emitter::add(p,1,12,0,0,at,0)?;
            stop=emitter::add(p,30,12,0,0,at,0)?;
        }else{
            let usize start=expressions::expression(src,s,p,12,1,0)?;
            if(p.code[start].tag!=12){return .err(errors::make(3,at));}
            cursor=emitter::add(p,17,12,start,0,at,0)?;
            let usize dot=syntax::take(src,s,46)?;
            if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
            discard syntax::take(src,s,46)?;
            let usize end=expressions::expression(src,s,p,12,1,0)?;
            if(p.code[end].tag!=12){return .err(errors::make(3,at));}
            stop=emitter::add(p,17,12,end,0,at,0)?;
        }
        head=p.count;
        let usize condition=emitter::add(p,13,2,cursor,stop,at,0)?;
        branch=emitter::add(p,20,0,condition,0,at,0)?;
        var usize item=cursor;
        if(layout!=64){kind=3;bound=stride;}
        if(bytes){kind=2;}
        if(layout!=64){item=layouts::record(p,s,layout,cursor,at)?;}
        if(bytes){item=emitter::add(p,31,10,cursor,0,at,0)?;}
        discard syntax::bind(src,s,n,item,false)?;
    }
    discard block(src,s,p,depth+1)?;
    let usize step=emitter::add(p,1,12,0,0,at,stride)?;
    let usize increment=emitter::add(p,2,12,cursor,step,at,0)?;
    discard emitter::store(p,cursor,increment,at)?;
    discard emitter::add(p,19,0,head,kind,at,bound)?;
    let usize after=p.count;p.code[branch].b=after;
    if(s.count>scope){s.locals[scope].live=false;}
    return .ok(head);
}

fn Result<bool,errors::Error> match_block(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let usize at=syntax::take(src,s,2)?;
    let usize x=expressions::expression(src,s,p,0,1,0)?;
    let u8 t=p.code[x].tag;
    if(t<16){return .err(errors::make(3,at));}
    let u8 bad=p.failure[t as usize];
    let u8 good=p.success[t as usize];
    discard syntax::take(src,s,123)?;
    let usize test=emitter::add(p,36,2,x,0,at,0)?;
    let usize jump=emitter::add(p,20,0,test,0,at,0)?;
    var usize arm=0;
    var usize done=0;
    var bool terminal=true;
    while(arm<2){
        let bool valid=if(arm==0){if(bad==0){syntax::word(src,s,b"some")}else{syntax::word(src,s,b"ok")}}
                        else if(bad==0){syntax::word(src,s,b"none")}else{syntax::word(src,s,b"err")};
        if(!valid){return .err(errors::make(2,s.token.begin));}
        discard syntax::take(src,s,2)?;
        let usize scope=s.count;
        let u8 tag=if(arm==0){good}else{bad};
        if(tag!=0){
            discard syntax::take(src,s,40)?;
            let ir::Name n=syntax::name(src,s)?;
            discard syntax::take(src,s,41)?;
            let usize value=emitter::add(p,37,tag,x,0,n.start,0)?;
            discard syntax::bind(src,s,n,value,false)?;
        }
        let bool exits=block(src,s,p,depth+1)?;
        if(!exits){terminal=false;}
        if(tag!=0){s.locals[scope].live=false;}
        if(arm==0){
            done=emitter::add(p,19,0,0,0,at,0)?;
            let usize target=p.count;p.code[jump].b=target;
        }
        arm+=1;
    }
    discard syntax::take(src,s,125)?;
    let usize after=p.count;p.code[done].a=after;
    return .ok(terminal);
}

fn Result<bool,errors::Error> block(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    if(depth>32){return .err(errors::make(4,s.token.begin));}
    discard syntax::take(src,s,123)?;
    let usize scope=s.count;
    var bool terminal=false;
    while(s.token.kind!=125){
        let usize at=s.token.begin;
        if(terminal || s.token.kind!=2){return .err(errors::make(2,at));}
        if(syntax::word(src,s,b"return")){
            discard syntax::take(src,s,2)?;
            if(s.newline){return .err(errors::make(2,at));}
            let u8 t=p.fnlist[s.function].result;
            let usize x=expressions::expression(src,s,p,t,1,0)?;
            if(p.code[x].tag!=t){return .err(errors::make(3,at));}
            discard emitter::add(p,8,t,x,0,at,0)?;
            terminal=true;
        }else if(syntax::word(src,s,b"fail")){
            discard syntax::take(src,s,2)?;
            if(s.newline){return .err(errors::make(2,at));}
            let ir::Name reason=syntax::name(src,s)?;
            discard emitter::add(p,33,0,reason.start,reason.end,at,0)?;
            terminal=true;
        }else if(syntax::word(src,s,b"match")){
            terminal=match_block(src,s,p,depth)?;
        }else if(syntax::word(src,s,b"if")){
            discard syntax::take(src,s,2)?;
            let usize condition=expressions::expression(src,s,p,2,1,0)?;
            if(p.code[condition].tag!=2){return .err(errors::make(3,at));}
            let usize jump=emitter::add(p,20,0,condition,0,at,0)?;
            let bool yes=block(src,s,p,depth+1)?;
            if(syntax::word(src,s,b"else")){
                discard syntax::take(src,s,2)?;
                let usize done=emitter::add(p,19,0,0,0,at,0)?;
                let usize target=p.count;p.code[jump].b=target;
                let bool no=block(src,s,p,depth+1)?;
                let usize exit_pc=p.count;p.code[done].a=exit_pc;
                terminal=yes && no;
            }else{let usize target=p.count;p.code[jump].b=target;}
        }else if(syntax::word(src,s,b"for") || syntax::word(src,s,b"while")){
            discard loop_body(src,s,p,depth)?;
        }else{
            // The first token starts a new statement. A later ungrouped
            // newline may be observed as lookahead but never consumed.
            s.newline=false;
            s.in_local=true;
            discard local(src,s,p)?;
            s.in_local=false;
        }
        if(s.token.kind!=125 && !s.newline){return .err(errors::make(2,s.token.begin));}
    }
    discard syntax::take(src,s,125)?;
    var usize i=scope;
    while(i<s.count){s.locals[i].live=false;i+=1;}
    return .ok(terminal);
}

fn Result<usize,errors::Error> parse(ref u8[] src,ref mut ir::Workspace p){
    let ref str valid=switch(text::validate_utf8_detailed(src)){
        case .ok(v):{v}
        case .err(e):{return .err(errors::make(1,e.valid_prefix_len));}
    };
    let syntax::Local unused=syntax::Local{.name=ir::blank(),.reg=0,.writable=false,.live=false};
    let syntax::Layout empty_layout=syntax::Layout{.name=ir::blank(),.first=0,.end=0,.width=0};
    let syntax::Field empty_field=syntax::Field{.name=ir::blank(),.offset=0,.tag=0,.big=false};
    var syntax::Parser s=syntax::Parser{.layouts=[empty_layout;64],.types=0,.fields=[empty_field;512],.fields_used=0,.token=lex::empty(),.newline=false,.in_local=false,.nesting=0,.locals=[unused;512],.count=0,.function=0,.rule=false};
    discard syntax::take(src,ref mut s,0)?;
    while(syntax::word(src,ref s,b"layout")){discard layouts::layout_decl(src,ref mut s)?;}
    while(s.token.kind!=0){
        let usize f=p.functions;
        if(f>=128 || p.entry!=128){return .err(errors::make(4,s.token.begin));}
        s.function=f;
        s.count=0;
        s.rule=syntax::word(src,ref s,b"rule");
        if(!s.rule && !syntax::word(src,ref s,b"fn")){return .err(errors::make(2,s.token.begin));}
        discard syntax::take(src,ref mut s,2)?;
        let ir::Name n=syntax::name(src,ref mut s)?;
        var usize i=0;
        while(i<f){if(syntax::same(src,n,p.fnlist[i].name)){return .err(errors::make(3,n.start));}i+=1;}
        if(s.rule){p.entry=f;}
        let usize start=p.count;
        discard syntax::take(src,ref mut s,40)?;
        var bool bytes=false;
        while(s.token.kind!=41){
            if(s.count>=8 || bytes){return .err(errors::make(4,s.token.begin));}
            if(s.count!=0){discard syntax::take(src,ref mut s,44)?;}
            let ir::Name arg=syntax::name(src,ref mut s)?;
            discard syntax::take(src,ref mut s,58)?;
            var u8 t=0;
            var usize info=arg.end;
            if(syntax::word(src,ref s,b"slice") || syntax::word(src,ref s,b"edit")){
                if(s.rule){return .err(errors::make(3,arg.start));}
                t=if(syntax::word(src,ref s,b"edit")){15}else{14};
                discard syntax::take(src,ref mut s,2)?;
                discard syntax::take(src,ref mut s,91)?;
                let u8 element=syntax::read_type(src,ref mut s)?;
                if(element==7){return .err(errors::make(3,arg.start));}
                info=element as usize;
                discard syntax::take(src,ref mut s,93)?;
            }else{t=syntax::declared(src,ref mut s,p)?;}
            if(s.rule && t>=16){return .err(errors::make(3,n.start));}
            bytes=t==7;
            if(bytes && (!s.rule || s.count!=0)){return .err(errors::make(3,arg.start));}
            let usize reg=emitter::add(p,0,t,arg.start,info,arg.start,0)?;
            discard syntax::bind(src,ref mut s,arg,reg,t==15)?;
        }
        discard syntax::take(src,ref mut s,41)?;
        discard syntax::take(src,ref mut s,58)?;
        let u8 t=syntax::declared(src,ref mut s,p)?;
        if(s.rule && t>=16){return .err(errors::make(3,n.start));}
        if(t==7){return .err(errors::make(3,n.start));}
        p.fnlist[f]=ir::Function{.name=n,.start=start,.count=s.count,.result=t};
        p.functions+=1;
        if(!block(src,ref mut s,p,0)?){return .err(errors::make(3,n.start));}
        if(s.token.kind!=0 && !s.newline){return .err(errors::make(2,s.token.begin));}
    }
    if(p.entry==128){return .err(errors::make(2,src.len));}
    discard verifier::verify(p,src.len)?;
    discard optimize::pairs(p);
    let u8[64] hash=switch(sha::digest(src)){case .ok(v):{sha::hexadecimal(v)}case .err(_):{return .err(errors::make(4,0));}};
    let ref u8[] prefix=b"brownie.program/4|rule/3|pure|fuel/4|";
    var u8[128] framed=[0;128];
    var usize k=0;
    while(k<prefix.len){framed[k]=prefix[k];k+=1;}
    while(k<prefix.len+64){framed[k]=hash[k-prefix.len];k+=1;}
    p.digest=switch(sha::digest(ref framed[..k])){case .ok(v):{sha::hexadecimal(v)}case .err(_):{return .err(errors::make(4,0));}};
    return .ok(p.count);
}
pub fn usize[5] compile(ref mut ir::Workspace p,ptr u8 data,usize length){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(parse(src,p)){
        case .ok(_):{ir::event(0,0,0,0,0)}
        case .err(e):{ir::event(0,0,e.offset,e.kind as usize,0)}
    };
}
