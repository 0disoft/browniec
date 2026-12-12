module value_roots;
import std::bytes as bytes;
import std::vec as vec;
import buffer_owners as owners;
import buffer_growth as growth;
import buffer_create as create;
import buffer_storage as storage;
import buffer_transfer as transfer;
import buffer_close as close;
import buffer_append as buffer_append;
import buffer_write as buffer_write;
import buffer_replacement as replacement;
import buffer_utf8_scan as utf8;
import runtime_clock as clock;

// Trusted native invocation state, not guest authority. Its coordinator owns
// the two vectors for this exact lifetime and never transplants their contents
// or this copyable metadata. No API accepts an external root/owner association.
// All root creation, binding, handoff and retirement go through this module.
pub struct Row { usize serial; usize binding; usize slot; usize generation; }
pub struct State {
    Row[16] rows; owners::Table table; growth::Ledger ledger;
    close::Plan closing; usize next; usize external; bool closed;
}
pub enum Error { Fuel; State; Binding; Serial; Owners; Quota; Allocation; Bounds; }
pub enum Utf8Status { Pending; Valid; Invalid; }
pub struct ReadWindow { usize serial; usize binding; owners::Token token; usize start; usize length; }
pub enum EqualStatus { Pending; Equal; Different; }
pub struct Snapshot { usize count; usize used; usize peak; usize next; bool closed; }
// Logical policy charges, not native sizeof/RAM. Setup includes bounded failure
// sweeping of all sixteen roots, without guest code or further Fuel admission.
// Frame bindings use 0..511. The one native input root is separate.
pub fn usize input_binding(){return 512;}
pub fn usize metadata_charge(){return 4096;}
pub fn usize setup_cost(){return 32768;}
pub fn usize move_cost(){return 1024;}
pub fn usize drop_cost(){return 1024;}
pub fn usize len_cost(){return 256;}
pub fn usize read_cost(){return 257;}
pub fn usize read_lease_cost(){return 256;}
pub fn Result<usize,Error> write_cost(usize length){
    if(length>18446744073709551359){return .err(.Bounds);}return .ok(256+length);
}
pub fn Result<usize,Error> reserve_cost(usize old_length){
    if(old_length>4611686018427387391){return .err(.Bounds);}return .ok(2048+4*old_length);
}
pub fn Result<usize,Error> append_cost(usize old_length,usize input_length){
    if(input_length>18446744073709551615-old_length){return .err(.Bounds);}
    return reserve_cost(old_length+input_length);
}
pub fn Result<usize,Error> create_cost(usize length){
    if(length>4611686018427387391){return .err(.Bounds);}return .ok(2048+4*length);
}
fn Result<usize,Error> pay(usize amount,ref mut usize fuel){
    let usize available=*fuel;if(available<amount){return .err(.Fuel);};
    *fuel=available-amount;return .ok(amount);
}
fn Row blank(){return Row{.serial=0,.binding=512,.slot=16,.generation=0};}
pub fn Result<State,Error> open(ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,growth::Limits limits,ref mut usize fuel){
    let usize paid=pay(setup_cost(),fuel)?;
    var growth::Ledger ledger=growth::unowned();
    if(!growth::admit_metadata(metadata_charge(),limits,ref mut ledger).is_ok){return .err(.Quota);}
    if(vec::len<bytes::Buffer>(roots)!=0 || vec::len<bytes::Buffer>(scratch)!=0){return .err(.State);}
    if(!vec::reserve<bytes::Buffer>(roots,16).is_ok ||
        !vec::reserve<bytes::Buffer>(scratch,16).is_ok){return .err(.Allocation);}
    return .ok(State{.rows=[blank();16],
        .table=owners::empty(),.ledger=ledger,.closing=close::empty(),.next=1,.external=0,.closed=false});
}
pub fn Snapshot snapshot(ref State s,ref vec::Vec<bytes::Buffer> roots){return Snapshot{.count=vec::len<bytes::Buffer>(roots),
    .used=s.ledger.used,.peak=s.ledger.peak,.next=s.next,.closed=s.closed};}
fn Result<usize,Error> ready_count(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    let usize count=vec::len<bytes::Buffer>(roots);
    if(s.closed || count>16 || vec::len<bytes::Buffer>(scratch)!=0 ||
        vec::capacity<bytes::Buffer>(roots)<16 || vec::capacity<bytes::Buffer>(scratch)<16 ||
        s.closing.active || !growth::settled(ref s.ledger)){return .err(.State);}
    return .ok(count);
}
fn Result<usize,Error> check_usage(ref State s,usize accounted){
    if(s.external%64!=0 || s.external>18446744073709551615-metadata_charge()){return .err(.State);}
    let usize metadata=metadata_charge()+s.external;
    if(accounted>18446744073709551615-metadata ||
        s.ledger.used!=metadata+accounted){return .err(.State);}
    return .ok(accounted);
}
fn Result<usize,Error> check_row(ref State s,usize i,usize count,usize occupied){
    let Row row=s.rows[i];
    if(i>=count){
        if(row.serial!=0 || row.binding!=512 || row.slot!=16 || row.generation!=0){return .err(.State);}
        return .ok(occupied);
    }
    let usize one=1;
    if(row.serial==0 || row.binding>input_binding() || row.slot>=16 || row.generation==0 ||
        (s.next!=0 && row.serial>=s.next) || (occupied&(one<<row.slot))!=0){return .err(.State);}
    let owners::Owner owner=s.table.slots[row.slot];
    if(!owner.live || owner.generation!=row.generation){return .err(.State);}
    var usize j=0;
    while(j<i){if(s.rows[j].serial==row.serial || s.rows[j].binding==row.binding){return .err(.State);}j+=1;}
    return .ok(occupied|(one<<row.slot));
}
fn Result<usize,Error> ready(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    let usize count=ready_count(s,roots,scratch)?;
    let usize accounted=switch(owners::accounted(ref s.table)){case .ok(v):{v}case .err(_):{return .err(.State);}};
    discard check_usage(s,accounted)?;
    var usize occupied=0;var usize i=0;let usize one=1;
    while(i<16){occupied=check_row(s,i,count,occupied)?;i+=1;}
    i=0;while(i<16){if(s.table.slots[i].live!=((occupied&(one<<i))!=0)){return .err(.State);}i+=1;}
    return .ok(count);
}
// Pure native preflight for coordinators that have no live serial to resolve.
pub fn Result<usize,Error> inspect_store(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch){return ready(s,roots,scratch);}
// External native registry metadata shares quotas but cannot refund root charges.
// Stage all accounting before publishing either the ledger or external balance.
pub fn Result<usize,Error> admit_metadata(ref mut State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize charge,growth::Limits limits,ref mut usize fuel){
    let usize paid=pay(read_lease_cost(),fuel)?;let usize count=ready(s,roots,scratch)?;
    if(charge==0 || charge%64!=0){return .err(.State);}
    if(charge>18446744073709551615-s.external){return .err(.Bounds);}
    var growth::Ledger ledger=s.ledger;
    let usize used=switch(growth::admit_metadata(charge,limits,ref mut ledger)){
        case .ok(v):{v}case .err(e):{return .err(growth_error(e));}
    };
    s.ledger=ledger;s.external+=charge;return .ok(used);
}
// Prepaid cleanup needs no guest Fuel; only this store's external balance refunds.
pub fn Result<usize,Error> release_metadata(ref mut State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize charge){
    discard ready(s,roots,scratch)?;
    return release_external(s,charge);
}
fn Result<usize,Error> release_external(ref mut State s,usize charge){
    if(charge==0 || charge%64!=0 || charge>s.external){return .err(.State);}
    var growth::Ledger ledger=s.ledger;
    let usize used=switch(growth::release_metadata(charge,ref mut ledger)){
        case .ok(v):{v}case .err(e):{return .err(growth_error(e));}
    };
    s.ledger=ledger;s.external-=charge;return .ok(used);
}
fn bool available(ref State s,ref vec::Vec<bytes::Buffer> roots,usize binding){
    if(binding>input_binding()){return false;}var usize i=0;while(i<vec::len<bytes::Buffer>(roots)){
        if(s.rows[i].binding==binding){return false;}i+=1;
    }return true;
}
fn Result<usize,Error> resolve_mode(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,bool writing){
    let usize count=ready(s,roots,scratch)?;
    return resolve_prepared(s,roots,count,serial,binding,writing);
}
// Private to this module: count comes from ready on the same unchanged store
// and vectors. Reuse only across synchronous lookups, before any mutation.
fn Result<usize,Error> resolve_prepared(ref State s,ref vec::Vec<bytes::Buffer> roots,
    usize count,usize serial,usize binding,bool writing){
    if(serial==0 || binding>input_binding()){return .err(.Binding);}
    var usize i=0;while(i<count){let Row row=s.rows[i];
        if(row.serial==serial){
            if(row.binding!=binding){return .err(.Binding);}
            // ready authenticated the full table and every row/token identity.
            // Unchanged state/vectors keep that proof local to these lookups;
            // retain the additional writable gate and actual backing checks.
            let owners::Owner owner=s.table.slots[row.slot];
            if(writing && (owner.reading || binding==input_binding())){return .err(.State);}
            let ref bytes::Buffer root=vec::at<bytes::Buffer>(roots,i);
            if(bytes::len(root)!=owner.length || bytes::capacity(root)!=owner.capacity){return .err(.State);}
            return .ok(i);
        }i+=1;
    }return .err(.Serial);
}
// Shared read leases do not weaken identity or native extent authentication.
// Every mutation, including extent-preserving no-ops, retains the writable gate.
fn Result<usize,Error> resolve(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding){
    return resolve_mode(s,roots,scratch,serial,binding,true);
}
// Authenticate the exact live root and backing before admitting a native lease.
// The returned descriptor token never exposes a Buffer or borrowed native view.
pub fn Result<owners::Token,Error> begin_read(ref mut State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,ref mut usize fuel){
    let usize paid=pay(read_lease_cost(),fuel)?;
    let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    let owners::Token token=owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation};
    let growth::Ledger ledger=s.ledger;
    return switch(owners::begin_read(ref mut s.table,token,vec::at<bytes::Buffer>(roots,i),ref ledger)){
        case .ok(v):{.ok(v)}case .err(_):{.err(.State)}
    };
}
pub fn Result<usize,Error> end_read(ref mut State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,owners::Token token){
    let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    if(token.slot!=s.rows[i].slot || token.generation!=s.rows[i].generation){return .err(.State);}
    return switch(owners::end_read(ref mut s.table,token)){
        case .ok(v):{.ok(v)}case .err(_):{.err(.State)}
    };
}
// Metadata access remains store-local; no native root/view escapes this owner.
pub fn Result<owners::Owner,Error> describe(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding){
    let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    // No mutation/callback intervenes after the exact root was authenticated.
    return .ok(s.table.slots[s.rows[i].slot]);
}
// The publication copy overlaps the live guest root. Admit both owners and
// prepay the entire copy before allocating an independent destination.
@link_name("fy_std_buffer_initialize_v0")
@ffi_unchecked
unsafe extern C fn u32 initialize_return_raw(usize capacity,ptr mut void output);

pub fn Result<usize,Error> begin_return(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,growth::Limits limits,
    ref mut usize fuel,ref mut bytes::Buffer output){
    let usize i=resolve(s,roots,scratch,serial,binding)?;
    let usize length=bytes::len(vec::at<bytes::Buffer>(roots,i));
    if(length>limits.object || length>65536){return .err(.Quota);}
    let usize capacity=((length+63)/64)*64;
    var growth::Ledger candidate=s.ledger;
    if(!growth::admit_metadata(capacity+64,limits,ref mut candidate).is_ok){return .err(.Quota);}
    discard pay(create_cost(length)?,fuel)?;
    // This is the exact-capacity initializer used by bytes::with_capacity.
    // SDK reserve rounds capacity up, which would escape the admitted charge.
    if(bytes::capacity(output)!=0 || bytes::len(output)!=0){return .err(.State);}
    if(unsafe{initialize_return_raw(capacity,output as ptr mut void)}!=0){return .err(.Allocation);}
    if(bytes::capacity(output)!=capacity){return .err(.State);}
    return .ok(length);
}
pub fn Result<bool,Error> advance_return(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize length,ref mut bytes::Buffer output){
    let usize i=resolve(s,roots,scratch,serial,binding)?;
    let ref u8[] source=bytes::view(vec::at<bytes::Buffer>(roots,i));
    let usize start=bytes::len(output);
    if(source.len!=length || start>length || length>bytes::capacity(output)){
        return .err(.State);
    }
    let usize pending=length-start;
    let usize end=start+if(pending>256){256}else{pending};
    if(start!=end && !bytes::append(output,source[start..end]).is_ok){return .err(.State);}
    return .ok(end==length);
}
pub fn Result<usize,Error> copy_out(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize start,
    ref mut u8[] output,ref mut usize fuel){
    if(output.len>18446744073709551359){return .err(.Bounds);}
    let usize paid=pay(256+output.len,fuel)?;let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    // The resolver authenticated this exact token/table/backing. Immutable
    // borrows and no intervening callback keep that proof local to this copy.
    let ref bytes::Buffer root=vec::at<bytes::Buffer>(roots,i);
    let usize length=bytes::len(root);
    if(start>length || output.len>length-start){return .err(.Bounds);}
    let ref u8[] view=bytes::view(root);var usize j=0;
    // The complete range is checked before any write; start+j cannot overflow.
    while(j<output.len){output[j]=view[start+j];j+=1;}
    return .ok(output.len);
}
// Authenticate the same leased backing without exposing a byte view.
pub fn Result<Utf8Status,Error> scan_utf8(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,
    usize serial,usize binding,owners::Token token,usize start,usize length,usize allowance,ref mut utf8::Progress progress){
    let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    let Row row=s.rows[i];
    if(row.slot!=token.slot || row.generation!=token.generation || !s.table.slots[row.slot].reading){return .err(.State);}
    let ref u8[] input=bytes::view(vec::at<bytes::Buffer>(roots,i));
    if(start>input.len || length>input.len-start){return .err(.Bounds);}
    return switch(utf8::advance(input[start..start+length],allowance,progress)){
        case .ok(done):{.ok(if(done){.Valid}else{.Pending})}
        case .err(e):{switch(e){case .Utf8:{.ok(.Invalid)}case .State:{.err(.State)}case .Token:{.err(.State)}}}
    };
}
fn Result<usize,Error> read_window_prepared(ref State s,ref vec::Vec<bytes::Buffer> roots,
    usize count,ReadWindow window){
    let usize i=resolve_prepared(s,roots,count,window.serial,window.binding,false)?;
    let Row row=s.rows[i];
    let owners::Owner owner=s.table.slots[row.slot];
    if(row.slot!=window.token.slot || row.generation!=window.token.generation || !owner.reading){
        return .err(.State);
    }
    if(window.start>owner.length || window.length>owner.length-window.start){return .err(.Bounds);}
    return .ok(i);
}

pub fn Result<EqualStatus,Error> equal_windows(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,ReadWindow left,ReadWindow right,usize allowance,ref mut usize offset){
    if(allowance==0 || *offset>left.length || *offset>right.length){return .err(.State);}
    let usize count=ready(s,roots,scratch)?;
    let usize a=read_window_prepared(s,roots,count,left)?;
    let usize b=read_window_prepared(s,roots,count,right)?;
    if(left.length!=right.length){return .ok(.Different);}

    let ref u8[] first=bytes::view(vec::at<bytes::Buffer>(roots,a));
    let ref u8[] second=bytes::view(vec::at<bytes::Buffer>(roots,b));
    let usize limit=if(allowance<256){allowance}else{256};
    let usize remaining=left.length-*offset;
    let usize end=*offset+if(limit<remaining){limit}else{remaining};
    var usize at=*offset;
    while(at<end){
        if(first[left.start+at]!=second[right.start+at]){return .ok(.Different);}
        at+=1;
    }
    *offset=end;
    return .ok(if(end==left.length){.Equal}else{.Pending});
}

// Input is copied from a trusted native borrow, never a supplied owner word or
// descriptor. All fallible construction is staged; rejection publishes no root.
pub fn Result<usize,Error> insert(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize binding,ref u8[] input,
    growth::Limits limits,ref mut usize fuel){
    return switch(insert_until(s,roots,scratch,binding,input,limits,fuel,0)?){
        case .some(serial):{.ok(serial)}case .none:{.err(.State)}
    };
}

pub fn Result<Option<usize>,Error> insert_until(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize binding,ref u8[] input,
    growth::Limits limits,ref mut usize fuel,usize deadline){
    let usize cost=create_cost(input.len)?;let usize paid=pay(cost,fuel)?;
    let usize count=ready(s,roots,scratch)?;if(!available(s,roots,binding)){return .err(.Binding);}
    if(count==16){return .err(.Owners);}if(s.next==0){return .err(.Serial);}
    var owners::Table table=s.table;var growth::Ledger ledger=s.ledger;
    var bytes::Buffer root=bytes::empty();
    let owners::Token token=switch(create::empty(ref mut table,ref root,limits,ref mut ledger)){
        case .ok(v):{v}case .err(_):{return .err(.Quota);}
    };
    if(input.len>0){
        root=switch(storage::prepare_growth(ref root,input.len,limits,ref mut ledger)){
            case .ok(v):{v}case .err(e):{return .err(switch(e){case .Allocation:{.Allocation}
                case .Quota:{.Quota}case .State:{.State}case .Overflow:{.Bounds}
                case .NoGrowth:{.State}case .Provider:{.State}});}
        };
        if(!growth::commit(bytes::capacity(ref root),ref mut ledger).is_ok){return .err(.State);}
        if(deadline==0){
            if(!bytes::append(ref mut root,input).is_ok){return .err(.State);}
        }else{
            var usize offset=0;
            while(offset<input.len){
                if(clock::expired(deadline)){return .ok(.none);}
                let usize remaining=input.len-offset;
                let usize end=offset+if(remaining<4096){remaining}else{4096};
                if(!bytes::append(ref mut root,input[offset..end]).is_ok){return .err(.State);}
                offset=end;
            }
        }
        table.slots[token.slot].length=bytes::len(ref root);
        table.slots[token.slot].capacity=bytes::capacity(ref root);
    }
    var usize handoff_fuel=transfer::cost();
    let bytes::Buffer admitted=switch(transfer::handoff(root,token,ref table,ref ledger,ref s.closing,ref mut handoff_fuel)){
        case .ok(v):{v}case .err(_):{return .err(.State);}
    };
    switch(vec::push<bytes::Buffer>(roots,admitted)){
        case .ok(_):{}case .err(_):{return .err(.State);}
    };
    let usize serial=s.next;s.rows[count]=Row{.serial=serial,.binding=binding,.slot=token.slot,.generation=token.generation};
    s.table=table;s.ledger=ledger;s.next=if(serial==18446744073709551615){0}else{serial+1};
    return .ok(.some(serial));
}
// Both vectors were pre-reserved. These internal transfers cannot allocate.
fn void push(ref mut vec::Vec<bytes::Buffer> target,bytes::Buffer root){
    switch(vec::push<bytes::Buffer>(target,root)){case .ok(_):{}case .err(_):{assert(false);}};
}
fn bytes::Buffer pop(ref mut vec::Vec<bytes::Buffer> target){
    return switch(vec::pop<bytes::Buffer>(target)){case .some(v):{v}case .none:{assert(false);bytes::empty()}};
}
fn bytes::Buffer take(ref mut vec::Vec<bytes::Buffer> roots,ref mut vec::Vec<bytes::Buffer> scratch,usize index){
    while(vec::len<bytes::Buffer>(roots)>index+1){let bytes::Buffer root=pop(roots);push(scratch,root);}
    return pop(roots);
}
fn void restore(ref mut vec::Vec<bytes::Buffer> roots,ref mut vec::Vec<bytes::Buffer> scratch){
    while(vec::len<bytes::Buffer>(scratch)>0){let bytes::Buffer root=pop(scratch);push(roots,root);}
}
fn Error growth_error(growth::Error e){
    return switch(e){case .Quota:{.Quota}case .Overflow:{.Bounds}
        case .State:{.State}case .NoGrowth:{.State}};
}
fn Error replacement_error(replacement::Error e){
    return switch(e){case .Quota:{.Quota}case .Allocation:{.Allocation}case .Overflow:{.Bounds}
        case .Owners:{.Owners}case .Token:{.State}case .State:{.State}
        case .NoGrowth:{.State}case .Provider:{.State}};
}
// Validate the exact commit against disposable metadata copies while the old
// allocation is still live. This changes no live owner or accounting and makes
// no refund. The private plan/provider must then commit identically after publish;
// failure there is a fatal invariant violation, never a retryable rejection.
fn bool preflight_publication(ref owners::Table table,ref bytes::Buffer prepared,
    ref growth::Ledger ledger,ref replacement::Plan plan){
    var owners::Table checked_table=*table;var growth::Ledger checked_ledger=*ledger;
    var replacement::Plan checked_plan=*plan;
    return replacement::commit(ref mut checked_table,prepared,ref mut checked_ledger,ref mut checked_plan).is_ok;
}
pub fn Result<usize,Error> len(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,ref mut usize fuel){
    let usize paid=pay(len_cost(),fuel)?;let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    return .ok(bytes::len(vec::at<bytes::Buffer>(roots,i)));
}
pub fn Result<u8,Error> read(ref State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize index,ref mut usize fuel){
    let usize paid=pay(read_cost(),fuel)?;let usize i=resolve_mode(s,roots,scratch,serial,binding,false)?;
    // The resolver authenticated this exact token/table/backing. Immutable
    // borrows and no intervening callback keep that proof local to this read.
    let ref bytes::Buffer root=vec::at<bytes::Buffer>(roots,i);
    if(index>=bytes::len(root)){return .err(.Bounds);}
    let ref u8[] view=bytes::view(root);return .ok(view[index]);
}
// The coordinator supplies a distinct native input borrow, never a view of any
// root backing. No view or owning Buffer is exposed by these operations.
pub fn Result<usize,Error> write(ref State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize start,
    ref u8[] input,growth::Limits limits,ref mut usize fuel){
    let usize cost=write_cost(input.len)?;let usize paid=pay(cost,fuel)?;
    let usize i=resolve(s,roots,scratch,serial,binding)?;
    // Content writes preserve the Buffer's extent and ownership. Borrow its
    // authenticated slot directly; no root extraction or scratch traffic.
    let Result<usize,buffer_write::Error> result=buffer_write::within_length(ref s.table,
        owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation},start,
        vec::at_mut<bytes::Buffer>(roots,i),input,limits,ref s.ledger);
    return switch(result){case .ok(v):{.ok(v)}case .err(e):{.err(switch(e){
        case .Quota:{.Quota}case .Overflow:{.Bounds}case .Bounds:{.Bounds}
        case .Owners:{.Owners}case .Token:{.State}case .State:{.State}})}};
}
pub fn Result<usize,Error> reserve(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize required,
    growth::Limits limits,ref mut usize fuel){
    let usize metadata=pay(256,fuel)?;let usize i=resolve(s,roots,scratch,serial,binding)?;
    let usize cost=reserve_cost(bytes::len(vec::at<bytes::Buffer>(roots,i)))?;
    let usize paid=pay(cost-256,fuel)?;
    let usize capacity=bytes::capacity(vec::at<bytes::Buffer>(roots,i));
    if(required<=capacity){
        return switch(growth::plan(capacity,required,limits,ref s.ledger)){
            case .ok(v):{.ok(v)}case .err(e):{.err(growth_error(e))}
        };
    }
    let owners::Token token=owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation};
    // Exhaustion rejects before extraction, allocation or reservation.
    if(token.generation==18446744073709551615){return .err(.Owners);}
    var growth::Ledger ledger=s.ledger;var replacement::Plan plan=replacement::empty();
    var bytes::Buffer root=take(roots,scratch,i);
    let bytes::Buffer prepared=switch(replacement::prepare(ref s.table,token,ref root,required,
        limits,ref mut ledger,ref mut plan)){
        case .ok(v):{v}case .err(e):{
            push(roots,root);restore(roots,scratch);return .err(replacement_error(e));
        }
    };
    if(!preflight_publication(ref s.table,ref prepared,ref ledger,ref plan)){
        push(roots,root);restore(roots,scratch);return .err(.State);
    }
    // Publication boundary: whole-local assignment drops old before its refund.
    // No recoverable rejection is permitted after this point.
    root=prepared;
    let owners::Token next=switch(replacement::commit(ref mut s.table,ref root,ref mut ledger,ref mut plan)){
        case .ok(v):{v}case .err(_):{
            assert(false);owners::Token{.slot=token.slot,.generation=token.generation+1}
        }
    };
    let usize actual=bytes::capacity(ref root);
    push(roots,root);restore(roots,scratch);
    s.ledger=ledger;s.rows[i].generation=next.generation;return .ok(actual);
}
// Authenticated callers retain exclusive local ownership of root throughout.
// They restore vector positions on every recoverable outcome.
struct AppendOutcome { usize length; u8 error; bool success; }
fn u8 append_error_code(Error e){return switch(e){case .Fuel:{1}case .State:{2}case .Binding:{3}
    case .Serial:{4}case .Owners:{5}case .Quota:{6}case .Allocation:{7}case .Bounds:{8}};}
fn Error append_error(u8 code){return if(code==1){.Fuel}else if(code==3){.Binding}
    else if(code==4){.Serial}else if(code==5){.Owners}else if(code==6){.Quota}
    else if(code==7){.Allocation}else if(code==8){.Bounds}else{.State};}
fn Result<usize,Error> appended(AppendOutcome outcome){
    return if(outcome.success){.ok(outcome.length)}else{.err(append_error(outcome.error))};
}
fn bytes::Buffer append_ready(ref mut State s,bytes::Buffer source,
    usize i,ref u8[] input,growth::Limits limits,ref mut AppendOutcome outcome){
    var bytes::Buffer root=source;
    let usize old_length=bytes::len(ref root);
    if(input.len>18446744073709551615-old_length){outcome.error=8;return root;}
    let usize length=old_length+input.len;let usize capacity=bytes::capacity(ref root);
    let owners::Token token=owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation};
    if(input.len>0 && token.generation==18446744073709551615){outcome.error=5;return root;}
    if(length<=capacity){
        let growth::Ledger admitted=s.ledger;
        let Result<owners::Token,buffer_append::Error> result=buffer_append::within_capacity(
            ref mut s.table,token,ref mut root,input,limits,ref admitted);
        let owners::Token next=switch(result){case .ok(v):{v}case .err(e):{
            let Error error=switch(e){case .Quota:{.Quota}case .Overflow:{.Bounds}case .Capacity:{.Bounds}
                case .Owners:{.Owners}case .Token:{.State}case .State:{.State}
                // SDK failure may follow native mutation: never expose a rejected
                // operation with changed bytes as a recoverable store result.
                case .Provider:{assert(false);.State}};
            outcome.error=append_error_code(error);return root;
        }};
        s.rows[i].generation=next.generation;outcome.success=true;outcome.length=length;return root;
    }
    // Only successful publication updates the original ledger, including peaks.
    var growth::Ledger ledger=s.ledger;var replacement::Plan plan=replacement::empty();
    let bytes::Buffer prepared=switch(replacement::prepare_append(ref s.table,token,ref root,input,
        limits,ref mut ledger,ref mut plan)){
        case .ok(v):{v}case .err(e):{
            outcome.error=append_error_code(replacement_error(e));return root;
        }
    };
    if(!preflight_publication(ref s.table,ref prepared,ref ledger,ref plan)){
        outcome.error=2;return root;
    }
    // Publication is irreversible; commit failure is a fatal provider invariant.
    root=prepared;
    let owners::Token next=switch(replacement::commit(ref mut s.table,ref root,ref mut ledger,ref mut plan)){
        case .ok(v):{v}case .err(_):{
            assert(false);owners::Token{.slot=token.slot,.generation=token.generation+1}
        }
    };
    s.ledger=ledger;s.rows[i].generation=next.generation;outcome.success=true;outcome.length=length;return root;
}
pub fn Result<usize,Error> append(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,ref u8[] input,
    growth::Limits limits,ref mut usize fuel){
    let usize metadata=pay(256,fuel)?;let usize i=resolve(s,roots,scratch,serial,binding)?;
    let usize cost=append_cost(bytes::len(vec::at<bytes::Buffer>(roots,i)),input.len)?;
    let usize paid=pay(cost-256,fuel)?;var bytes::Buffer root=take(roots,scratch,i);
    var AppendOutcome result=AppendOutcome{.length=0,.error=2,.success=false};
    let bytes::Buffer changed=append_ready(s,root,i,input,limits,ref mut result);
    push(roots,changed);restore(roots,scratch);return appended(result);
}
pub fn Result<usize,Error> append_from_cost(usize old_length,usize source_length){
    let usize cost=append_cost(old_length,source_length)?;
    if(cost>18446744073709551359){return .err(.Bounds);}return .ok(cost+256);
}
pub fn Result<usize,Error> append_window_cost(usize old_length,usize length){
    return append_from_cost(old_length,length);
}
// Validate the initialized window by subtraction before adding its endpoint or
// extracting the destination. The selected source remains in roots/scratch;
// its native borrow lasts only through the existing single append transaction.
pub fn Result<usize,Error> append_window(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize dest_serial,usize dest_binding,usize source_serial,
    usize source_binding,usize start,usize length,growth::Limits limits,ref mut usize fuel){
    let usize metadata=pay(512,fuel)?;let usize count=ready(s,roots,scratch)?;
    let usize i=resolve_prepared(s,roots,count,dest_serial,dest_binding,true)?;
    let usize source=resolve_prepared(s,roots,count,source_serial,source_binding,false)?;
    if(i==source){return .err(.Binding);}
    let usize initialized=bytes::len(vec::at<bytes::Buffer>(roots,source));
    if(start>initialized || length>initialized-start){return .err(.Bounds);}
    let usize cost=append_window_cost(bytes::len(vec::at<bytes::Buffer>(roots,i)),length)?;
    let usize paid=pay(cost-512,fuel)?;let usize end=start+length;
    let bytes::Buffer root=take(roots,scratch,i);
    var AppendOutcome result=AppendOutcome{.length=0,.error=2,.success=false};
    let bytes::Buffer changed=if(source<i){
        let ref u8[] input=bytes::view(vec::at<bytes::Buffer>(roots,source));
        append_ready(s,root,i,input[start..end],limits,ref mut result)
    }else{
        let ref u8[] input=bytes::view(vec::at<bytes::Buffer>(scratch,count-1-source));
        append_ready(s,root,i,input[start..end],limits,ref mut result)
    };
    push(roots,changed);restore(roots,scratch);return appended(result);
}
// Both identities are authenticated before extraction. The destination becomes
// one local resource; its distinct source stays in one of the owning vectors.
// No staging allocation or escaping native view is needed, even for growth.
pub fn Result<usize,Error> append_from(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,usize source_serial,
    usize source_binding,growth::Limits limits,ref mut usize fuel){
    let usize metadata=pay(512,fuel)?;let usize count=ready(s,roots,scratch)?;
    let usize i=resolve_prepared(s,roots,count,serial,binding,true)?;
    let usize source=resolve_prepared(s,roots,count,source_serial,source_binding,false)?;
    if(i==source){return .err(.Binding);}
    let usize cost=append_from_cost(bytes::len(vec::at<bytes::Buffer>(roots,i)),
        bytes::len(vec::at<bytes::Buffer>(roots,source)))?;
    let usize paid=pay(cost-512,fuel)?;var bytes::Buffer root=take(roots,scratch,i);
    var AppendOutcome result=AppendOutcome{.length=0,.error=2,.success=false};
    let bytes::Buffer changed=if(source<i){
        append_ready(s,root,i,bytes::view(vec::at<bytes::Buffer>(roots,source)),limits,ref mut result)
    }else{
        append_ready(s,root,i,bytes::view(vec::at<bytes::Buffer>(scratch,count-1-source)),limits,ref mut result)
    };
    push(roots,changed);restore(roots,scratch);return appended(result);
}
// Move the actual allocation through the existing owning handoff. Restore on
// rejection before changing its logical binding; token/generation/charge stay.
pub fn Result<usize,Error> move(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize source,usize destination,ref mut usize fuel){
    let usize paid=pay(move_cost(),fuel)?;let usize i=resolve(s,roots,scratch,serial,source)?;
    if(destination>=input_binding() || !available(s,roots,destination)){return .err(.Binding);}
    let bytes::Buffer root=take(roots,scratch,i);var usize handoff_fuel=transfer::cost();
    var bool accepted=true;
    let bytes::Buffer moved=switch(transfer::handoff(root,owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation},ref s.table,ref s.ledger,ref s.closing,ref mut handoff_fuel)){
        case .ok(v):{v}case .err(v):{accepted=false;v}
    };
    push(roots,moved);restore(roots,scratch);
    if(!accepted){return .err(.State);}s.rows[i].binding=destination;return .ok(serial);
}
fn Result<usize,Error> destroy(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,ref mut vec::Vec<bytes::Buffer> scratch,usize i){
    let usize count=vec::len<bytes::Buffer>(roots);
    var owners::Table table=s.table;let growth::Ledger before=s.ledger;
    var close::Plan closing=s.closing;let owners::Token token=owners::Token{.slot=s.rows[i].slot,.generation=s.rows[i].generation};
    switch(close::begin(ref mut table,token,vec::at<bytes::Buffer>(roots,i),ref before,ref mut closing)){
        case .ok(_):{}case .err(_):{return .err(.State);}
    };
    {let bytes::Buffer disposed=take(roots,scratch,i);}
    // Actual destruction precedes refund. Scratch restoration allocates nothing.
    var growth::Ledger ledger=before;
    let usize used=switch(close::finish(ref table,ref mut ledger,ref mut closing)){
        case .ok(v):{v}case .err(_):{assert(false);0}
    };
    s.table=table;s.ledger=ledger;s.closing=closing;
    restore(roots,scratch);var usize at=i;while(at+1<count){let Row next=s.rows[at+1];s.rows[at]=next;at+=1;}
    s.rows[count-1]=blank();return .ok(used);
}
pub fn Result<usize,Error> drop(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,
    ref mut vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,ref mut usize fuel){
    let usize paid=pay(drop_cost(),fuel)?;let usize i=resolve(s,roots,scratch,serial,binding)?;return destroy(s,roots,scratch,i);
}
// Normal completion and failure use the same native-only reverse root drain.
// Setup paid this bounded work; an exhausted guest Fuel cannot prevent cleanup.
// Native vector resource cleanup also frees roots if the coordinator exits early.
pub fn Result<usize,Error> drain(ref mut State s,ref mut vec::Vec<bytes::Buffer> roots,ref mut vec::Vec<bytes::Buffer> scratch){
    if(s.external==0 && s.closed){return .ok(0);}
    var Drain work=begin_drain(s,roots,scratch)?;
    while(!advance_drain(ref mut work,s,roots,scratch)?){}
    return .ok(s.ledger.used);
}

// Held by the sole coordinator with its exact native root store.
pub struct Drain {
    usize remaining; usize checked; usize occupied; usize live; usize accounted;
    usize row_indices; usize pending_extents;
}
pub fn Drain idle_drain(){
    return Drain{.remaining=0,.checked=0,.occupied=0,.live=0,.accounted=0,.row_indices=0,.pending_extents=0};
}
pub fn Result<Drain,Error> begin_drain(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    if(s.external!=0){return .err(.State);}
    var Drain work=idle_drain();
    if(!s.closed){work.remaining=ready_count(s,roots,scratch)?;}
    return .ok(work);
}
fn Result<usize,Error> check_drain_slot(ref mut Drain work,ref State s,ref vec::Vec<bytes::Buffer> roots,bool retiring){
    let usize i=work.checked;
    let owners::Owner owner=s.table.slots[i];
    let usize accounted=switch(owners::account_slot(owner,work.accounted)){
        case .ok(v):{v}case .err(_):{return .err(.State);}
    };
    let usize occupied=check_row(s,i,work.remaining,work.occupied)?;
    if(retiring && i<work.remaining){
        let owners::Owner matched=s.table.slots[s.rows[i].slot];
        let ref bytes::Buffer buffer=vec::at<bytes::Buffer>(roots,i);
        if(matched.reading || matched.length!=bytes::len(buffer) ||
            matched.capacity!=bytes::capacity(buffer)){return .err(.State);}
    }
    let usize one=1;
    let usize live=if(owner.live){work.live|(one<<i)}else{work.live};
    if(i==15){
        if(occupied!=live){return .err(.State);}
        discard check_usage(s,accounted)?;
    }
    // Every authenticated owner slot occurs at most once. Four bits store
    // its dense root index, with the occupied mask distinguishing vacancies.
    if(!retiring && i<work.remaining){
        work.row_indices|=i<<(4*s.rows[i].slot);
        work.pending_extents|=one<<i;
    }
    work.accounted=accounted;work.occupied=occupied;work.live=live;work.checked=i+1;
    return .ok(work.checked);
}
// View shutdown exclusively owns the root store and only clears read leases
// or releases the pool charge. It does not remove or rearrange any root.
pub fn Result<Drain,Error> begin_read_cleanup(ref State s,ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    var Drain work=idle_drain();
    work.remaining=ready_count(s,roots,scratch)?;
    return .ok(work);
}
pub fn Result<usize,Error> advance_read_cleanup(ref mut Drain work,ref State s,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    if(work.checked>=16 || work.remaining!=ready_count(s,roots,scratch)?){return .err(.State);}
    return check_drain_slot(work,s,roots,false);
}
fn Result<usize,Error> check_read_cleanup(ref Drain work,ref State s,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    if(work.checked!=16 || work.remaining!=ready_count(s,roots,scratch)?){return .err(.State);}
    return check_usage(s,work.accounted);
}
pub fn Result<usize,Error> retire_read_view(ref mut Drain work,ref mut State s,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,usize serial,usize binding,
    owners::Token token,usize start,usize length,bool last){
    discard check_read_cleanup(work,s,roots,scratch)?;
    let usize one=1;
    if(token.slot<16 && (work.occupied&(one<<token.slot))!=0){
        let usize i=(work.row_indices>>(4*token.slot))&15;
        let Row row=s.rows[i];
        if(i<work.remaining && row.serial==serial && row.binding==binding && row.slot==token.slot &&
            row.generation==token.generation){
            let owners::Owner owner=s.table.slots[token.slot];
            let ref bytes::Buffer root=vec::at<bytes::Buffer>(roots,i);
            if(!owner.live || !owner.reading || owner.generation!=token.generation ||
                owner.length!=bytes::len(root) || owner.capacity!=bytes::capacity(root) ||
                start>owner.length || length>owner.length-start){return .err(.State);}
            if(last){
                s.table.slots[token.slot].reading=false;
                work.pending_extents&=~(one<<i);
            }
            return .ok(i);
        }
    }
    // Only malformed descriptors need the serial lookup. Preserve the original
    // missing serial and binding errors before reporting a wrong owner token.
    discard resolve_mode(s,roots,scratch,serial,binding,false)?;
    return .err(.State);
}
pub fn Result<usize,Error> release_read_cleanup(ref Drain work,ref mut State s,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,usize charge){
    discard check_read_cleanup(work,s,roots,scratch)?;
    return release_external(s,charge);
}

// Shutdown only clears leases and refunds the pool charge. Neither operation
// changes root identities, extents or the accounted owner charges.
pub fn Result<Drain,Error> resume_drain(ref Drain proof,ref State s,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch){
    if(s.external!=0){return .err(.State);}
    discard check_read_cleanup(proof,s,roots,scratch)?;
    return .ok(*proof);
}
// Roots without a retired final alias still need an extent and lease check
// before any Buffer is dropped. Visit only one such root per call.
fn Result<usize,Error> check_pending_extent(ref mut Drain work,ref State s,ref vec::Vec<bytes::Buffer> roots){
    let usize one=1;
    var usize i=0;
    while(i<work.remaining && (work.pending_extents&(one<<i))==0){i+=1;}
    if(i==work.remaining){return .err(.State);}
    let Row row=s.rows[i];
    if(row.slot>=16 || (work.occupied&(one<<row.slot))==0){return .err(.State);}
    let owners::Owner owner=s.table.slots[row.slot];
    let ref bytes::Buffer buffer=vec::at<bytes::Buffer>(roots,i);
    if(!owner.live || owner.reading || owner.generation!=row.generation ||
        owner.length!=bytes::len(buffer) || owner.capacity!=bytes::capacity(buffer)){return .err(.State);}
    work.pending_extents&=~(one<<i);
    return .ok(i);
}

// The completed proof stays valid while this cursor exclusively owns the drain.
// Recheck the retiring slot and charge, then drop exactly the last native root.
fn Result<usize,Error> retire_drain_root(ref mut Drain work,ref mut State s,ref mut vec::Vec<bytes::Buffer> roots){
    let usize i=work.remaining-1;
    let Row row=s.rows[i];
    let usize one=1;
    if(row.slot>=16 || (work.occupied&(one<<row.slot))==0 || s.closing.active ||
        !growth::settled(ref s.ledger)){return .err(.State);}
    let owners::Owner owner=s.table.slots[row.slot];
    if(!owner.live || owner.reading || owner.generation!=row.generation){return .err(.State);}
    let usize charge=switch(owners::account_slot(owner,0)){
        case .ok(v):{v}case .err(_):{return .err(.State);}
    };
    discard check_usage(s,work.accounted)?;
    if(charge>work.accounted){return .err(.State);}
    {
        let ref bytes::Buffer buffer=vec::at<bytes::Buffer>(roots,i);
        if(owner.length!=bytes::len(buffer) || owner.capacity!=bytes::capacity(buffer)){return .err(.State);}
    }
    s.table.slots[row.slot]=owners::retired(owner);
    {let bytes::Buffer disposed=pop(roots);}
    // Refund after destruction. The ledger check proved both subtractions.
    s.ledger.used-=charge;s.ledger.engine_used-=charge;
    s.rows[i]=blank();
    work.accounted-=charge;work.occupied^=one<<row.slot;work.remaining=i;
    return .ok(i);
}
pub fn Result<bool,Error> advance_drain(ref mut Drain work,ref mut State s,
    ref mut vec::Vec<bytes::Buffer> roots,ref mut vec::Vec<bytes::Buffer> scratch){
    if(work.remaining!=vec::len<bytes::Buffer>(roots) || work.remaining>16 ||
        s.external!=0 || vec::len<bytes::Buffer>(scratch)!=0){return .err(.State);}
    if(s.closed){if(work.remaining==0){return .ok(true);}return .err(.State);}
    if(work.checked<16){
        discard check_drain_slot(work,s,roots,true)?;
        return .ok(false);
    }
    if(work.pending_extents!=0){
        discard check_pending_extent(work,s,roots)?;
        return .ok(false);
    }
    if(work.remaining!=0){
        discard retire_drain_root(work,s,roots)?;
        return .ok(false);
    }
    if(work.accounted!=0 || work.occupied!=0){return .err(.State);}
    discard check_usage(s,0)?;
    let usize released=switch(growth::release_metadata(metadata_charge(),ref mut s.ledger)){
        case .ok(v):{v}case .err(_):{return .err(.State);}
    };
    s.closed=true;return .ok(true);
}

// Native coordinator only: rename a shared-read Buffer binding without touching
// its actual backing, owner token, lease, serial or ledger. The frame MOVE pays
// for this bounded metadata work. Every failure precedes the one publication.
pub fn Result<usize,Error> rebind_read(ref mut State s,ref vec::Vec<bytes::Buffer> roots,
    ref vec::Vec<bytes::Buffer> scratch,usize serial,usize source,usize destination){
    let usize i=resolve_mode(s,roots,scratch,serial,source,false)?;
    if(source>=input_binding() || destination>=input_binding() || source==destination || !available(s,roots,destination)){return .err(.Binding);}
    let Row row=s.rows[i];
    let owners::Owner owner=switch(owners::describe(ref s.table,owners::Token{.slot=row.slot,.generation=row.generation})){
        case .ok(v):{v}case .err(_):{return .err(.State);}
    };
    if(!owner.reading){return .err(.State);}
    s.rows[i].binding=destination;return .ok(serial);
}
