module compiler;

import function_scan_work as signature_scan;

import host_catalog as host_catalog;
import host_source as host_source;
import host_program as host_program;

import errors as errors;
import runtime_clock as clock;
import lexer as lexer;
import lexer_work as lexer_work;
import ir as ir;
import locals as locals;
import local_inference as inference;
import declaration_header_work as declaration_headers;
import aggregate_inference as aggregate_inference;
import reference_inference as reference_inference;
import array_local_source as array_locals;
import std::vec as vec;
import functions as functions;
import struct_source as structs;
import struct_scan_work as struct_scan;
import source_name_work as aggregate_names;
import record_leaf_source_work as aggregate_leaves;
import struct_value_source as record_values;
import record_path_source_work as record_path;
import types as types;
import loops as loops;
import patterns as patterns;
import value_arm_syntax as arm_syntax;
import value_join_source as joins;
import conditional_evaluation_work as value_work;
import record_evaluation_work as record_work;
import static_evaluation_work as static_work;
import propagation as propagation;
import casts as casts;
import array_source as arrays;
import place_source as places;
import destination_place_work as destinations;
import destination_record_work as destination_records;
import aggregate_place_source as aggregate_stores;
import place_syntax as place_syntax;
import slice_place_ir as slice_places;
import record_place_ir as record_places;
import array_call_source as array_calls;
import call_prefix_source as call_prefix;
import struct_call_source as record_calls;
import array_result_source as array_results;
import array_expression_source as array_expressions;
import record_expression_source as record_expressions;
import struct_result_source as record_results;
import std::text as text;
import text_source as text_source;
import slice_source as slices;
import slice_call_source as slice_calls;
import slice_capture_source_work as slice_capture;
import slice_builders as slice_builders;
import slice_reborrow_ir as reborrow;
import slice_result_origins as slice_origins;
import slice_result_ir as slice_result_ir;
import slice_result_verifier as slice_result_verifier;
import slice_result_range_source as return_ranges;
import slice_result_source_origins as source_origins;
import slice_result_call_source as result_calls;
import slice_result_dependency_work as slice_dependencies;
import literal_collection as literal_collection;
import literal_collection_work as literal_work;
import literal_source as literal_source;
import static_builders as static_builders;
import static_source as static_source;
import static_image as static_images;
import program_image as program_images;
import reference_call_source as reference_calls;
import static_call_ir as reference_ir;
import reference_result_source as reference_results;
import reference_result_work as byte_results;
import reference_owner_work as byte_owners;
import source_features as source_features;
import source_context as source_context;
import source_context_work as collecting;
import module_source_work as module_source;
import module_entry as module_entries;
import module_input_entry as input_entries;
import source_error as source_errors;
import source_snapshot as source_snapshot;
import module_index as module_index;
import output_source as output_source;
import output_ir as output_ir;
import output_return_ir as output_returns;
import body_source_work as body_work;
import expression_source_work as expression_work;
import call_operand_work as call_operand_work;
import aggregate_call_source_work as aggregate_calls;
import argument_source_work as argument_work;
import argument_name_work as argument_names;
import semantic_source_work as semantic_work;
import metadata_budget as metadata_budget;
import staged_compile_profile as scalar_profile;
import aggregate_probe_work as aggregate_work;
import aggregate_copy_source_work as clone_work;
import value_syntax_work as syntax_work;
import operand_route_work as route_work;

import std::vec as scratch_vec;

// Single initialized element; the SDK owns alignment and deterministic cleanup.
// Initialization temporaries return before any nested expression is evaluated.
fn Result<scratch_vec::Vec<expression_work::Bank>,errors::Error> expression_scratch(usize at){
    var scratch_vec::Vec<expression_work::Bank> scratch=scratch_vec::empty<expression_work::Bank>();
    switch(scratch_vec::push<expression_work::Bank>(ref mut scratch,expression_work::empty_bank())){
        case .ok(_):{}case .err(_):{return .err(errors::make(15,at));}};
    return .ok(scratch);
}
fn Result<scratch_vec::Vec<expression_work::State>,errors::Error> expression_state(usize depth,u8 minimum,u8 expected,usize at){
    var scratch_vec::Vec<expression_work::State> scratch=scratch_vec::empty<expression_work::State>();
    switch(scratch_vec::push<expression_work::State>(ref mut scratch,expression_work::begin(depth,minimum,expected))){
        case .ok(_):{}case .err(_):{return .err(errors::make(15,at));}};
    return .ok(scratch);
}
fn Result<scratch_vec::Vec<value_work::State>,errors::Error> conditional_scratch(ref locals::Table names,usize depth,usize structure,u8 result_type,usize at){
    var scratch_vec::Vec<value_work::State> scratch=scratch_vec::empty<value_work::State>();
    switch(scratch_vec::push<value_work::State>(ref mut scratch,value_work::begin(names,depth,structure,result_type))){
        case .ok(_):{}case .err(_):{return .err(errors::make(15,at));}};
    return .ok(scratch);
}
fn u8 precedence(u8 kind) {
    if (kind == 133) { return 1; }
    if (kind == 132) { return 2; }
    if (kind == 124) { return 3; }
    if (kind == 94) { return 4; }
    if (kind == 38) { return 5; }
    if (kind == 128 || kind == 129) { return 6; }
    if (kind == 60 || kind == 62 || kind == 130 || kind == 131) { return 7; }
    if (kind == 134 || kind == 135) { return 8; }
    if (kind == 43 || kind == 45) { return 9; }
    if (kind == 42 || kind == 47 || kind == 37) { return 10; }
    return 0;
}
fn u8 opcode(u8 kind) {
    if (kind == 134) { return 31; }
    if (kind == 135) { return 32; }
    if (kind == 38) { return 28; }
    if (kind == 94) { return 29; }
    if (kind == 124) { return 30; }
    if (kind == 128) { return 11; }
    if (kind == 129) { return 12; }
    if (kind == 60) { return 13; }
    if (kind == 130) { return 14; }
    if (kind == 62) { return 15; }
    if (kind == 131) { return 16; }
    if (kind == 43) { return 2; }
    if (kind == 45) { return 3; }
    if (kind == 42) { return 4; }
    if (kind == 47) { return 5; }
    return 6;
}
fn Result<usize, errors::Error> operand(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    let u8 control=arm_syntax::operand_kind(source,s);
    if(control!=0){return conditional_operand(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel);}
    if(s.kind==2 || s.kind==5){return named_operand(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel);}
    return compound_operand(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel);
}
fn Result<usize, errors::Error> compound_operand(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    let ref literal_collection::Index literals=ref signatures.literals;
    let usize at = s.begin;
    if(s.kind==40 && arm_syntax::conditional_atom_metered(source,s,deadline,fuel)?.valid){
        return conditional_operand(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel);
    }
    if(record_expressions::projected(source,s,p,table,signatures)?){
        return record_expression_read(source,s,p,table,signatures,at,depth,result_type,structure,loop_state);
    }
    if(s.kind==40 && array_expressions::projected(source,s,p,table,signatures)?){
        return array_grouped_projection(source,s,p,table,signatures,at,depth,result_type,structure,loop_state);
    }
    if(s.kind==91 || s.kind==40){
        let array_locals::Projection view=array_locals::projection(source,s)?;
        if(view.kind!=0){return array_literal_projection(source,s,p,table,signatures,view,at,depth,expected,result_type,structure,loop_state);}
        if(s.kind==91){return .err(errors::make(3,at));}
    }
    if(s.kind==3 && literals.enabled){
        var lexer::State look=lexer::snapshot(s);let usize next=lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
        if(static_source::range_follows(source,ref look)?){
            let static_source::View view=static_view(source,s,p,table,signatures,depth,result_type,structure,loop_state)?;
            return static_projection(source,s,p,table,signatures,ref view,at,depth,result_type,structure,loop_state);
        }
        return literal_projection(source,s,p,table,signatures,depth,result_type,structure,loop_state,false);
    }
    if (s.kind == 46) {
        if (expected!=0 && !types::tagged(expected) && !types::host_result_type(expected)) {return .err(errors::make(3,at));}
        let usize dot=lexer::next_with_budget(source,s,deadline,fuel)?;
        let bool positive=word_is(source,s,b"some") || word_is(source,s,b"ok");
        if(expected==0){
            // Only Option's positive constructor carries its complete type.
            // No default payload/error domain is invented for none/ok/err.
            if(!word_is(source,s,b"some")){return .err(errors::make(3,at));}
        }else if (expected<=4) {
            if (!word_is(source,s,b"some") && !word_is(source,s,b"none")) {return .err(errors::make(3,at));}
        } else if (!word_is(source,s,b"ok") && !word_is(source,s,b"err")) {return .err(errors::make(3,at));}
        let u8 variant=if(positive) {1} else {0};
        let u8 payload_type=if(types::host_result_type(expected)){if(variant==0){11}else{expected-128}}
            else if(expected==0){0}else{types::payload(expected,variant)};
        let usize name=lexer::next_with_budget(source,s,deadline,fuel)?;
        var usize value=0;
        if (payload_type!=0 || expected==0) {
            let usize open=lexer::punctuation_with_budget(source,s,40,deadline,fuel)?;
            value=raw_expression(source,s,p,table,signatures,1,depth+1,payload_type,result_type,structure,loop_state,deadline,fuel)?;
            if (expected!=0 && p.types[value]!=payload_type) {return .err(errors::make(3,at));}
            let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;
        }
        var u8 tag=expected;
        if(tag==0){
            tag=if(p.types[value]==1){3}else if(p.types[value]==2){4}else{0};
            if(tag==0){return .err(errors::make(3,at));}
        }
        if(types::host_result_type(tag)){return host_source::wrap(p,tag,variant,value,at);}
        return ir::construct(p,tag,variant,value,at);
    }
    if (s.kind == 45 || s.kind == 33 || s.kind == 126) {
        let bool negative = s.kind == 45;
        let bool complement = s.kind == 126;
        if(negative && types::unsigned(expected)) {return .err(errors::make(3,at));}
        let usize advanced = lexer::next_with_budget(source,s,deadline,fuel)?;
        // Admit a minimum signed literal without constructing its positive magnitude.
        if (negative && s.kind == 1 && s.min_magnitude) {
            if (expected!=9) {return .err(errors::make(3,at));}
            let usize advanced_min=lexer::next_with_budget(source,s,deadline,fuel)?;
            return ir::integer(p,-9223372036854775808,9,at);
        }
        if (negative && s.kind == 1 && s.value == 2147483648 && expected!=9) {
            let usize advanced_min = lexer::next_with_budget(source,s,deadline,fuel)?;
            return ir::literal(p, -2147483648, at);
        }
        let usize operand = primary(source,s,p,table,signatures,depth + 1,expected,result_type,structure,loop_state,deadline,fuel)?;
        if ((negative && !types::signed(p.types[operand])) || (complement && !types::integer(p.types[operand])) ||
            (!negative && !complement && p.types[operand]!=2)) { return .err(errors::make(3, at)); }
        return ir::emit(p, if (negative) { 7 } else if(complement) {27} else { 10 }, operand, 0, at);
    }
    if (s.kind == 1) {
        let u8 tag=if(types::integer(expected)) {expected} else {1};
        if(!types::unsigned(tag) && s.value<0) {return .err(errors::make(3,at));}
        let i64 value = s.value;
        let usize advanced = lexer::next_with_budget(source,s,deadline,fuel)?;
        return ir::integer(p, value, tag, at);
    }
    if (s.kind == 40) {
        if(literals.enabled && static_source::grouped_projection(source,s,table)?){
            let static_source::View view=static_view(source,s,p,table,signatures,depth,result_type,structure,loop_state)?;
            return static_projection(source,s,p,table,signatures,ref view,at,depth,result_type,structure,loop_state);
        }
        let usize advanced = lexer::next_with_budget(source,s,deadline,fuel)?;
        let usize result = raw_expression(source,s,p,table,signatures,1,depth + 1,expected,result_type,structure,loop_state,deadline,fuel)?;
        let usize closed = lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;
        return .ok(result);
    }
    return .err(errors::make(2, s.begin));
}
// Literal evaluation has no guest effect or owning temporary. Evaluate a
// computed index before OPEN, so early returns need no hidden Static cleanup.
fn Result<usize,errors::Error> literal_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,bool text_bytes){
    let usize at=s.begin;
    if(s.kind!=if(text_bytes){4}else{3}){return .err(errors::make(3,at));}
    let usize row=literal_collection::find(ref signatures.literals,s.begin,s.end)?;
    let usize literal=signatures.literals.literals[row];let usize size=signatures.literals.lengths[row];
    let u8 kind=signatures.literals.kinds[row];
    let usize advanced=lexer::next(source,s)?;
    if(text_bytes){let usize call_close=lexer::punctuation(source,s,41)?;}
    let bool length=s.kind==46;var usize index=0;
    if(length){let usize dot=lexer::next(source,s)?;let usize member=lexer::word(source,s,b"len")?;}
    else{
        let usize bracket=lexer::punctuation(source,s,91)?;
        index=expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if(p.types[index]!=12){return .err(errors::make(3,at));}
        let usize bracket_close=lexer::punctuation(source,s,93)?;
    }
    var usize site=static_builders::open(p,literal,kind,size,at)?;
    if(text_bytes){let usize text=site;site=static_builders::bytes(p,text,at)?;
        let usize close_text=static_builders::close(p,text,at)?;}
    let usize value=static_builders::scalar(p,site,index,length,at)?;
    let usize closed=static_builders::close(p,site,at)?;return .ok(value);
}
// Owned temporary views join lexical cleanup before evaluating an index, so
// return/propagation/break/continue inside that index cannot leak a live site.
fn Result<usize,errors::Error> static_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref static_source::View view,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    if(static_source::range_follows(source,s)?){
        let static_source::View child=static_ranges(source,s,p,table,signatures,view,depth,result_type,structure,loop_state)?;
        return static_projection(source,s,p,table,signatures,ref child,at,depth,result_type,structure,loop_state);
    }
    if(view.kind!=1){return .err(errors::make(3,at));}
    if(!view.owned){return static_read(source,s,p,table,signatures,view.site,at,depth,result_type,structure,loop_state);}
    if(s.kind==46 && (!signatures.reference_returns || reference_results::owners(p,signatures,192+view.site,0,at)?==0)){
        let usize value=static_read(source,s,p,table,signatures,view.site,at,depth,result_type,structure,loop_state)?;
        let usize closed=static_builders::close(p,view.site,at)?;return .ok(value);
    }
    return static_temporary_projection(source,s,p,table,signatures,view.site,at,depth,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> static_projection_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref static_source::View view,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State flow){
    if(static_source::range_follows(source,s)?){return static_projection(source,s,p,table,signatures,view,at,depth,result_type,structure,flow);}
    if(view.kind!=1){return .err(errors::make(3,at));}
    let bool captured=view.owned && !(s.kind==46 && (!signatures.reference_returns || reference_results::owners(p,signatures,192+view.site,0,at)?==0));
    var locals::Table names=locals::snapshot(table);
    if(captured){if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,ref mut names,view.site,at)?;}
        let usize hidden=locals::declare(ref mut names,at,at,192+view.site,false)?;}
    var static_work::State w=static_work::begin(view.site,at,depth,table.count,view.owned,captured);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=static_work::advance(source,s,p,ref names,ref mut w,ref mut meter)?;
        if(w.request==1){let usize value=expression_staged(source,s,p,ref names,signatures,1,depth+1,12,result_type,structure,flow)?;
            let usize resumed=static_work::resume(ref mut w,value)?;}
    }return static_work::prepared(ref w);
}
fn Result<usize,errors::Error> static_temporary_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize site,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var locals::Table names=locals::snapshot(table);
    if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,ref mut names,site,at)?;}
    let usize hidden=locals::declare(ref mut names,at,at,192+site,false)?;
    let usize value=static_read(source,s,p,ref names,signatures,site,at,depth,result_type,structure,loop_state)?;
    let usize closed=arrays::release_from(ref names,p,table.count,at)?;return .ok(value);
}
fn Result<usize,errors::Error> static_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize site,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let bool length=s.kind==46;var usize index=0;
    if(length){let usize dot=lexer::next(source,s)?;let usize member=lexer::word(source,s,b"len")?;}
    else{let usize open=lexer::punctuation(source,s,91)?;
        index=expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if(p.types[index]!=12){return .err(errors::make(3,at));}let usize close=lexer::punctuation(source,s,93)?;}
    return static_builders::scalar(p,site,index,length,at);
}
// Every owned parent joins lexical cleanup before effectful endpoints.
fn Result<static_source::View,errors::Error> static_view(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return static_view_metered(source,s,p,table,signatures,depth,result_type,structure,loop_state,0,ref mut fuel);
}
fn Result<static_source::View,errors::Error> static_view_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    let usize at=s.begin;var static_source::View value=static_source::View{.site=16,.kind=0,.owned=false};
    if(word_is(source,s,b"ref")){let usize prefix=lexer::next_metered(source,s,deadline,fuel)?;}
    if(reference_calls::returned_atom_metered(source,s,table,signatures,deadline,fuel)?){
        let usize target=functions::find(source,signatures,s.begin,s.end);let usize name=lexer::next_metered(source,s,deadline,fuel)?;
        let usize made=captured_call(source,s,p,table,signatures,target,240,at,depth,result_type,structure,loop_state,deadline,fuel)?;
        value=static_source::View{.site=made-192,.kind=1,.owned=true};
    }else if(s.kind==40){let usize open=lexer::next_metered(source,s,deadline,fuel)?;
        value=static_view_metered(source,s,p,table,signatures,depth+1,result_type,structure,loop_state,deadline,fuel)?;
        let usize close=lexer::punctuation_metered(source,s,41,deadline,fuel)?;
    }else if(word_is(source,s,b"text")){
        var lexer::State look=lexer::snapshot(s);let usize next=lexer::next_metered(source,ref mut look,deadline,fuel)?;
        if(look.kind==58){let usize module_name=lexer::next_metered(source,s,deadline,fuel)?;
            let usize colon=lexer::punctuation_metered(source,s,58,deadline,fuel)?;let usize path=lexer::punctuation_metered(source,s,58,deadline,fuel)?;
            let usize method=lexer::word_metered(source,s,b"bytes",deadline,fuel)?;let usize open=lexer::punctuation_metered(source,s,40,deadline,fuel)?;
            value=static_bytes_argument_metered(source,s,p,table,signatures,at,depth+1,result_type,structure,loop_state,deadline,fuel)?;
        }else{value=static_source::atom_metered(source,s,p,table,ref signatures.literals,depth,deadline,fuel)?;}
    }else{value=static_source::atom_metered(source,s,p,table,ref signatures.literals,depth,deadline,fuel)?;}
    return static_ranges_metered(source,s,p,table,signatures,ref value,depth,result_type,structure,loop_state,deadline,fuel);
}
fn Result<static_source::View,errors::Error> static_bytes_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return static_bytes_argument_metered(source,s,p,table,signatures,at,depth,result_type,structure,loop_state,0,ref mut fuel);
}
fn Result<static_source::View,errors::Error> static_bytes_argument_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let static_source::View text=static_view_metered(source,s,p,table,signatures,depth+1,result_type,structure,loop_state,deadline,fuel)?;
    if(text.kind!=2){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation_metered(source,s,41,deadline,fuel)?;
    discard metadata_budget::visit(fuel,deadline,at)?;
    let usize made=static_builders::bytes(p,text.site,at)?;
    if(text.owned){let usize closed=static_builders::close(p,text.site,at)?;}
    return .ok(static_source::View{.site=made,.kind=1,.owned=true});
}
fn Result<static_source::View,errors::Error> static_ranges(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref static_source::View parent,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return static_ranges_metered(source,s,p,table,signatures,parent,depth,result_type,structure,loop_state,0,ref mut fuel);
}
fn Result<static_source::View,errors::Error> static_ranges_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref static_source::View parent,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    var static_source::View value=static_source::View{.site=parent.site,.kind=parent.kind,.owned=parent.owned};
    while(static_source::range_follows_metered(source,s,deadline,fuel)?){
        if(value.kind!=1){return .err(errors::make(3,s.begin));}
        let static_source::View next=if(value.owned){static_owned_range(source,s,p,table,signatures,value.site,depth,result_type,structure,loop_state,deadline,fuel)?}
            else{static_range(source,s,p,table,signatures,value.site,depth,result_type,structure,loop_state,deadline,fuel)?};
        value=next;
    }return .ok(value);
}
fn Result<static_source::View,errors::Error> static_owned_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize parent,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var locals::Table names=locals::snapshot(table);
    if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,ref mut names,parent,at)?;}
    let usize hidden=locals::declare(ref mut names,at,at,192+parent,false)?;
    let static_source::View child=static_range(source,s,p,ref names,signatures,parent,depth,result_type,structure,loop_state,deadline,fuel)?;
    let usize closed=if(signatures.reference_returns){
        let usize keep=reference_results::owners(p,signatures,192+child.site,0,at)?;
        reference_results::release(p,ref names,table.count,keep,at)?
    }else{arrays::release_from(ref names,p,table.count,at)?};return .ok(child);
}
fn Result<static_source::View,errors::Error> static_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize parent,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;let usize open=lexer::punctuation_metered(source,s,91,deadline,fuel)?;
    let usize lo=if(s.kind==46){ir::integer(p,0,12,at)?}
        else{static_range_endpoint(source,s,p,table,signatures,depth+1,result_type,structure,loop_state,deadline,fuel)?};
    if(p.types[lo]!=12){return .err(errors::make(3,at));}
    let usize first=lexer::punctuation_metered(source,s,46,deadline,fuel)?;let usize second=lexer::punctuation_metered(source,s,46,deadline,fuel)?;
    let usize hi=if(s.kind==93){static_builders::scalar(p,parent,0,true,at)?}
        else{static_range_endpoint(source,s,p,table,signatures,depth+1,result_type,structure,loop_state,deadline,fuel)?};
    if(p.types[hi]!=12){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation_metered(source,s,93,deadline,fuel)?;
    discard metadata_budget::visit(fuel,deadline,at)?;
    let usize site=static_builders::range(p,parent,lo,hi,at)?;
    return .ok(static_source::View{.site=site,.kind=1,.owned=true});
}
// The synchronous view adapter has no parked CALL or capture at this
// boundary. Borrow one Bank directly and keep the existing Pratt/Fuel driver.
fn Result<usize,errors::Error> static_range_endpoint(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==metadata_budget::unlimited()){
        return expression(source,s,p,names,signatures,1,depth,12,result_type,structure,flow);
    }
    var expression_work::Bank bank=expression_work::empty_bank();
    let usize value=expression_in_bank(source,s,p,names,signatures,1,depth,12,result_type,structure,flow,ref mut bank,deadline,fuel)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(value);
}
fn Result<usize,errors::Error> static_declaration(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    bool mutable,u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state){
    let static_source::Header header=static_source::header(source,s,table,mutable,terminator,result_type)?;
    return static_initializer(source,s,p,table,signatures,header,terminator,result_type,depth,structure,loop_state);
}
fn Result<usize,errors::Error> static_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    static_source::Header header,u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state){
    let static_source::View value=static_view(source,s,p,table,signatures,depth,result_type,structure,loop_state)?;
    let usize end=lexer::punctuation(source,s,terminator)?;
    if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,table,value.site,header.begin)?;}
    return static_source::bind(p,table,ref header,ref value);
}
fn Result<usize,errors::Error> static_equal(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let usize at=static_source::equal_head(source,s)?;
    let static_source::View left=static_view(source,s,p,table,signatures,depth,result_type,structure,loop_state)?;
    if(left.kind!=1){return .err(errors::make(3,at));}
    if(left.owned){return static_equal_owned(source,s,p,table,signatures,ref left,at,depth,result_type,structure,loop_state);}
    return static_equal_right(source,s,p,table,signatures,left.site,at,depth,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> static_equal_owned(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref static_source::View left,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var locals::Table names=locals::snapshot(table);
    let usize hidden=locals::declare(ref mut names,at,at,192+left.site,false)?;
    let usize value=static_equal_right(source,s,p,ref names,signatures,left.site,at,depth,result_type,structure,loop_state)?;
    let usize closed=arrays::release_from(ref names,p,table.count,at)?;return .ok(value);
}
fn Result<usize,errors::Error> static_equal_right(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize left,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let usize comma=lexer::punctuation(source,s,44)?;
    let static_source::View right=static_view(source,s,p,table,signatures,depth,result_type,structure,loop_state)?;
    if(right.kind!=1){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,41)?;let usize value=static_builders::equal(p,left,right.site,at)?;
    if(right.owned){let usize closed=static_builders::close(p,right.site,at)?;}return .ok(value);
}
fn Result<host_source::Invocation,errors::Error> host_invocation(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize depth,u8 result_type,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    if(result_type==0){return .err(errors::make(3,s.begin));}
    let host_source::Name item=host_source::name(source,s,deadline,fuel)?;
    let host_source::Call call=host_source::signature(p,item.begin,deadline,fuel)?;
    let usize open=lexer::punctuation_with_budget(source,s,40,deadline,fuel)?;
    var usize[32] arguments=[0;32];
    var usize i=0;
    while(i<call.argc){
        if(i!=0){let usize comma=lexer::punctuation_with_budget(source,s,44,deadline,fuel)?;}
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let u8 expected=p.list_operands[call.parameters+i];
        let usize value=if(expected==14){host_source::byte_argument_metered(source,s,p,table,deadline,fuel)?}else{
            raw_expression(source,s,p,table,signatures,1,depth+1,expected,result_type,structure,flow,deadline,fuel)?
        };
        if(p.types[value]!=expected){return .err(errors::make(3,item.begin));}
        arguments[i]=value;i+=1;
    }
    let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;
    let ref usize[] args=ref arguments;
    return host_source::invoke(p,call,args,item.begin,deadline,fuel);
}
fn Result<usize, errors::Error> named_operand(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if(signatures.scalar_host_calls && host_source::qualified(source,s,p,deadline,fuel)?){
        let host_source::Invocation call=host_invocation(source,s,p,table,signatures,depth,result_type,structure,loop_state,deadline,fuel)?;
        if(s.kind==63 || types::host_result_type(expected)){
            if(types::host_result_type(expected) && expected!=128+call.call.result){return .err(errors::make(3,call.at));}
            return host_source::save(p,ref call);
        }
        return host_source::emit(p,ref call);
    }
    let usize at = s.begin;
    if(record_expressions::projected(source,s,p,table,signatures)?){
        return record_expression_read(source,s,p,table,signatures,at,depth,result_type,structure,loop_state);
    }
    let ref literal_collection::Index literals=ref signatures.literals;
    if (word_is(source, s, b"text")) {
        var lexer::State look = lexer::snapshot(s);
        let usize next = lexer::next(source, ref mut look)?;
        let bool qualified=look.kind==58;
        if(qualified && literals.enabled){
            let usize first=lexer::next(source,ref mut look)?;
            let usize second=lexer::punctuation(source,ref mut look,58)?;
            if(word_is(source,ref look,b"equal")){return static_equal(source,s,p,table,signatures,depth,result_type,structure,loop_state);}
            if(word_is(source,ref look,b"bytes")){
                let usize module_name=lexer::next(source,s)?;
                let usize colon=lexer::punctuation(source,s,58)?;
                let usize path=lexer::punctuation(source,s,58)?;
                let usize method=lexer::word(source,s,b"bytes")?;
                let usize open=lexer::punctuation(source,s,40)?;
                let static_source::View view=static_bytes_argument(source,s,p,table,signatures,at,depth,result_type,structure,loop_state)?;
                return static_projection(source,s,p,table,signatures,ref view,at,depth,result_type,structure,loop_state);
            }
        }
        if (qualified) { return utf8_value(source,s,p,table,signatures,depth,result_type,structure,loop_state); }
    }
    if (word_is(source, s, b"true") || word_is(source, s, b"false")) {
        let bool value = word_is(source, s, b"true");
        let usize advanced = lexer::next(source, s)?;
        return ir::boolean(p, value, at);
    }
    if (locals::reserved(source[s.begin..s.end])) { return .err(errors::make(2, at)); }
    let usize begin = s.begin;
    let usize end = s.end;
    let usize index=argument_names::local_metered(source,table,begin,end,deadline,fuel)?;
    let usize advanced=lexer::next_with_budget(source,s,deadline,fuel)?;
    if (s.kind == 40) {
        if (index != 64) { return .err(errors::make(3, at)); }
        let usize target = functions::find(source, signatures, begin, end);
        if (target == 16 || signatures.return_types[target]==13) { return .err(errors::make(3, at)); }
        if(reference_calls::result(signatures,target)){
            let usize result=call_value(source,s,p,table,signatures,target,240,at,depth,result_type,structure,loop_state)?;
            let static_source::View view=static_source::View{.site=result-192,.kind=1,.owned=true};
            return static_projection(source,s,p,table,signatures,ref view,at,depth,result_type,structure,loop_state);
        }
        if(signatures.return_slice_elements[target]!=0){
            return slice_call_read(source,s,p,table,signatures,target,at,depth,result_type,structure,loop_state,false);
        }
        if(signatures.return_lengths[target]!=0) {
            return array_call_read(source,s,p,table,signatures,target,at,depth,result_type,structure,loop_state);
        }
        if(signatures.return_records[target]!=0) {
            return record_call_read(source,s,p,table,signatures,target,at,depth,result_type,structure,loop_state);
        }
        return call_value(source,s,p,table,signatures,target,16,at,depth,result_type,structure,loop_state);
    }
    return binding_operand(source,s,p,table,signatures,index,at,depth,result_type,structure,loop_state);
}
fn Result<usize, errors::Error> binding_operand(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize index, usize at, usize depth, u8 result_type, usize structure, ref mut loops::State loop_state) {
    if (index == 64) { return .err(errors::make(3, at)); }
    let usize register = table.registers[index];
    if(static_source::binding(table,index)){
        let static_source::View view=static_source::View{.site=static_source::site(register),.kind=static_source::kind(register),.owned=false};
        return static_projection(source,s,p,table,signatures,ref view,at,depth,result_type,structure,loop_state);
    }
    if (record_values::binding(table, index)) { return record_values::read(source, s, p, register - 144, at,ref signatures.context); }
    if (arrays::binding(table, index)) {
        if (s.kind == 46) {
            let usize dot = lexer::next(source, s)?;
            if (!word_is(source, s, b"len")) { return .err(errors::make(3, s.begin)); }
            let usize member = lexer::next(source, s)?;
            return arrays::length_value(p, register - 128, at);
        }
        if (s.kind != 91) { return .err(errors::make(3, at)); }
        let usize open = lexer::punctuation(source, s, 91)?;
        let usize subscript = expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if (p.types[subscript] != 12) { return .err(errors::make(3, at)); }
        let usize close = lexer::punctuation(source, s, 93)?;
        return ir::array_read(p, register - 128, subscript, at);
    }
    if (slices::binding(table,index)) {
        if (s.kind == 46) { return slices::member(source,s,p,register-160,at); }
        if (s.kind != 91) { return .err(errors::make(3, at)); }
        let usize open = lexer::next(source, s)?;
        let usize subscript = expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if (p.types[subscript] != 12) { return .err(errors::make(3, at)); }
        let usize close = lexer::punctuation(source, s, 93)?;
        return ir::slice_read(p, register-160, subscript, at);
    }
    if (register >= 128 || s.kind == 91) { return .err(errors::make(3, at)); }
    if (p.slots[register]) { return ir::emit(p, 17, register, 0, at); }
    return .ok(register);
}
// A pending UTF-8 call result stays absent from names during argument exits.
// After publication, computed bounds capture their owner for lexical cleanup.
fn Result<usize,errors::Error> utf8_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    let usize at=text_source::begin(source,s)?;
    if(s.kind==40){
        let array_expressions::Value value=array_grouped_value(source,s,p,table,signatures,10,0,false,at,depth,result_type,structure,loop_state)?;
        if(value.owned){return utf8_temporary_range(source,s,p,table,signatures,value.id,at,value.depth,result_type,structure,loop_state);}
        if(text_source::simple(source,s)?){return text_source::predicate(source,s,p,table,value.id,at);}
        return utf8_computed_range(source,s,p,table,signatures,value.id,at,value.depth,result_type,structure,loop_state);
    }
    if(s.kind==91) {
        let usize literal_at=s.begin;
        let usize temporary=array_literal_value(source,s,p,table,signatures,10,0,false,literal_at,depth+1,result_type,structure,loop_state)?;
        return utf8_temporary_range(source,s,p,table,signatures,temporary,at,depth,result_type,structure,loop_state);
    }
    if((s.kind==2 || s.kind==5)) {
        var lexer::State look=lexer::snapshot(s);
        let usize next=lexer::next(source,ref mut look)?;
        if(look.kind==40) {
            let usize call_at=s.begin;
            if(locals::find(source,table,s.begin,s.end)!=64) {return .err(errors::make(3,call_at));}
            let usize target=functions::find(source,signatures,s.begin,s.end);
            if(target>=16 || target>=signatures.count){return .err(errors::make(3,call_at));}
            if(signatures.return_slice_elements[target]!=0){
                if((signatures.return_slice_elements[target]&127)!=10){return .err(errors::make(3,call_at));}
                let usize name=lexer::next(source,s)?;
                return slice_call_read(source,s,p,table,signatures,target,call_at,depth,result_type,structure,loop_state,true);
            }
            if(signatures.return_types[target]!=10 || signatures.return_lengths[target]==0){return .err(errors::make(3,call_at));}
            let usize temporary=array_results::destination(signatures,target,10,
                signatures.return_lengths[target],false,p,table.function,call_at)?;
            let usize name=lexer::next(source,s)?;
            let usize called=call_value(source,s,p,table,signatures,target,temporary,call_at,
                depth+1,result_type,structure,loop_state)?;
            return utf8_temporary_range(source,s,p,table,signatures,temporary,at,depth,result_type,structure,loop_state);
        }
    }
    if ((s.kind==2 || s.kind==5)) {
        let usize index = locals::find(source, table, s.begin, s.end);
        if (slices::binding(table, index)) { return slices::predicate(source,s,p,table,index,at); }
    }
    let usize id=text_source::argument(source,s,p,table)?;
    if(text_source::simple(source,s)?) {return text_source::predicate(source,s,p,table,id,at);}
    return utf8_computed_range(source,s,p,table,signatures,id,at,depth,result_type,structure,loop_state);
}
// Publish no name to guest lookup, but include the owner in every endpoint exit.
// Simple suffixes retain their original lowering and need no capture-table slot.
fn Result<usize,errors::Error> utf8_temporary_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize id,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    if(text_source::simple(source,s)?) {return text_source::temporary(source,s,p,table,id,at);}
    var locals::Table names=locals::snapshot(table);
    let usize capture=locals::declare(ref mut names,at,at,128+id,false)?;
    let usize value=utf8_computed_range(source,s,p,ref names,signatures,id,at,depth,result_type,structure,loop_state)?;
    let usize dropped=ir::array_drop(p,id,at)?;
    return .ok(value);
}
// Named or captured roots remain visible to existing lexical exit cleanup.
// Evaluate and snapshot the start value before any effects in the end expression.
fn Result<usize,errors::Error> utf8_computed_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize id,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    let usize open=lexer::punctuation(source,s,91)?;
    let usize lo=if(s.kind==46) {ir::integer(p,0,12,at)?}
        else {expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[lo]!=12) {return .err(errors::make(3,at));}
    let usize first=lexer::punctuation(source,s,46)?;
    let usize second=lexer::punctuation(source,s,46)?;
    let usize hi=if(s.kind==93) {arrays::length_value(p,id,at)?}
        else {expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[hi]!=12) {return .err(errors::make(3,at));}
    let usize bracket=lexer::punctuation(source,s,93)?;
    let usize close=lexer::punctuation(source,s,41)?;
    return ir::array_dynamic_utf8(p,id,lo,hi,at);
}
fn Result<record_expressions::Value,errors::Error> record_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return record_value_into(source,s,p,names,signatures,mutable,at,depth,result_type,structure,loop_state,16,0,ref mut fuel);
}
fn Result<record_expressions::Value,errors::Error> record_value_into_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize destination){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    var usize groups=0;while(s.kind==40){if(groups>=signatures.semantic_depth-depth){return .err(errors::make(4,s.begin));}
        let usize next=lexer::next(source,s)?;groups+=1;}
    if(arm_syntax::operand_kind(source,s)!=0){
        return record_conditional_value(source,s,p,names,signatures,mutable,at,depth,result_type,structure,loop_state,destination,groups,0);
    }
    if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
    let usize local=locals::find(source,names,s.begin,s.end);let usize target=functions::find(source,signatures,s.begin,s.end);
    var lexer::State look=lexer::snapshot(s);let usize next=lexer::next(source,ref mut look)?;
    var usize id=16;var bool owned=false;var usize record=32;var usize[16] slots=[0;16];
    if(look.kind==123){record=record_values::named(source,s,ref signatures.context)?;
        let bool opened=record_values::constructor(source,s,record,ref signatures.context)?;
        let record_expressions::Staged staged=record_constructor_fields_staged(source,s,p,names,signatures,record,at,result_type,depth+groups,structure,loop_state)?;
        slots=staged.slots;
    }else if(look.kind==40){
        if(local!=64 || target>=signatures.count || signatures.return_records[target]==0){return .err(errors::make(3,s.begin));}
        record=signatures.return_records[target] as usize-1;
        id=if(destination<16 && p.records.records[destination] as usize==record){destination}
            else{record_results::destination(signatures,target,record,mutable,p,names.function,s.begin)?};
        let usize name=lexer::next(source,s)?;
        let usize called=call_value(source,s,p,names,signatures,target,144+id,at,depth+groups,result_type,structure,loop_state)?;owned=true;
    }else{
        if(!record_values::binding(names,local)){return .err(errors::make(3,s.begin));}
        id=names.registers[local]-144;
        if(id>=16 || id>=p.records.count || p.record_functions[id] as usize!=names.function){return .err(errors::make(3,at));}
        record=p.records.records[id] as usize;let usize name=lexer::next(source,s)?;
    }
    var usize ordinal=0;var u8 tag=0;var usize left=groups;
    while(true){if(tag==0 && s.kind==46){let record_values::Leaf leaf=record_values::path(source,s,p,record,at,ref signatures.context)?;
            ordinal+=leaf.ordinal;record=leaf.record;tag=leaf.tag;}
        if(left==0){break;}let usize close=lexer::punctuation(source,s,41)?;left-=1;
    }
    return .ok(record_expressions::Value{.id=id,.owned=owned,.record=record,.ordinal=ordinal,.tag=tag,.slots=slots,.depth=depth+groups});
}
fn Result<record_expressions::Value,errors::Error> record_value_into(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize destination,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    var usize groups=0;while(s.kind==40){if(groups>=signatures.semantic_depth-depth){return .err(errors::make(4,s.begin));}
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let usize next=lexer::next(source,s)?;groups+=1;}
    if(arm_syntax::operand_kind(source,s)!=0){
        return record_conditional_value(source,s,p,names,signatures,mutable,at,depth,result_type,structure,loop_state,destination,groups,deadline);
    }
    if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
    let usize local=argument_names::local_metered(source,names,s.begin,s.end,deadline,fuel)?;let usize target=functions::find(source,signatures,s.begin,s.end);
    var lexer::State look=lexer::snapshot(s);let usize next=lexer::next(source,ref mut look)?;
    var usize id=16;var bool owned=false;var usize record=32;var usize[16] slots=[0;16];
    if(look.kind==123){record=record_values::named(source,s,ref signatures.context)?;
        let bool opened=record_values::constructor(source,s,record,ref signatures.context)?;
        let record_expressions::Staged staged=record_constructor_fields(source,s,p,names,signatures,record,at,result_type,depth+groups,structure,loop_state,deadline,fuel)?;
        slots=staged.slots;
    }else if(look.kind==40){
        if(local!=64 || target>=signatures.count || signatures.return_records[target]==0){return .err(errors::make(3,s.begin));}
        record=signatures.return_records[target] as usize-1;
        id=if(destination<16 && p.records.records[destination] as usize==record){destination}
            else{record_results::destination(signatures,target,record,mutable,p,names.function,s.begin)?};
        let usize name=lexer::next(source,s)?;
        let usize called=captured_call(source,s,p,names,signatures,target,144+id,at,depth+groups,result_type,structure,loop_state,deadline,fuel)?;owned=true;
    }else{
        if(!record_values::binding(names,local)){return .err(errors::make(3,s.begin));}
        id=names.registers[local]-144;
        if(id>=16 || id>=p.records.count || p.record_functions[id] as usize!=names.function){return .err(errors::make(3,at));}
        record=p.records.records[id] as usize;let usize name=lexer::next(source,s)?;
    }
    var usize ordinal=0;var u8 tag=0;var usize left=groups;
    while(true){if(tag==0 && s.kind==46){let record_values::Leaf leaf=record_values::path_metered(source,s,p,record,at,ref signatures.context,deadline,fuel)?;
            ordinal+=leaf.ordinal;record=leaf.record;tag=leaf.tag;}
        if(left==0){break;}let usize close=lexer::punctuation(source,s,41)?;left-=1;
    }
    return .ok(record_expressions::Value{.id=id,.owned=owned,.record=record,.ordinal=ordinal,.tag=tag,.slots=slots,.depth=depth+groups});
}
// Conditional scratch and duplicate record return staging stay off ordinary
// record atom frames, including the original 32-deep captured CALL path.
fn Result<record_expressions::Value,errors::Error> record_conditional_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize destination,usize groups,usize deadline){
    var usize fuel=metadata_budget::unlimited();
    var joins::Join join=joins::empty(0,mutable);
    if(destination!=16){join=joins::record(p.records.records[destination] as usize,mutable);join.value=144+destination;}
    let bool terminal=value_join_metered(source,s,p,names,signatures,ref mut join,depth+groups,result_type,structure,loop_state,deadline,ref mut fuel)?;
    if(terminal || join.kind!=3){return .err(errors::make(3,at));}
    let usize encoded=joins::finish(p,ref join,at)?;
    return finish_record_conditional(source,s,p,signatures,encoded-144,at,groups,depth+groups,deadline,ref mut fuel);
}
fn Result<record_expressions::Value,errors::Error> finish_record_conditional(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref functions::Table signatures,usize id,usize at,usize groups,usize depth,usize deadline,ref mut usize fuel){
    var usize record=p.records.records[id] as usize;var usize ordinal=0;var u8 tag=0;var usize left=groups;
    while(true){if(tag==0 && s.kind==46){let record_values::Leaf leaf=record_values::path_metered(source,s,p,record,at,ref signatures.context,deadline,fuel)?;
            ordinal+=leaf.ordinal;record=leaf.record;tag=leaf.tag;}
        if(left==0){break;}let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;left-=1;}
    return .ok(record_expressions::Value{.id=id,.owned=true,.record=record,.ordinal=ordinal,.tag=tag,.slots=[0;16],.depth=depth});
}
fn Result<usize,errors::Error> record_expression_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let record_expressions::Value value=record_value(source,s,p,names,signatures,false,at,depth,result_type,structure,loop_state)?;
    return record_expressions::scalar(p,ref value,at);
}
fn Result<usize,errors::Error> record_expression_read_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize at,usize depth,u8 result_type,usize structure,ref mut loops::State flow){
    let record_expressions::Value value=record_value_into_staged(source,s,p,names,signatures,false,at,depth,result_type,structure,flow,16)?;
    return record_expressions::scalar(p,ref value,at);
}
// Field paths contain no expressions: the returned owner is read and dropped
// consecutively, with no lexical capture needed between the two operations.
fn Result<usize,errors::Error> record_call_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize target,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    let usize record=(signatures.return_records[target] as usize)-1;
    let usize temporary=record_results::destination(signatures,target,record,false,p,table.function,at)?;
    let usize called=call_value(source,s,p,table,signatures,target,144+temporary,at,depth+1,result_type,structure,loop_state)?;
    let usize value=record_values::read(source,s,p,temporary,at,ref signatures.context)?;
    let usize dropped=ir::record_drop(p,temporary,at)?;
    return .ok(value);
}
// Finish CALL before snapshotting lexical names. Recursive scalar calls must
// not retain a 64-entry snapshot at every parser frame.
fn Result<usize,errors::Error> slice_call_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize target,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,bool utf8){
    let usize value=call_value(source,s,p,table,signatures,target,176,at,depth+1,result_type,structure,loop_state)?;
    return slice_projection(source,s,p,table,signatures,value,at,depth,result_type,structure,loop_state,utf8);
}
// The anonymous result and retained parents/owners participate in every index
// expression exit. Materialize the scalar before releasing the capture suffix.
fn Result<usize,errors::Error> slice_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize result,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,bool utf8){
    var locals::Table names=locals::snapshot(table);
    let usize retained=result_calls::publish(p,ref mut names,result,at)?;
    let usize captured=locals::declare(ref mut names,at,at,result,ir::exclusive(p,result-160))?;
    var usize value=0;
    if(utf8){
        let usize close=lexer::punctuation(source,s,41)?;
        value=ir::slice_utf8(p,result-160,at)?;
    }else if(s.kind==46){value=slices::member(source,s,p,result-160,at)?;}
    else{
        let usize open=lexer::punctuation(source,s,91)?;
        let usize index=expression(source,s,p,ref names,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if(p.types[index]!=12){return .err(errors::make(3,at));}
        let usize close=lexer::punctuation(source,s,93)?;
        value=ir::slice_read(p,result-160,index,at)?;
    }
    let usize released=arrays::release_from(ref names,p,table.count,at)?;return .ok(value);
}
// Keep the returned owner visible to index-expression exits, then release it
// immediately after materializing the scalar read or length.
fn Result<usize,errors::Error> array_call_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize target,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    let usize temporary=array_results::destination(signatures,target,signatures.return_types[target],
        signatures.return_lengths[target],false,p,table.function,at)?;
    let usize called=call_value(source,s,p,table,signatures,target,temporary,at,depth+1,result_type,structure,loop_state)?;
    return array_temporary_read(source,s,p,table,signatures,temporary,at,depth,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> array_literal_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    array_locals::Projection view,usize at,usize depth,u8 expected,u8 result_type,
    usize structure,ref mut loops::State loop_state){
    if(depth>signatures.semantic_depth || view.groups>signatures.semantic_depth-depth){return .err(errors::make(4,at));}
    var usize i=0;while(i<view.groups){let usize open=lexer::punctuation(source,s,40)?;i+=1;}
    let u8 element=if(view.kind==91 && types::integer(expected)){expected}else{0};
    let usize id=array_literal_value(source,s,p,table,signatures,element,0,false,at,depth+view.groups+1,result_type,structure,loop_state)?;
    i=0;while(i<view.groups){let usize close=lexer::punctuation(source,s,41)?;i+=1;}
    return array_temporary_read(source,s,p,table,signatures,id,at,depth+view.groups,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> array_literal_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 expected,usize expected_length,bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize operand_fuel=metadata_budget::unlimited();
    return array_literal_value_into(source,s,p,table,signatures,expected,expected_length,mutable,at,depth,result_type,structure,loop_state,16,0,ref mut operand_fuel);
}
fn Result<usize,errors::Error> array_literal_value_into(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 expected,usize expected_length,bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize destination,usize deadline,ref mut usize fuel){
    if(!array_locals::is_repeated_metered(source,s,deadline,fuel)?){
        return array_list_value_into(source,s,p,table,signatures,expected,expected_length,mutable,at,depth,result_type,structure,loop_state,destination,deadline,fuel);
    }
    let usize open=lexer::punctuation(source,s,91)?;
    let usize filler=assignment_operand(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel)?;
    let u8 element=p.types[filler];
    if(!types::scalar(element) || (expected!=0 && element!=expected)){return .err(errors::make(3,at));}
    let usize separator=lexer::punctuation(source,s,59)?;let usize length=arrays::count(source,s)?;
    if(expected_length!=0 && expected_length!=length){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,93)?;let usize id=array_locals::site(p,table.function,element,length,mutable,at,destination)?;
    let usize initialized=ir::array_init(p,id,filler,at)?;return .ok(id);
}
// CALL results and literal values have the same completed-owner lifetime:
// register for endpoint exits, materialize one scalar, then promptly drop.
fn Result<usize,errors::Error> array_temporary_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize temporary,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var locals::Table names=locals::snapshot(table);
    let usize capture=locals::declare(ref mut names,at,at,128+temporary,false)?;
    let usize value=array_scalar_read(source,s,p,ref names,signatures,temporary,at,depth,result_type,structure,loop_state)?;
    let usize dropped=ir::array_drop(p,temporary,at)?;return .ok(value);
}
fn Result<usize,errors::Error> array_scalar_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize temporary,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize value=0;
    if(s.kind==91) {
        let usize open=lexer::next(source,s)?;
        let usize index=expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?;
        if(p.types[index]!=12) {return .err(errors::make(3,at));}
        let usize close=lexer::punctuation(source,s,93)?;
        value=ir::array_read(p,temporary,index,at)?;
    } else if(s.kind==46) {
        let usize dot=lexer::next(source,s)?;
        if(!word_is(source,s,b"len")) {return .err(errors::make(3,s.begin));}
        let usize member=lexer::next(source,s)?;
        value=arrays::length_value(p,temporary,at)?;
    } else {return .err(errors::make(3,s.begin));}
    return .ok(value);
}
// A named owner is borrowed by this source atom; only a literal/CALL creates an
// unpublished owner. Callers choose copy, capture, move, or prompt finalization.
fn Result<array_expressions::Value,errors::Error> array_grouped_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 expected,usize length,bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return array_value_into(source,s,p,names,signatures,expected,length,mutable,at,depth,result_type,structure,loop_state,16,0,ref mut fuel);
}
fn Result<array_expressions::Value,errors::Error> array_value_into(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 expected,usize length,bool mutable,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize destination,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let usize groups=if(s.kind==40){array_expressions::open(source,s,depth,signatures.semantic_depth)?}else{0};var usize id=16;var bool owned=false;
    if(arm_syntax::operand_kind(source,s)!=0){
        var joins::Join join=joins::array(expected,length,mutable);
        if(destination!=16){join.value=128+destination;}
        var usize join_fuel=metadata_budget::unlimited();
        let bool terminal=value_join_metered(source,s,p,names,signatures,ref mut join,depth+groups,result_type,structure,loop_state,deadline,ref mut join_fuel)?;
        if(terminal || join.kind!=2){return .err(errors::make(3,at));}
        let usize value=joins::finish(p,ref join,at)?;id=value-128;owned=true;
    }else if(s.kind==91){
        id=array_literal_value_into(source,s,p,names,signatures,expected,length,mutable,at,depth+groups,result_type,structure,loop_state,destination,deadline,fuel)?;owned=true;
    }else{
        if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
        let usize index=argument_names::local_metered(source,names,s.begin,s.end,deadline,fuel)?;let usize target=functions::find(source,signatures,s.begin,s.end);
        var lexer::State look=lexer::snapshot(s);let usize next=lexer::next(source,ref mut look)?;
        if(look.kind==40){
            if(index!=64 || target>=signatures.count || signatures.return_lengths[target]==0){return .err(errors::make(3,s.begin));}
            let u8 element=signatures.return_types[target];let usize size=signatures.return_lengths[target];
            if((expected!=0 && expected!=element) || (length!=0 && length!=size)){return .err(errors::make(3,at));}
            id=array_locals::site(p,names.function,element,size,mutable,s.begin,destination)?;
            let usize name=lexer::next(source,s)?;
            let usize called=captured_call(source,s,p,names,signatures,target,id,at,depth+groups,result_type,structure,loop_state,deadline,fuel)?;owned=true;
        }else{
            if(!arrays::binding(names,index)){return .err(errors::make(3,s.begin));}
            id=names.registers[index]-128;let usize name=lexer::next(source,s)?;
        }
    }
    if(id>=16 || id>=p.arrays.count || p.array_functions[id] as usize!=names.function ||
        (expected!=0 && p.arrays.elements[id]!=expected) || (length!=0 && p.arrays.lengths[id]!=length)){
        return .err(errors::make(3,at));}
    let usize close=array_expressions::close(source,s,groups)?;
    return .ok(array_expressions::Value{.id=id,.owned=owned,.depth=depth+groups});
}
fn Result<usize,errors::Error> array_grouped_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let array_expressions::Value value=array_grouped_value(source,s,p,names,signatures,0,0,false,at,depth,result_type,structure,loop_state)?;
    if(value.owned){return array_temporary_read(source,s,p,names,signatures,value.id,at,value.depth,result_type,structure,loop_state);}
    return array_scalar_read(source,s,p,names,signatures,value.id,at,value.depth,result_type,structure,loop_state);
}
// A nested result becomes an anonymous argument capture only after its CALL
// succeeds. Later arguments and early exits then use the existing mixed cleanup.
fn Result<usize,errors::Error> record_argument_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize record,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let usize at=s.begin;
    let record_expressions::Value value=record_value(source,s,p,names,signatures,false,at,depth,result_type,structure,loop_state)?;
    if(value.tag!=0 || value.record!=record || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
    if(record_expressions::whole(p,ref value) && !value.owned){return record_calls::capture_id(p,names,value.id,record,at);}
    let usize id=record_expressions::materialize(p,names.function,ref value,false,at)?;
    let usize capture=locals::declare(names,at,at,144+id,false)?;return .ok(144+id);
}

fn Result<usize,errors::Error> array_argument_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 element,usize length,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    if(s.kind==40 || arm_syntax::operand_kind(source,s)!=0){let usize at=s.begin;
        let array_expressions::Value value=array_grouped_value(source,s,p,names,signatures,element,length,false,at,depth,result_type,structure,loop_state)?;
        if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
        if(!value.owned){return array_calls::capture_id(p,names,value.id,element,length,at);}
        let usize captured=locals::declare(names,at,at,128+value.id,false)?;return .ok(128+value.id);
    }
    if(s.kind==91) {
        let usize at=s.begin;
        if(!array_locals::is_repeated(source,s)?){
            let usize temporary=array_list_value(source,s,p,names,signatures,element,length,false,at,depth+1,result_type,structure,loop_state)?;
            if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
            let usize captured=locals::declare(names,at,at,128+temporary,false)?;
            return .ok(128+temporary);
        }
        let usize open=lexer::next(source,s)?;
        let usize value=expression(source,s,p,names,signatures,1,depth+1,element,result_type,structure,loop_state)?;
        if(p.types[value]!=element) {return .err(errors::make(3,at));}
        let usize separator=lexer::punctuation(source,s,59)?;
        let usize repeated=arrays::count(source,s)?;
        if(repeated!=length) {return .err(errors::make(3,at));}
        let usize close=lexer::punctuation(source,s,93)?;
        if(s.kind!=44 && s.kind!=41) {return .err(errors::make(3,s.begin));}
        let usize temporary=ir::array_in(p,names.function,element,length,false,at)?;
        let usize initialized=ir::array_init(p,temporary,value,at)?;
        let usize captured=locals::declare(names,at,at,128+temporary,false)?;
        return .ok(128+temporary);
    }
    if((s.kind==2 || s.kind==5)) {
        var lexer::State look=lexer::snapshot(s);
        let usize next=lexer::next(source,ref mut look)?;
        if(look.kind==40) {
            let usize at=s.begin;
            if(locals::find(source,names,s.begin,s.end)!=64) {return .err(errors::make(3,at));}
            let usize target=functions::find(source,signatures,s.begin,s.end);
            let usize temporary=array_results::destination(signatures,target,element,length,false,p,names.function,at)?;
            let usize name=lexer::next(source,s)?;
            let usize called=call_value(source,s,p,names,signatures,target,temporary,at,depth+1,result_type,structure,loop_state)?;
            if(s.kind!=44 && s.kind!=41) {return .err(errors::make(3,s.begin));}
            let usize captured=locals::declare(names,at,at,128+temporary,false)?;
            return .ok(128+temporary);
        }
    }
    return array_calls::capture_raw(source,s,p,names,element,length);
}
// A fresh literal or owned CALL result becomes a hidden owner before endpoints.
// Publishing the owner first makes every lexical exit close the view before DROP.
fn Result<slice_calls::Capture,errors::Error> slice_temporary_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 encoded,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let u8 element=encoded & 127;let bool exclusive=(encoded & 128)!=0;
    var usize id=16;
    if(s.kind==91 && !array_locals::is_repeated(source,s)?){
        id=array_list_value(source,s,p,names,signatures,element,0,exclusive,at,depth+1,result_type,structure,loop_state)?;
    }else if(s.kind==91){
        let usize open=lexer::next(source,s)?;
        let usize fill=expression(source,s,p,names,signatures,1,depth+1,element,result_type,structure,loop_state)?;
        if(p.types[fill]!=element){return .err(errors::make(3,at));}
        let usize separator=lexer::punctuation(source,s,59)?;
        let usize length=arrays::count(source,s)?;
        let usize close=lexer::punctuation(source,s,93)?;
        id=ir::array_in(p,names.function,element,length,exclusive,at)?;
        let usize initialized=ir::array_init(p,id,fill,at)?;
    }else{
        if((s.kind!=2 && s.kind!=5) || locals::find(source,names,s.begin,s.end)!=64){return .err(errors::make(3,s.begin));}
        let usize target=functions::find(source,signatures,s.begin,s.end);
        if(target>=signatures.count){return .err(errors::make(3,s.begin));}
        if(signatures.return_slice_elements[target]!=0){
            if(signatures.return_slice_elements[target]!=encoded){return .err(errors::make(3,s.begin));}
            let usize name=lexer::next(source,s)?;
            let usize value=call_value(source,s,p,names,signatures,target,176,at,depth+1,result_type,structure,loop_state)?;
            if(s.kind!=44 && s.kind!=41 && s.kind!=91){return .err(errors::make(3,s.begin));}
            let usize retained=result_calls::publish(p,names,value,at)?;
            let usize captured=locals::declare(names,at,at,value,exclusive)?;
            return .ok(slice_calls::Capture{.value=value,.root=16,.parent=if(s.kind==91){value-160}else{16},.exclusive=exclusive,.offset=at});
        }
        id=array_results::destination(signatures,target,element,signatures.return_lengths[target],exclusive,p,names.function,at)?;
        let usize name=lexer::next(source,s)?;
        let usize called=call_value(source,s,p,names,signatures,target,id,at,depth+1,result_type,structure,loop_state)?;
    }
    if(s.kind!=91 && s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
    let usize owner=locals::declare(names,at,at,128+id,exclusive)?;
    return .ok(slice_calls::Capture{.value=0,.root=id,.parent=16,.exclusive=exclusive,.offset=at});
}
// Keep endpoint parsing and its capture descriptor off the scalar CALL frame.
// The root or parent is not newly borrowed until both endpoints complete.
fn Result<usize,errors::Error> slice_argument_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize parameter,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let usize reference=s.begin;
    let u8 encoded=slice_calls::prefix(source,s,signatures,parameter)?;
    return slice_actual_raw(source,s,p,names,signatures,encoded,reference,depth,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> slice_actual_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 encoded,usize reference,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var lexer::State look=lexer::snapshot(s);
    if((s.kind==2 || s.kind==5)){let usize next=lexer::next(source,ref mut look)?;}
    let slice_calls::Capture captured=if(s.kind==91 || ((s.kind==2 || s.kind==5) && look.kind==40)){
        slice_temporary_raw(source,s,p,names,signatures,encoded,reference,depth,result_type,structure,loop_state)?
    }else{slice_calls::capture_raw(source,s,p,names,encoded,reference)?};
    if(captured.root==16 && captured.parent==16){return .ok(captured.value);}
    let usize at=captured.offset;
    if(s.kind==44 || s.kind==41){
        let usize lo=ir::integer(p,0,12,at)?;
        let usize hi=arrays::length_value(p,captured.root,at)?;
        return slice_calls::range_raw(p,names,ref captured,lo,hi);
    }
    let usize open=lexer::punctuation(source,s,91)?;
    let usize lo=if(s.kind==46){ir::integer(p,0,12,at)?}
        else{expression(source,s,p,names,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[lo]!=12){return .err(errors::make(3,at));}
    let usize first=lexer::punctuation(source,s,46)?;let usize second=lexer::punctuation(source,s,46)?;
    let usize hi=if(s.kind==93){if(captured.parent<16){ir::slice_length(p,captured.parent,at)?}else{arrays::length_value(p,captured.root,at)?}}
        else{expression(source,s,p,names,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[hi]!=12){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,93)?;
    if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
    return slice_calls::range_raw(p,names,ref captured,lo,hi);
}
// Image and universal view arguments join the same lexical suffix as native
// owner/loan captures before later arguments and their nonlocal exits execute.
fn Result<usize,errors::Error> reference_argument_raw(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize parameter,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    if(!reference_calls::image_argument_raw(source,s,names)? && !reference_calls::returned_atom_raw(source,s,names,signatures)?){
        return slice_argument_raw(source,s,p,names,signatures,parameter,depth,result_type,structure,loop_state);
    }
    let usize at=s.begin;let usize prefix=lexer::word(source,s,b"ref")?;
    let static_source::View value=static_view(source,s,p,names,signatures,depth,result_type,structure,loop_state)?;
    if(value.kind!=1 || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
    if(value.owned){
        if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,names,value.site,at)?;}
        let usize hidden=locals::declare(names,at,at,192+value.site,false)?;
    }
    return .ok(192+value.site);
}
fn Result<usize,errors::Error> record_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize record,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    let record_expressions::Value value=record_value_into(source,s,p,names,signatures,false,at,depth,result_type,structure,loop_state,16,deadline,fuel)?;
    if(value.tag!=0 || value.record!=record || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(record_expressions::whole(p,ref value) && !value.owned){return record_calls::capture_id_metered(p,names,value.id,record,at,deadline,fuel);}
    let usize id=record_expressions::materialize(p,names.function,ref value,false,at)?;
    let usize capture=locals::declare(names,at,at,144+id,false)?;return .ok(144+id);
}

fn Result<usize,errors::Error> array_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 element,usize length,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if(s.kind==40 || arm_syntax::operand_kind(source,s)!=0){let usize at=s.begin;
        let array_expressions::Value value=array_value_into(source,s,p,names,signatures,element,length,false,at,depth,result_type,structure,loop_state,16,deadline,fuel)?;
        if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
        if(!value.owned){return array_calls::capture_id_metered(p,names,value.id,element,length,at,deadline,fuel);}
        let usize captured=locals::declare(names,at,at,128+value.id,false)?;return .ok(128+value.id);
    }
    if(s.kind==91) {
        let usize at=s.begin;
        if(!array_locals::is_repeated_metered(source,s,deadline,fuel)?){
            let usize temporary=array_list_value_into(source,s,p,names,signatures,element,length,false,at,depth+1,result_type,structure,loop_state,16,deadline,fuel)?;
            if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
            let usize captured=locals::declare(names,at,at,128+temporary,false)?;
            return .ok(128+temporary);
        }
        let usize temporary=repeated_argument(source,s,p,names,signatures,element,length,false,at,depth,result_type,structure,loop_state,1,deadline,fuel)?;
        let usize captured=locals::declare(names,at,at,128+temporary,false)?;
        return .ok(128+temporary);
    }
    if((s.kind==2 || s.kind==5)) {
        var lexer::State look=lexer::snapshot(s);
        let usize next=lexer::next(source,ref mut look)?;
        if(look.kind==40) {
            let usize at=s.begin;
            if(argument_names::local_metered(source,names,s.begin,s.end,deadline,fuel)?!=64) {return .err(errors::make(3,at));}
            let usize target=argument_names::target(source,signatures,s.begin,s.end)?;
            let usize temporary=array_results::destination(signatures,target,element,length,false,p,names.function,at)?;
            let usize name=lexer::next(source,s)?;
            let usize called=captured_call(source,s,p,names,signatures,target,temporary,at,depth+1,result_type,structure,loop_state,deadline,fuel)?;
            if(s.kind!=44 && s.kind!=41) {return .err(errors::make(3,s.begin));}
            let usize captured=locals::declare(names,at,at,128+temporary,false)?;
            return .ok(128+temporary);
        }
    }
    return array_calls::capture(source,s,p,names,element,length,deadline,fuel);
}
// A fresh literal or owned CALL result becomes a hidden owner before endpoints.
// Publishing the owner first makes every lexical exit close the view before DROP.
fn Result<slice_calls::Capture,errors::Error> slice_temporary(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 encoded,usize at,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let u8 element=encoded & 127;let bool exclusive=(encoded & 128)!=0;
    var usize id=16;
    if(s.kind==91 && !array_locals::is_repeated_metered(source,s,deadline,fuel)?){
        id=array_list_value_into(source,s,p,names,signatures,element,0,exclusive,at,depth+1,result_type,structure,loop_state,16,deadline,fuel)?;
    }else if(s.kind==91){
        id=repeated_argument(source,s,p,names,signatures,element,0,exclusive,at,depth,result_type,structure,loop_state,2,deadline,fuel)?;
    }else{
        if((s.kind!=2 && s.kind!=5) || argument_names::local(source,names,s.begin,s.end)?!=64){return .err(errors::make(3,s.begin));}
        let usize target=argument_names::target(source,signatures,s.begin,s.end)?;
        if(target>=signatures.count){return .err(errors::make(3,s.begin));}
        if(signatures.return_slice_elements[target]!=0){
            if(signatures.return_slice_elements[target]!=encoded){return .err(errors::make(3,s.begin));}
            let usize name=lexer::next(source,s)?;
            let usize value=captured_call(source,s,p,names,signatures,target,176,at,depth+1,result_type,structure,loop_state,deadline,fuel)?;
            if(s.kind!=44 && s.kind!=41 && s.kind!=91){return .err(errors::make(3,s.begin));}
            let usize retained=result_calls::publish(p,names,value,at)?;
            let usize captured=locals::declare(names,at,at,value,exclusive)?;
            return .ok(slice_calls::Capture{.value=value,.root=16,.parent=if(s.kind==91){value-160}else{16},.exclusive=exclusive,.offset=at});
        }
        id=array_results::destination(signatures,target,element,signatures.return_lengths[target],exclusive,p,names.function,at)?;
        let usize name=lexer::next(source,s)?;
        let usize called=captured_call(source,s,p,names,signatures,target,id,at,depth+1,result_type,structure,loop_state,deadline,fuel)?;
    }
    if(s.kind!=91 && s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
    let usize owner=locals::declare(names,at,at,128+id,exclusive)?;
    return .ok(slice_calls::Capture{.value=0,.root=id,.parent=16,.exclusive=exclusive,.offset=at});
}
// Keep endpoint parsing and its capture descriptor off the scalar CALL frame.
// The root or parent is not newly borrowed until both endpoints complete.
fn Result<usize,errors::Error> slice_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize parameter,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize reference=s.begin;
    let u8 encoded=slice_calls::prefix(source,s,signatures,parameter)?;
    return slice_actual(source,s,p,names,signatures,encoded,reference,depth,result_type,structure,loop_state,deadline,fuel);
}
fn Result<usize,errors::Error> slice_actual(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 encoded,usize reference,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(s);
    if((s.kind==2 || s.kind==5)){let usize next=lexer::next(source,ref mut look)?;}
    let slice_calls::Capture captured=if(s.kind==91 || ((s.kind==2 || s.kind==5) && look.kind==40)){
        slice_temporary(source,s,p,names,signatures,encoded,reference,depth,result_type,structure,loop_state,deadline,fuel)?
    }else{slice_calls::capture(source,s,p,names,encoded,reference)?};
    if(captured.root==16 && captured.parent==16){return .ok(captured.value);}
    var argument_work::State w=argument_work::begin(*s,3,12,0,names.function,captured.offset);
    w.root=captured.root;w.parent=captured.parent;
    var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let usize allowance=metadata_budget::reset(ref mut meter,w.at)?;
        let bool done=argument_work::advance(source,s,p,ref mut w,ref mut meter)?;
        let u8 request=w.request;
        if(request==1){let usize value=assignment_operand(source,s,p,names,signatures,depth+1,12,result_type,structure,loop_state,deadline,fuel)?;
            let usize resumed=argument_work::resume(ref mut w,request,value)?;}
        else if(request==2){let usize lo=w.lo;let usize hi=w.hi;
            let usize value=slice_calls::range(p,names,ref captured,lo,hi)?;
            let usize resumed=argument_work::resume(ref mut w,request,value)?;}
    }return argument_work::prepared(ref w);
}
// Image and universal view arguments join the same lexical suffix as native
// owner/loan captures before later arguments and their nonlocal exits execute.
fn Result<usize,errors::Error> reference_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    usize parameter,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(!reference_calls::image_argument_metered(source,s,names,deadline,fuel)? && !reference_calls::returned_atom_metered(source,s,names,signatures,deadline,fuel)?){
        return slice_argument(source,s,p,names,signatures,parameter,depth,result_type,structure,loop_state,deadline,fuel);
    }
    let usize at=s.begin;let usize prefix=lexer::word_metered(source,s,b"ref",deadline,fuel)?;
    let static_source::View value=static_view_metered(source,s,p,names,signatures,depth,result_type,structure,loop_state,deadline,fuel)?;
    if(value.kind!=1 || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
    if(value.owned){
        if(signatures.reference_returns){let usize roots=reference_results::publish(p,signatures,names,value.site,at)?;}
        let usize hidden=locals::declare(names,at,at,192+value.site,false)?;
    }
    return .ok(192+value.site);
}
fn Result<usize,errors::Error> repeated_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 element,usize length,bool exclusive,usize at,usize depth,u8 result_type,usize structure,
    ref mut loops::State flow,u8 mode,usize deadline,ref mut usize fuel){
    var argument_work::State w=argument_work::begin(*s,mode,element,length,names.function,at);w.exclusive=exclusive;
    var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let usize allowance=metadata_budget::reset(ref mut meter,at)?;
        let bool done=argument_work::advance(source,s,p,ref mut w,ref mut meter)?;
        if(w.request==1){let usize value=assignment_operand(source,s,p,names,signatures,depth+1,element,result_type,structure,flow,deadline,fuel)?;
            let usize resumed=argument_work::resume(ref mut w,1,value)?;}}
    return argument_work::prepared(ref w);
}
// Internal raw/staged seam for acquisition IR, error, token and capture parity.
pub fn Result<usize,errors::Error> acquire_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 kind,usize parameter,u8 element,usize length,usize depth,u8 result_type,usize structure,
    ref mut loops::State flow,bool staged){
    var usize operand_fuel=metadata_budget::unlimited();
    if(kind==1){return if(staged){array_argument(source,s,p,names,signatures,element,length,depth,result_type,structure,flow,0,ref mut operand_fuel)}
        else{array_argument_raw(source,s,p,names,signatures,element,length,depth,result_type,structure,flow)};}
    if(kind==2){return if(staged){record_argument(source,s,p,names,signatures,parameter,depth,result_type,structure,flow,0,ref mut operand_fuel)}
        else{record_argument_raw(source,s,p,names,signatures,parameter,depth,result_type,structure,flow)};}
    if(kind==3){return if(staged){slice_argument(source,s,p,names,signatures,parameter,depth,result_type,structure,flow,0,ref mut operand_fuel)}
        else{slice_argument_raw(source,s,p,names,signatures,parameter,depth,result_type,structure,flow)};}
    return if(staged){reference_argument(source,s,p,names,signatures,parameter,depth,result_type,structure,flow,0,ref mut operand_fuel)}
        else{reference_argument_raw(source,s,p,names,signatures,parameter,depth,result_type,structure,flow)};
}
// All result kinds share argument evaluation and capture cleanup. Destinations
// 0..15 are dead array sites, 16 is scalar, and 144..159 are dead record sites.
fn Result<usize,errors::Error> call_value(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize destination,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    if(depth>signatures.semantic_depth) {return .err(errors::make(4,at));}
    if(destination==16 && (signatures.return_lengths[target]!=0 || signatures.return_records[target]!=0)) {return .err(errors::make(3,at));}
    var bool plain=destination==16;var usize i=0;
    while(i<signatures.arities[target]){let usize parameter=target*8+i;
        if(signatures.param_slices[parameter] || signatures.param_lengths[parameter]!=0 || signatures.param_records[parameter]!=0){plain=false;}i+=1;
    }
    if(plain){return scalar_call(source,s,p,table,signatures,target,at,depth,result_type,structure,loop_state);}
    var usize fuel=metadata_budget::unlimited();
    return captured_call(source,s,p,table,signatures,target,destination,at,depth,result_type,structure,loop_state,0,ref mut fuel);
}
// No aggregate formal can capture a temporary across scalar argument evaluation.
// Keep the 64-entry lexical snapshot out of every scalar recursion frame.
fn Result<usize,errors::Error> scalar_call(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    let usize open=lexer::punctuation(source,s,40)?;var usize[8] arguments=[0;8];var usize arity=0;
    while(s.kind!=41){
        if(arity>=8){return .err(errors::make(4,s.begin));}
        let u8 tag=if(arity<signatures.arities[target]){signatures.param_types[target*8+arity]}else{0};
        arguments[arity]=expression(source,s,p,table,signatures,1,depth+1,tag,result_type,structure,loop_state)?;
        if(arity>=signatures.arities[target]){return .err(errors::make(3,at));}
        let u8 actual=p.types[arguments[arity]];
        if(actual!=tag){
            if(signatures.context.modules==0 && types::scalar(tag) && types::scalar(actual)){
                return .err(errors::argument_type(at,tag,actual,signatures.param_begins[target*8+arity]));
            }
            return .err(errors::make(3,at));
        }
        arity+=1;if(s.kind==41){break;}
        let usize comma=lexer::punctuation(source,s,44)?;if(s.kind==41){return .err(errors::make(2,s.begin));}
    }
    if(arity!=signatures.arities[target]){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,41)?;
    return ir::call(p,target,ref arguments[..arity],at);
}
fn Result<usize,errors::Error> captured_call(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize destination,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    if(destination==16 && (signatures.return_lengths[target]!=0 || signatures.return_records[target]!=0)){return .err(errors::make(3,at));}
    let usize zero=if(destination==176){ir::integer(p,0,12,at)?}else{128};
    var call_operand_work::State w=call_operand_work::begin(table,*s,target,at,depth);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=aggregate_calls::advance(source,s,p,signatures,destination,ref mut w,ref mut meter)?;
        let u8 request=w.request;let usize parameter=w.parameter;let usize record=w.record;let usize length=w.length;let u8 tag=w.tag;var usize value=256;
        if(request==1){value=assignment_operand(source,s,p,ref w.names,signatures,depth+1,w.tag,result_type,structure,flow,deadline,fuel)?;}
        else if(request==2){var bool prefix=w.prefix;
            if(prefix && !w.sliced){value=call_prefix::stable_metered(source,s,p,ref w.names,w.tag,w.length,w.record,depth,deadline,fuel)?;if(value==256){prefix=false;}}
            if(value==256){if(w.sliced){value=if(reference_calls::parameter(signatures,w.parameter)){
                    reference_argument(source,s,p,ref mut w.names,signatures,parameter,depth,result_type,structure,flow,deadline,fuel)?
                }else{slice_argument(source,s,p,ref mut w.names,signatures,parameter,depth,result_type,structure,flow,deadline,fuel)?};}
                else if(w.record!=0){value=record_argument(source,s,p,ref mut w.names,signatures,record-1,depth,result_type,structure,flow,deadline,fuel)?;}
                else{value=array_argument(source,s,p,ref mut w.names,signatures,tag,length,depth,result_type,structure,flow,deadline,fuel)?;}}
            w.prefix=prefix;
        }else if(request==3){value=if(reference_calls::result(signatures,target)){
                reference_results::call(p,signatures,table,ref w.names,target,ref w.arguments[..w.arity],at)?
            }else{result_calls::finish(p,table,ref w.names,signatures,target,ref w.arguments[..w.arity],zero,at)?};}
        if(request!=0){let usize resumed=call_operand_work::resume(ref mut w,request,value)?;}
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return call_operand_work::prepared(ref w);
}
// Internal comparison seam: same prepared source/IR, independent outer CALL loop.
pub fn Result<usize,errors::Error> specialized_call(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize destination,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State flow,bool staged){
    if(staged){
        var usize fuel=metadata_budget::unlimited();
        return captured_call(source,s,p,table,signatures,target,destination,at,depth,result_type,structure,flow,0,ref mut fuel);
    }
    return captured_call_raw(source,s,p,table,signatures,target,destination,at,depth,result_type,structure,flow);
}
fn Result<usize,errors::Error> captured_call_raw(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize destination,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state) {
    if(depth>signatures.semantic_depth) {return .err(errors::make(4,at));}
    if(destination==16 && (signatures.return_lengths[target]!=0 || signatures.return_records[target]!=0)) {return .err(errors::make(3,at));}
    let usize zero=if(destination==176){ir::integer(p,0,12,at)?}else{128};
    let usize open=lexer::punctuation(source,s,40)?;
    var usize[8] arguments=[0;8];var usize arity=0;
    // Scalars and bare immutable owners need no hidden lexical captures. Finish
    // this prefix before a separate frame retains any capture-table snapshot.
    while(s.kind!=41 && arity<signatures.arities[target]){
        let usize parameter=target*8+arity;
        if(signatures.param_slices[parameter]){break;}
        let u8 tag=signatures.param_types[parameter];
        let usize length=signatures.param_lengths[parameter];let usize record=signatures.param_records[parameter] as usize;
        if(length!=0 || record!=0){
            let usize stable=call_prefix::stable(source,s,p,table,tag,length,record,depth)?;
            if(stable==256){break;}arguments[arity]=stable;
        }else{
            arguments[arity]=expression(source,s,p,table,signatures,1,depth+1,tag,result_type,structure,loop_state)?;
            if(p.types[arguments[arity]]!=tag){return .err(errors::make(3,at));}
        }
        arity+=1;if(s.kind==41){break;}
        let usize comma=lexer::punctuation(source,s,44)?;if(s.kind==41){return .err(errors::make(2,s.begin));}
    }
    return captured_tail_raw(source,s,p,table,signatures,target,destination,at,depth,result_type,structure,loop_state,ref mut arguments,arity,zero);
}
fn Result<usize,errors::Error> captured_tail_raw(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table table,ref functions::Table signatures,usize target,usize destination,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,ref mut usize[] arguments,usize first,usize zero){
    var usize operand_fuel=metadata_budget::unlimited();
    var locals::Table names=locals::snapshot(table);var usize arity=first;
    while(s.kind!=41) {
        if(arity>=8) {return .err(errors::make(4,s.begin));}
        let u8 tag=if(arity<signatures.arities[target]){signatures.param_types[target*8+arity]}else{0};
        let usize length=if(arity<signatures.arities[target]){signatures.param_lengths[target*8+arity]}else{0};
        let usize record=if(arity<signatures.arities[target]){signatures.param_records[target*8+arity] as usize}else{0};
        if(arity<signatures.arities[target] && signatures.param_slices[target*8+arity]) {
            arguments[arity]=if(reference_calls::parameter(signatures,target*8+arity)){
                reference_argument(source,s,p,ref mut names,signatures,target*8+arity,depth,result_type,structure,loop_state,0,ref mut operand_fuel)?
            }else{slice_argument(source,s,p,ref mut names,signatures,target*8+arity,depth,result_type,structure,loop_state,0,ref mut operand_fuel)?};
        }
        else if(record!=0) {arguments[arity]=record_argument(source,s,p,ref mut names,signatures,record-1,depth,result_type,structure,loop_state,0,ref mut operand_fuel)?;}
        else if(length!=0) {arguments[arity]=array_argument(source,s,p,ref mut names,signatures,tag,length,depth,result_type,structure,loop_state,0,ref mut operand_fuel)?;}
        else {
            arguments[arity]=expression(source,s,p,ref names,signatures,1,depth+1,tag,result_type,structure,loop_state)?;
            if(arity>=signatures.arities[target] || p.types[arguments[arity]]!=tag) {return .err(errors::make(3,at));}
        }
        arity+=1;
        if(s.kind==41) {break;}
        let usize comma=lexer::punctuation(source,s,44)?;
        if(s.kind==41) {return .err(errors::make(2,s.begin));}
    }
    if(arity!=signatures.arities[target]) {return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,41)?;
    if(reference_calls::result(signatures,target)){return reference_results::call(p,signatures,table,ref names,target,arguments[..arity],at);}
    if(destination==176){return result_calls::finish(p,table,ref names,signatures,target,arguments[..arity],zero,at);}
    let usize call_pc=p.count;
    let usize called=if(destination<16){ir::array_call(p,target,destination,arguments[..arity],at)?}
        else if(destination>=144 && destination<160){ir::record_call(p,target,destination-144,arguments[..arity],at)?}
        else{ir::call(p,target,arguments[..arity],at)?};
    if(reference_calls::target(signatures,target)){let usize promoted=reference_calls::promote(p,call_pc,at)?;}
    let usize dropped=arrays::release_from(ref names,p,table.count,at)?;
    return .ok(if(destination<16){128+destination}else if(destination>=144 && destination<160){destination}else{called});
}
// Read-only postfix lookahead supplies no bool context to a Result-producing
// atom. Nested calls/groups own their own suffixes; the real parser still checks
// every token and evaluates the expression exactly once.
fn Result<bool,errors::Error> result_property(ref u8[] source,ref lexer::State s){
    var lexer::State look=lexer::snapshot(s);
    var usize parens=0;var usize braces=0;var usize brackets=0;var bool started=false;
    while(look.kind!=0){
        if(parens==0 && braces==0 && brackets==0){
            if(look.kind==46 && started){
                let usize dot=lexer::next(source,ref mut look)?;
                if(look.kind==46){return .ok(false);}
                if(word_is(source,ref look,b"is_ok")){return .ok(true);}
                continue;
            }
            if(look.kind==59 || look.kind==44 || look.kind==41 || look.kind==125 || look.kind==93){return .ok(false);}
            if(started && (precedence(look.kind)!=0 || word_is(source,ref look,b"as"))){return .ok(false);}
        }
        if(look.kind==40){parens+=1;}else if(look.kind==41){if(parens==0){return .ok(false);}parens-=1;}
        else if(look.kind==123){braces+=1;}else if(look.kind==125){if(braces==0){return .ok(false);}braces-=1;}
        else if(look.kind==91){brackets+=1;}else if(look.kind==93){if(brackets==0){return .ok(false);}brackets-=1;}
        started=true;let usize next=lexer::next(source,ref mut look)?;
    }return .ok(false);
}
// CASE24 tests the already evaluated Result. Both paths initialize one bool
// slot; no payload is re-evaluated, moved or given a new cleanup obligation.
fn Result<usize,errors::Error> result_is_ok(ref mut ir::Program p,usize value,usize at){
    if(host_source::is_saved(p,value)){return host_source::project(p,value,2,at);}
    if(value>=128 || p.types[value]<5 || p.types[value]>8){return .err(errors::make(3,at));}
    let usize slot=ir::slot(p,2,at)?;
    let ir::Case branch=ir::branch_case(p,value,1,at)?;
    let usize yes=ir::boolean(p,true,at)?;
    let usize positive=ir::raw(p,18,slot,yes,0,at)?;
    let usize skip=ir::raw(p,19,0,0,0,at)?;
    let usize failure=p.count;let usize patched=ir::patch(p,branch.instruction,failure,at)?;
    let usize no=ir::boolean(p,false,at)?;
    let usize negative=ir::raw(p,18,slot,no,0,at)?;
    let usize join=p.count;let usize continued=ir::patch(p,skip,join,at)?;
    return ir::emit(p,17,slot,0,at);
}
// Postfix propagation and Result inspection bind before unary/binary operators.
// The operand parser recurses through primary for unary operators.
fn Result<usize, errors::Error> primary(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let u8 context=if(expected!=0 && !types::tagged(expected) && result_property(source,s)?){0}else{expected};
    var usize value=operand(source,s,p,table,signatures,depth,context,result_type,structure,loop_state,deadline,fuel)?;
    while(s.kind==63 || s.kind==46) {
        let usize at=s.begin;
        if(s.kind==46){
            // A range delimiter belongs to the enclosing slice parser. It is
            // not a Result member, including after a computed lower endpoint.
            var lexer::State look=lexer::snapshot(s);let usize next=lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
            if(look.kind==46){break;}
            let usize dot=lexer::next_with_budget(source,s,deadline,fuel)?;
            if(!word_is(source,s,b"is_ok")){return .err(errors::make(3,at));}
            let usize member=lexer::next_with_budget(source,s,deadline,fuel)?;
            value=result_is_ok(p,value,at)?;continue;
        }
        let usize next=lexer::next_with_budget(source,s,deadline,fuel)?;
        if(signatures.scalar_host_calls && host_source::is_saved(p,value)){
            value=host_source::propagate(p,table,value,result_type,at)?;
        }else{value=propagation::lower(p,table,value,result_type,at)?;}
    }
    return .ok(value);
}
// Casts bind after unary/postfix work and before every binary operator.
fn Result<usize,errors::Error> converted(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,usize depth,u8 expected,u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let bool explicit=casts::follows(source,s)?;
    let u8 context=if(explicit) {0} else {expected};
    var usize value=primary(source,s,p,table,signatures,depth,context,result_type,structure,loop_state,deadline,fuel)?;
    while(word_is(source,s,b"as")) {
        let usize at=s.begin;
        let usize keyword=lexer::next_with_budget(source,s,deadline,fuel)?;
        let u8 target=types::parse(source,s)?;
        value=ir::widen(p,value,target,at)?;
    }
    return .ok(value);
}
fn Result<usize, errors::Error> expression(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, u8 minimum, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state) {
    var usize fuel=metadata_budget::unlimited();
    return raw_expression(source,s,p,table,signatures,minimum,depth,expected,result_type,structure,loop_state,0,ref mut fuel);
}
fn Result<usize, errors::Error> raw_expression(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, u8 minimum, usize depth, u8 expected, u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    var usize left = converted(source,s,p,table,signatures,depth,expected,result_type,structure,loop_state,deadline,fuel)?;
    while (precedence(s.kind) >= minimum) {
        let u8 kind = s.kind;
        let u8 level = precedence(s.kind);
        let u8 operation = opcode(s.kind);
        let usize at = s.begin;
        let usize advanced = lexer::next_with_budget(source,s,deadline,fuel)?;
        if (kind == 132 || kind == 133) {
            if (p.types[left] != 2) { return .err(errors::make(3, at)); }
            let usize slot = ir::slot(p, 2, at)?;
            let usize initial = ir::raw(p, 18, slot, left, 0, at)?;
            let usize jump = ir::raw(p, if (kind == 132) { 20 } else { 21 }, 0, left, 0, at)?;
            let usize right = raw_expression(source,s,p,table,signatures,level + 1,depth + 1,expected,result_type,structure,loop_state,deadline,fuel)?;
            if (p.types[right] != 2) { return .err(errors::make(3, at)); }
            let usize stored = ir::raw(p, 18, slot, right, 0, at)?;
            let usize target = p.count;
            let usize patched = ir::patch(p, jump, target, at)?;
            left = ir::emit(p, 17, slot, 0, at)?;
            continue;
        }
        let u8 context=p.types[left];
        let usize right = raw_expression(source,s,p,table,signatures,level + 1,depth + 1,context,result_type,structure,loop_state,deadline,fuel)?;
        if (!types::scalar(p.types[left]) || p.types[left] != p.types[right] || ((operation < 11 || operation > 12) && !types::integer(p.types[left]))) { return .err(errors::make(3, at)); }
        left = ir::emit(p, operation, left, right, at)?;
    }
    return .ok(left);
}

fn Result<usize,errors::Error> complete_operand_in_environment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,u8 result_type,
    usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut expression_work::State w,usize deadline,ref mut usize fuel){
    if(w.done || !w.waiting){return .err(errors::make(5,s.begin));}
    let expression_work::Frame f=expression_work::current(w);
    if(w.request==2){let usize initial=w.value;return expression_work::tail(w,bank,*s,initial,result_type);}
    if(w.request!=1){return .err(errors::make(5,s.begin));}
    // The read-only converted/primary preflight completed on the shared driver.
    let u8 context=f.context;
    let ref route_work::State route=ref bank.route;let u8 lane=route.lane;
    if(lane==2){return expression_work::unary(w,s.kind,context,s.begin);}
    if(lane==1){return expression_work::group(w,context);}
    let usize target=route.target;
    let ref aggregate_work::State aggregate=ref bank.aggregate;
    if(lane==3){return expression_work::call(w,target,signatures.arities[target],ref signatures.param_types[target*8..target*8+8],s.begin);}
    if(lane==4){return expression_work::captured(w,bank,names,*s,target,s.begin,f.depth);}
    if(lane==11){
        let usize at=s.begin;
        *s=route.look;
        return expression_work::native_projection(w,names.registers[route.local],at);
    }
    if(lane==12){
        let usize at=s.begin;
        let usize encoded=names.registers[route.local];
        *s=route.look;
        return expression_work::static_projection(w,encoded,at);
    }
    if(lane==0 && s.kind==46 && bank.step_record_conditionals && !signatures.scalar_host_calls){
        return expression_work::tagged_primary(w,s.begin);
    }
    if(bank.step_record_conditionals && (lane==9 || lane==0 && s.kind==3 && signatures.literals.enabled)){
        return expression_work::static_primary(w,s.begin,s.kind==3);
    }
    if(lane==14){
        let usize at=s.begin;
        let usize id=names.registers[route.local]-144;
        if(id>=p.records.count || p.record_functions[id] as usize!=names.function){return .err(errors::make(3,at));}
        let usize nominal=p.records.records[id] as usize;
        *s=route.look;
        return expression_work::record_projection(w,bank,*s,id,nominal,at);
    }
    if(lane==16 || lane==17){
        let usize at=s.begin;
        *s=route.look;
        return expression_work::static_intrinsic(w,at,lane==17);
    }
    if(lane==18){
        let usize at=s.begin;
        *s=route.look;
        expression_work::set_conditional_context(w,structure,result_type);
        return expression_work::utf8_predicate(w,at);
    }
    if(lane==13 || bank.step_record_conditionals && (lane==6 || lane==7 && aggregate.result.kind==3)){
        let usize groups=if(lane==13){0}else{aggregate.result.groups};
        let u8 kind=if(lane==13){
            if(signatures.return_lengths[target]!=0){126}else{127}
        }else if(lane==7){126}
        else if(aggregate.result.kind==3){127}
        else if(aggregate.result.kind==2){128}else{123};
        return expression_work::aggregate_projection(w,s.begin,groups,kind,lane==13);
    }
    if(lane==8 || lane==7 && aggregate.result.kind==2){let usize groups=aggregate.result.groups;
        let usize binding=aggregate.local;let u8 expected=if(lane==8 && aggregate.result.suffix==91 && types::integer(context)){context}else{0};
        return expression_work::array_operand(w,bank,groups,expected,lane==8,binding,s.begin);}
    if(lane==10){return .err(errors::make(3,s.begin));}
    let usize at=s.begin;var usize initial=0;
    if(lane==5 || arm_syntax::operand_kind(source,s)!=0){initial=conditional_operand_staged(source,s,p,names,signatures,f.depth,context,result_type,structure,flow,bank,w.used==1 && f.environment==34,deadline,fuel)?;}
    else if(lane==6){initial=record_expression_read_staged(source,s,p,names,signatures,at,f.depth,result_type,structure,flow)?;}
    else if(lane==7){initial=array_grouped_projection(source,s,p,names,signatures,at,f.depth,result_type,structure,flow)?;}
    else if(lane==8){let array_locals::Projection plan=array_locals::Projection{.groups=aggregate.result.groups,.kind=aggregate.result.suffix};
        initial=array_literal_projection(source,s,p,names,signatures,plan,at,f.depth,context,result_type,structure,flow)?;}
    else if(lane==9){let static_source::View view=static_view(source,s,p,names,signatures,f.depth,result_type,structure,flow)?;
        initial=static_projection_staged(source,s,p,names,signatures,ref view,at,f.depth,result_type,structure,flow)?;}
    else{var usize operand_fuel=metadata_budget::unlimited();initial=operand(source,s,p,names,signatures,f.depth,context,result_type,structure,flow,0,ref mut operand_fuel)?;}
    return expression_work::tail(w,bank,*s,initial,result_type);
}

// One active lexical context is copied into fixed caller scratch. The context
// bank and expression frames survive children without native recursive drivers.
fn Result<usize,errors::Error> complete_captured_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,u8 result_type,
    usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut expression_work::State w,usize deadline,ref mut usize fuel){
    var usize operand_fuel=metadata_budget::unlimited();
    let expression_work::Frame f=expression_work::current(w);var locals::Table active=locals::empty();
    if(expression_work::conditional_pending(w)){expression_work::resume_conditional(w);}
    if(w.request==3){let usize i=w.used-1;let usize copied=expression_work::names_into(bank,i,ref mut active)?;
        let u8 tag=bank.calls[i].tag;let usize length=bank.calls[i].length;let usize record=bank.calls[i].record;let usize parameter=bank.calls[i].parameter;
        let bool sliced=bank.calls[i].sliced;var bool prefix=bank.calls[i].prefix;var usize value=256;
        if(prefix && !sliced){value=call_prefix::stable(source,s,p,ref active,tag,length,record,f.depth)?;if(value==256){prefix=false;}}
        if(value==256){
            if(sliced){value=if(reference_calls::parameter(signatures,parameter)){
                reference_argument(source,s,p,ref mut active,signatures,parameter,f.depth,result_type,structure,flow,0,ref mut operand_fuel)?
            }else{slice_argument(source,s,p,ref mut active,signatures,parameter,f.depth,result_type,structure,flow,0,ref mut operand_fuel)?};}
            else if(record!=0){value=record_argument(source,s,p,ref mut active,signatures,record-1,f.depth,result_type,structure,flow,deadline,ref mut operand_fuel)?;}
            else{value=array_argument(source,s,p,ref mut active,signatures,tag,length,f.depth,result_type,structure,flow,deadline,ref mut operand_fuel)?;}
        }
        return expression_work::captured_argument(w,bank,ref active,value,prefix);
    }
    let usize copied=expression_work::environment_into(w,bank,ref mut active)?;
    return complete_operand_in_environment(source,s,p,ref active,signatures,result_type,structure,flow,bank,w,deadline,fuel);
}

// No captured lexical table is retained by the ordinary scalar/conditional path.
fn Result<usize,errors::Error> complete_expression_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,u8 result_type,
    usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut expression_work::State w,usize deadline,ref mut usize fuel){
    let expression_work::Frame f=expression_work::current(w);
    let usize nested_structure=structure+w.record_structure;
    if(w.request==4){
        if(f.kind==123 && f.environment==34){
            let usize value=stage_record_declaration_child(source,s,p,names,signatures,result_type,nested_structure,
                flow,ref mut bank.record.fields,deadline,fuel)?;
            w.waiting=false;w.request=0;
            return .ok(value);
        }
        let usize i=w.used-1;
        var locals::Table active=locals::empty();
        discard expression_work::names_into(bank,i,ref mut active)?;
        let usize value=stage_record_declaration_child(source,s,p,ref active,signatures,result_type,nested_structure,flow,ref mut bank.record.fields,deadline,fuel)?;
        w.waiting=false;w.request=0;
        return .ok(value);
    }
    if(w.request!=3 && f.environment==34){return complete_operand_in_environment(source,s,p,names,signatures,result_type,nested_structure,flow,bank,w,deadline,fuel);}
    return complete_captured_operand(source,s,p,names,signatures,result_type,nested_structure,flow,bank,w,deadline,fuel);
}

fn Result<usize,errors::Error> complete_module_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,u8 result_type,
    usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut expression_work::State w,usize deadline,ref mut usize fuel){
    if(bank.step_record_conditionals && !signatures.scalar_host_calls && w.request==1 &&
        (bank.route.lane==5 || arm_syntax::operand_kind(source,s)!=0)){
        expression_work::defer_scalar_conditional(w);
    }
    if(expression_work::conditional_pending(w) || expression_work::record_conditional_pending(w) ||
        expression_work::scalar_conditional_pending(w)){
        let usize nested_structure=structure+w.record_structure;
        expression_work::set_conditional_context(w,nested_structure,result_type);
        return .ok(0);
    }
    return complete_expression_operand(source,s,p,names,signatures,result_type,structure,flow,bank,w,deadline,fuel);
}

pub fn Result<usize,errors::Error> expression_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,u8 minimum,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State flow){
    var usize fuel=metadata_budget::unlimited();
    return expression_metered(source,s,p,table,signatures,minimum,depth,expected,result_type,structure,flow,0,ref mut fuel);
}
fn Result<usize,errors::Error> expression_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,u8 minimum,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    var scratch_vec::Vec<expression_work::Bank> scratch=expression_scratch(s.begin)?;let ref mut expression_work::Bank bank=scratch_vec::at_mut<expression_work::Bank>(ref mut scratch,0);
    return expression_in_bank(source,s,p,table,signatures,minimum,depth,expected,result_type,structure,flow,bank,deadline,fuel);
}
// A lone, uncaptured root has no suspended CALL or array frame in this Bank.
// Its conditional child may reuse classifier scratch; the parent State stays
// separately owned, and tail() reinitializes its transient postfix state.
fn Result<usize,errors::Error> expression_in_bank(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,u8 minimum,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,usize deadline,ref mut usize fuel){
    var scratch_vec::Vec<expression_work::State> state=expression_state(depth,minimum,expected,s.begin)?;let ref mut expression_work::State w=scratch_vec::at_mut<expression_work::State>(ref mut state,0);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::visit(fuel,deadline,0)?;
        let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=expression_work::advance(source,s,p,table,signatures,bank,w,ref mut meter)?;
        if(w.waiting){let usize completed=complete_expression_operand(source,s,p,table,signatures,result_type,structure,flow,bank,w,deadline,fuel)?;}
    }return expression_work::prepared(w);
}

fn bool word_is(ref u8[] source, ref lexer::State s, ref u8[] word) {
    return s.kind == 2 && lexer::equal(source[s.begin..s.end], word);
}

// Keep the unmetered oracle on its original expression path. Budgeted
// assignments check for a stop before using each completed operand.
fn Result<usize,errors::Error> assignment_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==metadata_budget::unlimited()){
        return expression(source,s,p,names,signatures,1,depth,expected,result_type,structure,flow);
    }
    let usize value=expression_metered(source,s,p,names,signatures,1,depth,expected,result_type,structure,flow,deadline,fuel)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(value);
}

fn Result<usize, errors::Error> array_copy_statement(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, usize index, usize at, usize id, u8 terminator, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize place,usize deadline,ref mut usize fuel) {
    if(s.kind==40 || arm_syntax::operand_kind(source,s)!=0){
        let aggregate_work::Plan plan=aggregate_work::inspect_metered(source,*s,p,table,signatures,2,deadline,fuel)?;
        if(plan.kind==1){return array_grouped_literal_assignment(source,s,p,table,signatures,index,id,at,terminator,result_type,expr_depth,structure,loop_state,place,deadline,fuel);}
        let u8 element=p.arrays.elements[id];let usize length=p.arrays.lengths[id];
        let array_expressions::Value value=array_value_into(source,s,p,table,signatures,element,length,false,at,expr_depth,result_type,structure,loop_state,16,deadline,fuel)?;
        let usize end=lexer::punctuation(source,s,terminator)?;
        let usize assigned=aggregate_stores::copy_array(p,table,place,id,value.id,value.owned,at)?;
        return .ok(index);
    }
    if ((s.kind!=2 && s.kind!=5)) { return .err(errors::make(3, s.begin)); }
    let usize origin = locals::find(source, table, s.begin, s.end);
    var lexer::State look=lexer::snapshot(s);
    let usize advance=lexer::next(source,ref mut look)?;
    if(look.kind==40) {
        if(origin!=64) {return .err(errors::make(3,s.begin));}
        let usize target=functions::find(source,signatures,s.begin,s.end);
        let usize temporary=array_results::destination(signatures,target,p.arrays.elements[id],p.arrays.lengths[id],false,p,table.function,s.begin)?;
        let usize name=lexer::next(source,s)?;
        let usize called=captured_call(source,s,p,table,signatures,target,temporary,at,expr_depth,result_type,structure,loop_state,deadline,fuel)?;
        let usize end=lexer::punctuation(source,s,terminator)?;
        let usize assigned=aggregate_stores::copy_array(p,table,place,id,temporary,true,at)?;
        return .ok(index);
    }
    if (!arrays::binding(table, origin)) { return .err(errors::make(3, s.begin)); }
    let usize source_id = table.registers[origin] - 128;
    let usize next = lexer::next(source, s)?;
    let usize end_statement = lexer::punctuation(source, s, terminator)?;
    let usize assigned = aggregate_stores::copy_array(p,table,place,id,source_id,false,at)?;
    return .ok(index);
}

fn Result<usize, errors::Error> array_write_statement(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize index, usize at, usize id, u8 terminator, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if (s.kind != 91) { return .err(errors::make(3, at)); }
    let usize open = lexer::punctuation(source, s, 91)?;
    let usize index_at=s.begin;
    let usize subscript = assignment_operand(source,s,p,table,signatures,expr_depth+1,12,result_type,structure,loop_state,deadline,fuel)?;
    if (p.types[subscript] != 12) { return .err(errors::make(3, at)); }
    let usize close = lexer::punctuation(source, s, 93)?;
    if(!lexer::assignment(s.kind)){return .err(errors::make(2,s.begin));}
    let usize operation_at=s.begin;let u8 operation=places::compound(s.kind);
    let usize equals=lexer::next(source,s)?;
    let u8 element = p.arrays.elements[id];
    if(operation!=0 && !types::integer(element)){return .err(errors::make(3,operation_at));}
    var locals::Table names=locals::snapshot(table);
    let usize place=places::select(p,ref mut names,id,subscript,index_at)?;
    let usize old=if(operation==0){128}else{ir::place_read(p,place,id,operation_at)?};
    var usize value=assignment_operand(source,s,p,ref names,signatures,expr_depth,element,result_type,structure,loop_state,deadline,fuel)?;
    if (p.types[value] != element) { return .err(errors::make(3, at)); }
    let usize end_statement = lexer::punctuation(source, s, terminator)?;
    if(operation!=0){value=ir::emit(p,operation,old,value,operation_at)?;}
    let usize written=ir::place_store(p,place,id,value,operation_at)?;
    let usize ended=places::end(p,ref mut names,place,operation_at)?;
    return .ok(index);
}

// Keep array-only lowering out of recursive scalar statement frames.
fn Result<usize, errors::Error> array_statement(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures, usize index, usize at, u8 terminator, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    // For headers remain scalar-only; never use an array binding as a
    // scalar register in the header/post validation paths.
    if (result_type == 0) { return .err(errors::make(3, at)); }
    let usize id = table.registers[index] - 128;
    if (slices::borrowed(table,p,id)) { return .err(errors::make(3,at)); }
    if (s.kind == 61) {
        let usize equals = lexer::next(source, s)?;
        var locals::Table names=locals::snapshot(table);
        let usize place=places::array(p,ref mut names,id,at)?;
        if(s.kind==91){return array_grouped_literal_assignment(source,s,p,ref mut names,signatures,index,id,at,
            terminator,result_type,expr_depth,structure,loop_state,place,deadline,fuel);}
        return array_copy_statement(source,s,p,ref mut names,signatures,index,at,id,terminator,result_type,
            expr_depth,structure,loop_state,place,deadline,fuel);
    }
    return array_write_statement(source,s,p,table,signatures,index,at,id,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
}

// Field calls publish only an anonymous returned root. Snapshot it and release
// its owner before evaluating siblings; the parent destination is still pending.
fn Result<usize, errors::Error> record_child_call(ref u8[] source, ref mut lexer::State s,
    ref mut ir::Program p, ref locals::Table table, ref functions::Table signatures,
    ref mut record_values::Initializer state, ref mut usize[] slots, usize first,
    usize at, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    var lexer::State atom=lexer::snapshot(s);if(s.kind==2 || s.kind==5){let usize next=lexer::next(source,ref mut atom)?;}
    if(s.kind==40 || atom.kind==123 || arm_syntax::operand_kind(source,s)!=0){
        let record_expressions::Value value=record_value_into(source,s,p,table,signatures,false,at,expr_depth+1,result_type,structure,loop_state,16,deadline,fuel)?;
        return record_expressions::stage(source,s,p,state,slots,first,ref value,at);
    }

    if(s.kind!=2 && s.kind!=5) {return .ok(0);}
    var lexer::State look=lexer::snapshot(s);
    let usize next=lexer::next(source,ref mut look)?;
    if(look.kind!=40) {return .ok(0);}
    if(locals::find(source,table,s.begin,s.end)!=64) {return .err(errors::make(3,s.begin));}
    let usize target=functions::find(source,signatures,s.begin,s.end);
    if(target>=signatures.count || signatures.return_records[target]==0) {return .err(errors::make(3,s.begin));}
    let usize nominal=(signatures.return_records[target] as usize)-1;
    let usize temporary=record_results::destination(signatures,target,nominal,false,p,table.function,s.begin)?;
    let usize name=lexer::next(source,s)?;
    let usize called=captured_call(source,s,p,table,signatures,target,144+temporary,at,expr_depth+2,result_type,structure+1,loop_state,deadline,fuel)?;
    let usize copied=record_values::stage_call_child(source,s,p,state,slots,first,temporary,at,ref signatures.context)?;
    let usize dropped=ir::record_drop(p,temporary,at)?;
    return .ok(copied);
}

// Shared declaration/replacement/return staging: finish every RHS expression before
// consecutive scalar loads. No destination owner or bytes change here.
// Ordered scalar slots are reusable by projections, parent constructors and
// existing-owner replacement before any complete record owner must exist.
fn Result<record_expressions::Staged,errors::Error> record_constructor_fields_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize record,usize at,u8 result_type,usize depth,usize structure,ref mut loops::State flow){
    var usize fuel=metadata_budget::unlimited();
    var record_work::State w=record_work::begin(record,at,depth);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;let bool done=record_work::advance(p,ref mut w,ref mut meter)?;
        let u8 request=w.request;var usize value=0;var record_values::Initializer state=w.initializer;let usize row=w.row;
        if(request==1){w.tag=record_values::next_leaf(source,s,p,ref mut state,at,ref signatures.context)?;
            if(w.phase==3 && record_values::shorthand(ref state)){record_values::rewind_shorthand(s,ref state);record_values::consumed_shorthand(ref mut state);}}
        else if(request==2){value=expression_staged(source,s,p,names,signatures,1,depth+2,w.tag,result_type,structure+1,flow)?;}
        else if(request==3){var usize[16] slots=w.slots;
            value=record_child_call(source,s,p,names,signatures,ref mut state,ref mut slots,row,at,result_type,depth,structure,flow,0,ref mut fuel)?;
            if(value==0){value=record_values::stage_child(source,s,p,names,ref mut state,ref mut slots,row,at,ref signatures.context)?;}w.slots=slots;}
        else if(request==4){value=record_values::leaf_count(p,record,at)?;}
        else if(request==5){value=record_values::advance(source,s,p,ref mut state)?;}
        if(request!=0){w.initializer=state;let usize resumed=record_work::resume(ref mut w,request,value)?;}
    }let usize count=record_work::prepared(ref w)?;return .ok(record_expressions::Staged{.slots=w.slots,.count=count});
}
fn Result<record_expressions::Staged,errors::Error> record_constructor_fields(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize record,usize at,u8 result_type,usize expr_depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(expr_depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let usize leaves = record_values::leaf_count_metered(p,record,at,deadline,fuel)?;
    var usize[16] slots = [0; 16]; var usize i = 0;
    var record_values::Initializer state = record_values::initializer(record);
    i = 0;
    while (i < leaves) {
        let u8 tag = record_values::next_leaf_metered(source,s,p,ref mut state,at,ref signatures.context,deadline,fuel)?;
        if (tag == 255) {
            if (record_values::shorthand(ref state)) {
                record_values::rewind_shorthand(s,ref state);
                record_values::consumed_shorthand(ref mut state);
            }
            let usize called=record_child_call(source,s,p,table,signatures,ref mut state,ref mut slots,i,at,result_type,expr_depth,structure,loop_state,deadline,fuel)?;
            if(called!=0) {i+=called;continue;}
            let usize copied = record_values::stage_child(source,s,p,table,ref mut state,ref mut slots,i,at,ref signatures.context)?;
            i += copied; continue;
        }
        if (record_values::shorthand(ref state)) {
            record_values::rewind_shorthand(s,ref state);
            record_values::consumed_shorthand(ref mut state);
        }
        slots[i] = ir::slot(p,tag,at)?;
        let usize value = assignment_operand(source,s,p,table,signatures,expr_depth+2,tag,result_type,structure+1,loop_state,deadline,fuel)?;
        if (p.types[value] != tag) { return .err(errors::make(3,at)); }
        let usize store = ir::raw(p,18,slots[i],value,0,at)?; i += 1;
        let usize member = record_values::advance_metered(source,s,p,ref mut state,deadline,fuel)?;
    }
    let u8 closed = record_values::next_leaf_metered(source,s,p,ref mut state,at,ref signatures.context,deadline,fuel)?;
    if (closed != 0) { return .err(errors::make(3,at)); }
    return .ok(record_expressions::Staged{.slots=slots,.count=leaves});
}

fn Result<usize, errors::Error> record_declaration(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p,
    ref mut locals::Table table, ref functions::Table signatures, bool mutable, u8 terminator, u8 result_type,
    usize expr_depth, usize structure, ref mut loops::State loop_state) {
    let usize record = record_values::named(source, s,ref signatures.context)?;
    let record_values::Header header = record_values::header(source,s,p,table,record,mutable,terminator,result_type)?;
    return record_initializer(source,s,p,table,signatures,header,terminator,result_type,expr_depth,structure,loop_state);
}
fn Result<usize,errors::Error> record_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    record_values::Header header,u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State loop_state){
    if(result_type==0 || terminator!=59){return .err(errors::make(3,header.begin));}
    let record_expressions::Value value=record_value(source,s,p,table,signatures,header.mutable,header.begin,expr_depth,result_type,structure,loop_state)?;
    if(value.tag!=0 || value.record!=header.record){return .err(errors::make(3,header.begin));}
    let usize end=lexer::punctuation(source,s,terminator)?;
    let usize id=record_expressions::materialize(p,table.function,ref value,header.mutable,header.begin)?;
    return locals::declare(table,header.begin,header.end,144+id,header.mutable);
}

// Keep the pending slice absent from names while ordinary endpoint expressions
// execute. Existing exits then clean only the owners/borrows already published.
fn Result<usize, errors::Error> slice_declaration(ref u8[] source, ref mut lexer::State s,
    ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures,
    bool mutable, u8 terminator, u8 result_type, usize depth, usize structure, ref mut loops::State loop_state) {
    let slices::Header header = slices::declaration(source,s,table,mutable,terminator,result_type)?;
    return slice_initializer(source,s,p,table,signatures,header,false,result_type,depth,structure,loop_state);
}
fn Result<usize, errors::Error> slice_initializer(ref u8[] source, ref mut lexer::State s,
    ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures,
    slices::Header header,bool inferred,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state) {
    if((s.kind==2 || s.kind==5) && !word_is(source,s,b"ref")){
        var lexer::State look=lexer::snapshot(s);let usize next=lexer::next(source,ref mut look)?;
        if(look.kind==40){
            let usize target=functions::find(source,signatures,s.begin,s.end);
            if(locals::find(source,table,s.begin,s.end)!=64 || target>=signatures.count ||
                signatures.return_slice_elements[target]!=(header.element|if(header.exclusive){128}else{0})){return .err(errors::make(3,s.begin));}
            let usize name=lexer::next(source,s)?;
            var usize value=call_value(source,s,p,table,signatures,target,176,header.begin,depth,result_type,structure,loop_state)?;
            let usize retained=result_calls::publish(p,table,value,header.begin)?;
            if(s.kind==91){
                let usize captured=locals::declare(table,header.begin,header.begin,value,header.exclusive)?;
                let return_ranges::Bounds bounds=slice_bounds(source,s,p,table,signatures,value-160,header.begin,structure,depth,result_type,loop_state)?;
                let usize end=lexer::punctuation(source,s,59)?;
                value=160+return_ranges::acquire(p,value-160,table.function,bounds.lo,bounds.hi,header.begin)?;
            }else{let usize end=lexer::punctuation(source,s,59)?;}
            return locals::declare(table,header.begin,header.end,value,header.exclusive);
        }
    }
    if(!inferred || word_is(source,s,b"ref")){let usize reference=lexer::word(source,s,b"ref")?;}
    if(header.exclusive){let usize access=lexer::word(source,s,b"mut")?;}
    let usize index = if ((s.kind==2 || s.kind==5)) { locals::find(source,table,s.begin,s.end) } else { 64 };
    let usize parent = if (slices::binding(table,index)) { table.registers[index]-160 } else { 16 };
    if (parent < 16 && header.exclusive != ir::exclusive(p,parent)) { return .err(errors::make(3,header.begin)); }
    var usize root = 0;
    if (parent < 16) {
        if (p.slice_roots[parent] != 0) { root = (p.slice_roots[parent] as usize)-1; }
        let usize name = lexer::next(source,s)?;
        // A bare parent reborrows its complete retained range through SUBSLICE.
        if (s.kind != 91 && s.kind != 59) { return .err(errors::make(3,header.begin)); }
    } else { root = slices::root_argument(source,s,p,table,header.element)?; }
    let u8 element = if (parent < 16) { ir::slice_element(p,parent,header.begin)? } else { p.arrays.elements[root] };
    if (element != header.element) { return .err(errors::make(3,header.begin)); }
    if (header.exclusive && parent == 16 && (!p.arrays.mutable[root] || !table.mutable[index])) { return .err(errors::make(3,header.begin)); }
    var usize lo = 0;
    var usize hi = 0;
    if (s.kind == 91) {
        let usize open = lexer::next(source,s)?;
        lo = if (s.kind == 46) { ir::integer(p,0,12,header.begin)? }
            else { expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)? };
        if (p.types[lo] != 12) { return .err(errors::make(3,header.begin)); }
        let usize first = lexer::punctuation(source,s,46)?;
        let usize second = lexer::punctuation(source,s,46)?;
        hi = if (s.kind == 93) { if (parent < 16) { ir::slice_length(p,parent,header.begin)? } else { arrays::length_value(p,root,header.begin)? } }
            else { expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)? };
        if (p.types[hi] != 12) { return .err(errors::make(3,header.begin)); }
        let usize close = lexer::punctuation(source,s,93)?;
    } else {
        lo = ir::integer(p,0,12,header.begin)?;
        hi = if (parent < 16) { ir::slice_length(p,parent,header.begin)? }
            else { arrays::length_value(p,root,header.begin)? };
    }
    let usize end = lexer::punctuation(source,s,59)?;
    return bind_slice(p,table,header,root,parent,lo,hi);
}
fn Result<usize,errors::Error> bind_slice(ref mut ir::Program p,ref mut locals::Table table,
    slices::Header header,usize root,usize parent,usize lo,usize hi){
    let usize site = if (parent < 16 && header.exclusive) { reborrow::derived(p,parent,header.begin)? }
    else if (parent < 16 && p.slice_origins[parent] != 0) {
        slice_builders::derived(p,parent,table.function,header.begin)?
    } else if (header.exclusive) { ir::exclusive_slice(p,root,header.begin)? }
        else { ir::slice(p,root,header.begin)? };
    let usize opened = if (parent < 16 && header.exclusive) { reborrow::begin(p,site,parent,lo,hi,header.begin)? }
        else if (parent < 16) { ir::slice_sub(p,site,parent,lo,hi,header.begin)? }
        else { ir::slice_open(p,site,lo,hi,header.begin)? };
    return locals::declare(table,header.begin,header.end,160+site,header.exclusive);
}
// Exclusive bindings permit element stores, never rebinding or scalar STORE.
// Keep index/value expression scratch off the recursive scalar statement path.
fn Result<usize,errors::Error> slice_write_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize index,usize at,u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    let usize site=table.registers[index]-160;
    if(result_type==0 || !ir::exclusive(p,site) || s.kind!=91) { return .err(errors::make(3,at)); }
    let usize open=lexer::next(source,s)?;
    let usize subscript=assignment_operand(source,s,p,table,signatures,depth+1,12,result_type,structure,loop_state,deadline,fuel)?;
    if(p.types[subscript]!=12) { return .err(errors::make(3,at)); }
    let usize close=lexer::punctuation(source,s,93)?;
    if(!lexer::assignment(s.kind)){return .err(errors::make(2,s.begin));}
    let usize operation_at=s.begin;let u8 operation=places::compound(s.kind);
    let usize equals=lexer::next(source,s)?;
    let u8 element=ir::slice_element(p,site,at)?;
    if(operation!=0 && !types::integer(element)){return .err(errors::make(3,operation_at));}
    var locals::Table names=locals::snapshot(table);
    let usize place=places::slice(p,ref mut names,site,subscript,at)?;
    let usize old=if(operation==0){128}else{slice_places::read(p,place,site,operation_at)?};
    var usize value=assignment_operand(source,s,p,ref names,signatures,depth,element,result_type,structure,loop_state,deadline,fuel)?;
    if(p.types[value]!=element) { return .err(errors::make(3,at)); }
    let usize end=lexer::punctuation(source,s,terminator)?;
    if(operation!=0){value=ir::emit(p,operation,old,value,operation_at)?;}
    let usize written=slice_places::store(p,place,site,value,operation_at)?;
    let usize ended=places::end(p,ref mut names,place,operation_at)?;
    return .ok(index);
}
fn Result<usize,errors::Error> inferred_declaration(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    bool mutable,u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State loop_state){
    let inference::Header name=inference::header(source,s,table)?;
    let usize special=inferred_special(source,s,p,table,signatures,name,mutable,terminator,result_type,expr_depth,structure,loop_state)?;
    if(special!=64){return .ok(special);}
    let usize before=p.count;
    let usize value=expression(source,s,p,table,signatures,1,expr_depth,0,result_type,structure,loop_state)?;
    let usize end=lexer::punctuation(source,s,terminator)?;
    return bind_inferred(p,table,signatures,name,value,before,mutable,terminator,result_type);
}

fn Result<usize,errors::Error> inferred_special(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    let arm_syntax::Conditional conditional=arm_syntax::conditional_atom(source,s)?;
    if(conditional.valid && conditional.suffix==terminator){
        return conditional_initializer(source,s,p,table,signatures,name,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    let record_expressions::Plan record_plan=record_expressions::inspect(source,s,p,table,signatures)?;
    if(record_plan.kind!=0 && record_plan.tag==0 && record_plan.suffix==terminator){
        return inferred_record(source,s,p,table,signatures,name,record_plan.record,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    return inferred_nonrecord(source,s,p,table,signatures,name,mutable,terminator,result_type,expr_depth,structure,loop_state);
}

fn Result<usize,errors::Error> inferred_record(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,usize record,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    discard record_values::declaration_limit(p,table,record,terminator,result_type,name.begin)?;
    let record_values::Header header=record_values::Header{.record=record,.begin=name.begin,.end=name.end,.mutable=mutable};
    return record_initializer(source,s,p,table,signatures,header,terminator,result_type,expr_depth,structure,loop_state);
}

fn Result<usize,errors::Error> inferred_nonrecord(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    let reference_inference::Shape view=reference_inference::inspect(source,s,p,table,signatures)?;
    if(view.kind!=0){
        return inferred_reference(source,s,p,table,signatures,name,view,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    if(s.kind==40){
        let array_expressions::Plan plan=array_expressions::inspect(source,s,p,table,signatures)?;
        if(plan.kind!=0 && plan.suffix==terminator){
            return array_grouped_initializer(source,s,p,table,signatures,name,0,0,mutable,terminator,result_type,expr_depth,structure,loop_state);
        }
    }
    if(s.kind==91 && array_locals::projection(source,s)?.kind==0){
        let bool repeated=array_locals::is_repeated(source,s)?;
        return inferred_array_literal(source,s,p,table,signatures,name,repeated,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    return inferred_named_aggregate(source,s,p,table,signatures,name,mutable,terminator,result_type,expr_depth,structure,loop_state);
}

fn Result<usize,errors::Error> inferred_array_literal(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool repeated,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    if(repeated){
        return inferred_repeated_array(source,s,p,table,signatures,name,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    return array_list_initializer(source,s,p,table,signatures,name,0,0,mutable,terminator,result_type,expr_depth,structure,loop_state);
}

fn Result<usize,errors::Error> inferred_named_aggregate(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    let aggregate_inference::Shape shape=aggregate_inference::inspect(source,s,p,table,signatures)?;
    return lower_named_aggregate(source,s,p,table,signatures,name,shape,mutable,terminator,result_type,expr_depth,structure,loop_state);
}

fn Result<usize,errors::Error> lower_named_aggregate(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,aggregate_inference::Shape shape,bool mutable,u8 terminator,u8 result_type,usize expr_depth,
    usize structure,ref mut loops::State loop_state){
    if(shape.record!=0){
        let usize record=shape.record-1;
        let usize checked=record_values::declaration_limit(p,table,record,terminator,result_type,name.begin)?;
        if(p.records.count>=16){return .err(errors::make(4,name.begin));}
        let record_values::Header header=record_values::Header{.record=record,.begin=name.begin,.end=name.end,.mutable=mutable};
        return record_initializer(source,s,p,table,signatures,header,terminator,result_type,expr_depth,structure,loop_state);
    }
    if(shape.length!=0){
        return array_initializer(source,s,p,table,signatures,name,shape.element,shape.length,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    return .ok(64);
}

fn Result<usize,errors::Error> bind_inferred(ref mut ir::Program p,ref mut locals::Table table,
    ref functions::Table signatures,inference::Header name,usize value,usize before,bool mutable,u8 terminator,u8 result_type){
    if(signatures.scalar_host_calls && value<128 && p.types[value]==14){
        if(mutable || terminator!=59 || result_type==0 || !host_source::fresh_bytes(p,before,value)){
            return .err(errors::make(3,name.begin));
        }
        return locals::declare(table,name.begin,name.end,value,false);
    }
    return inference::bind(p,table,name,value,mutable,result_type==0);
}
fn Result<usize,errors::Error> conditional_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool mutable,u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state){
    let usize groups=if(s.kind==40){array_expressions::open(source,s,depth,signatures.semantic_depth)?}else{0};
    var joins::Join join=joins::empty(0,mutable);
    let bool terminal=value_join(source,s,p,table,signatures,ref mut join,depth+groups,result_type,structure,loop_state)?;
    if(terminal){return .err(errors::make(3,name.begin));}
    let usize value=joins::finish(p,ref join,name.begin)?;
    let usize close=array_expressions::close(source,s,groups)?;let usize end=lexer::punctuation(source,s,terminator)?;
    if(value<128){return inference::bind(p,table,name,value,mutable,result_type==0);}
    return locals::declare(table,name.begin,name.end,value,mutable);
}
fn Result<usize,errors::Error> inferred_reference(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,reference_inference::Shape shape,bool mutable,u8 terminator,u8 result_type,
    usize depth,usize structure,ref mut loops::State loop_state){
    if(mutable || terminator!=59 || result_type==0){return .err(errors::make(3,name.begin));}
    if(shape.kind==1 || shape.kind==2){
        if(shape.exclusive || !signatures.literals.enabled){return .err(errors::make(3,name.begin));}
        let static_source::Header header=static_source::Header{.begin=name.begin,.end=name.end,.kind=shape.kind};
        return static_initializer(source,s,p,table,signatures,header,terminator,result_type,depth,structure,loop_state);
    }
    let slices::Header header=slices::Header{.begin=name.begin,.end=name.end,.element=shape.element,.exclusive=shape.exclusive};
    return slice_initializer(source,s,p,table,signatures,header,true,result_type,depth,structure,loop_state);
}
fn Result<usize,errors::Error> inferred_repeated_array(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,bool mutable,u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State loop_state){
    if(result_type==0 || terminator!=59){return .err(errors::make(3,name.begin));}
    let usize open=lexer::next(source,s)?;
    let usize value=expression(source,s,p,table,signatures,1,expr_depth,0,result_type,structure,loop_state)?;
    if(value>=p.registers || value>=128){return .err(errors::make(3,name.begin));}
    let u8 element=p.types[value];
    return array_locals::repeated(source,s,p,table,name,value,element,0,mutable,terminator);
}
fn Result<usize,errors::Error> array_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header binding,u8 tag,usize length,bool mutable,u8 terminator,u8 result_type,
    usize expr_depth,usize structure,ref mut loops::State loop_state){
    if(result_type==0 || terminator!=59 || !types::scalar(tag)){return .err(errors::make(3,binding.begin));}
    if(s.kind==40 || arm_syntax::operand_kind(source,s)!=0){
        return array_grouped_initializer(source,s,p,table,signatures,binding,tag,length,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    if(s.kind==2 || s.kind==5){
        let usize source_index=locals::find(source,table,s.begin,s.end);
        var lexer::State look=lexer::snapshot(s);let usize advance=lexer::next(source,ref mut look)?;
        if(look.kind==40){
            if(source_index!=64){return .err(errors::make(3,s.begin));}
            let usize at=s.begin;let usize target=functions::find(source,signatures,s.begin,s.end);
            let usize id=array_results::destination(signatures,target,tag,length,mutable,p,table.function,at)?;
            let usize name=lexer::next(source,s)?;
            let usize value=call_value(source,s,p,table,signatures,target,id,at,expr_depth,result_type,structure,loop_state)?;
            let usize finished=lexer::punctuation(source,s,terminator)?;
            return locals::declare(table,binding.begin,binding.end,value,mutable);
        }
        if(!arrays::binding(table,source_index)){return .err(errors::make(3,s.begin));}
        let usize source_id=table.registers[source_index]-128;
        let usize next=lexer::next(source,s)?;let usize finished=lexer::punctuation(source,s,terminator)?;
        let usize id=arrays::copy(p,table.function,source_id,tag,length,mutable,binding.begin)?;
        return locals::declare(table,binding.begin,binding.end,128+id,mutable);
    }
    if(!array_locals::is_repeated(source,s)?){
        return array_list_initializer(source,s,p,table,signatures,binding,tag,length,mutable,terminator,result_type,expr_depth,structure,loop_state);
    }
    let usize open=lexer::punctuation(source,s,91)?;
    let usize value=expression(source,s,p,table,signatures,1,expr_depth,tag,result_type,structure,loop_state)?;
    return array_locals::repeated(source,s,p,table,binding,value,tag,length,mutable,terminator);
}
// Grouping alone never creates a second literal/CALL owner. Named values copy
// only at a by-value declaration, preserving the original independent extent.
fn Result<usize,errors::Error> array_grouped_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header binding,u8 tag,usize length,bool mutable,u8 terminator,u8 result_type,
    usize depth,usize structure,ref mut loops::State loop_state){
    if(result_type==0 || terminator!=59){return .err(errors::make(3,binding.begin));}
    let array_expressions::Value value=array_grouped_value(source,s,p,table,signatures,tag,length,mutable,binding.begin,depth,result_type,structure,loop_state)?;
    let usize end=lexer::punctuation(source,s,terminator)?;var usize id=value.id;
    if(!value.owned){let u8 element=p.arrays.elements[id];let usize size=p.arrays.lengths[id];
        id=arrays::copy(p,table.function,id,element,size,mutable,binding.begin)?;}
    return locals::declare(table,binding.begin,binding.end,128+id,mutable);
}
fn Result<usize,errors::Error> array_list_initializer(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    inference::Header name,u8 expected,usize length,bool mutable,u8 terminator,u8 result_type,
    usize depth,usize structure,ref mut loops::State loop_state){
    if(result_type==0 || terminator!=59){return .err(errors::make(3,name.begin));}
    let usize id=array_list_value(source,s,p,table,signatures,expected,length,mutable,name.begin,depth,result_type,structure,loop_state)?;
    let usize end=lexer::punctuation(source,s,terminator)?;
    return locals::declare(table,name.begin,name.end,128+id,mutable);
}
// One scalar evaluator for declarations, values and borrows. No lexical owner
// exists until all cells finish; callers publish/capture only the complete array.
// Heap-owned scratch stays off recursive expression/CALL parser frames.
fn Result<usize,errors::Error> array_list_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 expected,usize length,bool mutable,usize offset,usize depth,u8 result_type,
    usize structure,ref mut loops::State loop_state){
    var usize operand_fuel=metadata_budget::unlimited();
    return array_list_value_into(source,s,p,table,signatures,expected,length,mutable,offset,depth,result_type,structure,loop_state,16,0,ref mut operand_fuel);
}
fn Result<usize,errors::Error> array_list_value_into(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 expected,usize length,bool mutable,usize offset,usize depth,u8 result_type,
    usize structure,ref mut loops::State loop_state,usize destination,usize deadline,ref mut usize fuel){
    let vec::Vec<usize> values=array_list_cells(source,s,p,table,signatures,expected,depth,result_type,structure,loop_state,deadline,fuel)?;
    let ref usize[] cells=vec::view_usize(ref values);let u8 element=p.types[cells[0]];
    if(length!=0 && cells.len!=length){return .err(errors::make(3,offset));}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard metadata_budget::charge(fuel,2*cells.len,offset)?;
    return array_locals::list_into(p,table.function,cells,element,length,mutable,offset,destination);
}
fn Result<usize,errors::Error> array_list_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    usize index,usize id,usize at,u8 terminator,u8 result_type,usize depth,
    usize structure,ref mut loops::State loop_state,usize groups,usize place,usize deadline,ref mut usize fuel){
    if(terminator!=59){return .err(errors::make(3,at));}
    let u8 element=p.arrays.elements[id];let usize length=p.arrays.lengths[id];
    let vec::Vec<usize> values=array_list_cells(source,s,p,table,signatures,element,depth,result_type,structure,loop_state,deadline,fuel)?;
    if(vec::len<usize>(ref values)!=length){return .err(errors::make(3,at));}
    let usize close=array_expressions::close(source,s,groups)?;
    let usize end=lexer::punctuation(source,s,terminator)?;
    // The dense pool checks the complete list before copying its register IDs.
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard metadata_budget::charge(fuel,2*length,at)?;
    let usize replaced=aggregate_stores::list_array(p,table,place,id,vec::view_usize(ref values),at)?;
    return .ok(index);
}
// Every literal store uses the selection captured before its RHS; grouped and
// bare literals share parsing without another temporary owner or payload extent.
fn Result<usize,errors::Error> array_grouped_literal_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    usize index,usize id,usize at,u8 terminator,u8 result_type,usize depth,
    usize structure,ref mut loops::State loop_state,usize place,usize deadline,ref mut usize fuel){
    if(terminator!=59){return .err(errors::make(3,at));}
    let usize groups=if(s.kind==40){array_expressions::open(source,s,depth,signatures.semantic_depth)?}else{0};
    if(!array_locals::is_repeated_metered(source,s,deadline,fuel)?){
        return array_list_assignment(source,s,p,table,signatures,index,id,at,terminator,result_type,depth+groups,structure,loop_state,groups,place,deadline,fuel);
    }
    let usize open=lexer::punctuation(source,s,91)?;
    let u8 element=p.arrays.elements[id];
    let usize value=assignment_operand(source,s,p,table,signatures,depth+groups,element,result_type,structure,loop_state,deadline,fuel)?;
    if(p.types[value]!=p.arrays.elements[id]){return .err(errors::make(3,at));}
    let usize separator=lexer::punctuation(source,s,59)?;let usize length=arrays::count(source,s)?;
    if(length!=p.arrays.lengths[id]){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,93)?;let usize grouped=array_expressions::close(source,s,groups)?;
    let usize end=lexer::punctuation(source,s,terminator)?;
    let usize filled=aggregate_stores::fill_array(p,table,place,id,value,at)?;return .ok(index);
}
// Evaluation is shared by fresh values and existing destinations. Only the
// caller publishes an owner or replacement after its complete context validates.
fn Result<vec::Vec<usize>,errors::Error> array_list_cells(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 expected,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize open=lexer::punctuation(source,s,91)?;
    if(s.kind==93){return .err(errors::make(3,s.begin));}
    var vec::Vec<usize> values=vec::empty<usize>();var u8 element=expected;
    while(true){
        if(vec::len<usize>(ref values)>=4096 || p.list_used>4096 ||
            vec::len<usize>(ref values)>=4096-p.list_used){return .err(errors::make(4,s.begin));}
        let usize at=s.begin;
        let usize value=assignment_operand(source,s,p,table,signatures,depth,element,result_type,structure,loop_state,deadline,fuel)?;
        if(value>=128 || value>=p.registers || !types::scalar(p.types[value])){return .err(errors::make(3,at));}
        if(element==0){element=p.types[value];}
        if(p.types[value]!=element){return .err(errors::make(3,at));}
        let usize pushed=switch(vec::push<usize>(ref mut values,value)){
            case .ok(n):{n}case .err(_):{return .err(errors::make(15,at));}
        };
        if(s.kind!=44){break;}
        let usize comma=lexer::next(source,s)?;
        if(s.kind==93){break;}
    }
    let usize close=lexer::punctuation(source,s,93)?;
    return .ok(values);
}
fn Result<usize, errors::Error> declaration(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 terminator, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if (word_is(source, s, b"let") || word_is(source, s, b"var")) {
        let bool mutable = word_is(source, s, b"var");
        let usize keyword = lexer::next(source, s)?;
        let usize type_at=s.begin;
        if(signatures.scalar_host_calls && word_is(source,s,b"Result")){
            if(mutable || terminator!=59 || result_type==0){return .err(errors::make(3,s.begin));}
            let u8 tag=host_source::annotation(source,s)?;
            if(signatures.semantic_depth<2){return .err(errors::make(4,type_at));}
            let inference::Header binding=inference::header(source,s,table)?;
            let usize at=s.begin;
            let usize before=p.registers;
            let usize value=expression(source,s,p,table,signatures,1,expr_depth,128+tag,result_type,structure,loop_state)?;
            if(value<before || !host_source::is_saved(p,value) || p.types[value+1]!=128+tag){
                return .err(errors::make(3,at));
            }
            let usize end=lexer::punctuation(source,s,terminator)?;
            return locals::declare(table,binding.begin,binding.end,value,false);
        }
        if(inference::follows(source,s)?){
            return inferred_declaration(source,s,p,table,signatures,mutable,terminator,result_type,expr_depth,structure,loop_state);
        }
        if (word_is(source,s,b"ref")) {
            if(signatures.semantic_depth<2){return .err(errors::make(4,type_at));}
            if(signatures.literals.enabled && (static_source::candidate(source,s,table)? || reference_calls::declaration(source,s,table,signatures)?)){
                return static_declaration(source,s,p,table,signatures,mutable,terminator,result_type,expr_depth,structure,loop_state);
            }
            return slice_declaration(source,s,p,table,signatures,mutable,terminator,result_type,expr_depth,structure,loop_state);
        }
        if ((s.kind==2 || s.kind==5) && !locals::reserved(source[s.begin..s.end])) {
            return record_declaration(source,s,p,table,signatures,mutable,terminator,result_type,expr_depth,structure,loop_state);
        }
        let declaration_headers::Prepared header=declaration_headers::prepare(source,s,table,1,mutable,terminator,result_type)?;
        let u8 tag=header.tag;let usize length=header.length;let usize begin=header.begin;let usize end=header.end;
        if(signatures.semantic_depth<2 && (types::tagged(tag) || length!=0)){return .err(errors::make(4,type_at));}
        if(length!=0){
            let inference::Header binding=inference::Header{.begin=begin,.end=end};
            return array_initializer(source,s,p,table,signatures,binding,tag,length,mutable,terminator,result_type,expr_depth,structure,loop_state);
        }
        // The new name is not visible until its initializer has been checked.
        let usize value = if(signatures.scalar_host_calls){raw_expression(source,s,p,table,signatures,1,expr_depth,tag,result_type,structure,loop_state,deadline,fuel)?}
            else{expression(source,s,p,table,signatures,1,expr_depth,tag,result_type,structure,loop_state)?};
        if(p.types[value]!=tag){
            if(types::scalar(tag) && types::scalar(p.types[value])){
                return .err(errors::initializer_type(begin,tag,p.types[value],type_at));
            }
            return .err(errors::make(3,begin));
        }
        let usize end_statement = lexer::punctuation(source, s, terminator)?;
        var usize binding = value;
        if (mutable) {
            binding = ir::slot(p, tag, begin)?;
            let usize stored = ir::raw(p, 18, binding, value, 0, begin)?;
        }
        return locals::declare(table, begin, end, binding, mutable);
    }
    return .err(errors::make(2, s.begin));
}

// Root and child call assignments keep their destination live and share argument
// evaluation. The anonymous result stays absent from locals until CALL completes.
fn Result<usize,errors::Error> record_value_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize id,record_values::Leaf target,usize at,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    var locals::Table names=locals::snapshot(table);
    let usize place=places::record_value(p,ref mut names,id,target.record,target.ordinal,at)?;
    return record_assignment_rhs(source,s,p,ref mut names,signatures,place,id,target,at,result_type,depth,structure,loop_state,deadline,fuel);
}
fn Result<usize,errors::Error> record_assignment_rhs(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,usize place,
    usize id,record_values::Leaf target,usize at,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let record_expressions::Value value=record_value_into(source,s,p,names,signatures,false,at,depth,result_type,structure,loop_state,16,deadline,fuel)?;
    if(value.tag!=0 || value.record!=target.record){return .err(errors::make(3,at));}
    let usize end=lexer::punctuation(source,s,59)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return aggregate_stores::record(p,names,place,id,target,ref value,at,deadline,fuel);
}
fn Result<usize, errors::Error> record_write_statement(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p,
    ref locals::Table table, ref functions::Table signatures, usize index, usize at, u8 terminator,
    u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if (result_type == 0 || terminator != 59) { return .err(errors::make(3, at)); }
    let usize id = table.registers[index] - 144;
    let usize record = p.records.records[id] as usize;
    if(s.kind==61){let usize equals=lexer::next(source,s)?;
        let record_values::Leaf root=record_values::Leaf{.ordinal=0,.tag=0,.record=record};
        let usize assigned=record_value_assignment(source,s,p,table,signatures,id,root,at,result_type,expr_depth,structure,loop_state,deadline,fuel)?;return .ok(index);}
    let record_values::Leaf leaf=record_values::writable(source,s,p,id,at,ref signatures.context,deadline,fuel)?;
    if(!lexer::assignment(s.kind)){return .err(errors::make(2,s.begin));}
    let usize operation_at=s.begin;let u8 operation=places::compound(s.kind);
    if(operation!=0 && !types::integer(leaf.tag)){return .err(errors::make(3,operation_at));}
    let usize equals=lexer::next(source,s)?;
    if(leaf.tag==0){let usize assigned=record_value_assignment(source,s,p,table,signatures,id,leaf,at,result_type,expr_depth,structure,loop_state,deadline,fuel)?;return .ok(index);}
    let u8 tag = leaf.tag;
    var locals::Table names=locals::snapshot(table);
    let usize place=places::record(p,ref mut names,id,leaf.ordinal,at)?;
    let usize old=if(operation==0){128}else{record_places::read(p,place,id,leaf.ordinal,operation_at)?};
    var usize value = assignment_operand(source,s,p,ref names,signatures,expr_depth,tag,result_type,structure,loop_state,deadline,fuel)?;
    if (p.types[value] != tag) { return .err(errors::make(3, at)); }
    let usize end = lexer::punctuation(source,s,59)?;
    if(operation!=0){value=ir::emit(p,operation,old,value,operation_at)?;}
    let usize written=record_places::store(p,place,id,leaf.ordinal,value,operation_at)?;
    let usize ended=places::end(p,ref mut names,place,operation_at)?;
    return .ok(index);
}

// This adapter stays outside ordinary recursive scalar statement frames. Only
// grouped targets reserve a syntax plan; original target paths retain their IR.
fn Result<usize,errors::Error> grouped_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let place_syntax::Plan plan=place_syntax::inspect(source,s)?;
    if(!plan.valid){return .err(errors::make(2,s.begin));}
    let usize at=plan.begin;let usize index=locals::find(source,table,plan.begin,plan.end);
    if(index==64 || !table.mutable[index]){return .err(errors::make(3,at));}
    s.cursor=plan.operation.cursor;s.begin=plan.operation.begin;s.end=plan.operation.end;
    s.tokens=plan.operation.tokens;s.kind=plan.operation.kind;s.value=plan.operation.value;
    s.min_magnitude=plan.operation.min_magnitude;s.context=plan.operation.context;
    if(record_values::binding(table,index)){
        if(result_type==0 || terminator!=59){return .err(errors::make(3,at));}
        let usize site=table.registers[index]-144;
        var record_values::Leaf leaf=record_values::Leaf{.ordinal=0,.tag=0,.record=p.records.records[site] as usize};
        var usize i=0;while(i<plan.count){if(plan.kinds[i]!=1){return .err(errors::make(3,plan.begins[i]));}
            leaf=record_values::project(source,p,leaf,plan.begins[i],plan.ends[i],ref signatures.context,deadline,fuel)?;i+=1;}
        if(leaf.tag==0){if(s.kind!=61){return .err(errors::make(3,s.begin));}
            let usize equals=lexer::next(source,s)?;
            let usize assigned=record_value_assignment(source,s,p,table,signatures,site,leaf,at,result_type,depth,structure,loop_state,deadline,fuel)?;return .ok(index);}
        return grouped_place_write(source,s,p,table,signatures,index,at,2,site,leaf.ordinal,leaf.tag,at,terminator,result_type,depth,structure,loop_state,deadline,fuel);
    }
    let bool array=arrays::binding(table,index);let bool slice=slices::binding(table,index);
    if(array && plan.count==0){return array_statement(source,s,p,table,signatures,index,at,terminator,result_type,depth,structure,loop_state,deadline,fuel);}
    if(array || slice){
        if(result_type==0 || plan.count!=1 || plan.kinds[0]!=2){return .err(errors::make(3,at));}
        let usize site=table.registers[index]-if(array){128}else{160};
        if((array && slices::borrowed(table,p,site)) || (slice && !ir::exclusive(p,site))){return .err(errors::make(3,at));}
        var lexer::State operand=lexer::snapshot(ref plan.operands[0]);
        let usize selected=assignment_operand(source,ref mut operand,p,table,signatures,depth+1,12,result_type,structure,loop_state,deadline,fuel)?;
        if(p.types[selected]!=12){return .err(errors::make(3,at));}
        if(operand.kind!=93 || operand.begin!=plan.ends[0]){return .err(errors::make(2,operand.begin));}
        let u8 tag=if(array){p.arrays.elements[site]}else{ir::slice_element(p,site,at)?};
        return grouped_place_write(source,s,p,table,signatures,index,at,if(array){0}else{1},site,selected,tag,
            if(array){plan.begins[0]}else{at},terminator,result_type,depth,structure,loop_state,deadline,fuel);
    }
    if(plan.count!=0){return .err(errors::make(3,at));}
    return scalar_assignment(source,s,p,table,signatures,index,at,terminator,result_type,depth,structure,loop_state,deadline,fuel);
}
fn Result<usize,errors::Error> grouped_place_write(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize index,usize at,u8 kind,usize site,usize selected,u8 tag,usize select_at,
    u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize operation_at=s.begin;let u8 operation=places::compound(s.kind);
    if(operation!=0 && !types::integer(tag)){return .err(errors::make(3,operation_at));}
    let usize equals=lexer::next(source,s)?;var locals::Table names=locals::snapshot(table);
    let usize place=if(kind==2){places::record(p,ref mut names,site,selected,select_at)?}
        else if(kind==1){places::slice(p,ref mut names,site,selected,select_at)?}
        else{places::select(p,ref mut names,site,selected,select_at)?};
    let usize old=if(operation==0){128}else if(kind==2){record_places::read(p,place,site,selected,operation_at)?}
        else if(kind==1){slice_places::read(p,place,site,operation_at)?}else{ir::place_read(p,place,site,operation_at)?};
    var usize value=assignment_operand(source,s,p,ref names,signatures,depth,tag,result_type,structure,loop_state,deadline,fuel)?;
    if(p.types[value]!=tag){return .err(errors::make(3,at));}
    let usize end=lexer::punctuation(source,s,terminator)?;
    if(operation!=0){value=ir::emit(p,operation,old,value,operation_at)?;}
    let usize written=if(kind==2){record_places::store(p,place,site,selected,value,operation_at)?}
        else if(kind==1){slice_places::store(p,place,site,value,operation_at)?}else{ir::place_store(p,place,site,value,operation_at)?};
    let usize ended=places::end(p,ref mut names,place,operation_at)?;return .ok(index);
}
fn Result<usize, errors::Error> statement(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 terminator, u8 result_type, usize expr_depth, usize structure, ref mut loops::State loop_state, usize deadline, ref mut usize fuel) {
    if(word_is(source,s,b"_")){return discard_statement(source,s,p,table,signatures,terminator,result_type,expr_depth,structure,loop_state);}
    if(s.kind==40){return grouped_assignment(source,s,p,table,signatures,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);}
    if (word_is(source, s, b"let") || word_is(source, s, b"var")) {
        return declaration(source,s,p,table,signatures,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
    }
    if(output_source::candidate(source,s,table,signatures)){return output_statement(source,s,p,table,signatures,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);}
    if(arm_syntax::direct_call(source,s)?){return void_call_statement(source,s,p,table,signatures,terminator,result_type,expr_depth,structure,loop_state);}
    if (s.kind != 2 || locals::reserved(source[s.begin..s.end])) {
        return .err(errors::make(2, s.begin));
    }
    let usize at = s.begin;
    let usize index = locals::find(source, table, s.begin, s.end);
    if (index == 64 || !table.mutable[index]) { return .err(errors::make(3, at)); }
    let usize target = lexer::next(source, s)?;
    if (record_values::binding(table, index)) {
        return record_write_statement(source,s,p,table,signatures,index,at,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
    }
    if (arrays::binding(table, index)) {
        return array_statement(source,s,p,table,signatures,index,at,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
    }
    if (slices::binding(table,index)) {
        return slice_write_statement(source,s,p,table,signatures,index,at,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
    }
    return scalar_assignment(source,s,p,table,signatures,index,at,terminator,result_type,expr_depth,structure,loop_state,deadline,fuel);
}
// Explicit discard acknowledges a value without a binding or extra instruction.
// Ordinary expression/CALL lowering retains argument captures and exit cleanup.
fn Result<usize,errors::Error> discard_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state){
    let usize at=s.begin;
    if(terminator!=59 || result_type==0){return .err(errors::make(3,at));}
    let usize name=lexer::next(source,s)?;let usize equal=lexer::punctuation(source,s,61)?;
    let usize value=expression(source,s,p,table,signatures,1,depth,0,result_type,structure,loop_state)?;
    if(value>=128 || !types::valid(p.types[value])){return .err(errors::make(3,at));}
    let usize end=lexer::punctuation(source,s,59)?;return .ok(64);
}
pub struct ScalarStore { usize slot; usize at; usize operation_at; u8 operation; u8 tag; }
fn Result<ScalarStore,errors::Error> scalar_store(lexer::State s,ref ir::Program p,usize slot,usize at){
    if(!lexer::assignment(s.kind)){return .err(errors::make(2,s.begin));}
    let u8 operation=places::compound(s.kind);
    let u8 tag=p.types[slot];
    if(operation!=0 && !types::integer(tag)){return .err(errors::make(3,s.begin));}
    return .ok(ScalarStore{.slot=slot,.at=at,.operation_at=s.begin,.operation=operation,.tag=tag});
}
fn Result<usize,errors::Error> load_scalar_store(ref mut ir::Program p,ScalarStore store){
    return if(store.operation==0){.ok(128)}else{ir::emit(p,17,store.slot,0,store.operation_at)};
}
fn Result<usize,errors::Error> emit_scalar_store(ref mut ir::Program p,ref ScalarStore store,usize old,usize operand){
    let usize value=if(store.operation==0){operand}else{ir::emit(p,store.operation,old,operand,store.operation_at)?};
    return ir::raw(p,18,store.slot,value,0,store.at);
}
fn Result<usize,errors::Error> scalar_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize index,usize at,u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let ScalarStore store=scalar_store(*s,p,table.registers[index],at)?;
    // Mutable scalar bindings name stable frame slots. Capture the old value
    // before RHS work; its LOAD result is a fresh immutable register.
    let usize equals=lexer::next(source,s)?;
    let usize old=load_scalar_store(p,store)?;
    let usize value=assignment_operand(source,s,p,table,signatures,expr_depth,store.tag,result_type,structure,loop_state,deadline,fuel)?;
    if (p.types[value] != store.tag) { return .err(errors::make(3, at)); }
    let usize end_statement = lexer::punctuation(source, s, terminator)?;
    let usize stored=emit_scalar_store(p,ref store,old,value)?;
    return .ok(index);
}
// Reuse existing effectful view/CALL/range lowering and lexical suffix cleanup.
// The output observation itself neither captures nor closes a caller-owned view.
fn Result<usize,errors::Error> output_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state,
    usize deadline,ref mut usize fuel){
    if(signatures.scalar_host_calls){return host_output_statement(source,s,p,table,signatures,terminator,result_type,deadline,fuel);}
    let usize at=output_source::head(source,s,signatures,terminator,result_type,deadline,fuel)?;
    return output_operand_synchronously(source,s,p,table,signatures,at,result_type,depth,structure,loop_state,deadline,fuel);
}
fn Result<usize,errors::Error> output_operand_synchronously(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,usize at,u8 result_type,
    usize depth,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    var locals::Table names=locals::snapshot(table);
    var usize site=16;var u8 kind=2;
    // Pure lookahead; receiver, endpoints and helper calls are lowered once.
    let bool image=output_source::image(source,s,deadline,fuel)? ||
        static_source::binding(table,locals::find(source,table,s.begin,s.end)) ||
        reference_calls::returned_atom(source,s,table,signatures)?;
    if(image){
        let static_source::View view=static_view_metered(source,s,p,ref names,signatures,depth,result_type,structure,loop_state,deadline,fuel)?;
        if(view.kind!=1){return .err(errors::make(3,at));}site=view.site;kind=1;
        if(view.owned){
            let usize roots=reference_results::publish(p,signatures,ref mut names,site,at)?;
            let usize hidden=locals::declare(ref mut names,at,at,192+site,false)?;
        }
    }else{
        let u8 access=output_source::access(source,s,table,p);
        let usize value=slice_actual(source,s,p,ref mut names,signatures,access,at,depth,result_type,structure,loop_state,deadline,fuel)?;
        if(value<160 || value>=176){return .err(errors::make(3,at));}site=value-160;
    }
    discard lexer::punctuation_metered(source,s,41,deadline,fuel)?;
    discard lexer::punctuation_metered(source,s,59,deadline,fuel)?;
    discard metadata_budget::visit(fuel,deadline,at)?;
    let usize emitted=output_ir::emit(p,site,kind,at)?;
    let usize released=arrays::release_from(ref names,p,table.count,at)?;return .ok(64);
}
fn Result<usize,errors::Error> host_output_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(!signatures.output || terminator!=59 || result_type==0){return .err(errors::make(3,at));}
    discard lexer::next_metered(source,s,deadline,fuel)?;
    discard lexer::punctuation_metered(source,s,40,deadline,fuel)?;
    let usize value=host_source::byte_argument_metered(source,s,p,names,deadline,fuel)?;
    discard lexer::punctuation_metered(source,s,41,deadline,fuel)?;
    discard lexer::punctuation_metered(source,s,59,deadline,fuel)?;
    discard metadata_budget::visit(fuel,deadline,at)?;
    discard ir::raw(p,host_program::emit_opcode(),0,value,0,at)?;
    return .ok(64);
}
fn Result<usize,errors::Error> void_call_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize depth,usize structure,ref mut loops::State loop_state){
    let usize at=s.begin;let usize target=functions::find(source,signatures,s.begin,s.end);
    if(terminator!=59 || result_type==0 || target>=signatures.count || signatures.return_types[target]!=13 ||
        locals::find(source,table,s.begin,s.end)!=64){return .err(errors::make(3,at));}
    let usize name=lexer::next(source,s)?;
    let usize called=call_value(source,s,p,table,signatures,target,16,at,depth,result_type,structure,loop_state)?;
    let usize end=lexer::punctuation(source,s,59)?;return .ok(64);
}

// Value arms have a private binding table; assignments still address the
// original outer var slots. Their final expression has no trailing semicolon.
struct Yield {usize value; bool terminal;}
// Boolean branches share the existing value-arm scope and nonlocal-exit
// cleanup. Only continuing value paths store into the lazy exact-type join.
fn Result<Yield,errors::Error> if_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var joins::Join join=joins::empty(expected,false);
    let bool terminal=value_join_metered(source,s,p,table,signatures,ref mut join,depth,result_type,structure,loop_state,deadline,fuel)?;
    if(terminal){return .ok(Yield{.value=0,.terminal=true});}
    let usize value=joins::finish(p,ref join,at)?;return .ok(Yield{.value=value,.terminal=false});
}
// Both control forms share one exact-type/shape destination. This is source
// scratch only; ordinary CFG/owner admission remains authoritative.
fn Result<bool,errors::Error> value_join(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    var usize fuel=metadata_budget::unlimited();
    return value_join_metered(source,s,p,table,signatures,join,depth,result_type,structure,loop_state,0,ref mut fuel);
}
fn Result<bool,errors::Error> value_join_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(word_is(source,s,b"switch")){return switch_join(source,s,p,table,signatures,join,depth,result_type,structure,loop_state,deadline,fuel);}
    return if_join(source,s,p,table,signatures,join,depth,result_type,structure,loop_state,deadline,fuel);
}
fn Result<bool,errors::Error> if_join(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(depth>30 || structure>30){return .err(errors::make(4,at));}
    if(result_type==0){return .err(errors::make(3,at));}
    let usize keyword=lexer::word_with_budget(source,s,b"if",deadline,fuel)?;let usize open=lexer::punctuation_with_budget(source,s,40,deadline,fuel)?;
    let usize condition=raw_expression(source,s,p,table,signatures,1,depth+1,2,result_type,structure+1,loop_state,deadline,fuel)?;
    if(p.types[condition]!=2){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;let usize branch=ir::raw(p,20,0,condition,0,at)?;
    var locals::Table names=locals::snapshot(table);
    let bool positive=conditional_arm(source,s,p,ref mut names,signatures,join,depth+2,result_type,structure+2,loop_state,deadline,fuel)?;
    var usize skip=256;
    if(!positive){skip=ir::raw(p,19,0,0,0,at)?;}
    let usize otherwise=lexer::word_with_budget(source,s,b"else",deadline,fuel)?;
    let usize target=p.count;let usize patched=ir::patch(p,branch,target,at)?;
    names=locals::snapshot(table);
    let bool negative=if(word_is(source,s,b"if")){
        if_join(source,s,p,ref names,signatures,join,depth+1,result_type,structure+1,loop_state,deadline,fuel)?
    }else{conditional_arm(source,s,p,ref mut names,signatures,join,depth+2,result_type,structure+2,loop_state,deadline,fuel)?};
    if(skip!=256){let usize join=p.count;let usize patched=ir::patch(p,skip,join,at)?;}
    return .ok(positive && negative);
}
// Scope parsing is shared with ordinary value arms. The destination remains
// absent from names until the complete conditional has finished.
fn Result<bool,errors::Error> conditional_arm(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    if(depth>signatures.semantic_depth || structure>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    let usize brace=lexer::punctuation_with_budget(source,s,123,deadline,fuel)?;let usize outer=table.count;
    while(true){let bool regular=word_is(source,s,b"_") || arm_syntax::regular_metered(source,s,deadline,fuel)?;
        let bool conditional=word_is(source,s,b"if") && arm_syntax::conditional_value_metered(source,s,deadline,fuel)?;
        let bool structured=s.kind==123 || (word_is(source,s,b"if") && !conditional) || word_is(source,s,b"while") ||
            word_is(source,s,b"for") || word_is(source,s,b"return") || word_is(source,s,b"break") || word_is(source,s,b"continue");
        if(!regular && !structured){break;}
        if(control(source,s,p,table,signatures,result_type,structure,depth,loop_state,deadline,fuel)?){
            let usize close=lexer::punctuation_with_budget(source,s,125,deadline,fuel)?;return .ok(true);}
    }
    let bool terminal=conditional_tail(source,s,p,table,signatures,join,depth,result_type,structure,loop_state,deadline,fuel)?;
    if(!terminal){
        var usize left=table.count;
        while(left>outer){left-=1;discard metadata_budget::visit(fuel,deadline,s.begin)?;
            discard arrays::release_at(table,p,left,s.begin)?;}
    }
    let usize close=lexer::punctuation_with_budget(source,s,125,deadline,fuel)?;return .ok(terminal);
}
fn Result<bool,errors::Error> conditional_tail(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;let arm_syntax::Conditional atom=arm_syntax::conditional_atom_metered(source,s,deadline,fuel)?;
    if(word_is(source,s,b"ref")){return .err(errors::make(3,at));}
    if(atom.valid && atom.suffix==125){
        if(depth>signatures.semantic_depth || atom.groups>signatures.semantic_depth-depth){return .err(errors::make(4,at));}
        var usize i=0;while(i<atom.groups){let usize next=lexer::next_with_budget(source,s,deadline,fuel)?;i+=1;}
        let bool terminal=value_join_metered(source,s,p,table,signatures,join,depth+atom.groups,result_type,structure,loop_state,deadline,fuel)?;
        let usize close=close_value_groups(source,s,atom.groups,deadline,fuel)?;return .ok(terminal);
    }
    if(join.kind<=1 && join.tag==0 && arm_syntax::constructor_atom_metered(source,s,deadline,fuel)?){
        return constructor_tail(source,s,p,table,signatures,join,depth,result_type,structure,loop_state,deadline,fuel);
    }
    let record_expressions::Plan record=record_expressions::inspect(source,s,p,table,signatures)?;
    if(record.kind!=0 && record.tag==0 && record.suffix==125){
        let usize destination=joins::record_target(join,record.record);
        let record_expressions::Value value=record_value_into(source,s,p,table,signatures,join.mutable,at,depth,result_type,structure,loop_state,destination,deadline,fuel)?;
        let usize accepted=joins::accept_record(p,join,table.function,ref value,at)?;return .ok(false);
    }
    let array_expressions::Plan array=array_expressions::inspect(source,s,p,table,signatures)?;
    if(array.kind!=0 && array.suffix==125){
        let u8 expected=if(join.kind==2){join.tag}else{0};let usize length=if(join.kind==2){join.size}else{0};
        let usize destination=if(join.kind==2 && join.value!=256){join.value-128}else{16};
        let array_expressions::Value value=array_value_into(source,s,p,table,signatures,expected,length,join.mutable,at,depth,result_type,structure,loop_state,destination,deadline,fuel)?;
        let usize accepted=joins::accept_array(p,join,table.function,value.id,value.owned,at)?;return .ok(false);
    }
    let u8 expected=if(join.kind==0 || join.kind==1){join.tag}else{0};
    let usize value=raw_expression(source,s,p,table,signatures,1,depth,expected,result_type,structure,loop_state,deadline,fuel)?;
    let usize accepted=joins::scalar(p,join,value,at)?;return .ok(false);
}
fn Result<bool,errors::Error> constructor_tail(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    ref mut joins::Join join,usize depth,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var usize groups=0;
    while(s.kind==40){if(depth>signatures.semantic_depth || groups>=signatures.semantic_depth-depth){return .err(errors::make(4,s.begin));}
        let usize next=lexer::next_with_budget(source,s,deadline,fuel)?;groups+=1;}
    let usize dot=lexer::punctuation_with_budget(source,s,46,deadline,fuel)?;
    let bool option=word_is(source,s,b"some") || word_is(source,s,b"none");
    let bool positive=word_is(source,s,b"some") || word_is(source,s,b"ok");
    if(!option && !word_is(source,s,b"ok") && !word_is(source,s,b"err")){return .err(errors::make(3,at));}
    let usize name=lexer::next_with_budget(source,s,deadline,fuel)?;var usize payload=0;
    if(!option || positive){let usize open=lexer::punctuation_with_budget(source,s,40,deadline,fuel)?;
        payload=raw_expression(source,s,p,table,signatures,1,depth+groups+1,0,result_type,structure,loop_state,deadline,fuel)?;
        let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;}
    let usize close=close_value_groups(source,s,groups,deadline,fuel)?;
    if(s.kind!=125){return .err(errors::make(2,s.begin));}
    let usize accepted=joins::constructor(p,join,option,if(positive){1}else{0},payload,at)?;
    return .ok(false);
}
// These owners drain actual child kernels; no child is charged as one body stage.
fn Result<bool,errors::Error> value_control_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result_type,
    usize structure,usize depth,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    var body_work::State w=body_work::statement(structure);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=body_work::advance_limited(source,s,p,names,flow,ref mut w,ref mut meter,signatures.semantic_depth)?;
        if(w.request!=0){let usize completed=complete_body_child_metered(source,s,p,names,signatures,result_type,depth,flow,ref mut w,deadline,fuel)?;}
    }return body_work::prepared(ref w);
}
fn Result<Yield,errors::Error> if_value_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,bool reuse,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var joins::Join join=joins::empty(expected,false);
    var scratch_vec::Vec<value_work::State> scratch=conditional_scratch(names,depth,structure,result_type,s.begin)?;let ref mut value_work::State w=scratch_vec::at_mut<value_work::State>(ref mut scratch,0);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        if(value_work::prepaid_pattern_check(w)){
            if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        }else{discard metadata_budget::visit(fuel,deadline,s.begin)?;}
        let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=value_work::advance(source,s,p,signatures,ref mut join,w,ref mut meter)?;
        let u8 request=w.request;let usize child_structure=w.child_structure;let usize child_depth=w.child_depth;var usize value=0;var bool stopped=false;
        if(request==1 || request==4){value=if(reuse){
            expression_in_bank(source,s,p,ref w.names,signatures,1,w.child_depth,w.expected,result_type,w.child_structure,flow,bank,deadline,fuel)?
        }else{expression_metered(source,s,p,ref w.names,signatures,1,w.child_depth,w.expected,result_type,w.child_structure,flow,deadline,fuel)?};}
        else if(request==2){stopped=value_control_staged(source,s,p,ref mut w.names,signatures,result_type,child_structure,child_depth,flow,deadline,fuel)?;}
        else if(request==3){stopped=conditional_tail(source,s,p,ref w.names,signatures,ref mut join,w.child_depth,result_type,w.child_structure,flow,deadline,fuel)?;}
        if(request!=0){let usize resumed=value_work::resume(w,request,value,stopped)?;}
    }
    if(value_work::prepared(w)?){return .ok(Yield{.value=0,.terminal=true});}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let usize value=joins::finish(p,ref join,at)?;return .ok(Yield{.value=value,.terminal=false});
}
fn Result<usize,errors::Error> conditional_operand_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State loop_state,ref mut expression_work::Bank bank,bool reuse,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var usize groups=0;
    while(s.kind==40){if(depth>signatures.semantic_depth || groups>=signatures.semantic_depth-depth){return .err(errors::make(4,s.begin));}
        discard lexer::next_metered(source,s,deadline,fuel)?;groups+=1;}
    let Yield result=if_value_staged(source,s,p,table,signatures,depth+groups,expected,result_type,structure,loop_state,bank,reuse,deadline,fuel)?;
    if(result.terminal){return .err(errors::make(3,at));}
    var usize left=groups;
    while(left!=0){discard lexer::punctuation_metered(source,s,41,deadline,fuel)?;left-=1;}
    return finish_conditional_operand(source,s,p,table,signatures,result.value,at,depth+groups,result_type,structure,loop_state);
}
fn Result<usize,errors::Error> finish_conditional_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,usize value,usize at,
    usize depth,u8 result_type,usize structure,ref mut loops::State loop_state){
    if(value<128){return .ok(value);}
    if(value<144){return array_temporary_read(source,s,p,table,signatures,value-128,at,depth,result_type,structure,loop_state);}
    if(value<160){let usize id=value-144;let usize record=p.records.records[id] as usize;
        let record_values::Leaf leaf=record_values::path(source,s,p,record,at,ref signatures.context)?;
        if(leaf.tag==0){return .err(errors::make(3,at));}
        let usize scalar=ir::record_read(p,id,leaf.ordinal,at)?;let usize dropped=ir::record_drop(p,id,at)?;return .ok(scalar);}
    return .err(errors::make(3,at));
}
fn Result<usize,errors::Error> close_value_groups(ref u8[] source,ref mut lexer::State s,
    usize groups,usize deadline,ref mut usize fuel){
    var usize left=groups;
    while(left!=0){discard lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;left-=1;}
    return .ok(groups);
}
fn Result<usize,errors::Error> conditional_operand(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize depth,u8 expected,u8 result_type,usize structure,ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;var usize groups=0;
    while(s.kind==40){if(depth>signatures.semantic_depth || groups>=signatures.semantic_depth-depth){return .err(errors::make(4,s.begin));}
        let usize next=lexer::next_with_budget(source,s,deadline,fuel)?;groups+=1;}
    let Yield result=if_value(source,s,p,table,signatures,depth+groups,expected,result_type,structure,loop_state,deadline,fuel)?;
    if(result.terminal){return .err(errors::make(3,at));}
    let usize close=close_value_groups(source,s,groups,deadline,fuel)?;let usize value=result.value;
    if(value<128){return .ok(value);}
    if(value<144){return array_temporary_read(source,s,p,table,signatures,value-128,at,depth+groups,result_type,structure,loop_state);}
    if(value<160){let usize id=value-144;let usize record=p.records.records[id] as usize;
        let record_values::Leaf leaf=record_values::path(source,s,p,record,at,ref signatures.context)?;
        if(leaf.tag==0){return .err(errors::make(3,at));}
        let usize scalar=ir::record_read(p,id,leaf.ordinal,at)?;let usize dropped=ir::record_drop(p,id,at)?;return .ok(scalar);}
    return .err(errors::make(3,at));
}
fn Result<bool,errors::Error> switch_join(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,ref mut joins::Join join,usize depth,u8 result_type, usize structure, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(depth>30 || structure>30) {return .err(errors::make(4,at));}
    // Statement-bearing arms are excluded from the pure for-header subset.
    if(result_type==0) {return .err(errors::make(3,at));}
    let usize keyword=lexer::next_with_budget(source,s,deadline,fuel)?;
    let usize open=lexer::punctuation_with_budget(source,s,40,deadline,fuel)?;
    if(signatures.scalar_host_calls && host_source::qualified(source,s,p,deadline,fuel)?){
        var locals::Table names=locals::snapshot(table);
        return host_switch(source,s,p,ref mut names,signatures,join,true,result_type,structure,depth,loop_state,deadline,fuel);
    }
    let usize subject=raw_expression(source,s,p,table,signatures,1,depth+1,0,result_type,structure+1,loop_state,deadline,fuel)?;
    if(signatures.scalar_host_calls && host_source::is_saved(p,subject)){
        var locals::Table names=locals::snapshot(table);
        let host_source::Branch route=host_source::branch_saved(p,subject,at)?;
        return host_switch_arms(source,s,p,ref mut names,signatures,join,true,result_type,structure,depth,loop_state,ref route,deadline,fuel);
    }
    let u8 tag=p.types[subject];
    if(!types::tagged(tag)) {return .err(errors::make(3,at));}
    let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;
    let usize brace=lexer::punctuation_with_budget(source,s,123,deadline,fuel)?;
    var usize[2] skips=[256;2];
    var usize previous=256;
    var u8 first_variant=2;
    var usize arm=0;
    while(arm<2) {
        if(s.kind==125) {return .err(errors::make(3,at));}
        let patterns::Pattern pattern=patterns::parse_metered(source,s,tag,deadline,fuel)?;
        if(arm==1 && pattern.variant==first_variant) {return .err(errors::make(3,at));}
        if(arm==0) {first_variant=pattern.variant;}
        else {
            let usize target=p.count;
            let usize next=ir::patch(p,previous,target,at)?;
        }
        let ir::Case branch=ir::branch_case(p,subject,pattern.variant,at)?;
        var locals::Table names=locals::snapshot(table);
        if(pattern.binding) {
            if(argument_names::local_metered(source,ref names,pattern.begin,pattern.end,deadline,fuel)?!=64) {return .err(errors::make(3,pattern.begin));}
            let usize binding=locals::declare(ref mut names,pattern.begin,pattern.end,branch.payload,false)?;
        }
        let bool terminal=conditional_arm(source,s,p,ref mut names,signatures,join,depth+2,result_type,structure+2,loop_state,deadline,fuel)?;
        if(!terminal){skips[arm]=ir::raw(p,19,0,0,0,at)?;}
        previous=branch.instruction;
        arm+=1;
    }
    let usize end=lexer::punctuation_with_budget(source,s,125,deadline,fuel)?;
    let usize failure=ir::raw(p,25,0,0,0,at)?;
    let usize guarded=ir::patch(p,previous,failure,at)?;
    let usize target=p.count;
    arm=0;
    while(arm<2) {
        if(skips[arm]!=256) {let usize skip=ir::patch(p,skips[arm],target,at)?;}
        arm+=1;
    }
    return .ok(skips[0]==256 && skips[1]==256);
}

// Validate the post clause before the body (body locals are not visible), then
// rewind only its appended IR. Re-emission after the body preserves source order.
// A dead post is still type checked, but consumes no runtime registers or Fuel.
pub struct PostRewind { usize code; usize registers; usize constants; usize binding; usize calls; }
fn PostRewind post_start(ref ir::Program p){
    return PostRewind{.code=p.count,.registers=p.registers,.constants=p.constant_count,.binding=0,.calls=p.call_count};
}
fn Result<usize,errors::Error> check_lowered_post(ref ir::Program p,ref locals::Table names,
    ref PostRewind saved,usize binding,usize at,usize deadline,ref mut usize fuel){
    if(p.call_count!=saved.calls || !types::scalar(p.types[names.registers[binding]])){return .err(errors::make(3,at));}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return metadata_budget::charge(fuel,(p.registers-saved.registers)+(p.count-saved.code)*8,at);
}
fn Result<PostRewind,errors::Error> prepare_post(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    usize expr_depth,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    return prepare_post_paid(source,s,p,table,signatures,expr_depth,structure,flow,deadline,fuel);
}
fn Result<PostRewind,errors::Error> prepare_post_paid(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    usize expr_depth,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(word_is(source,s,b"let") || word_is(source,s,b"var")){return .err(errors::make(2,at));}
    var PostRewind saved=post_start(p);
    let usize binding=statement(source,s,p,table,signatures,41,0,expr_depth,structure,flow,deadline,fuel)?;
    discard check_lowered_post(p,table,ref saved,binding,at,deadline,fuel)?;
    saved.binding=binding;
    return .ok(saved);
}

// Only this rewind may touch the unpublished IR until both ranges are clear.
// Clear all bytes of discarded instructions before body emission reuses them.
fn bool rewind_post_batch(ref mut ir::Program p,ref PostRewind post){
    let usize row_stop=if(p.registers-post.registers>8){p.registers-8}else{post.registers};
    while(p.registers>row_stop){
        let usize row=p.registers-1;
        p.slots[row]=false;
        p.types[row]=0;
        p.registers=row;
    }
    let usize code_stop=if(p.count-post.code>8){p.count-8}else{post.code};
    var usize byte=p.count*8;
    while(byte>code_stop*8){byte-=1;p.code[byte]=0;}
    p.count=code_stop;
    if(p.count!=post.code || p.registers!=post.registers){return false;}
    p.constant_count=post.constants;
    return true;
}
fn Result<usize,errors::Error> checked_post(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table table,ref functions::Table signatures,
    usize expr_depth,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    let PostRewind post=prepare_post(source,s,p,table,signatures,expr_depth,structure,flow,deadline,fuel)?;
    var bool done=rewind_post_batch(p,ref post);
    while(!done){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        done=rewind_post_batch(p,ref post);
    }
    return .ok(post.binding);
}

fn Result<bool, errors::Error> block(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    let usize open=if(signatures.scalar_host_calls){lexer::punctuation_with_budget(source,s,123,deadline,fuel)?}else{lexer::punctuation(source,s,123)?};
    let usize outer = table.count;
    var bool terminal = false;
    while (s.kind != 125) {
        if (s.kind == 0 || terminal) { return .err(errors::make(2, s.begin)); }
        if(signatures.scalar_host_calls){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
        terminal = control(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel)?;
    }
    if (!terminal) { let usize dropped = arrays::release_from(table, p, outer, s.begin)?; }
    table.count = outer;
    let usize close=if(signatures.scalar_host_calls){lexer::next_with_budget(source,s,deadline,fuel)?}else{lexer::next(source,s)?};
    return .ok(terminal);
}
// Keep unrelated statement scratch out of recursive dispatcher frames.
fn Result<bool, errors::Error> control(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    if(depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
    if (word_is(source,s,b"break") || word_is(source,s,b"continue")) {
        return control_transfer(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state);
    }
    if (word_is(source,s,b"switch")) {
        return control_switch(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    if (word_is(source,s,b"for")) {
        return control_for(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    if (word_is(source,s,b"while")) {
        return control_while(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    if (word_is(source, s, b"return")) {
        return control_return(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    if (word_is(source, s, b"if")) {
        return control_if(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    if (s.kind == 123) { return block(source,s,p,table,signatures,result_type,depth + 1,expr_depth,loop_state,deadline,fuel); }
    let usize regular = statement(source,s,p,table,signatures,59,result_type,expr_depth,depth,loop_state,deadline,fuel)?;
    return .ok(false);
}

fn Result<bool, errors::Error> control_transfer(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state) {
    let usize at = s.begin;
    let bool leave=word_is(source,s,b"break");
    let usize keyword=lexer::next(source,s)?;
    let usize end=lexer::punctuation(source,s,59)?;
    if (loop_state.depth == 0) { return .err(errors::make(2,at)); }
    let usize first=places::leave_loop(table,p,loop_state.bindings[loop_state.depth-1],at)?;
    let usize dropped=arrays::release_from(table,p,first,at)?;
    let usize jump=loops::transfer(loop_state,p,leave,at)?;
    return .ok(true);
}

fn Result<bool, errors::Error> control_switch(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    let usize at = s.begin;
    let usize keyword=if(signatures.scalar_host_calls){lexer::next_with_budget(source,s,deadline,fuel)?}else{lexer::next(source,s)?};
    let usize open=if(signatures.scalar_host_calls){lexer::punctuation_with_budget(source,s,40,deadline,fuel)?}else{lexer::punctuation(source,s,40)?};
    if(signatures.scalar_host_calls && host_source::qualified(source,s,p,deadline,fuel)?){
        var joins::Join unused=joins::empty(0,false);
        return host_switch(source,s,p,table,signatures,ref mut unused,false,result_type,depth,expr_depth,loop_state,deadline,fuel);
    }
    let usize subject=if(signatures.scalar_host_calls){raw_expression(source,s,p,table,signatures,1,expr_depth,0,result_type,depth,loop_state,deadline,fuel)?}
        else{expression(source,s,p,table,signatures,1,expr_depth,0,result_type,depth,loop_state)?};
    if(signatures.scalar_host_calls && host_source::is_saved(p,subject)){
        var joins::Join unused=joins::empty(0,false);
        let host_source::Branch route=host_source::branch_saved(p,subject,at)?;
        return host_switch_arms(source,s,p,table,signatures,ref mut unused,false,result_type,depth,expr_depth,loop_state,ref route,deadline,fuel);
    }
    let u8 tag=p.types[subject];
    if(!types::tagged(tag)) {return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,41)?;
    let usize brace=lexer::punctuation(source,s,123)?;
    var usize[2] skips=[256;2];
    var usize previous=256;
    var u8 first_variant=2;
    var bool terminal=true;
    var usize arm=0;
    while(arm<2) {
        if(s.kind==125) {return .err(errors::make(3,at));}
        let patterns::Pattern pattern=patterns::parse(source,s,tag)?;
        if(arm==1 && pattern.variant==first_variant) {return .err(errors::make(3,at));}
        if(arm==0) {first_variant=pattern.variant;}
        else {
            let usize next=p.count;
            let usize patched=ir::patch(p,previous,next,at)?;
        }
        let ir::Case branch=ir::branch_case(p,subject,pattern.variant,at)?;
        let usize outer=table.count;
        if(pattern.binding) {
            if(locals::find(source,table,pattern.begin,pattern.end)!=64) {return .err(errors::make(3,pattern.begin));}
            let usize binding=locals::declare(table,pattern.begin,pattern.end,branch.payload,false)?;
        }
        let bool stopped=block(source,s,p,table,signatures,result_type,depth+2,expr_depth,loop_state,deadline,fuel)?;
        table.count=outer;
        terminal=terminal && stopped;
        if(!stopped) {skips[arm]=ir::raw(p,19,0,0,0,at)?;}
        previous=branch.instruction;
        arm+=1;
    }
    let usize end=lexer::punctuation(source,s,125)?;
    let usize failure=p.count;
    let usize trap=ir::raw(p,25,0,0,0,at)?;
    let usize patched=ir::patch(p,previous,failure,at)?;
    let usize target=p.count;
    arm=0;
    while(arm<2) {
        if(skips[arm]!=256) {let usize skip=ir::patch(p,skips[arm],target,at)?;}
        arm+=1;
    }
    return .ok(terminal);
}

// A direct host switch has two independently defined payload registers.
// The regular arm lowerers own lexical scopes and join/exit handling.
fn Result<bool,errors::Error> host_switch(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,ref mut joins::Join join,bool value_mode,
    u8 result_type,usize structure,usize depth,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(depth>30 || structure>30){return .err(errors::make(4,at));}
    let host_source::Invocation call=host_invocation(source,s,p,table,signatures,depth+1,result_type,structure+1,flow,deadline,fuel)?;
    let host_source::Branch route=host_source::branch(p,ref call)?;
    return host_switch_arms(source,s,p,table,signatures,join,value_mode,result_type,structure,depth,flow,ref route,deadline,fuel);
}

fn Result<bool,errors::Error> host_switch_arms(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,ref mut joins::Join join,bool value_mode,
    u8 result_type,usize structure,usize depth,ref mut loops::State flow,ref host_source::Branch route,usize deadline,ref mut usize fuel){
    let usize at=s.begin;
    if(depth>30 || structure>30){return .err(errors::make(4,at));}
    let usize close=lexer::punctuation_with_budget(source,s,41,deadline,fuel)?;
    let usize brace=lexer::punctuation_with_budget(source,s,123,deadline,fuel)?;
    let usize outer=table.count;
    let patterns::Pattern first=patterns::parse_result_metered(source,s,deadline,fuel)?;
    let bool first_stops=host_switch_arm(source,s,p,table,signatures,join,value_mode,result_type,structure,depth,flow,ref first,route,deadline,fuel)?;
    table.count=outer;
    let usize skip=if(first_stops){256}else{ir::raw(p,19,0,0,0,at)?};
    let patterns::Pattern second=patterns::parse_result_metered(source,s,deadline,fuel)?;
    if(second.variant==first.variant){return .err(errors::make(3,second.begin));}
    let bool second_stops=host_switch_arm(source,s,p,table,signatures,join,value_mode,result_type,structure,depth,flow,ref second,route,deadline,fuel)?;
    table.count=outer;
    let usize end=lexer::punctuation_with_budget(source,s,125,deadline,fuel)?;
    if(!first_stops){let usize target=p.count;let usize patched=ir::patch(p,skip,target,at)?;}
    return .ok(first_stops && second_stops);
}

fn Result<bool,errors::Error> host_switch_arm(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,ref mut joins::Join join,bool value_mode,
    u8 result_type,usize structure,usize depth,ref mut loops::State flow,ref patterns::Pattern pattern,ref host_source::Branch route,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    let usize payload=host_source::enter_arm(p,route,pattern.variant,pattern.binding,s.begin)?;
    if(pattern.binding){
        let usize existing=argument_names::local_metered(source,table,pattern.begin,pattern.end,deadline,fuel)?;
        if(existing!=64){return .err(errors::make(3,pattern.begin));}
        let usize binding=locals::declare(table,pattern.begin,pattern.end,payload,false)?;
    }
    if(value_mode){return conditional_arm(source,s,p,table,signatures,join,depth+2,result_type,structure+2,flow,deadline,fuel);}
    return block(source,s,p,table,signatures,result_type,structure+2,depth,flow,deadline,fuel);
}

fn Result<bool, errors::Error> control_for(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    let usize at = s.begin;
    let usize outer=table.count;
    let usize keyword=lexer::next(source,s)?;
    let usize open=lexer::punctuation(source,s,40)?;
    let usize calls=p.call_count;
    var usize header_fuel=metadata_budget::unlimited();
    if (s.kind==59) {let usize empty=lexer::next(source,s)?;}
    else {
        let usize init=statement(source,s,p,table,signatures,59,0,expr_depth,depth,loop_state,0,ref mut header_fuel)?;
        if (!types::scalar(p.types[table.registers[init]])) {return .err(errors::make(3,at));}
    }
    let usize head=p.count;
    let usize condition=if (s.kind==59) {ir::boolean(p,true,at)?}
        else {expression(source,s,p,table,signatures,1,expr_depth,2,0,depth,loop_state)?};
    if (p.types[condition]!=2 || p.call_count!=calls) {return .err(errors::make(3,at));}
    let usize separator=lexer::punctuation(source,s,59)?;
    let usize exit=ir::raw(p,20,0,condition,0,at)?;
    let bool has_post=s.kind!=41;
    let usize post_start=s.begin;
    if (has_post) {let usize validated=checked_post(source,s,p,table,signatures,expr_depth,depth,loop_state,0,ref mut header_fuel)?;}
    else {let usize empty=lexer::next(source,s)?;}
    let usize level=loops::enter(loop_state,head,true,at)?;
    loop_state.bindings[level]=places::scope(table);
    let bool stopped=block(source,s,p,table,signatures,result_type,depth+1,expr_depth,loop_state,deadline,fuel)?;
    let usize post_target=p.count;
    let usize continues=loops::resolve(loop_state,p,false,post_target,at)?;
    if (!stopped || continues!=0) {
        if (has_post) {
            var lexer::State post=source_context::state(source,ref signatures.context,post_start)?;
            let usize first=lexer::next(source,ref mut post)?;
            let usize emitted=statement(source,ref mut post,p,table,signatures,41,0,expr_depth,depth,loop_state,0,ref mut header_fuel)?;
        }
        let usize back=ir::raw(p,22,0,head,0,at)?;
    }
    let usize target=p.count;
    let usize branch=ir::patch(p,exit,target,at)?;
    let usize breaks=loops::resolve(loop_state,p,true,target,at)?;
    loop_state.depth-=1; table.count=outer;
    return .ok(false);
}

fn Result<bool, errors::Error> control_while(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    let usize at = s.begin;
    let usize keyword=lexer::next(source,s)?;
    let usize open=lexer::punctuation(source,s,40)?;
    let usize head=p.count;
    let usize level=loops::enter(loop_state,head,false,at)?;
    loop_state.bindings[level]=places::scope(table);
    let usize condition=expression(source,s,p,table,signatures,1,expr_depth,2,result_type,depth,loop_state)?;
    if (p.types[condition]!=2) {return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,41)?;
    let usize exit=ir::raw(p,20,0,condition,0,at)?;
    let bool stopped=block(source,s,p,table,signatures,result_type,depth+1,expr_depth,loop_state,deadline,fuel)?;
    if (!stopped) {let usize back=ir::raw(p,22,0,head,0,at)?;}
    let usize target=p.count;
    let usize branch=ir::patch(p,exit,target,at)?;
    let usize breaks=loops::resolve(loop_state,p,true,target,at)?;
    loop_state.depth-=1;
    return .ok(false);
}

// Analysis uses a length observation, never an escaping runtime ticket. Ordinary
// expressions cannot consume borrowed CALL results as their scalar proxies.
fn Result<return_ranges::Bounds,errors::Error> slice_bounds(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize parent,usize at,usize structure,usize depth,u8 result_type,ref mut loops::State loop_state){
    let usize open=lexer::punctuation(source,s,91)?;
    let usize lo=if(s.kind==46){ir::integer(p,0,12,at)?}
        else{expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[lo]!=12){return .err(errors::make(3,at));}
    let usize first=lexer::punctuation(source,s,46)?;let usize second=lexer::punctuation(source,s,46)?;
    let usize hi=if(s.kind==93){ir::slice_length(p,parent,at)?}
        else{expression(source,s,p,table,signatures,1,depth+1,12,result_type,structure,loop_state)?};
    if(p.types[hi]!=12){return .err(errors::make(3,at));}
    let usize close=lexer::punctuation(source,s,93)?;
    return .ok(return_ranges::Bounds{.lo=lo,.hi=hi});
}
fn Result<usize,errors::Error> slice_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize parent,usize at,usize structure,usize depth,u8 result_type,ref mut loops::State loop_state){
    let return_ranges::Bounds bounds=slice_bounds(source,s,p,table,signatures,parent,at,structure,depth,result_type,loop_state)?;
    return return_ranges::acquire(p,parent,table.function,bounds.lo,bounds.hi,at);
}
// A returned CALL is already live while its endpoints evaluate. Keep its hidden
// ancestors in a separate post-CALL snapshot, never on every scalar parse frame.
fn Result<bool,errors::Error> slice_return_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize result,usize at,usize structure,usize depth,ref mut loops::State loop_state){
    var locals::Table names=locals::snapshot(table);
    let usize retained=result_calls::publish(p,ref mut names,result,at)?;
    let usize captured=locals::declare(ref mut names,at,at,result,ir::exclusive(p,result-160))?;
    let return_ranges::Bounds bounds=slice_bounds(source,s,p,ref names,signatures,result-160,at,structure,depth,12,loop_state)?;
    let usize end=lexer::punctuation(source,s,59)?;
    let usize child=return_ranges::acquire(p,result-160,names.function,bounds.lo,bounds.hi,at)?;
    let usize value=ir::slice_length(p,child,at)?;
    let usize closed=return_ranges::release(p,child,result-160,at)?;
    let usize dropped=arrays::release_visible(ref names,p,at)?;
    let usize returned=ir::emit(p,8,value,0,at)?;return .ok(true);
}
fn Result<bool,errors::Error> slice_origin_return(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize at,usize depth,usize expr_depth,ref mut loops::State loop_state){
    let u8 encoded=signatures.return_slice_elements[table.function];
    var usize value=128;var usize child=16;var usize parent=16;
    if(word_is(source,s,b"ref")){
        let usize reference=lexer::next(source,s)?;
        if((encoded & 128)!=0){let usize access=lexer::word(source,s,b"mut")?;}
        if(s.kind!=2){return .err(errors::make(3,s.begin));}
        let usize index=locals::find(source,table,s.begin,s.end);
        if(!slices::binding(table,index)){return .err(errors::make(3,s.begin));}
        let usize site=table.registers[index]-160;
        if(ir::borrow_element(p,site)!=(encoded & 127) || ir::exclusive(p,site)!=((encoded & 128)!=0)){
            return .err(errors::make(3,s.begin));
        }
        let usize name=lexer::next(source,s)?;
        if(s.kind==91){
            parent=site;child=slice_range(source,s,p,table,signatures,site,at,depth,expr_depth,12,loop_state)?;
            value=ir::slice_length(p,child,at)?;
        }else{value=ir::slice_length(p,site,at)?;}
    }else{
        if((s.kind!=2 && s.kind!=5) || locals::find(source,table,s.begin,s.end)!=64){return .err(errors::make(3,s.begin));}
        let usize target=functions::find(source,signatures,s.begin,s.end);
        if(target>=signatures.count || signatures.return_slice_elements[target]!=encoded){return .err(errors::make(3,s.begin));}
        let usize name=lexer::next(source,s)?;
        if(return_ranges::follows(source,s)?){
            let usize result=call_value(source,s,p,table,signatures,target,176,at,expr_depth,12,depth,loop_state)?;
            return slice_return_projection(source,s,p,table,signatures,result,at,depth,expr_depth,loop_state);
        }
        value=call_value(source,s,p,table,signatures,target,16,at,expr_depth,12,depth,loop_state)?;
    }
    let usize end=lexer::punctuation(source,s,59)?;
    if(child!=16){let usize ended=return_ranges::release(p,child,parent,at)?;}
    let usize dropped=arrays::release_visible(table,p,at)?;
    let usize returned=ir::emit(p,8,value,0,at)?;
    return .ok(true);
}
// RETURN carries exactly one live byte view; all other lexical resources close
// before native handoff. Input/image origins are independently proved at retain.
fn Result<bool,errors::Error> reference_return(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table table,ref functions::Table signatures,
    usize at,usize structure,usize depth,ref mut loops::State loop_state){
    let static_source::View value=static_view(source,s,p,table,signatures,depth,12,structure,loop_state)?;
    if(value.kind!=1){return .err(errors::make(3,at));}
    let usize end=lexer::punctuation(source,s,59)?;
    let usize ended=places::release(table,p,0,at)?;var usize i=table.count;
    while(i>0){i-=1;if(table.registers[i]!=192+value.site){let usize closed=arrays::release_at(table,p,i,at)?;}}
    let usize returned=ir::raw(p,79,0,value.site,0,at)?;return .ok(true);
}
fn Result<usize,errors::Error> record_return_value(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,u8 result_type,usize depth,usize expr_depth,
    ref mut loops::State loop_state,usize at){
    let usize expected=p.records.records[p.record_results[table.function] as usize-1] as usize;
    let record_expressions::Value value=record_value(source,s,p,table,signatures,false,at,expr_depth,result_type,depth,loop_state)?;
    return finish_record_return(source,s,p,table.function,expected,ref value,at);
}

fn Result<usize,errors::Error> finish_record_return(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    usize function,usize expected,ref record_expressions::Value value,usize at){
    if(value.tag!=0 || value.record!=expected){return .err(errors::make(3,at));}
    let usize end=lexer::punctuation(source,s,59)?;
    return .ok(if(record_expressions::whole(p,value)){value.id}else{record_expressions::materialize(p,function,value,false,at)?});
}

fn Result<usize,errors::Error> array_return_value(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,u8 result_type,usize depth,usize expr_depth,
    ref mut loops::State loop_state,usize at){
    if(s.kind==40 || arm_syntax::operand_kind(source,s)!=0){
        let usize shape=(p.array_results[table.function] as usize)-1;
        let u8 element=p.arrays.elements[shape];let usize length=p.arrays.lengths[shape];
        let array_expressions::Value value=array_grouped_value(source,s,p,table,signatures,element,length,false,at,expr_depth,result_type,depth,loop_state)?;
        let usize end=lexer::punctuation(source,s,59)?;
        return .ok(value.id);
    }
    if(s.kind==91) {
        let usize shape=(p.array_results[table.function] as usize)-1;
        let u8 element=p.arrays.elements[shape];
        if(!array_locals::is_repeated(source,s)?){
            let usize length=p.arrays.lengths[shape];
            let usize id=array_list_value(source,s,p,table,signatures,element,length,false,at,expr_depth,result_type,depth,loop_state)?;
            let usize end=lexer::punctuation(source,s,59)?;
            return .ok(id);
        }
        let usize open=lexer::next(source,s)?;
        let usize value=expression(source,s,p,table,signatures,1,expr_depth,element,result_type,depth,loop_state)?;
        return array_results::repeated_value(source,s,p,table,value,at);
    }
    var lexer::State look=lexer::snapshot(s);
    let usize next=lexer::next(source,ref mut look)?;
    if((s.kind==2 || s.kind==5) && look.kind==40) {
        if(locals::find(source,table,s.begin,s.end)!=64) {return .err(errors::make(3,s.begin));}
        let usize target=functions::find(source,signatures,s.begin,s.end);
        let usize shape=(p.array_results[table.function] as usize)-1;
        let usize id=array_results::destination(signatures,target,p.arrays.elements[shape],p.arrays.lengths[shape],false,p,table.function,s.begin)?;
        let usize name=lexer::next(source,s)?;
        let usize called=call_value(source,s,p,table,signatures,target,id,at,expr_depth,result_type,depth,loop_state)?;
        if(s.kind!=59) {return .err(errors::make(3,s.begin));}
        let usize end=lexer::next(source,s)?;
        return .ok(id);
    }
    return array_results::named_value(source,s,p,table);
}

fn Result<bool, errors::Error> control_return(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel){
    let usize at = s.begin;
    let usize keyword = lexer::next(source, s)?;
    if(signatures.return_types[table.function]==13){
        if(s.kind!=59){return .err(errors::make(3,s.begin));}
        let usize end=lexer::next(source,s)?;let usize dropped=arrays::release_visible(table,p,at)?;
        let usize returned=ir::raw(p,82,0,0,0,at)?;return .ok(true);
    }
    if(reference_calls::result(signatures,table.function)){
        return reference_return(source,s,p,table,signatures,at,depth,expr_depth,loop_state);
    }
    if(signatures.return_slice_elements[table.function]!=0){
        return slice_origin_return(source,s,p,table,signatures,at,depth,expr_depth,loop_state);
    }
    if(p.record_results[table.function]!=0){
        let usize id=record_return_value(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,at)?;
        discard record_results::finish(p,table,id,at)?;
        return .ok(true);
    }
    if(p.array_results[table.function]!=0){
        let usize id=array_return_value(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state,at)?;
        discard array_results::finish(p,table,id,at)?;
        return .ok(true);
    }
    let usize value = if(signatures.scalar_host_calls){raw_expression(source,s,p,table,signatures,1,expr_depth,result_type,result_type,depth,loop_state,deadline,fuel)?}
        else{expression(source,s,p,table,signatures,1,expr_depth,result_type,result_type,depth,loop_state)?};
    let bool matches=if(types::host_result_type(result_type)){
        host_source::is_saved(p,value) && p.types[value+1]==result_type
    }else{p.types[value]==result_type};
    if(!matches){
        if(types::scalar(result_type) && types::scalar(p.types[value])){
            return .err(errors::return_type(at,result_type,p.types[value],signatures.begins[table.function]));
        }
        return .err(errors::make(3,at));
    }
    let usize end = lexer::punctuation(source, s, 59)?;
    let usize dropped = arrays::release_visible(table, p, at)?;
    let usize returned = ir::emit(p, 8, value, 0, at)?;
    return .ok(true);
}

fn Result<usize,errors::Error> conditional_branch(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut locals::Table table,ref functions::Table signatures,u8 result_type,usize depth,usize expr_depth,
    ref mut loops::State loop_state){
    let usize at = s.begin;
    let usize keyword = lexer::next(source, s)?;
    let usize open = lexer::punctuation(source, s, 40)?;
    let usize condition = expression(source,s,p,table,signatures,1,expr_depth,2,result_type,depth,loop_state)?;
    if (p.types[condition] != 2) { return .err(errors::make(3, at)); }
    let usize close = lexer::punctuation(source, s, 41)?;
    return ir::raw(p, 20, 0, condition, 0, at);
}
fn Result<bool, errors::Error> control_if(ref u8[] source, ref mut lexer::State s, ref mut ir::Program p, ref mut locals::Table table, ref functions::Table signatures, u8 result_type, usize depth, usize expr_depth, ref mut loops::State loop_state,usize deadline,ref mut usize fuel) {
    let usize at=s.begin;
    let usize branch=conditional_branch(source,s,p,table,signatures,result_type,depth,expr_depth,loop_state)?;
    let bool then_returns = block(source,s,p,table,signatures,result_type,depth + 1,expr_depth,loop_state,deadline,fuel)?;
    if (word_is(source, s, b"else")) {
        var usize skip = 256;
        if (!then_returns) { skip = ir::raw(p, 19, 0, 0, 0, at)?; }
        let usize else_start = p.count;
        let usize patched = ir::patch(p, branch, else_start, at)?;
        let usize else_word = lexer::next(source, s)?;
        let bool else_returns = if (word_is(source, s, b"if")) {
            control(source,s,p,table,signatures,result_type,depth + 1,expr_depth,loop_state,deadline,fuel)?
        } else { block(source,s,p,table,signatures,result_type,depth + 1,expr_depth,loop_state,deadline,fuel)? };
        if (skip != 256) {
            let usize continuation = p.count;
            let usize skipped = ir::patch(p, skip, continuation, at)?;
        }
        return .ok(then_returns && else_returns);
    }
    let usize continuation = p.count;
    let usize patched = ir::patch(p, branch, continuation, at)?;
    return .ok(false);
}

// Drain annotated declaration stages. Converted operands and unsupported
// statements remain explicit legacy children outside the stage allowance.
fn Result<usize,errors::Error> statement_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    // Only declarations can request an operand from this adapter. Other
    // statements reach the legacy child on its first charged advance.
    if(!word_is(source,s,b"let") && !word_is(source,s,b"var")){
        discard metadata_budget::visit(fuel,deadline,0)?;
        return statement(source,s,p,names,signatures,terminator,result_type,expr_depth,structure,flow,deadline,fuel);
    }
    var scratch_vec::Vec<expression_work::Bank> scratch=expression_scratch(s.begin)?;let ref mut expression_work::Bank bank=scratch_vec::at_mut<expression_work::Bank>(ref mut scratch,0);
    return statement_in_bank(source,s,p,names,signatures,terminator,result_type,expr_depth,structure,flow,bank,deadline,fuel);
}
fn Result<usize,errors::Error> statement_in_bank(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 terminator,u8 result_type,usize expr_depth,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,usize deadline,ref mut usize fuel){
    let usize[1] unused_widths=[0];
    var semantic_work::State w=semantic_work::begin(*s,1,0,terminator,expr_depth);
    var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        discard metadata_budget::reset(ref mut meter,s.begin)?;
        discard advance_statement_work(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w,ref mut meter,deadline,fuel,ref unused_widths[..0])?;
    }
    return semantic_work::prepared(ref w);
}

fn Result<bool,errors::Error> advance_statement_work(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize depth,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel,ref usize[] record_widths){
    discard metadata_budget::visit(fuel,deadline,0)?;
    discard semantic_work::advance(source,s,p,names,signatures,bank,w,meter)?;
    if(w.request==1){
        discard complete_module_operand(source,s,p,names,signatures,result_type,depth,flow,bank,ref mut w.expression,deadline,fuel)?;
        if(!w.expression.waiting){discard semantic_work::continue_operand(w)?;}
    }else if(w.request==2){
        let u8 terminator=w.terminator;
        let usize expr_depth=w.depth;
        let usize value=statement(source,s,p,names,signatures,terminator,result_type,expr_depth,depth,flow,deadline,fuel)?;
        discard semantic_work::resume(w,2,value,false)?;
    }else if(w.request==3){
        let usize end=s.end;
        let inference::Header header=inference::header(source,s,names)?;
        discard semantic_work::resume_header(w,header.begin,end)?;
    }else if(w.request==4){
        if(w.phase>=56 && w.phase<=77){
            discard advance_inferred_static(source,s,p,names,signatures,result_type,depth,flow,bank,w,meter,deadline,fuel)?;
        }else if(w.phase>=40 && w.phase<=55){
            discard advance_inferred_slice(source,s,p,names,signatures,result_type,depth,flow,bank,w,meter,deadline,fuel)?;
        }else if(w.phase==31 || w.phase==33){
            discard advance_clone_declaration(source,s,p,names,w,bank,meter)?;
        }else if(w.phase==30 || w.phase==32 || w.phase==36){
            discard advance_aggregate_declaration(source,s,p,names,signatures,result_type,depth,flow,bank,w,meter,deadline,fuel)?;
        }else{discard advance_inferred_work(source,s,p,names,signatures,result_type,depth,flow,w,bank,meter,record_widths)?;}
    }else if(w.request==5){
        let inference::Header name=inference::Header{.begin=w.begin,.end=w.end};
        let usize value=bind_inferred(p,names,signatures,name,w.value,w.target,w.mutable,w.terminator,result_type)?;
        discard semantic_work::resume(w,5,value,false)?;
    }
    return .ok(w.done);
}

// Classifiers only read the source and IR. The original initializer
// token stays pinned until the selected lowering path takes over.
fn Result<usize,errors::Error> advance_inferred_work(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize depth,ref mut loops::State flow,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,ref usize[] record_widths){
    if(w.phase==20){
        bank.syntax=syntax_work::begin(*s,1);
        w.phase=21;
        return .ok(0);
    }
    let u8 terminator=w.terminator;
    let usize expr_depth=w.depth;
    let inference::Header name=inference::Header{.begin=w.begin,.end=w.end};
    if(w.phase==21){
        if(!syntax_work::advance(source,ref mut bank.syntax,meter)?){return .ok(0);}
        if(syntax_work::prepared(ref bank.syntax)? && bank.syntax.suffix==terminator){
            if(bank.step_conditionals && expr_depth<=signatures.semantic_depth &&
                bank.syntax.groups<=signatures.semantic_depth-expr_depth){
                w.pending=bank.syntax.groups;
                w.row=w.pending;
                w.phase=37;
                return .ok(0);
            }
            let usize value=conditional_initializer(source,s,p,names,signatures,name,w.mutable,terminator,result_type,expr_depth,depth,flow)?;
            return semantic_work::resume(w,4,value,false);
        }
        bank.aggregate=aggregate_work::begin(*s,1);
        w.phase=22;
        return .ok(0);
    }
    if(w.phase==22){
        if(!aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?){return .ok(0);}
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        if(plan.tag==0 && plan.suffix==terminator &&
            expr_depth<=signatures.semantic_depth && plan.groups<=signatures.semantic_depth-expr_depth){
            if(plan.kind==2){return start_record_copy(p,names,w,bank,plan.record,result_type,record_widths);}
            if(plan.kind==3){return start_record_call(s,p,names,signatures,w,bank,plan,result_type,record_widths);}
            if(plan.kind==1 && bank.aggregate.path_depth==0){return start_record_declaration(p,names,w,bank,plan,result_type,record_widths);}
        }
        if(plan.kind!=0 && plan.tag==0 && plan.suffix==terminator){
            let usize value=inferred_record(source,s,p,names,signatures,name,plan.record,w.mutable,terminator,result_type,expr_depth,depth,flow)?;
            return semantic_work::resume(w,4,value,false);
        }
        w.phase=23;
        return .ok(0);
    }
    if(w.phase==23){bank.reference=reference_inference::begin(*s);w.phase=29;return .ok(0);}
    if(w.phase==29){
        if(!reference_inference::advance(source,p,names,signatures,ref mut bank.reference,meter)?){return .ok(0);}
        let reference_inference::Shape view=reference_inference::prepared(ref bank.reference)?;
        if(view.kind!=0){
            if(view.kind<=2){
                if(w.mutable || terminator!=59 || result_type==0 || view.exclusive || !signatures.literals.enabled){
                    return .err(errors::make(3,name.begin));
                }
                w.tag=view.kind;
                w.row=0;
                bank.static_conversions=0;
                w.phase=56;
                return .ok(0);
            }
            if(view.kind==3 && (bank.reference.local!=64 || !word_is(source,s,b"ref"))){
                if(w.mutable || terminator!=59 || result_type==0){return .err(errors::make(3,name.begin));}
                w.tag=view.element;
                w.mutable=view.exclusive;
                w.target=if(bank.reference.local!=64){bank.reference.local}else{bank.reference.call_target};
                w.phase=if(bank.reference.local!=64){40}else{53};
                return .ok(0);
            }
            let usize value=inferred_reference(source,s,p,names,signatures,name,view,w.mutable,terminator,result_type,expr_depth,depth,flow)?;
            return semantic_work::resume(w,4,value,false);
        }
        if(s.kind==40){bank.aggregate=aggregate_work::begin(*s,2);w.phase=24;}
        else if(s.kind==91){bank.aggregate=aggregate_work::begin(*s,3);w.phase=25;}
        else{w.phase=27;}
        return .ok(0);
    }
    if(w.phase==24){
        if(!aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?){return .ok(0);}
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        if(plan.kind==1 && plan.suffix==terminator){
            return start_array_declaration(w,bank,plan.groups,false,result_type);
        }
        if(plan.kind==2 && plan.suffix==terminator && expr_depth<=signatures.semantic_depth &&
            plan.groups<=signatures.semantic_depth-expr_depth){
            return start_array_copy(p,names,w,bank,result_type);
        }
        if(plan.kind==3 && plan.suffix==terminator && expr_depth<=signatures.semantic_depth &&
            plan.groups<=signatures.semantic_depth-expr_depth){
            return start_array_call(s,p,names,signatures,w,bank,plan.groups,result_type);
        }
        if(plan.kind!=0 && plan.suffix==terminator){
            let usize value=array_grouped_initializer(source,s,p,names,signatures,name,0,0,w.mutable,terminator,result_type,expr_depth,depth,flow)?;
            return semantic_work::resume(w,4,value,false);
        }
        w.phase=27;
        return .ok(0);
    }
    if(w.phase==25 || w.phase==26){
        if(!aggregate_work::advance_syntax(source,names,ref mut bank.aggregate,meter)?){return .ok(0);}
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        if(w.phase==26){return start_array_declaration(w,bank,0,plan.kind!=0,result_type);}
        if(plan.suffix==91 || plan.suffix==46){w.phase=27;}
        else{bank.aggregate=aggregate_work::begin(*s,5);w.phase=26;}
        return .ok(0);
    }
    if(w.phase==27){bank.aggregate=aggregate_work::begin(*s,6);w.phase=28;return .ok(0);}
    if(!aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?){return .ok(0);}
    let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
    if(plan.kind==0){return semantic_work::start_inferred(w,p.count);}
    if(plan.kind==4){return start_array_copy(p,names,w,bank,result_type);}
    if(plan.kind==5){return start_array_call(s,p,names,signatures,w,bank,0,result_type);}
    let aggregate_inference::Shape shape=aggregate_inference::Shape{.element=0,.length=0,.record=plan.record+1};
    let usize special=lower_named_aggregate(source,s,p,names,signatures,name,shape,w.mutable,terminator,result_type,expr_depth,depth,flow)?;
    if(special!=64){return semantic_work::resume(w,4,special,false);}
    return semantic_work::start_inferred(w,p.count);
}

// Inferred native loans share lexical publication with the synchronous initializer.
// A returned view may retain anonymous dependencies while endpoints are lowered.
fn Result<usize,errors::Error> advance_inferred_slice(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 phase=w.phase;
    let usize at=w.begin;
    if(w.lexing){
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{*s=lexer_work::observed(ref w.token);return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(0);
    }
    if(phase==45 || phase==49 || phase==54){
        if(!expression_work::advance(source,s,p,names,signatures,bank,ref mut w.expression,meter)?){
            if(w.expression.waiting){
                discard complete_module_operand(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w.expression,deadline,fuel)?;
            }
            return .ok(0);
        }
        let usize value=expression_work::prepared(ref w.expression)?;
        if(phase==54){
            if(value<160 || value>=176){return .err(errors::make(3,at));}
            w.target=value-160;
            // Root sites use 0..15. The sentinel selects returned-range acquisition.
            w.pending=16;
            bank.slice.dependency=slice_dependencies::publish_begin(value,at);
            w.phase=55;
            return .ok(0);
        }
        if(p.types[value]!=12){return .err(errors::make(3,at));}
        if(phase==45){w.value=value;}else{w.row=value;}
        w.phase=phase+1;
        return .ok(0);
    }
    if(phase==55){
        if(!slice_dependencies::publish_advance(p,names,ref mut bank.slice.dependency,meter)?){return .ok(0);}
        if(s.kind!=91){w.phase=51;return .ok(0);}
        discard locals::declare(names,at,at,160+w.target,w.mutable)?;
        return take_slice_token(s,w,91,44);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(0);}
    if(phase==53){
        let usize target=w.target;
        let usize depth=w.depth;
        if(target>=signatures.count || signatures.return_slice_elements[target]!=(w.tag|if(w.mutable){128}else{0})){
            return .err(errors::make(3,s.begin));
        }
        if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        let usize zero=ir::integer(p,0,12,at)?;
        let lexer::State open=bank.reference.call_open;
        *s=open;
        w.expression=expression_work::begin(depth,1,0);
        expression_work::slice_declaration_call(ref mut w.expression,bank,names,open,target,at,zero);
        w.phase=54;
        return .ok(0);
    }
    if(phase==40){
        if(word_is(source,s,b"ref")){return take_slice_token(s,w,0,41);}
        w.phase=41;
        return .ok(0);
    }
    if(phase==41){
        if(w.mutable){
            if(!word_is(source,s,b"mut")){return .err(errors::make(2,s.begin));}
            return take_slice_token(s,w,0,42);
        }
        w.phase=42;
        return .ok(0);
    }
    if(phase==42){
        let usize index=w.target;
        let usize parent=if(slices::binding(names,index)){names.registers[index]-160}else{16};
        w.target=parent;
        if(parent<16){
            if(w.mutable!=ir::exclusive(p,parent)){return .err(errors::make(3,at));}
            w.pending=if(p.slice_roots[parent]==0){0}else{(p.slice_roots[parent] as usize)-1};
        }else{
            w.pending=slices::root_binding(s,p,names,index,w.tag)?;
            w.row=index;
        }
        return take_slice_token(s,w,0,43);
    }
    if(phase==43){
        if(w.target<16){
            if(s.kind!=91 && s.kind!=59){return .err(errors::make(3,at));}
            if(ir::slice_element(p,w.target,at)?!=w.tag){return .err(errors::make(3,at));}
        }else if(w.mutable && (!p.arrays.mutable[w.pending] || !names.mutable[w.row])){
            return .err(errors::make(3,at));
        }
        if(s.kind==91){return take_slice_token(s,w,91,44);}
        w.value=ir::integer(p,0,12,at)?;
        w.row=inferred_slice_length(p,w.target,w.pending,at)?;
        w.phase=51;
        return .ok(0);
    }
    if(phase==44 || phase==48){
        if(phase==44 && s.kind==46){w.value=ir::integer(p,0,12,at)?;w.phase=46;return .ok(0);}
        if(phase==48 && s.kind==93){w.row=inferred_slice_length(p,w.target,w.pending,at)?;w.phase=50;return .ok(0);}
        let usize depth=w.depth+1;
        w.expression=expression_work::begin(depth,1,12);
        w.phase=phase+1;
        return .ok(0);
    }
    if(phase==46 || phase==47){return take_slice_token(s,w,46,phase+1);}
    if(phase==50){
        // Only an explicitly selected subrange of a CALL needs a second view site.
        if(w.pending==16){w.pending=17;}
        return take_slice_token(s,w,93,51);
    }
    if(phase==51){return take_slice_token(s,w,59,52);}
    if(w.pending>=16){
        let usize site=if(w.pending==17){return_ranges::acquire(p,w.target,names.function,w.value,w.row,at)?}else{w.target};
        let usize binding=locals::declare(names,at,w.end,160+site,w.mutable)?;
        return semantic_work::resume(w,4,binding,false);
    }
    let slices::Header header=slices::Header{.begin=at,.end=w.end,.element=w.tag,.exclusive=w.mutable};
    let usize binding=bind_slice(p,names,header,w.pending,w.target,w.value,w.row)?;
    return semantic_work::resume(w,4,binding,false);
}

fn Result<usize,errors::Error> take_slice_token(ref lexer::State s,ref mut semantic_work::State w,u8 expected,u8 next){
    if(expected!=0 && s.kind!=expected){return .err(errors::make(2,s.begin));}
    w.token=lexer_work::begin(*s);
    w.lexing=true;
    w.phase=next;
    return .ok(0);
}

fn Result<usize,errors::Error> inferred_slice_length(ref mut ir::Program p,usize parent,usize root,usize at){
    if(parent<16){return ir::slice_length(p,parent,at);}
    return arrays::length_value(p,root,at);
}

// Group and prefix scans consume one token per stage. A captured CALL returns
// here before closing groups or publishing the declaration's retained owners.
fn Result<usize,errors::Error> advance_inferred_static(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 phase=w.phase;
    if(phase>=63 && phase<=68){
        return advance_static_initializer_range(source,s,p,names,signatures,result_type,structure,flow,bank,w,meter,deadline,fuel);
    }
    if(w.lexing){
        if(w.kind==15){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{*s=lexer_work::observed(ref w.token);return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(0);
    }
    if(phase==60){
        if(!expression_work::advance(source,s,p,names,signatures,bank,ref mut w.expression,meter)?){
            if(w.expression.waiting){
                discard complete_module_operand(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w.expression,deadline,fuel)?;
            }
            return .ok(0);
        }
        let usize value=expression_work::prepared(ref w.expression)?;
        if(static_source::kind(value)!=1){return .err(errors::make(3,w.at));}
        bank.static_kind=1;
        w.target=static_source::site(value);
        w.pending=1;
        w.phase=58;
        return .ok(0);
    }
    if(phase==61){
        if(!byte_results::publish_advance(p,signatures,names,ref mut bank.slice.bytes,meter)?){return .ok(0);}
        w.phase=62;
        return .ok(0);
    }
    if(phase==74){
        if(!route_work::advance(source,names,signatures,ref mut bank.route,meter)?){return .ok(0);}
        let usize target=bank.route.target;
        let lexer::State name=bank.route.start;
        if(s.kind==40 && bank.route.local==64 && reference_calls::result(signatures,target)){
            let lexer::State open=*s;
            return start_static_initializer_call(s,names,bank,w,open,target);
        }
        let usize local=bank.route.local;
        if(name.kind!=2 || !static_source::binding(names,local)){return .err(errors::make(3,name.begin));}
        let usize value=names.registers[local];
        bank.static_kind=static_source::kind(value);
        w.target=static_source::site(value);
        w.pending=0;
        w.phase=58;
        return .ok(0);
    }
    if(phase==75){
        let bool ready=if(w.kind==15){reference_inference::range_advance_metered(source,ref mut bank.reference,meter,deadline,fuel)?}
            else{reference_inference::range_advance(source,ref mut bank.reference,meter)?};
        if(!ready){return .ok(0);}
        if(bank.reference.phase==24){return start_static_initializer_range(s,names,signatures,bank,w);}
        return close_static_initializer_frame(s,bank,w);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(0);}
    if(phase==69){
        let lexer::State name=bank.route.start;
        if(s.kind==58 && word_is(source,ref name,b"text")){return take_slice_token(s,w,58,70);}
        bank.route.look=*s;
        w.phase=74;
        return .ok(0);
    }
    if(phase==70){return take_slice_token(s,w,58,71);}
    if(phase==71){
        if(!word_is(source,s,b"bytes")){return .err(errors::make(2,s.begin));}
        return take_slice_token(s,w,0,72);
    }
    if(phase==72){
        let usize row=w.row;
        if(row>=33){return .err(errors::make(4,s.begin));}
        bank.static_frames[row]=w.at+1;
        w.row=row+1;
        bank.static_conversions+=1;
        return take_slice_token(s,w,40,56);
    }
    if(phase==73){
        let usize site=w.target;
        w.target=static_builders::bytes(p,site,w.at)?;
        w.value=site;
        bank.static_kind=1;
        w.phase=77;
        return .ok(0);
    }
    if(phase==77){
        if(w.pending!=0){discard static_builders::close(p,w.value,w.at)?;}
        w.pending=1;
        w.phase=58;
        return .ok(0);
    }
    if(phase==56){
        if(static_initializer_depth(w,bank)>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
        w.at=s.begin;
        if(word_is(source,s,b"ref")){return take_slice_token(s,w,0,57);}
        w.phase=57;
        return .ok(0);
    }
    if(phase==57 || phase==76){
        if(phase==57 && s.kind==40){
            let usize row=w.row;
            if(row>=33){return .err(errors::make(4,s.begin));}
            bank.static_frames[row]=0;
            w.row=row+1;
            return take_slice_token(s,w,40,56);
        }
        if(reference_calls::result(signatures,bank.reference.call_target)){
            let usize target=bank.reference.call_target;
            let lexer::State open=bank.reference.call_open;
            return start_static_initializer_call(s,names,bank,w,open,target);
        }
        let usize depth=static_initializer_depth(w,bank);
        if(depth>32){return .err(errors::make(4,s.begin));}
        if(phase==57 && (s.kind==3 || s.kind==4)){
            let ref literal_collection::Index index=ref signatures.literals;
            let usize row=if(w.kind==15){literal_collection::find_metered(index,s.begin,s.end,deadline,fuel)?}
                else{literal_collection::find(index,s.begin,s.end)?};
            if(w.kind==15){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
            w.target=static_builders::open(p,index.literals[row],index.kinds[row],index.lengths[row],s.begin)?;
            bank.static_kind=index.kinds[row];
            w.pending=1;
        }else{
            if(w.kind==10 || w.kind==15 || bank.reference.text_conversion){
                if(phase==57 && word_is(source,s,b"ref")){
                    return take_slice_token(s,w,0,76);
                }
                if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
                bank.route=route_work::known_call(*s,*s,depth);
                return take_slice_token(s,w,0,69);
            }
            let usize local=bank.reference.local;
            if(s.kind!=2 || !static_source::binding(names,local)){return .err(errors::make(3,s.begin));}
            let usize value=names.registers[local];
            bank.static_kind=static_source::kind(value);
            w.target=static_source::site(value);
            w.pending=0;
        }
        return take_slice_token(s,w,0,58);
    }
    if(phase==58){
        if(s.kind==91){
            if(w.kind==10 || w.kind==15 || bank.static_conversions!=0){
                bank.reference=reference_inference::range_begin(*s);
                bank.reference.text_conversion=true;
                w.phase=75;
                return .ok(0);
            }
            return start_static_initializer_range(s,names,signatures,bank,w);
        }
        return close_static_initializer_frame(s,bank,w);
    }
    if(phase==59 && signatures.reference_returns){
        bank.slice.bytes=byte_results::publish_begin(w.target,w.begin);
        w.phase=61;
        return .ok(0);
    }
    let static_source::Header header=static_source::Header{.begin=w.begin,.end=w.end,.kind=w.tag};
    let static_source::View value=static_source::View{.site=w.target,.kind=bank.static_kind,.owned=w.pending!=0};
    let usize binding=static_source::bind(p,names,ref header,ref value)?;
    return semantic_work::resume(w,4,binding,false);
}

fn usize static_initializer_depth(ref semantic_work::State w,ref expression_work::Bank bank){
    // A group descends one semantic level. text::bytes descends two.
    return w.depth+w.row+bank.static_conversions;
}
fn Result<usize,errors::Error> start_static_initializer_call(ref mut lexer::State s,ref locals::Table names,
    ref mut expression_work::Bank bank,ref mut semantic_work::State w,lexer::State open,usize target){
    let usize depth=static_initializer_depth(w,bank);
    let usize at=w.at;
    *s=open;
    w.expression=expression_work::begin(depth,1,0);
    expression_work::captured_declaration(ref mut w.expression,bank,names,open,target,240,at,0,true);
    w.phase=60;
    return .ok(0);
}
fn Result<usize,errors::Error> close_static_initializer_frame(ref lexer::State s,
    ref mut expression_work::Bank bank,ref mut semantic_work::State w){
    if(w.row==0){
        if(w.kind==15){w.phase=80;return .ok(0);}
        if(w.kind==10){
            if(bank.static_kind!=1){return .err(errors::make(3,w.begin));}
            return take_slice_token(s,w,59,78);
        }
        return take_slice_token(s,w,59,59);
    }
    let usize row=w.row-1;
    let usize conversion=bank.static_frames[row];
    w.row=row;
    if(conversion==0){return take_slice_token(s,w,41,58);}
    let usize at=conversion-1;
    if(bank.static_kind!=2){return .err(errors::make(3,at));}
    w.at=at;
    bank.static_conversions-=1;
    return take_slice_token(s,w,41,73);
}
fn Result<usize,errors::Error> start_static_initializer_range(ref lexer::State s,ref locals::Table names,
    ref functions::Table signatures,ref mut expression_work::Bank bank,ref mut semantic_work::State w){
    if(bank.static_kind!=1){return .err(errors::make(3,s.begin));}
    let usize at=s.begin;
    bank.static_range=argument_work::begin(*s,4,12,0,names.function,at);
    bank.static_range.parent=w.target;
    bank.static_range_outer=names.count;
    if(w.pending!=0 && signatures.reference_returns){
        bank.slice.bytes=byte_results::publish_begin(w.target,at);
        w.phase=63;
    }else{w.phase=64;}
    return .ok(0);
}

// Like the synchronous range path, the endpoints see a temporary lexical
// suffix. The final binding gets its own owner publication after the semicolon.
fn Result<usize,errors::Error> advance_static_initializer_range(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 phase=w.phase;
    let usize at=bank.static_range.at;
    let usize outer=bank.static_range_outer;
    if(phase==63){
        if(byte_results::publish_advance(p,signatures,names,ref mut bank.slice.bytes,meter)?){w.phase=64;}
        return .ok(0);
    }
    if(phase==64){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
        if(w.pending!=0){discard locals::declare(names,at,at,192+w.target,false)?;}
        w.phase=65;
        return .ok(0);
    }
    if(phase==66){
        if(w.kind==15){discard metadata_budget::visit(fuel,deadline,0)?;}
        if(!expression_work::advance(source,s,p,names,signatures,bank,ref mut w.expression,meter)?){
            if(w.expression.waiting){
                discard complete_module_operand(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w.expression,deadline,fuel)?;
            }
            return .ok(0);
        }
        let usize value=expression_work::prepared(ref w.expression)?;
        discard argument_work::resume(ref mut bank.static_range,1,value)?;
        w.phase=65;
        return .ok(0);
    }
    if(phase==67){
        if(!byte_owners::advance(p,signatures,ref mut bank.slice.bytes.owner,meter)?){return .ok(0);}
        let usize keep=byte_owners::prepared(ref bank.slice.bytes.owner)?;
        bank.slice.bytes=byte_results::release_begin(outer,names.count,keep,at);
        w.phase=68;
        return .ok(0);
    }
    if(phase==68){
        let bool done=byte_results::release_advance(p,names,ref mut bank.slice.bytes,meter)?;
        if(bank.slice.bytes.request==1){
            let usize released=arrays::release_at(names,p,bank.slice.bytes.index,at)?;
            discard byte_results::resume(ref mut bank.slice.bytes,released)?;
        }
        if(done){names.count=outer;w.phase=58;}
        return .ok(0);
    }
    if(w.kind==15 && bank.static_range.waiting){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
    discard argument_work::advance(source,s,p,ref mut bank.static_range,meter)?;
    if(bank.static_range.request==1){
        let usize depth=static_initializer_depth(w,bank)+1;
        w.expression=expression_work::begin(depth,1,12);
        w.phase=66;
    }else if(bank.static_range.request==2){
        if(w.kind==15){discard metadata_budget::visit(fuel,deadline,at)?;}
        w.target=static_builders::range(p,w.target,bank.static_range.lo,bank.static_range.hi,at)?;
        w.phase=58;
        if(w.pending!=0){
            if(signatures.reference_returns){
                bank.slice.bytes.owner=byte_owners::begin(192+w.target,0,at);
                w.phase=67;
            }else{
                bank.slice.bytes=byte_results::release_begin(outer,names.count,0,at);
                w.phase=68;
            }
        }
        w.pending=1;
    }
    return .ok(0);
}

fn Result<usize,errors::Error> start_array_declaration(ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,usize groups,bool repeated,u8 result_type){
    if(result_type==0 || w.terminator!=59){return .err(errors::make(3,w.begin));}
    let usize at=w.begin;let usize depth=w.depth;let bool mutable=w.mutable;
    w.expression=expression_work::begin(depth,1,0);
    expression_work::array_declaration(ref mut w.expression,bank,at,depth,groups,repeated,mutable);
    w.phase=30;
    return .ok(0);
}
fn Result<usize,errors::Error> advance_aggregate_declaration(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(!expression_work::advance(source,s,p,names,signatures,bank,ref mut w.expression,meter)?){
        if(w.expression.waiting){
            discard complete_module_operand(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w.expression,deadline,fuel)?;
        }
        return .ok(0);
    }
    let usize register=expression_work::prepared(ref w.expression)?;
    if(w.phase==36){
        if(register!=144+bank.clone.source || s.begin!=w.target){return .err(errors::make(5,w.begin));}
        w.lexing=true;w.phase=35;
        return .ok(0);
    }
    let usize value=locals::declare(names,w.begin,w.end,register,w.mutable)?;
    return semantic_work::resume(w,4,value,false);
}

fn Result<usize,errors::Error> start_array_copy(ref ir::Program p,ref locals::Table names,
    ref mut semantic_work::State w,ref mut expression_work::Bank bank,u8 result_type){
    if(result_type==0 || w.terminator!=59){return .err(errors::make(3,w.begin));}
    let usize id=names.registers[bank.aggregate.local]-128;
    bank.clone=arrays::begin_copy(names.function,id,p.arrays.elements[id],p.arrays.lengths[id],w.mutable,w.begin);
    return start_clone_declaration(w,ref bank.aggregate,31);
}

fn Result<usize,errors::Error> check_record_declaration(ref ir::Program p,ref locals::Table names,
    usize record,u8 terminator,u8 result_type,usize at,ref usize[] record_widths){
    if(names.function>=p.function_count || result_type==0 || terminator!=59 || record>=p.records.layouts.count){
        return .err(errors::make(3,at));
    }
    // Body preparation already validated and installed this exact catalog.
    if(record>=record_widths.len){return .err(errors::make(5,at));}
    if(record_widths[record]>128){return .err(errors::make(4,at));}
    return .ok(record);
}

fn Result<usize,errors::Error> start_record_copy(ref ir::Program p,ref locals::Table names,
    ref mut semantic_work::State w,ref mut expression_work::Bank bank,usize record,u8 result_type,ref usize[] record_widths){
    let usize at=w.begin;
    discard check_record_declaration(p,names,record,w.terminator,result_type,at,record_widths)?;
    let usize id=names.registers[bank.aggregate.local]-144;
    if(bank.aggregate.path_depth==0){
        bank.clone=clone_work::begin(4,id,record,0,0,names.function,w.mutable,false,at,at);
        return start_clone_declaration(w,ref bank.aggregate,33);
    }
    bank.clone=clone_work::begin(7,id,record,bank.aggregate.ordinal,0,names.function,w.mutable,false,at,at);
    w.pending=0;
    return start_clone_declaration(w,ref bank.aggregate,35);
}

fn Result<usize,errors::Error> start_record_declaration(ref ir::Program p,ref locals::Table names,
    ref mut semantic_work::State w,ref mut expression_work::Bank bank,aggregate_work::Plan plan,u8 result_type,ref usize[] record_widths){
    let usize at=w.begin;
    discard check_record_declaration(p,names,plan.record,w.terminator,result_type,at,record_widths)?;
    w.token=lexer_work::begin(bank.aggregate.saved);
    w.lexing=true;
    w.row=plan.groups+1;
    w.pending=0;
    w.phase=34;
    return .ok(0);
}

fn Result<usize,errors::Error> advance_record_declaration(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,0)?;
    if(w.pending==0){
        let usize root=bank.aggregate.result.record;
        let usize depth=w.depth+w.row-1;
        *record=record_work::declaration(root,w.begin,depth);
        w.pending=1;
    }
    if(w.lexing){
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{*s=lexer_work::observed(ref w.token);return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(0);
    }
    if(!record.fields.done){
        return advance_record_fields(source,s,p,names,signatures,result_type,structure,flow,bank,ref mut w.expression,record,meter,deadline,fuel);
    }
    return finish_record_declaration(s,p,names,bank,w,ref record.fields,meter);
}

fn Result<usize,errors::Error> advance_record_fields(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut expression_work::State operand,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=record.fields.request;
    if(request==2){
        if(!expression_work::advance(source,s,p,names,signatures,bank,operand,meter)?){
            if(operand.waiting){
                discard complete_module_operand(source,s,p,names,signatures,result_type,structure+1,flow,bank,operand,deadline,fuel)?;
            }
            return .ok(0);
        }
        let usize value=expression_work::prepared(operand)?;
        return record_work::resume(ref mut record.fields,2,value);
    }
    if(request==3){
        return advance_record_child(source,s,p,names,signatures,result_type,structure,flow,bank,operand,record,meter,deadline,fuel);
    }
    discard record_work::advance_fields(source,s,p,signatures,record,meter)?;
    if(record.fields.request==2){
        let usize depth=record.fields.depth+2;let u8 tag=record.fields.tag;
        let expression_work::State started=expression_work::begin(depth,1,tag);
        *operand=started;
    }
    return .ok(0);
}

// Snapshot the selected leaves before the next field. A direct CALL owns its
// anonymous result through the separator, then drops it before siblings run.
fn Result<usize,errors::Error> advance_record_child(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut expression_work::State operand,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=record.fields.at;
    if(record.child_phase<=2){
        let usize id=record_work::advance_child_name(source,s,p,names,record,meter)?;
        if(id<16){
            let lexer::State next=lexer_work::prepared(ref record.member.scan)?;
            bank.clone.source=id;
            bank.aggregate=aggregate_work::child_projection(next,p.records.records[id] as usize,at,0);
        }else if(record.child_phase==7){bank.aggregate=aggregate_work::begin(*s,8);}
        else if(record.child_phase==9){
            let usize depth=record.fields.depth+1;
            if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
            bank.aggregate=aggregate_work::grouped_child(*s,depth);
        }
        return .ok(0);
    }
    if(record.child_phase==9){
        if(!bank.aggregate.done){
            discard aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?;
            return .ok(0);
        }
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        record.child_groups=plan.groups;
        if(plan.kind==2){
            let usize id=names.registers[bank.aggregate.local]-144;
            if(id>=p.records.count || p.record_functions[id] as usize!=names.function){return .err(errors::make(3,at));}
            let lexer::State next=bank.aggregate.look;
            bank.clone.source=id;
            bank.aggregate=aggregate_work::child_projection(next,p.records.records[id] as usize,at,plan.groups);
            record.child_phase=3;
        }else if(plan.kind==7){
            let usize depth=record.fields.depth+1;
            let expression_work::State started=expression_work::begin(depth+plan.groups,1,0);
            *operand=started;
            discard expression_work::start_record_field_literal(s,bank,operand,depth,at,34)?;
            record.child_phase=11;
        }else if(plan.kind==9 && bank.step_record_conditionals && !signatures.scalar_host_calls){
            record.child_phase=12;
        }else{record.child_phase=if(plan.kind==8){7}else{6};}
        return .ok(0);
    }
    if(record.child_phase==3){
        if(!bank.aggregate.done){
            discard aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?;
            return .ok(0);
        }
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
        let usize id=bank.clone.source;
        let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
        let lexer::State end=bank.aggregate.look;
        *s=end;
        bank.clone=record_work::start_child_copy(s,p,record,id,part)?;
        return .ok(0);
    }
    if(record.child_phase<=5){
        return record_work::advance_child_slots(source,s,p,signatures,record,ref mut bank.clone,meter);
    }
    if(record.child_phase==7){
        if(!bank.aggregate.done){
            discard aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?;
            return .ok(0);
        }
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
        discard start_record_child_call(s,p,names,signatures,bank,operand,ref record.fields)?;
        record.child_phase=8;
        return .ok(0);
    }
    if(record.child_phase==8){
        let usize child_structure=structure+if(record.child_groups==0){1}else{0};
        if(advance_body_operand(source,signatures,p,s,names,flow,operand,bank,meter,result_type,child_structure,deadline,fuel)?){
            let usize id=expression_work::prepared(operand)?-144;
            bank.clone.source=id;
            bank.aggregate=aggregate_work::child_projection(*s,p.records.records[id] as usize,at,record.child_groups);
            record.child_owned=true;
            record.child_phase=3;
        }
        return .ok(0);
    }
    if(record.child_phase==11){
        if(!operand.done){
            discard advance_body_operand(source,signatures,p,s,names,flow,operand,bank,meter,result_type,structure,deadline,fuel)?;
            return .ok(0);
        }
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
        let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
        let usize[16] input=bank.record.fields.slots;
        bank.clone=record_work::start_literal_copy(s,p,record,part,input)?;
        return .ok(0);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(0);}
    record.child_phase=0;
    return stage_record_declaration_child(source,s,p,names,signatures,result_type,structure,flow,ref mut record.fields,deadline,fuel);
}

fn Result<usize,errors::Error> start_record_child_call(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut expression_work::Bank bank,
    ref mut expression_work::State operand,ref record_work::State fields){
    let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
    if(plan.kind!=8){return .err(errors::make(3,s.begin));}
    let usize target=bank.aggregate.target;
    let usize at=fields.at;
    let usize nominal=signatures.return_records[target] as usize-1;
    let usize name_at=bank.aggregate.query.begin;
    let usize destination=record_results::destination(signatures,target,nominal,false,p,names.function,name_at)?;
    let lexer::State open=bank.aggregate.saved;
    *s=open;
    let usize depth=fields.depth+1+if(plan.groups==0){1}else{plan.groups};
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let expression_work::State started=expression_work::begin(depth,1,0);
    *operand=started;
    expression_work::captured_declaration(operand,bank,names,open,target,144+destination,at,0,true);
    return .ok(destination);
}

fn Result<usize,errors::Error> stage_record_declaration_child(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    u8 result_type,usize structure,ref mut loops::State flow,ref mut record_work::State fields,usize deadline,ref mut usize fuel){
    let usize at=fields.at;let usize depth=fields.depth;let usize row=fields.row;
    var usize[16] slots=fields.slots;
    var record_values::Initializer init=fields.initializer;
    var usize count=record_child_call(source,s,p,names,signatures,ref mut init,ref mut slots,row,at,result_type,depth,structure,flow,deadline,fuel)?;
    if(count==0){count=record_values::stage_child(source,s,p,names,ref mut init,ref mut slots,row,at,ref signatures.context)?;}
    fields.slots=slots;fields.initializer=init;
    return record_work::resume(fields,3,count);
}

fn Result<usize,errors::Error> finish_record_declaration(ref lexer::State s,ref mut ir::Program p,
    ref mut locals::Table names,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref record_work::State fields,ref mut metadata_budget::State meter){
    let usize at=w.begin;
    if(meter.last!=0){return .ok(0);}
    if(w.row!=0){
        let u8 expected=if(w.row==1){w.terminator}else{41};
        if(s.kind!=expected){return .err(errors::make(2,s.begin));}
        w.token=lexer_work::begin(*s);w.lexing=true;w.row-=1;
        return .ok(0);
    }
    if(w.pending==1){
        let usize root=fields.root;
        bank.clone=clone_work::begin(2,16,root,0,0,names.function,w.mutable,false,at,at);
        w.pending=2;
    }
    if(!bank.clone.done){
        let usize[16] input=fields.slots;var usize[1] unused=[0];
        discard clone_work::advance(p,ref input,ref mut unused,ref mut bank.clone,meter)?;
        if(bank.clone.request==1){
            let usize count=record_work::prepared(fields)?;
            discard clone_work::resume(ref mut bank.clone,count)?;
        }
        return .ok(0);
    }
    let usize id=clone_work::prepared(ref bank.clone)?;
    let usize value=locals::declare(names,at,w.end,144+id,w.mutable)?;
    return semantic_work::resume(w,4,value,false);
}

fn Result<usize,errors::Error> start_clone_declaration(ref mut semantic_work::State w,
    ref aggregate_work::State probe,u8 phase){
    // The completed probe consumed the initializer and all group closers.
    w.token=lexer_work::begin(probe.look);
    w.lexing=true;
    w.phase=phase;
    return .ok(0);
}

fn Result<usize,errors::Error> advance_clone_declaration(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    if(w.lexing){
        if(lexer_work::advance(source,ref mut w.token,meter)?){
            *s=lexer_work::prepared(ref w.token)?;
            w.lexing=false;
        }
        return .ok(0);
    }
    if(!bank.clone.done){
        discard clone_work::advance_clone(p,ref mut bank.clone,meter)?;
        return .ok(0);
    }
    let usize id=clone_work::prepared(ref bank.clone)?;
    let usize base=if(bank.clone.mode==5){128}else{144};
    let usize value=locals::declare(names,w.begin,w.end,base+id,w.mutable)?;
    return semantic_work::resume(w,4,value,false);
}

fn Result<usize,errors::Error> advance_record_projection(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program p,ref mut locals::Table names,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,0)?;
    if(bank.clone.request!=0){
        if(bank.clone.request==1 && w.pending==0){
            let usize nominal=bank.clone.record;
            record_work::begin_projection(record,nominal,w.begin);
            w.pending=1;
        }
        discard record_work::advance_projection(p,record,ref mut bank.clone,meter)?;
        return .ok(0);
    }
    return advance_clone_declaration(source,token,p,names,w,bank,meter);
}

fn Result<usize,errors::Error> start_array_call(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,usize groups,u8 result_type){
    let usize target=bank.aggregate.target;
    let u8 tag=signatures.return_types[target];
    if(result_type==0 || w.terminator!=59 || !types::scalar(tag)){return .err(errors::make(3,w.begin));}
    let usize name_at=bank.aggregate.query.begin;
    let usize at=if(groups==0){name_at}else{w.begin};
    let usize depth=w.depth+groups;
    let usize id=array_results::destination(signatures,target,tag,signatures.return_lengths[target],
        w.mutable,p,names.function,name_at)?;
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    return start_captured_declaration(s,names,w,bank,id,at,groups,false);
}

fn Result<usize,errors::Error> start_record_call(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,aggregate_work::Plan plan,u8 result_type,ref usize[] record_widths){
    let usize at=w.begin;
    discard check_record_declaration(p,names,plan.record,w.terminator,result_type,at,record_widths)?;
    let usize target=bank.aggregate.target;
    let bool projected=bank.aggregate.path_depth!=0;
    let usize root=signatures.return_records[target] as usize-1;
    let usize id=record_results::destination(signatures,target,root,w.mutable,p,names.function,bank.aggregate.call_name)?;
    if(projected){
        // Argument continuations can reuse the probe bank. Pin the verified
        // source offsets and copy range before starting the call.
        bank.clone=clone_work::begin(7,id,plan.record,bank.aggregate.ordinal,0,names.function,w.mutable,true,at,at);
        w.target=bank.aggregate.atom_end;
        w.token=lexer_work::begin(bank.aggregate.look);
        w.pending=0;
    }
    return start_captured_declaration(s,names,w,bank,144+id,at,plan.groups,projected);
}

// The return slot stays private through argument evaluation and capture cleanup.
fn Result<usize,errors::Error> start_captured_declaration(ref mut lexer::State s,ref locals::Table names,
    ref mut semantic_work::State w,ref mut expression_work::Bank bank,usize destination,usize at,usize groups,bool projected){
    let lexer::State open=bank.aggregate.saved;
    let usize target=bank.aggregate.target;
    let usize depth=w.depth+groups;
    *s=open;
    w.expression=expression_work::begin(depth,1,0);
    expression_work::captured_declaration(ref mut w.expression,bank,names,open,target,destination,at,groups,projected);
    w.phase=if(projected){36}else{32};
    return .ok(0);
}

// The synchronous adapter keeps special return protocols in one legacy child.
// The Engine module driver also stages aggregate and byte-view return cleanup.
fn Result<bool,errors::Error> return_staged(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize depth,usize expr_depth,ref mut loops::State flow,usize deadline,ref mut usize fuel){
    let u8 kind=return_work_kind(signatures,p,names.function,result_type);
    var scratch_vec::Vec<expression_work::Bank> scratch=expression_scratch(s.begin)?;let ref mut expression_work::Bank bank=scratch_vec::at_mut<expression_work::Bank>(ref mut scratch,0);
    return return_in_bank(source,s,p,names,signatures,result_type,depth,expr_depth,flow,kind,bank,deadline,fuel);
}
fn u8 return_work_kind(ref functions::Table signatures,ref ir::Program p,usize function,u8 result_type){
    return if(signatures.return_types[function]==13){3}
        else if(reference_calls::result(signatures,function) || signatures.return_slice_elements[function]!=0 ||
            p.record_results[function]!=0 || p.array_results[function]!=0 || !types::scalar(result_type)){0}else{2};
}
fn u8 module_return_work_kind(ref functions::Table signatures,ref ir::Program p,usize function,u8 result_type){
    if(reference_calls::result(signatures,function)){return 10;}
    if(p.array_results[function]!=0){return 11;}
    if(p.record_results[function]!=0){return 12;}
    return return_work_kind(signatures,p,function,result_type);
}
// Semantic state is needed after Bank initialization, not while Vec::push is
// constructing its large success/error payloads.
fn Result<bool,errors::Error> return_in_bank(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize depth,usize expr_depth,ref mut loops::State flow,u8 kind,ref mut expression_work::Bank bank,usize deadline,ref mut usize fuel){
    var semantic_work::State w=semantic_work::begin(*s,kind,result_type,59,expr_depth);
    var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){
        let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        discard advance_return_work(source,s,p,names,signatures,result_type,depth,flow,bank,ref mut w,ref mut meter,deadline,fuel)?;
    }let usize value=semantic_work::prepared(ref w)?;return .ok(w.stopped);
}

fn Result<bool,errors::Error> advance_return_work(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize depth,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,0)?;
    if(w.kind>=10){
        if(w.phase>=78 && !w.lexing){return advance_special_return_exit(p,names,w,meter);}
        if(w.kind==10){return advance_reference_return(source,s,p,names,signatures,depth,flow,bank,w,meter,deadline,fuel);}
        return advance_aggregate_return(source,s,p,names,signatures,result_type,depth,flow,bank,w,meter,deadline,fuel);
    }
    discard semantic_work::advance(source,s,p,names,signatures,bank,w,meter)?;
    if(w.request==1){
        discard complete_module_operand(source,s,p,names,signatures,result_type,depth,flow,bank,ref mut w.expression,deadline,fuel)?;
        if(!w.expression.waiting){discard semantic_work::continue_operand(w)?;}
    }else if(w.request==2){
        let usize expr_depth=w.depth;
        let bool stopped=control_return(source,s,p,names,signatures,result_type,depth,expr_depth,flow,deadline,fuel)?;
        discard semantic_work::resume(w,2,0,stopped)?;
    }
    return .ok(w.done);
}

fn Result<bool,errors::Error> advance_reference_return(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,usize depth,
    ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(w.phase!=0){
        discard advance_inferred_static(source,s,p,names,signatures,12,depth,flow,bank,w,meter,deadline,fuel)?;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    w.begin=s.begin;
    w.request=2;
    bank.reference=reference_inference::begin(*s);
    bank.static_conversions=0;
    discard take_slice_token(s,w,0,56)?;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_aggregate_return(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result_type,
    usize depth,ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(w.lexing){
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{*s=lexer_work::observed(ref w.token);return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(false);
    }
    if(w.phase==0){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        w.begin=s.begin;
        w.request=2;
        discard take_slice_token(s,w,0,77)?;
        return .ok(false);
    }
    if(w.phase==76 || w.phase==74 || w.phase==64){
        if(!expression_work::advance(source,s,p,names,signatures,bank,ref mut w.expression,meter)?){
            if(w.expression.waiting){
                discard complete_module_operand(source,s,p,names,signatures,result_type,depth,flow,bank,ref mut w.expression,deadline,fuel)?;
            }
            return .ok(false);
        }
        if(w.phase==64){
            w.target=16;
            w.end=bank.record.fields.root;
            w.value=0;
            w.tag=0;
            w.phase=67;
            return .ok(false);
        }
        let usize base=if(w.kind==11){128}else{144};
        w.target=expression_work::prepared(ref w.expression)?-base;
        w.phase=if(w.phase==74){73}else{78};
        return .ok(false);
    }
    if(w.phase==77 && s.kind==40){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize limit=signatures.semantic_depth;
        if(w.depth>limit){return .err(errors::make(4,w.begin));}
        if(w.row>=limit-w.depth){return .err(errors::make(4,s.begin));}
        if(w.row==0){w.start=*s;}
        w.row+=1;
        discard take_slice_token(s,w,40,77)?;
        return .ok(false);
    }
    if(w.kind==11 && w.phase==77 && s.kind==91){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize shape=p.array_results[names.function] as usize-1;
        let u8 element=p.arrays.elements[shape];
        let usize length=p.arrays.lengths[shape];
        let usize expr_depth=w.depth;
        let usize at=w.begin;
        let usize groups=w.row;
        w.expression=expression_work::begin(expr_depth,1,element);
        expression_work::array_return_literal(ref mut w.expression,bank,at,expr_depth,groups,element,length);
        w.phase=76;
        return .ok(false);
    }
    if(w.phase==73){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(w.kind==12){return advance_record_return_suffix(source,s,p,names,signatures,w,deadline,fuel);}
        if(w.row!=0){
            w.row-=1;
            discard take_slice_token(s,w,41,73)?;
        }else{
            // Bare CALL returns historically report a type error at a missing
            // semicolon; grouped returns use the punctuation diagnostic.
            if(w.pending==0 && s.kind!=59){return .err(errors::make(3,s.begin));}
            discard take_slice_token(s,w,59,78)?;
        }
        return .ok(false);
    }
    if(w.phase==75){
        if(!aggregate_work::advance(source,p,names,signatures,ref mut bank.aggregate,meter)?){return .ok(false);}
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        w.phase=if(plan.kind==8){72}else if(w.kind==12 && plan.kind==2){66}
            else if(w.kind==12 && plan.kind==7 && bank.step_conditionals){65}else{71};
        return .ok(false);
    }
    if(w.phase==65){
        if(!metadata_budget::admit(meter,4096,w.begin)?){return .ok(false);}
        let usize expr_depth=w.depth+w.row;
        if(expr_depth>signatures.semantic_depth){return .err(errors::make(4,w.begin));}
        let usize at=w.begin;
        w.expression=expression_work::begin(expr_depth,1,0);
        discard expression_work::start_record_return_literal(s,bank,ref mut w.expression,expr_depth,at)?;
        w.phase=64;
        return .ok(false);
    }
    if(w.phase==66){
        if(!metadata_budget::admit(meter,4096,w.begin)?){return .ok(false);}
        if(w.depth>signatures.semantic_depth){return .err(errors::make(4,w.begin));}
        let usize id=names.registers[bank.aggregate.local]-144;
        if(id>=p.records.count || p.record_functions[id] as usize!=names.function){
            return .err(errors::make(3,w.begin));
        }
        let lexer::State after_name=bank.aggregate.look;
        *s=after_name;
        w.target=id;
        w.pending=1;
        w.phase=73;
        return .ok(false);
    }
    if(w.phase==72){
        if(w.kind==12){return begin_record_return_call(s,p,names,signatures,w,bank,meter);}
        return begin_array_return_call(s,p,names,signatures,w,bank,meter);
    }
    if(w.phase==77 && (s.kind==2 || s.kind==5) && arm_syntax::operand_kind(source,s)==0){
        bank.aggregate=aggregate_work::begin(*s,if(w.kind==11){7}else{12});
        w.phase=75;
        return .ok(false);
    }
    // Legacy children still own array names, nested joins/constructors and invalid heads.
    if(w.row!=0){*s=w.start;}
    let usize at=w.begin;
    let usize expr_depth=w.depth;
    w.target=if(w.kind==11){array_return_value(source,s,p,names,signatures,result_type,depth,expr_depth,flow,at)?}
        else{record_return_value(source,s,p,names,signatures,result_type,depth,expr_depth,flow,at)?};
    w.phase=78;
    return .ok(false);
}

fn Result<bool,errors::Error> begin_record_return_call(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    let usize at=w.begin;
    let usize name_at=bank.aggregate.query.begin;
    if(!metadata_budget::admit(meter,4096,name_at)?){return .ok(false);}
    let usize depth=w.depth+w.row;
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let usize target=bank.aggregate.target;
    let usize nominal=signatures.return_records[target] as usize-1;
    let usize id=record_results::destination(signatures,target,nominal,false,p,names.function,name_at)?;
    let lexer::State open=bank.aggregate.saved;
    *s=open;
    w.expression=expression_work::begin(depth,1,0);
    expression_work::captured_declaration(ref mut w.expression,bank,names,open,target,144+id,at,0,true);
    w.phase=74;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_record_return_suffix(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut semantic_work::State w,usize deadline,ref mut usize fuel){
    let usize at=w.begin;
    let usize id=w.target;
    let usize expected=p.records.records[p.record_results[names.function] as usize-1] as usize;
    if(s.kind==46){
        // Project the completed owner without evaluating the CALL again.
        var record_expressions::Value value=finish_record_conditional(source,s,p,signatures,id,at,w.row,w.depth,deadline,fuel)?;
        value.owned=w.pending==0;
        w.target=finish_record_return(source,s,p,names.function,expected,ref value,at)?;
        w.phase=78;
    }else if(w.row!=0){
        w.row-=1;
        discard take_slice_token(s,w,41,73)?;
    }else{
        if(p.records.records[id] as usize!=expected){return .err(errors::make(3,at));}
        discard take_slice_token(s,w,59,78)?;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> begin_array_return_call(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut semantic_work::State w,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    let usize at=w.begin;
    let usize name_at=bank.aggregate.query.begin;
    if(!metadata_budget::admit(meter,4096,name_at)?){return .ok(false);}
    let usize target=bank.aggregate.target;
    let usize shape=p.array_results[names.function] as usize-1;
    let u8 element=p.arrays.elements[shape];
    let usize length=p.arrays.lengths[shape];
    let bool grouped=w.row!=0;
    if(grouped && (signatures.return_lengths[target]!=length || signatures.return_types[target]!=element)){
        return .err(errors::make(3,at));
    }
    let usize id=array_results::destination(signatures,target,element,length,false,p,names.function,name_at)?;
    let usize call_depth=w.depth+w.row;
    if(call_depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let lexer::State open=bank.aggregate.saved;
    *s=open;
    w.pending=w.row;
    w.expression=expression_work::begin(call_depth,1,0);
    expression_work::captured_declaration(ref mut w.expression,bank,names,open,target,id,at,0,true);
    w.phase=74;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_special_return_exit(ref mut ir::Program p,
    ref locals::Table names,ref mut semantic_work::State w,ref mut metadata_budget::State meter){
    let usize at=w.begin;
    let usize id=w.target;
    let u8 kind=w.kind;
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    if(w.phase==78){
        if(kind==11){discard array_results::check_return(p,names,id,at)?;}
        if(kind==12){discard record_results::check_return(p,names,id,at)?;}
        if(names.pending_places>65535){return .err(errors::make(3,at));}
        w.pending=names.pending_places;
        w.row=if(w.pending==0){names.count}else{16};
        w.phase=if(w.pending==0){80}else{79};
        return .ok(false);
    }
    if(w.phase==79){
        let usize one=1;
        var usize row=w.row;
        while(row>0){
            row-=1;
            if((w.pending&(one<<row))!=0){
                discard ir::place_end(p,row,at)?;
                w.row=row;
                return .ok(false);
            }
        }
        w.row=names.count;
        w.phase=80;
        return .ok(false);
    }
    if(w.phase==80 && w.row!=0){
        let usize row=w.row-1;
        let usize selected=if(kind==11){128+id}else if(kind==12){144+id}else{192+id};
        if(names.registers[row]!=selected){discard arrays::release_at(names,p,row,at)?;}
        w.row=row;
        return .ok(false);
    }
    if(kind==11){discard ir::array_return(p,id,at)?;}
    else if(kind==12){discard ir::record_return(p,id,at)?;}
    else{discard ir::raw(p,79,0,id,0,at)?;}
    discard semantic_work::resume(w,2,0,true)?;
    return .ok(true);
}

// Complete one explicit semantic child outside the control-stage allowance.
// Common Pratt/declaration/scalar-return adapters drain their own kernels.
// Remaining semantic children stay explicit and outside the stage allowance.
// All candidates still need independent admission.
pub fn Result<usize,errors::Error> complete_body_child(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,usize expr_depth,ref mut loops::State flow,ref mut body_work::State w){
    var usize fuel=metadata_budget::unlimited();
    return complete_body_child_metered(source,s,p,names,signatures,result_type,expr_depth,flow,w,0,ref mut fuel);
}
fn Result<usize,errors::Error> complete_body_child_metered(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result_type,usize expr_depth,
    ref mut loops::State flow,ref mut body_work::State w,usize deadline,ref mut usize fuel){
    let u8 request=w.request;
    if(w.done || w.lexing || request==0){return .err(errors::make(5,s.begin));}
    let body_work::Frame f=body_work::current(w);var usize value=0;var bool stopped=false;
    if(request==1){value=statement_staged(source,s,p,names,signatures,59,result_type,expr_depth,f.depth,flow,deadline,fuel)?;}
    else if(request==2){stopped=return_staged(source,s,p,names,signatures,result_type,f.depth,expr_depth,flow,deadline,fuel)?;}
    else if(request==4 || request==5 || request==7 || request==10){
        value=expression_metered(source,s,p,names,signatures,1,expr_depth,if(request==10){0}else{2},
            if(request==7){0}else{result_type},f.depth,flow,deadline,fuel)?;
    }else if(request==6){value=statement_staged(source,s,p,names,signatures,59,0,expr_depth,f.depth,flow,deadline,fuel)?;}
    else if(request==8){value=checked_post(source,s,p,names,signatures,expr_depth,f.depth,flow,deadline,fuel)?;}
    else if(request==9){
        discard metadata_budget::visit(fuel,deadline,f.c)?;
        var lexer::State post=source_context::state(source,ref signatures.context,f.c)?;
        let usize first=lexer::next(source,ref mut post)?;
        value=statement(source,ref mut post,p,names,signatures,41,0,expr_depth,f.depth,flow,deadline,fuel)?;
    }else{return .err(errors::make(5,s.begin));}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return body_work::resume(w,request,value,stopped);
}
fn Result<bool,errors::Error> walk_body(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,ref mut loops::State flow){
    var body_work::State w=body_work::begin(0,false);var metadata_budget::State meter=metadata_budget::empty();
    while(!w.done){let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
        let bool done=body_work::advance_limited(source,s,p,names,flow,ref mut w,ref mut meter,signatures.semantic_depth)?;
        if(w.request!=0){let usize completed=complete_body_child(source,s,p,names,signatures,result_type,0,flow,ref mut w)?;}
    }return body_work::prepared(ref w);
}
fn Result<bool,errors::Error> walk_body_until(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,
    u8 result_type,ref mut loops::State flow,usize deadline){
    var body_work::State w=body_work::begin(0,false);var metadata_budget::State meter=metadata_budget::empty();
    var usize fuel=metadata_budget::unlimited();
    while(true){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if(w.done){return body_work::prepared(ref w);}
        if(w.request==0){
            let usize allowance=metadata_budget::reset(ref mut meter,s.begin)?;
            let bool advanced=body_work::advance_limited(source,s,p,names,flow,ref mut w,ref mut meter,signatures.semantic_depth)?;
        }else{
            let usize completed=complete_body_child_metered(source,s,p,names,signatures,result_type,0,flow,ref mut w,deadline,ref mut fuel)?;
        }
    }
    return .err(errors::make(5,0));
}
// Private raw body oracle for exact IR/error comparisons, with caller-prepared
// signatures/catalogs. Both routes produce candidates, never executable authority.
pub fn Result<usize, errors::Error> lower_body(ref u8[] source, ref functions::Table signatures, usize f, ref mut ir::Program p,bool staged) {
    var usize fuel=metadata_budget::unlimited();
    return lower_body_metered(source,signatures,f,p,staged,0,ref mut fuel);
}
fn Result<usize,errors::Error> lower_body_metered(ref u8[] source,ref functions::Table signatures,
    usize f,ref mut ir::Program p,bool staged,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard metadata_budget::prepay(fuel,signatures.bodies[f])?;
    var locals::Table table = locals::empty();
    let usize bound=bind_body(signatures,f,p,ref mut table)?;
    var lexer::State s=source_context::state(source,ref signatures.context,signatures.bodies[f])?;
    let usize first = lexer::next(source, ref mut s)?;
    var loops::State loop_state=loops::empty();
    let u8 result_context=if(reference_calls::result(signatures,f)){12}else{record_results::context(p,f)};
    var bool terminal = false;
    if(staged && source.len<=4096){terminal=walk_body(source,ref mut s,p,ref mut table,signatures,result_context,ref mut loop_state)?;}
    else{while (s.kind != 125) {
        if (terminal || s.kind == 0) { return .err(errors::make(2, s.begin)); }
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard metadata_budget::prepay(fuel,s.begin)?;
        terminal = control(source,ref mut s,p,ref mut table,signatures,result_context,0,0,ref mut loop_state,deadline,fuel)?;
    }
    }
    return finish_body(signatures,f,p,ref table,ref s,terminal);
}

fn Result<usize,errors::Error> lower_body_until(ref u8[] source, ref functions::Table signatures, usize f, ref mut ir::Program p,usize deadline) {
    var locals::Table table = locals::empty();
    let usize bound=bind_body(signatures,f,p,ref mut table)?;
    var lexer::State s=source_context::state(source,ref signatures.context,signatures.bodies[f])?;
    let usize first = lexer::next(source, ref mut s)?;
    var loops::State loop_state=loops::empty();
    let u8 result_context=if(reference_calls::result(signatures,f)){12}else{record_results::context(p,f)};
    let bool terminal=walk_body_until(source,ref mut s,p,ref mut table,signatures,result_context,ref mut loop_state,deadline)?;
    return finish_body(signatures,f,p,ref table,ref s,terminal);
}

fn Result<usize,errors::Error> begin_body_bindings(ref functions::Table signatures,usize f,
    ref mut ir::Program p,ref mut locals::Table table){
    table.function=f;
    let usize arity=signatures.arities[f];
    if(p.registers+arity>128){return .err(errors::make(4,signatures.begins[f]));}
    let usize start=p.count;
    let usize registers_start=p.registers;
    p.starts[f]=start;
    p.register_starts[f]=registers_start;
    p.arities[f]=arity;
    return .ok(arity);
}
fn Result<usize,errors::Error> bind_body_parameter(ref functions::Table signatures,usize at,
    ref mut ir::Program p,ref mut locals::Table table){
    if(reference_calls::parameter(signatures,at)){return reference_calls::bind(signatures,at,p,table);}
    if(signatures.param_slices[at]){return slice_calls::bind(signatures,at,p,table);}
    if(signatures.param_records[at]!=0){return record_calls::bind(signatures,at,p,table);}
    return array_calls::bind(signatures,at,p,table);
}
fn Result<usize,errors::Error> bind_body(ref functions::Table signatures,usize f,
    ref mut ir::Program p,ref mut locals::Table table){
    let usize arity=begin_body_bindings(signatures,f,p,table)?;
    var usize i=0;
    while(i<arity){
        discard bind_body_parameter(signatures,f*8+i,p,table)?;
        i+=1;
    }
    return .ok(f);
}
fn Result<usize,errors::Error> finish_body(ref functions::Table signatures,usize f,ref mut ir::Program p,
    ref locals::Table table,ref lexer::State s,bool stopped){
    if(!stopped && signatures.return_types[f]==13){
        let usize dropped=arrays::release_visible(table,p,s.begin)?;
    }
    return seal_body(signatures,f,p,s,stopped);
}
fn Result<usize,errors::Error> seal_body(ref functions::Table signatures,usize f,ref mut ir::Program p,
    ref lexer::State s,bool stopped){
    if(!stopped){
        if(signatures.return_types[f]!=13){return .err(errors::make(2,s.begin));}
        let usize returned=ir::raw(p,82,0,0,0,s.begin)?;
    }
    if (s.kind != 125 || s.begin != signatures.body_ends[f]) { return .err(errors::make(2, s.begin)); }
    let usize end = p.count;
    let usize registers_end = p.registers;
    p.ends[f] = end;
    p.register_ends[f] = registers_end;
    return .ok(f);
}

fn Result<usize,errors::Error> body(ref u8[] source,ref functions::Table signatures,usize f,ref mut ir::Program p){
    return lower_body(source,signatures,f,p,!signatures.scalar_host_calls);
}

// Release source-name/catalog scratch before recursive expression lowering.
pub fn Result<usize, errors::Error> prepare_aggregates(ref u8[] source, ref mut functions::Table signatures, ref mut ir::Program p) {
    return prepare_aggregates_from(source,signatures,p,0,0);
}
fn Result<usize,errors::Error> prepare_aggregates_from(ref u8[] source,ref mut functions::Table signatures,
    ref mut ir::Program p,usize start,usize deadline){
    let usize parameters = array_calls::prepare(signatures, p)?;
    let usize results = array_results::prepare(signatures, p)?;
    let structs::Table records = if(start!=0){struct_scan::scan_single_from(source,start)?}
        else if(signatures.context.modules==0){structs::scan(source)?}
        else{struct_scan::scan_scoped_until(source,ref signatures.context,deadline,signatures.semantic_depth)?};
    return finish_aggregates(source,signatures,p,ref records);
}
fn Result<usize,errors::Error> finish_aggregates(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program p,ref structs::Table records){
    var usize f = 0;
    while (f < signatures.count) {
        discard check_record_name(source,signatures,records,f)?;
        f += 1;
    }
    p.records.layouts = records.layouts;
    let usize record_parameters = record_calls::prepare(signatures,p)?;
    let usize record_returns = record_results::prepare(signatures,p)?;
    return .ok(records.layouts.count);
}

fn Result<usize,errors::Error> check_record_name(ref u8[] source,ref functions::Table signatures,ref structs::Table records,usize f){
    if(structs::find(source,records,signatures.begins[f],signatures.ends[f])!=32){
        return .err(errors::make(3,signatures.begins[f]));
    }
    return .ok(f);
}

// Signature selection temporaries are gone before recursive body lowering.
fn Result<functions::Table,errors::Error> lowering_signatures(ref u8[] source,bool returns){
    if(returns){return functions::scan_reference_returns(source);}
    return functions::scan(source);
}

// Scratch belongs to the wrapper and never escapes on failure. Avoid a large
// Result<Program> value throughout nested source lowering in native debug code.
fn Result<usize, errors::Error> lower_into(ref u8[] source,bool origin_analysis,bool references,bool returns,bool scalar_host_calls,ref literal_collection::Index literals,ref mut ir::Program p) {
    if (source.len > 4096) { return .err(errors::make(4, 4096)); }
    let ref str valid = switch (text::validate_utf8(source)) {
        case .ok(value): { value } case .err(_): { return .err(errors::make(1, 0)); }
    };
    var functions::Table signatures = lowering_signatures(source,returns)?;
    if(scalar_host_calls && signatures.count!=1){return .err(errors::make(3,0));}
    signatures.scalar_host_calls=scalar_host_calls;
    var usize active=16;
    return lower_prepared(source,origin_analysis,references,returns,literals,ref mut signatures,p,ref mut active,0);
}
fn Result<usize,errors::Error> lower_prepared(ref u8[] source,bool origin_analysis,bool references,bool returns,
    ref literal_collection::Index literals,ref mut functions::Table signatures,ref mut ir::Program p,ref mut usize active,usize start){
    let usize ready=prepare_lowering(source,origin_analysis,references,returns,literals,signatures,p,start,0)?;
    var usize f=0;
    while(f<signatures.count){
        let usize scoped=locate_body(source,signatures,f,active)?;
        let usize emitted=body(source,signatures,f,p)?;
        f+=1;
    }
    return finish_lowering(p,signatures,returns,active);
}
fn Result<usize,errors::Error> lower_prepared_until(ref u8[] source,bool references,ref literal_collection::Index literals,
    ref mut functions::Table signatures,ref mut ir::Program p,ref mut usize active,usize deadline){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let usize ready=prepare_lowering(source,false,references,references,literals,signatures,p,0,deadline)?;
    var usize f=0;
    while(f<signatures.count){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        let usize scoped=locate_body(source,signatures,f,active)?;
        let usize emitted=lower_body_until(source,signatures,f,p,deadline)?;
        f+=1;
    }
    return finish_lowering(p,signatures,references,active);
}

fn Result<usize,errors::Error> prepare_lowering(ref u8[] source,bool origin_analysis,bool references,bool returns,
    ref literal_collection::Index literals,ref mut functions::Table signatures,ref mut ir::Program p,usize start,usize deadline){
    signatures.literals=*literals;signatures.reference_calls=references;
    discard validate_return_declarations(signatures,origin_analysis,returns)?;
    if(origin_analysis || returns){let usize inferred=source_origins::infer_until(source,signatures,deadline)?;}
    return prepare_lowering_tables(source,origin_analysis,returns,signatures,p,start,deadline);
}
fn Result<usize,errors::Error> validate_return_declarations(ref functions::Table signatures,bool origin_analysis,bool returns){
    // Signature candidates do not prove a returned borrow's origin or lifetime.
    // Ordinary/public lowering rejects these declarations, even unreachable
    // ones. Private output carries explicit recipes into a separate complete
    // normalized CFG and original borrowed-result proof before publication.
    var usize declaration = 0;
    while (declaration < signatures.count) {
        if (!origin_analysis && !(signatures.output && returns) && signatures.return_slice_elements[declaration] != 0 && !reference_calls::result(signatures,declaration)) {
            return .err(errors::make(3, signatures.begins[declaration]));
        }
        declaration += 1;
    }
    return .ok(declaration);
}
fn Result<usize,errors::Error> prepare_lowering_tables(ref u8[] source,bool origin_analysis,bool returns,
    ref mut functions::Table signatures,ref mut ir::Program p,usize start,usize deadline){
    seed_lowering_types(signatures,p,origin_analysis,returns);
    return prepare_aggregates_from(source,signatures,p,start,deadline);
}
fn void seed_lowering_types(ref functions::Table signatures,ref mut ir::Program p,bool origin_analysis,bool returns){
    var usize declaration=0;
    p.function_count = signatures.count;
    p.entry = signatures.entry;
    p.return_types = signatures.return_types;
    if(origin_analysis){
        declaration=0;
        while(declaration<signatures.count){
            if(signatures.return_slice_elements[declaration]!=0){p.return_types[declaration]=12;}
            declaration+=1;
        }
    }
    if(signatures.output && returns){
        declaration=0;while(declaration<signatures.count){
            if(signatures.return_slice_elements[declaration]!=0 && !reference_calls::result(signatures,declaration)){p.return_types[declaration]=12;}
            declaration+=1;
        }
    }
}
fn Result<usize,errors::Error> locate_body(ref u8[] source,ref functions::Table signatures,usize f,ref mut usize active){
    if(signatures.context.modules!=0){
        *active=switch(source_context::location(source,ref signatures.context,signatures.begins[f])){
            case .ok(v):{v.source}case .err(_):{return .err(errors::make(5,signatures.begins[f]));}
        };
    }
    return .ok(*active);
}
fn Result<usize,errors::Error> finish_lowering(ref mut ir::Program p,ref functions::Table signatures,bool returns,ref mut usize active){
    *active=16;
    if(signatures.output && returns){let usize prepared=output_returns::lower(p,signatures)?;}
    return check_lowered_entry_calls(p);
}
fn Result<usize,errors::Error> check_lowered_entry_calls(ref ir::Program p){
    // Preserve the current source/IR restriction on entry calls in array programs.
    if (p.arrays.count != 0 || p.records.count != 0) {
        return check_entry_call_range(p,0,p.count);
    }
    return .ok(p.count);
}
fn Result<usize,errors::Error> check_entry_call_range(ref ir::Program p,usize first,usize end){
    var usize pc=first;
    while(pc<end){
        if(p.code[pc*8]==9 && p.code[pc*8+2] as usize==p.entry){
            return .err(errors::make(3,p.offsets[pc]));
        }
        pc+=1;
    }
    return .ok(end);
}

pub fn Result<ir::Program,errors::Error> compile(ref u8[] source){
    var ir::Program p=ir::empty();
    let literal_collection::Index literals=literal_collection::empty();
    let usize lowered=lower_into(source,false,false,false,false,ref literals,ref mut p)?;
    return .ok(p);
}
pub fn Result<ir::Program,errors::Error> compile_eval_i32(ref u8[] source){
    return compile_scalar_eval(source,1);
}
pub fn Result<ir::Program,errors::Error> compile_eval_i64(ref u8[] source){
    return compile_scalar_eval(source,9);
}
fn Result<ir::Program,errors::Error> compile_scalar_eval(ref u8[] source,u8 tag){
    var ir::Program p=ir::empty();
    var usize fuel=metadata_budget::unlimited();
    discard lower_eval_scalar(source,ref mut p,tag,0,ref mut fuel)?;
    return .ok(p);
}
pub fn Result<usize,errors::Error> lower_eval_i32(ref u8[] source,ref mut ir::Program p,usize deadline,ref mut usize fuel){
    return lower_eval_scalar(source,p,1,deadline,fuel);
}

pub fn Result<usize,errors::Error> lower_eval_scalar(ref u8[] source,ref mut ir::Program p,u8 tag,usize deadline,ref mut usize fuel){
    var u8[1] unused=[0;1];
    return lower_integer_entry(source,p,tag,ref mut unused,deadline,fuel);
}

// Record layout has eight slots (type, name length, 32 name bytes).
// The last byte is private transport metadata for the verified entry frame.
pub fn Result<usize,errors::Error> lower_integer_entry(ref u8[] source,ref mut ir::Program p,u8 tag,
    ref mut u8[] layout,usize deadline,ref mut usize fuel){
    let bool fields=layout.len==273;
    if(!fields && tag==9){discard scalar_profile::admit_eval_i64(source)?;}
    if(source.len>4096){return .err(errors::make(4,4096));}
    let ref str valid=switch(text::validate_utf8(source)){case .ok(v):{v}case .err(_):{return .err(errors::make(1,0));}};
    var functions::Table signatures=signature_scan::scan_integer_entry(source,tag,fields,deadline,fuel)?;
    if(fields){
        let usize f=signatures.entry;
        var usize i=0;
        while(i<signatures.arities[f]){
            let usize slot=f*8+i;
            let usize start=signatures.param_begins[slot];
            let usize n=signatures.param_ends[slot]-start;
            if(n==0 || n>32){return .err(errors::make(3,start));}
            layout[i*34]=if(signatures.param_types[slot]==1){1}else{2};
            layout[i*34+1]=ir::byte(n,start)?;
            var usize j=0;
            while(j<n){layout[i*34+2+j]=source[start+j];j+=1;}
            i+=1;
        }
    }
    let literal_collection::Index literals=literal_collection::empty();
    var usize active=16;
    discard prepare_lowering(source,false,false,false,ref literals,ref mut signatures,p,0,deadline)?;
    var usize f=0;
    while(f<signatures.count){
        discard locate_body(source,ref mut signatures,f,ref mut active)?;
        discard lower_body_metered(source,ref signatures,f,p,deadline==0,deadline,fuel)?;
        f+=1;
    }
    discard finish_lowering(p,ref signatures,false,ref mut active)?;
    if(p.arrays.count!=0 || p.records.count!=0){return .err(errors::make(3,signatures.begins[signatures.entry]));}
    if(fields){layout[272]=ir::byte(p.register_starts[p.entry],0)?;}
    return .ok(p.count);
}

pub struct EvalBody {
    functions::Table signatures; locals::Table table; lexer::State cursor;
    usize function; bool terminal; bool needs_bind;
    u8 branch_stage; usize branch; usize branch_at;
}

// The staged profile admits one scalar function and flat expressions before
// entering here. Keep the existing signature, binding and statement lowering.
pub fn Result<EvalBody,errors::Error> begin_eval_body(ref u8[] source,ref mut ir::Program p,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let ref str valid=switch(text::validate_utf8(source)){case .ok(v):{v}case .err(_):{return .err(errors::make(1,0));}};
    var functions::Table signatures=signature_scan::scan_eval_metered(source,deadline,fuel)?;
    if(signatures.count!=1){return .err(errors::make(5,0));}
    let literal_collection::Index literals=literal_collection::empty();
    discard prepare_lowering(source,false,false,false,ref literals,ref mut signatures,p,0,deadline)?;
    var EvalBody body=new_eval_body(signatures);
    discard bind_eval_body(source,p,ref mut body,fuel)?;
    return .ok(body);
}

pub fn Result<EvalBody,errors::Error> begin_indexed_eval_body(ref module_index::Index index,usize selected,
    ref mut ir::Program p,usize deadline,ref mut usize fuel){
    return begin_indexed_scalar_body(index,selected,p,deadline,fuel,1);
}

pub fn Result<EvalBody,errors::Error> begin_indexed_scalar_body(ref module_index::Index index,usize selected,
    ref mut ir::Program p,usize deadline,ref mut usize fuel,u8 tag){
    var module_source::State work=module_source::begin(false);
    switch(module_source::finish_metered(index,ref mut work,deadline,fuel)){
        case .ok(_):{}case .err(e):{return .err(e.code);}
    };
    let ref u8[] source=collecting::source(index);
    let functions::Table signatures=signature_scan::scan_indexed_metered(source,ref work.context.result.context,
        index,selected,false,false,deadline,fuel)?;
    return finish_indexed_eval_body(signatures,p,tag);
}

fn Result<EvalBody,errors::Error> finish_indexed_eval_body(functions::Table signatures,ref mut ir::Program p,u8 tag){
    discard seed_indexed_eval_header(ref signatures,p,tag)?;
    return .ok(new_eval_body(signatures));
}

pub fn Result<usize,errors::Error> finish_indexed_eval_body_into(ref functions::Table signatures,ref mut ir::Program p,
    ref mut EvalBody body,u8 tag){
    discard seed_indexed_eval_header(signatures,p,tag)?;
    // Copy the immutable table directly from validated scan storage to the
    // live body. The rest of the cursor is initialized in place.
    body.signatures=*signatures;
    body.table=locals::empty();
    body.cursor=lexer::empty();
    body.function=0;
    body.terminal=false;
    body.needs_bind=true;
    body.branch_stage=0;
    body.branch=0;
    body.branch_at=0;
    return .ok(0);
}

fn Result<usize,errors::Error> seed_indexed_eval_header(ref functions::Table signatures,ref mut ir::Program p,u8 tag){
    var usize f=0;
    while(f<signatures.count){
        let usize parameter=f*8;
        if(signatures.arities[f]!=1 || signatures.param_types[parameter]!=tag || signatures.param_lengths[parameter]!=0 ||
           signatures.param_records[parameter]!=0 || signatures.param_slices[parameter] ||
           signatures.return_types[f]!=tag || signatures.return_lengths[f]!=0 || signatures.return_records[f]!=0 ||
           signatures.return_slice_elements[f]!=0){return .err(errors::make(3,signatures.begins[f]));}
        f+=1;
    }
    // Eligibility excluded aggregate declarations and values. Seed only the
    // scalar IR header, avoiding the general record/aggregate scratch frame.
    seed_lowering_types(signatures,p,false,false);
    return .ok(0);
}

fn EvalBody new_eval_body(functions::Table signatures){
    return EvalBody{.signatures=signatures,.table=locals::empty(),.cursor=lexer::empty(),.function=0,
        .terminal=false,.needs_bind=true,.branch_stage=0,.branch=0,.branch_at=0};
}

fn Result<usize,errors::Error> bind_eval_body(ref u8[] source,ref mut ir::Program p,ref mut EvalBody body,ref mut usize fuel){
    let usize f=body.function;
    let ref functions::Table signatures=ref body.signatures;
    discard metadata_budget::prepay(fuel,signatures.bodies[f])?;
    var locals::Table table=locals::empty();
    discard bind_body(signatures,f,p,ref mut table)?;
    var lexer::State cursor=source_context::state(source,ref signatures.context,signatures.bodies[f])?;
    discard lexer::next(source,ref mut cursor)?;
    body.table=table;body.cursor=cursor;body.terminal=false;body.needs_bind=false;
    return .ok(0);
}

// The admitted helper profile has only a flat condition and one return
// in each arm. Reuse normal control lowering, yielding between those parts.
fn Result<bool,errors::Error> advance_eval_if(ref u8[] source,ref mut ir::Program p,ref mut EvalBody body,
    u8 result,usize deadline,ref mut usize fuel){
    var loops::State flow=loops::empty();
    var lexer::State cursor=body.cursor;
    var locals::Table table=body.table;
    if(body.branch_stage==0){
        let usize at=body.cursor.begin;
        discard metadata_budget::prepay(fuel,at)?;
        let usize branch=conditional_branch(source,ref mut cursor,p,ref mut table,ref body.signatures,
            result,0,0,ref mut flow)?;
        body.cursor=cursor;body.table=table;
        body.branch=branch;body.branch_at=at;body.branch_stage=1;
        return .ok(false);
    }
    let bool terminal=block(source,ref mut cursor,p,ref mut table,ref body.signatures,
        result,1,0,ref mut flow,deadline,fuel)?;
    if(!terminal){return .err(errors::make(3,body.branch_at));}
    if(body.branch_stage==1){
        let usize next=p.count;
        discard ir::patch(p,body.branch,next,body.branch_at)?;
        discard lexer::next(source,ref mut cursor)?;
        body.branch_stage=2;
    }else{body.branch_stage=0;body.terminal=true;}
    body.cursor=cursor;body.table=table;
    return .ok(false);
}

pub fn Result<bool,errors::Error> advance_eval_body(ref u8[] source,ref mut ir::Program p,
    ref mut EvalBody body,usize deadline,ref mut usize fuel,bool split_if){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(body.needs_bind){discard bind_eval_body(source,p,body,fuel)?;return .ok(false);}
    let usize f=body.function;
    if(split_if && (body.branch_stage!=0 || word_is(source,ref body.cursor,b"if"))){
        let u8 result=record_results::context(p,f);
        return advance_eval_if(source,p,body,result,deadline,fuel);
    }
    var locals::Table table=body.table;
    var lexer::State cursor=body.cursor;
    let bool terminal=body.terminal;
    if(cursor.kind==125){
        discard finish_body(ref body.signatures,f,p,ref mut table,ref cursor,terminal)?;
        if(f+1<body.signatures.count){body.function=f+1;body.needs_bind=true;return .ok(false);}
        var usize active=16;
        discard finish_lowering(p,ref body.signatures,false,ref mut active)?;
        return .ok(true);
    }
    if(terminal || cursor.kind==0){return .err(errors::make(2,cursor.begin));}
    discard metadata_budget::prepay(fuel,cursor.begin)?;
    var loops::State flow=loops::empty();
    let u8 result=record_results::context(p,f);
    let bool done=control(source,ref mut cursor,p,ref mut table,ref body.signatures,
        result,0,0,ref mut flow,deadline,fuel)?;
    body.table=table;body.cursor=cursor;body.terminal=done;
    return .ok(false);
}
// Private candidate only. The Engine still verifies and binds the catalog digest
// and Policy through the existing host Program admission.
pub fn Result<usize,errors::Error> lower_scalar_host(ref u8[] source,ref host_catalog::Catalog imports,ref mut ir::Program code){
    return lower_scalar_host_with_limit(source,imports,code,1024);
}
pub fn Result<usize,errors::Error> lower_scalar_host_with_limit(ref u8[] source,ref host_catalog::Catalog imports,
    ref mut ir::Program code,usize token_limit){
    return lower_scalar_host_until(source,imports,code,token_limit,0);
}
pub fn Result<usize,errors::Error> lower_scalar_host_until(ref u8[] source,ref host_catalog::Catalog imports,
    ref mut ir::Program code,usize token_limit,usize deadline){
    if(source.len>4096){return .err(errors::make(4,4096));}
    let ref str valid=switch(text::validate_utf8(source)){case .ok(v):{v}case .err(_):{return .err(errors::make(1,0));}};
    let usize start=host_source::prepare(source,code,imports,token_limit)?;
    var functions::Table signatures=signature_scan::scan_host_from(source,start)?;
    let literal_collection::Index literals=literal_collection::empty();
    var usize active=16;
    let usize count=lower_prepared(source,false,false,false,ref literals,ref mut signatures,code,ref mut active,start)?;
    return host_source::finish_until(source,code,deadline);
}

// The selected Index owns the original modules and scoped guest aliases.
pub fn Result<usize,source_errors::Error> lower_project_host(ref module_index::Index index,usize selected,
    ref host_catalog::Catalog imports,ref mut ir::Program code,usize deadline,ref mut usize fuel){
    let ref source_snapshot::Snapshot snapshot=module_index::snapshot(index);
    var usize active=16;
    switch(host_source::prepare_project(index,code,imports,ref mut active,deadline,fuel)){
        case .ok(_):{}case .err(e):{
            return .err(if(e.location==errors::absent_location()){source_errors::absent(e)}else{source_errors::map(snapshot,e,active)});
        }
    };
    var module_source::State work=module_source::begin(false);
    discard module_source::finish_metered(index,ref mut work,deadline,fuel)?;
    let ref collecting::Prepared input=ref work.context.result;
    let ref u8[] source=collecting::source(index);
    return lower_project_host_body(source,ref input.context,index,selected,code,deadline,fuel);
}
fn Result<usize,source_errors::Error> lower_project_host_body(ref u8[] source,ref source_context::Table scope,
    ref module_index::Index index,usize selected,ref mut ir::Program code,usize deadline,ref mut usize fuel){
    var functions::Table signatures=switch(signature_scan::scan_indexed_metered(source,scope,index,selected,false,true,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(input_module_error(index,e,16));}
    };
    switch(configure_host_entry(ref mut signatures)){
        case .ok(_):{}case .err(e):{return .err(input_module_error(index,e,16));}
    };
    let literal_collection::Index literals=literal_collection::empty();
    var usize active=16;
    switch(lower_host_project_bodies(source,ref literals,ref mut signatures,code,ref mut active,deadline,fuel)){
        case .ok(_):{}case .err(e):{return .err(input_module_error(index,e,active));}
    };
    return switch(host_source::finish_metered(source,code,deadline,fuel)){
        case .ok(v):{.ok(v)}case .err(e):{.err(input_module_error(index,e,16))}
    };
}

fn Result<usize,errors::Error> configure_host_entry(ref mut functions::Table signatures){
    signatures.output=true;
    let usize entry=signatures.entry;
    let usize formal=entry*8;
    let usize arity=signatures.arities[entry];
    if(signatures.return_types[entry]!=1 || signatures.return_lengths[entry]!=0 ||
        signatures.return_records[entry]!=0 || signatures.return_slice_elements[entry]!=0 ||
        (arity!=0 && (arity!=1 || !signatures.param_slices[formal] || signatures.param_slice_elements[formal]!=10))){
        return .err(errors::make(3,signatures.begins[entry]));
    }
    if(arity==1){
        // Host byte cells carry only immutable descriptors owned by the exchange.
        signatures.param_slices[formal]=false;
        signatures.param_types[formal]=14;
    }
    return .ok(entry);
}

pub struct HostProjectLowering {
    host_source::ProjectCalls calls; module_source::State context; signature_scan::State signatures;
    host_source::Finish finish; usize body; u8 phase;
}
pub fn HostProjectLowering host_project_lowering(usize selected){
    return HostProjectLowering{.calls=host_source::project_calls(),.context=module_source::begin(false),
        .signatures=signature_scan::host_indexed(selected),.finish=host_source::begin_finish(),.body=0,.phase=0};
}
pub fn Result<bool,source_errors::Error> advance_host_project_lowering(ref module_index::Index index,
    ref host_catalog::Catalog imports,ref mut ir::Program code,ref mut HostProjectLowering w,
    usize deadline,ref mut usize fuel){
    let ref u8[] source=collecting::source(index);
    var usize active=16;
    if(w.phase==0){
        switch(host_source::advance_project_calls(index,code,imports,ref mut w.calls,ref mut active,deadline,fuel)){
            case .ok(done):{if(done){w.phase=1;}}
            case .err(e):{return .err(input_module_error(index,e,active));}
        };
        return .ok(false);
    }
    if(w.phase==1){
        var metadata_budget::State meter=metadata_budget::empty();
        switch(metadata_budget::reset_metered(ref mut meter,fuel,0)){
            case .ok(_):{}case .err(e):{return .err(source_errors::absent(e));}
        };
        if(module_source::advance(index,ref mut w.context,ref mut meter)?){w.phase=2;}
        return .ok(false);
    }
    return switch(advance_host_project_body(index,source,code,w,deadline,fuel,ref mut active)){
        case .ok(done):{.ok(done)}case .err(e):{.err(input_module_error(index,e,active))}
    };
}
fn Result<bool,errors::Error> advance_host_project_body(ref module_index::Index index,ref u8[] source,
    ref mut ir::Program code,ref mut HostProjectLowering w,usize deadline,ref mut usize fuel,ref mut usize active){
    if(w.phase==2 || w.phase==6){
        var metadata_budget::State meter=metadata_budget::empty();
        discard metadata_budget::reset_metered(ref mut meter,fuel,0)?;
        if(w.phase==6){return host_source::advance_finish(source,code,ref mut w.finish,ref mut meter);}
        let source_context::Table scope=w.context.context.result.context;
        let bool ready=signature_scan::advance_indexed(source,ref scope,index,ref mut w.signatures,ref mut meter)?;
        if(ready){w.phase=3;}
        return .ok(false);
    }
    if(w.phase==3){
        let ref mut functions::Table signatures=ref mut w.signatures.result;
        discard configure_host_entry(signatures)?;
        let literal_collection::Index literals=literal_collection::empty();
        discard metadata_budget::prepay(fuel,0)?;
        discard prepare_lowering(source,false,false,false,ref literals,signatures,code,0,deadline)?;
        w.phase=4;
    }else if(w.phase==4 && w.body<w.signatures.result.count){
        let usize body=w.body;
        let ref functions::Table signatures=ref w.signatures.result;
        discard locate_body(source,signatures,body,active)?;
        discard lower_body_metered(source,signatures,body,code,false,deadline,fuel)?;
        w.body=body+1;
    }else{
        discard metadata_budget::prepay(fuel,0)?;
        discard finish_lowering(code,ref w.signatures.result,false,active)?;
        w.phase=6;
    }
    return .ok(false);
}

fn Result<usize,errors::Error> lower_host_project_bodies(ref u8[] source,ref literal_collection::Index literals,
    ref mut functions::Table signatures,ref mut ir::Program code,ref mut usize active,usize deadline,ref mut usize fuel){
    discard metadata_budget::prepay(fuel,0)?;
    discard prepare_lowering(source,false,false,false,literals,signatures,code,0,deadline)?;
    var usize f=0;
    while(f<signatures.count){
        discard locate_body(source,signatures,f,active)?;
        discard lower_body_metered(source,signatures,f,code,false,deadline,fuel)?;
        f+=1;
    }
    discard metadata_budget::prepay(fuel,0)?;
    return finish_lowering(code,signatures,false,active);
}

// The analysis Program stays private and is never returned to an executor.
pub fn Result<slice_origins::Summary,errors::Error> inspect_slice_results(ref u8[] source){
    var ir::Program p=ir::empty();
    let literal_collection::Index literals=literal_collection::empty();
    let usize lowered=lower_into(source,true,false,false,false,ref literals,ref mut p)?;
    let functions::Table signatures=functions::scan(source)?;
    let slice_result_ir::Program unit=slice_result_ir::from_proxy(p,ref signatures)?;
    let slice_result_verifier::Proof checked=slice_result_verifier::inspect(ref unit)?;
    return .ok(slice_origins::Summary{.parameters=checked.parameters,.rounds=checked.rounds});
}

// Non-executable returned-view IR. Public compile retains its declaration gate.
pub fn Result<slice_result_ir::Program,errors::Error> inspect_slice_result_ir(ref u8[] source){
    var ir::Program p=ir::empty();
    let literal_collection::Index literals=literal_collection::empty();
    let usize lowered=lower_into(source,true,false,false,false,ref literals,ref mut p)?;
    let functions::Table signatures=functions::scan(source)?;
    let slice_result_ir::Program unit=slice_result_ir::from_proxy(p,ref signatures)?;
    let slice_result_verifier::Proof checked=slice_result_verifier::inspect(ref unit)?;
    return .ok(unit);
}

fn program_images::Error image_source_error(errors::Error e){
    return program_images::Error{.kind=.Code,.code=e,.literal=.State};
}
fn program_images::Error image_literal_error(static_images::Error e){
    return program_images::Error{.kind=.Literal,.code=errors::make(0,0),.literal=e};
}
// Native retained-image source entry. Source/IR/image scratch never escapes on
// failure. Returned-reference declarations keep their existing public gate here.
// image_limit covers image metadata+payload, not complete compiler/Program RAM.
pub fn Result<program_images::Program,program_images::Error> compile_image(ref u8[] source,usize image_limit){
    var static_images::Builder builder=switch(static_images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(image_literal_error(e));}
    };
    let literal_collection::Index literals=switch(literal_collection::collect(ref mut builder,source)){
        case .ok(v):{v}case .err(e):{
            let program_images::Error mapped=switch(e.kind){
                case .Source:{image_source_error(e.source)}case .Image:{image_literal_error(e.image)}
            };return .err(mapped);
        }
    };
    var ir::Program body=ir::empty();
    switch(lower_into(source,false,false,false,false,ref literals,ref mut body)){
        case .ok(_):{}case .err(e):{return .err(image_source_error(e));}
    };
    let static_images::Image image=switch(static_images::freeze(ref builder,image_limit)){
        case .ok(v):{v}case .err(e):{return .err(image_literal_error(e));}
    };
    let slice_result_ir::Program code=slice_result_ir::Program{.body=body,.elements=[0;16],.parameters=[0;16]};
    return program_images::retain(ref code,image,image_limit);
}

// Private source-to-retained mixed-backing CALL path. Public entry points keep
// their gates until result/source and ordinary admission integration is complete.
pub fn Result<program_images::ReferenceProgram,program_images::Error> compile_references(ref u8[] source,usize image_limit){
    var static_images::Builder builder=switch(static_images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(image_literal_error(e));}
    };
    let literal_collection::Index literals=switch(literal_collection::collect(ref mut builder,source)){
        case .ok(v):{v}case .err(e):{return .err(switch(e.kind){
            case .Source:{image_source_error(e.source)}case .Image:{image_literal_error(e.image)}
        });}
    };
    var ir::Program body=ir::empty();
    switch(lower_into(source,false,true,false,false,ref literals,ref mut body)){
        case .ok(_):{}case .err(e):{return .err(image_source_error(e));}
    };
    let functions::Table signatures=switch(functions::scan(source)){
        case .ok(v):{v}case .err(e):{return .err(image_source_error(e));}
    };
    var reference_ir::Program code=reference_ir::Program{.body=body,.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    var usize f=0;while(f<signatures.count){var usize i=0;while(i<signatures.arities[f]){
        let usize at=f*8+i;
        if(signatures.param_slices[at] && signatures.param_slice_elements[at]==10){code.parameters[body.register_starts[f]+i]=3;}i+=1;
    }f+=1;}
    let static_images::Image image=switch(static_images::freeze(ref builder,image_limit)){
        case .ok(v):{v}case .err(e):{return .err(image_literal_error(e));}
    };
    return program_images::retain_references(ref code,image,image_limit);
}

// Private returned-reference source path. Generic result admission remains
// separate from the ordinary public compiler and host-visible reference ABI.
pub fn Result<program_images::ReferenceReturnProgram,program_images::Error> compile_reference_returns(ref u8[] source,usize image_limit){
    var static_images::Builder builder=static_images::full_builder();
    var reference_ir::Program code=reference_return_candidate();
    let Result<usize,program_images::Error> lowered=lower_reference_returns(source,ref mut builder,ref mut code);
    return publish_lowered_reference_returns(ref builder,ref code,lowered,image_limit);
}
// Constructor intermediates must return before recursive lowering starts.
fn reference_ir::Program reference_return_candidate(){
    return reference_ir::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
}
fn Result<program_images::ReferenceReturnProgram,program_images::Error> publish_lowered_reference_returns(
    ref static_images::Builder builder,ref reference_ir::Program code,
    Result<usize,program_images::Error> lowered,usize image_limit){
    switch(lowered){case .ok(_):{}case .err(e):{return .err(e);}};
    return finish_reference_returns(builder,code,image_limit);
}
fn Result<program_images::ReferenceReturnProgram,program_images::Error> finish_reference_returns(
    ref static_images::Builder builder,ref reference_ir::Program code,usize image_limit){
    let static_images::Image image=switch(static_images::freeze(builder,image_limit)){
        case .ok(v):{v}case .err(e):{return .err(image_literal_error(e));}
    };
    return program_images::retain_reference_returns(code,image,image_limit);
}
// Recursive lowering must not retain large Result<ReferenceReturnProgram>
// error/return slots or the signature pass's separate scratch on its stack.
fn Result<usize,program_images::Error> lower_reference_returns(ref u8[] source,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code){
    let literal_collection::Index literals=switch(literal_collection::collect(builder,source)){
        case .ok(v):{v}case .err(e):{return .err(switch(e.kind){
            case .Source:{image_source_error(e.source)}case .Image:{image_literal_error(e.image)}
        });}
    };
    switch(lower_into(source,false,true,true,false,ref literals,ref mut code.body)){
        case .ok(_):{}case .err(e):{return .err(image_source_error(e));}
    };
    return reference_return_signature(source,code);
}
fn Result<usize,program_images::Error> reference_return_signature(ref u8[] source,ref mut reference_ir::Program code){
    var functions::Table signatures=switch(functions::scan_reference_returns(source)){
        case .ok(v):{v}case .err(e):{return .err(image_source_error(e));}
    };
    switch(source_origins::infer(source,ref mut signatures)){case .ok(_):{}case .err(e):{return .err(image_source_error(e));}};
    code.origins=signatures.return_slice_inputs;
    var u8[128] parameters=[0;128];var u8[16] results=[0;16];
    let ref ir::Program body=ref code.body;
    var usize f=0;while(f<signatures.count){
        if(signatures.return_slice_elements[f]==10){results[f]=3;}
        var usize i=0;while(i<signatures.arities[f]){let usize at=f*8+i;
            if(signatures.param_slices[at] && signatures.param_slice_elements[at]==10){parameters[body.register_starts[f]+i]=3;}i+=1;
        }f+=1;
    }
    code.parameters=parameters;code.results=results;
    return .ok(signatures.count);
}

pub fn errors::Error public_error(program_images::Error error){
    return switch(error.kind){case .Code:{error.code}case .Literal:{switch(error.literal){
        case .Allocation:{errors::make(15,0)}case .Utf8:{errors::make(1,0)}
        case .Limit:{errors::make(4,0)}case .Quota:{errors::make(4,0)}case .Literals:{errors::make(4,0)}
        case .State:{errors::make(5,0)}case .Kind:{errors::make(5,0)}case .Bounds:{errors::make(5,0)}case .Provider:{errors::make(5,0)}
    }}};
}
// Public source admission chooses one complete path from explicit token syntax.
// A failed compile is never retried under a different language or Fuel schedule.
pub fn Result<program_images::PublicProgram,errors::Error> compile_program(ref u8[] source,usize image_limit){
    if(source_features::retained(source)?){return compile_public_references(source,image_limit);}
    return compile_public_legacy(source);
}
// Keep mutually exclusive admission temporaries off each other's native stack.
fn Result<program_images::PublicProgram,errors::Error> compile_public_references(ref u8[] source,usize image_limit){
    // Share lowering and final admission with the private API, without waiting
    // in its owning Result frame as well as the public adapter's frame.
    var static_images::Builder builder=static_images::full_builder();
    var reference_ir::Program code=reference_return_candidate();
    let Result<usize,program_images::Error> lowered=lower_reference_returns(source,ref mut builder,ref mut code);
    return publish_lowered_public_references(ref builder,ref code,lowered,image_limit);
}
fn Result<program_images::PublicProgram,errors::Error> publish_lowered_public_references(
    ref static_images::Builder builder,ref reference_ir::Program code,
    Result<usize,program_images::Error> lowered,usize image_limit){
    switch(lowered){case .ok(_):{}case .err(e):{return .err(public_error(e));}};
    return publish_public_references(finish_reference_returns(builder,code,image_limit));
}
fn Result<program_images::PublicProgram,errors::Error> publish_public_references(
    Result<program_images::ReferenceReturnProgram,program_images::Error> candidate){
    return switch(candidate){
        case .ok(p):{.ok(program_images::retain_public_references(p))}
        case .err(e):{.err(public_error(e))}
    };
}
fn Result<program_images::PublicProgram,errors::Error> compile_public_legacy(ref u8[] source){
    var ir::Program code=ir::empty();
    let literal_collection::Index literals=literal_collection::empty();
    let usize lowered=lower_into(source,false,false,false,false,ref literals,ref mut code)?;
    return switch(program_images::retain_public_legacy(ref code)){
        case .ok(v):{.ok(v)}case .err(e):{.err(public_error(e))}
    };
}

// Candidate lowering only. Rebuild all compiler scratch from the exact retained
// selection; callers must independently admit the complete IR and image.
pub fn Result<bool,source_errors::Error> lower_modules(ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code){
    return lower_modules_mode(selected,builder,code,false);
}
pub fn Result<usize,source_errors::Error> lower_output_modules(ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code){
    let bool retained=lower_modules_mode(selected,builder,code,true)?;
    return .ok(code.body.count);
}
pub fn Result<usize,source_errors::Error> lower_output_modules_until(ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,usize deadline,ref mut usize fuel){
    let ref module_index::Index index=module_entries::index(selected);
    var module_source::State work=module_source::begin(true);
    discard module_source::finish_metered(index,ref mut work,deadline,fuel)?;
    discard lower_modules_prepared_metered(selected,ref work,builder,code,true,deadline,fuel)?;
    return .ok(code.body.count);
}
pub fn Result<bool,source_errors::Error> lower_modules_until(ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output,usize deadline){
    let ref module_index::Index index=module_entries::index(selected);
    var module_source::State work=module_source::begin(true);
    let usize staged=module_source::finish_until(index,ref mut work,deadline)?;
    return lower_modules_prepared_until(selected,ref work,builder,code,output,deadline);
}
// The owning source pass binds work to the Index of selected for its lifetime.
pub fn Result<bool,source_errors::Error> lower_modules_prepared_until(ref module_entries::Entry selected,
    ref module_source::State work,ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output,usize deadline){
    var usize fuel=metadata_budget::unlimited();
    return lower_modules_prepared_metered(selected,work,builder,code,output,deadline,ref mut fuel);
}
fn Result<bool,source_errors::Error> lower_modules_prepared_metered(ref module_entries::Entry selected,
    ref module_source::State work,ref mut static_images::Builder builder,ref mut reference_ir::Program code,
    bool output,usize deadline,ref mut usize fuel){
    if(!work.done || !work.syntax.done){return .err(source_errors::absent(errors::absent(5,0)));}
    if(clock::expired(deadline)){return .err(source_errors::absent(errors::absent(errors::deadline_kind(),0)));}
    let ref module_index::Index index=module_entries::index(selected);
    let ref collecting::Prepared input=ref work.context.result;
    let ref u8[] source=collecting::source(index);
    let ref source_context::Table scope=ref input.context;
    let bool references=work.syntax.result || output;
    let literal_collection::Index literals=if(references){module_literals_metered(builder,source,scope,index,deadline,fuel)?}
        else{literal_collection::empty()};
    return lower_modules_literals_until(selected,work,ref literals,code,output,deadline,fuel);
}
pub fn Result<bool,source_errors::Error> advance_module_literals(ref module_index::Index index,
    ref module_source::State work,ref mut static_images::Builder builder,ref mut literal_work::State literals,
    ref mut metadata_budget::State meter){
    let ref collecting::Prepared input=ref work.context.result;
    return switch(literal_work::advance_fresh(collecting::source(index),ref input.context,builder,literals,meter)){
        case .ok(v):{.ok(v)}case .err(e):{.err(module_literal_failure(e,index))}
    };
}
fn Result<bool,source_errors::Error> lower_modules_literals_until(ref module_entries::Entry selected,
    ref module_source::State work,ref literal_collection::Index literals,ref mut reference_ir::Program code,bool output,usize deadline,ref mut usize fuel){
    let ref module_index::Index index=module_entries::index(selected);
    let usize entry=module_entries::selected(selected);
    let ref collecting::Prepared input=ref work.context.result;
    let ref u8[] source=collecting::source(index);
    let ref source_context::Table scope=ref input.context;
    let bool references=work.syntax.result || output;
    var functions::Table signatures=switch(signature_scan::scan_indexed_metered(source,scope,index,entry,references,false,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(module_error(selected,e,16));}
    };
    if(output){
        signatures.output=true;
        let usize lowered=lower_reference_bodies_until(index,source,literals,ref mut signatures,code,deadline,fuel)?;
        return .ok(true);
    }
    let bool lowered=lower_modules_signatures_until(selected,work,literals,ref mut signatures,code,false,deadline)?;
    if(lowered){let usize bound=module_reference_signature_until(source,scope,selected,code,deadline)?;}
    return .ok(lowered);
}
pub fn Result<bool,source_errors::Error> advance_module_signatures(ref module_index::Index index,
    ref module_source::State work,ref mut signature_scan::State signatures,ref mut metadata_budget::State meter){
    let ref collecting::Prepared input=ref work.context.result;
    return switch(signature_scan::advance_indexed(collecting::source(index),ref input.context,
        index,signatures,meter)){
        case .ok(v):{.ok(v)}case .err(e):{.err(input_module_error(index,e,16))}
    };
}
fn Result<bool,source_errors::Error> lower_modules_signatures_until(ref module_entries::Entry selected,
    ref module_source::State work,ref literal_collection::Index literals,ref mut functions::Table signatures,
    ref mut reference_ir::Program code,bool output,usize deadline){
    let ref module_index::Index index=module_entries::index(selected);
    let ref u8[] source=collecting::source(index);
    let bool references=work.syntax.result || output;
    signatures.output=output;
    var usize active=16;
    switch(lower_prepared_until(source,references,literals,signatures,ref mut code.body,ref mut active,deadline)){
        case .ok(_):{}case .err(e):{return .err(module_error(selected,e,active));}
    };
    return .ok(references);
}
pub struct PostAssignment {
    ScalarStore store; usize binding; usize old;
    lexer::State token;
    usize root_at; usize groups;
}
pub struct BodyProgress {
    usize function; usize active; u8 phase; output_returns::LowerWork returns; usize finalize_cursor;
    bool preparing; source_origins::Work origins;
    u8 aggregate_phase; struct_scan::State records; usize aggregate_cursor;
    bool aggregate_pending; usize array_parameter; aggregate_leaves::State aggregate_leaf;
    PostRewind post; PostAssignment replay; semantic_work::State semantic;
    usize conditional_depth; usize conditional_result;
    destinations::State destination;
}
// Field paths for Engine assignments and returns share the heap-backed scratch.
pub struct FieldAssignment { record_path::State path; destination_records::State destination; }
pub fn FieldAssignment empty_field_assignment(){
    return FieldAssignment{.path=record_path::begin_path(0,0),.destination=destination_records::begin(2,0,0,0,0)};
}
pub fn BodyProgress begin_module_bodies(){
    return BodyProgress{.function=0,.active=16,.phase=0,.returns=output_returns::lower_work(),.finalize_cursor=0,
        .preparing=false,.origins=source_origins::empty(),.aggregate_phase=0,.records=struct_scan::scoped(),.aggregate_cursor=0,.array_parameter=0,
        .aggregate_pending=false,.aggregate_leaf=aggregate_leaves::begin(0,0),
        .post=PostRewind{.code=0,.registers=0,.constants=0,.binding=0,.calls=0},
        .replay=PostAssignment{.store=ScalarStore{.slot=0,.at=0,.operation_at=0,.operation=0,.tag=0},
            .binding=0,.old=0,.token=lexer::empty(),.root_at=0,.groups=0},
        .semantic=semantic_work::begin(lexer::empty(),0,0,59,0),.conditional_depth=0,.conditional_result=16,
        .destination=destinations::begin(0,0,0,0,0)};
}
pub fn bool body_step_prepaid(ref BodyProgress progress,ref body_work::State cursor){
    return progress.phase>=4 || (progress.phase==0 && progress.preparing) ||
        (progress.phase==2 && body_work::control_step_prepaid(cursor));
}
fn Result<bool,errors::Error> advance_module_finalization(ref functions::Table signatures,
    ref mut reference_ir::Program code,bool references,ref mut BodyProgress work,ref mut metadata_budget::State meter){
    if(meter.last!=0){return .ok(false);}
    work.active=16;
    if(work.phase==1){work.phase=if(signatures.output && references){4}else{5};}
    if(work.phase==4){
        let bool done=output_returns::advance_lower(ref mut code.body,signatures,ref mut work.returns,meter)?;
        if(done){work.phase=5;}
        return .ok(false);
    }
    if(work.phase==5){
        let ref ir::Program body=ref code.body;
        if(body.arrays.count!=0 || body.records.count!=0){
            let usize start=work.finalize_cursor;
            let usize stop=if(body.count-start>16){start+16}else{body.count};
            if(!metadata_budget::admit(meter,4096,start)?){return .ok(false);}
            work.finalize_cursor=check_entry_call_range(body,start,stop)?;
            if(stop!=body.count){return .ok(false);}
        }
        if(!references){work.phase=3;return .ok(true);}
        work.phase=6;work.finalize_cursor=0;
        return .ok(false);
    }
    let usize f=work.finalize_cursor;
    if(!metadata_budget::admit(meter,4096,0)?){return .ok(false);}
    if(f==0){seed_reference_metadata(signatures,code);}
    write_reference_metadata(signatures,code,f);
    work.finalize_cursor+=1;
    if(work.finalize_cursor==signatures.count){work.phase=3;}
    return .ok(work.phase==3);
}

// A single aggregate conditional owns this slot while its operand waits.
pub struct ConditionalArgument {
    value_work::State cursor; joins::Join join; bool active; bool scalar_active;
    bool semantic_active; ScalarStore store; record_path::State field_path;
    record_expressions::Value record_rhs; bool control_active;
    usize operand_at; usize operand_groups; usize operand_left; u8 operand_phase;
    usize operand_depth; usize operand_structure; bool operand_fuel;
    PostRewind control_post; lexer::State control_tail; u8 control_post_phase;
    aggregate_leaves::State record_leaves;
    destinations::State record_place; destination_records::State record_proof;
}

pub fn ConditionalArgument empty_conditional_argument(ref locals::Table names){
    return ConditionalArgument{.cursor=value_work::begin(names,0,0,0),.join=joins::empty(0,false),.active=false,.scalar_active=false,.semantic_active=false,
        .store=ScalarStore{.slot=0,.at=0,.operation_at=0,.operation=0,.tag=0},.field_path=record_path::begin_path(0,0),
        .record_rhs=record_expressions::Value{.id=16,.owned=false,.record=0,.ordinal=0,.tag=0,.slots=[0;16],.depth=0},
        .control_active=false,.operand_at=0,.operand_groups=0,.operand_left=0,.operand_phase=0,.operand_depth=0,.operand_structure=0,.operand_fuel=false,
        .control_post=PostRewind{.code=0,.registers=0,.constants=0,.binding=0,.calls=0},
        .control_tail=lexer::empty(),.control_post_phase=0,.record_leaves=aggregate_leaves::begin(0,0),
        .record_place=destinations::begin(0,0,0,0,0),.record_proof=destination_records::begin(0,0,0,0,0)};
}

fn Result<bool,errors::Error> advance_conditional_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State semantic,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank scalar_bank,ref mut record_work::Declaration child_record,
    ref mut body_work::State control_cursor,
    ref usize[] record_widths,ref mut metadata_budget::State meter,usize deadline){
    let expression_work::Frame frame=expression_work::current(ref semantic.expression);
    let usize index=semantic.expression.used-1;
    let usize record=bank.calls[index].record;
    let usize at=bank.aggregate.original.begin;
    let usize groups=bank.aggregate.result.groups;
    var usize fuel=metadata_budget::unlimited();
    if(!pending.active){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        var locals::Table active=locals::empty();
        discard expression_work::names_into(bank,index,ref mut active)?;
        pending.cursor=value_work::begin(ref active,frame.depth+groups,frame.at,frame.operation);
        pending.join=if(record!=0){joins::empty(0,false)}else{joins::array(bank.calls[index].tag,bank.calls[index].length,false)};
        *s=bank.aggregate.look;
        pending.active=true;
        return .ok(false);
    }
    if(pending.cursor.done){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        discard finish_conditional_argument(source,s,p,signatures,bank,ref mut semantic.expression,pending,record,at,groups,deadline,ref mut fuel)?;
        if(semantic.request==1){discard semantic_work::continue_operand(semantic)?;}
        return .ok(false);
    }
    return advance_conditional_children(source,s,p,signatures,flow,pending,child,scalar_bank,
        child_record,control_cursor,record_widths,meter,deadline,ref mut fuel);
}

// Keep the parent expression and its bindings pinned across condition, arm
// statement, and join advances.
fn Result<bool,errors::Error> advance_module_scalar_condition(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,ref mut loops::State flow,ref mut expression_work::Bank bank,
    ref mut semantic_work::State semantic,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank scalar_bank,ref mut record_work::Declaration child_record,
    ref mut body_work::State control_cursor,ref usize[] record_widths,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(!pending.active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let expression_work::Frame frame=expression_work::current(ref semantic.expression);
        let locals::Table active=scalar_condition_names(names,ref semantic.expression,bank)?;
        let bool utf8=expression_work::utf8_conditional_pending(ref semantic.expression);
        let usize depth=frame.depth+if(utf8){frame.arity}else{0};
        pending.cursor=value_work::begin(ref active,depth,frame.at,frame.operation);
        pending.join=if(utf8){joins::array(10,0,false)}else{joins::empty(frame.context,false)};
        let bool metered=*fuel!=metadata_budget::unlimited();
        start_scalar_condition(pending,s,frame,metered);
        if(utf8){pending.operand_phase=11;pending.operand_depth=depth;pending.operand_at=frame.operand_at;}
        return .ok(false);
    }
    if(advance_scalar_condition(source,s,p,signatures,flow,pending,child,scalar_bank,child_record,
        control_cursor,record_widths,meter,deadline,fuel)?){
        discard resume_scalar_condition(s,semantic,bank,pending.cursor.value)?;
        pending.active=false;
        pending.operand_phase=0;
        pending.operand_fuel=false;
    }
    return .ok(false);
}

fn Result<locals::Table,errors::Error> scalar_condition_names(ref locals::Table names,
    ref expression_work::State expression,ref expression_work::Bank bank){
    var locals::Table active=locals::snapshot(names);
    if(expression_work::current(expression).environment!=34){
        discard expression_work::environment_into(expression,bank,ref mut active)?;
    }
    return .ok(active);
}

fn void start_scalar_condition(ref mut ConditionalArgument pending,ref lexer::State s,expression_work::Frame frame,bool metered){
    pending.operand_at=s.begin;
    pending.operand_groups=0;
    pending.operand_left=0;
    pending.operand_depth=frame.depth;
    pending.operand_structure=frame.at;
    pending.operand_fuel=metered;
    pending.operand_phase=if(s.kind==40){1}else{2};
    pending.active=true;
}

fn Result<usize,errors::Error> resume_scalar_condition(ref lexer::State s,ref mut semantic_work::State semantic,
    ref mut expression_work::Bank bank,usize value){
    let u8 result=expression_work::current(ref semantic.expression).operation;
    discard expression_work::resume_scalar_conditional(ref mut semantic.expression,bank,*s,value,result)?;
    if(semantic.request==1){discard semantic_work::continue_operand(semantic)?;}
    return .ok(0);
}

fn Result<bool,errors::Error> advance_scalar_condition(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank scalar_bank,ref mut record_work::Declaration child_record,
    ref mut body_work::State control_cursor,ref usize[] record_widths,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(pending.operand_phase==10){
        return advance_scalar_condition_record(source,s,p,signatures,pending,meter);
    }
    if(pending.operand_phase>=4 && pending.operand_phase<=8){
        let usize depth=pending.operand_depth+pending.operand_groups;
        let usize structure=pending.operand_structure;
        let u8 result=pending.cursor.result_type;
        return advance_scalar_condition_array(source,s,p,signatures,flow,pending,ref mut child.expression,scalar_bank,meter,
            result,structure,depth,deadline);
    }
    if(pending.operand_phase==1 && (pending.cursor.lexing || s.kind==40) ||
        pending.operand_phase==3 && (pending.cursor.lexing || pending.operand_left!=0)){
        return advance_scalar_condition_groups(source,s,signatures,pending,meter,deadline,fuel);
    }
    if((pending.operand_phase==2 || pending.operand_phase==11) && !pending.cursor.done){
        if(pending.cursor.request==0 && !value_work::prepaid_pattern_check(ref pending.cursor)){
            discard metadata_budget::visit(fuel,deadline,s.begin)?;
        }
        return advance_conditional_children(source,s,p,signatures,flow,pending,child,scalar_bank,
            child_record,control_cursor,record_widths,meter,deadline,fuel);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(pending.operand_phase==1){
        let usize depth=pending.operand_depth+pending.operand_groups;
        pending.cursor.frames[0].depth=depth;
        pending.operand_phase=2;
        return .ok(false);
    }
    let usize at=pending.operand_at;
    if(pending.operand_phase==11){
        if(value_work::prepared(ref pending.cursor)? || pending.join.kind!=2){return .err(errors::make(3,at));}
        pending.cursor.value=joins::finish(p,ref pending.join,at)?;
        return .ok(true);
    }
    if(pending.operand_phase==2){
        if(value_work::prepared(ref pending.cursor)?){return .err(errors::make(3,at));}
        let usize joined=joins::finish(p,ref pending.join,at)?;
        pending.cursor.value=joined;
        if(pending.operand_groups!=0){
            pending.operand_left=pending.operand_groups;
            pending.operand_phase=3;
            return .ok(false);
        }
    }
    let usize joined=pending.cursor.value;
    if(pending.operand_phase<=3 && joined>=128 && joined<144){
        discard locals::declare(ref mut pending.cursor.names,at,at,joined,false)?;
        if(s.kind!=91 && s.kind!=46){return .err(errors::make(3,s.begin));}
        pending.cursor.token=lexer_work::begin(*s);
        pending.cursor.lexing=true;
        pending.operand_phase=if(s.kind==91){4}else{5};
        return .ok(false);
    }
    if(pending.operand_phase<=3 && joined>=144 && joined<160){
        let usize record=p.records.records[joined-144] as usize;
        pending.field_path=record_path::begin_path(record,at);
        pending.operand_phase=10;
        return .ok(false);
    }
    if(joined>=128){return .err(errors::make(3,at));}
    return .ok(true);
}

fn Result<bool,errors::Error> advance_scalar_condition_record(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut ConditionalArgument pending,
    ref mut metadata_budget::State meter){
    if(!pending.field_path.done){
        discard record_path::advance(source,s,p,ref signatures.context,ref mut pending.field_path,meter)?;
        return .ok(false);
    }
    let usize at=pending.operand_at;
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    let record_values::Leaf leaf=record_path::prepared(ref pending.field_path)?;
    if(leaf.tag==0){return .err(errors::make(3,at));}
    let usize owner=pending.cursor.value-144;
    let usize value=ir::record_read(p,owner,leaf.ordinal,at)?;
    discard ir::record_drop(p,owner,at)?;
    pending.cursor.value=value;
    pending.operand_phase=9;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_scalar_condition_token(ref u8[] source,ref mut lexer::State s,
    ref mut ConditionalArgument pending,ref mut metadata_budget::State meter){
    switch(lexer_work::advance(source,ref mut pending.cursor.token,meter)){
        case .err(e):{*s=lexer_work::observed(ref pending.cursor.token);return .err(e);}
        case .ok(done):{if(done){*s=lexer_work::prepared(ref pending.cursor.token)?;pending.cursor.lexing=false;}}
    };
    return .ok(false);
}

fn Result<bool,errors::Error> advance_scalar_condition_groups(ref u8[] source,ref mut lexer::State s,
    ref functions::Table signatures,ref mut ConditionalArgument pending,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(pending.cursor.lexing){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        return advance_scalar_condition_token(source,s,pending,meter);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(pending.operand_phase==1){
        let usize depth=pending.operand_depth;
        if(depth>signatures.semantic_depth || pending.operand_groups>=signatures.semantic_depth-depth){
            return .err(errors::make(4,s.begin));
        }
        pending.operand_groups+=1;
    }else{
        if(s.kind!=41){return .err(errors::make(2,s.begin));}
        pending.operand_left-=1;
    }
    pending.cursor.token=lexer_work::begin(*s);
    pending.cursor.lexing=true;
    return .ok(false);
}

// Keep the conditional owner live while its index or length suffix advances.
// The synchronous projection never charged compile Fuel for this suffix.
fn Result<bool,errors::Error> advance_scalar_condition_array(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut expression_work::State operand,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    u8 result_type,usize structure,usize depth,usize deadline){
    let u8 phase=pending.operand_phase;
    if(pending.cursor.lexing){
        return advance_scalar_condition_token(source,s,pending,meter);
    }
    let usize at=pending.operand_at;
    if(phase==6){
        var usize fuel=metadata_budget::unlimited();
        if(!advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,operand,bank,meter,
            result_type,structure,deadline,ref mut fuel)?){return .ok(false);}
        let usize index=expression_work::prepared(operand)?;
        if(p.types[index]!=12){return .err(errors::make(3,at));}
        if(s.kind!=93){return .err(errors::make(2,s.begin));}
        pending.operand_left=index;
        pending.cursor.token=lexer_work::begin(*s);
        pending.cursor.lexing=true;
        pending.operand_phase=7;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(phase==4){
        *operand=expression_work::begin(depth+1,1,12);
        pending.operand_phase=6;
        return .ok(false);
    }
    if(phase==5){
        if(!word_is(source,s,b"len")){return .err(errors::make(3,s.begin));}
        pending.cursor.token=lexer_work::begin(*s);
        pending.cursor.lexing=true;
        pending.operand_phase=8;
        return .ok(false);
    }
    let usize owner=pending.cursor.value-128;
    let usize value=if(phase==7){ir::array_read(p,owner,pending.operand_left,at)?}else{arrays::length_value(p,owner,at)?};
    discard ir::array_drop(p,owner,at)?;
    pending.cursor.value=value;
    pending.operand_phase=9;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_children(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,
    ref mut expression_work::Bank scalar_bank,ref mut record_work::Declaration child_record,
    ref mut body_work::State control_cursor,ref usize[] record_widths,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    // Read through references to keep the entire conditional cursor off the stack.
    let ref value_work::State cursor=ref pending.cursor;
    let u8 request=cursor.request;
    if(request==1 || request==4){
        return advance_conditional_scalar(source,s,p,signatures,flow,pending,ref mut child.expression,scalar_bank,meter,deadline,fuel);
    }
    let ref aggregate_work::State aggregate=ref cursor.aggregate;
    let aggregate_work::Plan plan=aggregate.result;
    if(request==3){
        if(cursor.child_depth+plan.groups>signatures.semantic_depth){
            return advance_excess_tail_groups(source,s,signatures,pending,meter,deadline,fuel);
        }
        if(aggregate.mode==2){
            return advance_conditional_array_tail(source,s,p,signatures,flow,pending,ref mut child.expression,scalar_bank,meter,deadline,fuel);
        }
        if(plan.kind==1){
            return advance_conditional_constructor_tail(source,s,p,signatures,flow,pending,child,scalar_bank,child_record,meter,deadline,fuel);
        }
        if(plan.kind>=2){
            return advance_conditional_record_tail(source,s,p,signatures,flow,pending,ref mut child.expression,scalar_bank,
                child_record,meter,deadline,fuel);
        }
    }
    if(request==2){
        if(pending.control_active || (!pending.semantic_active && conditional_control_statement(source,s))){
            return advance_conditional_control(source,s,p,signatures,flow,pending,control_cursor,child,scalar_bank,
                child_record,record_widths,meter,deadline,fuel);
        }
        let u8 kind=if(pending.semantic_active){child.kind}
            else if(word_is(source,s,b"return")){module_return_work_kind(signatures,p,cursor.names.function,cursor.result_type)}
            else if(word_is(source,s,b"let") || word_is(source,s,b"var")){4}
            else if(s.kind==40){conditional_grouped_assignment_kind(source,ref pending.cursor)}
            else if(scalar_assignment_binding(source,s,ref pending.cursor.names)!=64){5}
            else{
                let u8 assignment=conditional_named_assignment_kind(source,s,ref pending.cursor.names);
                if(assignment!=0){assignment}else{body_effect_kind(source,s,ref pending.cursor.names,signatures)}
            };
        if(kind!=0){
            return advance_conditional_semantic(source,s,p,signatures,flow,pending,child,scalar_bank,child_record,record_widths,meter,kind,deadline,fuel);
        }
        return advance_conditional_control(source,s,p,signatures,flow,pending,control_cursor,child,scalar_bank,
            child_record,record_widths,meter,deadline,fuel);
    }
    if(request!=0){return .err(errors::make(5,s.begin));}
    var joins::Join join=pending.join;
    discard value_work::advance(source,s,p,signatures,ref mut join,ref mut pending.cursor,meter)?;
    pending.join=join;
    return .ok(false);
}

// Even a rejected aggregate tail can have large trivia between its grouping
// tokens. Stop at the same opening parenthesis as the synchronous parser.
fn Result<bool,errors::Error> advance_excess_tail_groups(ref u8[] source,ref mut lexer::State s,
    ref functions::Table signatures,ref mut ConditionalArgument pending,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(!pending.scalar_active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        pending.operand_left=0;
        pending.scalar_active=true;
        return .ok(false);
    }
    if(pending.cursor.lexing){return advance_scalar_condition_token(source,s,pending,meter);}
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let usize depth=pending.cursor.child_depth;
    let usize limit=signatures.semantic_depth;
    if(depth>limit || pending.operand_left==limit-depth){return .err(errors::make(4,s.begin));}
    if(s.kind!=40){return .err(errors::make(5,s.begin));}
    if(pending.cursor.aggregate.mode==1){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
    pending.operand_left+=1;
    pending.cursor.token=lexer_work::begin(*s);
    pending.cursor.lexing=true;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_array_tail(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut expression_work::State operand,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    let ref value_work::State cursor=ref pending.cursor;
    let ref aggregate_work::State aggregate=ref cursor.aggregate;
    let ref locals::Table names=ref cursor.names;
    let usize at=aggregate.original.begin;
    if(!pending.scalar_active){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        let u8 kind=aggregate.result.kind;
        if(kind==2){
            let usize id=names.registers[aggregate.local]-128;
            let usize function=names.function;
            let lexer::State end=aggregate.look;
            discard joins::accept_array(p,ref mut pending.join,function,id,false,at)?;
            *s=end;
            discard value_work::resume(ref mut pending.cursor,3,0,false)?;
            return .ok(false);
        }
        let usize depth=cursor.child_depth;
        let usize groups=aggregate.result.groups;
        let u8 element=if(pending.join.kind==2){pending.join.tag}else{0};
        let usize length=if(pending.join.kind==2){pending.join.size}else{0};
        let usize destination=joins::array_target(ref pending.join,element,length);
        let expression_work::State started=expression_work::begin(depth,1,element);
        *operand=started;
        if(kind==1){
            expression_work::array_conditional_tail(operand,bank,at,depth,groups,element,length,pending.join.mutable,destination);
        }else{
            discard begin_conditional_array_call(s,p,signatures,ref pending.cursor,operand,bank,element,length,pending.join.mutable,destination)?;
        }
        pending.scalar_active=true;
        return .ok(false);
    }
    if(advance_body_operand(source,signatures,p,s,names,flow,operand,bank,meter,
        cursor.result_type,cursor.child_structure,deadline,fuel)?){
        let usize value=expression_work::prepared(operand)?;
        let usize function=names.function;
        discard joins::accept_array(p,ref mut pending.join,function,value-128,true,at)?;
        discard value_work::resume(ref mut pending.cursor,3,0,false)?;
        pending.scalar_active=false;
    }
    return .ok(false);
}

fn Result<usize,errors::Error> begin_conditional_array_call(ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref value_work::State cursor,ref mut expression_work::State operand,
    ref mut expression_work::Bank bank,u8 expected,usize length,bool mutable,usize destination){
    let usize target=cursor.aggregate.target;
    let usize at=cursor.aggregate.original.begin;
    let u8 element=signatures.return_types[target];
    let usize size=signatures.return_lengths[target];
    if(expected!=0 && expected!=element || length!=0 && length!=size){return .err(errors::make(3,at));}
    let usize site=array_locals::site(p,cursor.names.function,element,size,mutable,cursor.aggregate.query.begin,destination)?;
    let lexer::State open=cursor.aggregate.saved;
    let usize groups=cursor.aggregate.result.groups;
    expression_work::array_tail_call(operand,bank,ref cursor.names,open,target,site,at,cursor.child_depth+groups,groups);
    *s=open;
    return .ok(site);
}

fn Result<bool,errors::Error> advance_conditional_constructor_tail(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=pending.cursor.aggregate.original.begin;
    if(!pending.semantic_active){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        let usize root=pending.cursor.aggregate.constructor_root;
        let usize depth=pending.cursor.child_depth+pending.cursor.aggregate.result.groups;
        let record_work::Declaration started=record_work::declaration(root,at,depth);
        *record=started;
        child.token=lexer_work::begin(pending.cursor.aggregate.saved);
        child.phase=0;
        pending.semantic_active=true;
        return .ok(false);
    }
    if(child.phase==0){
        if(lexer_work::advance(source,ref mut child.token,meter)?){
            *s=lexer_work::prepared(ref child.token)?;
            child.phase=1;
        }
        return .ok(false);
    }
    if(child.phase==1){
        if(!record.fields.done){
            discard advance_record_fields(source,s,p,ref pending.cursor.names,signatures,pending.cursor.result_type,
                pending.cursor.child_structure,flow,bank,ref mut child.expression,record,meter,deadline,fuel)?;
            return .ok(false);
        }
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        if(s.begin!=pending.cursor.aggregate.atom_end){return .err(errors::make(5,at));}
        let usize nominal=pending.cursor.aggregate.result.record;
        let usize ordinal=pending.cursor.aggregate.ordinal;
        let usize function=pending.cursor.names.function;
        let record_expressions::Value value=record_expressions::Value{.id=16,.owned=false,.record=nominal,
            .ordinal=ordinal,.tag=0,.slots=[0;16],.depth=0};
        let usize site=joins::record_site(p,ref mut pending.join,function,ref value,at)?;
        bank.clone=clone_work::join_into(16,nominal,ordinal,site,false,at);
        record_work::begin_projection(record,nominal,at);
        let lexer::State end=pending.cursor.aggregate.look;
        *s=end;
        child.phase=2;
        return .ok(false);
    }
    if(bank.clone.request==1){
        if(aggregate_leaves::advance(p,ref mut record.layout,meter)?){
            let usize count=aggregate_leaves::prepared(ref record.layout)?;
            discard clone_work::resume(ref mut bank.clone,count)?;
        }
        return .ok(false);
    }
    let usize[16] input=record.fields.slots;
    var usize[1] unused=[0];
    if(clone_work::advance(p,ref input,ref mut unused,ref mut bank.clone,meter)?){
        discard value_work::resume(ref mut pending.cursor,3,0,false)?;
        pending.semantic_active=false;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_record_tail(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut expression_work::State operand,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=pending.cursor.aggregate.original.begin;
    if(pending.semantic_active){
        if(record_work::advance_projection(p,record,ref mut bank.clone,meter)?){
            discard value_work::resume(ref mut pending.cursor,3,0,false)?;
            pending.semantic_active=false;
        }
        return .ok(false);
    }
    let bool owned=pending.cursor.aggregate.result.kind==3;
    if(pending.scalar_active){
        if(!advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,operand,bank,meter,
            pending.cursor.result_type,pending.cursor.child_structure,deadline,fuel)?){return .ok(false);}
        if(s.begin!=pending.cursor.aggregate.atom_end){return .err(errors::make(5,at));}
        pending.scalar_active=false;
    }else{
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        if(owned){
            let usize nominal=pending.cursor.aggregate.result.record;
            let usize destination=joins::record_target(ref pending.join,nominal);
            discard begin_conditional_record_call(s,p,signatures,ref pending.cursor,operand,bank,pending.join.mutable,destination)?;
            pending.scalar_active=true;
            return .ok(false);
        }
    }
    let usize register=if(owned){expression_work::prepared(operand)?}
        else{pending.cursor.names.registers[pending.cursor.aggregate.local]};
    let usize nominal=pending.cursor.aggregate.result.record;
    let usize ordinal=pending.cursor.aggregate.ordinal;
    let usize function=pending.cursor.names.function;
    let record_expressions::Value value=record_expressions::Value{.id=register-144,.owned=owned,.record=nominal,
        .ordinal=ordinal,.tag=0,.slots=[0;16],.depth=0};
    let lexer::State end=pending.cursor.aggregate.look;
    *s=end;
    if(record_expressions::whole(p,ref value)){
        discard joins::accept_record(p,ref mut pending.join,function,ref value,at)?;
        discard value_work::resume(ref mut pending.cursor,3,0,false)?;
    }else{
        let usize site=joins::record_site(p,ref mut pending.join,function,ref value,at)?;
        bank.clone=clone_work::join_into(register-144,nominal,ordinal,site,owned,at);
        record_work::begin_projection(record,nominal,at);
        pending.semantic_active=true;
    }
    return .ok(false);
}

fn Result<usize,errors::Error> begin_conditional_record_call(ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref value_work::State cursor,ref mut expression_work::State operand,
    ref mut expression_work::Bank bank,bool mutable,usize destination){
    let usize target=cursor.aggregate.target;
    let usize root=signatures.return_records[target] as usize-1;
    let usize site=if(destination<16 && p.records.records[destination] as usize==root){destination}
        else{record_results::destination(signatures,target,root,mutable,p,cursor.names.function,cursor.aggregate.call_name)?};
    let lexer::State open=cursor.aggregate.saved;
    let usize depth=cursor.child_depth+cursor.aggregate.result.groups;
    let expression_work::State started=expression_work::begin(depth,1,0);
    *operand=started;
    expression_work::captured_declaration(operand,bank,ref cursor.names,open,target,144+site,cursor.aggregate.original.begin,0,true);
    *s=open;
    return .ok(site);
}

// A discard and a void CALL use the same pinned operand as other statements.
fn u8 body_effect_kind(ref u8[] source,ref lexer::State s,ref locals::Table names,ref functions::Table signatures){
    if(word_is(source,s,b"_")){return 13;}
    if(!signatures.scalar_host_calls && output_source::candidate(source,s,names,signatures)){return 15;}
    if((s.kind!=2 && s.kind!=5) || locals::reserved(source[s.begin..s.end]) ||
        locals::find(source,names,s.begin,s.end)!=64){return 0;}
    let usize target=functions::find(source,signatures,s.begin,s.end);
    return if(target<signatures.count && signatures.return_types[target]==13){14}else{0};
}
fn Result<bool,errors::Error> advance_body_effect(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result,usize structure,
    ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(w.kind==15){return advance_output_effect(source,s,p,names,signatures,result,structure,flow,bank,w,meter,deadline,fuel);}
    if(w.lexing){
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{if(w.kind==13 || w.phase!=1){*s=lexer_work::observed(ref w.token);}return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(false);
    }
    if(w.phase==3){
        var usize unlimited=metadata_budget::unlimited();
        if(!advance_body_operand(source,signatures,p,s,names,flow,ref mut w.expression,bank,meter,result,structure,deadline,
            ref mut unlimited)?){return .ok(false);}
        let usize value=expression_work::prepared(ref w.expression)?;
        if(w.kind==13 && (value>=128 || !types::valid(p.types[value]))){return .err(errors::make(3,w.at));}
        discard take_slice_token(s,w,59,4)?;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(w.phase==0){
        discard metadata_budget::visit(fuel,deadline,0)?;
        if(w.kind==13 && (w.terminator!=59 || result==0)){return .err(errors::make(3,w.at));}
        discard take_slice_token(s,w,0,1)?;
        return .ok(false);
    }
    if(w.phase==1){
        if(w.kind==13){
            discard take_slice_token(s,w,61,2)?;
            return .ok(false);
        }
        let lexer::State name=w.start;
        if(s.kind!=40){return .err(errors::make(if(name.kind==2){3}else{2},w.at));}
        let usize target=functions::find(source,signatures,name.begin,name.end);
        if(w.terminator!=59 || result==0 || target>=signatures.count || signatures.return_types[target]!=13 ||
            locals::find(source,names,name.begin,name.end)!=64){return .err(errors::make(3,w.at));}
        let usize depth=w.depth;
        if(depth>signatures.semantic_depth){return .err(errors::make(4,w.at));}
        let usize at=w.at;
        w.expression=expression_work::begin(depth,1,0);
        expression_work::captured_declaration(ref mut w.expression,bank,names,*s,target,16,at,0,true);
        w.phase=3;
        return .ok(false);
    }
    if(w.phase==2){
        let usize depth=w.depth;
        w.expression=expression_work::begin(depth,1,0);
        w.phase=3;
        return .ok(false);
    }
    w.value=64;
    w.done=true;
    return .ok(true);
}
// A named image follows the same view ownership rules as the synchronous
// output operand. Keep the receiver, lookahead and endpoints in compile scratch.
fn Result<bool,errors::Error> advance_output_effect(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result,usize structure,
    ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 phase=w.phase;
    if(phase>=56 && phase<=77){
        discard advance_inferred_static(source,s,p,names,signatures,result,structure,flow,bank,w,meter,deadline,fuel)?;
        return .ok(false);
    }
    if(phase==16 || phase==17){
        return classify_output_atom(source,s,names,signatures,bank,w,meter,deadline,fuel);
    }
    if(w.lexing){
        discard metadata_budget::visit(fuel,deadline,s.begin)?;
        switch(lexer_work::advance(source,ref mut w.token,meter)){
            case .err(e):{*s=lexer_work::observed(ref w.token);return .err(e);}
            case .ok(done):{if(done){*s=lexer_work::prepared(ref w.token)?;w.lexing=false;}}
        };
        return .ok(false);
    }
    if(phase>=8 && phase<=13){
        return advance_native_output_view(source,s,p,names,signatures,result,structure,flow,bank,w,meter,deadline,fuel);
    }
    if(phase==14){
        if(!advance_body_operand(source,signatures,p,s,names,flow,ref mut w.expression,bank,meter,result,structure,deadline,fuel)?){
            return .ok(false);
        }
        w.phase=15;
        return .ok(false);
    }
    if(phase==4 || phase==5 || phase==6){
        // Classification is advisory. The two paid lookups mirror the
        // returned-view probe and the atom binding in the original path.
        if(phase!=4){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
        if(!argument_names::advance(source,ref names.begins,ref names.ends,names.count,
            ref mut bank.reference.name,meter)?){return .ok(false);}
        let usize local=bank.reference.name.result;
        if(phase==4 && !static_source::binding(names,local)){
            if(!arrays::binding(names,local) && !slices::binding(names,local)){
                if(local==64){
                    bank.route.scan=lexer_work::begin(*s);
                    w.phase=16;
                }else{w.phase=7;}
                return .ok(false);
            }
            let u8 access=output_source::access(source,s,names,p);
            bank.slice.capture=slice_capture::begin(*s,0,access,w.at);
            bank.slice.scan=lexer_work::begin(*s);
            w.phase=8;
            return .ok(false);
        }
        if(phase==6){
            let usize view=names.registers[local];
            bank.static_kind=static_source::kind(view);
            w.target=static_source::site(view);
            discard take_slice_token(s,w,0,58)?;
            return .ok(false);
        }
        if(phase==4 && w.depth>signatures.semantic_depth || phase==5 && (w.depth>32 || !signatures.literals.enabled)){
            return .err(errors::make(4,s.begin));
        }
        bank.reference.name=argument_names::begin(s.begin,s.end,64);
        w.phase=phase+1;
        return .ok(false);
    }
    if(phase==81){
        if(!byte_results::publish_advance(p,signatures,names,ref mut bank.slice.bytes,meter)?){return .ok(false);}
        w.phase=82;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(phase==0){
        discard metadata_budget::visit(fuel,deadline,0)?;
        if(!signatures.output || w.terminator!=59 || result==0){return .err(errors::make(3,w.at));}
        w.end=names.count;
        w.tag=1;
        discard take_slice_token(s,w,0,1)?;
    }else if(phase==1){discard take_slice_token(s,w,40,2)?;}
    else if(phase==2){
        if(!word_is(source,s,b"ref")){return .err(errors::make(2,s.begin));}
        discard take_slice_token(s,w,0,3)?;
    }else if(phase==3){
        if(s.kind==3 || s.kind==4 || s.kind==40){start_output_static(s,bank,w);}
        else if(word_is(source,s,b"text") || s.kind==5){
            bank.route.scan=lexer_work::begin(*s);
            w.phase=16;
        }else if(s.kind!=2 || word_is(source,s,b"ref")){w.phase=7;}
        else{
            bank.reference.name=argument_names::begin(s.begin,s.end,64);
            w.phase=4;
        }
    }else if(phase==7){
        w.expression=expression_work::begin(w.depth,1,0);
        let u8 access=output_source::access(source,s,names,p);
        let usize at=w.at;
        expression_work::output_slice(ref mut w.expression,bank,names,*s,access,at);
        w.phase=14;
    }else if(phase==15){
        let usize value=expression_work::prepared(ref w.expression)?;
        if(value<160 || value>=176){return .err(errors::make(3,w.at));}
        discard expression_work::names_into(bank,0,names)?;
        w.target=value-160;
        w.tag=2;
        discard take_slice_token(s,w,41,83)?;
    }else if(phase==80){
        if(bank.static_kind!=1){return .err(errors::make(3,w.start.begin));}
        if(w.pending!=0){
            bank.slice.bytes=byte_results::publish_begin(w.target,w.start.begin);
            w.phase=81;
        }else{discard take_slice_token(s,w,41,83)?;}
    }else if(phase==82){
        let usize at=w.start.begin;
        discard locals::declare(names,at,at,192+w.target,false)?;
        discard take_slice_token(s,w,41,83)?;
    }else if(phase==83){discard take_slice_token(s,w,59,84)?;}
    else if(phase==84){
        let usize at=w.start.begin;
        discard metadata_budget::visit(fuel,deadline,at)?;
        discard output_ir::emit(p,w.target,w.tag,at)?;
        w.phase=85;
    }else if(names.count>w.end){
        discard arrays::release_at(names,p,names.count-1,w.start.begin)?;
        names.count-=1;
    }else{w.value=64;w.done=true;}
    return .ok(w.done);
}

// Named native views use the same acquire/finalize kernels as CALL arguments.
fn void start_output_static(ref lexer::State s,ref mut expression_work::Bank bank,ref mut semantic_work::State w){
    bank.reference=reference_inference::begin(*s);
    bank.static_conversions=0;
    w.phase=56;
}
// Purely classify the atom. The selected parser retains the original token
// and owns its evaluation, including the qualifier and temporary owner.
fn Result<bool,errors::Error> classify_output_atom(ref u8[] source,ref lexer::State s,
    ref locals::Table names,ref functions::Table signatures,ref mut expression_work::Bank bank,
    ref mut semantic_work::State w,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(w.phase==16){
        let bool text=word_is(source,s,b"text");
        if(text){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
        if(!lexer_work::advance(source,ref mut bank.route.scan,meter)?){return .ok(false);}
        let lexer::State next=lexer_work::prepared(ref bank.route.scan)?;
        if(text && next.kind==58){start_output_static(s,bank,w);}
        else if(text){w.phase=7;}
        else if(next.kind!=40){w.phase=7;}
        else{
            bank.route=route_work::known_call(*s,next,w.depth);
            w.phase=17;
        }
        return .ok(false);
    }
    if(!route_work::advance(source,names,signatures,ref mut bank.route,meter)?){return .ok(false);}
    if(bank.route.local==64 && reference_calls::result(signatures,bank.route.target)){start_output_static(s,bank,w);}
    else{w.phase=7;}
    return .ok(false);
}

fn Result<bool,errors::Error> advance_native_output_view(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,u8 result,usize structure,
    ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State w,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 phase=w.phase;
    if(phase==8){
        if(lexer_work::advance(source,ref mut bank.slice.scan,meter)?){
            let lexer::State look=lexer_work::prepared(ref bank.slice.scan)?;
            if(look.kind==40){return .err(errors::make(3,s.begin));}
            w.phase=9;
        }
        return .ok(false);
    }
    if(phase==9 || phase==13){
        if(!slice_capture::advance(source,s,p,names,ref mut bank.slice.capture,meter)?){return .ok(false);}
        if(bank.slice.capture.root==16 && bank.slice.capture.parent==16){
            let usize value=bank.slice.capture.value;
            if(value<160 || value>=176){return .err(errors::make(3,w.at));}
            w.target=value-160;
            w.tag=2;
            if(phase==13){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
            discard take_slice_token(s,w,41,83)?;
        }else{
            bank.static_range=argument_work::begin(*s,3,12,0,names.function,w.at);
            bank.static_range.root=bank.slice.capture.root;
            bank.static_range.parent=bank.slice.capture.parent;
            bank.static_range.exclusive=bank.slice.capture.exclusive;
            w.phase=10;
        }
        return .ok(false);
    }
    if(phase==11){
        if(!advance_body_operand(source,signatures,p,s,names,flow,ref mut w.expression,bank,meter,result,structure,deadline,fuel)?){
            return .ok(false);
        }
        let usize value=expression_work::prepared(ref w.expression)?;
        discard argument_work::resume(ref mut bank.static_range,1,value)?;
        w.phase=10;
        return .ok(false);
    }
    // The old range runner paid once for each call to this kernel.
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    discard argument_work::advance(source,s,p,ref mut bank.static_range,meter)?;
    if(bank.static_range.request==1){
        w.expression=expression_work::begin(w.depth+1,1,12);
        w.phase=11;
    }else if(bank.static_range.request==2){
        bank.slice.capture=slice_capture::begin(*s,2,0,w.at);
        bank.slice.capture.root=bank.static_range.root;
        bank.slice.capture.parent=bank.static_range.parent;
        bank.slice.capture.lo=bank.static_range.lo;
        bank.slice.capture.hi=bank.static_range.hi;
        bank.slice.capture.exclusive=bank.static_range.exclusive;
        w.phase=13;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_effect(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref functions::Table signatures,ref mut loops::State flow,
    ref mut BodyProgress work,ref mut body_work::State cursor,ref mut expression_work::Bank bank,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    let u8 result=if(request==6){0}
        else if(reference_calls::result(signatures,work.function)){12}else{record_results::context(p,work.function)};
    if(work.phase!=45){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        work.semantic=semantic_work::begin(*s,body_effect_kind(source,s,names,signatures),0,59,0);
        work.phase=45;
        return .ok(false);
    }
    if(advance_body_effect(source,s,p,names,signatures,result,body_work::current(cursor).depth,flow,bank,
        ref mut work.semantic,meter,deadline,fuel)?){
        discard body_work::resume(cursor,request,64,false)?;
        work.phase=2;
    }
    return .ok(false);
}

fn bool conditional_control_statement(ref u8[] source,ref lexer::State s){
    return s.kind==123 || word_is(source,s,b"if") || word_is(source,s,b"while") || word_is(source,s,b"for") ||
        word_is(source,s,b"switch") || word_is(source,s,b"break") || word_is(source,s,b"continue");
}

// Keep the outer CALL and arm suspended while the statement's control frames
// and scalar operands advance in the same per-dispatch allowance.
fn Result<bool,errors::Error> advance_conditional_control(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut body_work::State cursor,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref usize[] record_widths,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    let usize depth=pending.cursor.child_depth;
    let u8 result=pending.cursor.result_type;
    if(!pending.control_active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let body_work::State started=body_work::statement(pending.cursor.child_structure);
        *cursor=started;
        pending.control_active=true;
        return .ok(false);
    }
    let u8 request=cursor.request;
    let u8 kind=if(request==1 || request==2 || request==6){
        if(pending.semantic_active){child.kind}
        else{conditional_control_statement_kind(source,s,p,signatures,ref pending.cursor,request)}
    }else{0};
    if(control_operand(request)){
        let ref mut expression_work::State operand=ref mut child.expression;
        if(!pending.scalar_active){
            if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
            let expression_work::State started=expression_work::begin(depth,1,if(request==10){0}else{2});
            *operand=started;
            pending.scalar_active=true;
            return .ok(false);
        }
        let usize structure=body_work::current(cursor).depth;
        if(advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,operand,bank,meter,
            if(request==7){0}else{result},structure,deadline,fuel)?){
            let usize value=expression_work::prepared(operand)?;
            discard body_work::resume(cursor,request,value,false)?;
            pending.scalar_active=false;
        }
    }else if(kind!=0){
        return advance_conditional_control_statement(source,s,p,signatures,flow,pending,cursor,child,bank,
            record,record_widths,meter,kind,deadline,fuel);
    }else if(request==9 || request==8 && (pending.control_post_phase!=0 ||
        conditional_scalar_target(source,s,ref pending.cursor.names))){
        return advance_conditional_post(source,s,p,signatures,flow,pending,cursor,child,bank,meter,deadline,fuel);
    }else if(request==1 || request==6 || request==8){
        return advance_rejected_statement(source,s,ref pending.cursor.names,signatures,cursor,meter,deadline,fuel);
    }else if(request!=0){
        return .err(errors::make(5,s.begin));
    }else if(body_work::advance_limited(source,s,p,ref mut pending.cursor.names,flow,cursor,meter,signatures.semantic_depth)?){
        let bool stopped=body_work::prepared(cursor)?;
        discard value_work::resume(ref mut pending.cursor,2,0,stopped)?;
        pending.control_active=false;
    }
    return .ok(false);
}

// Validate into private IR and rewind before the loop body. Replay later
// uses the same scalar store cursor, with the outer body token parked.
fn bool conditional_scalar_target(ref u8[] source,ref lexer::State s,ref locals::Table names){
    return grouped_scalar_candidate(source,s) || scalar_assignment_binding(source,s,names)!=64;
}
fn void start_conditional_scalar_target(ref mut semantic_work::State child){
    if(child.start.kind==40){
        child.phase=6;
        child.row=1;
    }
}
fn Result<bool,errors::Error> advance_conditional_post(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut body_work::State cursor,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    let usize structure=body_work::current(cursor).depth;
    let usize depth=pending.cursor.child_depth;
    let u8 phase=pending.control_post_phase;
    if(phase==0){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(request==8){
            discard metadata_budget::visit(fuel,deadline,s.begin)?;
            pending.control_post=post_start(p);
            *child=semantic_work::begin(*s,5,0,41,depth);
            start_conditional_scalar_target(child);
            pending.control_post_phase=1;
        }else{
            let usize at=body_work::current(cursor).c;
            discard metadata_budget::visit(fuel,deadline,at)?;
            let lexer::State first=source_context::state(source,ref signatures.context,at)?;
            pending.control_tail=*s;
            child.token=lexer_work::begin(first);
            pending.control_post_phase=3;
        }
        return .ok(false);
    }
    if(phase==3){
        if(!lexer_work::advance(source,ref mut child.token,meter)?){return .ok(false);}
        let lexer::State first=lexer_work::prepared(ref child.token)?;
        *s=first;
        if(!conditional_scalar_target(source,s,ref pending.cursor.names)){return .err(errors::make(5,first.begin));}
        let semantic_work::State started=semantic_work::begin(first,5,0,41,depth);
        *child=started;
        start_conditional_scalar_target(child);
        pending.control_post_phase=1;
        return .ok(false);
    }
    if(phase==2){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(rewind_post_batch(p,ref mut pending.control_post)){
            let usize binding=pending.control_post.binding;
            pending.control_post_phase=0;
            discard body_work::resume(cursor,8,binding,false)?;
        }
        return .ok(false);
    }
    if(!advance_conditional_assignment(source,s,p,signatures,flow,pending,child,bank,meter,0,structure,deadline,fuel)?){
        return .ok(false);
    }
    let usize binding=child.end;
    if(request==8){
        discard check_lowered_post(p,ref pending.cursor.names,ref pending.control_post,binding,child.at,deadline,fuel)?;
        pending.control_post.binding=binding;
        pending.control_post_phase=2;
    }else{
        *s=pending.control_tail;
        pending.control_post_phase=0;
        discard body_work::resume(cursor,9,binding,false)?;
    }
    return .ok(false);
}

fn u8 conditional_control_statement_kind(ref u8[] source,ref lexer::State s,ref ir::Program p,
    ref functions::Table signatures,ref value_work::State cursor,u8 request){
    if(request==2){return module_return_work_kind(signatures,p,cursor.names.function,cursor.result_type);}
    if(word_is(source,s,b"let") || word_is(source,s,b"var")){return 4;}
    if(conditional_scalar_target(source,s,ref cursor.names)){return 5;}
    if(request==1){
        let u8 assignment=conditional_named_assignment_kind(source,s,ref cursor.names);
        if(assignment!=0){return assignment;}
    }
    return body_effect_kind(source,s,ref cursor.names,signatures);
}
fn Result<bool,errors::Error> advance_conditional_control_statement(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut body_work::State cursor,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref usize[] record_widths,ref mut metadata_budget::State meter,
    u8 kind,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    let usize structure=body_work::current(cursor).depth;
    let u8 result=if(request==6){0}else{pending.cursor.result_type};
    if(!pending.semantic_active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let u8 tag=if(request==2){result}else{0};
        let semantic_work::State started=semantic_work::begin(*s,kind,tag,59,pending.cursor.child_depth);
        *child=started;
        if(kind==5){start_conditional_scalar_target(child);}
        pending.semantic_active=true;
        return .ok(false);
    }
    let bool done=if(request==2){
        advance_return_work(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,child,meter,deadline,fuel)?
    }else if(kind==4){
        advance_module_statement_work(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,
            child,record,record_widths,meter,deadline,fuel)?
    }else if(kind>=13 && kind<=15){
        advance_body_effect(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,child,meter,deadline,fuel)?
    }else{
        advance_conditional_assignment(source,s,p,signatures,flow,pending,child,bank,meter,result,structure,deadline,fuel)?
    };
    if(done){
        let usize value=if(kind==4){semantic_work::prepared(child)?}
            else if(kind==5){child.end}
            else{0};
        discard body_work::resume(cursor,request,value,child.stopped)?;
        pending.semantic_active=false;
    }
    return .ok(false);
}

// The nested expression has its own capture bank. Its token, frames and
// operands survive the Engine return while the original CALL stays suspended.
fn Result<bool,errors::Error> advance_conditional_scalar(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut expression_work::State scalar,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(!pending.scalar_active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let expression_work::State child=expression_work::begin(pending.cursor.child_depth,1,pending.cursor.expected);
        *scalar=child;
        pending.scalar_active=true;
        return .ok(false);
    }
    let u8 result=pending.cursor.result_type;
    let usize structure=pending.cursor.child_structure;
    if(advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,scalar,bank,meter,result,structure,deadline,fuel)?){
        let usize value=expression_work::prepared(scalar)?;
        let u8 request=pending.cursor.request;
        discard value_work::resume(ref mut pending.cursor,request,value,false)?;
        pending.scalar_active=false;
    }
    return .ok(false);
}

fn u8 conditional_grouped_assignment_kind(ref u8[] source,ref value_work::State cursor){
    let ref syntax_work::GroupedPlace plan=ref cursor.syntax.grouped_place;
    if(plan.indexed && grouped_assignment_binding(source,cursor,true)!=64){return 7;}
    if(plan.operation.kind!=0 && !plan.indexed && grouped_assignment_binding(source,cursor,false)!=64){return 9;}
    return if(source.len<=4096){5}else{0};
}

fn u8 conditional_named_assignment_kind(ref u8[] source,ref lexer::State token,ref locals::Table names){
    let usize binding=mutable_assignment_binding(source,token,names);
    if(arrays::binding(names,binding) || slices::binding(names,binding)){return 6;}
    return if(record_values::binding(names,binding)){8}else{0};
}

fn Result<bool,errors::Error> advance_conditional_semantic(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref usize[] record_widths,ref mut metadata_budget::State meter,u8 kind,usize deadline,ref mut usize fuel){
    let u8 result=pending.cursor.result_type;
    let usize depth=pending.cursor.child_depth;
    let usize structure=pending.cursor.child_structure;
    if(!pending.semantic_active){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(structure>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
        let semantic_work::State started=semantic_work::begin(*s,kind,if(kind>=4){0}else{result},59,depth);
        *child=started;
        if(kind==7){discard begin_grouped_conditional_array_target(source,s,p,ref pending.cursor,child)?;}
        if(kind==9){discard begin_grouped_conditional_record_path(source,s,p,pending,child)?;}
        if(kind==5){start_conditional_scalar_target(child);}
        pending.semantic_active=true;
        return .ok(false);
    }
    let bool done=if(kind==4){
        advance_module_statement_work(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,
            child,record,record_widths,meter,deadline,fuel)?
    }else if(kind>=13 && kind<=15){
        advance_body_effect(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,child,meter,deadline,fuel)?
    }else if(kind>=5 && kind<=9){
        advance_conditional_assignment(source,s,p,signatures,flow,pending,child,bank,meter,result,structure,deadline,fuel)?
    }else{
        advance_return_work(source,s,p,ref mut pending.cursor.names,signatures,result,structure,flow,bank,child,meter,deadline,fuel)?
    };
    if(done){
        discard value_work::resume(ref mut pending.cursor,2,0,child.stopped)?;
        pending.semantic_active=false;
    }
    return .ok(false);
}

// The lexer and RHS survive each dispatch. The saved LOAD precedes RHS
// lowering, and the statement commits only after the terminator is consumed.
fn Result<bool,errors::Error> advance_conditional_assignment(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    u8 result,usize structure,usize deadline,ref mut usize fuel){
    if(child.kind>=6 && (child.phase==0 || child.phase>=8)){
        return advance_conditional_place_target(source,s,p,signatures,flow,pending,child,bank,meter,deadline,fuel);
    }
    if(child.phase==2){
        if(!advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,ref mut child.expression,bank,
            meter,result,structure,deadline,fuel)?){return .ok(false);}
        let usize value=expression_work::prepared(ref child.expression)?;
        if(p.types[value]!=pending.store.tag){return .err(errors::make(3,pending.store.at));}
        if(s.kind!=child.terminator){return .err(errors::make(2,s.begin));}
        child.token=lexer_work::begin(*s);
        child.phase=3;
        return .ok(false);
    }
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    if(child.phase==5){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize depth=pending.cursor.child_depth;
        let usize value=statement(source,s,p,ref mut pending.cursor.names,signatures,child.terminator,result,depth,structure,flow,deadline,fuel)?;
        if(child.kind==5){child.end=value;}
        return .ok(true);
    }
    if(child.phase==4){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize value=expression_work::prepared(ref child.expression)?;
        if(child.kind>=6){
            discard finish_conditional_place_store(p,pending,child,value)?;
        }else{discard emit_scalar_store(p,ref pending.store,child.value,value)?;}
        return .ok(true);
    }
    if(!lexer_work::advance(source,ref mut child.token,meter)?){return .ok(false);}
    let lexer::State next=lexer_work::prepared(ref child.token)?;
    if(child.phase>=6){
        return advance_conditional_assignment_target(source,p,pending,child,next);
    }
    if(child.phase==0){
        if(!lexer::assignment(next.kind)){
            // Leave the original token intact for non-assignment diagnostics.
            child.phase=5;
            return .ok(false);
        }
        let usize binding=scalar_assignment_binding(source,s,ref pending.cursor.names);
        child.end=binding;
        let usize slot=pending.cursor.names.registers[binding];
        return prepare_conditional_store(p,pending,child,next,slot,s.begin);
    }
    let u8 phase=child.phase;
    *s=next;
    if(phase==1){
        let ScalarStore store=pending.store;
        child.value=load_scalar_store(p,store)?;
        child.expression=expression_work::begin(child.depth,1,store.tag);
        child.phase=2;
    }else{child.phase=4;}
    return .ok(false);
}

fn usize grouped_assignment_binding(ref u8[] source,ref value_work::State cursor,bool indexed){
    let ref syntax_work::GroupedPlace plan=ref cursor.syntax.grouped_place;
    let usize binding=locals::find(source,ref cursor.names,plan.root_begin,plan.root_end);
    let bool matched=if(indexed){arrays::binding(ref cursor.names,binding) || slices::binding(ref cursor.names,binding)}
        else{record_values::binding(ref cursor.names,binding)};
    return if(matched && cursor.names.mutable[binding]){binding}else{64};
}

fn Result<usize,errors::Error> begin_grouped_conditional_array_target(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref value_work::State cursor,ref mut semantic_work::State child){
    let ref syntax_work::GroupedPlace plan=ref cursor.syntax.grouped_place;
    let usize binding=grouped_assignment_binding(source,cursor,true);
    let bool slice=slices::binding(ref cursor.names,binding);
    let usize root=cursor.names.registers[binding]-if(slice){160}else{128};
    if(cursor.result_type==0 || !conditional_index_writable(p,ref cursor.names,root,slice)){
        return .err(errors::make(3,plan.root_begin));
    }
    child.mutable=slice;
    child.at=plan.root_begin;
    child.begin=plan.operand.begin;
    child.end=root;
    child.expression=expression_work::begin(child.depth+1,1,12);
    child.phase=9;
    *s=plan.operand;
    return .ok(0);
}

// Keep the selected place live through RHS evaluation. Lexing the operator
// and selecting the destination use separate dispatches.
fn Result<bool,errors::Error> advance_conditional_place_target(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(child.phase>=18){
        return advance_conditional_record_value(source,s,p,signatures,flow,pending,child,bank,meter,deadline,fuel);
    }
    if(child.phase==13 || child.phase==14){
        return advance_conditional_record_path(source,s,p,signatures,pending,child,meter,deadline,fuel);
    }
    if(child.phase==15 || child.phase==16){
        return advance_conditional_record_select(s,p,signatures,pending,child,bank,meter);
    }
    if(child.phase==9){
        if(!advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,ref mut child.expression,bank,
            meter,pending.cursor.result_type,pending.cursor.child_structure,deadline,fuel)?){return .ok(false);}
        let usize index=expression_work::prepared(ref child.expression)?;
        if(p.types[index]!=12){return .err(errors::make(3,child.at));}
        if(s.kind!=93){return .err(errors::make(2,s.begin));}
        child.target=index;
        if(child.kind==7){
            let ref syntax_work::GroupedPlace plan=ref pending.cursor.syntax.grouped_place;
            if(s.begin!=plan.close){return .err(errors::make(2,s.begin));}
            let lexer::State operation=plan.operation;
            return prepare_conditional_index_operator(s,p,pending,child,operation,true);
        }
        child.token=lexer_work::begin(*s);
        child.phase=10;
        return .ok(false);
    }
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    if(child.phase==12){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(child.kind>=8){
            let u8 kind=if(pending.store.tag==0){4}else{2};
            let usize root=pending.store.slot;
            let usize nominal=if(kind==4){child.begin}else{0};
            if(pending.store.operation!=0 && !types::integer(pending.store.tag)){
                return .err(errors::make(3,pending.store.operation_at));
            }
            pending.record_place=destinations::begin(kind,root,child.target,nominal,child.at);
            pending.record_proof=destination_records::begin(kind,root,nominal,child.target,child.at);
            child.phase=15;
            return .ok(false);
        }
        return select_conditional_place(p,pending,child);
    }
    if(!lexer_work::advance(source,ref mut child.token,meter)?){return .ok(false);}
    let lexer::State next=lexer_work::prepared(ref child.token)?;
    if(child.phase==0){
        if(child.kind==8){return begin_conditional_record_path(source,s,p,pending,child,next);}
        let usize binding=mutable_assignment_binding(source,s,ref pending.cursor.names);
        let bool slice=slices::binding(ref pending.cursor.names,binding);
        if(next.kind!=91){
            if(slice){return .err(errors::make(3,child.at));}
            child.phase=5;
            return .ok(false);
        }
        let usize root=pending.cursor.names.registers[binding]-if(slice){160}else{128};
        if(pending.cursor.result_type==0 || !conditional_index_writable(p,ref pending.cursor.names,root,slice)){
            return .err(errors::make(3,child.at));
        }
        child.mutable=slice;
        child.end=root;
        child.token=lexer_work::begin(next);
        child.phase=8;
        return .ok(false);
    }
    let u8 phase=child.phase;
    *s=next;
    if(phase==8){
        child.begin=next.begin;
        child.expression=expression_work::begin(child.depth+1,1,12);
        child.phase=9;
    }else if(phase==10){
        return prepare_conditional_index_operator(s,p,pending,child,next,false);
    }else{child.phase=12;}
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_record_select(ref lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut ConditionalArgument pending,ref mut semantic_work::State child,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    if(child.phase==15 && pending.record_place.request!=0){
        if(destination_records::advance(p,ref mut pending.record_proof,meter)?){
            discard destinations::resume(ref mut pending.record_place)?;
        }
        return .ok(false);
    }
    if(child.phase==15){
        var destinations::State selected=pending.record_place;
        let bool done=destinations::advance(p,ref mut pending.cursor.names,ref mut selected,meter)?;
        pending.record_place=selected;
        if(done){child.phase=16;}
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let usize place=destinations::prepared(ref pending.record_place)?;
    child.pending=place;
    let ScalarStore store=pending.store;
    if(store.tag==0){
        if(child.depth>signatures.semantic_depth){return .err(errors::make(4,child.at));}
        bank.aggregate=aggregate_work::grouped_child(*s,child.depth);
        child.phase=18;
        child.lexing=false;
    }else{
        child.value=if(store.operation==0){128}
            else{record_places::read_prepared(p,place,ref pending.record_proof,store.operation_at)?};
        child.expression=expression_work::begin(child.depth,1,store.tag);
        child.phase=2;
    }
    return .ok(false);
}

fn bool conditional_index_writable(ref ir::Program p,ref locals::Table names,usize site,bool slice){
    return if(slice){ir::exclusive(p,site)}else{!slices::borrowed(names,p,site)};
}
fn Result<bool,errors::Error> begin_conditional_record_path(ref u8[] source,ref mut lexer::State s,ref ir::Program p,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,lexer::State next){
    if(next.kind!=46 && next.kind!=61){child.phase=5;return .ok(false);}
    let usize binding=mutable_assignment_binding(source,s,ref pending.cursor.names);
    let usize root=pending.cursor.names.registers[binding]-144;
    if(pending.cursor.result_type==0 || root>=p.records.count || !p.records.mutable[root]){
        return .err(errors::make(3,child.at));
    }
    let usize nominal=p.records.records[root] as usize;
    child.end=root;
    if(next.kind==61){
        child.begin=nominal;
        return prepare_conditional_place_operator(s,pending,child,next,0,true);
    }
    pending.field_path=record_path::begin_path(nominal,child.at);
    child.phase=13;
    *s=next;
    return .ok(false);
}

fn Result<usize,errors::Error> begin_grouped_conditional_record_path(ref u8[] source,ref mut lexer::State s,ref ir::Program p,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child){
    let usize binding=grouped_assignment_binding(source,ref pending.cursor,false);
    let usize root=pending.cursor.names.registers[binding]-144;
    let usize at=pending.cursor.syntax.grouped_place.root_begin;
    if(pending.cursor.result_type==0){return .err(errors::make(3,at));}
    let usize nominal=p.records.records[root] as usize;
    child.at=at;
    child.end=root;
    if(pending.cursor.syntax.grouped_place.field_count==0){
        child.begin=nominal;
        let lexer::State operation=pending.cursor.syntax.grouped_place.operation;
        discard prepare_conditional_place_operator(s,pending,child,operation,0,true)?;
        return .ok(0);
    }
    let syntax_work::FieldSpan field=syntax_work::grouped_field(ref pending.cursor.syntax.grouped_place,0);
    let record_values::Leaf parent=record_values::Leaf{.ordinal=0,.tag=0,.record=nominal};
    pending.field_path=record_path::begin_project(parent,field.begin,field.end);
    child.phase=13;
    return .ok(0);
}

fn Result<bool,errors::Error> advance_conditional_record_path(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref functions::Table signatures,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    discard metadata_budget::visit(fuel,deadline,s.begin)?;
    if(child.phase==13){
        if(record_path::advance(source,s,p,ref signatures.context,ref mut pending.field_path,meter)?){child.phase=14;}
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let record_values::Leaf leaf=record_path::prepared(ref pending.field_path)?;
    if(child.kind==9){
        return advance_grouped_conditional_record_path(s,pending,child,leaf);
    }
    child.target=leaf.ordinal;
    child.begin=leaf.record;
    let lexer::State operation=*s;
    return prepare_conditional_place_operator(s,pending,child,operation,leaf.tag,true);
}

fn Result<bool,errors::Error> advance_grouped_conditional_record_path(ref mut lexer::State s,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,record_values::Leaf leaf){
    let usize row=child.row+1;
    if(row<pending.cursor.syntax.grouped_place.field_count){
        let syntax_work::FieldSpan field=syntax_work::grouped_field(ref pending.cursor.syntax.grouped_place,row);
        pending.field_path=record_path::begin_project(leaf,field.begin,field.end);
        child.row=row;
        child.phase=13;
        return .ok(false);
    }
    child.target=leaf.ordinal;
    child.begin=leaf.record;
    let lexer::State operation=pending.cursor.syntax.grouped_place.operation;
    return prepare_conditional_place_operator(s,pending,child,operation,leaf.tag,true);
}

// Keep the destination selected across RHS lookup and terminator validation.
fn Result<bool,errors::Error> advance_conditional_record_value(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(child.phase==31){
        if(destination_records::advance(p,ref mut pending.record_proof,meter)?){child.phase=32;}
        return .ok(false);
    }
    // This step only continues the shape proof charged by phase 21.
    if(child.phase!=32){discard metadata_budget::visit(fuel,deadline,s.begin)?;}
    if(child.phase==23 || child.phase==24){
        return advance_conditional_record_operand(source,s,p,signatures,flow,pending,child,bank,meter,deadline,fuel);
    }
    if(child.phase==18){
        if(aggregate_work::advance(source,p,ref pending.cursor.names,signatures,ref mut bank.aggregate,meter)?){child.phase=19;}
        return .ok(false);
    }
    if(child.phase==20){
        if(lexer_work::advance(source,ref mut child.token,meter)?){
            *s=lexer_work::prepared(ref child.token)?;
            child.phase=if(pending.record_rhs.id==16 && child.lexing){28}else{21};
        }
        return .ok(false);
    }
    if(child.phase==27 || child.phase==30){
        if(!aggregate_work::advance(source,p,ref pending.cursor.names,signatures,ref mut bank.aggregate,meter)?){return .ok(false);}
        let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
        if(child.phase==30){pending.record_rhs.id=bank.clone.source;pending.record_rhs.owned=true;}
        pending.record_rhs.ordinal=part.ordinal;
        pending.record_rhs.record=part.record;
        pending.record_rhs.tag=part.tag;
        let lexer::State end=bank.aggregate.look;
        *s=end;
        return prepare_conditional_record_end(s,pending,child);
    }
    if(child.phase==28){
        if(advance_literal_copy(p,ref mut pending.record_leaves,bank,meter)?){child.phase=29;}
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(child.phase==21 || child.phase==29 || child.phase==32){
        let usize root=pending.store.slot;let usize at=child.at;
        let record_values::Leaf target=record_values::Leaf{.ordinal=child.target,.tag=0,.record=child.begin};
        if(child.phase==29){
            let usize first=clone_work::prepared(ref bank.clone)?;
            discard aggregate_stores::replace_selected_record(p,ref mut pending.cursor.names,child.pending,root,target,first,at)?;
            return .ok(true);
        }
        let record_expressions::Value value=pending.record_rhs;
        if(child.phase==21){
            if(value.owned && (value.id==root || value.id==16)){return .err(errors::make(3,at));}
            discard destination_records::begin_store(p,ref mut pending.record_proof,value.id,value.ordinal)?;
            child.phase=31;
            return .ok(false);
        }
        discard destination_records::prepared(ref pending.record_proof)?;
        discard aggregate_stores::store_selected_record(p,ref mut pending.cursor.names,child.pending,root,target,
            value.id,value.ordinal,value.owned,at)?;
        return .ok(true);
    }
    if(child.phase==19){
        let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
        return start_conditional_record_operand(s,p,signatures,pending,child,bank,plan);
    }
    return .err(errors::make(5,child.at));
}

fn Result<bool,errors::Error> prepare_conditional_record_end(ref lexer::State s,ref ConditionalArgument pending,
    ref mut semantic_work::State child){
    if(pending.record_rhs.tag!=0 || pending.record_rhs.record!=child.begin){return .err(errors::make(3,child.at));}
    if(s.kind!=59){return .err(errors::make(2,s.begin));}
    child.token=lexer_work::begin(*s);
    child.phase=20;
    return .ok(false);
}

fn Result<bool,errors::Error> start_conditional_record_operand(ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut ConditionalArgument pending,ref mut semantic_work::State child,
    ref mut expression_work::Bank bank,aggregate_work::Plan plan){
    let usize depth=child.depth+plan.groups;
    let usize at=child.at;
    pending.record_rhs=record_expressions::Value{.id=16,.owned=false,.record=plan.record,.ordinal=0,.tag=0,.slots=[0;16],.depth=depth};
    if(plan.kind==9){child.phase=26;return .ok(false);}
    if(plan.kind==0){
        let usize invalid=if(bank.aggregate.phase==0){bank.aggregate.look.begin}else{bank.aggregate.query.begin};
        return .err(errors::make(3,invalid));
    }
    if(plan.kind==2){
        let usize id=pending.cursor.names.registers[bank.aggregate.local]-144;
        if(id>=16 || id>=p.records.count || p.record_functions[id] as usize!=pending.cursor.names.function){return .err(errors::make(3,at));}
        pending.record_rhs.id=id;
        let lexer::State tail=bank.aggregate.look;
        bank.aggregate=aggregate_work::child_projection(tail,p.records.records[id] as usize,at,plan.groups);
        child.phase=27;
        return .ok(false);
    }
    child.expression=expression_work::begin(depth,1,0);
    if(plan.kind==7){
        let usize base=child.depth;
        discard expression_work::start_record_field_literal(s,bank,ref mut child.expression,base,at,34)?;
        child.phase=24;
        return .ok(false);
    }
    let usize target=bank.aggregate.target;
    let usize nominal=signatures.return_records[target] as usize-1;
    let usize id=record_results::destination(signatures,target,nominal,false,p,pending.cursor.names.function,bank.aggregate.query.begin)?;
    pending.record_rhs.id=id;
    pending.record_rhs.owned=true;
    pending.record_rhs.record=nominal;
    child.row=plan.groups;
    let lexer::State open=bank.aggregate.saved;
    *s=open;
    expression_work::captured_declaration(ref mut child.expression,bank,ref pending.cursor.names,open,target,144+id,at,depth,true);
    child.phase=23;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_record_operand(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut loops::State flow,ref mut ConditionalArgument pending,ref mut semantic_work::State child,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(!advance_body_operand(source,signatures,p,s,ref pending.cursor.names,flow,ref mut child.expression,bank,meter,
        pending.cursor.result_type,pending.cursor.child_structure,deadline,fuel)?){return .ok(false);}
    let usize value=expression_work::prepared(ref child.expression)?;
    if(child.phase==23){
        if(value!=144+pending.record_rhs.id){return .err(errors::make(5,child.at));}
        bank.aggregate=aggregate_work::child_projection(*s,pending.record_rhs.record,child.at,child.row);
        child.phase=27;
        return .ok(false);
    }else{
        if(value!=16){return .err(errors::make(5,child.at));}
        let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
        pending.record_rhs.record=part.record;
        pending.record_rhs.ordinal=part.ordinal;
        pending.record_rhs.tag=part.tag;
        pending.record_leaves=aggregate_leaves::begin(part.record,child.at);
        bank.clone=clone_work::begin(6,16,part.record,part.ordinal,0,0,false,false,child.at,child.at);
        child.lexing=true;
    }
    return prepare_conditional_record_end(s,pending,child);
}

fn Result<bool,errors::Error> prepare_conditional_index_operator(ref mut lexer::State s,ref ir::Program p,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,lexer::State token,bool grouped){
    let u8 tag=if(child.mutable){ir::slice_element(p,child.end,child.at)?}else{p.arrays.elements[child.end]};
    return prepare_conditional_place_operator(s,pending,child,token,tag,grouped);
}

fn Result<bool,errors::Error> prepare_conditional_place_operator(ref mut lexer::State s,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,lexer::State token,u8 tag,bool check_compound){
    if(!lexer::assignment(token.kind)){return .err(errors::make(2,token.begin));}
    let u8 operation=places::compound(token.kind);
    if(check_compound && operation!=0 && !types::integer(tag)){return .err(errors::make(3,token.begin));}
    pending.store=ScalarStore{.slot=child.end,.at=child.at,.operation_at=token.begin,.operation=operation,.tag=tag};
    child.token=lexer_work::begin(token);
    child.phase=11;
    *s=token;
    return .ok(false);
}

fn Result<bool,errors::Error> select_conditional_place(ref mut ir::Program p,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child){
    let ScalarStore store=pending.store;
    if(store.operation!=0 && !types::integer(store.tag)){return .err(errors::make(3,store.operation_at));}
    let usize place=if(child.mutable){places::slice(p,ref mut pending.cursor.names,store.slot,child.target,store.at)?}
        else{places::select(p,ref mut pending.cursor.names,store.slot,child.target,child.begin)?};
    child.pending=place;
    child.value=if(store.operation==0){128}
        else if(child.mutable){slice_places::read(p,place,store.slot,store.operation_at)?}
        else{ir::place_read(p,place,store.slot,store.operation_at)?};
    child.expression=expression_work::begin(child.depth,1,store.tag);
    child.phase=2;
    return .ok(false);
}

fn Result<usize,errors::Error> finish_conditional_place_store(ref mut ir::Program p,
    ref mut ConditionalArgument pending,ref semantic_work::State child,usize operand){
    let ScalarStore store=pending.store;
    let usize value=if(store.operation==0){operand}else{ir::emit(p,store.operation,child.value,operand,store.operation_at)?};
    let usize place=child.pending;
    if(child.kind>=8){discard record_places::store_prepared(p,place,ref pending.record_proof,value,store.operation_at)?;}
    else if(child.mutable){discard slice_places::store(p,place,store.slot,value,store.operation_at)?;}
    else{discard ir::place_store(p,place,store.slot,value,store.operation_at)?;}
    return places::end(p,ref mut pending.cursor.names,place,store.operation_at);
}

// A grouped name is resolved without changing the lexer until its operator
// is known. Selectors keep the original grouped-place path and diagnostics.
fn Result<bool,errors::Error> advance_conditional_assignment_target(ref u8[] source,
    ref ir::Program p,ref mut ConditionalArgument pending,ref mut semantic_work::State child,lexer::State next){
    if(child.phase==6){
        if(next.kind==40){
            if(child.row==32){return .err(errors::make(4,next.begin));}
            child.row+=1;
        }else{
            let usize binding=scalar_assignment_binding(source,ref next,ref pending.cursor.names);
            if(binding==64){child.phase=5;return .ok(false);}
            child.end=binding;
            child.target=pending.cursor.names.registers[binding];
            child.begin=next.begin;
            child.phase=7;
        }
    }else if(child.row!=0){
        if(next.kind!=41){child.phase=5;return .ok(false);}
        child.row-=1;
    }else{
        if(!lexer::assignment(next.kind)){child.phase=5;return .ok(false);}
        let usize slot=child.target;
        let usize at=child.begin;
        return prepare_conditional_store(p,pending,child,next,slot,at);
    }
    child.token=lexer_work::begin(next);
    return .ok(false);
}

fn Result<bool,errors::Error> prepare_conditional_store(ref ir::Program p,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,lexer::State operation,usize slot,usize at){
    pending.store=scalar_store(operation,p,slot,at)?;
    child.token=lexer_work::begin(operation);
    child.phase=1;
    return .ok(false);
}

fn Result<usize,errors::Error> finish_conditional_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut expression_work::Bank bank,ref mut expression_work::State expression,
    ref mut ConditionalArgument pending,usize record,usize at,usize groups,usize deadline,ref mut usize fuel){
    let u8 kind=if(record!=0){3}else{2};
    if(value_work::prepared(ref pending.cursor)? || pending.join.kind!=kind){return .err(errors::make(3,at));}
    var usize encoded=joins::finish(p,ref pending.join,at)?;
    var locals::Table active=locals::empty();
    discard expression_work::names_into(bank,expression.used-1,ref mut active)?;
    if(record!=0){
        let record_expressions::Value value=finish_record_conditional(source,s,p,signatures,encoded-144,at,groups,0,deadline,fuel)?;
        if(value.tag!=0 || value.record!=record-1 || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
        encoded=144+record_expressions::materialize(p,active.function,ref value,false,at)?;
    }else{
        discard close_value_groups(source,s,groups,deadline,fuel)?;
        if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
    }
    discard locals::declare(ref mut active,at,at,encoded,false)?;
    expression_work::resume_conditional(expression);
    pending.active=false;
    return expression_work::captured_argument(expression,bank,ref active,encoded,false);
}

// The declaration retains its field cursor while the shared conditional driver
// lowers the join. Its owned result then follows the ordinary field-copy path.
fn Result<bool,errors::Error> advance_record_child_join(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,ref mut loops::State flow,
    ref body_work::State body,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut semantic_work::State semantic,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,ref mut expression_work::Bank scalar_bank,
    ref mut record_work::Declaration child_record,ref mut body_work::State control_cursor,ref usize[] record_widths,
    ref mut metadata_budget::State meter,usize deadline){
    let bool captured=expression_work::record_conditional_pending(ref semantic.expression);
    let usize at=if(captured){bank.record.fields.at}else{record.fields.at};
    let usize groups=if(captured){bank.aggregate.result.groups}else{record.child_groups};
    if(!pending.active){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        if(captured){
            discard begin_captured_record_child_join(names,bank,ref semantic.expression,pending,groups)?;
        }else{
            let usize depth=record.fields.depth+1+groups;
            let usize structure=body_work::current(body).depth;
            let u8 result=if(body.request==6){0}
                else if(reference_calls::result(signatures,names.function)){12}
                else{record_results::context(p,names.function)};
            pending.cursor=value_work::begin(names,depth,structure,result);
        }
        pending.join=joins::empty(0,false);
        *s=bank.aggregate.look;
        pending.active=true;
        return .ok(false);
    }
    if(pending.cursor.done){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        if(value_work::prepared(ref pending.cursor)? || pending.join.kind!=3){return .err(errors::make(3,at));}
        let usize id=joins::finish(p,ref pending.join,at)?-144;
        bank.clone.source=id;
        bank.aggregate=aggregate_work::child_projection(*s,p.records.records[id] as usize,at,groups);
        if(captured){
            bank.record.child_owned=true;
            bank.record.child_phase=3;
            semantic.expression.waiting=false;
            semantic.expression.request=0;
            if(semantic.request==1){discard semantic_work::continue_operand(semantic)?;}
        }else{
            record.child_owned=true;
            record.child_phase=3;
        }
        pending.active=false;
        return .ok(false);
    }
    var usize fuel=metadata_budget::unlimited();
    return advance_conditional_children(source,s,p,signatures,flow,pending,child,scalar_bank,
        child_record,control_cursor,record_widths,meter,deadline,ref mut fuel);
}

fn Result<usize,errors::Error> begin_captured_record_child_join(ref locals::Table names,
    ref expression_work::Bank bank,ref expression_work::State expression,ref mut ConditionalArgument pending,usize groups){
    let expression_work::Frame frame=expression_work::current(expression);
    let usize environment=if(frame.kind==123){frame.environment}else{expression.used-1};
    var locals::Table active=locals::snapshot(names);
    if(environment!=34){discard expression_work::names_into(bank,environment,ref mut active)?;}
    let usize depth=bank.record.fields.depth+1+groups;
    pending.cursor=value_work::begin(ref active,depth,frame.at,frame.operation);
    return .ok(0);
}

// A child receives its own scratch while the parent retains its live branch,
// constructor fields, lexical captures and expression continuation.
pub struct ConditionalLevel {
    ConditionalArgument condition; semantic_work::State child; expression_work::Bank bank;
    record_work::Declaration record; body_work::State control;
}
pub resource ConditionalSlot { vec::Vec<ConditionalLevel> level; cleanup { } }
pub fn usize conditional_level_capacity(){return 32;}
@link_name("bc_runtime_engine_reserve_conditional_level")
@ffi_borrow(level)
unsafe extern C fn u32 reserve_conditional_level_raw(ptr mut void level);
@link_name("bc_runtime_engine_clear_conditional_slot")
@ffi_borrow(slot)
unsafe extern C fn usize clear_conditional_slot_raw(ptr mut void slot,usize cleared);
@link_name("bc_runtime_engine_seed_conditional_slot")
@ffi_borrow(slot) @ffi_borrow(cursor) @ffi_borrow(join)
unsafe extern C fn void seed_conditional_slot_raw(ptr mut void slot,ptr void cursor,ptr void join,
    usize at,usize depth,usize structure,u8 phase,u8 metered);

pub fn Result<ConditionalSlot,u8> reserve_conditional_level(){
    var vec::Vec<ConditionalLevel> level=vec::empty<ConditionalLevel>();
    if(unsafe{reserve_conditional_level_raw(ref mut level as ptr mut void)}!=0){return .err(6);}
    return .ok(ConditionalSlot{.level=level});
}
pub fn usize clear_conditional_slot(ref mut ConditionalSlot slot,usize cleared){
    return unsafe{clear_conditional_slot_raw(slot as ptr mut void,cleared)};
}
fn bool nested_condition_requested(ref ConditionalArgument parent,ref semantic_work::State child,
    ref record_work::Declaration record){
    return parent.active && (child.phase==26 && (child.kind==8 || child.kind==9) ||
        record.child_phase==12 || expression_work::record_conditional_pending(ref child.expression) ||
        expression_work::scalar_conditional_pending(ref child.expression));
}
pub fn bool needs_conditional_slot(ref BodyProgress progress,ref ConditionalArgument parent,
    ref semantic_work::State child,ref record_work::Declaration record,ref vec::Vec<ConditionalSlot> levels){
    let usize depth=progress.conditional_depth;
    if(progress.conditional_result!=16 || depth>=conditional_level_capacity() || depth>vec::len<ConditionalSlot>(levels)){
        return false;
    }
    if(depth==0){return nested_condition_requested(parent,child,record);}
    let ref ConditionalSlot slot=vec::at<ConditionalSlot>(levels,depth-1);
    let ref ConditionalLevel level=vec::at<ConditionalLevel>(ref slot.level,0);
    return nested_condition_requested(ref level.condition,ref level.child,ref level.record);
}
struct NestedConditionHead { locals::Table names; lexer::State token; usize at; usize depth; usize structure; u8 result; u8 context; bool scalar; bool metered; bool utf8; }
fn Result<NestedConditionHead,errors::Error> nested_condition_head(ref ConditionalArgument parent,
    ref semantic_work::State child,ref expression_work::Bank bank,ref record_work::Declaration record,ref lexer::State s){
    if(expression_work::scalar_conditional_pending(ref child.expression)){
        let expression_work::Frame frame=expression_work::current(ref child.expression);
        let locals::Table active=scalar_condition_names(ref parent.cursor.names,ref child.expression,bank)?;
        let bool utf8=expression_work::utf8_conditional_pending(ref child.expression);
        let usize depth=frame.depth+if(utf8){frame.arity}else{0};
        let usize at=if(utf8){frame.operand_at}else{s.begin};
        return .ok(NestedConditionHead{.names=active,.token=*s,.at=at,.depth=depth,.structure=frame.at,
            .result=frame.operation,.context=frame.context,.scalar=true,.metered=parent.operand_fuel && parent.operand_phase!=6 && child.kind!=13 && child.kind!=14,.utf8=utf8});
    }
    var locals::Table active=locals::snapshot(ref parent.cursor.names);
    let bool captured=expression_work::record_conditional_pending(ref child.expression);
    let usize groups=bank.aggregate.result.groups;
    let lexer::State token=bank.aggregate.look;
    if(child.phase==26 && (child.kind==8 || child.kind==9)){
        return .ok(NestedConditionHead{.names=active,.token=token,.at=child.at,.depth=child.depth+groups,
            .structure=parent.cursor.child_structure,.result=parent.cursor.result_type,.context=0,.scalar=false,.metered=false,.utf8=false});
    }
    if(captured){
        let expression_work::Frame frame=expression_work::current(ref child.expression);
        let usize environment=if(frame.kind==123){frame.environment}else{child.expression.used-1};
        if(environment!=34){discard expression_work::names_into(bank,environment,ref mut active)?;}
        return .ok(NestedConditionHead{.names=active,.token=token,.at=token.begin,.depth=bank.record.fields.depth+1+groups,
            .structure=frame.at,.result=frame.operation,.context=0,.scalar=false,.metered=false,.utf8=false});
    }
    return .ok(NestedConditionHead{.names=active,.token=token,.at=token.begin,.depth=record.fields.depth+1+groups,
        .structure=parent.cursor.child_structure,.result=parent.cursor.result_type,.context=0,.scalar=false,.metered=false,.utf8=false});
}
fn Result<bool,errors::Error> start_nested_condition(ref mut lexer::State s,ref mut BodyProgress progress,
    ref mut vec::Vec<ConditionalSlot> levels,ref NestedConditionHead head){
    let usize index=progress.conditional_depth;
    if(index>=conditional_level_capacity()){return .err(errors::make(4,head.token.begin));}
    if(index>=vec::len<ConditionalSlot>(levels)){return .err(errors::make(5,head.token.begin));}
    let value_work::State cursor=value_work::begin(ref head.names,head.depth,head.structure,head.result);
    let joins::Join join=if(head.utf8){joins::array(10,0,false)}else{joins::empty(head.context,false)};
    let u8 phase=if(!head.scalar){0}else if(head.utf8){11}else if(head.token.kind==40){1}else{2};
    let ref mut ConditionalSlot slot=vec::at_mut<ConditionalSlot>(levels,index);
    unsafe{seed_conditional_slot_raw(slot as ptr mut void,ref cursor as ptr void,ref join as ptr void,
        head.at,head.depth,head.structure,phase,if(head.metered){1}else{0})};
    *s=head.token;
    progress.conditional_depth=index+1;
    return .ok(false);
}
// A scalar result is tagged above the existing record IDs and empty slot.
fn Result<bool,errors::Error> resume_nested_condition(ref lexer::State s,ref ir::Program p,
    ref mut BodyProgress progress,ref mut semantic_work::State child,
    ref mut expression_work::Bank bank,ref mut record_work::Declaration record){
    if(progress.conditional_result>=256){
        discard resume_scalar_condition(s,child,bank,progress.conditional_result-256)?;
        progress.conditional_result=16;
        return .ok(false);
    }
    return resume_nested_record(s,p,progress,child,bank,record);
}
fn Result<bool,errors::Error> resume_nested_record(ref lexer::State s,ref ir::Program p,
    ref mut BodyProgress progress,ref mut semantic_work::State child,
    ref mut expression_work::Bank bank,ref mut record_work::Declaration record){
    let usize id=progress.conditional_result;
    let bool captured=expression_work::record_conditional_pending(ref child.expression);
    let bool replacement=child.phase==26 && (child.kind==8 || child.kind==9);
    let usize at=if(replacement){child.at}else if(captured){bank.record.fields.at}else{record.fields.at};
    let usize groups=bank.aggregate.result.groups;
    bank.clone.source=id;
    bank.aggregate=aggregate_work::child_projection(*s,p.records.records[id] as usize,at,groups);
    if(replacement){
        child.phase=30;
    }else if(captured){
        bank.record.child_phase=3;
        bank.record.child_owned=true;
        child.expression.waiting=false;
        child.expression.request=0;
        if(child.request==1){discard semantic_work::continue_operand(child)?;}
    }else{
        record.child_phase=3;
        record.child_owned=true;
    }
    progress.conditional_result=16;
    return .ok(false);
}
@link_name("bc_runtime_engine_advance_nested_record")
@ffi_borrow(source) @ffi_borrow(s) @ffi_borrow(p) @ffi_borrow(signatures) @ffi_borrow(flow) @ffi_borrow(progress) @ffi_borrow(level) @ffi_borrow(meter) @ffi_borrow(fuel) @ffi_borrow(failure)
unsafe extern C fn u32 advance_nested_record_raw(ptr u8 source,usize length,ptr mut void s,ptr mut void p,
    ptr void signatures,ptr mut void flow,ptr mut void progress,ptr mut void level,ptr mut void meter,usize deadline,ptr mut void fuel,ptr mut void failure);
fn Result<bool,errors::Error> advance_nested_record(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut loops::State flow,ref mut BodyProgress progress,
    ref mut vec::Vec<ConditionalSlot> levels,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize index=progress.conditional_depth-1;
    let ref ConditionalSlot slot=vec::at<ConditionalSlot>(levels,index);
    let ref ConditionalLevel level=vec::at<ConditionalLevel>(ref slot.level,0);
    let bool resuming=progress.conditional_result!=16;
    if(!resuming && level.condition.operand_phase==0 && level.condition.cursor.done){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize at=level.condition.operand_at;
        if(value_work::prepared(ref level.condition.cursor)? || level.condition.join.kind!=3){return .err(errors::make(3,at));}
        progress.conditional_result=joins::finish(p,ref level.condition.join,at)?-144;
        progress.conditional_depth=index;
        return .ok(false);
    }
    if(!resuming && nested_condition_requested(ref level.condition,ref level.child,ref level.record)){
        if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let NestedConditionHead head=nested_condition_head(ref level.condition,ref level.child,ref level.bank,ref level.record,s)?;
        return start_nested_condition(s,progress,levels,ref head);
    }
    var errors::Error failure=errors::absent(5,0);
    let ref mut ConditionalSlot active=vec::at_mut<ConditionalSlot>(levels,index);
    let u32 status=unsafe{advance_nested_record_raw(source as ptr u8,source.len,s as ptr mut void,p as ptr mut void,
        signatures as ptr void,flow as ptr mut void,progress as ptr mut void,active as ptr mut void,
        meter as ptr mut void,deadline,fuel as ptr mut void,ref mut failure as ptr mut void)};
    return if(status==0){.ok(false)}else{.err(failure)};
}

// The private transport projects disjoint fields of the one pinned level.
pub fn u32 advance_nested_record_inner(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut loops::State flow,ref mut BodyProgress progress,
    ref mut ConditionalArgument condition,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref mut body_work::State control,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel,ref mut errors::Error failure){
    var usize unlimited=metadata_budget::unlimited();
    let usize[32] widths=progress.records.layout.plan.bytes;
    bank.step_record_conditionals=true;
    let bool scalar=condition.operand_phase!=0;
    let Result<bool,errors::Error> step=if(progress.conditional_result!=16){
        resume_nested_record_metered(s,p,progress,child,bank,record,meter)
    }else if(scalar){
        let ref mut usize available=if(condition.operand_fuel){fuel}else{ref mut unlimited};
        advance_scalar_condition(source,s,p,signatures,flow,condition,child,bank,record,control,ref widths,meter,deadline,available)
    }else{
        advance_conditional_children(source,s,p,signatures,flow,condition,child,bank,record,control,ref widths,meter,deadline,ref mut unlimited)
    };
    return switch(step){
        case .ok(done):{
            if(scalar && done){
                progress.conditional_result=256+condition.cursor.value;
                progress.conditional_depth-=1;
            }
            0
        }
        case .err(e):{*failure=e;1}
    };
}
fn Result<bool,errors::Error> resume_nested_record_metered(ref lexer::State s,ref ir::Program p,
    ref mut BodyProgress progress,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref mut metadata_budget::State meter){
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    return resume_nested_condition(s,p,progress,child,bank,record);
}
fn Result<bool,errors::Error> advance_root_nested_record(ref mut lexer::State s,ref ir::Program p,
    ref mut BodyProgress progress,ref mut vec::Vec<ConditionalSlot> levels,ref ConditionalArgument parent,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut metadata_budget::State meter){
    if(!metadata_budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(progress.conditional_result!=16){return resume_nested_condition(s,p,progress,child,bank,record);}
    let NestedConditionHead head=nested_condition_head(parent,child,bank,record,s)?;
    return start_nested_condition(s,progress,levels,ref head);
}

pub fn Result<bool,source_errors::Error> advance_module_bodies(ref module_index::Index index,
    ref module_source::State work,bool references,bool output,ref literal_work::State collection,ref mut signature_scan::State scan,
    ref mut reference_ir::Program code,ref mut BodyProgress progress,
    ref mut lexer::State token,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut ConditionalArgument conditional,ref mut semantic_work::State conditional_child,
    ref mut expression_work::Bank conditional_bank,ref mut record_work::Declaration conditional_record,
    ref mut body_work::State conditional_control,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel,
    ref mut vec::Vec<ConditionalSlot> levels,ref mut FieldAssignment field){
    if(!work.done || !scan.done || (references && !collection.done)){
        return .err(source_errors::absent(errors::absent(5,0)));
    }
    let ref u8[] source=collecting::source(index);
    let literal_collection::Index unused=literal_collection::empty();
    let ref literal_collection::Index literals=if(references){ref collection.result}else{ref unused};
    if(progress.phase==0){scan.result.output=output;}
    // The Engine returns after one dispatch with or without a deadline or
    // finite Fuel. Both modes use the same pending children.
    bank.step_conditionals=true;
    bank.step_record_conditionals=true;
    conditional_bank.step_record_conditionals=true;
    return switch(if(progress.conditional_depth!=0 || progress.conditional_result!=16 ||
        nested_condition_requested(conditional,conditional_child,conditional_record)){
        let bool post=cursor.request==8 || cursor.request==9;
        var lexer::State position=if(post){progress.replay.token}else{*token};
        let Result<bool,errors::Error> result=if(progress.conditional_depth!=0){
            advance_nested_record(source,ref mut position,ref mut code.body,ref scan.result,flow,progress,levels,meter,deadline,fuel)
        }else{
            advance_root_nested_record(ref mut position,ref code.body,progress,levels,conditional,conditional_child,
                conditional_bank,conditional_record,meter)
        };
        if(post){progress.replay.token=position;}else{*token=position;}
        result
    }else if(progress.phase==43){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        advance_replacement_join(source,token,ref mut code.body,ref scan.result,names,flow,progress,cursor,bank,
            conditional,conditional_child,conditional_bank,conditional_record,conditional_control,ref record_widths,meter,deadline)
    }else if(progress.phase==20 && progress.semantic.kind==12 && !progress.semantic.lexing &&
        (progress.semantic.phase>=67 && progress.semantic.phase<=69 || progress.semantic.phase==73 && token.kind==46)){
        advance_return_projection(source,token,ref mut code.body,ref scan.result,names,ref mut progress.semantic,
            bank,record,ref mut field.path,meter,deadline,fuel)
    }else if(progress.phase==20 && progress.semantic.kind>=11 && !progress.semantic.lexing &&
        (progress.semantic.phase==70 || progress.semantic.phase==77 && arm_syntax::operand_kind(source,token)!=0)){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        advance_return_join(source,token,ref mut code.body,ref scan.result,names,flow,ref mut progress.semantic,cursor,
            conditional,conditional_child,conditional_bank,conditional_record,conditional_control,ref record_widths,meter,deadline,fuel)
    }else if(progress.phase==20 && progress.semantic.request==4 && progress.semantic.phase>=37 && progress.semantic.phase<=39){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        advance_conditional_initializer(source,token,ref mut code.body,ref scan.result,names,flow,progress,cursor,
            conditional,conditional_child,conditional_bank,conditional_record,conditional_control,ref record_widths,meter,deadline)
    }else if(expression_work::conditional_pending(ref progress.semantic.expression)){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        advance_conditional_argument(source,token,ref mut code.body,ref scan.result,flow,bank,ref mut progress.semantic,
            conditional,conditional_child,conditional_bank,conditional_record,conditional_control,ref record_widths,meter,deadline)
    }else if(expression_work::scalar_conditional_pending(ref progress.semantic.expression)){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        let bool post=cursor.request==8 || cursor.request==9;
        var lexer::State position=if(post){progress.replay.token}else{*token};
        var usize unlimited=metadata_budget::unlimited();
        let bool legacy_unmetered=progress.phase==45 && progress.semantic.kind!=15;
        let ref mut usize available=if(legacy_unmetered){ref mut unlimited}else{fuel};
        let Result<bool,errors::Error> result=advance_module_scalar_condition(source,ref mut position,ref mut code.body,
            names,ref scan.result,flow,bank,ref mut progress.semantic,conditional,conditional_child,conditional_bank,
            conditional_record,conditional_control,ref record_widths,meter,deadline,available);
        if(post){progress.replay.token=position;}else{*token=position;}
        result
    }else if(record.child_phase==12 || expression_work::record_conditional_pending(ref progress.semantic.expression)){
        let usize[32] record_widths=progress.records.layout.plan.bytes;
        let bool post=cursor.request==8 || cursor.request==9;
        var lexer::State position=if(post){progress.replay.token}else{*token};
        let Result<bool,errors::Error> result=advance_record_child_join(source,ref mut position,ref mut code.body,names,
            ref scan.result,flow,cursor,bank,record,ref mut progress.semantic,conditional,conditional_child,
            conditional_bank,conditional_record,conditional_control,ref record_widths,meter,deadline);
        if(post){progress.replay.token=position;}else{*token=position;}
        result
    }else if(cursor.request==8){
        advance_module_post_validation(source,ref scan.result,ref mut code.body,progress,token,names,flow,cursor,bank,meter,deadline,fuel)
    }else if(cursor.request==9){
        advance_module_post_replay(source,ref scan.result,ref mut code.body,progress,names,flow,cursor,bank,meter,deadline,fuel)
    }else if(progress.phase==46){
        advance_rejected_statement(source,token,names,ref scan.result,cursor,meter,deadline,fuel)
    }else if(progress.phase==45){
        advance_module_effect(source,token,ref mut code.body,names,ref scan.result,flow,progress,cursor,bank,meter,deadline,fuel)
    }else if((cursor.request==1 || cursor.request==6) &&
        (progress.phase>=21 || progress.phase>=14 && progress.phase<=16 ||
         progress.phase==2 && (grouped_scalar_candidate(source,token) || module_assignment_binding(source,token,names)!=64))){
        advance_module_assignment(source,ref scan.result,ref mut code.body,progress,token,names,flow,cursor,bank,field,meter,deadline,fuel)
    }else if(cursor.request==2 || (cursor.request==1 || cursor.request==6) &&
        (progress.phase==20 || word_is(source,token,b"let") || word_is(source,token,b"var"))){
        advance_module_semantic(source,ref scan.result,ref mut code.body,progress,token,names,flow,cursor,bank,record,meter,deadline,fuel)
    }else if(control_operand(cursor.request)){
        advance_control_operand(source,ref scan.result,ref mut code.body,progress,token,names,flow,cursor,bank,meter,deadline,fuel)
    }else if((cursor.request==1 || cursor.request==6) && body_effect_kind(source,token,names,ref scan.result)!=0){
        advance_module_effect(source,token,ref mut code.body,names,ref scan.result,flow,progress,cursor,bank,meter,deadline,fuel)
    }else if(cursor.request==1 || cursor.request==6){
        advance_module_rejected_statement(source,token,names,ref scan.result,progress,cursor,meter,deadline,fuel)
    }else{
        advance_module_body(source,references,literals,ref mut scan.result,code,progress,token,names,flow,cursor,meter,false,deadline,fuel)
    }){
        case .ok(v):{.ok(v)}case .err(e):{.err(input_module_error(index,e,progress.active))}
    };
}

fn Result<bool,errors::Error> advance_module_preparation(ref u8[] source,bool references,ref literal_collection::Index literals,
    ref mut functions::Table signatures,ref mut ir::Program code,ref mut BodyProgress progress,
    ref mut metadata_budget::State meter,usize deadline){
    if(!progress.preparing){
        signatures.literals=*literals;signatures.reference_calls=references;
        discard validate_return_declarations(signatures,false,references)?;
        progress.preparing=true;
        if(references){
            discard source_origins::begin(source,signatures,deadline)?;
            return .ok(false);
        }
    }
    if(references && !progress.origins.done){
        if(!metadata_budget::admit(meter,4096,0)?){return .ok(false);}
        // The existing preparation Fuel charge covers the origin walk. Only
        // the dispatch allowance is renewed on a continuation.
        var usize fuel=metadata_budget::unlimited();
        discard source_origins::advance(source,signatures,ref mut progress.origins,deadline,ref mut fuel)?;
        return .ok(false);
    }
    if(progress.aggregate_phase==0){
        seed_lowering_types(signatures,code,false,references);
        progress.records.max_depth=signatures.semantic_depth;
        progress.aggregate_phase=1;
        return .ok(false);
    }
    return advance_module_aggregates(source,signatures,code,progress,meter);
}

// Keep the global pass order so site IDs and the first diagnostic agree with
// the synchronous compiler. The original preparation Fuel covers these steps.
fn Result<bool,errors::Error> advance_module_aggregates(ref u8[] source,ref mut functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut metadata_budget::State meter){
    let u8 phase=work.aggregate_phase;
    if(phase==3){
        if(struct_scan::advance_scoped(source,ref signatures.context,ref mut work.records,meter)?){work.aggregate_phase=4;}
        return .ok(false);
    }
    if(phase==5){return advance_record_formals(signatures,code,work,meter);}
    let usize f=work.aggregate_cursor;
    if(phase<=2){
        if(!advance_array_header(signatures,code,work,meter)?){return .ok(false);}
    }else if(phase==4){
        if(!advance_record_conflict(source,signatures,work,meter)?){return .ok(false);}
    }else if(phase==6 && signatures.return_records[f]!=0){
        let usize nominal=signatures.return_records[f] as usize-1;
        let usize at=signatures.begins[f];
        if(!advance_aggregate_leaves(code,work,nominal,at,meter)?){return .ok(false);}
        discard record_results::prepare_site(code,f,nominal,at)?;
    }else{
        if(!metadata_budget::admit(meter,4096,0)?){return .ok(false);}
        if(phase!=6){return .err(errors::make(5,0));}
    }
    if(f+1<signatures.count){
        work.aggregate_cursor=f+1;
    }else{
        if(phase==4){code.records.layouts=work.records.result.layouts;}
        if(phase==6){work.phase=1;}
        work.aggregate_phase=phase+1;work.aggregate_cursor=0;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_array_header(ref mut functions::Table signatures,ref mut ir::Program code,
    ref mut BodyProgress work,ref mut metadata_budget::State meter){
    let usize f=work.aggregate_cursor;
    let usize i=work.array_parameter;
    if(!metadata_budget::admit(meter,4096,signatures.begins[f])?){return .ok(false);}
    let bool result=work.aggregate_phase==2;
    let bool has_formal=i<signatures.arities[f];
    if(!result){
        if(has_formal){discard array_calls::prepare_parameter(signatures,code,f,i)?;}
        if(i+1<signatures.arities[f]){work.array_parameter=i+1;return .ok(false);}
    }else if(signatures.return_lengths[f]!=0){
        if(has_formal && !array_results::matches_parameter(signatures,f,i)){
            work.array_parameter=i+1;return .ok(false);
        }
        let u8 encoded=if(has_formal){signatures.param_arrays[f*8+i]}else{0};
        discard array_results::prepare_site(signatures,code,f,encoded)?;
    }
    work.array_parameter=0;
    return .ok(true);
}

fn Result<bool,errors::Error> advance_record_conflict(ref u8[] source,ref functions::Table signatures,
    ref mut BodyProgress work,ref mut metadata_budget::State meter){
    let usize f=work.aggregate_cursor;
    let usize at=signatures.begins[f];
    if(!work.aggregate_pending){
        var aggregate_names::State name=aggregate_names::begin(at,signatures.ends[f],true);
        // The completed scanner authenticated this exact source and scope.
        name.check=work.records.check;
        // Origins have finished. Reuse their scoped lookup instead of carrying
        // another cursor on the synchronous compiler and worker stacks.
        work.origins.body.name.scoped=name;
        work.aggregate_pending=true;
    }
    if(!aggregate_names::advance(source,ref signatures.context,ref mut work.origins.body.name.scoped,meter)?){
        return .ok(false);
    }
    if(work.origins.body.name.scoped.result<work.records.result.layouts.count){return .err(errors::make(3,at));}
    work.aggregate_pending=false;
    return .ok(true);
}

fn Result<bool,errors::Error> advance_aggregate_leaves(ref ir::Program code,ref mut BodyProgress work,
    usize nominal,usize at,ref mut metadata_budget::State meter){
    if(!work.aggregate_pending){
        work.aggregate_leaf=aggregate_leaves::begin(nominal,at);
        work.aggregate_pending=true;
    }
    if(!aggregate_leaves::advance(code,ref mut work.aggregate_leaf,meter)?){return .ok(false);}
    work.aggregate_pending=false;
    return .ok(true);
}

fn Result<bool,errors::Error> advance_record_formals(ref functions::Table signatures,ref mut ir::Program code,
    ref mut BodyProgress work,ref mut metadata_budget::State meter){
    var usize at=work.aggregate_cursor;
    while(at/8<signatures.count && at%8>=signatures.arities[at/8]){at=(at/8+1)*8;}
    if(at/8==signatures.count){
        work.aggregate_phase=6;work.aggregate_cursor=0;
        return .ok(false);
    }
    let usize encoded=signatures.param_records[at] as usize;
    if(encoded==0){
        if(!metadata_budget::admit(meter,4096,0)?){return .ok(false);}
    }else{
        let usize offset=signatures.param_begins[at];
        if(!advance_aggregate_leaves(code,work,encoded-1,offset,meter)?){return .ok(false);}
        discard ir::record_in(code,at/8,encoded-1,false,offset)?;
    }
    work.aggregate_cursor=at+1;
    return .ok(false);
}

// Keep the body-entry construction temporaries off semantic child frames.
fn Result<bool,errors::Error> advance_module_entry(ref u8[] source,
    ref mut functions::Table signatures,ref mut ir::Program body,ref mut BodyProgress progress,
    ref mut lexer::State token,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut metadata_budget::State meter){
    let usize f=progress.function;
    if(progress.phase==1){
        let usize active=locate_body(source,signatures,f,ref mut progress.active)?;
        *names=locals::empty();
        let usize arity=begin_body_bindings(signatures,f,body,names)?;
        if(arity!=0){progress.phase=10;return .ok(false);}
    }
    if(progress.phase==1 || progress.phase==10){
        let usize parameter=names.count;
        if(parameter<signatures.arities[f]){
            if(!metadata_budget::admit(meter,4096,signatures.param_begins[f*8+parameter])?){return .ok(false);}
            // Every successful formal creates one lexical binding. Reuse that
            // count as the cursor until the first body token is ready.
            discard bind_body_parameter(signatures,f*8+parameter,body,names)?;
            return .ok(false);
        }
        let lexer::State first=source_context::state(source,ref signatures.context,signatures.bodies[f])?;
        *token=first;
        *flow=loops::empty();
        *cursor=body_work::begin(0,false);
        body_work::start_token(cursor,token);
        progress.phase=8;
        return .ok(false);
    }
    return .err(errors::make(5,token.begin));
}

// Valid statement shapes have an owning cursor. For the unmatched shape,
// preserve direct-call lookahead diagnostics without invoking the raw parser.
fn Result<bool,errors::Error> advance_module_rejected_statement(ref u8[] source,ref lexer::State token,
    ref locals::Table names,ref functions::Table signatures,ref mut BodyProgress progress,
    ref mut body_work::State cursor,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    progress.phase=46;
    return advance_rejected_statement(source,token,names,signatures,cursor,meter,deadline,fuel);
}
fn Result<bool,errors::Error> advance_rejected_statement(ref u8[] source,ref lexer::State token,
    ref locals::Table names,ref functions::Table signatures,ref mut body_work::State cursor,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=token.begin;
    if(cursor.lexing){
        var lexer::State look=*token;
        if(!body_work::advance_token(source,ref mut look,cursor,meter)?){return .ok(false);}
        return .err(errors::make(if(token.kind==2 || look.kind==40){3}else{2},at));
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    discard metadata_budget::visit(fuel,deadline,if(cursor.request==8){at}else{0})?;
    if(token.kind==40){return .err(errors::make(if(source.len>4096){4}else{2},at));}
    if(cursor.request==8 && (word_is(source,token,b"_") || output_source::candidate(source,token,names,signatures))){
        return .err(errors::make(3,at));
    }
    if((token.kind!=2 && token.kind!=5) || locals::reserved(source[at..token.end])){
        return .err(errors::make(2,at));
    }
    body_work::start_token(cursor,token);
    return .ok(false);
}

// Semantic child calls return before another control advance.
fn Result<bool,errors::Error> advance_module_body(ref u8[] source,bool references,ref literal_collection::Index literals,
    ref mut functions::Table signatures,ref mut reference_ir::Program code,ref mut BodyProgress progress,
    ref mut lexer::State token,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut metadata_budget::State meter,bool synchronous,usize deadline,ref mut usize fuel){
    if(progress.phase==3){return .ok(true);}
    let usize f=progress.function;
    if(progress.phase==0){
        return advance_module_preparation(source,references,literals,signatures,ref mut code.body,progress,meter,deadline);
    }
    if(f==signatures.count){return advance_module_finalization(signatures,code,references,progress,meter);}
    if(progress.phase==1 || progress.phase==10){
        return advance_module_entry(source,signatures,ref mut code.body,progress,token,names,flow,cursor,meter);
    }
    if(progress.phase==8){
        // The setup step already paid for the first token and its lookahead.
        if(body_work::advance_token(source,token,cursor,meter)?){progress.phase=2;}
        return .ok(false);
    }
    if(cursor.done){
        return advance_body_finish(signatures,ref mut code.body,progress,names,token,cursor,meter);
    }
    // Every Engine request is dispatched by advance_module_bodies. The raw
    // child driver belongs to the synchronous compatibility adapter below.
    if(!synchronous && cursor.request!=0){return .err(errors::make(5,token.begin));}
    if(cursor.request==8){
        return advance_module_post(source,signatures,ref mut code.body,progress,token,names,flow,cursor,meter,deadline,fuel);
    }
    if(cursor.request!=0){
        let u8 result=if(reference_calls::result(signatures,f)){12}else{record_results::context(ref code.body,f)};
        let usize completed=complete_body_child_metered(source,token,ref mut code.body,names,signatures,result,0,flow,cursor,deadline,fuel)?;
        return .ok(false);
    }
    let bool advanced=body_work::advance_limited(source,token,ref mut code.body,names,flow,cursor,meter,signatures.semantic_depth)?;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_post(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(work.phase!=9){
        let body_work::Frame frame=body_work::current(cursor);
        work.post=prepare_post(source,token,code,names,signatures,0,frame.depth,flow,deadline,fuel)?;
        work.phase=9;
        return .ok(false);
    }
    return advance_post_rewind(code,work,token,cursor,meter);
}

fn Result<bool,errors::Error> advance_post_rewind(ref mut ir::Program code,ref mut BodyProgress work,
    ref lexer::State token,ref mut body_work::State cursor,ref mut metadata_budget::State meter){
    if(!metadata_budget::admit(meter,4096,token.begin)?){return .ok(false);}
    let bool done=rewind_post_batch(code,ref work.post);
    if(done){
        let usize binding=work.post.binding;
        discard body_work::resume(cursor,8,binding,false)?;
        work.phase=2;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_post_validation(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(work.phase==9){return advance_post_rewind(code,work,token,cursor,meter);}
    if(work.phase==46){return advance_rejected_statement(source,token,names,signatures,cursor,meter,deadline,fuel);}
    if(work.phase==47){
        if(!syntax_work::advance(source,ref mut bank.syntax,meter)?){return .ok(false);}
        if(!syntax_work::prepared(ref bank.syntax)?){return .err(errors::make(2,token.begin));}
        return .err(errors::make(3,bank.syntax.grouped_place.root_begin));
    }
    if(work.phase>=17){
        if(!advance_grouped_scalar_target(source,code,work,names,cursor,meter)?){
            bank.syntax=syntax_work::begin(*token,8);
            work.phase=47;
        }
        return .ok(false);
    }
    if(work.phase>=13){
        if(!advance_post_assignment(source,signatures,code,work,names,flow,cursor,bank,meter,deadline,fuel)?){return .ok(false);}
        let usize binding=work.replay.binding;
        discard check_lowered_post(code,names,ref work.post,binding,token.begin,deadline,fuel)?;
        work.post.binding=binding;
        *token=work.replay.token;
        work.phase=9;
        return .ok(false);
    }
    if(!begin_post_assignment(source,work,cursor,*token,names)){
        work.phase=46;
        return advance_rejected_statement(source,token,names,signatures,cursor,meter,deadline,fuel);
    }
    discard metadata_budget::visit(fuel,deadline,token.begin)?;
    work.post=post_start(code);
    return .ok(false);
}

fn usize mutable_assignment_binding(ref u8[] source,ref lexer::State token,ref locals::Table names){
    if(token.kind!=2 || locals::reserved(source[token.begin..token.end])){return 64;}
    let usize binding=locals::find(source,names,token.begin,token.end);
    return if(binding<64 && names.mutable[binding]){binding}else{64};
}

fn usize scalar_assignment_binding(ref u8[] source,ref lexer::State token,ref locals::Table names){
    let usize binding=mutable_assignment_binding(source,token,names);
    return if(binding<64 && names.registers[binding]<128){binding}else{64};
}

fn bool grouped_scalar_candidate(ref u8[] source,ref lexer::State token){
    return token.kind==40 && source.len<=4096;
}

fn void begin_grouped_scalar_target(ref mut BodyProgress work,ref mut body_work::State cursor,ref lexer::State token){
    work.replay.token=*token;
    work.replay.groups=1;
    body_work::start_token(cursor,token);
    work.phase=17;
}

fn bool begin_post_assignment(ref u8[] source,ref mut BodyProgress work,ref mut body_work::State cursor,
    lexer::State token,ref locals::Table names){
    if(grouped_scalar_candidate(source,ref token)){
        begin_grouped_scalar_target(work,cursor,ref token);
        return true;
    }
    let usize binding=scalar_assignment_binding(source,ref token,names);
    if(binding==64){return false;}
    work.replay.binding=binding;
    work.replay.token=token;
    body_work::start_token(cursor,ref token);
    work.phase=13;
    return true;
}

// A selector-free group can use the scalar cursor directly. Other forms
// restart the ordinary grouped parser at the original opening token.
fn Result<bool,errors::Error> advance_grouped_scalar_target(ref u8[] source,ref ir::Program code,ref mut BodyProgress work,
    ref locals::Table names,ref mut body_work::State cursor,ref mut metadata_budget::State meter){
    var lexer::State token=lexer::empty();
    if(!body_work::advance_token(source,ref mut token,cursor,meter)?){return .ok(true);}
    if(work.phase==17){
        if(token.kind==40){
            if(work.replay.groups==32){return .err(errors::make(4,token.begin));}
            work.replay.groups+=1;
        }else{
            let usize binding=scalar_assignment_binding(source,ref token,names);
            if(binding==64){return .ok(false);}
            work.replay.binding=binding;
            work.replay.root_at=token.begin;
            work.phase=18;
        }
    }else if(work.replay.groups!=0){
        if(token.kind!=41){return .ok(false);}
        work.replay.groups-=1;
    }else{
        if(!lexer::assignment(token.kind)){return .ok(false);}
        let usize slot=names.registers[work.replay.binding];
        let usize at=work.replay.root_at;
        discard prepare_post_operand(code,work,cursor,token,slot,at)?;
        return .ok(true);
    }
    body_work::start_token(cursor,ref token);
    return .ok(true);
}

fn Result<bool,errors::Error> advance_module_post_token(ref u8[] source,ref functions::Table signatures,
    ref mut BodyProgress work,ref mut body_work::State cursor,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(work.phase==11){
        var lexer::State post=lexer::empty();
        if(body_work::advance_token(source,ref mut post,cursor,meter)?){work.phase=12;}
        return .ok(false);
    }
    if(work.phase>=12){return .ok(true);}
    let body_work::Frame frame=body_work::current(cursor);
    discard metadata_budget::visit(fuel,deadline,frame.c)?;
    let lexer::State first=source_context::state(source,ref signatures.context,frame.c)?;
    body_work::start_token(cursor,ref first);
    work.phase=11;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_post_replay(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(work.phase>=17){
        if(advance_grouped_scalar_target(source,code,work,names,cursor,meter)?){return .ok(false);}
        return .err(errors::make(5,work.replay.token.begin));
    }
    if(work.phase>12){
        if(!advance_post_assignment(source,signatures,code,work,names,flow,cursor,bank,meter,deadline,fuel)?){return .ok(false);}
        let usize binding=work.replay.binding;
        return finish_post_replay(work,cursor,binding,deadline);
    }
    if(!advance_module_post_token(source,signatures,work,cursor,meter,deadline,fuel)?){return .ok(false);}
    let lexer::State post=lexer_work::prepared(ref cursor.token)?;
    if(begin_post_assignment(source,work,cursor,post,names)){return .ok(false);}
    return .err(errors::make(5,post.begin));
}

fn Result<bool,errors::Error> lower_post_synchronously(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,lexer::State start,usize deadline,ref mut usize fuel){
    var lexer::State post=start;
    let usize depth=body_work::current(cursor).depth;
    let usize value=statement(source,ref mut post,code,names,signatures,41,0,0,depth,flow,deadline,fuel)?;
    return finish_post_replay(work,cursor,value,deadline);
}

fn Result<bool,errors::Error> advance_post_assignment(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    var lexer::State token=work.replay.token;
    if(work.phase==13){
        let usize at=token.begin;
        if(!body_work::advance_token(source,ref mut token,cursor,meter)?){return .ok(false);}
        // A name followed by '(' is a call statement, forbidden in a for header.
        if(token.kind==40){return .err(errors::make(3,at));}
        let usize slot=names.registers[work.replay.binding];
        discard prepare_post_operand(code,work,cursor,token,slot,at)?;
        return .ok(false);
    }
    let bool done=advance_scalar_assignment(source,signatures,code,work,ref mut token,names,flow,cursor,bank,meter,41,0,deadline,fuel)?;
    work.replay.token=token;
    return .ok(done);
}

fn usize module_assignment_binding(ref u8[] source,ref lexer::State token,ref locals::Table names){
    let usize binding=mutable_assignment_binding(source,token,names);
    return if(binding<64 && (names.registers[binding]<160 || slices::binding(names,binding))){binding}else{64};
}

fn Result<bool,errors::Error> advance_module_assignment(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut FieldAssignment field,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    let usize f=work.function;
    let u8 result=if(request==6){0}
        else if(reference_calls::result(signatures,f)){12}else{record_results::context(code,f)};
    if(work.phase==2){
        // Pay the statement visit once. Probing the next token can span batches.
        discard metadata_budget::visit(fuel,deadline,0)?;
        if(grouped_scalar_candidate(source,token)){
            bank.syntax=syntax_work::begin(*token,8);
            work.phase=22;
            return .ok(false);
        }
        work.replay.binding=module_assignment_binding(source,token,names);
        body_work::start_token(cursor,token);
        work.phase=21;
        return .ok(false);
    }
    if(work.phase==22){
        if(!syntax_work::advance(source,ref mut bank.syntax,meter)?){return .ok(false);}
        if(!syntax_work::prepared(ref bank.syntax)?){return .err(errors::make(2,token.begin));}
        let ref syntax_work::GroupedPlace plan=ref bank.syntax.grouped_place;
        let usize binding=locals::find(source,names,plan.root_begin,plan.root_end);
        if(binding==64 || !names.mutable[binding]){return .err(errors::make(3,plan.root_begin));}
        if(!plan.indexed && record_values::binding(names,binding)){
            let usize site=names.registers[binding]-144;
            discard begin_field_assignment(work,binding,site,plan.root_begin,true,result)?;
            if(plan.field_count==0){
                work.destination=destinations::begin(4,site,0,code.records.records[site] as usize,plan.root_begin);
                return begin_place_rhs(work,token,cursor,plan.operation,0,true);
            }
            let syntax_work::FieldSpan first=syntax_work::grouped_field(plan,0);
            let record_values::Leaf parent=record_values::Leaf{.ordinal=0,.tag=0,.record=code.records.records[site] as usize};
            field.path=record_path::begin_project(parent,first.begin,first.end);
            work.semantic.row=0;
            return .ok(false);
        }
        if(plan.indexed && (arrays::binding(names,binding) || slices::binding(names,binding))){
            let lexer::State operand=plan.operand;
            work.replay.token=plan.operation;
            work.replay.groups=plan.close;
            discard begin_indexed_assignment(code,work,names,binding,plan.root_begin,true,result)?;
            work.semantic.begin=operand.begin;
            work.semantic.expression=expression_work::begin(1,1,12);
            *token=operand;
            work.phase=24;
            return .ok(false);
        }
        if(plan.operation.kind!=0 && !plan.indexed && plan.field_count==0 && names.registers[binding]<128){
            let lexer::State operation=plan.operation;
            work.replay.binding=binding;
            discard prepare_post_operand(code,work,cursor,operation,names.registers[binding],plan.root_begin)?;
            *token=operation;
            return .ok(false);
        }
        let usize depth=body_work::current(cursor).depth;
        let usize value=grouped_assignment(source,token,code,names,signatures,59,result,0,depth,flow,deadline,fuel)?;
        discard body_work::resume(cursor,request,value,false)?;
        work.phase=2;
        return .ok(false);
    }
    let usize binding=work.replay.binding;
    if(work.phase==21){
        var lexer::State operation=lexer::empty();
        if(!body_work::advance_token(source,ref mut operation,cursor,meter)?){return .ok(false);}
        if((operation.kind==46 || operation.kind==61) && record_values::binding(names,binding)){
            let usize site=names.registers[binding]-144;
            if(site>=code.records.count || !code.records.mutable[site]){return .err(errors::make(3,token.begin));}
            discard begin_field_assignment(work,binding,site,token.begin,false,result)?;
            let usize nominal=code.records.records[site] as usize;
            if(operation.kind==61){
                work.destination=destinations::begin(4,site,0,nominal,token.begin);
                return begin_place_rhs(work,token,cursor,operation,0,true);
            }
            field.path=record_path::begin_path(nominal,token.begin);
            *token=operation;
            return .ok(false);
        }
        if(operation.kind==91 && (arrays::binding(names,binding) || slices::binding(names,binding))){
            discard begin_indexed_assignment(code,work,names,binding,token.begin,false,result)?;
            body_work::start_token(cursor,ref operation);
            work.phase=23;
            return .ok(false);
        }
        if(operation.kind==40 || names.registers[binding]>=128){
            let usize depth=body_work::current(cursor).depth;
            let usize value=statement(source,token,code,names,signatures,59,result,0,depth,flow,deadline,fuel)?;
            discard body_work::resume(cursor,request,value,false)?;
            work.phase=2;
            return .ok(false);
        }
        discard prepare_post_operand(code,work,cursor,operation,names.registers[binding],token.begin)?;
        *token=operation;
        return .ok(false);
    }
    let bool done=if(work.phase==30){
        advance_assignment_field(source,signatures,code,work,token,cursor,bank,field,meter,deadline,fuel)?
    }else if(work.phase>=31){
        advance_record_replacement(source,signatures,code,work,token,names,flow,cursor,bank,field,meter,result,deadline,fuel)?
    }else if(work.phase>=23){
        advance_place_assignment(source,signatures,code,work,token,names,flow,cursor,bank,field,meter,result,deadline,fuel)?
    }else{
        advance_scalar_assignment(source,signatures,code,work,token,names,flow,cursor,bank,meter,59,result,deadline,fuel)?
    };
    if(done){
        discard body_work::resume(cursor,request,binding,false)?;
        work.phase=2;
    }
    return .ok(false);
}

fn Result<usize,errors::Error> begin_field_assignment(ref mut BodyProgress work,usize binding,usize site,usize at,bool grouped,u8 result){
    if(result==0){return .err(errors::make(3,at));}
    work.replay.binding=binding;
    work.semantic.at=at;
    work.semantic.end=site;
    work.semantic.kind=2;
    work.semantic.mutable=grouped;
    work.phase=30;
    return .ok(site);
}

fn Result<bool,errors::Error> advance_assignment_field(ref u8[] source,ref functions::Table signatures,
    ref ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut body_work::State cursor,
    ref expression_work::Bank bank,ref mut FieldAssignment scratch,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(!scratch.path.done){
        // Preserve the metered path/project adapter's visit charge.
        discard metadata_budget::visit(fuel,deadline,scratch.path.at)?;
        discard record_path::advance(source,token,code,ref signatures.context,ref mut scratch.path,meter)?;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,work.semantic.at)?){return .ok(false);}
    let record_values::Leaf field=record_path::prepared(ref scratch.path)?;
    var lexer::State operation=*token;
    if(work.semantic.mutable){
        let ref syntax_work::GroupedPlace plan=ref bank.syntax.grouped_place;
        let usize row=work.semantic.row+1;
        if(row<plan.field_count){
            let syntax_work::FieldSpan next=syntax_work::grouped_field(plan,row);
            scratch.path=record_path::begin_project(field,next.begin,next.end);
            work.semantic.row=row;
            return .ok(false);
        }
        operation=plan.operation;
    }
    let usize site=work.semantic.end;
    let usize at=work.semantic.at;
    work.destination=destinations::begin(if(field.tag==0){4}else{2},site,field.ordinal,field.record,at);
    return begin_place_rhs(work,token,cursor,operation,field.tag,true);
}

fn Result<usize,errors::Error> begin_indexed_assignment(ref ir::Program code,ref mut BodyProgress work,
    ref locals::Table names,usize binding,usize at,bool grouped,u8 result){
    let bool slice=slices::binding(names,binding);
    let usize root=names.registers[binding]-if(slice){160}else{128};
    if(result==0 || (slice && !ir::exclusive(code,root)) || (!slice && slices::borrowed(names,code,root))){
        return .err(errors::make(3,at));
    }
    work.replay.binding=binding;
    work.semantic.at=at;
    work.semantic.end=root;
    work.semantic.kind=if(slice){1}else{0};
    work.semantic.mutable=grouped;
    return .ok(root);
}

fn Result<bool,errors::Error> advance_place_assignment(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut FieldAssignment scratch,
    ref mut metadata_budget::State meter,u8 result,usize deadline,ref mut usize fuel){
    let u8 phase=work.phase;
    let usize at=work.semantic.at;
    let usize root=work.semantic.end;
    let bool slice=work.semantic.kind==1;
    let bool record=work.semantic.kind==2;
    if(phase==24 || phase==28){
        if(!advance_body_operand(source,signatures,code,token,names,flow,ref mut work.semantic.expression,bank,
            meter,result,body_work::current(cursor).depth,deadline,fuel)?){return .ok(false);}
        let usize value=expression_work::prepared(ref work.semantic.expression)?;
        if(phase==28){
            if(code.types[value]!=work.replay.store.tag){return .err(errors::make(3,at));}
            if(token.kind!=59){return .err(errors::make(2,token.begin));}
            body_work::start_token(cursor,token);
            work.phase=29;
            return .ok(false);
        }
        if(code.types[value]!=12){return .err(errors::make(3,at));}
        if(token.kind!=93 || (work.semantic.mutable && token.begin!=work.replay.groups)){
            return .err(errors::make(2,token.begin));
        }
        let usize select_at=if(slice){at}else{work.semantic.begin};
        work.destination=destinations::begin(work.semantic.kind,root,value,0,select_at);
        if(work.semantic.mutable){
            let lexer::State operation=work.replay.token;
            return begin_indexed_rhs(code,work,token,cursor,operation,true);
        }
        body_work::start_token(cursor,token);
        work.phase=25;
        return .ok(false);
    }
    if(phase==27){
        if(work.destination.request==1){
            if(!destination_records::advance(code,ref mut scratch.destination,meter)?){return .ok(false);}
            discard destinations::resume(ref mut work.destination)?;
            return .ok(false);
        }
        if(!destinations::advance(code,names,ref mut work.destination,meter)?){return .ok(false);}
        let usize place=destinations::prepared(ref work.destination)?;
        let ScalarStore store=work.replay.store;
        work.replay.old=if(store.operation==0){128}
            else if(record){record_places::read_prepared(code,place,ref scratch.destination,store.operation_at)?}
            else if(slice){slice_places::read(code,place,root,store.operation_at)?}
            else{ir::place_read(code,place,root,store.operation_at)?};
        work.semantic.expression=expression_work::begin(0,1,store.tag);
        work.phase=28;
        return .ok(false);
    }
    if(!body_work::advance_token(source,token,cursor,meter)?){return .ok(false);}
    if(phase==23){
        work.semantic.begin=token.begin;
        work.semantic.expression=expression_work::begin(1,1,12);
        work.phase=24;
        return .ok(false);
    }
    if(phase==25){
        let lexer::State operation=*token;
        return begin_indexed_rhs(code,work,token,cursor,operation,false);
    }
    if(phase==26){
        let ScalarStore store=work.replay.store;
        if(store.operation!=0 && !types::integer(store.tag)){return .err(errors::make(3,store.operation_at));}
        if(record && store.tag==0){
            scratch.destination=destination_records::begin(4,root,work.destination.nominal,work.destination.index,at);
            work.phase=31;
            return .ok(false);
        }
        if(record){scratch.destination=destination_records::begin(2,root,0,work.destination.index,at);}
        work.phase=27;
        return .ok(false);
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let ScalarStore store=work.replay.store;
    let usize operand=expression_work::prepared(ref work.semantic.expression)?;
    let usize value=if(store.operation==0){operand}else{ir::emit(code,store.operation,work.replay.old,operand,store.operation_at)?};
    let usize place=destinations::prepared(ref work.destination)?;
    if(record){discard record_places::store_prepared(code,place,ref scratch.destination,value,store.operation_at)?;}
    else if(slice){discard slice_places::store(code,place,root,value,store.operation_at)?;}
    else{discard ir::place_store(code,place,root,value,store.operation_at)?;}
    discard places::end(code,names,place,store.operation_at)?;
    return .ok(true);
}

// Keep SELECT live over the RHS and consume the terminator before emitting STORE.
fn Result<bool,errors::Error> advance_record_replacement(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut FieldAssignment scratch,
    ref mut metadata_budget::State meter,u8 result,usize deadline,ref mut usize fuel){
    let usize at=work.semantic.at;
    if(work.phase==37 || work.phase==38){
        if(!advance_body_operand(source,signatures,code,token,names,flow,ref mut work.semantic.expression,bank,
            meter,result,body_work::current(cursor).depth,deadline,fuel)?){return .ok(false);}
        let usize value=expression_work::prepared(ref work.semantic.expression)?;
        if(work.phase==38){
            return prepare_replacement_literal(work,token,cursor,bank,value);
        }
        if(value!=144+work.semantic.value){return .err(errors::make(5,at));}
        bank.aggregate=aggregate_work::child_projection(*token,work.semantic.begin,at,work.semantic.row);
        work.phase=44;
        return .ok(false);
    }
    discard metadata_budget::visit(fuel,deadline,at)?;
    if(work.phase==31){
        if(work.destination.request==1){
            if(destination_records::advance(code,ref mut scratch.destination,meter)?){
                discard destinations::resume(ref mut work.destination)?;
            }
            return .ok(false);
        }
        if(!destinations::advance(code,names,ref mut work.destination,meter)?){return .ok(false);}
        bank.aggregate=aggregate_work::grouped_child(*token,0);
        work.phase=32;
        return .ok(false);
    }
    if(work.phase==32){
        if(aggregate_work::advance(source,code,names,signatures,ref mut bank.aggregate,meter)?){work.phase=33;}
        return .ok(false);
    }
    if(work.phase==34){
        if(body_work::advance_token(source,token,cursor,meter)?){work.phase=if(work.semantic.value==16){39}else{35};}
        return .ok(false);
    }
    if(work.phase==39){
        if(advance_replacement_literal_copy(code,work,bank,meter)?){work.phase=35;}
        return .ok(false);
    }
    if(work.phase==40){
        if(destination_records::advance(code,ref mut scratch.destination,meter)?){work.phase=41;}
        return .ok(false);
    }
    if(work.phase==44){
        if(!aggregate_work::advance(source,code,names,signatures,ref mut bank.aggregate,meter)?){return .ok(false);}
        let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
        let lexer::State end=bank.aggregate.look;
        *token=end;
        return prepare_replacement_end(work,token,cursor,part);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    if(work.phase==33){
        return begin_replacement_operand(code,signatures,work,token,names,bank);
    }
    let record_values::Leaf target=record_values::Leaf{.ordinal=work.destination.index,.tag=0,.record=work.destination.nominal};
    let usize place=destinations::prepared(ref work.destination)?;
    let usize root=work.destination.root;
    if(work.semantic.value==16){
        let usize first=clone_work::prepared(ref bank.clone)?;
        discard aggregate_stores::replace_selected_record(code,names,place,root,target,first,at)?;
        return .ok(true);
    }
    let usize source_id=work.semantic.value;
    let usize ordinal=work.semantic.row;
    let bool owned=work.semantic.pending!=0;
    if(work.phase==35){
        if(owned && source_id==root){return .err(errors::make(3,at));}
        discard destination_records::begin_store(code,ref mut scratch.destination,source_id,ordinal)?;
        work.phase=40;
        return .ok(false);
    }
    if(work.phase!=41){return .err(errors::make(5,at));}
    discard destination_records::prepared(ref scratch.destination)?;
    discard aggregate_stores::store_selected_record(code,names,place,root,target,source_id,ordinal,owned,at)?;
    return .ok(true);
}

// Construct the large cursor only on admission. Child advances keep this
// temporary off the native stack.
fn void seed_root_join(ref locals::Table names,ref mut ConditionalArgument pending,
    usize depth,usize structure,u8 result,bool mutable){
    pending.cursor=value_work::begin(names,depth,structure,result);
    pending.join=joins::empty(0,mutable);
    pending.active=true;
}

fn Result<bool,errors::Error> advance_return_projection(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program code,ref functions::Table signatures,ref locals::Table names,
    ref mut semantic_work::State work,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut record_path::State path,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=work.begin;
    discard metadata_budget::visit(fuel,deadline,at)?;
    if(work.phase==69){
        let bool done=if(work.target==16){
            advance_literal_copy(code,ref mut record.layout,bank,meter)?
        }else{record_work::advance_projection(code,record,ref mut bank.clone,meter)?};
        if(done){
            work.target=clone_work::prepared(ref bank.clone)?;
            work.phase=78;
        }
        return .ok(false);
    }
    if(work.phase==68){
        if(record_path::advance(source,token,code,ref signatures.context,path,meter)?){
            let record_values::Leaf leaf=record_path::prepared(path)?;
            work.value+=leaf.ordinal;
            work.end=leaf.record;
            work.tag=leaf.tag;
            work.phase=67;
        }
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    let usize root=if(work.target==16){bank.record.fields.root}else{code.records.records[work.target] as usize};
    if(work.phase==73){work.end=root;work.value=0;work.tag=0;}
    if(work.tag==0 && token.kind==46){
        *path=record_path::begin_path(work.end,at);
        work.phase=68;
        return .ok(false);
    }
    if(work.row!=0){
        work.row-=1;
        discard take_slice_token(token,work,41,67)?;
        return .ok(false);
    }
    let usize expected=code.records.records[code.record_results[names.function] as usize-1] as usize;
    if(work.tag!=0 || work.end!=expected){return .err(errors::make(3,at));}
    if(work.target!=16 && root==expected && work.value==0){
        discard take_slice_token(token,work,59,78)?;
        return .ok(false);
    }
    discard take_slice_token(token,work,59,69)?;
    // Local owners are released by the existing lexical exit, after the copy.
    let u8 mode=if(work.target==16){2}else{7};
    bank.clone=clone_work::begin(mode,work.target,expected,work.value,0,names.function,false,mode==7 && work.pending==0,at,at);
    record_work::begin_projection(record,expected,at);
    return .ok(false);
}

fn Result<bool,errors::Error> advance_return_join(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program code,ref functions::Table signatures,ref locals::Table names,ref mut loops::State flow,
    ref mut semantic_work::State work,ref body_work::State body,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut body_work::State control,ref usize[] record_widths,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let usize at=work.begin;
    discard metadata_budget::visit(fuel,deadline,at)?;
    if(work.phase==70 && !pending.cursor.done){
        // The return driver owns the visit charge for the whole dispatch.
        var usize child_fuel=metadata_budget::unlimited();
        return advance_conditional_children(source,token,code,signatures,flow,pending,child,bank,record,
            control,record_widths,meter,deadline,ref mut child_fuel);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    let bool array=work.kind==11;
    if(work.phase==77){
        let usize depth=work.depth+work.row;
        if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        seed_root_join(names,pending,depth,body_work::current(body).depth,work.tag,false);
        if(array){
            let usize shape=code.array_results[names.function] as usize-1;
            pending.join=joins::array(code.arrays.elements[shape],code.arrays.lengths[shape],false);
        }
        work.phase=70;
        return .ok(false);
    }
    if(value_work::prepared(ref pending.cursor)? || pending.join.kind!=if(array){2}else{3}){
        return .err(errors::make(3,at));
    }
    let usize value=joins::finish(code,ref pending.join,at)?;
    work.target=value-if(array){128}else{144};
    // Conditional arrays use the punctuation diagnostic for their terminator.
    work.pending=if(array){1}else{0};
    work.phase=73;
    pending.active=false;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_conditional_initializer(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program code,ref functions::Table signatures,ref mut locals::Table names,ref mut loops::State flow,
    ref mut BodyProgress work,ref mut body_work::State body,ref mut ConditionalArgument pending,
    ref mut semantic_work::State child,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut body_work::State control,ref usize[] record_widths,ref mut metadata_budget::State meter,usize deadline){
    let u8 phase=work.semantic.phase;
    let usize at=work.semantic.begin;
    let u8 request=body.request;
    let u8 result=if(request==6){0}
        else if(reference_calls::result(signatures,names.function)){12}else{record_results::context(code,names.function)};
    if(phase==38 && !pending.cursor.done){
        var usize fuel=metadata_budget::unlimited();
        return advance_conditional_children(source,token,code,signatures,flow,pending,child,bank,record,
            control,record_widths,meter,deadline,ref mut fuel);
    }
    if(body.lexing){
        discard body_work::advance_token(source,token,body,meter)?;
        return .ok(false);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    if(phase==38){
        if(value_work::prepared(ref pending.cursor)?){return .err(errors::make(3,at));}
        work.semantic.value=joins::finish(code,ref pending.join,at)?;
        work.semantic.row=work.semantic.pending+1;
        work.semantic.phase=39;
        pending.active=false;
        return .ok(false);
    }
    if(work.semantic.row!=0){
        let u8 expected=if(phase==37){40}else if(work.semantic.row==1){work.semantic.terminator}else{41};
        if(token.kind!=expected){return .err(errors::make(2,token.begin));}
        body_work::start_token(body,token);
        work.semantic.row-=1;
        return .ok(false);
    }
    if(phase==37){
        let usize depth=work.semantic.depth+work.semantic.pending;
        seed_root_join(names,pending,depth,body_work::current(body).depth,result,work.semantic.mutable);
        work.semantic.phase=38;
        return .ok(false);
    }
    let inference::Header name=inference::Header{.begin=at,.end=work.semantic.end};
    let usize value=work.semantic.value;
    let bool mutable=work.semantic.mutable;
    let usize binding=if(value<128){inference::bind(code,names,name,value,mutable,result==0)?}
        else{locals::declare(names,name.begin,name.end,value,mutable)?};
    discard body_work::resume(body,request,binding,false)?;
    work.phase=2;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_replacement_join(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program code,ref functions::Table signatures,ref locals::Table names,ref mut loops::State flow,
    ref mut BodyProgress work,ref body_work::State body,ref mut expression_work::Bank bank,
    ref mut ConditionalArgument pending,ref mut semantic_work::State child,ref mut expression_work::Bank child_bank,
    ref mut record_work::Declaration record,ref mut body_work::State control,ref usize[] record_widths,
    ref mut metadata_budget::State meter,usize deadline){
    let usize at=work.semantic.at;
    let usize groups=bank.aggregate.result.groups;
    if(!pending.active){
        if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
        let u8 result=if(reference_calls::result(signatures,names.function)){12}else{record_results::context(code,names.function)};
        seed_root_join(names,pending,groups,body_work::current(body).depth,result,false);
        let lexer::State head=bank.aggregate.look;
        *token=head;
        return .ok(false);
    }
    if(!pending.cursor.done){
        var usize fuel=metadata_budget::unlimited();
        return advance_conditional_children(source,token,code,signatures,flow,pending,child,child_bank,record,
            control,record_widths,meter,deadline,ref mut fuel);
    }
    if(!metadata_budget::admit(meter,4096,at)?){return .ok(false);}
    if(value_work::prepared(ref pending.cursor)? || pending.join.kind!=3){return .err(errors::make(3,at));}
    let usize id=joins::finish(code,ref pending.join,at)?-144;
    work.semantic.value=id;
    work.semantic.pending=1;
    bank.aggregate=aggregate_work::child_projection(*token,code.records.records[id] as usize,at,groups);
    pending.active=false;
    work.phase=44;
    return .ok(false);
}

fn Result<bool,errors::Error> prepare_replacement_end(ref mut BodyProgress work,ref lexer::State token,
    ref mut body_work::State cursor,record_values::Leaf part){
    if(part.tag!=0 || part.record!=work.destination.nominal){return .err(errors::make(3,work.semantic.at));}
    if(token.kind!=59){return .err(errors::make(2,token.begin));}
    work.semantic.row=part.ordinal;
    body_work::start_token(cursor,token);
    work.phase=34;
    return .ok(false);
}

fn Result<bool,errors::Error> prepare_replacement_literal(ref mut BodyProgress work,ref lexer::State token,
    ref mut body_work::State cursor,ref mut expression_work::Bank bank,usize value){
    let usize at=work.semantic.at;
    if(value!=16){return .err(errors::make(5,at));}
    let record_values::Leaf part=expression_work::child_projection(ref bank.aggregate)?;
    discard prepare_replacement_end(work,token,cursor,part)?;
    work.semantic.value=16;
    work.aggregate_leaf=aggregate_leaves::begin(part.record,at);
    bank.clone=clone_work::begin(6,16,part.record,part.ordinal,0,0,false,false,at,at);
    return .ok(false);
}

fn Result<bool,errors::Error> advance_replacement_literal_copy(ref mut ir::Program code,ref mut BodyProgress work,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    return advance_literal_copy(code,ref mut work.aggregate_leaf,bank,meter);
}

fn Result<bool,errors::Error> advance_literal_copy(ref mut ir::Program code,ref mut aggregate_leaves::State leaves,
    ref mut expression_work::Bank bank,ref mut metadata_budget::State meter){
    if(bank.clone.request==1){
        if(aggregate_leaves::advance(code,leaves,meter)?){
            let usize count=aggregate_leaves::prepared(leaves)?;
            let usize ordinal=bank.clone.ordinal;
            if(ordinal>16 || count>16-ordinal){return .err(errors::make(4,bank.clone.at));}
            discard clone_work::resume(ref mut bank.clone,count)?;
        }
        return .ok(false);
    }
    let usize[16] input=bank.record.fields.slots;
    var usize[1] unused=[0];
    return clone_work::advance(code,ref input,ref mut unused,ref mut bank.clone,meter);
}

// Classify only the head. Evaluate fields and arguments before validating
// the projection and terminator so an earlier operand error keeps precedence.
fn Result<bool,errors::Error> begin_replacement_operand(ref mut ir::Program code,ref functions::Table signatures,
    ref mut BodyProgress work,ref mut lexer::State token,ref locals::Table names,ref mut expression_work::Bank bank){
    let aggregate_work::Plan plan=aggregate_work::prepared(ref bank.aggregate)?;
    let usize at=work.semantic.at;
    if(plan.kind==0){
        let usize invalid=if(bank.aggregate.phase==0){bank.aggregate.look.begin}else{bank.aggregate.query.begin};
        return .err(errors::make(3,invalid));
    }
    if(plan.kind==9){work.phase=43;return .ok(false);}
    if(plan.kind==2){
        let usize id=names.registers[bank.aggregate.local]-144;
        if(id>=code.records.count || code.record_functions[id] as usize!=names.function){return .err(errors::make(3,at));}
        work.semantic.value=id;
        work.semantic.pending=0;
        let lexer::State tail=bank.aggregate.look;
        bank.aggregate=aggregate_work::child_projection(tail,code.records.records[id] as usize,at,plan.groups);
        work.phase=44;
        return .ok(false);
    }
    work.semantic.expression=expression_work::begin(plan.groups,1,0);
    if(plan.kind==7){
        discard expression_work::start_record_field_literal(token,bank,ref mut work.semantic.expression,0,at,34)?;
        work.phase=38;
        return .ok(false);
    }
    let usize target=bank.aggregate.target;
    let usize nominal=signatures.return_records[target] as usize-1;
    let usize id=record_results::destination(signatures,target,nominal,false,code,names.function,bank.aggregate.query.begin)?;
    work.semantic.value=id;
    work.semantic.row=plan.groups;
    work.semantic.begin=nominal;
    work.semantic.pending=1;
    let lexer::State open=bank.aggregate.saved;
    *token=open;
    expression_work::captured_declaration(ref mut work.semantic.expression,bank,names,open,target,144+id,at,plan.groups,true);
    work.phase=37;
    return .ok(false);
}

fn Result<bool,errors::Error> begin_indexed_rhs(ref ir::Program code,ref mut BodyProgress work,
    ref mut lexer::State token,ref mut body_work::State cursor,lexer::State operation,bool grouped){
    if(!lexer::assignment(operation.kind)){return .err(errors::make(2,operation.begin));}
    let usize root=work.semantic.end;
    let usize at=work.semantic.at;
    let u8 tag=if(work.semantic.kind==1){ir::slice_element(code,root,at)?}else{code.arrays.elements[root]};
    return begin_place_rhs(work,token,cursor,operation,tag,grouped);
}

fn Result<bool,errors::Error> begin_place_rhs(ref mut BodyProgress work,ref mut lexer::State token,
    ref mut body_work::State cursor,lexer::State operation,u8 tag,bool check_compound){
    if(!lexer::assignment(operation.kind)){return .err(errors::make(2,operation.begin));}
    let u8 compound=places::compound(operation.kind);
    if(check_compound && compound!=0 && !types::integer(tag)){return .err(errors::make(3,operation.begin));}
    work.replay.store=ScalarStore{.slot=work.semantic.end,.at=work.semantic.at,.operation_at=operation.begin,.operation=compound,.tag=tag};
    body_work::start_token(cursor,ref operation);
    *token=operation;
    work.phase=26;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_scalar_assignment(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,
    ref mut metadata_budget::State meter,u8 terminator,u8 result,usize deadline,ref mut usize fuel){
    let u8 phase=work.phase;
    if(phase==15){
        let bool done=advance_body_operand(source,signatures,code,token,names,flow,
            ref mut work.semantic.expression,bank,meter,result,body_work::current(cursor).depth,deadline,fuel)?;
        if(done){
            let usize value=expression_work::prepared(ref work.semantic.expression)?;
            if(code.types[value]!=work.replay.store.tag){return .err(errors::make(3,work.replay.store.at));}
            if(token.kind!=terminator){return .err(errors::make(2,token.begin));}
            body_work::start_token(cursor,token);
            work.phase=16;
        }
        return .ok(false);
    }
    if(!body_work::advance_token(source,token,cursor,meter)?){return .ok(false);}
    if(phase==14){
        let usize old=load_scalar_store(code,work.replay.store)?;
        work.replay.old=old;
        work.semantic.expression=expression_work::begin(0,1,work.replay.store.tag);
        work.phase=15;
        return .ok(false);
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let usize value=expression_work::prepared(ref work.semantic.expression)?;
    discard emit_scalar_store(code,ref work.replay.store,work.replay.old,value)?;
    return .ok(true);
}

fn Result<usize,errors::Error> prepare_post_operand(ref ir::Program code,ref mut BodyProgress work,
    ref mut body_work::State cursor,lexer::State operation,usize slot,usize at){
    work.replay.store=scalar_store(operation,code,slot,at)?;
    work.replay.token=operation;
    body_work::start_token(cursor,ref operation);
    work.phase=14;
    return .ok(0);
}

fn bool control_operand(u8 request){
    return request==4 || request==5 || request==7 || request==10;
}

fn Result<bool,errors::Error> advance_control_operand(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    if(work.phase!=19){
        work.semantic.expression=expression_work::begin(0,1,if(request==10){0}else{2});
        work.phase=19;
        return .ok(false);
    }
    let usize f=work.function;
    let u8 result=if(request==7){0}
        else if(reference_calls::result(signatures,f)){12}else{record_results::context(code,f)};
    let usize depth=body_work::current(cursor).depth;
    if(advance_body_operand(source,signatures,code,token,names,flow,ref mut work.semantic.expression,bank,meter,result,depth,deadline,fuel)?){
        let usize value=expression_work::prepared(ref work.semantic.expression)?;
        discard body_work::resume(cursor,request,value,false)?;
        work.phase=2;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_semantic(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut BodyProgress work,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    let u8 request=cursor.request;
    let usize f=work.function;
    let u8 result=if(request==6){0}
        else if(reference_calls::result(signatures,f)){12}else{record_results::context(code,f)};
    let usize depth=body_work::current(cursor).depth;
    if(work.phase!=20){
        let u8 kind=if(request==2){module_return_work_kind(signatures,code,f,result)}else if(signatures.scalar_host_calls){1}else{4};
        let u8 expected=if(request==2){result}else{0};
        work.semantic=semantic_work::begin(*token,kind,expected,59,0);
        work.phase=20;
        return .ok(false);
    }
    let bool done=if(request==2){
        advance_return_work(source,token,code,names,signatures,result,depth,flow,bank,ref mut work.semantic,meter,deadline,fuel)?
    }else{
        let usize[32] record_widths=work.records.layout.plan.bytes;
        advance_module_statement_work(source,token,code,names,signatures,result,depth,flow,bank,
            ref mut work.semantic,record,ref record_widths,meter,deadline,fuel)?
    };
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(done){
        let usize value=semantic_work::prepared(ref work.semantic)?;
        discard body_work::resume(cursor,request,value,work.semantic.stopped)?;
        work.phase=2;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_module_statement_work(ref u8[] source,ref mut lexer::State token,
    ref mut ir::Program code,ref mut locals::Table names,ref functions::Table signatures,u8 result,usize depth,
    ref mut loops::State flow,ref mut expression_work::Bank bank,ref mut semantic_work::State work,
    ref mut record_work::Declaration record,ref usize[] record_widths,ref mut metadata_budget::State meter,
    usize deadline,ref mut usize fuel){
    if(work.phase==34){
        discard advance_record_declaration(source,token,code,names,signatures,result,depth,flow,bank,work,record,meter,deadline,fuel)?;
    }else if(work.phase==35){
        discard advance_record_projection(source,token,code,names,work,bank,record,meter,deadline,fuel)?;
    }else{
        return advance_statement_work(source,token,code,names,signatures,result,depth,flow,bank,work,meter,deadline,fuel,record_widths);
    }
    return .ok(work.done);
}

fn Result<bool,errors::Error> advance_body_operand(ref u8[] source,ref functions::Table signatures,
    ref mut ir::Program code,ref mut lexer::State token,ref locals::Table names,ref mut loops::State flow,
    ref mut expression_work::State operand,ref mut expression_work::Bank bank,ref mut metadata_budget::State meter,
    u8 result,usize depth,usize deadline,ref mut usize fuel){
    // Preserve the owning expression driver's one-unit visit charge.
    discard metadata_budget::visit(fuel,deadline,0)?;
    let bool done=expression_work::advance(source,token,code,names,signatures,bank,operand,meter)?;
    if(operand.waiting){
        discard complete_module_operand(source,token,code,names,signatures,result,depth,flow,bank,operand,deadline,fuel)?;
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(done);
}

fn Result<bool,errors::Error> finish_post_replay(ref mut BodyProgress work,ref mut body_work::State cursor,usize value,usize deadline){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard body_work::resume(cursor,9,value,false)?;
    work.phase=2;
    return .ok(false);
}

// The first finish step pays the existing Fuel. Phase 7 carries the
// remaining local rows, so additional batches only renew the work allowance.
fn Result<bool,errors::Error> advance_body_finish(ref functions::Table signatures,ref mut ir::Program code,
    ref mut BodyProgress work,ref locals::Table names,ref lexer::State token,ref body_work::State cursor,
    ref mut metadata_budget::State meter){
    let usize f=work.function;
    let bool terminal=body_work::prepared(cursor)?;
    if(!terminal && signatures.return_types[f]==13){
        if(!metadata_budget::admit(meter,4096,token.begin)?){return .ok(false);}
        if(work.phase!=7){
            let usize ended=places::release(names,code,0,token.begin)?;
            work.finalize_cursor=names.count;
            work.phase=7;
        }
        let usize start=work.finalize_cursor;
        let usize stop=if(start>8){start-8}else{0};
        var usize row=start;
        while(row>stop){
            row-=1;
            let usize released=arrays::release_at(names,code,row,token.begin)?;
        }
        work.finalize_cursor=stop;
        if(stop!=0){return .ok(false);}
    }
    let usize finished=seal_body(signatures,f,code,token,terminal)?;
    work.function=f+1;
    work.phase=1;
    return .ok(false);
}

fn Result<bool,source_errors::Error> lower_modules_mode(ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output){
    let collecting::Prepared input=switch(collecting::collect(module_entries::index(selected))){
        case .ok(v):{v}case .err(e):{return .err(source_errors::Error{.code=errors::make(5,e.at.start),.at=e.at});}
    };
    return lower_modules_collected(ref input,selected,builder,code,output);
}
fn Result<bool,source_errors::Error> lower_modules_collected(ref collecting::Prepared input,ref module_entries::Entry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output){
    let ref u8[] source=collecting::source(module_entries::index(selected));
    let ref source_context::Table scope=ref input.context;
    let bool retained=switch(source_features::retained_scoped(source,scope)){
        case .ok(v):{v}case .err(e):{return .err(module_error(selected,e,16));}
    };
    if(retained || output){let usize lowered=lower_module_references(source,scope,selected,builder,code,output)?;}
    else{let literal_collection::Index literals=literal_collection::empty();var usize active=16;
        switch(lower_module(source,scope,selected,false,ref literals,ref mut code.body,ref mut active)){
            case .ok(_):{}case .err(e):{return .err(module_error(selected,e,active));}
        };
    }return .ok(retained || output);
}
fn source_errors::Error module_error(ref module_entries::Entry selected,errors::Error error,usize active){
    return if(error.offset==0){source_errors::absent(error)}else{source_errors::map(module_index::snapshot(module_entries::index(selected)),error,active)};
}
fn Result<usize,errors::Error> lower_module(ref u8[] source,ref source_context::Table scope,
    ref module_entries::Entry selected,bool references,ref literal_collection::Index literals,ref mut ir::Program code,ref mut usize active){
    var functions::Table signatures=functions::scan_scoped(source,scope,selected,references)?;
    return lower_prepared(source,false,references,references,literals,ref mut signatures,code,active,0);
}
fn Result<usize,source_errors::Error> lower_module_references(ref u8[] source,ref source_context::Table scope,
    ref module_entries::Entry selected,ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output){
    let literal_collection::Index literals=module_literals(builder,source,scope,module_entries::index(selected))?;
    var usize active=16;
    var functions::Table signatures=switch(functions::scan_scoped(source,scope,selected,true)){
        case .ok(v):{v}case .err(e):{return .err(module_error(selected,e,16));}
    };signatures.output=output;
    switch(lower_prepared(source,false,true,true,ref literals,ref mut signatures,ref mut code.body,ref mut active,0)){
        case .ok(_):{}case .err(e):{return .err(module_error(selected,e,active));}
    };
    return module_reference_signature(source,scope,selected,code);
}
fn Result<literal_collection::Index,source_errors::Error> module_literals(ref mut static_images::Builder builder,
    ref u8[] source,ref source_context::Table scope,ref module_index::Index index){
    return module_literal_result(literal_collection::collect_scoped(builder,source,scope),index);
}
fn Result<literal_collection::Index,source_errors::Error> module_literals_metered(ref mut static_images::Builder builder,
    ref u8[] source,ref source_context::Table scope,ref module_index::Index index,usize deadline,ref mut usize fuel){
    return module_literal_result(literal_collection::collect_scoped_metered(builder,source,scope,deadline,fuel),index);
}
fn Result<literal_collection::Index,source_errors::Error> module_literal_result(
    Result<literal_collection::Index,literal_source::Error> collected,ref module_index::Index index){
    return switch(collected){
        case .ok(v):{.ok(v)}case .err(e):{.err(module_literal_failure(e,index))}
    };
}
fn source_errors::Error module_literal_failure(literal_source::Error e,ref module_index::Index index){
    return input_module_error(index,public_error(switch(e.kind){
        case .Source:{image_source_error(e.source)}case .Image:{image_literal_error(e.image)}
    }),16);
}

fn Result<usize,source_errors::Error> module_reference_signature(ref u8[] source,ref source_context::Table scope,
    ref module_entries::Entry selected,ref mut reference_ir::Program code){
    var functions::Table signatures=switch(functions::scan_scoped(source,scope,selected,true)){
        case .ok(v):{v}case .err(e):{return .err(module_error(selected,e,16));}
    };
    return bind_reference_signature(source,ref mut signatures,selected,code,0);
}
fn Result<usize,source_errors::Error> module_reference_signature_until(ref u8[] source,ref source_context::Table scope,
    ref module_entries::Entry selected,ref mut reference_ir::Program code,usize deadline){
    let ref module_index::Index index=module_entries::index(selected);
    let usize entry=module_entries::selected(selected);
    var functions::Table signatures=switch(signature_scan::scan_indexed_until(source,scope,index,entry,true,deadline)){
        case .ok(v):{v}case .err(e):{return .err(module_error(selected,e,16));}
    };
    return bind_reference_signature(source,ref mut signatures,selected,code,deadline);
}
fn Result<usize,source_errors::Error> bind_reference_signature(ref u8[] source,ref mut functions::Table signatures,
    ref module_entries::Entry selected,ref mut reference_ir::Program code,usize deadline){
    switch(source_origins::infer_until(source,signatures,deadline)){case .ok(_):{}case .err(e):{return .err(module_error(selected,e,16));}};
    code.origins=signatures.return_slice_inputs;
    var u8[128] parameters=[0;128];var u8[16] results=[0;16];
    let ref ir::Program body=ref code.body;var usize f=0;
    while(f<signatures.count){
        if(signatures.return_slice_elements[f]==10){results[f]=3;}
        var usize i=0;while(i<signatures.arities[f]){let usize at=f*8+i;
            if(signatures.param_slices[at] && signatures.param_slice_elements[at]==10){parameters[body.register_starts[f]+i]=3;}i+=1;
        }f+=1;
    }code.parameters=parameters;code.results=results;return .ok(signatures.count);
}

// Private one-shared-byte-input entry. The exact selected Index is rebuilt into
// the same body compiler; separate independent input admission must follow.
pub fn Result<usize,source_errors::Error> lower_input_modules(ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code){
    return lower_input_modules_mode(selected,builder,code,false);
}
pub fn Result<usize,source_errors::Error> lower_input_output_modules(ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code){
    return lower_input_modules_mode(selected,builder,code,true);
}
pub fn Result<usize,source_errors::Error> lower_input_modules_until(ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output,usize deadline){
    var usize fuel=metadata_budget::unlimited();
    return lower_input_modules_metered(selected,builder,code,output,deadline,ref mut fuel);
}
pub fn Result<usize,source_errors::Error> lower_input_modules_metered(ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output,usize deadline,ref mut usize fuel){
    let ref module_index::Index index=input_entries::index(selected);
    var module_source::State work=module_source::begin(false);
    discard module_source::finish_metered(index,ref mut work,deadline,fuel)?;
    return lower_input_modules_prepared_metered(selected,ref work,builder,code,output,deadline,fuel);
}
fn Result<usize,source_errors::Error> lower_input_modules_prepared_metered(ref input_entries::InputEntry selected,
    ref module_source::State work,ref mut static_images::Builder builder,ref mut reference_ir::Program code,
    bool output,usize deadline,ref mut usize fuel){
    if(!work.done || work.classify){return .err(source_errors::absent(errors::absent(5,0)));}
    if(clock::expired(deadline)){return .err(source_errors::absent(errors::absent(errors::deadline_kind(),0)));}
    let ref module_index::Index index=input_entries::index(selected);
    let ref collecting::Prepared input=ref work.context.result;
    let ref u8[] source=collecting::source(index);
    let ref source_context::Table scope=ref input.context;
    let literal_collection::Index literals=module_literals_metered(builder,source,scope,index,deadline,fuel)?;
    var functions::Table signatures=switch(signature_scan::scan_indexed_metered(source,scope,index,input_entries::selected(selected),true,false,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(input_module_error(index,e,16));}
    };
    signatures.output=output;
    return lower_reference_bodies_until(index,source,ref literals,ref mut signatures,code,deadline,fuel);
}
// Input and output both require reference metadata. The synchronous adapters
// drain the same body cursor as the private Engine and preserve the Index for spans.
fn Result<usize,source_errors::Error> lower_reference_bodies_until(ref module_index::Index index,ref u8[] source,
    ref literal_collection::Index literals,ref mut functions::Table signatures,ref mut reference_ir::Program code,usize deadline,ref mut usize fuel){
    var BodyProgress progress=begin_module_bodies();
    var lexer::State token=lexer::empty();var locals::Table names=locals::empty();
    var loops::State flow=loops::empty();var body_work::State cursor=body_work::begin(0,false);
    while(true){
        if(clock::expired(deadline)){return .err(source_errors::absent(errors::absent(errors::deadline_kind(),0)));}
        if(!body_step_prepaid(ref progress,ref cursor)){
            switch(metadata_budget::prepay(fuel,token.begin)){
                case .ok(_):{}case .err(e):{return .err(input_module_error(index,e,progress.active));}
            };
        }
        var metadata_budget::State meter=metadata_budget::empty();
        switch(advance_synchronous_body(source,literals,signatures,code,ref mut progress,
            ref mut token,ref mut names,ref mut flow,ref mut cursor,ref mut meter,deadline,fuel)){
            case .ok(done):{if(done){return .ok(code.body.count);}}
            case .err(e):{return .err(input_module_error(index,e,progress.active));}
        };
    }
    return .err(source_errors::absent(errors::absent(5,0)));
}

fn Result<bool,errors::Error> advance_synchronous_body(ref u8[] source,ref literal_collection::Index literals,
    ref mut functions::Table signatures,ref mut reference_ir::Program code,ref mut BodyProgress progress,
    ref mut lexer::State token,ref mut locals::Table names,ref mut loops::State flow,
    ref mut body_work::State cursor,ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel){
    if(cursor.request==9){
        if(!advance_module_post_token(source,signatures,progress,cursor,meter,deadline,fuel)?){return .ok(false);}
        let lexer::State post=lexer_work::prepared(ref cursor.token)?;
        return lower_post_synchronously(source,signatures,ref mut code.body,progress,names,flow,cursor,post,deadline,fuel);
    }
    return advance_module_body(source,true,literals,signatures,code,progress,token,names,flow,cursor,meter,true,deadline,fuel);
}
fn Result<usize,source_errors::Error> lower_input_modules_mode(ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output){
    let ref module_index::Index index=input_entries::index(selected);
    let collecting::Prepared input=switch(collecting::collect(index)){
        case .ok(v):{v}case .err(e):{return .err(source_errors::Error{.code=errors::make(5,e.at.start),.at=e.at});}
    };
    return lower_input_collected(ref input,selected,builder,code,output);
}
fn Result<usize,source_errors::Error> lower_input_collected(ref collecting::Prepared input,ref input_entries::InputEntry selected,
    ref mut static_images::Builder builder,ref mut reference_ir::Program code,bool output){
    let ref module_index::Index index=input_entries::index(selected);
    let ref u8[] source=collecting::source(index);let ref source_context::Table scope=ref input.context;
    let literal_collection::Index literals=module_literals(builder,source,scope,index)?;
    var functions::Table signatures=switch(functions::scan_input_scoped(source,scope,selected)){
        case .ok(v):{v}case .err(e):{return .err(input_module_error(index,e,16));}
    };signatures.output=output;
    var usize active=16;
    switch(lower_prepared(source,false,true,true,ref literals,ref mut signatures,ref mut code.body,ref mut active,0)){
        case .ok(_):{}case .err(e):{return .err(input_module_error(index,e,active));}
    };
    return .ok(finish_reference_lowering(ref signatures,code));
}
fn void seed_reference_metadata(ref functions::Table signatures,ref mut reference_ir::Program code){
    code.origins=signatures.return_slice_inputs;
    code.parameters=[0;128];code.results=[0;16];
}
fn void write_reference_metadata(ref functions::Table signatures,ref mut reference_ir::Program code,usize f){
    if(signatures.return_slice_elements[f]==10){code.results[f]=3;}
    var usize i=0;
    while(i<signatures.arities[f]){
        let usize at=f*8+i;
        if(signatures.param_slices[at] && signatures.param_slice_elements[at]==10){
            let usize formal=code.body.register_starts[f]+i;
            code.parameters[formal]=3;
        }
        i+=1;
    }
}
fn usize finish_reference_lowering(ref functions::Table signatures,ref mut reference_ir::Program code){
    seed_reference_metadata(signatures,code);
    var usize f=0;
    while(f<signatures.count){write_reference_metadata(signatures,code,f);f+=1;}
    return code.body.count;
}
fn source_errors::Error input_module_error(ref module_index::Index index,errors::Error e,usize active){
    return if(e.offset==0){source_errors::absent(e)}else{source_errors::map(module_index::snapshot(index),e,active)};
}
