module main;

import cli_input as input;
import cli_routes as routes;
import cli_route_report as route_report;
import cli_scalar_rules as scalar_rules;
import cli_test_project as test_project;
import cli_catalog_diff as catalog_diff;
import cli_catalog_hash as catalog_hash;
import cli_host_fixture as host_fixture;
import compiler as compiler;
import array_source as arrays;
import verifier as verifier;
import vm as vm;
import ir as ir;
import source_features as features;
import standalone_tags as wide_tags;
import errors as errors;
import lexer as lexer;
import render as render;
import program_image as programs;
import static_image as images;
import fuel as meter;
import std::process as process;
import std::io as io;
import ir_inspect as inspect;
import cli_project as projects;
import cli_project_input as project_input;
import cli_source_input as source_input;
import cli_buffer_output as buffer_output;
import cli_configured_project as configured;
import cli_host_command as hosts;
import cli_console as console;
import cli_check_session as check_session;
import worker_scalar_command as worker;
import worker_scalar_broker as broker;
import worker_project_command as project_worker;
import worker_project_broker as project_broker;

unsafe extern C fn u32 bc_cli_windows_features();

@effects(console)
fn i32 fail(render::Format format, bool run, u8 kind) {
    return render::selected_outcome(format,run,true,0,errors::absent(kind,0),0);
}

@effects(console, filesystem)
fn i32 main() {
    let usize argc = process::arg_count();
    if (argc < 2) { return fail(.Text, false, 10); }
    var u8[64] command = [0; 64];
    let usize command_length = switch (process::arg(1, ref mut command)) {
        case .ok(n): { n } case .err(_): { return fail(.Text, false, 10); }
    };
    let ref u8[] command_view = ref command;
    let bool windows=unsafe{bc_cli_windows_features()}!=0;
    if(lexer::equal(command_view[..command_length],check_session::command_name())){
        return check_session::cli(argc,1,false,windows);
    }
    if(lexer::equal(command_view[..command_length],b"worker")){
        if(argc!=2 || !windows){return 4;}
        return worker::execute();
    }
    if((argc==4 || argc==5) && lexer::equal(command_view[..command_length],b"--internal-scalar-broker")){
        if(!windows){return 4;}
        return broker::execute(argc==5);
    }
    if(argc==2 && lexer::equal(command_view[..command_length],b"--internal-project-worker")){
        if(!windows){return 4;}
        return project_worker::execute();
    }
    if((argc==4 || argc==6 || argc==7) && lexer::equal(command_view[..command_length],b"--internal-project-broker")){
        if(!windows){return 4;}
        return project_broker::execute(argc>=6,argc==7,false,false);
    }
    if(argc>=7 && argc<=9 && lexer::equal(command_view[..command_length],b"--internal-project-host-broker")){
        if(!windows){return 4;}
        return project_broker::execute(true,argc==9,true,false);
    }
    if(argc>=10 && lexer::equal(command_view[..command_length],b"--internal-project-process-broker")){
        if(!windows){return 4;}
        return project_broker::execute(true,(argc-7)%3==1,true,true);
    }
    if (lexer::equal(command_view[..command_length], b"--version")) {
        if (argc == 2) {
            return if (io::write("Brownie C experimental: brownie.m1-scalar/1, brownie.m2-array-read/1, brownie.m2-array-write/1, brownie.m2-array-copy/1, brownie.m2-struct-read/1, brownie.m2-struct-write/1, brownie.m2-struct-copy/1, brownie.m2-struct-nested/1\n").is_ok) { 0 } else { 7 };
        }
        var u8[16] option = [0; 16];
        let usize size = switch (process::arg(2, ref mut option)) {
            case .ok(n): { n } case .err(_): { return fail(.Text, false, 10); }
        };
        let ref u8[] view = ref option;
        if (argc != 3 || !lexer::equal(view[..size], b"--json")) { return fail(.Text, false, 10); }
        return render::version("{\"schema\":\"browniec.version/v1\",\"profile\":\"brownie.m1-scalar/1\",\"array_profile\":\"brownie.m2-array-read/1\",\"array_write_profile\":\"brownie.m2-array-write/1\",\"array_copy_profile\":\"brownie.m2-array-copy/1\",\"array_element_list_declarations\":true,\"array_element_list_arguments\":true,\"array_element_list_returns\":true,\"array_element_list_temporary_borrows\":true,\"array_element_list_replacement\":true,\"array_literal_projections\":true,\"array_expression_projections\":true,\"array_grouped_values\":true,\"grouped_assignment_targets\":true,\"scalar_local_compound_assignment\":true,\"array_selected_place_assignment\":true,\"array_element_compound_assignment\":true,\"array_utf8_element_lists\":true,\"struct_read_profile\":\"brownie.m2-struct-read/1\",\"struct_write_profile\":\"brownie.m2-struct-write/1\",\"struct_selected_place_assignment\":true,\"struct_field_compound_assignment\":true,\"struct_copy_profile\":\"brownie.m2-struct-copy/1\",\"struct_nested_profile\":\"brownie.m2-struct-nested/1\",\"struct_child_binding_initializers\":true,\"struct_child_path_initializers\":true,\"struct_subrecord_initializers\":true,\"struct_subrecord_assignment\":true,\"struct_subrecord_assignment_atomic\":true,\"struct_constructor_assignment\":true,\"struct_subrecord_constructor_assignment\":true,\"struct_helper_locals\":true,\"struct_parameters\":true,\"struct_field_shorthand\":true,\"struct_results\":true,\"record_expression_projections\":true,\"record_grouped_values\":true,\"if_expressions\":true,\"array_if_expressions\":true,\"record_if_expressions\":true,\"array_switch_expressions\":true,\"record_switch_expressions\":true,\"constructor_join_inference\":true,\"void_functions\":true,\"result_is_ok\":true,\"explicit_discard\":true,\"array_utf8_predicate\":true,\"array_utf8_call_results\":true,\"array_utf8_literals\":true,\"array_utf8_ranges\":true,\"array_utf8_temporary_ranges\":true,\"array_utf8_open_ranges\":true,\"array_utf8_dynamic_ranges\":true,\"array_utf8_temporary_dynamic_ranges\":true,\"array_utf8_computed_ranges\":true,\"array_utf8_temporary_computed_ranges\":true,\"array_utf8_slices\":true,\"array_slice_length\":true,\"array_slice_index\":true,\"array_slice_sub\":true,\"array_slice_alias\":true,\"array_slice_parameters\":true,\"array_slice_scalar_elements\":true,\"array_slice_mutable\":true,\"slice_selected_place_assignment\":true,\"slice_element_compound_assignment\":true,\"array_slice_mutable_parameters\":true,\"array_slice_mutable_reborrow\":true,\"array_slice_reborrow_owned_arguments\":true,\"array_slice_reborrow_array_results\":true,\"array_slice_reborrow_record_results\":true,\"array_slice_array_arguments\":true,\"array_slice_array_range_arguments\":true,\"array_slice_named_range_arguments\":true,\"array_slice_temporary_arguments\":true,\"reference_profile\":\"brownie.m2-reference/1\",\"byte_literals\":true,\"text_literals\":true,\"immutable_byte_views\":true,\"shared_byte_parameters\":true,\"standalone_array_record_tags\":true,\"standalone_owned_buffer\":true,\"standalone_alloc_error\":true,\"standalone_nested_scalar_tags\":true,\"standalone_wide_scalar_tags\":true,\"standalone_array_slice_results\":true,\"shared_byte_results\":true,\"core\":true,\"restricted\":false",windows);
    }
    if (lexer::equal(command_view[..command_length], b"--help") && argc == 2) {
        return help(windows);
    }
    if(lexer::equal(command_view[..command_length],b"test-project")){return test_project::cli(argc);}
    if(lexer::equal(command_view[..command_length],b"catalog-diff")){return catalog_diff::cli(argc);}
    if(lexer::equal(command_view[..command_length],b"catalog-hash")){return catalog_hash::cli(argc);}
    if(lexer::equal(command_view[..command_length],b"host-fixture")){return host_fixture::cli(argc);}
    if(lexer::equal(command_view[..command_length],b"inspect")){
        if(route_report::requested(2,b"--route") && route_report::requested(3,b"--")){
            if(route_report::requested(4,check_session::command_name())){return check_session::cli(argc,4,true,windows);}
            if(route_report::requested(4,b"console")){return hosts::console_command(argc,4,true,windows);}
            return source_command(argc,4,true,windows);
        }
        return inspect::cli(windows);
    }
    if(lexer::equal(command_view[..command_length],b"console")){return hosts::console_command(argc,1,false,windows);}
    return source_command(argc,1,false,windows);
}

@effects(console)
fn i32 source_failure(bool explain,bool windows,render::Format format,bool run,bool eval,routes::Rejection reason,usize argument){
    return if(explain){route_report::reject(windows,reason,argument)}
        else{command_failure(format,run,eval,routes::rejection_kind(reason))};
}

@effects(console,filesystem)
fn i32 source_command(usize argc,usize first,bool explain,bool windows){
    var u8[64] command=[0;64];
    let usize command_length=switch(process::arg(first,ref mut command)){
        case .ok(n):{n}case .err(_):{return source_failure(explain,windows,.Text,false,false,.Command,0);}
    };
    let ref u8[] command_name=ref command[..command_length];
    if(lexer::equal(command_name,b"test-i32")){return scalar_rules::test(argc,first,explain,windows,false);}
    if(lexer::equal(command_name,b"test-i64")){return scalar_rules::test(argc,first,explain,windows,true);}
    if(lexer::equal(command_name,b"eval-i64")){return scalar_rules::eval_i64(argc,first,explain,windows);}
    let bool eval=lexer::equal(command_name,b"eval-i32");
    let bool run = eval || lexer::equal(command_name, b"run");
    if (!run && !lexer::equal(command_name, b"check")) {
        return source_failure(explain,windows,.Text,false,false,.Command,0);
    }
    if(argc<first+2){return source_failure(explain,windows,.Text,run,false,.MissingSource,1);}
    let bool project=!eval && projects::selected(first+1);
    if(explain && project && argc<first+3){return route_report::reject(windows,.MissingSource,2);}
    var render::Format format = .Text;
    var bool fuel_seen = false;
    var bool isolated = false;
    var routes::Isolation isolation_profile = .None;
    var bool interactive = false;
    var usize timeout_ms = 0;
    var bool expanded_project = false;
    var bool wide_project = false;
    var bool entry_input = false;
    var bool source_manifest = false;
    var bool effective_config = false;
    var bool returns_buffer = false;
    var bool compile_fuel_seen=false;
    var usize compile_fuel=buffer_output::compile_fuel_limit();
    var usize output_limit=0;
    var usize catalog_file=0;
    var usize reply_file=0;
    var usize[64] adapter_args=[0;64];
    var usize adapter_count=0;
    var configured::Selection settings=configured::Selection{.policy_file=0,.run_file=0,.output_file=0,.output_text=false};
    var project_input::Selection payload=project_input::Selection{.argument=0,.stdin=false};
    var usize fuel = meter::cli_default();
    var usize at = first+if(eval || project){3}else{2};
    while (at < argc) {
        var u8[64] option = [0; 64];
        let usize length = switch (process::arg(at, ref mut option)) {
            case .ok(n): { n } case .err(_): { return source_failure(explain,windows,format,run,eval,.Flag,at-first); }
        };
        let ref u8[] view = ref option;
        if (lexer::equal(view[..length], b"--json") && render::text_mode(format)) { format=.Json; }
        else if (lexer::equal(view[..length], b"--json-v2") && render::text_mode(format)) { format=.JsonV2; }
        else if (!run && !entry_input && lexer::equal(view[..length], b"--entry-input")) {
            entry_input=true;
        }
        else if (!run && project && !source_manifest && lexer::equal(view[..length], b"--source-manifest")) {
            source_manifest=true;
        }
        else if (project && !expanded_project && lexer::equal(view[..length], b"--project-32")) {
            expanded_project=true;
        }
        else if (project && !wide_project && lexer::equal(view[..length], b"--project-16k")) {
            wide_project=true;
        }
        else if (!run && project && !effective_config && lexer::equal(view[..length], b"--effective-config")) {
            effective_config=true;
        }
        else if (run && !eval && !project_input::specified(payload) &&
                 lexer::equal(view[..length],b"--input") && at+1<argc) {
            at+=1;
            payload.argument=at;
        }
        else if (run && !eval && !project_input::specified(payload) && lexer::equal(view[..length],b"--stdin")) {
            payload.stdin=true;
        }
        else if (!eval && !compile_fuel_seen && at+1<argc && lexer::equal(view[..length],b"--compile-fuel")) {
            at+=1;
            compile_fuel=switch(scalar_rules::parse_fuel_limit(at,buffer_output::compile_fuel_limit())){
                case .ok(v):{v}
                case .err(_):{return source_failure(explain,windows,format,run,eval,.Fuel,at-first);}
            };
            compile_fuel_seen=true;
        }
        else if (!eval && !returns_buffer && at+1<argc && lexer::equal(view[..length],b"--buffer-output")) {
            at+=1;
            output_limit=switch(buffer_output::output_limit(at)){
                case .ok(v):{v}
                case .err(_):{return source_failure(explain,windows,format,run,eval,.OutputOptions,at-first);}
            };
            returns_buffer=true;
        }
        else if (run && project && settings.output_file==0 && at+1<argc &&
                 (lexer::equal(view[..length],b"--output") || lexer::equal(view[..length],b"--output-text"))) {
            settings.output_text=lexer::equal(view[..length],b"--output-text");
            at+=1;
            settings.output_file=at;
        }
        else if (!eval && settings.policy_file==0 && at+1<argc && lexer::equal(view[..length],b"--policy")) {
            at+=1;
            settings.policy_file=at;
        }
        else if (!eval && settings.run_file==0 && at+1<argc && lexer::equal(view[..length],b"--run")) {
            at+=1;
            settings.run_file=at;
        }
        else if (!eval && catalog_file==0 && at+1<argc && lexer::equal(view[..length],b"--catalog")) {
            at+=1;
            catalog_file=at;
        }
        else if (run && !eval && reply_file==0 && at+1<argc && lexer::equal(view[..length],b"--host-replies")) {
            at+=1;
            reply_file=at;
        }
        else if (run && !eval && (adapter_count==0 || project) && adapter_count<64 &&
                 at+3<argc && lexer::equal(view[..length],b"--host-adapter")) {
            adapter_args[adapter_count]=at+1;
            adapter_count+=1;
            at+=3;
        }
        else if (lexer::equal(view[..length], b"--fuel") && run && !fuel_seen && at + 1 < argc) {
            at += 1;
            fuel = switch (scalar_rules::parse_fuel(at)) {
                case .ok(n): { n } case .err(_): { return source_failure(explain,windows,format,run,eval,.Fuel,at-first); }
            };
            fuel_seen = true;
        } else if (!isolated && lexer::equal(view[..length], b"--isolated")) { isolated=true; }
        else if (routes::isolation_name(isolation_profile).len==0 && at+1<argc && lexer::equal(view[..length],b"--isolation-profile")) {
            at+=1;
            var u8[25] name=[0;25];
            let usize size=switch(process::arg(at,ref mut name)){
                case .ok(v):{v}case .err(_):{return source_failure(explain,windows,format,run,eval,.IsolationProfile,at-first);}
            };
            if(lexer::equal(ref name[..size],routes::isolation_name(.ConfiguredProject))){isolation_profile=.ConfiguredProject;}
            else if(lexer::equal(ref name[..size],routes::isolation_name(.ProjectReplay))){isolation_profile=.ProjectReplay;}
            else if(lexer::equal(ref name[..size],routes::isolation_name(.ConfiguredProject16k))){isolation_profile=.ConfiguredProject16k;}
            else{return source_failure(explain,windows,format,run,eval,.IsolationProfile,at-first);}
        }
        else if (run && !eval && !interactive && lexer::equal(view[..length], b"--interactive")) { interactive=true; }
        else if (run && !eval && timeout_ms==0 && at+1<argc && lexer::equal(view[..length], b"--timeout-ms")) {
            at+=1;
            timeout_ms=switch(console::timeout_argument(at)){
                case .ok(v):{v}case .err(_):{return source_failure(explain,windows,format,run,eval,.Timeout,at-first);}
            };
        }
        else { return source_failure(explain,windows,format,run,eval,.Flag,at-first); }
        at += 1;
    }
    if(compile_fuel_seen && !returns_buffer){return source_failure(explain,windows,format,run,eval,.OutputOptions,0);}
    if(adapter_count>1 && !isolated){
        return source_failure(explain,windows,format,run,eval,.Flag,adapter_args[1]-1-first);
    }
    if(timeout_ms!=0 && !interactive){return source_failure(explain,windows,format,run,eval,.InteractiveOptions,0);}
    let routes::Request request=routes::Request{.format=format,.run=run,.evaluate=eval,.project=project,
        .isolated=isolated,.common_isolation=switch(isolation_profile){case .ConfiguredProject:{true}case .None:{false}
            case .ProjectReplay:{false}case .ConfiguredProject16k:{false}},
        .replay_isolation=switch(isolation_profile){case .ProjectReplay:{true}case .None:{false}
            case .ConfiguredProject:{false}case .ConfiguredProject16k:{false}},.wide_isolation=routes::wide_isolation(isolation_profile),
        .interactive=interactive,.fuel=fuel_seen,.expanded=expanded_project,.wide=wide_project,.entry_input=entry_input,
        .source_manifest=source_manifest,.effective_config=effective_config,.policy=settings.policy_file!=0,
        .run_file=settings.run_file!=0,.catalog=catalog_file!=0,.replies=reply_file!=0,.adapter=adapter_count!=0,
        .input=project_input::specified(payload),.output=settings.output_file!=0,.buffer_output=returns_buffer};
    let routes::Route route=switch(routes::resolve(windows,ref request)){
        case .ok(v):{v}case .err(reason):{return source_failure(explain,windows,format,run,eval,reason,0);}
    };
    let i64 argument=if(eval){
        switch(scalar_rules::eval_argument(first+2,false)){
            case .ok(v):{v}case .err(_):{return source_failure(explain,windows,format,run,true,.EvalArgument,2);}
        }
    }else{0};
    if(explain){
        if(eval && isolated && !windows){
            return route_report::approve_named(windows,command_name,routes::scalar_worker_route(windows),ref request);
        }
        return route_report::approve(windows,command_name,route,ref request);
    }
    return switch(route){
        case .Evaluate:{
            if(isolated){broker::execute_eval(format,fuel,argument)}else{evaluate(argument,format,fuel)}
        }
        case .BrokeredProject:{
            let project_broker::HostSelection host=project_broker::HostSelection{
                .catalog_arg=catalog_file,.reply_arg=reply_file,.adapter_args=adapter_args,.adapter_count=adapter_count};
            project_broker::execute_configured(format,run,settings,payload,host,request.wide_isolation)
        }
        case .WindowsProject:{project_broker::execute_managed(format,run,fuel)}
        case .WindowsSource:{broker::execute_managed(format,run,fuel)}
        case .Host:{hosts::execute(format,settings,catalog_file,reply_file,adapter_args[0],project,payload)}
        case .Interactive:{hosts::execute_console(timeout_ms,project)}
        case .ConfiguredProject:{projects::execute_configured(format,run,settings,payload,false,false)}
        case .EffectiveConfig:{projects::execute_configured(format,run,settings,payload,true,false)}
        case .LinuxConfiguredProject:{projects::execute_configured(format,run,settings,payload,false,true)}
        case .Project:{projects::execute(format,run,fuel,payload,entry_input,source_manifest,expanded_project,wide_project)}
        case .Source:{execute_source(format,run,fuel,payload,false,false)}
        case .SourceInput:{execute_source(format,run,fuel,payload,true,false)}
        case .LinuxSourceInput:{execute_source(format,run,fuel,payload,true,true)}
        case .LinuxBufferOutput:{project_broker::execute_buffer(format,fuel,payload,output_limit,compile_fuel)}
        case .BufferOutput:{
            if(project){buffer_output::execute_project(format,run,fuel,payload,output_limit,compile_fuel)}
            else{buffer_output::execute(format,run,fuel,payload,entry_input,output_limit,compile_fuel)}
        }
    };
}

@effects(console)
fn i32 help(bool windows){
    let routes::Capabilities available=routes::capabilities(windows);
    if(!check_session::usage()){return 7;}
    if(!io::write("browniec inspect --route -- COMMAND [ARGUMENTS ...]\n").is_ok){return 7;}
    if(available.common_isolated_project && !io::write("browniec run --project FILE --isolation-profile configured-project --policy FILE --run FILE (--input FILE|--stdin) [--output FILE|--output-text FILE] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.isolated_project_replay && !io::write("browniec run --project FILE --isolation-profile configured-project-replay --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE|--stdin] [--output FILE|--output-text FILE] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.isolated_project_16k && !io::write("browniec run --project FILE --isolation-profile configured-project-16k --policy FILE --run FILE (--input FILE|--stdin) (--json|--json-v2)\n").is_ok){return 7;}
    if(!io::write("browniec run SOURCE --interactive [--timeout-ms N]\n").is_ok){return 7;}
    if(!io::write("browniec run --project FILE --interactive [--timeout-ms N]\nbrowniec console check (SOURCE|--project FILE)\nbrowniec console test (SOURCE|--project FILE) INPUT EXPECTED\nbrowniec console run (SOURCE|--project FILE) [--timeout-ms N]\n").is_ok){return 7;}
    if(!io::write("browniec check --project FILE --project-16k [--entry-input] [--json|--json-v2]\nbrowniec run --project FILE --project-16k [--input FILE|--stdin] [--fuel N] [--json|--json-v2]\n").is_ok){return 7;}
    if(!io::write("browniec check SOURCE [--entry-input] [--json|--json-v2]\nbrowniec check SOURCE --catalog FILE --policy FILE --run FILE [--json|--json-v2]\nbrowniec run SOURCE [--input FILE|--stdin] [--fuel N] [--json|--json-v2]\nbrowniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE [--json|--json-v2]\n").is_ok){return 7;}
    if(available.buffer_check && !io::write("browniec check SOURCE --buffer-output LIMIT [--compile-fuel N] [--entry-input] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.buffer_run && !io::write("browniec run SOURCE --buffer-output LIMIT [--compile-fuel N] [--input FILE|--stdin] [--fuel N] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.buffer_project_check && !io::write("browniec check --project FILE --buffer-output LIMIT [--compile-fuel N] [--entry-input] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.buffer_project_run && !io::write("browniec run --project FILE --buffer-output LIMIT (--input FILE|--stdin) [--compile-fuel N] [--fuel N] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.isolated_buffer_run && !io::write("browniec run --project FILE --isolated --buffer-output LIMIT (--input FILE|--stdin) [--compile-fuel N] [--fuel N] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.buffer_check || available.buffer_run){
        if(!io::write("  --buffer-output LIMIT: trusted local sources, 0..").is_ok ||
           !io::write_usize(buffer_output::byte_limit()).is_ok || !io::write(" bytes\n").is_ok){return 7;}
        if(!io::write("  --compile-fuel N: 0..").is_ok || !io::write_usize(buffer_output::compile_fuel_limit()).is_ok ||
           !io::write(" (separate from --fuel)\n").is_ok){return 7;}
    }
    if(available.source_adapter && !io::write("browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--json|--json-v2]\n").is_ok){return 7;}
    if(!io::write("browniec check --project FILE [--entry-input] [--json|--json-v2]\nbrowniec check --project FILE [--entry-input] --source-manifest --json\nbrowniec check --project FILE --catalog FILE --policy FILE --run FILE [--json|--json-v2]\nbrowniec check --project FILE --policy FILE --run FILE [--json|--json-v2]\nbrowniec check --project FILE --policy FILE --run FILE --effective-config --json\nbrowniec run --project FILE [--input FILE|--stdin] [--fuel N] [--json|--json-v2]\nbrowniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE|--stdin] [--output FILE|--output-text FILE] [--json|--json-v2]\n").is_ok){return 7;}
    if(available.adapter && !io::write("browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE|--stdin] [--output FILE|--output-text FILE] [--json|--json-v2]\n").is_ok){return 7;}
    if(available.isolated_project_adapter && !io::write("browniec run --project FILE --isolated --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--host-adapter ID REVISION EXE ...] [--input FILE|--stdin] [--output FILE|--output-text FILE] [--json|--json-v2]\n").is_ok){return 7;}
    if(!io::write("browniec run --project FILE --policy FILE --run FILE [--input FILE|--stdin] [--output FILE|--output-text FILE] (--json|--json-v2)\n").is_ok){return 7;}
    if(!available.isolated_source_input && available.isolation && !io::write("browniec check SOURCE --isolated [--json|--json-v2]\nbrowniec run SOURCE --isolated [--fuel N] [--json|--json-v2]\nbrowniec check --project FILE --isolated [--json|--json-v2]\nbrowniec run --project FILE --isolated [--fuel N] [--json|--json-v2]\nbrowniec check --project FILE --isolated --policy FILE --run FILE [--json|--json-v2]\nbrowniec run --project FILE --isolated --policy FILE --run FILE [--input FILE|--stdin] [--output FILE|--output-text FILE] (--json|--json-v2)\n").is_ok){return 7;}
    if(available.isolated_source_input && !io::write("browniec run SOURCE --isolated (--input FILE|--stdin) [--fuel N] [--json|--json-v2]\n").is_ok){return 7;}
    if(available.isolated_source_input && available.isolated_project_input && !io::write("browniec run --project FILE --isolated --policy FILE --run FILE (--input FILE|--stdin) [--output FILE|--output-text FILE] (--json|--json-v2)\n").is_ok){return 7;}
    if(!io::write("browniec eval-i32 SOURCE N [--isolated] [--fuel N] [--json|--json-v2]\n").is_ok){return 7;}
    if(!io::write("browniec eval-i64 SOURCE N [--isolated] [--fuel N] [--json|--json-v2]\nbrowniec eval-i64 --project FILE N [--fuel N] [--json|--json-v2]\nbrowniec test-i64 SOURCE CASES [--fuel N] [--isolated]\n").is_ok){return 7;}
    if(!io::write("browniec test-i32 SOURCE CASES [--fuel N] [--json]\nbrowniec test-project PROJECT CASES --policy FILE --run FILE [--report-json-v2] [--catalog FILE --host-replies FILE]\nbrowniec catalog-hash FILE\nbrowniec catalog-diff OLD NEW --deny-new-write\nbrowniec catalog-diff OLD NEW --json\nbrowniec inspect SOURCE --ir [--json]\nbrowniec inspect SOURCE --limits --json\nbrowniec inspect --capabilities --json\nbrowniec inspect --project-profiles --json\nbrowniec inspect --release --json\nbrowniec inspect --release --json-v2\n").is_ok){return 7;}
    if(!io::write("browniec host-fixture CATALOG TYPED_FILE\nbrowniec test-project PROJECT CASES --cases-v2 --policy FILE --run FILE [--report-json-v2] [--catalog FILE [--host-replies FILE]]\n").is_ok){return 7;}
    if(available.common_isolated_project && !io::write("browniec test-project PROJECT CASES --isolated --policy FILE --run FILE [--cases-v2] [--report-json|--report-json-v2] [--reuse-worker] [--batch-metrics|--batch-timings] [--catalog FILE [--host-replies FILE]]\n").is_ok){return 7;}
    if(!available.isolated_source_input && available.isolation && !io::write("Ordinary commands are for trusted local source. Windows --isolated supports single-file rules and bounded projects.\n").is_ok){return 7;}
    if(available.isolated_source_input && !io::write("Ordinary commands are for trusted local source. Linux isolated byte-input routes require --input or --stdin.\n").is_ok){return 7;}
    if(!io::write("Literal/reference execution uses the canonical Fuel schedule; use --fuel 16000000 for larger programs.\n").is_ok){return 7;}
    return 0;
}

@effects(console,filesystem)
fn i32 execute_source(render::Format format,bool run,usize fuel,project_input::Selection payload,bool binary,bool isolated){
    let input::Source source = switch (input::read_source(2)) {
        case .ok(value): { value } case .err(e): { return render::selected_outcome(format,run,true,0,e,0); }
    };
    let ref u8[] source_view = ref source.data;
    let bool tagged=switch(wide_tags::selected(source_view[..source.length])){
        case .ok(v):{v}case .err(e):{return render::source_failure(format,run,false,e,source_view[..source.length]);}
    };
    if(binary){
        return source_input::execute(source_view[..source.length],format,run,fuel,payload,tagged,isolated);
    }
    if(tagged){return tagged_source(source_view[..source.length],format,run,fuel);}
    let bool retained=switch(features::retained(source_view[..source.length])){
        case .ok(v):{v}case .err(e):{return render::selected_outcome(format,run,true,0,e,0);}
    };
    if(retained){
        let bool array_result=switch(features::array_return(source_view[..source.length])){
            case .ok(v):{v}case .err(e):{return render::source_failure(format,run,false,e,source_view[..source.length]);}
        };
        if(array_result){return array_result_source(source_view[..source.length],format,run,fuel);}
        return retained_source(source_view[..source.length],format,run,fuel);
    }
    return legacy_source(source_view[..source.length],format,run,fuel);
}
// Keep the retained Program's large return slots off the legacy parser stack.
// The legacy compiler/verification/VM route keeps its existing source limits.
@effects(console)
fn i32 tagged_source(ref u8[] source,render::Format format,bool run,usize fuel){
    let program=switch(wide_tags::compile(source)){
        case .ok(p):{p}case .err(e):{return render::source_failure(format,run,false,e,source);}
    };
    if(!run){return render::selected_outcome(format,false,false,0,errors::make(0,0),9);}
    return switch(wide_tags::run(ref program,fuel)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::make(0,0),9)}
        case .err(e):{render::selected_outcome(format,true,true,0,e,9)}
    };
}
@effects(console)
fn i32 legacy_source(ref u8[] source,render::Format format,bool run,usize fuel){
    let program=switch(compiler::compile(source)){
        case .ok(v):{v}case .err(e):{return render::source_failure(format,run,false,e,source);}
    };
    let u8 profile=arrays::profile(ref program);
    if(!run){
        let usize verified=switch(verifier::verify(ref program)){
            case .ok(v):{v}case .err(e):{return render::selected_outcome(format,false,true,0,e,profile);}
        };
        return render::selected_outcome(format,false,false,0,errors::make(0,0),profile);
    }
    return switch(vm::run(ref program,fuel)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::make(0,0),profile)}
        case .err(e):{render::selected_outcome(format,true,true,0,e,profile)}
    };
}
@effects(console)
fn i32 array_result_source(ref u8[] source,render::Format format,bool run,usize fuel){
    let program=switch(compiler::inspect_slice_result_ir(source)){
        case .ok(v):{v}case .err(e):{return render::source_failure(format,run,false,e,source);}
    };
    if(!run){return render::selected_outcome(format,false,false,0,errors::make(0,0),8);}
    return switch(vm::run_slice_main(ref program,fuel)){
        case .ok(v):{render::selected_outcome(format,true,false,v,errors::make(0,0),8)}
        case .err(e):{render::selected_outcome(format,true,true,0,e,8)}
    };
}
@effects(console)
fn i32 retained_source(ref u8[] source,render::Format format,bool run,usize fuel){
    let programs::ReferenceReturnProgram program=switch(compiler::compile_reference_returns(source,images::metadata_charge()+images::byte_limit())){
        case .ok(value):{value}case .err(error):{let errors::Error e=compiler::public_error(error);return render::selected_outcome(format,run,true,0,e,0);}
    };
    let u8 profile=8;
    if(!run){return render::selected_outcome(format,false,false,0,errors::make(0,0),profile);}
    return switch(programs::run_public_references(ref program,fuel)){
        case .ok(value):{render::selected_outcome(format,true,false,value,errors::make(0,0),profile)}
        case .err(e):{render::selected_outcome(format,true,true,0,e,profile)}
    };
}

@effects(console)
fn i32 command_failure(render::Format format,bool run,bool eval,u8 kind){
    if(eval){return render::eval_outcome(format,true,0,errors::absent(kind,0));}
    return fail(format,run,kind);
}
@effects(console,filesystem)
fn i32 evaluate(i64 argument,render::Format format,usize fuel){
    let input::Source source=switch(input::read_source(2)){
        case .ok(v):{v}case .err(e):{return render::eval_outcome(format,true,0,e);}
    };
    let ref u8[] view=ref source.data;
    let ir::Program p=switch(compiler::compile_eval_i32(view[..source.length])){
        case .ok(v):{v}case .err(e):{return render::source_failure(format,true,true,e,view[..source.length]);}
    };
    return switch(vm::eval_i32(ref p,argument,fuel)){
        case .ok(v):{render::eval_outcome(format,false,v,errors::absent(0,0))}
        case .err(e):{render::eval_outcome(format,true,0,e)}
    };
}
