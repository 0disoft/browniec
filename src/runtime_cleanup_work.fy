module runtime_cleanup_work;
import slice_result_runtime as runtime;
import slice_authority as authority;
import array_slices as slices;
import array_owners as owners;
import array_vm as arrays;
import metadata_budget as budget;
import errors as errors;

// Small cursor; the owning Core lends its existing unpublished Runtime bank.
// No payload access, allocation, Fuel debit or callback occurs. The terminal
// commit changes live metadata only after every fallible plan step succeeds.
// The low bits first track allocation-order membership, then sessions still
// missing a ticket. The high bits first collect leased roots, then record
// the final tickets in reverse order.
pub struct State { usize capacity; usize index; u8 phase; bool active; bool done; u32 tickets; }
pub fn State empty(){return State{.capacity=0,.index=0,.phase=0,.active=false,.done=false,.tickets=0};}
pub fn Result<usize,errors::Error> begin(ref mut State w,usize capacity){
    if(w.active){return .err(errors::make(5,0));}
    w.capacity=capacity;w.index=0;w.phase=1;w.active=true;w.done=false;w.tickets=0;return .ok(0);
}
fn Result<usize,errors::Error> count(Result<usize,owners::Error> r){
    return switch(r){case .ok(v):{.ok(v)}case .err(e):{.err(arrays::failure(e,0))}};
}
fn u32 slot_bit(usize index){
    let u32[16] masks=[1,2,4,8,16,32,64,128,256,512,1024,2048,4096,8192,16384,32768];
    return masks[index];
}
fn Result<usize,errors::Error> stage(ref mut State w,ref mut runtime::Runtime planned,ref runtime::State live){
    // The original stays pinned. Copy only the rows needed by retirement,
    // and read allocation order directly from the original table.
    let ref owners::Table original=ref live.runtime.owners;
    if(w.phase==1){
        let usize depth=count(owners::begin_root_cleanup(original,w.capacity))?;
        planned.owners.depth=depth;
        planned.owners.arena=original.arena;
        w.phase=if(depth==0){3}else{2};
        return .ok(0);
    }
    if(w.phase==2){
        let usize slot=count(owners::inspect_cleanup_order(original,w.index))?;
        let u32 bit=slot_bit(slot);
        if((w.tickets&bit)!=0){return .err(errors::make(5,0));}
        w.tickets|=bit;
        w.index+=1;
        if(w.index==planned.owners.depth){w.phase=3;w.index=0;}
        return .ok(0);
    }
    if(w.phase==3){
        let u32 bit=slot_bit(w.index);
        let bool retained=(w.tickets&bit)!=0;
        let usize leased=count(owners::inspect_cleanup_member(original,w.index,retained))?;
        planned.owners.slots[w.index]=original.slots[w.index];
        if(leased!=0){w.tickets|=bit<<16;}
        w.index+=1;
        if(w.index==16){w.phase=4;w.index=0;w.tickets>>=16;}
        return .ok(0);
    }
    if(w.phase==4){
        let slices::Slot entry=live.runtime.pool.slots[w.index];
        if(entry.live){
            if(entry.generation==0){return .err(errors::make(5,0));}
            let usize slot=count(owners::inspect_proved_cleanup_lease(ref planned.owners,entry.lease,ref entry.view,entry.exclusive))?;
            let u32 root=slot_bit(slot);
            let bool first=(w.tickets&root)!=0;
            if(first){w.tickets^=root;w.tickets|=slot_bit(w.index)<<16;}
            else if(entry.exclusive){return .err(errors::make(5,0));}
        }else if(entry.exclusive){return .err(errors::make(5,0));}
        if(w.index==15 && (w.tickets&65535)!=0){return .err(errors::make(5,0));}
        planned.pool.slots[w.index]=entry;
        w.index+=1;
        if(w.index==16){
            w.phase=5;
        }
        return .ok(0);
    }
    if(w.phase==5){
        if(w.index==0){w.phase=6;return .ok(0);}
        let usize at=w.index-1;
        let slices::Slot selected=planned.pool.slots[at];
        if(selected.live){
            if(((w.tickets>>16)&slot_bit(at))!=0){
                discard count(owners::end_proved_cleanup_lease(ref mut planned.owners,
                    selected.lease,ref selected.view,selected.exclusive))?;
            }
            discard count(slices::retire_cleanup_ticket(ref mut planned.pool,
                slices::Ticket{.slot=at,.generation=selected.generation}))?;
        }
        w.index=at;return .ok(0);
    }
    if(w.phase==6){
        let usize cleared=count(owners::clear_cleanup_root(ref mut planned.owners,w.index))?;
        w.index+=1;
        if(w.index==16){
            let usize released=owners::finish_root_cleanup(ref mut planned.owners);
            w.phase=7;w.index=0;
        }
        return .ok(0);
    }return .err(errors::make(5,0));
}
// The owning continuation is stopping. It will never resume guest execution
// or expose the partially committed Runtime to another operation.
fn void commit_row(ref mut State w,ref runtime::Runtime planned,ref mut runtime::Runtime live){
    let usize index=w.index;
    if(index<16){
        live.pool.slots[index]=planned.pool.slots[index];
        live.owners.slots[index]=planned.owners.slots[index];
        live.owners.order[index]=0;
    }
    // Like raw abort, discard authority receipts without trusting them.
    authority::reset_cleanup_entry(ref mut live.authority,index);
    w.index+=1;
    if(w.index==31){
        live.authority.depth=0;live.authority.frame=0;
        discard owners::finish_root_cleanup(ref mut live.owners);
        w.active=false;w.done=true;w.phase=8;
    }
}
pub fn Result<bool,errors::Error> advance(ref mut State w,ref mut runtime::Runtime planned,
    ref mut runtime::State live,ref mut budget::State allowance){
    if(!w.active || w.done || w.phase==0 || w.phase>7 ||
        ((w.phase==2 || w.phase==3 || w.phase==4 || w.phase==6) && w.index>=16) ||
        (w.phase==5 && w.index>16) || (w.phase==7 && w.index>=31)){return .err(errors::make(5,0));}
    if(allowance.last!=0){return .ok(false);}
    if(!budget::admit(allowance,4096,0)?){return .ok(false);}
    if(w.phase==7){commit_row(w,planned,ref mut live.runtime);}
    else{switch(stage(w,planned,live)){case .ok(_):{}case .err(e):{w.active=false;return .err(e);}};}
    return .ok(w.done);
}
