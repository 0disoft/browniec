module cli_test_project_cases;

import lexer as lexer;
import render as render;
import std::num as num;
import std::text as text;
import std::vec as vec;

pub enum Input { None; File; Stdin; }
pub struct Span { usize begin; usize end; }
pub struct Case { Input input; Span path; i64 value; u8 error; bool check_output; Span output; }

fn Span empty(){return Span{.begin=0,.end=0};}
pub fn ref u8[] view(ref u8[] data,Span s){return data[s.begin..s.end];}

fn usize separator(ref u8[] data,usize start,usize end){
    var usize at=start;
    while(at<end && data[at]!=9){at+=1;}
    return at;
}

fn u8 nibble(u8 ch){
    if(ch>=48 && ch<=57){return ch-48;}
    if(ch>=97 && ch<=102){return ch-87;}
    return 16;
}

pub fn usize output_prefix(ref u8[] hex,ref u8[] actual){
    var usize at=0;
    while(at<actual.len && at<hex.len/2){
        if(nibble(hex[at*2])*16+nibble(hex[at*2+1])!=actual[at]){break;}
        at+=1;
    }
    return at;
}

fn Result<Case,usize> row(ref u8[] data,usize start,usize end){
    let usize first=separator(data,start,end);
    if(first==end){return .err(0);}
    let usize second=separator(data,first+1,end);
    if(second==end){return .err(0);}
    let usize third=separator(data,second+1,end);
    let ref u8[] input=data[start..first];
    let bool file=input.len>5 && input.len<=3077 && lexer::equal(input[..5],b"file:");
    let bool stdin=lexer::equal(input,b"stdin");
    if(!file && !stdin && !lexer::equal(input,b"none")){return .err(0);}
    if(file){
        let ref u8[] path=input[5..];
        if(!text::validate_utf8(path).is_ok){return .err(0);}
        var usize at=0;
        while(at<path.len){
            if(path[at]<32 || path[at]==127){return .err(0);}
            at+=1;
        }
    }
    let Span path_span=if(file){Span{.begin=start+5,.end=first}}else{empty()};
    let Input input_kind=if(file){.File}else if(stdin){.Stdin}else{.None};
    let ref u8[] kind=data[first+1..second];
    let ref u8[] expected=data[second+1..third];
    var i64 value=0;
    var u8 error=0;
    if(lexer::equal(kind,b"return")){
        value=switch(num::parse_i64_decimal(expected)){case .ok(v):{v}case .err(_):{return .err(0);}};
        if(value< -2147483648 || value>2147483647){return .err(0);}
    }else if(lexer::equal(kind,b"error") && third==end){
        var u8 code=1;
        while(code<=39){
            if(lexer::equal(expected,text::as_bytes(render::kind(code)))){break;}
            code+=1;
        }
        if(code>39){return .err(0);}
        error=if(lexer::equal(expected,b"unavailable")){11}else{code};
    }else{return .err(0);}
    if(third<end){
        let ref u8[] hex=data[third+1..end];
        if(hex.len%2!=0){return .err(0);}
        var usize at=0;
        while(at<hex.len){
            if(nibble(hex[at])==16){return .err(0);}
            at+=1;
        }
    }
    let Span output=if(third<end){Span{.begin=third+1,.end=end}}else{empty()};
    return .ok(Case{.input=input_kind,.path=path_span,.value=value,.error=error,.check_output=third<end,.output=output});
}

pub fn Result<usize,usize> parse(ref u8[] data,ref mut vec::Vec<Case> rows){
    var usize start=0;
    var usize count=0;
    var bool stdin_seen=false;
    while(start<data.len){
        if(count==64){return .err(count+1);}
        var usize end=start;
        while(end<data.len && data[end]!=10){end+=1;}
        let usize content=if(end<data.len && end>start && data[end-1]==13){end-1}else{end};
        let Case item=switch(row(data,start,content)){case .ok(v):{v}case .err(_):{return .err(count+1);}};
        if(switch(item.input){case .Stdin:{true}case .File:{false}case .None:{false}}){
            if(stdin_seen){return .err(count+1);}
            stdin_seen=true;
        }
        if(!vec::push<Case>(rows,item).is_ok){return .err(0);}
        count+=1;
        start=end+1;
    }
    return if(count==0){.err(1)}else{.ok(count)};
}
