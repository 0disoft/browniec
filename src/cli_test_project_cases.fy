module cli_test_project_cases;

import lexer as lexer;
import render as render;
import runtime_policy_json as json;
import std::bytes as bytes;
import std::num as num;
import std::text as text;
import std::vec as vec;

pub enum Input { None; File; Stdin; }
pub struct Span { usize begin; usize end; }
pub struct Case { Input input; Span path; i64 value; u8 error; bool check_output; Span output; Span fixture; }

fn Span empty(){return Span{.begin=0,.end=0};}
pub fn ref u8[] view(ref u8[] data,Span s){return data[s.begin..s.end];}

fn bool valid_path(ref u8[] path){
    if(path.len==0 || path.len>3072 || !text::validate_utf8(path).is_ok){return false;}
    var usize i=0;
    while(i<path.len){if(path[i]<32 || path[i]==127){return false;}i+=1;}
    return true;
}

fn u8 error_kind(ref u8[] spelling){
    if(lexer::equal(spelling,b"unavailable")){return 11;}
    var u8 code=1;
    while(code<=39){
        if(lexer::equal(spelling,text::as_bytes(render::kind(code)))){return code;}
        code+=1;
    }
    return 0;
}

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

fn bool valid_hex(ref u8[] hex){
    if(hex.len%2!=0){return false;}
    var usize i=0;
    while(i<hex.len){if(nibble(hex[i])==16){return false;}i+=1;}
    return true;
}

pub fn Option<usize> output_difference(ref u8[] hex,ref u8[] actual){
    let usize expected_length=hex.len/2;
    var usize at=0;
    while(at<actual.len && at<expected_length){
        if(nibble(hex[at*2])*16+nibble(hex[at*2+1])!=actual[at]){break;}
        at+=1;
    }
    return if(at==expected_length && at==actual.len){.none}else{.some(at)};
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
    if(file && !valid_path(input[5..])){return .err(0);}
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
        error=error_kind(expected);
        if(error==0){return .err(0);}
    }else{return .err(0);}
    if(third<end && !valid_hex(data[third+1..end])){return .err(0);}
    let Span output=if(third<end){Span{.begin=third+1,.end=end}}else{empty()};
    return .ok(Case{.input=input_kind,.path=path_span,.value=value,.error=error,.check_output=third<end,.output=output,.fixture=empty()});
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

fn Result<Span,json::Error> string(ref u8[] data,ref mut json::Cursor c,ref mut bytes::Buffer pool,usize limit){
    let usize at=c.token.begin;
    if(c.token.kind!=34){return .err(json::error(.Value,at));}
    let usize start=bytes::len(pool);
    let usize raw=c.token.end-at-2;
    let usize capacity=if(raw<limit){raw}else{limit};
    if(capacity>json::byte_limit()-start || !bytes::resize_zeroed(pool,start+capacity).is_ok){
        return .err(json::error(.Allocation,at));
    }
    let usize used={let ref mut u8[] buffer=bytes::view_mut(pool);json::decoded(data,c,buffer[start..])?};
    if(!bytes::resize_zeroed(pool,start+used).is_ok){return .err(json::error(.Allocation,at));}
    discard json::next(data,c)?;
    return .ok(Span{.begin=start,.end=start+used});
}

fn Result<Case,json::Error> json_case(ref u8[] data,ref mut json::Cursor c,ref mut bytes::Buffer pool){
    let usize start=c.token.begin;
    discard json::take(data,c,123)?;
    var bool[5] seen=[false;5];
    var Input input=.None;
    var Span path=empty();
    var i64 value=0;
    var u8 error=0;
    var Span output=empty();
    var Span fixture=empty();
    while(true){
        let usize at=c.token.begin;
        let usize key=json::field(data,c,b"input|expect_return|expect_error|output_hex|host_replies")?;
        discard json::mark(ref mut seen,key,at)?;
        let usize offset=c.token.begin;
        let json::Error invalid=json::error(.Value,offset);
        if(key==0){
            let Span token=string(data,c,pool,3077)?;
            let ref u8[] raw=view(bytes::view(pool),token);
            if(lexer::equal(raw,b"stdin")){input=.Stdin;}
            else if(raw.len>5 && lexer::equal(raw[..5],b"file:") && valid_path(raw[5..])){
                input=.File;path=Span{.begin=token.begin+5,.end=token.end};
            }else if(!lexer::equal(raw,b"none")){return .err(invalid);}
        }else if(key==1){
            if(c.token.kind!=2){return .err(invalid);}
            value=switch(num::parse_i64_decimal(data[offset..c.token.end])){
                case .ok(v):{v}case .err(_):{return .err(invalid);}
            };
            if(value< -2147483648 || value>2147483647){return .err(invalid);}
            discard json::next(data,c)?;
        }else if(key==2){
            let Span token=string(data,c,pool,64)?;
            error=error_kind(view(bytes::view(pool),token));
            if(error==0){return .err(invalid);}
        }else if(key==3){
            output=string(data,c,pool,json::byte_limit())?;
            if(!valid_hex(view(bytes::view(pool),output))){return .err(invalid);}
        }else{
            fixture=string(data,c,pool,3072)?;
            if(!valid_path(view(bytes::view(pool),fixture))){return .err(invalid);}
        }
        if(c.token.kind==125){break;}
        discard json::take(data,c,44)?;
    }
    if(!seen[0] || seen[1]==seen[2] || (seen[2] && seen[3])){return .err(json::error(.Value,start));}
    discard json::take(data,c,125)?;
    return .ok(Case{.input=input,.path=path,.value=value,.error=error,.check_output=seen[3],
        .output=output,.fixture=fixture});
}

pub fn Result<usize,json::Error> parse_json(ref u8[] data,ref mut vec::Vec<Case> rows,
    ref mut bytes::Buffer pool,ref mut usize error_row){
    var json::Cursor c=json::start(data)?;
    discard json::take(data,ref mut c,123)?;
    var bool[2] seen=[false;2];
    var usize count=0;
    var bool stdin_seen=false;
    while(true){
        let usize at=c.token.begin;
        let usize key=json::field(data,ref mut c,b"schema|cases")?;
        discard json::mark(ref mut seen,key,at)?;
        if(key==0){discard json::constant(data,ref mut c,b"brownie.test-project/2")?;}
        else{
            discard json::take(data,ref mut c,91)?;
            while(true){
                *error_row=count+1;
                let usize offset=c.token.begin;
                if(count==64){return .err(json::error(.Limit,offset));}
                let Case item=json_case(data,ref mut c,pool)?;
                let bool stdin=switch(item.input){case .Stdin:{true}case .File:{false}case .None:{false}};
                if(stdin && stdin_seen){return .err(json::error(.Value,offset));}
                stdin_seen=stdin_seen || stdin;
                if(!vec::push<Case>(rows,item).is_ok){return .err(json::error(.Allocation,offset));}
                count+=1;
                if(c.token.kind==93){break;}
                discard json::take(data,ref mut c,44)?;
            }
            discard json::take(data,ref mut c,93)?;
            *error_row=0;
        }
        if(c.token.kind==125){break;}
        discard json::take(data,ref mut c,44)?;
    }
    discard json::complete(ref seen,c.token.begin)?;
    discard json::take(data,ref mut c,125)?;
    if(c.token.kind!=0){return .err(json::error(.Json,c.token.begin));}
    return .ok(count);
}
