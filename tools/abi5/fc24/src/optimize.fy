use ir as ir

export pairs(p: edit ir.Workspace) -> usize{
    // Keep both PCs valid as independent jump targets. Fused pairs run
    // only when both original debits fit before the next polling point.
    var ip: usize=0
    for(ip+1<p.count){
        first: ir.Inst=p.code[ip]
        next: ir.Inst=p.code[ip+1]
        if(next.a==ip){
            if(ir.comparison(first.op) && ir.branch(next.op)){
                p.code[ip].pair=next.op
            }
            if(first.op==17 && first.tag<13 && next.op==8){
                p.code[ip].pair=8
            }
        }
        ip+=1
    }
    return p.count
}
