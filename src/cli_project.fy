module cli_project;

import anchored_source_loader as anchored;
import json_tokens as json;
import project_source_loader as loader;
import project_manifest as manifest;
import project_sources as binding;
import module_entry as entries;
import module_program as programs;
import standalone_tags as tags;
import module_index as modules;
import module_input_program as input_programs;
import module_input_entry as input_entries;
import cli_project_input as binary;
import cli_input_worker as worker;
import cli_source_manifest as source_manifest;
import cli_configured_project as configured;
import runtime_input as input;
import source_snapshot as sources;
import source_error as diagnostics;
import static_image as images;
import errors as errors;
import render as render;
import cli_routes as routes;
import std::bytes as bytes;
import std::process as process;

pub resource ProjectInput {
    manifest::Project metadata;
    sources::Snapshot snapshot;
    cleanup { }
}

pub fn bool selected(usize argument){
    var u8[9] flag=[0;9];
    let usize size=switch(process::arg(argument,ref mut flag)){case .ok(v):{v}case .err(_):{return false;}};
    return size==9 && bytes::equal(ref flag,b"--project");
}
pub struct Check { errors::Error error; sources::Span at; u8 profile; }

pub fn Check check_error(errors::Error error){
    return Check{.error=error,.at=sources::no_source(),.profile=0};
}
fn Check checked(u8 profile){
    return Check{.error=errors::absent(0,0),.at=sources::no_source(),.profile=profile};
}
fn Check located(diagnostics::Error error){
    return project_error(error.code,error.at);
}
fn Check project_error(errors::Error code,sources::Span at){
    if(at.source==sources::no_source().source && code.location!=errors::instruction_location()){
        return check_error(errors::absent(code.kind,0));
    }
    return Check{.error=code,.at=at,.profile=0};
}
pub fn ref manifest::Project metadata(ref ProjectInput project){return ref project.metadata;}
pub fn ref sources::Snapshot snapshot(ref ProjectInput project){return ref project.snapshot;}
pub fn usize retained_buffer_bytes(ref ProjectInput project){
    return manifest::string_capacity(ref project.metadata)+sources::wide_capacity(ref project.snapshot);
}

pub fn bool same_input(ref ProjectInput a,ref ProjectInput b){
    let ref manifest::Project left=ref a.metadata;
    let ref manifest::Project right=ref b.metadata;
    if(manifest::count(left)!=manifest::count(right) ||
        !bytes::equal(manifest::name(left),manifest::name(right)) ||
        !bytes::equal(manifest::entry_module(left),manifest::entry_module(right)) ||
        !bytes::equal(manifest::entry_function(left),manifest::entry_function(right))){return false;}
    var usize i=0;
    while(i<manifest::count(left)){
        if(!same_member(a,b,i)){return false;}
        i+=1;
    }
    return true;
}
fn bool same_member(ref ProjectInput a,ref ProjectInput b,usize i){
    let ref u8[] am=switch(manifest::module_name(ref a.metadata,i)){case .ok(v):{v}case .err(_):{return false;}};
    let ref u8[] bm=switch(manifest::module_name(ref b.metadata,i)){case .ok(v):{v}case .err(_):{return false;}};
    if(!bytes::equal(am,bm)){return false;}
    let ref u8[] an=switch(sources::name(ref a.snapshot,i)){case .ok(v):{v}case .err(_):{return false;}};
    let ref u8[] bn=switch(sources::name(ref b.snapshot,i)){case .ok(v):{v}case .err(_):{return false;}};
    if(!bytes::equal(an,bn)){return false;}
    let ref u8[] av=switch(sources::whole(ref a.snapshot,i)){case .ok(span):{
        switch(sources::view(ref a.snapshot,span)){case .ok(v):{v}case .err(_):{return false;}}
    }case .err(_):{return false;}};
    let ref u8[] bv=switch(sources::whole(ref b.snapshot,i)){case .ok(span):{
        switch(sources::view(ref b.snapshot,span)){case .ok(v):{v}case .err(_):{return false;}}
    }case .err(_):{return false;}};
    return bytes::equal(av,bv);
}

@effects(console,filesystem)
pub fn i32 execute(render::Format format,bool run,usize fuel,binary::Selection selection,bool entry_input,bool show_sources,
    bool expanded,bool wide){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(format,run,errors::absent(10,0),0);}
    };
    let routes::SourceLimits bounds=routes::project_limits(routes::project_profile(expanded,wide));
    let ProjectInput project=switch(acquire(ref path[..size],bounds.files,wide)){
        case .ok(v):{v}case .err(e):{return failure(format,run,e,0);}
    };
    if(!run && !show_sources){
        let Check result=check(ref project,entry_input || binary::specified(selection));
        if(result.error.kind==0){return render::selected_outcome(format,false,false,0,result.error,result.profile);}
        if(result.at.source==sources::no_source().source){return failure(format,false,result.error,result.profile);}
        return render::project_failure(format,false,result.error,ref project.snapshot,result.at,result.profile);
    }
    if(entry_input || binary::specified(selection)){
        return execute_with_input(ref project,format,run,fuel,selection,show_sources);
    }
    return execute_project(ref project,format,run,fuel,show_sources);
}
@effects(console,filesystem)
pub fn i32 execute_configured(render::Format format,bool run,configured::Selection settings,binary::Selection selection,
    bool effective_config,bool isolated){
    var u8[3072] path=[0;3072];
    let usize size=switch(process::arg(3,ref mut path)){
        case .ok(v):{v}case .err(_):{return failure(format,run,errors::absent(10,0),0);}
    };
    var bytes::Buffer data=bytes::empty();
    var anchored::Root root=switch(open_manifest(ref path[..size],ref mut data)){
        case .ok(v):{v}case .err(e):{return failure(format,run,e,0);}
    };
    let manifest::Project project=switch(parse_manifest(ref root,bytes::view(ref data))){
        case .ok(v):{v}case .err(e):{return failure(format,run,e,0);}
    };
    return configured::execute(format,run,settings,selection,ref project,ref mut root,effective_config,isolated);
}

pub fn Result<ProjectInput,errors::Error> acquire(ref u8[] path,usize maximum,bool wide){
    var bytes::Buffer data=bytes::empty();
    return acquire_raw(path,maximum,wide,ref mut data);
}
pub fn Result<ProjectInput,errors::Error> acquire_raw(ref u8[] path,usize maximum,bool wide,ref mut bytes::Buffer data){
    var anchored::Root root=open_manifest(path,data)?;
    let manifest::Project project=parse_manifest(ref root,bytes::view(data))?;
    switch(bytes::resize_zeroed(data,anchored::manifest_bytes(ref root))){
        case .ok(_):{}case .err(_):{return .err(errors::absent(15,0));}
    };
    if(manifest::requirements(ref project)!=0){return .err(errors::absent(11,0));}
    let usize count=manifest::count(ref project);
    if(count>maximum){return .err(errors::project_sources_limit(maximum,count));}
    // Smaller profiles enforce the manifest count above, then use the standard loader bank.
    let usize bank=if(maximum<loader::maximum_sources()){loader::maximum_sources()}else{maximum};
    let sources::Snapshot snapshot=switch(if(wide){loader::load_trusted(ref project,ref mut root,0)}
        else{loader::load_from_with_files(ref project,ref mut root,sources::source_limit(),0,bank)}){
        case .ok(v):{v}case .err(e):{return .err(errors::absent(acquisition_kind(e),0));}
    };
    return .ok(ProjectInput{.metadata=project,.snapshot=snapshot});
}

pub fn Check check(ref ProjectInput project,bool entry_input){
    let sources::Snapshot owned=switch(sources::duplicate(ref project.snapshot)){
        case .ok(v):{v}case .err(_):{return check_error(errors::absent(15,0));}
    };
    if(entry_input){
        let input_entries::InputEntry entry=switch(binding::select_input(ref project.metadata,owned)){
            case .ok(v):{v}case .err(e):{return project_error(diagnostics::binding(e),e.at);}
        };
        let ref modules::Index index=input_entries::index(ref entry);
        let bool tagged=switch(tags::project_feature(index,false)){
            case .ok(v):{v}case .err(e):{return located(e);}
        };
        if(tagged){
            return switch(tags::compile_index(index,input_entries::selected(ref entry),true)){
                case .ok(_):{checked(9)}case .err(e):{located(e)}
            };
        }
        return switch(input_programs::compile(entry,images::metadata_charge()+images::byte_limit())){
            case .ok(_):{checked(8)}case .err(e):{located(e)}
        };
    }
    let entries::Entry entry=switch(binding::select(ref project.metadata,owned)){
        case .ok(v):{v}case .err(e):{return project_error(diagnostics::binding(e),e.at);}
    };
    let bool tagged=switch(tags::selected_project(ref entry)){
        case .ok(v):{v}case .err(e):{return located(e);}
    };
    if(tagged){
        return switch(tags::compile_project(ref entry)){
            case .ok(_):{checked(9)}case .err(e):{located(e)}
        };
    }
    return switch(programs::compile(entry,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{checked(programs::profile(ref v))}case .err(e):{located(e)}
    };
}

pub fn u8 acquisition_kind(loader::Error error){
    return switch(error){
        case .Limit:{4}case .Acquisition:{9}case .Binding:{3}case .Compile:{3}case .Deadline:{errors::deadline_kind()}
    };
}

// Retain the anchor independently of the manifest buffer and decoded metadata.
pub fn Result<anchored::Root,errors::Error> open_manifest(ref u8[] path,ref mut bytes::Buffer data){
    if(!bytes::resize_zeroed(data,json::byte_limit()).is_ok){return .err(errors::absent(15,0));}
    return switch(anchored::open_project(path,bytes::view_mut(data))){
        case .ok(v):{.ok(v)}
        case .err(e):{.err(errors::absent(switch(e){case .Input:{9}case .Limit:{10}case .Allocation:{15}},0))}
    };
}

pub fn Result<manifest::Project,errors::Error> parse_manifest(ref anchored::Root root,ref u8[] data){
    return switch(manifest::parse(data[..anchored::manifest_bytes(root)])){
        case .ok(v):{.ok(v)}
        case .err(e):{
            let u8 kind=switch(e.kind){
                case .Allocation:{15}case .Json:{10}case .Limit:{10}case .Unknown:{10}
                case .Duplicate:{10}case .Missing:{10}case .Value:{10}case .Bounds:{10}
            };
            .err(errors::make(kind,e.offset))
        }
    };
}
@effects(console)
fn i32 execute_project(ref ProjectInput project,render::Format format,bool run,usize fuel,bool show_sources){
    let ref sources::Snapshot snapshot=ref project.snapshot;
    // Keep the original bytes available if binding or compilation consumes its input.
    let sources::Snapshot owned=switch(sources::duplicate(snapshot)){
        case .ok(v):{v}case .err(_):{return failure(format,run,errors::absent(15,0),0);}
    };
    let entries::Entry entry=switch(binding::select(ref project.metadata,owned)){
        case .ok(v):{v}
        case .err(e):{return binding_failure(format,run,snapshot,e);}
    };
    let bool tagged=switch(tags::selected_project(ref entry)){
        case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,snapshot,e.at,0);}
    };
    if(tagged){return execute_tagged(ref entry,project,format,run,fuel,show_sources);}
    return execute_entry(entry,project,format,run,fuel,show_sources);
}
@effects(console)
fn i32 failure(render::Format format,bool run,errors::Error error,u8 profile){
    return render::selected_outcome(format,run,true,0,error,profile);
}
@effects(console)
fn i32 execute_tagged(ref entries::Entry entry,ref ProjectInput project,render::Format format,bool run,usize fuel,bool show_sources){
    let program=switch(tags::compile_project(entry)){
        case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,ref project.snapshot,e.at,0);}
    };
    if(show_sources){return source_manifest::publish(ref project.metadata,ref project.snapshot);}
    if(!run){return render::selected_outcome(format,false,false,0,errors::absent(0,0),9);}
    return switch(tags::run(ref program,fuel)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::absent(0,0),9)}
        case .err(e):{
            let diagnostics::Error mapped=if(e.location==0){diagnostics::map_unscoped(ref project.snapshot,e)}else{diagnostics::absent(e)};
            render::project_failure(format,true,e,ref project.snapshot,mapped.at,9)
        }
    };
}
@effects(console)
fn i32 execute_entry(entries::Entry entry,ref ProjectInput project,render::Format format,bool run,usize fuel,bool show_sources){
    let programs::Program program=switch(programs::compile(entry,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,ref project.snapshot,e.at,0);}
    };
    let u8 profile=programs::profile(ref program);
    if(show_sources){return source_manifest::publish(ref project.metadata,programs::snapshot(ref program));}
    if(!run){return render::selected_outcome(format,false,false,0,errors::absent(0,0),profile);}
    return switch(programs::run(ref program,fuel)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::absent(0,0),profile)}
        case .err(e):{render::project_failure(format,true,e.code,programs::snapshot(ref program),e.at,profile)}
    };
}

@effects(console)
fn i32 binding_failure(render::Format format,bool run,ref sources::Snapshot snapshot,modules::Error e){
    return render::project_failure(format,run,diagnostics::binding(e),snapshot,e.at,0);
}
@effects(console,filesystem)
fn i32 execute_with_input(ref ProjectInput project,render::Format format,bool run,usize fuel,binary::Selection selection,bool show_sources){
    let ref sources::Snapshot snapshot=ref project.snapshot;
    let sources::Snapshot owned=switch(sources::duplicate(snapshot)){
        case .ok(v):{v}case .err(_):{return failure(format,run,errors::absent(15,0),0);}
    };
    let input_entries::InputEntry entry=switch(binding::select_input(ref project.metadata,owned)){
        case .ok(v):{v}case .err(e):{return binding_failure(format,run,snapshot,e);}
    };
    let ref modules::Index index=input_entries::index(ref entry);
    let bool tagged=switch(tags::project_feature(index,false)){
        case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,snapshot,e.at,0);}
    };
    if(tagged){
        let program=switch(tags::compile_index(index,input_entries::selected(ref entry),true)){
            case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,snapshot,e.at,0);}
        };
        if(show_sources){return source_manifest::publish(ref project.metadata,snapshot);}
        if(!run){return render::selected_outcome(format,false,false,0,errors::absent(0,0),9);}
        let input::Snapshot payload=switch(binary::read(selection)){
            case .ok(v):{v}case .err(e):{return failure(format,true,e,9);}
        };
        return switch(worker::tagged(ref program,ref payload,fuel,sources::snapshot_bytes(snapshot),false)){
            case .ok(v):{render::selected_outcome(format,true,false,v,errors::absent(0,0),9)}
            case .err(e):{
                let at=if(e.location==0){diagnostics::map_unscoped(snapshot,e).at}else{sources::no_source()};
                render::project_failure(format,true,e,snapshot,at,9)
            }
        };
    }
    let input_programs::Program program=switch(input_programs::compile(entry,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return render::project_failure(format,run,e.code,snapshot,e.at,0);}
    };
    if(show_sources){return source_manifest::publish(ref project.metadata,input_programs::snapshot(ref program));}
    if(!run){return render::selected_outcome(format,false,false,0,errors::absent(0,0),8);}
    let input::Snapshot payload=switch(binary::read(selection)){
        case .ok(v):{v}case .err(e):{return failure(format,true,e,8);}
    };
    let ref sources::Snapshot retained=input_programs::snapshot(ref program);
    return switch(worker::retained(ref program,ref payload,fuel,false)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::absent(0,0),8)}
        case .err(e):{
            let sources::Span at=if(e.offset==0){sources::no_source()}else{diagnostics::map_unscoped(retained,e).at};
            render::project_failure(format,true,e,retained,at,8)
        }
    };
}
