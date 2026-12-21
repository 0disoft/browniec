module expressions;

import ir as ir;
import syntax as syntax;
import scalar as scalar;
import lexer as lex;
import errors as errors;
import cells as cells;
import std::num as num;
import emitter as emitter;
import layouts as layouts;

fn Result<usize,errors::Error> view_arg(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize param){
    let bool edit=p.code[param].tag==15;
    if(edit){
        if(!syntax::word(src,s,b"edit")){return .err(errors::make(3,s.token.begin));}
        discard syntax::take(src,s,2)?;
    }
    let ir::Name n=syntax::name(src,s)?;
    let usize id=syntax::lookup(src,s,n);
    if(id>=512 || !s.locals[id].live){return .err(errors::make(3,n.start));}
    let usize x=s.locals[id].reg;
    if(!scalar::view(p.code[x].tag) || p.code[x].b!=p.code[param].b || (edit && !s.locals[id].writable)){
        return .err(errors::make(3,n.start));
    }
    var usize lo=0;
    var usize hi=4096;
    if(s.token.kind==91){
        discard syntax::take(src,s,91)?;
        lo=cells::unpack(s.token.value,n.start)?;
        discard syntax::take(src,s,1)?;
        let usize dot=syntax::take(src,s,46)?;
        if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
        discard syntax::take(src,s,46)?;
        hi=cells::unpack(s.token.value,n.start)?;
        discard syntax::take(src,s,1)?;
        discard syntax::take(src,s,93)?;
        if(lo>hi || hi>1024){return .err(errors::make(3,n.start));}
    }
    let u8 t=p.code[param].tag;
    return emitter::add(p,45,t,x,lo*8192+hi,n.start,0);
}

pub fn Result<usize,errors::Error> index_expr(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let usize x=expression(src,s,p,12,1,depth)?;
    if(p.code[x].tag!=12){return .err(errors::make(3,s.token.begin));}
    return .ok(x);
}
// Contextual operations preserve existing functions named read or size.
pub fn bool follows(ref u8[] src,ref syntax::Parser s,u8 kind){
    var lex::State token=s.token;
    token.tokens=0;
    return switch(lex::next_raw(src,ref mut token)){case .ok(_):{token.kind==kind}case .err(_):{false}};
}
// Contextual calls never steal an existing helper or scalar min/max.
fn u8 reduction(ref u8[] src,ref syntax::Parser s,ref ir::Workspace p){
    if(!s.rule || s.token.kind!=2){return 0;}
    var u8 op=0;
    if(syntax::word(src,s,b"sum")){op=60;}
    else if(syntax::word(src,s,b"min")){op=61;}
    else if(syntax::word(src,s,b"max")){op=62;}
    else if(syntax::word(src,s,b"count")){op=63;}
    else if(syntax::word(src,s,b"find")){op=64;}
    else if(syntax::word(src,s,b"all_equal")){op=65;}
    else if(syntax::word(src,s,b"equal")){op=66;}
    else{return 0;}
    let ir::Name n=ir::Name{.start=s.token.begin,.end=s.token.end};
    if(syntax::lookup(src,s,n)!=512){return 0;}
    var usize f=0;
    while(f<s.function){if(syntax::same(src,n,p.fnlist[f].name)){return 0;}f+=1;}
    if(!follows(src,s,40)){return 0;}
    if(ir::extrema(op)){
        var lex::State t=s.token;
        var usize level=0;
        while(true){
            // Match syntax::take for each token of the lookahead.
            t.tokens=0;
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
fn Result<usize,errors::Error> span(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let ir::Name n=syntax::name(src,s)?;
    let usize id=syntax::lookup(src,s,n);
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){return .err(errors::make(3,n.start));}
    var usize lo=0;
    var usize hi=0;
    if(s.token.kind==91){
        discard syntax::take(src,s,91)?;
        lo=index_expr(src,s,p,depth+1)?;
        let usize dot=syntax::take(src,s,46)?;
        if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
        discard syntax::take(src,s,46)?;
        hi=index_expr(src,s,p,depth+1)?;
        discard syntax::take(src,s,93)?;
    }else{
        lo=emitter::add(p,1,12,0,0,n.start,0)?;
        hi=emitter::add(p,30,12,0,0,n.start,0)?;
    }
    return emitter::add(p,58,7,lo,hi,n.start,0);
}
fn Result<usize,errors::Error> reduce_expr(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,u8 op,usize depth){
    let usize at=syntax::take(src,s,2)?;
    discard syntax::take(src,s,40)?;
    var u8 t=ir::reduction_type(op);
    if(op==60){
        t=syntax::read_type(src,s)?;
        if(!ir::reduction_result(op,t)){return .err(errors::make(3,at));}
        discard syntax::take(src,s,44)?;
    }
    if(op<=64 && syntax::word(src,s,b"records") && syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
        discard syntax::take(src,s,2)?;
        let usize id=layouts::layout_arg(src,s)?;
        let syntax::Layout layout=s.layouts[id];
        discard syntax::take(src,s,40)?;
        let usize x=span(src,s,p,depth)?;
        discard syntax::take(src,s,41)?;
        discard syntax::take(src,s,46)?;
        let ir::Name key=syntax::name(src,s)?;
        var usize i=layout.first;
        while(i<layout.end && !syntax::same(src,key,s.fields[i].name)){i+=1;}
        if(i==layout.end || layout.width>64){return .err(errors::make(3,key.start));}
        let syntax::Field field=s.fields[i];
        let usize word=ir::pack_projection(layout.width,field.offset,field.tag,field.big);
        if(!ir::valid_projection(word) || (op==60 && t!=9)){return .err(errors::make(3,key.start));}
        if(op==63 || op==64){
            discard syntax::take(src,s,44)?;
            let usize needle=expression(src,s,p,field.tag,1,depth+1)?;
            if(p.code[needle].tag!=field.tag){return .err(errors::make(3,key.start));}
            discard syntax::take(src,s,41)?;
            return emitter::add(p,if(op==63){71}else{72},12,x,needle,at,cells::pack(word,at)?);
        }
        discard syntax::take(src,s,41)?;
        if(op==60){return emitter::add(p,if(field.big){68}else{67},9,x,word,at,0);}
        return emitter::add(p,if(op==61){69}else{70},field.tag,x,word,at,0);
    }
    let usize a=span(src,s,p,depth)?;
    var usize b=0;
    if(ir::mask(op)){
        discard syntax::take(src,s,44)?;
        if(ir::span_pair(op)){b=span(src,s,p,depth)?;}
        else{
            b=expression(src,s,p,10,1,depth+1)?;
            if(p.code[b].tag!=10){return .err(errors::make(3,at));}
        }
    }
    discard syntax::take(src,s,41)?;
    return emitter::add(p,op,t,a,b,at,0);
}
fn Result<usize,errors::Error> atom(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,u8 hint,usize depth){
    let usize at=s.token.begin;
    let u8 k=s.token.kind;
    if(k==40){
        discard syntax::take(src,s,40)?;
        let usize x=expression(src,s,p,hint,1,depth+1)?;
        discard syntax::take(src,s,41)?;
        return .ok(x);
    }
    if(k==45 || k==33){
        discard syntax::take(src,s,k)?;
        if(s.newline){return .err(errors::make(2,at));}
        if(k==45 && s.token.kind==1){
            let u8 t=if(hint==0 || hint==2){1}else{hint};
            let i64 raw=s.token.value;
            if(scalar::unsigned_type(t) || (raw<0 && !s.token.min_magnitude)){return .err(errors::make(3,at));}
            let i64 n=if(s.token.min_magnitude){-9223372036854775808}else{-raw};
            if(!scalar::fits(n,t)){return .err(errors::make(3,at));}
            discard syntax::take(src,s,1)?;
            return emitter::add(p,1,t,0,0,at,n);
        }
        if(depth>=48){return .err(errors::make(4,at));}
        let usize x=atom(src,s,p,hint,depth+1)?;
        let u8 t=p.code[x].tag;
        // Wrapper tags are neither unsigned nor valid arithmetic operands.
        if((k==33 && t!=2) || (k==45 && (t>=16 || t==2 || scalar::unsigned_type(t)))){
            return .err(errors::make(3,at));
        }
        return emitter::add(p,if(k==33){10}else{7},t,x,0,at,0);
    }
    if(k==1){
        let i64 n=s.token.value;
        let u8 t=if(hint==0 || hint==2){1}else{hint};
        if(!scalar::fits(n,t) || (n<0 && !scalar::unsigned_type(t))){return .err(errors::make(3,at));}
        discard syntax::take(src,s,1)?;
        return emitter::add(p,1,t,0,0,at,n);
    }
    if(syntax::word(src,s,b"true") || syntax::word(src,s,b"false")){
        let bool yes=syntax::word(src,s,b"true");
        discard syntax::take(src,s,2)?;
        return emitter::add(p,1,2,0,0,at,if(yes){1}else{0});
    }
    if(syntax::word(src,s,b"try")){
        discard syntax::take(src,s,2)?;
        if(s.newline){return .err(errors::make(2,at));}
        if(depth>=48){return .err(errors::make(4,at));}
        let usize x=atom(src,s,p,0,depth+1)?;
        let u8 t=p.code[x].tag;
        let u8 result=p.fnlist[s.function].result;
        if(t<16 || result<16 || p.failure[t as usize]!=p.failure[result as usize]){
            return .err(errors::make(3,at));
        }
        let usize test=emitter::add(p,36,2,x,0,at,0)?;
        let usize jump=emitter::add(p,21,0,test,0,at,0)?;
        discard emitter::add(p,8,result,x,0,at,0)?;
        let usize target=p.count;
        p.code[jump].b=target;
        let u8 good=p.success[t as usize];
        return emitter::add(p,37,good,x,0,at,0);
    }
    let bool good=syntax::word(src,s,b"some") || syntax::word(src,s,b"ok");
    if(good || syntax::word(src,s,b"none") || syntax::word(src,s,b"err")){
        let bool pair=syntax::word(src,s,b"ok") || syntax::word(src,s,b"err");
        if(hint<16 || pair!=(p.failure[hint as usize]!=0)){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        if(!good && !pair){return emitter::add(p,35,hint,0,0,at,0);}
        let u8 payload=if(good){p.success[hint as usize]}else{p.failure[hint as usize]};
        discard syntax::take(src,s,40)?;
        let usize x=expression(src,s,p,payload,1,depth+1)?;
        if(p.code[x].tag!=payload){return .err(errors::make(3,at));}
        discard syntax::take(src,s,41)?;
        return emitter::add(p,if(good){34}else{35},hint,x,1,at,0);
    }
    let u8 reduce=reduction(src,s,p);
    if(reduce!=0){return reduce_expr(src,s,p,reduce,depth);}
    let bool wrap=syntax::word(src,s,b"wrap");
    let bool sat=syntax::word(src,s,b"sat");
    let bool least=syntax::word(src,s,b"min");
    if(wrap || sat || least || syntax::word(src,s,b"max")){
        discard syntax::take(src,s,2)?;
        if(wrap || sat){
            discard syntax::take(src,s,46)?;
            if(!syntax::word(src,s,b"add")){return .err(errors::make(2,s.token.begin));}
            discard syntax::take(src,s,2)?;
        }
        discard syntax::take(src,s,40)?;
        let usize x=expression(src,s,p,hint,1,depth+1)?;
        let u8 t=p.code[x].tag;
        if(t==2 || t>=13){return .err(errors::make(3,at));}
        discard syntax::take(src,s,44)?;
        let usize y=expression(src,s,p,t,1,depth+1)?;
        if(p.code[y].tag!=t){return .err(errors::make(3,at));}
        discard syntax::take(src,s,41)?;
        let u8 op=if(wrap){50}else if(sat){51}else if(least){52}else{53};
        return emitter::add(p,op,t,x,y,at,0);
    }
    if(syntax::word(src,s,b"size") && follows(src,s,91) &&
       syntax::lookup(src,s,ir::Name{.start=at,.end=s.token.end})==512){
        discard syntax::take(src,s,2)?;
        let usize id=layouts::layout_arg(src,s)?;
        let i64 width=cells::pack(s.layouts[id].width,at)?;
        return emitter::add(p,1,12,0,0,at,width);
    }
    if(syntax::word(src,s,b"read") && follows(src,s,46) &&
       syntax::lookup(src,s,ir::Name{.start=at,.end=s.token.end})==512){
        discard syntax::take(src,s,2)?;
        discard syntax::take(src,s,46)?;
        let syntax::Field field=layouts::wire(src,s,ir::blank(),0)?;
        discard layouts::byte_input(src,s,p)?;
        discard syntax::take(src,s,44)?;
        let usize pos=index_expr(src,s,p,depth+1)?;
        discard syntax::take(src,s,41)?;
        return layouts::load_field(p,pos,field,at);
    }
    let bool narrow=syntax::word(src,s,b"narrow");
    if(narrow || syntax::type_id(src,s)!=0){
        if(narrow){discard syntax::take(src,s,2)?;discard syntax::take(src,s,91)?;}
        let u8 t=syntax::read_type(src,s)?;
        if(narrow){discard syntax::take(src,s,93)?;}
        discard syntax::take(src,s,40)?;
        let usize x=expression(src,s,p,0,1,depth+1)?;
        discard syntax::take(src,s,41)?;
        let u8 from=p.code[x].tag;
        if(t==2 || t==7 || from>=16 || from==2 || (!narrow && !scalar::widens(from,t))){return .err(errors::make(3,at));}
        return emitter::add(p,26,t,x,0,at,0);
    }
    let ir::Name n=syntax::name(src,s)?;
    if(s.token.kind==40){
        var usize f=0;
        while(f<s.function && !syntax::same(src,n,p.fnlist[f].name)){f+=1;}
        if(f==s.function || syntax::lookup(src,s,n)!=512){return .err(errors::make(3,at));}
        let ir::Function target=p.fnlist[f];
        discard syntax::take(src,s,40)?;
        var usize[8] args=[0;8];
        var usize i=0;
        while(i<target.count){
            if(i!=0){discard syntax::take(src,s,44)?;}
            let u8 t=p.code[target.start+i].tag;
            var usize x=0;
            if(scalar::view(t)){
                x=view_arg(src,s,p,target.start+i)?;
                var usize j=0;
                while(j<i){
                    let ir::Inst prior=p.code[args[j]];
                    if(scalar::view(prior.tag) && prior.a==p.code[x].a && (t==15 || prior.tag==15)){
                        return .err(errors::make(3,at));
                    }
                    j+=1;
                }
            }else{x=expression(src,s,p,t,1,depth+1)?;}
            if(p.code[x].tag!=t){return .err(errors::make(3,at));}
            args[i]=x;i+=1;
        }
        discard syntax::take(src,s,41)?;
        i=0;
        while(i<target.count){discard emitter::add(p,18,0,target.start+i,args[i],at,0)?;i+=1;}
        return emitter::add(p,9,target.result,f,0,at,0);
    }
    let usize id=syntax::lookup(src,s,n);
    if(id==512 || !s.locals[id].live){return .err(errors::make(3,at));}
    let usize x=s.locals[id].reg;
    if(p.code[x].tag==8){return layouts::member(src,s,p,x);}
    let bool sequence=scalar::view(p.code[x].tag);
    if(p.code[x].tag!=7 && !sequence){return .ok(x);}
    if(s.token.kind==46){
        discard syntax::take(src,s,46)?;
        if(!syntax::word(src,s,b"len")){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        return emitter::add(p,if(sequence){46}else{30},12,x,0,at,0);
    }
    discard syntax::take(src,s,91)?;
    let usize i=expression(src,s,p,12,1,depth+1)?;
    if(p.code[i].tag!=12){return .err(errors::make(3,at));}
    discard syntax::take(src,s,93)?;
    if(sequence){
        let i64 wide=cells::pack(p.code[x].b,at)?;
        let u8 t=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,at));}};
        return emitter::add(p,43,t,x,i,at,0);
    }
    return emitter::add(p,31,10,i,0,at,0);
}
pub fn Result<usize,errors::Error> expression(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,u8 hint,u8 min,usize depth){
    if(depth>48){return .err(errors::make(4,s.token.begin));}
    var usize x=atom(src,s,p,hint,depth)?;
    while(!s.newline){
        let u8 k=s.token.kind;
        let u8 op=syntax::operation(k);
        let u8 level=syntax::precedence(op);
        if(level<min){break;}
        let usize at=syntax::take(src,s,k)?;
        if(s.newline){return .err(errors::make(2,at));}
        let u8 t=p.code[x].tag;
        if(t>=16){return .err(errors::make(3,at));}
        if(ir::branch(op)){
            if(t!=2){return .err(errors::make(3,at));}
            let usize tmp=emitter::add(p,17,2,x,0,at,0)?;
            let usize jump=emitter::add(p,op,0,tmp,0,at,0)?;
            let usize y=expression(src,s,p,2,level+1,depth+1)?;
            if(p.code[y].tag!=2){return .err(errors::make(3,at));}
            discard emitter::add(p,18,0,tmp,y,at,0)?;
            let usize target=p.count;p.code[jump].b=target;
            x=tmp;
        }else{
            let usize y=expression(src,s,p,t,level+1,depth+1)?;
            if(p.code[y].tag!=t || (t==2 && op!=11 && op!=12)){return .err(errors::make(3,at));}
            x=emitter::add(p,op,if(ir::comparison(op)){2}else{t},x,y,at,0)?;
        }
    }
    return .ok(x);
}
