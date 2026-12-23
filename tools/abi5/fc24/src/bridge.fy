use registers as registers

use ir as ir

// Private transfer contract. The host sees counts and source ranges,
// never compiler workspace field numbers or unchecked public bytecode.
export describe(p: view ir.Workspace,header: edit []usize,digest: edit []u8) -> usize{
    entry: ir.Function=p.fnlist[p.entry]
    header[0]=p.count
    header[1]=p.functions
    header[2]=entry.count
    header[3]=entry.result as usize
    header[4]=entry.name.start
    header[5]=entry.name.end
    var i: usize=0
    for(i<entry.count){
        param: ir.Inst=p.code[entry.start+i]
        header[6+3*i]=param.tag as usize
        header[7+3*i]=param.a
        header[8+3*i]=param.b
        i+=1
    }
    i=0
    for(i<64){digest[i]=p.digest[i]
i+=1}
    var slots: usize=0
    i=0
    for(i<p.count){
        if(ir.immediate(p.code[i],i)){slots+=1}
        i+=1
    }
    return slots
}

export freeze(p: view ir.Workspace,code: edit []ir.Encoded,constants: edit []i64,
    sites: edit []usize,functions: edit []ir.Function,sizes: edit []usize) -> bool{
    var reg: [4096]usize=[0 repeat 4096]
    sizes[0]=registers.assign(p,edit  reg[..])
    // The host copies scalar cells directly into the entry register bank.
    entry: ir.Function=p.fnlist[p.entry]
    sizes[3]=0
    if(entry.count>0){
        sizes[3]=reg[entry.start]
        var field: usize=0
        for(field<entry.count){
            if(reg[entry.start+field]!=sizes[3]+field){return false}
            field+=1
        }
    }
    if(code.len!=p.count || sites.len!=p.count || functions.len!=p.functions){return false}
    var i: usize=0
    for(i<p.functions){functions[i]=p.fnlist[i]
i+=1}
    i=0
    var slot: u32=0
    for(i<p.count){
        var ins: ir.Inst=p.code[i]
        if(ir.immediate(ins,i)){
            if(slot as usize>=constants.len){return false}
            constants[slot as usize]=p.constants[i]
            ins.slot=slot
            slot+=1
        }
        code[i]=registers.lower(view reg[..],i,ins,sizes)
        sites[i]=p.sites[i]
        i+=1
    }
    return slot as usize==constants.len
}
