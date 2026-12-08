module cli_routes;

import render as render;

pub enum Route {
    Evaluate; Source; SourceInput; LinuxSourceInput;
    Project; ConfiguredProject; EffectiveConfig; LinuxConfiguredProject;
    Host; Interactive; WindowsSource; WindowsProject; BrokeredProject;
}

// All options are already parsed. A route decision does not open files or
// resolve grants. Those checks belong to the selected execution path.
pub struct Request {
    render::Format format;
    bool run; bool evaluate; bool project; bool isolated; bool common_isolation; bool interactive;
    bool fuel; bool expanded; bool wide; bool entry_input; bool source_manifest; bool effective_config;
    bool policy; bool run_file; bool catalog; bool replies; bool adapter; bool input; bool output;
}

pub fn Request request(){
    return Request{.format=.Json,.run=false,.evaluate=false,.project=false,.isolated=false,.common_isolation=false,.interactive=false,
        .fuel=false,.expanded=false,.wide=false,.entry_input=false,.source_manifest=false,.effective_config=false,
        .policy=false,.run_file=false,.catalog=false,.replies=false,.adapter=false,.input=false,.output=false};
}

fn bool configured(ref Request r){return r.policy && r.run_file;}
fn bool valid_configuration(ref Request r){
    return configured(r) && !r.fuel && (!r.run || !render::text_mode(r.format));
}
fn bool valid_host(ref Request r){
    return r.catalog && configured(r) && r.run==(r.replies || r.adapter) &&
        !(r.replies && r.adapter) && !r.fuel && (!r.output || !render::text_mode(r.format));
}

pub fn Result<Route,u8> select(bool windows,ref Request r){
    let bool configuring=r.policy || r.run_file;
    let bool host=r.catalog || r.replies || r.adapter;
    if(r.common_isolation){
        if(!r.run || !r.project || !r.input || !valid_configuration(r) || host || r.evaluate ||
           r.isolated || r.interactive || r.entry_input || r.source_manifest || r.effective_config || r.expanded || r.wide){
            return .err(10);
        }
        return .ok(.BrokeredProject);
    }
    if(r.interactive){
        if(!r.run || r.evaluate || r.isolated || !render::text_mode(r.format) ||
            r.fuel || r.input || r.output || configuring || host || r.expanded || r.wide ||
            r.entry_input || r.source_manifest || r.effective_config){return .err(10);}
        return .ok(.Interactive);
    }
    if((r.entry_input || r.source_manifest) && (r.isolated || r.catalog || configuring)){return .err(10);}
    if(r.source_manifest && !render::legacy_json(r.format)){return .err(10);}
    if(r.effective_config && (!render::legacy_json(r.format) || r.isolated || r.catalog ||
        !configured(r) || r.entry_input || r.source_manifest)){return .err(10);}
    if(r.expanded && (r.isolated || configuring || host || r.output)){return .err(10);}
    if(r.wide && (!r.project || r.expanded || r.isolated || configuring || host || r.output)){return .err(10);}
    let bool linux_isolated=!windows && r.isolated;
    let bool linux_configured=linux_isolated && r.project && configured(r);
    if(linux_configured && r.run && r.adapter && valid_host(r)){return .ok(.BrokeredProject);}
    if(!windows && ((r.adapter && (!r.project || r.isolated || r.replies)) || linux_isolated &&
        (r.evaluate || !r.run || !r.input || host ||
         (!linux_configured && (r.project || configuring || r.output))))){return .err(11);}
    if(r.evaluate){return .ok(.Evaluate);}
    if(windows && r.isolated){return select_windows_worker(r,host,configuring);}
    if(host || (!r.project && configuring)){
        if(!valid_host(r) || (!r.project && r.input)){return .err(10);}
        return .ok(.Host);
    }
    if(configuring){
        if(!valid_configuration(r)){return .err(10);}
        return .ok(if(r.effective_config){.EffectiveConfig}
            else if(linux_configured){.LinuxConfiguredProject}else{.ConfiguredProject});
    }
    if(r.output){return .err(10);}
    if(r.project){return .ok(.Project);}
    if(linux_isolated){return .ok(.LinuxSourceInput);}
    return .ok(if(r.entry_input || r.input){.SourceInput}else{.Source});
}

fn Result<Route,u8> select_windows_worker(ref Request r,bool host,bool configuring){
    if(host || configuring){
        if(!r.project){return .err(11);}
        let bool valid=if(host){valid_host(r)}else{valid_configuration(r)};
        return if(valid){.ok(.BrokeredProject)}else{.err(10)};
    }
    if(r.input || r.output){return .err(11);}
    return .ok(if(r.project){.WindowsProject}else{.WindowsSource});
}

pub struct Capabilities {
    bool ordinary_source_input; bool ordinary_project_input; bool configured_project_input;
    bool catalog_project_input; bool catalog_source_input; bool configured_project_output;
    bool replies; bool adapter; bool source_adapter; bool isolated_project_adapter;
    bool isolation; bool isolated_source_input; bool isolated_project_input; bool common_isolated_project;
}

pub fn bool interactive_available(bool windows){
    let Request r=Request{.format=.Text,.run=true,.evaluate=false,.project=false,.isolated=false,.common_isolation=false,.interactive=true,
        .fuel=false,.expanded=false,.wide=false,.entry_input=false,.source_manifest=false,.effective_config=false,
        .policy=false,.run_file=false,.catalog=false,.replies=false,.adapter=false,.input=false,.output=false};
    return select(windows,ref r).is_ok;
}

// Probe the same selector with representative, fully specified option sets.
pub fn Capabilities capabilities(bool windows){
    var Request r=request();
    r.run=true;
    r.input=true;
    let bool ordinary_source=select(windows,ref r).is_ok;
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
    return Capabilities{.ordinary_source_input=ordinary_source,.ordinary_project_input=ordinary_project,
        .configured_project_input=configured_project,.catalog_project_input=catalog_project,
        .catalog_source_input=catalog_source,.configured_project_output=output,.replies=replies,.adapter=adapter,.source_adapter=source_adapter,
        .isolated_project_adapter=isolated_adapter,
        .isolation=isolated_source || isolated_project,.isolated_source_input=isolated_source,.isolated_project_input=isolated_project,
        .common_isolated_project=common_project};
}
