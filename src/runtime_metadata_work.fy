module runtime_metadata_work;
import slice_result_runtime as runtime;
import slice_authority as authority;
import slice_handoff as handoff;
import slice_handoff_work as writers;
import slice_reborrow as reborrow;
import array_slices as slices;
import array_owners as owners;
import array_vm as arrays;
import metadata_budget as budget;
import errors as errors;

// Invocation-local unpublished transaction. The owning caller pins the exact
// original Runtime and runs no guest operation/callback until publish or abort.
// There are no payload bytes, guest pointers or authenticated Program caches.
const u8 snapshot_phase=12;
pub struct State {
    runtime::Runtime planned; runtime::Call call; writers::State writer;
    slices::Arguments moved; slices::Ticket[8] resumed; slices::Ticket[8] inputs;
    bool[8] restored; owners::Token[16] roots; usize[16] root_slots; usize roots_count; bool roots_invalid;
    owners::View selected_view; slices::Ticket selected; slices::Ticket issued;
    usize capacity; usize fuel; usize result_depth; usize index; usize count; usize authority_frames;
    usize ended; usize closed; usize dropped; usize root_index; usize root_pending; usize pool_changes; usize owner_changes;
    bool root_checked; bool reclaiming; bool drop; bool exclusive; bool active; bool done;
    u8 mode; u8 phase; runtime::Returned returned;
    u8[16] child_counts;
}
fn slices::Ticket none(){return slices::Ticket{.slot=16,.generation=0};}
fn owners::View blank(){return owners::View{.root=owners::Token{.slot=16,.generation=0},.element=0,.length=0,.start=0,.end=0};}
fn runtime::Call empty_call(){return runtime::Call{.captures=[runtime::capture(none(),false,false);8],.views=[blank();8],
    .issued=[none();8],.before=[none();16],.contract=runtime::Contract{.tags=[0;8],.arity=0,.selected=0},.depth=0,.frame=0,.remaining=0,.active=false};}
pub fn State empty(){return State{.planned=runtime::Runtime{.authority=authority::empty(),.pool=slices::empty(),.owners=owners::empty(0)},
    .call=empty_call(),.writer=writers::empty(),.moved=slices::empty_arguments(),.resumed=[none();8],.inputs=[none();8],
    .restored=[false;8],.roots=[owners::Token{.slot=0,.generation=0};16],.root_slots=[0;16],.roots_count=0,.roots_invalid=false,
    .child_counts=[0;16],
    .selected_view=blank(),.selected=none(),.issued=none(),.capacity=0,.fuel=0,.result_depth=0,.index=0,.count=0,.authority_frames=0,
    .ended=0,.closed=0,.dropped=0,.root_index=0,.root_pending=0,.pool_changes=0,.owner_changes=0,.root_checked=false,.reclaiming=false,.drop=false,.exclusive=false,.active=false,.done=false,
    .mode=0,.phase=0,.returned=runtime::Returned{.held=runtime::Held{.issued=none(),.view=blank(),.exclusive=false,
        .close_parent=false,.drop=false,.depth=0,.frame=0,.active=false},.resumed=[none();8],.remaining=0}};}
fn errors::Error invalid(){return errors::make(5,0);}
fn Result<usize,errors::Error> size(Result<usize,owners::Error> r){return switch(r){case .ok(v):{.ok(v)}case .err(e):{.err(runtime_error(e))}};}
fn errors::Error runtime_error(owners::Error e){return arrays::failure(e,0);}
fn Result<slices::Ticket,errors::Error> ticket(Result<slices::Ticket,owners::Error> r){return switch(r){case .ok(v):{.ok(v)}case .err(e):{.err(runtime_error(e))}};}
fn bool same(slices::Ticket a,slices::Ticket b){return a.slot==b.slot && a.generation==b.generation;}
fn bool root(owners::Token a,owners::Token b){return a.slot==b.slot && a.generation==b.generation;}
fn bool view(owners::View a,owners::View b){return root(a.root,b.root) && a.element==b.element && a.length==b.length && a.start==b.start && a.end==b.end;}
fn Result<usize,errors::Error> snapshot_chunk(ref mut State w,ref runtime::Runtime original){
    var usize index=w.index;
    let usize end=if(index+8<31){index+8}else{31};
    let usize frames=size(authority::inspect_rows(ref original.authority,index,end,w.authority_frames))?;
    w.authority_frames=frames;
    while(index<end){
        authority::copy_entry(ref mut w.planned.authority,ref original.authority,index);
        if(w.mode!=1 && original.authority.kinds[index]==2){
            // Capture discovery used to match the raw slot and authenticate
            // the receipt only when restoring the top row.
            let usize slot=original.authority.children[index].issued.slot;
            if(slot<16){w.child_counts[slot]+=1;}
        }
        if(index<16){
            w.planned.pool.slots[index]=original.pool.slots[index];
            w.planned.owners.slots[index]=original.owners.slots[index];
            w.planned.owners.order[index]=original.owners.order[index];
        }
        index+=1;
    }
    if(end==31){
        w.planned.authority.depth=original.authority.depth;
        w.planned.authority.frame=original.authority.frame;
        w.planned.owners.depth=original.owners.depth;
        w.planned.owners.arena=original.owners.arena;
        w.phase=0;w.index=0;
    }else{w.index=end;}
    return .ok(end);
}
// Stage the receipt before copying the pinned runtime on later advances.
pub fn Result<usize,errors::Error> start_enter(ref mut State w,runtime::Contract binding,
    ref runtime::Capture[] captures,usize capacity,usize fuel){
    if(fuel<runtime::cost()){return .err(errors::make(8,0));}
    if(binding.arity>8 || captures.len!=binding.arity || binding.selected>binding.arity ||
        (binding.selected!=0 && binding.tags[binding.selected-1]==0)){return .err(invalid());}
    if(w.active){return .err(invalid());}
    w.active=true;w.done=false;w.mode=1;w.phase=snapshot_phase;w.index=0;w.count=0;w.authority_frames=0;w.capacity=capacity;w.fuel=fuel;
    w.pool_changes=0;w.call=empty_call();w.call.contract=binding;
    var usize i=0;while(i<captures.len){w.call.captures[i]=captures[i];i+=1;}
    return .ok(0);
}
pub fn Result<usize,errors::Error> start_return(ref mut State w,ref runtime::Call call,
    slices::Ticket selected,ref owners::Token[] roots,usize capacity,usize fuel,bool borrowed){
    if(fuel<if(borrowed){runtime::handoff_cost()}else{runtime::leave_cost()}){return .err(errors::make(8,0));}
    if(w.active){return .err(invalid());}
    w.active=true;w.done=false;w.mode=if(borrowed){3}else{2};w.phase=snapshot_phase;w.index=0;w.count=0;
    w.authority_frames=0;w.capacity=capacity;w.fuel=fuel;w.call=*call;w.selected=selected;w.issued=selected;
    w.pool_changes=0;w.owner_changes=0;w.closed=0;w.dropped=0;w.drop=false;w.ended=0;w.root_index=0;w.root_checked=false;w.reclaiming=false;
    w.child_counts=[0;16];
    w.root_slots=[0;16];w.root_pending=0;w.roots_invalid=roots.len>16;w.roots_count=if(roots.len>16){16}else{roots.len};
    let usize roots_count=w.roots_count;var usize i=0;while(i<16){w.roots[i]=if(i<roots_count){roots[i]}else{owners::Token{.slot=0,.generation=0}};i+=1;}
    i=0;while(i<8){w.resumed[i]=none();w.restored[i]=false;i+=1;}
    return .ok(0);
}
// Only staged ticket mutations set bits. The pinned original is untouched.
fn void mark_pool_slot(ref mut State w,usize slot){
    let usize one=1;
    w.pool_changes|=one<<slot;
}
fn Result<usize,errors::Error> close_planned(ref mut State w,slices::Ticket current){
    let usize capacity=w.capacity;
    let slices::Close plan=switch(slices::prepare_close(ref w.planned.pool,current,ref w.planned.owners,capacity)){
        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
    };
    let usize owner=size(slices::end_prepared_close(ref plan,ref mut w.planned.owners,capacity))?;
    if(plan.last){
        let usize one=1;
        w.owner_changes|=one<<owner;
    }
    slices::publish_close(ref mut w.planned.pool,ref plan);
    mark_pool_slot(w,plan.index);
    return .ok(plan.index);
}
fn Result<slices::Ticket,errors::Error> restore_planned_child(ref mut State w,slices::Ticket current,usize frame){
    let reborrow::Loan receipt=switch(authority::prepare_proved_leave_child(ref w.planned.authority,frame)){
        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
    };
    let slices::Ticket restored=ticket(reborrow::prepare_restore(ref w.planned.pool,ref receipt,current,ref w.planned.owners,w.capacity))?;
    reborrow::publish_rotation(ref mut w.planned.pool,restored,receipt.parent.view);
    mark_pool_slot(w,restored.slot);
    authority::publish_leave_child(ref mut w.planned.authority);
    w.child_counts[restored.slot]-=1;
    return .ok(restored);
}
fn Result<usize,errors::Error> start_writers(ref mut State w,bool entering){
    let usize count=w.count;let slices::Ticket[8] inputs=w.inputs;
    if(entering){
        let usize depth=w.call.depth;
        if(depth>=31 || w.call.frame>=31){return .err(runtime_error(.State));}
        return size(writers::start_enter(ref mut w.writer,ref inputs[..count],depth));
    }
    let handoff::Batch batch=switch(authority::prepare_proved_leave_call(ref w.planned.authority,w.call.frame+1)){
        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
    };
    return size(writers::start_restore(ref mut w.writer,ref batch,ref inputs[..count]));
}
fn Result<bool,errors::Error> step_writers(ref mut State w){
    let writers::Action action=switch(writers::prepare(ref w.writer,ref w.planned.pool,ref w.planned.owners,w.capacity)){
        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
    };
    let bool done=writers::accept(ref mut w.writer,action);
    writers::publish(ref mut w.planned.pool,action);
    if(action.rotated.generation!=0){mark_pool_slot(w,action.rotated.slot);}
    if(done){
        if(w.mode==1){let authority::Entry entry=authority::Entry{.call=w.writer.batch,.child=reborrow::empty(),.kind=1,.frame=w.call.frame};
            w.moved=authority::publish_call(ref mut w.planned.authority,entry);
        }else{w.moved=w.writer.returned;authority::publish_leave_call(ref mut w.planned.authority);}
    }return .ok(done);
}

fn Result<usize,errors::Error> enter_stage(ref mut State w){
    let usize arity=w.call.contract.arity;
    if(w.phase==0){
        w.call.depth=w.planned.authority.depth;w.call.frame=w.planned.authority.frame;
        let owners::View empty=w.planned.pool.slots[0].view;
        var usize i=0;while(i<8){w.call.views[i]=empty;w.call.issued[i]=none();i+=1;}
        i=0;while(i<16){
            let slices::Slot entry=w.planned.pool.slots[i];
            w.call.before[i]=if(entry.live){slices::Ticket{.slot=i,.generation=entry.generation}}else{none()};
            i+=1;
        }
        w.phase=1;w.index=0;return .ok(0);
    }
    if(w.phase==1){
        if(w.index<arity){let usize i=w.index;let runtime::Capture c=w.call.captures[i];let u8 tag=w.call.contract.tags[i];
            if(c.ends>16 || c.close!=(c.ends!=0) || (c.ends>1 && (c.drop || w.call.contract.selected==0))){return .err(invalid());}
            if(tag==0){if(!same(c.ticket,none()) || c.close || c.drop){return .err(invalid());}}
            else{let usize n=size(slices::length(ref w.planned.pool,c.ticket,ref w.planned.owners,w.capacity))?;
                let slices::Slot entry=w.planned.pool.slots[c.ticket.slot];let u8 actual=entry.view.element | if(entry.exclusive){128}else{0};
                if(actual!=tag || (c.drop && !c.close) || (c.ends>1 && !entry.exclusive)){return .err(invalid());}
                var usize prior=0;while(prior<i){if(same(c.ticket,w.call.captures[prior].ticket) && c.close!=w.call.captures[prior].close){return .err(invalid());}prior+=1;}
                w.call.views[i]=entry.view;if(entry.exclusive){let usize count=w.count;w.inputs[count]=c.ticket;w.count+=1;}
            }w.index+=1;return .ok(0);
        }
        let usize begun=start_writers(w,true)?;w.phase=2;return .ok(0);
    }
    if(w.phase==2){if(step_writers(w)?){w.phase=3;w.index=0;w.count=0;}return .ok(0);}
    if(w.phase==3){
        if(w.index<arity){let usize i=w.index;let u8 tag=w.call.contract.tags[i];
            if(tag!=0){if((tag&128)!=0){let slices::Ticket moved=w.moved.tickets[w.count];w.call.issued[i]=moved;w.count+=1;}
                else{let slices::Ticket parent=w.call.captures[i].ticket;let usize length=w.call.views[i].end-w.call.views[i].start;
                    let slices::Subslice plan=switch(slices::prepare_subslice(ref w.planned.pool,parent,ref w.planned.owners,0,length,w.capacity)){
                        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
                    };
                    let slices::Ticket issued=slices::publish_subslice(ref mut w.planned.pool,plan);
                    mark_pool_slot(w,issued.slot);w.call.issued[i]=issued;}
            }w.index+=1;return .ok(0);
        }
        w.call.remaining=w.fuel-runtime::cost();w.call.active=true;w.done=true;w.active=false;return .ok(0);
    }
    return .err(invalid());
}
fn Result<usize,errors::Error> return_header(ref mut State w){
    let usize depth=w.planned.authority.depth;
    let runtime::Call call=w.call;let usize arity=call.contract.arity;
    if(!call.active || arity>8 || call.depth>=31 || call.frame>=31 || depth<=call.depth ||
        w.planned.authority.frame!=call.frame+1 || w.planned.authority.kinds[call.depth]!=1 ||
        w.planned.authority.frames[call.depth]!=call.frame){return .err(invalid());}
    if(w.mode==2){if(call.contract.selected!=0){return .err(invalid());}}
    else{
        if(call.contract.selected==0 || call.contract.selected>arity){return .err(invalid());}
        let usize n=size(slices::length(ref w.planned.pool,w.selected,ref w.planned.owners,w.capacity))?;
        let slices::Slot entry=w.planned.pool.slots[w.selected.slot];let owners::View expected=call.views[call.contract.selected-1];
        if(!root(entry.view.root,expected.root) || entry.view.element!=expected.element || entry.view.length!=expected.length ||
            entry.view.start<expected.start || entry.view.end>expected.end || entry.exclusive!=((call.contract.tags[call.contract.selected-1]&128)!=0) ||
            (!entry.exclusive && same(call.before[w.selected.slot],w.selected))){return .err(invalid());}
        if(entry.exclusive && w.selected.slot!=call.issued[call.contract.selected-1].slot){return .err(invalid());}
        w.selected_view=entry.view;w.exclusive=entry.exclusive;
    }
    w.phase=1;return .ok(0);
}
fn Result<usize,errors::Error> restore_child(ref mut State w){
    let usize depth=w.planned.authority.depth;
    if(depth<=w.call.depth+1){w.phase=2;w.index=0;w.count=0;return .ok(0);}
    let usize top=depth-1;
    if(w.planned.authority.kinds[top]!=2 || w.planned.authority.frames[top]!=w.call.frame+1){return .err(invalid());}
    let usize slot=w.planned.authority.children[top].issued.slot;if(slot>=16){return .err(invalid());}
    let slices::Ticket current=slices::Ticket{.slot=slot,.generation=w.planned.pool.slots[slot].generation};let usize frame=w.call.frame+1;
    let slices::Ticket restored=restore_planned_child(w,current,frame)?;
    return .ok(0);
}
fn Result<usize,errors::Error> restore_argument(ref mut State w){
    if(w.index==w.call.contract.arity){let usize begun=start_writers(w,false)?;w.phase=3;return .ok(0);}
    let usize i=w.index;let u8 tag=w.call.contract.tags[i];
    if(tag!=0){let slices::Ticket issued=w.call.issued[i];if(issued.slot>=16){return .err(invalid());}
        if((tag&128)!=0){
            if(!same(w.planned.authority.tickets[w.call.depth*8+w.count],issued)){return .err(invalid());}
            let slices::Ticket current=slices::Ticket{.slot=issued.slot,.generation=w.planned.pool.slots[issued.slot].generation};
            let usize n=size(slices::length(ref w.planned.pool,current,ref w.planned.owners,w.capacity))?;
            if(!view(w.planned.pool.slots[issued.slot].view,w.call.views[i])){return .err(invalid());}
            let usize count=w.count;w.inputs[count]=current;w.count+=1;
        }else{let usize n=size(slices::length(ref w.planned.pool,issued,ref w.planned.owners,w.capacity))?;}
    }w.index+=1;return .ok(0);
}
fn Result<usize,errors::Error> readers(ref mut State w,bool borrowed){
    if(w.index==0){w.phase=if(borrowed){9}else{6};w.index=w.call.contract.arity;return .ok(0);}
    w.index-=1;let usize i=w.index;let slices::Slot entry=w.planned.pool.slots[i];
    if(entry.live && !entry.exclusive && (!borrowed || i!=w.issued.slot) &&
        !same(w.call.before[i],slices::Ticket{.slot=i,.generation=entry.generation})){
        let slices::Ticket current=slices::Ticket{.slot=i,.generation=entry.generation};
        let usize closed=close_planned(w,current)?;
    }else if(borrowed && w.roots_count!=0 && entry.live && entry.view.root.slot<16){
        // Capture surviving tickets during the existing reader sweep.
        // After this pass no return phase installs or retargets a ticket.
        let usize owner=entry.view.root.slot;
        let usize one=1;
        w.root_slots[owner]|=one<<i;
    }
    return .ok(0);
}
fn Result<usize,errors::Error> captures(ref mut State w){
    if(w.index==0){w.phase=if(w.mode==3){7}else{9};w.index=w.call.contract.arity;return .ok(0);}
    let usize i=w.index-1;let runtime::Capture c=w.call.captures[i];let u8 tag=w.call.contract.tags[i];
    if(w.mode==2 && ((c.drop && !c.close) || (tag==0 && (c.close || c.drop || !same(c.ticket,none()))))){return .err(invalid());}
    if(w.mode==3 && c.drop && tag!=0 && root(w.call.views[i].root,w.selected_view.root)){w.drop=true;}
    if(tag!=0 && c.close){
        let slices::Ticket current=w.resumed[i];if(current.slot>=16){return .err(invalid());}
        let bool pending=(tag&128)!=0 && w.child_counts[current.slot]!=0;
        if(pending){let usize depth=w.planned.authority.depth;
            if(c.drop || depth==0 || w.planned.authority.kinds[depth-1]!=2 || w.planned.authority.frames[depth-1]!=w.call.frame ||
                w.planned.authority.children[depth-1].issued.slot!=current.slot){return .err(invalid());}
            let usize frame=w.call.frame;
            let slices::Ticket resumed=restore_planned_child(w,current,frame)?;w.resumed[i]=resumed;
            if(w.mode==3){w.ended+=1;if(w.ended<c.ends){return .ok(0);}w.restored[i]=true;}
        }else{
            if(w.mode==3 && (tag&128)!=0 && c.ends>1){return .err(invalid());}
            if(!(w.mode==3 && (tag&128)!=0 && w.exclusive && i==w.call.contract.selected-1)){
                let usize one=1;
                if((w.closed&(one<<current.slot))==0){let usize closed=close_planned(w,current)?;w.closed|=one<<current.slot;}
                w.resumed[i]=none();
            }
        }
    }
    w.ended=0;w.index-=1;return .ok(0);
}
fn Result<usize,errors::Error> install(ref mut State w){
    let usize chosen=w.call.contract.selected-1;w.result_depth=w.planned.authority.depth;
    if(w.exclusive){let slices::Ticket current=w.resumed[chosen];if(current.slot>=16){return .err(invalid());}
        let owners::View parent=w.planned.pool.slots[current.slot].view;
        if(!root(parent.root,w.selected_view.root) || w.selected_view.start<parent.start || w.selected_view.end>parent.end){return .err(invalid());}
        let usize start=w.selected_view.start-parent.start;let usize end=w.selected_view.end-parent.start;let usize frame=w.call.frame;
        let usize depth=size(authority::prepare_proved_enter_child(ref w.planned.authority,frame))?;
        let reborrow::Loan receipt=switch(reborrow::prepare_begin(ref w.planned.pool,current,ref w.planned.owners,start,end,w.capacity,depth)){
            case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
        };
        reborrow::publish_rotation(ref mut w.planned.pool,receipt.issued,receipt.selected);
        authority::publish_enter_child(ref mut w.planned.authority,receipt,frame);
        w.issued=receipt.issued;w.resumed[chosen]=none();
    }else{
        if(w.selected.generation==18446744073709551615){return .err(invalid());}
        w.issued=slices::Ticket{.slot=w.selected.slot,.generation=w.selected.generation+1};
        let slices::Ticket issued=w.issued;
        w.planned.pool.slots[issued.slot].generation=issued.generation;
    }
    let usize slot=w.issued.slot;mark_pool_slot(w,slot);
    w.phase=8;w.index=16;return .ok(0);
}
fn Result<usize,errors::Error> release_planned(ref mut State w,owners::Token token){
    let usize capacity=w.capacity;
    let bool more=switch(owners::begin_release(ref mut w.planned.owners,token,capacity)){
        case .ok(v):{v}case .err(e):{return .err(runtime_error(e));}
    };
    let usize one=1;
    w.owner_changes|=one<<token.slot;
    w.reclaiming=more;
    return .ok(token.slot);
}
fn Result<usize,errors::Error> drop_capture(ref mut State w){
    if(w.index==0){w.phase=if(w.mode==3){10}else{11};return .ok(0);}
    w.index-=1;let usize i=w.index;
    if(w.call.captures[i].drop && w.call.contract.tags[i]!=0 && (w.mode==2 || !root(w.call.views[i].root,w.selected_view.root))){
        let owners::Token token=w.call.views[i].root;let usize one=1;
        if(token.slot>=16){return .err(invalid());}
        if((w.dropped&(one<<token.slot))==0){discard release_planned(w,token)?;w.dropped|=one<<token.slot;}
    }return .ok(0);
}
// A nonempty mask represents up to sixteen slots. Four comparisons find
// the highest one, preserving the reverse order of the original scan.
fn usize last_slot(usize mask){
    var usize bits=mask;
    var usize slot=0;
    if(bits>=256){bits>>=8;slot+=8;}
    if(bits>=16){bits>>=4;slot+=4;}
    if(bits>=4){bits>>=2;slot+=2;}
    if(bits>=2){slot+=1;}
    return slot;
}
fn Result<usize,errors::Error> drop_root(ref mut State w){
    if(w.roots_invalid){return .err(invalid());}
    if(w.root_index==w.roots_count){w.phase=11;return .ok(0);}
    let owners::Token token=w.roots[w.root_index];
    if(token.generation==0){w.root_index+=1;return .ok(0);}
    if(!w.root_checked){
        var usize a=0;while(a<w.call.contract.arity){if(w.call.contract.tags[a]!=0 && root(token,w.call.views[a].root)){return .err(invalid());}a+=1;}
        var usize prior=0;while(prior<w.root_index){if(root(token,w.roots[prior])){return .err(invalid());}prior+=1;}
        w.root_pending=if(token.slot<16){w.root_slots[token.slot]}else{0};
        w.root_checked=true;return .ok(0);
    }
    if(w.root_pending!=0){
        let usize slot=last_slot(w.root_pending);
        let usize one=1;
        w.root_pending^=one<<slot;
        let slices::Slot entry=w.planned.pool.slots[slot];
        if(entry.live && root(entry.view.root,token)){
            let slices::Ticket current=slices::Ticket{.slot=slot,.generation=entry.generation};
            let usize closed=close_planned(w,current)?;
        }
        return .ok(0);
    }
    discard release_planned(w,token)?;
    w.root_index+=1;w.root_checked=false;return .ok(0);
}
fn Result<usize,errors::Error> return_stage(ref mut State w){
    if(w.reclaiming){
        let bool more=owners::reclaim_released(ref mut w.planned.owners);
        w.reclaiming=more;
        return .ok(0);
    }
    if(w.phase==0){return return_header(w);}
    if(w.phase==1){return restore_child(w);}
    if(w.phase==2){return restore_argument(w);}
    if(w.phase==3){
        if(step_writers(w)?){var usize i=0;var usize writer=0;
            while(i<w.call.contract.arity){if(w.call.contract.tags[i]!=0){
                if((w.call.contract.tags[i]&128)!=0){let slices::Ticket moved=w.moved.tickets[writer];w.resumed[i]=moved;writer+=1;}
                else{let slices::Ticket saved=w.call.captures[i].ticket;w.resumed[i]=saved;}
            }i+=1;}
            w.phase=if(w.mode==3){6}else{5};w.index=if(w.mode==3){w.call.contract.arity}else{16};
        }return .ok(0);
    }
    if(w.phase==5){return readers(w,false);}
    if(w.phase==6){return captures(w);}
    if(w.phase==7){return install(w);}
    if(w.phase==8){return readers(w,true);}
    if(w.phase==9){return drop_capture(w);}
    if(w.phase==10){return drop_root(w);}
    if(w.phase==11){
        let usize price=if(w.mode==3){runtime::handoff_cost()}else{runtime::leave_cost()};
        let slices::Ticket[8] resumed=w.resumed;let usize remaining=w.fuel-price;w.returned.resumed=resumed;w.returned.remaining=remaining;
        if(w.mode==2){w.returned.held.active=false;}
        if(w.mode==3){let usize chosen=w.call.contract.selected-1;
            w.returned.held=runtime::Held{.issued=w.issued,.view=w.selected_view,.exclusive=w.exclusive,
                .close_parent=w.call.captures[chosen].close && !w.restored[chosen],.drop=w.drop,.depth=w.result_depth,.frame=w.call.frame,.active=true};
        }
        w.done=true;w.active=false;return .ok(0);
    }return .err(invalid());
}
// Authority, owner and ticket mutations stay inside the same private plan.
pub fn usize next_bound(ref State w){return 4096;}
pub fn Result<bool,errors::Error> advance(ref mut State w,ref runtime::State original,ref mut budget::State allowance){
    if(!w.active || w.done || w.mode<1 || w.mode>3){return .err(invalid());}
    while(!w.done){
        let usize bound=next_bound(w);if(!budget::admit(allowance,bound,0)?){return .ok(false);}
        if(w.phase==snapshot_phase){
            if(w.index>=31 || w.index%8!=0){w.active=false;return .err(invalid());}
            switch(snapshot_chunk(w,ref original.runtime)){
                case .ok(_):{return .ok(false);}
                case .err(e):{w.active=false;return .err(e);}
            };
        }
        let Result<usize,errors::Error> progressed=if(w.mode==1){enter_stage(w)}else{return_stage(w)};
        switch(progressed){case .ok(_):{}case .err(e):{w.active=false;return .err(e);}};
    }return .ok(true);
}
// A RET only ends sessions and releases owners. Releasing a root may also
// reclaim older dead owners at the end of the allocation order. That retired
// suffix is still available in the pinned live table.
fn void publish_owners(ref owners::Table planned,ref mut owners::Table live,usize touched){
    var usize changed=touched;
    var usize depth=live.depth;
    let usize one=1;
    while(depth>planned.depth){
        depth-=1;
        changed|=one<<live.order[depth];
        live.order[depth]=planned.order[depth];
    }
    if(live.depth!=depth){
        live.depth=depth;
        live.arena=planned.arena;
    }
    var usize slot=0;
    while(changed!=0){
        if((changed&1)!=0){live.slots[slot]=planned.slots[slot];}
        changed>>=1;slot+=1;
    }
}

// All failure/cancellation paths discard the unpublished Work. The parent must
// reserve a final publication stage before calling this infallible private API.
pub fn void publish(ref State w,ref mut runtime::State live){
    if(w.mode!=1){publish_owners(ref w.planned.owners,ref mut live.runtime.owners,w.owner_changes);}
    var usize changed=w.pool_changes;
    var usize slot=0;
    while(changed!=0){
        if((changed&1)!=0){live.runtime.pool.slots[slot]=w.planned.pool.slots[slot];}
        changed>>=1;slot+=1;
    }
    // CALL appends one row. RET may pop caller-side lexical children too.
    // A borrowed RET records the depth after all pops and before installing
    // the returned child, so a replaced row is included even at equal depths.
    let ref authority::State planned=ref w.planned.authority;
    let usize original_depth=live.runtime.authority.depth;
    let usize end=if(original_depth>planned.depth){original_depth}else{planned.depth};
    var usize index=if(w.mode==1){w.call.depth}else if(w.mode==3){w.result_depth}else{planned.depth};
    while(index<end){
        authority::copy_entry(ref mut live.runtime.authority,planned,index);
        index+=1;
    }
    live.runtime.authority.depth=planned.depth;
    live.runtime.authority.frame=planned.frame;
}
