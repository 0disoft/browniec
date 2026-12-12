module runtime_engine;
import call_copy_cursor as call_work;
import metadata_budget as metadata_budget;
import static_image as images;
import return_work_cursor as return_work;
import module_program as programs;
import module_entry as entries;
import module_input_program as input_programs;
import module_input_entry as input_entries;
import runtime_input as input_bytes;
import module_output_program as output_programs;
import output_ir as output_ir;
import source_error as diagnostics;
import errors as errors;
import fuel as fuel;
import std::vec as vec;
import std::bytes as bytes;
import runtime_control_budget as control;
import runtime_control_layout as control_layout;
import runtime_program_memory as memory;
import retention_plan as retention;
import compile_memory as compilation;
import module_budgeted_compile as bounded;
import runtime_clock as clock;
import module_index as modules;
import source_snapshot as sources;
import staged_compile_profile as staged_profile;
import project_manifest as projects;
import project_source_loader as project_loader;
import anchored_source_loader as anchored;
import project_sources as project_binding;
import runtime_live_memory as live;
import runtime_execution_memory as execution_heap;
import slice_result_machine as machines;
import runtime_pending_output as pending_vm;
import slice_result_cursor as pending_cursors;
import runtime_output as pending_output;
import runtime_pending_memory as pending_heap;
import output_copy_cursor as output_copy;
import array_fill_cursor as array_fill;
import array_list_vm as lists;
import place_dispatch as places;
import runtime_policy as policy;
import runtime_policy_limits as policy_limits;
import runtime_run_config as run_config;
import host_catalog as host_catalog;
import compiler as compiler;
import host_exchange as host;
import host_program as host_program;
import ir as ir;
import value_program as value_programs;
import value_source as value_source;
import verifier as verifier;
import value_invocation as value_invocations;
import buffer_growth as value_growth;
import compile_type_budget as compile_types;
import value_ir as value_ir;
import value_properties as value_properties;
import module_source_work as source_work;
import standalone_tags as tagged;
import literal_collection_work as literal_work;
import function_scan_work as signature_scan;
import functions as functions;
import static_call_ir as compile_ir;
import lexer as lexer;
import locals as locals;
import loops as loops;
import body_source_work as body_work;
import expression_source_work as expression_work;
import semantic_source_work as semantic_work;
import record_evaluation_work as record_work;

// Internal owning lifecycle, not public C handles/bc_step. IDs are scoped to
// this exact Engine; the outer ABI registry must authenticate their association.
pub struct Limits { usize programs; usize instances; usize fuel; }
pub struct Error { u32 status; diagnostics::Error diagnostic; }
pub struct Event { u8 kind; i64 value; diagnostics::Error diagnostic; usize remaining; bool fuel_known; }
pub struct ScalarPreparation { usize instance; usize fuel; usize peak; usize start; }
pub enum InstanceState { Ready; Running; WaitingHost; Stopping; Terminal; }
pub struct InstanceStatus { InstanceState state; Event event; }
pub enum CompileState { Preparing; Prepared; Lowering; Lowered; Proving; Completed; Failed; Cancelled; }
pub struct CompileStatus { usize id; CompileState state; usize program; Error failure; usize batches; }
struct CompileWork {
    usize id; u8 state; usize program; Error failure; usize batches;
    usize next; usize deadline; usize image_limit;
    usize source_bytes; source_work::State source; literal_work::State literals; bool input; u32 output_mode; usize fuel;
    compile_types::ImageWork image;
    lists::RequirementWork list;
    places::RequirementWork place;
    output_programs::ExecutionPlan output_plan;
    output_ir::Reachability reachability;
    usize retained_bytes; usize retained_copy; images::FreezeWork freeze;
    usize scratch_cleared;
}
// Request bytes are detached from the exchange.
pub struct HostRequest { usize run; usize request; usize import_id; u8[14] payload; }
// Detached routing facts for typed adapters. Pair with an Engine-scoped payload borrow.
pub struct HostRequestInfo {
    usize run; usize request; usize import_id; usize payload_bytes; host::Binding catalog;
    usize deadline; usize reply_limit;
}
struct HostTransition { Event event; host::ScalarEvent scalar; usize trap_pc; }
pub struct Snapshot { usize programs; usize instances; usize pins; bool closed; }
struct Meta {
    Limits limits; usize thread; usize lifetime; usize active; usize admission;
    usize next; usize result; Error error; Event event; Snapshot snapshot; bool closed; control::Budget control; memory::Budget programs; live::Budget heap; bool configured; bool poisoned;
}
// Exactly one executable vector has one element; the others are empty. Input code is
// never relabelled as a zero-argument Program or an array/image input lease.
struct EntryBinding {
    u8[128] scope; u8[64] function; usize scope_len; usize function_len; bool emits; bool requires_output; host_program::SourceMap source_map;
}
resource Program {
    usize id; usize pins; bool released; vec::Vec<programs::Program> code;
    vec::Vec<input_programs::Program> input; vec::Vec<output_programs::Program> output; usize bytes; usize execution_scratch; EntryBinding entry; vec::Vec<host_program::Program> host; value_programs::Program values; cleanup { }
}
struct Instance { usize id; usize program; usize fuel; u8 phase; bool output_owned; Event event; usize output_limit; bool output_allowed; bool input_bound; usize input_bytes; usize output_bytes; host::ScalarEvent host_terminal; usize deadline; }
resource BoundInput { usize instance; input_bytes::Snapshot input; cleanup { } }
pub resource Output { usize instance; output_programs::Execution run; vec::Vec<machines::Machine> pending; vec::Vec<host::Exchange> host; vec::Vec<value_invocations::Invocation> values; cleanup { } }
pub resource Engine {
    Meta meta; vec::Vec<Program> programs; vec::Vec<Program> scratch;
    vec::Vec<Instance> instances; vec::Vec<BoundInput> inputs;
    vec::Vec<BoundInput> input_scratch; vec::Vec<Output> outputs; vec::Vec<Output> output_scratch; vec::Vec<policy::Policy> policy;
    vec::Vec<CompileWork> compile_work; vec::Vec<entries::Entry> compile_entry; vec::Vec<programs::Lowered> compile_candidate;
    vec::Vec<input_entries::InputEntry> compile_input_entry;
    vec::Vec<output_programs::Program> compile_output; cleanup { }
}
@link_name("bc_runtime_engine_input_preflight") @ffi_borrow(owner) @ffi_borrow(input)
unsafe extern C fn u32 input_preflight_raw(ptr mut void owner,usize program,usize budget,ptr void input,u32 output,usize limit,u32 allowed);
@link_name("bc_runtime_engine_compile_preflight") @ffi_borrow(owner) @ffi_borrow(selected)
unsafe extern C fn u32 compile_preflight_raw(ptr mut void owner,u32 mode,ptr void selected);
@link_name("bc_runtime_engine_compile_fact") @ffi_borrow(source)
unsafe extern C fn usize compile_fact_raw(ptr void source,u32 kind,u32 fact);
@link_name("bc_runtime_engine_policy_slot_bytes") unsafe extern C fn usize policy_slot_bytes_raw();
@link_name("bc_runtime_engine_prepare_host") @ffi_borrow(owner) @ffi_borrow(run) @ffi_borrow(input)
unsafe extern C fn u32 prepare_host_raw(ptr mut void owner,usize program,ptr void run,ptr u8 input,usize length,usize selected);
@link_name("bc_runtime_engine_prepare_policy_value")
@ffi_borrow(owner) @ffi_borrow(run) @ffi_borrow(input)
unsafe extern C fn u32 prepare_policy_value_raw(ptr mut void owner,usize program,ptr void run,ptr u8 input,usize length,usize selected);
@link_name("bc_runtime_engine_reply_host") @ffi_borrow(owner) @ffi_borrow(data)
unsafe extern C fn u32 reply_host_raw(ptr mut void owner,usize instance,usize run,usize request,u8 kind,ptr u8 data,usize length,usize total,usize offset);
@link_name("bc_runtime_engine_drive_host") @ffi_borrow(owner) @ffi_borrow(data) @ffi_borrow(transition)
unsafe extern C fn u32 drive_host_raw(ptr mut void owner,u32 mode,usize argument,usize run,usize request,u8 kind,ptr u8 data,usize length,ptr mut void transition,usize offset);
@link_name("bc_runtime_engine_seal_host") @ffi_borrow(owner)
unsafe extern C fn u32 seal_host_raw(ptr mut void owner);
@link_name("bc_runtime_engine_retain_values")
@ffi_borrow(owner) @ffi_borrow(incoming) @ffi_borrow(empty) @ffi_borrow(host_empty) @ffi_borrow(binding)
unsafe extern C fn u32 retain_values_raw(ptr mut void owner,ptr mut void incoming,ptr void empty,ptr void host_empty,usize deadline,ptr void binding);
@link_name("bc_runtime_engine_retain_host") @ffi_borrow(owner) @ffi_borrow(incoming) @ffi_borrow(empty) @ffi_borrow(values_empty)
unsafe extern C fn u32 retain_host_raw(ptr mut void owner,ptr mut void incoming,ptr void empty,usize deadline,ptr void values_empty);
@link_name("bc_runtime_engine_program_layout") unsafe extern C fn usize program_width_raw(u32 kind);
@link_name("bc_runtime_engine_bind") @ffi_borrow(owner)
unsafe extern C fn u32 bind_raw(ptr mut void owner);
@link_name("bc_runtime_engine_compile") @ffi_borrow(owner) @ffi_borrow(incoming)
unsafe extern C fn u32 compile_raw(ptr mut void owner,ptr mut void incoming,usize limit,usize deadline);
@link_name("bc_runtime_engine_step_compile") @ffi_borrow(owner)
unsafe extern C fn u32 step_compile_raw(ptr mut void owner,usize id);
@link_name("bc_runtime_engine_begin_compile") @ffi_borrow(owner) @ffi_borrow(incoming)
unsafe extern C fn u32 begin_compile_raw(ptr mut void owner,ptr mut void incoming,usize image_limit,usize deadline,u32 output);
@link_name("bc_runtime_engine_begin_compile_input")
@ffi_borrow(owner) @ffi_borrow(incoming)
unsafe extern C fn u32 begin_compile_input_raw(ptr mut void owner,ptr mut void incoming,usize image_limit,usize deadline,u32 mode);
@link_name("bc_runtime_engine_end_compile") @ffi_borrow(owner)
unsafe extern C fn u32 end_compile_raw(ptr mut void owner,usize id,u32 detach);
@link_name("bc_runtime_engine_advance_compile_literals") @ffi_borrow(meta) @ffi_borrow(index) @ffi_borrow(job) @ffi_borrow(lowered) @ffi_borrow(meter)
unsafe extern C fn u32 advance_compile_literals_raw(ptr mut void meta,
    ptr void index,ptr mut void job,ptr mut void lowered,ptr mut void meter,u32 collecting);
@link_name("bc_runtime_engine_advance_compile_body") @ffi_borrow(meta) @ffi_borrow(index) @ffi_borrow(job) @ffi_borrow(lowered) @ffi_borrow(meter)
unsafe extern C fn u32 advance_compile_body_raw(ptr mut void meta,
    ptr void index,ptr mut void job,ptr mut void lowered,ptr mut void meter,usize deadline);
@link_name("bc_runtime_engine_compile_candidate_width") unsafe extern C fn usize compile_candidate_width_raw();
@link_name("bc_runtime_engine_dispose_compile_candidate") @ffi_borrow(candidate)
unsafe extern C fn void dispose_compile_candidate_raw(ptr mut void candidate);
@link_name("bc_runtime_engine_compile_input") @ffi_borrow(owner) @ffi_borrow(incoming)
unsafe extern C fn u32 compile_input_raw(ptr mut void owner,ptr mut void incoming,usize limit,usize deadline);
@link_name("bc_runtime_engine_execute_input") @ffi_borrow(owner) @ffi_borrow(input)
unsafe extern C fn u32 execute_input_raw(ptr mut void owner,usize instance,ptr void input);
@link_name("bc_runtime_engine_instance_input") @ffi_borrow(owner) @ffi_borrow(input)
unsafe extern C fn u32 instance_input_raw(ptr mut void owner,usize program,ptr mut void input,usize budget);
@link_name("bc_runtime_engine_call") @ffi_borrow(owner)
unsafe extern C fn u32 call_raw(ptr mut void owner,u32 operation,usize id,usize argument);
@link_name("bc_runtime_engine_call_until")
@ffi_borrow(owner)
unsafe extern C fn u32 call_until_raw(ptr mut void owner,u32 operation,usize id,usize argument,usize deadline);
@link_name("bc_runtime_engine_prepare_value_input")
@ffi_borrow(owner) @ffi_borrow(data)
unsafe extern C fn u32 prepare_value_input_raw(ptr mut void owner,usize id,usize bytes,usize deadline,ptr u8 data,usize length);
@link_name("bc_runtime_engine_compile_output") @ffi_borrow(owner) @ffi_borrow(incoming)
unsafe extern C fn u32 compile_output_raw(ptr mut void owner,ptr mut void incoming,usize limit,u32 mode,usize deadline);
@link_name("bc_runtime_engine_instance_output") @ffi_borrow(owner) @ffi_borrow(input)
unsafe extern C fn u32 instance_output_raw(ptr mut void owner,usize program,ptr mut void input,usize budget,usize limit,u32 allowed,usize deadline);
@link_name("bc_runtime_engine_output_preflight") @ffi_borrow(owner)
unsafe extern C fn u32 output_preflight_raw(ptr mut void owner,usize instance);
@link_name("bc_runtime_engine_output_fact") @ffi_borrow(source)
unsafe extern C fn usize output_fact_raw(ptr void source,u32 fact);
@link_name("bc_runtime_engine_take_output") @ffi_borrow(owner) @ffi_borrow(outgoing)
unsafe extern C fn u32 take_output_raw(ptr mut void owner,usize instance,ptr mut void outgoing);
@link_name("bc_runtime_engine_drive_values")
@ffi_borrow(owner) @ffi_borrow(program) @ffi_borrow(outcome) @ffi_borrow(remaining)
unsafe extern C fn void drive_values_raw(ptr mut void owner,ptr void program,usize quantum,usize deadline,
    ptr mut void outcome,ptr mut usize remaining);
@link_name("bc_runtime_engine_step_output") @ffi_borrow(owner) @ffi_borrow(program) @ffi_borrow(input)
unsafe extern C fn u32 step_output_raw(ptr mut void owner,ptr void program,ptr void input,usize quantum,usize deadline);
@link_name("bc_runtime_engine_cancel_output") @ffi_borrow(owner)
unsafe extern C fn u32 cancel_output_raw(ptr mut void owner,usize deadline);
@link_name("bc_runtime_pending_reserve_slots") @ffi_borrow(owner) @ffi_borrow(execution)
unsafe extern C fn u32 reserve_pending_slots_raw(ptr mut void owner,ptr mut void execution);
// Retention markers are used only by the dedicated native transport fixture.
@link_name("bc_runtime_engine_control_access") @ffi_borrow(owner)
unsafe extern C fn u32 control_access_raw(ptr void owner);
@link_name("bc_runtime_engine_binding") unsafe extern C fn void binding_raw(u32 number);
fn diagnostics::Error absent(){return diagnostics::absent(errors::make(0,0));}
fn Error error(u32 status){return Error{.status=status,.diagnostic=absent()};}
fn Event ready(usize budget){return Event{.kind=0,.value=0,.diagnostic=absent(),.remaining=budget,.fuel_known=true};}
fn Event pending(){return ready(0);}
fn Snapshot empty_snapshot(){return Snapshot{.programs=0,.instances=0,.pins=0,.closed=false};}
fn Result<usize,Error> result(ref Engine e,u32 status){
    if(status==0){return .ok(e.meta.result);}
    if(status==3 || status==10){return .err(error(status));}
    return .err(if(e.meta.error.status==status){e.meta.error}else{error(status)});
}
fn bool valid_limits(Limits limits){
    return limits.programs>0 && limits.programs<=64 && limits.instances>0 && limits.instances<=64 && limits.fuel>0 && limits.fuel<=fuel::cli_limit();
}
pub fn Result<usize,Error> required_control_bytes(Limits limits){
    if(!valid_limits(limits)){return .err(error(1));}
    return switch(control_layout::required(limits.programs,limits.instances)){
        case .ok(bytes):{.ok(bytes)}case .err(_):{.err(error(8))}
    };
}
pub fn Result<control::Observation,Error> control_memory(ref Engine e){
    let u32 s=unsafe{control_access_raw(e as ptr void)};
    if(s!=0){return .err(error(s));}return .ok(control::observe(ref e.meta.control));
}
// The embedding adapter holds its authenticated owner admission across these calls.
pub fn u32 reserve_embedding_control(ref mut Engine e,usize bytes){
    return unsafe{call_raw(e as ptr mut void,12,0,bytes)};
}
pub fn u32 release_embedding_control(ref mut Engine e,usize bytes){
    return unsafe{call_raw(e as ptr mut void,13,0,bytes)};
}
pub fn Result<Engine,Error> create(Limits limits){return create_with_control_budget(limits,4194304);}
pub fn Result<memory::Observation,Error> program_memory(ref Engine e){
    let u32 s=unsafe{control_access_raw(e as ptr void)};
    if(s!=0){return .err(error(s));}return .ok(memory::observe(ref e.meta.programs));
}
pub fn Result<live::Observation,Error> instance_memory(ref Engine e){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}return .ok(live::observe(ref e.meta.heap));
}
pub fn Result<Engine,Error> create_with_control_budget(Limits limits,usize control_limit){
    return create_with_retention(limits,control_limit,memory::defaults());
}
pub fn Result<Engine,Error> create_with_retention(Limits limits,usize control_limit,memory::Limits retained){
    return create_with_compilation(limits,control_limit,retained,268435456);
}
pub fn Result<Engine,Error> create_with_compilation(Limits limits,usize control_limit,memory::Limits retained,usize working_limit){
    return create_with_instance_memory(limits,control_limit,retained,working_limit,live::Limits{.instance=268435456,.instances=536870912});
}
pub fn Result<Engine,Error> create_with_instance_memory(Limits limits,usize control_limit,memory::Limits retained,usize working_limit,live::Limits instance_limits){
    let usize required=required_control_bytes(limits)?;
    return allocate_owner(limits,control_limit,retained,working_limit,instance_limits,required,vec::empty<policy::Policy>());
}

pub fn Result<Engine,Error> create_with_policy(policy::Policy ceiling){
    return create_with_policy_control(ceiling,0);
}
pub fn Result<Engine,Error> create_with_policy_control(policy::Policy ceiling,usize extra_control){
    let policy_limits::EngineLimits engine=policy::engine_limits(ref ceiling);
    let policy_limits::RunLimits run=policy::run_limits(ref ceiling);
    let policy_limits::CompileLimits compile=policy::compile_limits(ref ceiling);
    let Limits limits=Limits{.programs=if(engine.max_programs<64){engine.max_programs}else{64},
        .instances=if(engine.max_instances<64){engine.max_instances}else{64},
        .fuel=if(run.fuel<fuel::cli_limit()){run.fuel}else{fuel::cli_limit()}};
    let usize base=required_control_bytes(limits)?;
    let usize slot=unsafe{policy_slot_bytes_raw()};
    let usize strings=policy::heap_bytes(ref ceiling);
    if(slot==0 || slot>(18446744073709551615-base)/8 || strings>18446744073709551615-base-slot*8){
        return .err(error(8));
    }
    let usize core=base+slot*8+strings;
    if(core>engine.control_bytes || extra_control>engine.control_bytes-core){return .err(error(8));}
    let usize total=core+extra_control;
    if(total>engine.memory_bytes){return .err(error(8));}
    var vec::Vec<policy::Policy> owned=vec::empty<policy::Policy>();
    if(!vec::reserve<policy::Policy>(ref mut owned,1).is_ok){return .err(error(6));}
    if(!vec::push<policy::Policy>(ref mut owned,ceiling).is_ok){return .err(error(6));}
    return allocate_owner(limits,engine.control_bytes,
        memory::Limits{.engine=engine.memory_bytes,.program=engine.program_bytes,.programs=engine.total_program_bytes},
        compile.working_bytes,live::Limits{.instance=run.memory_bytes,.instances=engine.instances_bytes},total,owned);
}

fn Result<Engine,Error> allocate_owner(Limits limits,usize control_limit,memory::Limits retained,usize working_limit,
    live::Limits instance_limits,usize required,vec::Vec<policy::Policy> owned){
    if(control_limit==0 || control_limit>4194304){return .err(error(1));}
    let control::Budget storage=switch(control::create(control_limit,required)){
        case .ok(v):{v}case .err(_):{return .err(error(8));}
    };
    let memory::Budget retained_storage=switch(memory::create_with_working(retained,required,working_limit)){
        case .ok(v):{v}case .err(e):{return .err(error(switch(e){case .Invalid:{1}case .Quota:{8}case .State:{7}}));}
    };
    let live::Budget payloads=switch(live::create(instance_limits)){
        case .ok(v):{v}case .err(_):{return .err(error(1));}
    };
    var vec::Vec<Program> programs=vec::empty<Program>();var vec::Vec<Program> scratch=vec::empty<Program>();
    var vec::Vec<Instance> instances=vec::empty<Instance>();
    if(!vec::reserve<Program>(ref mut programs,limits.programs).is_ok || !vec::reserve<Program>(ref mut scratch,limits.programs).is_ok || !vec::reserve<Instance>(ref mut instances,limits.instances).is_ok){return .err(error(6));}
    var vec::Vec<BoundInput> inputs=vec::empty<BoundInput>();var vec::Vec<BoundInput> input_scratch=vec::empty<BoundInput>();
    if(!vec::reserve<BoundInput>(ref mut inputs,limits.instances).is_ok || !vec::reserve<BoundInput>(ref mut input_scratch,limits.instances).is_ok){return .err(error(6));}
    var vec::Vec<Output> outputs=vec::empty<Output>();var vec::Vec<Output> output_scratch=vec::empty<Output>();
    if(!vec::reserve<Output>(ref mut outputs,limits.instances).is_ok || !vec::reserve<Output>(ref mut output_scratch,limits.instances).is_ok){return .err(error(6));}
    var vec::Vec<entries::Entry> compile_entry=vec::empty<entries::Entry>();
    if(!vec::reserve<entries::Entry>(ref mut compile_entry,1).is_ok){return .err(error(6));}
    var vec::Vec<input_entries::InputEntry> compile_input_entry=vec::empty<input_entries::InputEntry>();
    if(!vec::reserve<input_entries::InputEntry>(ref mut compile_input_entry,1).is_ok){return .err(error(6));}
    var vec::Vec<CompileWork> compile_work=vec::empty<CompileWork>();
    if(!vec::push<CompileWork>(ref mut compile_work,empty_compile(1)).is_ok){return .err(error(6));}
    let bool configured=vec::len<policy::Policy>(ref owned)==1;
    var Engine e=Engine{.meta=Meta{.limits=limits,.thread=0,.lifetime=0,.active=0,.admission=1,.next=1,.result=0,.error=error(0),.event=pending(),.snapshot=empty_snapshot(),.closed=false,.control=storage,.programs=retained_storage,.heap=payloads,.configured=configured,.poisoned=false},
        .programs=programs,.scratch=scratch,.instances=instances,.inputs=inputs,.input_scratch=input_scratch,.outputs=outputs,.output_scratch=output_scratch,.policy=owned,
        .compile_work=compile_work,.compile_entry=compile_entry,.compile_candidate=vec::empty<programs::Lowered>(),
        .compile_input_entry=compile_input_entry,.compile_output=vec::empty<output_programs::Program>()};
    let u32 status=unsafe {bind_raw(ref mut e as ptr mut void)};
    if(status!=0){return .err(error(status));}return .ok(e);
}
// Actual selected source admission and immutable Program retention; the temporary
// Entry vector transfers its owner through typed Fairy pop, not a raw ABI move.
pub fn Result<usize,Error> compile(ref mut Engine e,entries::Entry selected,usize image_limit){
    return retain_entry(e,selected,image_limit,0,0);
}
fn CompileWork empty_compile(usize next){
    return CompileWork{.id=0,.state=0,.program=0,.failure=error(0),.batches=0,
        .next=next,.deadline=0,.image_limit=0,.source_bytes=0,.source=source_work::begin(true),.literals=literal_work::empty(),.input=false,.output_mode=0,.fuel=metadata_budget::unlimited(),
        .image=compile_types::image_work(),.list=lists::requirement_work(),.place=places::requirement_work(),
        .output_plan=output_programs::empty_plan(),.reachability=output_ir::reachability(),
        .retained_bytes=0,.retained_copy=0,.freeze=images::freeze_work(),.scratch_cleared=0};
}
fn bool compile_live(CompileState state){
    return switch(state){case .Preparing:{true}case .Prepared:{true}case .Lowering:{true}case .Lowered:{true}case .Proving:{true}case .Completed:{false}case .Failed:{false}case .Cancelled:{false}};
}
fn bool compile_attached(ref Engine e){return vec::at<CompileWork>(ref e.compile_work,0).id!=0;}
pub fn Result<usize,Error> begin_compile(ref mut Engine e,entries::Entry selected,usize image_limit){
    return begin_selected_compile(e,selected,image_limit,false,0);
}
pub fn Result<usize,Error> begin_compile_output(ref mut Engine e,entries::Entry selected,usize image_limit){
    return begin_selected_compile(e,selected,image_limit,true,0);
}
fn Result<usize,Error> begin_selected_compile(ref mut Engine e,entries::Entry selected,usize image_limit,bool output,usize expires){
    let usize guard=unsafe{compile_preflight(e,if(output){2}else{0},ref selected as ptr void)}?;
    let usize deadline=compile_deadline(e,expires)?;
    if(compile_attached(e)){return .err(error(3));}
    var vec::Vec<entries::Entry> incoming=vec::empty<entries::Entry>();
    if(!vec::push<entries::Entry>(ref mut incoming,selected).is_ok){return .err(error(6));}
    let u32 status=unsafe{begin_compile_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,deadline,if(output){1}else{0})};
    return result(e,status);
}
pub fn Result<usize,Error> begin_compile_input(ref mut Engine e,input_entries::InputEntry selected,usize image_limit){
    return begin_selected_input_compile(e,selected,image_limit,0,0);
}
pub fn Result<usize,Error> begin_compile_input_output(ref mut Engine e,input_entries::InputEntry selected,usize image_limit){
    return begin_selected_input_compile(e,selected,image_limit,1,0);
}
fn Result<usize,Error> begin_selected_input_compile(ref mut Engine e,input_entries::InputEntry selected,usize image_limit,u32 mode,usize expires){
    let usize guard=unsafe{compile_preflight(e,if(mode==0){1}else{3},ref selected as ptr void)}?;
    if(compile_attached(e)){return .err(error(3));}
    let usize deadline=compile_deadline(e,expires)?;
    var vec::Vec<input_entries::InputEntry> incoming=vec::empty<input_entries::InputEntry>();
    if(!vec::push<input_entries::InputEntry>(ref mut incoming,selected).is_ok){return .err(error(6));}
    let u32 status=unsafe{begin_compile_input_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,deadline,mode)};
    return result(e,status);
}
fn CompileStatus observed_compile(ref Engine e){
    let ref CompileWork job=vec::at<CompileWork>(ref e.compile_work,0);
    let u8 phase=job.state;
    let CompileState state=if(phase==0){.Preparing}else if(phase==1){.Prepared}
        else if(phase==2){.Lowered}else if(phase==3){.Completed}else if(phase==4){.Failed}else if(phase==5){.Cancelled}else if(phase==6){.Lowering}else{.Proving};
    return CompileStatus{.id=job.id,.state=state,.program=job.program,.failure=job.failure,.batches=job.batches};
}
pub fn Result<CompileStatus,Error> observe_compile(ref Engine e,usize id){
    let u32 guard=unsafe{control_access_raw(e as ptr void)};
    if(guard!=0){return .err(error(guard));}
    if(e.meta.closed || id==0){return .err(error(2));}
    let CompileStatus status=observed_compile(e);
    return if(status.id==id){.ok(status)}else{.err(error(2))};
}
pub fn Result<CompileStatus,Error> step_compile(ref mut Engine e,usize id){
    let CompileStatus before=observe_compile(e,id)?;
    if(!compile_live(before.state)){return .ok(before);}
    let u32 status=unsafe{step_compile_raw(e as ptr mut void,id)};
    if(status!=0){return .err(error(status));}
    return .ok(observed_compile(e));
}
pub fn Result<CompileStatus,Error> cancel_compile(ref mut Engine e,usize id){
    let CompileStatus before=observe_compile(e,id)?;
    if(!compile_live(before.state)){return .ok(before);}
    let u32 status=unsafe{end_compile_raw(e as ptr mut void,id,0)};
    if(status!=0){return .err(error(status));}
    return .ok(observed_compile(e));
}
pub fn Result<CompileStatus,Error> detach_compile(ref mut Engine e,usize id){
    let CompileStatus final=observe_compile(e,id)?;
    if(compile_live(final.state)){return .err(error(3));}
    let u32 status=unsafe{end_compile_raw(e as ptr mut void,id,1)};
    if(status!=0){return .err(error(status));}
    return .ok(final);
}
fn Result<usize,Error> retain_entry(ref mut Engine e,entries::Entry selected,usize image_limit,u32 mode,usize deadline){
    let usize admitted=unsafe{compile_preflight(e,mode,ref selected as ptr void)}?;
    let usize expires=compile_deadline(e,deadline)?;
    var vec::Vec<entries::Entry> incoming=vec::empty<entries::Entry>();
    if(!vec::reserve<entries::Entry>(ref mut incoming,1).is_ok){return .err(error(6));}
    if(!vec::push<entries::Entry>(ref mut incoming,selected).is_ok){return .err(error(6));}
    let u32 status=unsafe {
        if(mode==0){compile_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,expires)}
        else{compile_output_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,0,expires)}
    };
    return result(e,status);
}
pub fn usize source_byte_limit(ref Engine e){
    let usize ceiling=sources::source_limit();
    if(!e.meta.configured){return ceiling;}
    let policy_limits::CompileLimits bounds=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0));
    return if(bounds.source_bytes<ceiling){bounds.source_bytes}else{ceiling};
}
pub fn usize source_module_limit(ref Engine e){
    let usize ceiling=sources::file_limit();
    if(!e.meta.configured){return ceiling;}
    let usize limit=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0)).modules;
    return if(limit<ceiling){limit}else{ceiling};
}
fn Result<sources::Snapshot,Error> load_project(ref Engine e,ref projects::Project metadata,ref u8[] root,usize deadline){
    let usize limit=source_byte_limit(e);
    return project_snapshot(project_loader::load_until(metadata,root,limit,deadline));
}
fn Result<sources::Snapshot,Error> project_snapshot(Result<sources::Snapshot,project_loader::Error> collected){
    return switch(collected){
        case .ok(v):{.ok(v)}
        case .err(reason):{.err(switch(reason){
            case .Limit:{error(8)}case .Acquisition:{error(1)}case .Binding:{error(4)}
            case .Compile:{error(4)}case .Deadline:{compile_timeout()}
        })}
    };
}
fn Error project_error(modules::Error reason){
    return Error{.status=4,.diagnostic=diagnostics::Error{.code=errors::make(3,reason.at.start),.at=reason.at}};
}
// Pure project profiles deny requirements before touching the filesystem.
pub fn Result<usize,Error> compile_project(ref mut Engine e,ref projects::Project metadata,ref u8[] root,usize image_limit){
    let usize ready=unsafe{compile_preflight(e,0,null)}?;
    if(projects::requirements(metadata)!=0){return .err(error(5));}
    let usize deadline=compile_deadline(e,0)?;
    let entries::Entry selected=project_entry(e,metadata,root,deadline)?;
    return retain_entry(e,selected,image_limit,0,deadline);
}
// Acquisition and entry selection finish before the caller receives a job.
pub fn Result<usize,Error> begin_compile_project(ref mut Engine e,ref projects::Project metadata,ref u8[] root,usize image_limit){
    let usize ready=unsafe{compile_preflight(e,0,null)}?;
    if(projects::requirements(metadata)!=0){return .err(error(5));}
    if(compile_attached(e)){return .err(error(3));}
    let usize deadline=compile_deadline(e,0)?;
    let entries::Entry selected=project_entry(e,metadata,root,deadline)?;
    return begin_selected_compile(e,selected,image_limit,false,deadline);
}
fn Result<entries::Entry,Error> project_entry(ref Engine e,ref projects::Project metadata,ref u8[] root,usize deadline){
    let sources::Snapshot snapshot=load_project(e,metadata,root,deadline)?;
    if(clock::expired(deadline)){return .err(compile_timeout());}
    return switch(project_binding::select(metadata,snapshot)){
        case .ok(v):{.ok(v)}case .err(reason):{.err(project_error(reason))}
    };
}
pub fn Result<usize,Error> compile_project_input(ref mut Engine e,ref projects::Project metadata,ref u8[] root,usize image_limit){
    let usize ready=unsafe{compile_preflight(e,1,null)}?;
    if(projects::requirements(metadata)!=0){return .err(error(5));}
    let usize deadline=compile_deadline(e,0)?;
    let input_entries::InputEntry selected=project_input_entry(e,metadata,root,deadline)?;
    return retain_input_entry(e,selected,image_limit,0,deadline);
}
pub fn Result<usize,Error> begin_compile_project_input(ref mut Engine e,ref projects::Project metadata,ref u8[] root,usize image_limit){
    let usize ready=unsafe{compile_preflight(e,1,null)}?;
    if(projects::requirements(metadata)!=0){return .err(error(5));}
    if(compile_attached(e)){return .err(error(3));}
    let usize deadline=compile_deadline(e,0)?;
    let input_entries::InputEntry selected=project_input_entry(e,metadata,root,deadline)?;
    return begin_selected_input_compile(e,selected,image_limit,0,deadline);
}
fn Result<input_entries::InputEntry,Error> project_input_entry(ref Engine e,ref projects::Project metadata,ref u8[] root,usize deadline){
    let sources::Snapshot snapshot=load_project(e,metadata,root,deadline)?;
    return select_project_input(metadata,snapshot,deadline);
}
fn Result<input_entries::InputEntry,Error> select_project_input(ref projects::Project metadata,
    sources::Snapshot snapshot,usize deadline){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    return switch(project_binding::select_input(metadata,snapshot)){
        case .ok(v):{.ok(v)}
        case .err(reason):{.err(project_error(reason))}
    };
}
pub fn Result<usize,Error> compile_input(ref mut Engine e,input_entries::InputEntry selected,usize image_limit){
    return retain_input_entry(e,selected,image_limit,0,0);
}
pub fn Result<usize,Error> create_instance(ref mut Engine e,usize program,usize budget){let u32 s=unsafe{call_raw(e as ptr mut void,1,program,budget)};return result(e,s);}
pub fn Result<usize,Error> compile_output(ref mut Engine e,entries::Entry selected,usize image_limit){
    return retain_entry(e,selected,image_limit,2,0);
}

pub fn Result<usize,Error> compile_preview_output(ref mut Engine e,sources::Snapshot snapshot,
    ref u8[] module_name,ref u8[] function_name,usize image_limit){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(!e.meta.configured){return .err(error(5));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(sources::count(ref snapshot)>limits.modules ||
        sources::snapshot_bytes(ref snapshot)>limits.source_bytes){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    var modules::Index index=switch(modules::build_limited(snapshot,false,limits.tokens,limits.depth,limits.fuel,deadline,limits.functions,limits.types)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    let usize symbol=switch(modules::bind_preview_entry(ref mut index,module_name,function_name,deadline)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    let candidate=try_project_values(e,ref index,symbol,2,deadline)?;
    if(candidate!=0){return .ok(candidate);}
    if(input_entries::has_i32_input_symbol(ref index,symbol)){
        let input_entries::InputEntry selected=switch(input_entries::select_i32_input_symbol(index,symbol)){
            case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
        };
        return retain_input_entry(e,selected,image_limit,1,deadline);
    }
    let entries::Entry selected=switch(entries::select_i32_symbol(index,symbol)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    return retain_entry(e,selected,image_limit,2,deadline);
}

// This entry owns the same selected-source and candidate storage as the
// existing step driver. Eligibility is fixed before a job can be observed.
pub fn Result<usize,Error> begin_preview_staged(ref mut Engine e,sources::Snapshot snapshot,usize image_limit){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(!e.meta.configured){return .err(error(5));}
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(sources::count(ref snapshot)!=1 || sources::snapshot_bytes(ref snapshot)>limits.source_bytes){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    let sources::Span whole=switch(sources::whole(ref snapshot,0)){
        case .ok(v):{v}case .err(_):{return .err(error(7));}
    };
    let ref u8[] source=switch(sources::view(ref snapshot,whole)){
        case .ok(v):{v}case .err(_):{return .err(error(7));}
    };
    let bool input=switch(staged_profile::admit(source)){
        case .ok(v):{v}
        case .err(e):{
            let usize end=if(e.offset<source.len){e.offset+1}else{e.offset};
            let sources::Span at=sources::Span{.source=0,.start=e.offset,.end=end};
            return .err(Error{.status=if(e.kind==4){8}else if(e.kind==5){5}else{4},
                .diagnostic=diagnostics::Error{.code=e,.at=at}});
        }
    };
    var modules::Index index=switch(modules::build_limited(snapshot,false,limits.tokens,limits.depth,limits.fuel,deadline,limits.functions,limits.types)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    let usize entry=switch(modules::bind_preview_entry(ref mut index,b"main",b"main",deadline)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    if(input){
        let input_entries::InputEntry selected=switch(input_entries::select_i32_input_symbol(index,entry)){
            case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
        };
        return begin_selected_input_compile(e,selected,image_limit,1,deadline);
    }
    let entries::Entry selected=switch(entries::select_i32_symbol(index,entry)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    return begin_selected_compile(e,selected,image_limit,true,deadline);
}

fn Error preview_binding_error(modules::Error reason){
    let Error failure=host_binding_error(reason);
    return Error{.status=if(failure.diagnostic.code.kind==15){6}else if(failure.diagnostic.code.kind==4){8}else{4},
        .diagnostic=failure.diagnostic};
}

fn Error project_profile_error(errors::Error e,usize row,usize length){
    let usize end=if(e.offset<length){e.offset+1}else{e.offset};
    let sources::Span at=sources::Span{.source=row,.start=e.offset,.end=end};
    return Error{.status=if(e.kind==4){8}else if(e.kind==5){5}else{4},
        .diagnostic=diagnostics::Error{.code=e,.at=at}};
}

pub struct ProjectPreparation { modules::ProjectScan scan; usize checked; usize deadline; }
pub struct ProjectPreparationWork { u32 phase; usize metadata; usize reads; usize copies; }

// The adapter owns and accounts for this private preparation until it moves
// into an ordinary compile job. No guest syntax is read during registration.
pub fn Result<ProjectPreparation,Error> prepare_preview_project(ref mut Engine e,usize count,usize total){
    discard unsafe{compile_preflight(e,3,null)}?;
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(count==0 || count>source_module_limit(e) || total>sources::wide_limit() || total>limits.source_bytes){
        return .err(error(8));
    }
    let usize deadline=compile_deadline(e,0)?;
    return .ok(ProjectPreparation{.scan=modules::project_scan(limits.tokens,limits.depth,
        limits.fuel,deadline,limits.functions,limits.types),.checked=0,.deadline=deadline});
}

pub fn Result<ProjectPreparation,Error> prepare_preview_output_project(ref mut Engine e,usize count,usize total,usize maximum){
    let ProjectPreparation prepared=prepare_preview_project(e,count,total)?;
    discard check_preview_output_limit(e,maximum)?;
    return .ok(prepared);
}

fn Result<usize,Error> check_preview_output_limit(ref Engine e,usize maximum){
    if(!policy::contains_capability(vec::at<policy::Policy>(ref e.policy,0),b"brownie.output.emit")){
        return .err(error(5));
    }
    let usize limit=policy::run_limits(vec::at<policy::Policy>(ref e.policy,0)).output_bytes;
    if(maximum==0 || maximum>staged_profile::source_bytes() || maximum>limit){return .err(error(8));}
    return .ok(maximum);
}

pub fn ProjectPreparationWork project_preparation_work(ref ProjectPreparation p,ref sources::Snapshot snapshot){
    let usize count=sources::count(snapshot);
    if(p.checked<count || p.scan.row<count){
        let bool eligibility=p.checked<count;
        let usize row=if(eligibility){p.checked}else{p.scan.row};
        let usize length=switch(sources::whole(snapshot,row)){case .ok(v):{v.end}case .err(_):{0}};
        return ProjectPreparationWork{.phase=if(eligibility){1}else{2},.metadata=metadata_budget::limit(),
            .reads=64*length+4096,.copies=if(eligibility){0}else{256}};
    }
    if(p.scan.imports<modules::scanned_imports(ref p.scan)){
        return ProjectPreparationWork{.phase=3,.metadata=count,.reads=256*count,.copies=0};
    }
    if(p.scan.names<count){return ProjectPreparationWork{.phase=4,.metadata=1,.reads=256,.copies=0};}
    // The selected signature is fenced to one file; the entry lookup compares
    // at most two functions per admitted file against its supplied name.
    return ProjectPreparationWork{.phase=5,.metadata=metadata_budget::limit(),
        .reads=64*staged_profile::source_bytes()+4096,.copies=0};
}

pub fn Result<usize,Error> advance_preview_project(ref mut ProjectPreparation p,ref sources::Snapshot snapshot){
    return advance_project_preparation(p,snapshot,0,0,b"");
}

pub fn Result<usize,Error> advance_scalar_project(ref mut ProjectPreparation p,ref sources::Snapshot snapshot){
    return advance_project_preparation(p,snapshot,1,0,b"");
}

pub fn Result<usize,Error> advance_scalar_project_with_helpers(ref mut ProjectPreparation p,ref sources::Snapshot snapshot,bool wide){
    return advance_project_preparation(p,snapshot,if(wide){3}else{2},0,b"");
}

pub fn Result<usize,Error> advance_preview_output_project(ref mut ProjectPreparation p,ref sources::Snapshot snapshot,
    usize maximum,ref u8[] entry_module){
    return advance_project_preparation(p,snapshot,4,maximum,entry_module);
}

fn Result<usize,Error> advance_project_preparation(ref mut ProjectPreparation p,ref sources::Snapshot snapshot,u8 profile,
    usize maximum,ref u8[] entry_module){
    if(clock::expired(p.deadline)){return .err(compile_timeout());}
    if(p.checked<sources::count(snapshot)){
        let sources::Span whole=switch(sources::whole(snapshot,p.checked)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        let ref u8[] source=switch(sources::view(snapshot,whole)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        let bool output_entry=profile==4 && switch(sources::name(snapshot,p.checked)){
            case .ok(name):{bytes::equal(name,entry_module)}case .err(_):{false}
        };
        let Result<usize,errors::Error> admitted=if(output_entry){staged_profile::admit_output_entry(source,maximum)}
        else if(profile==2 || profile==3){staged_profile::admit_scalar_project_with_helpers(source,profile==3)}
        else if(profile==1){staged_profile::admit_scalar_project_file(source)}else{
            switch(staged_profile::admit_rule_file(source)){case .ok(_):{.ok(0)}case .err(e):{.err(e)}}
        };
        switch(admitted){
            case .ok(_):{}case .err(e):{return .err(project_profile_error(e,p.checked,source.len));}
        };
        p.checked+=1;
    }else{
        switch(modules::advance_project_scan(snapshot,ref mut p.scan)){
            case .ok(_):{}case .err(reason):{return .err(preview_binding_error(reason));}
        };
    }
    if(clock::expired(p.deadline)){return .err(compile_timeout());}
    return .ok(0);
}

pub fn Result<usize,Error> lower_prepared_preview_project(ref mut Engine e,ref ProjectPreparation prepared,
    sources::Snapshot snapshot,ref u8[] module_name,ref u8[] function_name,usize image_limit){
    return lower_prepared_input_project(e,prepared,snapshot,module_name,function_name,image_limit,2);
}

pub fn Result<usize,Error> lower_prepared_preview_output_project(ref mut Engine e,ref ProjectPreparation prepared,
    sources::Snapshot snapshot,ref u8[] module_name,ref u8[] function_name,usize image_limit){
    return lower_prepared_input_project(e,prepared,snapshot,module_name,function_name,image_limit,3);
}

fn Result<usize,Error> lower_prepared_input_project(ref mut Engine e,ref ProjectPreparation prepared,
    sources::Snapshot snapshot,ref u8[] module_name,ref u8[] function_name,usize image_limit,u32 mode){
    if(project_preparation_work(prepared,ref snapshot).phase!=5){return .err(error(7));}
    if(clock::expired(prepared.deadline)){return .err(compile_timeout());}
    let usize deadline=prepared.deadline;
    discard prepare_pending_project(e)?;
    var modules::Index index=switch(modules::seal_project_scan(snapshot,ref prepared.scan)){
        case .ok(v):{v}case .err(reason):{return .err(preview_binding_error(reason));}
    };
    let usize fuel=modules::compile_fuel(ref index);
    let usize entry=switch(modules::bind_entry(ref mut index,module_name,function_name,deadline,fuel)){
        case .ok(v):{v}case .err(reason):{return .err(preview_binding_error(reason));}
    };
    let input_entries::InputEntry selected=switch(input_entries::select_i32_input_symbol(index,entry)){
        case .ok(v):{v}case .err(reason):{return .err(preview_binding_error(reason));}
    };
    return begin_selected_input_compile(e,selected,image_limit,mode,deadline);
}

pub fn Result<usize,Error> begin_preview_staged_project(ref mut Engine e,sources::Snapshot snapshot,
    ref u8[] module_name,ref u8[] function_name,usize image_limit){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(!e.meta.configured){return .err(error(5));}
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    let usize count=sources::count(ref snapshot);
    let usize total=sources::snapshot_bytes(ref snapshot);
    if(count==0 || count>source_module_limit(e) || total>sources::wide_limit() || total>limits.source_bytes){
        return .err(error(8));
    }
    let usize deadline=prepare_pending_project(e)?;
    var usize row=0;
    while(row<count){
        if(clock::expired(deadline)){return .err(compile_timeout());}
        let sources::Span whole=switch(sources::whole(ref snapshot,row)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        let ref u8[] source=switch(sources::view(ref snapshot,whole)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        switch(staged_profile::admit_project_file(source)){
            case .ok(_):{}
            case .err(e):{return .err(project_profile_error(e,row,source.len));}
        };
        row+=1;
    }
    var modules::Index index=switch(modules::build_limited(snapshot,false,limits.tokens,limits.depth,
        limits.fuel,deadline,limits.functions,limits.types)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    let usize entry=switch(modules::bind_preview_entry(ref mut index,module_name,function_name,deadline)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    let input_entries::InputEntry selected=switch(input_entries::select_i32_input_symbol(index,entry)){
        case .ok(v):{v}case .err(e):{return .err(preview_binding_error(e));}
    };
    return begin_selected_input_compile(e,selected,image_limit,2,deadline);
}

// The worker owns this snapshot and never reopens the project's members.
pub fn Result<usize,Error> compile_project_snapshot_output(ref mut Engine e,ref projects::Project project,
    sources::Snapshot snapshot,ref run_config::RunConfig run,usize image_limit){
    let u32 authority=project_output_mode(e,project,run)?;
    if(sources::count(ref snapshot)>source_module_limit(e) ||
       sources::snapshot_bytes(ref snapshot)>source_byte_limit(e)){return .err(error(8));}
    let usize deadline=compile_deadline(e,0)?;
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    var usize symbol=0;
    let modules::Index index=switch(project_binding::index_limited(project,snapshot,false,
        limits.tokens,limits.functions,limits.types,limits.depth,limits.fuel,deadline,ref mut symbol)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    let candidate=try_project_values(e,ref index,symbol,authority,deadline)?;
    if(candidate!=0){return .ok(candidate);}
    if(input_entries::has_i32_input_symbol(ref index,symbol)){
        let input_entries::InputEntry selected=switch(input_entries::select_i32_input_symbol(index,symbol)){
            case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
        };
        return retain_input_entry(e,selected,image_limit,authority+2,deadline);
    }
    let entries::Entry selected=switch(entries::select_i32_symbol(index,symbol)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    return retain_entry(e,selected,image_limit,2,deadline);
}
pub fn Result<usize,Error> compile_input_output(ref mut Engine e,input_entries::InputEntry selected,usize image_limit){
    return retain_input_entry(e,selected,image_limit,1,0);
}
// Output modes 2 and 3 carry a checked project declaration into publication.
fn Result<usize,Error> retain_input_entry(ref mut Engine e,input_entries::InputEntry selected,usize image_limit,u32 mode,usize deadline){
    let usize admitted=unsafe{compile_preflight(e,if(mode==0){1}else{3},ref selected as ptr void)}?;
    let usize expires=compile_deadline(e,deadline)?;
    var vec::Vec<input_entries::InputEntry> incoming=vec::empty<input_entries::InputEntry>();
    if(!vec::reserve<input_entries::InputEntry>(ref mut incoming,1).is_ok){return .err(error(6));}
    if(!vec::push<input_entries::InputEntry>(ref mut incoming,selected).is_ok){return .err(error(6));}
    let u32 status=unsafe{
        if(mode==0){compile_input_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,expires)}
        else{compile_output_raw(e as ptr mut void,ref mut incoming as ptr mut void,image_limit,mode,expires)}
    };
    return result(e,status);
}
pub fn Result<usize,Error> create_output_instance(ref mut Engine e,usize program,usize budget,usize limit,bool allowed){
    var vec::Vec<input_bytes::Snapshot> incoming=vec::empty<input_bytes::Snapshot>();
    let u32 s=unsafe{instance_output_raw(e as ptr mut void,program,ref mut incoming as ptr mut void,budget,limit,if(allowed){1}else{0},0)};return result(e,s);
}
pub fn Result<usize,Error> create_input_output_instance(ref mut Engine e,usize program,input_bytes::Snapshot input,usize budget,usize limit,bool allowed){
    return bind_input_output(e,program,input,budget,limit,if(allowed){1}else{0},0);
}
// Modes 0/1 are trusted legacy denial/allow. Modes 2/3 carry configured
// denial/allow and can only be selected after the Engine policy check.
fn Result<usize,Error> bind_input_output(ref mut Engine e,usize program,input_bytes::Snapshot input,usize budget,usize limit,u32 authority,usize deadline){
    let u32 preflight=unsafe{input_preflight_raw(e as ptr mut void,program,budget,ref input as ptr void,1,limit,authority)};
    if(preflight!=0){return .err(error(preflight));}
    var vec::Vec<input_bytes::Snapshot> incoming=vec::empty<input_bytes::Snapshot>();
    if(!vec::reserve<input_bytes::Snapshot>(ref mut incoming,1).is_ok){return .err(error(6));}
    if(!vec::push<input_bytes::Snapshot>(ref mut incoming,input).is_ok){return .err(error(6));}
    let u32 s=unsafe{instance_output_raw(e as ptr mut void,program,ref mut incoming as ptr mut void,budget,limit,authority,deadline)};return result(e,s);
}
fn Result<usize,Error> check_run_policy(ref Engine e,ref run_config::RunConfig run){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(e.meta.closed){return .err(error(2));}
    if(!e.meta.configured || !run_config::narrowed_to(run,vec::at<policy::Policy>(ref e.policy,0))){
        return .err(error(5));
    }
    return .ok(0);
}

fn Result<policy_limits::CompileLimits,Error> source_host_limits(ref Engine e,ref run_config::RunConfig run){
    let usize checked=check_run_policy(e,run)?;
    if(!bytes::equal(run_config::module_name(run),b"main") ||
        !bytes::equal(run_config::function_name(run),b"main")){return .err(error(5));}
    return configured_compile_limits(e);
}
fn Result<policy_limits::CompileLimits,Error> configured_compile_limits(ref Engine e){
    if(e.meta.poisoned){return .err(error(14));}
    if(e.meta.programs.compile_source!=0){return .err(error(3));}
    if(e.meta.admission==0 || e.meta.next==0 || vec::len<Program>(ref e.programs)>=e.meta.limits.programs){return .err(error(8));}
    return .ok(policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0)));
}

// Single-source entry through the existing private scalar host dialect.
pub fn Result<usize,Error> compile_scalar_host(ref mut Engine e,ref u8[] source,host_catalog::Catalog imports,
    ref u32[] digest,ref run_config::RunConfig run){
    let policy_limits::CompileLimits limits=source_host_limits(e,run)?;
    if(source.len>limits.source_bytes){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    var ir::Program code=ir::empty();
    switch(compiler::lower_scalar_host_until(source,ref imports,ref mut code,limits.tokens,deadline)){
        case .ok(_):{}
        case .err(problem):{
            if(problem.kind==errors::deadline_kind()){return .err(compile_timeout());}
            let usize at=problem.offset;
            return .err(Error{.status=4,.diagnostic=diagnostics::Error{
                .code=problem,.at=sources::Span{.source=0,.start=at,.end=if(at<source.len){at+1}else{at}}}});
        }
    };
    var usize fuel=metadata_budget::unlimited();
    return retain_limited_host(e,ref code,imports,digest,run,limits,deadline,host_program::single_source(source.len),ref mut fuel);
}

pub fn bool project_host_authority(ref projects::Project project,ref run_config::RunConfig run){
    let usize count=projects::requirements(project);
    if(count!=run_config::requires_count(run) ||
       !bytes::equal(projects::entry_module(project),run_config::module_name(run)) ||
       !bytes::equal(projects::entry_function(project),run_config::function_name(run))){return false;}
    var usize i=0;
    while(i<count){
        let ref u8[] name=switch(projects::requirement(project,i)){
            case .ok(v):{v}case .err(_):{return false;}
        };
        if(!run_config::declares(run,name)){return false;}
        i+=1;
    }
    return true;
}

pub fn Result<usize,Error> compile_anchored_project_host(ref mut Engine e,ref projects::Project project,
    ref mut anchored::Root root,host_catalog::Catalog imports,ref u32[] digest,ref run_config::RunConfig run){
    discard check_run_policy(e,run)?;
    if(!project_host_authority(project,run)){return .err(error(5));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(projects::count(project)>limits.modules){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    let sources::Snapshot snapshot=project_snapshot(project_loader::load_from_until(project,root,source_byte_limit(e),deadline))?;
    return compile_project_host_until(e,project,snapshot,imports,digest,run,limits,deadline);
}

// The broker supplies an owning snapshot and an explicitly selected catalog.
pub fn Result<usize,Error> compile_project_snapshot_host(ref mut Engine e,ref projects::Project project,
    sources::Snapshot snapshot,host_catalog::Catalog imports,ref u32[] digest,ref run_config::RunConfig run){
    discard check_run_policy(e,run)?;
    if(!project_host_authority(project,run)){return .err(error(5));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    let usize deadline=deadline_after(limits.deadline_ms)?;
    return compile_project_host_until(e,project,snapshot,imports,digest,run,limits,deadline);
}

fn Result<usize,Error> compile_project_host_until(ref mut Engine e,ref projects::Project project,
    sources::Snapshot snapshot,host_catalog::Catalog imports,ref u32[] digest,ref run_config::RunConfig run,
    policy_limits::CompileLimits limits,usize deadline){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    if(sources::count(ref snapshot)>limits.modules ||
        sources::snapshot_bytes(ref snapshot)>limits.source_bytes){return .err(error(8));}
    var vec::Vec<ir::Program> code=vec::empty<ir::Program>();
    var usize fuel=0;
    let host_program::SourceMap map=lower_configured_project_host(project,snapshot,ref imports,
        ref mut code,limits,deadline,ref mut fuel)?;
    return retain_limited_host(e,vec::at<ir::Program>(ref code,0),imports,digest,run,limits,deadline,map,ref mut fuel);
}

// Release the index before host verification and keep the lowered IR off the caller's stack.
fn Result<host_program::SourceMap,Error> lower_configured_project_host(ref projects::Project project,
    sources::Snapshot snapshot,ref host_catalog::Catalog imports,ref mut vec::Vec<ir::Program> code,
    policy_limits::CompileLimits limits,usize deadline,ref mut usize fuel){
    var usize selected=0;
    let modules::Index index=switch(project_binding::index_limited(project,snapshot,true,
        limits.tokens,limits.functions,limits.types,limits.depth,limits.fuel,deadline,ref mut selected)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    *fuel=modules::compile_fuel(ref index);
    if(!vec::push<ir::Program>(code,ir::empty()).is_ok){return .err(error(6));}
    discard lower_indexed_host(ref index,selected,imports,vec::at_mut<ir::Program>(code,0),deadline,fuel)?;
    return .ok(host_program::source_set(modules::snapshot(ref index)));
}

pub fn Result<usize,Error> prepare_project_snapshot_host(ref mut Engine e,usize program,
    ref run_config::RunConfig run,bool has_input,ref u8[] input){
    let PreviewHostEntry entry=preview_host_entry(e,program)?;
    if(entry.input!=has_input || (!has_input && input.len!=0)){return .err(error(5));}
    return prepare_host(e,program,run,input,0);
}

// Public entry selection and source-set admission for the embedding adapter.
pub fn Result<usize,Error> compile_preview_host(ref mut Engine e,sources::Snapshot snapshot,host_catalog::Catalog imports,
    ref u8[] module_name,ref u8[] function_name){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(!e.meta.configured){return .err(error(5));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    let usize count=sources::count(ref snapshot);
    if(count==0){return .err(error(1));}
    if(count>limits.modules || sources::snapshot_bytes(ref snapshot)>limits.source_bytes){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    var modules::Index index=switch(modules::build_limited(snapshot,true,limits.tokens,limits.depth,limits.fuel,deadline,limits.functions,limits.types)){
        case .ok(v):{v}
        case .err(e):{return .err(if(modules::declaration_limit(e.kind)){error(8)}else{host_binding_error(e)});}
    };
    let usize selected=switch(modules::bind_preview_entry(ref mut index,module_name,function_name,deadline)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    var ir::Program code=ir::empty();
    var usize fuel=modules::compile_fuel(ref index);
    discard lower_indexed_host(ref index,selected,ref imports,ref mut code,deadline,ref mut fuel)?;
    discard check_compile_image(ref code,limits)?;
    if(clock::expired(deadline)){return .err(compile_timeout());}
    let host_program::SourceMap map=host_program::source_set(modules::snapshot(ref index));
    let host_program::Program verified=verify_preview_host(e,ref code,imports,module_name,function_name,map,deadline,ref mut fuel)?;
    discard admit_host_types(ref verified,limits.types,deadline,ref mut fuel)?;
    return publish_verified_host(e,verified,deadline,ref mut fuel);
}
fn Result<host_program::Program,Error> verify_preview_host(ref Engine e,ref ir::Program code,host_catalog::Catalog imports,
    ref u8[] module_name,ref u8[] function_name,host_program::SourceMap map,usize deadline,ref mut usize fuel){
    let Result<host_program::Program,host_program::Error> checked=host_program::retain_for_entry(code,imports,
        vec::at<policy::Policy>(ref e.policy,0),module_name,function_name,map,deadline,fuel);
    return host_verification(checked);
}
fn Error host_binding_error(modules::Error e){
    let errors::Error code=diagnostics::binding(e);
    if(code.kind==errors::deadline_kind()){return compile_timeout();}
    return Error{.status=4,.diagnostic=diagnostics::Error{.code=code,.at=e.at}};
}
fn Result<usize,Error> lower_indexed_host(ref modules::Index index,usize selected,ref host_catalog::Catalog imports,
    ref mut ir::Program code,usize deadline,ref mut usize fuel){
    return switch(compiler::lower_project_host(index,selected,imports,code,deadline,fuel)){
        case .ok(v):{.ok(v)}
        case .err(e):{.err(if(e.code.kind==errors::deadline_kind()){compile_timeout()}else{Error{.status=4,.diagnostic=e}})}
    };
}

// The adapter owns the associated snapshot, catalog, run and IR. Keeping
// movable owners separate from this plain cursor lets each phase borrow only
// the inputs it needs and transfer ownership at the two sealing boundaries.
pub struct HostProjectCompile {
    usize deadline; usize fuel; policy_limits::CompileLimits limits;
    modules::ProjectScan scan; usize selected;
    u32[8] digest; host_program::SourceMap map;
}
pub resource HostProjectAdmission {
    HostProjectCompile work; run_config::RunConfig run; cleanup { }
}
pub fn HostProjectCompile host_project_work(ref HostProjectAdmission admitted){return admitted.work;}
pub fn ref run_config::RunConfig host_project_run(ref HostProjectAdmission admitted){return ref admitted.run;}
pub fn usize host_project_step_fuel(){return 262144;}
pub fn usize host_project_file_limit(){return 4;}
pub fn usize host_project_member_bytes(){return 1024;}
pub fn usize host_project_json_bytes(){return 4096;}
fn usize host_project_allowance(usize fuel){
    return if(fuel<host_project_step_fuel()){fuel}else{host_project_step_fuel()};
}

pub fn Result<HostProjectAdmission,Error> plan_host_project_compile(ref Engine e,ref sources::Snapshot snapshot,
    ref host_catalog::Catalog imports,ref u8[] configuration){
    let u32 guard=unsafe{control_access_raw(e as ptr void)};
    if(guard!=0){return .err(error(guard));}
    if(e.meta.closed){return .err(error(2));}
    if(!e.meta.configured){return .err(error(5));}
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    let usize count=sources::count(snapshot);
    if(count==0 || host_catalog::count(imports)==0){return .err(error(1));}
    if(count>host_project_file_limit() || count>limits.modules ||
       sources::snapshot_bytes(snapshot)>limits.source_bytes || host_catalog::count(imports)>4 ||
       configuration.len>host_project_json_bytes()){return .err(error(8));}
    var usize i=0;
    while(i<count){
        let usize length=switch(sources::whole(snapshot,i)){
            case .ok(span):{span.end}case .err(_):{return .err(error(1));}
        };
        if(length>host_project_member_bytes()){return .err(error(8));}
        i+=1;
    }
    let usize deadline=deadline_after(limits.deadline_ms)?;
    let run_config::RunConfig run=parse_scalar_run(e,configuration)?;
    let u32[8] digest=switch(host_catalog::digest(imports)){
        case .ok(v):{v}case .err(_):{return .err(error(6));}
    };
    if(clock::expired(deadline)){return .err(compile_timeout());}
    return .ok(HostProjectAdmission{.work=HostProjectCompile{.deadline=deadline,.fuel=limits.fuel,
        .limits=limits,.scan=modules::project_scan(if(limits.tokens<160){limits.tokens}else{160},limits.depth,
            limits.fuel,deadline,if(limits.functions<4){limits.functions}else{4},limits.types),
        .selected=0,.digest=digest,.map=host_program::source_set(snapshot)},.run=run});
}
pub fn usize host_project_fuel(ref HostProjectCompile work){return work.fuel;}
pub fn Result<bool,Error> advance_host_project_index(ref mut HostProjectCompile work,ref sources::Snapshot snapshot){
    let usize limit=host_project_allowance(work.fuel);
    work.scan.fuel.remaining=limit;
    let Result<usize,modules::Error> advanced=modules::advance_host_project_scan(snapshot,ref mut work.scan);
    work.fuel-=limit-work.scan.fuel.remaining;
    work.scan.fuel.remaining=work.fuel;
    switch(advanced){
        case .ok(_):{}case .err(e):{return .err(staged_host_binding_error(e));}
    };
    return .ok(work.scan.names==sources::count(snapshot));
}
fn Error staged_host_binding_error(modules::Error e){
    return if(modules::declaration_limit(e.kind)){error(8)}else{host_binding_error(e)};
}
pub fn Result<modules::Index,Error> bind_host_project(ref mut HostProjectCompile work,sources::Snapshot snapshot,
    ref run_config::RunConfig run){
    var modules::Index index=switch(modules::seal_project_scan(snapshot,ref work.scan)){
        case .ok(v):{v}case .err(e):{return .err(staged_host_binding_error(e));}
    };
    let usize limit=host_project_allowance(work.fuel);
    let usize selected=switch(modules::bind_entry(ref mut index,run_config::module_name(run),
        run_config::function_name(run),work.deadline,limit)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    work.fuel-=limit-modules::compile_fuel(ref index);
    work.selected=selected;
    return .ok(index);
}
pub fn Result<vec::Vec<ir::Program>,Error> host_project_image(){
    var vec::Vec<ir::Program> candidate=vec::empty<ir::Program>();
    if(!vec::push<ir::Program>(ref mut candidate,ir::empty()).is_ok){return .err(error(6));}
    return .ok(candidate);
}
pub fn compiler::HostProjectLowering host_project_lowering(ref HostProjectCompile work){
    return compiler::host_project_lowering(work.selected);
}
pub fn Result<bool,Error> advance_host_project_lower(ref mut HostProjectCompile work,ref modules::Index index,
    ref host_catalog::Catalog imports,ref mut vec::Vec<ir::Program> candidate,
    ref mut compiler::HostProjectLowering lowering){
    let usize deadline=work.deadline;
    if(clock::expired(deadline)){return .err(compile_timeout());}
    let usize limit=host_project_allowance(work.fuel);
    var usize remaining=limit;
    let Result<bool,diagnostics::Error> advanced=compiler::advance_host_project_lowering(index,imports,
        vec::at_mut<ir::Program>(candidate,0),lowering,deadline,ref mut remaining);
    work.fuel-=limit-remaining;
    return switch(advanced){
        case .ok(v):{.ok(v)}case .err(e):{.err(if(e.code.kind==errors::deadline_kind()){compile_timeout()}
            else{Error{.status=4,.diagnostic=e}})}
    };
}
pub fn Result<host_program::Program,Error> verify_host_project(ref Engine e,ref mut HostProjectCompile work,
    vec::Vec<ir::Program> candidate,host_catalog::Catalog imports,ref run_config::RunConfig run){
    discard check_run_policy(e,run)?;
    if(e.meta.poisoned){return .err(error(14));}
    let ref ir::Program code=vec::at<ir::Program>(ref candidate,0);
    if(code.count>32 || code.registers>32){return .err(error(8));}
    discard check_compile_image_until(code,work.limits,work.deadline)?;
    let usize limit=host_project_allowance(work.fuel);
    var usize remaining=limit;
    // Transfer the provisional IR vector without copying the full image.
    let Result<host_program::Program,Error> proof=host_verification(host_program::retain_owned_metered(candidate,
        imports,work.digest,vec::at<policy::Policy>(ref e.policy,0),run,work.map,work.deadline,ref mut remaining));
    work.fuel-=limit-remaining;
    let host_program::Program verified=proof?;
    let usize available=remaining;
    let Result<usize,Error> fits=admit_host_types(ref verified,work.limits.types,work.deadline,ref mut remaining);
    work.fuel-=available-remaining;
    discard fits?;
    return .ok(verified);
}
pub fn Result<usize,Error> publish_host_project(ref mut Engine e,ref mut HostProjectCompile work,host_program::Program verified){
    if(e.meta.poisoned){return .err(error(14));}
    let usize limit=host_project_allowance(work.fuel);
    var usize remaining=limit;
    let Result<usize,Error> published=publish_verified_host(e,verified,work.deadline,ref mut remaining);
    work.fuel-=limit-remaining;
    return published;
}
fn Result<usize,Error> retain_limited_host(ref mut Engine e,ref ir::Program code,host_catalog::Catalog imports,
    ref u32[] digest,ref run_config::RunConfig run,policy_limits::CompileLimits limits,
    usize deadline,host_program::SourceMap map,ref mut usize fuel){
    discard check_compile_image(code,limits)?;
    return retain_verified_host(e,code,imports,digest,run,deadline,map,fuel,limits.types);
}
fn Result<usize,Error> check_output_compile_image(ref output_programs::Program code,policy_limits::CompileLimits limits){
    let ref compile_ir::Program image=output_programs::code(code);
    return check_compile_image(ref image.body,limits);
}
fn Result<usize,Error> check_compile_image(ref ir::Program code,policy_limits::CompileLimits limits){
    return check_compile_image_until(code,limits,0);
}

fn Result<usize,Error> check_compile_image_until(ref ir::Program code,policy_limits::CompileLimits limits,usize deadline){
    if(deadline!=0 && clock::expired(deadline)){return .err(compile_timeout());}
    if(code.count>limits.instructions || code.function_count>limits.functions){return .err(error(8));}
    var usize f=0;
    while(f<code.function_count){
        if(deadline!=0 && clock::expired(deadline)){return .err(compile_timeout());}
        if(code.register_ends[f]-code.register_starts[f]>limits.registers_per_function){return .err(error(8));}
        f+=1;
    }
    return .ok(code.count);
}

// Check-only entry admission. Input bytes and executable ownership are outside
// this operation. It cannot allocate an Instance or dispatch an instruction.
pub fn Result<usize,Error> check_values(ref Engine e,ref u8[] source){
    return check_value_entry(e,source,false);
}

pub fn Result<usize,Error> check_value_input(ref Engine e,ref u8[] source){
    return check_value_entry(e,source,true);
}

fn Result<usize,Error> admit_value_source(ref Engine e,ref u8[] source){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    if(e.meta.closed){return .err(error(2));}
    if(e.meta.poisoned){return .err(error(14));}
    // A resumable compile keeps the sole compile slot until its source is released.
    if(e.meta.programs.compile_source!=0){return .err(error(3));}
    if(source.len>sources::source_limit()){return .err(error(8));}
    if(e.meta.configured){
        let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0));
        if(source.len>limits.source_bytes){return .err(error(8));}
    }
    return .ok(0);
}
fn Result<usize,Error> value_compile_deadline(ref Engine e,usize requested){
    let usize ceiling=compile_deadline(e,0)?;
    if(ceiling==0 || (requested!=0 && requested<ceiling)){return .ok(requested);}
    return .ok(ceiling);
}
fn Result<usize,Error> value_compile_fuel(ref Engine e,ref u8[] source,usize deadline){
    if(!e.meta.configured){return .ok(metadata_budget::unlimited());}
    let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0));
    var usize fuel=limits.fuel;
    if(clock::expired(deadline)){return .err(compile_timeout());}
    switch(metadata_budget::charge(ref mut fuel,source.len,0)){
        case .ok(_):{}case .err(e):{return .err(value_source_error(e));}
    };
    discard check_value_source_limits(source,limits,deadline,ref mut fuel)?;
    return .ok(fuel);
}
fn Result<usize,Error> check_value_source_limits(ref u8[] source,policy_limits::CompileLimits limits,
    usize deadline,ref mut usize fuel){
    if(source.len<=limits.tokens && source.len<=limits.depth){return .ok(0);}
    var lexer::State cursor=lexer::empty();
    var bool in_body=false;
    var usize nesting=0;
    while(true){
        switch(lexer::next_metered(source,ref mut cursor,deadline,fuel)){
            case .ok(_):{}case .err(e):{return .err(value_source_error(e));}
        };
        let u8 kind=cursor.kind;
        if(kind==0){break;}
        if(cursor.tokens>limits.tokens){return .err(value_source_limit(cursor.begin));}
        if(!in_body){
            if(kind==123){in_body=true;}
        }else if(kind==40 || kind==91 || kind==123){
            if(nesting==limits.depth){return .err(value_source_limit(cursor.begin));}
            nesting+=1;
        }else if(kind==41 || kind==93 || kind==125){
            if(nesting!=0){nesting-=1;}
            else if(kind==125){in_body=false;}
        }
    }
    return .ok(0);
}
fn Error value_source_limit(usize offset){
    return Error{.status=8,.diagnostic=diagnostics::absent(errors::make(4,offset))};
}
fn Result<usize,Error> check_value_image(ref Engine e,ref value_ir::Program unit,usize deadline,ref mut usize fuel){
    if(!e.meta.configured){return .ok(unit.body.count);}
    let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0));
    let usize count=check_compile_image_until(ref unit.body,limits,deadline)?;
    return switch(compile_types::fits_values(unit,limits.types,deadline,fuel)){
        case .ok(fits):{if(fits){.ok(count)}else{.err(error(8))}}
        case .err(e):{.err(value_source_error(e))}
    };
}
fn Result<usize,Error> check_value_entry(ref Engine e,ref u8[] source,bool input){
    discard admit_value_source(e,source)?;
    let usize deadline=value_compile_deadline(e,0)?;
    var usize fuel=value_compile_fuel(e,source,deadline)?;
    var usize peak=0;
    let unit=switch(lower_value_entry(e,source,input,deadline,ref mut peak,ref mut fuel)){
        case .ok(v):{v}case .err(e):{return .err(value_source_error(e));}
    };
    discard check_value_image(e,ref unit,deadline,ref mut fuel)?;
    switch(verifier::inspect_value_entry_metered(ref unit,input,deadline,ref mut fuel)){
        case .ok(_):{}
        case .err(e):{return .err(value_source_error(e));}
    };
    if(deadline!=0 && clock::expired(deadline)){return .err(compile_timeout());}
    return .ok(unit.body.count);
}
fn usize value_working(ref Engine e){return memory::working_available(ref e.meta.programs);}
fn Result<value_ir::Program,errors::Error> lower_value_entry(ref Engine e,ref u8[] source,bool input,usize deadline,ref mut usize peak,ref mut usize fuel){
    let usize depth=if(e.meta.configured){policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0)).depth}else{0};
    let usize working=value_working(e);
    return value_source::compile_entry_observed(source,input,deadline,depth,working,peak,fuel);
}
fn Error value_source_error(errors::Error e){
    if(e.kind==15){return error(6);}
    if(e.kind==errors::compile_depth_kind()){return value_source_limit(e.offset);}
    if(e.kind==errors::memory_limit_kind()){return Error{.status=8,.diagnostic=diagnostics::absent(e)};}
    return Error{.status=4,.diagnostic=diagnostics::absent(e)};
}

pub fn Result<usize,Error> begin_staged_eval_i32(ref Engine e,ref u8[] source){
    discard admit_value_source(e,source)?;
    discard configured_compile_limits(e)?;
    return value_compile_deadline(e,0);
}

fn Result<usize,Error> admit_eval_work(ref mut Engine e){
    let value_programs::Program empty=value_programs::absent();
    let usize work=unsafe{compile_fact_raw(ref empty as ptr void,2,0)};
    if(work==0 || work>value_working(e)){return .err(error(8));}
    return record_value_peak(e,work);
}

pub fn value_ir::Program empty_eval_unit(){
    return value_ir::Program{.body=ir::empty(),.catalog=value_properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
}

pub struct StagedEval { value_ir::Program unit; compiler::EvalBody body; usize fuel; usize deadline; }

pub resource StagedProjectEval { modules::Index index; usize selected; usize deadline; cleanup {} }
pub fn ref modules::Index staged_project_index(ref StagedProjectEval candidate){return ref candidate.index;}
pub fn usize staged_project_symbol(ref StagedProjectEval candidate){return candidate.selected;}
pub fn usize staged_project_deadline(ref StagedProjectEval candidate){return candidate.deadline;}

pub fn Result<StagedProjectEval,Error> index_staged_scalar_project(ref mut Engine e,ref ProjectPreparation prepared,
    sources::Snapshot snapshot,ref u8[] module_name,ref u8[] function_name){
    if(project_preparation_work(prepared,ref snapshot).phase!=5){return .err(error(7));}
    let usize deadline=prepared.deadline;
    if(clock::expired(deadline)){return .err(compile_timeout());}
    discard admit_eval_work(e)?;
    return bind_staged_scalar_project(prepared,snapshot,module_name,function_name);
}

// The trusted CLI uses the same admission and named binding without an Engine
// handle. Its compile budget is independent of guest execution Fuel.
pub fn ProjectPreparation scalar_cli_preparation(){
    return ProjectPreparation{.scan=modules::project_scan(1024,128,32000000,0,8,0),.checked=0,.deadline=0};
}
pub fn Result<StagedProjectEval,Error> bind_staged_scalar_project(ref ProjectPreparation prepared,
    sources::Snapshot snapshot,ref u8[] module_name,ref u8[] function_name){
    let usize deadline=prepared.deadline;
    var modules::Index index=switch(modules::seal_project_scan(snapshot,ref prepared.scan)){
        case .ok(v):{v}case .err(reason):{return .err(preview_binding_error(reason));}
    };
    let usize available=modules::compile_fuel(ref index);
    let usize selected=switch(modules::bind_entry(ref mut index,module_name,function_name,deadline,available)){
        case .ok(v):{v}case .err(reason):{return .err(preview_binding_error(reason));}
    };
    return .ok(StagedProjectEval{.index=index,.selected=selected,.deadline=deadline});
}

pub fn Result<compiler::EvalBody,Error> prepare_staged_scalar_project(ref StagedProjectEval candidate,
    ref mut ir::Program unit,ref mut usize fuel){
    if(clock::expired(candidate.deadline)){return .err(compile_timeout());}
    let ref modules::Index index=ref candidate.index;
    *fuel=modules::compile_fuel(index);
    return switch(compiler::begin_indexed_eval_body(index,candidate.selected,unit,candidate.deadline,fuel)){
        case .ok(v):{.ok(v)}case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<bool,Error> advance_scalar_project_context(ref StagedProjectEval candidate,
    ref mut source_work::State context,ref mut usize fuel){
    let ref modules::Index index=ref candidate.index;
    if(clock::expired(candidate.deadline)){return .err(compile_timeout());}
    var metadata_budget::State meter=metadata_budget::empty();
    switch(metadata_budget::reset_metered(ref mut meter,fuel,0)){
        case .ok(_):{}case .err(e):{return .err(project_eval_error(index,e));}
    };
    return switch(source_work::advance(index,context,ref mut meter)){
        case .ok(done):{.ok(done)}case .err(e):{.err(project_eval_error(index,e.code))}
    };
}

pub fn Result<bool,Error> advance_scalar_project_signatures(ref StagedProjectEval candidate,
    ref source_work::State context,ref mut signature_scan::State signatures,ref mut usize fuel){
    let ref modules::Index index=ref candidate.index;
    if(clock::expired(candidate.deadline)){return .err(compile_timeout());}
    var metadata_budget::State meter=metadata_budget::empty();
    switch(metadata_budget::reset_metered(ref mut meter,fuel,0)){
        case .ok(_):{}case .err(e):{return .err(project_eval_error(index,e));}
    };
    return switch(signature_scan::advance_indexed(sources::payload(modules::snapshot(index)),ref context.context.result.context,
        index,signatures,ref mut meter)){
        case .ok(done):{.ok(done)}case .err(e):{.err(project_eval_error(index,e))}
    };
}

pub fn Result<usize,Error> finish_scalar_project_signatures(ref StagedProjectEval candidate,
    ref signature_scan::State signatures,ref mut ir::Program unit,ref mut compiler::EvalBody body,bool wide){
    if(clock::expired(candidate.deadline)){return .err(compile_timeout());}
    let ref modules::Index index=ref candidate.index;
    let ref functions::Table table=switch(signature_scan::prepared_view(signatures)){
        case .ok(v):{v}case .err(e):{return .err(project_eval_error(index,e));}
    };
    return switch(compiler::finish_indexed_eval_body_into(table,unit,body,if(wide){9}else{1})){
        case .ok(v):{.ok(v)}case .err(e):{.err(project_eval_error(index,e))}
    };
}

pub fn Result<bool,Error> lower_staged_scalar_project(ref modules::Index index,ref mut ir::Program unit,
    ref mut compiler::EvalBody body,usize deadline,ref mut usize fuel,bool split_if){
    return switch(compiler::advance_eval_body(sources::payload(modules::snapshot(index)),unit,body,deadline,fuel,split_if)){
        case .ok(done):{.ok(done)}case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<value_programs::EvalProof,Error> verify_staged_scalar_project(ref Engine e,ref modules::Index index,
    ref value_ir::Program unit,usize deadline,ref mut usize fuel){
    discard check_value_image(e,unit,deadline,fuel)?;
    return switch(value_programs::prove_eval_i32(unit,deadline,fuel)){
        case .ok(proof):{.ok(proof)}case .err(reason):{.err(project_eval_error(index,reason.code))}
    };
}

pub fn Result<verifier::Validation,Error> begin_staged_scalar_validation(ref Engine e,ref modules::Index index,
    ref value_ir::Program unit,usize deadline,ref mut usize fuel,bool wide){
    discard check_value_image(e,unit,deadline,fuel)?;
    if(unit.body.arrays.count!=0 || unit.body.records.count!=0){
        return .err(project_eval_error(index,errors::make(5,0)));
    }
    return switch(verifier::begin_scalar_validation(ref unit.body,deadline,fuel,wide)){
        case .ok(work):{.ok(work)}case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<bool,Error> advance_staged_scalar_validation(ref modules::Index index,ref value_ir::Program unit,
    ref mut verifier::Validation work,usize deadline,ref mut usize fuel){
    return switch(verifier::advance_scalar_validation(ref unit.body,work,deadline,fuel)){
        case .ok(done):{.ok(done)}case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<usize,Error> finish_staged_scalar_validation(ref modules::Index index,
    ref value_ir::Program unit,ref verifier::Validation work,usize deadline,ref mut usize fuel){
    return switch(verifier::finish_scalar_validation(ref unit.body,work,deadline,fuel)){
        case .ok(count):{.ok(count)}
        case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<bool,Error> advance_staged_scalar_graph(ref modules::Index index,ref value_ir::Program unit,
    ref mut verifier::ScalarGraphWork work,usize deadline,ref mut usize fuel){
    return switch(verifier::advance_scalar_project_graph(ref unit.body,work,deadline,fuel)){
        case .ok(done):{.ok(done)}case .err(reason):{.err(project_eval_error(index,reason))}
    };
}

pub fn Result<usize,Error> publish_staged_scalar_project(ref mut Engine e,ref modules::Index index,usize selected,
    ref value_ir::Program unit,value_programs::EvalProof proof,usize deadline,ref mut usize fuel){
    let EntryBinding entry=switch(bind_symbol(index,selected)){
        case .ok(v):{v}case .err(status):{return .err(error(status));}
    };
    let usize publication=preflight_value_publication(e,deadline)?;
    let value_programs::Program retained=switch(value_programs::retain_proved_eval_i32(unit,proof,deadline,publication,fuel)){
        case .ok(v):{v}case .err(reason):{return .err(project_eval_error(index,reason.code));}
    };
    return publish_values(e,retained,deadline,entry);
}

pub fn Result<value_programs::EvalStorageWork,Error> begin_staged_eval_storage(ref Engine e,
    ref modules::Index index,usize selected,usize deadline){
    discard bind_staged_eval(index,selected)?;
    discard preflight_value_publication(e,deadline)?;
    return .ok(value_programs::eval_storage_work());
}

pub fn Result<bool,Error> advance_staged_eval_storage(ref modules::Index index,ref value_ir::Program unit,
    ref mut value_programs::EvalStorageWork work,usize deadline,ref mut usize fuel){
    return switch(value_programs::advance_eval_storage(unit,work,deadline,fuel)){
        case .ok(done):{.ok(done)}case .err(reason):{.err(project_eval_error(index,reason.code))}
    };
}

pub fn Result<usize,Error> seal_staged_eval_project(ref mut Engine e,ref modules::Index index,usize selected,
    ref value_ir::Program unit,ref verifier::Validation verified,ref value_programs::EvalStorageWork work,
    usize deadline,ref mut usize fuel){
    let EntryBinding entry=bind_staged_eval(index,selected)?;
    // Other handles can be used between steps. Revalidate the live quota
    // before allocating the immutable snapshot and publishing its handle.
    let usize publication=preflight_value_publication(e,deadline)?;
    let value_programs::Program retained=switch(value_programs::seal_staged_eval(
        unit,ref verified.loans,work,deadline,publication,fuel)){
        case .ok(v):{v}case .err(reason):{return .err(project_eval_error(index,reason.code));}
    };
    return publish_values(e,retained,deadline,entry);
}

fn Result<EntryBinding,Error> bind_staged_eval(ref modules::Index index,usize selected){
    return switch(bind_symbol(index,selected)){
        case .ok(v):{.ok(v)}case .err(status):{.err(error(status))}
    };
}

fn Error project_eval_error(ref modules::Index index,errors::Error cause){
    if(cause.kind==errors::deadline_kind()){return compile_timeout();}
    let Error classified=value_source_error(cause);
    return Error{.status=classified.status,.diagnostic=if(cause.location!=0){classified.diagnostic}
        else{diagnostics::map_unscoped(modules::snapshot(index),cause)}};
}

pub fn Result<StagedEval,Error> index_staged_eval_i32(ref mut Engine e,ref u8[] source,usize deadline){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    switch(staged_profile::admit_eval_i32(source)){
        case .ok(_):{}
        case .err(reason):{return .err(project_profile_error(reason,0,source.len));}
    };
    discard admit_eval_work(e)?;
    var usize fuel=value_compile_fuel(e,source,deadline)?;
    var value_ir::Program unit=empty_eval_unit();
    let compiler::EvalBody body=switch(compiler::begin_eval_body(source,ref mut unit.body,deadline,ref mut fuel)){
        case .ok(v):{v}case .err(reason):{return .err(scalar_compile_error(reason,source.len));}
    };
    return .ok(StagedEval{.unit=unit,.body=body,.fuel=fuel,.deadline=deadline});
}

pub fn Result<bool,Error> lower_staged_eval_i32(ref mut ir::Program unit,ref mut compiler::EvalBody body,
    ref u8[] source,usize deadline,ref mut usize fuel){
    return switch(compiler::advance_eval_body(source,unit,body,deadline,fuel,false)){
        case .ok(done):{.ok(done)}case .err(reason):{.err(scalar_compile_error(reason,source.len))}
    };
}

pub fn Result<value_programs::EvalProof,Error> verify_staged_eval_i32(ref Engine e,ref value_ir::Program unit,
    usize length,usize deadline,ref mut usize fuel){
    discard check_value_image(e,unit,deadline,fuel)?;
    return switch(value_programs::prove_eval_i32(unit,deadline,fuel)){
        case .ok(proof):{.ok(proof)}case .err(reason):{.err(scalar_compile_error(reason.code,length))}
    };
}

pub fn Result<usize,Error> publish_staged_eval_i32(ref mut Engine e,ref value_ir::Program unit,
    value_programs::EvalProof proof,usize length,usize deadline,ref mut usize fuel){
    let usize publication=preflight_value_publication(e,deadline)?;
    let value_programs::Program retained=switch(value_programs::retain_proved_eval_i32(unit,proof,deadline,publication,fuel)){
        case .ok(v):{v}case .err(reason):{return .err(scalar_compile_error(reason.code,length));}
    };
    return publish_eval_i32(e,retained,deadline,length);
}

// Admit the CLI's independently verified scalar entry as an Engine-owned Program.
pub fn Result<usize,Error> compile_eval_i32(ref mut Engine e,ref u8[] source){
    return compile_eval_scalar(e,source,1);
}
pub fn Result<usize,Error> compile_eval_i64(ref mut Engine e,ref u8[] source){
    return compile_eval_scalar(e,source,9);
}
fn Result<usize,Error> compile_eval_scalar(ref mut Engine e,ref u8[] source,u8 tag){
    discard admit_value_source(e,source)?;
    let usize deadline=value_compile_deadline(e,0)?;
    discard configured_compile_limits(e)?;
    discard admit_eval_work(e)?;
    var usize fuel=value_compile_fuel(e,source,deadline)?;
    var value_ir::Program unit=empty_eval_unit();
    switch(compiler::lower_eval_scalar(source,ref mut unit.body,tag,deadline,ref mut fuel)){
        case .ok(_):{}
        case .err(e):{return .err(scalar_compile_error(e,source.len));}
    };
    discard check_value_image(e,ref unit,deadline,ref mut fuel)?;
    let usize publication=preflight_value_publication(e,deadline)?;
    let value_programs::Program retained=switch(value_programs::retain_eval_scalar(ref unit,tag,deadline,publication,ref mut fuel)){
        case .ok(v):{v}case .err(e):{return .err(scalar_compile_error(e.code,source.len));}
    };
    return publish_eval_i32(e,retained,deadline,source.len);
}

fn Result<usize,Error> publish_eval_i32(ref mut Engine e,value_programs::Program retained,usize deadline,usize length){
    var u8[128] scope=[0;128];
    scope[0]=109;scope[1]=97;scope[2]=105;scope[3]=110;
    var u8[64] function=[0;64];
    let ref u8[] name=b"evaluate";
    var usize i=0;while(i<name.len){function[i]=name[i];i+=1;}
    let EntryBinding entry=EntryBinding{.scope=scope,.function=function,.scope_len=4,.function_len=8,
        .emits=false,.requires_output=false,.source_map=host_program::single_source(length)};
    return publish_values(e,retained,deadline,entry);
}
fn Error scalar_compile_error(errors::Error failure,usize length){
    let Error result=value_source_error(failure);
    let host_program::SourceMap map=host_program::single_source(length);
    if(failure.location!=0){return result;}
    return Error{.status=result.status,.diagnostic=diagnostics::Error{
        .code=failure,.at=host_program::offset_span(ref map,failure.offset)}};
}

pub fn Result<usize,Error> compile_values(ref mut Engine e,ref u8[] source){
    return compile_value_entry(e,source,false,0);
}

pub fn Result<usize,Error> compile_value_input(ref mut Engine e,ref u8[] source){
    return compile_value_entry(e,source,true,0);
}

pub fn Result<usize,Error> compile_values_until(ref mut Engine e,ref u8[] source,bool input,usize deadline){
    return compile_value_entry(e,source,input,deadline);
}

fn Result<usize,Error> compile_value_entry(ref mut Engine e,ref u8[] source,bool input,usize requested){
    discard admit_value_source(e,source)?;
    let usize deadline=value_compile_deadline(e,requested)?;
    var usize fuel=value_compile_fuel(e,source,deadline)?;
    var usize peak=0;
    let unit=switch(lower_value_entry(e,source,input,deadline,ref mut peak,ref mut fuel)){
        case .ok(v):{v}
        case .err(failure):{
            discard record_value_peak(e,peak)?;
            return .err(value_source_error(failure));
        }
    };
    discard record_value_peak(e,peak)?;
    return retain_value_candidate(e,ref unit,input,deadline,ref mut fuel,empty_entry());
}
fn Result<usize,Error> retain_value_candidate(ref mut Engine e,ref value_ir::Program unit,bool input,usize deadline,ref mut usize fuel,EntryBinding binding){
    discard check_value_image(e,unit,deadline,fuel)?;
    let usize publication_work=preflight_value_publication(e,deadline)?;
    let value_programs::Program retained=switch(value_programs::retain_entry_metered(unit,input,deadline,publication_work,fuel)){
        case .ok(v):{v}case .err(e):{return .err(value_source_error(e.code));}
    };
    return publish_values(e,retained,deadline,binding);
}

fn Result<usize,Error> record_value_peak(ref mut Engine e,usize peak){
    if(peak==0){return .ok(0);}
    let u32 status=unsafe{call_raw(e as ptr mut void,16,0,peak)};
    return if(status==0){.ok(peak)}else{.err(error(status))};
}

fn Result<usize,Error> preflight_value_publication(ref Engine e,usize deadline){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    if(e.meta.next==0 || vec::len<Program>(ref e.programs)>=e.meta.limits.programs){return .err(error(8));}
    if(vec::len<Program>(ref e.programs)>=vec::capacity<Program>(ref e.programs)){return .err(error(7));}
    let value_programs::Program empty=value_programs::absent();
    let usize width=unsafe{compile_fact_raw(ref empty as ptr void,2,0)};
    let usize capacity=control_layout::capacity(1);
    if(width==0 || width>18446744073709551615/capacity){return .err(error(7));}
    // Snapshot reserve(1) allocates the initial SDK vector block.
    if(!memory::can_publish(ref e.meta.programs,width*capacity)){return .err(error(8));}
    // One vector allocation, one copy rounded to 64-byte blocks, one registry row.
    return .ok(3+(width-1)/64);
}

// Adopt an already proved immutable typed Program into the same registry as
// the other executable variants. The default Engine does not infer authority
// for any configured run from this native caller-owned Program.
pub fn Result<usize,Error> retain_values(ref mut Engine e,value_programs::Program program){
    return publish_values(e,program,0,empty_entry());
}
fn Result<usize,Error> publish_values(ref mut Engine e,value_programs::Program program,usize deadline,EntryBinding binding){
    if(!value_programs::present(ref program) || value_programs::buffer_output(ref program)){return .err(error(1));}
    var value_programs::Program incoming=program;
    let value_programs::Program empty=value_programs::absent();
    let vec::Vec<host_program::Program> host_empty=vec::empty<host_program::Program>();
    let u32 status=unsafe{retain_values_raw(e as ptr mut void,ref mut incoming as ptr mut void,ref empty as ptr void,ref host_empty as ptr void,deadline,ref binding as ptr void)};
    return result(e,status);
}
// Trusted internal IR admission. The Engine retains the resulting verified owner.
pub fn Result<usize,Error> retain_scalar_host(ref mut Engine e,ref ir::Program code,host_catalog::Catalog imports,
    ref u32[] digest,ref run_config::RunConfig run){
    let usize checked=check_run_policy(e,run)?;
    discard configured_compile_limits(e)?;
    let usize deadline=compile_deadline(e,0)?;
    var usize fuel=metadata_budget::unlimited();
    return retain_verified_host(e,code,imports,digest,run,deadline,host_program::unknown_sources(),ref mut fuel,4096);
}
fn Result<usize,Error> retain_verified_host(ref mut Engine e,ref ir::Program code,host_catalog::Catalog imports,
    ref u32[] digest,ref run_config::RunConfig run,usize deadline,host_program::SourceMap map,ref mut usize fuel,usize type_limit){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    let host_program::Program verified=verify_scalar_host(e,code,imports,digest,run,map,deadline,fuel)?;
    discard admit_host_types(ref verified,type_limit,deadline,fuel)?;
    return publish_verified_host(e,verified,deadline,fuel);
}
fn Result<usize,Error> admit_host_types(ref host_program::Program verified,usize limit,usize deadline,ref mut usize fuel){
    return switch(compile_types::fits_host(verified,limit,deadline,fuel)){
        case .ok(fits):{if(fits){.ok(0)}else{.err(error(8))}}
        case .err(e):{.err(if(e.kind==errors::deadline_kind()){compile_timeout()}
            else{Error{.status=4,.diagnostic=diagnostics::absent(e)}})}
    };
}
fn Result<usize,Error> publish_verified_host(ref mut Engine e,host_program::Program verified,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    let usize width=unsafe{program_width_raw(8)};
    // Reserve the host slot, copy its owner and publish one Engine row.
    let usize work=2+(width+63)/64;
    switch(metadata_budget::charge(fuel,work,0)){
        case .ok(_):{}case .err(e):{return .err(Error{.status=4,.diagnostic=diagnostics::absent(errors::absent(e.kind,0))});}
    };
    var vec::Vec<host_program::Program> incoming=vec::empty<host_program::Program>();
    if(!vec::push<host_program::Program>(ref mut incoming,verified).is_ok){return .err(error(6));}
    let vec::Vec<host_program::Program> empty=vec::empty<host_program::Program>();
    let value_programs::Program values_empty=value_programs::absent();
    let u32 status=unsafe{retain_host_raw(e as ptr mut void,ref mut incoming as ptr mut void,ref empty as ptr void,deadline,ref values_empty as ptr void)};
    return result(e,status);
}

fn Result<host_program::Program,Error> verify_scalar_host(ref Engine e,ref ir::Program code,host_catalog::Catalog imports,
    ref u32[] digest,ref run_config::RunConfig run,host_program::SourceMap map,usize deadline,ref mut usize fuel){
    let usize checked=check_run_policy(e,run)?;
    if(e.meta.poisoned){return .err(error(14));}
    if(e.meta.admission==0 || e.meta.next==0 || vec::len<Program>(ref e.programs)>=e.meta.limits.programs){return .err(error(8));}
    let Result<host_program::Program,host_program::Error> proof=host_program::retain_metered(code,imports,digest,
        vec::at<policy::Policy>(ref e.policy,0),run,map,deadline,fuel);
    return host_verification(proof);
}
fn Result<host_program::Program,Error> host_verification(Result<host_program::Program,host_program::Error> checked){
    return switch(checked){
        case .ok(v):{.ok(v)}
        case .err(reason):{return .err(switch(reason){
            case .Authority:{error(5)}case .Allocation:{error(6)}case .Code:{error(4)}
            case .Catalog:{error(1)}case .Binding:{error(1)}
            case .Fuel:{Error{.status=4,.diagnostic=diagnostics::absent(errors::absent(4,0))}}
            case .Deadline:{compile_timeout()}
        });}
    };
}

pub fn Result<bool,Error> host_program_emits(ref Engine e,usize id){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    let usize pi=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Program retained=vec::at<Program>(ref e.programs,pi);
    if(vec::len<host_program::Program>(ref retained.host)!=1){return .err(error(1));}
    return .ok(host_program::emits(vec::at<host_program::Program>(ref retained.host,0)));
}

// Trusted embedding can reuse the output Machine for its resumable dispatcher.
// The embedding profile advertises the retained proof's capabilities.
pub struct PreviewEntry { bool accepts_input; bool emits; bool tagged; }
pub fn Result<bool,Error> has_value_program(ref Engine e,usize id){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    let usize pi=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    return .ok(value_programs::present(ref vec::at<Program>(ref e.programs,pi).values));
}
pub fn Result<PreviewEntry,Error> preview_entry(ref Engine e,usize id){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    let usize pi=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Program retained=vec::at<Program>(ref e.programs,pi);
    if(value_programs::present(ref retained.values)){
        if(value_programs::scalar_entry(ref retained.values)){return .err(error(1));}
        return .ok(PreviewEntry{.accepts_input=value_programs::accepts_input(ref retained.values),.emits=false,.tagged=true});
    }
    if(vec::len<output_programs::Program>(ref retained.output)!=1){return .err(error(1));}
    let ref output_programs::Program code=vec::at<output_programs::Program>(ref retained.output,0);
    return .ok(PreviewEntry{.tagged=false,.accepts_input=output_programs::accepts_input(code),.emits=output_programs::requires_emit(code)});
}

fn Result<ref host_program::Program,Error> preview_host_program(ref Engine e,usize id){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    let usize pi=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Program retained=vec::at<Program>(ref e.programs,pi);
    if(vec::len<host_program::Program>(ref retained.host)!=1){return .err(error(1));}
    return .ok(vec::at<host_program::Program>(ref retained.host,0));
}

pub struct PreviewHostEntry { bool input; bool emits; usize requirements; }
pub fn Result<PreviewHostEntry,Error> preview_host_entry(ref Engine e,usize id){
    let ref host_program::Program p=preview_host_program(e,id)?;
    return .ok(PreviewHostEntry{.input=host_program::accepts_input(p),.emits=host_program::emits(p),
        .requirements=host_program::requirements(p)});
}
pub fn Result<ref host_catalog::Catalog,Error> preview_host_catalog(ref Engine e,usize id){
    let ref host_program::Program p=preview_host_program(e,id)?;
    return .ok(host_program::imports(p));
}
pub fn Result<ref u8[],Error> preview_host_capability(ref Engine e,usize id,usize index){
    let ref host_program::Program p=preview_host_program(e,id)?;
    return switch(host_catalog::capability(host_program::imports(p),index)){
        case .ok(name):{.ok(name)}case .err(_):{.err(error(7))}
    };
}

pub fn Result<usize,Error> prepare_scalar_host(ref mut Engine e,usize program,ref run_config::RunConfig run){
    return prepare_host(e,program,run,b"",0);
}
pub fn Result<usize,Error> prepare_input_host(ref mut Engine e,usize program,ref run_config::RunConfig run,
    ref input_bytes::Snapshot input){
    let policy_limits::RunLimits limits=check_run_input(e,run,input)?;
    // Charge the caller's immutable Snapshot during the handoff as well as the
    // exchange's own retained copy. No source pointer survives this call.
    return prepare_host(e,program,run,input_bytes::view(input),input_bytes::capacity(input)+1);
}
fn Result<usize,Error> prepare_host(ref mut Engine e,usize program,ref run_config::RunConfig run,
    ref u8[] input,usize selected){
    let u32 status=unsafe{prepare_host_raw(e as ptr mut void,program,run as ptr void,input as ptr u8,input.len,selected)};
    return result(e,status);
}
pub fn Result<Event,Error> reply_scalar_host(ref mut Engine e,usize instance,usize run,usize request,u8 kind,ref u8[] payload){
    return receive_host_reply(e,instance,run,request,kind,payload.len,0,payload);
}
// Supplies the next bounded piece of a typed reply. Offsets and total are
// measured in wire bytes. An empty fatal reply uses total and offset zero.
pub fn Result<Event,Error> receive_host_reply(ref mut Engine e,usize instance,usize run,usize request,
    u8 kind,usize total,usize offset,ref u8[] chunk){
    let u32 status=unsafe{reply_host_raw(e as ptr mut void,instance,run,request,kind,chunk as ptr u8,chunk.len,total,offset)};
    let usize completed=result(e,status)?;return .ok(e.meta.event);
}
fn Result<usize,Error> host_output_index(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    let usize oi=switch(output_index(ref e.outputs,instance)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Output owner=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<host::Exchange>(ref owner.host)!=1){return .err(error(2));}
    return .ok(oi);
}
pub fn Result<host::ScalarEvent,Error> observe_scalar_host(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    switch(instance_index(ref e.instances,instance)){
        case .ok(i):{
            let host::ScalarEvent saved=vec::at<Instance>(ref e.instances,i).host_terminal;
            if(saved.phase!=0){return .ok(saved);}
            if(vec::at<Instance>(ref e.instances,i).phase==5){return .err(error(14));}
        }
        case .err(_):{return .err(error(2));}
    };
    let usize oi=host_output_index(e,instance)?;
    let ref Output owner=vec::at<Output>(ref e.outputs,oi);
    return switch(host::observe_scalar(vec::at<host::Exchange>(ref owner.host,0))){
        case .ok(v):{.ok(v)}case .err(_):{.err(error(7))}
    };
}
fn Result<ref host::Exchange,Error> request_exchange(ref Engine e,usize instance){
    let usize oi=host_output_index(e,instance)?;
    if(e.meta.poisoned){return .err(error(14));}
    let ref Output owner=vec::at<Output>(ref e.outputs,oi);
    let ref host::Exchange exchange=vec::at<host::Exchange>(ref owner.host,0);
    if(host::deadline_reached(exchange,clock::now())){return .err(error(11));}
    return .ok(exchange);
}

// The ABI calls this under the same owner admission as the step that reached
// WaitingHost. That step already sampled the deadline.
pub fn Result<ref host::Exchange,Error> preview_host_exchange(ref Engine e,usize instance){
    let usize oi=host_output_index(e,instance)?;
    let ref Output owner=vec::at<Output>(ref e.outputs,oi);
    return .ok(vec::at<host::Exchange>(ref owner.host,0));
}

pub fn Result<HostRequestInfo,Error> host_request_info(ref Engine e,usize instance){
    let ref host::Exchange exchange=request_exchange(e,instance)?;
    let host::Observation state=host::observe(exchange);
    if(state.phase!=1){return .err(error(11));}
    if(state.run!=instance){return .err(error(7));}
    let ref u8[] payload=switch(host::request_bytes(exchange)){
        case .ok(data):{data}case .err(_):{return .err(error(7));}
    };
    return .ok(HostRequestInfo{.run=state.run,.request=state.request,.import_id=state.import_id,
        .payload_bytes=payload.len,.catalog=host::binding(exchange),
        .deadline=host::deadline(exchange),.reply_limit=host::reply_limit(exchange)});
}

pub fn bool same_host_request(ref HostRequestInfo expected,ref HostRequestInfo current){
    return expected.run==current.run && expected.request==current.request &&
        expected.import_id==current.import_id && expected.payload_bytes==current.payload_bytes &&
        expected.deadline==current.deadline && expected.reply_limit==current.reply_limit &&
        host_program::same_digest(ref expected.catalog.words,ref current.catalog.words);
}

// The adapter reserves dispatch after it has copied and validated the request.
pub fn Result<usize,Error> claim_host_request(ref mut Engine e,usize instance,ref HostRequestInfo expected){
    let HostRequestInfo current=host_request_info(e,instance)?;
    if(!same_host_request(expected,ref current)){return .err(error(1));}
    let u32 status=unsafe{call_raw(e as ptr mut void,11,instance,current.request)};
    return result(e,status);
}

// The borrow is scoped to the immutable Engine view. Copy into adapter-owned
// storage before stepping, replying, cancelling or destroying the Instance.
pub fn Result<ref u8[],Error> host_request_payload(ref Engine e,usize instance){
    let ref host::Exchange exchange=request_exchange(e,instance)?;
    return switch(host::request_bytes(exchange)){
        case .ok(data):{.ok(data)}case .err(_):{.err(error(11))}
    };
}
pub fn Result<HostRequest,Error> scalar_host_request(ref Engine e,usize instance){
    let ref host::Exchange exchange=request_exchange(e,instance)?;
    let host::Observation state=host::observe(exchange);
    let ref u8[] data=switch(host::request_bytes(exchange)){
        case .ok(v):{v}case .err(_):{return .err(error(11));}
    };
    if(data.len!=14 || state.run!=instance){return .err(error(7));}
    var u8[14] payload=[0;14];var usize i=0;
    while(i<14){payload[i]=data[i];i+=1;}
    return .ok(HostRequest{.run=state.run,.request=state.request,.import_id=state.import_id,.payload=payload});
}

fn Result<u32,Error> project_output_mode(ref mut Engine e,ref projects::Project metadata,ref run_config::RunConfig run){
    let usize checked=check_run_policy(e,run)?;
    let usize ready=unsafe{compile_preflight(e,3,null)}?;
    let usize declared=projects::requirements(metadata);
    if(declared>1 || declared!=run_config::requires_count(run) ||
        !bytes::equal(projects::entry_module(metadata),run_config::module_name(run)) ||
        !bytes::equal(projects::entry_function(metadata),run_config::function_name(run))){return .err(error(5));}
    if(declared==1){
        let ref u8[] name=switch(projects::requirement(metadata,0)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        if(!bytes::equal(name,b"brownie.output.emit") || !run_config::declares(run,name)){return .err(error(5));}
    }
    return .ok(if(declared==1){3}else{2});
}

// Compile the configured entry once. The retained Program starts with no pins.
pub fn Result<usize,Error> compile_project_output(ref mut Engine e,ref projects::Project metadata,
    ref u8[] root,ref run_config::RunConfig run,usize image_limit){
    let u32 mode=project_output_mode(e,metadata,run)?;
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(projects::count(metadata)>limits.modules){return .err(error(8));}
    let usize deadline=compile_deadline(e,0)?;
    let sources::Snapshot snapshot=load_project(e,metadata,root,deadline)?;
    let input_entries::InputEntry selected=configured_project_input(metadata,snapshot,limits,deadline)?;
    return retain_input_entry(e,selected,image_limit,mode,deadline);
}

pub fn Result<usize,Error> begin_compile_project_output(ref mut Engine e,ref projects::Project metadata,
    ref u8[] root,ref run_config::RunConfig run,usize image_limit){
    let u32 mode=project_output_mode(e,metadata,run)?;
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(projects::count(metadata)>limits.modules){return .err(error(8));}
    let usize deadline=prepare_pending_project(e)?;
    let sources::Snapshot snapshot=load_project(e,metadata,root,deadline)?;
    let input_entries::InputEntry selected=configured_project_input(metadata,snapshot,limits,deadline)?;
    return begin_selected_input_compile(e,selected,image_limit,mode,deadline);
}

// Use the directory owner that supplied the explicit manifest. Validate policy
// and entry before consuming the anchor's single allowed member collection.
pub fn Result<usize,Error> compile_anchored_project_output(ref mut Engine e,ref projects::Project metadata,
    ref mut anchored::Root root,ref run_config::RunConfig run,usize image_limit){
    let AnchoredProjectCompile plan=plan_anchored_project_output(e,metadata,run)?;
    let sources::Snapshot snapshot=collect_anchored_project_output(e,metadata,root,plan)?;
    return compile_collected_project_output(e,metadata,snapshot,plan,image_limit);
}

pub struct AnchoredProjectCompile { u32 mode; policy_limits::CompileLimits limits; usize deadline; }

pub fn Result<AnchoredProjectCompile,Error> plan_anchored_project_output(ref mut Engine e,
    ref projects::Project metadata,ref run_config::RunConfig run){
    let u32 mode=project_output_mode(e,metadata,run)?;
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(projects::count(metadata)>limits.modules){return .err(error(8));}
    let usize deadline=compile_deadline(e,0)?;
    return .ok(AnchoredProjectCompile{.mode=mode,.limits=limits,.deadline=deadline});
}

pub fn Result<sources::Snapshot,Error> collect_anchored_project_output(ref Engine e,ref projects::Project metadata,
    ref mut anchored::Root root,AnchoredProjectCompile plan){
    return project_snapshot(project_loader::load_from_until(metadata,root,source_byte_limit(e),plan.deadline));
}

pub fn Result<usize,Error> compile_collected_project_output(ref mut Engine e,ref projects::Project metadata,
    sources::Snapshot snapshot,AnchoredProjectCompile plan,usize image_limit){
    let policy_limits::CompileLimits limits=plan.limits;
    let usize deadline=plan.deadline;
    let u32 mode=plan.mode;
    var usize symbol=0;
    let modules::Index index=switch(project_binding::index_limited(metadata,snapshot,false,
        limits.tokens,limits.functions,limits.types,limits.depth,limits.fuel,deadline,ref mut symbol)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    let candidate=try_project_values(e,ref index,symbol,mode,deadline)?;
    if(candidate!=0){return .ok(candidate);}
    let selected=switch(input_entries::select_i32_input_symbol(index,symbol)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    return retain_input_entry(e,selected,image_limit,mode,deadline);
}

fn Result<usize,Error> try_project_values(ref mut Engine e,ref modules::Index index,usize symbol,u32 mode,usize deadline){
    let ref sources::Snapshot snapshot=modules::snapshot(index);
    if(clock::expired(deadline)){return .err(compile_timeout());}
    let tagged_source=switch(tagged::project_feature(index,false)){
        case .ok(v):{v}case .err(d):{return .err(Error{.status=4,.diagnostic=d});}
    };
    if(!tagged_source){return .ok(0);}
    if(mode==3){return .err(error(5));}
    let bool input=input_entries::has_i32_input_symbol(index,symbol);
    if(!input){switch(entries::signature(index,symbol)){case .ok(_):{}case .err(e):{return .err(preview_binding_error(e));}};}
    let binding=switch(bind_symbol(index,symbol)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    var usize fuel=modules::compile_fuel(index);
    let usize length=sources::snapshot_bytes(snapshot);
    switch(metadata_budget::charge(ref mut fuel,length*2,0)){case .ok(_):{}case .err(e):{return .err(value_source_error(e));}};
    let buffers=switch(tagged::project_feature(index,true)){case .ok(v):{v}case .err(d):{return .err(Error{.status=4,.diagnostic=d});}};
    var source_work::State work=source_work::begin(false);
    switch(source_work::finish_metered(index,ref mut work,deadline,ref mut fuel)){
        case .ok(_):{}case .err(d):{return .err(Error{.status=4,.diagnostic=d});}
    };
    let limits=configured_compile_limits(e)?;
    let usize working=value_working(e);
    var usize peak=0;
    let unit=switch(value_source::compile_project_observed(ref work.context.result,index,symbol,input,buffers,
        deadline,limits.depth,working,ref mut peak,ref mut fuel)){
        case .ok(v):{v}case .err(reason):{
            discard record_value_peak(e,peak)?;
            let failure=value_source_error(reason);
            return .err(Error{.status=failure.status,.diagnostic=if(reason.location==0){diagnostics::map_unscoped(snapshot,failure.diagnostic.code)}else{failure.diagnostic}});
        }
    };
    discard record_value_peak(e,peak)?;
    return retain_value_candidate(e,ref unit,input,deadline,ref mut fuel,binding);
}

fn Result<input_entries::InputEntry,Error> configured_project_input(ref projects::Project metadata,
    sources::Snapshot snapshot,policy_limits::CompileLimits limits,usize deadline){
    if(clock::expired(deadline)){return .err(compile_timeout());}
    var usize symbol=0;
    let modules::Index index=switch(project_binding::index_limited(metadata,snapshot,false,
        limits.tokens,limits.functions,limits.types,limits.depth,limits.fuel,deadline,ref mut symbol)){
        case .ok(v):{v}case .err(e):{return .err(host_binding_error(e));}
    };
    return switch(input_entries::select_i32_input_symbol(index,symbol)){
        case .ok(v):{.ok(v)}case .err(e):{.err(host_binding_error(e))}
    };
}

pub fn Result<usize,Error> begin_compile_anchored_project_output(ref mut Engine e,ref projects::Project metadata,
    ref mut anchored::Root root,ref run_config::RunConfig run,usize image_limit){
    let u32 mode=project_output_mode(e,metadata,run)?;
    if(compile_attached(e)){return .err(error(3));}
    let policy_limits::CompileLimits limits=configured_compile_limits(e)?;
    if(projects::count(metadata)>limits.modules){return .err(error(8));}
    let usize deadline=prepare_pending_project(e)?;
    let sources::Snapshot snapshot=project_snapshot(project_loader::load_from_until(metadata,root,source_byte_limit(e),deadline))?;
    let input_entries::InputEntry selected=configured_project_input(metadata,snapshot,limits,deadline)?;
    return begin_selected_input_compile(e,selected,image_limit,mode,deadline);
}

// File acquisition has no callbacks. Preview lowering admission against the
// current ledger before opening members or allocating the owning Index.
fn Result<usize,Error> prepare_pending_project(ref Engine e){
    let usize deadline=compile_deadline(e,0)?;
    let usize index=unsafe{compile_fact_raw(null,1,3)};
    let usize candidate=unsafe{compile_candidate_width_raw()};
    if(index==0 || candidate==0){return .err(error(7));}
    if(candidate>18446744073709551615-index){return .err(error(8));}
    var memory::Budget preview=e.meta.programs;
    if(!memory::prepare_compile(ref mut preview,index+candidate).is_ok){return .err(error(8));}
    return .ok(deadline);
}

pub fn Result<usize,Error> compile_granted_output(ref mut Engine e,modules::Index index,
    ref run_config::RunConfig run,usize image_limit){
    let usize checked=check_run_policy(e,run)?;
    discard unsafe{compile_preflight(e,3,null)}?;
    let usize deadline=compile_deadline(e,0)?;
    let input_entries::InputEntry selected=switch(input_entries::select_i32_input(
        index,run_config::module_name(run),run_config::function_name(run))){
        case .ok(v):{v}
        case .err(e):{return .err(Error{.status=4,.diagnostic=diagnostics::Error{
            .code=errors::make(3,e.at.start),.at=e.at}});}
    };
    return retain_input_entry(e,selected,image_limit,1,deadline);
}

// Program and Instance IDs are scoped to this Engine. Each run rechecks
// policy and entry before binding a fresh input snapshot and continuation.
pub fn Result<usize,Error> prepare_granted_instance(ref mut Engine e,usize program,
    ref run_config::RunConfig run,input_bytes::Snapshot input){
    let policy_limits::RunLimits limits=check_run_input(e,run,ref input)?;
    let bool emits=program_authority(e,program,run)?;
    let usize max_output=if(emits){limits.output_bytes}else{0};
    let pending_cursors::Limits selected=select_run_vm_limits(limits);
    let usize pending=required_pending_bytes_with_limits(e,program,max_output,selected)?;
    if(pending>limits.memory_bytes-input_bytes::capacity(ref input)){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    let usize instance=bind_input_output(e,program,input,limits.fuel,max_output,if(emits){3}else{2},deadline)?;
    return prepare_created_instance(e,instance,selected);
}

fn pending_cursors::Limits select_run_vm_limits(policy_limits::RunLimits limits){
    return pending_cursors::limits(limits.call_frames,limits.owner_entries,limits.descriptor_entries,limits.object_bytes);
}
fn Result<usize,Error> prepare_created_instance(ref mut Engine e,usize instance,pending_cursors::Limits selected){
    return switch(prepare_instance_limits(e,instance,selected)){
        case .ok(_):{.ok(instance)}
        case .err(failure):{let usize disposed=destroy_instance(e,instance)?;.err(failure)}
    };
}

// The scalar embedding adapter has already authenticated the public handle.
// Check the request against this Engine's policy before pinning the Program.
fn Result<run_config::RunConfig,Error> parse_scalar_run(ref Engine e,ref u8[] configuration){
    if(!e.meta.configured){return .err(error(5));}
    let run_config::RunConfig run=switch(run_config::parse(configuration,vec::at<policy::Policy>(ref e.policy,0))){
        case .ok(v):{v}
        case .err(problem):{
            let u32 status=switch(problem.kind){
            case .Allocation:{6}case .Limit:{8}
            case .Json:{5}case .Unknown:{5}case .Duplicate:{5}case .Missing:{5}
            case .Value:{5}case .Relation:{5}case .Authority:{5}case .Bounds:{5}
            };
            return .err(error(status));
        }
    };
    return .ok(run);
}

pub fn Result<ScalarPreparation,Error> prepare_host_preview(ref mut Engine e,usize program,ref u8[] input,ref u8[] configuration){
    let PreviewHostEntry entry=preview_host_entry(e,program)?;
    if(!entry.input && input.len!=0){return .err(error(1));}
    let run_config::RunConfig run=parse_scalar_run(e,configuration)?;
    let policy_limits::RunLimits limits=run_config::run_limits(ref run);
    let usize id=prepare_host(e,program,ref run,input,0)?;
    return preview_host_prepared(e,id,limits);
}
pub fn Result<ScalarPreparation,Error> prepare_eval_i32(ref mut Engine e,usize program,ref u8[] input,ref u8[] configuration){
    return prepare_eval_scalar(e,program,input,configuration,2);
}
pub fn Result<ScalarPreparation,Error> prepare_eval_i64(ref mut Engine e,usize program,ref u8[] input,ref u8[] configuration){
    return prepare_eval_scalar(e,program,input,configuration,3);
}
fn Result<ScalarPreparation,Error> prepare_eval_scalar(ref mut Engine e,usize program,ref u8[] input,ref u8[] configuration,usize selection){
    let run_config::RunConfig run=parse_scalar_run(e,configuration)?;
    return apply_scalar_run(e,program,input,ref run,selection);
}

// The native owner keeps this resource private to the live Program handle.
// Admission below is repeated for each Instance, including live Engine quotas.
pub fn Result<run_config::RunConfig,Error> bind_scalar_run(ref Engine e,usize id,ref u8[] configuration){
    if(e.meta.poisoned){return .err(error(14));}
    if(e.meta.closed){return .err(error(2));}
    let usize index=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Program program=vec::at<Program>(ref e.programs,index);
    if(!value_programs::scalar_entry(ref program.values)){return .err(error(1));}
    let run_config::RunConfig run=parse_scalar_run(e,configuration)?;
    let ref EntryBinding binding=ref program.entry;
    if(run_config::requires_count(ref run)!=0 || run_config::grants_count(ref run)!=0 ||
        !bytes::equal(ref binding.scope[..binding.scope_len],run_config::module_name(ref run)) ||
        !bytes::equal(ref binding.function[..binding.function_len],run_config::function_name(ref run))){
        return .err(error(5));
    }
    let policy_limits::RunLimits limits=run_config::run_limits(ref run);
    if(limits.call_frames<32 || limits.fuel>e.meta.limits.fuel || program.execution_scratch>=limits.memory_bytes){
        return .err(error(8));
    }
    return .ok(run);
}

pub fn Result<ScalarPreparation,Error> apply_scalar_run(ref mut Engine e,usize program,ref u8[] input,
    ref run_config::RunConfig run,usize selection){
    if(selection!=2 && selection!=3){return .err(error(1));}
    let policy_limits::RunLimits limits=run_config::run_limits(run);
    let u32 status=unsafe{prepare_policy_value_raw(e as ptr mut void,program,run as ptr void,input as ptr u8,input.len,selection)};
    let usize id=result(e,status)?;
    return prepared_value(e,id,limits);
}
pub struct ScalarEvaluation { Event event; usize fuel; usize peak; usize start; }
// Modes 4 and 5 request synchronous i32 and i64 execution. A zero result
// denotes a complete leaf event. Other shapes retain normal VM ownership.
pub fn Result<ScalarEvaluation,Error> evaluate_scalar_run(ref mut Engine e,usize program,ref u8[] input,
    ref run_config::RunConfig run,usize selection){
    if(selection!=2 && selection!=3){return .err(error(1));}
    let policy_limits::RunLimits limits=run_config::run_limits(run);
    let usize start=clock::now();
    let u32 status=unsafe{prepare_policy_value_raw(e as ptr mut void,program,run as ptr void,input as ptr u8,input.len,selection+2)};
    let usize id=result(e,status)?;
    var Event event=e.meta.event;
    if(id!=0){
        while(event.kind==4 || event.kind==0){
            let Result<Event,Error> stepped=step_instance(e,id,4096);
            event=switch(stepped){
                case .ok(v):{v}
                case .err(failure):{
                    discard destroy_instance(e,id)?;
                    return .err(failure);
                }
            };
        }
        discard destroy_instance(e,id)?;
    }
    return .ok(ScalarEvaluation{.event=event,.fuel=limits.fuel,.peak=limits.memory_bytes,.start=start});
}

fn Result<ScalarPreparation,Error> preview_host_prepared(ref Engine e,usize id,policy_limits::RunLimits limits){
    let usize ii=switch(instance_index(ref e.instances,id)){
        case .ok(v):{v}case .err(_):{assert(false);0}
    };
    let usize oi=switch(output_index(ref e.outputs,id)){
        case .ok(v):{v}case .err(_):{assert(false);0}
    };
    let ref Output owner=vec::at<Output>(ref e.outputs,oi);
    let ref host::Exchange exchange=vec::at<host::Exchange>(ref owner.host,0);
    return .ok(ScalarPreparation{.instance=id,.fuel=limits.fuel,
        .peak=vec::at<Instance>(ref e.instances,ii).output_bytes,
        .start=host::deadline(exchange)-limits.deadline_ms*10000});
}

pub fn Result<ScalarPreparation,Error> prepare_scalar_preview(ref mut Engine e,usize program,ref u8[] input,
    ref u8[] configuration,ref u8[] module_name,ref u8[] function_name){
    let PreviewEntry profile=preview_entry(e,program)?;
    if(!profile.accepts_input && input.len!=0){return .err(error(1));}
    let run_config::RunConfig run=parse_scalar_run(e,configuration)?;
    if(!bytes::equal(run_config::module_name(ref run),module_name) ||
        !bytes::equal(run_config::function_name(ref run),function_name)){return .err(error(5));}
    return prepare_scalar_policy(e,program,input,profile,ref run,run_config::run_limits(ref run).fuel);
}

pub fn Result<usize,Error> prepare_project_snapshot_instance(ref mut Engine e,usize program,
    ref run_config::RunConfig run,usize budget,bool has_input,ref u8[] input){
    discard check_run_policy(e,run)?;
    let PreviewEntry profile=preview_entry(e,program)?;
    if(profile.accepts_input!=has_input){return .err(error(5));}
    let ScalarPreparation prepared=prepare_scalar_policy(e,program,input,profile,run,budget)?;
    return .ok(prepared.instance);
}

fn Result<ScalarPreparation,Error> prepare_scalar_policy(ref mut Engine e,usize program,ref u8[] input,
    PreviewEntry profile,ref run_config::RunConfig run,usize budget){
    let usize capabilities=if(profile.emits){1}else{0};
    if(run_config::requires_count(run)!=capabilities || run_config::grants_count(run)!=capabilities ||
        (profile.emits && (!run_config::declares(run,b"brownie.output.emit") ||
        !run_config::grants(run,b"brownie.output.emit")))){return .err(error(5));}
    let policy_limits::RunLimits limits=run_config::run_limits(run);
    if(profile.tagged){
        if(budget!=limits.fuel){return .err(error(8));}
        let usize id=prepare_policy_value_instance(e,program,run,profile.accepts_input,input)?;
        return prepared_value(e,id,limits);
    }
    let usize output_limit=if(profile.emits){limits.output_bytes}else{0};
    let u32 authority=if(profile.emits){3}else{2};
    let pending_cursors::Limits selected=select_run_vm_limits(limits);
    let usize pending=required_pending_bytes_with_limits(e,program,output_limit,selected)?;
    if(budget>limits.fuel || budget>e.meta.limits.fuel || input.len>limits.input_bytes ||
        pending>limits.memory_bytes || input.len>limits.memory_bytes-pending){return .err(error(8));}
    let usize deadline=deadline_after(limits.deadline_ms)?;
    var usize peak=pending;
    let usize id=if(profile.accepts_input){
        var usize unused=0;
        let input_bytes::Snapshot snapshot=switch(input_bytes::snapshot(input,limits.input_bytes,0,ref mut unused)){
            case .ok(v):{v}
            case .err(reason):{return .err(error(switch(reason){
                case .Allocation:{6}case .Limit:{8}case .Fuel:{8}case .Bounds:{1}
            }));}
        };
        let usize capacity=input_bytes::capacity(ref snapshot);
        if(capacity>limits.memory_bytes-pending){return .err(error(8));}
        peak+=capacity;
        bind_input_output(e,program,snapshot,budget,output_limit,authority,deadline)?
    }else{
        var vec::Vec<input_bytes::Snapshot> incoming=vec::empty<input_bytes::Snapshot>();
        let u32 status=unsafe{instance_output_raw(e as ptr mut void,program,ref mut incoming as ptr mut void,
            budget,output_limit,authority,deadline)};
        result(e,status)?
    };
    let usize prepared=prepare_created_instance(e,id,selected)?;
    return .ok(ScalarPreparation{.instance=prepared,.fuel=budget,.peak=peak,
        .start=deadline-limits.deadline_ms*10000});
}

fn Result<ScalarPreparation,Error> prepared_value(ref Engine e,usize id,policy_limits::RunLimits limits){
    let usize i=switch(instance_index(ref e.instances,id)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    let ref Instance item=vec::at<Instance>(ref e.instances,i);
    return .ok(ScalarPreparation{.instance=id,.fuel=limits.fuel,.peak=item.output_bytes,.start=item.deadline-limits.deadline_ms*10000});
}
// Callers pass policy durations or a u32 console duration. The clock uses 100 ns ticks.
fn Result<usize,Error> deadline_after(usize milliseconds){
    let usize duration=milliseconds*10000;
    let usize start=clock::now();
    if(start>18446744073709551615-duration){return .err(error(8));}
    return .ok(start+duration);
}
fn Result<usize,Error> compile_deadline(ref Engine e,usize existing){
    if(existing!=0){return .ok(existing);}
    if(!e.meta.configured){return .ok(0);}
    let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(ref e.policy,0));
    return deadline_after(limits.deadline_ms);
}
fn Error compile_timeout(){
    return Error{.status=4,.diagnostic=diagnostics::absent(errors::absent(errors::deadline_kind(),0))};
}
fn u32 compile_timed_out(ref mut Meta m){m.error=compile_timeout();return 4;}
fn u32 compile_fuel_exhausted(ref mut Meta m){return compile_error(m,diagnostics::absent(errors::absent(4,0)));}

fn Result<policy_limits::RunLimits,Error> check_run_input(ref Engine e,ref run_config::RunConfig run,
    ref input_bytes::Snapshot input){
    let usize checked=check_run_policy(e,run)?;
    let policy_limits::RunLimits limits=run_config::run_limits(run);
    if(limits.fuel>e.meta.limits.fuel || input_bytes::view(input).len>limits.input_bytes ||
        input_bytes::capacity(input)>limits.memory_bytes){return .err(error(8));}
    return .ok(limits);
}

fn Result<bool,Error> program_authority(ref Engine e,usize id,ref run_config::RunConfig run){
    let usize index=switch(program_index(ref e.programs,id,true)){
        case .ok(v):{v}case .err(status):{return .err(error(status));}
    };
    let ref EntryBinding entry=ref vec::at<Program>(ref e.programs,index).entry;
    if(entry.scope_len==0){return .err(error(1));}
    let ref u8[] scope=ref entry.scope;
    let ref u8[] function=ref entry.function;
    if(!bytes::equal(scope[..entry.scope_len],run_config::module_name(run)) ||
        !bytes::equal(function[..entry.function_len],run_config::function_name(run))){
        return .err(error(5));
    }
    let ref u8[] name=b"brownie.output.emit";
    if((entry.emits || entry.requires_output) && (!run_config::declares(run,name) || !run_config::grants(run,name))){
        return .err(error(5));
    }
    return .ok(entry.emits);
}

pub fn Result<usize,Error> prepare_granted_output(ref mut Engine e,modules::Index index,
    ref run_config::RunConfig run,input_bytes::Snapshot input,usize image_limit){
    let policy_limits::RunLimits checked=check_run_input(e,run,ref input)?;
    let usize program=compile_granted_output(e,index,run,image_limit)?;
    return switch(prepare_granted_instance(e,program,run,input)){
        case .ok(instance):{let usize released=release_program(e,program)?;.ok(instance)}
        case .err(failure):{let usize released=release_program(e,program)?;.err(failure)}
    };
}

pub fn Result<Output,Error> take_output(ref mut Engine e,usize instance){
    let u32 preflight=unsafe{output_preflight_raw(e as ptr mut void,instance)};
    if(preflight!=0){return .err(error(preflight));}
    var vec::Vec<Output> outgoing=vec::empty<Output>();
    if(!vec::reserve<Output>(ref mut outgoing,1).is_ok){return .err(error(6));}
    let u32 s=unsafe{take_output_raw(e as ptr mut void,instance,ref mut outgoing as ptr mut void)};
    if(s!=0){return .err(error(s));}return .ok(pop_output(ref mut outgoing));
}
pub fn output_programs::Completion output_completion(ref Output o){
    return output_programs::observe(ref o.run);
}
pub fn bool output_available(ref Output o){return output_programs::has_output(ref o.run);}
pub fn ref u8[] output_view(ref Output o){
    let ref u8[] data=output_programs::view(ref o.run);
    // Tie both the empty and owned cases to this exact retained resource.
    return unsafe {byte_slice::from_raw_parts(o,data as ptr u8,data.len)};
}

// Embedding borrows only a sealed successful result. The buffer backing
// remains owned and charged by the Instance while the C view is live.
pub fn Result<ref u8[],Error> preview_output(ref Engine e,usize instance){
    let u32 access=unsafe{control_access_raw(e as ptr void)};
    if(access!=0){return .err(error(access));}
    let usize ii=switch(instance_index(ref e.instances,instance)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Instance item=vec::at<Instance>(ref e.instances,ii);
    if(item.phase!=2 || item.event.kind!=1){return .err(error(11));}
    if(item.host_terminal.phase==3 && !item.output_allowed){return .ok(b"");}
    if(!item.output_owned){
        let usize pi=switch(program_index(ref e.programs,item.program,false)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
        if(value_programs::present(ref vec::at<Program>(ref e.programs,pi).values)){return .ok(b"");}
    }
    let usize oi=switch(output_index(ref e.outputs,instance)){
        case .ok(v):{v}case .err(_):{return .err(error(7));}
    };
    let ref Output output=vec::at<Output>(ref e.outputs,oi);
    if(!item.output_owned || output_programs::heap_bytes(ref output.run)!=item.output_bytes){return .err(error(7));}
    let ref u8[] data=output_view(output);
    return .ok(unsafe{byte_slice::from_raw_parts(e,data as ptr u8,data.len)});
}
// The accepted owning input association: its bytes move once, stay immutable,
// and are reclaimed with the Instance even after cancellation or Program release.
pub fn Result<usize,Error> create_input_instance(ref mut Engine e,usize program,input_bytes::Snapshot input,usize budget){
    let u32 preflight=unsafe{input_preflight_raw(e as ptr mut void,program,budget,ref input as ptr void,0,0,0)};
    if(preflight!=0){return .err(error(preflight));}
    var vec::Vec<input_bytes::Snapshot> incoming=vec::empty<input_bytes::Snapshot>();
    if(!vec::reserve<input_bytes::Snapshot>(ref mut incoming,1).is_ok){return .err(error(6));}
    if(!vec::push<input_bytes::Snapshot>(ref mut incoming,input).is_ok){return .err(error(6));}
    let u32 s=unsafe{instance_input_raw(e as ptr mut void,program,ref mut incoming as ptr mut void,budget)};return result(e,s);
}
pub fn Result<usize,Error> release_program(ref mut Engine e,usize program){let u32 s=unsafe{call_raw(e as ptr mut void,2,program,0)};return result(e,s);}
pub fn Result<usize,Error> destroy_instance(ref mut Engine e,usize instance){let u32 s=unsafe{call_raw(e as ptr mut void,3,instance,0)};return result(e,s);}
pub fn Result<usize,Error> destroy(ref mut Engine e){let u32 s=unsafe{call_raw(e as ptr mut void,4,0,0)};return result(e,s);}
pub fn Result<Event,Error> execute_once(ref mut Engine e,usize instance){
    let u32 s=unsafe{call_raw(e as ptr mut void,5,instance,0)};
    if(s!=0){return .err(error(s));}return .ok(e.meta.event);
}
// Preparation owns the continuation but executes no guest opcode. Step is a
// separate operation; a prepared Instance cannot enter the synchronous path.
pub fn Result<Event,Error> prepare_instance(ref mut Engine e,usize instance){
    return prepare_instance_limits(e,instance,pending_cursors::default_limits());
}
fn Result<Event,Error> prepare_instance_limits(ref mut Engine e,usize instance,pending_cursors::Limits selected){
    let usize argument=pending_cursors::encode_limits(selected);
    let u32 s=unsafe{call_raw(e as ptr mut void,9,instance,argument)};
    let usize completed=result(e,s)?;return .ok(e.meta.event);
}
// Unconfigured typed Programs use an explicit private heap ceiling.
pub fn Result<Event,Error> prepare_value_instance(ref mut Engine e,usize instance,usize bytes){
    return prepare_value_instance_until(e,instance,bytes,0);
}
// Zero disables the deadline. Nonzero values use the OS monotonic tick domain.
pub fn Result<Event,Error> prepare_value_instance_until(ref mut Engine e,usize instance,usize bytes,usize deadline){
    let u32 s=unsafe{call_until_raw(e as ptr mut void,14,instance,bytes,deadline)};
    discard result(e,s)?;
    return .ok(e.meta.event);
}
// Copy the input once into the invocation before returning to the host.
pub fn Result<Event,Error> prepare_value_input(ref mut Engine e,usize instance,usize bytes,usize deadline,ref u8[] data){
    let u32 s=unsafe{prepare_value_input_raw(e as ptr mut void,instance,bytes,deadline,data as ptr u8,data.len)};
    discard result(e,s)?;
    return .ok(e.meta.event);
}

// Validate and prepare in one owning Engine operation. Input is copied before
// the Instance or its Program pin becomes visible.
pub fn Result<usize,Error> prepare_policy_value_instance(ref mut Engine e,usize program,
    ref run_config::RunConfig run,bool has_input,ref u8[] input){
    let u32 status=unsafe{prepare_policy_value_raw(e as ptr mut void,program,run as ptr void,
        input as ptr u8,input.len,if(has_input){1}else{0})};
    return result(e,status);
}
pub fn Result<Event,Error> step_instance(ref mut Engine e,usize instance,usize quantum){
    let u32 s=unsafe{call_raw(e as ptr mut void,10,instance,quantum)};
    let usize completed=result(e,s)?;return .ok(e.meta.event);
}
pub fn usize output_transport_bytes(){return 8*unsafe{output_fact_raw(null,0)};}
pub fn Result<output_copy::State,Error> output_copy_progress(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.output);
}
pub fn Result<array_fill::State,Error> array_fill_progress(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.array);
}
// The same compact recipe bank now carries fill and copy work; no extra bank
// or payload snapshot is allocated. The normalized opcode distinguishes them.
pub fn Result<array_fill::State,Error> array_copy_progress(ref Engine e,usize instance){return array_fill_progress(e,instance);}
// Private observation of the owning VM CALL recipe, with the same guard/phase
// and Program pin as other saved work. It grants no authority to mutate the VM.
pub fn Result<call_work::State,Error> call_copy_progress(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.call);
}
pub fn Result<metadata_budget::State,Error> authority_metadata_progress(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.metadata);
}
pub fn Result<usize,Error> lifecycle_phase(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).lifecycle.phase);
}
pub fn Result<usize,Error> call_metadata_phase(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.call_metadata_phase as usize);
}
pub fn Result<usize,Error> return_metadata_phase(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.return_metadata.phase as usize);
}
pub fn Result<return_work::State,Error> return_work_progress(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){case .ok(v):{v}case .err(s):{return .err(error(s));}};
    if(vec::at<Instance>(ref e.instances,ii).phase!=3){return .err(error(11));}
    let usize oi=switch(output_index(ref e.outputs,instance)){case .ok(v):{v}case .err(_):{return .err(error(7));}};
    let ref Output saved=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref saved.pending)!=1){return .err(error(7));}
    return .ok(machines::observe(vec::at<machines::Machine>(ref saved.pending,0)).cursor.returned);
}
// Synchronous exact borrow: no Snapshot pointer is retained in an Instance or
// Program. Admission precedes inspection; completion precedes ending the borrow.
pub fn Result<Event,Error> execute_input_once(ref mut Engine e,usize instance,ref input_bytes::Snapshot input){
    let u32 s=unsafe{execute_input_raw(e as ptr mut void,instance,input as ptr void)};
    if(s!=0){return .err(error(s));}return .ok(e.meta.event);
}
pub fn Result<Event,Error> observe(ref mut Engine e,usize instance){
    let u32 s=unsafe{call_raw(e as ptr mut void,6,instance,0)};
    if(s!=0){return .err(error(s));}return .ok(e.meta.event);
}
// A detached observation of the current lifecycle. For Stopping, the event
// describes the latched outcome, while the Instance still owns its scratch.
pub fn Result<InstanceStatus,Error> instance_status(ref Engine e,usize instance){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}
    if(e.meta.closed){return .err(error(2));}
    let usize ii=switch(instance_index(ref e.instances,instance)){
        case .ok(v):{v}case .err(s):{return .err(error(s));}
    };
    let ref Instance current=vec::at<Instance>(ref e.instances,ii);
    if(current.phase==3){return pending_instance_status(e,current);}
    if(current.phase==7){return .ok(InstanceStatus{.state=.Stopping,.event=current.event});}
    let InstanceState state=if(current.phase==0){.Ready}else if(current.phase==2 || current.phase==5){.Terminal}
        else if(current.phase==4 && current.event.kind==4){.WaitingHost}else{.Running};
    return .ok(InstanceStatus{.state=state,.event=current.event});
}
fn Result<InstanceStatus,Error> pending_instance_status(ref Engine e,ref Instance current){
    let usize oi=switch(output_index(ref e.outputs,current.id)){
        case .ok(v):{v}case .err(_):{return .err(error(7));}
    };
    let ref Output output=vec::at<Output>(ref e.outputs,oi);
    if(vec::len<machines::Machine>(ref output.pending)!=1){return .err(error(7));}
    return switch(machines::stopping(vec::at<machines::Machine>(ref output.pending,0))){
        case .some(stop):{
            let Event event=stopping_event(ref e.programs,current,stop)?;
            .ok(InstanceStatus{.state=.Stopping,.event=event})
        }
        case .none:{.ok(InstanceStatus{.state=.Running,.event=current.event})}
    };
}
fn Result<Event,Error> stopping_event(ref vec::Vec<Program> programs,ref Instance current,machines::Stop stop){
    var diagnostics::Error diagnostic=absent();
    if(!stop.cancelled){
        let usize pi=switch(program_index(programs,current.program,false)){
            case .ok(v):{v}case .err(_):{return .err(error(7));}
        };
        let ref Program program=vec::at<Program>(programs,pi);
        if(program.pins==0 || vec::len<output_programs::Program>(ref program.output)!=1){return .err(error(7));}
        diagnostic=output_programs::runtime_diagnostic(vec::at<output_programs::Program>(ref program.output,0),stop.failure);
    }
    return .ok(Event{.kind=if(stop.cancelled){3}else{2},.value=0,
        .diagnostic=diagnostic,.remaining=stop.remaining,.fuel_known=true});
}

// Quarantine nonterminal children. Destroy reclaims their owned storage
// directly, without resuming guest work or trusting the failed cleanup plan.
fn void poison_children(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref vec::Vec<Output> outputs){
    m.poisoned=true;
    var usize i=0;
    while(i<vec::len<Instance>(instances)){
        let ref mut Instance child=vec::at_mut<Instance>(instances,i);
        if(child.phase!=2 && child.phase!=5){
            let Event terminal=poison_event(programs,child,outputs);
            child.event=terminal;
            child.phase=5;
        }
        i+=1;
    }
}
fn Event poison_event(ref vec::Vec<Program> programs,ref Instance child,ref vec::Vec<Output> outputs){
    if(child.phase==7 && child.event.kind!=4){return child.event;}
    if(child.phase==3){
        switch(output_index(outputs,child.id)){
            case .ok(i):{
                let ref Output output=vec::at<Output>(outputs,i);
                if(vec::len<machines::Machine>(ref output.pending)==1){
                    switch(machines::stopping(vec::at<machines::Machine>(ref output.pending,0))){
                        case .some(stop):{
                            switch(stopping_event(programs,child,stop)){
                                case .ok(event):{return event;}
                                case .err(_):{}
                            };
                        }
                        case .none:{}
                    };
                }
            }
            case .err(_):{}
        };
    }
    return Event{.kind=2,.value=0,.diagnostic=diagnostics::absent(errors::absent(errors::engine_poisoned_kind(),0)),
        .remaining=child.event.remaining,.fuel_known=child.event.fuel_known};
}
pub fn Result<Event,Error> cancel_ready(ref mut Engine e,usize instance){
    let u32 s=unsafe{call_raw(e as ptr mut void,7,instance,0)};
    if(s!=0){return .err(error(s));}return .ok(e.meta.event);
}
pub fn Result<Snapshot,Error> inspect(ref mut Engine e){
    let u32 s=unsafe{call_raw(e as ptr mut void,8,0,0)};
    if(s!=0){return .err(error(s));}return .ok(e.meta.snapshot);
}
fn u32 failed(ref mut Meta m,u32 status){m.error=error(status);return status;}
fn u32 success(ref mut Meta m,usize value){m.error=error(0);m.result=value;return 0;}
// These typed helpers are private generated transport, not raw ABI declarations.
// The C projector supplies live field addresses; all lifecycle decisions stay here.
fn u32 bind_inner(ref mut Meta m,usize thread,usize lifetime){
    if(thread==0 || lifetime==0 || m.thread!=0 || m.lifetime!=0){return 7;}
    m.thread=thread;m.lifetime=lifetime;return 0;
}
fn u32 begin_inner(ref mut Meta m,usize thread,usize lifetime,bool admit){
    if(m.thread!=thread || m.lifetime!=lifetime || thread==0 || lifetime==0){return 10;}
    if(m.active!=0){return 3;}
    if(!admit){return 0;}
    if(m.closed){return failed(m,2);}
    if(m.poisoned){return failed(m,14);}if(m.admission==0){return failed(m,8);}
    m.active=m.admission;m.admission=if(m.admission==18446744073709551615){0}else{m.admission+1};return 0;
}
// Both ticket completion and exhausted-epoch maintenance can latch poison.
fn void settle_poisoned_compile(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<input_entries::InputEntry> input,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    if(!m.poisoned || m.programs.compile_source==0){return;}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(job.input){discard stop_compile_input(m,job,input,candidate,staging,error(14));}
    else{discard stop_compile(m,job,selected,candidate,staging,error(14));}
}
fn u32 end_inner(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<input_entries::InputEntry> input,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,
    usize thread,usize lifetime,usize epoch){
    if(m.thread!=thread || m.lifetime!=lifetime || thread==0 || lifetime==0){return 10;}
    if(epoch==0 || m.active!=epoch){return 7;}
    settle_poisoned_compile(m,jobs,selected,input,candidate,staging);
    m.active=0;return 0;
}
fn usize program_variants(ref Program program){
    return vec::len<host_program::Program>(ref program.host)+vec::len<programs::Program>(ref program.code)+
        vec::len<input_programs::Program>(ref program.input)+vec::len<output_programs::Program>(ref program.output)+
        if(value_programs::present(ref program.values)){1}else{0};
}
fn Result<usize,u32> program_index(ref vec::Vec<Program> v,usize id,bool live){
    var usize i=0;while(i<vec::len<Program>(v)){let ref Program p=vec::at<Program>(v,i);
        if(p.id==id && (!live || !p.released)){return .ok(i);}i+=1;
    }return .err(2);
}
fn Result<usize,u32> instance_index(ref vec::Vec<Instance> v,usize id){
    var usize i=0;while(i<vec::len<Instance>(v)){if(vec::at<Instance>(v,i).id==id){return .ok(i);}i+=1;}return .err(2);
}
fn void advance(ref mut Meta m){m.next=if(m.next==18446744073709551615){0}else{m.next+1};}
// Facts describe actual typed SDK backing; every quota decision stays Fairy.
fn usize instance_identity(ref Instance instance){return instance.id;}
fn usize program_identity(ref Program program){return program.id;}
fn usize entry_heap(ref entries::Entry entry){return unsafe{compile_fact_raw(entry as ptr void,0,1)};}
fn usize input_entry_heap(ref input_entries::InputEntry entry){
    return unsafe{compile_fact_raw(entry as ptr void,1,1)}+sources::wide_capacity(modules::snapshot(input_entries::index(entry)));
}
fn Result<usize,Error> compile_requirement(usize index,usize width){
    let usize maximum=18446744073709551615;
    if(index==0 || width==0){return .err(error(7));}
    if(width>maximum/8 || index>maximum-8*width){return .err(error(8));}
    let usize overhead=index+8*width;
    if(overhead>maximum-bounded::working_bound()){return .err(error(8));}
    return .ok(overhead+bounded::working_bound());
}
pub fn Result<usize,Error> required_compile_bytes(ref entries::Entry entry){
    return compile_requirement(entry_heap(entry),unsafe{compile_fact_raw(entry as ptr void,0,0)});
}
pub fn Result<usize,Error> required_input_compile_bytes(ref input_entries::InputEntry entry){
    return compile_requirement(input_entry_heap(entry),unsafe{compile_fact_raw(entry as ptr void,1,0)});
}
// Owner-only synchronous code makes no callbacks between this preflight and
// ordinary admission. SDK reserve cannot reenter; the actual operation rechecks.
// No epoch is spent on preflight or on a rejected/failed incoming allocation.
fn Result<usize,Error> compile_preflight(ref mut Engine e,u32 mode,ptr void selected){
    let u32 status=unsafe{compile_preflight_raw(e as ptr mut void,mode,selected)};
    return if(status==0){.ok(0)}else{.err(error(status))};
}
fn u32 compile_preflight_inner(ref mut Meta m,ref vec::Vec<Program> programs,u32 mode,usize index,usize width){
    if(m.closed){return 2;}if(m.poisoned){return 14;}
    if(m.programs.compile_source!=0){return 3;}
    if(m.admission==0 || m.next==0 || vec::len<Program>(programs)>=m.limits.programs){return 8;}
    if(mode>3){return 1;}
    let retention::Plan possible=switch(retention_plan(m,if(mode==0){0}else{if(mode==1){1}else{2}})){
        case .ok(v):{v}case .err(status):{return status;}
    };
    // First guarded call validates Engine state before native source observation.
    if(index==0 && width==0){return 0;}
    let usize requirement=switch(compile_requirement(index,width)){case .ok(v):{v}case .err(e):{return e.status;}};
    return switch(memory::prepare_compile(ref mut m.programs,requirement-bounded::working_bound())){
        case .ok(_):{0}case .err(_):{8}
    };
}
fn bool payload_ledger_intact(ref Meta m){
    return m.heap.current==m.programs.external && !m.programs.closed &&
        m.programs.control<=m.programs.engine &&
        m.programs.retained<=m.programs.engine-m.programs.control &&
        m.programs.external<=m.programs.engine-m.programs.control-m.programs.retained &&
        m.programs.compile_source<=m.programs.engine-m.programs.control-m.programs.retained-m.programs.external &&
        live::prepare(ref m.heap,0,0,0).is_ok;
}
fn bool instance_payload_intact(ref Meta m,ref Instance instance){
    if(!payload_ledger_intact(m)){return false;}
    let usize limit=if(m.heap.current<m.heap.instance_limit){m.heap.current}else{m.heap.instance_limit};
    return instance.input_bytes<=limit && instance.output_bytes<=limit-instance.input_bytes;
}
fn Result<live::Plan,u32> prepare_payload(ref mut Meta m,usize old,usize next,usize transient){
    let live::Plan plan=switch(live::prepare(ref m.heap,old,next,transient)){
        case .ok(v):{v}case .err(_):{return .err(8);}
    };
    switch(memory::prepare_external(ref mut m.programs,plan.aggregate_peak)){
        case .ok(_):{}case .err(_):{return .err(8);}
    };
    assert(live::record(ref mut m.heap,ref plan).is_ok);return .ok(plan);
}
fn void commit_payload(ref mut Meta m,ref live::Plan plan){
    assert(live::commit(ref mut m.heap,plan).is_ok);
    let usize retained=live::observe(ref m.heap).current;
    assert(memory::commit_external(ref mut m.programs,retained).is_ok);
}
fn void release_payload(ref mut Meta m,usize bytes){
    assert(live::release(ref mut m.heap,bytes).is_ok);
    let usize retained=live::observe(ref m.heap).current;
    assert(memory::commit_external(ref mut m.programs,retained).is_ok);
}
fn bool input_admission_intact(ref Meta m,ref vec::Vec<Instance> v,ref vec::Vec<BoundInput> inputs,bool bound){
    if(vec::len<Instance>(v)>=vec::capacity<Instance>(v) || !payload_ledger_intact(m)){return false;}
    return !bound || (vec::len<BoundInput>(inputs)<vec::capacity<BoundInput>(inputs) &&
        vec::len<BoundInput>(inputs)<=vec::len<Instance>(v));
}
fn u32 input_preflight_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    usize code,usize budget,ref input_bytes::Snapshot input,u32 output,usize limit,u32 allowed,usize width,
    ref vec::Vec<BoundInput> inputs,ref vec::Vec<Output> outputs){
    if(m.closed){return 2;}if(m.poisoned){return 14;}if(m.admission==0){return 8;}
    if(output>1 || limit>1048576 || allowed>3){return 1;}
    if(m.configured!=(allowed>=2) || (output==0 && m.configured) || budget>m.limits.fuel){return 5;}
    let usize pi=switch(program_index(p,code,true)){case .ok(index):{index}case .err(status):{return status;}};
    let ref Program program=vec::at<Program>(p,pi);
    if(program_variants(program)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(output==0){if(vec::len<input_programs::Program>(ref program.input)!=1){return 1;}}
    else{
        if(vec::len<output_programs::Program>(ref program.output)!=1){return 1;}
        if(!output_programs::accepts_input(vec::at<output_programs::Program>(ref program.output,0))){return 1;}
    }
    if(vec::len<Instance>(v)>=m.limits.instances || m.next==0){return 8;}
    if(width==0 || width>18446744073709551615/8 || !input_admission_intact(m,v,inputs,true)){
        return contain_execution_fault(m,p,v,outputs);
    }
    return switch(prepare_payload(m,0,input_bytes::capacity(input),8*width)){
        case .ok(_):{0}case .err(status):{status}
    };
}
fn Result<compilation::Plan,u32> compile_work(ref mut Meta m,usize incoming,usize index){
    if(index==0 || incoming==0 || index>18446744073709551615-incoming){return .err(8);}
    return switch(memory::prepare_compile(ref mut m.programs,incoming+index)){
        case .ok(p):{.ok(p)}case .err(_):{.err(8)}
    };
}
fn Result<retention::Plan,u32> retention_plan(ref Meta m,u32 kind){
    return switch(memory::prepare(ref m.programs,kind)){case .ok(p):{.ok(p)}case .err(_):{.err(8)}};
}
fn u32 compile_error(ref mut Meta m,diagnostics::Error e){
    if(e.code.kind==retention::quota_kind()){return failed(m,8);}
    if(e.code.kind==15){return failed(m,6);}
    m.error=Error{.status=4,.diagnostic=e};return 4;
}
// Cached from immutable proved IR at publication, never rescanned per execution.
fn Result<usize,Error> execution_bytes(ref Program program,usize output_limit){
    if(output_limit>1048576){return .err(error(1));}
    let bool output=vec::len<output_programs::Program>(ref program.output)==1;
    if(!output && output_limit!=0){return .err(error(1));}
    let usize extra=if(output){616+output_limit}else{0};
    if(extra>18446744073709551615-program.execution_scratch){return .err(error(8));}
    return .ok(program.execution_scratch+extra);
}
pub fn Result<usize,Error> required_execution_bytes(ref Engine e,usize program,usize output_limit){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize index=switch(program_index(ref e.programs,program,false)){
        case .ok(v):{v}case .err(status):{return .err(error(status));}
    };
    return execution_bytes(vec::at<Program>(ref e.programs,index),output_limit);
}
fn Result<usize,Error> pending_bytes(ref Program program,usize limit,pending_cursors::Limits selected){
    if(vec::len<output_programs::Program>(ref program.output)!=1 || limit>1048576){return .err(error(1));}
    let ref output_programs::Program retained=vec::at<output_programs::Program>(ref program.output,0);
    let ref output_programs::Preparation prepared=output_programs::preparation(retained);
    let usize capacity=prepared.capacity;
    if(program.execution_scratch<capacity){return .err(error(8));}
    let usize scratch=program.execution_scratch-capacity+pending_cursors::aggregate_capacity(selected,capacity);
    let usize core=machines::core_bytes(ref output_programs::code(retained).body,selected,prepared.calls.frame_depth);
    return switch(pending_heap::prepare(scratch,limit,core,pending_vm::pending_machine_stride())){
        case .ok(v):{.ok(v.retained)}case .err(_):{.err(error(8))}
    };
}
pub fn Result<usize,Error> required_pending_bytes(ref Engine e,usize program,usize output_limit){
    return required_pending_bytes_with_limits(e,program,output_limit,pending_cursors::default_limits());
}
fn Result<usize,Error> required_pending_bytes_with_limits(ref Engine e,usize program,usize output_limit,pending_cursors::Limits selected){
    let u32 status=unsafe{control_access_raw(e as ptr void)};
    if(status!=0){return .err(error(status));}if(e.meta.closed){return .err(error(2));}
    let usize index=switch(program_index(ref e.programs,program,false)){
        case .ok(v):{v}case .err(status):{return .err(error(status));}
    };
    return pending_bytes(vec::at<Program>(ref e.programs,index),output_limit,selected);
}
fn u32 reserve_execution(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref vec::Vec<Output> outputs,ref Program program,ref Instance instance){
    if(!payload_ledger_intact(m) || instance.input_bytes>m.heap.current ||
        instance.output_bytes>m.heap.current-instance.input_bytes){
        return contain_execution_fault(m,programs,instances,outputs);
    }
    let usize transient=switch(execution_bytes(program,instance.output_limit)){
        case .ok(v):{v}case .err(e):{return failed(m,e.status);}
    };
    let usize retained=instance.input_bytes+instance.output_bytes;
    if(retained>m.heap.instance_limit){return contain_execution_fault(m,programs,instances,outputs);}
    return switch(prepare_payload(m,retained,retained,transient)){
        case .ok(_):{0}case .err(status):{failed(m,status)}
    };
}
fn u32 compile_inner(ref mut Meta m,ref mut vec::Vec<Program> v,ref mut vec::Vec<entries::Entry> incoming,usize image_limit,usize deadline){
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(m.programs.compile_source!=0){return failed(m,3);}
    if(vec::len<Program>(v)>=m.limits.programs || m.next==0){return failed(m,8);}
    if(vec::len<entries::Entry>(incoming)!=1){return failed(m,1);}
    var retention::Plan plan=switch(retention_plan(m,0)){case .ok(p):{p}case .err(s):{return failed(m,s);}};
    let usize incoming_bytes=unsafe{compile_fact_raw(incoming as ptr void,0,2)};
    let usize index_bytes=entry_heap(vec::at<entries::Entry>(incoming,0));
    var compilation::Plan work=switch(compile_work(m,incoming_bytes,index_bytes)){case .ok(p):{p}case .err(status):{return failed(m,status);}};
    let usize source_bytes=incoming_bytes+index_bytes;
    assert(memory::hold_compile_source(ref mut m.programs,source_bytes).is_ok);
    let Result<programs::Program,diagnostics::Error> built=bounded::compile_until(pop_entry(incoming),image_limit,ref mut plan,ref mut work,deadline);
    assert(memory::release_compile_source(ref mut m.programs,source_bytes).is_ok);
    assert(memory::record_compile(ref mut m.programs,ref work).is_ok);
    assert(memory::record(ref mut m.programs,ref plan).is_ok);
    return switch(built){case .ok(code):{publish_program(m,v,code,plan.bytes,deadline)}case .err(e):{compile_error(m,e)}};
}
@link_name("bc_runtime_engine_exchange_compile_output")
@ffi_borrow(staging) @ffi_borrow(outgoing)
unsafe extern C fn void exchange_compile_output_raw(ptr mut void staging,ptr mut void outgoing);
fn vec::Vec<output_programs::Program> take_compile_output(ref mut vec::Vec<output_programs::Program> staging){
    var vec::Vec<output_programs::Program> outgoing=vec::empty<output_programs::Program>();
    unsafe{exchange_compile_output_raw(staging as ptr mut void,ref mut outgoing as ptr mut void)};
    return outgoing;
}
fn void finish_compile_source(ref mut Meta m,ref mut CompileWork job,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    {let vec::Vec<output_programs::Program> discarded=take_compile_output(staging);}
    unsafe{dispose_compile_candidate_raw(candidate as ptr mut void)};
    assert(vec::clear<entries::Entry>(selected)==1);
    assert(memory::release_compile_source(ref mut m.programs,job.source_bytes).is_ok);
    job.source_bytes=0;job.retained_bytes=0;
}
fn u32 stop_compile(ref mut Meta m,ref mut CompileWork job,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,Error failure){
    finish_compile_source(m,job,selected,candidate,staging);
    job.state=4;
    job.failure=failure;
    return 0;
}
fn u32 initialize_compile_candidate(ref mut Meta m,ref mut CompileWork job,usize selected,bool references,
    ref mut vec::Vec<programs::Lowered> candidate){
    let bool reserving=vec::capacity<programs::Lowered>(candidate)==0;
    let usize bytes=if(reserving){unsafe{compile_candidate_width_raw()}}else{0};
    if(reserving){
        if(bytes==0){return 7;}
        if(!memory::prepare_compile(ref mut m.programs,bytes).is_ok){return 8;}
    }
    if(!programs::advance_lowered_storage(candidate,selected,references,ref mut job.scratch_cleared)){return 6;}
    if(reserving){
        assert(vec::capacity<programs::Lowered>(candidate)==1);
        assert(memory::hold_compile_candidate(ref mut m.programs,bytes).is_ok);
        job.source_bytes+=bytes;
    }
    job.batches+=1;
    return 0;
}
fn u32 advance_compile_literals_inner(ref mut Meta m,ref modules::Index index,ref source_work::State source,
    ref mut literal_work::State literals,ref mut images::Builder builder,ref mut signature_scan::State signatures,
    ref mut metadata_budget::State meter,bool collecting){
    return switch(if(collecting){compiler::advance_module_literals(index,source,builder,literals,meter)}
        else{compiler::advance_module_signatures(index,source,signatures,meter)}){
        case .ok(_):{0}case .err(e):{compile_error(m,e)}
    };
}
fn u32 lower_compile_metadata(ref mut Meta m,ref mut CompileWork job,ref modules::Index index,
    usize selected,bool references,ref mut vec::Vec<programs::Lowered> candidate){
    if(vec::len<programs::Lowered>(candidate)==0){
        let u32 status=initialize_compile_candidate(m,job,selected,references,candidate);
        if(status!=0){return failed(m,status);}
        if(clock::expired(job.deadline)){return compile_timed_out(m);}
        return 0;
    }
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    let bool collecting_literals=references && !job.literals.done;
    if(!collecting_literals && programs::signatures_done(lowered)){
        job.scratch_cleared=0;
        job.state=6;
        return 0;
    }
    if(!metadata_budget::prepay(ref mut job.fuel,0).is_ok){return compile_fuel_exhausted(m);}
    var metadata_budget::State meter=metadata_budget::empty();
    let u32 status=unsafe{advance_compile_literals_raw(m as ptr mut void,index as ptr void,
        job as ptr mut void,lowered as ptr mut void,ref mut meter as ptr mut void,if(collecting_literals){1}else{0})};
    job.batches+=meter.stages;
    if(status!=0){return status;}
    if(clock::expired(job.deadline)){return compile_timed_out(m);}
    return 0;
}
fn u32 advance_compile_body_inner(ref mut Meta m,ref modules::Index index,ref source_work::State source,
    bool references,bool output,ref literal_work::State literals,ref mut signature_scan::State signatures,ref mut compile_ir::Program code,
    ref mut compiler::BodyProgress progress,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut compiler::ConditionalArgument conditional,ref mut semantic_work::State conditional_child,
    ref mut expression_work::Bank conditional_bank,ref mut record_work::Declaration conditional_record,
    ref mut body_work::State conditional_control,
    ref mut metadata_budget::State meter,usize deadline,ref mut usize fuel,
    ref mut vec::Vec<compiler::ConditionalSlot> levels,ref mut usize bytes,usize level_bytes,usize slot_bytes,ref mut compiler::FieldAssignment field,
    ref mut usize cleared){
    // Check the original Fuel debit before preparing the slot, then commit it
    // only on the dispatch that would have paid before the clear was split.
    var usize paid=*fuel;
    if(!compiler::body_step_prepaid(progress,cursor) && !metadata_budget::prepay(ref mut paid,0).is_ok){
        return compile_fuel_exhausted(m);
    }
    let usize depth=progress.conditional_depth;
    if(compiler::needs_conditional_slot(progress,conditional,conditional_child,conditional_record,levels)){
        if(depth==vec::len<compiler::ConditionalSlot>(levels)){
            *fuel=paid;
            return reserve_compile_conditional(m,levels,bytes,level_bytes,slot_bytes,meter);
        }
        if(*cleared<level_bytes){
            assert(metadata_budget::admit(meter,1,0).is_ok);
            let ref mut compiler::ConditionalSlot slot=vec::at_mut<compiler::ConditionalSlot>(levels,depth);
            *cleared=compiler::clear_conditional_slot(slot,*cleared);
            return 0;
        }
    };
    *fuel=paid;
    let Result<bool,diagnostics::Error> step=compiler::advance_module_bodies(index,source,references,output,literals,
        signatures,code,progress,token,names,flow,cursor,bank,record,conditional,conditional_child,conditional_bank,conditional_record,conditional_control,meter,deadline,fuel,levels,field);
    if(progress.conditional_depth!=depth){*cleared=0;}
    return switch(step){case .ok(complete):{if(complete){1}else{0}}case .err(e):{compile_error(m,e)}};
}
fn u32 reserve_compile_conditional(ref mut Meta m,ref mut vec::Vec<compiler::ConditionalSlot> levels,
    ref mut usize bytes,usize level_bytes,usize slot_bytes,ref mut metadata_budget::State meter){
    let usize count=compiler::conditional_level_capacity();
    let bool needs_table=vec::capacity<compiler::ConditionalSlot>(levels)==0;
    let usize charge=level_bytes+if(needs_table){count*slot_bytes}else{0};
    var memory::Budget admitted=m.programs;
    if(!memory::hold_compile_candidate(ref mut admitted,charge).is_ok){return failed(m,8);}
    if(!metadata_budget::admit(meter,4096,0).is_ok){return failed(m,7);}
    let compiler::ConditionalSlot slot=switch(compiler::reserve_conditional_level()){
        case .ok(v):{v}case .err(_):{return failed(m,6);}
    };
    if(needs_table && !vec::reserve<compiler::ConditionalSlot>(levels,count).is_ok){return failed(m,6);}
    assert(vec::capacity<compiler::ConditionalSlot>(levels)==count);
    assert(vec::push<compiler::ConditionalSlot>(levels,slot).is_ok);
    m.programs=admitted;
    *bytes+=charge;
    return 0;
}
fn u32 step_compile_body(ref mut Meta m,ref mut CompileWork job,ref modules::Index index,
    ref mut vec::Vec<programs::Lowered> candidate){
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    var metadata_budget::State meter=metadata_budget::empty();
    let usize deadline=job.deadline;
    let u32 status=unsafe{advance_compile_body_raw(m as ptr mut void,index as ptr void,
        job as ptr mut void,lowered as ptr mut void,ref mut meter as ptr mut void,deadline)};
    job.batches+=meter.stages;
    if(status>1){return status;}
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(status==1){job.state=2;}
    return 0;
}
fn bool compile_terminal(u8 phase){return phase>=3 && phase<=5;}
fn u32 begin_pending_proof(ref mut Meta m,ref mut CompileWork job,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    let u32 status=begin_compile_proof(m,job,candidate);
    if(status!=0){let Error cause=m.error;return stop_compile(m,job,selected,candidate,staging,cause);}
    return 0;
}
fn u32 begin_compile_proof(ref mut Meta m,ref mut CompileWork job,
    ref mut vec::Vec<programs::Lowered> candidate){
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    let usize payload=switch(programs::proof_payload(lowered)){
        case .ok(v):{v}case .err(e):{return compile_error(m,e);}
    };
    var retention::Plan retained=switch(retention_plan(m,if(job.output_mode!=0){2}else if(job.input){1}else{0})){
        case .ok(v):{v}case .err(status):{return failed(m,status);}
    };
    if(!retention::admit(ref mut retained,payload).is_ok){return failed(m,8);}
    let bool output=job.output_mode!=0;
    if(!output){
        let usize limit=programs::proof_image_limit(lowered,job.image_limit);
        if(limit<images::metadata_charge() || payload>limit-images::metadata_charge()){
            return compile_error(m,diagnostics::absent(errors::make(4,0)));
        }
    }
    let usize bytes=if(output){output_programs::proof_storage_bytes(lowered)}else{programs::proof_storage_bytes(lowered)};
    if(bytes==0){return failed(m,7);}
    var memory::Budget charged=m.programs;
    if(!memory::hold_compile_candidate(ref mut charged,bytes).is_ok){return failed(m,8);}
    let Result<usize,diagnostics::Error> opened=if(output){output_programs::begin_proof(lowered,job.input)}
        else{programs::begin_proof(lowered,job.input)};
    switch(opened){
        case .ok(_):{}case .err(e):{return compile_error(m,e);}
    };
    m.programs=charged;
    job.source_bytes+=bytes;
    if(clock::expired(job.deadline)){return compile_timed_out(m);}
    job.state=7;
    return 0;
}
fn u32 step_pending_proof(ref mut Meta m,ref mut CompileWork job,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    let ref modules::Index index=entries::index(vec::at<entries::Entry>(selected,0));
    let u32 status=step_compile_proof(m,job,index,candidate);
    if(status!=0){let Error cause=m.error;return stop_compile(m,job,selected,candidate,staging,cause);}
    return 0;
}
fn u32 step_compile_freeze(ref mut Meta m,ref mut CompileWork job,ref mut programs::Lowered lowered){
    let bool allocating=images::freeze_allocates(ref job.freeze);
    var memory::Budget charged=m.programs;
    var usize bytes=0;
    if(allocating){
        let usize payload=switch(programs::proof_payload(lowered)){
            case .ok(v):{v}case .err(e):{return compile_error(m,e);}
        };
        let usize backing=programs::image_storage_bytes(lowered);
        if(backing==0 || payload>18446744073709551615-backing){return failed(m,7);}
        bytes=payload+backing;
        if(!memory::hold_compile_candidate(ref mut charged,bytes).is_ok){return failed(m,8);}
    }
    var images::FreezeWork work=job.freeze;
    let usize limit=if(job.output_mode!=0){job.image_limit}else{programs::proof_image_limit(lowered,job.image_limit)};
    switch(programs::advance_freeze(lowered,ref mut work,limit,job.deadline,ref mut job.fuel)){
        case .ok(_):{}case .err(e):{return compile_error(m,e);}
    };
    job.freeze=work;
    if(allocating){m.programs=charged;job.source_bytes+=bytes;}
    job.batches+=1;
    if(clock::expired(job.deadline)){return compile_timed_out(m);}
    return 0;
}
fn u32 step_compile_proof(ref mut Meta m,ref mut CompileWork job,ref modules::Index index,
    ref mut vec::Vec<programs::Lowered> candidate){
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    if(!images::freeze_done(ref job.freeze)){return step_compile_freeze(m,job,lowered);}
    let bool output=job.output_mode!=0;
    if(!output && !metadata_budget::prepay(ref mut job.fuel,0).is_ok){return compile_fuel_exhausted(m);}
    var metadata_budget::State meter=metadata_budget::empty();
    let Result<bool,diagnostics::Error> advanced=if(output){output_programs::advance_proof(
        modules::snapshot(index),lowered,ref mut meter,ref mut job.fuel)}else{programs::advance_proof(index,lowered,ref mut meter)};
    job.batches+=meter.stages;
    switch(advanced){
        case .ok(done):{if(done){job.state=8;}}
        case .err(e):{return compile_error(m,e);}
    };
    if(clock::expired(job.deadline)){return compile_timed_out(m);}
    return 0;
}
fn u32 finish_pending_compile(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut CompileWork job,
    ref mut vec::Vec<entries::Entry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    if(vec::len<Program>(programs)>=m.limits.programs || m.next==0){return stop_compile(m,job,selected,candidate,staging,error(8));}
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    let ref ir::Program body=ref programs::lowered_code(lowered).body;
    if(job.state<12){
        switch(advance_compile_scratch(job,body)){
            case .ok(_):{return 0;}
            case .err(e):{return stop_compile(m,job,selected,candidate,staging,compile_scratch_error(e));}
        };
    }
    if(job.state!=18){
        let ref sources::Snapshot snapshot=modules::snapshot(entries::index(vec::at<entries::Entry>(selected,0)));
        let u32 status=retain_pending_plain(m,job,lowered,snapshot);
        if(status!=0){let Error cause=m.error;return stop_compile(m,job,selected,candidate,staging,cause);}
        return 0;
    }
    let usize scratch=switch(pending_scratch(job,body)){
        case .ok(v):{v}
        case .err(e):{return stop_compile(m,job,selected,candidate,staging,compile_scratch_error(e));}
    };
    let usize bytes=job.retained_bytes;
    let vec::Vec<programs::Program> code=programs::take_ordinary_retention(lowered);
    finish_compile_source(m,job,selected,candidate,staging);
    if(!memory::can_publish(ref m.programs,bytes)){job.state=4;job.failure=error(8);return 0;}
    let u32 status=register_program(m,programs,code,bytes,scratch,job.deadline);
    if(status==0){job.state=3;job.program=m.result;}
    else{job.state=4;job.failure=m.error;}
    return 0;
}
fn u32 finish_pending_output_compile(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut CompileWork job,
    ref mut vec::Vec<entries::Entry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    if(vec::len<Program>(programs)>=m.limits.programs || m.next==0){return stop_compile(m,job,selected,candidate,staging,error(8));}
    if(job.state!=18){
        let ref sources::Snapshot snapshot=modules::snapshot(entries::index(vec::at<entries::Entry>(selected,0)));
        return switch(retain_pending_output(m,snapshot,candidate,staging,job)){
            case .ok(_):{0}
            case .err(cause):{stop_compile(m,job,selected,candidate,staging,cause)}
        };
    }
    let usize bytes=job.retained_bytes;
    let vec::Vec<output_programs::Program> code=take_compile_output(staging);
    finish_compile_source(m,job,selected,candidate,staging);
    return publish_pending_output(m,programs,job,code,bytes,empty_entry());
}
fn Result<usize,Error> retain_pending_output(ref mut Meta m,ref sources::Snapshot snapshot,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,ref mut CompileWork job){
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    if(job.state==16){
        var usize copied=job.retained_copy;
        switch(output_programs::copy_retention(snapshot,lowered,staging,ref mut copied)){
            case .ok(done):{if(done){job.state=17;}}
            case .err(e):{discard compile_error(m,e);return .err(m.error);}
        };
        job.retained_copy=copied;
        job.batches+=1;
        return .ok(0);
    }
    if(job.state==17){
        let bool emits=output_ir::emits(ref job.reachability);
        switch(output_programs::finish_proof(snapshot,lowered,job.deadline,job.retained_copy,staging,ref job.output_plan,emits)){
            case .ok(_):{job.state=18;job.batches+=1;return .ok(0);}
            case .err(e):{discard compile_error(m,e);return .err(m.error);}
        };
    }
    let usize image_bytes=switch(programs::proof_payload(lowered)){
        case .ok(v):{v}case .err(e):{discard compile_error(m,e);return .err(m.error);}
    };
    let usize payload=image_bytes+sources::wide_capacity(snapshot);
    var retention::Plan plan=switch(memory::prepare_transfer(ref m.programs,2,payload)){
        case .ok(v):{v}case .err(_):{return .err(error(8));}
    };
    if(!retention::admit(ref mut plan,payload).is_ok){return .err(error(8));}
    let ref compile_ir::Program image=programs::lowered_code(lowered);
    if(job.state<12){
        return switch(advance_compile_scratch(job,ref image.body)){
            case .ok(v):{.ok(v)}
            case .err(e):{discard compile_error(m,diagnostics::absent(e));.err(m.error)}
        };
    }
    if(job.state==12){
        let places::Requirement place=places::requirement_result(ref job.place);
        switch(output_programs::plan_execution(ref image.body,job.input,job.list.result,place,job.deadline,ref mut job.fuel)){
            case .ok(plan):{job.output_plan=plan;}
            case .err(e):{discard compile_error(m,e);return .err(m.error);}
        };
        job.state=13;
        return .ok(0);
    }
    if(job.state==13){
        let usize deadline=job.deadline;
        var usize fuel=job.fuel;
        let Result<bool,diagnostics::Error> progress=output_programs::advance_calls(ref mut job.output_plan,ref image.body,deadline,ref mut fuel);
        job.fuel=fuel;
        switch(progress){
            case .ok(ready):{if(ready){job.state=14;}}
            case .err(e):{discard compile_error(m,e);return .err(m.error);}
        };
        job.batches+=1;
        return .ok(0);
    }
    if(job.state==14){
        let usize deadline=job.deadline;
        var usize fuel=job.fuel;
        let Result<bool,errors::Error> progress=output_ir::advance_reachability(ref mut job.reachability,ref image.body,deadline,ref mut fuel);
        job.fuel=fuel;
        switch(progress){
            case .ok(ready):{if(ready){job.state=15;}}
            case .err(e):{discard compile_error(m,diagnostics::absent(e));return .err(m.error);}
        };
        job.batches+=1;
        return .ok(0);
    }
    // The image is already charged by the compile source ledger. Reserve only
    // the two retained vector backings before the still-private copies.
    if(!memory::hold_compile_candidate(ref mut m.programs,plan.fixed).is_ok){return .err(error(8));}
    job.source_bytes+=plan.fixed;
    assert(vec::capacity<output_programs::Program>(staging)==0);
    let Result<usize,diagnostics::Error> built=output_programs::begin_retention(staging,job.deadline,ref mut job.fuel);
    assert(memory::record_transfer(ref mut m.programs,ref plan,plan.bytes).is_ok);
    switch(built){case .ok(_):{}case .err(e):{discard compile_error(m,e);return .err(m.error);}};
    job.retained_bytes=plan.bytes;
    job.state=16;job.batches+=1;
    return .ok(0);
}
fn Result<usize,errors::Error> advance_compile_scratch(ref mut CompileWork job,ref ir::Program body){
    if(job.state!=11){
        var lists::RequirementWork list=job.list;
        let bool ready=lists::advance_requirement(ref mut list,body,job.deadline,ref mut job.fuel)?;
        job.list=list;
        if(list.started){
            job.batches+=1;
            if(ready){job.state=11;}
            return .ok(0);
        }
        job.state=11;
    }
    var places::RequirementWork place=job.place;
    let bool ready=places::advance_requirement(ref mut place,body,job.deadline,ref mut job.fuel)?;
    job.place=place;
    job.batches+=1;
    if(ready){job.state=12;}
    return .ok(0);
}
fn Result<usize,errors::Error> pending_scratch(ref CompileWork job,ref ir::Program body){
    let places::Requirement place=places::requirement_result(ref job.place);
    return execution_heap::scratch_bytes(ref job.list.result,ref place,body.arrays.count!=0 || body.records.count!=0,job.input);
}
fn Error compile_scratch_error(errors::Error cause){
    return if(cause.kind==errors::deadline_kind()){compile_timeout()}else{error(7)};
}
fn u32 publish_pending_output(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut CompileWork job,
    vec::Vec<output_programs::Program> code,usize bytes,EntryBinding selected){
    let EntryBinding entry=switch(bind_output_authority(vec::at<output_programs::Program>(ref code,0),selected,job.output_mode)){
        case .ok(v):{v}case .err(status):{job.state=4;job.failure=error(status);return 0;}
    };
    if(!memory::can_publish(ref m.programs,bytes)){job.state=4;job.failure=error(8);return 0;}
    let u32 status=publish_output_program_storage(m,programs,code,bytes,entry,job.deadline);
    if(status==0){job.state=3;job.program=m.result;}
    else{job.state=4;job.failure=m.error;}
    return 0;
}
fn u32 step_compile_inner(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut vec::Vec<CompileWork> jobs,
    ref mut vec::Vec<entries::Entry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,usize id){
    if(vec::len<CompileWork>(jobs)!=1){return 7;}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(id==0 || job.id!=id){return 2;}
    if(compile_terminal(job.state)){return 0;}
    if(clock::expired(job.deadline)){return stop_compile(m,job,selected,candidate,staging,compile_timeout());}
    if(job.state==2){return begin_pending_proof(m,job,selected,candidate,staging);}
    if(job.state==7){return step_pending_proof(m,job,selected,candidate,staging);}
    if(job.state==8 || (job.state>=11 && job.state<=18)){
        if(job.output_mode!=0){return finish_pending_output_compile(m,programs,job,selected,candidate,staging);}
        return finish_pending_compile(m,programs,job,selected,candidate,staging);
    }
    let ref entries::Entry entry=vec::at<entries::Entry>(selected,0);
    let ref modules::Index index=entries::index(entry);
    let bool references=job.output_mode!=0 || job.source.syntax.result;
    let u32 status=if(job.state==1){lower_compile_metadata(m,job,index,entries::selected(entry),references,candidate)}
        else if(job.state==6){step_compile_body(m,job,index,candidate)}
        else{step_compile_source(m,job,index)};
    if(status!=0){let Error cause=m.error;return stop_compile(m,job,selected,candidate,staging,cause);}
    return 0;
}
fn u32 step_compile_source(ref mut Meta m,ref mut CompileWork job,ref modules::Index index){
    if(!metadata_budget::prepay(ref mut job.fuel,0).is_ok){return compile_fuel_exhausted(m);}
    var metadata_budget::State meter=metadata_budget::empty();
    let bool ready=switch(source_work::advance(index,ref mut job.source,ref mut meter)){
        case .ok(v):{v}case .err(e):{return compile_error(m,e);}
    };
    job.batches+=meter.stages;
    if(clock::expired(job.deadline)){return compile_timed_out(m);}
    if(ready){job.state=1;}
    return 0;
}
fn u32 begin_compile_inner(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<entries::Entry> incoming,usize image_limit,usize deadline,bool output){
    if(vec::len<CompileWork>(jobs)!=1){return failed(m,7);}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(job.id!=0){return failed(m,3);}
    if(job.next==0){return failed(m,8);}
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(vec::len<entries::Entry>(incoming)!=1 || vec::len<entries::Entry>(selected)!=0){return failed(m,7);}
    let usize charge=entry_heap(vec::at<entries::Entry>(incoming,0));
    if(!memory::hold_compile_source(ref mut m.programs,charge).is_ok){return failed(m,8);}
    if(!vec::push<entries::Entry>(selected,pop_entry(incoming)).is_ok){
        assert(memory::release_compile_source(ref mut m.programs,charge).is_ok);
        return failed(m,6);
    }
    job.output_mode=if(output){1}else{0};
    return start_compile_job(m,job,charge,image_limit,deadline);
}
fn u32 start_compile_job(ref mut Meta m,ref mut CompileWork job,usize charge,usize image_limit,usize deadline){
    job.id=job.next;
    job.next=if(job.id==18446744073709551615){0}else{job.id+1};
    job.deadline=deadline;
    job.image_limit=image_limit;
    job.source_bytes=charge;
    return success(m,job.id);
}
fn u32 begin_compile_input_inner(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<input_entries::InputEntry> incoming,
    usize image_limit,usize deadline,u32 mode){
    if(mode>3 || (mode>1 && !m.configured)){return failed(m,5);}
    if(vec::len<CompileWork>(jobs)!=1){return failed(m,7);}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(job.id!=0){return failed(m,3);}
    if(job.next==0){return failed(m,8);}
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(vec::len<input_entries::InputEntry>(incoming)!=1 || vec::len<input_entries::InputEntry>(selected)!=0){return failed(m,7);}
    let ref input_entries::InputEntry entry=vec::at<input_entries::InputEntry>(incoming,0);
    let usize fuel=if(mode>=2){modules::compile_fuel(input_entries::index(entry))}else{metadata_budget::unlimited()};
    let usize charge=input_entry_heap(entry);
    if(!memory::hold_compile_source(ref mut m.programs,charge).is_ok){return failed(m,8);}
    if(!vec::push<input_entries::InputEntry>(selected,pop_input_entry(incoming)).is_ok){
        assert(memory::release_compile_source(ref mut m.programs,charge).is_ok);
        return failed(m,6);
    }
    job.input=true;
    job.output_mode=mode;
    job.fuel=fuel;
    job.source.classify=false;
    return start_compile_job(m,job,charge,image_limit,deadline);
}
fn void finish_compile_input_source(ref mut Meta m,ref mut CompileWork job,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    {let vec::Vec<output_programs::Program> discarded=take_compile_output(staging);}
    unsafe{dispose_compile_candidate_raw(candidate as ptr mut void)};
    assert(vec::clear<input_entries::InputEntry>(selected)==1);
    assert(memory::release_compile_source(ref mut m.programs,job.source_bytes).is_ok);
    job.source_bytes=0;job.retained_bytes=0;
}
fn u32 stop_compile_input(ref mut Meta m,ref mut CompileWork job,ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,Error cause){
    finish_compile_input_source(m,job,selected,candidate,staging);
    job.state=4;job.failure=cause;
    return 0;
}
fn u32 step_compile_input_inner(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut vec::Vec<CompileWork> jobs,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,
    ref vec::Vec<policy::Policy> policies,usize id){
    if(vec::len<CompileWork>(jobs)!=1){return 7;}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(id==0 || job.id!=id){return 2;}
    if(compile_terminal(job.state)){return 0;}
    if(clock::expired(job.deadline)){return stop_compile_input(m,job,selected,candidate,staging,compile_timeout());}
    if(job.output_mode>=2 && (job.state==8 || job.state==9)){
        let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(policies,0));
        let u32 admitted=check_pending_project_image(m,job,vec::at<programs::Lowered>(candidate,0),limits);
        if(admitted!=0){let Error cause=m.error;return stop_compile_input(m,job,selected,candidate,staging,cause);}
        return 0;
    }
    if(job.state==8 || (job.state>=10 && job.state<=18)){
        if(job.output_mode!=0){return finish_pending_input_output_compile(m,programs,job,selected,candidate,staging);}
        return finish_pending_input_compile(m,programs,job,selected,candidate,staging);
    }
    let ref input_entries::InputEntry entry=vec::at<input_entries::InputEntry>(selected,0);
    let ref modules::Index index=input_entries::index(entry);
    let u32 status=if(job.state==2){begin_compile_proof(m,job,candidate)}
        else if(job.state==7){step_compile_proof(m,job,index,candidate)}
        else if(job.state==1){lower_compile_metadata(m,job,index,input_entries::selected(entry),true,candidate)}
        else if(job.state==6){step_compile_body(m,job,index,candidate)}
        else{step_compile_source(m,job,index)};
    if(status!=0){let Error cause=m.error;return stop_compile_input(m,job,selected,candidate,staging,cause);}
    return 0;
}
fn u32 check_pending_project_image(ref mut Meta m,ref mut CompileWork job,ref programs::Lowered lowered,
    policy_limits::CompileLimits limits){
    let ref compile_ir::Program code=programs::lowered_code(lowered);
    if(job.state==8 && !check_compile_image(ref code.body,limits).is_ok){return failed(m,8);}
    let u8[16] kinds=programs::output_static_kinds(lowered);
    var compile_types::ImageWork image=job.image;
    let Result<compile_types::ImageProgress,errors::Error> advanced=compile_types::advance_image(
        ref mut image,ref code.body,ref code.results,ref kinds,limits.types,job.deadline,ref mut job.fuel);
    job.image=image;
    return switch(advanced){
        case .ok(progress):{
            job.batches+=1;
            switch(progress){
                case .Pending:{job.state=9;0}
                case .Fits:{job.state=10;0}
                case .Excess:{failed(m,8)}
            }
        }
        case .err(cause):{compile_error(m,diagnostics::absent(cause))}
    };
}
fn u32 finish_pending_input_output_compile(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut CompileWork job,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    if(vec::len<Program>(programs)>=m.limits.programs || m.next==0){
        return stop_compile_input(m,job,selected,candidate,staging,error(8));
    }
    let ref input_entries::InputEntry source=vec::at<input_entries::InputEntry>(selected,0);
    let EntryBinding entry=switch(bind_entry(m.configured,source)){
        case .ok(v):{v}case .err(status):{return stop_compile_input(m,job,selected,candidate,staging,error(status));}
    };
    let ref sources::Snapshot snapshot=modules::snapshot(input_entries::index(source));
    if(job.state!=18){
        return switch(retain_pending_output(m,snapshot,candidate,staging,job)){
            case .ok(_):{0}
            case .err(cause):{stop_compile_input(m,job,selected,candidate,staging,cause)}
        };
    }
    let usize bytes=job.retained_bytes;
    if(sources::wide_capacity(snapshot)!=0){
        let ref mut input_entries::InputEntry from=vec::at_mut<input_entries::InputEntry>(selected,0);
        output_programs::transfer_retained_source(from,staging);
    }
    let vec::Vec<output_programs::Program> code=take_compile_output(staging);
    finish_compile_input_source(m,job,selected,candidate,staging);
    return publish_pending_output(m,programs,job,code,bytes,entry);
}
fn u32 finish_pending_input_compile(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut CompileWork job,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging){
    if(vec::len<Program>(programs)>=m.limits.programs || m.next==0){
        return stop_compile_input(m,job,selected,candidate,staging,error(8));
    }
    let ref mut programs::Lowered lowered=vec::at_mut<programs::Lowered>(candidate,0);
    if(job.state<12){
        switch(advance_compile_scratch(job,ref programs::lowered_code(lowered).body)){
            case .ok(_):{return 0;}
            case .err(e):{return stop_compile_input(m,job,selected,candidate,staging,compile_scratch_error(e));}
        };
    }
    if(job.state!=18){
        let ref sources::Snapshot snapshot=modules::snapshot(input_entries::index(vec::at<input_entries::InputEntry>(selected,0)));
        let u32 status=retain_pending_plain(m,job,lowered,snapshot);
        if(status!=0){let Error cause=m.error;return stop_compile_input(m,job,selected,candidate,staging,cause);}
        return 0;
    }
    let usize scratch=switch(pending_scratch(job,ref programs::lowered_code(lowered).body)){
        case .ok(v):{v}
        case .err(e):{return stop_compile_input(m,job,selected,candidate,staging,compile_scratch_error(e));}
    };
    let usize bytes=job.retained_bytes;
    let vec::Vec<input_programs::Program> code=programs::take_input_retention(lowered);
    finish_compile_input_source(m,job,selected,candidate,staging);
    if(!memory::can_publish(ref m.programs,bytes)){job.state=4;job.failure=error(8);return 0;}
    let u32 status=register_input_program(m,programs,code,bytes,scratch,job.deadline);
    if(status==0){job.state=3;job.program=m.result;}
    else{job.state=4;job.failure=m.error;}
    return 0;
}
fn u32 retain_pending_plain(ref mut Meta m,ref mut CompileWork job,ref mut programs::Lowered lowered,ref sources::Snapshot snapshot){
    if(job.state==16){
        var usize copied=job.retained_copy;
        let u32 status=if(job.input){programs::copy_input_retention(lowered,snapshot,ref mut copied)}
            else{programs::copy_ordinary_retention(lowered,snapshot,ref mut copied)};
        if(status>1){return failed(m,7);}
        job.retained_copy=copied;
        if(status==1){job.state=17;}
        job.batches+=1;
        return 0;
    }
    if(job.state==17){
        let u32 status=if(job.input){programs::seal_input_retention(lowered,job.retained_copy)}
            else{programs::seal_ordinary_retention(lowered,job.retained_copy)};
        if(status!=0){return failed(m,status);}
        job.state=18;job.batches+=1;
        return 0;
    }
    let usize payload=switch(programs::proof_payload(lowered)){
        case .ok(v):{v}
        case .err(e):{return compile_error(m,e);}
    };
    var retention::Plan plan=switch(memory::prepare_transfer(ref m.programs,if(job.input){1}else{0},payload)){
        case .ok(p):{p}case .err(_):{return failed(m,8);}
    };
    if(!retention::admit(ref mut plan,payload).is_ok ||
        !memory::hold_compile_candidate(ref mut m.programs,plan.fixed).is_ok){return failed(m,8);}
    job.source_bytes+=plan.fixed;
    assert(memory::record_transfer(ref mut m.programs,ref plan,plan.bytes).is_ok);
    let u32 status=if(job.input){programs::begin_input_retention(lowered)}else{programs::begin_ordinary_retention(lowered)};
    if(status!=0){return failed(m,status);}
    job.retained_bytes=plan.bytes;
    job.state=16;job.batches+=1;
    return 0;
}
fn u32 end_compile_input_inner(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,
    ref mut vec::Vec<input_entries::InputEntry> selected,ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,usize id,bool detach){
    if(m.closed || id==0){return 2;}
    if(vec::len<CompileWork>(jobs)!=1){return 7;}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(id!=job.id){return 2;}
    if(detach){return detach_compile_job(job);}
    if(compile_terminal(job.state)){return 0;}
    if(m.poisoned){return stop_compile_input(m,job,selected,candidate,staging,error(14));}
    if(clock::expired(job.deadline)){return stop_compile_input(m,job,selected,candidate,staging,compile_timeout());}
    finish_compile_input_source(m,job,selected,candidate,staging);
    job.state=5;
    return 0;
}
fn vec::Vec<input_entries::InputEntry> reset_compile_input_storage(vec::Vec<input_entries::InputEntry> entry){
    assert(vec::len<input_entries::InputEntry>(ref entry)==0);
    return vec::empty<input_entries::InputEntry>();
}
fn u32 end_compile_inner(ref mut Meta m,ref mut vec::Vec<CompileWork> jobs,ref mut vec::Vec<entries::Entry> selected,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,usize id,bool detach){
    if(m.closed || id==0){return 2;}
    if(vec::len<CompileWork>(jobs)!=1){return 7;}
    let ref mut CompileWork job=vec::at_mut<CompileWork>(jobs,0);
    if(id!=job.id){return 2;}
    if(detach){return detach_compile_job(job);}
    if(compile_terminal(job.state)){return 0;}
    if(m.poisoned){return stop_compile(m,job,selected,candidate,staging,error(14));}
    if(clock::expired(job.deadline)){return stop_compile(m,job,selected,candidate,staging,compile_timeout());}
    finish_compile_source(m,job,selected,candidate,staging);
    job.state=5;
    return 0;
}
fn vec::Vec<entries::Entry> reset_compile_storage(vec::Vec<entries::Entry> entry){
    assert(vec::len<entries::Entry>(ref entry)==0);
    return vec::empty<entries::Entry>();
}
fn u32 detach_compile_job(ref mut CompileWork job){
    if(!compile_terminal(job.state)){return 3;}
    let CompileWork cleared=empty_compile(job.next);
    *job=cleared;
    return 0;
}
fn vec::Vec<CompileWork> reset_compile_work(vec::Vec<CompileWork> work){return vec::empty<CompileWork>();}
fn entries::Entry pop_entry(ref mut vec::Vec<entries::Entry> v){return switch(vec::pop<entries::Entry>(v)){
    case .some(e):{e}case .none:{assert(false);pop_entry(v)}
};}
fn u32 publish_program(ref mut Meta m,ref mut vec::Vec<Program> v,programs::Program code,usize bytes,usize deadline){
    var vec::Vec<programs::Program> retained=vec::empty<programs::Program>();
    if(!vec::reserve<programs::Program>(ref mut retained,1).is_ok){return failed(m,6);}
    if(!vec::push<programs::Program>(ref mut retained,code).is_ok){return failed(m,6);}
    return publish_program_storage(m,v,retained,bytes,deadline);
}
fn u32 publish_program_storage(ref mut Meta m,ref mut vec::Vec<Program> v,
    vec::Vec<programs::Program> retained,usize bytes,usize deadline){
    let ref programs::Program code=vec::at<programs::Program>(ref retained,0);
    let execution_heap::Plan heap=switch(execution_heap::prepare_until(programs::body(code),false,false,0,deadline)){
        case .ok(v):{v}case .err(e):{
            if(e.kind==errors::deadline_kind()){return compile_timed_out(m);}
            return failed(m,7);
        }
    };
    return register_program(m,v,retained,bytes,heap.scratch,deadline);
}
fn u32 register_program(ref mut Meta m,ref mut vec::Vec<Program> v,
    vec::Vec<programs::Program> retained,usize bytes,usize scratch,usize deadline){
    let usize id=m.next;
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(!vec::push<Program>(v,Program{.id=id,.pins=0,.released=false,.code=retained,.input=vec::empty<input_programs::Program>(),.output=vec::empty<output_programs::Program>(),.bytes=bytes,.execution_scratch=scratch,.entry=empty_entry(),.host=vec::empty<host_program::Program>(),.values=value_programs::absent()}).is_ok){return failed(m,6);}
    assert(memory::publish(ref mut m.programs,bytes).is_ok);advance(m);return success(m,id);
}
fn input_entries::InputEntry pop_input_entry(ref mut vec::Vec<input_entries::InputEntry> v){return switch(vec::pop<input_entries::InputEntry>(v)){
    case .some(e):{e}case .none:{assert(false);pop_input_entry(v)}
};}
fn u32 compile_input_inner(ref mut Meta m,ref mut vec::Vec<Program> v,ref mut vec::Vec<input_entries::InputEntry> incoming,usize image_limit,usize deadline){
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(vec::len<Program>(v)>=m.limits.programs || m.next==0){return failed(m,8);}
    if(vec::len<input_entries::InputEntry>(incoming)!=1){return failed(m,1);}
    var retention::Plan plan=switch(retention_plan(m,1)){case .ok(p):{p}case .err(s):{return failed(m,s);}};
    var compilation::Plan work=switch(compile_work(m,unsafe{compile_fact_raw(incoming as ptr void,1,2)},input_entry_heap(vec::at<input_entries::InputEntry>(incoming,0)))){case .ok(p):{p}case .err(status):{return failed(m,status);}};
    let Result<input_programs::Program,diagnostics::Error> built=bounded::compile_input_until(pop_input_entry(incoming),image_limit,ref mut plan,ref mut work,deadline);
    assert(memory::record_compile(ref mut m.programs,ref work).is_ok);
    assert(memory::record(ref mut m.programs,ref plan).is_ok);
    return switch(built){case .ok(code):{publish_input_program(m,v,code,plan.bytes,deadline)}case .err(e):{compile_error(m,e)}};
}
fn u32 publish_input_program(ref mut Meta m,ref mut vec::Vec<Program> v,input_programs::Program code,usize bytes,usize deadline){
    var vec::Vec<input_programs::Program> retained=vec::empty<input_programs::Program>();
    if(!vec::reserve<input_programs::Program>(ref mut retained,1).is_ok){return failed(m,6);}
    if(!vec::push<input_programs::Program>(ref mut retained,code).is_ok){return failed(m,6);}
    return publish_input_program_storage(m,v,retained,bytes,deadline);
}
fn u32 publish_input_program_storage(ref mut Meta m,ref mut vec::Vec<Program> v,
    vec::Vec<input_programs::Program> retained,usize bytes,usize deadline){
    let ref input_programs::Program code=vec::at<input_programs::Program>(ref retained,0);
    let execution_heap::Plan heap=switch(execution_heap::prepare_until(ref input_programs::code(code).body,true,false,0,deadline)){
        case .ok(v):{v}case .err(e):{
            if(e.kind==errors::deadline_kind()){return compile_timed_out(m);}
            return failed(m,7);
        }
    };
    return register_input_program(m,v,retained,bytes,heap.scratch,deadline);
}
fn u32 register_input_program(ref mut Meta m,ref mut vec::Vec<Program> v,
    vec::Vec<input_programs::Program> retained,usize bytes,usize scratch,usize deadline){
    let usize id=m.next;
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(!vec::push<Program>(v,Program{.id=id,.pins=0,.released=false,.code=vec::empty<programs::Program>(),.input=retained,.output=vec::empty<output_programs::Program>(),.bytes=bytes,.execution_scratch=scratch,.entry=empty_entry(),.host=vec::empty<host_program::Program>(),.values=value_programs::absent()}).is_ok){return failed(m,6);}
    assert(memory::publish(ref mut m.programs,bytes).is_ok);advance(m);return success(m,id);
}
fn u32 compile_output_inner(ref mut Meta m,ref mut vec::Vec<Program> v,ref mut vec::Vec<entries::Entry> incoming,
    usize limit,usize deadline,ref vec::Vec<policy::Policy> policies){
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(vec::len<Program>(v)>=m.limits.programs || m.next==0){return failed(m,8);}
    if(vec::len<entries::Entry>(incoming)!=1){return failed(m,1);}
    var retention::Plan plan=switch(retention_plan(m,2)){case .ok(p):{p}case .err(s):{return failed(m,s);}};
    var compilation::Plan work=switch(compile_work(m,unsafe{compile_fact_raw(incoming as ptr void,0,2)},entry_heap(vec::at<entries::Entry>(incoming,0)))){case .ok(p):{p}case .err(status):{return failed(m,status);}};
    let usize types=if(m.configured){policy::compile_limits(vec::at<policy::Policy>(policies,0)).types}else{4096};
    let Result<output_programs::Program,diagnostics::Error> built=bounded::compile_output_until(pop_entry(incoming),limit,ref mut plan,ref mut work,deadline,types);
    assert(memory::record_compile(ref mut m.programs,ref work).is_ok);
    assert(memory::record(ref mut m.programs,ref plan).is_ok);
    return switch(built){
        case .ok(code):{
            if(m.configured){
                let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(policies,0));
                if(!check_output_compile_image(ref code,limits).is_ok){return failed(m,8);}
            }
            publish_output_program(m,v,code,plan.bytes,empty_entry(),0,deadline)
        }
        case .err(e):{compile_error(m,e)}
    };
}
fn u32 compile_input_output_inner(ref mut Meta m,ref mut vec::Vec<Program> v,ref mut vec::Vec<input_entries::InputEntry> incoming,usize limit,u32 mode,usize deadline,ref vec::Vec<policy::Policy> policies){
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(mode>1 && !m.configured){return failed(m,5);}
    if(vec::len<Program>(v)>=m.limits.programs || m.next==0){return failed(m,8);}
    if(vec::len<input_entries::InputEntry>(incoming)!=1){return failed(m,1);}
    var retention::Plan plan=switch(retention_plan(m,2)){case .ok(p):{p}case .err(s):{return failed(m,s);}};
    var compilation::Plan work=switch(compile_work(m,unsafe{compile_fact_raw(incoming as ptr void,1,2)},input_entry_heap(vec::at<input_entries::InputEntry>(incoming,0)))){case .ok(p):{p}case .err(status):{return failed(m,status);}};
    let EntryBinding entry=switch(bind_entry(m.configured,vec::at<input_entries::InputEntry>(incoming,0))){
        case .ok(v):{v}case .err(status):{return failed(m,status);}
    };
    let usize types=if(m.configured){policy::compile_limits(vec::at<policy::Policy>(policies,0)).types}else{4096};
    let Result<output_programs::Program,diagnostics::Error> built=bounded::compile_input_output_until(pop_input_entry(incoming),limit,ref mut plan,ref mut work,deadline,types);
    assert(memory::record_compile(ref mut m.programs,ref work).is_ok);
    assert(memory::record(ref mut m.programs,ref plan).is_ok);
    return switch(built){
        case .ok(code):{
            if(m.configured){
                let policy_limits::CompileLimits limits=policy::compile_limits(vec::at<policy::Policy>(policies,0));
                if(!check_output_compile_image(ref code,limits).is_ok){return failed(m,8);}
            }
            publish_output_program(m,v,code,plan.bytes,entry,if(mode>=4){mode-2}else{mode},deadline)
        }
        case .err(e):{compile_error(m,e)}
    };
}
fn EntryBinding empty_entry(){
    return EntryBinding{.scope=[0;128],.function=[0;64],.scope_len=0,.function_len=0,.emits=false,.requires_output=false,.source_map=host_program::unknown_sources()};
}
fn Result<EntryBinding,u32> bind_entry(bool configured,ref input_entries::InputEntry selected){
    if(!configured){return .ok(empty_entry());}
    return bind_symbol(input_entries::index(selected),input_entries::selected(selected));
}
fn Result<EntryBinding,u32> bind_symbol(ref modules::Index index,usize id){
    let modules::Symbol symbol=switch(modules::symbol(index,id)){
        case .ok(v):{v}case .err(_):{return .err(7);}
    };
    let ref u8[] scope=switch(modules::module_name(index,symbol.owner)){
        case .ok(v):{v}case .err(_):{return .err(7);}
    };
    let ref u8[] function=switch(sources::view(modules::snapshot(index),symbol.name)){
        case .ok(v):{v}case .err(_):{return .err(7);}
    };
    if(scope.len==0 || scope.len>128 || function.len==0 || function.len>64){return .err(4);}
    // Fill the arrays before constructing the value. The pinned optimizer
    // loses indexed writes through EntryBinding fields at this return boundary.
    var u8[128] scope_bytes=[0;128];
    var u8[64] function_bytes=[0;64];
    var usize i=0;
    while(i<scope.len){scope_bytes[i]=scope[i];i+=1;}
    i=0;
    while(i<function.len){function_bytes[i]=function[i];i+=1;}
    return .ok(EntryBinding{.scope=scope_bytes,.function=function_bytes,
        .scope_len=scope.len,.function_len=function.len,.emits=false,.requires_output=false,.source_map=host_program::source_set(modules::snapshot(index))});
}
fn Result<EntryBinding,u32> bind_output_authority(ref output_programs::Program code,EntryBinding selected,u32 mode){
    var EntryBinding entry=selected;
    if(entry.scope_len!=0){entry.emits=output_programs::requires_emit(code);}
    if(mode==2 && entry.emits){return .err(5);}
    entry.requires_output=mode==3;
    return .ok(entry);
}
fn u32 publish_output_program(ref mut Meta m,ref mut vec::Vec<Program> v,output_programs::Program code,usize bytes,EntryBinding selected,u32 mode,usize deadline){
    let EntryBinding entry=switch(bind_output_authority(ref code,selected,mode)){
        case .ok(v):{v}case .err(status):{return failed(m,status);}
    };
    var vec::Vec<output_programs::Program> retained=vec::empty<output_programs::Program>();
    if(!vec::reserve<output_programs::Program>(ref mut retained,1).is_ok){return failed(m,6);}
    if(!vec::push<output_programs::Program>(ref mut retained,code).is_ok){return failed(m,6);}
    return publish_output_program_storage(m,v,retained,bytes,entry,deadline);
}
fn u32 publish_output_program_storage(ref mut Meta m,ref mut vec::Vec<Program> v,
    vec::Vec<output_programs::Program> retained,usize bytes,EntryBinding entry,usize deadline){
    if(clock::expired(deadline)){return compile_timed_out(m);}
    let usize scratch=output_programs::preparation(vec::at<output_programs::Program>(ref retained,0)).scratch;
    let usize id=m.next;
    if(!vec::push<Program>(v,Program{.id=id,.pins=0,.released=false,.code=vec::empty<programs::Program>(),
        .input=vec::empty<input_programs::Program>(),.output=retained,.bytes=bytes,.execution_scratch=scratch,.entry=entry,.host=vec::empty<host_program::Program>(),.values=value_programs::absent()}).is_ok){return failed(m,6);}
    assert(memory::publish(ref mut m.programs,bytes).is_ok);advance(m);return success(m,id);
}
fn u32 publish_values_inner(ref mut Meta m,ref mut vec::Vec<Program> v,value_programs::Program owned,usize bytes,EntryBinding binding){
    if(!value_programs::present(ref owned) || bytes==0){return failed(m,1);}
    if(m.next==0 || vec::len<Program>(v)>=m.limits.programs){return failed(m,8);}
    if(vec::len<Program>(v)>=vec::capacity<Program>(v)){return failed(m,7);}
    // Immutable value layouts keep their conservative reservation until release.
    let usize fixed=switch(value_invocations::fixed_reservation(ref owned)){
        case .ok(v):{v}case .err(e):{return value_reservation_error(m,e);}
    };
    if(!memory::publish(ref mut m.programs,bytes).is_ok){return failed(m,8);}
    let usize id=m.next;
    assert(vec::push<Program>(v,Program{.id=id,.pins=0,.released=false,.code=vec::empty<programs::Program>(),
        .input=vec::empty<input_programs::Program>(),.output=vec::empty<output_programs::Program>(),.bytes=bytes,
        .execution_scratch=fixed,.entry=binding,.host=vec::empty<host_program::Program>(),.values=owned}).is_ok);
    advance(m);return success(m,id);
}
fn u32 publish_adopted_inner(ref mut Meta m,ref mut vec::Vec<Program> v,vec::Vec<host_program::Program> incoming,
    usize program_stride,usize ir_stride,usize deadline,value_programs::Program values,usize value_bytes,EntryBinding binding){
    if(value_programs::present(ref values)){
        if(vec::len<host_program::Program>(ref incoming)!=0){return failed(m,7);}
        if(m.configured && deadline==0){return failed(m,1);}
        if(deadline!=0 && clock::expired(deadline)){return compile_timed_out(m);}
        return publish_values_inner(m,v,values,value_bytes,binding);
    }
    if(clock::expired(deadline)){return compile_timed_out(m);}
    if(!m.configured || vec::len<host_program::Program>(ref incoming)!=1){return failed(m,5);}
    if(m.next==0 || vec::len<Program>(v)>=m.limits.programs){return failed(m,8);}
    let usize bytes=vec::capacity<host_program::Program>(ref incoming)*program_stride+
        host_program::heap_bytes(vec::at<host_program::Program>(ref incoming,0),ir_stride);
    if(!memory::publish(ref mut m.programs,bytes).is_ok){return failed(m,8);}
    let usize id=m.next;
    assert(vec::push<Program>(v,Program{.id=id,.pins=0,.released=false,.code=vec::empty<programs::Program>(),
        .input=vec::empty<input_programs::Program>(),.output=vec::empty<output_programs::Program>(),.bytes=bytes,
        .execution_scratch=0,.entry=empty_entry(),.host=incoming,.values=value_programs::absent()}).is_ok);
    advance(m);return success(m,id);
}
fn u32 prepare_host_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<Output> outputs,ref vec::Vec<policy::Policy> policies,ref run_config::RunConfig run,
    usize code,usize stride,ref u8[] input,usize selected,ptr mut void batch){
    if(!m.configured){return failed(m,5);}
    if(vec::len<policy::Policy>(policies)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(stride==0){
        return prepare_policy_value_inner(m,p,v,outputs,vec::at<policy::Policy>(policies,0),run,code,selected,input,batch);
    }
    return prepare_exchange_inner(m,p,v,outputs,policies,run,code,stride,input,selected);
}
fn u32 prepare_exchange_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<Output> outputs,ref vec::Vec<policy::Policy> policies,ref run_config::RunConfig run,
    usize code,usize stride,ref u8[] input,usize selected){
    let usize pi=switch(program_index(p,code,true)){case .ok(x):{x}case .err(status):{return failed(m,status);}};
    let ref Program program=vec::at<Program>(p,pi);
    if(program_variants(program)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<host_program::Program>(ref program.host)==0){return failed(m,1);}
    if(vec::len<Instance>(v)>=m.limits.instances || m.next==0){return failed(m,8);}
    if(vec::len<Instance>(v)>=vec::capacity<Instance>(v) ||
        vec::len<Output>(outputs)>=vec::capacity<Output>(outputs)){return contain_execution_fault(m,p,v,outputs);}
    let ref host_program::Program verified=vec::at<host_program::Program>(ref program.host,0);
    let ref policy::Policy ceiling=vec::at<policy::Policy>(policies,0);
    let policy_limits::RunLimits limits=run_config::run_limits(run);
    if(!host_program::allows(verified,ceiling,run) || limits.fuel>m.limits.fuel){return failed(m,5);}
    if(selected!=0 && !host_program::accepts_input(verified)){return failed(m,1);}
    if(input.len>limits.input_bytes || input.len>input_bytes::hard_limit()){return failed(m,8);}
    let bool emits=host_program::emits(verified);
    let usize publication=if(emits){output_programs::publication_slot_bytes()}else{0};
    let usize exchange_bytes=host::scalar_storage_bound(verified,limits)+input.len+publication;
    let usize slots=control_layout::capacity(1);
    let usize transient=if(selected==0){0}else{selected-1};
    if(transient>limits.memory_bytes || exchange_bytes>limits.memory_bytes-transient ||
        stride>(limits.memory_bytes-transient-exchange_bytes)/slots){return failed(m,8);}
    let usize timeout=run_config::host_timeout_ms(run);
    let usize deadline=if(timeout==0){0}else{switch(deadline_after(timeout)){
        case .ok(v):{v}case .err(e):{return failed(m,e.status);}
    }};
    let usize charge=slots*stride+exchange_bytes;
    if(!payload_ledger_intact(m)){return contain_execution_fault(m,p,v,outputs);}
    let live::Plan reservation=switch(prepare_payload(m,0,charge,transient)){
        case .ok(plan):{plan}case .err(status):{return failed(m,status);}
    };
    let usize id=m.next;
    let host::Exchange exchange=switch(host::create_scalar_input(verified,ceiling,run,id,deadline,input)){
        case .ok(value):{value}case .err(reason):{
            // Authority, input bounds and run identity already passed admission.
            let bool allocation=switch(reason){
                case .Allocation:{true}
                case .Authority:{false}case .Binding:{false}case .State:{false}case .Rejected:{false}
            };
            if(allocation){return failed(m,6);}
            return contain_execution_fault(m,p,v,outputs);
        }
    };
    var vec::Vec<host::Exchange> saved=vec::empty<host::Exchange>();
    if(!vec::push<host::Exchange>(ref mut saved,exchange).is_ok){return failed(m,6);}
    let output_programs::Execution slot=if(emits){
        switch(output_programs::pending_slot(limits.fuel)){
            case .ok(value):{value}case .err(_):{return failed(m,6);}
        }
    }else{output_programs::vacant(limits.fuel)};
    assert(vec::push<Output>(outputs,Output{.instance=id,.run=slot,
        .pending=vec::empty<machines::Machine>(),.host=saved,.values=vec::empty<value_invocations::Invocation>()}).is_ok);
    assert(vec::push<Instance>(v,Instance{.id=id,.program=code,.fuel=limits.fuel,.phase=4,.output_owned=true,.event=ready(limits.fuel),
        .output_limit=0,.output_allowed=emits,.input_bound=false,.input_bytes=0,.output_bytes=charge,.host_terminal=host::empty_scalar_event(),.deadline=0}).is_ok);
    commit_payload(m,ref reservation);
    let ref mut Program target=vec::at_mut<Program>(p,pi);target.pins+=1;
    advance(m);return success(m,id);
}

fn u32 drive_host_owner(ref mut vec::Vec<host::Exchange> owners,u32 mode,usize quantum,usize run,usize request,
    u8 kind,ref u8[] payload,ref mut HostTransition transition,usize offset){
    if(vec::len<host::Exchange>(owners)!=1){return 14;}
    let ref mut host::Exchange exchange=vec::at_mut<host::Exchange>(owners,0);
    if(mode==3){
        return switch(host::claim_scalar_dispatch(exchange,run,request,clock::now())){
            case .ok(claimed):{if(claimed){0}else{11}}case .err(_):{14}
        };
    }
    var usize remaining=quantum;
    while(remaining>0 || mode==2){
        let usize now=clock::now();
        let Result<host::ScalarEvent,host::ScalarError> action=if(mode==2){
            host::receive_scalar_reply(exchange,run,request,kind,quantum,offset,payload,now)
        }else{host::step_scalar_budget(exchange,now,mode==1,ref mut remaining)};
        let host::ScalarEvent observed=switch(action){
            case .ok(value):{value}case .err(reason):{return switch(reason){
                case .Rejected:{1}case .Allocation:{6}case .Authority:{5}case .State:{14}case .Binding:{14}
            };}
        };
        let bool done=observed.phase==3;
        let bool failed=observed.phase==4;
        let bool cancel=failed && observed.host.cause==1;
        let u8 event_kind=if(done){1}else if(cancel){3}else if(failed){2}else if(observed.phase==1){4}else{0};
        let u8 diagnostic=if(observed.failure==2){6}else if(observed.failure==4){12}else if(observed.failure==3 || observed.host.cause==3){errors::host_failure_kind()}else if(observed.host.cause==7){20}else if(observed.host.cause==5){8}else if(observed.host.cause==8){13}else if(observed.host.cause==4){15}else if(observed.host.cause==2){errors::deadline_kind()}else{0};
        let bool guest_trap=diagnostic==6 || diagnostic==8 || diagnostic==12 || diagnostic==13;
        let errors::Error code=if(diagnostic==errors::host_failure_kind()){
            errors::absent(diagnostic,0)
        }else{errors::make(diagnostic,0)};
        *transition=HostTransition{.scalar=observed,
            .trap_pc=if(guest_trap){host::current_instruction(exchange)}else{256},
            .event=Event{.kind=event_kind,.value=observed.value,
            .diagnostic=diagnostics::absent(code),.remaining=observed.host.fuel,.fuel_known=true}};
        if(observed.phase!=0 || mode!=0){return 0;}
    }
    return 0;
}
fn u32 contain_execution_fault(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref vec::Vec<Output> outputs){
    poison_children(m,programs,instances,outputs);
    return failed(m,14);
}
// Transfer the staged Buffer into the slot reserved at admission.
// The consumed exchange vector drops its VM image, catalog and slot backing.
fn vec::Vec<host::Exchange> seal_host_owner(vec::Vec<host::Exchange> owners,
    ref mut output_programs::Completion completed,ref mut vec::Vec<pending_output::Published> published,
    ref mut u32 status){
    var vec::Vec<host::Exchange> running=owners;
    *status=14;
    if(vec::len<host::Exchange>(ref running)!=1 || vec::len<pending_output::Published>(published)!=0 ||
        vec::capacity<pending_output::Published>(published)==0){return running;}
    let u32 outcome=publish_host_result(vec::at_mut<host::Exchange>(ref mut running,0),completed,published);
    *status=outcome;
    if(outcome!=0){return running;}
    return vec::empty<host::Exchange>();
}
fn u32 publish_host_result(ref mut host::Exchange exchange,ref mut output_programs::Completion completed,
    ref mut vec::Vec<pending_output::Published> published){
    let host::ScalarEvent done=switch(host::observe_scalar(exchange)){
        case .ok(value):{value}case .err(_):{return 14;}
    };
    let pending_output::Published result=switch(host::take_guest_output(exchange)){
        case .ok(value):{value}case .err(_):{return 14;}
    };
    let pending_output::Observation final=pending_output::published_observation(ref result);
    assert(vec::push<pending_output::Published>(published,result).is_ok);
    *completed=output_programs::Completion{.success=true,.value=done.value,.remaining=done.host.fuel,
        .diagnostic=absent(),.output_bytes=final.length,.emits=final.emits,.cancelled=false};
    return 0;
}
// The Exchange can commit its first failure before the Engine can settle accounting.
// Preserve that failure while quarantine keeps the private owner for destruction.
fn u32 contain_host_terminal_fault(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref vec::Vec<Output> outputs,usize ii,ref HostTransition next){
    if(next.scalar.phase==4){
        let ref mut Instance child=vec::at_mut<Instance>(instances,ii);
        child.event=next.event;
        child.host_terminal=next.scalar;
        child.phase=5;
    }
    return contain_execution_fault(m,programs,instances,outputs);
}
fn u32 drive_host(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,ref mut vec::Vec<Output> outputs,
    ref mut vec::Vec<Output> scratch,usize ii,u32 mode,usize quantum,usize run,usize request,u8 kind,ref u8[] payload,usize offset){
    let usize id=vec::at<Instance>(v,ii).id;
    let usize oi=switch(output_index(outputs,id)){case .ok(i):{i}case .err(_):{return contain_execution_fault(m,p,v,outputs);}};
    var HostTransition next=HostTransition{.scalar=host::empty_scalar_event(),.event=pending(),.trap_pc=256};
    var u32 status=0;
    {let ref mut Output saved=vec::at_mut<Output>(outputs,oi);
     status=unsafe{drive_host_raw(saved as ptr mut void,mode,quantum,run,request,kind,
        payload as ptr u8,payload.len,ref mut next as ptr mut void,offset)};}
    if(status==14){return contain_execution_fault(m,p,v,outputs);}
    if(status!=0){return failed(m,status);}
    if(mode==3){return success(m,request);}
    let Instance before=*vec::at<Instance>(v,ii);
    if(next.trap_pc<256){
        let usize pi=switch(program_index(p,before.program,false)){
            case .ok(i):{i}case .err(_):{return contain_host_terminal_fault(m,p,v,outputs,ii,ref next);}
        };
        let ref Program program=vec::at<Program>(p,pi);
        if(vec::len<host_program::Program>(ref program.host)!=1){return contain_host_terminal_fault(m,p,v,outputs,ii,ref next);}
        let sources::Span span=host_program::instruction_span(vec::at<host_program::Program>(ref program.host,0),next.trap_pc);
        if(span.source<sources::file_limit()){
            next.event.diagnostic=diagnostics::Error{.code=errors::make(next.event.diagnostic.code.kind,span.start),.at=span};
        }
    }
    let bool terminal=next.scalar.phase==3 || next.scalar.phase==4;
    if(terminal && (!payload_ledger_intact(m) || before.output_bytes>m.heap.current ||
        before.output_bytes>m.heap.instance_limit)){
        return contain_host_terminal_fault(m,p,v,outputs,ii,ref next);
    }
    let usize retained=if(next.scalar.phase==3 && before.output_allowed){
        {let ref mut Output saved=vec::at_mut<Output>(outputs,oi);
         status=unsafe{seal_host_raw(saved as ptr mut void)};}
        if(status!=0){return contain_execution_fault(m,p,v,outputs);}
        let ref Output saved=vec::at<Output>(outputs,oi);
        output_programs::heap_bytes(ref saved.run)
    }else{0};
    if(retained>before.output_bytes){return contain_execution_fault(m,p,v,outputs);}
    let ref mut Instance target=vec::at_mut<Instance>(v,ii);
    target.event=next.event;
    if(terminal){
        if(next.scalar.phase!=3 || !target.output_allowed){
            remove_output(outputs,id);
            target.output_owned=false;
        }
        release_payload(m,before.output_bytes-retained);
        target.output_bytes=retained;
        target.host_terminal=next.scalar;
        target.phase=2;
    }
    m.event=next.event;return success(m,id);
}
fn u32 reply_host_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,ref mut vec::Vec<Output> outputs,
    ref mut vec::Vec<Output> scratch,usize instance,usize run,usize request,u8 kind,ref u8[] payload,usize total,usize offset){
    let usize ii=switch(instance_index(v,instance)){case .ok(i):{i}case .err(status):{return failed(m,status);}};
    if(vec::at<Instance>(v,ii).phase!=4){return failed(m,11);}
    return drive_host(m,p,v,outputs,scratch,ii,2,total,run,request,kind,payload,offset);
}

fn u32 output_instance_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<BoundInput> inputs,ref mut vec::Vec<input_bytes::Snapshot> incoming,usize code,usize budget,usize limit,u32 allowed,usize deadline,
    ref vec::Vec<Output> outputs){
    if(limit>1048576 || allowed>3){return failed(m,1);}
    if(m.configured!=(allowed>=2) || m.configured!=(deadline!=0) || budget>m.limits.fuel){return failed(m,5);}
    let usize pi=switch(program_index(p,code,true)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let ref Program program=vec::at<Program>(p,pi);
    if(program_variants(program)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<output_programs::Program>(ref program.output)!=1){return failed(m,1);}
    let bool input=output_programs::accepts_input(vec::at<output_programs::Program>(ref program.output,0));
    if(vec::len<Instance>(v)>=m.limits.instances || m.next==0){return failed(m,8);}
    if(vec::len<input_bytes::Snapshot>(incoming)!=if(input){1}else{0}){return failed(m,1);}
    if(!input_admission_intact(m,v,inputs,input)){return contain_execution_fault(m,p,v,outputs);}
    let usize capacity=if(input){input_bytes::capacity(vec::at<input_bytes::Snapshot>(incoming,0))}else{0};
    let usize transport=vec::capacity<input_bytes::Snapshot>(incoming)*unsafe{program_width_raw(6)};
    let live::Plan storage=switch(prepare_payload(m,0,capacity,transport)){
        case .ok(v):{v}case .err(status):{return failed(m,status);}
    };
    let usize id=m.next;
    if(input){let input_bytes::Snapshot snapshot=pop_snapshot(incoming);
        assert(vec::push<BoundInput>(inputs,BoundInput{.instance=id,.input=snapshot}).is_ok);}
    assert(vec::push<Instance>(v,Instance{.id=id,.program=code,.fuel=budget,.phase=0,.output_owned=false,.event=ready(budget),.output_limit=limit,.output_allowed=allowed==1 || allowed==3,.input_bound=input,.input_bytes=capacity,.output_bytes=0,.host_terminal=host::empty_scalar_event(),.deadline=deadline}).is_ok);
    commit_payload(m,ref storage);
    let ref mut Program target=vec::at_mut<Program>(p,pi);target.pins+=1;advance(m);return success(m,id);
}
fn Result<usize,u32> output_index(ref vec::Vec<Output> v,usize id){
    var usize i=0;while(i<vec::len<Output>(v)){if(vec::at<Output>(v,i).instance==id){return .ok(i);}i+=1;}return .err(2);
}
fn Output pop_output(ref mut vec::Vec<Output> v){return switch(vec::pop<Output>(v)){
    case .some(o):{o}case .none:{assert(false);pop_output(v)}
};}
fn void output_to_scratch(ref mut vec::Vec<Output> v,ref mut vec::Vec<Output> scratch,usize i){
    assert(vec::len<Output>(scratch)==0);
    while(vec::len<Output>(v)>i+1){let Output run=pop_output(v);assert(vec::push<Output>(scratch,run).is_ok);}
}
fn void restore_output(ref mut vec::Vec<Output> v,ref mut vec::Vec<Output> scratch){
    while(vec::len<Output>(scratch)>0){let Output run=pop_output(scratch);assert(vec::push<Output>(v,run).is_ok);}
}
// These tables are keyed by stable handles. Move only the tail into the
// vacancy and let the typed pop run the displaced owner's destructor.
@link_name("bc_runtime_engine_swap_owner_tail")
@ffi_borrow(rows)
unsafe extern C fn u32 swap_owner_tail_raw(ptr mut void rows,u32 kind,usize index);

fn void remove_output(ref mut vec::Vec<Output> v,usize id){
    let usize i=switch(output_index(v,id)){case .ok(value):{value}case .err(_):{return;}};
    remove_output_at(v,i);
}
fn void remove_output_at(ref mut vec::Vec<Output> v,usize i){
    assert(unsafe{swap_owner_tail_raw(v as ptr mut void,0,i)}==0);
    let Output disposed=pop_output(v);
}

struct OutputTake { usize instance; usize owner; live::Plan refund; }
fn Result<OutputTake,u32> plan_output_take(ref mut Meta m,ref vec::Vec<Instance> instances,
    ref vec::Vec<Output> outputs,usize id,usize transport){
    if(m.closed){return .err(2);}
    let usize ii=instance_index(instances,id)?;
    let ref Instance child=vec::at<Instance>(instances,ii);
    if(child.phase==5){return .err(2);}
    if(child.phase!=2){return .err(11);}
    let Result<usize,u32> located=output_index(outputs,id);
    if(located.is_ok!=child.output_owned || (!child.output_owned && child.output_bytes!=0)){return .err(14);}
    let usize oi=located?;
    let ref Output owner=vec::at<Output>(outputs,oi);
    if(vec::len<machines::Machine>(ref owner.pending)!=0 || vec::len<host::Exchange>(ref owner.host)!=0 ||
        output_programs::heap_bytes(ref owner.run)!=child.output_bytes){return .err(14);}
    if(output_programs::observe(ref owner.run).cancelled){return .err(2);}
    if(child.output_bytes>18446744073709551615-child.input_bytes){return .err(14);}
    let usize retained=child.input_bytes+child.output_bytes;
    if(retained>m.heap.instance_limit || !payload_ledger_intact(m)){return .err(14);}
    let live::Plan plan=switch(live::prepare(ref m.heap,retained,child.input_bytes,transport)){
        case .ok(v):{v}case .err(reason):{
            let u32 status=switch(reason){case .Quota:{8}case .State:{14}case .Invalid:{14}};
            return .err(status);
        }
    };
    switch(memory::prepare_external(ref mut m.programs,plan.aggregate_peak)){
        case .ok(_):{}
        case .err(reason):{
            let u32 status=switch(reason){case .Quota:{8}case .State:{14}case .Invalid:{14}};
            return .err(status);
        }
    };
    assert(live::record(ref mut m.heap,ref plan).is_ok);
    return .ok(OutputTake{.instance=ii,.owner=oi,.refund=plan});
}
fn u32 output_preflight_width(ref mut Meta m,ref mut vec::Vec<Instance> instances,ref vec::Vec<Output> outputs,
    usize id,usize width,ref vec::Vec<Program> programs){
    if(width==0 || width>18446744073709551615/8){return contain_execution_fault(m,programs,instances,outputs);}
    return switch(plan_output_take(m,instances,outputs,id,8*width)){
        case .ok(_):{0}case .err(status):{
            if(status==14){return contain_execution_fault(m,programs,instances,outputs);}
            status
        }
    };
}
fn u32 take_output_inner(ref mut Meta m,ref mut vec::Vec<Instance> instances,ref mut vec::Vec<Output> v,
    ref mut vec::Vec<Output> scratch,usize id,ref mut vec::Vec<Output> outgoing,ref vec::Vec<Program> programs){
    if(vec::len<Output>(outgoing)!=0 || vec::capacity<Output>(outgoing)==0){return failed(m,1);}
    let OutputTake plan=switch(plan_output_take(m,instances,v,id,unsafe{output_fact_raw(outgoing as ptr void,1)})){
        case .ok(v):{v}case .err(status):{
            if(status==14){return contain_execution_fault(m,programs,instances,v);}
            return failed(m,status);
        }
    };
    if(vec::len<Output>(scratch)!=0 || vec::capacity<Output>(scratch)<vec::len<Output>(v)-plan.owner-1){
        return contain_execution_fault(m,programs,instances,v);
    }
    // The reserved result slot receives the whole owner without further allocation.
    output_to_scratch(v,scratch,plan.owner);let Output run=pop_output(v);
    assert(vec::push<Output>(outgoing,run).is_ok);restore_output(v,scratch);
    commit_payload(m,ref plan.refund);
    {let ref mut Instance target=vec::at_mut<Instance>(instances,plan.instance);target.output_bytes=0;target.output_owned=false;}
    return success(m,id);
}
fn u32 instance_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Instance> v,usize code,usize budget){
    if(m.configured || budget>m.limits.fuel){return failed(m,5);}
    let usize pi=switch(program_index(p,code,true)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    if(vec::len<Instance>(v)>=m.limits.instances || m.next==0){return failed(m,8);}
    let usize id=m.next;
    if(!vec::push<Instance>(v,Instance{.id=id,.program=code,.fuel=budget,.phase=0,.output_owned=false,.event=ready(budget),.output_limit=0,.output_allowed=false,.input_bound=false,.input_bytes=0,.output_bytes=0,.host_terminal=host::empty_scalar_event(),.deadline=0}).is_ok){return failed(m,6);}
    let ref mut Program target=vec::at_mut<Program>(p,pi);target.pins+=1;advance(m);return success(m,id);
}
fn Result<usize,u32> input_index(ref vec::Vec<BoundInput> v,usize id){
    var usize i=0;while(i<vec::len<BoundInput>(v)){if(vec::at<BoundInput>(v,i).instance==id){return .ok(i);}i+=1;}return .err(2);
}
fn input_bytes::Snapshot pop_snapshot(ref mut vec::Vec<input_bytes::Snapshot> v){return switch(vec::pop<input_bytes::Snapshot>(v)){
    case .some(value):{value}case .none:{assert(false);pop_snapshot(v)}
};}
fn u32 input_instance_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<BoundInput> inputs,ref mut vec::Vec<input_bytes::Snapshot> incoming,usize code,usize budget,ref vec::Vec<Output> outputs){
    if(m.configured || budget>m.limits.fuel){return failed(m,5);}
    let usize pi=switch(program_index(p,code,true)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let ref Program program=vec::at<Program>(p,pi);
    if(program_variants(program)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<input_programs::Program>(ref program.input)!=1){return failed(m,1);}
    if(vec::len<Instance>(v)>=m.limits.instances || m.next==0){return failed(m,8);}
    if(vec::len<input_bytes::Snapshot>(incoming)!=1){return failed(m,1);}
    if(!input_admission_intact(m,v,inputs,true)){return contain_execution_fault(m,p,v,outputs);}
    let usize capacity=input_bytes::capacity(vec::at<input_bytes::Snapshot>(incoming,0));
    let live::Plan storage=switch(prepare_payload(m,0,capacity,vec::capacity<input_bytes::Snapshot>(incoming)*unsafe{program_width_raw(6)})){
        case .ok(v):{v}case .err(status):{return failed(m,status);}
    };
    let usize id=m.next;let input_bytes::Snapshot snapshot=pop_snapshot(incoming);
    assert(vec::push<BoundInput>(inputs,BoundInput{.instance=id,.input=snapshot}).is_ok);
    assert(vec::push<Instance>(v,Instance{.id=id,.program=code,.fuel=budget,.phase=0,.output_owned=false,.event=ready(budget),.output_limit=0,.output_allowed=false,.input_bound=true,.input_bytes=capacity,.output_bytes=0,.host_terminal=host::empty_scalar_event(),.deadline=0}).is_ok);
    commit_payload(m,ref storage);
    let ref mut Program target=vec::at_mut<Program>(p,pi);target.pins+=1;advance(m);return success(m,id);
}
fn BoundInput pop_bound(ref mut vec::Vec<BoundInput> v){return switch(vec::pop<BoundInput>(v)){
    case .some(value):{value}case .none:{assert(false);pop_bound(v)}
};}
fn void remove_input_at(ref mut vec::Vec<BoundInput> v,usize i){
    assert(unsafe{swap_owner_tail_raw(v as ptr mut void,1,i)}==0);
    let BoundInput disposed=pop_bound(v);
}
fn Program pop(ref mut vec::Vec<Program> v){return switch(vec::pop<Program>(v)){case .some(p):{p}case .none:{assert(false);pop(v)}};}
fn void remove(ref mut Meta m,ref mut vec::Vec<Program> v,usize index){
    assert(unsafe{swap_owner_tail_raw(v as ptr mut void,2,index)}==0);
    let Program disposed=pop(v);
    assert(memory::release(ref mut m.programs,disposed.bytes).is_ok);
}
fn bool pins_match(ref Program code,ref vec::Vec<Instance> instances){
    var usize pins=0;
    var usize i=0;
    while(i<vec::len<Instance>(instances)){
        if(vec::at<Instance>(instances,i).program==code.id){pins+=1;}
        i+=1;
    }
    return code.pins==pins;
}
fn bool program_reclaimable(ref Meta m,ref vec::Vec<Program> programs,ref vec::Vec<Program> scratch,usize index){
    if(!payload_ledger_intact(m) || vec::len<Program>(scratch)!=0 ||
        vec::capacity<Program>(scratch)<vec::len<Program>(programs)-index-1){return false;}
    var usize retained=m.programs.retained;
    var usize i=0;
    while(i<vec::len<Program>(programs)){
        let usize bytes=vec::at<Program>(programs,i).bytes;
        if(bytes>retained){return false;}
        retained-=bytes;
        i+=1;
    }
    return retained==0;
}
fn bool instance_charges_match(ref Meta m,ref vec::Vec<Instance> instances){
    if(!payload_ledger_intact(m)){return false;}
    var usize retained=m.heap.current;
    var usize i=0;
    while(i<vec::len<Instance>(instances)){
        let ref Instance child=vec::at<Instance>(instances,i);
        if(child.input_bytes>retained || child.output_bytes>retained-child.input_bytes){return false;}
        retained-=child.input_bytes+child.output_bytes;
        i+=1;
    }
    return retained==0;
}
fn u32 release_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Program> scratch,
    ref mut vec::Vec<Instance> v,ref vec::Vec<Output> outputs,usize id){
    let usize i=switch(program_index(p,id,true)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let ref Program code=vec::at<Program>(p,i);
    if(!pins_match(code,v)){return contain_execution_fault(m,p,v,outputs);}
    if(code.pins==0){
        if(!program_reclaimable(m,p,scratch,i)){return contain_execution_fault(m,p,v,outputs);}
        remove(m,p,i);
    }else{let ref mut Program target=vec::at_mut<Program>(p,i);target.released=true;}
    return success(m,id);
}
fn u32 destroy_instance_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Program> scratch,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<BoundInput> inputs,ref mut vec::Vec<BoundInput> input_scratch,
    ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> output_scratch,usize id){
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let Instance current=*vec::at<Instance>(v,ii);if(current.phase==1){return failed(m,3);}
    let usize pi=switch(program_index(p,current.program,false)){
        case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    let ref Program program=vec::at<Program>(p,pi);
    let usize pins=program.pins;
    if(pins==0 || !pins_match(program,v) || !instance_charges_match(m,v)){
        return contain_execution_fault(m,p,v,outputs);
    }
    let bool reclaim=pins==1 && program.released;
    if(reclaim && !program_reclaimable(m,p,scratch,pi)){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<BoundInput>(input_scratch)!=0 || vec::len<Output>(output_scratch)!=0){
        return contain_execution_fault(m,p,v,outputs);
    }
    let Option<usize> bound=switch(input_index(inputs,id)){
        case .ok(i):{
            if(!current.input_bound || input_bytes::capacity(ref vec::at<BoundInput>(inputs,i).input)!=current.input_bytes ||
                vec::capacity<BoundInput>(input_scratch)<vec::len<BoundInput>(inputs)-i-1){
                return contain_execution_fault(m,p,v,outputs);
            }
            let Option<usize> found=.some(i);found
        }
        case .err(_):{
            if(current.input_bound || current.input_bytes!=0){return contain_execution_fault(m,p,v,outputs);}
            let Option<usize> missing=.none;missing
        }
    };
    let Option<usize> output=switch(output_index(outputs,id)){
        case .ok(i):{
            if(!current.output_owned || vec::capacity<Output>(output_scratch)<vec::len<Output>(outputs)-i-1){
                return contain_execution_fault(m,p,v,outputs);
            }
            let Option<usize> found=.some(i);found
        }
        case .err(_):{
            if(current.output_owned || current.output_bytes!=0){return contain_execution_fault(m,p,v,outputs);}
            let Option<usize> missing=.none;missing
        }
    };
    // Dropping destroys the sole unpublished owner directly. No live guest
    // metadata or external handles survive it, so semantic unwinding is unused.
    {let ref mut Program code=vec::at_mut<Program>(p,pi);code.pins=pins-1;}
    let Instance last=switch(vec::pop<Instance>(v)){case .some(x):{x}case .none:{assert(false);current}};
    if(ii<vec::len<Instance>(v)){let ref mut Instance target=vec::at_mut<Instance>(v,ii);*target=last;}
    switch(output){case .some(i):{remove_output_at(outputs,i);}case .none:{}};
    switch(bound){case .some(i):{remove_input_at(inputs,i);}case .none:{}};
    release_payload(m,current.input_bytes+current.output_bytes);
    if(reclaim){remove(m,p,pi);}return success(m,id);
}
fn u32 execute_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,ref vec::Vec<BoundInput> inputs,ref mut vec::Vec<Output> outputs,usize id){
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let Instance current=*vec::at<Instance>(v,ii);
    if(current.phase==1 || current.phase==3 || current.phase==4 || current.phase==6 || current.phase==7){return failed(m,3);}if(current.phase==2){return failed(m,11);}
    let usize pi=switch(program_index(p,current.program,false)){
        case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    let ref Program code=vec::at<Program>(p,pi);
    if(code.pins==0 || program_variants(code)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<output_programs::Program>(ref code.output)!=0){return execute_output_inner(m,p,v,inputs,outputs,pi,ii);}
    if(vec::len<input_programs::Program>(ref code.input)!=0){
        let Result<usize,u32> bound_input=input_index(inputs,id);
        if(bound_input.is_ok!=current.input_bound){return contain_execution_fault(m,p,v,outputs);}
        let usize bi=switch(bound_input){case .ok(x):{x}case .err(_):{return failed(m,1);}};
        let ref input_bytes::Snapshot input=ref vec::at<BoundInput>(inputs,bi).input;
        if(input_bytes::capacity(input)!=current.input_bytes){return contain_execution_fault(m,p,v,outputs);}
        return execute_input_inner(m,p,v,outputs,code,ii,input);
    }
    if(vec::len<programs::Program>(ref code.code)!=1){return failed(m,1);}
    let u32 memory_status=reserve_execution(m,p,v,outputs,code,ref current);if(memory_status!=0){return memory_status;}
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.phase=1;}
    let Event event=switch(programs::run(vec::at<programs::Program>(ref code.code,0),current.fuel)){
        case .ok(value):{Event{.kind=1,.value=value,.diagnostic=absent(),.remaining=0,.fuel_known=false}}
        case .err(e):{Event{.kind=2,.value=0,.diagnostic=e,.remaining=0,.fuel_known=false}}
    };
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.event=event;target.phase=2;}
    m.event=event;return success(m,id);
}
fn Result<Option<usize>,u32> locate_output_input(ref vec::Vec<BoundInput> inputs,ref Instance child,bool accepts_input){
    let Result<usize,u32> located=input_index(inputs,child.id);
    if(located.is_ok!=child.input_bound){return .err(14);}
    let Option<usize> index=switch(located){
        case .ok(i):{
            let ref input_bytes::Snapshot input=ref vec::at<BoundInput>(inputs,i).input;
            if(!accepts_input || input_bytes::capacity(input)!=child.input_bytes){return .err(14);}
            let Option<usize> found=.some(i);found
        }
        case .err(_):{
            if(child.input_bytes!=0){return .err(14);}
            if(accepts_input){return .err(1);}
            let Option<usize> empty=.none;empty
        }
    };
    return .ok(index);
}
fn u32 execute_output_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref vec::Vec<BoundInput> inputs,ref mut vec::Vec<Output> outputs,usize pi,usize ii){
    let Instance current=*vec::at<Instance>(v,ii);
    if(output_index(outputs,current.id).is_ok || current.output_owned || current.output_bytes!=0 ||
        vec::len<Output>(outputs)>=vec::capacity<Output>(outputs)){return contain_execution_fault(m,p,v,outputs);}
    let ref Program code=vec::at<Program>(p,pi);
    let ref output_programs::Program retained=vec::at<output_programs::Program>(ref code.output,0);
    let Option<usize> bound=switch(locate_output_input(inputs,ref current,output_programs::accepts_input(retained))){
        case .ok(index):{index}
        case .err(status):{
            if(status==14){return contain_execution_fault(m,p,v,outputs);}
            return failed(m,status);
        }
    };
    let u32 memory_status=reserve_execution(m,p,v,outputs,code,ref current);if(memory_status!=0){return memory_status;}
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.phase=1;}
    let output_programs::Execution run=switch(bound){
        case .some(i):{output_programs::complete(retained,ref vec::at<BoundInput>(inputs,i).input,
            current.fuel,current.output_limit,current.output_allowed)}
        case .none:{
            var usize unused=0;
            let input_bytes::Snapshot empty=switch(input_bytes::snapshot(b"",0,0,ref mut unused)){
                case .ok(value):{value}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
            };
            output_programs::complete(retained,ref empty,current.fuel,current.output_limit,current.output_allowed)
        }
    };
    return publish_output_run(m,p,v,outputs,ii,run);
}
fn Result<machines::Machine,diagnostics::Error> open_instance_machine(ref output_programs::Program code,
    ref vec::Vec<BoundInput> inputs,Option<usize> bound,usize budget,usize limit,bool allowed,pending_cursors::Limits limits){
    return switch(bound){
        case .some(index):{pending_vm::prepare_with_limits(code,ref vec::at<BoundInput>(inputs,index).input,budget,limit,allowed,limits)}
        case .none:{
            var usize unused=0;let input_bytes::Snapshot empty=switch(input_bytes::snapshot(b"",0,0,ref mut unused)){
                case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(15,0)));}
            };
            pending_vm::prepare_with_limits(code,ref empty,budget,limit,allowed,limits)
        }
    };
}
fn u32 prepare_instance_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref vec::Vec<BoundInput> inputs,ref mut vec::Vec<Output> outputs,usize id,usize argument){
    let pending_cursors::Limits limits=switch(pending_cursors::decode_limits(argument)){
        case .ok(v):{v}case .err(_):{return failed(m,1);}
    };
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let Instance before=*vec::at<Instance>(v,ii);
    if(before.phase!=0){return failed(m,3);}
    let usize pi=switch(program_index(p,before.program,false)){case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}};
    let ref Program code=vec::at<Program>(p,pi);
    if(code.pins==0 || program_variants(code)!=1 || output_index(outputs,id).is_ok || before.output_owned || before.output_bytes!=0){
        return contain_execution_fault(m,p,v,outputs);
    }
    if(vec::len<output_programs::Program>(ref code.output)==0){return failed(m,1);}
    if(vec::len<Output>(outputs)>=vec::capacity<Output>(outputs)){return contain_execution_fault(m,p,v,outputs);}
    let ref output_programs::Program retained=vec::at<output_programs::Program>(ref code.output,0);
    let Option<usize> bound=switch(locate_output_input(inputs,ref before,output_programs::accepts_input(retained))){
        case .ok(index):{index}
        case .err(status):{
            if(status==14){return contain_execution_fault(m,p,v,outputs);}
            return failed(m,status);
        }
    };
    if(!payload_ledger_intact(m) || before.input_bytes>m.heap.current || before.input_bytes>m.heap.instance_limit){
        return contain_execution_fault(m,p,v,outputs);
    }
    let usize charge=switch(pending_bytes(code,before.output_limit,limits)){case .ok(v):{v}case .err(e):{return failed(m,e.status);}};
    if(charge>18446744073709551615-before.input_bytes){return failed(m,8);}
    let live::Plan ownership=switch(prepare_payload(m,before.input_bytes,before.input_bytes+charge,0)){
        case .ok(v):{v}case .err(s):{return failed(m,s);}
    };
    // Everything remains local until all allocations and entry preparation
    // succeed. Resource refusals leave the Ready Instance and its input intact.
    var vec::Vec<machines::Machine> saved=vec::empty<machines::Machine>();
    var output_programs::Execution slot=output_programs::vacant(before.fuel);
    if(unsafe{reserve_pending_slots_raw(ref mut saved as ptr mut void,ref mut slot as ptr mut void)}!=0){
        return failed(m,6);
    }
    let machines::Machine machine=switch(open_instance_machine(retained,inputs,bound,before.fuel,before.output_limit,before.output_allowed,limits)){
        case .ok(v):{v}case .err(e):{
            if(e.code.kind==15){return failed(m,6);}
            if(e.code.kind!=8){return contain_execution_fault(m,p,v,outputs);}
            m.error=Error{.status=4,.diagnostic=e};return 4;
        }
    };
    let machines::Meta state=machines::observe(ref machine);
    if(state.phase!=1 || state.stats.dispatched!=0){return contain_execution_fault(m,p,v,outputs);}
    assert(vec::push<machines::Machine>(ref mut saved,machine).is_ok);
    let Event event=Event{.kind=4,.value=0,.diagnostic=absent(),.remaining=state.remaining,.fuel_known=true};
    assert(vec::push<Output>(outputs,Output{.instance=id,.run=slot,.pending=saved,.host=vec::empty<host::Exchange>(),.values=vec::empty<value_invocations::Invocation>()}).is_ok);
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.phase=3;target.event=event;target.output_bytes=charge;target.output_owned=true;}
    commit_payload(m,ref ownership);m.event=event;return success(m,id);
}
fn u32 publish_output_run(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<Output> outputs,usize ii,output_programs::Execution run){
    let output_programs::Completion completed=output_programs::observe(ref run);
    let usize bytes=output_programs::heap_bytes(ref run);
    let Instance before=*vec::at<Instance>(v,ii);
    let usize id=before.id;
    // Keep consumed Fuel visible if publication itself fails.
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.event.remaining=completed.remaining;}
    if(bytes>616+before.output_limit || bytes>18446744073709551615-before.input_bytes){
        return contain_execution_fault(m,p,v,outputs);
    }
    let live::Plan ownership=switch(live::prepare(ref m.heap,before.input_bytes,before.input_bytes+bytes,0)){
        case .ok(v):{v}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    let Event event=Event{.kind=if(completed.success){1}else{2},.value=completed.value,
        .diagnostic=completed.diagnostic,.remaining=completed.remaining,.fuel_known=true};
    assert(vec::push<Output>(outputs,Output{.instance=id,.run=run,.pending=vec::empty<machines::Machine>(),.host=vec::empty<host::Exchange>(),.values=vec::empty<value_invocations::Invocation>()}).is_ok);
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.event=event;target.phase=2;target.output_bytes=bytes;target.output_owned=true;}
    commit_payload(m,ref ownership);
    m.event=event;return success(m,id);
}
// Typed projection enters this helper with disjoint owning fields, never a
// reconstructed VM. The preallocated publication slot receives a successful
// seal directly; popping terminal Machine state releases its private backing.
fn u32 step_output_owner(ref mut vec::Vec<machines::Machine> saved,ref mut output_programs::Completion completed,
    ref mut vec::Vec<pending_output::Published> published,ref output_programs::Program code,ref input_bytes::Snapshot input,usize quantum,usize deadline){
    if(quantum==0 || quantum>4096 || vec::len<machines::Machine>(saved)!=1 ||
        vec::len<pending_output::Published>(published)!=0 || vec::capacity<pending_output::Published>(published)<1){return 7;}
    var bool cleanup_failed=false;
    {
        let ref mut machines::Machine machine=vec::at_mut<machines::Machine>(saved,0);
        if(clock::expired(deadline) && !pending_vm::expire_pending_output(machine).is_ok){return 7;}
        let machines::Meta initial=machines::observe(machine);
        var machines::Meta progressed=if(initial.phase>=2){initial}else{switch(pending_vm::advance_pending_output(machine,code,input,quantum)){
            case .ok(v):{v}case .err(_):{return 7;}
        }};
        if(progressed.lifecycle.terminal==0 && clock::expired(deadline)){
            progressed=switch(pending_vm::expire_pending_output(machine)){case .ok(v):{v}case .err(_):{return 7;}};
        }
        if(progressed.phase==1){
            *completed=output_programs::pending_completion(progressed.remaining);return 0;
        }
        if(progressed.phase==2){discard pending_vm::seal_pending_output_into(machine,published);}
        let machines::Meta finished=machines::observe(machine);
        if(finished.phase==1){*completed=output_programs::pending_completion(finished.remaining);return 0;}
        // A refused seal can leave the machine ready to publish. Only an
        // actual sealed owner can authorize a successful Engine event.
        if(finished.phase==2 && vec::len<pending_output::Published>(published)!=1){return 7;}
        cleanup_failed=finished.lifecycle.cleanup_failed;
        if(finished.phase==2 && clock::expired(deadline)){
            // The sealed owner is still private. Drop it before Engine publication.
            let Option<pending_output::Published> discarded=vec::pop<pending_output::Published>(published);
            *completed=output_programs::resumed_completion(code,published,false,0,finished.remaining,
                errors::absent(errors::deadline_kind(),0),0);
        }else if(finished.phase==4){*completed=output_programs::cancelled_completion(finished.remaining);}
        else{if(finished.phase!=2 && finished.phase!=3){return 7;};
        *completed=output_programs::resumed_completion(code,published,finished.phase==2,finished.value,
            finished.remaining,finished.failure,pending_vm::pending_staged_emits(machine));}
    }
    {let Option<machines::Machine> disposed=vec::pop<machines::Machine>(saved);}
    return if(cleanup_failed){14}else{0};
}
fn vec::Vec<machines::Machine> compact_pending_storage(vec::Vec<machines::Machine> saved){
    if(vec::len<machines::Machine>(ref saved)!=0){return saved;}return vec::empty<machines::Machine>();
}
// Keep the reserved slot across yields and the sealed owner across successful completion.
fn vec::Vec<pending_output::Published> compact_cancelled_storage(vec::Vec<pending_output::Published> saved,bool terminal){
    if(terminal && vec::len<pending_output::Published>(ref saved)==0){return vec::empty<pending_output::Published>();}
    return saved;
}
fn u32 cancel_output_owner(ref mut vec::Vec<machines::Machine> saved,usize deadline){
    if(vec::len<machines::Machine>(saved)!=1){return 7;}
    let ref mut machines::Machine machine=vec::at_mut<machines::Machine>(saved,0);
    if(clock::expired(deadline) && !pending_vm::expire_pending_output(machine).is_ok){return 7;}
    return switch(pending_vm::cancel_pending_output(machine)){
        case .ok(v):{if(v.phase==1){12}else if(v.phase==3 || v.lifecycle.cleanup_failed){13}else{0}}case .err(_):{7}
    };
}
fn u32 prepare_value_inner(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref mut vec::Vec<Output> owners,usize id,usize bytes,usize deadline,bool has_input,ref u8[] input){
    if(m.configured || bytes==0 || bytes>m.heap.instance_limit){return failed(m,1);}
    let usize ii=switch(instance_index(instances,id)){case .ok(i):{i}case .err(s):{return failed(m,s);}};
    let Instance before=*vec::at<Instance>(instances,ii);
    if(before.phase!=0){return failed(m,3);}
    let usize pi=switch(program_index(programs,before.program,false)){
        case .ok(i):{i}case .err(_):{return contain_execution_fault(m,programs,instances,owners);}
    };
    let ref Program program=vec::at<Program>(programs,pi);
    if(!value_programs::present(ref program.values) || before.input_bound ||
        value_programs::accepts_input(ref program.values)!=has_input){return failed(m,1);}
    if(input.len>input_bytes::hard_limit()){return failed(m,8);}
    if(program.pins==0 || program_variants(program)!=1 || before.output_owned ||
        before.output_bytes!=0 || output_index(owners,id).is_ok || !instance_payload_intact(m,ref before) ||
        vec::len<Output>(owners)>=vec::capacity<Output>(owners)){
        return contain_execution_fault(m,programs,instances,owners);
    }
    let usize fixed=program.execution_scratch;
    if(bytes>18446744073709551615-fixed){return failed(m,8);}
    let value_growth::Limits limits=value_growth::Limits{.object=bytes,.instance=bytes,.engine=bytes};
    let usize charge=fixed+bytes;
    var bool cleanup_failed=false;
    let Result<usize,u32> staged=prepare_value_owner(m,owners,ref program.values,id,before.fuel,limits,65536,charge,deadline,has_input,input,ref mut cleanup_failed);
    switch(staged){case .ok(_):{}case .err(status):{
        if(cleanup_failed){poison_children(m,programs,instances,owners);}
        return status;
    }};
    let ref mut Instance target=vec::at_mut<Instance>(instances,ii);
    target.phase=6;target.event=m.event;target.output_bytes=charge;target.output_owned=true;target.deadline=deadline;
    return success(m,id);
}

fn bool value_poisoned(ref value_invocations::Outcome outcome){
    return outcome.cleanup_failed || outcome.phase==4 || (outcome.phase==2 && outcome.error.kind==5);
}
fn Event value_event(ref Program program,ref value_invocations::Outcome outcome,usize remaining){
    let u8 kind=if(outcome.phase==0 || (outcome.phase==1 && outcome.stopping)){4}
        else if(outcome.phase==1){1}else if(outcome.phase==3){3}else{2};
    let bool poisoned=value_poisoned(outcome);
    let diagnostics::Error diagnostic=if(outcome.phase==2 && outcome.error.kind!=5){
        let sources::Span span=if(outcome.error.location==0){host_program::offset_span(ref program.entry.source_map,outcome.error.offset)}
            else{sources::no_source()};
        diagnostics::Error{.code=outcome.error,.at=span}
    }
        else if(kind==2 && poisoned){diagnostics::absent(errors::absent(errors::engine_poisoned_kind(),0))}
        else{absent()};
    return Event{.kind=kind,.value=if(kind==1){outcome.value}else{0},.diagnostic=diagnostic,.remaining=remaining,.fuel_known=true};
}

// The SDK supplies private bounded storage. No host callback or borrowed
// Program data can escape this admission.
@link_name("bc_runtime_engine_store_batch_event")
@ffi_borrow(batch) @ffi_borrow(event)
unsafe extern C fn u32 store_batch_event_raw(ptr mut void batch,usize index,ptr void event,usize fuel,usize peak);

fn u32 prepare_policy_value_inner(ref mut Meta m,ref mut vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref mut vec::Vec<Output> owners,ref policy::Policy ceiling,ref run_config::RunConfig run,
    usize code,usize mode,ref u8[] input,ptr mut void batch){
    // Modes 6 and 7 carry a contiguous i32 or i64 batch respectively.
    let bool grouped=mode==6 || mode==7;
    let bool synchronous=grouped || mode==4 || mode==5;
    let usize selected=if(grouped){mode-4}else if(synchronous){mode-2}else{mode};
    if(!run_config::narrowed_to(run,ceiling) || run_config::requires_count(run)!=0 || run_config::grants_count(run)!=0){return failed(m,5);}
    let usize width=if(selected==2){4}else{8};
    if(grouped){
        if(input.len==0 || input.len>64*width || input.len%width!=0){return failed(m,1);}
    }else if(selected>3 || (selected==0 && input.len!=0) || (selected>=2 && input.len!=width)){return failed(m,1);}
    let usize pi=switch(program_index(programs,code,true)){case .ok(i):{i}case .err(s):{return failed(m,s);}};
    let ref Program program=vec::at<Program>(programs,pi);
    if(program_variants(program)!=1){return contain_execution_fault(m,programs,instances,owners);}
    let ref EntryBinding binding=ref program.entry;
    let ref u8[] scope=if(binding.scope_len==0){b"main"}else{ref binding.scope[..binding.scope_len]};
    let ref u8[] function=if(binding.function_len==0){b"main"}else{ref binding.function[..binding.function_len]};
    if(!bytes::equal(scope,run_config::module_name(run)) || !bytes::equal(function,run_config::function_name(run))){return failed(m,5);}
    let bool has_input=selected==1;
    let u8 kind=if(selected==2){1}else if(selected==3){9}else{0};
    let bool scalar=kind!=0;
    if(!value_programs::present(ref program.values) || value_programs::scalar_kind(ref program.values)!=kind ||
        value_programs::accepts_input(ref program.values)!=has_input){return failed(m,1);}
    let policy_limits::RunLimits run_limits=run_config::run_limits(run);
    // These fixed pools have no runtime-selected table caps.
    if(run_limits.fuel>m.limits.fuel || (has_input && input.len>run_limits.input_bytes) ||
        run_limits.call_frames<32 || (!scalar && (run_limits.owner_entries<32 || run_limits.descriptor_entries<48)) ||
        vec::len<Instance>(instances)>=m.limits.instances || m.next==0){return failed(m,8);}
    if(!payload_ledger_intact(m) || vec::len<Instance>(instances)>=vec::capacity<Instance>(instances) ||
        vec::len<Output>(owners)>=vec::capacity<Output>(owners)){
        return contain_execution_fault(m,programs,instances,owners);
    }
    let usize deadline=switch(deadline_after(run_limits.deadline_ms)){case .ok(v):{v}case .err(e):{return failed(m,e.status);}};
    let usize fixed=program.execution_scratch;
    if(fixed>=run_limits.memory_bytes){return failed(m,8);}
    let usize heap=run_limits.memory_bytes-fixed;
    let usize arena=if(run_limits.object_bytes<65536){run_limits.object_bytes}else{65536};
    let value_growth::Limits limits=value_growth::Limits{.object=run_limits.object_bytes,.instance=heap,.engine=heap};
    let usize id=m.next;
    let usize charge=run_limits.memory_bytes;
    // A single admission holds the immutable Program and one live payload
    // reservation across serial rows. Each row gets a new register bank,
    // deadline and Fuel. No guest state survives a terminal event.
    if(synchronous && value_invocations::immediate_leaf(ref program.values)){
        if(value_deadline_reached(deadline)){return value_prepare_timeout(m);}
        let live::Plan plan=switch(prepare_payload(m,0,charge,0)){
            case .ok(v):{v}case .err(s):{return failed(m,s);}
        };
        commit_payload(m,ref plan);
        var usize offset=0;
        var usize until=deadline;
        while(offset<input.len){
            if(offset!=0){
                until=switch(deadline_after(run_limits.deadline_ms)){
                    case .ok(v):{v}case .err(e):{release_payload(m,charge);return failed(m,e.status);}
                };
            }
            var usize remaining=run_limits.fuel;
            let value_invocations::Outcome outcome=value_invocations::evaluate_leaf(ref program.values,input[offset..offset+width],
                run_limits.fuel,until,ref mut remaining);
            let Event event=value_event(program,ref outcome,remaining);
            if(value_poisoned(ref outcome)){
                release_payload(m,charge);
                poison_children(m,programs,instances,owners);
                m.event=event;
                return if(grouped){failed(m,14)}else{success(m,0)};
            }
            if(grouped){
                if(unsafe{store_batch_event_raw(batch,offset/width,ref event as ptr void,run_limits.fuel,charge)}!=0){
                    release_payload(m,charge);
                    return contain_execution_fault(m,programs,instances,owners);
                }
            }else{m.event=event;}
            offset+=width;
        }
        release_payload(m,charge);
        return success(m,0);
    }
    // No rows staged means the SDK must use the regular synchronous VM.
    if(grouped){return success(m,0);}
    var bool cleanup_failed=false;
    let Result<usize,u32> staged=prepare_value_owner(m,owners,ref program.values,id,run_limits.fuel,limits,arena,
        charge,deadline,has_input,input,ref mut cleanup_failed);
    switch(staged){case .ok(_):{}case .err(status):{
        if(cleanup_failed){poison_children(m,programs,instances,owners);}
        return status;
    }};
    assert(vec::push<Instance>(instances,Instance{.id=id,.program=code,.fuel=run_limits.fuel,.phase=6,.output_owned=true,
        .event=m.event,.output_limit=0,.output_allowed=false,.input_bound=false,.input_bytes=0,.output_bytes=charge,
        .host_terminal=host::empty_scalar_event(),.deadline=deadline}).is_ok);
    let ref mut Program target=vec::at_mut<Program>(programs,pi);
    target.pins+=1;advance(m);return success(m,id);
}

fn u32 value_reservation_error(ref mut Meta m,errors::Error e){
    m.error=Error{.status=8,.diagnostic=diagnostics::absent(e)};return 8;
}
@link_name("bc_runtime_engine_reserve_invocation")
@ffi_borrow(storage)
unsafe extern C fn u32 reserve_invocation_raw(ptr mut void storage);
fn Result<usize,u32> prepare_value_owner(ref mut Meta m,ref mut vec::Vec<Output> owners,
    ref value_programs::Program program,usize id,usize fuel,value_growth::Limits limits,usize array_limit,
    usize charge,usize deadline,bool has_input,ref u8[] input,ref mut bool cleanup_failed){
    if(value_deadline_reached(deadline)){return .err(value_prepare_timeout(m));}
    let Option<usize> input_length=if(has_input){.some(input.len)}else{.none};
    var value_invocations::Preparation setup=switch(value_invocations::plan_entry(program,fuel,array_limit,limits,input_length)){
        case .ok(v):{v}case .err(e):{return .err(value_reservation_error(m,e));}
    };
    let live::Plan plan=switch(prepare_payload(m,0,charge,0)){
        case .ok(v):{v}case .err(s):{return .err(failed(m,s));}
    };
    switch(value_invocations::admit_entry(program,ref mut setup)){
        case .ok(_):{}case .err(e):{m.error=Error{.status=4,.diagnostic=diagnostics::absent(errors::absent(e.kind,0))};return .err(4);}
    };
    if(value_deadline_reached(deadline)){return .err(value_prepare_timeout(m));}
    var vec::Vec<value_invocations::Invocation> saved=vec::empty<value_invocations::Invocation>();
    // One Output pins exactly one invocation. Keep the existing admission
    // ceiling, but avoid the SDK vector's eight-element initial allocation.
    if(unsafe{reserve_invocation_raw(ref mut saved as ptr mut void)}!=0){return .err(failed(m,6));}
    let value_invocations::Invocation invocation=switch(value_invocations::prepare_entry(program,setup,input,deadline,cleanup_failed)){
        case .ok(v):{v}case .err(e):{
            if(e.kind==15){return .err(failed(m,6));}
            m.error=Error{.status=4,.diagnostic=diagnostics::absent(e)};return .err(4);
        }
    };
    let usize remaining=value_invocations::observe(ref invocation).remaining;
    assert(vec::push<value_invocations::Invocation>(ref mut saved,invocation).is_ok);
    assert(vec::push<Output>(owners,Output{.instance=id,.run=output_programs::vacant(0),
        .pending=vec::empty<machines::Machine>(),.host=vec::empty<host::Exchange>(),.values=saved}).is_ok);
    commit_payload(m,ref plan);
    m.event=Event{.kind=4,.value=0,.diagnostic=absent(),.remaining=remaining,.fuel_known=true};
    return .ok(remaining);
}

fn bool value_deadline_reached(usize deadline){return deadline!=0 && clock::expired(deadline);}
fn diagnostics::Error value_timeout(){return diagnostics::absent(errors::absent(errors::deadline_kind(),0));}
fn u32 value_prepare_timeout(ref mut Meta m){m.error=Error{.status=4,.diagnostic=value_timeout()};return 4;}

fn u32 drive_value_inner(ref mut Meta m,ref vec::Vec<Program> programs,ref mut vec::Vec<Instance> instances,
    ref mut vec::Vec<Output> owners,ref mut vec::Vec<Output> scratch,usize ii,usize quantum){
    let Instance before=*vec::at<Instance>(instances,ii);
    let usize id=before.id;
    let usize pi=switch(program_index(programs,before.program,false)){
        case .ok(v):{v}case .err(_):{return contain_execution_fault(m,programs,instances,owners);}
    };
    let usize oi=switch(output_index(owners,id)){
        case .ok(v):{v}case .err(_):{return contain_execution_fault(m,programs,instances,owners);}
    };
    let ref Program program=vec::at<Program>(programs,pi);
    if(program.pins==0 || !value_programs::present(ref program.values) || !before.output_owned ||
        !instance_payload_intact(m,ref before) || vec::len<Output>(scratch)!=0 ||
        vec::capacity<Output>(scratch)<vec::len<Output>(owners)-oi-1 ||
        vec::len<value_invocations::Invocation>(ref vec::at<Output>(owners,oi).values)!=1){
        return contain_execution_fault(m,programs,instances,owners);
    }
    var usize remaining=before.event.remaining;
    var value_invocations::Outcome outcome=value_invocations::Outcome{.phase=4,.cleanup_failed=false,.stopping=false,.value=0,.error=errors::make(5,0)};
    {
        let ref mut Output owner=vec::at_mut<Output>(owners,oi);
        let ref value_programs::Program retained=ref program.values;
        unsafe{drive_values_raw(owner as ptr mut void,retained as ptr void,quantum,before.deadline,
            ref mut outcome as ptr mut void,ref mut remaining as ptr mut usize);};
    }
    let Event event=value_event(program,ref outcome,remaining);
    let u8 kind=event.kind;
    let bool poisoned=value_poisoned(ref outcome);
    let bool finished=!outcome.stopping && kind!=4;
    if(finished){
        remove_output_at(owners,oi);
        release_payload(m,before.output_bytes);
    }
    {let ref mut Instance target=vec::at_mut<Instance>(instances,ii);
        target.event=event;
        if(finished){target.phase=2;target.output_bytes=0;target.output_owned=false;}
        else if(outcome.stopping){target.phase=7;}
    }
    if(poisoned){poison_children(m,programs,instances,owners);}
    m.event=if(outcome.stopping){pending_value_cleanup(remaining)}else{event};return success(m,id);
}
fn Event pending_value_cleanup(usize remaining){
    return Event{.kind=4,.value=0,.diagnostic=absent(),.remaining=remaining,.fuel_known=true};
}
fn u32 step_instance_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref vec::Vec<BoundInput> inputs,ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> scratch,usize id,usize quantum){
    if(quantum==0 || quantum>4096){return failed(m,1);}
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let Instance before=*vec::at<Instance>(v,ii);
    if(before.phase==2){return failed(m,11);}
    if(before.phase==4){return drive_host(m,p,v,outputs,scratch,ii,0,quantum,0,0,0,b"",0);}
    if(before.phase==6 || before.phase==7){return drive_value_inner(m,p,v,outputs,scratch,ii,quantum);}
    if(before.phase!=3){return failed(m,3);}
    let usize pi=switch(program_index(p,before.program,false)){case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}};
    let ref Program code=vec::at<Program>(p,pi);
    if(code.pins==0 || vec::len<output_programs::Program>(ref code.output)!=1){return contain_execution_fault(m,p,v,outputs);}
    let ref output_programs::Program retained=vec::at<output_programs::Program>(ref code.output,0);
    let usize oi=switch(output_index(outputs,id)){case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}};
    if(!instance_payload_intact(m,ref before)){return contain_execution_fault(m,p,v,outputs);}
    let Option<usize> bound=switch(locate_output_input(inputs,ref before,output_programs::accepts_input(retained))){
        case .ok(index):{index}
        case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    var u32 status=0;
    switch(bound){
        case .some(i):{
            let ref input_bytes::Snapshot input=ref vec::at<BoundInput>(inputs,i).input;
            let ref mut Output saved=vec::at_mut<Output>(outputs,oi);
            status=unsafe{step_output_raw(saved as ptr mut void,retained as ptr void,input as ptr void,quantum,before.deadline)};
        }
        case .none:{
            var usize unused=0;let input_bytes::Snapshot empty=switch(input_bytes::snapshot(b"",0,0,ref mut unused)){
                case .ok(v):{v}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
            };
            let ref mut Output saved=vec::at_mut<Output>(outputs,oi);
            status=unsafe{step_output_raw(saved as ptr mut void,retained as ptr void,ref empty as ptr void,quantum,before.deadline)};
        }
    };
    if(status!=0 && status!=14){return contain_execution_fault(m,p,v,outputs);}
    let ref Output saved=vec::at<Output>(outputs,oi);
    let bool pending=vec::len<machines::Machine>(ref saved.pending)==1;
    let output_programs::Completion completed=output_programs::observe(ref saved.run);
    let usize bytes=if(pending){before.output_bytes}else{output_programs::heap_bytes(ref saved.run)};
    if(bytes>before.output_bytes){return contain_execution_fault(m,p,v,outputs);}
    let live::Plan ownership=switch(live::prepare(ref m.heap,before.input_bytes+before.output_bytes,before.input_bytes+bytes,0)){
        case .ok(v):{v}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    let Event event=Event{.kind=if(pending){4}else if(completed.cancelled){3}else{if(completed.success){1}else{2}},.value=completed.value,
        .diagnostic=completed.diagnostic,.remaining=completed.remaining,.fuel_known=true};
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.phase=if(pending){3}else{2};target.event=event;target.output_bytes=bytes;}
    commit_payload(m,ref ownership);
    if(status==14){poison_children(m,p,v,outputs);}
    m.event=event;return success(m,id);
}
fn u32 execute_input_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref vec::Vec<Output> outputs,ref Program code,usize ii,ref input_bytes::Snapshot input){
    let Instance current=*vec::at<Instance>(v,ii);
    let u32 memory_status=reserve_execution(m,p,v,outputs,code,ref current);if(memory_status!=0){return memory_status;}
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.phase=1;}
    let input_programs::Completion completion=input_programs::complete(vec::at<input_programs::Program>(ref code.input,0),input,current.fuel);
    let Event event=Event{.kind=if(completion.success){1}else{2},.value=completion.value,
        .diagnostic=completion.diagnostic,.remaining=completion.remaining,.fuel_known=true};
    {let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.event=event;target.phase=2;}
    m.event=event;return success(m,current.id);
}
fn u32 execute_borrowed_input_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref vec::Vec<BoundInput> inputs,usize id,ref input_bytes::Snapshot input,ref vec::Vec<Output> outputs){
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let ref Instance current=vec::at<Instance>(v,ii);
    if(current.phase==1){return failed(m,3);}if(current.phase==2){return failed(m,11);}
    let bool bound=input_index(inputs,id).is_ok;
    if(bound!=current.input_bound){return contain_execution_fault(m,p,v,outputs);}
    if(bound){return failed(m,1);}
    let usize pi=switch(program_index(p,current.program,false)){
        case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}
    };
    let ref Program code=vec::at<Program>(p,pi);
    if(code.pins==0 || program_variants(code)!=1){return contain_execution_fault(m,p,v,outputs);}
    if(vec::len<input_programs::Program>(ref code.input)!=1){return failed(m,1);}
    return execute_input_inner(m,p,v,outputs,code,ii,input);
}
fn u32 observe_inner(ref mut Meta m,ref vec::Vec<Instance> v,usize id){
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let ref Instance item=vec::at<Instance>(v,ii);
    m.event=if(item.phase==7){pending_value_cleanup(item.event.remaining)}else{item.event};
    return success(m,id);
}
fn u32 cancel_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,ref vec::Vec<BoundInput> inputs,ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> scratch,usize id){
    let usize ii=switch(instance_index(v,id)){case .ok(x):{x}case .err(s):{return failed(m,s);}};
    let Instance before=*vec::at<Instance>(v,ii);
    if(before.phase==4){return drive_host(m,p,v,outputs,scratch,ii,1,1,0,0,0,b"",0);}
    if(before.phase==6 || before.phase==7){return drive_value_inner(m,p,v,outputs,scratch,ii,0);}
    if(before.phase==3){
        let usize oi=switch(output_index(outputs,id)){case .ok(x):{x}case .err(_):{return contain_execution_fault(m,p,v,outputs);}};
        if(!instance_payload_intact(m,ref before)){return contain_execution_fault(m,p,v,outputs);}
        // Drain canonical private metadata and discard any staged prefix before
        // releasing its sole owner; no guest effects are replayed or rolled back.
        var u32 status=0;
        {let ref mut Output saved=vec::at_mut<Output>(outputs,oi);status=unsafe{cancel_output_raw(saved as ptr mut void,before.deadline)};}
        if(status==12){m.event=before.event;return success(m,id);}
        // A prior failure wins. Finalize it through the same Program diagnostic
        // and retained-output path as step, even if the caller repeats cancel.
        if(status==13){return step_instance_inner(m,p,v,inputs,outputs,scratch,id,1);}
        if(status!=0){return contain_execution_fault(m,p,v,outputs);}
        remove_output_at(outputs,oi);
        release_payload(m,before.output_bytes);
        let ref mut Instance target=vec::at_mut<Instance>(v,ii);target.output_bytes=0;target.output_owned=false;
        target.event=Event{.kind=3,.value=0,.diagnostic=absent(),.remaining=before.event.remaining,.fuel_known=true};target.phase=2;
    }
    let ref mut Instance target=vec::at_mut<Instance>(v,ii);
    if(target.phase==1){return failed(m,3);}if(target.phase==0){target.event=Event{.kind=3,.value=0,.diagnostic=absent(),.remaining=target.fuel,.fuel_known=true};target.phase=2;}
    m.event=target.event;return success(m,id);
}
fn u32 inspect_inner(ref mut Meta m,ref vec::Vec<Program> p,ref vec::Vec<Instance> v){
    var usize pins=0;var usize i=0;while(i<vec::len<Program>(p)){pins+=vec::at<Program>(p,i).pins;i+=1;}
    m.snapshot=Snapshot{.programs=vec::len<Program>(p),.instances=vec::len<Instance>(v),.pins=pins,.closed=m.closed};return success(m,0);
}
fn u32 close_inner(ref mut Meta m,ref vec::Vec<Program> p,ref vec::Vec<Instance> v,ref vec::Vec<BoundInput> inputs,ref vec::Vec<Output> outputs){
    if(m.programs.compile_source!=0){return failed(m,3);}
    if(vec::len<Program>(p)!=0 || vec::len<Instance>(v)!=0 || vec::len<BoundInput>(inputs)!=0 || vec::len<Output>(outputs)!=0){return failed(m,3);}
    let usize bytes=control::observe(ref m.control).reserved;
    assert(control::release(ref mut m.control,bytes).is_ok);assert(control::close(ref mut m.control).is_ok);
    assert(live::close(ref mut m.heap).is_ok);assert(memory::close(ref mut m.programs).is_ok);m.closed=true;return success(m,0);
}
fn u32 claim_host_inner(ref mut Meta m,ref vec::Vec<Program> p,ref mut vec::Vec<Instance> v,
    ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> scratch,usize instance,usize request){
    let usize ii=switch(instance_index(v,instance)){case .ok(i):{i}case .err(s):{return failed(m,s);}};
    if(vec::at<Instance>(v,ii).phase!=4){return failed(m,11);}
    return drive_host(m,p,v,outputs,scratch,ii,3,0,instance,request,0,b"",0);
}

fn u32 reserve_control_inner(ref mut Meta m,usize bytes){
    var control::Budget updated=m.control;
    if(!control::reserve(ref mut updated,bytes).is_ok ||
        !memory::reserve_control(ref mut m.programs,bytes).is_ok){return failed(m,8);}
    m.control=updated;
    return success(m,0);
}
fn u32 release_control_inner(ref mut Meta m,usize bytes){
    assert(control::release(ref mut m.control,bytes).is_ok);
    assert(memory::release_control(ref mut m.programs,bytes).is_ok);
    return success(m,0);
}
fn u32 dispatch_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Program> scratch,
    ref mut vec::Vec<Instance> v,ref mut vec::Vec<BoundInput> inputs,ref mut vec::Vec<BoundInput> input_scratch,
    ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> output_scratch,u32 operation,usize id,usize argument,usize deadline,ref u8[] input){
    if(operation==1){return instance_inner(m,p,v,id,argument);}
    if(operation==2){return release_inner(m,p,scratch,v,outputs,id);}
    if(operation==3){return destroy_instance_inner(m,p,scratch,v,inputs,input_scratch,outputs,output_scratch,id);}
    if(operation==4){return close_inner(m,p,v,inputs,outputs);}
    if(operation==5){return execute_inner(m,p,v,inputs,outputs,id);}
    if(operation==6){return observe_inner(m,v,id);}
    if(operation==7){return cancel_inner(m,p,v,inputs,outputs,output_scratch,id);}
    if(operation==8){return inspect_inner(m,p,v);}
    if(operation==9){return prepare_instance_inner(m,p,v,inputs,outputs,id,argument);}
    if(operation==10){return step_instance_inner(m,p,v,inputs,outputs,output_scratch,id,argument);}
    if(operation==11){return claim_host_inner(m,p,v,outputs,output_scratch,id,argument);}
    if(operation==12){return reserve_control_inner(m,argument);}
    if(operation==13){return release_control_inner(m,argument);}
    if(operation==14 || operation==15){return prepare_value_inner(m,p,v,outputs,id,argument,deadline,operation==15,input);}
    if(operation==16){return if(memory::record_working_peak(ref mut m.programs,argument).is_ok){0}else{7};}
    return failed(m,1);
}
// After the last epoch, only bounded owner maintenance may run, under the
// native guard for its entire duration. It never issues/reuses an epoch or runs
// compilation/guest code; existing results and owning teardown remain available.
fn u32 maintenance_inner(ref mut Meta m,ref mut vec::Vec<Program> p,ref mut vec::Vec<Program> scratch,
    ref mut vec::Vec<Instance> v,ref mut vec::Vec<BoundInput> inputs,ref mut vec::Vec<BoundInput> input_scratch,
    ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> output_scratch,ref mut vec::Vec<CompileWork> jobs,
    ref mut vec::Vec<entries::Entry> selected,ref mut vec::Vec<input_entries::InputEntry> input,
    ref mut vec::Vec<programs::Lowered> candidate,ref mut vec::Vec<output_programs::Program> staging,usize thread,usize lifetime,u32 operation,usize id,usize argument){
    if(m.thread!=thread || m.lifetime!=lifetime || thread==0 || lifetime==0){return 10;}
    if(m.active!=0){return 3;}if(m.closed){return failed(m,2);}
    if(m.admission!=0 && !m.poisoned){return failed(m,7);}
    if(operation!=2 && operation!=3 && operation!=4 && operation!=6 && operation!=7 && operation!=8 && operation!=13){
        let u32 unavailable=if(m.poisoned){14}else{8};return failed(m,unavailable);
    }
    let u32 status=dispatch_inner(m,p,scratch,v,inputs,input_scratch,outputs,output_scratch,operation,id,argument,0,b"");
    settle_poisoned_compile(m,jobs,selected,input,candidate,staging);
    return status;
}
fn vec::Vec<Program> reset_program_storage(vec::Vec<Program> v){assert(vec::len<Program>(ref v)==0);return vec::empty<Program>();}
fn vec::Vec<Instance> reset_instance_storage(vec::Vec<Instance> v){assert(vec::len<Instance>(ref v)==0);return vec::empty<Instance>();}
fn vec::Vec<BoundInput> reset_input_storage(vec::Vec<BoundInput> v){assert(vec::len<BoundInput>(ref v)==0);return vec::empty<BoundInput>();}
fn vec::Vec<Output> reset_output_storage(vec::Vec<Output> v){assert(vec::len<Output>(ref v)==0);return vec::empty<Output>();}
fn vec::Vec<policy::Policy> reset_policy_storage(vec::Vec<policy::Policy> owned){return vec::empty<policy::Policy>();}
// Only the dedicated transport fixture calls this helper-retention root. The
// marker calls identify typed definitions; they publish nothing or run guests.
fn usize output_identity(ref Output o){return o.instance;}
fn Result<modules::Index,u8> layout_index(ref u8[] source){
    var sources::Builder b=switch(sources::builder(4096,4096)){case .ok(v):{v}case .err(_):{return .err(1);}};
    if(!sources::add(ref mut b,b"layout",source).is_ok){return .err(2);}
    let sources::Snapshot snapshot=switch(sources::freeze(ref b)){case .ok(v):{v}case .err(_):{return .err(3);}};
    return switch(modules::build(snapshot)){case .ok(v):{.ok(v)}case .err(_):{.err(4)}};
}
// Keep layout witnesses in separate calls: their large compiler temporaries
// must not overlap the native initialization witness on the default stack.
fn void retain_output_bindings(ref mut Meta m,ref input_bytes::Snapshot snapshot){
    let modules::Index index=switch(layout_index(b"module layout;pub fn i32 main(){return 0;}")){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let entries::Entry entry=switch(entries::select_i32(index,b"layout",b"main")){case .ok(v):{v}case .err(_):{assert(false);return;}};
    unsafe{binding_raw(19)};discard entry_heap(ref entry);
    retain_compile_literal_binding(m,ref entry);
    let output_programs::Program kept=switch(output_programs::compile(entry,65536)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    pending_vm::retain_bindings(ref kept,snapshot);
    var vec::Vec<machines::Machine> saved=vec::empty<machines::Machine>();
    var vec::Vec<pending_output::Published> published=vec::empty<pending_output::Published>();
    var output_programs::Completion completed=output_programs::pending_completion(0);
    unsafe{binding_raw(31)};discard step_output_owner(ref mut saved,ref mut completed,ref mut published,ref kept,snapshot,0,0);
    unsafe{binding_raw(33)};discard cancel_output_owner(ref mut saved,0);
    unsafe{binding_raw(32)};let vec::Vec<machines::Machine> compacted=compact_pending_storage(saved);
    unsafe{binding_raw(36)};let vec::Vec<pending_output::Published> cleared=compact_cancelled_storage(published,false);
}
fn void retain_input_binding(){
    let modules::Index index=switch(layout_index(b"module layout;pub fn i32 main(ref u8[] data){return 0;}")){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let input_entries::InputEntry entry=switch(input_entries::select_i32_input(index,b"layout",b"main")){case .ok(v):{v}case .err(_):{assert(false);return;}};
    unsafe{binding_raw(20)};discard input_entry_heap(ref entry);
    input_programs::retain_proof_binding();
}
fn void retain_compile_literal_binding(ref mut Meta m,ref entries::Entry entry){
    let source_work::State source=source_work::begin(true);
    var literal_work::State literals=literal_work::empty();
    var images::Builder builder=images::full_builder();
    var signature_scan::State signatures=signature_scan::indexed(0,false);
    var metadata_budget::State meter=metadata_budget::empty();
    let ref modules::Index index=entries::index(entry);
    unsafe{binding_raw(48)};discard advance_compile_literals_inner(m,index,ref source,ref mut literals,
        ref mut builder,ref mut signatures,ref mut meter,true);
    retain_compile_body_binding(m,entry,ref source,ref literals);
    programs::retain_proof_binding(entry);
    output_programs::retain_proof_bindings(modules::snapshot(index));
}
fn void retain_compile_body_binding(ref mut Meta m,ref entries::Entry entry,ref source_work::State source,ref literal_work::State literals){
    var signature_scan::State signatures=signature_scan::indexed(0,false);
    var compile_ir::Program code=compile_ir::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    var compiler::BodyProgress progress=compiler::begin_module_bodies();
    var lexer::State token=lexer::empty();var locals::Table names=locals::empty();
    var loops::State flow=loops::empty();var body_work::State cursor=body_work::begin(0,false);
    var expression_work::Bank bank=expression_work::empty_bank();
    var record_work::Declaration record=record_work::declaration(0,0,0);
    var metadata_budget::State meter=metadata_budget::empty();
    let ref modules::Index index=entries::index(entry);
    var usize fuel=metadata_budget::unlimited();
    var compiler::ConditionalArgument conditional=compiler::empty_conditional_argument(ref names);
    var semantic_work::State conditional_child=semantic_work::begin(lexer::empty(),0,0,59,0);
    var expression_work::Bank conditional_bank=expression_work::empty_bank();
    var record_work::Declaration conditional_record=record_work::declaration(0,0,0);
    var body_work::State conditional_control=body_work::statement(0);
    retain_nested_compile_binding(ref mut token,ref mut code,ref signatures,ref mut flow,ref mut progress,
        ref mut conditional,ref mut conditional_child,ref mut conditional_bank,ref mut conditional_record,ref mut conditional_control,ref mut meter);
    retain_body_advance_binding(m,index,source,literals,ref mut signatures,ref mut code,
        ref mut progress,ref mut token,ref mut names,ref mut flow,ref mut cursor,ref mut bank,ref mut record,ref mut conditional,
        ref mut conditional_child,ref mut conditional_bank,ref mut conditional_record,ref mut conditional_control,ref mut meter,ref mut fuel);
}
// Keep field scratch outside the nested-record witness's live stack frames.
fn void retain_body_advance_binding(ref mut Meta m,ref modules::Index index,ref source_work::State source,
    ref literal_work::State literals,ref mut signature_scan::State signatures,ref mut compile_ir::Program code,
    ref mut compiler::BodyProgress progress,ref mut lexer::State token,ref mut locals::Table names,
    ref mut loops::State flow,ref mut body_work::State cursor,ref mut expression_work::Bank bank,ref mut record_work::Declaration record,
    ref mut compiler::ConditionalArgument conditional,ref mut semantic_work::State conditional_child,
    ref mut expression_work::Bank conditional_bank,ref mut record_work::Declaration conditional_record,
    ref mut body_work::State conditional_control,ref mut metadata_budget::State meter,ref mut usize fuel){
    var vec::Vec<compiler::ConditionalSlot> levels=vec::empty<compiler::ConditionalSlot>();
    var usize bytes=0;
    var usize cleared=0;
    var compiler::FieldAssignment field=compiler::empty_field_assignment();
    unsafe{binding_raw(49)};discard advance_compile_body_inner(m,index,source,false,false,literals,signatures,code,
        progress,token,names,flow,cursor,bank,record,conditional,conditional_child,conditional_bank,conditional_record,
        conditional_control,meter,0,fuel,ref mut levels,ref mut bytes,0,0,ref mut field,ref mut cleared);
}
fn void retain_nested_compile_binding(ref mut lexer::State token,ref mut compile_ir::Program code,
    ref signature_scan::State signatures,ref mut loops::State flow,ref mut compiler::BodyProgress progress,
    ref mut compiler::ConditionalArgument condition,ref mut semantic_work::State child,ref mut expression_work::Bank bank,
    ref mut record_work::Declaration record,ref mut body_work::State control,ref mut metadata_budget::State meter){
    var errors::Error failure=errors::absent(5,0);
    var usize fuel=0;
    unsafe{binding_raw(66)};discard compiler::advance_nested_record_inner(b"",token,ref mut code.body,
        ref signatures.result,flow,progress,condition,child,bank,record,control,meter,0,ref mut fuel,ref mut failure);
}
fn void retain_compile_input_bindings(ref mut Meta m){
    var vec::Vec<CompileWork> jobs=vec::empty<CompileWork>();
    var vec::Vec<Program> programs=vec::empty<Program>();
    var vec::Vec<input_entries::InputEntry> selected=vec::empty<input_entries::InputEntry>();
    var vec::Vec<input_entries::InputEntry> incoming=vec::empty<input_entries::InputEntry>();
    unsafe{binding_raw(54)};discard begin_compile_input_inner(m,ref mut jobs,ref mut selected,ref mut incoming,0,0,0);
    var vec::Vec<programs::Lowered> candidate=vec::empty<programs::Lowered>();
    var vec::Vec<output_programs::Program> staging=vec::empty<output_programs::Program>();
    let vec::Vec<policy::Policy> policies=vec::empty<policy::Policy>();
    unsafe{binding_raw(55)};discard step_compile_input_inner(m,ref mut programs,ref mut jobs,ref mut selected,ref mut candidate,ref mut staging,ref policies,0);
    unsafe{binding_raw(56)};discard end_compile_input_inner(m,ref mut jobs,ref mut selected,ref mut candidate,ref mut staging,0,false);
    unsafe{binding_raw(57)};let vec::Vec<input_entries::InputEntry> cleared=reset_compile_input_storage(selected);
}
pub fn void retain_native_bindings(){
    value_invocations::retain_native_binding();
    let control::Budget storage=switch(control::create(1,0)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let memory::Budget retained_storage=switch(memory::create(memory::defaults(),0)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let live::Budget payloads=switch(live::create(live::Limits{.instance=268435456,.instances=536870912})){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var Meta m=Meta{.limits=Limits{.programs=1,.instances=1,.fuel=256},.thread=0,.lifetime=0,.active=0,.admission=1,.next=1,.result=0,.error=error(0),.event=pending(),.snapshot=empty_snapshot(),.closed=false,.control=storage,.programs=retained_storage,.heap=payloads,.configured=false,.poisoned=false};
    retain_compile_input_bindings(ref mut m);
    var vec::Vec<Program> p=vec::empty<Program>();var vec::Vec<Program> scratch=vec::empty<Program>();
    var vec::Vec<Instance> v=vec::empty<Instance>();var vec::Vec<entries::Entry> input=vec::empty<entries::Entry>();
    var vec::Vec<BoundInput> bound=vec::empty<BoundInput>();var vec::Vec<BoundInput> bound_scratch=vec::empty<BoundInput>();
    var vec::Vec<Output> outputs=vec::empty<Output>();var vec::Vec<Output> output_scratch=vec::empty<Output>();
    unsafe{binding_raw(1)};discard bind_inner(ref mut m,1,1);
    unsafe{binding_raw(2)};discard begin_inner(ref mut m,1,1,true);
    var vec::Vec<output_programs::Program> staging=vec::empty<output_programs::Program>();
    {
        var vec::Vec<CompileWork> jobs=vec::empty<CompileWork>();
        var vec::Vec<input_entries::InputEntry> selected=vec::empty<input_entries::InputEntry>();
        var vec::Vec<programs::Lowered> candidate=vec::empty<programs::Lowered>();
        unsafe{binding_raw(3)};discard end_inner(ref mut m,ref mut jobs,ref mut input,ref mut selected,ref mut candidate,ref mut staging,1,1,1);
        unsafe{binding_raw(8)};discard maintenance_inner(ref mut m,ref mut p,ref mut scratch,ref mut v,ref mut bound,
            ref mut bound_scratch,ref mut outputs,ref mut output_scratch,ref mut jobs,ref mut input,ref mut selected,ref mut candidate,ref mut staging,1,1,8,0,0);
    }
    unsafe{binding_raw(4)};discard compile_inner(ref mut m,ref mut p,ref mut input,0,0);
    unsafe{binding_raw(5)};discard dispatch_inner(ref mut m,ref mut p,ref mut scratch,ref mut v,ref mut bound,ref mut bound_scratch,ref mut outputs,ref mut output_scratch,8,0,0,0,b"");
    unsafe{binding_raw(21)};discard compile_preflight_inner(ref mut m,ref p,0,0,0);
    unsafe{binding_raw(6)};let vec::Vec<Program> empty_programs=reset_program_storage(p);
    unsafe{binding_raw(7)};let vec::Vec<Instance> empty_instances=reset_instance_storage(v);
    var vec::Vec<input_entries::InputEntry> input_entry=vec::empty<input_entries::InputEntry>();
    var vec::Vec<Program> input_program=vec::empty<Program>();
    var vec::Vec<Instance> input_instances=vec::empty<Instance>();
    unsafe{binding_raw(9)};discard compile_input_inner(ref mut m,ref mut input_program,ref mut input_entry,0,0);
    var usize budget=0;
    let input_bytes::Snapshot snapshot=switch(input_bytes::snapshot(b"",0,0,ref mut budget)){
        case .ok(value):{value}case .err(_):{assert(false);return;}
    };
    unsafe{binding_raw(23)};discard input_preflight_inner(ref mut m,ref input_program,ref mut input_instances,0,0,ref snapshot,0,0,0,1,ref bound,ref outputs);
    unsafe{binding_raw(10)};discard execute_borrowed_input_inner(ref mut m,ref input_program,ref mut input_instances,ref bound,0,ref snapshot,ref outputs);
    var vec::Vec<input_bytes::Snapshot> incoming_snapshot=vec::empty<input_bytes::Snapshot>();
    unsafe{binding_raw(11)};discard input_instance_inner(ref mut m,ref mut input_program,ref mut input_instances,ref mut bound,ref mut incoming_snapshot,0,0,ref outputs);
    unsafe{binding_raw(12)};let vec::Vec<BoundInput> empty_inputs=reset_input_storage(bound);
    var vec::Vec<Program> output_program=vec::empty<Program>();var vec::Vec<Instance> output_instances=vec::empty<Instance>();
    var vec::Vec<entries::Entry> output_entry=vec::empty<entries::Entry>();
    var vec::Vec<input_entries::InputEntry> output_input_entry=vec::empty<input_entries::InputEntry>();
    var vec::Vec<BoundInput> output_input=vec::empty<BoundInput>();
    let vec::Vec<policy::Policy> owned=vec::empty<policy::Policy>();
    unsafe{binding_raw(13)};discard compile_output_inner(ref mut m,ref mut output_program,ref mut output_entry,0,0,ref owned);
    unsafe{binding_raw(14)};discard compile_input_output_inner(ref mut m,ref mut output_program,ref mut output_input_entry,0,1,0,ref owned);
    unsafe{binding_raw(15)};discard output_instance_inner(ref mut m,ref mut output_program,ref mut output_instances,ref mut output_input,ref mut incoming_snapshot,0,0,0,0,0,ref outputs);
    var vec::Vec<Output> outgoing=vec::empty<Output>();
    unsafe{binding_raw(24)};discard output_preflight_width(ref mut m,ref mut output_instances,ref outputs,0,1,ref output_program);
    unsafe{binding_raw(16)};discard take_output_inner(ref mut m,ref mut output_instances,ref mut outputs,ref mut output_scratch,0,ref mut outgoing,ref output_program);
    unsafe{binding_raw(17)};let vec::Vec<Output> empty_outputs=reset_output_storage(outputs);
    let Instance witness=Instance{.id=0,.program=0,.fuel=0,.phase=0,.output_owned=false,.event=pending(),.output_limit=0,.output_allowed=false,.input_bound=false,.input_bytes=0,.output_bytes=0,.host_terminal=host::empty_scalar_event(),.deadline=0};
    unsafe{binding_raw(22)};discard instance_identity(ref witness);
    let Program program_witness=Program{.id=0,.pins=0,.released=false,.code=vec::empty<programs::Program>(),
        .input=vec::empty<input_programs::Program>(),.output=vec::empty<output_programs::Program>(),.bytes=0,.execution_scratch=0,.entry=empty_entry(),.host=vec::empty<host_program::Program>(),.values=value_programs::absent()};
    unsafe{binding_raw(25)};discard program_identity(ref program_witness);
    let Output output_witness=Output{.instance=0,.run=output_programs::vacant(0),.pending=vec::empty<machines::Machine>(),.host=vec::empty<host::Exchange>(),.values=vec::empty<value_invocations::Invocation>()};
    unsafe{binding_raw(30)};discard output_identity(ref output_witness);
    unsafe{binding_raw(37)};let vec::Vec<policy::Policy> cleared=reset_policy_storage(owned);
    let vec::Vec<host_program::Program> host_incoming=vec::empty<host_program::Program>();
    let value_programs::Program values_empty=value_programs::absent();
    let EntryBinding binding=empty_entry();
    unsafe{binding_raw(38)};discard publish_adopted_inner(ref mut m,ref mut output_program,host_incoming,0,0,0,values_empty,0,binding);
    var vec::Vec<Output> host_outputs=vec::empty<Output>();
    retain_host_bindings(ref mut m,ref mut output_program,ref mut output_instances,ref mut host_outputs,ref mut output_scratch);
    retain_output_bindings(ref mut m,ref snapshot);retain_input_binding();
    var vec::Vec<CompileWork> compile_work=vec::empty<CompileWork>();
    var vec::Vec<programs::Lowered> compile_candidate=vec::empty<programs::Lowered>();
    unsafe{binding_raw(42)};discard step_compile_inner(ref mut m,ref mut output_program,ref mut compile_work,ref mut input,ref mut compile_candidate,ref mut staging,0);
    unsafe{binding_raw(44)};discard begin_compile_inner(ref mut m,ref mut compile_work,ref mut input,ref mut output_entry,0,0,false);
    unsafe{binding_raw(45)};discard end_compile_inner(ref mut m,ref mut compile_work,ref mut input,ref mut compile_candidate,ref mut staging,0,false);
    unsafe{binding_raw(43)};let vec::Vec<entries::Entry> no_entry=reset_compile_storage(input);
    unsafe{binding_raw(46)};let vec::Vec<CompileWork> no_work=reset_compile_work(compile_work);
}

fn void retain_host_bindings(ref mut Meta m,ref mut vec::Vec<Program> p,
    ref mut vec::Vec<Instance> v,ref mut vec::Vec<Output> outputs,ref mut vec::Vec<Output> output_scratch){
    let ref u8[] policy_json=b"";
    switch(policy::parse(policy_json)){
        case .ok(ceiling):{
            switch(run_config::parse(b"",ref ceiling)){
                case .ok(run):{
                    let vec::Vec<policy::Policy> empty=vec::empty<policy::Policy>();
                    unsafe{binding_raw(39)};discard prepare_host_inner(m,p,v,outputs,ref empty,ref run,0,0,b"",0,null);
                }
                case .err(_):{}
            };
        }
        case .err(_):{}
    };
    unsafe{binding_raw(40)};discard reply_host_inner(m,p,v,outputs,output_scratch,0,0,0,0,b"",0,0);
    var vec::Vec<host::Exchange> owners=vec::empty<host::Exchange>();
    var HostTransition next=HostTransition{.scalar=host::empty_scalar_event(),.event=pending(),.trap_pc=256};
    unsafe{binding_raw(41)};discard drive_host_owner(ref mut owners,0,0,0,0,0,b"",ref mut next,0);
    var output_programs::Completion completed=output_programs::pending_completion(0);
    var vec::Vec<pending_output::Published> published=vec::empty<pending_output::Published>();
    var u32 status=0;
    unsafe{binding_raw(63)};discard seal_host_owner(owners,ref mut completed,ref mut published,ref mut status);
}

// Low-level owning VM helpers; Engine-owned stepping above pins its own inputs.
pub fn usize pending_core_stride(){return pending_vm::pending_core_stride();}
pub fn Result<machines::Machine,diagnostics::Error> prepare_pending_output(ref output_programs::Program p,ref input_bytes::Snapshot input,usize budget,usize limit,bool allowed){
    return pending_vm::prepare_pending_output(p,input,budget,limit,allowed);
}
pub fn Result<machines::Meta,errors::Error> advance_pending_output(ref mut machines::Machine machine,ref output_programs::Program p,ref input_bytes::Snapshot input,usize quantum){
    return pending_vm::advance_pending_output(machine,p,input,quantum);
}
pub fn Result<machines::Meta,errors::Error> cancel_pending_output(ref mut machines::Machine machine){return pending_vm::cancel_pending_output(machine);}
pub fn Result<pending_output::Published,errors::Error> seal_pending_output(ref mut machines::Machine machine){return pending_vm::seal_pending_output(machine);}
