module value_source_functions;
import value_properties as properties;
import value_source_properties as source_properties;
import value_signature_source as signature;
import value_source_bindings as bindings;
import value_view_bindings as views;
import value_ir as values;
import functions as functions;
import locals as locals;
import argument_name_work as names;
import lexer as lexer;
import types as scalar;
import errors as errors;
import value_catalog_work as staged;
import metadata_budget as budget;
import runtime_clock as clock;

// Compile-only forward metadata. Entries are exact canonical node ID + 1;
// only a void result is zero; 66 denotes readonly ref u8[]. No runtime authority.
pub struct Plan { usize[16] results; usize[128] parameters; }
fn errors::Error invalid(usize at){return errors::make(3,at);}
fn Result<usize,errors::Error> reference(u8 element,u8 tag,usize length,u8 record,usize at){
    if(element!=10 || tag!=0 || length!=0 || record!=0){return .err(invalid(at));}
    return .ok(66);
}
fn Result<usize,errors::Error> result(ref properties::Catalog catalog,ref functions::Table signatures,usize f,usize deadline,ref mut usize fuel){
    let usize at=signatures.begins[f];
    if(signatures.return_slice_elements[f]!=0){
        let usize checked=reference(signatures.return_slice_elements[f],signatures.return_types[f],
            signatures.return_lengths[f],signatures.return_records[f],at)?;
        let usize input=signatures.return_slice_inputs[f] as usize;
        if(input==0 || input>signatures.arities[f] || input>8 || !functions::byte_view_parameter(signatures,f*8+input-1)){return .err(invalid(at));}
        return .ok(checked);
    }
    if(signatures.return_slice_inputs[f]!=0 || signatures.return_slice_candidates[f]!=0){return .err(invalid(at));}
    return exact(catalog,signatures.return_types[f],signatures.return_lengths[f],signatures.return_records[f],true,at,deadline,fuel);
}
fn Result<usize,errors::Error> parameter(ref properties::Catalog catalog,ref functions::Table signatures,usize p,usize deadline,ref mut usize fuel){
    if(functions::buffer_borrow(signatures,p)){
        return reference(10,signatures.param_types[p],signatures.param_lengths[p],signatures.param_records[p],signatures.param_begins[p]);
    }
    if(signatures.param_slices[p] && !functions::aggregate_borrow(signatures,p)){
        return reference(signatures.param_slice_elements[p],signatures.param_types[p],signatures.param_lengths[p],
            signatures.param_records[p],signatures.param_begins[p]);
    }
    if(signatures.param_slice_elements[p]!=0 && !functions::mutable_aggregate(signatures,p)){return .err(invalid(signatures.param_begins[p]));}
    return exact(catalog,signatures.param_types[p],signatures.param_lengths[p],signatures.param_records[p],false,signatures.param_begins[p],deadline,fuel);
}
fn Result<usize,errors::Error> inspected(ref properties::Catalog catalog,usize at){
    return switch(properties::inspect(catalog)){
        case .ok(p):{.ok(p.count)}case .err(e):{
            let u8 kind=switch(e){case .Metadata:{5}case .Type:{3}case .Depth:{4}case .Size:{4}};
            .err(errors::make(kind,at))
        }
    };
}
fn Result<usize,errors::Error> exact(ref properties::Catalog catalog,u8 tag,usize length,u8 record,
    bool result,usize at,usize deadline,ref mut usize fuel){
    if(tag==13 && result && length==0 && record==0){return .ok(0);}
    if(signature::typed(tag)){
        if(length!=0 || record!=0){return .err(invalid(at));}
        discard budget::visit(fuel,deadline,at)?;
        return .ok(signature::type_id(tag,catalog,at)?+1);
    }
    let u8 kind=if(record!=0){3}else if(length!=0){2}else{1};
    if((record!=0 && (tag!=0 || length!=0)) || (record==0 && !scalar::scalar(tag))){
        return .err(invalid(at));
    }
    let usize first=if(record!=0){(record as usize)-1}else{tag as usize};
    var usize i=0;while(i<catalog.count){
        discard budget::visit(fuel,deadline,at)?;
        let properties::Node n=catalog.nodes[i];
        if(n.kind==kind && n.first as usize==first && n.second==0 && n.extent==length){return .ok(i+1);}i+=1;
    }return .err(invalid(at));
}
pub fn Result<Plan,errors::Error> prepare_raw(ref properties::Catalog catalog,ref functions::Table signatures){
    let usize checked=inspected(catalog,0)?;
    var usize fuel=budget::unlimited();
    if(signatures.count>16){return .err(errors::make(4,0));}
    if(signatures.count==0 || signatures.entry>=signatures.count){return .err(invalid(0));}
    var Plan plan=Plan{.results=[0;16],.parameters=[0;128]};
    var usize f=0;while(f<16){
        if(f>=signatures.count){
            if(signatures.arities[f]!=0 || signatures.return_types[f]!=0 || signatures.return_lengths[f]!=0 ||
                signatures.return_records[f]!=0 || signatures.return_slice_elements[f]!=0){return .err(invalid(0));}
        }else{
            let usize at=signatures.begins[f];
            if(signatures.arities[f]>8){return .err(errors::make(4,at));}
            plan.results[f]=result(catalog,signatures,f,0,ref mut fuel)?;
        }
        var usize i=0;while(i<8){let usize p=f*8+i;
            if(f>=signatures.count || i>=signatures.arities[f]){
                if(signatures.param_types[p]!=0 || signatures.param_lengths[p]!=0 || signatures.param_records[p]!=0 ||
                    signatures.param_slices[p] || signatures.param_slice_elements[p]!=0){return .err(invalid(0));}
            }else{
                plan.parameters[p]=parameter(catalog,signatures,p,0,ref mut fuel)?;
            }i+=1;
        }f+=1;
    }
    discard functions::verify_main(signatures,signatures.entry)?;
    return .ok(plan);
}
// Values written below are bounded to <=128 by the small-header preflight.
fn u8 byte(usize value){var u8 result=0;var usize i=0;while(i<value){result+=1;i+=1;}return result;}
// The caller discards the whole compiler candidate if binding fails after
// preflight. Repeated header checks borrow the catalog and body until then.
struct Header { usize at; usize arity; usize result; usize needed; bool typed; }
struct Admission { Header header; usize parameter; u8 phase; }

fn Result<Header,errors::Error> header_shape(ref values::Program unit,ref bindings::State state,
    ref functions::Table signatures,ref Plan plan,usize f){
    if(signatures.count==0 || signatures.count>16 || f>=signatures.count ||
        signatures.entry>=signatures.count || unit.body.function_count!=signatures.count ||
        unit.body.entry!=signatures.entry){return .err(invalid(0));}
    let usize at=signatures.begins[f];let usize arity=signatures.arities[f];
    if(arity>8 || unit.body.registers>128 || state.next>16 || unit.body.count>256){return .err(errors::make(4,at));}
    if(arity>128-unit.body.registers){return .err(errors::make(4,at));}
    let usize selected=if(plan.results[f]==66){16+signatures.return_slice_inputs[f] as usize}else{0};
    if(state.names.count!=0 || state.live!=0 || state.maybe!=0 || state.reads!=0 || state.writes!=0 || views::count(ref state.views)!=0 || state.names.pending_places!=0 || unit.results[f] as usize!=selected){return .err(invalid(at));}
    if((f==0 && (unit.body.count!=0 || unit.body.registers!=0)) ||
        (f!=0 && (unit.body.ends[f-1]!=unit.body.count || unit.body.register_ends[f-1]!=unit.body.registers ||
            state.names.function!=f-1))){return .err(invalid(at));}
    return .ok(Header{.at=at,.arity=arity,.result=0,.needed=0,.typed=false});
}

fn Result<Header,errors::Error> header_result(ref values::Program unit,ref functions::Table signatures,
    ref Plan plan,usize f,Header header,usize deadline,ref mut usize fuel){
    let usize at=header.at;
    let usize exact=result(ref unit.catalog,signatures,f,deadline,fuel)?;
    if(exact!=plan.results[f]){return .err(invalid(at));}
    let bool borrowed=signatures.aggregate_results[f]!=0;
    let bool typed=!borrowed && exact!=0 && exact!=66 && unit.catalog.nodes[exact-1].kind!=1;
    let u8 tag=if(functions::selector_result(signatures,f)){12}else if(exact==0 || borrowed){13}else if(typed || exact==66){0}else{unit.catalog.nodes[exact-1].first};
    if(unit.body.return_types[f]!=tag){return .err(invalid(at));}
    return .ok(Header{.at=at,.arity=header.arity,.result=exact,.needed=if(typed){1}else{0},.typed=typed});
}

fn Result<bool,errors::Error> header_parameter(ref values::Program unit,ref u8[] source,
    ref functions::Table signatures,ref Plan plan,usize f,usize i,usize deadline,ref mut usize fuel){
    let usize p=f*8+i;let usize begin=signatures.param_begins[p];let usize end=signatures.param_ends[p];
    let usize encoded=parameter(ref unit.catalog,signatures,p,deadline,fuel)?;
    if(encoded!=plan.parameters[p]){return .err(invalid(begin));}
    if(!lexer::simple_with_budget(source,begin,end,deadline,fuel)? || locals::reserved(source[begin..end])){return .err(errors::make(2,begin));}
    if(names::prior_parameter_metered(source,signatures,f*8,p,deadline,fuel)?){return .err(invalid(begin));}
    let bool needs_slot=encoded!=66 && (unit.catalog.nodes[encoded-1].kind!=1 || functions::mutable_aggregate(signatures,p));
    let usize r=unit.body.registers+i;
    if(unit.parameters[r]!=0 || unit.body.types[r]!=0 || unit.body.slots[r] ||
        unit.body.array_parameters[r]!=0 || unit.body.record_parameters[r]!=0 || unit.body.slice_parameters[r]!=0){
        return .err(invalid(begin));}
    return .ok(needs_slot);
}

fn Result<Header,errors::Error> header_capacity(ref bindings::State state,Header header){
    if(header.needed>16-state.next){return .err(errors::make(4,header.at));}
    return .ok(header);
}

// Compare the same semantic checks in the original synchronous order.
fn Result<Header,errors::Error> header_raw(ref values::Program unit,ref bindings::State state,
    ref u8[] source,ref functions::Table signatures,ref Plan plan,usize f,ref mut usize fuel){
    var Header header=header_shape(unit,state,signatures,plan,f)?;
    discard inspected(ref unit.catalog,header.at)?;
    header=header_result(unit,signatures,plan,f,header,0,fuel)?;
    var usize i=0;while(i<header.arity){
        if(header_parameter(unit,source,signatures,plan,f,i,0,fuel)?){header.needed+=1;}
        i+=1;
    }
    return header_capacity(state,header);
}

fn Result<bool,errors::Error> advance_header(ref values::Program unit,ref bindings::State state,ref u8[] source,
    ref functions::Table signatures,ref Plan plan,usize f,ref mut Admission w,ref mut budget::State meter,
    usize deadline,ref mut usize fuel){
    if(w.phase==4){return .ok(true);}
    if(meter.last!=0 || !budget::admit(meter,4096,w.header.at)?){return .ok(false);}
    if(w.phase==0){
        w.header=header_shape(unit,state,signatures,plan,f)?;
        w.phase=1;
        return .ok(false);
    }
    if(w.phase==2){
        let Header header=w.header;
        w.header=header_result(unit,signatures,plan,f,header,deadline,fuel)?;
        w.phase=3;
        return .ok(false);
    }
    if(w.phase!=3){return .err(errors::make(5,w.header.at));}
    if(w.parameter==w.header.arity){
        let Header header=w.header;
        w.header=header_capacity(state,header)?;
        w.phase=4;
        return .ok(true);
    }
    if(header_parameter(unit,source,signatures,plan,f,w.parameter,deadline,fuel)?){w.header.needed+=1;}
    w.parameter+=1;
    return .ok(false);
}

fn Result<Header,errors::Error> header_staged(ref values::Program unit,ref bindings::State state,
    ref u8[] source,ref functions::Table signatures,ref Plan plan,usize f,usize deadline,ref mut usize fuel){
    var Admission w=Admission{.header=Header{.at=0,.arity=0,.result=0,.needed=0,.typed=false},.parameter=0,.phase=0};
    var budget::State meter=budget::empty();
    while(w.phase!=4){
        if(w.phase==1){
            discard source_properties::validate_signature_with_budget(ref unit.catalog,w.header.at,deadline,fuel)?;
            w.phase=2;
        }else{
            discard budget::reset(ref mut meter,w.header.at)?;
            discard advance_header(unit,state,source,signatures,plan,f,ref mut w,ref mut meter,deadline,fuel)?;
        }
    }
    return .ok(w.header);
}

// Parent installs all forward return tags before binding any function.
pub fn Result<usize,errors::Error> begin(ref mut values::Program unit,ref mut bindings::State state,
    ref u8[] source,ref functions::Table signatures,ref Plan plan,usize f){
    var usize fuel=budget::unlimited();
    let Header header=header_raw(unit,state,source,signatures,plan,f,ref mut fuel)?;
    return bind_header(unit,state,source,signatures,plan,f,header,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> begin_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref u8[] source,ref functions::Table signatures,ref Plan plan,usize f,usize deadline,ref mut usize fuel){
    let Header header=header_staged(unit,state,source,signatures,plan,f,deadline,fuel)?;
    return bind_header(unit,state,source,signatures,plan,f,header,deadline,fuel);
}

fn Result<usize,errors::Error> bind_header(ref mut values::Program unit,ref mut bindings::State state,
    ref u8[] source,ref functions::Table signatures,ref Plan plan,usize f,Header header,usize deadline,ref mut usize fuel){
    let usize at=header.at;let usize arity=header.arity;let usize result=header.result;let bool typed=header.typed;
    let usize entered=bindings::enter_function_with_budget(unit,state,f,at,deadline,fuel)?;
    let usize start=unit.body.registers;
    let usize code_start=unit.body.count;
    unit.body.starts[f]=code_start;unit.body.register_starts[f]=start;unit.body.arities[f]=arity;
    unit.body.registers=start+arity;var usize i=0;
    while(i<arity){let usize p=f*8+i;let usize r=start+i;let usize id=plan.parameters[p]-1;
        if(id==65){
            let usize view=views::formal_with_budget(unit,ref mut state.views,f,i,signatures.param_begins[p],deadline,fuel)?;
            let usize index=bindings::declare_view_with_budget(unit,state,source,signatures.param_begins[p],signatures.param_ends[p],view,false,deadline,fuel)?;
        }else if(unit.catalog.nodes[id].kind==1 && !functions::mutable_aggregate(signatures,p)){
            discard budget::visit(fuel,deadline,signatures.param_begins[p])?;
            let u8 parameter_tag=unit.catalog.nodes[id].first;
            unit.body.types[r]=parameter_tag;unit.body.slots[r]=false;
            let usize index=locals::declare(ref mut state.names,signatures.param_begins[p],signatures.param_ends[p],r,false)?;
            state.bindings[index]=0;
        }else{
            let usize slot=bindings::allocate_with_budget(unit,state,id,signatures.param_begins[p],deadline,fuel)?;
            discard bindings::initialize_with_budget(unit,state,slot,signatures.param_begins[p],deadline,fuel)?;
            let usize index=bindings::declare_with_budget(unit,state,source,signatures.param_begins[p],signatures.param_ends[p],slot,id,functions::mutable_aggregate(signatures,p),deadline,fuel)?;
            unit.body.types[r]=0;unit.body.slots[r]=false;unit.parameters[r]=byte(slot+1);
        }i+=1;
    }
    if(typed){let usize anchor=bindings::allocate_with_budget(unit,state,result-1,at,deadline,fuel)?;unit.results[f]=byte(anchor+1);}
    return .ok(f);
}
// Parent emits the terminal instruction/cleanup and clears all lexical names
// and live bits first. Finishing never rewinds the global typed-slot allocator.
pub fn Result<usize,errors::Error> finish(ref mut values::Program unit,ref bindings::State state,usize f,usize at){
    var usize fuel=budget::unlimited();
    return finish_with_budget(unit,state,f,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> finish_with_budget(ref mut values::Program unit,ref bindings::State state,
    usize f,usize at,usize deadline,ref mut usize fuel){
    if(unit.body.function_count==0 || unit.body.function_count>16 || f>=unit.body.function_count ||
        state.names.function!=f || state.names.count!=0 || state.names.pending_places!=0 || state.live!=0 || state.maybe!=0 || state.reads!=0 || state.writes!=0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,16,at)?;
    if(views::count(ref state.views)!=0){return .err(invalid(at));}
    if(unit.body.count>256 || unit.body.registers>128 || state.next>16){return .err(errors::make(4,at));}
    if(unit.body.count<=unit.body.starts[f] || unit.body.registers<unit.body.register_starts[f] ||
        unit.body.arities[f]>8 || unit.body.arities[f]>unit.body.registers-unit.body.register_starts[f]){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    let usize code_end=unit.body.count;let usize registers_end=unit.body.registers;
    unit.body.ends[f]=code_end;unit.body.register_ends[f]=registers_end;return .ok(f);
}

// Drain bounded canonical mapping; no plan is published before all checks.
pub fn Result<Plan,errors::Error> prepare(ref properties::Catalog catalog,ref functions::Table signatures){
    var usize fuel=budget::unlimited();
    return prepare_metered(catalog,signatures,0,ref mut fuel);
}
pub fn Result<Plan,errors::Error> prepare_metered(ref properties::Catalog catalog,ref functions::Table signatures,
    usize deadline,ref mut usize fuel){
    var staged::State w=staged::empty();var budget::State meter=budget::empty();
    while(!w.done){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::reset_metered(ref mut meter,fuel,0)?;
        discard staged::advance(catalog,signatures,ref mut w,ref mut meter)?;
    }
    return staged::prepared(ref w);
}
