module value_buffer_source_ops;
import value_ir as values;
import value_source_bindings as bindings;
import value_source_ops as ops;
import value_properties as properties;
import value_view_bindings as views;
import errors as errors;
import ir as ir;
import metadata_budget as budget;

// Private lowering only. The parser closes argument loans and checks receiver
// references/lifetimes before calling; these helpers never manufacture loans.
fn errors::Error invalid(usize at){return errors::make(3,at);}
fn usize bit(usize id){let usize one=1;return one<<id;}
fn u8 byte(usize value){var u8 result=0;var usize i=0;while(i<value){result+=1;i+=1;}return result;}
fn Result<usize,errors::Error> live_buffer(ref values::Program unit,ref bindings::State state,usize id,usize at){
    let usize one=1;
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        (state.live&(one<<id))==0 || unit.catalog.nodes[values::type_id(unit,id)].kind!=4){
        return .err(invalid(at));}return .ok(id);
}
// A view selects one concrete authenticated root. Its static alternatives may
// be absent on other CFG edges; ordinary Buffer receivers still require Live.
fn Result<usize,errors::Error> possible_buffer(ref values::Program unit,ref bindings::State state,usize id,usize at){
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        ((state.live|state.maybe)&bit(id))==0 || unit.catalog.nodes[values::type_id(unit,id)].kind!=4){
        return .err(invalid(at));}return .ok(id);
}
fn Result<usize,errors::Error> scalar_register(ref values::Program unit,ref bindings::State state,usize id,u8 tag,usize at){
    let ref ir::Program ir_body=ref unit.body;
    if(id>=ir_body.registers || id<ir_body.register_starts[state.names.function] ||
        ir_body.types[id]!=tag || ir_body.slots[id] || unit.parameters[id]!=0 ||
        ir_body.array_parameters[id]!=0 || ir_body.record_parameters[id]!=0 ||
        ir_body.slice_parameters[id]!=0){return .err(invalid(at));}return .ok(id);
}
// All counts/operands and destination cells are checked before publication.
// Unlike ir::raw, this append cannot fail after touching the instruction bytes.
fn void append(ref mut values::Program unit,u8 op,usize dst,usize a,usize b,usize at){
    let usize pc=unit.body.count;let usize start=pc*8;
    unit.body.code[start]=op;unit.body.code[start+1]=byte(dst);
    unit.body.code[start+2]=byte(a);unit.body.code[start+3]=byte(b);
    unit.body.code[start+4]=0;unit.body.code[start+5]=0;
    unit.body.code[start+6]=0;unit.body.code[start+7]=0;
    unit.body.offsets[pc]=at;unit.body.count=pc+1;
}
pub fn Result<usize,errors::Error> scalar(ref mut values::Program unit,ref bindings::State state,
    u8 op,usize buffer,usize index,usize at){
    var usize fuel=budget::unlimited();
    return scalar_with_budget(unit,state,op,buffer,index,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> scalar_with_budget(ref mut values::Program unit,ref bindings::State state,
    u8 op,usize buffer,usize index,usize at,usize deadline,ref mut usize fuel){
    discard ops::preflight_with_budget(unit,state,at,deadline,fuel)?;
    if(op!=99 && op!=100){return .err(invalid(at));}
    let usize receiver=live_buffer(unit,state,buffer,at)?;
    if((state.writes&bit(buffer))!=0){return .err(invalid(at));}
    if(op==99){if(index!=0){return .err(invalid(at));}}
    else{let usize checked=scalar_register(unit,state,index,12,at)?;}
    if(unit.body.registers==128){return .err(errors::make(4,at));}
    let usize dst=unit.body.registers;
    if(!empty_register(unit,dst)){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    emit_scalar(unit,op,dst,buffer,index,at);
    return .ok(dst);
}
fn bool empty_register(ref values::Program unit,usize dst){
    return unit.body.types[dst]==0 && !unit.body.slots[dst] && unit.parameters[dst]==0 &&
        unit.body.array_parameters[dst]==0 && unit.body.record_parameters[dst]==0 &&
        unit.body.slice_parameters[dst]==0;
}
fn void emit_scalar(ref mut values::Program unit,u8 op,usize dst,usize buffer,usize index,usize at){
    append(unit,op,dst,buffer,index,at);
    unit.body.types[dst]=if(op==99){12}else{10};unit.body.registers=dst+1;
}
// Prove all destinations before the source layer ends its temporary loan.
pub fn Result<usize,errors::Error> whole_view_destination(ref values::Program unit,ref bindings::State state,
    usize owner,usize at,usize deadline,ref mut usize fuel){
    discard ops::preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard live_buffer(unit,state,owner,at)?;
    if((state.writes&bit(owner))!=0){return .err(invalid(at));}
    let usize lo=unit.body.registers;
    if(unit.body.count>253 || lo>126 || unit.body.constant_count>=128){return .err(errors::make(4,at));}
    if(!empty_register(unit,lo) || !empty_register(unit,lo+1)){return .err(invalid(at));}
    return views::free_with_budget(ref state.views,at,deadline,fuel);
}
// The three writes fit the preflight above. Zero fits usize and every
// instruction operand fits in u8.
pub fn Result<usize,errors::Error> emit_whole_view(ref mut values::Program unit,ref mut bindings::State state,
    usize dst,usize owner,usize at){
    let usize lo=ir::integer(ref mut unit.body,0,12,at)?;
    let usize hi=lo+1;
    emit_scalar(unit,99,hi,owner,0,at);
    views::emit_begin(unit,ref mut state.views,dst,owner,lo,hi,at);
    return .ok(dst);
}
// No value destination: return the emitted instruction index.
pub fn Result<usize,errors::Error> write(ref mut values::Program unit,ref bindings::State state,
    usize buffer,usize index,usize value,usize at){
    var usize fuel=budget::unlimited();
    return write_with_budget(unit,state,buffer,index,value,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> write_with_budget(ref mut values::Program unit,ref bindings::State state,
    usize buffer,usize index,usize value,usize at,usize deadline,ref mut usize fuel){
    discard ops::preflight_with_budget(unit,state,at,deadline,fuel)?;
    let usize receiver=live_buffer(unit,state,buffer,at)?;
    if(((state.reads|state.writes)&bit(buffer))!=0){return .err(invalid(at));}
    let usize checked_index=scalar_register(unit,state,index,12,at)?;
    let usize checked_value=scalar_register(unit,state,value,10,at)?;
    discard budget::visit(fuel,deadline,at)?;
    let usize pc=unit.body.count;append(unit,101,buffer,index,value,at);return .ok(pc);
}
pub fn Result<usize,errors::Error> grow(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,usize exact_result,usize buffer,usize argument,usize at){
    var usize fuel=budget::unlimited();
    return grow_with_budget(unit,state,op,exact_result,buffer,argument,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> grow_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,usize exact_result,usize buffer,usize argument,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=ops::preflight_with_budget(unit,state,at,deadline,fuel)?;
    if((op<102 || op>104) && op!=112 || exact_result>=plan.count){return .err(invalid(at));}
    let usize receiver=live_buffer(unit,state,buffer,at)?;
    if(((state.reads|state.writes)&bit(buffer))!=0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,15,at)?;
    if(views::pinned(ref state.views,buffer)){return .err(invalid(at));}
    let properties::Node result=unit.catalog.nodes[exact_result];
    if(result.kind!=6){return .err(invalid(at));}
    let properties::Node success=unit.catalog.nodes[result.first as usize];
    let properties::Node failure=unit.catalog.nodes[result.second as usize];
    if(success.kind!=1 || success.first!=12 || (failure.kind!=7 && (failure.kind!=1 || failure.first!=10))){return .err(invalid(at));}
    if(op==104){
        if(buffer==argument){return .err(invalid(at));}
        let usize source=live_buffer(unit,state,argument,at)?;
        if((state.writes&bit(argument))!=0){return .err(invalid(at));}
    }else if(op==112){
        let usize roots=views::roots(ref state.views,argument,at)?;
        let usize locals=views::local_roots(ref state.views,argument);var usize i=0;
        while(i<16){
            discard budget::visit(fuel,deadline,at)?;
            if((locals&bit(i))!=0){
                discard possible_buffer(unit,state,i,at)?;
                if(i==buffer || (state.writes&bit(i))!=0){return .err(invalid(at));}
            }
            i+=1;
        }
    }else{let usize checked=scalar_register(unit,state,argument,if(op==102){10}else{12},at)?;}
    if(state.next==16){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,2,at)?;
    let usize dst=bindings::define_admitted(unit,state,exact_result);
    append(unit,op,dst,buffer,argument,at);
    return .ok(dst);
}
