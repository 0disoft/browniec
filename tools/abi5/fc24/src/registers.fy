use ir as ir
use scalar as scalar
use cells as cells

// Every register operand names an earlier instruction. Argument moves
// into an earlier helper do not extend the lifetime of its parameters.
reads_a(x: ir.Inst) -> bool{
    op: u8=x.op
    return op!=0 && op!=1 && op!=9 && op!=19 && op!=30 && op!=33 && op!=42 && !(op==35 && x.b==0)
}
reads_b(op: u8) -> bool{
    return ir.binary_numeric(op) || op==18 || ir.indexed(op) || op==56 || op==58 || ir.mask(op) || ir.field_search(op)
}
lifetimes(p: view ir.Workspace,start: usize,end: usize,params: usize,last: edit []usize){
    var i: usize=start
    for(i<end){
        x: ir.Inst=p.code[i]
        last[i]=if(i<start+params){start+params-1}else{i}
        if(reads_a(x) && x.a>=start){last[x.a]=i}
        if(reads_b(x.op)){last[x.b]=i}
        if(x.op==44){
            src: usize=switch(cells.unpack(p.constants[i],0)){case .ok(v):{v}case .err(_):{4096}}
            if(src<i){last[src]=i}
        }
        i+=1
    }
    // Values defined before a loop and used inside must survive the
    // entire loop, including nested back edges and counter updates.
    i=start
    for(i<end){
        x: ir.Inst=p.code[i]
        if(x.op==19 && x.a<i){
            var j: usize=start
            for(j<x.a){
                if(last[j]>=x.a && last[j]<i){last[j]=i}
                j+=1
            }
        }
        i+=1
    }
}

// Linear scan with a list of slots expiring at each PC. Function banks
// never overlap. Array cells occupy a separate, contiguous pinned tail.
export assign(p: view ir.Workspace,reg: edit []usize) -> usize{
    var last: [4096]usize=[0 repeat 4096]
    var expires: [4096]usize=[4096 repeat 4096]
    var next: [4096]usize=[4096 repeat 4096]
    var slots: usize=0
    var f: usize=0
    for(f<p.functions){
        fun: ir.Function=p.fnlist[f]
        end: usize=if(f+1==p.functions){p.count}else{p.fnlist[f+1].start}
        lifetimes(p,fun.start,end,fun.count,edit  last[..])
        var free: usize=4096
        var pc: usize=fun.start
        for(pc<end){
            if(pc>fun.start){
                var head: usize=expires[pc-1]
                for(head!=4096){
                    after: usize=next[head]
                    next[head]=free
free=head
head=after
                }
            }
            var id: usize=free
            if(free==4096){id=slots
slots+=1}
            else{free=next[free]}
            reg[pc]=id
            next[id]=expires[last[pc]]
            expires[last[pc]]=id
            if(p.code[pc].op==42){pc+=p.code[pc].a}
            pc+=1
        }
        f+=1
    }
    var pc: usize=0
    for(pc<p.count){
        if(p.code[pc].op==42){
            end: usize=pc+p.code[pc].a
            for(pc<end){pc+=1
reg[pc]=slots
slots+=1}
        }
        pc+=1
    }
    return slots
}

export lower(reg: view []usize,pc: usize,x: ir.Inst,sizes: edit []usize) -> ir.Encoded{
    dst: usize=reg[pc]
    if((scalar.view(x.tag) || x.op==58) && sizes[1]<=dst){sizes[1]=dst+1}
    if(x.tag>=16 && sizes[2]<=dst){sizes[2]=dst+1}
    a: usize=if(reads_a(x)){reg[x.a]}else{x.a}
    b: usize=if(reads_b(x.op)){reg[x.b]}else if(ir.unary(x.op)){a}else{x.b}
    return ir.encode(x,dst,a,b)
}
