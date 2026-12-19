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

fn Result<usize,errors::Error> add(ref mut ir::Workspace p,u8 op,u8 tag,usize a,usize b,usize at,i64 value){
    let usize pc=p.count;
    if(pc>=4096){return .err(errors::make(4,at));}
    p.code[pc]=ir::Inst{.op=op,.tag=tag,.price=ir::price_of(op),.pair=0,.slot=0,.a=a,.b=b};
    p.sites[pc]=at;
    p.constants[pc]=value;
    p.count+=1;
    return .ok(pc);
}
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
    let usize base=add(p,42,13,count,t as usize,n.start,0)?;
    var usize i=0;
    while(i<count){discard add(p,1,t,0,0,n.start,0)?;i+=1;}
    i=0;
    while(i<count){
        if(i!=0){discard syntax::take(src,s,44)?;}
        let usize item=expression(src,s,p,t,1,0)?;
        discard store(p,base+1+i,item,n.start)?;
        i+=1;
    }
    discard syntax::take(src,s,93)?;
    return syntax::bind(src,s,n,base,writable);
}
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
    return add(p,45,t,x,lo*8192+hi,n.start,0);
}

// Layouts are compile-time only. A record register holds an input offset,
// never an address. Its b operand identifies the layout during lowering.
fn Result<syntax::Field,errors::Error> wire(ref u8[] src,ref mut syntax::Parser s,ir::Name n,usize offset){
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
fn Result<usize,errors::Error> layout_arg(ref u8[] src,ref mut syntax::Parser s){
    discard syntax::take(src,s,91)?;
    let ir::Name n=syntax::name(src,s)?;
    let usize id=layout_id(src,s,n);
    if(id==s.types){return .err(errors::make(3,n.start));}
    discard syntax::take(src,s,93)?;
    return .ok(id);
}
fn Result<usize,errors::Error> byte_input(ref u8[] src,ref mut syntax::Parser s,ref ir::Workspace p){
    discard syntax::take(src,s,40)?;
    let ir::Name n=syntax::name(src,s)?;
    let usize id=syntax::lookup(src,s,n);
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){
        return .err(errors::make(3,n.start));
    }
    return .ok(id);
}
fn Result<usize,errors::Error> index_expr(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let usize x=expression(src,s,p,12,1,depth)?;
    if(p.code[x].tag!=12){return .err(errors::make(3,s.token.begin));}
    return .ok(x);
}
fn Result<usize,errors::Error> load_field(ref mut ir::Workspace p,usize x,syntax::Field field,usize at){
    return add(p,if(field.big){55}else{57},field.tag,x,field.offset,at,0);
}
fn Result<usize,errors::Error> member(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize x){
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
fn Result<usize,errors::Error> record(ref mut ir::Workspace p,ref syntax::Parser s,usize id,usize offset,usize at){
    let i64 width=cells::pack(s.layouts[id].width,at)?;
    return add(p,54,8,offset,id,at,width);
}
// Contextual operations preserve existing functions named read or size.
fn bool follows(ref u8[] src,ref syntax::Parser s,u8 kind){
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
    if(op==61 || op==62){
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
        lo=add(p,1,12,0,0,n.start,0)?;
        hi=add(p,30,12,0,0,n.start,0)?;
    }
    return add(p,58,7,lo,hi,n.start,0);
}
fn Result<usize,errors::Error> reduce_expr(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,u8 op,usize depth){
    let usize at=syntax::take(src,s,2)?;
    discard syntax::take(src,s,40)?;
    var u8 t=ir::reduction_type(op);
    if(op==60){
        t=syntax::read_type(src,s)?;
        if(t!=1 && t!=9){return .err(errors::make(3,at));}
        discard syntax::take(src,s,44)?;
        if(syntax::word(src,s,b"records") && syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
            discard syntax::take(src,s,2)?;
            let usize id=layout_arg(src,s)?;
            let syntax::Layout layout=s.layouts[id];
            discard syntax::take(src,s,40)?;
            let usize x=span(src,s,p,depth)?;
            discard syntax::take(src,s,41)?;
            discard syntax::take(src,s,46)?;
            let ir::Name key=syntax::name(src,s)?;
            discard syntax::take(src,s,41)?;
            var usize i=layout.first;
            while(i<layout.end && !syntax::same(src,key,s.fields[i].name)){i+=1;}
            if(t!=9 || i==layout.end || s.fields[i].tag!=5 ||
               !ir::valid_projection(layout.width,s.fields[i].offset)){
                return .err(errors::make(3,key.start));
            }
            let syntax::Field field=s.fields[i];
            return add(p,if(field.big){68}else{67},9,x,ir::pack_projection(layout.width,field.offset),at,0);
        }
    }
    let usize a=span(src,s,p,depth)?;
    var usize b=0;
    if(ir::mask(op)){
        discard syntax::take(src,s,44)?;
        if(op==66){b=span(src,s,p,depth)?;}
        else{
            b=expression(src,s,p,10,1,depth+1)?;
            if(p.code[b].tag!=10){return .err(errors::make(3,at));}
        }
    }
    discard syntax::take(src,s,41)?;
    return add(p,op,t,a,b,at,0);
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
            return add(p,1,t,0,0,at,n);
        }
        if(depth>=48){return .err(errors::make(4,at));}
        let usize x=atom(src,s,p,hint,depth+1)?;
        let u8 t=p.code[x].tag;
        if((k==33 && t!=2) || (k==45 && (t==2 || scalar::unsigned_type(t)))){return .err(errors::make(3,at));}
        return add(p,if(k==33){10}else{7},t,x,0,at,0);
    }
    if(k==1){
        let i64 n=s.token.value;
        let u8 t=if(hint==0 || hint==2){1}else{hint};
        if(!scalar::fits(n,t) || (n<0 && !scalar::unsigned_type(t))){return .err(errors::make(3,at));}
        discard syntax::take(src,s,1)?;
        return add(p,1,t,0,0,at,n);
    }
    if(syntax::word(src,s,b"true") || syntax::word(src,s,b"false")){
        let bool yes=syntax::word(src,s,b"true");
        discard syntax::take(src,s,2)?;
        return add(p,1,2,0,0,at,if(yes){1}else{0});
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
        let usize test=add(p,36,2,x,0,at,0)?;
        let usize jump=add(p,21,0,test,0,at,0)?;
        discard add(p,8,result,x,0,at,0)?;
        let usize target=p.count;
        p.code[jump].b=target;
        let u8 good=p.success[t as usize];
        return add(p,37,good,x,0,at,0);
    }
    let bool good=syntax::word(src,s,b"some") || syntax::word(src,s,b"ok");
    if(good || syntax::word(src,s,b"none") || syntax::word(src,s,b"err")){
        let bool pair=syntax::word(src,s,b"ok") || syntax::word(src,s,b"err");
        if(hint<16 || pair!=(p.failure[hint as usize]!=0)){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        if(!good && !pair){return add(p,35,hint,0,0,at,0);}
        let u8 payload=if(good){p.success[hint as usize]}else{p.failure[hint as usize]};
        discard syntax::take(src,s,40)?;
        let usize x=expression(src,s,p,payload,1,depth+1)?;
        if(p.code[x].tag!=payload){return .err(errors::make(3,at));}
        discard syntax::take(src,s,41)?;
        return add(p,if(good){34}else{35},hint,x,1,at,0);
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
        return add(p,op,t,x,y,at,0);
    }
    if(syntax::word(src,s,b"size") && follows(src,s,91) &&
       syntax::lookup(src,s,ir::Name{.start=at,.end=s.token.end})==512){
        discard syntax::take(src,s,2)?;
        let usize id=layout_arg(src,s)?;
        let i64 width=cells::pack(s.layouts[id].width,at)?;
        return add(p,1,12,0,0,at,width);
    }
    if(syntax::word(src,s,b"read") && follows(src,s,46) &&
       syntax::lookup(src,s,ir::Name{.start=at,.end=s.token.end})==512){
        discard syntax::take(src,s,2)?;
        discard syntax::take(src,s,46)?;
        let syntax::Field field=wire(src,s,ir::blank(),0)?;
        discard byte_input(src,s,p)?;
        discard syntax::take(src,s,44)?;
        let usize pos=index_expr(src,s,p,depth+1)?;
        discard syntax::take(src,s,41)?;
        return load_field(p,pos,field,at);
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
        return add(p,26,t,x,0,at,0);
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
        while(i<target.count){discard add(p,18,0,target.start+i,args[i],at,0)?;i+=1;}
        return add(p,9,target.result,f,0,at,0);
    }
    let usize id=syntax::lookup(src,s,n);
    if(id==512 || !s.locals[id].live){return .err(errors::make(3,at));}
    let usize x=s.locals[id].reg;
    if(p.code[x].tag==8){return member(src,s,p,x);}
    let bool sequence=scalar::view(p.code[x].tag);
    if(p.code[x].tag!=7 && !sequence){return .ok(x);}
    if(s.token.kind==46){
        discard syntax::take(src,s,46)?;
        if(!syntax::word(src,s,b"len")){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        return add(p,if(sequence){46}else{30},12,x,0,at,0);
    }
    discard syntax::take(src,s,91)?;
    let usize i=expression(src,s,p,12,1,depth+1)?;
    if(p.code[i].tag!=12){return .err(errors::make(3,at));}
    discard syntax::take(src,s,93)?;
    if(sequence){
        let i64 wide=cells::pack(p.code[x].b,at)?;
        let u8 t=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,at));}};
        return add(p,43,t,x,i,at,0);
    }
    return add(p,31,10,i,0,at,0);
}
fn Result<usize,errors::Error> expression(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,u8 hint,u8 min,usize depth){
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
            x=add(p,op,if(ir::comparison(op)){2}else{t},x,y,at,0)?;
        }
    }
    return .ok(x);
}

fn Result<usize,errors::Error> store(ref mut ir::Workspace p,usize dst,usize value,usize at){
    if(p.code[dst].tag!=p.code[value].tag){return .err(errors::make(3,at));}
    return add(p,18,0,dst,value,at,0);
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
        let usize i=expression(src,s,p,12,1,0)?;
        if(p.code[i].tag!=12){return .err(errors::make(3,n.start));}
        discard syntax::take(src,s,93)?;
        discard syntax::take(src,s,61)?;
        let usize value=expression(src,s,p,t,1,0)?;
        if(p.code[value].tag!=t){return .err(errors::make(3,n.start));}
        let i64 source=cells::pack(value,n.start)?;
        return add(p,44,t,x,i,n.start,source);
    }
    if(s.token.kind==58){
        let usize colon=syntax::take(src,s,58)?;
        if(s.token.kind==91){return array_decl(src,s,p,n,writable);}
        var u8 t=0;
        if(s.token.kind==61){
            if(s.token.begin!=colon+1){return .err(errors::make(2,colon));}
        }else{t=syntax::declared(src,s,p)?;}
        discard syntax::take(src,s,61)?;
        if(syntax::word(src,s,b"read") && follows(src,s,91) &&
           syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
            if(writable || t!=0){return .err(errors::make(3,n.start));}
            let usize at=syntax::take(src,s,2)?;
            let usize layout=layout_arg(src,s)?;
            discard byte_input(src,s,p)?;
            discard syntax::take(src,s,44)?;
            let usize pos=index_expr(src,s,p,0)?;
            discard syntax::take(src,s,41)?;
            let usize reg=record(p,s,layout,pos,at)?;
            return syntax::bind(src,s,n,reg,false);
        }
        let usize value=expression(src,s,p,t,1,0)?;
        if(t!=0 && t!=p.code[value].tag){return .err(errors::make(3,n.start));}
        let u8 actual=p.code[value].tag;
        let usize reg=add(p,17,actual,value,0,n.start,0)?;
        return syntax::bind(src,s,n,reg,writable);
    }
    let usize id=syntax::lookup(src,s,n);
    if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors::make(3,n.start));}
    let usize dst=s.locals[id].reg;
    let u8 t=p.code[dst].tag;
    let u8 k=s.token.kind;
    if(k!=61 && (k<136 || k>140 || t>=16 || t==2)){return .err(errors::make(2,s.token.begin));}
    let usize at=syntax::take(src,s,k)?;
    var usize value=expression(src,s,p,t,1,0)?;
    if(t!=p.code[value].tag){return .err(errors::make(3,at));}
    if(k!=61){value=add(p,k-134,t,dst,value,at,0)?;}
    return store(p,dst,value,at);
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
        cursor=add(p,1,12,0,0,at,0)?;
        head=p.count;
        let usize condition=expression(src,s,p,2,1,0)?;
        if(p.code[condition].tag!=2 || !syntax::word(src,s,b"limit")){return .err(errors::make(3,at));}
        discard syntax::take(src,s,2)?;
        let i64 limit=s.token.value;
        if(limit<1 || limit>16000000){return .err(errors::make(3,s.token.begin));}
        discard syntax::take(src,s,1)?;
        kind=4;bound=limit;
        branch=add(p,20,0,condition,0,at,0)?;
        discard add(p,32,0,cursor,0,at,limit)?;
    }else{
        let ir::Name n=syntax::name(src,s)?;
        if(!syntax::word(src,s,b"in")){return .err(errors::make(2,s.token.begin));}
        discard syntax::take(src,s,2)?;
        var bool bytes=false;
        if(s.token.kind==2){
            let usize id=syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end});
            bytes=id<512 && s.locals[id].live && p.code[s.locals[id].reg].tag==7 && follows(src,s,123);
        }
        var usize stop=0;
        var usize layout=64;
        if(syntax::word(src,s,b"records") && follows(src,s,91) &&
           syntax::lookup(src,s,ir::Name{.start=s.token.begin,.end=s.token.end})==512){
            discard syntax::take(src,s,2)?;
            layout=layout_arg(src,s)?;
            stride=cells::pack(s.layouts[layout].width,at)?;
            discard byte_input(src,s,p)?;
            if(s.token.kind==91){
                discard syntax::take(src,s,91)?;
                let usize lo=index_expr(src,s,p,0)?;
                cursor=add(p,17,12,lo,0,at,0)?;
                let usize dot=syntax::take(src,s,46)?;
                if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
                discard syntax::take(src,s,46)?;
                let usize hi=index_expr(src,s,p,0)?;
                stop=add(p,17,12,hi,0,at,0)?;
                discard syntax::take(src,s,93)?;
            }else{
                cursor=add(p,1,12,0,0,at,0)?;
                stop=add(p,30,12,0,0,at,0)?;
            }
            discard syntax::take(src,s,41)?;
            discard add(p,56,0,cursor,stop,at,stride)?;
        }else if(bytes){
            discard syntax::take(src,s,2)?;
            cursor=add(p,1,12,0,0,at,0)?;
            stop=add(p,30,12,0,0,at,0)?;
        }else{
            let usize start=expression(src,s,p,12,1,0)?;
            if(p.code[start].tag!=12){return .err(errors::make(3,at));}
            cursor=add(p,17,12,start,0,at,0)?;
            let usize dot=syntax::take(src,s,46)?;
            if(s.token.begin!=dot+1){return .err(errors::make(2,dot));}
            discard syntax::take(src,s,46)?;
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
        discard syntax::bind(src,s,n,item,false)?;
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

fn Result<bool,errors::Error> match_block(ref u8[] src,ref mut syntax::Parser s,ref mut ir::Workspace p,usize depth){
    let usize at=syntax::take(src,s,2)?;
    let usize x=expression(src,s,p,0,1,0)?;
    let u8 t=p.code[x].tag;
    if(t<16){return .err(errors::make(3,at));}
    let u8 bad=p.failure[t as usize];
    let u8 good=p.success[t as usize];
    discard syntax::take(src,s,123)?;
    let usize test=add(p,36,2,x,0,at,0)?;
    let usize jump=add(p,20,0,test,0,at,0)?;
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
            let usize value=add(p,37,tag,x,0,n.start,0)?;
            discard syntax::bind(src,s,n,value,false)?;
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
            let usize x=expression(src,s,p,t,1,0)?;
            if(p.code[x].tag!=t){return .err(errors::make(3,at));}
            discard add(p,8,t,x,0,at,0)?;
            terminal=true;
        }else if(syntax::word(src,s,b"fail")){
            discard syntax::take(src,s,2)?;
            if(s.newline){return .err(errors::make(2,at));}
            let ir::Name reason=syntax::name(src,s)?;
            discard add(p,33,0,reason.start,reason.end,at,0)?;
            terminal=true;
        }else if(syntax::word(src,s,b"match")){
            terminal=match_block(src,s,p,depth)?;
        }else if(syntax::word(src,s,b"if")){
            discard syntax::take(src,s,2)?;
            let usize condition=expression(src,s,p,2,1,0)?;
            if(p.code[condition].tag!=2){return .err(errors::make(3,at));}
            let usize jump=add(p,20,0,condition,0,at,0)?;
            let bool yes=block(src,s,p,depth+1)?;
            if(syntax::word(src,s,b"else")){
                discard syntax::take(src,s,2)?;
                let usize done=add(p,19,0,0,0,at,0)?;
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
    while(syntax::word(src,ref s,b"layout")){discard layout_decl(src,ref mut s)?;}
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
            let usize reg=add(p,0,t,arg.start,info,arg.start,0)?;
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
    // Keep both PCs valid as independent jump targets. Fused pairs run
    // only when both original debits fit before the next polling point.
    var usize ip=0;
    while(ip+1<p.count){
        let ir::Inst first=p.code[ip];
        let ir::Inst next=p.code[ip+1];
        if(next.a==ip){
            if(ir::comparison(first.op) && (next.op==20 || next.op==21)){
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
pub fn usize[5] compile(ref mut ir::Workspace p,ptr u8 data,usize length){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(parse(src,p)){
        case .ok(_):{ir::event(0,0,0,0,0)}
        case .err(e):{ir::event(0,0,e.offset,e.kind as usize,0)}
    };
}
