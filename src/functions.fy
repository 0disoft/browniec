module functions;

import errors as errors;
import lexer as lexer;
import locals as locals;
import types as types;
import type_parse_work as primitive;
import array_source as array_source;
import struct_source as structs;
import cells as cells;
import std::num as num;
import literal_collection as literal_collection;
import source_context as context;
import module_entry as entries;
import module_input_entry as input_entries;
import module_index as modules;
import value_signature_source as value_types;
import value_properties as value_properties;
import function_scan_work as staged;
import value_function_work as value_staged;
import metadata_budget as budget;
import runtime_clock as clock;

// Bounded signature pass enables forward calls without trusting unparsed bodies.
pub struct Table {
    context::Table context;
    literal_collection::Index literals;
    // Private native mixed-backing byte CALL lowering, never public admission.
    bool reference_calls;
    bool reference_returns;
    bool output;
    bool scalar_host_calls;
    bool value_input;
    bool buffer_output;
    // Fixed aggregate references have one caller-owned origin (low seven bits).
    // The high bit denotes exclusive access.
    u8[16] aggregate_results;
    usize[16] aggregate_projections; // Static field offset plus one, or a selector kind.
    usize[16] begins;
    usize[16] ends;
    usize[16] bodies;
    usize[16] body_ends;
    usize[16] arities;
    usize[128] param_begins;
    usize[128] param_ends;
    u8[16] return_types;
    // Zero denotes a scalar/wrapper result; arrays retain exact element/length.
    usize[16] return_lengths;
    // Zero scalar/array/wrapper; otherwise nominal record ID + 1, not a VM site.
    u8[16] return_records;
    // Nonzero encodes a scalar[] result; bit128 is exclusive access. These
    // declarations are analysis-only until body-origin proof and VM handoff.
    u8[16] return_slice_elements;
    // Advisory body-derived origin hints; independently recomputed at IR admission.
    u8[16] return_slice_inputs;
    // Upper bound on exact-mode input origins, one bit per argument position.
    // Multiple candidates are not a multi-origin return or an origin proof.
    u8[16] return_slice_candidates;
    u8[128] param_types;
    // Zero denotes a scalar/wrapper; 1..4096 is an exact scalar-array shape.
    usize[128] param_lengths;
    // Filled by source lowering before bodies: immutable catalog ID + 1.
    u8[128] param_arrays;
    // Zero scalar/array; otherwise nominal source record ID + 1. No runtime site.
    u8[128] param_records;
    // Scalar[] borrow; element bit128 denotes exclusive access, as in IR.
    bool[128] param_slices;
    u8[128] param_slice_elements;
    usize count;
    usize entry;
    usize semantic_depth;
}
pub fn Table empty() {
    return Table { .context=context::empty(), .literals=literal_collection::empty(), .reference_calls=false, .reference_returns=false, .output=false, .scalar_host_calls=false, .value_input=false,.buffer_output=false,.aggregate_results=[0;16],.aggregate_projections=[0;16], .begins = [0; 16], .ends = [0; 16], .bodies = [0; 16],
        .body_ends = [0; 16], .arities = [0; 16], .return_lengths = [0; 16], .return_records = [0; 16],
        .return_slice_elements = [0; 16], .return_slice_inputs = [0; 16], .return_slice_candidates = [0; 16], .param_begins = [0; 128],
        .param_ends = [0; 128], .return_types = [0; 16], .param_types = [0; 128],
        .param_lengths = [0; 128], .param_arrays = [0; 128], .param_records = [0; 128], .param_slices = [false; 128], .param_slice_elements = [0; 128], .count = 0, .entry = 16, .semantic_depth = 32 };
}
// Record paths are dot-token byte offsets plus one. A dot after a borrow
// operand cannot occur at the start of a source file.
pub fn usize index_projection(){return 1;}
pub fn usize field_selection(){return 2;}
pub fn bool index_result(ref Table table,usize f){return table.aggregate_projections[f]==index_projection();}
pub fn bool selector_result(ref Table table,usize f){
    return index_result(table,f) || table.aggregate_projections[f]==field_selection();
}
pub fn Result<bool,errors::Error> same_field_path(ref u8[] source,ref context::Table scope,
    usize left,usize right,usize deadline,ref mut usize fuel){
    if(left==right){return .ok(true);}
    if(left<=field_selection() || right<=field_selection()){return .ok(false);}
    var lexer::State a=context::state(source,scope,left-1)?;
    var lexer::State b=context::state(source,scope,right-1)?;
    discard lexer::next_with_budget(source,ref mut a,deadline,fuel)?;
    discard lexer::next_with_budget(source,ref mut b,deadline,fuel)?;
    while(a.kind==46 && b.kind==46){
        discard lexer::next_with_budget(source,ref mut a,deadline,fuel)?;
        discard lexer::next_with_budget(source,ref mut b,deadline,fuel)?;
        if(a.kind!=2 || b.kind!=2 || !lexer::equal(source[a.begin..a.end],source[b.begin..b.end])){return .ok(false);}
        discard lexer::next_with_budget(source,ref mut a,deadline,fuel)?;
        discard lexer::next_with_budget(source,ref mut b,deadline,fuel)?;
    }
    return .ok(a.kind!=46 && b.kind!=46);
}
// A shared Buffer borrowed by source lowers to a read-only byte-view formal.
pub fn u8 buffer_borrow_element(){return 64;}
pub fn bool buffer_borrow(ref Table table,usize p){
    return table.param_slices[p] && table.param_slice_elements[p]==buffer_borrow_element();
}
pub fn bool byte_view_parameter(ref Table table,usize p){
    return table.param_slices[p] && (table.param_slice_elements[p]==10 || buffer_borrow(table,p));
}
pub fn bool shared_aggregate(ref Table table,usize p){return aggregate_borrow(table,p) && table.param_slice_elements[p]==0;}
pub fn bool mutable_aggregate(ref Table table,usize p){
    return aggregate_borrow(table,p) && table.param_slice_elements[p]==128;
}
pub fn bool aggregate_borrow(ref Table table,usize p){
    return table.param_slices[p] && (table.param_slice_elements[p]==0 || table.param_slice_elements[p]==128) &&
        (table.param_records[p]!=0 || table.param_lengths[p]!=0 || types::scalar(table.param_types[p]));
}
pub fn usize find(ref u8[] source, ref Table t, usize begin, usize end) {
    if(t.count>16 || begin>end || end>source.len){return 16;}
    if(t.context.modules!=0){let usize id=context::lookup(source,ref t.context,begin,end,false);return if(id<t.count){id}else{16};}
    var usize i = 0;
    while (i < t.count) {
        if (lexer::equal(source[begin..end], source[t.begins[i]..t.ends[i]])) { return i; }
        i += 1;
    }
    return 16;
}
// Primitive/wrapper spellings keep the existing parser and do not rescan source.
// Only nominal names need the bounded declaration lookup, including forward types.
fn Result<u8, errors::Error> record_type(ref u8[] source, ref lexer::State s,ref context::Table scope) {
    if ((s.kind!=2 && s.kind!=5) || locals::reserved(source[s.begin..s.end])) { return .ok(0); }
    var usize record=32;
    if(scope.modules!=0){record=context::lookup(source,scope,s.begin,s.end,true);}
    else{let structs::Location found=structs::locate(source,s.begin,s.end,32)?;record=found.record;}
    if(record>=32){return .err(errors::make(3,s.begin));}
    let i64 encoded = cells::pack(record + 1, s.begin)?;
    return switch (num::u8_from_i64(encoded)) {
        case .ok(value): { .ok(value) } case .err(_): { .err(errors::make(4, s.begin)) }
    };
}
fn Result<value_types::Type,errors::Error> annotation(ref u8[] source,ref mut lexer::State s,
    ref Table table,bool values,ref mut value_properties::Catalog catalog,bool slice,bool nothing){
    if(slice){return .ok(value_types::Type{.tag=0,.length=0,.record=0});}
    if(nothing){let usize keyword=lexer::next(source,s)?;return .ok(value_types::Type{.tag=13,.length=0,.record=0});}
    if(values){return value_types::parse_scoped(source,s,catalog,ref table.context);}
    let u8 record=record_type(source,s,ref table.context)?;
    let u8 tag=if(record==0){types::parse(source,s)?}else{let usize name=lexer::next(source,s)?;0};
    if(record!=0 && s.kind==60){return .err(errors::make(3,s.begin));}
    return .ok(value_types::Type{.tag=tag,.length=0,.record=record});
}
// Typed signature candidates do not enable body compilation or VM admission.
// Copy back the complete catalog only after every source declaration succeeds.
pub fn Result<Table,errors::Error> scan_values_raw(ref u8[] source,ref mut value_properties::Catalog catalog){
    return scan_values_raw_mode(source,catalog,false);
}
fn Result<Table,errors::Error> scan_values_raw_mode(ref u8[] source,ref mut value_properties::Catalog catalog,bool input){
    var value_properties::Catalog prepared=value_properties::empty();
    {let structs::Table records=structs::scan(source)?;prepared.records=records.layouts;}
    let Table table=scan_mode(source,false,true,input,ref mut prepared)?;
    *catalog=prepared;return .ok(table);
}
pub fn Result<bool,errors::Error> fixed_type(ref u8[] source,ref lexer::State token,usize deadline,ref mut usize fuel){
    if(token.kind!=2 && token.kind!=5){return .ok(false);}
    if(!locals::reserved(source[token.begin..token.end])){return .ok(true);}
    var lexer::State look=lexer::snapshot(token);
    discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
    if(look.kind!=91){return .ok(look.kind==2 && switch(primitive::base(source,token)){case .ok(_):{true}case .err(_):{false}});}
    discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
    return .ok(look.kind==1);
}
fn Result<usize, errors::Error> signature(ref u8[] source, ref mut lexer::State s, ref mut Table t,
    bool values,ref mut value_properties::Catalog catalog) {
    if (t.count >= 16) { return .err(errors::make(4, s.begin)); }
    let usize fn_word = lexer::word(source, s, b"fn")?;
    let bool result_void=s.kind==2 && lexer::equal(source[s.begin..s.end],b"void");
    let bool result_slice = s.kind == 2 && lexer::equal(source[s.begin..s.end], b"ref");
    var u8 result_element = 0;var u8 aggregate_result=0;
    if (result_slice) {
        let usize reference = lexer::next(source, s)?;
        let bool exclusive = s.kind == 2 && lexer::equal(source[s.begin..s.end], b"mut");
        if (exclusive) { let usize access = lexer::next(source, s)?; }
        var usize fuel=budget::unlimited();
        if(values && fixed_type(source,s,0,ref mut fuel)?){aggregate_result=if(exclusive){129}else{1};}
        else{
        result_element = types::parse(source, s)?;
        if (!types::scalar(result_element)) { return .err(errors::make(3, s.begin)); }
        if (exclusive) { result_element |= 128; }
        let usize open_slice = lexer::punctuation(source, s, 91)?;
        let usize close_slice = lexer::punctuation(source, s, 93)?;
        }
    }
    let value_types::Type result=annotation(source,s,t,values,catalog,result_slice && aggregate_result==0,result_void)?;
    let u8 result_record=result.record;let u8 result_type=result.tag;
    var usize result_length=result.length;
    if (s.kind == 91) {
        if(values && result_length!=0){return .err(errors::make(3,s.begin));}
        if (!types::scalar(result_type)) { return .err(errors::make(3, s.begin)); }
        result_length = array_source::length(source, s)?;
    }
    if (s.kind != 2 || locals::reserved(source[s.begin..s.end])) { return .err(errors::make(2, s.begin)); }
    if (find(source, t, s.begin, s.end) != 16) { return .err(errors::make(3, s.begin)); }
    let usize f = t.count;
    t.return_types[f] = result_type;
    t.return_lengths[f] = result_length;
    t.return_records[f] = result_record;
    t.return_slice_elements[f] = result_element;t.aggregate_results[f]=aggregate_result;
    t.begins[f] = s.begin;
    t.ends[f] = s.end;
    let bool main = t.context.modules==0 && lexer::equal(source[s.begin..s.end], b"main");
    let usize name = lexer::next(source, s)?;
    let usize open = lexer::punctuation(source, s, 40)?;
    var usize arity = 0;
    var locals::Table parameters = locals::empty();
    while (s.kind != 41) {
        if (arity >= 8) { return .err(errors::make(4, s.begin)); }
        let bool parameter_slice = s.kind == 2 && lexer::equal(source[s.begin..s.end], b"ref");
        var u8 slice_element = 0;
        var bool fixed_borrow=false;var bool buffer_borrow=false;
        if (parameter_slice) {
            let usize reference = lexer::next(source, s)?;
            let bool exclusive = s.kind == 2 && lexer::equal(source[s.begin..s.end], b"mut");
            if (exclusive) { let usize access = lexer::next(source, s)?; }
            var usize fuel=budget::unlimited();
            buffer_borrow=values && s.kind==2 && lexer::equal(source[s.begin..s.end],b"Buffer");
            if(buffer_borrow){
                if(exclusive){return .err(errors::make(3,s.begin));}
                slice_element=buffer_borrow_element();
                discard lexer::next(source,s)?;
            }
            fixed_borrow=!buffer_borrow && values && fixed_type(source,s,0,ref mut fuel)?;
            if(fixed_borrow && exclusive){slice_element=128;}
            if(!fixed_borrow && !buffer_borrow){
                slice_element=types::parse(source,s)?;
                if(!types::scalar(slice_element)){return .err(errors::make(3,s.begin));}
                if(exclusive){slice_element|=128;}
                discard lexer::punctuation(source,s,91)?;
                discard lexer::punctuation(source,s,93)?;
            }
        }
        let value_types::Type parameter_type_info=annotation(source,s,t,values,catalog,parameter_slice && !fixed_borrow,false)?;
        if(fixed_borrow && parameter_type_info.record==0 && parameter_type_info.length==0 && !types::scalar(parameter_type_info.tag)){return .err(errors::make(3,s.begin));}
        let u8 parameter_record=parameter_type_info.record;let u8 parameter_type=parameter_type_info.tag;
        var usize parameter_length=parameter_type_info.length;
        if (s.kind == 91) {
            if(values && parameter_length!=0){return .err(errors::make(3,s.begin));}
            if (!types::scalar(parameter_type)) { return .err(errors::make(3, s.begin)); }
            parameter_length = array_source::length(source, s)?;
        }
        if (s.kind != 2 || locals::reserved(source[s.begin..s.end])) { return .err(errors::make(2, s.begin)); }
        let usize begin = s.begin;
        let usize end = s.end;
        if (locals::find(source, ref parameters, begin, end) != 64) { return .err(errors::make(3, begin)); }
        let usize parameter = locals::declare(ref mut parameters, begin, end, arity, false)?;
        let usize at = f * 8 + arity;
        t.param_begins[at] = begin;
        t.param_ends[at] = end;
        t.param_types[at] = parameter_type;
        t.param_lengths[at] = parameter_length;
        t.param_records[at] = parameter_record;
        t.param_slices[at] = parameter_slice;
        t.param_slice_elements[at] = slice_element;
        if (result_slice && aggregate_result==0 && parameter_slice && (slice_element==result_element || (buffer_borrow && result_element==10))) {
            let usize one = 1;
            let i64 candidate = cells::pack(one << arity, begin)?;
            let u8 bit = switch (num::u8_from_i64(candidate)) {
                case .ok(value): { value } case .err(_): { return .err(errors::make(4, begin)); }
            };
            t.return_slice_candidates[f] |= bit;
        }
        arity += 1;
        let usize next = lexer::next(source, s)?;
        if (s.kind == 41) { break; }
        let usize comma = lexer::punctuation(source, s, 44)?;
        if (s.kind == 41) { return .err(errors::make(2, s.begin)); }
    }
    if (result_slice && aggregate_result==0 && t.return_slice_candidates[f] == 0 && !(t.reference_returns && result_element==10)) { return .err(errors::make(3, t.begins[f])); }
    t.arities[f] = arity;
    if(main){
        discard verify_main(t,f)?;
        t.entry=f;
    }
    let usize close = lexer::punctuation(source, s, 41)?;
    let usize body = lexer::punctuation(source, s, 123)?;
    t.bodies[f] = s.begin;
    var usize depth = 1;
    while (depth != 0) {
        if (s.kind == 0) { return .err(errors::make(2, s.begin)); }
        if (s.kind == 123) { depth += 1; if (depth > 33) { return .err(errors::make(4, s.begin)); } }
        if (s.kind == 125) { depth -= 1; if (depth == 0) { break; } }
        let usize token = lexer::next(source, s)?;
    }
    t.body_ends[f] = s.begin;
    let usize end_body = lexer::next(source, s)?;
    t.count += 1;
    return .ok(f);
}
// Signature readers and the typed body planner share the exact entry grammar.
pub fn Result<usize,errors::Error> verify_main(ref Table table,usize f){
    if(f>=16){return .err(errors::absent(5,0));}
    let usize first=f*8;
    let bool signature=if(table.value_input){
        table.arities[f]==1 && table.param_slices[first] && table.param_slice_elements[first]==10 &&
            table.param_types[first]==0 && table.param_lengths[first]==0 && table.param_records[first]==0
    }else{table.arities[f]==0};
    let bool result=if(table.buffer_output){value_types::typed(table.return_types[f])}else{table.return_types[f]==1};
    if(!signature || !result || table.return_lengths[f]!=0 ||
        table.return_records[f]!=0 || table.return_slice_elements[f]!=0){
        return .err(errors::make(3,table.begins[f]));
    }
    return .ok(f);
}
// Independent untyped signature oracle for staged lowering comparisons.
pub fn Result<usize,errors::Error> signature_untyped_raw(ref u8[] source,ref mut lexer::State s,ref mut Table t){
    var value_properties::Catalog unused=value_properties::empty();return signature(source,s,t,false,ref mut unused);
}
fn Result<Table, errors::Error> scan_mode(ref u8[] source,bool returns,bool values,bool input,ref mut value_properties::Catalog catalog) {
    var Table t = empty();t.reference_returns=returns;t.value_input=input;
    var lexer::State s = lexer::empty();
    let usize first = lexer::next(source, ref mut s)?;
    let usize module_word = lexer::word(source, ref mut s, b"module")?;
    let usize module_name = lexer::word(source, ref mut s, b"main")?;
    let usize module_end = lexer::punctuation(source, ref mut s, 59)?;
    while (s.kind != 0) {
        if (s.kind == 2 && lexer::equal(source[s.begin..s.end], b"struct")) {
            let usize skipped = structs::skip(source, ref mut s)?;
        } else { let usize declared = signature(source, ref mut s, ref mut t,values,catalog)?; }
    }
    if (t.entry == 16) { return .err(errors::make(3, source.len)); }
    return .ok(t);
}

pub fn Result<Table,errors::Error> scan(ref u8[] source){
    if(source.len>4096){return scan_single_untyped_raw(source,false);}return staged::scan_single(source,false);}
pub fn Result<Table,errors::Error> scan_reference_returns(ref u8[] source){
    if(source.len>4096){return scan_single_untyped_raw(source,true);}return staged::scan_single(source,true);}

// Explicit immutable module selection supplies ownership/visibility candidates;
// complete body/type/IR proof still belongs to subsequent compilation/admission.
pub fn Result<Table,errors::Error> scan_scoped(ref u8[] source,ref context::Table scope,ref entries::Entry selected,bool returns){
    return scan_index(source,scope,entries::index(selected),entries::selected(selected),returns);
}
pub fn Result<Table,errors::Error> scan_input_scoped(ref u8[] source,ref context::Table scope,ref input_entries::InputEntry selected){
    return scan_index(source,scope,input_entries::index(selected),input_entries::selected(selected),true);
}
fn Result<Table,errors::Error> scan_index_raw(ref u8[] source,ref context::Table scope,ref modules::Index index,usize selected,bool returns){
    var value_properties::Catalog unused=value_properties::empty();
    return scan_index_types(source,scope,index,selected,returns,false,ref mut unused);
}
pub fn Result<Table,errors::Error> scan_index_types(ref u8[] source,ref context::Table scope,ref modules::Index index,
    usize selected,bool returns,bool values,ref mut value_properties::Catalog catalog){
    if(!context::valid(source,scope)){return .err(errors::make(5,0));}
    var Table t=empty();t.context=*scope;t.reference_returns=returns;
    var usize i=0;
    while(i<modules::symbol_count(index)){
        let modules::Symbol item=switch(modules::symbol(index,i)){
            case .ok(v):{v}case .err(_):{return .err(errors::make(5,0));}
        };
        if(item.kind==1){
            let usize base=if(item.owner==0){0}else{context::module_end(scope,item.owner-1)};
            let usize begin=base+item.definition.start;
            var lexer::State s=context::state(source,scope,begin)?;
            let usize first=lexer::next(source,ref mut s)?;
            if(s.kind==2 && lexer::equal(source[s.begin..s.end],b"pub")){let usize public=lexer::next(source,ref mut s)?;}
            let usize f=signature(source,ref mut s,ref mut t,values,catalog)?;
            if(f>=scope.function_count || t.begins[f]!=context::begin(scope.functions[f]) || t.ends[f]!=context::end(scope.functions[f])){
                return .err(errors::make(5,begin));
            }
            if(i==selected){t.entry=f;}
        }i+=1;
    }
    if(t.count!=scope.function_count || t.entry>=t.count){return .err(errors::make(5,0));}
    return .ok(t);
}
fn Result<Table,errors::Error> scan_index(ref u8[] source,ref context::Table scope,ref modules::Index index,usize selected,bool returns){
    return staged::scan_indexed(source,scope,index,selected,returns);
}

// Complete raw untyped scan oracles; owning adapters remain separate.
pub fn Result<Table,errors::Error> scan_single_untyped_raw(ref u8[] source,bool returns){
    var value_properties::Catalog unused=value_properties::empty();return scan_mode(source,returns,false,false,ref mut unused);
}
pub fn Result<Table,errors::Error> scan_index_untyped_raw(ref u8[] source,ref context::Table scope,ref modules::Index index,usize selected,bool returns){
    return scan_index_raw(source,scope,index,selected,returns);
}

// Complete private typed signatures; source and original catalog stay pinned.
pub fn Result<Table,errors::Error> scan_values(ref u8[] source,ref mut value_properties::Catalog catalog){
    return scan_values_mode(source,catalog,false);
}
pub fn Result<Table,errors::Error> scan_input_values(ref u8[] source,ref mut value_properties::Catalog catalog){
    return scan_values_mode(source,catalog,true);
}
fn Result<Table,errors::Error> scan_values_mode(ref u8[] source,ref mut value_properties::Catalog catalog,bool input){
    if(source.len>4096){return scan_values_raw_mode(source,catalog,input);}
    var usize fuel=budget::unlimited();
    return scan_values_metered(source,catalog,input,0,0,ref mut fuel);
}
pub fn Result<Table,errors::Error> scan_values_metered(ref u8[] source,ref mut value_properties::Catalog catalog,
    bool input,usize deadline,usize max_depth,ref mut usize fuel){
    return scan_value_profile(source,catalog,input,false,deadline,max_depth,fuel);
}
pub fn Result<Table,errors::Error> scan_buffer_output(ref u8[] source,ref mut value_properties::Catalog catalog,
    bool input,usize deadline,usize depth,ref mut usize fuel){
    let Table table=scan_value_profile(source,catalog,input,true,deadline,depth,fuel)?;
    discard verify_buffer_result(ref table,catalog)?;
    return .ok(table);
}
pub fn Result<usize,errors::Error> verify_buffer_result(ref Table table,ref value_properties::Catalog catalog){
    let usize entry=verify_main(table,table.entry)?;
    let usize at=table.begins[entry];
    let usize result=value_types::type_id(table.return_types[entry],catalog,at)?;
    if(catalog.nodes[result].kind!=4){return .err(errors::make(3,at));}
    return .ok(result);
}
fn Result<Table,errors::Error> scan_value_profile(ref u8[] source,ref mut value_properties::Catalog catalog,
    bool input,bool output,usize deadline,usize max_depth,ref mut usize fuel){
    var value_properties::Catalog candidate=value_properties::empty();var value_staged::State w=value_staged::empty_limited(max_depth);
    w.functions.result.value_input=input;w.functions.result.buffer_output=output;var budget::State meter=budget::empty();
    while(!w.done){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::reset_metered(ref mut meter,fuel,0)?;
        discard value_staged::advance_limited(source,ref mut candidate,ref mut w,max_depth,ref mut meter)?;
    }
    let Table table=value_staged::prepared(ref w)?;*catalog=candidate;return .ok(table);
}
