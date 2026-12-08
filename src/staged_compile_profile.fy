module staged_compile_profile;

import errors as errors;
import lexer as lexer;

// Restrict the first externally driven profile before indexing can discover
// declarations, calls, or expression children that still lower synchronously.
pub fn usize source_bytes(){return 4096;}

fn Result<usize,errors::Error> word(ref u8[] source,ref mut lexer::State token,ref u8[] expected){
    if(token.kind!=2 || !lexer::equal(source[token.begin..token.end],expected)){
        return .err(errors::make(5,token.begin));
    }
    return lexer::next(source,token);
}

fn Result<usize,errors::Error> punctuation(ref u8[] source,ref mut lexer::State token,u8 kind){
    if(token.kind!=kind){return .err(errors::make(5,token.begin));}
    return lexer::next(source,token);
}

fn Result<usize,errors::Error> literal(ref u8[] source,ref mut lexer::State token){
    if(token.kind!=1 || token.end-token.begin>10){return .err(errors::make(5,token.begin));}
    return lexer::next(source,token);
}

// The lexer visits at most 4 KiB. Exactly one function and one return are
// admitted. No source-dependent recursion or lexical capture is reachable.
pub fn Result<bool,errors::Error> admit(ref u8[] source){
    if(source.len>source_bytes()){return .err(errors::make(4,source_bytes()));}
    var lexer::State token=lexer::empty();
    discard lexer::next(source,ref mut token)?;
    discard word(source,ref mut token,b"module")?;
    discard word(source,ref mut token,b"main")?;
    discard punctuation(source,ref mut token,59)?;
    discard word(source,ref mut token,b"pub")?;
    discard word(source,ref mut token,b"fn")?;
    discard word(source,ref mut token,b"i32")?;
    discard word(source,ref mut token,b"main")?;
    discard punctuation(source,ref mut token,40)?;
    let bool input=token.kind!=41;
    if(input){
        discard word(source,ref mut token,b"ref")?;
        discard word(source,ref mut token,b"u8")?;
        discard punctuation(source,ref mut token,91)?;
        discard punctuation(source,ref mut token,93)?;
        discard word(source,ref mut token,b"data")?;
    }
    discard punctuation(source,ref mut token,41)?;
    discard punctuation(source,ref mut token,123)?;
    discard word(source,ref mut token,b"return")?;
    if(input && token.kind==2){
        discard word(source,ref mut token,b"data")?;
        discard punctuation(source,ref mut token,91)?;
        discard literal(source,ref mut token)?;
        discard punctuation(source,ref mut token,93)?;
        discard word(source,ref mut token,b"as")?;
        discard word(source,ref mut token,b"i32")?;
    }else{
        if(token.kind==45){discard punctuation(source,ref mut token,45)?;}
        discard literal(source,ref mut token)?;
    }
    discard punctuation(source,ref mut token,59)?;
    discard punctuation(source,ref mut token,125)?;
    if(token.kind!=0){return .err(errors::make(5,token.begin));}
    return .ok(input);
}

fn Result<usize,errors::Error> identifier(ref u8[] source,ref mut lexer::State token){
    if(token.kind!=2 || token.end-token.begin>64){return .err(errors::make(5,token.begin));}
    return lexer::next(source,token);
}

// One declaration per file and a single return keep wide-source lowering on
// the staged scalar and byte paths. Raw aggregate and nested operands cannot
// enter the job. Even synchronous token lookahead stays within one 4 KiB file.
pub fn Result<bool,errors::Error> admit_project_file(ref u8[] source){
    if(source.len>source_bytes()){return .err(errors::make(4,source_bytes()));}
    var lexer::State token=lexer::empty();
    discard lexer::next(source,ref mut token)?;
    discard word(source,ref mut token,b"module")?;
    discard identifier(source,ref mut token)?;
    discard punctuation(source,ref mut token,59)?;
    if(token.kind==2 && lexer::equal(source[token.begin..token.end],b"import")){
        discard word(source,ref mut token,b"import")?;
        discard identifier(source,ref mut token)?;
        discard word(source,ref mut token,b"as")?;
        discard identifier(source,ref mut token)?;
        discard punctuation(source,ref mut token,59)?;
    }
    discard word(source,ref mut token,b"pub")?;
    discard word(source,ref mut token,b"fn")?;
    discard word(source,ref mut token,b"i32")?;
    discard identifier(source,ref mut token)?;
    discard punctuation(source,ref mut token,40)?;
    let bool input=token.kind!=41;
    if(input){
        discard word(source,ref mut token,b"ref")?;
        discard word(source,ref mut token,b"u8")?;
        discard punctuation(source,ref mut token,91)?;
        discard punctuation(source,ref mut token,93)?;
        discard word(source,ref mut token,b"data")?;
    }
    discard punctuation(source,ref mut token,41)?;
    discard punctuation(source,ref mut token,123)?;
    discard word(source,ref mut token,b"return")?;
    if(token.kind==2){
        let bool index=input && lexer::equal(source[token.begin..token.end],b"data");
        discard identifier(source,ref mut token)?;
        if(index && token.kind==91){
            discard punctuation(source,ref mut token,91)?;
            discard literal(source,ref mut token)?;
            discard punctuation(source,ref mut token,93)?;
            discard word(source,ref mut token,b"as")?;
            discard word(source,ref mut token,b"i32")?;
        }else{
            discard punctuation(source,ref mut token,58)?;
            discard punctuation(source,ref mut token,58)?;
            discard identifier(source,ref mut token)?;
            discard punctuation(source,ref mut token,40)?;
            discard punctuation(source,ref mut token,41)?;
        }
    }else{
        if(token.kind==45){discard punctuation(source,ref mut token,45)?;}
        discard literal(source,ref mut token)?;
    }
    discard punctuation(source,ref mut token,59)?;
    discard punctuation(source,ref mut token,125)?;
    if(token.kind!=0){return .err(errors::make(5,token.begin));}
    return .ok(input);
}
