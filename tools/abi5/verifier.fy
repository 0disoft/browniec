module verifier;

import ir as ir;
import scalar as scalar;
import errors as errors;
import cells as cells;

// Validate executable boundaries independently of control-flow patching.
// Registers are original instruction IDs. The only writes outside a
// function's own span are argument moves into an earlier callee.
pub fn Result<usize,errors::Error> verify(ref ir::Workspace p,usize size){
    if(p.functions==0 || p.entry+1!=p.functions || p.count>4096){
        return .err(errors::make(5,0));
    }
    var usize f=0;
    while(f<p.functions){
        let ir::Function fun=p.fnlist[f];
        let usize end=if(f+1==p.functions){p.count}else{p.fnlist[f+1].start};
        let usize start=fun.start+fun.count;
        if(start>=end || end>p.count || fun.count>8){return .err(errors::make(5,fun.name.start));}
        var usize pc=fun.start;
        while(pc<end){
            let ir::Inst ins=p.code[pc];
            let u8 op=ins.op;
            let usize a=ins.a;
            let usize b=ins.b;
            let errors::Error bad=errors::make(5,p.sites[pc]);
            if(ins.price!=ir::price_of(op) || p.sites[pc]>=size || (op==0)!=(pc<start)){return .err(bad);}
            if(op==0){
                if(f==p.entry && (a>=b || b>size || b-a>64)){return .err(bad);}
            }else if(op==1 || op==30){
                if(op==1 && !scalar::fits(p.constants[pc],ins.tag)){return .err(bad);}
            }else if(op==9){
                if(a>=f){return .err(bad);}
                let ir::Function callee=p.fnlist[a];
                if(callee.count>pc-start || callee.result!=ins.tag){return .err(bad);}
                var usize i=0;
                while(i<callee.count){
                    let ir::Inst move_arg=p.code[pc-callee.count+i];
                    if(move_arg.op!=18 || move_arg.a!=callee.start+i){return .err(bad);}
                    i+=1;
                }
            }else if(op==19){
                if(a<pc && (b<1 || b>4 || p.constants[pc]<=0 || (b!=4 && p.code[a].op!=13))){return .err(bad);}
                // A terminal then arm can leave an unreachable jump to end.
                if(a<start || a>end || (a==end && (pc==start || (!ir::terminal(p.code[pc-1].op))))){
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
                if(op==58 || ir::reduction(op)){
                    if(f!=p.entry || fun.count!=1 || p.code[fun.start].tag!=7){return .err(bad);}
                    if(op==58){
                        if(ins.tag!=7 || b<fun.start || b>=pc || p.code[a].tag!=12 || p.code[b].tag!=12){return .err(bad);}
                    }else{
                        if(p.code[a].op!=58){return .err(bad);}
                        if(!ir::reduction_result(op,ins.tag)){return .err(bad);}
                        if(ir::mask(op)){
                            if(b<fun.start || b>=pc){return .err(bad);}
                            if((ir::span_pair(op) && p.code[b].op!=58) || (!ir::span_pair(op) && p.code[b].tag!=10)){return .err(bad);}
                        }
                        if(ir::projected(op)){
                            var usize word=b;
                            if(ir::field_search(op)){
                                word=cells::unpack(p.constants[pc],p.sites[pc])?;
                                if(b<fun.start || b>=pc || (p.code[b].tag as usize)!=ir::projection_tag(word)){return .err(bad);}
                            }
                            if(!ir::valid_projection(word)){return .err(bad);}
                            if((op==69 || op==70) && (ins.tag as usize)!=ir::projection_tag(word)){return .err(bad);}
                            if(op<=68 && (op==68)!=((word&1)!=0)){return .err(bad);}
                        }
                    }
                }else if(ir::wire_access(op)){
                    if(f!=p.entry || fun.count!=1 || p.code[fun.start].tag!=7){return .err(bad);}
                    let ir::Inst origin=p.code[a];
                    if(ir::record(op)){
                        if(origin.tag!=12 || p.constants[pc]<1 || p.constants[pc]>4096){return .err(bad);}
                        if(op==54 && (ins.tag!=8 || b>=64)){return .err(bad);}
                        if(op==56 && (ins.tag!=0 || b<start || b>=pc || p.code[b].tag!=12)){return .err(bad);}
                    }else{
                        if(!scalar::fits(0,ins.tag) || ins.tag==2 || ins.tag==12 || b>4096){return .err(bad);}
                        if(origin.op==54){
                            if(cells::pack(b+scalar::bits(ins.tag)/8,p.sites[pc])?>p.constants[a]){return .err(bad);}
                        }else if(origin.tag!=12 || b!=0){return .err(bad);}
                    }
                }else if(ir::branch(op)){
                    if(p.code[a].tag!=2 || b<start || b>=end){return .err(bad);}
                }else if(op==18 || ir::indexed(op) || ir::binary_numeric(op)){
                    if(b<fun.start || b>=pc){return .err(bad);}
                    if(!ir::indexed(op) && p.code[a].tag!=p.code[b].tag &&
                       !(op==18 && scalar::view(p.code[a].tag) && scalar::view(p.code[b].tag))){return .err(bad);}
                }else if(!ir::unary(op) && op!=8 && op!=17 && op!=26 && op!=31 && op!=32 &&
                         op!=34 && op!=35 && op!=36 && op!=37 && op!=45 && op!=46){return .err(bad);}
            }
            pc+=1;
        }
        f+=1;
    }
    return .ok(p.count);
}
