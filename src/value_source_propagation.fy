module value_source_propagation;
import value_ir as values;
import value_source_bindings as bindings;
import value_source_control as branches;
import value_source_ops as ops;
import ir as ir;
import locals as locals;
import errors as errors;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;
import value_view_bindings as views;

pub struct Expanded { usize payload; usize exact; }
fn usize function(ref bindings::State state){let ref locals::Table names=ref state.names;return names.function;}

fn Result<usize,errors::Error> propagated_type(ref values::Program unit,usize operand,usize result_type,usize at){
    if(operand>=unit.catalog.count){return .err(errors::make(3,at));}
    let u8 family=unit.catalog.nodes[operand].kind;
    if((family!=5 && family!=6) || unit.catalog.nodes[result_type].kind!=family ||
        (family==6 && unit.catalog.nodes[operand].second!=unit.catalog.nodes[result_type].second)){
        return .err(errors::make(3,at));
    }
    return .ok(unit.catalog.nodes[operand].first as usize);
}

// A terminal operand can supply a declared type for diagnostics without
// creating a wrapper value or a failure payload.
pub fn Result<usize,errors::Error> terminal(ref values::Program unit,usize operand,usize result_type,usize at){
    if(result_type>=unit.catalog.count){return .err(errors::make(3,at));}
    if(operand!=64){return propagated_type(unit,operand,result_type,at);}
    let u8 kind=unit.catalog.nodes[result_type].kind;
    if(kind!=5 && kind!=6){return .err(errors::make(3,at));}
    return .ok(64);
}

// Return cleanup includes anonymous captures/constructor children, not just
// lexical bindings. RETURN consumes even a copyable keep; 16 means no value.
// Admit all cleanup before recording exit effects or emitting any DROP.
fn Result<usize,errors::Error> preflight_finish(ref values::Program unit,
    ref bindings::State state,usize keep,usize at){
    let usize checked=bindings::require_handled(unit,state,keep,at)?;
    let ref locals::Table names=ref state.names;
    let usize one=1;var usize seen=0;var usize i=0;
    while(i<names.count){if(state.bindings[i]!=0){
        let usize id=(state.bindings[i] as usize)-1;
        if(id>=state.next || !values::slot(unit,id,names.function) || !bindings::storage_name(names.registers[i],i,id) ||
            (seen&(one<<id))!=0){return .err(errors::make(3,at));}seen|=one<<id;
    }i+=1;}
    var usize drops=0;i=0;while(i<state.next){
        if(i!=keep && ((state.live|state.maybe)&(one<<i))!=0){drops+=1;}i+=1;
    }
    let ref ir::Program body=ref unit.body;
    let usize closes=views::count(ref state.views);
    if(body.count>256 || closes>256-body.count || drops>256-body.count-closes){return .err(errors::make(4,at));}
    return .ok(checked);
}
pub fn Result<usize,errors::Error> finish_function(ref mut values::Program unit,
    ref mut bindings::State state,usize keep,usize at){
    var usize fuel=budget::unlimited();
    return finish_function_with_budget(unit,state,keep,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> finish_function_with_budget(ref mut values::Program unit,
    ref mut bindings::State state,usize keep,usize at,usize deadline,ref mut usize fuel){
    discard budget::prepay_until(fuel,deadline,at)?;
    if(state.next>16){return .err(errors::make(3,at));}
    let usize admitted=preflight_finish(unit,state,keep,at)?;
    // This reached function exit cannot repeat. Only terminal cleanup releases
    // all loop protection; ordinary DROP rejects a still-protected seed.
    state.loop_roots=0;
    state.reads=0;state.writes=0;
    let usize closed=bindings::close_views_with_budget(unit,state,at,deadline,fuel)?;
    discard budget::prepay_until(fuel,deadline,at)?;
    let usize checked=bindings::check_exit(unit,state,keep,at)?;
    let usize f=function(state);
    var usize id=state.next;while(id!=0){id-=1;
        if(id!=keep && unit.functions[id] as usize==f){
            discard budget::prepay_until(fuel,deadline,at)?;
            let usize dropped=bindings::drop(unit,state,id,at)?;
        }
    }
    if(keep!=16){
        discard budget::prepay_until(fuel,deadline,at)?;
        discard bindings::consume(unit,state,keep,at)?;
    }
    if(deadline==0 && *fuel==budget::unlimited()){return bindings::leave_scope(unit,state,0,at);}
    // At this point all views are closed and all slots are Dead. The final
    // lexical pass fits one batch and retains its internal deadline checks.
    var usize batch=budget::prepay_until(fuel,deadline,at)?;
    return bindings::leave_scope_with_budget(unit,state,0,at,deadline,ref mut batch);
}
// Return cleanup may spend the last unit or cross the deadline. Admit
// the instruction separately before publishing it to the compile candidate.
pub fn Result<usize,errors::Error> emit_return_with_budget(ref mut ir::Program body,
    u8 opcode,usize operand,usize at,usize deadline,ref mut usize fuel){
    discard budget::visit(fuel,deadline,at)?;
    return ir::raw(body,opcode,0,operand,0,at);
}
fn usize position(ref values::Program unit){let ref ir::Program body=ref unit.body;return body.count;}

fn Result<Expanded,errors::Error> expand(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,usize subject,usize result_type,usize exact,usize at,
    usize deadline,usize working,ref mut branches::Meter meter){
    let usize entry=branches::save_with_budget(paths,state,at,deadline,working,meter)?;
    let ops::Case success=ops::case_value_with_budget(unit,state,subject,1,at,deadline,ref mut meter.fuel)?;
    // A whole-copyable anonymous subject survives CASE. A moved one is already
    // Dead, so the same idempotent DROP handles both ownership classes.
    let usize dropped=bindings::drop_with_budget(unit,state,subject,at,deadline,ref mut meter.fuel)?;
    let usize continuing=branches::save_with_budget(paths,state,at,deadline,working,meter)?;
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    let usize jump=ir::raw(ref mut unit.body,19,0,0,0,at)?;

    let usize reset=branches::select_with_budget(unit,state,paths,entry,at,deadline,ref mut meter.fuel)?;
    let usize failure_start=position(unit);
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    let usize patched=ops::patch_case(unit,success.instruction,failure_start,at)?;
    let ops::Case failure=ops::case_value_with_budget(unit,state,subject,0,at,deadline,ref mut meter.fuel)?;
    let usize released=bindings::drop_with_budget(unit,state,subject,at,deadline,ref mut meter.fuel)?;
    let usize returned=ops::tag_with_budget(unit,state,result_type,failure.payload,0,at,deadline,ref mut meter.fuel)?;
    let usize cleaned=finish_function_with_budget(unit,state,returned,at,deadline,ref mut meter.fuel)?;
    let usize terminal=emit_return_with_budget(ref mut unit.body,94,returned,at,deadline,ref mut meter.fuel)?;
    // The mismatch instruction and its incoming CASE are published together.
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::charge(ref mut meter.fuel,2,at)?;
    let usize fail=ir::raw(ref mut unit.body,25,0,0,0,at)?;
    let usize canonical=ops::patch_case(unit,failure.instruction,fail,at)?;

    // Only CASE's separately reached successful edge can restore these names
    // and live bits. select keeps the global allocation high-water mark.
    let usize selected=branches::select_with_budget(unit,state,paths,continuing,at,deadline,ref mut meter.fuel)?;
    let usize continuation=position(unit);
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    let usize skipped=ir::patch(ref mut unit.body,jump,continuation,at)?;
    return .ok(Expanded{.payload=success.payload,.exact=exact});
}

// subject is an already captured, once-evaluated anonymous value. result_type
// is the enclosing declared canonical zero-based wrapper node; 64 is invalid.
// Success types may differ, but Result errors must have the identical node ID.
// This emits existing instructions only; publication is not multi-op atomic.
pub fn Result<Expanded,errors::Error> lower(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,usize subject,usize result_type,usize at){
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    return lower_with_budget(unit,state,paths,subject,result_type,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<Expanded,errors::Error> lower_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,usize subject,usize result_type,usize at,usize deadline,usize working,ref mut branches::Meter meter){
    let usize f=function(state);
    if(f>=16 || f>=unit.body.function_count || unit.body.function_count>16 ||
        state.next>16 || subject>=state.next || !values::slot(unit,subject,f) ||
        unit.catalog.count>64 || result_type>=unit.catalog.count){return .err(errors::make(3,at));}
    let usize anchor=unit.results[f] as usize;
    if(anchor==0 || anchor>state.next || !values::slot(unit,anchor-1,f) ||
        values::type_id(unit,anchor-1)!=result_type || unit.body.return_types[f]!=0){
        return .err(errors::make(3,at));
    }
    let usize one=1;
    if((state.live&(one<<subject))==0){return .err(errors::make(3,at));}
    let usize operand=values::type_id(unit,subject);
    let usize exact=propagated_type(unit,operand,result_type,at)?;
    let usize mark=branches::mark(paths);
    // Scoped snapshots are released on either outcome; callers still discard
    // the whole Program/State candidate if any instruction emission failed.
    return switch(expand(unit,state,paths,subject,result_type,exact,at,deadline,working,meter)){
        case .ok(value):{
            switch(branches::release_with_budget(paths,mark,at,deadline,ref mut meter.fuel)){
                case .ok(_):{.ok(value)}
                case .err(error):{let usize freed=branches::release(paths,mark,at)?;.err(error)}
            }
        }
        case .err(error):{let usize freed=branches::release(paths,mark,at)?;.err(error)}
    };
}
