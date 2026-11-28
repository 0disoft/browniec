module value_source_boolean;
import value_ir as values;
import value_source_bindings as bindings;
import value_source_control as branches;
import value_source_loops as looping;
import ir as ir;
import errors as errors;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;

// Short-circuit edges preserve argument loans and normalize conditional moves
// through the same independently verified joins as if/switch expressions.
pub struct Pending { usize slot; usize guard; usize entry; usize pool; }

fn Result<usize,errors::Error> admit_ir(ref mut usize fuel,usize work,usize at,usize deadline){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return budget::charge(fuel,work,at);
}
pub fn Result<Pending,errors::Error> begin(ref mut values::Program unit,ref bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,u8 operation,usize left,usize at){
    var usize fuel=budget::unlimited();
    return begin_with_budget(unit,state,paths,operation,left,at,0,budget::unlimited(),ref mut fuel);
}
pub fn Result<Pending,errors::Error> begin_with_budget(ref mut values::Program unit,ref bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,u8 operation,usize left,usize at,usize deadline,usize working,ref mut usize fuel){
    if((operation!=132 && operation!=133) || left>=unit.body.registers ||
        unit.body.types[left]!=2){return .err(errors::make(3,at));}
    if(unit.body.registers>=128 || unit.body.count>254){return .err(errors::make(4,at));}
    discard admit_ir(fuel,3,at,deadline)?;
    let usize pool=branches::mark(paths);
    let usize entry=branches::save_with_budget(paths,state,at,deadline,working,fuel)?;
    let usize slot=ir::slot(ref mut unit.body,2,at)?;
    let usize stored=ir::raw(ref mut unit.body,18,slot,left,0,at)?;
    let usize guard=ir::raw(ref mut unit.body,if(operation==132){20}else{21},0,left,0,at)?;
    return .ok(Pending{.slot=slot,.guard=guard,.entry=entry,.pool=pool});
}
pub fn Result<usize,errors::Error> finish(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,Pending pending,
    usize right,usize at,usize deadline,usize working,ref mut usize fuel){
    if(right>=unit.body.registers || unit.body.types[right]!=2){return .err(errors::make(3,at));}
    if(unit.body.count>254){return .err(errors::make(4,at));}
    discard admit_ir(fuel,2,at,deadline)?;
    let usize stored=ir::raw(ref mut unit.body,18,pending.slot,right,0,at)?;
    let usize jump=ir::raw(ref mut unit.body,19,0,0,0,at)?;
    let branches::Exit evaluated=branches::capture_with_budget(paths,state,false,jump,at,deadline,working,fuel)?;
    return join(unit,state,paths,flow,pending,ref evaluated,at,deadline,working,fuel);
}
pub fn Result<usize,errors::Error> finish_terminal(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,Pending pending,
    usize at,usize deadline,usize working,ref mut usize fuel){
    let branches::Exit evaluated=branches::capture_with_budget(paths,state,true,0,at,deadline,working,fuel)?;
    return join(unit,state,paths,flow,pending,ref evaluated,at,deadline,working,fuel);
}
fn Result<usize,errors::Error> join(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,Pending pending,
    ref branches::Exit evaluated,usize at,usize deadline,usize working,ref mut usize fuel){
    let usize selected=branches::select_with_budget(unit,state,paths,pending.entry,at,deadline,fuel)?;
    if(unit.body.count>=256){return .err(errors::make(4,at));}
    discard admit_ir(fuel,2,at,deadline)?;
    let usize target=unit.body.count;let usize patched=ir::patch(ref mut unit.body,pending.guard,target,at)?;
    let usize skip=ir::raw(ref mut unit.body,19,0,0,0,at)?;
    let branches::Exit skipped=branches::capture_with_budget(paths,state,false,skip,at,deadline,working,fuel)?;
    let bool joined=branches::join_with_budget(unit,state,paths,evaluated,ref skipped,at,deadline,working,fuel)?;
    let usize freed=looping::release_with_budget(paths,flow,pending.pool,at,deadline,fuel)?;
    discard budget::visit(fuel,deadline,at)?;
    return ir::emit(ref mut unit.body,17,pending.slot,0,at);
}
