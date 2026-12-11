module cli_route_report;

import cli_routes as routes;
import lexer as lexer;
import render as render;
import std::bytes as bytes;
import std::io as io;
import std::process as process;
import std::text as text;

pub fn bool requested(usize argument,ref u8[] option){
    var u8[16] raw=[0;16];
    let usize size=switch(process::arg(argument,ref mut raw)){
        case .ok(v):{v}case .err(_):{return false;}
    };
    return lexer::equal(ref raw[..size],option);
}

fn ref u8[] name(routes::Route route){
    switch(route){
        case .Evaluate:{return b"evaluate";}case .Source:{return b"source";}case .SourceInput:{return b"source-input";}
        case .LinuxSourceInput:{return b"linux-source-worker";}case .Project:{return b"project";}
        case .LinuxBufferOutput:{return b"linux-buffer-worker";}
        case .BufferOutput:{return b"buffer-output";}
        case .ConfiguredProject:{return b"configured-project";}case .EffectiveConfig:{return b"effective-config";}
        case .LinuxConfiguredProject:{return b"linux-configured-worker";}case .Host:{return b"host";}
        case .Interactive:{return b"console";}case .WindowsSource:{return b"windows-source-worker";}
        case .WindowsProject:{return b"windows-project-worker";}case .BrokeredProject:{return b"brokered-project";}
    };
    return b"";
}

fn ref u8[] reason_name(routes::Rejection reason){
    switch(reason){
        case .Command:{return b"command";}case .MissingSource:{return b"missing_source";}
        case .MissingScalarValue:{return b"missing_scalar_value";}case .MissingCases:{return b"missing_cases";}
        case .Flag:{return b"invalid_or_conflicting_option";}case .Fuel:{return b"invalid_fuel";}
        case .Timeout:{return b"invalid_timeout";}case .IsolationProfile:{return b"unknown_isolation_profile";}
        case .EvalArgument:{return b"invalid_i32";}case .EvalI64Argument:{return b"invalid_i64";}
        case .ConsoleOptions:{return b"console_options";}
        case .CommonIsolationOptions:{return b"configured_project_isolation_options";}
        case .InteractiveOptions:{return b"interactive_options";}case .EntryOptions:{return b"entry_options";}
        case .SourceManifestFormat:{return b"source_manifest_requires_json";}
        case .EffectiveConfigOptions:{return b"effective_config_options";}case .ExpandedOptions:{return b"project_32_options";}
        case .WideOptions:{return b"project_16k_options";}case .PlatformOptions:{return b"unavailable_on_platform";}
        case .HostOptions:{return b"host_options";}case .ConfigurationOptions:{return b"configuration_options";}
        case .OutputOptions:{return b"output_options";}
    };
    return b"";
}

fn bool start(ref mut bytes::Buffer out,bool windows){
    return bytes::append(out,b"{\"schema\":\"browniec.route/v1\",\"platform\":\"").is_ok &&
        bytes::append(out,if(windows){b"windows"}else{b"linux"}).is_ok;
}

@effects(console)
fn i32 write(ref bytes::Buffer out,i32 status){
    return switch(text::validate_utf8(bytes::view(out))){
        case .ok(value):{if(io::write(value).is_ok){status}else{7}}
        case .err(_):{7}
    };
}

fn Result<usize,bytes::BufferError> append_profile(ref mut bytes::Buffer out,bool project,routes::ProjectProfile profile){
    discard bytes::append(out,b",\"project_profile\":")?;
    if(!project){return bytes::append(out,b"null");}
    discard bytes::append(out,b"\"")?;
    discard bytes::append(out,routes::profile_name(profile))?;
    return bytes::append(out,b"\"");
}

@effects(console)
pub fn i32 approve(bool windows,ref u8[] command,routes::Route route,ref routes::Request request){
    return approve_named(windows,command,name(route),request);
}

@effects(console)
pub fn i32 approve_named(bool windows,ref u8[] command,ref u8[] route,ref routes::Request request){
    return approve_profile(windows,command,route,request,routes::requested_project_profile(request));
}

@effects(console)
pub fn i32 approve_scalar_project(bool windows){
    var routes::Request request=routes::request();
    request.project=true;
    return approve_profile(windows,b"eval-i64",b"evaluate-project",ref request,.ScalarI64);
}

@effects(console)
fn i32 approve_profile(bool windows,ref u8[] command,ref u8[] route,ref routes::Request request,routes::ProjectProfile profile){
    let routes::SourceLimits limits=if(request.project){routes::project_limits(profile)}else{routes::source_limits(request)};
    let ref u8[] scope=if(request.project){b"project"}else{b"source"};
    let ref u8[] isolation=routes::isolation_name(if(request.wide_isolation){.ConfiguredProject16k}else if(request.replay_isolation){.ProjectReplay}
        else if(request.common_isolation){.ConfiguredProject}else{.None});
    var bytes::Buffer out=bytes::empty();
    if(!start(ref mut out,windows) ||
        !bytes::append(ref mut out,b"\",\"status\":\"accepted\",\"command\":\"").is_ok ||
        !bytes::append(ref mut out,command).is_ok ||
        !bytes::append(ref mut out,b"\",\"route\":\"").is_ok ||
        !bytes::append(ref mut out,route).is_ok ||
        !bytes::append(ref mut out,b"\",\"source_kind\":\"").is_ok ||
        !bytes::append(ref mut out,scope).is_ok ||
        !bytes::append(ref mut out,b"\",\"isolation_profile\":").is_ok ||
        !append_isolation(ref mut out,isolation,request.isolated).is_ok ||
        !append_profile(ref mut out,request.project,profile).is_ok ||
        !bytes::append(ref mut out,b",\"limits\":{\"source_files\":").is_ok ||
        !bytes::append_usize(ref mut out,limits.files).is_ok ||
        !bytes::append(ref mut out,b",\"total_source_bytes\":").is_ok ||
        !bytes::append_usize(ref mut out,limits.bytes).is_ok ||
        !bytes::append(ref mut out,b"}}\n").is_ok){return 7;}
    return write(ref out,0);
}

fn Result<usize,bytes::BufferError> append_isolation(ref mut bytes::Buffer out,ref u8[] profile,bool legacy){
    if(profile.len==0){return bytes::append(out,if(legacy){b"\"legacy\""}else{b"null"});}
    discard bytes::append(out,b"\"")?;
    discard bytes::append(out,profile)?;
    return bytes::append(out,b"\"");
}

@effects(console)
pub fn i32 reject(bool windows,routes::Rejection reason,usize argument){
    let u8 kind=routes::rejection_kind(reason);
    let ref u8[] code=if(kind==11){b"unavailable"}else{b"usage"};
    var bytes::Buffer out=bytes::empty();
    if(!start(ref mut out,windows) ||
        !bytes::append(ref mut out,b"\",\"status\":\"rejected\",\"error\":{\"kind\":\"").is_ok ||
        !bytes::append(ref mut out,code).is_ok ||
        !bytes::append(ref mut out,b"\",\"reason\":\"").is_ok ||
        !bytes::append(ref mut out,reason_name(reason)).is_ok ||
        !bytes::append(ref mut out,b"\",\"argument\":").is_ok){return 7;}
    let bool appended=if(argument==0){bytes::append(ref mut out,b"null").is_ok}
        else{bytes::append_usize(ref mut out,argument).is_ok};
    if(!appended || !bytes::append(ref mut out,b"}}\n").is_ok){return 7;}
    return write(ref out,render::exit_code(kind));
}
