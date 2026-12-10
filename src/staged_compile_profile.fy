module staged_compile_profile;

import errors as errors;
import lexer as lexer;
import std::num as num;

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
    return integer(source,token,10);
}
fn Result<usize,errors::Error> integer(ref u8[] source,ref mut lexer::State token,usize digits){
    if(token.kind!=1 || token.end-token.begin>digits){return .err(errors::make(5,token.begin));}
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

fn Result<usize,errors::Error> project_parameters(ref u8[] source,ref mut lexer::State token){
    if(token.kind==41){return .ok(0);}
    discard word(source,token,b"ref")?;
    discard word(source,token,b"u8")?;
    discard punctuation(source,token,91)?;
    discard punctuation(source,token,93)?;
    return word(source,token,b"data");
}

fn Result<bool,errors::Error> project_header(ref u8[] source,ref mut lexer::State token,bool scalar,ref u8[] kind,bool output){
    if(source.len>source_bytes()){return .err(errors::make(4,source_bytes()));}
    discard lexer::next(source,token)?;
    discard word(source,token,b"module")?;
    discard identifier(source,token)?;
    discard punctuation(source,token,59)?;
    if(token.kind==2 && lexer::equal(source[token.begin..token.end],b"import")){
        discard word(source,token,b"import")?;
        discard identifier(source,token)?;
        discard word(source,token,b"as")?;
        if(output && at_word(source,token,b"output")){return .err(errors::make(5,token.begin));}
        discard identifier(source,token)?;
        discard punctuation(source,token,59)?;
    }
    discard word(source,token,b"pub")?;
    return project_function(source,token,scalar,kind);
}

fn Result<bool,errors::Error> project_function(ref u8[] source,ref mut lexer::State token,bool scalar,ref u8[] kind){
    discard word(source,token,b"fn")?;
    discard word(source,token,kind)?;
    discard identifier(source,token)?;
    discard punctuation(source,token,40)?;
    let bool input=token.kind!=41;
    if(scalar){
        discard word(source,token,kind)?;
        discard identifier(source,token)?;
    }else{discard project_parameters(source,token)?;}
    discard punctuation(source,token,41)?;
    discard punctuation(source,token,123)?;
    return .ok(input);
}

fn bool at_word(ref u8[] source,ref lexer::State token,ref u8[] expected){
    return token.kind==2 && lexer::equal(source[token.begin..token.end],expected);
}

fn Result<usize,errors::Error> byte_input(ref u8[] source,ref mut lexer::State token){
    discard punctuation(source,token,91)?;
    discard literal(source,token)?;
    discard punctuation(source,token,93)?;
    discard word(source,token,b"as")?;
    return word(source,token,b"i32");
}

fn Result<usize,errors::Error> qualified_call(ref u8[] source,ref mut lexer::State token,usize digits){
    discard punctuation(source,token,58)?;
    discard punctuation(source,token,58)?;
    discard identifier(source,token)?;
    return call_argument(source,token,digits);
}

fn Result<usize,errors::Error> call_argument(ref u8[] source,ref mut lexer::State token,usize digits){
    discard punctuation(source,token,40)?;
    if(digits!=0){
        if(token.kind==2){discard identifier(source,token)?;}
        else{discard signed_literal(source,token,digits)?;}
    }
    return punctuation(source,token,41);
}

fn Result<usize,errors::Error> signed_literal(ref u8[] source,ref mut lexer::State token,usize digits){
    if(token.kind==45){discard punctuation(source,token,45)?;}
    return integer(source,token,digits);
}

// Revision 1 retains its single-return admission and diagnostic positions.
pub fn Result<bool,errors::Error> admit_project_file(ref u8[] source){
    var lexer::State token=lexer::empty();
    let bool input=project_header(source,ref mut token,false,b"i32",false)?;
    discard word(source,ref mut token,b"return")?;
    if(token.kind==2){
        let bool index=input && lexer::equal(source[token.begin..token.end],b"data");
        discard identifier(source,ref mut token)?;
        if(index && token.kind==91){
            discard byte_input(source,ref mut token)?;
        }else{
            discard qualified_call(source,ref mut token,0)?;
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

// Call modes: 0 disallows calls, 1 accepts byte-project nullary calls,
// 2 accepts qualified calls with one flat i32 operand, and 3 accepts
// the same operand in qualified and local calls.
fn Result<bool,errors::Error> rule_atom(ref u8[] source,ref mut lexer::State token,bool input,u8 call,usize digits){
    if(token.kind!=2){
        discard signed_literal(source,token,digits)?;
        return .ok(false);
    }
    let bool index=input && lexer::equal(source[token.begin..token.end],b"data");
    discard identifier(source,token)?;
    if(index && token.kind==91){
        discard byte_input(source,token)?;
    }else if(call!=0 && token.kind==58){
        discard qualified_call(source,token,if(call>=2){digits}else{0})?;
        return .ok(true);
    }else if(call==3 && token.kind==40){
        discard call_argument(source,token,digits)?;
        return .ok(true);
    }
    return .ok(false);
}

fn Result<usize,errors::Error> rule_expression(ref u8[] source,ref mut lexer::State token,bool input,u8 allow_call,usize digits){
    let bool call=rule_atom(source,token,input,allow_call,digits)?;
    let u8 op=token.kind;
    if(!call && (op==43 || op==45 || op==42 || op==47)){
        discard punctuation(source,token,op)?;
        discard rule_atom(source,token,input,0,digits)?;
    }
    return .ok(0);
}

fn Result<usize,errors::Error> rule_return(ref u8[] source,ref mut lexer::State token,bool input,bool block,u8 call,usize digits){
    if(block){discard punctuation(source,token,123)?;}
    discard word(source,token,b"return")?;
    discard rule_expression(source,token,input,call,digits)?;
    discard punctuation(source,token,59)?;
    if(block){discard punctuation(source,token,125)?;}
    return .ok(0);
}

// At most eight declarations, one flat comparison, and two terminal arms.
// Each scalar expression contains at most two atoms and one operator; no
// general expression, block, call-argument or capture recursion is admitted.
pub fn Result<bool,errors::Error> admit_rule_file(ref u8[] source){
    var lexer::State token=lexer::empty();
    let bool input=project_header(source,ref mut token,false,b"i32",false)?;
    discard rule_body(source,ref mut token,input,1,b"i32")?;
    return .ok(input);
}

// The entry emits one compile-time-sized input prefix before its scalar
// body. Other modules keep the existing no-output staged rule grammar.
pub fn Result<usize,errors::Error> admit_output_entry(ref u8[] source,usize maximum){
    var lexer::State token=lexer::empty();
    if(!project_header(source,ref mut token,false,b"i32",true)?){return .err(errors::make(5,token.begin));}
    discard word(source,ref mut token,b"output")?;
    discard punctuation(source,ref mut token,58)?;
    discard punctuation(source,ref mut token,58)?;
    discard word(source,ref mut token,b"emit")?;
    discard punctuation(source,ref mut token,40)?;
    discard word(source,ref mut token,b"ref")?;
    discard word(source,ref mut token,b"data")?;
    discard punctuation(source,ref mut token,91)?;
    if(token.kind!=1 || token.end-token.begin!=1 || token.value!=0){return .err(errors::make(5,token.begin));}
    discard lexer::next(source,ref mut token)?;
    discard punctuation(source,ref mut token,46)?;
    discard punctuation(source,ref mut token,46)?;
    let usize at=token.begin;
    let i64 limit=switch(num::i64_from_usize(maximum)){
        case .ok(v):{v}case .err(_):{return .err(errors::make(4,at));}
    };
    let bool bounded=token.kind==1 && token.end-token.begin<=4 && token.value>0 && token.value<=limit;
    discard integer(source,ref mut token,4)?;
    if(!bounded){return .err(errors::make(4,at));}
    discard punctuation(source,ref mut token,93)?;
    discard punctuation(source,ref mut token,41)?;
    discard punctuation(source,ref mut token,59)?;
    return rule_body(source,ref mut token,true,1,b"i32");
}

pub fn Result<usize,errors::Error> admit_scalar_project_file(ref u8[] source){
    var lexer::State token=lexer::empty();
    discard project_header(source,ref mut token,true,b"i32",false)?;
    return rule_body(source,ref mut token,false,2,b"i32");
}

pub fn Result<usize,errors::Error> admit_scalar_project_with_helpers(ref u8[] source,bool wide){
    let ref u8[] kind=if(wide){b"i64"}else{b"i32"};
    var lexer::State token=lexer::empty();
    discard project_header(source,ref mut token,true,kind,false)?;
    discard rule_function_body(source,ref mut token,false,3,kind)?;
    if(token.kind==0){return .ok(1);}
    discard project_function(source,ref mut token,true,kind)?;
    discard rule_function_body(source,ref mut token,false,3,kind)?;
    if(token.kind!=0){return .err(errors::make(5,token.begin));}
    return .ok(2);
}

pub fn Result<usize,errors::Error> admit_eval_i32(ref u8[] source){
    return admit_eval(source,b"i32");
}
pub fn Result<usize,errors::Error> admit_eval_i64(ref u8[] source){
    return admit_eval(source,b"i64");
}
fn Result<usize,errors::Error> admit_eval(ref u8[] source,ref u8[] kind){
    if(source.len>source_bytes()){return .err(errors::make(4,source_bytes()));}
    var lexer::State token=lexer::empty();
    discard lexer::next(source,ref mut token)?;
    discard word(source,ref mut token,b"module")?;
    discard word(source,ref mut token,b"main")?;
    discard punctuation(source,ref mut token,59)?;
    discard word(source,ref mut token,b"fn")?;
    discard word(source,ref mut token,kind)?;
    discard word(source,ref mut token,b"evaluate")?;
    discard punctuation(source,ref mut token,40)?;
    discard word(source,ref mut token,kind)?;
    discard identifier(source,ref mut token)?;
    discard punctuation(source,ref mut token,41)?;
    discard punctuation(source,ref mut token,123)?;
    return rule_body(source,ref mut token,false,0,kind);
}

fn Result<usize,errors::Error> rule_body(ref u8[] source,ref mut lexer::State token,bool input,u8 call,ref u8[] kind){
    let usize locals=rule_function_body(source,token,input,call,kind)?;
    if(token.kind!=0){return .err(errors::make(5,token.begin));}
    return .ok(locals);
}

fn Result<usize,errors::Error> rule_function_body(ref u8[] source,ref mut lexer::State token,bool input,u8 call,ref u8[] kind){
    let usize digits=if(lexer::equal(kind,b"i64")){19}else{10};
    var usize locals=0;
    while(at_word(source,token,b"let")){
        if(locals==8){return .err(errors::make(5,token.begin));}
        discard word(source,token,b"let")?;
        discard word(source,token,kind)?;
        discard identifier(source,token)?;
        discard punctuation(source,token,61)?;
        discard rule_expression(source,token,input,0,digits)?;
        discard punctuation(source,token,59)?;
        locals+=1;
    }
    if(at_word(source,token,b"if")){
        discard word(source,token,b"if")?;
        discard punctuation(source,token,40)?;
        discard rule_atom(source,token,input,0,digits)?;
        let u8 op=token.kind;
        if(op!=60 && op!=62 && (op<128 || op>131)){return .err(errors::make(5,token.begin));}
        discard punctuation(source,token,op)?;
        discard rule_atom(source,token,input,0,digits)?;
        discard punctuation(source,token,41)?;
        discard rule_return(source,token,input,true,call,digits)?;
        discard word(source,token,b"else")?;
        discard rule_return(source,token,input,true,call,digits)?;
    }else{
        discard rule_return(source,token,input,false,call,digits)?;
    }
    discard punctuation(source,token,125)?;
    return .ok(locals);
}
