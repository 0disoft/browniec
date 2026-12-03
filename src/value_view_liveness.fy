module value_view_liveness;
import lexer as lexer;
import metadata_budget as budget;
import errors as errors;
import value_source_control as control;
import value_source_bindings as bindings;
import value_view_bindings as views;
import value_ir as values;

fn bool word(ref u8[] source,ref lexer::State s,ref u8[] name){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],name);
}
fn usize bit(usize row){let usize one=1;return one<<row;}
fn Result<bool,errors::Error> next(ref mut control::Meter meter,ref u8[] source,ref mut lexer::State token){
    return lexer::next_advisory(source,token,meter.deadline,ref mut meter.fuel);
}
fn Result<usize,errors::Error> tick(ref mut control::Meter meter,usize at){
    let usize deadline=meter.deadline;
    return budget::visit(ref mut meter.fuel,deadline,at);
}
pub fn usize pinned(ref u8[] source){return source.len+1;}

// An unused declaration stays pinned at its lexical boundary. A final bare
// discard keeps the pin too. The lookahead never supplants lexer diagnostics.
pub fn Result<usize,errors::Error> last(ref mut control::Meter meter,ref u8[] source,
    ref lexer::State start,ref u8[] name,usize limit,bool block){
    var lexer::State token=lexer::snapshot(start);
    var usize last=0;var usize braces=0;
    var bool underscore=false;var bool discarded=false;
    while(token.kind!=0 && token.begin<limit){
        if(block && token.kind==125 && braces==0){break;}
        if(block && token.kind==123){braces+=1;}
        else if(block && token.kind==125){braces-=1;}
        var usize mention=0;
        if(token.kind==2 && token.end-token.begin==name.len){
            discard budget::charge(ref mut meter.fuel,name.len,token.begin)?;
            if(lexer::equal(source[token.begin..token.end],name)){mention=token.end;}
        }
        let bool bare=discarded;
        discarded=token.kind==61 && underscore;
        underscore=word(source,ref token,b"_");
        if(!next(meter,source,ref mut token)?){return .ok(pinned(source));}
        if(mention!=0){last=if(bare && token.kind==59){pinned(source)}else{mention};}
    }
    return .ok(last);
}

fn Result<bool,errors::Error> skip_group(ref mut control::Meter meter,ref u8[] source,
    ref mut lexer::State token,u8 open,u8 close,usize limit){
    if(token.kind!=open){return .ok(false);}
    var usize depth=1;
    while(depth!=0){
        if(!next(meter,source,token)? || token.kind==0 || token.begin>=limit){return .ok(false);}
        if(token.kind==open){depth+=1;}
        else if(token.kind==close){depth-=1;}
    }
    return next(meter,source,token);
}

fn Result<bool,errors::Error> skip_arms(ref mut control::Meter meter,ref u8[] source,
    ref mut lexer::State token,usize limit,bool conditional){
    if(!skip_group(meter,source,token,123,125,limit)?){return .ok(false);}
    while(conditional && word(source,token,b"else")){
        if(!next(meter,source,token)?){return .ok(false);}
        if(word(source,token,b"if")){
            if(!next(meter,source,token)? || !skip_group(meter,source,token,40,41,limit)?){return .ok(false);}
        }
        if(!skip_group(meter,source,token,123,125,limit)?){return .ok(false);}
    }
    return .ok(true);
}

fn usize named_local(ref bindings::State state,usize row){
    let usize encoded=state.views.names[row] as usize;
    return if(encoded!=0 && views::local_roots(ref state.views,encoded-1)!=0){encoded}else{0};
}

// Every continuing arm must arrive with the same live bindings. Plan matching
// closes only for views used in the alternatives and absent from the suffix.
pub fn Result<usize,errors::Error> fork(ref mut control::Meter meter,ref u8[] source,
    ref lexer::State head,ref lexer::State start,ref bindings::State state,usize first,usize limit,bool conditional){
    if(views::count(ref state.views)==0 || first>=state.names.count){return .ok(0);}
    var lexer::State after=lexer::snapshot(start);
    if(!skip_arms(meter,source,ref mut after,limit,conditional)?){return .ok(0);}
    var usize rows=0;var usize row=first;
    while(row<state.names.count){
        discard tick(meter,start.begin)?;
        if(named_local(state,row)!=0){
            let usize begin=state.names.begins[row];let usize end=state.names.ends[row];
            let ref u8[] name=source[begin..end];
            let usize use=last(meter,source,head,name,after.begin,false)?;
            if(use!=0 && use!=pinned(source) && last(meter,source,ref after,name,limit,false)?==0){
                rows|=bit(row);
            }
        }
        row+=1;
    }
    return .ok(rows);
}

// A direct return ends this path, including paths nested in loops. Conservatively
// retain all inherited views in a region containing an explicit loop transfer.
fn Result<bool,errors::Error> returning(ref mut control::Meter meter,ref u8[] source,
    ref lexer::State start,usize limit){
    var lexer::State token=lexer::snapshot(start);
    var usize braces=0;var bool direct=false;
    while(token.kind!=0 && token.begin<limit){
        if(token.kind==125 && braces==0){return .ok(direct);}
        if(token.kind==123){braces+=1;}
        else if(token.kind==125){braces-=1;}
        else if(word(source,ref token,b"break") || word(source,ref token,b"continue")){return .ok(false);}
        else if(braces==0 && word(source,ref token,b"return")){direct=true;}
        if(!next(meter,source,ref mut token)?){return .ok(false);}
    }
    return .ok(false);
}

// Preserve bare-discard pins throughout their arm. A return edge can also
// release a view whose remaining uses are confined to other paths.
pub fn Result<usize,errors::Error> arm(ref mut control::Meter meter,ref u8[] source,
    ref lexer::State start,ref bindings::State state,usize first,usize limit,usize joined){
    if(views::count(ref state.views)==0 || first>=state.names.count){return .ok(0);}
    let bool exits=returning(meter,source,start,limit)?;
    if(joined==0 && !exits){return .ok(0);}
    var usize rows=0;var usize row=first;
    while(row<state.names.count){
        discard tick(meter,start.begin)?;
        let usize candidate=bit(row);
        if((exits || (joined&candidate)!=0) && named_local(state,row)!=0){
            let usize begin=state.names.begins[row];let usize end=state.names.ends[row];
            let bool used=meter.view_declarations[row]==begin+1 && meter.view_last_mentions[row]!=pinned(source);
            let usize use=last(meter,source,start,source[begin..end],limit,true)?;
            if(use!=pinned(source) && (used || use!=0 || (joined&candidate)!=0)){rows|=candidate;}
        }
        row+=1;
    }
    return .ok(rows);
}
pub fn Result<usize,errors::Error> release(ref mut control::Meter meter,ref u8[] source,
    ref lexer::State next,ref mut values::Program unit,ref mut bindings::State state,usize rows,usize limit,bool join){
    var usize row=0;var usize pending=rows;
    while(pending!=0 && row<state.names.count){
        discard tick(meter,next.begin)?;
        if((pending&1)!=0){
            let usize encoded=named_local(state,row);
            let usize begin=state.names.begins[row];let usize end=state.names.ends[row];
            if(encoded!=0 && (join || last(meter,source,next,source[begin..end],limit,true)?==0)){
                discard bindings::close_view_with_budget(unit,state,encoded-1,next.begin,meter.deadline,ref mut meter.fuel)?;
            }
        }
        pending>>=1;row+=1;
    }
    return .ok(0);
}
