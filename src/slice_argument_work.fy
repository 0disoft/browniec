module slice_argument_work;
import lexer as lexer;
import lexer_work as tokens;
import locals as locals;
import ir as ir;
import slice_capture_source_work as capture;
import argument_source_work as endpoints;
import errors as errors;
import metadata_budget as budget;
import slice_result_dependency_work as dependencies;
import reference_result_work as byte_results;
import static_source as static_views;

// Named operands and temporary array owners share endpoint and capture work.
// Endpoint expressions park their range state when a child uses this bank.
pub struct Parked { usize at; usize root; usize parent; usize lo; u8 phase; bool exclusive; u8 mode; }
pub fn Parked empty_parked(){return Parked{.at=0,.root=16,.parent=16,.lo=0,.phase=0,.exclusive=false,.mode=3};}

pub struct State {
    lexer::State original; lexer::State look; lexer::State name; tokens::State scan;
    capture::State capture; endpoints::State endpoints;
    u8 encoded; u8 phase; bool scanning; dependencies::State dependency; byte_results::State bytes;
}
pub fn State begin(lexer::State s,u8 encoded){
    return State{.original=s,.look=s,.name=s,.scan=tokens::begin(s),
        .capture=capture::begin(s,1,encoded,s.begin),
        .endpoints=endpoints::begin(s,3,12,0,0,s.begin),
        .encoded=encoded,.phase=0,.scanning=false,.dependency=dependencies::publish_begin(0,0),.bytes=byte_results::publish_begin(0,0)};
}
fn void next(ref mut State w,lexer::State s,u8 phase){
    w.scan=tokens::begin(s);w.scanning=true;w.phase=phase;
}
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] spelling){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],spelling);
}
pub fn Result<bool,errors::Error> advance_source(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref mut locals::Table names,ref mut State w,bool image,bool strict,ref mut budget::State meter){
    if(w.scanning){
        if(tokens::advance(source,ref mut w.scan,meter)?){
            w.look=tokens::prepared(ref w.scan)?;
            w.scanning=false;
        }
        return .ok(false);
    }
    if(w.phase==4){
        var lexer::State look=w.look;
        let bool done=capture::advance(source,ref mut look,p,names,ref mut w.capture,meter)?;
        w.look=look;
        if(!done){return .ok(false);}
        if(image && w.capture.value==0 && w.capture.phase==3 && static_views::binding(names,w.capture.row)){
            w.phase=8;
            *s=w.name;
            return .ok(true);
        }
        if(w.capture.root!=16 || w.capture.parent!=16){
            let usize root=w.capture.root;
            let usize parent=w.capture.parent;
            let bool exclusive=w.capture.exclusive;
            let usize at=w.capture.at;
            begin_range(w,look,root,parent,exclusive,at);
        }
        if(w.phase==5 || w.capture.value!=0){*s=w.look;}
        else if(strict){return .err(errors::make(3,w.name.begin));}
        return .ok(true);
    }
    if(!budget::admit(meter,4096,w.original.begin)?){return .ok(false);}
    let lexer::State look=w.look;
    if(w.phase==0){
        if(!word(source,ref look,b"ref")){return .ok(true);}
        next(w,look,1);return .ok(false);
    }
    if(w.phase==1 && (w.encoded&128)!=0){
        if(!word(source,ref look,b"mut")){return if(strict){.err(errors::make(2,look.begin))}else{.ok(true)};}
        next(w,look,2);return .ok(false);
    }
    if(w.phase==1 || w.phase==2){
        if(image && (look.kind==3 || look.kind==4 || look.kind==40)){w.phase=8;*s=look;return .ok(true);}
        if(look.kind==91){w.phase=6;*s=look;return .ok(true);}
        if(look.kind!=2 && look.kind!=5){return if(strict){.err(errors::make(3,look.begin))}else{.ok(true)};}
        let u8 encoded=w.encoded;
        let usize at=w.original.begin;
        w.name=look;
        w.capture=capture::begin(look,1,encoded,at);
        next(w,look,3);return .ok(false);
    }
    if(w.phase==3){
        if(look.kind==40){w.phase=7;return .ok(true);}
        if(image && look.kind==58 && word(source,ref w.name,b"text")){w.phase=8;*s=w.name;return .ok(true);}
        if(w.name.kind!=2){return if(strict){.err(errors::make(3,w.name.begin))}else{.ok(true)};}
        if(!strict && look.kind!=91 && look.kind!=44 && look.kind!=41){return .ok(true);}
        w.look=w.name;
        w.phase=4;return .ok(false);
    }
    return .err(errors::make(5,w.original.begin));
}
pub fn void begin_range(ref mut State w,lexer::State token,usize root,usize parent,bool exclusive,usize at){
    w.endpoints=endpoints::begin(token,3,12,0,0,at);
    w.endpoints.root=root;
    w.endpoints.parent=parent;
    w.endpoints.exclusive=exclusive;
    w.phase=5;
}
pub fn void begin_byte_range(ref mut State w,lexer::State token,usize parent){
    w.endpoints=endpoints::begin(token,4,12,0,0,token.begin);
    w.endpoints.parent=parent;
}
pub fn Parked park(ref State w){
    return Parked{.at=w.endpoints.at,.root=w.endpoints.root,.parent=w.endpoints.parent,
        .lo=w.endpoints.lo,.phase=w.endpoints.phase,.exclusive=w.endpoints.exclusive,.mode=w.endpoints.mode};
}
pub fn void unpark(ref mut State w,Parked saved,lexer::State token,usize value){
    w.endpoints=endpoints::begin(token,saved.mode,12,0,0,saved.at);
    w.endpoints.root=saved.root;w.endpoints.parent=saved.parent;
    w.endpoints.lo=saved.lo;w.endpoints.phase=saved.phase;
    w.endpoints.exclusive=saved.exclusive;w.endpoints.value=value;
}
pub fn void acquisition(ref mut State w,lexer::State token){
    let usize at=w.endpoints.at;
    w.capture=capture::begin(token,2,0,at);
    w.capture.root=w.endpoints.root;w.capture.parent=w.endpoints.parent;
    w.capture.lo=w.endpoints.lo;w.capture.hi=w.endpoints.hi;
    w.capture.exclusive=w.endpoints.exclusive;
}
