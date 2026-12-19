module emitter;

import ir as ir;
import errors as errors;

pub fn Result<usize,errors::Error> add(ref mut ir::Workspace p,u8 op,u8 tag,usize a,usize b,usize at,i64 value){
    let usize pc=p.count;
    if(pc>=4096){return .err(errors::make(4,at));}
    p.code[pc]=ir::Inst{.op=op,.tag=tag,.price=ir::price_of(op),.pair=0,.slot=0,.a=a,.b=b};
    p.sites[pc]=at;
    p.constants[pc]=value;
    p.count+=1;
    return .ok(pc);
}
pub fn Result<usize,errors::Error> store(ref mut ir::Workspace p,usize dst,usize value,usize at){
    if(p.code[dst].tag!=p.code[value].tag){return .err(errors::make(3,at));}
    return add(p,18,0,dst,value,at,0);
}
