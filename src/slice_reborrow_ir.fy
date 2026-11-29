module slice_reborrow_ir;
import ir as ir;
import errors as errors;
import runtime_clock as clock;
import metadata_budget as budget;
import register_set as registers;
import slice_verifier as slices;
import std::num as num;

// Private op61 begins a child; op62 ends it and restores its parent.
// Prove the forest once from immutable code, not trusted Program metadata.
pub struct Sites { usize[16] parents; usize[16] newer; usize count; }
fn Sites empty() { return Sites { .parents=[16;16],.newer=[0;16],.count=0 }; }
pub fn bool present(ref ir::Program p) {
    if(p.count>256) { return true; }
    var usize pc=0;
    while(pc<p.count) { if(p.code[pc*8]==61 || p.code[pc*8]==62) { return true; } pc+=1; }
    return false;
}
fn bool compatible(ref ir::Program p,usize child,usize parent) {
    return child<16 && parent<16 && child!=parent && ir::exclusive(p,child) && ir::exclusive(p,parent) &&
        p.slice_roots[child]==p.slice_roots[parent] && p.slice_origins[child]==p.slice_origins[parent] &&
        p.slice_functions[child]==p.slice_functions[parent] && p.slice_elements[child]==p.slice_elements[parent] &&
        (p.slice_roots[child]!=0 || p.slice_origins[child] as usize!=child+1);
}
// Called after ordinary slice metadata and function partitions have been checked.
fn usize function(ref ir::Program p,usize site) {
    let usize root=p.slice_roots[site] as usize;
    return if(root!=0){p.array_functions[root-1] as usize}else{(p.slice_functions[site] as usize)-1};
}
pub struct Work { Sites sites; usize[16] begins; usize function; usize pc; usize site; }
pub fn Work work(){return Work{.sites=empty(),.begins=[256;16],.function=0,.pc=0,.site=0};}
fn Result<usize,errors::Error> collect(ref ir::Program p,ref mut Work w,usize pc,usize f){
    if(p.code[pc*8]==61) {
        let usize child=p.code[pc*8+1] as usize;let usize parent=p.code[pc*8+2] as usize;
        if(!compatible(p,child,parent) || w.sites.parents[child]!=16 || function(p,child)!=f) { return .err(errors::make(5,pc)); }
        w.sites.parents[child]=parent;w.begins[child]=pc;w.sites.count+=1;
    }
    return .ok(pc);
}
fn Result<usize,errors::Error> finish_site(ref ir::Program p,ref mut Work w,usize site){
    if(p.slice_roots[site]==0 && ir::exclusive(p,site) && p.slice_origins[site] as usize!=site+1 && w.sites.parents[site]==16) { return .err(errors::make(5,0)); }
    var usize cursor=site;var usize steps=0;
    while(w.sites.parents[cursor]!=16) {
        cursor=w.sites.parents[cursor];steps+=1;
        if(steps>=16) { return .err(errors::make(5,0)); }
    }
    // Creation rank is immutable, independent of site allocation order.
    // Together with the live word it uniquely determines the pending stack.
    if(w.begins[site]!=256) {
        var usize other=0;let usize one=1;
        while(other<16) {
            if(w.begins[other]!=256 && w.begins[other]>w.begins[site]) { w.sites.newer[site]|=one<<other; }
            other+=1;
        }
    }
    return .ok(site);
}
pub fn Result<Sites,errors::Error> metadata(ref ir::Program p) {
    return metadata_until(p,0);
}
pub fn Result<Sites,errors::Error> metadata_until(ref ir::Program p,usize deadline) {
    var Work w=work();var usize f=0;
    while(f<p.function_count) {
        var usize pc=p.starts[f];
        while(pc<p.ends[f]) {
            if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
            discard collect(p,ref mut w,pc,f)?;
            pc+=1;
        }
        f+=1;
    }
    var usize site=0;
    while(site<16) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard finish_site(p,ref mut w,site)?;
        site+=1;
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(w.sites);
}

// The owning proof has already checked function boundaries and the slice
// table. Pin that same IR through both passes. Publish only the complete forest.
pub fn Result<bool,errors::Error> advance_metadata(ref ir::Program p,ref mut Work w,ref mut budget::State meter){
    if(w.site==16){return .ok(true);}
    if(!budget::admit(meter,4096,w.pc)?){return .ok(false);}
    if(w.pc<p.count){
        let usize stop=if(w.pc+16<p.count){w.pc+16}else{p.count};
        while(w.pc<stop){
            let usize pc=w.pc;
            if(pc==p.ends[w.function]){w.function+=1;}
            let usize function=w.function;
            discard collect(p,w,pc,function)?;
            w.pc+=1;
        }
        return .ok(false);
    }
    let usize site=w.site;
    discard finish_site(p,w,site)?;
    w.site+=1;
    return .ok(w.site==16);
}

// Construction reserves shape only. Independent metadata/flow proof is required.
pub fn Result<usize,errors::Error> derived(ref mut ir::Program p,usize parent,usize offset) {
    let u8 element=ir::slice_element(p,parent,offset)?;
    if(!ir::exclusive(p,parent)) { return .err(errors::make(3,offset)); }
    let usize root=p.slice_roots[parent] as usize;
    if(root!=0) { return ir::exclusive_slice(p,root-1,offset); }
    let u8 origin=p.slice_origins[parent];let u8 owner=p.slice_functions[parent];
    let usize child=ir::slice_site(p,offset)?;
    p.slice_origins[child]=origin;p.slice_functions[child]=owner;
    p.slice_elements[child]=element|128;
    return .ok(child);
}
fn bool bound(ref ir::Program p,usize r) {
    return r<128 && r<p.registers && p.types[r]==12 && !p.slots[r] &&
        p.array_parameters[r]==0 && p.record_parameters[r]==0 && p.slice_parameters[r]==0;
}
pub fn Result<usize,errors::Error> begin(ref mut ir::Program p,usize child,usize parent,usize lo,usize hi,usize offset) {
    if(!compatible(p,child,parent) || !bound(p,lo) || !bound(p,hi)) { return .err(errors::make(3,offset)); }
    let u8 tag=ir::slice_element(p,child,offset)?;
    let i64 wide=switch(num::i64_from_usize(hi)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,offset));}};
    let u8 end=switch(num::u8_from_i64(wide)){case .ok(v):{v}case .err(_):{return .err(errors::make(3,offset));}};
    let usize pc=ir::raw(p,61,child,parent,lo,offset)?;p.code[pc*8+4]=end;
    return .ok(pc);
}
pub fn Result<usize,errors::Error> end(ref mut ir::Program p,usize child,usize parent,usize offset) {
    if(!compatible(p,child,parent)) { return .err(errors::make(3,offset)); }
    let u8 tag=ir::slice_element(p,child,offset)?;
    return ir::raw(p,62,child,parent,0,offset);
}
fn bool readable(ref ir::Program p,ref registers::Set defined,usize r,usize f) {
    return bound(p,r) && r>=p.register_starts[f] && r<p.register_ends[f] && registers::contains(defined,r);
}

// Existing live bits0..47 retain their meanings. Bits48..63 are suspended sites.
pub fn Result<usize,errors::Error> step(ref ir::Program p,ref Sites sites,usize pc,usize f,
    ref mut registers::Set defined,ref mut registers::Set written,usize live) {
    let usize at=pc*8;let u8 op=p.code[at];let usize child=p.code[at+1] as usize;let usize parent=p.code[at+2] as usize;
    let usize one=1;
    if(op==61 || op==62) {
        if(child>=16 || parent>=16 || sites.parents[child]!=parent || function(p,child)!=f) { return .err(errors::make(5,pc)); }
        let usize root=p.slice_roots[child] as usize;
        if(root!=0 && (live&(one<<(root-1)))==0) { return .err(errors::make(5,pc)); }
        let usize c=one<<(32+child);let usize cs=one<<(48+child);
        let usize a=one<<(32+parent);let usize suspended=one<<(48+parent);
        // Available and suspended derived children both own pending receipts.
        // Push in increasing creation rank and pop the greatest active rank.
        let usize pending=(live>>32)|(live>>48);
        if((pending&sites.newer[child])!=0) { return .err(errors::make(5,pc)); }
        if(op==61) {
            if((live&(c|cs|suspended))!=0 || (live&a)==0 ||
                !readable(p,defined,p.code[at+3] as usize,f) || !readable(p,defined,p.code[at+4] as usize,f)) { return .err(errors::make(5,pc)); }
            return .ok((live^a)|c|suspended);
        }
        if(p.code[at+3]!=0 || (live&c)==0 || (live&(cs|a))!=0 || (live&suspended)==0) { return .err(errors::make(5,pc)); }
        return .ok((live^(c|suspended))|a);
    }
    let usize id=if(op==55 || op==57 || op==58){parent}else{child};
    if(id<16 && ((live&(one<<(48+id)))!=0 ||
        (sites.parents[id]!=16 && (op==54 || op==56 || op==59)))) { return .err(errors::make(5,pc)); }
    return slices::step(p,pc,f,defined,written,live);
}
