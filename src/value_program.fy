module value_program;
import value_ir as values;
import verifier as verifier;
import value_frame_layout as frames;
import array_list_vm as lists;
import place_dispatch as places;
import slice_reborrow_ir as reborrows;
import errors as errors;
import ir as ir;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;

pub struct Error { bool layout; errors::Error code; }
pub struct Scratch { lists::Requirement list; places::Requirement place; }
// Private fields seal one independently proved code/layout/loan snapshot. The
// resource is single-owned; its only projections are immutable borrows.
resource Snapshot {
    values::Program code; frames::Plan layout; reborrows::Sites loans; Scratch scratch; bool scalar_entry; bool compact;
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
fn Result<reborrows::Sites,Error> inspect(ref values::Program unit,bool input,bool buffer,usize deadline,ref mut usize fuel){
    return switch(verifier::inspect_value_profile(unit,input,buffer,deadline,fuel)){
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
    return retain_profile(unit,input,false,deadline,publication_work,fuel);
}
pub fn Result<Program,Error> retain_buffer_output(ref values::Program unit,bool input){
    var usize fuel=budget::unlimited();
    return retain_buffer_output_metered(unit,input,0,ref mut fuel);
}
pub fn Result<Program,Error> retain_buffer_output_metered(ref values::Program unit,bool input,
    usize deadline,ref mut usize fuel){
    // Prepay one metadata stage for the fixed snapshot at seal time.
    return retain_profile(unit,input,true,deadline,budget::limit(),fuel);
}
pub fn bool buffer_output(ref Program p){
    return present(p) && code(p).results[code(p).body.entry]!=0;
}
fn Result<Program,Error> retain_profile(ref values::Program unit,bool input,bool buffer,usize deadline,
    usize publication_work,ref mut usize fuel){
    let reborrows::Sites loans=inspect(unit,input,buffer,deadline,fuel)?;
    discard check_deadline(deadline)?;
    let ref ir::Program body=ref unit.body;
    let Scratch scratch=prepare_scratch(body,deadline,fuel)?;
    return switch(frames::retain_metered(ref unit.catalog,ref unit.types,
        ref unit.functions,body.function_count,deadline,fuel)){
        case .ok(layout):{seal(unit,layout,loans,scratch,false,deadline,publication_work,fuel)}
        case .err(e):{.err(frame_error(e))}
    };
}
pub fn Result<Program,Error> retain_eval_scalar(ref values::Program unit,u8 tag,usize deadline,
    usize publication_work,ref mut usize fuel){
    let EvalProof proof=prove_eval_scalar(unit,tag,deadline,fuel)?;
    return retain_proved_eval_i32(unit,proof,deadline,publication_work,fuel);
}

pub struct EvalProof { reborrows::Sites loans; }

pub fn Result<EvalProof,Error> prove_eval_i32(ref values::Program unit,usize deadline,ref mut usize fuel){
    return prove_eval_scalar(unit,1,deadline,fuel);
}
fn Result<EvalProof,Error> prove_eval_scalar(ref values::Program unit,u8 tag,usize deadline,ref mut usize fuel){
    let ref ir::Program body=ref unit.body;
    if(body.arrays.count!=0 || body.records.count!=0){
        return .err(Error{.layout=false,.code=errors::make(5,0)});
    }
    let reborrows::Sites loans=switch(verifier::inspect_eval_scalar(body,tag,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(Error{.layout=false,.code=e});}
    };
    return .ok(EvalProof{.loans=loans});
}

pub fn Result<Program,Error> retain_proved_eval_i32(ref values::Program unit,EvalProof proof,usize deadline,
    usize publication_work,ref mut usize fuel){
    let ref ir::Program body=ref unit.body;
    let Scratch scratch=prepare_scratch(body,deadline,fuel)?;
    return seal_proved_eval(unit,ref proof.loans,scratch,deadline,publication_work,fuel);
}

pub struct EvalStorageWork { lists::RequirementWork list; places::RequirementWork place; bool list_done; }
pub fn EvalStorageWork eval_storage_work(){
    return EvalStorageWork{.list=lists::requirement_work(),.place=places::requirement_work(),.list_done=false};
}

pub fn Result<bool,Error> advance_eval_storage(ref values::Program unit,ref mut EvalStorageWork work,usize deadline,
    ref mut usize fuel){
    if(!work.list_done){
        let bool done=switch(lists::advance_requirement(ref mut work.list,ref unit.body,deadline,fuel)){
            case .ok(v):{v}case .err(e):{return .err(Error{.layout=false,.code=e});}
        };
        work.list_done=done;
        return .ok(false);
    }
    return switch(places::advance_requirement(ref mut work.place,ref unit.body,deadline,fuel)){
        case .ok(done):{.ok(done)}case .err(e):{.err(Error{.layout=false,.code=e})}
    };
}

pub fn Result<Program,Error> seal_staged_eval(ref values::Program unit,ref reborrows::Sites loans,ref EvalStorageWork work,
    usize deadline,usize publication_work,ref mut usize fuel){
    let Scratch scratch=Scratch{.list=work.list.result,.place=places::requirement_result(ref work.place)};
    return seal_proved_eval(unit,loans,scratch,deadline,publication_work,fuel);
}

fn Result<Program,Error> seal_proved_eval(ref values::Program unit,ref reborrows::Sites loans,Scratch scratch,usize deadline,
    usize publication_work,ref mut usize fuel){
    let ref ir::Program body=ref unit.body;
    return switch(frames::retain_metered(ref unit.catalog,ref unit.types,
        ref unit.functions,body.function_count,deadline,fuel)){
        case .ok(layout):{seal(unit,layout,*loans,scratch,true,deadline,publication_work,fuel)}
        case .err(e):{.err(frame_error(e))}
    };
}
pub fn bool scalar_entry(ref Program p){
    return present(p) && vec::at<Snapshot>(ref p.snapshots,0).scalar_entry;
}
pub fn u8 scalar_kind(ref Program p){
    if(!scalar_entry(p)){return 0;}
    let ref ir::Program body=ref code(p).body;
    return body.return_types[body.entry];
}
fn Result<Scratch,Error> prepare_scratch(ref ir::Program body,usize deadline,ref mut usize fuel){
    let lists::Requirement list=switch(lists::requirement_with_compile_fuel(body,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(Error{.layout=false,.code=e});}
    };
    let places::Requirement place=switch(places::requirement_with_compile_fuel(body,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(Error{.layout=false,.code=e});}
    };
    return .ok(Scratch{.list=list,.place=place});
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
// Only called on immutable, verified scalar IR. Inspect at most 256 headers
// at seal. Any unfamiliar operation keeps the full context.
fn bool compact_leaf(ref ir::Program p){
    if(p.call_count!=0 || p.arrays.count!=0 || p.records.count!=0 ||
        p.registers==0 || p.registers>128 || p.count==0 || p.count>256){return false;}
    var usize pc=0;
    while(pc<p.count){
        let u8 op=p.code[pc*8];
        if(op==0 || op==9 || op>32){return false;}
        pc+=1;
    }
    return true;
}

pub fn bool compact_scalar(ref Program p){
    return present(p) && vec::at<Snapshot>(ref p.snapshots,0).compact;
}

fn Result<Program,Error> seal(ref values::Program unit,frames::Plan layout,reborrows::Sites loans,
    Scratch scratch,bool scalar_entry,usize deadline,usize publication_work,ref mut usize fuel){
    discard check_deadline(deadline)?;
    switch(budget::charge(fuel,publication_work,0)){
        case .ok(_):{}case .err(e):{return .err(Error{.layout=false,.code=e});}
    };
    var vec::Vec<Snapshot> snapshots=vec::empty<Snapshot>();
    if(!vec::reserve<Snapshot>(ref mut snapshots,1).is_ok){
        return .err(Error{.layout=false,.code=errors::make(15,0)});
    }
    discard check_deadline(deadline)?;
    switch(vec::push<Snapshot>(ref mut snapshots,Snapshot{.code=*unit,.layout=layout,.loans=loans,.scratch=scratch,
        .scalar_entry=scalar_entry,.compact=scalar_entry && compact_leaf(ref unit.body)})){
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
    return !scalar_entry(p) && body.arities[body.entry]==1;
}
pub fn ref frames::Plan layout(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.layout;
}
pub fn ref Scratch scratch(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.scratch;
}
pub fn ref reborrows::Sites loans(ref Program p){
    let ref Snapshot snapshot=vec::at<Snapshot>(ref p.snapshots,0);return ref snapshot.loans;
}
