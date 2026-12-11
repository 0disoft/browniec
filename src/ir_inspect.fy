module ir_inspect;

import cli_routes as routes;
import cli_buffer_output as buffer_output;
import cli_release as release;
import abi_bootstrap as abi;
import ir as ir;
import compiler as compiler;
import verifier as verifier;
import array_source as arrays;
import program_image as programs;
import static_call_ir as calls;
import static_image as images;
import source_features as features;
import standalone_tags as wide_tags;
import value_program as values;
import cli_input as input;
import lexer as lexer;
import errors as errors;
import render as render;
import project_manifest as manifest;
import project_source_loader as loader;
import source_snapshot as snapshots;
import std::bytes as bytes;
import std::io as io;
import std::text as text;
import std::process as process;

enum Error { Allocation; Limit; }
pub fn usize output_limit(){return 131072;}
fn Result<usize,Error> append(ref mut bytes::Buffer out,ref u8[] value){
    let usize used=bytes::len(out);
    if(used>output_limit() || value.len>output_limit()-used){return .err(.Limit);}
    return switch(bytes::append(out,value)){case .ok(n):{.ok(n)}case .err(_):{.err(.Allocation)}};
}
fn Result<usize,Error> number(ref mut bytes::Buffer out,usize value){
    return switch(bytes::append_usize(out,value)){case .ok(n):{.ok(n)}case .err(_):{.err(.Allocation)}};
}
fn ref u8[] profile(u8 kind){
    if(kind==9){return b"brownie.m2-tagged/1";}
    if(kind==8){return b"brownie.m2-reference/1";}if(kind==7){return b"brownie.m2-struct-nested/1";}
    if(kind==6){return b"brownie.m2-struct-copy/1";}if(kind==5){return b"brownie.m2-struct-write/1";}
    if(kind==4){return b"brownie.m2-struct-read/1";}if(kind==3){return b"brownie.m2-array-copy/1";}
    if(kind==2){return b"brownie.m2-array-write/1";}if(kind==1){return b"brownie.m2-array-read/1";}
    return b"brownie.m1-scalar/1";
}
fn Result<usize,Error> property(ref mut bytes::Buffer out,ref u8[] name,usize value){
    let usize key=append(out,name)?;return number(out,value);
}
// Called only with an admitted Program. This is bounded diagnostic output, not
// an external bytecode format, loader, code cache or executable authority.
fn Result<bytes::Buffer,Error> encode(ref ir::Program p,u8 kind,usize literal_bytes,bool json){
    if(p.count>256 || p.registers>128 || p.constant_count>128 || p.function_count>16 ||
        p.call_count>32 || p.list_used>4096){return .err(.Limit);}
    var bytes::Buffer out=bytes::empty();
    let usize header=append(ref mut out,if(json){b"{\"schema\":\"browniec.ir/v1\",\"command\":\"inspect\",\"status\":\"inspected\",\"profile\":\""}
        else{b"Brownie C private IR diagnostics; not reloadable\nprofile="})?;
    let usize selected=append(ref mut out,profile(kind))?;
    let usize format=append(ref mut out,if(json){b"\",\"format\":\"brownie.private-instructions/1\",\"entry\":"}else{b"\nentry="})?;
    let usize entry=number(ref mut out,p.entry)?;
    let usize instructions=property(ref mut out,if(json){b",\"instruction_count\":"}else{b" instructions="},p.count)?;
    let usize registers=property(ref mut out,if(json){b",\"register_count\":"}else{b" registers="},p.registers)?;
    let usize literals=property(ref mut out,if(json){b",\"literal_bytes\":"}else{b" literal_bytes="},literal_bytes)?;
    let usize function_open=append(ref mut out,if(json){b",\"functions\":["}else{b"\nfunctions:\n"})?;
    var usize i=0;
    while(i<p.function_count){
        if(json && i>0){let usize comma=append(ref mut out,b",")?;}
        let usize id=property(ref mut out,if(json){b"{\"id\":"}else{b"  id="},i)?;
        let usize start=property(ref mut out,if(json){b",\"start\":"}else{b" start="},p.starts[i])?;
        let usize end=property(ref mut out,if(json){b",\"end\":"}else{b" end="},p.ends[i])?;
        let usize first=property(ref mut out,if(json){b",\"register_start\":"}else{b" register_start="},p.register_starts[i])?;
        let usize last=property(ref mut out,if(json){b",\"register_end\":"}else{b" register_end="},p.register_ends[i])?;
        let usize arity=property(ref mut out,if(json){b",\"arity\":"}else{b" arity="},p.arities[i])?;
        let usize result=property(ref mut out,if(json){b",\"return_tag\":"}else{b" return_tag="},p.return_types[i] as usize)?;
        let usize close=append(ref mut out,if(json){b"}"}else{b"\n"})?;i+=1;
    }
    let usize types=append(ref mut out,if(json){b"],\"register_types\":["}else{b"register_types:"})?;i=0;
    while(i<p.registers){
        let usize separator=append(ref mut out,if(json){if(i==0){b""}else{b","}}else{b" "})?;
        let usize tag=number(ref mut out,p.types[i] as usize)?;i+=1;
    }
    let usize constants=append(ref mut out,if(json){b"],\"constants\":["}else{b"\nconstants:"})?;i=0;
    while(i<p.constant_count){
        let usize separator=append(ref mut out,if(json){if(i==0){b""}else{b","}}else{b" "})?;
        let usize value=switch(bytes::append_i64(ref mut out,p.constants[i])){case .ok(n):{n}case .err(_):{return .err(.Allocation);}};
        i+=1;
    }
    let usize code=append(ref mut out,if(json){b"],\"instructions\":["}else{b"\ninstructions:\n"})?;i=0;
    while(i<p.count){
        if(json && i>0){let usize comma=append(ref mut out,b",")?;}
        let usize pc=property(ref mut out,if(json){b"{\"pc\":"}else{b"  pc="},i)?;
        let usize offset=property(ref mut out,if(json){b",\"byte_offset\":"}else{b" source_byte="},p.offsets[i])?;
        let usize open=append(ref mut out,if(json){b",\"bytes\":["}else{b" bytes="})?;var usize b=0;
        while(b<8){
            if(b>0){let usize separator=append(ref mut out,if(json){b","}else{b" "})?;}
            let usize value=number(ref mut out,p.code[i*8+b] as usize)?;b+=1;
        }
        let usize close=append(ref mut out,if(json){b"]}"}else{b"\n"})?;i+=1;
    }
    let usize end=append(ref mut out,if(json){b"],\"error\":null}\n"}else{b""})?;
    if(bytes::len(ref out)>output_limit()){return .err(.Limit);}
    return .ok(out);
}
@effects(console)
fn i32 write(bytes::Buffer output){
    let ref u8[] view=bytes::view(ref output);
    return switch(io::write_bytes(view)){case .ok(n):{if(n==view.len){0}else{7}}case .err(_):{7}};
}
fn Result<usize,Error> limit_row(ref mut bytes::Buffer out,ref u8[] name,usize used,usize maximum){
    if(used>maximum){return .err(.Limit);}
    let usize key=append(out,name)?;
    let usize a=property(out,b"{\"used\":",used)?;
    let usize b=property(out,b",\"limit\":",maximum)?;
    let usize c=property(out,b",\"remaining\":",maximum-used)?;
    return append(out,b"}");
}
fn Result<bytes::Buffer,Error> encode_limits(ref ir::Program p,u8 kind,usize source_bytes){
    var bytes::Buffer out=bytes::empty();
    let usize header=append(ref mut out,b"{\"schema\":\"")?;
    let usize selected=append(ref mut out,b"browniec.limits/v1")?;
    let usize prefix=append(ref mut out,b"\",\"command\":\"inspect\",\"status\":\"inspected\",\"profile\":\"")?;
    let usize name=append(ref mut out,profile(kind))?;
    let usize group=append(ref mut out,b"\",\"limits\":{")?;
    let usize source=limit_row(ref mut out,b"\"source_bytes\":",source_bytes,4096)?;
    let usize instructions=limit_row(ref mut out,b",\"instructions\":",p.count,256)?;
    let usize functions=limit_row(ref mut out,b",\"functions\":",p.function_count,16)?;
    let usize registers=limit_row(ref mut out,b",\"registers\":",p.registers,128)?;
    let usize close=append(ref mut out,b"},\"error\":null}\n")?;
    return .ok(out);
}
fn Result<bytes::Buffer,Error> encode_failure(errors::Error e,bool limits){
    var bytes::Buffer out=bytes::empty();
    let usize header=append(ref mut out,b"{\"schema\":\"")?;
    let usize selected=append(ref mut out,if(limits){b"browniec.limits/v1"}else{b"browniec.ir/v1"})?;
    let usize prefix=append(ref mut out,b"\",\"command\":\"inspect\",\"status\":\"error\",\"error\":{\"kind\":\"")?;
    let usize kind=append(ref mut out,text::as_bytes(render::kind(e.kind)))?;
    let usize offset=property(ref mut out,b"\",\"byte_offset\":",e.offset)?;
    let usize end=append(ref mut out,b"}}\n")?;return .ok(out);
}
@effects(console)
fn i32 failure(bool json,bool limits,errors::Error e){
    if(!json){return render::outcome(false,false,true,0,e);}
    let bytes::Buffer output=switch(encode_failure(e,limits)){case .ok(v):{v}case .err(_):{return 7;}};
    let i32 result=write(output);return if(result==0){render::exit_code(e.kind)}else{result};
}
@effects(console)
fn i32 show(ref ir::Program p,u8 kind,usize literals,usize length,bool json,bool limits){
    let bytes::Buffer output=switch(if(limits){encode_limits(p,kind,length)}else{encode(p,kind,literals,json)}){case .ok(v):{v}case .err(_):{return 7;}};
    return write(output);
}
// Keep large owning compiler returns in separate, nonrecursive stack frames.
@effects(console)
fn i32 legacy(ref u8[] source,bool json,bool limits){
    let ir::Program p=switch(compiler::compile(source)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
    let usize checked=switch(verifier::verify(ref p)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
    return show(ref p,arrays::profile(ref p),0,source.len,json,limits);
}
@effects(console)
fn i32 retained(ref u8[] source,bool json,bool limits){
    let programs::ReferenceReturnProgram p=switch(compiler::compile_reference_returns(source,images::metadata_charge()+images::byte_limit())){
        case .ok(v):{v}case .err(e):{return failure(json,limits,compiler::public_error(e));}
    };
    let ref calls::Program code=programs::reference_return_code(ref p);
    return show(ref code.body,8,images::payload_bytes(programs::reference_return_literals(ref p)),source.len,json,limits);
}
@effects(console)
fn i32 inspect_array_return(ref u8[] source,bool json,bool limits){
    let program=switch(compiler::inspect_slice_result_ir(source)){
        case .ok(v):{v}case .err(e):{return failure(json,limits,e);}
    };
    return show(ref program.body,8,0,source.len,json,limits);
}

fn u8 report_request(usize argc){
    if(argc!=4){return 0;}
    var u8[32] argument=[0;32];
    let usize first=switch(process::arg(2,ref mut argument)){case .ok(n):{n}case .err(_):{return 0;}};
    let ref u8[] first_view=ref argument;
    let u8 mode=if(lexer::equal(first_view[..first],b"--capabilities")){1}
        else if(lexer::equal(first_view[..first],b"--project-profiles")){2}
        else if(lexer::equal(first_view[..first],b"--release")){3}else{0};
    if(mode==0){return 0;}
    let usize last=switch(process::arg(3,ref mut argument)){case .ok(n):{n}case .err(_):{return 0;}};
    let ref u8[] last_view=ref argument;
    if(mode==3 && lexer::equal(last_view[..last],b"--json-v2")){return 4;}
    return if(lexer::equal(last_view[..last],b"--json")){mode}else{0};
}

fn Result<usize,Error> append_project_profile(ref mut bytes::Buffer out,routes::ProjectProfile profile,ref u8[] option){
    let routes::SourceLimits limits=routes::project_limits(profile);
    discard append(out,b"{\"id\":\"")?;
    discard append(out,routes::profile_name(profile))?;
    discard append(out,b"\",\"option\":")?;
    discard append(out,option)?;
    discard property(out,b",\"source_files\":",limits.files)?;
    discard property(out,b",\"total_source_bytes\":",limits.bytes)?;
    return append(out,b"}");
}

fn Result<usize,Error> append_project_profiles(ref mut bytes::Buffer out){
    discard append(out,b"[")?;
    discard append_project_profile(out,.Ordinary,b"null")?;
    discard append(out,b",")?;
    discard append_project_profile(out,.Expanded,b"\"--project-32\"")?;
    discard append(out,b",")?;
    discard append_project_profile(out,.Trusted16k,b"\"--project-16k\"")?;
    return append(out,b"]");
}

fn Result<bytes::Buffer,Error> encode_project_profiles(){
    var bytes::Buffer out=bytes::empty();
    discard append(ref mut out,b"{\"schema\":\"browniec.project-profiles/v1\",\"command\":\"inspect\",\"profiles\":")?;
    discard append_project_profiles(ref mut out)?;
    discard append(ref mut out,b"}\n")?;
    return .ok(out);
}

fn Result<usize,Error> flag(ref mut bytes::Buffer out,ref u8[] key,bool enabled){
    discard append(out,key)?;
    return append(out,if(enabled){b"true"}else{b"false"});
}

fn Result<usize,Error> append_capabilities(ref mut bytes::Buffer out,bool windows){
    let routes::Capabilities supported=routes::capabilities(windows);
    let usize header=append(out,b"{\"schema\":\"browniec.capabilities/v1\",\"command\":\"inspect\",\"platform\":")?;
    let usize platform=append(out,if(windows){b"\"windows\""}else{b"\"linux\""})?;
    let usize manifest_count=property(out,b",\"project\":{\"manifest_sources\":",manifest::source_limit())?;
    let usize ordinary_count=property(out,b",\"ordinary_sources\":",loader::maximum_sources())?;
    let usize ordinary_bytes=property(out,b",\"ordinary_source_bytes\":",snapshots::source_limit())?;
    discard flag(out,b"},\"byte_input\":{\"ordinary_source\":",supported.ordinary_source_input)?;
    discard flag(out,b",\"ordinary_project\":",supported.ordinary_project_input)?;
    discard flag(out,b",\"configured_project\":",supported.configured_project_input)?;
    discard flag(out,b",\"catalog_project\":",supported.catalog_project_input)?;
    discard flag(out,b",\"catalog_source\":",supported.catalog_source_input)?;
    discard flag(out,b"},\"output\":{\"configured_project_file\":",supported.configured_project_output)?;
    discard flag(out,b",\"grant_required\":",true)?;
    discard flag(out,b"},\"buffer_output\":{\"check\":",supported.buffer_check)?;
    discard flag(out,b",\"run\":",supported.buffer_run)?;
    discard append(out,b",\"scope\":\"trusted-single-file\",\"option\":\"--buffer-output\"")?;
    discard property(out,b",\"max_source_bytes\":",snapshots::source_limit())?;
    discard property(out,b",\"max_input_bytes\":",buffer_output::byte_limit())?;
    discard property(out,b",\"max_output_bytes\":",buffer_output::byte_limit())?;
    discard property(out,b",\"max_storage_bytes\":",buffer_output::storage_limit())?;
    discard property(out,b",\"max_compile_fuel\":",buffer_output::compile_fuel_limit())?;
    discard property(out,b",\"max_compile_types\":",buffer_output::compile_type_limit())?;
    discard property(out,b",\"max_compile_depth\":",buffer_output::compile_depth_limit())?;
    discard property(out,b",\"max_compile_working_bytes\":",buffer_output::compile_working_limit())?;
    discard property(out,b",\"compile_deadline_ms\":",buffer_output::compile_deadline_ms())?;
    let routes::SourceLimits project_buffer=routes::project_limits(.BufferProject);
    discard flag(out,b"},\"project_buffer_output\":{\"check\":",supported.buffer_project_check)?;
    discard flag(out,b",\"run\":",supported.buffer_project_run)?;
    discard append(out,b",\"scope\":\"trusted-project\",\"input_required\":true")?;
    discard property(out,b",\"max_source_files\":",project_buffer.files)?;
    discard property(out,b",\"max_source_bytes\":",project_buffer.bytes)?;
    discard flag(out,b",\"isolated_run\":",supported.isolated_buffer_run)?;
    discard flag(out,b"},\"host\":{\"replies\":",supported.replies)?;
    discard flag(out,b",\"process_adapter\":",supported.adapter)?;
    discard flag(out,b"},\"isolation\":{\"available\":",supported.isolation)?;
    discard flag(out,b",\"ordinary_byte_input\":",supported.isolated_source_input)?;
    discard flag(out,b",\"configured_project_byte_input\":",supported.isolated_project_input)?;
    discard flag(out,b",\"common_configured_project\":",supported.common_isolated_project)?;
    discard flag(out,b",\"configured_project_replay\":",supported.isolated_project_replay)?;
    discard flag(out,b",\"configured_project_16k\":",supported.isolated_project_16k)?;
    discard flag(out,b",\"project_process_adapter\":",supported.isolated_project_adapter)?;
    discard flag(out,b",\"eval_i64\":",routes::scalar_isolation(.EvalI64))?;
    discard flag(out,b",\"eval_i32\":",routes::scalar_isolation(.EvalI32))?;
    discard flag(out,b",\"test_i32\":",routes::scalar_isolation(.TestI32))?;
    discard flag(out,b",\"test_i64\":",routes::scalar_isolation(.TestI64))?;
    let usize reason=append(out,b",\"unavailable_reason\":null")?;
    return append(out,b"}}");
}

fn Result<bytes::Buffer,Error> encode_capabilities(bool windows){
    var bytes::Buffer out=bytes::empty();
    discard append_capabilities(ref mut out,windows)?;
    discard append(ref mut out,b"\n")?;
    return .ok(out);
}

fn Result<bytes::Buffer,Error> encode_release(bool windows,bool discovery){
    var bytes::Buffer out=bytes::empty();
    discard append(ref mut out,if(discovery){
        b"{\"schema\":\"browniec.release/v2\",\"version\":\""
    }else{b"{\"schema\":\"browniec.release/v1\",\"version\":\""})?;
    discard append(ref mut out,release::version())?;
    discard append(ref mut out,b"\",\"capabilities\":")?;
    discard append_capabilities(ref mut out,windows)?;
    discard append(ref mut out,b",\"project_profiles\":")?;
    discard append_project_profiles(ref mut out)?;
    discard flag(ref mut out,b",\"interactive_console\":",routes::interactive_available(windows))?;
    discard append(ref mut out,b",\"console_commands\":[\"check\",\"test\",\"run\"],\"console_projects\":true")?;
    discard property(ref mut out,b",\"c_sdk\":{\"abi_revision\":",abi::revision() as usize)?;
    discard append(ref mut out,b",\"separate_package\":true,\"trusted_host_only\":true}")?;
    if(discovery){
        discard append(ref mut out,if(windows){
            b",\"package\":{\"id\":\"windows-cli\",\"target\":\"windows/amd64\",\"commands\":"
        }else{b",\"package\":{\"id\":\"linux-cli\",\"target\":\"linux/amd64\",\"commands\":"})?;
        discard append(ref mut out,release::commands())?;
        discard append(ref mut out,b"},\"verified_runtimes\":")?;
        discard append(ref mut out,if(windows){release::windows_runtimes()}else{release::linux_runtimes()})?;
    }
    discard append(ref mut out,b"}\n")?;
    return .ok(out);
}

@effects(console,filesystem)
pub fn i32 cli(bool windows){
    let usize argc=process::arg_count();var bool json=false;var bool ir_seen=false;var bool limits=false;var usize at=3;
    let u8 report=report_request(argc);
    if(report!=0){
        let bytes::Buffer output=switch(if(report==1){encode_capabilities(windows)}
            else if(report==2){encode_project_profiles()}else{encode_release(windows,report==4)}){
            case .ok(v):{v}case .err(_):{return 7;}
        };
        return write(output);
    }
    if(argc<3){return failure(false,false,errors::make(10,0));}
    while(at<argc){
        var u8[64] option=[0;64];
        let usize n=switch(process::arg(at,ref mut option)){case .ok(v):{v}case .err(_):{return failure(json,limits,errors::make(10,0));}};
        let ref u8[] all=ref option;
        if(lexer::equal(all[..n],b"--json") && !json){json=true;}
        else if(lexer::equal(all[..n],b"--ir") && !ir_seen && !limits){ir_seen=true;}
        else if(lexer::equal(all[..n],b"--limits") && !limits && !ir_seen){limits=true;}
        else if(lexer::equal(all[..n],b"--isolated")){return failure(json,limits,errors::make(11,0));}
        else{return failure(json,limits,errors::make(10,0));}at+=1;
    }
    if(!ir_seen && !(limits && json)){return failure(json,limits,errors::make(10,0));}
    let input::Source source=switch(input::read_source(2)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
    let ref u8[] all=ref source.data;let ref u8[] selected=all[..source.length];
    let bool tagged=switch(wide_tags::selected(selected)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
    if(tagged){
        let program=switch(wide_tags::compile(selected)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
        return show(ref values::code(ref program).body,9,0,selected.len,json,limits);
    }
    let bool image=switch(features::retained(selected)){case .ok(v):{v}case .err(e):{return failure(json,limits,e);}};
    if(!image){return legacy(selected,json,limits);}
    let bool array_result=switch(features::array_return(selected)){
        case .ok(v):{v}case .err(e):{return failure(json,limits,e);}
    };
    return if(array_result){inspect_array_return(selected,json,limits)}else{retained(selected,json,limits)};
}
