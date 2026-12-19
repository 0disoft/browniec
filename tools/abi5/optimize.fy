module optimize;

import ir as ir;

pub fn usize pairs(ref mut ir::Workspace p){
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
    return p.count;
}
