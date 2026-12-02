module value_source_ops;
import value_ir as values;
import value_source_bindings as bindings;
import value_properties as properties;
import value_source_properties as source_properties;
import errors as errors;
import ir as ir;
import metadata_budget as budget;
import value_view_bindings as views;

pub struct Case { usize instruction; usize payload; }

fn errors::Error invalid(usize at){return errors::make(3,at);}
fn usize bit(usize id){let usize one=1;return one<<id;}
fn u8 byte(usize value){var u8 result=0;var usize i=0;while(i<value){result+=1;i+=1;}return result;}
// Validate the same monotonic ledger as bindings before any allocation/emission.
// Function ends are finalized by the caller after lowering the complete body.
pub fn Result<properties::Plan,errors::Error> preflight(ref values::Program unit,ref bindings::State state,usize at){
    var usize fuel=budget::unlimited();
    return preflight_with_budget(unit,state,at,0,ref mut fuel);
}
pub fn Result<properties::Plan,errors::Error> preflight_with_budget(ref values::Program unit,ref bindings::State state,
    usize at,usize deadline,ref mut usize fuel){
    let ref ir::Program body=ref unit.body;
    discard bindings::authenticate_with_budget(unit,state,at,deadline,fuel)?;
    let properties::Plan plan=source_properties::inspect_with_budget(ref unit.catalog,at,deadline,fuel)?;
    if(body.count>=256 || body.registers>128){return .err(errors::make(4,at));}
    let usize f=state.names.function;
    if(body.register_starts[f]>body.registers){
        return .err(invalid(at));}
    return .ok(plan);
}
fn Result<usize,errors::Error> live(ref values::Program unit,ref bindings::State state,usize id,usize at){
    if(id>=state.next || !values::slot(unit,id,state.names.function) || (state.live&bit(id))==0){
        return .err(invalid(at));}return .ok(id);
}
fn Result<usize,errors::Error> destination(ref properties::Plan plan,ref bindings::State state,usize exact_type,usize at){
    if(exact_type>=plan.count){return .err(invalid(at));}
    if(state.next==16){return .err(errors::make(4,at));}return .ok(state.next);
}
// ir::raw writes op before fallible byte conversions, and does not clear the
// reserved bytes. Here all operands/counts are admitted first; append cannot fail.
fn void append(ref mut values::Program unit,u8 op,usize dst,usize a,u8 b,usize at){
    let usize pc=unit.body.count;let usize start=pc*8;
    unit.body.code[start]=op;unit.body.code[start+1]=byte(dst);
    unit.body.code[start+2]=byte(a);unit.body.code[start+3]=b;
    unit.body.code[start+4]=0;unit.body.code[start+5]=0;
    unit.body.code[start+6]=0;unit.body.code[start+7]=0;
    unit.body.offsets[pc]=at;unit.body.count=pc+1;
}
pub fn Result<usize,errors::Error> record_op(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,usize exact,usize rec,usize child,u8 field,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard budget::visit(fuel,deadline,at)?;
    if(op==133 || op==135){
        discard destination(ref plan,state,exact,at)?;
        if(op==135){discard live(unit,state,rec,at)?;}
        let usize dst=bindings::define_admitted(unit,state,exact);
        append(unit,op,dst,if(op==133){0}else{rec},field,at);return .ok(dst);
    }
    discard live(unit,state,rec,at)?;discard live(unit,state,child,at)?;
    append(unit,134,rec,child,field,at);return .ok(rec);
}
pub fn Result<usize,errors::Error> array_fill(ref mut values::Program unit,ref mut bindings::State state,
    usize exact,usize reg,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard destination(ref plan,state,exact,at)?;
    discard budget::charge(fuel,2,at)?;
    let usize dst=bindings::define_admitted(unit,state,exact);
    append(unit,130,dst,reg,0,at);return .ok(dst);
}
pub fn Result<usize,errors::Error> array_read(ref mut values::Program unit,ref bindings::State state,
    usize array,usize index,u8 element,usize at,usize deadline,ref mut usize fuel){
    discard live(unit,state,array,at)?;
    if(unit.body.count>=256 || unit.body.registers>=128){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    let usize dst=unit.body.registers;unit.body.types[dst]=element;unit.body.registers+=1;
    append(unit,132,dst,array,byte(index),at);return .ok(dst);
}
pub fn Result<usize,errors::Error> array_store(ref mut values::Program unit,ref bindings::State state,
    usize array,usize index,usize reg,usize at,usize deadline,ref mut usize fuel){
    discard live(unit,state,array,at)?;
    if(unit.body.count>=256){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    append(unit,131,array,index,byte(reg),at);return .ok(array);
}
pub fn Result<usize,errors::Error> empty_buffer(ref mut values::Program unit,ref mut bindings::State state,usize exact_type,usize at){
    var usize fuel=budget::unlimited();
    return empty_buffer_with_budget(unit,state,exact_type,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> empty_buffer_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize exact_type,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard destination(ref plan,state,exact_type,at)?;
    if(unit.catalog.nodes[exact_type].kind!=4){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,2,at)?;
    let usize dst=bindings::define_admitted(unit,state,exact_type);
    append(unit,95,dst,0,0,at);
    return .ok(dst);
}
pub fn Result<usize,errors::Error> scalar_value(ref mut values::Program unit,ref mut bindings::State state,
    usize register,usize exact_type,usize at){
    var usize fuel=budget::unlimited();
    return scalar_value_with_budget(unit,state,register,exact_type,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> scalar_value_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize register,usize exact_type,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    let usize dst=destination(ref plan,state,exact_type,at)?;
    let properties::Node node=unit.catalog.nodes[exact_type];let usize f=state.names.function;
    if(node.kind!=1 || register>=unit.body.registers || register<unit.body.register_starts[f] ||
        unit.body.types[register]!=node.first || unit.body.slots[register] || unit.parameters[register]!=0 ||
        unit.body.array_parameters[register]!=0 || unit.body.record_parameters[register]!=0 ||
        unit.body.slice_parameters[register]!=0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    // The proof admits a fresh scalar slot. Scalar initialization has no Result obligation.
    unit.types[dst]=byte(exact_type+1);unit.functions[dst]=byte(f);
    append(unit,97,dst,register,0,at);
    state.next=dst+1;state.live|=bit(dst);
    return .ok(dst);
}
pub fn Result<usize,errors::Error> scalar_read(ref mut values::Program unit,ref mut bindings::State state,usize source,usize at){
    var usize fuel=budget::unlimited();
    return scalar_read_with_budget(unit,state,source,false,at,0,ref mut fuel);
}
// A consumed scalar cannot carry a Result obligation, a Buffer loan or a view root
// after authentication. Admit its read and drop together before writing either.
pub fn Result<usize,errors::Error> scalar_read_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize source,bool consume,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    let usize checked=live(unit,state,source,at)?;
    let properties::Node node=unit.catalog.nodes[values::type_id(unit,source)];
    if(node.kind!=1){return .err(invalid(at));}
    if(unit.body.registers==128){return .err(errors::make(4,at));}
    let usize dst=unit.body.registers;
    if(unit.body.types[dst]!=0 || unit.body.slots[dst] || unit.parameters[dst]!=0 ||
        unit.body.array_parameters[dst]!=0 || unit.body.record_parameters[dst]!=0 ||
        unit.body.slice_parameters[dst]!=0){return .err(invalid(at));}
    if(consume && unit.body.count==255){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    if(consume){discard budget::charge(fuel,1,at)?;}
    append(unit,96,dst,source,0,at);unit.body.types[dst]=node.first;unit.body.registers=dst+1;
    if(consume){
        append(unit,90,source,0,0,at);
        state.live^=bit(source);
    }
    return .ok(dst);
}
// A predicate allocates only an ordinary bool register. Whole-wrapper liveness,
// including active/inactive Buffer alternatives, is unchanged on every path.
pub fn Result<usize,errors::Error> tag_test(ref mut values::Program unit,ref mut bindings::State state,
    usize source,u8 variant,usize at){
    var usize fuel=budget::unlimited();
    return tag_test_with_budget(unit,state,source,variant,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> tag_test_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize source,u8 variant,usize at,usize deadline,ref mut usize fuel){
    discard preflight_with_budget(unit,state,at,deadline,fuel)?;
    let usize checked=live(unit,state,source,at)?;
    let properties::Node node=unit.catalog.nodes[values::type_id(unit,source)];
    if((node.kind!=5 && node.kind!=6) || variant>1){return .err(invalid(at));}
    if(unit.body.registers==128){return .err(errors::make(4,at));}
    let usize dst=unit.body.registers;
    if(unit.body.types[dst]!=0 || unit.body.slots[dst] || unit.parameters[dst]!=0 ||
        unit.body.array_parameters[dst]!=0 || unit.body.record_parameters[dst]!=0 ||
        unit.body.slice_parameters[dst]!=0){return .err(invalid(at));}
    discard admit_payload(state,source,false,at,deadline,fuel)?;
    bindings::handle_admitted(unit,state,source,false);
    append(unit,98,dst,source,variant,at);unit.body.types[dst]=2;unit.body.registers=dst+1;
    return .ok(dst);
}
// Charge a move's view-pin scan before touching either slot or IR.
fn Result<usize,errors::Error> admit_payload(ref bindings::State state,usize id,bool moved,
    usize at,usize deadline,ref mut usize fuel){
    if(((state.reads|state.writes)&bit(id))!=0){return .err(invalid(at));}
    if(moved){
        if((state.loop_roots&bit(id))!=0){return .err(invalid(at));}
        discard budget::visit(fuel,deadline,at)?;
        discard budget::charge(fuel,15,at)?;
        if(views::pinned(ref state.views,id)){return .err(invalid(at));}
    }
    return budget::visit(fuel,deadline,at);
}

fn Result<bool,errors::Error> tag_payload(ref values::Program unit,ref bindings::State state,
    ref properties::Plan plan,usize exact_type,usize payload,u8 variant,usize at,usize deadline,ref mut usize fuel){
    let properties::Node node=unit.catalog.nodes[exact_type];
    if((node.kind!=5 && node.kind!=6) || variant>1){return .err(invalid(at));}
    if(node.kind==5 && variant==0){
        if(payload!=16){return .err(invalid(at));}
        discard budget::visit(fuel,deadline,at)?;
        return .ok(false);
    }
    discard live(unit,state,payload,at)?;
    let usize child=if(variant==1){node.first as usize}else{node.second as usize};
    if(values::type_id(unit,payload)!=child){return .err(invalid(at));}
    let bool moved=!plan.properties[child].copyable;
    discard admit_payload(state,payload,moved,at,deadline,fuel)?;
    return .ok(moved);
}

// Option.none uses payload16 in lowering and a0 in IR. Copyable payloads
// remain live until the caller drops its anonymous value.
fn void publish_tag(ref mut values::Program unit,ref mut bindings::State state,
    usize dst,usize payload,u8 variant,bool moved,usize at){
    if(payload!=16){bindings::handle_admitted(unit,state,payload,moved);}
    append(unit,91,dst,if(payload==16){0}else{payload},variant,at);
}
pub fn Result<usize,errors::Error> tag(ref mut values::Program unit,ref mut bindings::State state,
    usize exact_type,usize payload,u8 variant,usize at){
    var usize fuel=budget::unlimited();
    return tag_with_budget(unit,state,exact_type,payload,variant,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> tag_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize exact_type,usize payload,u8 variant,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard destination(ref plan,state,exact_type,at)?;
    let bool moved=tag_payload(unit,state,ref plan,exact_type,payload,variant,at,deadline,fuel)?;
    let usize dst=bindings::define_admitted(unit,state,exact_type);
    publish_tag(unit,state,dst,payload,variant,moved,at);
    return .ok(dst);
}

// Initialize a Dead destination without allocating a fresh slot.
pub fn Result<usize,errors::Error> tag_into(ref mut values::Program unit,ref mut bindings::State state,
    usize dst,usize payload,u8 variant,usize at){
    var usize fuel=budget::unlimited();
    return tag_into_with_budget(unit,state,dst,payload,variant,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> tag_into_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize dst,usize payload,u8 variant,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    if(dst>=state.next || !values::slot(unit,dst,state.names.function) ||
        ((state.live|state.maybe)&bit(dst))!=0){return .err(invalid(at));}
    let bool moved=tag_payload(unit,state,ref plan,values::type_id(unit,dst),payload,variant,at,deadline,fuel)?;
    publish_tag(unit,state,dst,payload,variant,moved,at);
    bindings::initialize_admitted(unit,state,dst);
    return .ok(dst);
}

// Select the matching compiler path. The caller keeps the entry snapshot for
// the mismatch block and explicitly drops any surviving copyable subject.
pub fn Result<Case,errors::Error> case_value(ref mut values::Program unit,ref mut bindings::State state,
    usize source,u8 variant,usize at){
    var usize fuel=budget::unlimited();
    return case_value_with_budget(unit,state,source,variant,at,0,ref mut fuel);
}
pub fn Result<Case,errors::Error> case_value_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize source,u8 variant,usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=preflight_with_budget(unit,state,at,deadline,fuel)?;
    discard live(unit,state,source,at)?;
    let usize exact_type=values::type_id(unit,source);
    let properties::Node node=unit.catalog.nodes[exact_type];
    if((node.kind!=5 && node.kind!=6) || variant>1){return .err(invalid(at));}
    let bool none=node.kind==5 && variant==0;
    let usize child=if(variant==1){node.first as usize}else{node.second as usize};
    if(!none){discard destination(ref plan,state,child,at)?;}
    let bool moved=!plan.properties[exact_type].copyable;
    discard admit_payload(state,source,moved,at,deadline,fuel)?;
    let usize payload=if(none){16}else{bindings::define_admitted(unit,state,child)};
    let usize instruction=unit.body.count;
    bindings::handle_admitted(unit,state,source,moved);
    append(unit,92,if(none){0}else{payload},source,variant,at);
    return .ok(Case{.instruction=instruction,.payload=payload});
}
// A forward block may not have been emitted yet (including target == count).
// Final independent admission still requires an in-function instruction target.
pub fn Result<usize,errors::Error> patch_case(ref mut values::Program unit,usize instruction,usize target,usize at){
    if(unit.body.count>256 || instruction>=unit.body.count || target<=instruction || target>=256){
        return .err(invalid(at));}
    if(unit.body.code[instruction*8]!=92){return .err(invalid(at));}
    unit.body.code[instruction*8+4]=byte(target);return .ok(instruction);
}
