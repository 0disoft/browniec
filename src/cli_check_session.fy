module cli_check_session;

import anchored_source_loader as anchored;
import cli_configured_project as configured;
import cli_engine_diagnostics as engine_diagnostics;
import cli_local_file as files;
import cli_project as project;
import cli_run_configuration as config;
import cli_route_report as report;
import cli_routes as routes;
import errors as errors;
import json_tokens as json;
import host_wire as le;
import project_manifest as manifest;
import render as render;
import runtime_clock as clock;
import runtime_engine as engine;
import runtime_policy as policy;
import runtime_policy_json as policy_json;
import runtime_run_config as run_config;
import static_image as images;
import source_snapshot as sources;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import std::vec as vec;

unsafe extern C fn u32 bc_cli_check_session_open();
@ffi_borrow(data) @ffi_borrow(length)
unsafe extern C fn u32 bc_cli_check_session_read(ptr mut u8 data,usize capacity,ptr mut usize length);
@ffi_borrow(data)
unsafe extern C fn u32 bc_cli_check_session_write(ptr u8 data,usize length);

pub fn ref u8[] command_name(){return b"check-session";}

struct ArgumentError { routes::Rejection reason; usize argument; }
struct Options { usize path; usize entries; usize policy_file; usize run_file; }
fn usize entry_limit(){return 4;}
fn usize buffer_limit(){return 65536;}

fn Result<Options,ArgumentError> arguments(usize argc,usize first){
    if(argc<=first+1){return .err(ArgumentError{.reason=.MissingSource,.argument=1});}
    if(!project::selected(first+1)){return .err(ArgumentError{.reason=.Flag,.argument=1});}
    if(argc<=first+2){return .err(ArgumentError{.reason=.MissingSource,.argument=2});}
    var Options out=Options{.path=first+2,.entries=0,.policy_file=0,.run_file=0};
    var usize at=first+3;
    while(at<argc){
        let usize argument=at-first;
        if(out.entries==0 && report::requested(at,b"--cache-entries")){
            var u8[1] value=[0;1];
            let usize size=switch(process::arg(at+1,ref mut value)){case .ok(n):{n}case .err(_):{0}};
            if(size!=1 || value[0]<49 || value[0] as usize>48+entry_limit()){
                return .err(ArgumentError{.reason=.Flag,.argument=argument+1});
            }
            out.entries=value[0] as usize-48;
        }else if(out.policy_file==0 && report::requested(at,b"--policy")){
            if(at+1>=argc){return .err(ArgumentError{.reason=.Flag,.argument=argument});}
            out.policy_file=at+1;
        }else if(out.run_file==0 && report::requested(at,b"--run")){
            if(at+1>=argc){return .err(ArgumentError{.reason=.Flag,.argument=argument});}
            out.run_file=at+1;
        }else{return .err(ArgumentError{.reason=.Flag,.argument=argument});}
        at+=2;
    }
    if((out.policy_file==0)!=(out.run_file==0)){
        return .err(ArgumentError{.reason=.ConfigurationOptions,.argument=0});
    }
    if(out.entries==0){out.entries=1;}
    return .ok(out);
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
    var routes::Request selected=routes::request();selected.project=true;
    selected.policy=options.policy_file!=0;selected.run_file=options.run_file!=0;
    switch(routes::resolve(windows,ref selected)){
        case .ok(_):{}
        case .err(e):{return if(explain){report::reject(windows,e,0)}
            else{render::selected_outcome(.Text,false,true,0,errors::absent(routes::rejection_kind(e),0),0)};}
    };
    if(explain){
        let ref u8[] route=if(selected.policy){b"check-session-configured"}else{command_name()};
        return report::approve_named(windows,command_name(),route,ref selected);
    }
    return execute(options);
}

@effects(console)
pub fn bool usage(){
    return io::write("browniec check-session --project FILE [--policy FILE --run FILE] [--cache-entries 1..4]\n").is_ok;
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

fn Result<Request,json::Error> request(ref u8[] source,bool configured_session){
    var json::State s=json::start(source)?;
    var Request out=Request{.profile=0,.entry_input=false};
    var bool have_profile=false;var bool have_input=false;
    if(s.kind!=123){return .err(invalid(s));}
    discard json::next(source,ref mut s)?;
    if(s.kind!=125){
        if(configured_session){return .err(invalid(s));}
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

fn Result<bool,bytes::BufferError> response(bool v2,ref u8[] cache,project::Check result,Option<ref sources::Snapshot> input){
    let bytes::Buffer detail=render::project_check_json(result.error,result.profile,input,result.at)?;
    let ref u8[] body=bytes::view(ref detail);
    var bytes::Buffer out=bytes::with_capacity(body.len+128)?;
    discard bytes::append(ref mut out,if(v2){b"{\"schema\":\"browniec.check-session/v2\",\"cache\":\""}
        else{b"{\"schema\":\"browniec.check-session/v1\",\"cache\":\""})?;
    discard bytes::append(ref mut out,cache)?;
    discard bytes::append(ref mut out,b"\",\"exit_code\":")?;
    discard bytes::append_i64(ref mut out,if(result.error.kind==0){0}else{render::exit_code(result.error.kind) as i64})?;
    discard bytes::append(ref mut out,b",\"result\":")?;
    discard bytes::append(ref mut out,body[..body.len-1])?;
    discard bytes::append(ref mut out,b"}\n")?;
    let ref u8[] data=bytes::view(ref out);
    return .ok(unsafe{bc_cli_check_session_write(data as ptr u8,data.len)}!=0);
}

fn bool respond(bool v2,ref u8[] cache,project::Check result,Option<ref sources::Snapshot> input){
    return switch(response(v2,cache,result,input)){case .ok(v):{v}case .err(_):{false}};
}
fn bool check_request(Request selected,project::ProjectInput input,ref mut Cache cached,
    ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch){
    switch(lookup(entries,selected,ref input)){
        case .some(previous):{return respond(false,b"hit",previous,.some(project::snapshot(ref input)));}
        case .none:{}
    };
    let project::Check result=project::check(ref input,selected.entry_input);
    if(!respond(false,b"miss",result,.some(project::snapshot(ref input)))){return false;}
    remember(cached,entries,scratch,selected,input,result);
    return true;
}

fn bool process_request(Request selected,ref u8[] path,ref mut Cache cached,
    ref mut vec::Vec<Cached> entries,ref mut vec::Vec<Cached> scratch){
    let bool wide=selected.profile==2;
    let routes::SourceLimits bounds=routes::project_limits(routes::project_profile(selected.profile==1,wide));
    return switch(project::acquire(path,bounds.files,wide)){
        case .ok(input):{check_request(selected,input,cached,entries,scratch)}
        case .err(e):{clear(cached,entries);respond(false,b"bypass",project::check_error(e),.none)}
    };
}

// The exact manifest fixes member identity and order. Frame each member so
// moving identical bytes between files cannot produce a cache hit.
fn Result<bytes::Buffer,bytes::BufferError> configuration_key(ref u8[] metadata,ref u8[] ceiling,
    ref u8[] run,ref sources::Snapshot snapshot){
    let usize count=sources::count(snapshot);
    let usize size=12+metadata.len+ceiling.len+run.len+4*count+sources::snapshot_bytes(snapshot);
    if(size>buffer_limit()){return .ok(bytes::empty());}
    var u8[12] sizes=[0;12];
    le::write_le(metadata.len,ref mut sizes[..4]);
    le::write_le(ceiling.len,ref mut sizes[4..8]);
    le::write_le(run.len,ref mut sizes[8..]);
    var bytes::Buffer key=bytes::with_capacity(size)?;
    discard bytes::append(ref mut key,ref sizes[..])?;
    discard bytes::append(ref mut key,metadata)?;
    discard bytes::append(ref mut key,ceiling)?;
    discard bytes::append(ref mut key,run)?;
    var usize i=0;
    var u8[4] length=[0;4];
    while(i<count){
        let sources::Span span=switch(sources::whole(snapshot,i)){
            case .ok(v):{v}case .err(_):{return .ok(bytes::empty());}
        };
        let ref u8[] source=switch(sources::view(snapshot,span)){
            case .ok(v):{v}case .err(_):{return .ok(bytes::empty());}
        };
        le::write_le(source.len,ref mut length[..]);
        discard bytes::append(ref mut key,ref length[..])?;
        discard bytes::append(ref mut key,source)?;
        i+=1;
    }
    return .ok(key);
}

resource ConfiguredEntry { bytes::Buffer key; u8 profile; cleanup {} }
fn Option<u8> configured_hit(ref vec::Vec<ConfiguredEntry> entries,ref bytes::Buffer key){
    var usize i=0;
    while(i<vec::len<ConfiguredEntry>(entries)){
        let ref ConfiguredEntry entry=vec::at<ConfiguredEntry>(entries,i);
        if(bytes::equal(bytes::view(ref entry.key),bytes::view(key))){return .some(entry.profile);}
        i+=1;
    }
    return .none;
}

fn ConfiguredEntry configured_pop(ref mut vec::Vec<ConfiguredEntry> entries){
    return switch(vec::pop<ConfiguredEntry>(entries)){case .some(entry):{entry}case .none:{assert(false);configured_pop(entries)}};
}

fn void remember_configured(ref mut vec::Vec<ConfiguredEntry> entries,usize limit,bytes::Buffer key,u8 profile){
    let usize charge=bytes::capacity(ref key);
    if(charge>buffer_limit()){return;}
    var usize used=charge;
    var usize i=0;
    let usize count=vec::len<ConfiguredEntry>(entries);
    while(i<count){
        let ref ConfiguredEntry item=vec::at<ConfiguredEntry>(entries,i);
        used+=bytes::capacity(ref item.key);
        i+=1;
    }
    if(count==limit || used>buffer_limit()){
        // At most four entries. Retain newer entries that still fit.
        var vec::Vec<ConfiguredEntry> newer=vec::empty<ConfiguredEntry>();
        if(!vec::reserve<ConfiguredEntry>(ref mut newer,count).is_ok){discard vec::clear<ConfiguredEntry>(entries);}
        while(vec::len<ConfiguredEntry>(entries)>0 && (vec::len<ConfiguredEntry>(entries)+vec::len<ConfiguredEntry>(ref newer)==limit || used>buffer_limit())){
            while(vec::len<ConfiguredEntry>(entries)>1){assert(vec::push<ConfiguredEntry>(ref mut newer,configured_pop(entries)).is_ok);}
            let ConfiguredEntry oldest=configured_pop(entries);
            used-=bytes::capacity(ref oldest.key);
            while(!vec::is_empty<ConfiguredEntry>(ref newer)){assert(vec::push<ConfiguredEntry>(entries,configured_pop(ref mut newer)).is_ok);}
        }
    }
    discard vec::push<ConfiguredEntry>(entries,ConfiguredEntry{.key=key,.profile=profile});
}

fn project::Check configured_error(engine::Error failure){
    let errors::Error code=engine_diagnostics::configured_error(failure,true,0);
    return project::Check{.error=code,.at=failure.diagnostic.at,.profile=0};
}

@effects(console)
fn bool bypass_configured(errors::Error code,ref mut vec::Vec<ConfiguredEntry> entries){
    discard vec::clear<ConfiguredEntry>(entries);
    return respond(true,b"bypass",project::check_error(code),.none);
}

@effects(console,filesystem)
fn bool process_configured(Options options,ref u8[] path,ref mut vec::Vec<ConfiguredEntry> entries){
    var bytes::Buffer data=bytes::empty();
    var anchored::Root root=switch(project::open_manifest(path,ref mut data)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    let ref u8[] raw=bytes::view(ref data)[..anchored::manifest_bytes(ref root)];
    let manifest::Project metadata=switch(project::parse_manifest(ref root,raw)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    let files::File ceiling_file=switch(files::open(options.policy_file,policy_json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    let ref u8[] ceiling_bytes=files::view(ref ceiling_file);
    let policy::Policy ceiling=switch(config::parse_policy(ceiling_bytes)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    let files::File run_file=switch(files::open(options.run_file,policy_json::byte_limit(),10)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    let ref u8[] run_bytes=files::view(ref run_file);
    let run_config::RunConfig run=switch(config::parse_run(run_bytes,ref ceiling)){
        case .ok(v):{v}case .err(e):{return bypass_configured(e,entries);}
    };
    var engine::Engine owner=switch(engine::create_with_policy(ceiling)){
        case .ok(v):{v}case .err(e):{return bypass_configured(engine_diagnostics::configured_error(e,false,0),entries);}
    };
    let engine::AnchoredProjectCompile plan=switch(engine::plan_anchored_project_output(ref mut owner,ref metadata,ref run)){
        case .ok(v):{v}case .err(e):{return bypass_configured(configured_error(e).error,entries);}
    };
    return check_configured(options.entries,ref mut owner,plan,ref metadata,ref mut root,raw,ceiling_bytes,run_bytes,entries);
}

@effects(console)
fn bool configured_failure(ref manifest::Project metadata,ref anchored::Root root,engine::Error error){
    let project::Check result=configured_error(error);
    if(result.at.source<manifest::count(metadata) && result.error.location==0){
        switch(anchored::copy_collected(root,manifest::count(metadata),sources::source_limit(),sources::name_limit())){
            case .ok(snapshot):{return respond(true,b"miss",result,.some(ref snapshot));}
            case .err(_):{}
        };
    }
    return respond(true,b"miss",result,.none);
}

@effects(console)
fn bool check_configured(usize entry_limit,ref mut engine::Engine owner,engine::AnchoredProjectCompile plan,
    ref manifest::Project metadata,ref mut anchored::Root root,ref u8[] raw,ref u8[] ceiling_bytes,ref u8[] run_bytes,
    ref mut vec::Vec<ConfiguredEntry> entries){
    let sources::Snapshot snapshot=switch(engine::collect_anchored_project_output(owner,metadata,root,plan)){
        case .ok(v):{v}case .err(e):{return bypass_configured(configured_error(e).error,entries);}
    };
    // Allocation failure leaves the ordinary check available.
    let bytes::Buffer key=switch(configuration_key(raw,ceiling_bytes,run_bytes,ref snapshot)){
        case .ok(v):{v}case .err(_):{bytes::empty()}
    };
    let bool cacheable=bytes::len(ref key)!=0;
    if(cacheable){
        switch(configured_hit(entries,ref key)){
            case .some(profile):{
                if(clock::expired(plan.deadline)){return bypass_configured(errors::absent(errors::deadline_kind(),0),entries);}
                if(!engine::destroy(owner).is_ok){return bypass_configured(errors::absent(5,0),entries);}
                let project::Check result=project::Check{.error=errors::absent(0,0),.at=sources::no_source(),.profile=profile};
                return respond(true,b"hit",result,.none);
            }
            case .none:{}
        };
    }
    let usize program=switch(engine::compile_collected_project_output(owner,metadata,snapshot,plan,
        images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return configured_failure(metadata,root,e);}
    };
    let engine::PreviewEntry entry=switch(engine::preview_entry(owner,program)){
        case .ok(v):{v}case .err(e):{return bypass_configured(engine_diagnostics::configured_error(e,false,0),entries);}
    };
    let u8 profile=if(entry.tagged){9}else{8};
    if(!configured::finish_check(owner,program)){
        return respond(true,b"bypass",project::Check{.error=errors::absent(5,0),.at=sources::no_source(),.profile=profile},.none);
    }
    let project::Check result=project::Check{.error=errors::absent(0,0),.at=sources::no_source(),.profile=profile};
    if(!respond(true,b"miss",result,.none)){return false;}
    if(!cacheable){return true;}
    remember_configured(entries,entry_limit,key,profile);
    return true;
}

@effects(console,filesystem)
fn i32 execute(Options options){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(options.path,ref mut path)){case .ok(n):{n}case .err(_):{return 2;}};
    let bool v2=options.policy_file!=0;
    if(unsafe{bc_cli_check_session_open()}==0){return 7;}
    var vec::Vec<Cached> entries=vec::empty<Cached>();
    var vec::Vec<Cached> scratch=vec::empty<Cached>();
    var vec::Vec<ConfiguredEntry> configured_entries=vec::empty<ConfiguredEntry>();
    var Cache cached=Cache{.limit=options.entries,.buffers=0};
    var u8[256] line=[0;256];
    while(true){
        var usize length=0;
        let u32 received=unsafe{bc_cli_check_session_read(ref mut line[..256] as ptr mut u8,line.len,ref mut length as ptr mut usize)};
        if(received==1){return 0;}
        if(received!=0 && received!=2){return 7;}
        let Result<Request,json::Error> parsed=if(received==2){.err(json::Error{.kind=2,.offset=256})}
            else{request(ref line[..length],v2)};
        let bool written=switch(parsed){
            case .ok(selected):{
                if(v2){process_configured(options,ref path[..size],ref mut configured_entries)}
                else{process_request(selected,ref path[..size],ref mut cached,ref mut entries,ref mut scratch)}
            }
            case .err(e):{respond(v2,b"bypass",project::check_error(errors::make(10,e.offset)),.none)}
        };
        if(!written){return 7;}
    }
    return 0;
}
