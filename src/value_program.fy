module value_program;
import value_ir as values;
import verifier as verifier;
import value_frame_layout as frames;
import slice_reborrow_ir as reborrows;
import errors as errors;
import ir as ir;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;

pub struct Error { bool layout; errors::Error code; }
// Private fields seal one independently proved code/layout/loan snapshot. The
// resource is single-owned; its only projections are immutable borrows.
resource Snapshot {
    values::Program code; frames::Plan layout; reborrows::Sites loans;
    cleanup { }
}
// A single heap-owned snapshot keeps owning return values small on the native
// stack. Neither the vector nor its element has any external mutable projection.
pub resource Program { vec::Vec<Snapshot> snapshots; cleanup { } }

// The shared dispatcher also handles independently verified legacy IR, for
// which it uses an empty marker and never accesses typed projections.
pub fn Program absent(){return Program{.snapshots=vec::empty<Snapshot>()};}
pub fn bool present(ref Program p){return vec::len<Snapshot>(ref p.snapshots)==1;}

// No caller-supplied proof or runtime backing participates in admission. Typed
// instructions use the complete value verifier, without a legacy opcode gate.
// Finish the large verifier result before introducing owning return slots.
fn Result<reborrows::Sites,Error> inspect(ref values::Program unit,bool input,usize deadline,ref mut usize fuel){
    return switch(verifier::inspect_value_entry_metered(unit,input,deadline,fuel)){
        case .ok(proof):{.ok(proof.loans)}
        case .err(e):{.err(Error{.layout=false,.code=e})}
    };
}
pub fn Result<Program,Error> retain(ref values::Program unit){
    return retain_entry(unit,false);
}
pub fn Result<Program,Error> retain_input(ref values::Program unit){
    return retain_entry(unit,true);
}
pub fn Result<Program,Error> retain_entry(ref values::Program unit,bool input){
    return retain_entry_until(unit,input,0);
}
pub fn Result<Program,Error> retain_entry_until(ref values::Program unit,bool input,usize deadline){
    var usize fuel=budget::unlimited();
    return retain_entry_metered(unit,input,deadline,0,ref mut fuel);
}
fn Result<usize,Error> check_deadline(usize deadline){
    if(clock::expired(deadline)){
        return .err(Error{.layout=false,.code=errors::absent(errors::deadline_kind(),0)});
    }
    return .ok(0);
}
pub fn Result<Program,Error> retain_entry_metered(ref values::Program unit,bool input,usize deadline,
    usize publication_work,ref mut usize fuel){
    let reborrows::Sites loans=inspect(unit,input,deadline,fuel)?;
    discard check_deadline(deadline)?;
    // Frame derivation inspects at most 16 slots and aligns at most 16 functions.
    switch(budget::charge(fuel,32+publication_work,0)){
        case .ok(_):{}case .err(e):{return .err(Error{.layout=false,.code=e});}
    };
    let ref ir::Program body=ref unit.body;
    return switch(frames::retain_metered(ref unit.catalog,ref unit.types,
        ref unit.functions,body.function_count,deadline,fuel)){
        case .ok(layout):{seal(unit,layout,loans,deadline)}
        case .err(e):{.err(frame_error(e))}
    };
}
fn Error frame_error(frames::Error e){
    return switch(e){
        case .Deadline:{Error{.layout=false,.code=errors::absent(errors::deadline_kind(),0)}}
        case .Fuel:{Error{.layout=false,.code=errors::make(4,0)}}
        case .Metadata:{Error{.layout=true,.code=errors::make(5,0)}}
        case .Type:{Error{.layout=true,.code=errors::make(5,0)}}
        case .Layout:{Error{.layout=true,.code=errors::make(5,0)}}
    };
}
fn Result<Program,Error> seal(ref values::Program unit,frames::Plan layout,reborrows::Sites loans,usize deadline){
    discard check_deadline(deadline)?;
    var vec::Vec<Snapshot> snapshots=vec::empty<Snapshot>();
    if(!vec::reserve<Snapshot>(ref mut snapshots,1).is_ok){
        return .err(Error{.layout=false,.code=errors::make(15,0)});
    }
    discard check_deadline(deadline)?;
    switch(vec::push<Snapshot>(ref mut snapshots,Snapshot{.code=*unit,.layout=layout,.loans=loans})){
        case .ok(_):{}case .err(_):{return .err(Error{.layout=false,.code=errors::make(15,0)});}
    };
    discard check_deadline(deadline)?;
    return .ok(Program{.snapshots=snapshots});
}
pub fn ref values::Program code(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.code;
}
pub fn bool accepts_input(ref Program p){
    if(!present(p)){return false;}
    let ref ir::Program body=ref code(p).body;
    return body.arities[body.entry]==1;
}
pub fn ref frames::Plan layout(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.layout;
}
pub fn ref reborrows::Sites loans(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.loans;
}
