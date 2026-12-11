module cli_routes;

import render as render;
import source_snapshot as snapshots;

pub enum Route {
    Evaluate; Source; SourceInput; LinuxSourceInput; BufferOutput; LinuxBufferOutput;
    Project; ConfiguredProject; EffectiveConfig; LinuxConfiguredProject;
    Host; Interactive; WindowsSource; WindowsProject; BrokeredProject;
}
pub enum Isolation { None; ConfiguredProject; ProjectReplay; ConfiguredProject16k; }
pub enum ScalarRule { EvalI32; EvalI64; TestI32; TestI64; }

pub fn bool scalar_isolation(ScalarRule rule){
    return switch(rule){
        case .EvalI32:{true}case .EvalI64:{true}
        case .TestI32:{false}case .TestI64:{true}
    };
}

pub fn ref u8[] scalar_worker_route(bool windows){
    if(windows){return b"windows-scalar-worker";}
    return b"linux-scalar-worker";
}

pub fn ref u8[] isolation_name(Isolation profile){
    switch(profile){
        case .None:{return b"";}
        case .ConfiguredProject:{return b"configured-project";}
        case .ProjectReplay:{return b"configured-project-replay";}
        case .ConfiguredProject16k:{return b"configured-project-16k";}
    };
    return b"";
}
pub fn bool wide_isolation(Isolation profile){
    return switch(profile){case .ConfiguredProject16k:{true}case .None:{false}
        case .ConfiguredProject:{false}case .ProjectReplay:{false}};
}

// All options are already parsed. A route decision does not open files or
// resolve grants. Those checks belong to the selected execution path.
pub struct Request {
    render::Format format;
    bool run; bool evaluate; bool project; bool isolated; bool common_isolation; bool replay_isolation; bool wide_isolation; bool interactive;
    bool fuel; bool expanded; bool wide; bool entry_input; bool source_manifest; bool effective_config;
    bool policy; bool run_file; bool catalog; bool replies; bool adapter; bool input; bool output; bool buffer_output;
}

pub fn Request request(){
    return Request{.format=.Json,.run=false,.evaluate=false,.project=false,.isolated=false,.common_isolation=false,
        .replay_isolation=false,.wide_isolation=false,.interactive=false,
        .fuel=false,.expanded=false,.wide=false,.entry_input=false,.source_manifest=false,.effective_config=false,
        .policy=false,.run_file=false,.catalog=false,.replies=false,.adapter=false,.input=false,.output=false,.buffer_output=false};
}

fn bool configured(ref Request r){return r.policy && r.run_file;}
fn bool valid_configuration(ref Request r){
    return configured(r) && !r.fuel && (!r.run || !render::text_mode(r.format));
}
fn bool valid_host(ref Request r){
    return r.catalog && configured(r) && r.run==(r.replies || r.adapter) &&
        !(r.replies && r.adapter) && !r.fuel && (!r.output || !render::text_mode(r.format));
}

pub enum Rejection {
    Command; MissingSource; MissingScalarValue; MissingCases; Flag; Fuel; Timeout; IsolationProfile;
    EvalArgument; EvalI64Argument; ConsoleOptions;
    CommonIsolationOptions; InteractiveOptions; EntryOptions; SourceManifestFormat;
    EffectiveConfigOptions; ExpandedOptions; WideOptions; PlatformOptions;
    HostOptions; ConfigurationOptions; OutputOptions;
}
pub fn u8 rejection_kind(Rejection reason){
    return switch(reason){
        case .PlatformOptions:{11}
        case .Command:{10}case .MissingSource:{10}case .MissingScalarValue:{10}case .MissingCases:{10}
        case .Flag:{10}case .Fuel:{10}case .Timeout:{10}case .IsolationProfile:{10}
        case .EvalArgument:{10}case .EvalI64Argument:{10}case .ConsoleOptions:{10}
        case .CommonIsolationOptions:{10}case .InteractiveOptions:{10}case .EntryOptions:{10}
        case .SourceManifestFormat:{10}case .EffectiveConfigOptions:{10}case .ExpandedOptions:{10}
        case .WideOptions:{10}case .HostOptions:{10}case .ConfigurationOptions:{10}case .OutputOptions:{10}
    };
}

pub fn Result<Route,Rejection> resolve(bool windows,ref Request r){
    let bool configuring=r.policy || r.run_file;
    let bool host=r.catalog || r.replies || r.adapter;
    let bool replay=r.replay_isolation;
    let bool pure=r.common_isolation || r.wide_isolation;
    if(r.buffer_output){
        if(r.evaluate || (r.project && r.run && !r.input) || (r.isolated && (!r.run || !r.project || windows)) || pure || replay || r.interactive || configuring || host ||
            r.expanded || r.wide || r.output || r.source_manifest || r.effective_config || render::text_mode(r.format)){
            return .err(.OutputOptions);
        }
        return .ok(if(r.isolated){.LinuxBufferOutput}else{.BufferOutput});
    }
    if(replay || pure){
        if(!r.run || !r.project || !valid_configuration(r) || r.evaluate ||
           r.isolated || r.interactive || r.entry_input || r.source_manifest || r.effective_config || r.expanded || r.wide){
            return .err(.CommonIsolationOptions);
        }
        if((pure && (!r.input || host || replay)) || (replay && (!valid_host(r) || !r.replies)) ||
            (r.wide_isolation && r.output)){
            return .err(.CommonIsolationOptions);
        }
        return .ok(.BrokeredProject);
    }
    if(r.interactive){
        if(!r.run || r.evaluate || r.isolated || !render::text_mode(r.format) ||
            r.fuel || r.input || r.output || configuring || host || r.expanded || r.wide ||
            r.entry_input || r.source_manifest || r.effective_config){return .err(.InteractiveOptions);}
        return .ok(.Interactive);
    }
    if((r.entry_input || r.source_manifest) && (r.isolated || r.catalog || configuring)){return .err(.EntryOptions);}
    if(r.source_manifest && !render::legacy_json(r.format)){return .err(.SourceManifestFormat);}
    if(r.effective_config && (!render::legacy_json(r.format) || r.isolated || r.catalog ||
        !configured(r) || r.entry_input || r.source_manifest)){return .err(.EffectiveConfigOptions);}
    if(r.expanded && (r.isolated || configuring || host || r.output)){return .err(.ExpandedOptions);}
    if(r.wide && (!r.project || r.expanded || r.isolated || configuring || host || r.output)){return .err(.WideOptions);}
    let bool linux_isolated=!windows && r.isolated;
    let bool linux_configured=linux_isolated && r.project && configured(r);
    if(linux_configured && r.run && r.adapter && valid_host(r)){return .ok(.BrokeredProject);}
    if(r.evaluate){return .ok(.Evaluate);}
    if(!windows && ((r.adapter && (!r.project || r.isolated || r.replies)) || linux_isolated &&
        (!r.run || !r.input || host ||
         (!linux_configured && (r.project || configuring || r.output))))){return .err(.PlatformOptions);}
    if(windows && r.isolated){return select_windows_worker(r,host,configuring);}
    if(host || (!r.project && configuring)){
        if(!valid_host(r) || (!r.project && r.input)){return .err(.HostOptions);}
        return .ok(.Host);
    }
    if(configuring){
        if(!valid_configuration(r)){return .err(.ConfigurationOptions);}
        return .ok(if(r.effective_config){.EffectiveConfig}
            else if(linux_configured){.LinuxConfiguredProject}else{.ConfiguredProject});
    }
    if(r.output){return .err(.OutputOptions);}
    if(r.project){return .ok(.Project);}
    if(linux_isolated){return .ok(.LinuxSourceInput);}
    return .ok(if(r.entry_input || r.input){.SourceInput}else{.Source});
}

fn Result<Route,Rejection> select_windows_worker(ref Request r,bool host,bool configuring){
    if(host || configuring){
        if(!r.project){return .err(.PlatformOptions);}
        let bool valid=if(host){valid_host(r)}else{valid_configuration(r)};
        return if(valid){.ok(.BrokeredProject)}else{.err(.ConfigurationOptions)};
    }
    if(r.input || r.output){return .err(.PlatformOptions);}
    return .ok(if(r.project){.WindowsProject}else{.WindowsSource});
}

pub fn Result<Route,u8> select(bool windows,ref Request r){
    return switch(resolve(windows,r)){
        case .ok(route):{.ok(route)}case .err(reason):{.err(rejection_kind(reason))}
    };
}

pub enum ProjectProfile { Ordinary; Expanded; Trusted16k; ScalarI64; Isolated16k; BufferProject; }
pub struct SourceLimits { usize files; usize bytes; }

pub fn ProjectProfile project_profile(bool expanded,bool wide){
    return if(wide){.Trusted16k}else if(expanded){.Expanded}else{.Ordinary};
}
pub fn ref u8[] profile_name(ProjectProfile profile){
    switch(profile){
        case .Ordinary:{return b"ordinary";}
        case .Expanded:{return b"expanded";}
        case .Trusted16k:{return b"trusted-16k";}
        case .BufferProject:{return b"buffer-project";}
        case .ScalarI64:{return b"scalar-i64";}
        case .Isolated16k:{return b"isolated-16k";}
    };
    return b"";
}
pub fn SourceLimits project_limits(ProjectProfile profile){
    let usize files=switch(profile){
        case .Ordinary:{snapshots::file_limit()}case .Expanded:{snapshots::expanded_file_limit()}
        case .Trusted16k:{snapshots::file_limit()} case .BufferProject:{4}case .ScalarI64:{4}case .Isolated16k:{snapshots::file_limit()}
    };
    let usize bytes=switch(profile){
        case .Ordinary:{snapshots::source_limit()}case .Expanded:{snapshots::source_limit()}
        case .Trusted16k:{snapshots::wide_limit()} case .BufferProject:{snapshots::source_limit()}case .ScalarI64:{snapshots::wide_limit()}case .Isolated16k:{snapshots::wide_limit()}
    };
    return SourceLimits{.files=files,.bytes=bytes};
}
pub fn SourceLimits source_limits(ref Request request){
    if(request.project){return project_limits(requested_project_profile(request));}
    return SourceLimits{.files=1,.bytes=snapshots::source_limit()};
}
pub fn ProjectProfile requested_project_profile(ref Request request){
    if(request.project && request.buffer_output){return .BufferProject;}
    return if(request.wide_isolation){.Isolated16k}else{project_profile(request.expanded,request.wide)};
}

pub struct Capabilities {
    bool ordinary_source_input; bool ordinary_project_input; bool configured_project_input;
    bool catalog_project_input; bool catalog_source_input; bool configured_project_output;
    bool replies; bool adapter; bool source_adapter; bool isolated_project_adapter;
    bool isolation; bool isolated_source_input; bool isolated_project_input; bool common_isolated_project; bool isolated_project_replay;
    bool isolated_project_16k; bool buffer_check; bool buffer_run; bool buffer_project_check; bool buffer_project_run; bool isolated_buffer_run;
}

pub fn bool interactive_available(bool windows){
    let Request r=Request{.format=.Text,.run=true,.evaluate=false,.project=false,.isolated=false,.common_isolation=false,
        .replay_isolation=false,.wide_isolation=false,.interactive=true,
        .fuel=false,.expanded=false,.wide=false,.entry_input=false,.source_manifest=false,.effective_config=false,
        .policy=false,.run_file=false,.catalog=false,.replies=false,.adapter=false,.input=false,.output=false,.buffer_output=false};
    return select(windows,ref r).is_ok;
}

// Probe the same selector with representative, fully specified option sets.
pub fn Capabilities capabilities(bool windows){
    var Request r=request();
    r.run=true;
    r.input=true;
    let bool ordinary_source=select(windows,ref r).is_ok;
    var Request buffer=request();
    buffer.buffer_output=true;
    let bool buffer_check=select(windows,ref buffer).is_ok;
    buffer.run=true;
    buffer.input=true;
    let bool buffer_run=select(windows,ref buffer).is_ok;
    buffer.project=true;
    let bool project_run=select(windows,ref buffer).is_ok;
    buffer.isolated=true;
    let bool isolated_buffer=select(windows,ref buffer).is_ok;
    buffer.isolated=false;buffer.run=false;buffer.input=false;
    let bool project_check=select(windows,ref buffer).is_ok;
    r.isolated=true;
    let bool isolated_source=select(windows,ref r).is_ok;
    r.isolated=false;
    r.project=true;
    let bool ordinary_project=select(windows,ref r).is_ok;
    r.policy=true;
    r.run_file=true;
    let bool configured_project=select(windows,ref r).is_ok;
    r.isolated=true;
    let bool isolated_project=select(windows,ref r).is_ok;
    r.isolated=false;
    r.common_isolation=true;
    let bool common_project=select(windows,ref r).is_ok;
    r.common_isolation=false;
    r.wide_isolation=true;
    let bool wide_project=select(windows,ref r).is_ok;
    r.wide_isolation=false;
    r.replay_isolation=true;
    r.catalog=true;
    r.replies=true;
    let bool isolated_replay=select(windows,ref r).is_ok;
    r.replay_isolation=false;
    r.catalog=false;
    r.replies=false;
    r.output=true;
    let bool output=select(windows,ref r).is_ok;
    r.output=false;
    r.catalog=true;
    r.replies=true;
    let bool catalog_project=select(windows,ref r).is_ok;
    r.project=false;
    let bool catalog_source=select(windows,ref r).is_ok;
    r.input=false;
    let bool replies=select(windows,ref r).is_ok;
    r.replies=false;
    r.adapter=true;
    let bool source_adapter=select(windows,ref r).is_ok;
    r.project=true;
    let bool adapter=select(windows,ref r).is_ok;
    r.isolated=true;
    let bool isolated_adapter=select(windows,ref r).is_ok;
    return Capabilities{.buffer_check=buffer_check,.buffer_run=buffer_run,
        .buffer_project_check=project_check,.buffer_project_run=project_run,.isolated_buffer_run=isolated_buffer,
        .ordinary_source_input=ordinary_source,.ordinary_project_input=ordinary_project,
        .configured_project_input=configured_project,.catalog_project_input=catalog_project,
        .catalog_source_input=catalog_source,.configured_project_output=output,.replies=replies,.adapter=adapter,.source_adapter=source_adapter,
        .isolated_project_adapter=isolated_adapter,
        .isolation=isolated_source || isolated_project,.isolated_source_input=isolated_source,.isolated_project_input=isolated_project,
        .common_isolated_project=common_project,.isolated_project_replay=isolated_replay,.isolated_project_16k=wide_project};
}
