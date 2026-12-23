use ir as ir
use errors as errors

export add(p: edit ir.Workspace,op: u8,tag: u8,a: usize,b: usize,at: usize,value: i64) -> result[usize, errors.Error]{
    pc: usize=p.count
    if(pc>=4096){return .err(errors.make(4,at))}
    p.code[pc]=ir.Inst{op:op,tag:tag,price:ir.price_of(op),pair:0,slot:0,a:a,b:b}
    p.sites[pc]=at
    p.constants[pc]=value
    p.count+=1
    return .ok(pc)
}
export store(p: edit ir.Workspace,dst: usize,value: usize,at: usize) -> result[usize, errors.Error]{
    if(p.code[dst].tag!=p.code[value].tag){return .err(errors.make(3,at))}
    return add(p,18,0,dst,value,at,0)
}
