module slice_handoff_work;
import array_slices as slices;
import array_owners as owners;
import slice_handoff as handoff;

// Private work only: authenticate every operand before rotating one generation
// per action in the caller's unpublished pool. No payload or owner session moves.
pub struct State {
    handoff::Batch batch; slices::Arguments returned;
    slices::Ticket[8] inputs; usize count; usize frame; usize at;
    u8 mode; u8 phase; bool active; bool done;
}
fn slices::Ticket none() { return slices::Ticket { .slot=16,.generation=0 }; }
pub fn State empty() {
    return State { .batch=handoff::empty(),.returned=slices::empty_arguments(),
        .inputs=[none();8],.count=0,.frame=0,.at=0,.mode=0,.phase=0,
        .active=false,.done=false };
}
fn bool root(owners::Token a,owners::Token b) { return a.slot==b.slot && a.generation==b.generation; }
fn bool same(ref owners::WriteLease expected,ref slices::Slot entry) {
    return entry.exclusive && entry.lease.generation==expected.generation &&
        root(entry.view.root,expected.view.root) && entry.view.element==expected.view.element &&
        entry.view.length==expected.view.length && entry.view.start==expected.view.start && entry.view.end==expected.view.end;
}
fn bool unused(slices::Ticket ticket,ref owners::WriteLease lease) {
    return ticket.slot==16 && ticket.generation==0 && lease.generation==0 &&
        lease.view.root.slot==16 && lease.view.root.generation==0 && lease.view.element==0 &&
        lease.view.length==0 && lease.view.start==0 && lease.view.end==0;
}

pub fn Result<usize,owners::Error> start_enter(ref mut State w,ref slices::Ticket[] sources,usize frame) {
    if(sources.len>8) { return .err(.Length); }
    if(frame>=31) { return .err(.State); }
    if(w.active) { return .err(.State); }
    w.batch=handoff::empty();w.count=sources.len;w.frame=frame;w.at=0;
    w.mode=1;w.phase=1;w.active=true;w.done=false;
    var usize i=0;while(i<sources.len) { w.inputs[i]=sources[i];i+=1; }
    return .ok(sources.len);
}
pub fn Result<usize,owners::Error> start_restore(ref mut State w,ref handoff::Batch batch,ref slices::Ticket[] current) {
    if(batch.count>8 || current.len!=batch.count) { return .err(.Length); }
    if(batch.frame>=31 || (batch.count==0 && batch.frame!=0)) { return .err(.State); }
    if(w.active) { return .err(.State); }
    w.batch=*batch;w.returned=slices::empty_arguments();w.count=current.len;w.frame=batch.frame;w.at=0;
    w.mode=2;w.phase=1;w.active=true;w.done=false;
    var usize i=0;while(i<current.len) { w.inputs[i]=current[i];i+=1; }
    return .ok(current.len);
}
fn Result<owners::WriteLease,owners::Error> check_enter(ref State w,ref slices::Pool original,ref owners::Table table,usize capacity,usize i) {
    let slices::Ticket source=w.inputs[i];let usize n=slices::length(original,source,table,capacity)?;
    let slices::Slot entry=original.slots[source.slot];
    if(!entry.exclusive || entry.generation>18446744073709551615-(w.frame+2)) { return .err(.State); }
    var usize j=0;while(j<i) {
        if(w.inputs[j].slot==source.slot || root(w.batch.leases[j].view.root,entry.view.root)) { return .err(.State); }
        j+=1;
    }
    return .ok(owners::WriteLease { .view=entry.view,.generation=entry.lease.generation });
}
fn Result<usize,owners::Error> check_restore(ref State w,ref slices::Pool original,ref owners::Table table,usize capacity,usize i) {
    let slices::Ticket issued=w.batch.tickets[i];
    if(i>=w.count) { if(!unused(issued,ref w.batch.leases[i])) { return .err(.State); } return .ok(i); }
    let slices::Ticket current=w.inputs[i];
    if(issued.slot>=16 || issued.generation==0 || current.slot!=issued.slot || current.generation<issued.generation) { return .err(.Token); }
    let usize n=slices::length(original,current,table,capacity)?;let slices::Slot entry=original.slots[current.slot];
    if(!same(ref w.batch.leases[i],ref entry) || entry.generation>18446744073709551615-(w.frame+1)) { return .err(.State); }
    var usize j=0;while(j<i) { if(w.inputs[j].slot==current.slot) { return .err(.State); } j+=1; }
    return .ok(i);
}

// Each action checks one original (including unused receipt rows) or emits
// one rotation. During the rotation phase every slot is distinct and its next
// generation was reserved by the checks. No pool walk is needed to rotate.
pub struct Action { owners::WriteLease lease; slices::Ticket rotated; }

pub fn Result<Action,owners::Error> prepare(ref State w,ref slices::Pool pool,ref owners::Table table,usize capacity) {
    if(!w.active || w.done || (w.mode!=1 && w.mode!=2)) { return .err(.State); }
    if(w.phase==1) {
        var owners::WriteLease lease=w.batch.leases[0];
        if(w.mode==1 && w.count!=0) { lease=check_enter(w,pool,table,capacity,w.at)?; }
        if(w.mode==2) { discard check_restore(w,pool,table,capacity,w.at)?; }
        return .ok(Action { .lease=lease,.rotated=none() });
    }
    if(w.phase!=2) { return .err(.State); }
    let usize i=if(w.mode==1){w.at}else{w.at-1};
    let slices::Ticket input=w.inputs[i];
    return .ok(Action { .lease=w.batch.leases[0],
        .rotated=slices::Ticket { .slot=input.slot,.generation=input.generation+1 } });
}

// No fallible work may intervene between applying this action to the cursor
// and publishing its generation to the caller's private pool.
pub fn bool accept(ref mut State w,Action action) {
    if(w.phase==1) {
        if(w.mode==1) {
            if(w.count==0) { w.done=true; }
            else {
                let usize i=w.at;w.batch.leases[i]=action.lease;w.at+=1;
                if(w.at==w.count) { w.phase=2;w.at=0; }
            }
        } else {
            w.at+=1;
            if(w.at==8) { w.phase=2;w.at=w.count;w.done=w.count==0; }
        }
    } else if(w.mode==1) {
        let usize i=w.at;w.batch.tickets[i]=action.rotated;w.at+=1;
        w.done=w.at==w.count;
    } else {
        let usize i=w.at-1;w.returned.tickets[i]=action.rotated;w.at=i;
        w.done=w.at==0;
    }
    if(w.done) {
        if(w.mode==1) {
            w.batch.count=w.count;w.batch.frame=if(w.count==0){0}else{w.frame};
        } else { w.returned.count=w.count;w.batch=handoff::empty(); }
        w.active=false;
    }
    return w.done;
}

pub fn void publish(ref mut slices::Pool pool,Action action) {
    let slices::Ticket rotated=action.rotated;
    if(rotated.generation!=0) { pool.slots[rotated.slot].generation=rotated.generation; }
}
