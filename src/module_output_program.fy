module module_output_program;
import module_entry as entries;
import module_input_entry as input_entries;
import module_index as modules;
import module_program as ordinary;
import source_snapshot as sources;
import compiler as compiler;
import source_error as diagnostics;
import errors as errors;
import ir as ir;
import static_call_ir as candidates;
import static_image as images;
import output_return_proof as output_proof;
import output_proof_work as proof_work;
import program_image as program_images;
import std::vec as vec;
import retention_plan as retention;
import runtime_clock as clock;
import std::bytes as bytes;
import runtime_input as input_bytes;
import runtime_output as output;
import output_execution as output_steps;
import output_ir as output_ir;
import slice_result_execution as execution;
import slice_result_runtime as runtime;
import array_vm as backing;
import array_list_vm as lists;
import place_dispatch as places;
import struct_call_vm as owned_calls;
import fuel as meter;
import slice_result_cursor as cursors;
import static_ir as statics;
import call_capture_plan as call_captures;
import runtime_execution_memory as execution_heap;
import metadata_budget as budget;
import compile_type_budget as types_budget;

pub struct ExecutionPlan { lists::Requirement list; places::Requirement place; usize work; usize capacity; usize scratch; call_captures::Work calls; }
pub fn ExecutionPlan empty_plan(){
    return ExecutionPlan{.list=lists::Requirement{.length=0,.bytes=0,.cost=0},
        .place=places::Requirement{.width=0,.cost=0,.aggregate=false,.slices=false,.records=false},
        .work=0,.capacity=0,.scratch=0,.calls=call_captures::work()};
}
pub struct Preparation { statics::Sites sites; u8[16] origins; lists::Requirement list; places::Requirement place; usize work; usize capacity; usize scratch; u8[16] parameters; call_captures::Plan calls; }
resource Stored { sources::Snapshot sources; candidates::Program code; images::Image image; bool input; bool emits; Preparation prepared; cleanup { } }
pub resource Program { vec::Vec<Stored> stored; cleanup { } }
pub struct Completion { bool success; i64 value; usize remaining; diagnostics::Error diagnostic; usize output_bytes; usize emits; bool cancelled; }
pub resource Execution { Completion completion; vec::Vec<output::Published> published; cleanup { } }
fn diagnostics::Error absent(errors::Error e){return diagnostics::absent(e);}
fn diagnostics::Error literal(images::Error e){
    return absent(compiler::public_error(program_images::Error{.kind=.Literal,.code=errors::make(0,0),.literal=e}));
}
pub fn Result<Program,diagnostics::Error> compile(entries::Entry selected,usize image_limit){
    var retention::Plan plan=retention::unlimited();return compile_with_retention(selected,image_limit,ref mut plan);
}
pub fn Result<Program,diagnostics::Error> compile_with_retention(entries::Entry selected,usize image_limit,ref mut retention::Plan plan){
    var images::Builder builder=switch(images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(literal(e));}
    };
    var candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let usize lowered=compiler::lower_output_modules(ref selected,ref mut builder,ref mut code)?;
    return finish(modules::snapshot(entries::index(ref selected)),ref builder,ref code,image_limit,false,plan);
}
pub fn Result<Program,diagnostics::Error> compile_with_retention_until(entries::Entry selected,usize image_limit,ref mut retention::Plan plan,usize deadline,usize type_limit){
    var images::Builder builder=switch(images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(literal(e));}
    };
    var candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let ref modules::Index index=entries::index(ref selected);
    var usize fuel=modules::compile_fuel(index);
    let usize lowered=compiler::lower_output_modules_until(ref selected,ref mut builder,ref mut code,deadline,ref mut fuel)?;
    return finish_until(modules::snapshot(index),ref builder,ref code,image_limit,false,plan,deadline,ref mut fuel,type_limit);
}
pub fn Result<Program,diagnostics::Error> compile_input(input_entries::InputEntry selected,usize image_limit){
    var retention::Plan plan=retention::unlimited();return compile_input_with_retention(selected,image_limit,ref mut plan);
}
pub fn Result<Program,diagnostics::Error> compile_input_with_retention(input_entries::InputEntry selected,usize image_limit,ref mut retention::Plan plan){
    var images::Builder builder=switch(images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(literal(e));}
    };
    var candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let usize lowered=compiler::lower_input_output_modules(ref selected,ref mut builder,ref mut code)?;
    return finish(modules::snapshot(input_entries::index(ref selected)),ref builder,ref code,image_limit,true,plan);
}
pub fn Result<Program,diagnostics::Error> compile_input_with_retention_until(input_entries::InputEntry selected,usize image_limit,ref mut retention::Plan plan,usize deadline,usize type_limit){
    var images::Builder builder=switch(images::builder(4096)){
        case .ok(v):{v}case .err(e):{return .err(literal(e));}
    };
    var candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let ref modules::Index index=input_entries::index(ref selected);
    var usize fuel=modules::compile_fuel(index);
    let usize lowered=compiler::lower_input_modules_metered(ref selected,ref mut builder,ref mut code,true,deadline,ref mut fuel)?;
    return finish_until(modules::snapshot(index),ref builder,ref code,image_limit,true,plan,deadline,ref mut fuel,type_limit);
}
@link_name("bc_runtime_engine_output_proof_storage")
unsafe extern C fn usize proof_storage_raw(ptr void candidate);
@link_name("bc_runtime_engine_begin_output_proof")
unsafe extern C fn u32 open_proof_raw(ptr mut void candidate,u32 input);
@link_name("bc_runtime_engine_output_image_storage")
unsafe extern C fn usize image_storage_raw(ptr void candidate);
@link_name("bc_runtime_engine_step_output_freeze")
unsafe extern C fn u32 step_freeze_raw(ptr mut void candidate,ptr mut void work,usize image_limit,usize deadline,ptr mut usize fuel,ptr mut void failure);
@link_name("bc_runtime_engine_step_output_proof")
unsafe extern C fn u32 step_proof_raw(ptr mut void candidate,ptr void snapshot,ptr mut void meter,ptr mut void failure);
@link_name("bc_runtime_engine_finish_output_proof")
unsafe extern C fn u32 finish_proof_raw(ptr mut void candidate,ptr void snapshot,usize deadline,usize copied,ptr mut void outgoing,ptr mut void failure,ptr void plan,u32 emits);
@link_name("bc_runtime_engine_copy_output_retention")
unsafe extern C fn u32 copy_retention_raw(ptr void candidate,ptr void snapshot,ptr mut void outgoing,ptr mut usize copied);
@link_name("bc_runtime_engine_copy_direct_output_retention")
unsafe extern C fn u32 copy_direct_retention_raw(ptr void code,ptr void snapshot,ptr mut void retained,ptr mut usize copied);
@link_name("bc_runtime_engine_seal_output_retention")
unsafe extern C fn u32 seal_retention_raw(ptr mut void outgoing,ptr mut void images,ptr void prepared,usize copied,u32 input,u32 emits);
@link_name("bc_runtime_engine_seal_direct_output_retention")
unsafe extern C fn u32 seal_direct_retention_raw(ptr mut void retained,ptr mut void image,ptr void empty,
    ptr void prepared,usize copied,u32 input,u32 emits);
@link_name("bc_runtime_engine_binding")
unsafe extern C fn void binding_raw(u32 number);
@link_name("bc_runtime_engine_program_layout")
unsafe extern C fn usize retention_layout_raw(u32 kind);

pub fn usize proof_storage_bytes(ref ordinary::Lowered lowered){return unsafe{proof_storage_raw(lowered as ptr void)};}
pub fn usize image_storage_bytes(ref ordinary::Lowered lowered){return unsafe{image_storage_raw(lowered as ptr void)};}
pub fn Result<usize,diagnostics::Error> begin_proof(ref mut ordinary::Lowered lowered,bool input){
    let u32 status=unsafe{open_proof_raw(lowered as ptr mut void,if(input){1}else{0})};
    return if(status==0){.ok(0)}else{.err(absent(errors::make(15,0)))};
}
pub fn Result<bool,diagnostics::Error> advance_freeze(ref mut ordinary::Lowered lowered,ref mut images::FreezeWork work,
    usize image_limit,usize deadline,ref mut usize fuel){
    var diagnostics::Error failure=absent(errors::absent(5,0));
    let u32 status=unsafe{step_freeze_raw(lowered as ptr mut void,work as ptr mut void,image_limit,
        deadline,fuel as ptr mut usize,ref mut failure as ptr mut void)};
    return if(status<=1){.ok(status==1)}else{.err(failure)};
}
pub fn Result<bool,diagnostics::Error> advance_proof(ref sources::Snapshot snapshot,ref mut ordinary::Lowered lowered,ref mut budget::State meter){
    var diagnostics::Error failure=absent(errors::absent(5,0));
    let u32 status=unsafe{step_proof_raw(lowered as ptr mut void,snapshot as ptr void,meter as ptr mut void,ref mut failure as ptr mut void)};
    return if(status<=1){.ok(status==1)}else{.err(failure)};
}
pub fn Result<usize,diagnostics::Error> begin_retention(ref mut vec::Vec<Program> outgoing,usize deadline,ref mut usize fuel){
    discard charge_retention(deadline,fuel)?;
    let vec::Vec<Stored> retained=reserve_retention(deadline)?;
    if(!vec::push<Program>(outgoing,Program{.stored=retained}).is_ok){return .err(absent(errors::make(15,0)));}
    return .ok(0);
}
pub fn Result<bool,diagnostics::Error> copy_retention(ref sources::Snapshot snapshot,ref ordinary::Lowered lowered,
    ref mut vec::Vec<Program> outgoing,ref mut usize copied){
    let u32 status=unsafe{copy_retention_raw(lowered as ptr void,snapshot as ptr void,outgoing as ptr mut void,copied as ptr mut usize)};
    return if(status<=1){.ok(status==1)}else{.err(absent(errors::absent(5,0)))};
}
fn Result<bool,diagnostics::Error> copy_retention_fields(ref sources::Snapshot snapshot,ref candidates::Program code,
    ref mut vec::Vec<Stored> retained,ref mut usize copied){
    let u32 status=unsafe{copy_direct_retention_raw(code as ptr void,snapshot as ptr void,retained as ptr mut void,copied as ptr mut usize)};
    return if(status<=1){.ok(status==1)}else{.err(absent(errors::absent(5,0)))};
}
pub fn Result<usize,diagnostics::Error> finish_proof(ref sources::Snapshot snapshot,ref mut ordinary::Lowered lowered,
    usize deadline,usize copied,ref mut vec::Vec<Program> outgoing,ref ExecutionPlan plan,bool emits){
    var diagnostics::Error failure=absent(errors::absent(5,0));
    let u32 status=unsafe{finish_proof_raw(lowered as ptr mut void,snapshot as ptr void,deadline,
        copied,outgoing as ptr mut void,ref mut failure as ptr mut void,plan as ptr void,if(emits){1}else{0})};
    return if(status==0){.ok(0)}else{.err(failure)};
}
fn u32 advance_freeze_inner(ref images::Builder builder,ref mut vec::Vec<images::Image> storage,
    ref mut images::FreezeWork work,usize image_limit,usize deadline,ref mut usize fuel,ref mut diagnostics::Error failure){
    return switch(images::advance_freeze(builder,storage,work,image_limit,deadline,fuel)){
        case .ok(done):{if(done){1}else{0}}case .err(e):{*failure=absent(e);2}
    };
}
fn u32 advance_proof_inner(ref candidates::Program code,ref vec::Vec<images::Image> storage,
    ref mut proof_work::State state,ref mut candidates::Program normalized,ref sources::Snapshot snapshot,
    ref mut budget::State meter,ref mut diagnostics::Error failure){
    if(vec::len<images::Image>(storage)!=1){*failure=absent(errors::absent(5,0));return 2;}
    return switch(proof_work::advance(code,vec::at<images::Image>(storage,0),normalized,state,meter)){
        case .ok(done):{if(done){1}else{0}}case .err(e):{*failure=proof_error(snapshot,code,e);2}
    };
}
fn u32 finish_proof_inner(ref candidates::Program code,ref mut vec::Vec<images::Image> storage,
    ref proof_work::Pending work,ref sources::Snapshot snapshot,usize deadline,usize copied,
    ref mut vec::Vec<Program> outgoing,ref mut diagnostics::Error failure,ref ExecutionPlan plan,bool emits){
    let output_proof::Proof proof=switch(proof_work::prepared(ref work.state)){
        case .ok(v):{v}case .err(e):{*failure=proof_error(snapshot,code,e);return 1;}
    };
    let Preparation prepared=preparation_for(ref proof,plan);
    if(clock::expired(deadline)){*failure=absent(errors::absent(errors::deadline_kind(),0));return 1;}
    let bool input=work.state.input;
    let u32 status=unsafe{seal_retention_raw(outgoing as ptr mut void,storage as ptr mut void,ref prepared as ptr void,
        copied,if(input){1}else{0},if(emits){1}else{0})};
    if(status!=0){*failure=absent(errors::absent(5,0));return 1;}
    return 0;
}
pub fn void retain_proof_bindings(ref sources::Snapshot snapshot){
    let images::Builder builder=images::full_builder();
    var vec::Vec<images::Image> storage=vec::empty<images::Image>();
    let vec::Vec<proof_work::Pending> work=vec::empty<proof_work::Pending>();
    var diagnostics::Error failure=absent(errors::absent(5,0));
    var usize fuel=budget::unlimited();
    var images::FreezeWork freeze=images::freeze_work();
    unsafe{binding_raw(59)};discard advance_freeze_inner(ref builder,ref mut storage,ref mut freeze,0,0,ref mut fuel,ref mut failure);
    var proof_work::State state=proof_work::empty(false);
    var candidates::Program normalized=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    if(vec::len<proof_work::Pending>(ref work)==1){
        retain_proof_seed_binding(ref mut state,ref mut normalized);
        retain_proof_finish_binding(snapshot,ref mut storage,vec::at<proof_work::Pending>(ref work,0));
    }
    retain_proof_advance_binding(snapshot,ref storage,ref mut state,ref mut normalized);
}
fn void retain_proof_seed_binding(ref mut proof_work::State state,ref mut candidates::Program normalized){
    unsafe{binding_raw(60)};proof_work::seed_pending(state,normalized,false);
}
fn void retain_proof_advance_binding(ref sources::Snapshot snapshot,ref vec::Vec<images::Image> storage,
    ref mut proof_work::State state,ref mut candidates::Program normalized){
    let candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    var budget::State meter=budget::empty();
    var diagnostics::Error failure=absent(errors::absent(5,0));
    unsafe{binding_raw(61)};discard advance_proof_inner(ref code,storage,state,normalized,snapshot,ref mut meter,ref mut failure);
}
fn void retain_proof_finish_binding(ref sources::Snapshot snapshot,ref mut vec::Vec<images::Image> storage,ref proof_work::Pending work){
    let candidates::Program code=candidates::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    var vec::Vec<Program> outgoing=vec::empty<Program>();
    var diagnostics::Error failure=absent(errors::absent(5,0));
    let ExecutionPlan plan=empty_plan();
    unsafe{binding_raw(62)};discard finish_proof_inner(ref code,storage,work,snapshot,0,0,ref mut outgoing,ref mut failure,ref plan,false);
}
fn Result<usize,diagnostics::Error> admit_image(ref images::Builder builder,ref mut retention::Plan plan){
    let usize payload=switch(images::planned_payload(builder)){case .ok(v):{v}case .err(_):{return .err(absent(errors::make(5,0)));}};
    if(!retention::admit(plan,payload).is_ok){return .err(absent(errors::make(retention::quota_kind(),0)));}
    return .ok(payload);
}
fn diagnostics::Error proof_error(ref sources::Snapshot sources,ref candidates::Program code,errors::Error e){
    if(e.offset==0 || e.offset>=code.body.count){return absent(e);}
    return diagnostics::map(sources,errors::make(e.kind,code.body.offsets[e.offset]),16);
}
fn Result<Program,diagnostics::Error> finish(ref sources::Snapshot sources,ref images::Builder builder,
    ref candidates::Program code,usize image_limit,bool input,ref mut retention::Plan plan){
    discard admit_image(builder,plan)?;
    let images::Image image=switch(images::freeze(builder,image_limit)){
        case .ok(v):{v}case .err(e):{return .err(literal(e));}
    };
    let output_proof::Proof proof=switch(proof_work::inspect(code,ref image,input)){
        case .ok(v):{v}case .err(e):{return .err(proof_error(sources,code,e));}
    };
    var usize fuel=budget::unlimited();
    return finish_verified(sources,code,image,input,ref proof,0,ref mut fuel);
}
fn Result<Program,diagnostics::Error> finish_until(ref sources::Snapshot sources,ref images::Builder builder,
    ref candidates::Program code,usize image_limit,bool input,ref mut retention::Plan plan,usize deadline,ref mut usize fuel,usize type_limit){
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    switch(budget::charge(fuel,images::literal_limit(),0)){
        case .ok(_):{}case .err(e):{return .err(absent(e));}
    };
    discard admit_image(builder,plan)?;
    let images::Image image=switch(images::freeze_metered(builder,image_limit,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(absent(e));}
    };
    let output_proof::Proof proof=switch(proof_work::inspect_until(code,ref image,input,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(proof_error(sources,code,e));}
    };
    switch(types_budget::fits(ref code.body,ref code.results,ref proof.ordinary.statics.kinds,type_limit,deadline,fuel)){
        case .ok(allowed):{if(!allowed){return .err(absent(errors::absent(retention::quota_kind(),0)));}}
        case .err(e):{return .err(absent(e));}
    };
    return finish_verified(sources,code,image,input,ref proof,deadline,fuel);
}
fn Result<Program,diagnostics::Error> finish_verified(ref sources::Snapshot sources,ref candidates::Program code,
    images::Image image,bool input,ref output_proof::Proof proof,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    let lists::Requirement list=switch(lists::requirement_with_compile_fuel(ref code.body,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(absent(e));}
    };
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    let places::Requirement place=switch(places::requirement_with_compile_fuel(ref code.body,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(absent(e));}
    };
    var ExecutionPlan plan=plan_execution(ref code.body,input,list,place,deadline,fuel)?;
    while(!advance_calls(ref mut plan,ref code.body,deadline,fuel)?){}
    let bool emits=switch(output_ir::reachable_emit(ref code.body,deadline,fuel)){
        case .ok(v):{v}case .err(e):{return .err(absent(e));}
    };
    return retain_verified(sources,code,image,input,proof,ref plan,emits,deadline,fuel);
}
pub fn Result<ExecutionPlan,diagnostics::Error> plan_execution(ref ir::Program body,bool input,
    lists::Requirement list,places::Requirement place,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    let usize arity=body.arities[body.entry];
    // One entry header and one formal visit in each of the record and array scans.
    switch(budget::charge(fuel,1+2*arity,0)){
        case .ok(_):{}case .err(e):{return .err(absent(e));}
    };
    let usize work=switch(owned_calls::cost(body,body.entry,0)){case .ok(v):{v}case .err(e):{return .err(absent(e));}};
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    let bool aggregates=body.arrays.count!=0 || body.records.count!=0;
    let usize scratch=switch(execution_heap::scratch_bytes(ref list,ref place,aggregates,input)){
        case .ok(v):{v}case .err(e):{return .err(absent(e));}
    };
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    return .ok(ExecutionPlan{.list=list,.place=place,.work=work+arity,.capacity=if(aggregates){65536}else{0},.scratch=scratch,.calls=call_captures::work()});
}
pub fn Result<bool,diagnostics::Error> advance_calls(ref mut ExecutionPlan plan,ref ir::Program body,usize deadline,ref mut usize fuel){
    return switch(call_captures::advance(ref mut plan.calls,body,deadline,fuel)){
        case .ok(done):{.ok(done)}case .err(e):{.err(absent(e))}
    };
}
fn Result<Program,diagnostics::Error> retain_verified(ref sources::Snapshot sources,ref candidates::Program code,
    images::Image image,bool input,ref output_proof::Proof proof,ref ExecutionPlan plan,bool emits,usize deadline,ref mut usize fuel){
    let Preparation prepared=preparation_for(proof,plan);
    return retain(sources,code,image,input,emits,ref prepared,deadline,fuel);
}
fn Preparation preparation_for(ref output_proof::Proof proof,ref ExecutionPlan plan){
    return Preparation{.sites=proof.ordinary.statics,.origins=proof.ordinary.recipes.site_origins,.list=plan.list,.place=plan.place,
        .work=plan.work,.capacity=plan.capacity,.scratch=plan.scratch,.parameters=proof.parameters,.calls=*call_captures::result(ref plan.calls)};
}
fn Result<usize,diagnostics::Error> charge_retention(usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    // Both retention paths use the same established admission price.
    let usize snapshot_width=unsafe{retention_layout_raw(6)};
    let usize stored_width=unsafe{retention_layout_raw(4)};
    if(snapshot_width==0 || stored_width<snapshot_width){return .err(absent(errors::absent(5,0)));}
    let usize work=1+(snapshot_width-1)/64+1+(stored_width-1)/64+1;
    return switch(budget::charge(fuel,work,0)){
        case .ok(v):{.ok(v)}case .err(e):{.err(absent(errors::absent(e.kind,0)))}
    };
}
fn Result<vec::Vec<Stored>,diagnostics::Error> reserve_retention(usize deadline){
    var vec::Vec<Stored> retained=vec::empty<Stored>();
    if(!vec::reserve<Stored>(ref mut retained,1).is_ok){return .err(absent(errors::make(15,0)));}
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    return .ok(retained);
}
fn Result<Program,diagnostics::Error> retain(ref sources::Snapshot sources,ref candidates::Program code,
    images::Image image,bool input,bool emits,ref Preparation prepared,usize deadline,ref mut usize fuel){
    discard charge_retention(deadline,fuel)?;
    var vec::Vec<Stored> retained=reserve_retention(deadline)?;
    var usize copied=0;
    var bool done=false;
    while(!done){
        done=copy_retention_fields(sources,code,ref mut retained,ref mut copied)?;
        if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    }
    var images::Image owned=image;
    let images::Image empty=images::empty_image();
    let u32 status=unsafe{seal_direct_retention_raw(ref mut retained as ptr mut void,ref mut owned as ptr mut void,
        ref empty as ptr void,prepared as ptr void,copied,if(input){1}else{0},if(emits){1}else{0})};
    if(status!=0){return .err(absent(errors::absent(5,0)));}
    if(clock::expired(deadline)){return .err(absent(errors::absent(errors::deadline_kind(),0)));}
    return .ok(Program{.stored=retained});
}
fn ref Stored stored(ref Program p){return vec::at<Stored>(ref p.stored,0);}
pub fn bool requires_emit(ref Program p){return stored(p).emits;}
pub fn bool accepts_input(ref Program p){return stored(p).input;}
pub fn ref sources::Snapshot snapshot(ref Program p){return ref stored(p).sources;}
pub fn ref candidates::Program code(ref Program p){return ref stored(p).code;}
pub fn ref images::Image literals(ref Program p){return ref stored(p).image;}
// This reference stays tied to the exact immutable owning Program. A copied
// preparation record alone is not admission authority for unrelated raw IR.
pub fn ref Preparation preparation(ref Program p){return ref stored(p).prepared;}
pub fn Completion observe(ref Execution run){return run.completion;}
pub fn usize publication_slot_bytes(){return 8*72;}
// Actual retained SDK heap. Published is 72 bytes on pinned Windows x64;
// generated-layout and physical-heap native guards own that assumption.
// Late failure retains an empty Vec8, so its capacity must still be charged.
pub fn usize heap_bytes(ref Execution run){
    var usize total=vec::capacity<output::Published>(ref run.published)*72;
    var usize i=0;while(i<vec::len<output::Published>(ref run.published)){
        total+=output::published_heap_bytes(vec::at<output::Published>(ref run.published,i));i+=1;
    }
    return total;
}
pub fn bool has_output(ref Execution run){return run.completion.success && vec::len<output::Published>(ref run.published)==1;}
pub fn ref u8[] view(ref Execution run){
    if(!has_output(run)){return b"";}return output::view(vec::at<output::Published>(ref run.published,0));
}
fn Completion failed(diagnostics::Error e,usize remaining,usize emits){
    return Completion{.success=false,.value=0,.remaining=remaining,.diagnostic=e,.output_bytes=0,.emits=emits,.cancelled=false};
}
fn Execution early(errors::Error e,usize remaining){
    return Execution{.completion=failed(absent(e),remaining,0),.published=vec::empty<output::Published>()};
}
pub fn Execution vacant(usize remaining){return early(errors::make(0,0),remaining);}
pub fn Completion cancelled_completion(usize remaining){var Completion result=failed(absent(errors::make(0,0)),remaining,0);result.cancelled=true;return result;}
pub fn Completion pending_completion(usize remaining){return failed(absent(errors::make(0,0)),remaining,0);}
pub fn diagnostics::Error runtime_diagnostic(ref Program p,errors::Error failure){
    return if(failure.offset==0){absent(failure)}else{diagnostics::map(snapshot(p),failure,16)};
}
// The owning VM has already sealed into its reserved slot or discarded staging.
// This maps the exact immutable Program's original error without re-verification.
pub fn Completion resumed_completion(ref Program p,ref vec::Vec<output::Published> published,
    bool success,i64 value,usize remaining,errors::Error failure,usize emits){
    if(!success){
        return failed(runtime_diagnostic(p,failure),remaining,emits);
    }
    assert(vec::len<output::Published>(published)==1);
    let output::Observation final=output::published_observation(vec::at<output::Published>(published,0));
    return Completion{.success=true,.value=value,.remaining=remaining,.diagnostic=absent(errors::make(0,0)),
        .output_bytes=final.length,.emits=final.emits,.cancelled=false};
}
// Reserve the sole publication slot before an owning continuation is exposed.
// It contains no Published owner until a later successful terminal step.
pub fn Result<Execution,errors::Error> pending_slot(usize remaining){
    var vec::Vec<output::Published> published=vec::empty<output::Published>();
    if(!vec::reserve<output::Published>(ref mut published,1).is_ok){return .err(errors::make(15,0));}
    return .ok(Execution{.completion=failed(absent(errors::make(0,0)),remaining,0),.published=published});
}
// No caller can seal this invocation's staged owner. VM success, final seal and
// its already-reserved owning result slot form one terminal publication barrier.
pub fn Execution complete(ref Program p,ref input_bytes::Snapshot input,usize budget,usize output_limit,bool allowed){
    var cursors::Stats stats=cursors::stats();
    return complete_quantized(p,input,budget,output_limit,allowed,4096,ref mut stats);
}
pub fn Execution complete_quantized(ref Program p,ref input_bytes::Snapshot input,usize budget,usize output_limit,bool allowed,usize quantum,ref mut cursors::Stats stats){
    if(!cursors::valid_quantum(quantum)){return early(errors::make(5,0),budget);}
    if(output_limit>output::hard_limit()){return early(errors::make(20,0),budget);}
    if(!accepts_input(p) && input_bytes::observe(input).length!=0){return early(errors::make(5,0),budget);}
    if(budget<meter::output_prepare(output_limit)){return early(errors::make(8,0),budget);}
    var vec::Vec<output::Published> published=vec::empty<output::Published>();
    if(!vec::reserve<output::Published>(ref mut published,1).is_ok){return early(errors::make(15,0),budget);}
    var usize remaining=budget;
    var output::Transaction staged=switch(output::open_metered(output_limit,allowed,ref mut remaining)){
        case .ok(value):{value}case .err(e):{return early(output_steps::failure(e,0),remaining);}
    };
    let Result<execution::Scalar,errors::Error> result=execute(stored(p),input_bytes::view(input),ref mut staged,ref mut remaining,quantum,stats);
    return switch(result){
        case .err(e):{
            let output::Observation final=output::fail(ref mut staged);
            let diagnostics::Error diagnostic=if(e.offset==0){absent(e)}else{diagnostics::map(snapshot(p),e,16)};
            Execution{.completion=failed(diagnostic,remaining,final.emits),.published=published}
        }
        case .ok(value):{finish_success(value.value,ref mut staged,published,remaining)}
    };
}
fn Execution finish_success(i64 value,ref mut output::Transaction staged,vec::Vec<output::Published> slot,usize budget){
    var usize remaining=budget;var vec::Vec<output::Published> published=slot;
    let output::Published bytes=switch(output::seal_metered(staged,ref mut remaining)){
        case .ok(value):{value}case .err(e):{
            let output::Observation final=output::fail(staged);
            return Execution{.completion=failed(absent(output_steps::failure(e,0)),remaining,final.emits),.published=published};
        }
    };
    let output::Observation final=output::published_observation(ref bytes);
    assert(vec::push<output::Published>(ref mut published,bytes).is_ok);
    return Execution{.completion=Completion{.success=true,.value=value,.remaining=remaining,
        .diagnostic=absent(errors::make(0,0)),.output_bytes=final.length,.emits=final.emits,.cancelled=false},.published=published};
}
fn Result<execution::Scalar,errors::Error> execute(ref Stored retained,ref u8[] input,
    ref mut output::Transaction staged,ref mut usize remaining,usize quantum,ref mut cursors::Stats stats){
    let ref ir::Program body=ref retained.code.body;
    let ref Preparation prepared=ref retained.prepared;
    let usize capacity=prepared.capacity;
    let usize preparation=if(capacity==0){0}else{1+capacity};
    let lists::Requirement list_plan=prepared.list;let places::Requirement place_plan=prepared.place;
    let usize work=prepared.work;
    let usize input_cost=if(retained.input){meter::input_prepare()}else{0};
    if(*remaining<preparation+input_cost+runtime::cost()+work+list_plan.cost+place_plan.cost){return .err(errors::make(8,0));}
    var bytes::Buffer payload=if(capacity==0){bytes::empty()}else{backing::prepare(capacity)?};*remaining-=preparation;
    var runtime::State state=runtime::empty(capacity);
    return execution::execute_output_admitted(ref retained.code,ref retained.image,ref prepared.sites,
        ref prepared.origins,ref prepared.parameters,ref list_plan,ref place_plan,work,input,retained.input,
        ref mut state,bytes::view_mut(ref mut payload),remaining,staged,quantum,stats,ref prepared.calls);
}
