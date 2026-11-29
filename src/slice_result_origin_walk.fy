module slice_result_origin_walk;
import lexer as lexer;
import functions as functions;
import types as types;
import lexer_work as tokens;
import type_parse_work as type_parser;
import errors as errors;
import source_context as context;

// Advisory data flow only. The independent verifier must prove every result.
// 0 pending recursive summary, 1..8 formal, 9 Static, 255 unknown/local/conflict.
pub struct Value { u8 tag; u8 input; bool live; }
pub struct Names { usize[64] begins; usize[64] ends; u8[64] tags; u8[64] inputs; usize count; u8 result; u8 selected; usize returns; usize deadline; }
// Recursive joins copy only 64 origin bytes, never the large name/span table.
struct Origins { u8[64] inputs; }
fn Value unknown(){return Value{.tag=255,.input=255,.live=true};}
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] text){return s.kind==2 && lexer::equal(source[s.begin..s.end],text);}
// The caller already reserves Fuel for this body. Check time within the
// same bounded token batches without charging the prepaid work twice.
fn Result<usize,errors::Error> next(ref u8[] source,ref mut lexer::State s,usize deadline){
    if(deadline==0){return lexer::next(source,s);}
    return tokens::next_until(source,s,deadline);
}
fn Result<usize,errors::Error> punctuation(ref u8[] source,ref mut lexer::State s,u8 kind,usize deadline){
    if(s.kind!=kind){return .err(errors::make(2,s.begin));}
    return next(source,s,deadline);
}
fn usize find(ref u8[] source,ref Names n,ref lexer::State s){
    var usize i=n.count;while(i>0){i-=1;if(lexer::equal(source[s.begin..s.end],source[n.begins[i]..n.ends[i]])){return i;}}return 64;
}
fn u8 merge(u8 a,u8 b){return if(a==b){a}else if(a==0){b}else if(b==0){a}else{255};}
fn Value joined(Value a,Value b){
    if(!a.live){return b;}if(!b.live){return a;}
    return Value{.tag=if(a.tag==b.tag){a.tag}else{255},.input=merge(a.input,b.input),.live=true};
}
fn Result<usize,errors::Error> add(ref mut Names n,usize begin,usize end,Value v){
    if(n.count==64){return .err(errors::make(4,begin));}let usize i=n.count;
    n.begins[i]=begin;n.ends[i]=end;n.tags[i]=v.tag;n.inputs[i]=v.input;n.count+=1;return .ok(i);
}
fn Origins snapshot(ref Names n){return Origins{.inputs=n.inputs};}
fn void restore(ref mut Names n,ref Origins saved,usize count){n.inputs=saved.inputs;n.count=count;}
fn void collect(ref Names n,ref mut Origins output,usize count,bool first){
    var usize i=0;while(i<count){let u8 input=if(first){n.inputs[i]}else{merge(output.inputs[i],n.inputs[i])};output.inputs[i]=input;i+=1;}
}
fn Result<usize,errors::Error> record(ref mut Names n,Value v,usize at,bool active){
    if(!active || !v.live){return .ok(0);}
    if(v.tag!=n.result || v.input==255){return .err(errors::make(3,at));}
    let u8 selected=merge(n.selected,v.input);n.returns+=1;n.selected=selected;
    if(n.selected==255){return .err(errors::make(3,at));}return .ok(0);
}
fn Result<usize,errors::Error> check_depth(usize depth,usize at){
    if(depth>32){return .err(errors::make(4,at));}return .ok(depth);
}
pub struct ExpressionWork { Value value; u8 phase; bool range; }
fn ExpressionWork expression_work(){return ExpressionWork{.value=unknown(),.phase=0,.range=false};}

// Phases 0, 3 and 4 request an initial atom, operator RHS and index atom.
fn bool needs_atom(ref ExpressionWork work){return work.phase==0 || work.phase>=3;}
fn bool atom_active(ref ExpressionWork work,bool active){
    return active && (work.phase==0 || work.value.live);
}
fn void accept_atom(ref mut ExpressionWork work,Value atom){
    if(work.phase==0){work.value=atom;work.phase=1;return;}
    work.value.live=work.value.live && atom.live;
    if(work.phase==4){work.phase=2;return;}
    work.value.tag=255;work.value.input=255;work.phase=1;
}
fn Result<bool,errors::Error> advance_expression_syntax(ref u8[] source,ref mut lexer::State s,
    usize deadline,ref mut ExpressionWork work){
    if(work.phase==2){
        if(s.kind==93 || s.kind==0){
            discard punctuation(source,s,93,deadline)?;
            if(!work.range){work.value.tag=255;work.value.input=255;}
            work.phase=1;
        }else if(s.kind==46){
            work.range=true;discard next(source,s,deadline)?;
        }else{work.phase=4;}
    }else if(s.kind==91){
        discard next(source,s,deadline)?;
        work.range=false;work.phase=2;
    }else if(s.kind==46){
        discard next(source,s,deadline)?;
        if(s.kind==2){discard next(source,s,deadline)?;}
        work.value.tag=255;work.value.input=255;
    }else if((s.kind>=128 && s.kind<=145) || s.kind==43 || s.kind==45 || s.kind==42 || s.kind==47 || s.kind==37 || s.kind==60 || s.kind==62 || s.kind==38 || s.kind==124 || s.kind==94 || word(source,s,b"as")){
        discard next(source,s,deadline)?;
        if(s.kind==59 || s.kind==44 || s.kind==41 || s.kind==93 || s.kind==125){return .ok(true);}
        work.phase=3;
    }else{return .ok(true);}
    return .ok(false);
}
fn Result<Value,errors::Error> expression(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    var ExpressionWork work=expression_work();
    while(true){
        if(needs_atom(ref work)){
            let usize operand_depth=if(work.phase==4){depth+1}else{depth};
            let Value value=atom(source,s,t,summaries,n,operand_depth,atom_active(ref work,active))?;
            accept_atom(ref mut work,value);
        }else if(advance_expression_syntax(source,s,n.deadline,ref mut work)?){return .ok(work.value);}
    }
    return .err(errors::make(5,s.begin));
}
pub struct CallWork { usize target; usize ordinal; Value result; bool live; bool text; bool explicit_ref; }
fn CallWork call_work(usize target,bool text){
    return CallWork{.target=target,.ordinal=0,.result=unknown(),.live=true,.text=text,.explicit_ref=false};
}
fn void accept_argument(ref functions::Table t,ref u8[] summaries,ref mut CallWork work,Value actual){
    work.ordinal+=1;work.live=work.live && actual.live;
    let usize target=work.target;
    if(work.text){
        work.result=Value{.tag=10,.input=if(actual.tag==0){actual.input}else{255},.live=true};
    }else if(target<t.count && summaries[target] as usize==work.ordinal){
        let usize parameter=target*8+work.ordinal-1;
        if(work.explicit_ref && t.param_slices[parameter] && t.param_slice_elements[parameter]==actual.tag){
            work.result=actual;
        }
    }
}
fn Value call_result(ref functions::Table t,ref u8[] summaries,CallWork work){
    var Value result=work.result;
    let usize target=work.target;
    if(target<t.count){
        result.tag=t.return_slice_elements[target];
        if(summaries[target]==0){result.input=0;}
        else if(t.reference_returns && summaries[target]==9){result.input=9;}
    }
    result.live=work.live;
    return result;
}
fn Result<Value,errors::Error> call(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize target,bool text,usize depth,bool active){
    discard punctuation(source,s,40,n.deadline)?;
    var CallWork work=call_work(target,text);
    while(s.kind!=41 && s.kind!=0){
        work.explicit_ref=word(source,s,b"ref");
        let Value actual=expression(source,s,t,summaries,n,depth+1,active && work.live)?;
        accept_argument(t,summaries,ref mut work,actual);
        if(s.kind==41){break;}
        discard punctuation(source,s,44,n.deadline)?;
    }
    discard punctuation(source,s,41,n.deadline)?;
    return .ok(call_result(t,summaries,work));
}
struct NameAtom { Value value; usize target; bool call; bool text; }
fn Result<NameAtom,errors::Error> name_atom(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref Names n){
    let usize local=find(source,n,s);
    let usize target=functions::find(source,t,s.begin,s.end);
    let bool text=word(source,s,b"text");
    discard next(source,s,n.deadline)?;
    if(s.kind==58){
        discard next(source,s,n.deadline)?;
        discard punctuation(source,s,58,n.deadline)?;
        let bool bytes=text && word(source,s,b"bytes");
        if(s.kind==2){discard next(source,s,n.deadline)?;}
        return .ok(NameAtom{.value=unknown(),.target=16,.call=s.kind==40,.text=bytes});
    }
    let Value value=if(local<64){Value{.tag=n.tags[local],.input=n.inputs[local],.live=true}}else{unknown()};
    return .ok(NameAtom{.value=value,.target=if(local==64){target}else{16},.call=s.kind==40,.text=false});
}
fn Result<Value,errors::Error> atom(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    let usize checked=check_depth(depth,s.begin)?;
    if(word(source,s,b"if")){return conditional(source,s,t,summaries,n,depth,active);}
    if(word(source,s,b"switch")){return selection(source,s,t,summaries,n,depth,active);}
    if(s.kind==123){return block(source,s,t,summaries,n,depth+1,active);}
    if(s.kind==40){let usize open=next(source,s,n.deadline)?;
        let Value v=expression(source,s,t,summaries,n,depth+1,active)?;let usize close=punctuation(source,s,41,n.deadline)?;return .ok(v);}
    if(word(source,s,b"ref")){
        let usize prefix=next(source,s,n.deadline)?;let bool writer=word(source,s,b"mut");if(writer){let usize access=next(source,s,n.deadline)?;}
        var Value v=atom(source,s,t,summaries,n,depth+1,active)?;
        if(writer && v.tag!=255){v.tag|=128;}return .ok(v);
    }
    if(t.reference_returns && (s.kind==3 || s.kind==4)){
        let u8 tag=if(s.kind==3){10}else{0};let usize literal=next(source,s,n.deadline)?;return .ok(Value{.tag=tag,.input=9,.live=true});
    }
    if(s.kind==2 || s.kind==5){
        let NameAtom name=name_atom(source,s,t,n)?;
        if(name.call){return call(source,s,t,summaries,n,name.target,name.text,depth,active);}
        return .ok(name.value);
    }
    if(s.kind==91){
        let usize open=next(source,s,n.deadline)?;
        while(s.kind!=93 && s.kind!=0){if(s.kind==59 || s.kind==44){let usize separator=next(source,s,n.deadline)?;}
            else{let Value ignored=expression(source,s,t,summaries,n,depth+1,active)?;}}
        let usize close=punctuation(source,s,93,n.deadline)?;return .ok(unknown());
    }
    if(s.kind==33 || s.kind==45 || s.kind==126){let usize unary=next(source,s,n.deadline)?;
        let Value rhs=atom(source,s,t,summaries,n,depth+1,active)?;var Value v=unknown();v.live=rhs.live;return .ok(v);}
    if(s.kind==46){let usize dot=next(source,s,n.deadline)?;return atom(source,s,t,summaries,n,depth+1,active);}
    // Scalar or constructor punctuation. Always advance.
    let usize scalar=next(source,s,n.deadline)?;return .ok(unknown());
}
fn Result<Value,errors::Error> condition(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    let usize open=punctuation(source,s,40,n.deadline)?;
    let Value test=expression(source,s,t,summaries,n,depth+1,active)?;
    let usize close=punctuation(source,s,41,n.deadline)?;return .ok(test);
}
fn Result<Value,errors::Error> conditional(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    let usize keyword=next(source,s,n.deadline)?;let Value test=condition(source,s,t,summaries,n,depth,active)?;
    let usize count=n.count;let Origins before=snapshot(n);
    let Value left=block(source,s,t,summaries,n,depth+1,active && test.live)?;
    var Origins output=snapshot(n);restore(n,ref before,count);var Value right=unknown();
    if(word(source,s,b"else")){let usize alternative=next(source,s,n.deadline)?;
        right=if(word(source,s,b"if")){conditional(source,s,t,summaries,n,depth+1,active && test.live)?}
            else{block(source,s,t,summaries,n,depth+1,active && test.live)?};
    }
    if(right.live){collect(n,ref mut output,count,!left.live);}
    restore(n,ref output,count);var Value result=joined(left,right);result.live=result.live && test.live;return .ok(result);
}
// Pattern payload names shadow earlier bindings only within their arm.
fn Result<usize,errors::Error> pattern_token(ref u8[] source,ref mut lexer::State s,ref mut Names n,usize parens){
    var usize depth=parens;
    if(s.kind==40){depth+=1;}
    else if(s.kind==41){
        if(depth==0){return .err(errors::make(2,s.begin));}
        depth-=1;
    }else if(s.kind==2 && depth>0){discard add(n,s.begin,s.end,unknown())?;}
    discard next(source,s,n.deadline)?;
    return .ok(depth);
}
fn Result<Value,errors::Error> selection(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    let usize keyword=next(source,s,n.deadline)?;let Value test=condition(source,s,t,summaries,n,depth,active)?;
    let usize open=punctuation(source,s,123,n.deadline)?;let usize count=n.count;
    let Origins before=snapshot(n);var Origins output=snapshot(n);var Value result=unknown();result.live=false;var usize arms=0;
    while(s.kind!=125 && s.kind!=0){
        restore(n,ref before,count);if(!word(source,s,b"case")){return .err(errors::make(2,s.begin));}
        let usize case_word=next(source,s,n.deadline)?;
        var usize parens=0;
        while(s.kind!=58 && s.kind!=0){parens=pattern_token(source,s,n,parens)?;}
        let usize colon=punctuation(source,s,58,n.deadline)?;
        let Value arm=block(source,s,t,summaries,n,depth+1,active && test.live)?;
        if(arm.live){collect(n,ref mut output,count,!result.live);}result=joined(result,arm);arms+=1;
    }let usize close=punctuation(source,s,125,n.deadline)?;
    if(arms==0){return .err(errors::make(2,s.begin));}restore(n,ref output,count);result.live=result.live && test.live;return .ok(result);
}
// 0 idle, 1 expression, 2 return, 3 declaration header, 4 initializer,
// 5 assignment, 6 nested expression, 7 nested atom.
pub struct StatementTarget { usize begin; usize end; u8 tag; u8 kind; }
fn StatementTarget empty_target(){return StatementTarget{.begin=0,.end=0,.tag=255,.kind=0};}

fn Result<StatementTarget,errors::Error> declaration_target(ref u8[] source,ref mut lexer::State s,
    bool reference_returns,usize deadline){
    discard next(source,s,deadline)?;
    var u8 tag=255;
    if(word(source,s,b"ref")){
        discard next(source,s,deadline)?;
        let bool writer=word(source,s,b"mut");
        if(writer){discard next(source,s,deadline)?;}
        let bool text=reference_returns && word(source,s,b"str");
        tag=if(text){discard next(source,s,deadline)?;0}
            else if(deadline==0){types::parse(source,s)?}else{type_parser::parse_until(source,s,deadline)?};
        if(!text){
            discard punctuation(source,s,91,deadline)?;
            discard punctuation(source,s,93,deadline)?;
        }
        if(writer){tag|=128;}
    }
    return .ok(StatementTarget{.begin=s.begin,.end=s.end,.tag=tag,.kind=3});
}
fn Result<usize,errors::Error> advance_declaration(ref u8[] source,ref mut lexer::State s,
    usize deadline,ref mut StatementTarget target){
    if(s.kind==61 || s.kind==0 || s.kind==59){
        discard punctuation(source,s,61,deadline)?;
        target.kind=4;
    }else{
        // Scalar and owner declarations also enter the table to shadow names.
        if(s.kind==2){target.begin=s.begin;target.end=s.end;}
        discard next(source,s,deadline)?;
    }
    return .ok(0);
}
fn Result<StatementTarget,errors::Error> begin_statement(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref Names n){
    var StatementTarget target=empty_target();
    if(word(source,s,b"return")){
        target.kind=2;target.begin=s.begin;
        discard next(source,s,n.deadline)?;
    }else if(word(source,s,b"let") || word(source,s,b"var")){
        return declaration_target(source,s,t.reference_returns,n.deadline);
    }else{
        target.kind=1;
        if(s.kind==2){
            var lexer::State look=lexer::snapshot(s);
            let usize local=find(source,n,s);
            discard next(source,ref mut look,n.deadline)?;
            if(local<64 && look.kind==61){
                target.kind=5;target.begin=local;
                discard next(source,ref mut look,n.deadline)?;
                *s=look;
            }
        }
    }
    return .ok(target);
}
fn Result<Value,errors::Error> finish_statement(ref u8[] source,ref mut lexer::State s,
    ref mut Names n,StatementTarget target,Value value,Value prior,bool active){
    var Value tail=unknown();
    if(target.kind==2){
        discard record(n,value,target.begin,active && prior.live)?;
        tail.live=false;
    }else{
        if(target.kind==4){
            var Value bound=value;
            if(target.tag!=255){
                if(bound.tag!=target.tag){bound.input=255;}
                bound.tag=target.tag;
            }
            discard add(n,target.begin,target.end,bound)?;
        }else if(target.kind==5){
            let usize local=target.begin;
            let u8 input=if(value.tag==n.tags[local]){value.input}else{255};
            n.inputs[local]=input;
        }else if(s.kind!=59){tail=value;}
        tail.live=prior.live && value.live;
    }
    if(s.kind==59){discard next(source,s,n.deadline)?;}
    return .ok(tail);
}
fn Result<Value,errors::Error> advance_statement(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active,Value prior){
    if(s.kind==59){discard next(source,s,n.deadline)?;return .ok(prior);}
    var StatementTarget target=begin_statement(source,s,t,n)?;
    while(target.kind==3){discard advance_declaration(source,s,n.deadline,ref mut target)?;}
    let Value value=expression(source,s,t,summaries,n,depth,active && prior.live)?;
    return finish_statement(source,s,n,target,value,prior,active);
}
fn Result<Value,errors::Error> block(ref u8[] source,ref mut lexer::State s,
    ref functions::Table t,ref u8[] summaries,ref mut Names n,usize depth,bool active){
    discard check_depth(depth,s.begin)?;
    discard punctuation(source,s,123,n.deadline)?;
    let usize count=n.count;var Value tail=unknown();
    while(s.kind!=125 && s.kind!=0){
        tail=advance_statement(source,s,t,summaries,n,depth,active,tail)?;
    }
    discard punctuation(source,s,125,n.deadline)?;
    n.count=count;return .ok(tail);
}

pub struct LexicalFrame { usize count; Value tail; bool active; StatementTarget target; bool else_if; ExpressionWork expression; }
fn LexicalFrame empty_frame(){
    return LexicalFrame{.count=0,.tail=unknown(),.active=false,.target=empty_target(),.else_if=false,.expression=expression_work()};
}
pub struct BranchWork {
    Value test; Value joined;
    usize count; usize parens; bool selection; bool seen_arm; u8 phase; Value child;
}
fn BranchWork empty_branch(){
    return BranchWork{.test=unknown(),.joined=unknown(),
        .count=0,.parens=0,.selection=false,.seen_arm=false,.phase=0,.child=unknown()};
}
// A parent at this depth is waiting for a group, actual argument or borrow atom.
pub struct OperandWork { CallWork call; u8 kind; bool writer; }
fn OperandWork empty_operand(){
    return OperandWork{.call=call_work(16,false),.kind=0,.writer=false};
}
pub struct BodyWork {
    lexer::State token; Names names; Value tail; bool done; usize statements;
    StatementTarget target; ExpressionWork value;
    usize depth; LexicalFrame[32] blocks; BranchWork[32] branches;
    u8[2048] before; u8[2048] output; OperandWork[32] operands;
}
pub fn BodyWork empty(){
    return BodyWork{.token=lexer::empty(),.names=Names{.begins=[0;64],.ends=[0;64],.tags=[255;64],
        .inputs=[255;64],.count=0,.result=0,.selected=0,.returns=0,.deadline=0},
        .tail=unknown(),.done=false,.statements=0,.target=empty_target(),.value=expression_work(),
        .depth=0,.blocks=[empty_frame();32],.branches=[empty_branch();32],
        .before=[0;2048],.output=[0;2048],.operands=[empty_operand();32]};
}
pub fn Result<usize,errors::Error> start(ref u8[] source,ref functions::Table t,usize f,usize deadline,ref mut BodyWork work){
    work.done=false;work.statements=0;work.tail=unknown();
    work.target=empty_target();work.depth=0;work.branches[0].phase=0;
    work.names.count=0;work.names.selected=0;work.names.returns=0;
    work.names.result=t.return_slice_elements[f];
    work.names.deadline=deadline;
    var usize i=0;
    while(i<t.arities[f]){
        let usize at=f*8+i;
        let u8 input=if(i==0){1}else if(i==1){2}else if(i==2){3}else if(i==3){4}else if(i==4){5}else if(i==5){6}else if(i==6){7}else{8};
        let Value v=Value{.tag=if(t.param_slices[at]){t.param_slice_elements[at]}else{255},.input=input,.live=true};
        discard add(ref mut work.names,t.param_begins[at],t.param_ends[at],v)?;
        i+=1;
    }
    var lexer::State token=context::state(source,ref t.context,t.bodies[f])?;
    // The indexed span starts just inside the outer brace.
    discard next(source,ref mut token,deadline)?;
    work.token=token;
    return .ok(0);
}
fn void push_frame(ref mut BodyWork work,bool active,bool else_if){
    let usize slot=work.depth;
    let LexicalFrame frame=LexicalFrame{.count=work.names.count,.tail=work.tail,.active=active,
        .target=work.target,.else_if=else_if,.expression=work.value};
    work.blocks[slot]=frame;
    work.depth=slot+1;work.tail=unknown();
    if(slot+1<32){work.branches[slot+1].phase=0;}
    work.target=empty_target();
}
fn Result<usize,errors::Error> enter_scope(ref u8[] source,ref mut lexer::State token,
    ref mut BodyWork work,bool active,bool else_if){
    let usize depth=work.depth+1;
    discard check_depth(depth,token.begin)?;
    if(!else_if){discard punctuation(source,token,123,work.names.deadline)?;}
    push_frame(work,active,else_if);
    return .ok(depth);
}
fn void operand_ready(ref mut BodyWork work,Value value){
    accept_atom(ref mut work.value,value);
}
fn void leave_scope(ref mut BodyWork work,Value value){
    let usize slot=work.depth-1;
    let LexicalFrame parent=work.blocks[slot];
    work.names.count=parent.count;
    work.depth=slot;work.tail=parent.tail;work.target=parent.target;
    work.value=parent.expression;
    if(slot<32 && work.branches[slot].phase!=0){work.branches[slot].child=value;}
    else{operand_ready(work,value);}
}
fn Result<usize,errors::Error> begin_branch(ref u8[] source,ref mut lexer::State token,ref mut BodyWork work,bool selection,bool active){
    discard next(source,token,work.names.deadline)?;
    discard punctuation(source,token,40,work.names.deadline)?;
    let usize depth=work.depth;
    discard check_depth(depth+1,token.begin)?;
    var BranchWork branch=empty_branch();
    branch.selection=selection;branch.phase=1;
    work.branches[depth]=branch;
    var OperandWork operand=empty_operand();
    operand.kind=4;
    push_operand(work,operand,active,6);
    return .ok(depth);
}
fn Origins branch_origins(ref u8[] slots,usize depth){
    let usize begin=depth*64;
    var Origins saved=Origins{.inputs=[0;64]};
    var usize i=0;
    while(i<64){saved.inputs[i]=slots[begin+i];i+=1;}
    return saved;
}
fn void save_branch_origins(ref mut u8[] slots,usize depth,ref Origins saved){
    let usize begin=depth*64;
    var usize i=0;
    while(i<64){slots[begin+i]=saved.inputs[i];i+=1;}
}
fn void finish_branch(ref mut BodyWork work,BranchWork branch){
    let usize depth=work.depth;
    let Origins output=branch_origins(ref work.output,depth);
    restore(ref mut work.names,ref output,branch.count);
    var Value value=branch.joined;
    value.live=value.live && branch.test.live;
    work.branches[depth].phase=0;
    if(depth>0 && work.blocks[depth-1].else_if){leave_scope(work,value);}
    else{operand_ready(work,value);}
}
// Phases: test, left arm, after left arm, after else arm,
// next switch case, case pattern, after switch arm.
fn Result<usize,errors::Error> advance_branch(ref u8[] source,ref mut lexer::State token,
    ref mut BodyWork work,bool active){
    let usize depth=work.depth;
    var BranchWork branch=work.branches[depth];
    if(branch.phase==1){
        discard punctuation(source,token,41,work.names.deadline)?;
        if(branch.selection){discard punctuation(source,token,123,work.names.deadline)?;}
        branch.test=branch.child;
        branch.count=work.names.count;
        let Origins before=snapshot(ref work.names);
        save_branch_origins(ref mut work.before,depth,ref before);
        save_branch_origins(ref mut work.output,depth,ref before);
        branch.joined.live=false;
        branch.phase=if(branch.selection){5}else{2};
        work.branches[depth]=branch;
        return .ok(0);
    }
    let bool enabled=active && branch.test.live;
    if(branch.phase==2){
        branch.phase=3;work.branches[depth]=branch;
        return enter_scope(source,token,work,enabled,false);
    }
    if(branch.phase==3){
        branch.joined=branch.child;
        var Origins output=snapshot(ref work.names);
        let Origins before=branch_origins(ref work.before,depth);
        restore(ref mut work.names,ref before,branch.count);
        if(word(source,token,b"else")){
            discard next(source,token,work.names.deadline)?;
            save_branch_origins(ref mut work.output,depth,ref output);
            branch.phase=4;work.branches[depth]=branch;
            let bool nested=word(source,token,b"if");
            discard enter_scope(source,token,work,enabled,nested)?;
            if(nested){discard begin_branch(source,token,work,false,enabled)?;}
            return .ok(0);
        }
        collect(ref work.names,ref mut output,branch.count,!branch.joined.live);
        save_branch_origins(ref mut work.output,depth,ref output);
        branch.joined=joined(branch.joined,unknown());
        finish_branch(work,branch);
        return .ok(0);
    }
    if(branch.phase==4 || branch.phase==7){
        let Value arm=branch.child;
        if(arm.live){
            var Origins output=branch_origins(ref work.output,depth);
            collect(ref work.names,ref mut output,branch.count,!branch.joined.live);
            save_branch_origins(ref mut work.output,depth,ref output);
        }
        branch.joined=joined(branch.joined,arm);
        if(branch.phase==4){finish_branch(work,branch);}
        else{
            let Origins before=branch_origins(ref work.before,depth);
            restore(ref mut work.names,ref before,branch.count);
            branch.phase=5;branch.seen_arm=true;work.branches[depth]=branch;
        }
        return .ok(0);
    }
    if(branch.phase==5){
        if(token.kind==125 || token.kind==0){
            discard punctuation(source,token,125,work.names.deadline)?;
            if(!branch.seen_arm){return .err(errors::make(2,token.begin));}
            finish_branch(work,branch);
            return .ok(0);
        }
        if(!word(source,token,b"case")){return .err(errors::make(2,token.begin));}
        discard next(source,token,work.names.deadline)?;
        branch.phase=6;branch.parens=0;work.branches[depth]=branch;
        return .ok(0);
    }
    if(token.kind!=58 && token.kind!=0){
        branch.parens=pattern_token(source,token,ref mut work.names,branch.parens)?;
        work.branches[depth]=branch;
        return .ok(0);
    }
    discard punctuation(source,token,58,work.names.deadline)?;
    branch.phase=7;work.branches[depth]=branch;
    return enter_scope(source,token,work,enabled,false);
}
fn void begin_operand_value(ref mut BodyWork work,u8 kind){
    work.target=StatementTarget{.begin=0,.end=0,.tag=255,.kind=kind};
    work.value=expression_work();
}
fn void push_operand(ref mut BodyWork work,OperandWork operand,bool active,u8 target){
    let usize depth=work.depth;
    work.operands[depth]=operand;
    push_frame(work,active,false);
    begin_operand_value(work,target);
}
fn Result<bool,errors::Error> begin_operand(ref u8[] source,ref mut lexer::State token,
    ref functions::Table t,ref u8[] summaries,ref mut BodyWork work,bool active){
    if(token.kind==123){
        discard enter_scope(source,token,work,active,false)?;
        return .ok(true);
    }
    if(word(source,token,b"if") || word(source,token,b"switch")){
        let bool selection=word(source,token,b"switch");
        discard begin_branch(source,token,work,selection,active)?;
        return .ok(true);
    }
    var OperandWork operand=empty_operand();
    let usize deadline=work.names.deadline;
    if(token.kind==40){
        discard next(source,token,deadline)?;
        operand.kind=1;
    }else if(word(source,token,b"ref")){
        discard next(source,token,deadline)?;
        operand.writer=word(source,token,b"mut");
        if(operand.writer){discard next(source,token,deadline)?;}
        operand.kind=3;
    }else if(token.kind==2 || token.kind==5){
        let NameAtom name=name_atom(source,token,t,ref work.names)?;
        if(!name.call){operand_ready(work,name.value);return .ok(true);}
        discard next(source,token,deadline)?;
        operand.call=call_work(name.target,name.text);
        if(token.kind==41 || token.kind==0){
            discard punctuation(source,token,41,deadline)?;
            operand_ready(work,call_result(t,summaries,operand.call));
            return .ok(true);
        }
        operand.call.explicit_ref=word(source,token,b"ref");
        operand.kind=2;
    }else{return .ok(false);}
    discard check_depth(work.depth+1,token.begin)?;
    push_operand(work,operand,active,if(operand.kind==3){7}else{6});
    return .ok(true);
}
fn Result<usize,errors::Error> finish_operand(ref u8[] source,ref mut lexer::State token,
    ref functions::Table t,ref u8[] summaries,ref mut BodyWork work,Value value,bool active){
    let usize parent=work.depth-1;
    let usize deadline=work.names.deadline;
    var OperandWork operand=work.operands[parent];
    var Value result=value;
    if(operand.kind==3){
        if(operand.writer && result.tag!=255){result.tag|=128;}
    }else if(operand.kind==1){
        discard punctuation(source,token,41,deadline)?;
    }else if(operand.kind==2){
        var CallWork call=operand.call;
        accept_argument(t,summaries,ref mut call,value);
        if(token.kind!=41){
            discard punctuation(source,token,44,deadline)?;
            if(token.kind!=41 && token.kind!=0){
                call.explicit_ref=word(source,token,b"ref");
                operand.call=call;work.operands[parent]=operand;
                work.blocks[parent].active=active && call.live;
                begin_operand_value(work,6);
                return .ok(0);
            }
        }
        discard punctuation(source,token,41,deadline)?;
        result=call_result(t,summaries,call);
    }
    leave_scope(work,result);
    return .ok(0);
}
fn Result<bool,errors::Error> advance_body(ref u8[] source,ref mut lexer::State token,
    ref functions::Table t,ref u8[] summaries,usize f,ref mut BodyWork work){
    let usize depth=work.depth;
    let bool active=if(depth==0){true}else{work.blocks[depth-1].active};
    let bool enabled=active && work.tail.live;
    if(depth<32 && work.branches[depth].phase!=0){
        discard advance_branch(source,token,work,enabled)?;
        return .ok(false);
    }
    if(work.target.kind==3){
        let usize deadline=work.names.deadline;
        discard advance_declaration(source,token,deadline,ref mut work.target)?;
        return .ok(false);
    }
    if(work.target.kind!=0){
        var ExpressionWork value=work.value;
        if(needs_atom(ref value)){
            let bool reachable=atom_active(ref value,enabled);
            if(value.phase==4){
                discard check_depth(depth+1,token.begin)?;
                var OperandWork operand=empty_operand();
                operand.kind=5;
                push_operand(work,operand,reachable,7);
            }else if(!begin_operand(source,token,t,summaries,work,reachable)?){
                let Value atom=atom(source,token,t,summaries,ref mut work.names,depth,reachable)?;
                operand_ready(work,atom);
            }
            return .ok(false);
        }
        let u8 kind=work.target.kind;
        let usize deadline=work.names.deadline;
        if(kind==7 || advance_expression_syntax(source,token,deadline,ref mut value)?){
            if(kind==6 || kind==7){
                discard finish_operand(source,token,t,summaries,work,value.value,active)?;
                return .ok(false);
            }
            let StatementTarget target=work.target;
            let Value prior=work.tail;
            let Value tail=finish_statement(source,token,ref mut work.names,target,value.value,prior,active)?;
            work.tail=tail;work.target=empty_target();work.statements+=1;
        }
        work.value=value;
        return .ok(false);
    }
    if(token.kind==125 || token.kind==0){
        discard punctuation(source,token,125,work.names.deadline)?;
        if(depth>0){
            let Value value=work.tail;
            leave_scope(work,value);
            return .ok(false);
        }
        if(work.names.returns==0){return .err(errors::make(3,t.begins[f]));}
        work.done=true;
        return .ok(true);
    }
    if(token.kind==59){
        discard next(source,token,work.names.deadline)?;
        work.statements+=1;
    }else{
        let StatementTarget target=begin_statement(source,token,t,ref work.names)?;
        work.target=target;work.value=expression_work();
    }
    return .ok(false);
}
pub fn Result<bool,errors::Error> advance(ref u8[] source,ref functions::Table t,ref u8[] summaries,
    usize f,ref mut BodyWork work){
    if(work.done){return .ok(true);}
    var lexer::State token=work.token;
    let bool done=advance_body(source,ref mut token,t,summaries,f,work)?;
    work.token=token;
    return .ok(done);
}
pub fn u8 selected(ref BodyWork work){return work.names.selected;}
