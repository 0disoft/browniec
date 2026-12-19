module registers;

import ir as ir;
import scalar as scalar;
import cells as cells;

// Every register operand names an earlier instruction. Argument moves
// into an earlier helper do not extend the lifetime of its parameters.
fn bool reads_a(ir::Inst x){
    let u8 op=x.op;
    return op!=0 && op!=1 && op!=9 && op!=19 && op!=30 && op!=33 && op!=42 && !(op==35 && x.b==0);
}
fn bool reads_b(u8 op){
    return ir::binary_numeric(op) || op==18 || ir::indexed(op) || op==56 || op==58 || ir::mask(op) || ir::field_search(op);
}
fn void lifetimes(ref ir::Workspace p,usize start,usize end,usize params,ref mut usize[] last){
    var usize i=start;
    while(i<end){
        let ir::Inst x=p.code[i];
        last[i]=if(i<start+params){start+params-1}else{i};
        if(reads_a(x) && x.a>=start){last[x.a]=i;}
        if(reads_b(x.op)){last[x.b]=i;}
        if(x.op==44){
            let usize src=switch(cells::unpack(p.constants[i],0)){case .ok(v):{v}case .err(_):{4096}};
            if(src<i){last[src]=i;}
        }
        i+=1;
    }
    // Values defined before a loop and used inside must survive the
    // entire loop, including nested back edges and counter updates.
    i=start;
    while(i<end){
        let ir::Inst x=p.code[i];
        if(x.op==19 && x.a<i){
            var usize j=start;
            while(j<x.a){
                if(last[j]>=x.a && last[j]<i){last[j]=i;}
                j+=1;
            }
        }
        i+=1;
    }
}

// Linear scan with a list of slots expiring at each PC. Function banks
// never overlap. Array cells occupy a separate, contiguous pinned tail.
pub fn usize assign(ref ir::Workspace p,ref mut usize[] reg){
    var usize[4096] last=[0;4096];
    var usize[4096] expires=[4096;4096];
    var usize[4096] next=[4096;4096];
    var usize slots=0;
    var usize f=0;
    while(f<p.functions){
        let ir::Function fun=p.fnlist[f];
        let usize end=if(f+1==p.functions){p.count}else{p.fnlist[f+1].start};
        lifetimes(p,fun.start,end,fun.count,ref mut last[..]);
        var usize free=4096;
        var usize pc=fun.start;
        while(pc<end){
            if(pc>fun.start){
                var usize head=expires[pc-1];
                while(head!=4096){
                    let usize after=next[head];
                    next[head]=free;free=head;head=after;
                }
            }
            var usize id=free;
            if(free==4096){id=slots;slots+=1;}
            else{free=next[free];}
            reg[pc]=id;
            next[id]=expires[last[pc]];
            expires[last[pc]]=id;
            if(p.code[pc].op==42){pc+=p.code[pc].a;}
            pc+=1;
        }
        f+=1;
    }
    var usize pc=0;
    while(pc<p.count){
        if(p.code[pc].op==42){
            let usize end=pc+p.code[pc].a;
            while(pc<end){pc+=1;reg[pc]=slots;slots+=1;}
        }
        pc+=1;
    }
    return slots;
}

// High halves retain the original operands for proof. The low halves
// contain the dispatch operands and destination, within 4096 PCs,
// 65536 source bytes and the 24-bit packed view bounds.
pub fn ir::Inst lower(ref ir::Workspace p,ref usize[] reg,usize pc,ir::Inst x,ref mut usize[] sizes){
    let usize dst=reg[pc];
    if((scalar::view(x.tag) || x.op==58) && sizes[1]<=dst){sizes[1]=dst+1;}
    if(x.tag>=16 && sizes[2]<=dst){sizes[2]=dst+1;}
    let usize a=if(reads_a(x)){reg[x.a]}else{x.a};
    let usize b=if(reads_b(x.op)){reg[x.b]}else if(ir::unary(x.op)){a}else{x.b};
    var ir::Inst y=x;
    y.a=(x.a<<32)|(dst<<20)|a;
    y.b=(x.b<<32)|b;
    return y;
}
