module value_buffer_source;
import value_ir as values;
import value_source_bindings as bindings;
import value_source_context as context;
import value_buffer_source_ops as ops;
import value_source_ops as construction;
import lexer as lexer;
import locals as locals;
import errors as errors;
import value_view_bindings as views;
import metadata_budget as budget;

// Compiler-only argument loans. They never escape into guest values/authority.
pub struct Reference { usize slot; bool temporary; bool writing; usize reads; usize writes; }
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] value){return s.kind==2 && lexer::equal(source[s.begin..s.end],value);}
fn errors::Error wrong(usize at){return errors::make(3,at);}
fn usize bit(usize id){let usize one=1;return one<<id;}
pub fn Reference none(){return Reference{.slot=16,.temporary=false,.writing=false,.reads=0,.writes=0};}
pub fn bool receiver(ref values::Program unit,context::Value value){
    return value.typed && value.exact<context::catalog_count(unit) && context::catalog_node(unit,value.exact).kind==4;
}
pub fn u8 method(ref u8[] source,ref lexer::State s){
    if(word(source,s,b"len")){return 99;}
    if(word(source,s,b"read")){return 100;}
    if(word(source,s,b"write")){return 101;}
    if(word(source,s,b"push")){return 102;}
    if(word(source,s,b"reserve")){return 103;}
    if(word(source,s,b"append")){return 104;}
    if(word(source,s,b"copy")){return 105;}
    if(word(source,s,b"view")){return 106;}
    return 0;
}
pub fn bool reads_receiver(u8 op){return op==99 || op==100;}
pub fn bool has_arguments(u8 op){return op>=100 && op<=104;}
pub fn bool writes_receiver(u8 op){return op>=101 && op<=104;}
pub fn u8 call_operation(ref u8[] source,ref lexer::State s){
    return if(word(source,s,b"empty")){95}else{method(source,s)};
}
pub fn Result<u8,errors::Error> operation(ref u8[] source,ref mut lexer::State s,ref bindings::State state){
    let usize at=s.begin;
    if(locals::find(source,ref state.names,s.begin,s.end)!=64){return .err(wrong(at));}
    if(word(source,s,b"brownie")){
        let usize name=lexer::next(source,s)?;let usize a=lexer::punctuation(source,s,58)?;
        let usize b=lexer::punctuation(source,s,58)?;
    }
    let usize namespace=lexer::word(source,s,b"bytes")?;
    let usize a=lexer::punctuation(source,s,58)?;let usize b=lexer::punctuation(source,s,58)?;
    let u8 op=call_operation(source,s);
    if(op==0){return .err(wrong(s.begin));}let usize name=lexer::next(source,s)?;
    let usize open=lexer::punctuation(source,s,40)?;return .ok(op);
}
pub fn Result<usize,errors::Error> prefix(ref u8[] source,ref mut lexer::State s,bool writing){
    var usize fuel=budget::unlimited();
    return prefix_with_budget(source,s,writing,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> prefix_with_budget(ref u8[] source,ref mut lexer::State s,bool writing,
    usize deadline,ref mut usize fuel){
    let usize at=s.begin;if(!word(source,s,b"ref")){return .err(wrong(at));}
    let usize keyword=lexer::next_with_budget(source,s,deadline,fuel)?;
    if(writing!=word(source,s,b"mut")){return .err(wrong(at));}
    if(writing){let usize modifier=lexer::next_with_budget(source,s,deadline,fuel)?;}return .ok(at);
}
pub fn Result<Reference,errors::Error> begin(ref values::Program unit,ref mut bindings::State state,
    context::Value value,bool writing,usize at){
    var usize fuel=budget::unlimited();
    return begin_with_budget(unit,state,value,writing,at,0,ref mut fuel);
}
pub fn Result<Reference,errors::Error> begin_with_budget(ref values::Program unit,ref mut bindings::State state,
    context::Value value,bool writing,usize at,usize deadline,ref mut usize fuel){
    discard bindings::authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(value.nothing || !value.typed || value.exact>=unit.catalog.count ||
        unit.catalog.nodes[value.exact].kind!=4 || value.value>=state.next ||
        !values::slot(unit,value.value,state.names.function) ||
        values::type_id(unit,value.value)!=value.exact || (state.live&bit(value.value))==0){return .err(wrong(at));}
    if(value.binding!=64){let usize index=value.binding;
        if(index>=state.names.count || state.bindings[index] as usize!=value.value+1 ||
            state.names.registers[index]!=208+value.value || (writing && !state.names.mutable[index])){return .err(wrong(at));}
    }
    let usize mask=bit(value.value);
    if((state.writes&mask)!=0 || (writing && (state.reads&mask)!=0)){return .err(wrong(at));}
    if(writing){
        discard budget::visit(fuel,deadline,at)?;
        discard budget::charge(fuel,15,at)?;
        if(views::pinned(ref state.views,value.value)){return .err(wrong(at));}
    }
    discard budget::visit(fuel,deadline,at)?;
    let Reference result=Reference{.slot=value.value,.temporary=value.binding==64,
        .writing=writing,.reads=state.reads,.writes=state.writes};
    if(writing){state.writes|=mask;}else{state.reads|=mask;}return .ok(result);
}
pub fn Result<usize,errors::Error> end(ref mut bindings::State state,Reference loan,usize at){
    if(state.next>16 || loan.slot>=state.next || state.live>=65536 || state.maybe>=65536 ||
        (state.maybe&state.live)!=0){return .err(wrong(at));}
    let usize present=state.live|state.maybe;
    if((present>>state.next)!=0 || (state.reads&state.writes)!=0 || (loan.reads&loan.writes)!=0 ||
        ((state.reads|state.writes)&state.live)!=(state.reads|state.writes) ||
        ((loan.reads|loan.writes)&state.live)!=(loan.reads|loan.writes)){return .err(wrong(at));}
    let usize mask=bit(loan.slot);
    if(state.reads!=if(loan.writing){loan.reads}else{loan.reads|mask} ||
        state.writes!=if(loan.writing){loan.writes|mask}else{loan.writes} ||
        (state.live&mask)==0){return .err(wrong(at));}
    state.reads=loan.reads;state.writes=loan.writes;return .ok(loan.slot);
}
pub fn Result<context::Value,errors::Error> empty_raw(ref mut values::Program unit,ref mut bindings::State state,
    usize exact,usize at,usize deadline,ref mut usize fuel){
    let usize type=context::intern_with_budget(unit,4,0,0,at,deadline,fuel)?;
    let context::Value expected=context::expected(context::owned(type,0),exact,at)?;
    let usize id=construction::empty_buffer_with_budget(unit,state,type,at,deadline,fuel)?;return .ok(context::owned(type,id));
}
pub fn Result<context::Value,errors::Error> finish_raw(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,Reference first,Reference second,usize index,usize value,usize exact,usize at,usize deadline,ref mut usize fuel){
    if(op==104){let usize ended=end(state,second,at)?;}
    let usize ended=end(state,first,at)?;var context::Value result=context::nothing();
    if(op==99 || op==100){
        let usize type=context::intern_with_budget(unit,1,if(op==99){12}else{10},0,at,deadline,fuel)?;
        let usize register=ops::scalar_with_budget(unit,state,op,first.slot,index,at,deadline,fuel)?;
        result=context::scalar(type,register);
    }else if(op==101){let usize emitted=ops::write_with_budget(unit,state,first.slot,index,value,at,deadline,fuel)?;}
    else{
        let usize success=context::intern_with_budget(unit,1,12,0,at,deadline,fuel)?;
        let usize failure=context::allocation_error(unit,at,deadline,fuel)?;
        let usize type=context::intern_with_budget(unit,6,context::byte(success),context::byte(failure),at,deadline,fuel)?;
        let context::Value expected=context::expected(context::owned(type,0),exact,at)?;
        let usize id=ops::grow_with_budget(unit,state,op,type,first.slot,if(op==104){second.slot}else{value},at,deadline,fuel)?;
        result=context::owned(type,id);
    }
    if(op==112){discard bindings::close_view_with_budget(unit,state,value,at,deadline,fuel)?;}
    if(op==104 && second.temporary){let usize dropped=bindings::drop_with_budget(unit,state,second.slot,at,deadline,fuel)?;}
    if(first.temporary){let usize dropped=bindings::drop_with_budget(unit,state,first.slot,at,deadline,fuel)?;}
    return if(op==99 || op==100){.ok(result)}else{context::expected(result,exact,at)};
}

// Every stage performs one child service; callers pin the ledger until done.
pub struct Finish { context::Value result; Reference first; Reference second; usize exact; usize at; usize type; usize success; usize failure; usize index; usize value; u8 op; u8 phase; u8 request; bool done; }
pub fn Finish finishing(u8 op,Reference first,Reference second,usize index,usize value,usize exact,usize at){return Finish{.result=context::nothing(),.first=first,.second=second,.exact=exact,.at=at,.type=64,.success=64,.failure=64,.index=index,.value=value,.op=op,.phase=0,.request=0,.done=false};}
pub fn Result<context::Value,errors::Error> finish_result(ref Finish w){if(!w.done){return .err(errors::make(5,w.at));}return .ok(w.result);}
pub fn Result<bool,errors::Error> advance_finish(ref mut values::Program unit,ref mut bindings::State state,ref mut Finish w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0 || w.request!=0){return .ok(false);}
    if(!budget::admit(meter,4096,w.at)?){return .ok(false);}w.request=1;return .ok(false);
}
pub fn Result<bool,errors::Error> service_finish(ref mut values::Program unit,ref mut bindings::State state,ref mut Finish w){
    var usize fuel=budget::unlimited();
    return service_finish_with_budget(unit,state,w,0,ref mut fuel);
}
fn Result<bool,errors::Error> service_finish_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref mut Finish w,usize deadline,ref mut usize fuel){
    if(w.done || w.request!=1){return .err(errors::make(5,w.at));}let u8 phase=w.phase;let usize at=w.at;
    if(phase==0){if(w.op==95){w.type=context::intern_with_budget(unit,4,0,0,at,deadline,fuel)?;w.phase=1;w.request=0;return .ok(false);}if(w.op==104){let usize ended=end(state,w.second,at)?;}w.phase=2;w.request=0;return .ok(false);}
    if(phase==1){let context::Value checked=context::expected(context::owned(w.type,0),w.exact,at)?;w.phase=10;w.request=0;return .ok(false);}
    if(phase==2){let usize ended=end(state,w.first,at)?;w.phase=3;w.request=0;return .ok(false);}
    if(phase==3){if(w.op==99 || w.op==100){w.type=context::intern_with_budget(unit,1,if(w.op==99){12}else{10},0,at,deadline,fuel)?;w.phase=4;}
        else if(w.op==101){let usize emitted=ops::write_with_budget(unit,state,w.first.slot,w.index,w.value,at,deadline,fuel)?;w.phase=8;}
        else{w.success=context::intern_with_budget(unit,1,12,0,at,deadline,fuel)?;w.phase=5;}w.request=0;return .ok(false);}
    if(phase==4){let usize reg=ops::scalar_with_budget(unit,state,w.op,w.first.slot,w.index,at,deadline,fuel)?;w.result=context::scalar(w.type,reg);w.phase=8;w.request=0;return .ok(false);}
    if(phase==5){w.failure=context::allocation_error(unit,at,deadline,fuel)?;w.phase=6;w.request=0;return .ok(false);}
    if(phase==6){w.type=context::intern_with_budget(unit,6,context::byte(w.success),context::byte(w.failure),at,deadline,fuel)?;w.phase=7;w.request=0;return .ok(false);}
    if(phase==7){let context::Value checked=context::expected(context::owned(w.type,0),w.exact,at)?;w.phase=11;w.request=0;return .ok(false);}
    if(phase==10){let usize id=construction::empty_buffer_with_budget(unit,state,w.type,at,deadline,fuel)?;w.result=context::owned(w.type,id);w.done=true;w.request=0;return .ok(true);}
    if(phase==11){let usize id=ops::grow_with_budget(unit,state,w.op,w.type,w.first.slot,if(w.op==104){w.second.slot}else{w.value},at,deadline,fuel)?;w.result=context::owned(w.type,id);w.phase=8;w.request=0;return .ok(false);}
    if(phase==8){
        if(w.op==112){discard bindings::close_view_with_budget(unit,state,w.value,at,deadline,fuel)?;}
        if(w.op==104 && w.second.temporary){discard bindings::drop_with_budget(unit,state,w.second.slot,at,deadline,fuel)?;}
        w.phase=9;w.request=0;return .ok(false);
    }
    if(phase==9){if(w.first.temporary){let usize dropped=bindings::drop_with_budget(unit,state,w.first.slot,at,deadline,fuel)?;}w.phase=12;w.request=0;return .ok(false);}
    if(phase==12){if(w.op!=99 && w.op!=100){w.result=context::expected(w.result,w.exact,at)?;}w.done=true;w.request=0;return .ok(true);}return .err(errors::make(5,at));
}
fn Result<context::Value,errors::Error> drain(ref mut values::Program unit,ref mut bindings::State state,
    ref mut Finish w,usize deadline,ref mut usize fuel){
    var budget::State meter=budget::empty();
    while(!w.done){
        discard budget::prepay_until(fuel,deadline,w.at)?;
        discard budget::reset(ref mut meter,w.at)?;
        discard advance_finish(unit,state,w,ref mut meter)?;
        if(w.request!=0){discard service_finish_with_budget(unit,state,w,deadline,fuel)?;}
    }
    return finish_result(w);
}
pub fn Result<context::Value,errors::Error> empty(ref mut values::Program unit,ref mut bindings::State state,
    usize exact,usize at){
    var usize fuel=budget::unlimited();
    return empty_with_budget(unit,state,exact,at,0,ref mut fuel);
}
pub fn Result<context::Value,errors::Error> empty_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    usize exact,usize at,usize deadline,ref mut usize fuel){
    return finish_with_budget(unit,state,95,none(),none(),0,0,exact,at,deadline,fuel);
}
pub fn Result<context::Value,errors::Error> finish_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,Reference first,Reference second,usize index,usize value,usize exact,usize at,usize deadline,ref mut usize fuel){
    var Finish w=finishing(op,first,second,index,value,exact,at);
    return drain(unit,state,ref mut w,deadline,fuel);
}
