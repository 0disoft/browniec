module bridge;

import registers as registers;

import ir as ir;

// Private transfer contract. The host sees counts and source ranges,
// never compiler workspace field numbers or unchecked public bytecode.
pub fn usize describe(ref ir::Workspace p,ref mut usize[] header,ref mut u8[] digest){
    let ir::Function entry=p.fnlist[p.entry];
    header[0]=p.count;
    header[1]=p.functions;
    header[2]=entry.count;
    header[3]=entry.result as usize;
    header[4]=entry.name.start;
    header[5]=entry.name.end;
    var usize i=0;
    while(i<entry.count){
        let ir::Inst param=p.code[entry.start+i];
        header[6+3*i]=param.tag as usize;
        header[7+3*i]=param.a;
        header[8+3*i]=param.b;
        i+=1;
    }
    i=0;
    while(i<64){digest[i]=p.digest[i];i+=1;}
    var usize slots=0;
    i=0;
    while(i<p.count){
        if(ir::immediate(p.code[i],i)){slots+=1;}
        i+=1;
    }
    return slots;
}

pub fn bool freeze(ref ir::Workspace p,ref mut ir::Encoded[] code,ref mut i64[] constants,
    ref mut usize[] sites,ref mut ir::Function[] functions,ref mut usize[] sizes){
    var usize[4096] reg=[0;4096];
    sizes[0]=registers::assign(p,ref mut reg[..]);
    // The host copies scalar cells directly into the entry register bank.
    let ir::Function entry=p.fnlist[p.entry];
    sizes[3]=0;
    if(entry.count>0){
        sizes[3]=reg[entry.start];
        var usize field=0;
        while(field<entry.count){
            if(reg[entry.start+field]!=sizes[3]+field){return false;}
            field+=1;
        }
    }
    if(code.len!=p.count || sites.len!=p.count || functions.len!=p.functions){return false;}
    var usize i=0;
    while(i<p.functions){functions[i]=p.fnlist[i];i+=1;}
    i=0;
    var u32 slot=0;
    while(i<p.count){
        var ir::Inst ins=p.code[i];
        if(ir::immediate(ins,i)){
            if(slot as usize>=constants.len){return false;}
            constants[slot as usize]=p.constants[i];
            ins.slot=slot;
            slot+=1;
        }
        code[i]=registers::lower(ref reg[..],i,ins,sizes);
        sites[i]=p.sites[i];
        i+=1;
    }
    return slot as usize==constants.len;
}
