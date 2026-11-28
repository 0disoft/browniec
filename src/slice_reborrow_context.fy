module slice_reborrow_context;
import errors as errors;
import slice_authority as authority;
import slice_authority_call_vm as calls;
import slice_reborrow_vm as sites;
import slice_formal_reborrow_vm as adapter;
import slice_vm as loans;
import slice_call_vm as shared;
import array_vm as arrays;
import array_slices as slices;
import array_owners as owners;
import std::bytes as bytes;

// The caller owns three separate roots. Keeping them separate avoids aliases
// between mutable authority and binding parameters in the Fairy C borrow model.
pub fn Result<usize,errors::Error> ready(ref authority::State receipts,ref calls::Bindings call_sites,ref sites::Bindings child_sites,ref loans::State loan,ref shared::Frames frames){
    let usize depth=switch(authority::inspect(receipts)){case .ok(v):{v}case .err(_):{return .err(errors::make(5,0));}};
    if(depth!=0 || receipts.frame!=0){return .err(errors::make(5,0));}
    var usize i=0;while(i<31){if(call_sites.pcs[i]!=256 || child_sites.parents[i]!=16 || child_sites.children[i]!=16 || child_sites.functions[i]!=16){return .err(errors::make(5,0));}i+=1;}
    i=0;while(i<248){if(call_sites.detached[i].slot!=16 || call_sites.detached[i].generation!=0){return .err(errors::make(5,0));}i+=1;}
    i=0;while(i<512){if(loan.tickets[i].slot!=16 || loan.tickets[i].generation!=0){return .err(errors::make(5,0));}i+=1;}
    i=0;while(i<256){if(frames.origins[i].slot!=16 || frames.origins[i].generation!=0){return .err(errors::make(5,0));}i+=1;}
    i=0;while(i<16){if(loan.pool.slots[i].live){return .err(errors::make(5,0));}i+=1;}return .ok(0);
}
pub fn Result<i64,errors::Error> finish(ref mut sites::Bindings child_sites,ref mut calls::Bindings call_sites,
    ref mut authority::State receipts,ref mut shared::Frames frames,ref mut loans::State loan,
    ref mut arrays::State arrays,ref bytes::Buffer buffer,Result<i64,errors::Error> outcome){
    return adapter::finish(child_sites,call_sites,receipts,frames,loan,arrays,buffer,outcome);
}

// The sole invocation owner has stopped dispatch. Validate the entire pool
// before ending any session, then reuse that proof during retirement.
pub struct Cleanup { usize index; u8 phase; usize seen_roots; usize final_tickets; }
pub fn Cleanup idle_cleanup(){return Cleanup{.index=0,.phase=0,.seen_roots=0,.final_tickets=0};}
pub fn Result<bool,errors::Error> advance_cleanup(ref mut Cleanup work,ref mut sites::Bindings child_sites,
    ref mut calls::Bindings call_sites,ref mut authority::State receipts,ref mut shared::Frames frames,
    ref mut loans::State loan,ref mut arrays::State state,usize capacity){
    if(work.phase==0){
        let usize checked=switch(slices::inspect_cleanup_slot(ref loan.pool,ref state.owners,capacity,work.index)){
            case .ok(v):{v}case .err(e):{return .err(arrays::failure(e,0));}
        };
        if(checked!=0){
            // Inspection proved the live owner identity. The first ticket per
            // root is the last one to retire in reverse order.
            let usize one=1;
            let usize root=one<<loan.pool.slots[work.index].view.root.slot;
            if((work.seen_roots&root)==0){work.final_tickets|=one<<work.index;}
            work.seen_roots|=root;
        }
        work.index+=1;
        if(work.index==16){
            if(work.final_tickets!=0){work.phase=1;}else{work.phase=2;work.index=0;}
        }
        return .ok(false);
    }
    if(work.phase==1){
        let usize at=work.index-1;
        let slices::Slot slot=loan.pool.slots[at];
        if(slot.live){
            let usize one=1;
            let bool last=(work.final_tickets&(one<<at))!=0;
            switch(slices::close_planned_cleanup_slot(ref mut loan.pool,slices::Ticket{.slot=at,.generation=slot.generation},
                ref mut state.owners,capacity,last)){
                case .ok(_):{}case .err(e):{return .err(arrays::failure(e,0));}
            };
        }
        work.index=at;if(at==0){work.phase=2;}
        return .ok(false);
    }
    if(work.phase!=2 || work.index>=32){return .err(errors::make(5,0));}
    let usize frame=work.index;
    let slices::Ticket ticket=slices::Ticket{.slot=16,.generation=0};
    let owners::Token root=owners::Token{.slot=16,.generation=0};
    if(frame<31){
        authority::reset_cleanup_entry(receipts,frame);
        child_sites.parents[frame]=16;child_sites.children[frame]=16;child_sites.functions[frame]=16;
        call_sites.pcs[frame]=256;
    }
    var usize i=0;while(i<16){
        loan.tickets[frame*16+i]=ticket;
        if(i<8){
            frames.origins[frame*8+i]=root;
            if(frame<31){call_sites.detached[frame*8+i]=ticket;}
        }
        i+=1;
    }
    work.index=frame+1;
    if(work.index!=32){return .ok(false);}
    receipts.depth=0;receipts.frame=0;return .ok(true);
}
