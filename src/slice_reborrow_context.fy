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

// The sole invocation owner has stopped dispatch. Prove the owner table and
// ticket pool before ending any session. During the root proof, the low bits
// track allocation membership and the high bits track open sessions.
pub struct Cleanup { usize index; u8 phase; usize seen_roots; usize final_tickets; }
pub fn Cleanup idle_cleanup(){return Cleanup{.index=0,.phase=0,.seen_roots=0,.final_tickets=0};}
fn Result<usize,errors::Error> cleanup_count(Result<usize,owners::Error> result){
    return switch(result){case .ok(v):{.ok(v)}case .err(e):{.err(arrays::failure(e,0))}};
}
fn Result<bool,errors::Error> prove_cleanup(ref mut Cleanup work,ref owners::Table table,ref slices::Pool pool,usize capacity){
    let usize one=1;
    if(work.phase==0){
        let usize depth=cleanup_count(owners::begin_root_cleanup(table,capacity))?;
        work.phase=if(depth==0){2}else{1};return .ok(false);
    }
    if(work.phase==1){
        let usize slot=cleanup_count(owners::inspect_cleanup_order(table,work.index))?;
        let usize bit=one<<slot;
        if((work.seen_roots&bit)!=0){return .err(errors::make(5,0));}
        work.seen_roots|=bit;work.index+=1;
        if(work.index==table.depth){work.phase=2;work.index=0;}
        return .ok(false);
    }
    if(work.index>=16){return .err(errors::make(5,0));}
    if(work.phase==2){
        let usize bit=one<<work.index;
        let usize leased=cleanup_count(owners::inspect_cleanup_member(table,work.index,(work.seen_roots&bit)!=0))?;
        if(leased!=0){work.seen_roots|=bit<<16;}
        work.index+=1;
        if(work.index==16){work.phase=3;work.index=0;work.seen_roots>>=16;}
        return .ok(false);
    }
    let slices::Slot ticket=pool.slots[work.index];
    var usize missing=work.seen_roots;var usize final_tickets=work.final_tickets;
    if(ticket.live){
        if(ticket.generation==0){return .err(errors::make(5,0));}
        let usize slot=cleanup_count(owners::inspect_proved_cleanup_lease(table,ticket.lease,ref ticket.view,ticket.exclusive))?;
        let usize bit=one<<slot;
        if((missing&bit)!=0){missing^=bit;final_tickets|=one<<work.index;}
        else if(ticket.exclusive){return .err(errors::make(5,0));}
    }else if(ticket.exclusive){return .err(errors::make(5,0));}
    if(work.index==15 && missing!=0){return .err(errors::make(5,0));}
    work.seen_roots=missing;work.final_tickets=final_tickets;work.index+=1;
    if(work.index==16){
        if(final_tickets!=0){work.phase=4;}else{work.phase=5;work.index=0;}
    }
    return .ok(false);
}
pub fn Result<bool,errors::Error> advance_cleanup(ref mut Cleanup work,ref mut sites::Bindings child_sites,
    ref mut calls::Bindings call_sites,ref mut authority::State receipts,ref mut shared::Frames frames,
    ref mut loans::State loan,ref mut arrays::State state,usize capacity){
    if(work.phase<4){return prove_cleanup(work,ref state.owners,ref loan.pool,capacity);}
    if(work.phase==4){
        if(work.index==0 || work.index>16){return .err(errors::make(5,0));}
        let usize at=work.index-1;
        let slices::Slot slot=loan.pool.slots[at];
        if(slot.live){
            let usize one=1;
            if((work.final_tickets&(one<<at))!=0){
                discard cleanup_count(owners::end_proved_cleanup_lease(ref mut state.owners,slot.lease,ref slot.view,slot.exclusive))?;
            }
            discard cleanup_count(slices::retire_cleanup_ticket(ref mut loan.pool,slices::Ticket{.slot=at,.generation=slot.generation}))?;
        }
        work.index=at;if(at==0){work.phase=5;}
        return .ok(false);
    }
    if(work.phase!=5 || work.index>=32){return .err(errors::make(5,0));}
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
