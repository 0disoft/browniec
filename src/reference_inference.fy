module reference_inference;
import lexer as lexer;
import locals as locals;
import ir as ir;
import functions as functions;
import errors as errors;
import static_source as statics;
import slice_source as slices;
import array_source as arrays;
import lexer_work as tokens;
import argument_name_work as lookup;
import source_name_work as scoped;
import metadata_budget as budget;

// Advisory metadata only: 1 byte view, 2 text view, 3 native array loan.
// Original lowering still proves access, type, origin and every endpoint.
pub struct Shape { u8 kind; u8 element; bool exclusive; }
fn Shape none(){return Shape{.kind=0,.element=0,.exclusive=false};}
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] text){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],text);
}
// Skip tokens, never guest expressions. Only the matching delimiter affects
// depth; malformed cross-delimiters are rejected by the selected real parser.
fn Result<usize,errors::Error> skip(ref u8[] source,ref mut lexer::State s,u8 open,u8 close){
    let usize at=s.begin;let usize first=lexer::punctuation(source,s,open)?;
    var usize depth=1;
    while(depth!=0){
        if(s.kind==0){return .err(errors::make(2,at));}
        if(s.kind==open){depth+=1;}else if(s.kind==close){depth-=1;}
        let usize next=lexer::next(source,s)?;
    }return .ok(s.begin);
}
fn Result<Shape,errors::Error> atom(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref locals::Table names,ref functions::Table signatures,usize depth){
    if(depth>32){return .err(errors::make(4,s.begin));}
    let bool reference=word(source,s,b"ref");
    if(reference){let usize prefix=lexer::next(source,s)?;}
    let bool exclusive=reference && word(source,s,b"mut");
    if(exclusive){let usize access=lexer::next(source,s)?;}
    if(s.kind==40){
        let usize open=lexer::next(source,s)?;
        let Shape shape=view(source,s,p,names,signatures,depth+1)?;
        if(shape.kind==0 || s.kind!=41){return .ok(none());}
        let usize close=lexer::punctuation(source,s,41)?;
        // Grouping is already part of Static expressions, not native loans.
        if(shape.kind==3){return .ok(none());}
        return .ok(Shape{.kind=shape.kind,.element=shape.element,.exclusive=exclusive || shape.exclusive});
    }
    if(s.kind==3 || s.kind==4){
        let u8 kind=if(s.kind==3){1}else{2};let usize next=lexer::next(source,s)?;
        return .ok(Shape{.kind=kind,.element=10,.exclusive=exclusive});
    }
    if(s.kind!=2 && s.kind!=5){
        if(reference){return .err(errors::make(3,s.begin));}return .ok(none());
    }
    let usize index=locals::find(source,names,s.begin,s.end);
    let usize target=functions::find(source,signatures,s.begin,s.end);
    let bool text=word(source,s,b"text");let usize next=lexer::next(source,s)?;
    if(text && s.kind==58){
        let usize colon=lexer::next(source,s)?;let usize path=lexer::punctuation(source,s,58)?;
        if(!word(source,s,b"bytes")){return .ok(none());}
        let usize method=lexer::next(source,s)?;let usize end=skip(source,s,40,41)?;
        return .ok(Shape{.kind=1,.element=10,.exclusive=exclusive});
    }
    if(index==64 && target<signatures.count && s.kind==40){
        let u8 element=signatures.return_slice_elements[target];
        if(element==0 || (reference && element!=10)){return .ok(none());}
        let usize end=skip(source,s,40,41)?;
        return .ok(Shape{.kind=if(element==10 && signatures.reference_returns){1}else{3},
            .element=element&127,.exclusive=exclusive || (element&128)!=0});
    }
    return binding(p,names,index,s.begin,reference,exclusive);
}
fn Result<Shape,errors::Error> binding(ref ir::Program p,ref locals::Table names,usize index,
    usize at,bool reference,bool exclusive){
    if(statics::binding(names,index)){
        return .ok(Shape{.kind=statics::kind(names.registers[index]),.element=10,.exclusive=exclusive});
    }
    if(slices::binding(names,index)){
        let usize site=names.registers[index]-160;
        // An exclusive reference cannot be copied by implicit aliasing.
        if(!reference && ir::exclusive(p,site)){return .ok(none());}
        let u8 element=ir::slice_element(p,site,at)?;
        return .ok(Shape{.kind=3,.element=element,.exclusive=exclusive});
    }
    if(reference && arrays::binding(names,index)){
        let usize root=names.registers[index]-128;
        if(root>=p.arrays.count || p.array_functions[root] as usize!=names.function){return .err(errors::make(3,at));}
        return .ok(Shape{.kind=3,.element=p.arrays.elements[root],.exclusive=exclusive});
    }
    if(reference){return .err(errors::make(3,at));}return .ok(none());
}
fn Result<Shape,errors::Error> view(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref locals::Table names,ref functions::Table signatures,usize depth){
    let Shape shape=atom(source,s,p,names,signatures,depth)?;
    if(shape.kind==0){return .ok(shape);}
    while(statics::range_follows(source,s)?){let usize end=skip(source,s,91,93)?;}
    return .ok(shape);
}
pub fn Result<Shape,errors::Error> inspect(ref u8[] source,ref lexer::State s,
    ref ir::Program p,ref locals::Table names,ref functions::Table signatures){
    var lexer::State look=lexer::snapshot(s);
    let Shape shape=view(source,ref mut look,p,names,signatures,0)?;
    // READ/LEN and other scalar continuations retain ordinary expression
    // lowering. No initializer is evaluated or emitted during classification.
    return .ok(if(look.kind==59){shape}else{none()});
}


// Engine classification owns a private lexer. Depth and prefix bits unwind
// reference groups without allocating or retaining recursive parser frames.
pub struct State {
    tokens::State scan; lookup::State name; scoped::State qualified;
    lexer::State look; Shape shape; usize depth; usize prefixes;
    usize brackets; usize groups; usize opener; usize local;
    u8 phase; u8 resume; bool waiting; bool reference; bool exclusive; bool done;
    lexer::State call_open; usize call_target;
    bool text_conversion;
}
pub fn State begin(lexer::State s){
    return State{.scan=tokens::begin(s),.name=lookup::begin(0,0,64),.qualified=scoped::begin(0,0,false),
        .look=s,.shape=none(),.depth=0,.prefixes=0,.brackets=0,.groups=0,.opener=0,.local=64,
        .phase=0,.resume=0,.waiting=false,.reference=false,.exclusive=false,.done=false,
        .call_open=lexer::empty(),.call_target=16,.text_conversion=false};
}
pub fn Result<Shape,errors::Error> prepared(ref State w){
    if(!w.done){return .err(errors::make(5,w.look.begin));}return .ok(w.shape);
}
// Probe a suffix inside a text conversion, whose argument the outer
// classifier skipped. Stop at the first top-level '..', before lowering it.
pub fn State range_begin(lexer::State s){
    var State w=begin(s);
    w.phase=20;
    return w;
}
pub fn Result<bool,errors::Error> range_advance(ref u8[] source,ref mut State w,ref mut budget::State meter){
    if(w.phase==24 || w.done){return .ok(true);}
    if(w.waiting){
        if(tokens::advance(source,ref mut w.scan,meter)?){
            w.look=tokens::prepared(ref w.scan)?;w.phase=w.resume;w.waiting=false;
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,w.look.begin)?){return .ok(false);}
    let lexer::State s=w.look;
    return advance_suffix(ref s,w);
}
// The effectful view parser needs the same lookahead as range_follows_metered,
// including stopping on the second dot before scanning either endpoint.
pub fn Result<bool,errors::Error> range_advance_metered(ref u8[] source,ref mut State w,
    ref mut budget::State meter,usize deadline,ref mut usize fuel){
    if(w.phase==24 || w.done){return .ok(true);}
    if(w.waiting){
        discard budget::visit(fuel,deadline,w.look.begin)?;
        if(tokens::advance(source,ref mut w.scan,meter)?){
            w.look=tokens::prepared(ref w.scan)?;w.phase=w.resume;w.waiting=false;
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,w.look.begin)?){return .ok(false);}
    if(w.phase==22 && w.look.kind==46){w.phase=24;return .ok(true);}
    let lexer::State token=w.look;
    return advance_suffix(ref token,w);
}
fn Result<bool,errors::Error> finish(ref mut State w,bool valid){
    if(!valid){w.shape=none();}w.done=true;return .ok(true);
}
fn void next(ref mut State w,u8 resume){
    let lexer::State s=w.look;w.scan=tokens::begin(s);w.waiting=true;w.resume=resume;
}
fn Result<bool,errors::Error> suffix(ref mut State w){
    if(w.shape.kind==0){return finish(w,false);}w.phase=20;return .ok(false);
}
fn Result<bool,errors::Error> call(ref mut State w,Shape shape){
    if(w.look.kind!=40){return .err(errors::make(2,w.look.begin));}
    w.shape=shape;w.opener=w.look.begin;w.brackets=1;next(w,16);return .ok(false);
}
fn Result<bool,errors::Error> function_shape(ref mut State w,ref functions::Table signatures,usize target){
    if(target>=signatures.count){return finish(w,false);}
    let u8 element=signatures.return_slice_elements[target];
    if(element==0 || (w.reference && element!=10)){return finish(w,false);}
    w.call_open=w.look;
    w.call_target=target;
    let Shape shape=Shape{.kind=if(element==10 && signatures.reference_returns){1}else{3},
        .element=element&127,.exclusive=w.exclusive || (element&128)!=0};
    return call(w,shape);
}

pub fn Result<bool,errors::Error> advance(ref u8[] source,ref ir::Program p,ref locals::Table names,
    ref functions::Table signatures,ref mut State w,ref mut budget::State meter){
    if(w.done){return .ok(true);}
    if(meter.last!=0){return .ok(false);}
    if(w.waiting){
        if(tokens::advance(source,ref mut w.scan,meter)?){
            w.look=tokens::prepared(ref w.scan)?;w.phase=w.resume;w.waiting=false;
        }
        return .ok(false);
    }
    if(w.phase==3){return lookup_local(source,names,w,meter);}
    if(w.phase==13){
        if(!lookup::advance(source,ref signatures.begins,ref signatures.ends,signatures.count,ref mut w.name,meter)?){
            return .ok(false);
        }
        let usize target=w.name.result;return function_shape(w,signatures,target);
    }
    if(w.phase==14){
        if(!scoped::advance(source,ref signatures.context,ref mut w.qualified,meter)?){return .ok(false);}
        let usize target=w.qualified.result;return function_shape(w,signatures,target);
    }
    if(!budget::admit(meter,4096,w.look.begin)?){return .ok(false);}
    let lexer::State s=w.look;
    if(w.phase<=2){return advance_atom(source,ref s,w);}
    if(w.phase<16){return advance_named(source,ref s,p,names,signatures,w);}
    if(w.phase==16 || w.phase==24){return advance_skip(ref s,w);}
    return advance_suffix(ref s,w);
}

fn Result<bool,errors::Error> advance_atom(ref u8[] source,ref lexer::State s,ref mut State w){
    if(w.phase==0){
        if(w.depth>32){return .err(errors::make(4,s.begin));}
        w.reference=word(source,s,b"ref");w.exclusive=false;
        if(w.reference){next(w,1);}else{w.phase=2;}return .ok(false);
    }
    if(w.phase==1){
        w.exclusive=word(source,s,b"mut");
        if(w.exclusive){next(w,2);}else{w.phase=2;}return .ok(false);
    }
    if(s.kind==40){
        w.prefixes=(w.prefixes<<1)|if(w.exclusive){1}else{0};
        w.depth+=1;next(w,0);return .ok(false);
    }
    if(s.kind==3 || s.kind==4){
        w.shape=Shape{.kind=if(s.kind==3){1}else{2},.element=10,.exclusive=w.exclusive};
        next(w,20);return .ok(false);
    }
    if(s.kind!=2 && s.kind!=5){
        if(w.reference){return .err(errors::make(3,s.begin));}return finish(w,false);
    }
    w.name=lookup::begin(s.begin,s.end,64);w.phase=3;return .ok(false);
}

fn Result<bool,errors::Error> lookup_local(ref u8[] source,ref locals::Table names,ref mut State w,ref mut budget::State meter){
    if(!lookup::advance(source,ref names.begins,ref names.ends,names.count,ref mut w.name,meter)?){return .ok(false);}
    w.local=w.name.result;next(w,4);return .ok(false);
}
fn Result<bool,errors::Error> advance_named(ref u8[] source,ref lexer::State s,ref ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut State w){
    if(w.phase==4){
        if(s.kind==58 && lexer::equal(source[w.name.begin..w.name.end],b"text")){next(w,5);return .ok(false);}
        if(w.local==64 && s.kind==40 && signatures.count>0 && signatures.count<=16){
            let usize a=w.name.begin;let usize b=w.name.end;
            if(signatures.context.modules!=0){w.qualified=scoped::begin(a,b,false);w.phase=14;}
            else{w.name=lookup::begin(a,b,16);w.phase=13;}return .ok(false);
        }
        w.shape=binding(p,names,w.local,s.begin,w.reference,w.exclusive)?;
        return suffix(w);
    }
    if(w.phase==5){if(s.kind!=58){return .err(errors::make(2,s.begin));}next(w,6);return .ok(false);}
    if(w.phase==6){if(!word(source,s,b"bytes")){return finish(w,false);}next(w,7);return .ok(false);}
    if(w.phase==7){
        w.text_conversion=true;
        let Shape shape=Shape{.kind=1,.element=10,.exclusive=w.exclusive};
        return call(w,shape);
    }
    return .err(errors::make(5,s.begin));
}

// Scan a call or finish a range after its outer '..' has been recognized.
// The prefix of the range is already known to have exactly one open bracket.
fn Result<bool,errors::Error> advance_skip(ref lexer::State s,ref mut State w){
    if(s.kind==0){return .err(errors::make(2,w.opener));}
    let bool range=w.phase==24;
    let u8 open=if(range){91}else{40};let u8 close=if(range){93}else{41};
    if(s.kind==open){w.brackets+=1;}else if(s.kind==close){w.brackets-=1;}
    let u8 resume=if(w.brackets==0){20}else{w.phase};
    next(w,resume);return .ok(false);
}
fn Result<bool,errors::Error> advance_suffix(ref lexer::State s,ref mut State w){
    if(w.phase==20){
        if(s.kind==91){w.opener=s.begin;w.brackets=1;w.groups=0;next(w,21);return .ok(false);}
        return finish_view(s,w);
    }
    if(w.phase==21){
        if(s.kind==0){return .err(errors::make(2,w.opener));}
        if(s.kind==91){w.brackets+=1;}else if(s.kind==93){w.brackets-=1;}
        else if(s.kind==40 || s.kind==123){w.groups+=1;}
        else if(s.kind==41 || s.kind==125){
            if(w.groups==0){return .err(errors::make(2,s.begin));}w.groups-=1;
        }else if(s.kind==46 && w.brackets==1 && w.groups==0){next(w,22);return .ok(false);}
        if(w.brackets==0){return finish(w,false);}next(w,21);return .ok(false);
    }
    if(w.phase==22){
        next(w,if(s.kind==46){24}else{21});
        return .ok(false);
    }
    if(w.phase==23){return finish(w,false);}
    return .err(errors::make(5,s.begin));
}
fn Result<bool,errors::Error> finish_view(ref lexer::State s,ref mut State w){
    if(w.depth==0){return finish(w,s.kind==59);}
    if(s.kind!=41){return finish(w,false);}
    // The legacy probe consumes the group closer before rejecting native loans.
    let u8 resume=if(w.shape.kind==3){23}else{20};
    w.shape.exclusive=w.shape.exclusive || (w.prefixes&1)!=0;
    w.prefixes=w.prefixes>>1;w.depth-=1;next(w,resume);return .ok(false);
}
