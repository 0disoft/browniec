module standalone_tags;
import lexer as lexer;
import errors as errors;
import value_source as source_compiler;
import value_ir as values;
import value_program as programs;
import buffer_growth as growth;
import vm as vm;

fn bool word(ref u8[] source,ref lexer::State s,ref u8[] expected){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],expected);
}
fn bool typed_child(ref u8[] source,ref lexer::State s){
    return word(source,s,b"i64") || word(source,s,b"usize") ||
        word(source,s,b"u8") || word(source,s,b"u32") ||
        word(source,s,b"Option") || word(source,s,b"Result") ||
        (s.kind==2 && !word(source,s,b"i32") && !word(source,s,b"bool"));
}
fn Result<bool,errors::Error> buffer_token(ref u8[] source,ref lexer::State s){
    let bool named=word(source,s,b"Buffer") || word(source,s,b"AllocError");
    if(!named && !word(source,s,b"bytes")){return .ok(false);}
    var lexer::State look=lexer::snapshot(s);discard lexer::next(source,ref mut look)?;
    if(!named){return .ok(look.kind==58);}
    return .ok(look.kind==2 || look.kind==62 || look.kind==135 || look.kind==44);
}
fn Result<bool,errors::Error> uses_buffer(ref u8[] source){
    var lexer::State s=lexer::empty();
    while(true){discard lexer::next(source,ref mut s)?;
        if(s.kind==0){return .ok(false);}if(buffer_token(source,ref s)?){return .ok(true);}}
    return .ok(false);
}
// Only type positions in a declaration select this execution path. Narrow
// tags retain their existing representation, diagnostics and Fuel schedule.
pub fn Result<bool,errors::Error> selected(ref u8[] source){
    if(source.len>4096){return .err(errors::make(4,4096));}
    var lexer::State s=lexer::empty();var bool signature=false;var bool type_position=false;
    while(true){
        discard lexer::next(source,ref mut s)?;
        if(s.kind==0){return .ok(false);}
        if((word(source,ref s,b"bytes") || type_position) && buffer_token(source,ref s)?){return .ok(true);}
        if(type_position && (word(source,ref s,b"Option") || word(source,ref s,b"Result"))){
            var lexer::State look=s;
            discard lexer::next(source,ref mut look)?;
            if(look.kind==60){
                discard lexer::next(source,ref mut look)?;
                if(typed_child(source,ref look)){return .ok(true);}
                if(word(source,ref look,b"i32") || word(source,ref look,b"bool")){
                    discard lexer::next(source,ref mut look)?;
                    if(look.kind==91){return .ok(true);}
                    if(look.kind==44){
                        discard lexer::next(source,ref mut look)?;
                        if(typed_child(source,ref look)){return .ok(true);}
                        discard lexer::next(source,ref mut look)?;
                        if(look.kind==91){return .ok(true);}
                    }
                }
            }
        }
        if(word(source,ref s,b"fn")){signature=true;}
        if(s.kind==123){signature=false;}
        type_position=word(source,ref s,b"let") || word(source,ref s,b"var") ||
            word(source,ref s,b"fn") || (signature && (s.kind==40 || s.kind==44));
    }
    return .ok(false);
}

pub fn Result<programs::Program,errors::Error> compile(ref u8[] source){
    let values::Program unit=if(uses_buffer(source)?){source_compiler::compile_buffers(source)?}else{source_compiler::compile(source)?};
    return switch(programs::retain(ref unit)){
        case .ok(p):{.ok(p)}case .err(e):{.err(e.code)}
    };
}

pub fn Result<i64,errors::Error> run(ref programs::Program p,usize fuel){
    return vm::run_retained_values(p,fuel,0,growth::Limits{.object=65536,.instance=1048576,.engine=1048576});
}
