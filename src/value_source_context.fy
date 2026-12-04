module value_source_context;
import value_ir as values;
import value_properties as properties;
import value_source_properties as source_properties;
import value_intern_work as interning;
import value_source_bindings as bindings;
import value_source_ops as ops;
import value_view_bindings as views;
import lexer as lexer;
import value_probe_work as probes;
import locals as locals;
import ir as ir;
import errors as errors;
import metadata_budget as budget;
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] name){return s.kind==2 && lexer::equal(source[s.begin..s.end],name);}
fn errors::Error wrong(usize at){return errors::make(3,at);}

pub struct Value { usize exact; usize value; bool typed; bool nothing; bool bottom; usize binding; usize access; }
pub fn Value scalar(usize exact,usize value){return Value{.exact=exact,.value=value,.typed=false,.nothing=false,.bottom=false,.binding=64,.access=0};}
pub fn Value owned(usize exact,usize value){return Value{.exact=exact,.value=value,.typed=true,.nothing=false,.bottom=false,.binding=64,.access=0};}
// Bottom has no value, binding, owner or destination. It is not a void call.
pub fn Value bottom(){return bottom_with_type(64);}
// An established type is available for diagnostics only.
pub fn Value bottom_with_type(usize exact){return Value{.exact=exact,.value=256,.typed=false,.nothing=false,.bottom=true,.binding=64,.access=0};}
pub fn Value nothing(){return Value{.exact=64,.value=256,.typed=false,.nothing=true,.bottom=false,.binding=64,.access=0};}

// A bottom receiver supplies no type or value. Admit only a plain property
// already supported by the value compiler.
pub fn Result<usize,errors::Error> terminal_property(ref u8[] source,ref lexer::State s,usize at){
    if(s.kind!=2){return .err(errors::make(2,s.begin));}
    if(!word(source,s,b"len") && !word(source,s,b"is_some") &&
        !word(source,s,b"is_none") && !word(source,s,b"is_ok") &&
        !word(source,s,b"is_err")){return .err(wrong(at));}
    return .ok(0);
}

pub fn u8 byte(usize value){var u8 b=0;var usize i=0;while(i<value){b+=1;i+=1;}return b;}
// The public Buffer compiler seeds AllocError before body lowering. Legacy
// native callers keep their u8 contract unless they explicitly name the type.
pub fn Result<usize,errors::Error> allocation_error(ref mut values::Program unit,usize at,usize deadline,ref mut usize fuel){
    var usize i=0;while(i<unit.catalog.count){discard budget::visit(fuel,deadline,at)?;
        if(unit.catalog.nodes[i].kind==7){return .ok(i);}i+=1;}
    return intern_with_budget(unit,1,10,0,at,deadline,fuel);
}
pub fn Result<usize,errors::Error> intern(ref mut values::Program unit,u8 kind,u8 first,u8 second,usize at){
    var usize fuel=budget::unlimited();
    return intern_with_budget(unit,kind,first,second,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> intern_with_budget(ref mut values::Program unit,u8 kind,u8 first,u8 second,
    usize at,usize deadline,ref mut usize fuel){
    return interning::intern(ref mut unit.catalog,kind,first,second,at,deadline,fuel);
}

// Raw comparison keeps the original provisional append and rollback.
pub fn Result<usize,errors::Error> intern_raw(ref mut values::Program unit,u8 kind,u8 first,u8 second,
    usize at,usize deadline,ref mut usize fuel){
    let usize count=unit.catalog.count;
    if(count>64){return .err(wrong(at));}
    var usize i=0;
    while(i<count){
        discard budget::visit(fuel,deadline,at)?;
        let properties::Node node=unit.catalog.nodes[i];
        if(node.kind==kind && node.first==first && node.second==second && node.extent==0){return .ok(i);}
        i+=1;
    }
    if(count==64){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    let properties::Node previous=unit.catalog.nodes[count];
    unit.catalog.nodes[count]=properties::Node{.kind=kind,.first=first,.second=second,.extent=0};
    unit.catalog.count=count+1;
    let Result<usize,errors::Error> checked=validate_intern(ref unit.catalog,at,deadline,fuel);
    return switch(checked){
        case .ok(_):{.ok(count)}
        case .err(e):{unit.catalog.count=count;unit.catalog.nodes[count]=previous;.err(e)}
    };
}
fn Result<usize,errors::Error> validate_intern(ref properties::Catalog catalog,usize at,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){
        if(!properties::inspect(catalog).is_ok){return .err(wrong(at));}
        return .ok(0);
    }
    discard source_properties::inspect_with_budget(catalog,at,deadline,fuel)?;
    return budget::visit(fuel,deadline,at);
}

pub fn Result<Value,errors::Error> expected(Value value,usize exact,usize at){
    if(value.bottom){return .ok(value);}
    if((value.nothing && exact!=64) || (exact!=64 && value.exact!=exact)){return .err(wrong(at));}return .ok(value);
}
pub fn Result<usize,errors::Error> capture_raw(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){
    if(value.bottom){return .err(wrong(at));}
    if(value.exact==65){
        let usize roots=views::roots(ref state.views,value.value,at)?;
        if(value.binding==64){return .ok(value.value);}
        if(value.binding>=state.names.count || state.views.names[value.binding] as usize!=value.value+1){return .err(wrong(at));}
        return views::alias(unit,ref mut state.views,value.value,at);
    }
    if(value.binding==64){return .ok(value.value);}
    let usize to=bindings::allocate(unit,state,value.exact,at)?;
    return bindings::use_binding(unit,state,value.binding,to,at);
}
pub fn Result<usize,errors::Error> as_scalar_raw(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){
    if(value.bottom || value.nothing || value.exact>=unit.catalog.count || unit.catalog.nodes[value.exact].kind!=1){return .err(wrong(at));}
    if(!value.typed){return .ok(value.value);}
    let usize id=capture_raw(unit,state,value,at)?;
    let usize result=ops::scalar_read(unit,state,id,at)?;
    let usize dropped=bindings::drop(unit,state,id,at)?;return .ok(result);
}
pub fn Result<usize,errors::Error> as_value_raw(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){
    if(value.bottom || value.nothing || value.exact==65){return .err(wrong(at));}if(value.typed){return capture_raw(unit,state,value,at);}
    return ops::scalar_value(unit,state,value.value,value.exact,at);
}
pub fn Result<usize,errors::Error> discard_value_raw(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){
    if(value.bottom || value.nothing){return .err(wrong(at));}
    if(value.exact==65){
        if(value.binding==64){return bindings::close_view(unit,state,value.value,at);}
        let usize roots=views::roots(ref state.views,value.value,at)?;return .ok(0);
    }
    if(value.typed){let usize id=capture_raw(unit,state,value,at)?;
        let usize handled=bindings::handle(unit,state,id,at)?;return bindings::drop(unit,state,id,at);}return .ok(0);
}
pub fn u8 precedence(u8 kind){
    return if(kind==133){1}else if(kind==132){2}else if(kind==124){3}else if(kind==94){4}else if(kind==38){5}
        else if(kind==128 || kind==129){6}else if(kind==60 || kind==62 || kind==130 || kind==131){7}
        else if(kind==134 || kind==135){8}else if(kind==43 || kind==45){9}
        else if(kind==42 || kind==47 || kind==37){10}else{0};
}
pub fn Result<bool,errors::Error> postfix_receiver_raw(ref u8[] source,ref lexer::State cursor){
    if(cursor.kind==91){return .ok(false);}
    var lexer::State look=lexer::snapshot(cursor);var usize parens=0;var usize braces=0;var bool started=false;var bool control=false;
    while(look.kind!=0){
        if(parens==0 && braces==0){
            if(word(source,ref look,b"if") || word(source,ref look,b"switch")){control=true;}
            if(look.kind==63){return .ok(true);}
            if(look.kind==46 && started){let usize dot=lexer::next(source,ref mut look)?;
                if(look.kind==46){return .ok(false);}
                if(word(source,ref look,b"len") || word(source,ref look,b"is_some") || word(source,ref look,b"is_none") ||
                    word(source,ref look,b"is_ok") || word(source,ref look,b"is_err")){return .ok(true);}
                continue;
            }
            if(look.kind==91 && started){return .ok(true);}
            if(look.kind==59 || look.kind==44 || look.kind==41 || look.kind==125 || look.kind==93 || (look.kind==123 && !control)){return .ok(false);}
            if(started && precedence(look.kind)!=0){return .ok(false);}
        }
        if(look.kind==123){braces+=1;}else if(look.kind==125){if(braces==0){return .ok(false);}braces-=1;}
        if(look.kind==40){parens+=1;}else if(look.kind==41){if(parens==0){return .ok(false);}parens-=1;}
        started=true;let usize next=lexer::next(source,ref mut look)?;
    }return .ok(false);
}
pub fn u8 compound(u8 token){
    return if(token==136){2}else if(token==137){3}else if(token==138){4}else if(token==139){5}
        else if(token==140){6}else if(token==141){31}else if(token==142){32}
        else if(token==143){28}else if(token==144){29}else{30};
}

// Distinguish a final control expression from earlier statement control inside
// a value arm. Only lexical lookahead is performed; the real parser emits once.
pub fn Result<bool,errors::Error> tail_control_raw(ref u8[] source,ref lexer::State cursor){
    var lexer::State look=lexer::snapshot(cursor);var usize parens=0;var usize braces=0;
    var bool body=false;
    while(look.kind!=0){
        if(look.kind==40){parens+=1;}else if(look.kind==41 && parens!=0){parens-=1;}
        if(look.kind==123 && (body || parens==0)){braces+=1;body=true;}
        else if(look.kind==125 && body){
            braces-=1;
            if(braces==0){
                let usize next=lexer::next(source,ref mut look)?;
                if(word(source,ref look,b"else")){body=false;continue;}
                return .ok(look.kind==125 || look.kind==41 || look.kind==44 || look.kind==93 ||
                    look.kind==46 || look.kind==63 || word(source,ref look,b"as") || precedence(look.kind)!=0);
            }
        }
        let usize next=lexer::next(source,ref mut look)?;
    }return .ok(false);
}

// Earlier void calls are statements and must not inherit the arm's value type.
pub fn Result<bool,errors::Error> tail_expression_raw(ref u8[] source,ref lexer::State cursor){
    var lexer::State look=lexer::snapshot(cursor);var usize parens=0;var usize braces=0;
    while(look.kind!=0){
        if(parens==0 && braces==0){
            if(look.kind==59){return .ok(false);}if(look.kind==125){return .ok(true);}
        }
        if(look.kind==40){parens+=1;}else if(look.kind==41){if(parens==0){return .ok(false);}parens-=1;}
        if(look.kind==123){braces+=1;}else if(look.kind==125){if(braces==0){return .ok(false);}braces-=1;}
        let usize next=lexer::next(source,ref mut look)?;
    }return .ok(false);
}

pub struct Join {
    usize exact; usize destination; bool have; usize access; usize root;
    usize borrow; usize scope; usize parent; usize field; usize selector;
}

pub fn u8 opcode(u8 kind){
    return if(kind==134){31}else if(kind==135){32}else if(kind==38){28}else if(kind==94){29}else if(kind==124){30}
        else if(kind==128){11}else if(kind==129){12}else if(kind==60){13}else if(kind==130){14}
        else if(kind==62){15}else if(kind==131){16}else if(kind==43){2}else if(kind==45){3}
        else if(kind==42){4}else if(kind==47){5}else{6};
}

pub fn Result<Value,errors::Error> buffer(ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,usize exact){
    let usize at=s.begin;
    if(word(source,s,b"brownie")){
        let usize a=lexer::next(source,s)?;let usize b=lexer::punctuation(source,s,58)?;
        let usize c=lexer::punctuation(source,s,58)?;
    }
    let usize bytes=lexer::word(source,s,b"bytes")?;
    let usize a=lexer::punctuation(source,s,58)?;let usize b=lexer::punctuation(source,s,58)?;
    let usize name=lexer::word(source,s,b"empty")?;
    let usize open=lexer::punctuation(source,s,40)?;let usize close=lexer::punctuation(source,s,41)?;
    let usize type=intern(unit,4,0,0,at)?;
    let Value result=expected(owned(type,0),exact,at)?;
    let usize id=ops::empty_buffer(unit,state,type,at)?;return .ok(owned(type,id));
}

pub fn Result<Value,errors::Error> predicate(ref u8[] source,ref mut lexer::State s,ref mut values::Program unit,
    ref mut bindings::State state,Value value,usize deadline,ref mut usize fuel){
    let usize at=s.begin;let usize dot=lexer::next_with_budget(source,s,deadline,fuel)?;
    if(s.kind!=2){return .err(errors::make(2,s.begin));}
    if(!value.typed || value.nothing || value.exact>=unit.catalog.count){return .err(wrong(at));}
    let u8 kind=unit.catalog.nodes[value.exact].kind;
    let bool positive=word(source,s,if(kind==5){b"is_some"}else{b"is_ok"});
    let bool negative=word(source,s,if(kind==5){b"is_none"}else{b"is_err"});
    if((kind!=5 && kind!=6) || (!positive && !negative)){return .err(wrong(at));}
    let usize name=lexer::next_with_budget(source,s,deadline,fuel)?;
    let usize result=ops::tag_test_with_budget(unit,state,value.value,if(positive){1}else{0},at,deadline,fuel)?;
    if(value.binding==64){let usize dropped=bindings::drop_with_budget(unit,state,value.value,at,deadline,fuel)?;}
    let usize boolean=intern_with_budget(unit,1,2,0,at,deadline,fuel)?;return .ok(scalar(boolean,result));
}

pub fn Result<bool,errors::Error> assignment_ahead_raw(ref u8[] source,ref lexer::State s){
    var usize fuel=budget::unlimited();
    return assignment_ahead_with_budget(source,s,0,ref mut fuel);
}
pub fn Result<bool,errors::Error> assignment_ahead_with_budget(ref u8[] source,ref lexer::State s,
    usize deadline,ref mut usize fuel){
    if(s.kind!=2 || word(source,s,b"_")){return .ok(false);}
    var lexer::State look=lexer::snapshot(s);
    discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
    while(look.kind==46){
        discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
        if(look.kind!=2){return .ok(false);}
        discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
    }
    if(look.kind==91){
        var usize depth=1;
        while(depth!=0){
            discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
            if(look.kind==0){return .ok(false);}
            if(look.kind==91){depth+=1;}else if(look.kind==93){depth-=1;}
        }
        discard lexer::next_with_budget(source,ref mut look,deadline,fuel)?;
    }
    return .ok(look.kind==61 || (look.kind>=136 && look.kind<=145));
}

pub fn Result<bool,errors::Error> condition_has_block(ref u8[] source,ref lexer::State start,
    usize deadline,ref mut usize fuel){
    var lexer::State look=lexer::snapshot(start);
    var usize parens=0;
    while(look.kind!=0 && look.kind!=59){
        if(look.kind==123){return .ok(true);}
        if(look.kind==125){return .ok(false);}
        if(look.kind==40){parens+=1;}
        if(look.kind==41){if(parens==0){return .ok(false);}parens-=1;}
        if(!lexer::next_advisory(source,ref mut look,deadline,fuel)?){return .ok(false);}
    }
    return .ok(false);
}

pub fn Join joining(usize exact){return Join{.exact=exact,.destination=128,.have=false,.access=0,.root=64,
    .borrow=0,.scope=0,.parent=16,.field=0,.selector=128};}

pub fn Result<usize,errors::Error> publish(ref mut values::Program unit,ref mut bindings::State state,
    ref mut Join output,Value value,usize at,usize deadline,ref mut usize fuel){
    if(value.bottom){return .err(wrong(at));}
    if(value.access!=0 || output.access!=0){
        if(value.access==0 || (output.exact!=64 && output.exact!=value.exact) ||
            (output.have && (output.access!=value.access || output.root!=value.binding || output.destination!=value.value))){return .err(wrong(at));}
        output.have=true;output.exact=value.exact;output.access=value.access;
        output.root=value.binding;output.destination=value.value;
        return .ok(value.value);
    }
    if(!value.nothing && value.exact==65 && (output.exact==64 || output.exact==65)){
        if(!output.have){output.destination=views::reserve_with_budget(unit,ref mut state.views,at,deadline,fuel)?;
            output.exact=65;output.have=true;}
        let usize id=bindings::capture_view_with_budget(unit,state,value.value,value.binding,at,deadline,fuel)?;
        return views::move_to_with_budget(unit,ref mut state.views,id,output.destination,at,deadline,fuel);
    }
    if(value.nothing || value.exact>=unit.catalog.count ||
        (output.exact!=64 && value.exact!=output.exact)){return .err(wrong(at));}
    let bool scalar=unit.catalog.nodes[value.exact].kind==1;
    let u8 tag=unit.catalog.nodes[value.exact].first;
    if(!output.have){
        output.destination=if(scalar){ir::slot(ref mut unit.body,tag,at)?}
            else{bindings::allocate_with_budget(unit,state,value.exact,at,deadline,fuel)?};
        output.exact=value.exact;output.have=true;
    }
    if(scalar){let usize reg=as_scalar_with_budget(unit,state,value,at,deadline,fuel)?;
        return ir::raw(ref mut unit.body,18,output.destination,reg,0,at);
    }
    if(value.binding!=64){return bindings::use_binding_with_budget(unit,state,value.binding,output.destination,at,deadline,fuel);}
    let usize id=as_value(unit,state,value,at)?;
    return bindings::move_value_with_budget(unit,state,output.destination,id,at,deadline,fuel);
}

pub fn Result<Value,errors::Error> joined(ref mut values::Program unit,ref mut bindings::State state,
    ref Join output,usize at,usize deadline,ref mut usize fuel){
    if(!output.have){return .err(wrong(at));}
    if(output.access!=0){
        if(output.root>=state.names.count || (output.access-1)%64>=state.names.count ||
            state.bindings[output.root] as usize!=output.destination+1){return .err(wrong(at));}
        return .ok(Value{.exact=output.exact,.value=output.destination,.typed=true,.nothing=false,.bottom=false,.binding=output.root,.access=output.access});
    }
    if(output.exact==65){
        let usize roots=views::roots(ref state.views,output.destination,at)?;
        let usize released=views::unreserve_with_budget(ref mut state.views,output.destination,at,deadline,fuel)?;
        return .ok(Value{.exact=65,.value=output.destination,.typed=false,.nothing=false,.bottom=false,.binding=64,.access=0});
    }
    if(unit.catalog.nodes[output.exact].kind==1){
        let usize reg=ir::emit(ref mut unit.body,17,output.destination,0,at)?;
        return .ok(scalar(output.exact,reg));
    }
    return .ok(owned(output.exact,output.destination));
}

fn u8 register_type(ref values::Program unit,usize index){let ref ir::Program body=ref unit.body;return body.types[index];}

pub fn Result<bool,errors::Error> postfix_receiver(ref u8[] source,ref lexer::State cursor,
    usize deadline,ref mut usize fuel){
    if(deadline!=0 || *fuel!=budget::unlimited()){return .ok(probes::prepare_metered(source,cursor,0,deadline,fuel)?==1);}
    if(source.len>4096){return postfix_receiver_raw(source,cursor);}return .ok(probes::prepare(source,cursor,0,0)?==1);
}

pub fn Result<bool,errors::Error> tail_control(ref u8[] source,ref lexer::State cursor,
    usize deadline,ref mut usize fuel){
    if(deadline!=0 || *fuel!=budget::unlimited()){return .ok(probes::prepare_metered(source,cursor,1,deadline,fuel)?==1);}
    if(source.len>4096){return tail_control_raw(source,cursor);}return .ok(probes::prepare(source,cursor,1,0)?==1);
}

pub fn Result<bool,errors::Error> tail_expression(ref u8[] source,ref lexer::State cursor,
    usize deadline,ref mut usize fuel){
    if(deadline!=0 || *fuel!=budget::unlimited()){return .ok(probes::prepare_metered(source,cursor,2,deadline,fuel)?==1);}
    if(source.len>4096){return tail_expression_raw(source,cursor);}return .ok(probes::prepare(source,cursor,2,0)?==1);
}

pub fn Result<bool,errors::Error> assignment_ahead(ref u8[] source,ref lexer::State cursor){
    if(source.len>4096){return assignment_ahead_raw(source,cursor);}return .ok(probes::prepare(source,cursor,3,0)?==1);
}

// Capture/scalar/value/discard composition, modes 0..3. Child actions execute
// once outside parent stages; common authentication and catalog proof already
// have their own bounded continuations. No preflight grants deferred authority.
pub struct Capture { Value input; usize at; usize result; usize captured; usize scalar; u8 mode; u8 phase; u8 request; bool done; }
pub fn Capture capturing(Value input,usize at,u8 mode){return Capture{.input=input,.at=at,.result=0,.captured=0,.scalar=0,.mode=mode,.phase=0,.request=0,.done=false};}
pub fn Result<usize,errors::Error> capture_result(ref Capture w){if(!w.done){return .err(errors::make(5,w.at));}return .ok(w.result);}
pub fn Result<usize,errors::Error> resume_capture(ref mut Capture w,u8 request,usize result){
    if(w.done || request==0 || request!=w.request){return .err(errors::make(5,w.at));}w.request=0;w.result=result;return .ok(result);}
fn Result<bool,errors::Error> capture_ask(ref mut Capture w,u8 request,u8 phase){w.request=request;w.phase=phase;return .ok(false);}
pub fn Result<bool,errors::Error> advance_capture(ref values::Program unit,ref bindings::State state,ref mut Capture w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0 || w.request!=0){return .ok(false);}if(!budget::admit(meter,4096,w.at)?){return .ok(false);}
    let Value value=w.input;let u8 phase=w.phase;
    if(phase==0){if(value.bottom || (w.mode!=0 && value.nothing)){return .err(wrong(w.at));}
        if(w.mode==0){if(value.exact==65){return capture_ask(w,6,10);}if(value.binding==64){w.result=value.value;w.done=true;return .ok(true);}return capture_ask(w,9,11);}
        if(w.mode==1){if(value.exact>=unit.catalog.count || unit.catalog.nodes[value.exact].kind!=1){return .err(wrong(w.at));}
            if(!value.typed){w.result=value.value;w.done=true;return .ok(true);}return capture_ask(w,1,20);}
        if(w.mode==2){if(value.exact==65){return .err(wrong(w.at));}if(value.typed){return capture_ask(w,1,30);}return capture_ask(w,4,30);}
        if(w.mode==3){if(value.exact==65){if(value.binding==64){return capture_ask(w,5,30);}return capture_ask(w,6,31);}
            if(value.typed){return capture_ask(w,1,40);}w.result=0;w.done=true;return .ok(true);}return .err(errors::make(5,w.at));}
    if(phase==10){if(value.binding==64){w.result=value.value;w.done=true;return .ok(true);}
        if(value.binding>=state.names.count || state.views.names[value.binding] as usize!=value.value+1){return .err(wrong(w.at));}return capture_ask(w,8,30);}
    if(phase==11){w.captured=w.result;return capture_ask(w,10,30);}
    if(phase==20){w.captured=w.result;return capture_ask(w,2,21);}
    if(phase==21){w.scalar=w.result;return capture_ask(w,3,22);}
    if(phase==22){w.result=w.scalar;w.done=true;return .ok(true);}
    if(phase==30){w.done=true;return .ok(true);}if(phase==31){w.result=0;w.done=true;return .ok(true);}
    if(phase==40){w.captured=w.result;return capture_ask(w,7,41);}if(phase==41){return capture_ask(w,3,30);}
    return .err(errors::make(5,w.at));
}
fn Result<usize,errors::Error> captured(ref mut values::Program unit,ref mut bindings::State state,Value input,usize at,u8 mode){
    var Capture w=capturing(input,at,mode);var budget::State meter=budget::empty();while(!w.done){let usize reset=budget::reset(ref mut meter,at)?;
        let bool done=advance_capture(unit,state,ref mut w,ref mut meter)?;let u8 request=w.request;
        if(request!=0){let usize result=if(request==1){capture(unit,state,input,at)?}
            else if(request==2){ops::scalar_read(unit,state,w.captured,at)?}
            else if(request==3){bindings::drop(unit,state,w.captured,at)?}
            else if(request==4){ops::scalar_value(unit,state,input.value,input.exact,at)?}
            else if(request==5){bindings::close_view(unit,state,input.value,at)?}
            else if(request==6){views::roots(ref state.views,input.value,at)?}
            else if(request==7){bindings::handle(unit,state,w.captured,at)?}
            else if(request==8){views::alias(unit,ref mut state.views,input.value,at)?}
            else if(request==9){bindings::allocate(unit,state,input.exact,at)?}
            else{bindings::use_binding(unit,state,input.binding,w.captured,at)?};let usize resumed=resume_capture(ref mut w,request,result)?;}
    }return capture_result(ref w);
}
pub fn Result<usize,errors::Error> capture(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){return captured(unit,state,value,at,0);}
pub fn Result<usize,errors::Error> as_scalar(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){return captured(unit,state,value,at,1);}
pub fn Result<usize,errors::Error> as_scalar_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    Value value,usize at,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return as_scalar(unit,state,value,at);}
    if(value.bottom || value.nothing || value.exact>=unit.catalog.count ||
        unit.catalog.nodes[value.exact].kind!=1){return .err(wrong(at));}
    if(!value.typed){return .ok(value.value);}
    let usize id=as_value_with_budget(unit,state,value,at,deadline,fuel)?;
    return ops::scalar_read_with_budget(unit,state,id,true,at,deadline,fuel);
}
pub fn Result<usize,errors::Error> as_value(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){return captured(unit,state,value,at,2);}
pub fn Result<usize,errors::Error> as_value_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    Value value,usize at,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return as_value(unit,state,value,at);}
    if(value.bottom || value.nothing || value.exact==65){return .err(wrong(at));}
    if(!value.typed){
        return ops::scalar_value_with_budget(unit,state,value.value,value.exact,at,deadline,fuel);
    }
    if(value.binding==64){return .ok(value.value);}
    return bindings::capture_binding_with_budget(unit,state,value.binding,value.exact,at,deadline,fuel);
}
pub fn Result<usize,errors::Error> discard_value(ref mut values::Program unit,ref mut bindings::State state,Value value,usize at){return captured(unit,state,value,at,3);}

// A named view stays live when discarded. A temporary view owns its cleanup.
pub fn Result<usize,errors::Error> discard_value_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    Value value,usize at,usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return discard_value(unit,state,value,at);}
    if(value.bottom || value.nothing){return .err(wrong(at));}
    if(value.exact==65){
        if(value.binding==64){return bindings::close_view_with_budget(unit,state,value.value,at,deadline,fuel);}
        discard bindings::authenticate_with_budget(unit,state,at,deadline,fuel)?;
        if(!views::live(ref state.views,value.value)){return .err(wrong(at));}
        return .ok(0);
    }
    if(!value.typed){return .ok(0);}
    if(value.binding==64){return bindings::discard_with_budget(unit,state,value.value,at,deadline,fuel);}
    return bindings::discard_binding_with_budget(unit,state,value.binding,value.exact,at,deadline,fuel);
}

// Read projections without copying the complete Catalog onto recursive frames.
pub fn usize catalog_count(ref values::Program unit){let ref properties::Catalog catalog=ref unit.catalog;return catalog.count;}
pub fn properties::Node catalog_node(ref values::Program unit,usize id){let ref properties::Catalog catalog=ref unit.catalog;
    let ref properties::Node[] nodes=ref catalog.nodes;return nodes[id];}
