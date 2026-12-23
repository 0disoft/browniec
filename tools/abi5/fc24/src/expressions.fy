use ir as ir
use syntax as syntax
use scalar as scalar
use lexer as lex
use errors as errors
use cells as cells
use std.num as num
use emitter as emitter
use layouts as layouts

view_arg(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,param: usize) -> result[usize, errors.Error]{
    local_edit: bool=p.code[param].tag==15
    if(local_edit){
        if(!syntax.word(src,s,b"edit")){return .err(errors.make(3,s.token.begin))}
        discard try syntax.take(src,s,2)
    }
    n: ir.Name=try syntax.name(src,s)
    id: usize=syntax.lookup(src,s,n)
    if(id>=512 || !s.locals[id].live){return .err(errors.make(3,n.start))}
    x: usize=s.locals[id].reg
    if(!scalar.view(p.code[x].tag) || p.code[x].b!=p.code[param].b || (local_edit && !s.locals[id].writable)){
        return .err(errors.make(3,n.start))
    }
    var lo: usize=0
    var hi: usize=4096
    if(s.token.kind==91){
        discard try syntax.take(src,s,91)
        lo=try cells.unpack(s.token.value,n.start)
        discard try syntax.take(src,s,1)
        dot: usize=try syntax.take(src,s,46)
        if(s.token.begin!=dot+1){return .err(errors.make(2,dot))}
        discard try syntax.take(src,s,46)
        hi=try cells.unpack(s.token.value,n.start)
        discard try syntax.take(src,s,1)
        discard try syntax.take(src,s,93)
        if(lo>hi || hi>1024){return .err(errors.make(3,n.start))}
    }
    t: u8=p.code[param].tag
    return emitter.add(p,45,t,x,lo*8192+hi,n.start,0)
}

export index_expr(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,depth: usize) -> result[usize, errors.Error]{
    x: usize=try expression(src,s,p,12,1,depth)
    if(p.code[x].tag!=12){return .err(errors.make(3,s.token.begin))}
    return .ok(x)
}
// Contextual operations preserve existing functions named read or size.
export follows(src: view []u8,s: view syntax.Parser,kind: u8) -> bool{
    var token: lex.State=s.token
    token.tokens=0
    return switch(lex.next_raw(src,edit  token)){case .ok(_):{token.kind==kind}case .err(_):{false}}
}
// Contextual calls never steal an existing helper or scalar min/max.
reduction(src: view []u8,s: view syntax.Parser,p: view ir.Workspace) -> u8{
    if(!s.rule || s.token.kind!=2){return 0}
    var op: u8=0
    if(syntax.word(src,s,b"sum")){op=60}
    else if(syntax.word(src,s,b"min")){op=61}
    else if(syntax.word(src,s,b"max")){op=62}
    else if(syntax.word(src,s,b"count")){op=63}
    else if(syntax.word(src,s,b"find")){op=64}
    else if(syntax.word(src,s,b"all_equal")){op=65}
    else if(syntax.word(src,s,b"equal")){op=66}
    else{return 0}
    n: ir.Name=ir.Name{start:s.token.begin,end:s.token.end}
    if(syntax.lookup(src,s,n)!=512){return 0}
    var f: usize=0
    for(f<s.function){if(syntax.same(src,n,p.fnlist[f].name)){return 0}f+=1}
    if(!follows(src,s,40)){return 0}
    if(ir.extrema(op)){
        var t: lex.State=s.token
        var level: usize=0
        for(true){
            // Match syntax::take for each token of the lookahead.
            t.tokens=0
            discard switch(lex.next_raw(src,edit  t)){case .err(_):{return 0}case .ok(v):{v}}
            if(t.kind==0 || (t.kind==44 && level==1)){return 0}
            if(t.kind==40 || t.kind==91){level+=1}
            if(t.kind==41 || t.kind==93){
                if(level==0){return 0}
                level-=1
                if(level==0){break}
            }
        }
    }
    return op
}
span(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,depth: usize) -> result[usize, errors.Error]{
    n: ir.Name=try syntax.name(src,s)
    id: usize=syntax.lookup(src,s,n)
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){return .err(errors.make(3,n.start))}
    var lo: usize=0
    var hi: usize=0
    if(s.token.kind==91){
        discard try syntax.take(src,s,91)
        lo=try index_expr(src,s,p,depth+1)
        dot: usize=try syntax.take(src,s,46)
        if(s.token.begin!=dot+1){return .err(errors.make(2,dot))}
        discard try syntax.take(src,s,46)
        hi=try index_expr(src,s,p,depth+1)
        discard try syntax.take(src,s,93)
    }else{
        lo=try emitter.add(p,1,12,0,0,n.start,0)
        hi=try emitter.add(p,30,12,0,0,n.start,0)
    }
    return emitter.add(p,58,7,lo,hi,n.start,0)
}
reduce_expr(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,op: u8,depth: usize) -> result[usize, errors.Error]{
    at: usize=try syntax.take(src,s,2)
    discard try syntax.take(src,s,40)
    var t: u8=ir.reduction_type(op)
    if(op==60){
        t=try syntax.read_type(src,s)
        if(!ir.reduction_result(op,t)){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,44)
    }
    if(op<=64 && syntax.word(src,s,b"records") && syntax.lookup(src,s,ir.Name{start:s.token.begin,end:s.token.end})==512){
        discard try syntax.take(src,s,2)
        id: usize=try layouts.layout_arg(src,s)
        layout: syntax.Layout=s.layouts[id]
        discard try syntax.take(src,s,40)
        x: usize=try span(src,s,p,depth)
        discard try syntax.take(src,s,41)
        discard try syntax.take(src,s,46)
        key: ir.Name=try syntax.name(src,s)
        var i: usize=layout.first
        for(i<layout.end && !syntax.same(src,key,s.fields[i].name)){i+=1}
        if(i==layout.end || layout.width>64){return .err(errors.make(3,key.start))}
        field: syntax.Field=s.fields[i]
        word: usize=ir.pack_projection(layout.width,field.offset,field.tag,field.big)
        if(!ir.valid_projection(word) || (op==60 && t!=9)){return .err(errors.make(3,key.start))}
        if(op==63 || op==64){
            discard try syntax.take(src,s,44)
            needle: usize=try expression(src,s,p,field.tag,1,depth+1)
            if(p.code[needle].tag!=field.tag){return .err(errors.make(3,key.start))}
            discard try syntax.take(src,s,41)
            return emitter.add(p,if(op==63){71}else{72},12,x,needle,at,try cells.pack(word,at))
        }
        discard try syntax.take(src,s,41)
        if(op==60){return emitter.add(p,if(field.big){68}else{67},9,x,word,at,0)}
        return emitter.add(p,if(op==61){69}else{70},field.tag,x,word,at,0)
    }
    a: usize=try span(src,s,p,depth)
    var b: usize=0
    if(ir.mask(op)){
        discard try syntax.take(src,s,44)
        if(ir.span_pair(op)){b=try span(src,s,p,depth)}
        else{
            b=try expression(src,s,p,10,1,depth+1)
            if(p.code[b].tag!=10){return .err(errors.make(3,at))}
        }
    }
    discard try syntax.take(src,s,41)
    return emitter.add(p,op,t,a,b,at,0)
}
atom(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,hint: u8,depth: usize) -> result[usize, errors.Error]{
    at: usize=s.token.begin
    k: u8=s.token.kind
    if(k==40){
        discard try syntax.take(src,s,40)
        x: usize=try expression(src,s,p,hint,1,depth+1)
        discard try syntax.take(src,s,41)
        return .ok(x)
    }
    if(k==45 || k==33){
        discard try syntax.take(src,s,k)
        if(s.newline){return .err(errors.make(2,at))}
        if(k==45 && s.token.kind==1){
            t: u8=if(hint==0 || hint==2){1}else{hint}
            raw: i64=s.token.value
            if(scalar.unsigned_type(t) || (raw<0 && !s.token.min_magnitude)){return .err(errors.make(3,at))}
            n: i64=if(s.token.min_magnitude){-9223372036854775808}else{-raw}
            if(!scalar.fits(n,t)){return .err(errors.make(3,at))}
            discard try syntax.take(src,s,1)
            return emitter.add(p,1,t,0,0,at,n)
        }
        if(depth>=48){return .err(errors.make(4,at))}
        x: usize=try atom(src,s,p,hint,depth+1)
        t: u8=p.code[x].tag
        // Wrapper tags are neither unsigned nor valid arithmetic operands.
        if((k==33 && t!=2) || (k==45 && (t>=16 || t==2 || scalar.unsigned_type(t)))){
            return .err(errors.make(3,at))
        }
        return emitter.add(p,if(k==33){10}else{7},t,x,0,at,0)
    }
    if(k==1){
        n: i64=s.token.value
        t: u8=if(hint==0 || hint==2){1}else{hint}
        if(!scalar.fits(n,t) || (n<0 && !scalar.unsigned_type(t))){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,1)
        return emitter.add(p,1,t,0,0,at,n)
    }
    if(syntax.word(src,s,b"true") || syntax.word(src,s,b"false")){
        yes: bool=syntax.word(src,s,b"true")
        discard try syntax.take(src,s,2)
        return emitter.add(p,1,2,0,0,at,if(yes){1}else{0})
    }
    if(syntax.word(src,s,b"try")){
        discard try syntax.take(src,s,2)
        if(s.newline){return .err(errors.make(2,at))}
        if(depth>=48){return .err(errors.make(4,at))}
        x: usize=try atom(src,s,p,0,depth+1)
        t: u8=p.code[x].tag
        result: u8=p.fnlist[s.function].result
        if(t<16 || result<16 || p.failure[t as usize]!=p.failure[result as usize]){
            return .err(errors.make(3,at))
        }
        test: usize=try emitter.add(p,36,2,x,0,at,0)
        jump: usize=try emitter.add(p,21,0,test,0,at,0)
        discard try emitter.add(p,8,result,x,0,at,0)
        target: usize=p.count
        p.code[jump].b=target
        good: u8=p.success[t as usize]
        return emitter.add(p,37,good,x,0,at,0)
    }
    good: bool=syntax.word(src,s,b"some") || syntax.word(src,s,b"ok")
    if(good || syntax.word(src,s,b"none") || syntax.word(src,s,b"err")){
        pair: bool=syntax.word(src,s,b"ok") || syntax.word(src,s,b"err")
        if(hint<16 || pair!=(p.failure[hint as usize]!=0)){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,2)
        if(!good && !pair){return emitter.add(p,35,hint,0,0,at,0)}
        payload: u8=if(good){p.success[hint as usize]}else{p.failure[hint as usize]}
        discard try syntax.take(src,s,40)
        x: usize=try expression(src,s,p,payload,1,depth+1)
        if(p.code[x].tag!=payload){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,41)
        return emitter.add(p,if(good){34}else{35},hint,x,1,at,0)
    }
    reduce: u8=reduction(src,s,p)
    if(reduce!=0){return reduce_expr(src,s,p,reduce,depth)}
    wrap: bool=syntax.word(src,s,b"wrap")
    sat: bool=syntax.word(src,s,b"sat")
    least: bool=syntax.word(src,s,b"min")
    if(wrap || sat || least || syntax.word(src,s,b"max")){
        discard try syntax.take(src,s,2)
        if(wrap || sat){
            discard try syntax.take(src,s,46)
            if(!syntax.word(src,s,b"add")){return .err(errors.make(2,s.token.begin))}
            discard try syntax.take(src,s,2)
        }
        discard try syntax.take(src,s,40)
        x: usize=try expression(src,s,p,hint,1,depth+1)
        t: u8=p.code[x].tag
        if(t==2 || t>=13){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,44)
        y: usize=try expression(src,s,p,t,1,depth+1)
        if(p.code[y].tag!=t){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,41)
        op: u8=if(wrap){50}else if(sat){51}else if(least){52}else{53}
        return emitter.add(p,op,t,x,y,at,0)
    }
    if(syntax.word(src,s,b"size") && follows(src,s,91) &&
       syntax.lookup(src,s,ir.Name{start:at,end:s.token.end})==512){
        discard try syntax.take(src,s,2)
        id: usize=try layouts.layout_arg(src,s)
        width: i64=try cells.pack(s.layouts[id].width,at)
        return emitter.add(p,1,12,0,0,at,width)
    }
    if(syntax.word(src,s,b"read") && follows(src,s,46) &&
       syntax.lookup(src,s,ir.Name{start:at,end:s.token.end})==512){
        discard try syntax.take(src,s,2)
        discard try syntax.take(src,s,46)
        field: syntax.Field=try layouts.wire(src,s,ir.blank(),0)
        discard try layouts.byte_input(src,s,p)
        discard try syntax.take(src,s,44)
        pos: usize=try index_expr(src,s,p,depth+1)
        discard try syntax.take(src,s,41)
        return layouts.load_field(p,pos,field,at)
    }
    narrow: bool=syntax.word(src,s,b"narrow")
    if(narrow || syntax.type_id(src,s)!=0){
        if(narrow){discard try syntax.take(src,s,2)
discard try syntax.take(src,s,91)}
        t: u8=try syntax.read_type(src,s)
        if(narrow){discard try syntax.take(src,s,93)}
        discard try syntax.take(src,s,40)
        x: usize=try expression(src,s,p,0,1,depth+1)
        discard try syntax.take(src,s,41)
        from: u8=p.code[x].tag
        if(t==2 || t==7 || from>=16 || from==2 || (!narrow && !scalar.widens(from,t))){return .err(errors.make(3,at))}
        return emitter.add(p,26,t,x,0,at,0)
    }
    n: ir.Name=try syntax.name(src,s)
    if(s.token.kind==40){
        var f: usize=0
        for(f<s.function && !syntax.same(src,n,p.fnlist[f].name)){f+=1}
        if(f==s.function || syntax.lookup(src,s,n)!=512){return .err(errors.make(3,at))}
        target: ir.Function=p.fnlist[f]
        discard try syntax.take(src,s,40)
        var args: [8]usize=[0 repeat 8]
        var i: usize=0
        for(i<target.count){
            if(i!=0){discard try syntax.take(src,s,44)}
            t: u8=p.code[target.start+i].tag
            var x: usize=0
            if(scalar.view(t)){
                x=try view_arg(src,s,p,target.start+i)
                var j: usize=0
                for(j<i){
                    prior: ir.Inst=p.code[args[j]]
                    if(scalar.view(prior.tag) && prior.a==p.code[x].a && (t==15 || prior.tag==15)){
                        return .err(errors.make(3,at))
                    }
                    j+=1
                }
            }else{x=try expression(src,s,p,t,1,depth+1)}
            if(p.code[x].tag!=t){return .err(errors.make(3,at))}
            args[i]=x
i+=1
        }
        discard try syntax.take(src,s,41)
        i=0
        for(i<target.count){discard try emitter.add(p,18,0,target.start+i,args[i],at,0)
i+=1}
        return emitter.add(p,9,target.result,f,0,at,0)
    }
    id: usize=syntax.lookup(src,s,n)
    if(id==512 || !s.locals[id].live){return .err(errors.make(3,at))}
    x: usize=s.locals[id].reg
    if(p.code[x].tag==8){return layouts.member(src,s,p,x)}
    sequence: bool=scalar.view(p.code[x].tag)
    if(p.code[x].tag!=7 && !sequence){return .ok(x)}
    if(s.token.kind==46){
        discard try syntax.take(src,s,46)
        if(!syntax.word(src,s,b"len")){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,2)
        return emitter.add(p,if(sequence){46}else{30},12,x,0,at,0)
    }
    discard try syntax.take(src,s,91)
    i: usize=try expression(src,s,p,12,1,depth+1)
    if(p.code[i].tag!=12){return .err(errors.make(3,at))}
    discard try syntax.take(src,s,93)
    if(sequence){
        wide: i64=try cells.pack(p.code[x].b,at)
        t: u8=switch(num.u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors.make(3,at))}}
        return emitter.add(p,43,t,x,i,at,0)
    }
    return emitter.add(p,31,10,i,0,at,0)
}
export expression(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,hint: u8,min: u8,depth: usize) -> result[usize, errors.Error]{
    if(depth>48){return .err(errors.make(4,s.token.begin))}
    var x: usize=try atom(src,s,p,hint,depth)
    for(!s.newline){
        k: u8=s.token.kind
        op: u8=syntax.operation(k)
        level: u8=syntax.precedence(op)
        if(level<min){break}
        at: usize=try syntax.take(src,s,k)
        if(s.newline){return .err(errors.make(2,at))}
        t: u8=p.code[x].tag
        if(t>=16){return .err(errors.make(3,at))}
        if(ir.branch(op)){
            if(t!=2){return .err(errors.make(3,at))}
            tmp: usize=try emitter.add(p,17,2,x,0,at,0)
            jump: usize=try emitter.add(p,op,0,tmp,0,at,0)
            y: usize=try expression(src,s,p,2,level+1,depth+1)
            if(p.code[y].tag!=2){return .err(errors.make(3,at))}
            discard try emitter.add(p,18,0,tmp,y,at,0)
            target: usize=p.count
p.code[jump].b=target
            x=tmp
        }else{
            y: usize=try expression(src,s,p,t,level+1,depth+1)
            if(p.code[y].tag!=t || (t==2 && op!=11 && op!=12)){return .err(errors.make(3,at))}
            x=try emitter.add(p,op,if(ir.comparison(op)){2}else{t},x,y,at,0)
        }
    }
    return .ok(x)
}
