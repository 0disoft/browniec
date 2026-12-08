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
struct Options { usize path; usize entries; }
fn usize entry_limit(){return 4;}
fn usize buffer_limit(){return 65536;}

fn Result<Options,ArgumentError> arguments(usize argc,usize first){
    if(argc<=first+1){return .err(ArgumentError{.reason=.MissingSource,.argument=1});}
    if(!project::selected(first+1)){return .err(ArgumentError{.reason=.Flag,.argument=1});}
    if(argc<=first+2){return .err(ArgumentError{.reason=.MissingSource,.argument=2});}
    if(argc==first+3){return .ok(Options{.path=first+2,.entries=1});}
    var u8[15] flag=[0;15];
    if(!process::arg(first+3,ref mut flag).is_ok || !bytes::equal(ref flag[..],b"--cache-entries")){
        return .err(ArgumentError{.reason=.Flag,.argument=3});
    }
    var u8[1] value=[0;1];
    let usize size=switch(process::arg(first+4,ref mut value)){case .ok(n):{n}case .err(_):{0}};
    if(size!=1 || value[0]<49 || value[0] as usize>48+entry_limit()){
        return .err(ArgumentError{.reason=.Flag,.argument=4});
    }
    if(argc>first+5){return .err(ArgumentError{.reason=.Flag,.argument=5});}
    return .ok(Options{.path=first+2,.entries=value[0] as usize-48});
}

@effects(console,filesystem)
pub fn i32 cli(usize argc,usize first,bool explain,bool windows){
    let Options options=switch(arguments(argc,first)){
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
    return execute(options);
}

@effects(console)
pub fn bool usage(){
    return io::write("browniec check-session --project FILE [--cache-entries 1..4]\n").is_ok;
}

struct Request { u8 profile; bool entry_input; }
resource Cached { Request request; project::ProjectInput input; project::Check result; usize charge; cleanup {} }
struct Cache { usize limit; usize buffers; }

fn void clear(ref mut Cache cache,ref mut vec::Vec<Cached> entries){
    discard vec::clear<Cached>(entries);
    cache.buffers=0;
}

fn Option<project::Check> lookup(ref vec::Vec<Cached> entries,Request selected,ref project::ProjectInput input){
    var usize i=0;
    while(i<vec::len<Cached>(entries)){
        let ref Cached previous=vec::at<Cached>(entries,i);
        if(previous.request.profile==selected.profile && previous.request.entry_input==selected.entry_input &&
            project::same_input(ref previous.input,input)){return .some(previous.result);}
        i+=1;
    }
    return .none;
}

fn Cached pop(ref mut vec::Vec<Cached> entries){
    return switch(vec::pop<Cached>(entries)){case .some(entry):{entry}case .none:{assert(false);pop(entries)}};
}

fn void evict(ref mut Cache cache,ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch){
    let usize moves=vec::len<Cached>(entries)-1;
    if(moves>0 && !vec::reserve<Cached>(scratch,moves).is_ok){clear(cache,entries);return;}
    // Move newer entries aside without duplicating their owned buffers.
    while(vec::len<Cached>(entries)>1){assert(vec::push<Cached>(scratch,pop(entries)).is_ok);}
    {let Cached disposed=pop(entries);cache.buffers-=disposed.charge;}
    while(!vec::is_empty<Cached>(scratch)){assert(vec::push<Cached>(entries,pop(scratch)).is_ok);}
}

fn void remember(ref mut Cache cache,ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch,
    Request request,project::ProjectInput input,project::Check result){
    if(result.error.kind==15){
        if(cache.limit==1){clear(cache,entries);}
        return;
    }
    let usize charge=project::retained_buffer_bytes(ref input);
    if(charge>buffer_limit()){return;}
    while(vec::len<Cached>(entries)==cache.limit || cache.buffers+charge>buffer_limit()){evict(cache,entries,scratch);}
    if(vec::push<Cached>(entries,Cached{.request=request,.input=input,.result=result,.charge=charge}).is_ok){
        cache.buffers+=charge;
    }
}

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
fn bool check_request(Request selected,project::ProjectInput input,ref mut Cache cached,
    ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch){
    switch(lookup(entries,selected,ref input)){
        case .some(previous):{return respond(b"hit",previous,.some(ref input));}
        case .none:{}
    };
    let project::Check result=project::check(ref input,selected.entry_input);
    if(!respond(b"miss",result,.some(ref input))){return false;}
    remember(cached,entries,scratch,selected,input,result);
    return true;
}

fn bool process_request(Request selected,ref u8[] path,ref mut Cache cached,
    ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch){
    let bool wide=selected.profile==2;
    let routes::SourceLimits bounds=routes::project_limits(routes::project_profile(selected.profile==1,wide));
    return switch(project::acquire(path,bounds.files,wide)){
        case .ok(input):{check_request(selected,input,cached,entries,scratch)}
        case .err(e):{clear(cached,entries);respond(b"bypass",project::check_error(e),.none)}
    };
}

@effects(console,filesystem)
fn i32 execute(Options options){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(options.path,ref mut path)){case .ok(n):{n}case .err(_):{return 2;}};
    if(unsafe{bc_cli_check_session_open()}==0){return 7;}
    var vec::Vec<Cached> entries=vec::empty<Cached>();
    var vec::Vec<Cached> scratch=vec::empty<Cached>();
    var Cache cached=Cache{.limit=options.entries,.buffers=0};
    var u8[256] line=[0;256];
    while(true){
        var usize length=0;
        let u32 received=unsafe{bc_cli_check_session_read(ref mut line[..256] as ptr mut u8,line.len,ref mut length as ptr mut usize)};
        if(received==1){return 0;}
        if(received!=0 && received!=2){return 7;}
        let Result<Request,json::Error> parsed=if(received==2){.err(json::Error{.kind=2,.offset=256})}
            else{request(ref line[..length])};
        let bool written=switch(parsed){
            case .ok(selected):{process_request(selected,ref path[..size],ref mut cached,ref mut entries,ref mut scratch)}
            case .err(e):{respond(b"bypass",project::check_error(errors::make(10,e.offset)),.none)}
        };
        if(!written){return 7;}
    }
    return 0;
}
