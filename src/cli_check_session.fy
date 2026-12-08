module cli_check_session;

import cli_project as project;
import cli_route_report as report;
import cli_routes as routes;
import errors as errors;
import json_tokens as json;
import render as render;
import source_snapshot as sources;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import std::vec as vec;

unsafe extern C fn u32 bc_cli_check_session_open();
unsafe extern C fn u32 bc_cli_check_session_read(ptr mut u8 data,usize capacity,ptr mut usize length);
unsafe extern C fn u32 bc_cli_check_session_write(ptr u8 data,usize length);

pub fn ref u8[] command_name(){return b"check-session";}

struct ArgumentError { routes::Rejection reason; usize argument; }
fn Result<usize,ArgumentError> arguments(usize argc,usize first){
    if(argc<=first+1){return .err(ArgumentError{.reason=.MissingSource,.argument=1});}
    if(!project::selected(first+1)){return .err(ArgumentError{.reason=.Flag,.argument=1});}
    if(argc<=first+2){return .err(ArgumentError{.reason=.MissingSource,.argument=2});}
    if(argc>first+3){return .err(ArgumentError{.reason=.Flag,.argument=3});}
    return .ok(first+2);
}

@effects(console,filesystem)
pub fn i32 cli(usize argc,usize first,bool explain,bool windows){
    let usize path=switch(arguments(argc,first)){
        case .ok(v):{v}
        case .err(e):{
            return if(explain){report::reject(windows,e.reason,e.argument)}
                else{render::selected_outcome(.Text,false,true,0,errors::absent(10,0),0)};
        }
    };
    if(explain){
        var routes::Request selected=routes::request();selected.project=true;
        return report::approve_named(windows,command_name(),command_name(),ref selected);
    }
    return execute(path);
}

@effects(console)
pub fn bool usage(){
    return io::write("browniec check-session --project FILE\n").is_ok;
}

struct Request { u8 profile; bool entry_input; }
resource Cached { Request request; project::ProjectInput input; project::Check result; cleanup {} }

fn Result<Request,json::Error> request(ref u8[] source){
    var json::State s=json::start(source)?;
    var Request out=Request{.profile=0,.entry_input=false};
    var bool have_profile=false;var bool have_input=false;
    if(s.kind!=123){return .err(invalid(s));}
    discard json::next(source,ref mut s)?;
    if(s.kind!=125){
        while(true){
            var u8[16] name=[0;16];
            let usize size=json::decode(source,s,ref mut name)?;
            discard json::next(source,ref mut s)?;
            if(s.kind!=58){return .err(invalid(s));}
            discard json::next(source,ref mut s)?;
            if(bytes::equal(ref name[..size],b"profile") && !have_profile){
                var u8[16] value=[0;16];
                let usize n=json::decode(source,s,ref mut value)?;
                if(bytes::equal(ref value[..n],routes::profile_name(.Expanded))){out.profile=1;}
                else if(bytes::equal(ref value[..n],routes::profile_name(.Trusted16k))){out.profile=2;}
                else if(!bytes::equal(ref value[..n],routes::profile_name(.Ordinary))){return .err(invalid(s));}
                have_profile=true;
            }else if(bytes::equal(ref name[..size],b"entry_input") && !have_input && (s.kind==3 || s.kind==4)){
                out.entry_input=s.kind==3;have_input=true;
            }else{return .err(invalid(s));}
            discard json::next(source,ref mut s)?;
            if(s.kind==125){break;}
            if(s.kind!=44){return .err(invalid(s));}
            discard json::next(source,ref mut s)?;
        }
    }
    discard json::next(source,ref mut s)?;
    if(s.kind!=0){return .err(invalid(s));}
    return .ok(out);
}
fn json::Error invalid(json::State state){return json::Error{.kind=1,.offset=state.begin};}

fn Result<bool,bytes::BufferError> response(ref u8[] cache,project::Check result,Option<ref project::ProjectInput> input){
    let Option<ref sources::Snapshot> view=switch(input){case .some(p):{.some(project::snapshot(p))}case .none:{.none}};
    let bytes::Buffer detail=render::project_check_json(result.error,result.profile,view,result.at)?;
    let ref u8[] body=bytes::view(ref detail);
    var bytes::Buffer out=bytes::with_capacity(body.len+128)?;
    discard bytes::append(ref mut out,b"{\"schema\":\"browniec.check-session/v1\",\"cache\":\"")?;
    discard bytes::append(ref mut out,cache)?;
    discard bytes::append(ref mut out,b"\",\"exit_code\":")?;
    discard bytes::append_i64(ref mut out,if(result.error.kind==0){0}else{render::exit_code(result.error.kind) as i64})?;
    discard bytes::append(ref mut out,b",\"result\":")?;
    discard bytes::append(ref mut out,body[..body.len-1])?;
    discard bytes::append(ref mut out,b"}\n")?;
    let ref u8[] data=bytes::view(ref out);
    return .ok(unsafe{bc_cli_check_session_write(data as ptr u8,data.len)}!=0);
}

fn bool respond(ref u8[] cache,project::Check result,Option<ref project::ProjectInput> input){
    return switch(response(cache,result,input)){case .ok(v):{v}case .err(_):{false}};
}
fn bool check_request(Request selected,project::ProjectInput input,ref mut vec::Vec<Cached> cached){
    if(vec::len<Cached>(cached)!=0){
        let ref Cached previous=vec::at<Cached>(cached,0);
        if(previous.request.profile==selected.profile && previous.request.entry_input==selected.entry_input &&
            project::same_input(ref previous.input,ref input)){
            return respond(b"hit",previous.result,.some(ref input));
        }
    }
    let project::Check result=project::check(ref input,selected.entry_input);
    if(!respond(b"miss",result,.some(ref input))){return false;}
    discard vec::pop<Cached>(cached);
    if(result.error.kind==15){return true;}
    discard vec::push<Cached>(cached,Cached{.request=selected,.input=input,.result=result});
    return true;
}

fn bool process_request(Request selected,ref u8[] path,ref mut vec::Vec<Cached> cached){
    let bool wide=selected.profile==2;
    let routes::SourceLimits bounds=routes::project_limits(routes::project_profile(selected.profile==1,wide));
    return switch(project::acquire(path,bounds.files,wide)){
        case .ok(input):{check_request(selected,input,cached)}
        case .err(e):{discard vec::pop<Cached>(cached);respond(b"bypass",project::check_error(e),.none)}
    };
}

@effects(console,filesystem)
fn i32 execute(usize path_argument){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(path_argument,ref mut path)){case .ok(n):{n}case .err(_):{return 2;}};
    if(unsafe{bc_cli_check_session_open()}==0){return 7;}
    var vec::Vec<Cached> cached=vec::empty<Cached>();
    var u8[256] line=[0;256];
    while(true){
        var usize length=0;
        let u32 received=unsafe{bc_cli_check_session_read(ref mut line[..256] as ptr mut u8,line.len,ref mut length as ptr mut usize)};
        if(received==1){return 0;}
        if(received!=0 && received!=2){return 7;}
        let Result<Request,json::Error> parsed=if(received==2){.err(json::Error{.kind=2,.offset=256})}
            else{request(ref line[..length])};
        let bool written=switch(parsed){
            case .ok(selected):{process_request(selected,ref path[..size],ref mut cached)}
            case .err(e):{respond(b"bypass",project::check_error(errors::make(10,e.offset)),.none)}
        };
        if(!written){return 7;}
    }
    return 0;
}
