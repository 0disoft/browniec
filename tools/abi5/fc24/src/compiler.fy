use ir as ir
use syntax as syntax
use verifier as verifier
use scalar as scalar
use errors as errors
use cells as cells
use std.text as text
use std.num as num
use catalog_digest as sha
use emitter as emitter
use layouts as layouts
use expressions as expressions
use optimize as optimize

array_decl(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,n: ir.Name,writable: bool) -> result[usize, errors.Error]{
    discard try syntax.take(src,s,91)
    count: usize=switch(cells.unpack(s.token.value,n.start)){case .ok(v):{v}case .err(e):{return .err(e)}}
    if(count==0 || count>1024){return .err(errors.make(4,n.start))}
    discard try syntax.take(src,s,1)
    discard try syntax.take(src,s,93)
    t: u8=try syntax.read_type(src,s)
    if(t==7){return .err(errors.make(3,n.start))}
    discard try syntax.take(src,s,61)
    discard try syntax.take(src,s,91)
    // Reserve one contiguous run of register cells. Each explicit store
    // charges Fuel and initializes a cell before the name becomes visible.
    base: usize=try emitter.add(p,42,13,count,t as usize,n.start,0)
    var i: usize=0
    for(i<count){discard try emitter.add(p,1,t,0,0,n.start,0)
i+=1}
    i=0
    for(i<count){
        if(i!=0){discard try syntax.take(src,s,44)}
        item: usize=try expressions.expression(src,s,p,t,1,0)
        discard try emitter.store(p,base+1+i,item,n.start)
        i+=1
    }
    discard try syntax.take(src,s,93)
    return syntax.bind(src,s,n,base,writable)
}
local(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace) -> result[usize, errors.Error]{
    writable: bool=syntax.word(src,s,b"var")
    if(writable){discard try syntax.take(src,s,2)}
    n: ir.Name=try syntax.name(src,s)
    if(s.token.kind==91){
        id: usize=syntax.lookup(src,s,n)
        if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors.make(3,n.start))}
        x: usize=s.locals[id].reg
        if(!scalar.view(p.code[x].tag)){return .err(errors.make(3,n.start))}
        wide: i64=try cells.pack(p.code[x].b,n.start)
        t: u8=switch(num.u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors.make(3,n.start))}}
        discard try syntax.take(src,s,91)
        i: usize=try expressions.expression(src,s,p,12,1,0)
        if(p.code[i].tag!=12){return .err(errors.make(3,n.start))}
        discard try syntax.take(src,s,93)
        discard try syntax.take(src,s,61)
        value: usize=try expressions.expression(src,s,p,t,1,0)
        if(p.code[value].tag!=t){return .err(errors.make(3,n.start))}
        source: i64=try cells.pack(value,n.start)
        return emitter.add(p,44,t,x,i,n.start,source)
    }
    if(s.token.kind==58){
        colon: usize=try syntax.take(src,s,58)
        if(s.token.kind==91){return array_decl(src,s,p,n,writable)}
        var t: u8=0
        if(s.token.kind==61){
            if(s.token.begin!=colon+1){return .err(errors.make(2,colon))}
        }else{t=try syntax.declared(src,s,p)}
        discard try syntax.take(src,s,61)
        if(syntax.word(src,s,b"read") && expressions.follows(src,s,91) &&
           syntax.lookup(src,s,ir.Name{start:s.token.begin,end:s.token.end})==512){
            if(writable || t!=0){return .err(errors.make(3,n.start))}
            at: usize=try syntax.take(src,s,2)
            layout: usize=try layouts.layout_arg(src,s)
            discard try layouts.byte_input(src,s,p)
            discard try syntax.take(src,s,44)
            pos: usize=try expressions.index_expr(src,s,p,0)
            discard try syntax.take(src,s,41)
            reg: usize=try layouts.record(p,s,layout,pos,at)
            return syntax.bind(src,s,n,reg,false)
        }
        value: usize=try expressions.expression(src,s,p,t,1,0)
        if(t!=0 && t!=p.code[value].tag){return .err(errors.make(3,n.start))}
        actual: u8=p.code[value].tag
        reg: usize=try emitter.add(p,17,actual,value,0,n.start,0)
        return syntax.bind(src,s,n,reg,writable)
    }
    id: usize=syntax.lookup(src,s,n)
    if(writable || id==512 || !s.locals[id].live || !s.locals[id].writable){return .err(errors.make(3,n.start))}
    dst: usize=s.locals[id].reg
    t: u8=p.code[dst].tag
    k: u8=s.token.kind
    if(k!=61 && (k<136 || k>140 || t>=16 || t==2)){return .err(errors.make(2,s.token.begin))}
    at: usize=try syntax.take(src,s,k)
    var value: usize=try expressions.expression(src,s,p,t,1,0)
    if(t!=p.code[value].tag){return .err(errors.make(3,at))}
    if(k!=61){value=try emitter.add(p,k-134,t,dst,value,at,0)}
    return emitter.store(p,dst,value,at)
}

loop_body(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,depth: usize) -> result[usize, errors.Error]{
    bounded: bool=syntax.word(src,s,b"while")
    at: usize=try syntax.take(src,s,2)
    s.line_bound=true
    scope: usize=s.count
    var cursor: usize=0
    var head: usize=0
    var branch: usize=0
    // Backedge metadata: range, slice, record or bounded while.
    var kind: usize=1
    var bound: i64=1
    var stride: i64=1
    if(bounded){
        cursor=try emitter.add(p,1,12,0,0,at,0)
        head=p.count
        condition: usize=try expressions.expression(src,s,p,2,1,0)
        if(p.code[condition].tag!=2 || !syntax.word(src,s,b"limit")){return .err(errors.make(3,at))}
        discard try syntax.take(src,s,2)
        limit: i64=s.token.value
        if(limit<1 || limit>ir.loop_max()){return .err(errors.make(3,s.token.begin))}
        discard try syntax.take(src,s,1)
        kind=4
bound=limit
        branch=try emitter.add(p,20,0,condition,0,at,0)
        discard try emitter.add(p,32,0,cursor,0,at,limit)
    }else{
        n: ir.Name=try syntax.name(src,s)
        if(!syntax.word(src,s,b"in")){return .err(errors.make(2,s.token.begin))}
        discard try syntax.take(src,s,2)
        var bytes: bool=false
        if(s.token.kind==2){
            id: usize=syntax.lookup(src,s,ir.Name{start:s.token.begin,end:s.token.end})
            bytes=id<512 && s.locals[id].live && p.code[s.locals[id].reg].tag==7 && expressions.follows(src,s,123)
        }
        var stop: usize=0
        var layout: usize=64
        if(syntax.word(src,s,b"records") && expressions.follows(src,s,91) &&
           syntax.lookup(src,s,ir.Name{start:s.token.begin,end:s.token.end})==512){
            discard try syntax.take(src,s,2)
            layout=try layouts.layout_arg(src,s)
            stride=try cells.pack(s.layouts[layout].width,at)
            discard try layouts.byte_input(src,s,p)
            if(s.token.kind==91){
                discard try syntax.take(src,s,91)
                lo: usize=try expressions.index_expr(src,s,p,0)
                cursor=try emitter.add(p,17,12,lo,0,at,0)
                dot: usize=try syntax.take(src,s,46)
                if(s.token.begin!=dot+1){return .err(errors.make(2,dot))}
                discard try syntax.take(src,s,46)
                hi: usize=try expressions.index_expr(src,s,p,0)
                stop=try emitter.add(p,17,12,hi,0,at,0)
                discard try syntax.take(src,s,93)
            }else{
                cursor=try emitter.add(p,1,12,0,0,at,0)
                stop=try emitter.add(p,30,12,0,0,at,0)
            }
            discard try syntax.take(src,s,41)
            discard try emitter.add(p,56,0,cursor,stop,at,stride)
        }else if(bytes){
            discard try syntax.take(src,s,2)
            cursor=try emitter.add(p,1,12,0,0,at,0)
            stop=try emitter.add(p,30,12,0,0,at,0)
        }else{
            start: usize=try expressions.expression(src,s,p,12,1,0)
            if(p.code[start].tag!=12){return .err(errors.make(3,at))}
            cursor=try emitter.add(p,17,12,start,0,at,0)
            dot: usize=try syntax.take(src,s,46)
            if(s.token.begin!=dot+1){return .err(errors.make(2,dot))}
            discard try syntax.take(src,s,46)
            end: usize=try expressions.expression(src,s,p,12,1,0)
            if(p.code[end].tag!=12){return .err(errors.make(3,at))}
            stop=try emitter.add(p,17,12,end,0,at,0)
        }
        head=p.count
        condition: usize=try emitter.add(p,13,2,cursor,stop,at,0)
        branch=try emitter.add(p,20,0,condition,0,at,0)
        var item: usize=cursor
        if(layout!=64){kind=3
bound=stride}
        if(bytes){kind=2}
        if(layout!=64){item=try layouts.record(p,s,layout,cursor,at)}
        if(bytes){item=try emitter.add(p,31,10,cursor,0,at,0)}
        discard try syntax.bind(src,s,n,item,false)
    }
    s.line_bound=false
    discard try block(src,s,p,depth+1)
    step: usize=try emitter.add(p,1,12,0,0,at,stride)
    increment: usize=try emitter.add(p,2,12,cursor,step,at,0)
    discard try emitter.store(p,cursor,increment,at)
    discard try emitter.add(p,19,0,head,kind,at,bound)
    after: usize=p.count
p.code[branch].b=after
    if(s.count>scope){s.locals[scope].live=false}
    return .ok(head)
}

match_block(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,depth: usize) -> result[bool, errors.Error]{
    at: usize=try syntax.take(src,s,2)
    s.line_bound=true
    x: usize=try expressions.expression(src,s,p,0,1,0)
    t: u8=p.code[x].tag
    if(t<16){return .err(errors.make(3,at))}
    bad: u8=p.failure[t as usize]
    good: u8=p.success[t as usize]
    s.line_bound=false
    discard try syntax.take(src,s,123)
    test: usize=try emitter.add(p,36,2,x,0,at,0)
    jump: usize=try emitter.add(p,20,0,test,0,at,0)
    var arm: usize=0
    var done: usize=0
    var terminal: bool=true
    for(arm<2){
        valid: bool=if(arm==0){if(bad==0){syntax.word(src,s,b"some")}else{syntax.word(src,s,b"ok")}}
                        else if(bad==0){syntax.word(src,s,b"none")}else{syntax.word(src,s,b"err")}
        if(!valid){return .err(errors.make(2,s.token.begin))}
        discard try syntax.take(src,s,2)
        scope: usize=s.count
        tag: u8=if(arm==0){good}else{bad}
        if(tag!=0){
            discard try syntax.take(src,s,40)
            n: ir.Name=try syntax.name(src,s)
            discard try syntax.take(src,s,41)
            value: usize=try emitter.add(p,37,tag,x,0,n.start,0)
            discard try syntax.bind(src,s,n,value,false)
        }
        exits: bool=try block(src,s,p,depth+1)
        if(!exits){terminal=false}
        if(tag!=0){s.locals[scope].live=false}
        if(arm==0){
            done=try emitter.add(p,19,0,0,0,at,0)
            target: usize=p.count
p.code[jump].b=target
        }
        arm+=1
    }
    discard try syntax.take(src,s,125)
    after: usize=p.count
p.code[done].a=after
    return .ok(terminal)
}

block(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,depth: usize) -> result[bool, errors.Error]{
    if(depth>32){return .err(errors.make(4,s.token.begin))}
    discard try syntax.take(src,s,123)
    scope: usize=s.count
    var terminal: bool=false
    for(s.token.kind!=125){
        at: usize=s.token.begin
        if(terminal || s.token.kind!=2){return .err(errors.make(2,at))}
        if(syntax.word(src,s,b"return")){
            discard try syntax.take(src,s,2)
            if(s.newline){return .err(errors.make(2,at))}
            t: u8=p.fnlist[s.function].result
            s.line_bound=true
            x: usize=try expressions.expression(src,s,p,t,1,0)
            s.line_bound=false
            if(p.code[x].tag!=t){return .err(errors.make(3,at))}
            discard try emitter.add(p,8,t,x,0,at,0)
            terminal=true
        }else if(syntax.word(src,s,b"fail")){
            discard try syntax.take(src,s,2)
            if(s.newline){return .err(errors.make(2,at))}
            reason: ir.Name=try syntax.name(src,s)
            discard try emitter.add(p,33,0,reason.start,reason.end,at,0)
            terminal=true
        }else if(syntax.word(src,s,b"match")){
            terminal=try match_block(src,s,p,depth)
        }else if(syntax.word(src,s,b"if")){
            discard try syntax.take(src,s,2)
            s.line_bound=true
            condition: usize=try expressions.expression(src,s,p,2,1,0)
            s.line_bound=false
            if(p.code[condition].tag!=2){return .err(errors.make(3,at))}
            jump: usize=try emitter.add(p,20,0,condition,0,at,0)
            yes: bool=try block(src,s,p,depth+1)
            if(syntax.word(src,s,b"else")){
                discard try syntax.take(src,s,2)
                done: usize=try emitter.add(p,19,0,0,0,at,0)
                target: usize=p.count
p.code[jump].b=target
                no: bool=try block(src,s,p,depth+1)
                exit_pc: usize=p.count
p.code[done].a=exit_pc
                terminal=yes && no
            }else{target: usize=p.count
p.code[jump].b=target}
        }else if(syntax.word(src,s,b"for") || syntax.word(src,s,b"while")){
            discard try loop_body(src,s,p,depth)
        }else{
            // The first token starts a new statement. A later ungrouped
            // newline may be observed as lookahead but never consumed.
            s.newline=false
            s.line_bound=true
            discard try local(src,s,p)
            s.line_bound=false
        }
        if(s.token.kind!=125 && !s.newline){return .err(errors.make(2,s.token.begin))}
    }
    discard try syntax.take(src,s,125)
    var i: usize=scope
    for(i<s.count){s.locals[i].live=false
i+=1}
    return .ok(terminal)
}

parse(src: view []u8,p: edit ir.Workspace) -> result[usize, errors.Error]{
    valid: view str=switch(text.validate_utf8_detailed(src)){
        case .ok(v):{v}
        case .err(e):{return .err(errors.make(1,e.valid_prefix_len))}
    }
    var s: syntax.Parser=layouts.parser()
    discard try layouts.prefix(src,edit  s)
    for(s.token.kind!=0){
        f: usize=p.functions
        if(f>=128 || p.entry!=128){return .err(errors.make(4,s.token.begin))}
        s.function=f
        s.count=0
        s.rule=syntax.word(src,view s,b"rule")
        if(!s.rule && !syntax.word(src,view s,b"fn")){return .err(errors.make(2,s.token.begin))}
        discard try syntax.take(src,edit  s,2)
        n: ir.Name=try syntax.name(src,edit  s)
        var i: usize=0
        for(i<f){if(syntax.same(src,n,p.fnlist[i].name)){return .err(errors.make(3,n.start))}i+=1}
        if(s.rule){p.entry=f}
        start: usize=p.count
        discard try syntax.take(src,edit  s,40)
        var bytes: bool=false
        for(s.token.kind!=41){
            if(s.count>=8 || bytes){return .err(errors.make(4,s.token.begin))}
            if(s.count!=0){discard try syntax.take(src,edit  s,44)}
            arg: ir.Name=try syntax.name(src,edit  s)
            discard try syntax.take(src,edit  s,58)
            var t: u8=0
            var info: usize=arg.end
            if(syntax.word(src,view s,b"slice") || syntax.word(src,view s,b"edit")){
                if(s.rule){return .err(errors.make(3,arg.start))}
                t=if(syntax.word(src,view s,b"edit")){15}else{14}
                discard try syntax.take(src,edit  s,2)
                discard try syntax.take(src,edit  s,91)
                element: u8=try syntax.read_type(src,edit  s)
                if(element==7){return .err(errors.make(3,arg.start))}
                info=element as usize
                discard try syntax.take(src,edit  s,93)
            }else{t=try syntax.declared(src,edit  s,p)}
            if(s.rule && t>=16){return .err(errors.make(3,n.start))}
            bytes=t==7
            if(bytes && (!s.rule || s.count!=0)){return .err(errors.make(3,arg.start))}
            reg: usize=try emitter.add(p,0,t,arg.start,info,arg.start,0)
            discard try syntax.bind(src,edit  s,arg,reg,t==15)
        }
        discard try syntax.take(src,edit  s,41)
        discard try syntax.take(src,edit  s,58)
        t: u8=try syntax.declared(src,edit  s,p)
        if(s.rule && t>=16){return .err(errors.make(3,n.start))}
        if(t==7){return .err(errors.make(3,n.start))}
        p.fnlist[f]=ir.Function{name:n,start:start,count:s.count,result:t}
        p.functions+=1
        if(!try block(src,edit  s,p,0)){return .err(errors.make(3,n.start))}
        if(s.token.kind!=0 && !s.newline){return .err(errors.make(2,s.token.begin))}
    }
    if(p.entry==128){return .err(errors.make(2,src.len))}
    discard try verifier.verify(p,src.len)
    discard optimize.pairs(p)
    hash: [64]u8=switch(sha.digest(src)){case .ok(v):{sha.hexadecimal(v)}case .err(_):{return .err(errors.make(4,0))}}
    prefix: view []u8=b"brownie.program/4|rule/3|pure|fuel/4|"
    var framed: [128]u8=[0 repeat 128]
    var k: usize=0
    for(k<prefix.len){framed[k]=prefix[k]
k+=1}
    for(k<prefix.len+64){framed[k]=hash[k-prefix.len]
k+=1}
    p.digest=switch(sha.digest(view framed[..k])){case .ok(v):{sha.hexadecimal(v)}case .err(_):{return .err(errors.make(4,0))}}
    return .ok(p.count)
}
export compile(p: edit ir.Workspace,data: *const u8,length: usize) -> [6]u32{
    src: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    return switch(parse(src,p)){
        case .ok(_):{ir.event(0,0,0,0,0)}
        case .err(e):{ir.event(0,0,e.offset,e.kind as usize,0)}
    }
}
