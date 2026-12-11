module value_source;
import cells as cells;
import struct_locate_work as record_names;
import struct_source as structs;
import struct_layout as record_layout;
import struct_layout_work as record_layout_work;
import struct_scan_work as record_scan;
import function_scan_work as signature_scan;
import source_context as scopes;
import source_context_work as collecting;
import module_index as modules;

import value_ir as values;
import value_properties as properties;
import value_type_source as annotations;
import value_source_bindings as bindings;
import value_source_functions as functions;
import value_source_ops as ops;
import value_source_control as branches;
import value_source_propagation as propagation;
import value_source_context as context;
import value_source_calls as source_calls;
import value_buffer_source as buffers;
import value_buffer_copy_source as buffer_copy;
import value_view_source as view_source;
import value_view_bindings as view_bindings;
import value_view_liveness as liveness;
import value_source_boolean as boolean;
import value_source_loops as looping;
import value_source_headers as headers;
import functions as signatures;
import slice_result_source_origins as reference_origins;
import lexer as lexer;
import locals as locals;
import ir as ir;
import types as types;
import casts as casts;
import errors as errors;
import std::vec as vec;
import std::num as num;
import value_walk_work as walk;
import value_expression_work as evaluation;
import value_call_source_work as call_work;
import value_buffer_call_work as buffer_work;
import value_view_source_work as view_work;
import operand_preflight_work as preflight;
import argument_name_work as name_work;
import metadata_budget as budget;
import runtime_clock as clock;

// Private source lowering to the existing independently verified value dialect.
// Exact types are canonical node IDs; ordinary scalars remain ordinary registers.
// The complete candidate is discarded on any error. Public compiler routes do
// not select this path or retry a failed compile under another dialect.
// A named typed value is a compiler-only delayed capture, never an owner alias.
// Postfix inspection reads it in place; value consumers capture before evaluating
// any later operand, argument or cleanup. This also preserves `(name).is_ok`.
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] name){return s.kind==2 && lexer::equal(source[s.begin..s.end],name);}
fn errors::Error wrong(usize at){return errors::make(3,at);}
// Borrow nested metadata before scalar projections to bound recursive frames.
fn usize position(ref values::Program unit){let ref ir::Program body=ref unit.body;return body.count;}
fn usize register_count(ref values::Program unit){let ref ir::Program body=ref unit.body;return body.registers;}
fn usize call_count(ref values::Program unit){let ref ir::Program body=ref unit.body;return body.call_count;}
fn u8 register_type(ref values::Program unit,usize index){let ref ir::Program body=ref unit.body;return body.types[index];}
fn usize name_count(ref bindings::State state){let ref locals::Table names=ref state.names;return names.count;}
fn usize function_id(ref bindings::State state){let ref locals::Table names=ref state.names;return names.function;}
fn bool must_use_result(ref properties::Catalog catalog,usize exact){return catalog.nodes[exact].kind==6;}

fn Result<context::Value,errors::Error> buffer_call_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,usize depth,bool staged){
    let usize at=s.begin;let u8 op=buffers::operation(source,s,state)?;
    if(op==100 || op==102 || op==103){return buffer_scalar_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged,op,at);}
    return buffer_other_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged,op,at,context::nothing());
}
fn Result<context::Value,errors::Error> buffer_other_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,usize depth,bool staged,u8 op,usize at,context::Value input){
    if(op==95){let usize close=lexer::punctuation(source,s,41)?;return buffers::empty_raw(unit,state,exact,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    let bool writing=buffers::writes_receiver(op);
    let bool method=!input.nothing;
    let usize type=if(method){input.exact}else{context::intern_with_budget(unit,4,0,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?};
    var context::Value receiver=input;
    let usize parent=compile_budget.working;
    var vec::Vec<bindings::Snapshot> operand_entry=vec::empty<bindings::Snapshot>();
    if(!method){
        let usize prefix=buffers::prefix(source,s,writing)?;
        let usize input_type=if(op==99 || op==105 || op==106){64}else{type};
        if(buffers::has_arguments(op)){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut operand_entry,true,parent)?;}
        receiver=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,input_type,1,depth+1,staged)?;
        if(receiver.bottom && buffers::has_arguments(op)){
            discard lexer::punctuation(source,s,44)?;
            discard check_dead_buffer_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,ref operand_entry,op,depth+1,staged)?;
        }
        discard branches::release_with_budget(ref mut operand_entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    if(receiver.bottom){
        let usize close=lexer::punctuation(source,s,41)?;compile_budget.working=parent;return .ok(context::bottom());
    }
    if(op==99 && view_source::reference(receiver)){
        if(!buffer_formal(table,state,receiver)){return .err(wrong(at));}
        discard lexer::punctuation(source,s,41)?;
        return borrowed_buffer_scalar(compile_budget,unit,state,op,receiver.value,0,exact,at);
    }
    if(op==106 && view_source::reference(receiver)){
        if(!buffer_formal(table,state,receiver)){return .err(wrong(at));}
        discard lexer::punctuation(source,s,41)?;
        return context::expected(receiver,exact,at);
    }
    if(op==105 && view_source::reference(receiver)){
        let usize close=lexer::punctuation(source,s,41)?;
        let usize captured=view_source::capture_with_budget(unit,state,receiver,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        return buffer_copy::finish_view_raw(unit,state,paths,flow,captured,exact,at,compile_budget.deadline,compile_budget.working,compile_budget);
    }
    let buffers::Reference first=buffers::begin_with_budget(unit,state,receiver,writing,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var buffers::Reference second=buffers::none();var usize index=0;var usize value=0;
    if(buffers::has_arguments(op)){
        if(!method){let usize comma=lexer::punctuation(source,s,44)?;}
        if(op==104){
            discard buffers::prefix(source,s,false)?;
            let context::Value argument=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,depth+1,staged)?;
            if(argument.bottom){discard lexer::punctuation(source,s,41)?;compile_budget.working=parent;return .ok(context::bottom());}
            if(view_source::reference(argument)){
                discard lexer::punctuation(source,s,41)?;
                let usize view=view_source::capture_with_budget(unit,state,argument,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
                compile_budget.working=parent;
                return buffers::finish_raw(unit,state,112,first,buffers::none(),0,view,exact,at,compile_budget.deadline,ref mut compile_budget.fuel);
            }
            second=buffers::begin_with_budget(unit,state,argument,false,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }else{
            let usize scalar=context::intern_with_budget(unit,1,if(op==102){10}else{12},0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
            if(op==101){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut operand_entry,true,parent)?;}
            let context::Value argument=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,scalar,1,depth+1,staged)?;
            if(argument.bottom){
                if(op==101){
                    discard lexer::punctuation(source,s,44)?;
                    discard check_dead_scalar_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref operand_entry,depth+1,staged,10,false)?;
                }
                let usize close=lexer::punctuation(source,s,41)?;compile_budget.working=parent;return .ok(context::bottom());
            }
            let usize register=context::as_scalar_with_budget(unit,state,argument,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
            if(op==100 || op==101){index=register;}else{value=register;}
        }
    }
    if(op==101){let usize comma=lexer::punctuation(source,s,44)?;
        let usize scalar=context::intern_with_budget(unit,1,10,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        let context::Value argument=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,scalar,1,depth+1,staged)?;
        if(argument.bottom){let usize close=lexer::punctuation(source,s,41)?;compile_budget.working=parent;return .ok(context::bottom());}
        value=context::as_scalar_with_budget(unit,state,argument,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    let usize close=lexer::punctuation(source,s,41)?;
    if(op==105){return buffer_copy::finish_raw(unit,state,paths,flow,first,exact,at,compile_budget.deadline,compile_budget.working,compile_budget);}
    if(op==106){return view_source::begin_with_budget(unit,state,first,exact,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    compile_budget.working=parent;
    return buffers::finish_raw(unit,state,op,first,second,index,value,exact,at,compile_budget.deadline,ref mut compile_budget.fuel);
}

fn Result<context::Value,errors::Error> expression_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,u8 minimum,usize depth,bool staged){
    discard check_depth(compile_budget,depth,s.begin)?;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    let usize parent=compile_budget.working;
    discard save_binary_entry(compile_budget,source,s,state,paths,ref mut entry,minimum,255,parent)?;
    var context::Value left=converted(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged)?;
    while(context::precedence(s.kind)>=minimum && context::precedence(s.kind)!=0){
        let u8 operation=s.kind;let u8 priority=context::precedence(operation);let usize at=s.begin;
        if(left.bottom){
            discard check_dead_binary_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,exact,64,0,minimum,depth,staged)?;
            compile_budget.working=parent;
            return .ok(context::bottom());
        }
        let usize a=context::as_scalar_with_budget(unit,state,left,at,compile_budget.deadline,ref mut compile_budget.fuel)?;let usize next=lexer::next(source,s)?;
        if(operation==132 || operation==133){
            let boolean::Pending pending=boolean::begin_with_budget(unit,state,paths,operation,a,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
            let context::Value right=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,priority+1,depth+1,staged)?;
            left=raw_boolean_finish(compile_budget,unit,state,paths,flow,left,right,pending,at)?;continue;
        }
        discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard save_binary_entry(compile_budget,source,s,state,paths,ref mut entry,minimum,priority,parent)?;
        let context::Value right=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,left.exact,priority+1,depth+1,staged)?;
        if(right.bottom){
            discard check_binary_type(unit,left.exact,operation,at)?;
            if(context::precedence(s.kind)>=minimum && context::precedence(s.kind)!=0){
                discard check_dead_binary_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,exact,left.exact,operation,minimum,depth,staged)?;
            }
            compile_budget.working=parent;
            return .ok(context::bottom());
        }
        left=raw_binary_finish(compile_budget,unit,state,left,right,operation,a,at)?;
    }
    compile_budget.working=parent;
    return context::expected(left,exact,s.begin);
}
// Keep casts outside atom: recursive unary operands must finish before widening.
// Clear literal context only for this operand, as in the public scalar compiler.
fn Result<context::Value,errors::Error> converted_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let bool explicit=casts::follows(source,s)?;
    let usize expected=if(explicit){64}else{exact};
    var context::Value value=atom(compile_budget,source,s,unit,state,table,plan,paths,flow,expected,depth,staged)?;
    return raw_cast_suffix(compile_budget,source,s,unit,state,value);
}
fn Result<context::Value,errors::Error> constructor_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let usize at=s.begin;let usize dot=lexer::next(source,s)?;
    let bool some=word(source,s,b"some");let bool none=word(source,s,b"none");
    let bool ok=word(source,s,b"ok");let bool err=word(source,s,b"err");
    if(!some && !none && !ok && !err){return .err(wrong(at));}
    if(exact==64 && !some){return .err(wrong(at));}
    if(exact!=64 && (exact>=unit.catalog.count ||
        unit.catalog.nodes[exact].kind!=if(some || none){5}else{6})){return .err(wrong(at));}
    let usize name=lexer::next(source,s)?;var usize wrapper=exact;var usize payload=16;
    if(!none){
        let usize open=lexer::punctuation(source,s,40)?;
        let usize child=if(exact==64){64}else if(err){unit.catalog.nodes[exact].second as usize}else{unit.catalog.nodes[exact].first as usize};
        let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,child,1,depth+1,staged)?;
        let usize close=lexer::punctuation(source,s,41)?;
        if(value.bottom){return .ok(context::bottom());}
        if(exact==64){wrapper=context::intern_with_budget(unit,5,context::byte(value.exact),0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        payload=context::as_value_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    let usize built=ops::tag_with_budget(unit,state,wrapper,payload,if(some || ok){1}else{0},at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(payload!=16){let usize released=bindings::drop_with_budget(unit,state,payload,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    return .ok(context::owned(wrapper,built));
}

// Aggregate reference names point to older names in the same lexical table.
// Values carry the root slot for ordinary reads and the access path for reborrows.
fn usize loan_parent(ref bindings::State state,usize name){
    let usize encoded=state.names.registers[name];
    return if(encoded>=256 && encoded<384 && encoded%64<name){encoded%64}else{64};
}
fn usize loan_root(ref bindings::State state,usize name){
    var usize row=name;
    while(loan_parent(state,row)<row){row=loan_parent(state,row);}
    return row;
}
fn usize loan_owner(ref bindings::State state,usize name){
    var usize owner=name;
    while(state.bindings[owner]==0 && loan_parent(state,owner)<owner){owner=loan_parent(state,owner);}
    return owner;
}
fn usize access_name(context::Value value){
    return if(value.access==0){value.binding}else{(value.access-1)%64};
}
fn Result<usize,errors::Error> allow_access(bool enabled,usize deadline,ref bindings::State state,usize name,bool writing,usize at,ref mut usize fuel){
    if(!enabled){return .ok(name);}
    let usize root=loan_root(state,name);var usize path=0;let usize one=1;var usize row=name;
    while(row<64){path|=one<<row;row=loan_parent(state,row);}
    row=root+1;
    while(row<state.names.count){
        discard budget::visit(fuel,deadline,at)?;
        let usize encoded=state.names.registers[row];
        if(encoded>=256 && (path&(one<<row))==0 && (writing || encoded>=320) && loan_root(state,row)==root){return .err(wrong(at));}
        row+=1;
    }
    return .ok(root);
}
fn Result<usize,errors::Error> open_borrow_groups(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State cursor){
    var usize groups=0;
    while(cursor.kind==40){
        if(groups>=32){return .err(errors::make(4,cursor.begin));}
        discard lexer::next_with_budget(source,cursor,meter.deadline,ref mut meter.fuel)?;
        groups+=1;
    }
    return .ok(groups);
}
fn Result<usize,errors::Error> close_borrow_groups(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State cursor,usize groups){
    var usize remaining=groups;
    while(remaining!=0){
        discard lexer::punctuation_with_budget(source,cursor,41,meter.deadline,ref mut meter.fuel)?;
        remaining-=1;
    }
    return .ok(groups);
}
fn Result<usize,errors::Error> borrow_start(ref mut branches::Meter meter,ref u8[] source,ref lexer::State start){
    var lexer::State cursor=lexer::snapshot(start);
    discard open_borrow_groups(meter,source,ref mut cursor)?;
    return .ok(cursor.begin);
}
// A projected shared argument owns a temporary value slot. Keep the lexical
// root separately so a later argument cannot mutate a sibling field.
fn Result<usize,errors::Error> projected_argument(ref mut branches::Meter meter,ref u8[] source,
    ref bindings::State state,ref lexer::State start,ref lexer::State end,bool enabled){
    if(!enabled){return .ok(64);}
    var lexer::State cursor=lexer::snapshot(start);
    let usize groups=open_borrow_groups(meter,source,ref mut cursor)?;
    if(cursor.kind!=2){return .ok(64);}
    let usize begin=cursor.begin;let usize finish=cursor.end;
    discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    if(cursor.kind!=46){return .ok(64);}
    while(cursor.kind==46){
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
        if(cursor.kind!=2){return .ok(64);}
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    }
    var usize remaining=groups;
    while(remaining!=0 && cursor.kind==41){
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;remaining-=1;
    }
    if(remaining!=0 || cursor.begin!=end.begin){return .ok(64);}
    let usize name=name_work::local_metered(source,ref state.names,begin,finish,meter.deadline,ref mut meter.fuel)?;
    return .ok(name);
}
fn Result<usize,errors::Error> check_shared_argument(ref mut branches::Meter meter,ref signatures::Table table,usize p,
    ref bindings::State state,context::Value value,usize projected,usize at){
    if(signatures::aggregate_borrow(table,p)){
        let usize name=if(projected<64){projected}else{access_name(value)};
        if(name>=state.names.count){return .err(wrong(at));}
        let usize root=loan_root(state,name);
        if(root>=state.names.count){return .err(wrong(at));}
        let usize one=1;
        let usize mask=one<<root;
        if((meter.exclusive_arguments&mask)!=0){return .err(wrong(at));}
        if(signatures::mutable_aggregate(table,p)){
            if(!state.names.mutable[name] || (value.access!=0 && value.access<128) || (meter.shared_arguments&mask)!=0){return .err(wrong(at));}
            discard allow_access(meter.aggregate_results,meter.deadline,state,name,true,at,ref mut meter.fuel)?;
            meter.exclusive_arguments|=mask;
        }else{meter.shared_arguments|=mask;}
    }
    return .ok(0);
}
// Each writable field argument has a live typed child slot during CALL.
struct FieldWrites {usize[8] starts;usize[8] slots;usize[8] arrays;usize[8] indices;usize[8] flush;}
fn FieldWrites no_writes(){return FieldWrites{.starts=[0;8],.slots=[0;8],.arrays=[0;8],.indices=[0;8],.flush=[0;8]};}
fn Result<context::Value,errors::Error> element_argument(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged,
    bool writing,ref mut FieldWrites writes,usize row){
    let usize groups=open_borrow_groups(meter,source,s)?;
    let usize at=s.begin;let usize name=name_work::local_metered(source,ref state.names,s.begin,s.end,meter.deadline,ref mut meter.fuel)?;
    if(name>=state.names.count){return .err(wrong(at));}
    discard allow_access(meter.aggregate_results,meter.deadline,state,name,writing,at,ref mut meter.fuel)?;
    let usize owner=loan_owner(state,name);
    var lexer::State look=lexer::snapshot(s);discard lexer::next_with_budget(source,ref mut look,meter.deadline,ref mut meter.fuel)?;
    if(look.kind==44 || look.kind==41 || look.kind==59 || look.kind==125){
        if(writing && (!state.names.mutable[name] || state.bindings[owner]==0)){return .err(wrong(at));}
        var context::Value named=expression(meter,source,s,unit,state,table,plan,paths,flow,exact,1,depth,staged)?;
        discard close_borrow_groups(meter,source,s,groups)?;
        named.access=name+1+if(writing){128}else{0};return .ok(named);
    }
    if(state.bindings[owner]==0 || (writing && !state.names.mutable[name])){return .err(wrong(at));}
    if(look.kind==46){
        let usize record=(state.bindings[owner] as usize)-1;
        var context::Value field=context::owned(values::type_id(unit,record),record);
        *s=look;
        field=record_projection_place(meter,source,s,unit,state,table,field,true)?;
        while(s.kind==46){field=record_projection_place(meter,source,s,unit,state,table,field,false)?;}
        discard close_borrow_groups(meter,source,s,groups)?;
        if(field.exact!=exact){return .err(wrong(at));}
        field.access=name+1+if(writing){128}else{0};
        return .ok(field);
    }
    if(look.kind!=91){return .err(wrong(at));}
    let usize array=(state.bindings[owner] as usize)-1;
    let properties::Node node=context::catalog_node(unit,values::type_id(unit,array));
    if(node.kind!=2 || context::catalog_node(unit,exact).first!=node.first){return .err(wrong(at));}
    discard lexer::next_with_budget(source,s,meter.deadline,ref mut meter.fuel)?;
    discard lexer::punctuation_with_budget(source,s,91,meter.deadline,ref mut meter.fuel)?;
    let usize index_type=context::intern_with_budget(unit,1,12,0,at,meter.deadline,ref mut meter.fuel)?;
    let context::Value index=expression(meter,source,s,unit,state,table,plan,paths,flow,index_type,1,depth,staged)?;
    discard lexer::punctuation_with_budget(source,s,93,meter.deadline,ref mut meter.fuel)?;
    discard close_borrow_groups(meter,source,s,groups)?;
    if(index.bottom){return .ok(index);}
    let usize reg=context::as_scalar_with_budget(unit,state,index,at,meter.deadline,ref mut meter.fuel)?;
    let usize read=ops::array_read(unit,state,array,reg,node.first,at,meter.deadline,ref mut meter.fuel)?;
    writes.indices[row]=reg+1;
    var context::Value value=context::scalar(exact,read);
    if(writing){
        let usize slot=ops::scalar_value_with_budget(unit,state,read,exact,at,meter.deadline,ref mut meter.fuel)?;
        writes.arrays[row]=array+1;writes.slots[row]=slot;
        value=context::owned(exact,slot);
    }
    value.access=name+1+if(writing){128}else{0};return .ok(value);
}
fn bool scalar_argument(ref signatures::Table t,usize p){
    return signatures::aggregate_borrow(t,p) && t.param_records[p]==0 && t.param_lengths[p]==0;
}
fn Result<usize,errors::Error> publish_fields(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref FieldWrites writes,usize at){
    var usize row=0;
    while(row<8){
        if(writes.arrays[row]!=0){
            let usize array=writes.arrays[row]-1;let usize slot=writes.slots[row];
            let usize reg=ops::scalar_read_with_budget(unit,state,slot,true,at,meter.deadline,ref mut meter.fuel)?;
            discard ops::array_store(unit,state,array,writes.indices[row]-1,reg,at,meter.deadline,ref mut meter.fuel)?;
        }else if(writes.starts[row]!=0){
            var lexer::State s=scopes::state(source,ref table.context,writes.starts[row]-1)?;
            discard lexer::next_with_budget(source,ref mut s,meter.deadline,ref mut meter.fuel)?;
            let usize name=name_work::local_metered(source,ref state.names,s.begin,s.end,meter.deadline,ref mut meter.fuel)?;
            if(name>=state.names.count){return .err(wrong(at));}
            let usize owner=loan_owner(state,name);
            let usize parent=(state.bindings[owner] as usize)-1;let usize child=writes.slots[row];
            discard lexer::next_with_budget(source,ref mut s,meter.deadline,ref mut meter.fuel)?;
            discard write_record_projection(meter,source,unit,state,table,ref mut s,parent,child,at,true)?;
            if(owner!=loan_root(state,name)){discard flush_projection(meter,source,unit,state,table,parent,at)?;}
        }
        if(writes.flush[row]!=0){discard flush_projection(meter,source,unit,state,table,writes.flush[row]-1,at)?;}
        row+=1;
    }
    return .ok(0);
}
fn Result<usize,errors::Error> write_record_projection(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref mut lexer::State s,usize parent_slot,usize child_slot,usize at,bool consume){
    var usize parent=parent_slot;var usize child=child_slot;
    var usize[16] parents=[0;16];var u8[16] fields=[0;16];var usize count=0;
    while(s.kind==46){
        if(count==16){return .err(errors::make(4,at));}
        discard lexer::next_with_budget(source,s,meter.deadline,ref mut meter.fuel)?;
        let usize nominal=context::catalog_node(unit,values::type_id(unit,parent)).first as usize;
        let record_names::Location loc=locate_record(meter,source,ref table.context,s.begin,s.end,nominal)?;
        let usize field=record_field(meter,source,ref table.context,s,loc.body,unit.catalog.records.fields[nominal] as usize)?;
        parents[count]=parent;fields[count]=context::byte(field);count+=1;
        discard lexer::next_with_budget(source,s,meter.deadline,ref mut meter.fuel)?;
        if(s.kind==46){
            let usize exact=field_type(meter,unit,nominal*16+field,at)?;
            parent=ops::record_op(unit,state,135,exact,parent,0,context::byte(field),at,meter.deadline,ref mut meter.fuel)?;
        }
    }
    while(count!=0){count-=1;parent=parents[count];
        let usize exact=values::type_id(unit,parent);
        discard ops::record_op(unit,state,134,exact,parent,child,fields[count],at,meter.deadline,ref mut meter.fuel)?;
        if(consume || child!=child_slot){discard bindings::drop_with_budget(unit,state,child,at,meter.deadline,ref mut meter.fuel)?;}
        child=parent;
    }
    return .ok(parent_slot);
}
// Publish through every enclosing projected local after an assignment or reborrow.
fn bool lexical_projection(ref bindings::State state,usize slot){
    var usize name=0;
    while(name<state.names.count){
        if(state.bindings[name] as usize==slot+1){return loan_parent(state,name)<name;}
        name+=1;
    }
    return false;
}
fn Result<usize,errors::Error> flush_projection(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,usize slot,usize at){
    var usize child=slot;
    while(child<16 && meter.projections[child].parent<child){
        let branches::Projection place=meter.projections[child];
        if(place.field==0){
            let usize reg=ops::scalar_read_with_budget(unit,state,child,false,at,meter.deadline,ref mut meter.fuel)?;
            discard ops::array_store(unit,state,place.parent,place.index,reg,at,meter.deadline,ref mut meter.fuel)?;
        }else if(place.field==signatures::field_selection()){
            discard selected_record_field(meter,unit,state,place.parent,child,place.index,true,at)?;
        }else{
            var lexer::State cursor=scopes::state(source,ref table.context,place.field-1)?;
            discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
            discard write_record_projection(meter,source,unit,state,table,ref mut cursor,place.parent,child,at,false)?;
        }
        child=place.parent;
        if(!lexical_projection(state,child)){break;}
    }
    return .ok(slot);
}

fn Result<usize,errors::Error> borrow_prefix(ref u8[] source,ref mut lexer::State s,bool exclusive,usize deadline,ref mut usize fuel){
    if(exclusive){return lexer::word_with_budget(source,s,b"mut",deadline,fuel);}
    if(word(source,s,b"mut")){return .err(wrong(s.begin));}
    return .ok(0);
}
fn bool buffer_formal(ref signatures::Table table,ref bindings::State state,context::Value value){
    let usize owner=function_id(state);
    return view_source::reference(value) && value.binding<table.arities[owner] &&
        signatures::buffer_borrow(table,owner*8+value.binding);
}
fn Result<context::Value,errors::Error> buffer_actual(ref mut branches::Meter meter,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,context::Value value,usize at){
    if(value.bottom || buffer_formal(table,state,value)){return .ok(value);}
    let buffers::Reference loan=buffers::begin_with_budget(unit,state,value,false,at,meter.deadline,ref mut meter.fuel)?;
    return view_source::begin_with_budget(unit,state,loan,65,at,meter.deadline,ref mut meter.fuel);
}

fn Result<usize,errors::Error> capture_call_argument(ref mut branches::Meter compile_budget,ref mut values::Program unit,ref mut bindings::State state,
    context::Value value,usize exact,usize at){
    if(exact==65){return view_source::capture_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    if(unit.catalog.nodes[exact].kind==1){return context::as_scalar_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    return context::as_value_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel);
}

fn Result<usize,errors::Error> remember_field(ref mut branches::Meter meter,ref u8[] source,
    ref signatures::Table table,ref bindings::State state,ref lexer::State start,usize name,usize child){
    let usize begin=borrow_start(meter,source,start)?;
    var lexer::State cursor=scopes::state(source,ref table.context,begin)?;
    discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    let usize parent=(state.bindings[loan_owner(state,name)] as usize)-1;
    meter.projections[child]=branches::Projection{.parent=parent,.field=cursor.begin+1,.index=0};
    return .ok(begin);
}
fn Result<context::Value,errors::Error> prepare_call_loan(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,
    ref signatures::Table table,ref lexer::State start,context::Value value,usize projected,usize p,
    bool selected,ref mut FieldWrites writes,usize row,usize at){
    if(signatures::mutable_aggregate(table,p)){
        if(projected<64){
            if(selected){
                discard remember_field(meter,source,table,state,start,projected,value.value)?;
                writes.flush[row]=value.value+1;
                var context::Value alias=value;alias.access=projected+129;return .ok(alias);
            }
            writes.starts[row]=borrow_start(meter,source,start)?+1;writes.slots[row]=value.value;
        }else if(value.binding<64 && lexical_projection(state,value.value)){
            writes.flush[row]=value.value+1;
        }
        return .ok(value);
    }
    if(selected){return retain_argument(meter,unit,state,value,projected,at);}
    return .ok(value);
}
fn Result<context::Value,errors::Error> retain_argument(ref mut branches::Meter meter,ref mut values::Program unit,
    ref mut bindings::State state,context::Value value,usize projected,usize at){
    if(projected==64 && (value.binding!=64 || value.access==0)){return .ok(value);}
    var context::Value result=value;
    result.value=bindings::snapshot_projected(unit,state,value.value,at,meter.deadline,ref mut meter.fuel)?;
    meter.projections[result.value]=branches::no_projection();
    if(projected<64){result.access=projected+1;}
    return .ok(result);
}
fn Result<context::Value,errors::Error> returned_argument(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    usize target,context::Value actual,context::Value returned,usize at){
    let usize origin=table.aggregate_results[target] as usize;
    if(origin==0 || returned.bottom){return .ok(returned);}
    let usize name=access_name(actual);
    if(name>=state.names.count || !actual.typed){return .err(wrong(at));}
    let usize path=table.aggregate_projections[target];
    let usize exact=plan.results[target]-1;
    var context::Value alias=actual;
    if(path!=0){
        let bool selector=signatures::selector_result(table,target);
        if(returned.nothing==selector || returned.typed){return .err(wrong(at));}
        alias=materialize_projection(meter,source,unit,state,table,actual.value,path,returned.value,exact,at)?;
    }else if(!returned.nothing){return .err(wrong(at));}
    alias.access=name+1+if(origin>=128){128}else{0};
    return .ok(alias);
}
fn Result<context::Value,errors::Error> materialize_projection(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,usize parent,
    usize path,usize selector,usize exact,usize at){
    var usize slot=16;var usize field=path;var usize index=0;
    if(path==signatures::index_projection()){
        let u8 tag=context::catalog_node(unit,exact).first;
        let usize reg=ops::array_read(unit,state,parent,selector,tag,at,meter.deadline,ref mut meter.fuel)?;
        slot=ops::scalar_value_with_budget(unit,state,reg,exact,at,meter.deadline,ref mut meter.fuel)?;
        field=0;index=selector;
    }else if(path==signatures::field_selection()){
        slot=bindings::allocate_with_budget(unit,state,exact,at,meter.deadline,ref mut meter.fuel)?;
        discard selected_record_field(meter,unit,state,parent,slot,selector,false,at)?;
        index=selector;
    }else{
        var lexer::State cursor=scopes::state(source,ref table.context,path-1)?;
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
        let context::Value lender=context::owned(values::type_id(unit,parent),parent);
        var context::Value field_value=record_projection_place(meter,source,ref mut cursor,unit,state,table,lender,true)?;
        while(cursor.kind==46){field_value=record_projection_place(meter,source,ref mut cursor,unit,state,table,field_value,false)?;}
        if(field_value.exact!=exact){return .err(wrong(at));}
        slot=field_value.value;
    }
    meter.projections[slot]=branches::Projection{.parent=parent,.field=field,.index=index};
    return .ok(context::owned(exact,slot));
}

fn Result<context::Value,errors::Error> call_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize target,usize at,usize depth,bool staged){
    if(target>=table.count){return .err(wrong(at));}
    let usize open=lexer::punctuation(source,s,40)?;
    let usize origin=table.aggregate_results[target] as usize;var context::Value actual=context::nothing();var FieldWrites writes=no_writes();
    var usize[8] arguments=[0;8];var usize[8] captures=[16;8];var usize i=0;var bool extended=false;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    let usize parent=compile_budget.working;
    while(i<table.arities[target]){
        if(i!=0){let usize comma=lexer::punctuation(source,s,44)?;}
        let usize exact=plan.parameters[target*8+i]-1;
        if(table.param_slices[target*8+i]){let usize prefix=lexer::word(source,s,b"ref")?;
            discard borrow_prefix(source,s,signatures::mutable_aggregate(table,target*8+i),compile_budget.deadline,ref mut compile_budget.fuel)?;}
        if(i+1<table.arities[target]){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut entry,true,parent)?;}
        let lexer::State start=lexer::snapshot(s);
        var context::Value value=if(scalar_argument(table,target*8+i)){element_argument(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth+1,staged,signatures::mutable_aggregate(table,target*8+i),ref mut writes,i)?}else{expression(compile_budget,source,s,unit,state,table,plan,paths,flow,
            if(signatures::buffer_borrow(table,target*8+i)){64}else{exact},1,depth+1,staged)?};
        if(signatures::buffer_borrow(table,target*8+i)){value=buffer_actual(compile_budget,unit,state,table,value,at)?;}
        if(value.bottom){
            if(i+1<table.arities[target]){
                discard check_dead_call_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,target,i+1,at,depth+1,staged)?;
            }else{discard lexer::punctuation(source,s,41)?;}
            compile_budget.working=parent;
            return .ok(value);
        }

        let usize projected=projected_argument(compile_budget,source,state,ref start,s,signatures::shared_aggregate(table,target*8+i) || signatures::mutable_aggregate(table,target*8+i))?;
            discard check_shared_argument(compile_budget,table,target*8+i,state,value,projected,at)?;
            let bool selected=(origin&127)==i+1;
            let context::Value loan=prepare_call_loan(compile_budget,source,unit,state,table,ref start,value,projected,target*8+i,selected,ref mut writes,i,at)?;
            if(selected){actual=loan;}
        let bool writer=signatures::mutable_aggregate(table,target*8+i);
        let usize id=if(writer){value.value}else{capture_call_argument(compile_budget,unit,state,value,exact,at)?};
        if(writer){arguments[i]=240+id;extended=true;}
        else if(exact==65){arguments[i]=224+id;captures[i]=17+id;extended=true;}
        else if(unit.catalog.nodes[exact].kind==1){arguments[i]=id;}
        else{arguments[i]=208+id;captures[i]=id;extended=true;}
        discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        i+=1;
    }
    let usize close=lexer::punctuation(source,s,41)?;
    let Result<context::Value,errors::Error> result=if(staged){
        source_calls::finish_with_budget(unit,state,table,plan,target,ref arguments,ref captures,i,extended,at,compile_budget.deadline,ref mut compile_budget.fuel)
    }else{source_calls::finish_raw(unit,state,table,plan,target,ref arguments,ref captures,i,extended,at)};
    compile_budget.working=parent;
    let context::Value returned=result?;discard publish_fields(compile_budget,source,unit,state,table,ref writes,at)?;
    return returned_argument(compile_budget,source,unit,state,table,plan,target,actual,returned,at);
}

// Look only across the current primary/unary operand. A postfix receiver cannot
// inherit its final bool/payload context; nested arguments own their contexts.
// The real parser still validates/evaluates every token exactly once.
fn Result<context::Value,errors::Error> atom_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let bool postfix=context::postfix_receiver(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> receiver_entry=vec::empty<bindings::Snapshot>();
    let usize parent=compile_budget.working;
    let bool saved=save_postfix_receiver(compile_budget,source,s,state,paths,ref mut receiver_entry,parent)?;
    let usize context=if(postfix || saved){64}else{exact};
    let context::Value value=primary(compile_budget,source,s,unit,state,table,plan,paths,flow,context,depth,staged)?;
    let Result<context::Value,errors::Error> result=raw_postfix_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,value,depth,staged,ref receiver_entry);
    compile_budget.working=parent;
    return result;
}
// A subscript or method with arguments after a control block may need the
// receiver's entry bindings for syntax and type checking.
pub fn Result<bool,errors::Error> postfix_arguments_after_control(ref u8[] source,ref lexer::State start,
    usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(start);
    var usize nesting=0;var bool control=false;var bool started=false;
    while(look.kind!=0){
        let u8 kind=look.kind;
        if(nesting==0){
            if(kind==93 || kind==125 || kind==41 || kind==59 || kind==44 ||
                (started && context::precedence(kind)!=0) || word(source,ref look,b"as")){return .ok(false);}
            if(kind==46){
                if(!lexer::next_advisory(source,ref mut look,deadline,fuel)? || look.kind==46){return .ok(false);}
                if(control && buffers::has_arguments(buffers::method(source,ref look))){return .ok(true);}
                started=true;
                continue;
            }
            if(kind==91 && control){return .ok(true);}
        }
        if(kind==123 || kind==40 || kind==91){nesting+=1;control=control || kind==123;}
        else if(kind==125 || kind==41 || kind==93){nesting-=1;}
        started=true;
        if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
    }
    return .ok(false);
}
fn Result<bool,errors::Error> save_postfix_receiver(ref mut branches::Meter compile_budget,ref u8[] source,ref lexer::State s,ref bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut vec::Vec<bindings::Snapshot> saved,usize parent){
    let bool needed=postfix_arguments_after_control(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(needed){
        let usize available=branches::working_after_snapshots(paths,parent);
        discard branches::save_with_budget(saved,state,s.begin,compile_budget.deadline,available,compile_budget)?;
        compile_budget.working=branches::working_after_snapshots(saved,parent);
    }
    return .ok(needed);
}
// A terminal operand contains a control block. Save its entry only when
// an explicit operand follows the index or lower endpoint.
pub fn Result<bool,errors::Error> operand_after_control(ref u8[] source,ref lexer::State start,bool comma_suffix,
    usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(start);
    var usize nesting=0;var bool control=false;
    while(look.kind!=0){
        let u8 kind=look.kind;
        if(nesting==0){
            if(kind==44){return .ok(comma_suffix && control);}
            if(kind==93 || kind==125 || kind==41 || kind==59){return .ok(false);}
            if(!comma_suffix && kind==46){
                if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
                if(look.kind==46){
                    if(!control || !lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
                    return .ok(look.kind!=93);
                }
                continue;
            }
        }
        if(kind==123 || kind==40 || kind==91){nesting+=1;control=control || kind==123;}
        else if(kind==125 || kind==41 || kind==93){nesting-=1;}
        if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
    }
    return .ok(false);
}
fn Result<usize,errors::Error> save_operand_entry(ref mut branches::Meter compile_budget,
    ref u8[] source,ref lexer::State s,ref bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut vec::Vec<bindings::Snapshot> entry,
    bool comma_suffix,usize parent){
    // The real lowerer reports lexical errors in normal evaluation order.
    if(operand_after_control(source,s,comma_suffix,compile_budget.deadline,ref mut compile_budget.fuel)?){
        let usize available=branches::working_after_snapshots(paths,parent);
        discard branches::save_with_budget(entry,state,s.begin,compile_budget.deadline,available,compile_budget)?;
    }
    // Popping a snapshot leaves its backing live for later operands.
    compile_budget.working=branches::working_after_snapshots(entry,parent);
    return .ok(0);
}
// A right operand consumes operators above its own precedence. Save the
// lexical entry only if a control block can precede a remaining operator.
pub fn Result<bool,errors::Error> binary_after_control(ref u8[] source,ref lexer::State start,u8 minimum,u8 maximum,
    usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(start);
    var usize nesting=0;var bool control=false;var bool started=false;
    while(look.kind!=0){
        let u8 kind=look.kind;
        if(nesting==0){
            if(kind==93 || kind==125 || kind==41 || kind==59 || kind==44){return .ok(false);}
            if(kind==46){
                if(!lexer::next_advisory(source,ref mut look,deadline,fuel)? || look.kind==46){return .ok(false);}
                started=true;
                continue;
            }
            let u8 priority=context::precedence(kind);
            if(started && priority!=0 && priority<=maximum){return .ok(control && priority>=minimum);}
            if(priority!=0 || (!started && (kind==33 || kind==126))){
                started=false;
                if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
                continue;
            }
        }
        if(kind==123 || kind==40 || kind==91){nesting+=1;control=control || kind==123;}
        else if(kind==125 || kind==41 || kind==93){nesting-=1;}
        started=true;
        if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
    }
    return .ok(false);
}
fn Result<usize,errors::Error> save_binary_entry(ref mut branches::Meter compile_budget,ref u8[] source,ref lexer::State s,ref bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut vec::Vec<bindings::Snapshot> saved,u8 minimum,u8 maximum,usize parent){
    let bool needed=binary_after_control(source,s,minimum,maximum,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(needed){
        let usize available=branches::working_after_snapshots(paths,parent);
        discard branches::save_with_budget(saved,state,s.begin,compile_budget.deadline,available,compile_budget)?;
        compile_budget.working=branches::working_after_snapshots(saved,parent);
    }
    return .ok(0);
}

// The reviewed Windows x64 layouts are 15,008 and 7,432 bytes.
fn usize diagnostic_copy_bytes(){return 8*(15008+7432);}

// Both vectors are invocation-local scratch. Every caller drops them on
// error and only borrows the copies once the full fork has succeeded.
pub fn Result<usize,errors::Error> fork_dead_operand_with_budget(ref mut vec::Vec<values::Program> code,
    ref mut vec::Vec<looping::State> loops,ref values::Program unit,ref looping::State flow,
    usize at,usize deadline,usize working,ref mut branches::Meter meter){
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    if(vec::capacity<values::Program>(code)!=0 || vec::capacity<looping::State>(loops)!=0){
        return .err(errors::make(5,at));
    }
    if(!branches::admit_working(working,diagnostic_copy_bytes(),ref mut meter.low)){
        return .err(errors::absent(errors::memory_limit_kind(),0));
    }
    if(!vec::reserve<values::Program>(code,1).is_ok || !vec::push<values::Program>(code,*unit).is_ok){
        return .err(errors::make(15,at));
    }
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    if(!vec::reserve<looping::State>(loops,1).is_ok || !vec::push<looping::State>(loops,*flow).is_ok){
        return .err(errors::make(15,at));
    }
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(0);
}
// The caller restores its original allowance on continuation. A failed
// diagnostic discards the entire compile candidate.
fn Result<vec::Vec<bindings::Snapshot>,errors::Error> fork_diagnostic_paths(ref mut branches::Meter compile_budget,
    ref mut vec::Vec<values::Program> code,ref mut vec::Vec<looping::State> loops,ref values::Program unit,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> paths,usize at,usize working){
    let usize deadline=compile_budget.deadline;
    discard fork_dead_operand_with_budget(code,loops,unit,flow,at,deadline,
        branches::working_after_snapshots(paths,working),compile_budget)?;
    let usize after_copies=working-diagnostic_copy_bytes();
    let vec::Vec<bindings::Snapshot> forked=branches::fork_with_budget(
        paths,at,deadline,after_copies,compile_budget)?;
    // Growth of the forked pool is charged by its own operations.
    compile_budget.working=branches::working_after_snapshots(paths,after_copies);
    return .ok(forked);
}
fn bool comparison(u8 op){return op==128 || op==129 || op==60 || op==62 || op==130 || op==131;}
fn bool logical(u8 op){return op==132 || op==133;}
fn Result<usize,errors::Error> check_binary_type(ref values::Program unit,usize type,u8 op,usize at){
    if(type==64){return .ok(type);}
    let u8 tag=unit.catalog.nodes[type].first;
    if(logical(op)){
        if(tag!=2){return .err(wrong(at));}
    }else if(op!=128 && op!=129 && !types::integer(tag)){return .err(wrong(at));}
    return .ok(type);
}
fn Result<usize,errors::Error> binary_result_type(ref mut branches::Meter compile_budget,ref mut values::Program unit,usize type,u8 op,usize at){
    discard check_binary_type(unit,type,op,at)?;
    if(logical(op) || comparison(op)){return context::intern_with_budget(unit,1,2,0,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    return .ok(type);
}

// Check the remainder with ordinary precedence, using a type ID for the
// missing value. The original terminal edge and all its effects remain intact.
fn Result<usize,errors::Error> check_dead_binary_suffix(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,usize exact,usize left_type,u8 predecessor,u8 minimum,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    let usize start=s.begin;
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,start,parent_working)?;
    let usize fork_working=compile_budget.working;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(start,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,start,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    var usize type=if(predecessor==0){left_type}else{binary_result_type(compile_budget,candidate,left_type,predecessor,start)?};
    while(context::precedence(s.kind)>=minimum && context::precedence(s.kind)!=0){
        let u8 op=s.kind;let u8 priority=context::precedence(op);let usize at=s.begin;
        var usize expected=type;
        if(logical(op)){
            discard binary_result_type(compile_budget,candidate,type,op,at)?;
            expected=context::intern_with_budget(candidate,1,2,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }else if(type==64 && !comparison(op) && exact<candidate.catalog.count &&
            candidate.catalog.nodes[exact].kind==1 && types::integer(candidate.catalog.nodes[exact].first)){expected=exact;}
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        discard save_binary_entry(compile_budget,source,s,ref candidate_state,ref fork_paths,ref mut entry,minimum,priority,fork_working)?;
        let context::Value right=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,ref mut fork_paths,candidate_flow,
            expected,priority+1,depth+1,staged)?;
        if(!right.bottom){
            discard context::as_scalar_with_budget(candidate,ref mut candidate_state,right,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
            expected=right.exact;
        }else if(context::precedence(s.kind)>=minimum && context::precedence(s.kind)!=0){
            discard branches::select_with_budget(candidate,ref mut candidate_state,ref entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }
        type=binary_result_type(compile_budget,candidate,expected,op,at)?;
        discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    compile_budget.working=parent_working;
    return .ok(type);
}

fn Result<usize,errors::Error> check_dead_call_arguments(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,usize target,usize first,usize at,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    discard lexer::punctuation_with_budget(source,s,44,deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let usize fork_working=compile_budget.working;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var FieldWrites writes=no_writes();var usize row=first;
    let usize arity=table.arities[target];
    while(row<arity){
        let usize exact=plan.parameters[target*8+row]-1;
        if(table.param_slices[target*8+row]){
            discard lexer::word_with_budget(source,s,b"ref",deadline,ref mut compile_budget.fuel)?;
            discard borrow_prefix(source,s,signatures::mutable_aggregate(table,target*8+row),deadline,ref mut compile_budget.fuel)?;
        }
        if(row+1<arity){discard save_operand_entry(compile_budget,source,s,ref candidate_state,ref fork_paths,ref mut entry,true,fork_working)?;}
        let lexer::State start=lexer::snapshot(s);
        let context::Value value=if(scalar_argument(table,target*8+row)){element_argument(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,ref mut fork_paths,candidate_flow,exact,depth,staged,signatures::mutable_aggregate(table,target*8+row),ref mut writes,row)?}else{expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
            ref mut fork_paths,candidate_flow,exact,1,depth,staged)?};
        row+=1;
        if(!value.bottom){
            let usize projected=projected_argument(compile_budget,source,ref candidate_state,ref start,s,signatures::shared_aggregate(table,target*8+row-1) || signatures::mutable_aggregate(table,target*8+row-1))?;
            discard check_shared_argument(compile_budget,table,target*8+row-1,ref candidate_state,value,projected,at)?;
            if(!signatures::mutable_aggregate(table,target*8+row-1)){discard capture_call_argument(compile_budget,candidate,ref mut candidate_state,value,exact,at)?;}
        }
        if(row<arity){
            discard lexer::punctuation_with_budget(source,s,44,deadline,ref mut compile_budget.fuel)?;
            if(value.bottom){discard branches::select_with_budget(candidate,ref mut candidate_state,ref entry,0,s.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        }
        discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    let Result<usize,errors::Error> result=lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel);
    compile_budget.working=parent_working;
    return result;
}

fn Result<usize,errors::Error> check_dead_buffer_arguments(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,u8 op,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(op==104){
        discard buffers::prefix_with_budget(source,s,false,deadline,ref mut compile_budget.fuel)?;
        let context::Value argument=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
            ref mut fork_paths,candidate_flow,64,1,depth,staged)?;
        if(!argument.bottom){
            if(view_source::reference(argument)){discard view_source::capture_with_budget(candidate,ref mut candidate_state,argument,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else{discard buffers::begin_with_budget(candidate,ref mut candidate_state,argument,false,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        }
        compile_budget.working=parent_working;
        return .ok(0);
    }
    let usize scalar=context::intern_with_budget(candidate,1,if(op==102){10}else{12},0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let context::Value first=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
        ref mut fork_paths,candidate_flow,scalar,1,depth,staged)?;
    if(!first.bottom){discard context::as_scalar_with_budget(candidate,ref mut candidate_state,first,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    if(op==101){
        discard lexer::punctuation_with_budget(source,s,44,deadline,ref mut compile_budget.fuel)?;
        if(first.bottom){discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,s.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        let usize byte=context::intern_with_budget(candidate,1,10,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        let context::Value last=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
            ref mut fork_paths,candidate_flow,byte,1,depth,staged)?;
        if(!last.bottom){discard context::as_scalar_with_budget(candidate,ref mut candidate_state,last,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    }
    compile_budget.working=parent_working;
    return .ok(0);
}

fn Result<usize,errors::Error> check_dead_scalar_suffix(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,usize depth,bool staged,u8 tag,bool subscript){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize type=context::intern_with_budget(candidate,1,tag,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(!subscript || !view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){
        let context::Value bound=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
            ref mut fork_paths,candidate_flow,type,1,depth,staged)?;
        if(!bound.bottom){discard context::as_scalar_with_budget(candidate,ref mut candidate_state,bound,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        else if(subscript && view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){
            discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }
    }
    if(subscript && view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){
        discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
        if(s.kind!=93){
            let context::Value upper=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
                ref mut fork_paths,candidate_flow,type,1,depth,staged)?;
            if(!upper.bottom){discard context::as_scalar_with_budget(candidate,ref mut candidate_state,upper,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        }
    }
    compile_budget.working=parent_working;
    return .ok(0);
}
fn Result<context::Value,errors::Error> view_index_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    context::Value input,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;let usize receiver=view_source::capture_with_budget(unit,state,input,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize open=lexer::punctuation_with_budget(source,s,91,deadline,ref mut compile_budget.fuel)?;
    let usize type=context::intern_with_budget(unit,1,12,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var usize lo=0;
    if(view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){lo=ir::integer(ref mut unit.body,0,12,at)?;}
    else{
        let usize parent=compile_budget.working;
        var vec::Vec<bindings::Snapshot> saved=vec::empty<bindings::Snapshot>();
        discard save_operand_entry(compile_budget,source,s,state,paths,ref mut saved,false,parent)?;
        let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,type,1,depth+1,staged)?;
        if(value.bottom){
            if(s.kind==46){
                discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
                discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
                if(s.kind!=93){discard check_dead_scalar_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref saved,depth+1,staged,12,false)?;}
            }
            discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
            compile_budget.working=parent;
            return .ok(context::bottom());
        }
        lo=context::as_scalar_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        compile_budget.working=parent;
    }
    let bool range=view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?;var usize hi=0;
    if(range){let usize dot=lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;let usize second=lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
        if(s.kind==93){hi=view_bindings::scalar_with_budget(unit,ref state.views,110,receiver,0,at,deadline,ref mut compile_budget.fuel)?;}
        else{let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,type,1,depth+1,staged)?;
            if(value.bottom){let usize close=lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;return .ok(context::bottom());}
            hi=context::as_scalar_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }
    }
    let usize close=lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
    return view_source::indexed_raw(unit,state,receiver,lo,hi,range,at,deadline,ref mut compile_budget.fuel);
}
fn Result<record_names::Location,errors::Error> locate_record(ref mut branches::Meter compile_budget,
    ref u8[] source,ref scopes::Table scope,usize begin,usize end,usize selected){
    if(scope.modules!=0){
        let structs::Location found=structs::locate_scoped(source,scope,begin,end,selected)?;
        return .ok(record_names::Location{.record=found.record,.body=found.body});
    }
    var record_names::State w=record_names::begin(begin,end,selected);var budget::State meter=budget::empty();
    while(!w.done){discard reset_lowering(compile_budget,ref mut meter,begin)?;
        discard record_names::advance(source,ref mut w,ref mut meter)?;}
    return record_names::prepared(ref w);
}
fn Result<usize,errors::Error> record_field(ref mut branches::Meter compile_budget,ref u8[] source,
    ref scopes::Table scope,ref lexer::State name,usize body,usize count){
    var lexer::State field=scopes::state(source,scope,body)?;
    let usize deadline=compile_budget.deadline;
    discard lexer::next_with_budget(source,ref mut field,deadline,ref mut compile_budget.fuel)?;
    var usize i=0;while(i<count){
        discard lexer::next_with_budget(source,ref mut field,deadline,ref mut compile_budget.fuel)?;
        if(name.kind==2 && lexer::equal(source[name.begin..name.end],source[field.begin..field.end])){return .ok(i);}
        discard lexer::next_with_budget(source,ref mut field,deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,ref mut field,59,deadline,ref mut compile_budget.fuel)?;
        i+=1;
    }return .err(wrong(name.begin));
}
fn Result<usize,errors::Error> field_type(ref mut branches::Meter compile_budget,ref mut values::Program unit,usize row,usize at){
    let u8 kind=if(unit.catalog.records.kinds[row]==0){1}else{3};
    let u8 first=unit.catalog.records.types[row];
    return context::intern_with_budget(unit,kind,first,0,at,compile_budget.deadline,ref mut compile_budget.fuel);
}
fn Result<context::Value,errors::Error> record_literal(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize begin,usize end,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    let record_names::Location loc=locate_record(compile_budget,source,ref table.context,begin,end,32)?;
    if(loc.record>=unit.catalog.records.count){return .err(wrong(begin));}
    let usize exact=context::intern_with_budget(unit,3,context::byte(loc.record),0,begin,deadline,ref mut compile_budget.fuel)?;
    let usize rec=ops::record_op(unit,state,133,exact,0,0,0,begin,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let usize count=unit.catalog.records.fields[loc.record] as usize;var usize seen=0;var usize assigned=0;
    while(s.kind!=125){
        discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
        let usize at=s.begin;let usize field=record_field(compile_budget,source,ref table.context,s,loc.body,count)?;
        let usize mask=1;let usize bit=mask<<field;
        if((seen&bit)!=0){return .err(wrong(at));}seen|=bit;
        let usize child_type=field_type(compile_budget,unit,loc.record*16+field,at)?;
        var lexer::State look=lexer::snapshot(s);
        discard lexer::next_with_budget(source,ref mut look,deadline,ref mut compile_budget.fuel)?;
        if(look.kind==61){*s=look;discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;}
        let context::Value v=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,child_type,1,depth+1,staged)?;
        if(v.exact!=child_type){return .err(wrong(at));}
        let usize child=context::as_value_with_budget(unit,state,v,at,deadline,ref mut compile_budget.fuel)?;
        discard ops::record_op(unit,state,134,exact,rec,child,context::byte(field),at,deadline,ref mut compile_budget.fuel)?;
        discard bindings::drop_with_budget(unit,state,child,at,deadline,ref mut compile_budget.fuel)?;
        assigned+=1;
        if(s.kind!=44){break;}discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    }
    if(assigned!=count){return .err(wrong(begin));}
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    return .ok(context::owned(exact,rec));
}
// Record selections carry a layout offset, but each alternative emits ordinary
// statically typed record operations. The offset is never used as a VM address.
fn Result<usize,errors::Error> selection_layout(ref mut branches::Meter meter,ref record_layout::Catalog catalog,
    ref mut record_layout_work::State work,usize at){
    switch(record_layout_work::begin(work,4096)){
        case .ok(_):{}case .err(_):{return .err(wrong(at));}
    };
    let usize deadline=meter.deadline;
    var budget::State allowance=budget::empty();
    while(!work.done){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        discard budget::charge(ref mut meter.fuel,record_layout_work::description_fuel_bound(work),at)?;
        discard budget::reset(ref mut allowance,at)?;
        switch(record_layout_work::advance(work,catalog,ref mut allowance)){
            case .ok(_):{}case .err(_):{return .err(wrong(at));}
        };
    }
    return .ok(0);
}

struct RecordPath { usize[16] rows; usize length; }
fn Result<usize,errors::Error> projection_scratch(ref mut branches::Meter meter,
    ref mut values::Program unit,ref mut bindings::State state,usize exact,usize at){
    let usize deadline=meter.deadline;
    let usize occupied=state.live|state.maybe|state.loop_roots|state.reads|state.writes;
    let usize one=1;
    var usize slot=0;
    while(slot<state.next){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        if((occupied&(one<<slot))==0 && values::slot(unit,slot,state.names.function) &&
            values::type_id(unit,slot)==exact){return .ok(slot);}
        slot+=1;
    }
    return bindings::allocate_with_budget(unit,state,exact,at,meter.deadline,ref mut meter.fuel);
}

fn Result<usize,errors::Error> emit_selected_field(ref mut branches::Meter meter,
    ref mut values::Program unit,ref mut bindings::State state,ref RecordPath path,
    usize root,usize child,bool writing,usize at){
    var usize[16] parents=[0;16];parents[0]=root;
    var usize level=0;
    while(level+1<path.length){
        let usize row=path.rows[level];
        let usize exact=field_type(meter,unit,row,at)?;
        let usize scratch=projection_scratch(meter,unit,state,exact,at)?;
        discard ir::raw(ref mut unit.body,135,scratch,parents[level],row%16,at)?;
        discard bindings::initialize_with_budget(unit,state,scratch,at,meter.deadline,ref mut meter.fuel)?;
        level+=1;parents[level]=scratch;
    }
    let usize field=path.rows[level]%16;
    if(writing){discard ir::raw(ref mut unit.body,134,parents[level],child,field,at)?;}
    else{discard ir::raw(ref mut unit.body,135,child,parents[level],field,at)?;}
    while(level!=0){
        let usize scratch=parents[level];level-=1;
        if(writing){discard ir::raw(ref mut unit.body,134,parents[level],scratch,path.rows[level]%16,at)?;}
        discard bindings::drop_with_budget(unit,state,scratch,at,meter.deadline,ref mut meter.fuel)?;
    }
    return .ok(child);
}

struct RecordSelection {
    RecordPath path; usize[16] bases; usize[16] fields; usize[16] records;
    usize[64] jumps; usize arms;
}
fn Result<usize,errors::Error> selected_record_field(ref mut branches::Meter meter,
    ref mut values::Program unit,ref mut bindings::State state,usize record,usize child,
    usize selector,bool writing,usize at){
    let usize deadline=meter.deadline;
    let properties::Node root=context::catalog_node(unit,values::type_id(unit,record));
    if(root.kind!=3){return .err(wrong(at));}
    let properties::Node target=context::catalog_node(unit,values::type_id(unit,child));
    var record_layout_work::State layout=record_layout_work::empty();
    discard selection_layout(meter,ref unit.catalog.records,ref mut layout,at)?;
    let ref record_layout::Plan offsets=ref layout.plan;
    var RecordSelection walk=RecordSelection{.path=RecordPath{.rows=[0;16],.length=1},
        .bases=[0;16],.fields=[0;16],.records=[0;16],.jumps=[0;64],.arms=0};
    walk.records[0]=root.first as usize;
    while(walk.path.length!=0){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        let usize level=walk.path.length-1;
        let usize nominal=walk.records[level];
        let usize field=walk.fields[level];
        if(field==unit.catalog.records.fields[nominal] as usize){walk.path.length-=1;continue;}
        walk.fields[level]+=1;
        let usize row=nominal*16+field;
        walk.path.rows[level]=row;
        let usize offset=walk.bases[level]+offsets.offsets[row];
        let bool nested=unit.catalog.records.kinds[row]==1;
        let u8 kind=if(nested){3}else{1};
        let u8 field_type=unit.catalog.records.types[row];
        if(kind==target.kind && field_type==target.first){
            if(walk.arms==64){return .err(errors::make(4,at));}
            let i64 immediate=switch(num::i64_from_usize(offset)){case .ok(v):{v}case .err(_):{return .err(wrong(at));}};
            let usize expected=ir::integer(ref mut unit.body,immediate,12,at)?;
            let usize equal=ir::emit(ref mut unit.body,11,selector,expected,at)?;
            let usize skip=ir::raw(ref mut unit.body,20,0,equal,0,at)?;
            discard emit_selected_field(meter,unit,state,ref walk.path,record,child,writing,at)?;
            let usize arm=walk.arms;
            walk.jumps[arm]=ir::raw(ref mut unit.body,19,0,0,0,at)?;walk.arms+=1;
            let usize next=position(unit);discard ir::patch(ref mut unit.body,skip,next,at)?;
        }else if(nested){
            if(walk.path.length==16){return .err(errors::make(4,at));}
            let usize next=walk.path.length;walk.path.length+=1;
            walk.bases[next]=offset;walk.records[next]=field_type as usize;walk.fields[next]=0;
        }
    }
    if(walk.arms==0){return .err(wrong(at));}
    discard ir::raw(ref mut unit.body,25,0,0,0,at)?;
    let usize join=position(unit);
    var usize arm=0;
    while(arm<walk.arms){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        discard ir::patch(ref mut unit.body,walk.jumps[arm],join,at)?;arm+=1;
    }
    if(!writing){discard bindings::initialize_with_budget(unit,state,child,at,meter.deadline,ref mut meter.fuel)?;}
    return .ok(child);
}

fn Result<usize,errors::Error> field_selector(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref signatures::Table table,branches::Projection place,usize exact,usize at){
    if(place.field==signatures::field_selection()){return .ok(place.index);}
    if(place.field==0){return .err(wrong(at));}
    var record_layout_work::State layout=record_layout_work::empty();
    discard selection_layout(meter,ref unit.catalog.records,ref mut layout,at)?;
    let ref record_layout::Plan offsets=ref layout.plan;
    var usize current=values::type_id(unit,place.parent);
    var usize offset=0;
    var lexer::State cursor=scopes::state(source,ref table.context,place.field-1)?;
    discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    while(cursor.kind==46){
        let properties::Node record=context::catalog_node(unit,current);
        if(record.kind!=3){return .err(wrong(at));}
        let usize nominal=record.first as usize;
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
        let record_names::Location loc=locate_record(meter,source,ref table.context,cursor.begin,cursor.end,nominal)?;
        let usize field=record_field(meter,source,ref table.context,ref cursor,loc.body,unit.catalog.records.fields[nominal] as usize)?;
        let usize row=nominal*16+field;
        offset+=offsets.offsets[row];current=field_type(meter,unit,row,at)?;
        discard lexer::next_with_budget(source,ref mut cursor,meter.deadline,ref mut meter.fuel)?;
    }
    if(current!=exact){return .err(wrong(at));}
    let i64 immediate=switch(num::i64_from_usize(offset)){case .ok(v):{v}case .err(_):{return .err(wrong(at));}};
    return ir::integer(ref mut unit.body,immediate,12,at);
}

fn Result<context::Value,errors::Error> record_projection_place(ref mut branches::Meter compile_budget,ref u8[] source,
    ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    context::Value input,bool keep_record){
    let usize deadline=compile_budget.deadline;let usize at=s.begin;
    let properties::Node record=context::catalog_node(unit,input.exact);
    if(record.kind!=3){return .err(wrong(at));}
    let usize nominal=record.first as usize;
    discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
    let record_names::Location loc=locate_record(compile_budget,source,ref table.context,s.begin,s.end,nominal)?;
    let usize count=unit.catalog.records.fields[nominal] as usize;
    let usize field=record_field(compile_budget,source,ref table.context,s,loc.body,count)?;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    let usize exact=field_type(compile_budget,unit,nominal*16+field,at)?;
    let usize rec=if(keep_record){input.value}else{context::as_value_with_budget(unit,state,input,at,deadline,ref mut compile_budget.fuel)?};
    let usize dst=if(s.kind==46 && context::catalog_node(unit,exact).kind==3){
        let usize scratch=projection_scratch(compile_budget,unit,state,exact,at)?;
        discard ir::raw(ref mut unit.body,135,scratch,rec,field,at)?;
        discard bindings::initialize_with_budget(unit,state,scratch,at,deadline,ref mut compile_budget.fuel)?;
        scratch
    }else{ops::record_op(unit,state,135,exact,rec,0,context::byte(field),at,deadline,ref mut compile_budget.fuel)?};
    if(!keep_record){discard bindings::drop_with_budget(unit,state,rec,at,deadline,ref mut compile_budget.fuel)?;}
    return .ok(context::owned(exact,dst));
}
fn Result<context::Value,errors::Error> record_projection(ref mut branches::Meter meter,ref u8[] source,
    ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,context::Value input){
    let usize at=s.begin;
    let context::Value field=record_projection_place(meter,source,s,unit,state,table,input,false)?;
    if(context::catalog_node(unit,field.exact).kind==1){
        let usize reg=ops::scalar_read_with_budget(unit,state,field.value,true,at,meter.deadline,ref mut meter.fuel)?;
        return .ok(context::scalar(field.exact,reg));
    }
    return .ok(field);
}
fn Result<context::Value,errors::Error> array_literal(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let usize at=s.begin;let usize deadline=compile_budget.deadline;
    if(exact>=context::catalog_count(unit)){return .err(wrong(at));}
    let properties::Node n=context::catalog_node(unit,exact);
    if(n.kind!=2){return .err(wrong(at));}
    let usize scalar=context::intern_with_budget(unit,1,n.first,0,at,deadline,ref mut compile_budget.fuel)?;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    var usize count=0;var usize array=16;
    while(count<n.extent){
        let context::Value item=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,scalar,1,depth+1,staged)?;
        if(item.exact!=scalar){return .err(wrong(at));}
        let usize reg=context::as_scalar_with_budget(unit,state,item,at,deadline,ref mut compile_budget.fuel)?;
        if(count==0){array=ops::array_fill(unit,state,exact,reg,at,deadline,ref mut compile_budget.fuel)?;}
        else{
            let usize index=ir::integer(ref mut unit.body,cells::pack(count,at)?,12,at)?;
            discard ops::array_store(unit,state,array,index,reg,at,deadline,ref mut compile_budget.fuel)?;
        }
        count+=1;
        if(count==1 && s.kind==59){
            discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            if(s.kind!=1 || s.value!=cells::pack(n.extent,at)?){return .err(wrong(at));}
            discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            count=n.extent;break;
        }
        if(s.kind!=44){break;}
        if(count==n.extent){return .err(wrong(at));}
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    }
    if(count!=n.extent){return .err(wrong(at));}
    discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
    return .ok(context::owned(exact,array));
}
fn Result<usize,errors::Error> leaf_type(ref mut branches::Meter meter,ref mut values::Program unit,u8 tag,usize at){
    if(meter.raw_comparison){return context::intern_raw(unit,1,tag,0,at,meter.deadline,ref mut meter.fuel);}
    return context::intern_with_budget(unit,1,tag,0,at,meter.deadline,ref mut meter.fuel);
}
fn Result<context::Value,errors::Error> primary_leaf_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    discard check_depth(compile_budget,depth,s.begin)?;let usize at=s.begin;
    if(word(source,s,b"ref")){
        let usize prefix=lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;if(word(source,s,b"mut")){return .err(wrong(at));}
        let context::Value input=atom(compile_budget,source,s,unit,state,table,plan,paths,flow,65,depth+1,staged)?;
        return context::expected(if(input.bottom){context::bottom()}else{input},exact,at);
    }
    if(s.kind==91){return array_literal(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);}
    if(word(source,s,b"if")){return if_value(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);}
    if(word(source,s,b"switch")){return switch_value(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);}
    if(s.kind==46){return constructor(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);}
    if(s.kind==40){let usize open=lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,1,depth+1,staged)?;
        let usize close=lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;return .ok(value);
    }
    if(s.kind==45 || s.kind==33 || s.kind==126){let u8 op=s.kind;let usize next=lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        if(op==45 && s.kind==1){
            let u8 tag=if(exact<context::catalog_count(unit) && context::catalog_node(unit,exact).kind==1){context::catalog_node(unit,exact).first}else{1};
            if(!types::signed(tag)){return .err(wrong(at));}
            if(s.min_magnitude || s.value==2147483648){
                if(s.min_magnitude && tag!=9){return .err(wrong(at));}
                let i64 number=if(s.min_magnitude){-9223372036854775808}else{-2147483648};
                let usize reg=ir::integer(ref mut unit.body,number,tag,at)?;
                let usize type=leaf_type(compile_budget,unit,tag,at)?;let usize advanced=lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
                return .ok(context::scalar(type,reg));
            }
        }
        let context::Value value=atom(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth+1,staged)?;
        if(value.bottom){return .ok(context::bottom());}
        let usize reg=context::as_scalar_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        if((op==33 && register_type(unit,reg)!=2) || (op==45 && !types::signed(register_type(unit,reg))) || (op==126 && !types::integer(register_type(unit,reg)))){return .err(wrong(at));}
        let usize result=ir::emit(ref mut unit.body,if(op==45){7}else if(op==33){10}else{27},reg,0,at)?;
        return .ok(context::scalar(value.exact,result));
    }
    if(s.kind==1 || word(source,s,b"true") || word(source,s,b"false")){
        let bool boolean=s.kind!=1;
        let u8 tag=if(boolean){2}else if(exact<context::catalog_count(unit) && context::catalog_node(unit,exact).kind==1 && types::integer(context::catalog_node(unit,exact).first)){context::catalog_node(unit,exact).first}else{1};
        let usize type=leaf_type(compile_budget,unit,tag,at)?;
        if(!boolean && (s.min_magnitude || (!types::unsigned(tag) && s.value<0))){return .err(wrong(at));}
        let usize reg=if(boolean){ir::boolean(ref mut unit.body,word(source,s,b"true"),at)?}else{ir::integer(ref mut unit.body,s.value,tag,at)?};
        let usize next=lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;return .ok(context::scalar(type,reg));
    }
    if(s.kind!=2 && s.kind!=5){return .err(errors::make(2,at));}
    var lexer::State look=lexer::snapshot(s);let usize peek=lexer::next_with_budget(source,ref mut look,deadline,ref mut compile_budget.fuel)?;
    if((word(source,s,b"bytes") || word(source,s,b"brownie")) && look.kind==58){return buffer_call(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);}
    let usize begin=s.begin;let usize end=s.end;*s=look;
    if(s.kind==123){return record_literal(compile_budget,source,s,unit,state,table,plan,paths,flow,begin,end,depth,staged);}
    if(s.kind==40){let usize target=name_work::target_metered(source,table,begin,end,deadline,ref mut compile_budget.fuel)?;
        return call(compile_budget,source,s,unit,state,table,plan,paths,flow,target,at,depth,staged);
    }
    let usize index=name_work::local_metered(source,ref state.names,begin,end,deadline,ref mut compile_budget.fuel)?;
    let usize one=1;
    if(index==64){return .err(wrong(at));}
    let usize root=allow_access(compile_budget.aggregate_results,deadline,state,index,false,at,ref mut compile_budget.fuel)?;
    if((compile_budget.exclusive_arguments&(one<<root))!=0){return .err(wrong(at));}
    if(root!=index){
        let usize owner=loan_owner(state,index);
        let usize slot=(state.bindings[owner] as usize)-1;
        return .ok(context::Value{.exact=values::type_id(unit,slot),.value=slot,.typed=true,.nothing=false,.bottom=false,
            .binding=owner,.access=index+1+if(state.names.registers[index]>=320){128}else{0}});
    }
    if(state.views.names[index]!=0){return view_source::named(state,index,at);}
    if(state.bindings[index]!=0){let usize from=(state.bindings[index] as usize)-1;
        return .ok(context::Value{.exact=values::type_id(unit,from),.value=from,.typed=true,.nothing=false,.bottom=false,.binding=index,.access=0});
    }
    let usize binding=state.names.registers[index];
    let usize reg=if(state.names.mutable[index]){ir::emit(ref mut unit.body,17,binding,0,at)?}else{binding};
    let u8 tag=register_type(unit,reg);let usize type=leaf_type(compile_budget,unit,tag,at)?;return .ok(context::scalar(type,reg));
}
fn Result<context::Value,errors::Error> local_borrow(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,bool writing,bool staged){
    let usize at=s.begin;
    discard lexer::next_with_budget(source,s,meter.deadline,ref mut meter.fuel)?;
    discard borrow_prefix(source,s,writing,meter.deadline,ref mut meter.fuel)?;
    meter.aggregate_results=true;
    let lexer::State start=lexer::snapshot(s);
    var FieldWrites writes=no_writes();
    var context::Value value=if(context::catalog_node(unit,exact).kind==1){
        element_argument(meter,source,s,unit,state,table,plan,paths,flow,exact,1,staged,writing,ref mut writes,0)?
    }else{expression(meter,source,s,unit,state,table,plan,paths,flow,exact,1,0,staged)?};
    if(value.bottom){return .ok(value);}
    let usize projected=projected_argument(meter,source,state,ref start,s,true)?;
    let usize name=if(projected<64){projected}else{access_name(value)};
    if(name>=state.names.count || (writing && !state.names.mutable[name])){return .err(wrong(at));}
    discard allow_access(true,meter.deadline,state,name,writing,at,ref mut meter.fuel)?;
    let usize root=loan_root(state,name);
    let usize one=1;let usize bit=one<<root;
    if((meter.exclusive_arguments&bit)!=0 || (writing && (meter.shared_arguments&bit)!=0)){return .err(wrong(at));}
    if(value.binding==64 && !value.typed){
        let usize boxed=ops::scalar_value_with_budget(unit,state,value.value,exact,at,meter.deadline,ref mut meter.fuel)?;
        meter.projections[boxed]=branches::no_projection();
        value=context::owned(exact,boxed);
    }
    if(projected<64){
        discard remember_field(meter,source,table,state,ref start,name,value.value)?;
    }else if(writes.indices[0]!=0){
        let usize parent=(state.bindings[loan_owner(state,name)] as usize)-1;
        meter.projections[value.value]=branches::Projection{.parent=parent,.field=0,.index=writes.indices[0]-1};
    }
    value.access=name+1+if(writing){128}else{0};
    return .ok(value);
}
fn context::Join loan_join(usize exact,usize borrow,usize scope){
    var context::Join result=context::joining(exact);result.borrow=borrow;result.scope=scope;return result;
}
fn Result<usize,errors::Error> publish_loan_arm(ref mut branches::Meter meter,ref u8[] source,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref mut context::Join output,context::Value input,usize at){
    var context::Value value=input;
    var usize name=access_name(value);
    let bool writing=output.borrow==2;
    if(!value.typed || value.exact!=output.exact || name>=state.names.count ||
        (value.access==0 && loan_parent(state,name)>=name) ||
        (writing && (!state.names.mutable[name] || (value.access!=0 && value.access<128)))){return .err(wrong(at));}
    while(name>=output.scope){
        let usize owner=loan_parent(state,name);
        if(owner>=name){return .err(wrong(at));}
        name=owner;
    }
    let usize access=name+1+if(writing){128}else{0};
    let branches::Projection place=meter.projections[value.value];
    if(place.parent>=value.value){
        if(output.parent<16){return .err(wrong(at));}
        value.access=access;
        return context::publish(unit,state,output,value,at,meter.deadline,ref mut meter.fuel);
    }
    let usize lender=state.bindings[loan_owner(state,name)] as usize;
    if(lender==0 || place.parent!=lender-1){return .err(wrong(at));}
    let usize kind=if(place.field==0){signatures::index_projection()}else{signatures::field_selection()};
    if(output.have){
        if(output.access!=access || output.parent!=place.parent ||
            output.field!=kind){
            return .err(wrong(at));
        }
    }else{
        output.have=true;output.access=access;output.parent=place.parent;output.field=kind;
        output.selector=ir::slot(ref mut unit.body,12,at)?;
    }
    if(output.selector<128){
        let usize selected=if(kind==signatures::index_projection()){place.index}
            else{field_selector(meter,source,unit,table,place,value.exact,at)?};
        discard ir::raw(ref mut unit.body,18,output.selector,selected,0,at)?;
    }
    if(value.binding==64){discard bindings::drop_with_budget(unit,state,value.value,at,meter.deadline,ref mut meter.fuel)?;}
    return .ok(0);
}
fn Result<context::Value,errors::Error> loan_initializer(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize borrow,usize depth,bool staged){
    if(word(source,s,b"ref")){return local_borrow(meter,source,s,unit,state,table,plan,paths,flow,exact,borrow==2,staged);}
    let bool conditional=word(source,s,b"if");
    if(!conditional && !word(source,s,b"switch")){
        return expression(meter,source,s,unit,state,table,plan,paths,flow,exact,1,depth,staged);
    }
    let usize at=s.begin;
    var context::Join output=loan_join(exact,borrow,state.names.count);
    let usize f=function_id(state);
    let bool terminal=if(conditional){
        conditional_paths(meter,source,s,unit,state,table,plan,paths,flow,depth,ref mut output,true,staged,false,256)?
    }else{selection_paths(meter,source,s,unit,state,table,plan,paths,flow,f,depth,ref mut output,true,staged,false)?};
    if(terminal){return .ok(context::bottom());}
    if(output.parent==16){return context::joined(unit,state,ref output,at,meter.deadline,ref mut meter.fuel);}
    let usize selector=if(output.selector<128){ir::emit(ref mut unit.body,17,output.selector,0,at)?}else{0};
    var context::Value result=materialize_projection(meter,source,unit,state,table,output.parent,output.field,selector,exact,at)?;
    result.access=output.access;
    return .ok(result);
}

struct Declaration { usize type; usize borrow; bool inferred; bool mutable; }
// Declaration result 64 means the initializer has no continuing edge. No name
// or initialized destination is created on that path.
fn Result<usize,errors::Error> declaration(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,bool staged){
    let bool mutable=word(source,s,b"var");
    let usize deadline=compile_budget.deadline;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    var usize type=64;var usize borrow=0;var bool inferred=true;
    var lexer::State look=lexer::snapshot(s);
    discard lexer::next_with_budget(source,ref mut look,deadline,ref mut compile_budget.fuel)?;
    if(look.kind!=61){
        inferred=false;
        let usize max_depth=compile_budget.depth;
        if(word(source,s,b"ref")){
            let usize annotation_at=s.begin;
            var lexer::State target=look;let bool writer=word(source,ref target,b"mut");
            if(writer){discard lexer::next_with_budget(source,ref mut target,deadline,ref mut compile_budget.fuel)?;}
            if(signatures::fixed_type(source,ref target,deadline,ref mut compile_budget.fuel)?){
                borrow=if(writer){2}else{1};*s=target;
            }else{type=view_source::annotation(source,s,deadline,ref mut compile_budget.fuel)?;}
            if(max_depth==1){return .err(errors::make(errors::compile_depth_kind(),annotation_at));}
        }
        if(type==64){
            let ref scopes::Table scope=ref table.context;
            if(scope.modules!=0){
                type=annotations::parse_scoped_metered(source,s,ref mut unit.catalog,scope,max_depth,deadline,ref mut compile_budget.fuel)?;
            }else if(source.len>4096 || compile_budget.raw_comparison){
                type=annotations::parse_raw(source,s,ref mut unit.catalog)?;
            }else{
                type=annotations::parse_metered(source,s,ref mut unit.catalog,max_depth,deadline,ref mut compile_budget.fuel)?;
            }
        }
    }
    let Declaration prepared=Declaration{.type=type,.borrow=borrow,.inferred=inferred,.mutable=mutable};
    return declare_binding(compile_budget,source,s,unit,state,table,plan,paths,flow,prepared,staged);
}

// Do not retain the initializer and binding temporaries while parsing the type
// under the deepest control frames.
fn Result<usize,errors::Error> declare_binding(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,Declaration prepared,bool staged){
    let usize deadline=compile_budget.deadline;let usize type=prepared.type;let usize borrow=prepared.borrow;
    let bool inferred=prepared.inferred;let bool mutable=prepared.mutable;
    if(s.kind!=2 || !lexer::simple_with_budget(source,s.begin,s.end,deadline,ref mut compile_budget.fuel)? || locals::reserved(source[s.begin..s.end])){return .err(errors::make(2,s.begin));}
    let usize begin=s.begin;let usize end=s.end;
    if(name_work::local_metered(source,ref state.names,begin,end,deadline,ref mut compile_budget.fuel)?!=64){return .err(wrong(begin));}
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,61,deadline,ref mut compile_budget.fuel)?;
    let context::Value value=if(borrow!=0){
        loan_initializer(compile_budget,source,s,unit,state,table,plan,paths,flow,type,borrow,0,staged)?
    }else{expression(compile_budget,source,s,unit,state,table,plan,paths,flow,type,1,0,staged)?};
    discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
    if(value.bottom){return .ok(64);}
    if(borrow!=0 || (inferred && value.access!=0)){
        if(access_name(value)>=state.names.count || value.access==0 || (borrow==2 && value.access<128)){return .err(wrong(begin));}
        let bool writing=borrow==2 || (inferred && value.access>=128);
        let usize parent=access_name(value);
        discard allow_access(compile_budget.aggregate_results,deadline,state,parent,writing,begin,ref mut compile_budget.fuel)?;
        if(value.binding==64){
            let usize index=bindings::declare_with_budget(unit,state,source,begin,end,value.value,value.exact,writing,deadline,ref mut compile_budget.fuel)?;
            state.names.registers[index]=256+parent+if(writing){64}else{0};return .ok(index);
        }
        return locals::declare(ref mut state.names,begin,end,256+parent+if(writing){64}else{0},writing);
    }
    if(view_source::reference(value)){
        let usize id=view_source::capture_with_budget(unit,state,value,begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard view_source::lexical_roots_with_budget(state,id,begin,deadline,ref mut compile_budget.fuel)?;
        return bindings::declare_view_with_budget(unit,state,source,begin,end,id,mutable,deadline,ref mut compile_budget.fuel);
    }
    if(value.typed){let usize id=context::as_value_with_budget(unit,state,value,begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
        return bindings::declare_with_budget(unit,state,source,begin,end,id,value.exact,mutable,deadline,ref mut compile_budget.fuel);}
    let usize reg=context::as_scalar_with_budget(unit,state,value,begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(mutable){let u8 tag=register_type(unit,reg);let usize slot=ir::slot(ref mut unit.body,tag,begin)?;
        let usize stored=ir::raw(ref mut unit.body,18,slot,reg,0,begin)?;
        return locals::declare(ref mut state.names,begin,end,slot,true);
    }
    return locals::declare(ref mut state.names,begin,end,reg,false);
}

// Store a projected child back through each enclosing value copy, deepest first.
fn Result<usize,errors::Error> assign_record(ref mut branches::Meter meter,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize root,u8 terminator,bool staged){
    let usize deadline=meter.deadline;let usize at=s.begin;
    var u8[16] parents=[0;16];var u8[16] fields=[0;16];var u8[16] children=[0;16];var usize depth=0;
    var usize rec=root;var usize exact=values::type_id(unit,root);
    while(true){
        let properties::Node node=context::catalog_node(unit,exact);
        if(node.kind!=3){return .err(wrong(s.begin));}
        if(depth==16){return .err(errors::make(4,s.begin));}
        let usize nominal=node.first as usize;
        let record_names::Location loc=locate_record(meter,source,ref table.context,s.begin,s.end,nominal)?;
        let usize field=record_field(meter,source,ref table.context,s,loc.body,unit.catalog.records.fields[nominal] as usize)?;
        fields[depth]=context::byte(field);
        exact=field_type(meter,unit,nominal*16+field,s.begin)?;
        children[depth]=context::byte(exact);depth+=1;
        discard lexer::next_with_budget(source,s,deadline,ref mut meter.fuel)?;
        if(s.kind!=46){break;}
        discard lexer::next_with_budget(source,s,deadline,ref mut meter.fuel)?;
    }
    let u8 token=s.kind;let u8 op=context::compound(token);var usize old=0;
    if(token!=61){
        let properties::Node leaf=context::catalog_node(unit,exact);
        if(token<136 || token>145 || leaf.kind!=1 || !types::integer(leaf.first)){return .err(wrong(s.begin));}
        var usize i=0;
        while(i<depth){
            let usize part=ops::record_op(unit,state,135,children[i] as usize,rec,0,fields[i],at,deadline,ref mut meter.fuel)?;
            if(i!=0){discard bindings::drop_with_budget(unit,state,rec,at,deadline,ref mut meter.fuel)?;}
            rec=part;i+=1;
        }
        old=ops::scalar_read_with_budget(unit,state,rec,true,at,deadline,ref mut meter.fuel)?;
    }
    discard lexer::next_with_budget(source,s,deadline,ref mut meter.fuel)?;
    let context::Value rhs=expression(meter,source,s,unit,state,table,plan,paths,flow,exact,1,0,staged)?;
    discard lexer::punctuation_with_budget(source,s,terminator,deadline,ref mut meter.fuel)?;
    if(rhs.bottom){return .ok(256);}
    var usize child=0;
    if(token==61){child=context::as_value_with_budget(unit,state,rhs,at,deadline,ref mut meter.fuel)?;}
    else{
        let usize right=context::as_scalar_with_budget(unit,state,rhs,at,deadline,ref mut meter.fuel)?;
        let usize sum=ir::emit(ref mut unit.body,op,old,right,at)?;
        child=ops::scalar_value_with_budget(unit,state,sum,exact,at,deadline,ref mut meter.fuel)?;
    }
    // The RHS may modify siblings. Re-read enclosing records before writing back.
    rec=root;parents[0]=context::byte(root);var usize i=0;
    while(i+1<depth){
        rec=ops::record_op(unit,state,135,children[i] as usize,rec,0,fields[i],at,deadline,ref mut meter.fuel)?;
        i+=1;parents[i]=context::byte(rec);
    }
    while(depth!=0){
        depth-=1;rec=parents[depth] as usize;
        let usize parent_type=values::type_id(unit,rec);
        discard ops::record_op(unit,state,134,parent_type,rec,child,fields[depth],at,deadline,ref mut meter.fuel)?;
        discard bindings::drop_with_budget(unit,state,child,at,deadline,ref mut meter.fuel)?;
        child=rec;
    }
    return .ok(root);
}
// Assignment result 256 is terminal parser control, beyond every instruction
// index. The RHS terminal edge has already performed cleanup.
fn Result<usize,errors::Error> assignment(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,u8 terminator,bool staged){
    let usize at=s.begin;let usize deadline=compile_budget.deadline;
    let usize name=name_work::local_metered(source,ref state.names,s.begin,s.end,deadline,ref mut compile_budget.fuel)?;
    if(name==64 || !state.names.mutable[name]){return .err(wrong(at));}
    let usize root=allow_access(compile_budget.aggregate_results,deadline,state,name,true,at,ref mut compile_budget.fuel)?;
    let usize one=1;
    if(!state.names.mutable[root] || ((compile_budget.shared_arguments|compile_budget.exclusive_arguments)&(one<<root))!=0){return .err(wrong(at));}
    let usize index=loan_owner(state,name);
    let usize binding=state.bindings[index] as usize;
    let bool projected=index!=root && binding!=0;
    let usize result=assignment_to(compile_budget,source,s,unit,state,table,plan,paths,flow,terminator,staged,index)?;
    if(projected && result!=256){discard flush_projection(compile_budget,source,unit,state,table,binding-1,at)?;}
    return .ok(result);
}
fn Result<usize,errors::Error> assignment_to(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,u8 terminator,bool staged,usize index){
    let usize at=s.begin;let usize deadline=compile_budget.deadline;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    let u8 token=s.kind;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    if(token==46 && state.bindings[index]!=0){
        let usize root=(state.bindings[index] as usize)-1;
        return assign_record(compile_budget,source,s,unit,state,table,plan,paths,flow,root,terminator,staged);
    }
    if(token==91 && state.bindings[index]!=0){
        let usize id=(state.bindings[index] as usize)-1;
        let properties::Node n=context::catalog_node(unit,values::type_id(unit,id));
        if(n.kind!=2){return .err(wrong(at));}
        let usize idx_type=context::intern_with_budget(unit,1,12,0,at,deadline,ref mut compile_budget.fuel)?;
        let context::Value sub=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,idx_type,1,0,staged)?;
        let usize idx=context::as_scalar_with_budget(unit,state,sub,at,deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
        let u8 assign=s.kind;let u8 op=context::compound(assign);
        if(assign!=61 && (assign<136 || assign>145 || !types::integer(n.first))){return .err(wrong(at));}
        let usize original=ops::array_read(unit,state,id,idx,n.first,at,deadline,ref mut compile_budget.fuel)?;
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        let usize scalar=context::intern_with_budget(unit,1,n.first,0,at,deadline,ref mut compile_budget.fuel)?;
        let context::Value rhs=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,scalar,1,0,staged)?;
        discard lexer::punctuation_with_budget(source,s,terminator,deadline,ref mut compile_budget.fuel)?;
        if(rhs.bottom){return .ok(256);}
        let usize value=context::as_scalar_with_budget(unit,state,rhs,at,deadline,ref mut compile_budget.fuel)?;
        let usize result=if(assign==61){value}else{ir::emit(ref mut unit.body,op,original,value,at)?};
        return ops::array_store(unit,state,id,idx,result,at,deadline,ref mut compile_budget.fuel);
    }
    if(state.views.names[index]!=0){
        if(token!=61){return .err(wrong(at));}
        let context::Value rhs=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,view_source::type_id(),1,0,staged)?;
        discard lexer::punctuation_with_budget(source,s,terminator,deadline,ref mut compile_budget.fuel)?;
        if(rhs.bottom){return .ok(256);}
        let usize id=view_source::capture_with_budget(unit,state,rhs,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard view_source::lexical_roots_with_budget(state,id,at,deadline,ref mut compile_budget.fuel)?;
        return bindings::assign_view_with_budget(unit,state,index,id,at,deadline,ref mut compile_budget.fuel);
    }
    let bool typed=state.bindings[index]!=0;let usize dst=state.names.registers[index];
    let usize type=if(typed){values::type_id(unit,(state.bindings[index] as usize)-1)}else{
        let u8 tag=register_type(unit,dst);context::intern_with_budget(unit,1,tag,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?
    };
    if(typed && token!=61){
        let properties::Node node=context::catalog_node(unit,type);
        if(node.kind!=1 || !types::integer(node.first) || token<136 || token>145){return .err(wrong(at));}
        let usize slot=(state.bindings[index] as usize)-1;let usize original=ops::scalar_read_with_budget(unit,state,slot,false,at,deadline,ref mut compile_budget.fuel)?;
        let context::Value rhs=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,type,1,0,staged)?;
        discard lexer::punctuation_with_budget(source,s,terminator,deadline,ref mut compile_budget.fuel)?;
        if(rhs.bottom){return .ok(256);}
        let usize right=context::as_scalar_with_budget(unit,state,rhs,at,deadline,ref mut compile_budget.fuel)?;
        let usize updated=ir::emit(ref mut unit.body,context::compound(token),original,right,at)?;
        let usize boxed=ops::scalar_value_with_budget(unit,state,updated,type,at,deadline,ref mut compile_budget.fuel)?;
        return bindings::assign_with_budget(unit,state,index,boxed,at,deadline,ref mut compile_budget.fuel);
    }
    var usize left=0;
    if(token!=61){if(!types::integer(register_type(unit,dst))){return .err(wrong(at));}
        left=ir::emit(ref mut unit.body,17,dst,0,at)?;
    }
    let context::Value rhs=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,type,1,0,staged)?;
    discard lexer::punctuation_with_budget(source,s,terminator,deadline,ref mut compile_budget.fuel)?;
    if(rhs.bottom){return .ok(256);}
    if(typed){let usize value=context::as_value_with_budget(unit,state,rhs,at,compile_budget.deadline,ref mut compile_budget.fuel)?;return bindings::assign_with_budget(unit,state,index,value,at,deadline,ref mut compile_budget.fuel);}
    let usize right=context::as_scalar_with_budget(unit,state,rhs,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize value=if(token==61){right}else{ir::emit(ref mut unit.body,context::compound(token),left,right,at)?};
    return ir::raw(ref mut unit.body,18,dst,value,0,at);
}
fn Result<branches::Exit,errors::Error> exit_arm(ref mut values::Program unit,ref bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,bool terminal,usize at,usize deadline,usize working,ref mut branches::Meter meter){
    let usize jump=if(terminal){0}else{ir::raw(ref mut unit.body,19,0,0,0,at)?};
    return branches::capture_with_budget(paths,state,terminal,jump,at,deadline,working,meter);
}
// One destination belongs to every yielding edge. Terminal edges never initialize
// or read it. Exact type and allocation are established by the first yielded value.




fn Result<usize,errors::Error> save_control_entry(ref mut branches::Meter compile_budget,
    ref u8[] source,ref lexer::State s,ref bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut vec::Vec<bindings::Snapshot> saved){
    let usize parent=compile_budget.working;
    let usize deadline=compile_budget.deadline;
    if(context::condition_has_block(source,s,deadline,ref mut compile_budget.fuel)?){
        let usize available=branches::working_after_snapshots(paths,parent);
        discard branches::save_with_budget(saved,state,s.begin,deadline,available,compile_budget)?;
        compile_budget.working=branches::working_after_snapshots(saved,parent);
    }
    return .ok(parent);
}

fn Result<bool,errors::Error> check_dead_if_arms(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,usize depth,ref context::Join template,bool yields,bool staged,usize at){
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var context::Join output=loan_join(template.exact,template.borrow,template.scope);
    let usize test=ir::boolean(ref mut candidate.body,true,at)?;
    let Result<bool,errors::Error> result=conditional_paths(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
        ref mut fork_paths,candidate_flow,depth,ref mut output,yields,staged,false,test);
    compile_budget.working=parent_working;
    return result;
}

// Keep condition evaluation and its snapshot temporaries off the stack
// while recursively lowering either body.
fn Result<usize,errors::Error> conditional_head(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize depth,ref mut context::Join output,
    bool yields,bool staged,bool diagnose_tail,usize at){
    let usize deadline=compile_budget.deadline;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,40,deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> saved=vec::empty<bindings::Snapshot>();
    let usize parent=save_control_entry(compile_budget,source,s,state,paths,ref mut saved)?;
    let context::Value condition=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,if(yields){depth+1}else{0},staged)?;
    if(condition.bottom){
        discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
        discard check_dead_if_arms(compile_budget,source,s,unit,state,table,plan,paths,flow,ref saved,depth,output,yields,staged,at)?;
        if(diagnose_tail && has_statement_tail(s)){discard branches::select_with_budget(unit,state,ref saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        compile_budget.working=parent;
        return .ok(256);
    }
    let usize test=context::as_scalar_with_budget(unit,state,condition,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(register_type(unit,test)!=2){return .err(wrong(at));}
    discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    compile_budget.working=parent;
    return .ok(test);
}

fn Result<bool,errors::Error> conditional_paths(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut looping::State flow,usize depth,ref mut context::Join output,bool yields,bool staged,bool diagnose_tail,usize validated_test){
    let usize deadline=compile_budget.deadline;
    discard check_depth(compile_budget,depth,s.begin)?;
    let usize at=s.begin;let usize f=function_id(state);
    let lexer::State head=lexer::snapshot(s);var usize test=validated_test;
    if(test==256){
        test=conditional_head(compile_budget,source,s,unit,state,table,plan,paths,flow,depth,output,yields,staged,diagnose_tail,at)?;
        if(test==256){return .ok(true);}
    }
    let usize guard=ir::raw(ref mut unit.body,20,0,test,0,at)?;
    let usize limit=table.body_ends[f];
    let usize early=if(yields){0}else{liveness::fork(compile_budget,source,ref head,s,state,view_iteration_floor(flow),limit,true)?};
    let usize mark=branches::mark(paths);let usize entry=branches::save_with_budget(paths,state,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let bool ended=scope(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth+1,output,yields,staged,early)?;
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    if(!ended){discard liveness::release(compile_budget,source,s,unit,state,early,limit,true)?;}
    let branches::Exit left=exit_arm(unit,state,paths,ended,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    discard branches::select_with_budget(unit,state,paths,entry,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize alternative=position(unit);
    discard ir::patch(ref mut unit.body,guard,alternative,at)?;
    var bool terminal=false;
    if(yields || word(source,s,b"else")){
        discard lexer::word_with_budget(source,s,b"else",deadline,ref mut compile_budget.fuel)?;
        if(word(source,s,b"if")){
            terminal=conditional_paths(compile_budget,source,s,unit,state,table,plan,paths,flow,depth+1,output,yields,staged,false,256)?;
        }else{
            discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
            terminal=scope(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth+1,output,yields,staged,early)?;
            discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
        }
    }
    if(!terminal){discard liveness::release(compile_budget,source,s,unit,state,early,limit,true)?;}
    let branches::Exit right=exit_arm(unit,state,paths,terminal,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    let bool result=branches::join_with_budget(unit,state,paths,ref left,ref right,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    if(result && diagnose_tail && has_statement_tail(s)){
        discard branches::select_with_budget(unit,state,paths,entry,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    discard looping::release_with_budget(paths,flow,mark,at,deadline,ref mut compile_budget.fuel)?;
    return .ok(result);
}
fn Result<context::Value,errors::Error> if_value(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let usize at=s.begin;var context::Join output=context::joining(exact);
    let bool terminal=conditional_paths(compile_budget,source,s,unit,state,table,plan,paths,flow,depth,ref mut output,true,staged,false,256)?;
    if(terminal){return .ok(context::bottom());}
    return context::joined(unit,state,ref output,at,compile_budget.deadline,ref mut compile_budget.fuel);
}
fn Result<bool,errors::Error> block(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,bool staged){
    var context::Join unused=context::joining(64);return scope(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,ref mut unused,false,staged,0);
}
fn Result<bool,errors::Error> selection(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,bool staged,bool diagnose_tail){
    var context::Join unused=context::joining(64);return selection_paths(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,ref mut unused,false,staged,diagnose_tail);
}
fn Result<context::Value,errors::Error> switch_value(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    let usize at=s.begin;let usize f=function_id(state);var context::Join output=context::joining(exact);
    let bool terminal=selection_paths(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,ref mut output,true,staged,false)?;
    if(terminal){return .ok(context::bottom());}
    return context::joined(unit,state,ref output,at,compile_budget.deadline,ref mut compile_budget.fuel);
}
fn Result<bool,errors::Error> conditional(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut looping::State flow,usize depth,bool staged,bool diagnose_tail){
    var context::Join unused=context::joining(64);
    return conditional_paths(compile_budget,source,s,unit,state,table,plan,paths,flow,depth,ref mut unused,false,staged,diagnose_tail,256);
}
struct Arm { branches::Exit exit; usize instruction; u8 variant; }
fn Result<Arm,errors::Error> selected_arm(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,usize subject,ref mut context::Join output,bool yields,bool staged,bool discard_payload,usize early){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;let usize mark=name_count(state);
    discard lexer::word_with_budget(source,s,b"case",deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,46,deadline,ref mut compile_budget.fuel)?;
    let bool option=unit.catalog.nodes[values::type_id(unit,subject)].kind==5;
    let bool positive=word(source,s,if(option){b"some"}else{b"ok"});
    if(!positive && !word(source,s,if(option){b"none"}else{b"err"})){return .err(wrong(s.begin));}
    let u8 variant=if(positive){1}else{0};discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    let ops::Case branch=ops::case_value_with_budget(unit,state,subject,variant,at,deadline,ref mut compile_budget.fuel)?;
    let usize release=bindings::drop_with_budget(unit,state,subject,at,deadline,ref mut compile_budget.fuel)?;
    if(branch.payload!=16){
        discard lexer::punctuation_with_budget(source,s,40,deadline,ref mut compile_budget.fuel)?;
        if(s.kind!=2){return .err(errors::make(2,s.begin));}
        let usize begin=s.begin;let usize end=s.end;
        if(word(source,s,b"_")){let usize handled=bindings::handle_with_budget(unit,state,branch.payload,at,deadline,ref mut compile_budget.fuel)?;
            let usize dropped=bindings::drop_with_budget(unit,state,branch.payload,at,deadline,ref mut compile_budget.fuel)?;}
        else{
            if(discard_payload || locals::reserved(source[begin..end]) || name_work::local_metered(source,ref state.names,begin,end,deadline,ref mut compile_budget.fuel)?!=64){return .err(wrong(begin));}
            let usize type=values::type_id(unit,branch.payload);
            if(unit.catalog.nodes[type].kind==1){
                let usize value=ops::scalar_read_with_budget(unit,state,branch.payload,true,at,deadline,ref mut compile_budget.fuel)?;
                let usize bound=locals::declare(ref mut state.names,begin,end,value,false)?;
            }else{let usize bound=bindings::declare_with_budget(unit,state,source,begin,end,branch.payload,type,false,deadline,ref mut compile_budget.fuel)?;}
        }
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    }
    discard lexer::punctuation_with_budget(source,s,58,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let bool terminal=scope(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth+1,output,yields,staged,early)?;
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    if(!terminal){
        discard liveness::release(compile_budget,source,s,unit,state,early,table.body_ends[f],true)?;
        discard bindings::leave_scope_with_budget(unit,state,mark,at,deadline,ref mut compile_budget.fuel)?;
    }
    let branches::Exit exit=exit_arm(unit,state,paths,terminal,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    return .ok(Arm{.exit=exit,.instruction=branch.instruction,.variant=variant});
}
fn Result<bool,errors::Error> selection_paths(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,bool diagnose_tail){
    let usize deadline=compile_budget.deadline;
    discard check_depth(compile_budget,depth,s.begin)?;let usize at=s.begin;let lexer::State head=lexer::snapshot(s);
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,40,deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> saved=vec::empty<bindings::Snapshot>();
    let usize parent=save_control_entry(compile_budget,source,s,state,paths,ref mut saved)?;
    let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,0,staged)?;
    if(value.bottom){
        discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
        discard check_dead_switch_arms(compile_budget,source,s,unit,state,table,plan,paths,flow,ref saved,f,depth,value.exact,output,yields,staged)?;
        if(diagnose_tail && has_statement_tail(s)){discard branches::select_with_budget(unit,state,ref saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
        compile_budget.working=parent;
        return .ok(true);
    }
    if(value.nothing || value.exact>=unit.catalog.count ||
        (unit.catalog.nodes[value.exact].kind!=5 && unit.catalog.nodes[value.exact].kind!=6)){return .err(wrong(at));}
    let usize subject=context::as_value_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    let usize early=if(yields){0}else{liveness::fork(compile_budget,source,ref head,s,state,view_iteration_floor(flow),table.body_ends[f],false)?};
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let Result<bool,errors::Error> arms=selection_arms(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,subject,output,yields,staged,diagnose_tail,false,at,early);
    compile_budget.working=parent;
    return arms;
}

fn Result<bool,errors::Error> selection_arms(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,usize subject,
    ref mut context::Join output,bool yields,bool staged,bool diagnose_tail,bool discard_payload,usize at,usize early){
    let usize deadline=compile_budget.deadline;
    let usize pool_mark=branches::mark(paths);let usize entry=branches::save_with_budget(paths,state,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    let Arm first=selected_arm(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,subject,output,yields,staged,discard_payload,early)?;
    let usize reset=branches::select_with_budget(unit,state,paths,entry,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    discard budget::visit(ref mut compile_budget.fuel,deadline,at)?;
    let usize next=position(unit);let usize patched=ops::patch_case(unit,first.instruction,next,at)?;
    let Arm second=selected_arm(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,subject,output,yields,staged,discard_payload,early)?;
    if(first.variant==second.variant){return .err(wrong(at));}
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    discard budget::visit(ref mut compile_budget.fuel,deadline,at)?;
    discard budget::charge(ref mut compile_budget.fuel,1,at)?;
    let usize failure=ir::raw(ref mut unit.body,25,0,0,0,at)?;
    let usize failed=ops::patch_case(unit,second.instruction,failure,at)?;
    let bool result=branches::join_with_budget(unit,state,paths,ref first.exit,ref second.exit,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    if(result && diagnose_tail && has_statement_tail(s)){
        discard branches::select_with_budget(unit,state,paths,entry,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard bindings::handle_with_budget(unit,state,subject,at,deadline,ref mut compile_budget.fuel)?;
        discard bindings::drop_with_budget(unit,state,subject,at,deadline,ref mut compile_budget.fuel)?;
    }
    let usize freed=looping::release_with_budget(paths,flow,pool_mark,at,deadline,ref mut compile_budget.fuel)?;return .ok(result);
}
fn Result<bool,errors::Error> dead_switch_is_option(ref u8[] source,ref lexer::State s,usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(s);
    discard lexer::word_with_budget(source,ref mut look,b"case",deadline,fuel)?;
    discard lexer::punctuation_with_budget(source,ref mut look,46,deadline,fuel)?;
    if(word(source,ref look,b"some") || word(source,ref look,b"none")){return .ok(true);}
    if(word(source,ref look,b"ok") || word(source,ref look,b"err")){return .ok(false);}
    return .err(wrong(look.begin));
}

fn Result<bool,errors::Error> check_dead_switch_arms(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,ref vec::Vec<bindings::Snapshot> saved,usize f,usize depth,usize subject_type,ref context::Join template,bool yields,bool staged){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let bool unknown=subject_type==64;
    if(!unknown && (subject_type>=unit.catalog.count ||
        (unit.catalog.nodes[subject_type].kind!=5 && unit.catalog.nodes[subject_type].kind!=6))){return .err(wrong(at));}
    let bool option=if(unknown){dead_switch_is_option(source,s,deadline,ref mut compile_budget.fuel)?}else{false};
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var usize type=subject_type;
    if(unknown){
        // Pattern tags identify the family. The synthetic payload cannot
        // become a lexical name.
        let u8 payload=context::byte(context::intern_with_budget(candidate,1,1,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?);
        type=context::intern_with_budget(candidate,if(option){5}else{6},payload,if(option){0}else{payload},at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    let usize subject=bindings::allocate_with_budget(candidate,ref mut candidate_state,type,at,deadline,ref mut compile_budget.fuel)?;
    discard bindings::initialize_with_budget(candidate,ref mut candidate_state,subject,at,deadline,ref mut compile_budget.fuel)?;
    var context::Join output=loan_join(template.exact,template.borrow,template.scope);
    let Result<bool,errors::Error> result=selection_arms(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,ref mut fork_paths,candidate_flow,
        f,depth,subject,ref mut output,yields,staged,false,unknown,at,0);
    compile_budget.working=parent_working;
    return result;
}

fn Result<usize,errors::Error> checked_post(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,bool staged){
    let usize at=s.begin;let usize deadline=compile_budget.deadline;
    discard headers::pure_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    if(!context::assignment_ahead_with_budget(source,s,deadline,ref mut compile_budget.fuel)?){return .err(errors::make(2,at));}
    let usize index=name_work::local_metered(source,ref state.names,s.begin,s.end,deadline,ref mut compile_budget.fuel)?;
    if(index==64 || state.bindings[index]!=0){return .err(wrong(at));}
    let headers::Scratch before=headers::scratch(unit);
    let usize assigned=assignment(compile_budget,source,s,unit,state,table,plan,paths,flow,41,staged)?;
    return headers::rewind_with_budget(unit,before,at,deadline,ref mut compile_budget.fuel);
}
fn Result<usize,errors::Error> check_dead_while_body(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref values::Program unit,
    ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref vec::Vec<bindings::Snapshot> paths,
    ref looping::State flow,usize f,usize depth,bool staged,usize at){
    let usize deadline=compile_budget.deadline;
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    let usize working=parent_working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    let usize entry=candidate_flow.frames[candidate_flow.depth-1].entry;
    discard branches::select_with_budget(candidate,ref mut candidate_state,ref fork_paths,entry,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let bool terminal=block(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,ref mut fork_paths,candidate_flow,f,depth+1,staged)?;
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    if(!terminal){discard looping::transfer_with_budget(candidate,ref mut candidate_state,ref mut fork_paths,candidate_flow,false,at,deadline,compile_budget.working,compile_budget)?;}
    compile_budget.working=parent_working;
    return .ok(0);
}

fn Result<bool,errors::Error> control_loop(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,bool classic,bool staged,bool diagnose_tail){
    discard check_depth(compile_budget,depth,s.begin)?;
    let usize at=s.begin;let usize outer=name_count(state);let usize pool=branches::mark(paths);
    let usize deadline=compile_budget.deadline;
    discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,40,deadline,ref mut compile_budget.fuel)?;
    if(classic){
        discard headers::pure_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
        if(s.kind==59){discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;}
        else if(word(source,s,b"let") || word(source,s,b"var")){
            let usize declared=declaration(compile_budget,source,s,unit,state,table,plan,paths,flow,staged)?;
            if(state.bindings[declared]!=0){return .err(wrong(at));}
        }else{let usize index=name_work::local_metered(source,ref state.names,s.begin,s.end,deadline,ref mut compile_budget.fuel)?;
            if(index==64 || state.bindings[index]!=0){return .err(wrong(at));}
            let usize assigned=assignment(compile_budget,source,s,unit,state,table,plan,paths,flow,59,staged)?;
        }
    }
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    let usize parent=if(!classic && diagnose_tail){
        save_control_entry(compile_budget,source,s,state,paths,ref mut entry)?
    }else{compile_budget.working};
    let usize head=position(unit);let usize level=looping::begin_with_budget(unit,state,paths,flow,head,classic,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    if(classic){discard headers::pure_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;}
    var usize test=0;
    if(classic && s.kind==59){
        discard budget::visit(ref mut compile_budget.fuel,deadline,at)?;
        test=ir::boolean(ref mut unit.body,true,at)?;
    }
    else{
        let context::Value condition=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,0,staged)?;
        if(condition.bottom){
            discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
            discard check_dead_while_body(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,staged,at)?;
            discard looping::infer_with_budget(unit,paths,flow,128,256,at,deadline,compile_budget.working,compile_budget)?;
            let bool continues=looping::finish_with_budget(unit,state,paths,flow,128,256,at,deadline,compile_budget.working,compile_budget)?;
            discard looping::release_with_budget(paths,flow,pool,at,deadline,ref mut compile_budget.fuel)?;
            if(!continues && diagnose_tail && has_statement_tail(s)){discard branches::select_with_budget(unit,state,ref entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            compile_budget.working=parent;
            return .ok(!continues);
        }
        test=context::as_scalar_with_budget(unit,state,condition,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    }
    if(register_type(unit,test)!=2){return .err(wrong(at));}
    discard lexer::punctuation_with_budget(source,s,if(classic){59}else{41},deadline,ref mut compile_budget.fuel)?;
    discard budget::visit(ref mut compile_budget.fuel,deadline,at)?;
    let usize guard=ir::raw(ref mut unit.body,20,0,test,0,at)?;
    let usize condition=branches::save_with_budget(paths,state,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    let bool has_post=classic && s.kind!=41;let lexer::State post=lexer::snapshot(s);
    if(classic){
        if(has_post){let usize checked=checked_post(compile_budget,source,s,unit,state,table,plan,paths,flow,staged)?;}
        else{discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;}
    }
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    let bool terminal=block(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth+1,staged)?;
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    if(!terminal){let usize repeated=looping::transfer_with_budget(unit,state,paths,flow,false,at,deadline,compile_budget.working,compile_budget)?;}
    if(classic){
        let bool reachable=looping::post_with_budget(unit,state,paths,flow,at,deadline,ref mut compile_budget.fuel)?;
        if(reachable){
            if(has_post){var lexer::State cursor=lexer::snapshot(ref post);
                let usize emitted=assignment(compile_budget,source,ref mut cursor,unit,state,table,plan,paths,flow,41,staged)?;}
            let usize repeated=looping::repeat_with_budget(unit,state,paths,flow,at,deadline,ref mut compile_budget.fuel)?;
        }
    }
    let usize inferred=looping::infer_with_budget(unit,paths,flow,condition,guard,at,deadline,compile_budget.working,compile_budget)?;
    discard looping::finish_with_budget(unit,state,paths,flow,condition,guard,at,deadline,compile_budget.working,compile_budget)?;
    let usize released=looping::release_with_budget(paths,flow,pool,at,deadline,ref mut compile_budget.fuel)?;
    if(classic){let usize dropped=bindings::leave_scope_with_budget(unit,state,outer,at,deadline,ref mut compile_budget.fuel)?;}
    compile_budget.working=parent;
    return .ok(false);
}
fn Result<usize,errors::Error> emit_return(ref mut branches::Meter compile_budget,
    ref mut values::Program unit,ref mut bindings::State state,usize result,context::Value value,usize at){
    let usize deadline=compile_budget.deadline;
    discard compile_checkpoint(deadline)?;
    if(result==66){
        let usize captured=view_source::capture_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        let usize selected=view_bindings::take_return_with_budget(unit,ref mut state.views,captured,at,deadline,ref mut compile_budget.fuel)?;
        discard propagation::finish_function_with_budget(unit,state,16,at,deadline,ref mut compile_budget.fuel)?;
        return propagation::emit_return_with_budget(ref mut unit.body,113,selected,at,deadline,ref mut compile_budget.fuel);
    }
    discard bindings::close_views_with_budget(unit,state,at,deadline,ref mut compile_budget.fuel)?;
    let bool boxed_scalar=value.typed && result!=0 && result<=context::catalog_count(unit) &&
        context::catalog_node(unit,result-1).kind==1;
    let bool typed=value.typed && !boxed_scalar;
    let usize scalar=if(boxed_scalar){
        context::as_scalar_with_budget(unit,state,value,at,deadline,ref mut compile_budget.fuel)?
    }else if(result!=0 && !typed){value.value}else{0};
    let usize keep=if(typed){context::as_value_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?}else{16};
    discard propagation::finish_function_with_budget(unit,state,keep,at,deadline,ref mut compile_budget.fuel)?;
    return propagation::emit_return_with_budget(ref mut unit.body,if(typed){94}else if(value.nothing){82}else{8},
        if(typed){keep}else{scalar},at,deadline,ref mut compile_budget.fuel);
}

// This branch always fails compilation. Keep the lexical state from before
// return cleanup and reuse normal lowering only inside the rejected candidate.
fn Result<usize,errors::Error> diagnose_after_return(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,
    usize result,context::Value value,usize at){
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let bindings::Snapshot before=bindings::snapshot(state);
    discard emit_return(compile_budget,unit,state,result,value,at)?;
    discard bindings::select_path_with_budget(unit,state,ref before,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    return diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged);
}
fn Result<usize,errors::Error> diagnose_after_transfer(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,bool leave,usize at){
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let bindings::Snapshot before=bindings::snapshot(state);
    discard looping::transfer_with_budget(unit,state,paths,flow,leave,at,compile_budget.deadline,compile_budget.working,compile_budget)?;
    discard bindings::select_path_with_budget(unit,state,ref before,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    return diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged);
}
fn bool has_statement_tail(ref lexer::State s){return s.kind!=125 && s.kind!=0;}
fn Result<bool,errors::Error> standalone_block(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,
    ref mut context::Join output,bool yields,bool staged,bool diagnose_tail){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;
    discard lexer::punctuation_with_budget(source,s,123,deadline,ref mut compile_budget.fuel)?;
    // Keep the snapshot off recursive parser frames and out of the loop's
    // pending-exit pool. A standalone block needs at most one entry.
    var vec::Vec<bindings::Snapshot> saved=vec::empty<bindings::Snapshot>();
    let usize parent_working=compile_budget.working;
    if(diagnose_tail){
        let usize available=branches::working_after_snapshots(paths,parent_working);
        discard branches::save_with_budget(ref mut saved,state,at,deadline,available,compile_budget)?;
        compile_budget.working=branches::working_after_snapshots(ref saved,parent_working);
    }
    let bool terminal=block(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth+1,staged)?;
    discard lexer::punctuation_with_budget(source,s,125,deadline,ref mut compile_budget.fuel)?;
    if(diagnose_tail && terminal && has_statement_tail(s)){
        discard branches::select_with_budget(unit,state,ref saved,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
    }
    compile_budget.working=parent_working;
    return .ok(terminal);
}
// The caller has restored compiler bindings for diagnostics on a rejected unit.
fn Result<usize,errors::Error> diagnose_unreachable_tail(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged){
    let usize unreachable=s.begin;
    while(s.kind!=125 && s.kind!=0){
        let walk::Outcome statement=walk_statement(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,false)?;
        if(statement.terminal || statement.produced){break;}
    }
    if(s.kind==0){return .err(errors::make(2,s.begin));}
    return .err(errors::make(2,unreachable));
}
fn Result<walk::Outcome,errors::Error> operand_statement(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,bool diagnose_tail){
    let usize at=s.begin;var bool terminal=false;
    let usize deadline=compile_budget.deadline;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    // Only a block can contain the transfer that makes an operand terminal.
    let usize parent=if(diagnose_tail){
        save_control_entry(compile_budget,source,s,state,paths,ref mut entry)?
    }else{compile_budget.working};
    if(word(source,s,b"let") || word(source,s,b"var")){
        terminal=declaration(compile_budget,source,s,unit,state,table,plan,paths,flow,staged)?==64;
    }else if(context::assignment_ahead_with_budget(source,s,deadline,ref mut compile_budget.fuel)?){
        terminal=assignment(compile_budget,source,s,unit,state,table,plan,paths,flow,59,staged)?==256;
    }else if(word(source,s,b"return")){
        state.reads=0;state.writes=0;
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        let usize result=plan.results[f];var context::Value value=context::nothing();
        let usize origin=table.aggregate_results[f] as usize;
        let usize projection=table.aggregate_projections[f];
        if(projection!=0 && word(source,s,b"ref")){
            value=local_borrow(compile_budget,source,s,unit,state,table,plan,paths,flow,result-1,origin>=128,staged)?;
        }else if(origin!=0 && word(source,s,b"ref")){
            discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            if(origin>=128 && !word(source,s,b"mut")){return .err(wrong(at));}
            if(word(source,s,b"mut")){
                if(origin<128){return .err(wrong(at));}
                discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            }
        }
        if(result!=0 && !value.typed && !value.bottom){value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,result-1,1,0,staged)?;}
        else if(result==0 && s.kind!=59){
            value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,0,staged)?;
            if(!value.bottom){return .err(wrong(at));}
        }
        discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
        if(!value.bottom){
            let bool selector=signatures::selector_result(table,f);
            if(projection!=0){
                let usize name=access_name(value);
                if(name>=state.names.count || loan_root(state,name)!=(origin&127)-1 || !value.typed ||
                    value.value>=16 || (origin>=128 && (!state.names.mutable[name] || (value.access!=0 && value.access<128)))){
                    return .err(wrong(at));
                }
                let branches::Projection place=compile_budget.projections[value.value];
                let usize formal=state.bindings[(origin&127)-1] as usize;
                if(formal==0 || place.parent!=formal-1){return .err(wrong(at));}
                if(signatures::index_result(table,f)){
                    if(place.field!=0){return .err(wrong(at));}
                    value=context::scalar(64,place.index);
                }else if(projection==signatures::field_selection()){
                    let usize chosen=field_selector(compile_budget,source,unit,table,place,result-1,at)?;
                    value=context::scalar(64,chosen);
                }else{
                    if(!signatures::same_field_path(source,ref table.context,place.field,projection,deadline,ref mut compile_budget.fuel)?){
                        return .err(wrong(at));
                    }
                    value=context::nothing();
                }
            }else if(origin!=0){
                if(value.binding!=(origin&127)-1 || (origin>=128 && value.access!=0 && value.access<128)){return .err(wrong(at));}
                value=context::nothing();
            }
            let usize abi_result=if(origin==0 || selector){result}else{0};
            if(diagnose_tail && has_statement_tail(s)){
                discard diagnose_after_return(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,abi_result,value,at)?;
            }
            discard emit_return(compile_budget,unit,state,abi_result,value,at)?;
            compile_budget.working=parent;
            return .ok(walk::outcome(true,false));
        }
        terminal=true;
    }else if(word(source,s,b"_")){
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,s,61,deadline,ref mut compile_budget.fuel)?;
        let context::Value value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,0,staged)?;
        discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
        terminal=value.bottom;
        if(!terminal){discard context::discard_value_with_budget(unit,state,value,at,deadline,ref mut compile_budget.fuel)?;}
    }else{
        let bool tail=yields && context::tail_expression(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?;
        let usize exact=if(tail){output.exact}else{64};
        let context::Value value=if(tail && output.borrow!=0){
            loan_initializer(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,output.borrow,depth+1,staged)?
        }else{expression(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,1,if(yields){depth+1}else{0},staged)?};
        terminal=value.bottom;
        if(terminal){
            if(s.kind==59){discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;}
        }else{
            if(yields && s.kind==125 && !value.nothing){
                if(output.borrow!=0){discard publish_loan_arm(compile_budget,source,unit,state,table,output,value,at)?;}
                else{discard context::publish(unit,state,output,value,at,deadline,ref mut compile_budget.fuel)?;}
                compile_budget.working=parent;
                return .ok(walk::outcome(false,true));
            }
            if(!value.nothing){
                if(value.typed && must_use_result(ref unit.catalog,value.exact)){return .err(errors::make(18,at));}
                return .err(wrong(at));
            }
            discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
        }
    }
    if(diagnose_tail && terminal && has_statement_tail(s)){
        discard branches::select_with_budget(unit,state,ref entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
    }
    compile_budget.working=parent;
    return .ok(walk::outcome(terminal,false));
}
fn Result<usize,errors::Error> close_finished_views(ref mut branches::Meter meter,ref u8[] source,
    ref lexer::State next,ref mut values::Program unit,ref mut bindings::State state,
    ref signatures::Table table,usize f,usize first){
    if(next.kind==125 || view_bindings::count(ref state.views)==0){return .ok(0);}
    let usize deadline=meter.deadline;
    let usize at=next.begin;
    var usize row=first;
    while(row<state.names.count){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        let usize encoded=state.views.names[row] as usize;
        if(encoded!=0 && view_bindings::local_roots(ref state.views,encoded-1)!=0){
            if(meter.view_function!=f){
                discard budget::charge(ref mut meter.fuel,64,at)?;
                meter.view_declarations=[0;64];meter.view_function=f;
            }
            let usize declaration=state.names.begins[row]+1;
            if(meter.view_declarations[row]!=declaration){
                let usize last=liveness::last(meter,source,next,source[state.names.begins[row]..state.names.ends[row]],table.body_ends[f],true)?;
                meter.view_declarations[row]=declaration;
                meter.view_last_mentions[row]=if(last==0){liveness::pinned(source)}else{last};
            }
            if(meter.view_last_mentions[row]<=at){
                discard bindings::close_view_with_budget(unit,state,encoded-1,at,deadline,ref mut meter.fuel)?;
            }
        }
        row+=1;
    }
    return .ok(0);
}

fn usize view_iteration_floor(ref looping::State flow){
    return if(flow.depth==0){0}else{flow.frames[flow.depth-1].names};
}
fn Result<bool,errors::Error> scope_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,usize early){
    discard check_depth(compile_budget,depth,s.begin)?;let usize mark=name_count(state);var bool terminal=false;var bool produced=false;
    let usize limit=table.body_ends[f];
    let usize edge=if(depth==0 || yields){0}else{
        liveness::arm(compile_budget,source,s,state,table.arities[f],limit,early)?
    };
    discard liveness::release(compile_budget,source,s,unit,state,edge,limit,false)?;
    while(s.kind!=125){
        let usize at=s.begin;if(terminal || s.kind==0){return .err(errors::make(2,at));}
        if(word(source,s,b"while") || word(source,s,b"for")){
            let bool classic=word(source,s,b"for");
            terminal=control_loop(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,classic,staged,true)?;
            if(terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }else if(word(source,s,b"break") || word(source,s,b"continue")){
            let bool leave=word(source,s,b"break");
            let usize deadline=compile_budget.deadline;
            discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
            if(has_statement_tail(s)){
                discard diagnose_after_transfer(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,false,leave,at)?;
            }
            let usize jumped=looping::transfer_with_budget(unit,state,paths,flow,leave,at,compile_budget.deadline,compile_budget.working,compile_budget)?;terminal=true;
        }
        else if(word(source,s,b"if") && !(yields && context::tail_control(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?)){
            terminal=conditional(compile_budget,source,s,unit,state,table,plan,paths,flow,depth,staged,true)?;
            if(terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }
        else if(word(source,s,b"switch") && !(yields && context::tail_control(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?)){
            terminal=selection(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,staged,true)?;
            if(terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }
        else if(s.kind==123){
            terminal=standalone_block(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,true)?;
        }else{
            let walk::Outcome statement=operand_statement(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,true)?;
            terminal=statement.terminal;
            if(statement.produced){produced=true;break;}
        }
        if(!terminal){
            discard close_finished_views(compile_budget,source,s,unit,state,table,f,mark)?;
            discard liveness::release(compile_budget,source,s,unit,state,edge,limit,false)?;
        }
    }
    if(yields && !terminal && !produced){return .err(wrong(s.begin));}
    if(!terminal){let usize dropped=bindings::leave_scope_with_budget(unit,state,mark,s.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    return .ok(terminal);
}
fn Result<walk::Outcome,errors::Error> walk_statement(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,bool diagnose_tail){
    let usize at=s.begin;var bool terminal=false;
        if(word(source,s,b"while") || word(source,s,b"for")){
            let bool classic=word(source,s,b"for");
            terminal=control_loop(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,classic,staged,diagnose_tail)?;
            if(diagnose_tail && terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }else if(word(source,s,b"break") || word(source,s,b"continue")){
            let bool leave=word(source,s,b"break");
            let usize deadline=compile_budget.deadline;
            discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
            discard lexer::punctuation_with_budget(source,s,59,deadline,ref mut compile_budget.fuel)?;
            if(diagnose_tail && has_statement_tail(s)){
                discard diagnose_after_transfer(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,leave,at)?;
            }
            let usize jumped=looping::transfer_with_budget(unit,state,paths,flow,leave,at,compile_budget.deadline,compile_budget.working,compile_budget)?;terminal=true;
        }
        else if(word(source,s,b"if") && !(yields && context::tail_control(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?)){
            terminal=conditional(compile_budget,source,s,unit,state,table,plan,paths,flow,depth,staged,diagnose_tail)?;
            if(diagnose_tail && terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }
        else if(word(source,s,b"switch") && !(yields && context::tail_control(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?)){
            terminal=selection(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,staged,diagnose_tail)?;
            if(diagnose_tail && terminal && has_statement_tail(s)){
                discard diagnose_unreachable_tail(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged)?;
            }
        }
        else if(s.kind==123){
            terminal=standalone_block(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,diagnose_tail)?;
        }else{
            return operand_statement(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,diagnose_tail);
        }
    return .ok(walk::outcome(terminal,false));
}
fn Result<bool,errors::Error> scope(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize f,usize depth,ref mut context::Join output,bool yields,bool staged,usize early){
    if(!staged || source.len>4096){return scope_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,false,early);}
    let usize limit=table.body_ends[f];
    let usize edge=if(depth==0 || yields){0}else{
        liveness::arm(compile_budget,source,s,state,table.arities[f],limit,early)?
    };
    discard liveness::release(compile_budget,source,s,unit,state,edge,limit,false)?;
    var walk::Scope w=walk::scope(depth,yields);var budget::State meter=budget::empty();
    while(!w.done){let usize allowance=reset_lowering(compile_budget,ref mut meter,s.begin)?;
        if(w.phase==0){discard check_policy_depth(compile_budget,depth,s.begin)?;}
        let bool done=walk::advance_scope(s,name_count(state),ref mut w,ref mut meter)?;
        if(w.request==1){
            let walk::Outcome result=walk_statement(compile_budget,source,s,unit,state,table,plan,paths,flow,f,depth,output,yields,staged,true)?;
            if(!result.terminal && !result.produced){
                discard close_finished_views(compile_budget,source,s,unit,state,table,f,w.mark)?;
                discard liveness::release(compile_budget,source,s,unit,state,edge,limit,false)?;
            }
            let usize resumed=walk::resume_scope(ref mut w,1,result)?;}
        else if(w.request==2){let usize dropped=bindings::leave_scope_with_budget(unit,state,w.mark,s.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
            let usize resumed=walk::resume_scope(ref mut w,2,walk::outcome(false,false))?;}
    }return walk::scope_result(ref w);
}
fn Result<signatures::Table,errors::Error> scan_entry(ref u8[] source,ref mut properties::Catalog catalog,bool input){
    if(input){return signatures::scan_input_values(source,catalog);}
    return signatures::scan_values(source,catalog);
}
fn Result<usize,errors::Error> lower_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut values::Program unit,bool staged,bool input){
    var signatures::Table table=scan_entry(source,ref mut unit.catalog,input)?;
    table.reference_returns=true;
    let usize references=reference_origins::bind_aggregate_results(source,ref mut table,compile_budget.deadline,ref mut compile_budget.fuel)?;
    compile_budget.aggregate_results=references!=0;
    let usize inferred=reference_origins::infer(source,ref mut table)?;
    let functions::Plan plan=functions::prepare(ref unit.catalog,ref table)?;
    unit.body.function_count=table.count;unit.body.entry=table.entry;
    var usize f=0;while(f<table.count){let usize result=plan.results[f];
        let u8 tag=if(signatures::selector_result(ref table,f)){12}else if(result==0 || table.aggregate_results[f]!=0){13}else if(result==66){0}else if(unit.catalog.nodes[result-1].kind==1){unit.catalog.nodes[result-1].first}else{0};
        if(result==66){unit.results[f]=context::byte(16+table.return_slice_inputs[f] as usize);}
        unit.body.return_types[f]=tag;f+=1;
    }
    var bindings::State state=bindings::empty();
    discard bindings::enable_results_with_budget(unit,ref mut state,0,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();var looping::State flow=looping::empty();f=0;
    while(f<table.count){
        if(compile_budget.raw_comparison){
            discard functions::begin(unit,ref mut state,source,ref table,ref plan,f)?;
        }else{
            var usize header_fuel=budget::unlimited();
            discard functions::begin_with_budget(unit,ref mut state,source,ref table,ref plan,f,0,ref mut header_fuel)?;
        }
        var lexer::State cursor=lexer::empty();cursor.cursor=table.bodies[f];let usize first=lexer::next(source,ref mut cursor)?;
        let bool terminal=block(compile_budget,source,ref mut cursor,unit,ref mut state,ref table,ref plan,ref mut paths,ref mut flow,f,0,staged)?;
        if(cursor.begin!=table.body_ends[f]){return .err(errors::make(2,cursor.begin));}
        if(!terminal){if(plan.results[f]!=0){return .err(errors::make(2,cursor.begin));}
            let usize dropped=propagation::finish_function_with_budget(unit,ref mut state,16,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard propagation::emit_return_with_budget(ref mut unit.body,82,0,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
        }
        discard functions::finish_with_budget(unit,ref state,f,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
        f+=1;
    }
    return .ok(position(unit));
}
fn Result<usize,errors::Error> check_policy_depth(ref branches::Meter limits,usize depth,usize at){
    if(limits.depth!=0 && depth>limits.depth){return .err(errors::make(errors::compile_depth_kind(),at));}
    return .ok(0);
}
fn Result<usize,errors::Error> check_depth(ref branches::Meter limits,usize depth,usize at){
    discard check_policy_depth(limits,depth,at)?;
    if(depth>32){return .err(errors::make(4,at));}
    return .ok(0);
}
fn Result<usize,errors::Error> reset_lowering(ref mut branches::Meter compile_budget,ref mut budget::State meter,usize at){
    discard compile_checkpoint(compile_budget.deadline)?;
    return budget::reset_metered(meter,ref mut compile_budget.fuel,at);
}

fn Result<usize,errors::Error> compile_checkpoint(usize deadline){
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(0);
}

fn Result<usize,errors::Error> lower(ref mut branches::Meter compile_budget,ref u8[] source,ref mut values::Program unit,bool staged,bool input,bool allocation_errors){
    discard compile_checkpoint(compile_budget.deadline)?;
    if(!staged || source.len>4096){
        let usize lowered=lower_raw(compile_budget,source,unit,false,input)?;
        discard compile_checkpoint(compile_budget.deadline)?;
        return .ok(lowered);
    }
    var signatures::Table table=signatures::scan_values_metered(source,ref mut unit.catalog,input,compile_budget.deadline,compile_budget.depth,ref mut compile_budget.fuel)?;
    return lower_table(compile_budget,source,unit,ref mut table,allocation_errors,staged);
}
fn Result<usize,errors::Error> lower_table(ref mut branches::Meter compile_budget,ref u8[] source,
    ref mut values::Program unit,ref mut signatures::Table table,bool allocation_errors,bool staged){
    if(allocation_errors){discard context::intern_with_budget(unit,7,0,0,0,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    table.reference_returns=true;
    let usize references=reference_origins::bind_aggregate_results(source,table,compile_budget.deadline,ref mut compile_budget.fuel)?;
    compile_budget.aggregate_results=references!=0;
    discard compile_checkpoint(compile_budget.deadline)?;
    let usize inferred=reference_origins::infer_metered(source,table,compile_budget.deadline,ref mut compile_budget.fuel)?;
    discard compile_checkpoint(compile_budget.deadline)?;
    let functions::Plan plan=functions::prepare_metered(ref unit.catalog,table,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State state=bindings::empty();var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var looping::State flow=looping::empty();var lexer::State cursor=lexer::empty();
    var walk::Program w=walk::program();var budget::State meter=budget::empty();
    while(!w.done){
        discard reset_lowering(compile_budget,ref mut meter,cursor.begin)?;
        let bool done=walk::advance_program(source,unit,table,ref plan,ref mut cursor,ref mut w,ref mut meter)?;
        if(w.request==1){
            discard bindings::enable_results_with_budget(unit,ref mut state,0,compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard walk::resume_program(ref mut w,1,false)?;
        }
        else if(w.request==2){
            discard functions::begin_with_budget(unit,ref mut state,source,table,ref plan,w.row,
                compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard walk::resume_program(ref mut w,2,false)?;
        }
        else if(w.request==3){let bool terminal=block(compile_budget,source,ref mut cursor,unit,ref mut state,table,ref plan,ref mut paths,ref mut flow,w.row,0,staged)?;
            let usize resumed=walk::resume_program(ref mut w,3,terminal)?;}
        else if(w.request==4){
            discard propagation::finish_function_with_budget(unit,ref mut state,16,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard propagation::emit_return_with_budget(ref mut unit.body,82,0,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard walk::resume_program(ref mut w,4,false)?;
        }
        else if(w.request==5){
            discard functions::finish_with_budget(unit,ref state,w.row,cursor.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
            discard walk::resume_program(ref mut w,5,false)?;
        }
    }
    discard compile_checkpoint(compile_budget.deadline)?;
    return .ok(position(unit));
}
pub fn Result<values::Program,errors::Error> compile(ref u8[] source){
    return compile_entry(source,false);
}
pub fn Result<values::Program,errors::Error> compile_input(ref u8[] source){
    return compile_entry(source,true);
}
pub fn Result<values::Program,errors::Error> compile_entry(ref u8[] source,bool input){
    return compile_entry_until(source,input,0);
}
pub fn Result<values::Program,errors::Error> compile_entry_until(ref u8[] source,bool input,usize deadline){
    var usize fuel=budget::unlimited();
    return compile_entry_metered(source,input,deadline,ref mut fuel);
}
pub fn Result<values::Program,errors::Error> compile_entry_metered(ref u8[] source,bool input,usize deadline,ref mut usize fuel){
    return compile_entry_limited(source,input,deadline,0,budget::unlimited(),fuel);
}
pub fn Result<values::Program,errors::Error> compile_entry_limited(ref u8[] source,bool input,usize deadline,
    usize depth,usize working,ref mut usize fuel){
    var usize peak=0;
    return compile_entry_observed(source,input,deadline,depth,working,ref mut peak,fuel);
}
pub fn Result<values::Program,errors::Error> compile_entry_observed(ref u8[] source,bool input,usize deadline,
    usize depth,usize working,ref mut usize peak,ref mut usize fuel){
    var values::Program unit=empty_candidate();
    var branches::Meter compile_budget=branches::meter(deadline,depth,working,*fuel);
    let Result<usize,errors::Error> lowered=lower(ref mut compile_budget,source,ref mut unit,true,input,false);
    *fuel=compile_budget.fuel;
    *peak=working-compile_budget.low;
    return publish_candidate(ref unit,lowered);
}
pub fn Result<values::Program,errors::Error> compile_buffers(ref u8[] source){
    return compile_buffer_entry(source,false);
}
pub fn Result<values::Program,errors::Error> compile_buffer_entry(ref u8[] source,bool input){
    if(source.len>4096){return .err(errors::make(4,4096));}
    var values::Program unit=empty_candidate();
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    let Result<usize,errors::Error> lowered=lower(ref mut meter,source,ref mut unit,true,input,true);
    return publish_candidate(ref unit,lowered);
}
pub fn Result<values::Program,errors::Error> compile_buffer_output(ref u8[] source,bool input){
    var usize fuel=budget::unlimited();
    return compile_buffer_output_limited(source,input,0,0,budget::unlimited(),ref mut fuel);
}
pub fn Result<values::Program,errors::Error> compile_buffer_output_limited(ref u8[] source,bool input,
    usize deadline,usize depth,usize working,ref mut usize fuel){
    if(source.len>4096){return .err(errors::make(4,4096));}
    discard compile_checkpoint(deadline)?;
    discard budget::charge(fuel,source.len,0)?;
    var values::Program unit=empty_candidate();
    var signatures::Table table=signatures::scan_buffer_output(source,ref mut unit.catalog,input,deadline,depth,fuel)?;
    var branches::Meter meter=branches::meter(deadline,depth,working,*fuel);
    let Result<usize,errors::Error> lowered=lower_table(ref mut meter,source,ref mut unit,ref mut table,true,true);
    *fuel=meter.fuel;
    return publish_candidate(ref unit,lowered);
}
pub fn Result<values::Program,errors::Error> compile_project(ref collecting::Prepared input,ref modules::Index index,usize selected,bool has_input,bool allocation_errors){
    let ref u8[] source=collecting::source(index);
    var values::Program unit=empty_candidate();
    {let structs::Table records=structs::scan_scoped(source,ref input.context)?;unit.catalog.records=records.layouts;}
    var signatures::Table table=signatures::scan_index_types(source,ref input.context,index,
        selected,true,true,ref mut unit.catalog)?;
    table.value_input=has_input;
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    let Result<usize,errors::Error> result=lower_table(ref mut meter,source,ref mut unit,ref mut table,allocation_errors,true);
    return publish_candidate(ref unit,result);
}
pub fn Result<values::Program,errors::Error> compile_project_observed(ref collecting::Prepared input,ref modules::Index index,
    usize selected,bool has_input,bool allocation_errors,usize deadline,usize depth,usize working,ref mut usize peak,ref mut usize fuel){
    return compile_project_profile(input,index,selected,has_input,allocation_errors,false,deadline,depth,working,peak,fuel);
}
pub fn Result<values::Program,errors::Error> compile_project_profile(ref collecting::Prepared input,ref modules::Index index,
    usize selected,bool has_input,bool allocation_errors,bool buffer_output,usize deadline,usize depth,usize working,
    ref mut usize peak,ref mut usize fuel){
    let ref u8[] source=collecting::source(index);
    var values::Program unit=empty_candidate();
    {let records=record_scan::scan_scoped_metered(source,ref input.context,deadline,depth,fuel)?;unit.catalog.records=records.layouts;}
    var signatures::Table table=signature_scan::scan_index_values(source,ref input.context,index,selected,has_input,ref mut unit.catalog,deadline,depth,fuel)?;
    if(buffer_output){
        table.buffer_output=true;
        discard signatures::verify_buffer_result(ref table,ref unit.catalog)?;
    }
    var branches::Meter meter=branches::meter(deadline,depth,working,*fuel);
    let result=lower_table(ref mut meter,source,ref mut unit,ref mut table,allocation_errors,true);
    *peak=working-meter.low;*fuel=meter.fuel;
    return publish_candidate(ref unit,result);
}
// Construction scratch must return before recursive control/type lowering.
fn values::Program empty_candidate(){
    return values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
}
// Large success/error result slots are needed only after lowering finishes.
fn Result<values::Program,errors::Error> publish_candidate(ref values::Program unit,Result<usize,errors::Error> lowered){
    return switch(lowered){case .ok(_):{.ok(*unit)}case .err(error):{.err(error)}};
}

// Independent old traversal loops for private regression checks; never retry.
pub fn Result<values::Program,errors::Error> compile_raw(ref u8[] source){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    var branches::Meter compile_budget=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    compile_budget.raw_comparison=true;
    let usize lowered=lower_raw(ref mut compile_budget,source,ref mut unit,false,false)?;return .ok(unit);
}

// Mutated candidates are observable only to private regression checks.
pub fn Result<usize,errors::Error> lower_candidate(ref u8[] source,ref mut values::Program unit,bool staged){
    var branches::Meter compile_budget=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    compile_budget.raw_comparison=!staged;
    return lower(ref mut compile_budget,source,unit,staged,false,false);
}

fn Result<context::Value,errors::Error> expression(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,u8 minimum,usize depth,bool staged){
    if(!staged || source.len>4096){return expression_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,minimum,depth,false);}
    return evaluate(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,minimum,depth,0,staged);
}

fn Result<context::Value,errors::Error> converted(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    if(!staged || source.len>4096){return converted_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    return evaluate(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,1,depth,1,staged);
}

fn Result<context::Value,errors::Error> atom(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    if(!staged || source.len>4096){return atom_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    return evaluate(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,1,depth,2,staged);
}

fn Result<context::Value,errors::Error> primary(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    if(!staged || source.len>4096){return primary_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    return evaluate(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,1,depth,3,staged);
}

// Only the cast half of the existing lexical preflight. Stop at its explicit
// phase-10 boundary before primary-context probing, retaining the old bool.
fn Result<bool,errors::Error> cast_follows(ref mut branches::Meter compile_budget,ref u8[] source,ref lexer::State s){
    var preflight::State w=preflight::begin(*s,1,false);var budget::State meter=budget::empty();
    while(w.phase!=10 || w.waiting){let usize reset=reset_lowering(compile_budget,ref mut meter,s.begin)?;let bool done=preflight::advance(source,ref mut w,ref mut meter)?;}
    return .ok(w.context==0);
}
fn Result<context::Value,errors::Error> evaluate(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,u8 minimum,usize depth,u8 mode,bool staged){
    var evaluation::Scratch scratch=evaluation::scratch();
    return evaluate_inner(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,minimum,depth,mode,staged,ref mut scratch);
}
fn Result<context::Value,errors::Error> evaluate_inner(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,u8 minimum,usize depth,u8 mode,bool staged,ref mut evaluation::Scratch scratch){
    if(!staged || source.len>4096){if(mode==0){return expression_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,minimum,depth,false);}
        if(mode==1){return converted_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
        if(mode==2){return atom_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}return primary_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    var evaluation::State w=evaluation::begin(exact,minimum,depth,mode);
    var evaluation::State[3] parents=[evaluation::begin(64,1,0,0);3];var usize level=0;var budget::State meter=budget::empty();
    var vec::Vec<bindings::Snapshot> receiver_entry=vec::empty<bindings::Snapshot>();
    var vec::Vec<bindings::Snapshot> binary_entry=vec::empty<bindings::Snapshot>();
    let usize parent_working=compile_budget.working;
    while(true){
        if(w.done){let context::Value value=evaluation::prepared(ref w)?;if(level==0){compile_budget.working=parent_working;return .ok(value);}
            level-=1;w=parents[level];let usize resumed=evaluation::resume_value(ref mut w,1,value)?;continue;}
        let usize reset=reset_lowering(compile_budget,ref mut meter,s.begin)?;
        if(w.phase==0 && (w.mode==0 || w.mode==3)){discard check_policy_depth(compile_budget,w.depth,s.begin)?;}
        let bool done=evaluation::advance(source,s,unit,ref mut w,scratch,ref mut meter)?;
        let u8 request=w.request;

        if(request==1){
            if(w.mode==0 && (w.phase==1 || (w.phase==6 && !logical(w.operation)))){
                discard branches::release_with_budget(ref mut binary_entry,0,s.begin,compile_budget.deadline,ref mut compile_budget.fuel)?;
                let usize available=branches::working_after_snapshots(ref receiver_entry,parent_working);
                discard save_binary_entry(compile_budget,source,s,state,paths,ref mut binary_entry,w.minimum,if(w.phase==1){255}else{w.priority},available)?;
            }
            if(w.child_depth==depth && w.child_mode==w.mode+1 && w.mode<3){
                let usize child_exact=w.expected;let u8 child_minimum=w.child_minimum;let u8 child_mode=w.child_mode;
                parents[level]=w;level+=1;w=evaluation::begin(child_exact,child_minimum,depth,child_mode);continue;}
            let context::Value value=evaluate_inner(compile_budget,source,s,unit,state,table,plan,paths,flow,w.expected,w.child_minimum,w.child_depth,w.child_mode,true,scratch)?;
            let usize resumed=evaluation::resume_value(ref mut w,request,value)?;}
        else if(request==22 || request==23){
            let usize type=if(request==22){64}else{check_binary_type(unit,w.left.exact,w.operation,w.at)?};
            let u8 predecessor=if(request==22){0}else{w.operation};
            if(context::precedence(s.kind)>=w.minimum && context::precedence(s.kind)!=0){
                discard check_dead_binary_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref binary_entry,w.exact,type,predecessor,w.minimum,depth,true)?;
            }
            discard evaluation::resume_scalar(ref mut w,request,0)?;
        }
        else if(request==7){
            let bool postfix=context::postfix_receiver(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?;
            let usize available=branches::working_after_snapshots(ref binary_entry,parent_working);
            let bool saved=save_postfix_receiver(compile_budget,source,s,state,paths,ref mut receiver_entry,available)?;
            let usize resumed=evaluation::resume_scalar(ref mut w,request,if(postfix || saved){1}else{0})?;
        }
        else if(request==5 || request==14 || request==15 || request==21){let context::Value value=evaluation_leaf(compile_budget,source,s,unit,state,table,plan,paths,flow,ref w,scratch,ref receiver_entry)?;
            let usize resumed=evaluation::resume_value(ref mut w,request,value)?;}
        else if(request!=0){let usize result=evaluation_ownership(compile_budget,source,s,unit,state,table,plan,paths,flow,ref mut w)?;
            let usize resumed=evaluation::resume_scalar(ref mut w,request,result)?;}
    }
    return .err(errors::make(5,s.begin));
}

fn Result<context::Value,errors::Error> call(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize target,usize at,usize depth,bool staged){
    if(target>=table.count){return .err(wrong(at));}
    let usize outer=compile_budget.shared_arguments;let usize writers=compile_budget.exclusive_arguments;
    let context::Value value=if(!staged || source.len>4096){
        call_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,target,at,depth,false)?
    }else{call_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,target,at,depth,true)?};
    compile_budget.shared_arguments=outer;compile_budget.exclusive_arguments=writers;
    if(!value.bottom){return .ok(value);}
    let usize result=plan.results[target];
    if(result!=0 && result<=unit.catalog.count){
        let u8 kind=unit.catalog.nodes[result-1].kind;
        if(kind==5 || kind==6){return .ok(context::bottom_with_type(result-1));}
    }
    return .ok(context::bottom());
}
fn Result<context::Value,errors::Error> call_staged(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize target,usize at,usize depth,bool staged){
    let usize origin=table.aggregate_results[target] as usize;var context::Value actual=context::nothing();var FieldWrites writes=no_writes();
    var lexer::State start=lexer::empty();var call_work::Arguments w=call_work::arguments(target,at,depth);var budget::State meter=budget::empty();
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    let usize parent=compile_budget.working;
    while(!w.done){let usize reset=reset_lowering(compile_budget,ref mut meter,at)?;let bool done=call_work::advance_arguments(source,s,unit,table,plan,ref mut w,ref mut meter)?;
        let u8 request=w.request;if(request!=0){var context::Value value=w.value;var usize number=0;
            if(request==1){
                if(w.row+1<table.arities[target]){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut entry,true,parent)?;}
                start=lexer::snapshot(s);
                if(scalar_argument(table,target*8+w.row)){value=element_argument(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,depth+1,true,signatures::mutable_aggregate(table,target*8+w.row),ref mut writes,w.row)?;}
                else if(signatures::buffer_borrow(table,target*8+w.row)){
                    let context::Value receiver=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,64,1,depth+1,true)?;
                    value=buffer_actual(compile_budget,unit,state,table,receiver,at)?;
                }
                else{value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,1,depth+1,true)?;}
            }else if(request==2){

                let usize projected=projected_argument(compile_budget,source,state,ref start,s,signatures::shared_aggregate(table,target*8+w.row) || signatures::mutable_aggregate(table,target*8+w.row))?;
            discard check_shared_argument(compile_budget,table,target*8+w.row,state,value,projected,at)?;
            let bool selected=(origin&127)==w.row+1;
            let context::Value loan=prepare_call_loan(compile_budget,source,unit,state,table,ref start,value,projected,target*8+w.row,selected,ref mut writes,w.row,at)?;
            if(selected){actual=loan;}
                number=if(signatures::mutable_aggregate(table,target*8+w.row)){value.value}else{capture_call_argument(compile_budget,unit,state,value,w.exact,at)?};
                discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
            }else if(request==4){
                discard check_dead_call_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,target,w.row+1,at,depth+1,true)?;
            }else{value=source_calls::finish_with_budget(unit,state,table,plan,target,ref w.arguments,ref w.captures,w.row,w.extended,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            let usize resumed=call_work::resume_argument(ref mut w,request,value,number)?;}
    }
    compile_budget.working=parent;
    let context::Value returned=call_work::arguments_result(ref w)?;discard publish_fields(compile_budget,source,unit,state,table,ref writes,at)?;
    return returned_argument(compile_budget,source,unit,state,table,plan,target,actual,returned,at);
}
fn Result<context::Value,errors::Error> constructor(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    if(!staged || source.len>4096){return constructor_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    return constructor_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,true);
}
fn Result<context::Value,errors::Error> constructor_staged(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    var call_work::Constructor w=call_work::constructor(exact,depth);var budget::State meter=budget::empty();
    while(!w.done){let usize reset=reset_lowering(compile_budget,ref mut meter,s.begin)?;let bool done=call_work::advance_constructor(source,s,unit,ref mut w,ref mut meter)?;
        let u8 request=w.request;if(request!=0){var context::Value value=w.value;var usize number=0;
            if(request==1){value=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,w.expected,1,depth+1,true)?;}
            else if(request==2){number=context::intern_with_budget(unit,5,context::byte(value.exact),0,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==3){number=context::as_value_with_budget(unit,state,value,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==4){number=ops::tag_with_budget(unit,state,w.wrapper,w.payload,if(w.some || w.ok){1}else{0},w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else{number=bindings::drop_with_budget(unit,state,w.payload,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            let usize resumed=call_work::resume_constructor(ref mut w,request,value,number)?;}
    }return call_work::constructor_result(ref w);
}

fn Result<usize,errors::Error> check_dead_text_argument(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref values::Program unit,ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref vec::Vec<bindings::Snapshot> paths,ref looping::State flow,ref vec::Vec<bindings::Snapshot> entry,
    usize depth,bool staged){
    let usize at=s.begin;
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<looping::State> loops=vec::empty<looping::State>();
    let usize parent_working=compile_budget.working;
    var vec::Vec<bindings::Snapshot> fork_paths=fork_diagnostic_paths(
        compile_budget,ref mut code,ref mut loops,unit,flow,paths,at,parent_working)?;
    let ref mut values::Program candidate=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut looping::State candidate_flow=vec::at_mut<looping::State>(ref mut loops,0);
    discard bindings::admit_snapshot_copy(at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    var bindings::State candidate_state=*state;
    discard branches::select_with_budget(candidate,ref mut candidate_state,entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let context::Value argument=expression(compile_budget,source,s,candidate,ref mut candidate_state,table,plan,
        ref mut fork_paths,candidate_flow,65,1,depth,staged)?;
    if(!argument.bottom && !view_source::reference(argument)){return .err(wrong(at));}
    compile_budget.working=parent_working;
    return .ok(0);
}

fn Result<context::Value,errors::Error> text_predicate(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged,
    ref mut evaluation::Scratch scratch){
    let usize deadline=compile_budget.deadline;
    let usize at=s.begin;
    discard lexer::word_with_budget(source,s,b"text",deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,58,deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,58,deadline,ref mut compile_budget.fuel)?;
    let bool compare=word(source,s,b"equal");
    discard lexer::word_with_budget(source,s,if(compare){b"equal"}else{b"valid_utf8"},deadline,ref mut compile_budget.fuel)?;
    discard lexer::punctuation_with_budget(source,s,40,deadline,ref mut compile_budget.fuel)?;

    let usize parent=compile_budget.working;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    if(compare){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut entry,true,parent)?;}
    let context::Value first=evaluate_inner(compile_budget,source,s,unit,state,table,plan,paths,flow,65,1,depth+1,0,staged,scratch)?;
    if(!compare){
        discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
        return view_source::validate_utf8(unit,state,first,exact,at,deadline,ref mut compile_budget.fuel);
    }

    discard lexer::punctuation_with_budget(source,s,44,deadline,ref mut compile_budget.fuel)?;
    if(first.bottom){
        discard check_dead_text_argument(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,depth+1,staged)?;
        discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
        let usize type=context::intern_with_budget(unit,1,2,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        compile_budget.working=parent;
        return .ok(context::bottom_with_type(type));
    }
    discard branches::release_with_budget(ref mut entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize left=view_source::capture_with_budget(unit,state,first,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let context::Value right=evaluate_inner(compile_budget,source,s,unit,state,table,plan,paths,flow,65,1,depth+1,0,staged,scratch)?;
    discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    compile_budget.working=parent;
    return view_source::equal(unit,state,left,right,exact,at,deadline,ref mut compile_budget.fuel);
}

fn Result<context::Value,errors::Error> text_predicate_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth){
    var evaluation::Scratch scratch=evaluation::scratch();
    return text_predicate(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false,ref mut scratch);
}

// Keep non-recursive ownership/CFG service temporaries off every live operand
// frame. The raw fast paths above likewise never enter the stateful driver.
fn Result<u8,errors::Error> scoped_buffer_operation(ref u8[] source,ref lexer::State qualified,
    ref signatures::Table table,ref bindings::State state){
    var lexer::State name=lexer::empty();name.cursor=qualified.begin;
    let ref u8[] prefix=source[..qualified.end];
    discard lexer::next(prefix,ref mut name)?;
    let bool full=word(source,ref name,b"brownie");
    if(!full && !word(source,ref name,b"bytes")){return .ok(0);}
    if(scopes::imported(source,ref table.context,name.begin,source[name.begin..name.end])){return .ok(0);}
    if(locals::find(source,ref state.names,name.begin,name.end)!=64){return .err(wrong(name.begin));}
    discard lexer::next(prefix,ref mut name)?;
    discard lexer::punctuation(prefix,ref mut name,58)?;
    discard lexer::punctuation(prefix,ref mut name,58)?;
    if(full){
        discard lexer::word(prefix,ref mut name,b"bytes")?;
        discard lexer::punctuation(prefix,ref mut name,58)?;
        discard lexer::punctuation(prefix,ref mut name,58)?;
    }
    let u8 op=buffers::call_operation(prefix,ref name);
    if(op==0 || name.end!=qualified.end){return .err(wrong(name.begin));}
    return .ok(op);
}
fn Result<context::Value,errors::Error> evaluation_leaf(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,ref evaluation::State w,ref mut evaluation::Scratch scratch,ref vec::Vec<bindings::Snapshot> receiver_entry){
    if(w.request==5){
        if(s.kind==5){
            let usize at=s.begin;let u8 op=scoped_buffer_operation(source,s,table,state)?;
            if(op!=0){
                discard lexer::next_with_budget(source,s,compile_budget.deadline,ref mut compile_budget.fuel)?;
                return buffer_call_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,w.depth,scratch,context::nothing(),op,at);
            }
        }
        if(s.kind==2 && (word(source,s,b"bytes") || word(source,s,b"brownie"))){var lexer::State look=lexer::snapshot(s);let usize peek=lexer::next_with_budget(source,ref mut look,compile_budget.deadline,ref mut compile_budget.fuel)?;
            if(look.kind==58){let usize at=s.begin;return buffer_call_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,w.depth,scratch,context::nothing(),0,at);}}
        if(word(source,s,b"text")){
            var lexer::State look=lexer::snapshot(s);
            discard lexer::next_with_budget(source,ref mut look,compile_budget.deadline,ref mut compile_budget.fuel)?;
            if(look.kind==58){
                return text_predicate(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,w.depth,true,scratch);
            }
        }
        return primary_leaf_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,w.exact,w.depth,true);}
    if(w.request==14){return view_index(compile_budget,source,s,unit,state,table,plan,paths,flow,w.left,w.depth,true,receiver_entry);}
    if(w.request==21){
        if(buffers::has_arguments(w.operation)){
            if(w.left.bottom){
                return terminal_buffer_method(compile_budget,source,s,unit,state,table,plan,paths,flow,receiver_entry,w.operation,w.depth,true);
            }
            return buffer_call_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,64,w.depth,scratch,w.left,w.operation,w.at);
        }
        return finish_buffer_method(compile_budget,unit,state,paths,flow,w.left,w.operation,w.at,true);
    }
    let usize deadline=compile_budget.deadline;
    if(view_source::reference(w.left)){
        return view_source::length_with_budget(source,s,unit,state,w.left,deadline,ref mut compile_budget.fuel);
    }
    if(w.left.exact<context::catalog_count(unit) && context::catalog_node(unit,w.left.exact).kind==3){
        return record_projection(compile_budget,source,s,unit,state,table,w.left);
    }
    return context::predicate(source,s,unit,state,w.left,deadline,ref mut compile_budget.fuel);
}
fn Result<usize,errors::Error> evaluation_ownership(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,ref mut evaluation::State w){
    let usize deadline=compile_budget.deadline;
    let u8 request=w.request;
            let usize result=if(request==6){if(cast_follows(compile_budget,source,s)?){1}else{0}}
                else if(request==8){context::as_scalar_with_budget(unit,state,if(w.phase==7 || w.phase==71){w.child}else{w.left},w.at,compile_budget.deadline,ref mut compile_budget.fuel)?}
                else if(request==9){context::intern_with_budget(unit,1,w.tag,0,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?}
                else if(request==10){w.pending=boolean::begin_with_budget(unit,state,paths,w.operation,w.a,w.at,compile_budget.deadline,compile_budget.working,compile_budget)?;0}
                else if(request==11){boolean::finish(unit,state,paths,flow,w.pending,w.number,w.at,deadline,compile_budget.working,compile_budget)?}
                else if(request==12){boolean::finish_terminal(unit,state,paths,flow,w.pending,w.at,deadline,compile_budget.working,compile_budget)?}
                else if(request==13){if(view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){1}else{0}}
                else if(request==16 || request==20){let usize f=function_id(state);let usize result=if(plan.results[f]==0){64}else{plan.results[f]-1};
                    if(request==20){propagation::terminal(unit,w.left.exact,result,w.at)?}
                    else{w.expanded=propagation::lower_with_budget(unit,state,paths,w.a,result,w.at,deadline,compile_budget.working,compile_budget)?;0}}
                else if(request==17){context::as_value_with_budget(unit,state,w.left,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?}
                else{ops::scalar_read_with_budget(unit,state,w.expanded.payload,true,w.at,deadline,ref mut compile_budget.fuel)?};

    return .ok(result);
}

fn Result<context::Value,errors::Error> primary_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,bool staged){
    discard check_depth(compile_budget,depth,s.begin)?;
    if(word(source,s,b"text")){
        var lexer::State look=lexer::snapshot(s);
        discard lexer::next_with_budget(source,ref mut look,compile_budget.deadline,ref mut compile_budget.fuel)?;
        if(look.kind==58){return text_predicate_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth);}
    }
    return primary_leaf_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,staged);
}

fn Result<context::Value,errors::Error> raw_boolean_finish(ref mut branches::Meter compile_budget,ref mut values::Program unit,ref mut bindings::State state,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,context::Value left,context::Value right,boolean::Pending pending,usize at){
    let usize deadline=compile_budget.deadline;
    if(right.bottom){
        let usize result=boolean::finish_terminal(unit,state,paths,flow,pending,at,deadline,compile_budget.working,compile_budget)?;
        return .ok(context::scalar(left.exact,result));
    }
    let usize b=context::as_scalar_with_budget(unit,state,right,at,deadline,ref mut compile_budget.fuel)?;
    let usize result=boolean::finish(unit,state,paths,flow,pending,b,at,deadline,compile_budget.working,compile_budget)?;
    return .ok(context::scalar(left.exact,result));
}
fn Result<context::Value,errors::Error> raw_binary_finish(ref mut branches::Meter compile_budget,ref mut values::Program unit,ref mut bindings::State state,context::Value left,context::Value right,u8 operation,usize a,usize at){
        let usize b=context::as_scalar_with_budget(unit,state,right,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        if(left.exact!=right.exact || (!types::integer(register_type(unit,a)) && operation!=128 && operation!=129)){
            return .err(wrong(at));
        }
        let usize result=ir::emit(ref mut unit.body,context::opcode(operation),a,b,at)?;
        let usize type=if(operation==128 || operation==129 || operation==60 || operation==62 || operation==130 || operation==131){
            context::intern_with_budget(unit,1,2,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?}else{left.exact};return .ok(context::scalar(type,result));
}
fn Result<context::Value,errors::Error> raw_cast_suffix(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,context::Value input){
    var context::Value value=input;
    while(word(source,s,b"as")){
        let usize at=s.begin;let usize keyword=lexer::next(source,s)?;
        let u8 target=types::parse(source,s)?;
        if(!types::scalar(target)){return .err(wrong(at));}
        // Terminal work was already emitted. Validate every suffix without
        // inventing a register/capture/destination or replaying that work.
        if(value.bottom){value=context::bottom();continue;}
        let usize input=context::as_scalar_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        let usize result=ir::widen(ref mut unit.body,input,target,at)?;
        let usize type=context::intern_with_budget(unit,1,target,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
        value=context::scalar(type,result);
    }
    return .ok(value);
}
fn Result<context::Value,errors::Error> finish_buffer_method(ref mut branches::Meter compile_budget,ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,context::Value receiver,u8 op,usize at,bool staged){
    let buffers::Reference loan=buffers::begin_with_budget(unit,state,receiver,false,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    if(op==106){return view_source::begin_with_budget(unit,state,loan,64,at,compile_budget.deadline,ref mut compile_budget.fuel);}
    if(staged){
        if(op==105){return buffer_copy::finish(unit,state,paths,flow,loan,64,at,compile_budget.deadline,compile_budget.working,compile_budget);}
        return buffers::finish_with_budget(unit,state,op,loan,buffers::none(),0,0,64,at,compile_budget.deadline,ref mut compile_budget.fuel);
    }
    if(op==105){return buffer_copy::finish_raw(unit,state,paths,flow,loan,64,at,compile_budget.deadline,compile_budget.working,compile_budget);}
    return buffers::finish_raw(unit,state,op,loan,buffers::none(),0,0,64,at,compile_budget.deadline,ref mut compile_budget.fuel);
}
fn Result<u8,errors::Error> parse_buffer_method_raw(ref u8[] source,ref mut lexer::State s,bool bottom){
    let usize at=s.begin;
    discard lexer::punctuation(source,s,46)?;
    let u8 op=buffers::method(source,s);
    if(op==0){
        if(!bottom){return .err(wrong(s.begin));}
        discard context::terminal_property(source,s,at)?;
        discard lexer::next(source,s)?;
        return .ok(0);
    }
    discard lexer::next(source,s)?;
    if(bottom && op==99 && s.kind!=40){return .ok(0);}
    discard lexer::punctuation(source,s,40)?;
    if(buffers::has_arguments(op)){return .ok(op);}
    discard lexer::punctuation(source,s,41)?;
    return .ok(op);
}
fn Result<context::Value,errors::Error> terminal_buffer_method(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref values::Program unit,ref bindings::State state,ref signatures::Table table,ref functions::Plan plan,
    ref vec::Vec<bindings::Snapshot> paths,ref looping::State flow,ref vec::Vec<bindings::Snapshot> entry,u8 op,
    usize depth,bool staged){
    let usize deadline=compile_budget.deadline;
    discard check_dead_buffer_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,entry,op,depth+1,staged)?;
    discard lexer::punctuation_with_budget(source,s,41,deadline,ref mut compile_budget.fuel)?;
    return .ok(context::bottom());
}

fn Result<context::Value,errors::Error> raw_postfix_suffix(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,context::Value input,usize depth,bool staged,ref vec::Vec<bindings::Snapshot> receiver_entry){
    let usize deadline=compile_budget.deadline;
    var context::Value value=input;
    while(s.kind==46 || s.kind==63 || s.kind==91){
        if(s.kind==46 && view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){break;}
        if(s.kind==91){value=view_index(compile_budget,source,s,unit,state,table,plan,paths,flow,value,depth,staged,receiver_entry)?;continue;}
        if(s.kind==46 && (value.bottom || buffers::receiver(unit,value))){
            let usize at=s.begin;
            let u8 op=parse_buffer_method_raw(source,s,value.bottom)?;
            if(buffers::has_arguments(op)){
                value=if(value.bottom){
                    terminal_buffer_method(compile_budget,source,s,unit,state,table,plan,paths,flow,receiver_entry,op,depth,false)?
                }else{buffer_other_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,64,depth,false,op,at,value)?};
            }else if(value.bottom){value=context::bottom();}
            else{value=finish_buffer_method(compile_budget,unit,state,paths,flow,value,op,at,false)?;}
            continue;
        }
        if(value.bottom){
            let usize at=s.begin;
            let usize f=function_id(state);
            let usize result=if(plan.results[f]==0){64}else{plan.results[f]-1};
            let usize exact=propagation::terminal(unit,value.exact,result,at)?;
            discard lexer::punctuation(source,s,63)?;
            value=context::bottom_with_type(exact);
            continue;
        }
        if(s.kind==46 && value.exact<context::catalog_count(unit) && context::catalog_node(unit,value.exact).kind==3){value=record_projection(compile_budget,source,s,unit,state,table,value)?;continue;}
        if(s.kind==46){value=if(view_source::reference(value)){view_source::length_raw(source,s,unit,state,value,deadline,ref mut compile_budget.fuel)?}
            else{context::predicate(source,s,unit,state,value,deadline,ref mut compile_budget.fuel)?};}
        else{
            let usize at=s.begin;let usize question=lexer::next(source,s)?;
            if(value.nothing || !value.typed){return .err(wrong(at));}
            let usize f=function_id(state);
            let usize result=if(plan.results[f]==0){64}else{plan.results[f]-1};
            let usize subject=context::as_value_with_budget(unit,state,value,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
            let propagation::Expanded expanded=propagation::lower_with_budget(unit,state,paths,subject,result,at,deadline,compile_budget.working,compile_budget)?;
            if(unit.catalog.nodes[expanded.exact].kind==1){
                let usize read=ops::scalar_read_with_budget(unit,state,expanded.payload,true,at,deadline,ref mut compile_budget.fuel)?;
                value=context::scalar(expanded.exact,read);
            }else{value=context::owned(expanded.exact,expanded.payload);}
        }
    }
    return .ok(value);
}

fn Result<context::Value,errors::Error> buffer_call(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,usize depth,bool staged){
    if(!staged || source.len>4096){return buffer_call_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,false);}
    return buffer_call_root(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth);
}
fn Result<context::Value,errors::Error> buffer_call_staged(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,usize exact,usize depth,ref mut evaluation::Scratch scratch,context::Value receiver,u8 method,usize at){
    var buffer_work::State w=if(method==0){buffer_work::begin(exact,depth,at)}
        else if(receiver.nothing){buffer_work::begin_qualified(exact,depth,at,method)}
        else{buffer_work::begin_method(receiver,method,depth,at)};
    var budget::State meter=budget::empty();
    let usize parent=compile_budget.working;
    var vec::Vec<bindings::Snapshot> operand_entry=vec::empty<bindings::Snapshot>();
    while(!w.done){let usize reset=reset_lowering(compile_budget,ref mut meter,s.begin)?;let bool done=buffer_work::advance(source,s,ref mut w,ref mut meter)?;
        let u8 request=w.request;if(request!=0){var context::Value child=w.child;var usize number=0;
            if(request==1){
                if((w.phase==15 && buffers::has_arguments(w.op)) || (w.phase==26 && w.op==101)){
                    discard save_operand_entry(compile_budget,source,s,state,paths,ref mut operand_entry,true,parent)?;
                }
                child=evaluate_inner(compile_budget,source,s,unit,state,table,plan,paths,flow,w.expected,1,depth+1,0,true,scratch)?;
                if(w.phase==15 && (w.op==106 || buffers::reads_receiver(w.op)) && view_source::reference(child)){
                    if(!buffer_formal(table,state,child)){return .err(wrong(w.at));}
                    if(w.op==106){child=context::expected(child,w.exact,w.at)?;}
                }
                if(!child.bottom){discard branches::release_with_budget(ref mut operand_entry,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            }else if(request==6){
                discard check_dead_scalar_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref operand_entry,depth+1,true,10,false)?;
            }else if(request==12){
                discard check_dead_buffer_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,ref operand_entry,w.op,depth+1,true)?;
            }else{child=buffer_service(compile_budget,source,s,unit,state,paths,flow,ref mut w)?;number=w.number;}
            let usize resumed=buffer_work::resume(ref mut w,request,child,number)?;
        }
    }
    compile_budget.working=parent;
    return buffer_work::prepared(ref w);
}


fn Result<context::Value,errors::Error> buffer_call_root(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,usize depth){
    var evaluation::Scratch scratch=evaluation::scratch();let usize at=s.begin;
    return buffer_call_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,exact,depth,ref mut scratch,context::nothing(),0,at);
}

fn Result<context::Value,errors::Error> view_index(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    context::Value input,usize depth,bool staged,ref vec::Vec<bindings::Snapshot> receiver_entry){
    let usize deadline=compile_budget.deadline;
    if(input.bottom){
        discard lexer::punctuation_with_budget(source,s,91,deadline,ref mut compile_budget.fuel)?;
        if(view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){
            var lexer::State look=lexer::snapshot(s);
            discard lexer::next_with_budget(source,ref mut look,deadline,ref mut compile_budget.fuel)?;
            discard lexer::next_with_budget(source,ref mut look,deadline,ref mut compile_budget.fuel)?;
            if(look.kind==93){
                *s=look;
                discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
                return .ok(context::bottom());
            }
        }
        discard check_dead_scalar_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,receiver_entry,depth+1,staged,12,true)?;
        discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
        return .ok(context::bottom());
    }
    if(input.exact<context::catalog_count(unit) && context::catalog_node(unit,input.exact).kind==2){
        let usize at=s.begin;let properties::Node n=context::catalog_node(unit,input.exact);
        let usize array=context::as_value_with_budget(unit,state,input,at,deadline,ref mut compile_budget.fuel)?;
        discard lexer::next_with_budget(source,s,deadline,ref mut compile_budget.fuel)?;
        let usize index_type=context::intern_with_budget(unit,1,12,0,at,deadline,ref mut compile_budget.fuel)?;
        let context::Value sub=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,index_type,1,depth+1,staged)?;
        discard lexer::punctuation_with_budget(source,s,93,deadline,ref mut compile_budget.fuel)?;
        if(sub.bottom){return .ok(sub);}
        let usize index=context::as_scalar_with_budget(unit,state,sub,at,deadline,ref mut compile_budget.fuel)?;
        let usize result=ops::array_read(unit,state,array,index,n.first,at,deadline,ref mut compile_budget.fuel)?;
        discard bindings::drop_with_budget(unit,state,array,at,deadline,ref mut compile_budget.fuel)?;
        let usize scalar=context::intern_with_budget(unit,1,n.first,0,at,deadline,ref mut compile_budget.fuel)?;
        return .ok(context::scalar(scalar,result));
    }
    if(!staged || source.len>4096){return view_index_raw(compile_budget,source,s,unit,state,table,plan,paths,flow,input,depth,false);}
    return view_index_staged(compile_budget,source,s,unit,state,table,plan,paths,flow,input,depth);
}
fn Result<context::Value,errors::Error> view_index_staged(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,context::Value input,usize depth){
    let usize deadline=compile_budget.deadline;
    var view_work::Index w=view_work::index(input,depth,s.begin);var budget::State meter=budget::empty();
    let usize parent=compile_budget.working;
    var vec::Vec<bindings::Snapshot> saved=vec::empty<bindings::Snapshot>();
    while(!w.done){let usize reset=reset_lowering(compile_budget,ref mut meter,s.begin)?;let bool done=view_work::advance_index(source,s,ref mut w,ref mut meter)?;let u8 request=w.request;
        if(request!=0){var context::Value child=w.child;var usize number=0;
            if(request==1){number=view_source::capture_with_budget(unit,state,input,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==2){number=context::intern_with_budget(unit,1,12,0,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==3){number=if(view_source::range_ahead(source,s,deadline,ref mut compile_budget.fuel)?){1}else{0};}
            else if(request==4){number=ir::integer(ref mut unit.body,0,12,w.at)?;}
            else if(request==5){
                if(w.phase==6){discard save_operand_entry(compile_budget,source,s,state,paths,ref mut saved,false,parent)?;}
                child=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,w.type,1,depth+1,true)?;
            }
            else if(request==6){number=context::as_scalar_with_budget(unit,state,child,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==7){number=view_bindings::scalar_with_budget(unit,ref state.views,110,w.receiver,0,w.at,deadline,ref mut compile_budget.fuel)?;}
            else if(request==9){discard check_dead_scalar_suffix(compile_budget,source,s,unit,state,table,plan,paths,flow,ref saved,depth+1,true,12,false)?;}
            else{child=view_source::indexed_with_budget(unit,state,w.receiver,w.lo,w.hi,w.range,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            let usize resumed=view_work::resume_index(ref mut w,request,child,number)?;
        }
    }
    compile_budget.working=parent;
    return view_work::index_result(ref w);
}

fn Result<context::Value,errors::Error> buffer_service(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,ref mut bindings::State state,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,ref mut buffer_work::State w){
    let u8 request=w.request;var context::Value child=w.child;var usize number=0;
    if(request==2){number=context::intern_with_budget(unit,w.kind,w.tag,0,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==3){w.first=buffers::begin_with_budget(unit,state,child,w.writing,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==4){w.second=buffers::begin_with_budget(unit,state,child,false,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==5){number=context::as_scalar_with_budget(unit,state,child,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==7){number=name_work::local_metered(source,ref state.names,s.begin,s.end,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==8){number=view_source::capture_with_budget(unit,state,child,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==9){child=buffer_copy::finish_view(unit,state,paths,flow,w.number,w.exact,w.at,compile_budget.deadline,compile_budget.working,compile_budget)?;}
            else if(request==11){child=buffers::empty_with_budget(unit,state,w.exact,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else if(request==13){
                // Capture the receiver before evaluating the read index.
                w.view=if(w.op==100){
                    view_source::capture_with_budget(unit,state,child,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?
                }else{child.value};
            }
            else if(w.view!=16){child=borrowed_buffer_scalar(compile_budget,unit,state,w.op,w.view,w.index,w.exact,w.at)?;}
            else if(w.op==105){child=buffer_copy::finish(unit,state,paths,flow,w.first,w.exact,w.at,compile_budget.deadline,compile_budget.working,compile_budget)?;}
            else if(w.op==106){child=view_source::begin_with_budget(unit,state,w.first,w.exact,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
            else{child=buffers::finish_with_budget(unit,state,w.op,w.first,w.second,w.index,w.value,w.exact,w.at,compile_budget.deadline,ref mut compile_budget.fuel)?;}
    w.number=number;return .ok(child);
}
fn Result<context::Value,errors::Error> borrowed_buffer_scalar(ref mut branches::Meter meter,
    ref mut values::Program unit,ref mut bindings::State state,u8 op,usize view,usize index,usize exact,usize at){
    let usize deadline=meter.deadline;
    let context::Value value=if(op==99){
        view_source::length_value(unit,state,view,false,at,deadline,ref mut meter.fuel)?
    }else{view_source::indexed_with_budget(unit,state,view,index,0,false,at,deadline,ref mut meter.fuel)?};
    return context::expected(value,exact,at);
}

fn Result<context::Value,errors::Error> buffer_scalar_raw(ref mut branches::Meter compile_budget,ref u8[] source,ref mut lexer::State s,
    ref mut values::Program unit,ref mut bindings::State state,ref signatures::Table table,
    ref functions::Plan plan,ref mut vec::Vec<bindings::Snapshot> paths,ref mut looping::State flow,
    usize exact,usize depth,bool staged,u8 op,usize at){
    let usize type=context::intern_with_budget(unit,4,0,0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;let bool writing=op!=100;
    let usize prefix=buffers::prefix(source,s,writing)?;
    let usize parent=compile_budget.working;
    var vec::Vec<bindings::Snapshot> entry=vec::empty<bindings::Snapshot>();
    discard save_operand_entry(compile_budget,source,s,state,paths,ref mut entry,true,parent)?;
    let context::Value receiver=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,if(op==100){64}else{type},1,depth+1,staged)?;
    if(receiver.bottom){
        discard lexer::punctuation(source,s,44)?;
        discard check_dead_buffer_arguments(compile_budget,source,s,unit,state,table,plan,paths,flow,ref entry,op,depth+1,staged)?;
        discard lexer::punctuation(source,s,41)?;
        compile_budget.working=parent;return .ok(context::bottom());
    }
    let usize view=if(op==100 && view_source::reference(receiver)){
        if(!buffer_formal(table,state,receiver)){return .err(wrong(at));}
        view_source::capture_with_budget(unit,state,receiver,at,compile_budget.deadline,ref mut compile_budget.fuel)?
    }else{16};
    let buffers::Reference first=if(view==16){
        buffers::begin_with_budget(unit,state,receiver,writing,at,compile_budget.deadline,ref mut compile_budget.fuel)?
    }else{buffers::none()};
    let usize comma=lexer::punctuation(source,s,44)?;
    let usize scalar=context::intern_with_budget(unit,1,if(op==102){10}else{12},0,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let context::Value argument=expression(compile_budget,source,s,unit,state,table,plan,paths,flow,scalar,1,depth+1,staged)?;
    if(argument.bottom){let usize close=lexer::punctuation(source,s,41)?;compile_budget.working=parent;return .ok(context::bottom());}
    let usize register=context::as_scalar_with_budget(unit,state,argument,at,compile_budget.deadline,ref mut compile_budget.fuel)?;
    let usize close=lexer::punctuation(source,s,41)?;
    compile_budget.working=parent;
    if(view!=16){return borrowed_buffer_scalar(compile_budget,unit,state,op,view,register,exact,at);}
    return buffers::finish_raw(unit,state,op,first,buffers::none(),if(op==100){register}else{0},if(op==100){0}else{register},exact,at,compile_budget.deadline,ref mut compile_budget.fuel);
}
