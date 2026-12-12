module module_program;
import module_entry as entries;
import module_index as modules;
import source_snapshot as sources;
import compiler as compiler;
import program_image as programs;
import source_error as diagnostics;
import errors as errors;
import runtime_clock as clock;
import ir as ir;
import static_call_ir as candidate;
import static_image as images;
import std::vec as vec;
import retention_plan as retention;
import module_source_work as module_source;
import function_scan_work as signature_scan;
import lexer as lexer;
import locals as locals;
import loops as loops;
import body_source_work as body_work;
import expression_source_work as expression_work;
import semantic_source_work as semantic_work;
import record_evaluation_work as record_work;
import metadata_budget as budget;
import output_canonical_proof_work as proof_work;
import output_proof_work as output_work;
import module_input_program as input_programs;

// Only internally rebuilt source/context plus complete canonical admission can
// create this resource. Compiler name tables are not retained at runtime.
// Keep both code and original-source storage out of owning return slots.
resource Stored { sources::Snapshot sources; programs::PublicProgram code; cleanup { } }
pub resource Program { vec::Vec<Stored> stored; cleanup { } }
// Unverified lowering output for the private Engine. Admission still proves
// the complete candidate and associates it with the selected source.
pub resource Lowered {
    candidate::Program code; images::Builder literals; bool references; signature_scan::State signatures;
    compiler::BodyProgress progress; lexer::State token; locals::Table names; loops::State flow; body_work::State cursor;
    vec::Vec<proof_work::State> proof; vec::Vec<images::Image> image;
    vec::Vec<output_work::Pending> output_proof; vec::Vec<input_programs::Program> retained_input;
    vec::Vec<Program> retained_ordinary; expression_work::Bank bank;
    record_work::Declaration record; compiler::ConditionalArgument conditional;
    semantic_work::State conditional_child; expression_work::Bank conditional_bank;
    record_work::Declaration conditional_record; body_work::State conditional_control;
    vec::Vec<compiler::ConditionalSlot> conditional_levels; compiler::FieldAssignment field_assignment; cleanup { }
}
pub fn Result<Program,diagnostics::Error> compile(entries::Entry selected,usize image_limit){
    var retention::Plan plan=retention::unlimited();return compile_with_retention(selected,image_limit,ref mut plan);
}
pub fn Result<Program,diagnostics::Error> compile_with_retention(entries::Entry selected,usize image_limit,ref mut retention::Plan plan){
    return compile_with_retention_until(selected,image_limit,plan,0);
}
pub fn Result<Program,diagnostics::Error> compile_with_retention_until(entries::Entry selected,usize image_limit,
    ref mut retention::Plan plan,usize deadline){
    // Finish indexed source preparation before entering lowering/admission.
    if(deadline!=0){
        var module_source::State source=module_source::begin(true);
        let usize prepared=module_source::finish_until(entries::index(ref selected),ref mut source,deadline)?;
        return compile_prepared_until(ref selected,ref source,image_limit,plan,deadline);
    }
    var images::Builder builder=switch(images::builder(4096)){
        case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(5,0)));}
    };
    var candidate::Program code=candidate::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let bool references=compiler::lower_modules(ref selected,ref mut builder,ref mut code)?;
    if(references){return finish_references(ref selected,ref builder,ref code,image_limit,plan,0);}
    return finish_legacy(ref selected,ref code.body,plan,0);
}
// Called with completed source work built from this exact Entry.
pub fn Result<Program,diagnostics::Error> compile_prepared_until(ref entries::Entry selected,
    ref module_source::State source,usize image_limit,ref mut retention::Plan plan,usize deadline){
    var images::Builder builder=images::full_builder();
    var candidate::Program code=candidate::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let bool references=compiler::lower_modules_prepared_until(selected,source,ref mut builder,ref mut code,false,deadline)?;
    if(clock::expired(deadline)){return .err(diagnostics::absent(errors::absent(errors::deadline_kind(),0)));}
    if(references){return finish_references(selected,ref builder,ref code,image_limit,plan,deadline);}
    return finish_legacy(selected,ref code.body,plan,deadline);
}
@link_name("bc_runtime_engine_reserve_compile_candidate") @ffi_borrow(storage) @ffi_borrow(cleared)
unsafe extern C fn u32 reserve_candidate_raw(ptr mut void storage,usize entry,u32 references,ptr mut usize cleared);
fn void seed_lowered(ref mut candidate::Program code,ref mut images::Builder literals,
    ref mut signature_scan::State signatures,ref mut compiler::BodyProgress progress,
    ref mut lexer::State token,ref mut locals::Table names,ref mut loops::State flow,ref mut body_work::State cursor,
    usize entry,bool references){
    *code=candidate::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    *literals=images::full_builder();
    *signatures=signature_scan::indexed(entry,references);
    *progress=compiler::begin_module_bodies();
    *token=lexer::empty();
    *names=locals::empty();
    *flow=loops::empty();
    *cursor=body_work::begin(0,false);
}
pub fn bool advance_lowered_storage(ref mut vec::Vec<Lowered> storage,usize entry,bool references,ref mut usize cleared){
    assert(vec::len<Lowered>(storage)==0);
    return unsafe{reserve_candidate_raw(storage as ptr mut void,entry,if(references){1}else{0},cleared as ptr mut usize)}==0;
}

pub fn bool signatures_done(ref Lowered lowered){return lowered.signatures.done;}
pub fn ref candidate::Program lowered_code(ref Lowered lowered){return ref lowered.code;}
@link_name("bc_runtime_engine_begin_input_retention")
@ffi_borrow(candidate)
unsafe extern C fn u32 begin_input_retention_raw(ptr mut void candidate);
@link_name("bc_runtime_engine_copy_input_retention")
@ffi_borrow(candidate) @ffi_borrow(snapshot) @ffi_borrow(copied)
unsafe extern C fn u32 copy_input_retention_raw(ptr mut void candidate,ptr void snapshot,ptr mut usize copied);
@link_name("bc_runtime_engine_seal_input_retention")
@ffi_borrow(candidate)
unsafe extern C fn u32 seal_input_retention_raw(ptr mut void candidate,usize copied);
@link_name("bc_runtime_engine_take_input_retention")
@ffi_borrow(candidate) @ffi_borrow(outgoing)
unsafe extern C fn void take_input_retention_raw(ptr mut void candidate,ptr mut void outgoing);
pub fn u32 begin_input_retention(ref mut Lowered lowered){
    return unsafe{begin_input_retention_raw(lowered as ptr mut void)};
}
pub fn u32 copy_input_retention(ref mut Lowered lowered,ref sources::Snapshot snapshot,ref mut usize copied){
    return unsafe{copy_input_retention_raw(lowered as ptr mut void,snapshot as ptr void,copied as ptr mut usize)};
}
pub fn u32 seal_input_retention(ref mut Lowered lowered,usize copied){
    return unsafe{seal_input_retention_raw(lowered as ptr mut void,copied)};
}
pub fn vec::Vec<input_programs::Program> take_input_retention(ref mut Lowered lowered){
    var vec::Vec<input_programs::Program> outgoing=vec::empty<input_programs::Program>();
    unsafe{take_input_retention_raw(lowered as ptr mut void,ref mut outgoing as ptr mut void)};
    return outgoing;
}
pub fn u8[16] output_static_kinds(ref Lowered lowered){
    let ref output_work::Pending proof=vec::at<output_work::Pending>(ref lowered.output_proof,0);
    let ref proof_work::State canonical=ref proof.state.canonical;
    return canonical.sites.result.kinds;
}
@link_name("bc_runtime_engine_compile_proof_storage")
@ffi_borrow(candidate)
unsafe extern C fn usize proof_storage_raw(ptr void candidate);
pub fn usize proof_storage_bytes(ref Lowered lowered){return unsafe{proof_storage_raw(lowered as ptr void)};}
pub fn Result<usize,diagnostics::Error> proof_payload(ref Lowered lowered){
    if(!lowered.references){return .ok(0);}
    return switch(images::planned_payload(ref lowered.literals)){
        case .ok(v):{.ok(v)}case .err(_):{.err(diagnostics::absent(errors::absent(5,0)))}
    };
}
pub fn usize proof_image_limit(ref Lowered lowered,usize limit){
    return if(lowered.references){limit}else{images::metadata_charge()};
}
@link_name("bc_runtime_engine_begin_compile_proof")
@ffi_borrow(candidate)
unsafe extern C fn u32 open_proof_raw(ptr mut void candidate,u32 input);
fn void seed_proof(ref mut proof_work::State proof,bool input,bool references){
    proof_work::seed_plain(proof,input,references);
}
fn diagnostics::Error missing_proof(){return diagnostics::absent(errors::absent(5,0));}
pub fn Result<usize,diagnostics::Error> begin_proof(ref mut Lowered lowered,bool input){
    let u32 status=unsafe{open_proof_raw(lowered as ptr mut void,if(input){1}else{0})};
    return if(status==0){.ok(0)}else{.err(diagnostics::absent(errors::make(15,0)))};
}
@link_name("bc_runtime_engine_compile_image_storage")
@ffi_borrow(candidate)
unsafe extern C fn usize image_storage_raw(ptr void candidate);
@link_name("bc_runtime_engine_step_compile_freeze")
@ffi_borrow(candidate) @ffi_borrow(work) @ffi_borrow(fuel) @ffi_borrow(failure)
unsafe extern C fn u32 step_freeze_raw(ptr mut void candidate,ptr mut void work,usize image_limit,
    usize deadline,ptr mut usize fuel,ptr mut void failure);
pub fn usize image_storage_bytes(ref Lowered lowered){return unsafe{image_storage_raw(lowered as ptr void)};}
pub fn Result<bool,diagnostics::Error> advance_freeze(ref mut Lowered lowered,ref mut images::FreezeWork work,
    usize image_limit,usize deadline,ref mut usize fuel){
    var diagnostics::Error failure=missing_proof();
    let u32 status=unsafe{step_freeze_raw(lowered as ptr mut void,work as ptr mut void,image_limit,
        deadline,fuel as ptr mut usize,ref mut failure as ptr mut void)};
    return if(status<=1){.ok(status==1)}else{.err(failure)};
}
fn u32 advance_freeze_inner(ref images::Builder builder,ref mut vec::Vec<images::Image> storage,
    ref mut images::FreezeWork work,usize image_limit,usize deadline,ref mut usize fuel,ref mut diagnostics::Error failure){
    return switch(images::advance_freeze(builder,storage,work,image_limit,deadline,fuel)){
        case .ok(done):{if(done){1}else{0}}case .err(e):{*failure=diagnostics::absent(e);2}
    };
}
@link_name("bc_runtime_engine_advance_compile_proof")
@ffi_borrow(candidate) @ffi_borrow(selected) @ffi_borrow(meter) @ffi_borrow(failure)
unsafe extern C fn u32 advance_proof_raw(ptr mut void candidate,ptr void selected,ptr mut void meter,ptr mut void failure);
fn u32 advance_proof_inner(ref candidate::Program code,ref vec::Vec<images::Image> storage,
    ref mut proof_work::State proof,ref modules::Index index,ref mut budget::State meter,ref mut diagnostics::Error failure){
    return switch(programs::advance_pending(code,storage,proof,meter)){
        case .ok(done):{if(done){1}else{0}}case .err(e):{*failure=proof_error(index,e,ref code.body);2}
    };
}
pub fn Result<bool,diagnostics::Error> advance_proof(ref modules::Index index,ref mut Lowered lowered,ref mut budget::State meter){
    var diagnostics::Error failure=missing_proof();
    let u32 status=unsafe{advance_proof_raw(lowered as ptr mut void,index as ptr void,
        meter as ptr mut void,ref mut failure as ptr mut void)};
    return if(status<=1){.ok(status==1)}else{.err(failure)};
}
@link_name("bc_runtime_engine_begin_ordinary_retention")
@ffi_borrow(candidate)
unsafe extern C fn u32 begin_ordinary_retention_raw(ptr mut void candidate);
@link_name("bc_runtime_engine_copy_ordinary_retention")
@ffi_borrow(candidate) @ffi_borrow(snapshot) @ffi_borrow(copied)
unsafe extern C fn u32 copy_ordinary_retention_raw(ptr mut void candidate,ptr void snapshot,ptr mut usize copied);
@link_name("bc_runtime_engine_seal_ordinary_retention")
@ffi_borrow(candidate)
unsafe extern C fn u32 seal_ordinary_retention_raw(ptr mut void candidate,usize copied);
@link_name("bc_runtime_engine_take_ordinary_retention")
@ffi_borrow(candidate) @ffi_borrow(outgoing)
unsafe extern C fn void take_ordinary_retention_raw(ptr mut void candidate,ptr mut void outgoing);
fn u32 begin_retention_inner(ref proof_work::State proof,ref mut vec::Vec<Program> outgoing){
    if(!proof.done || proof.input || proof.output ||
        vec::len<Program>(outgoing)!=0 || vec::capacity<Program>(outgoing)!=0){return 7;}
    var vec::Vec<Stored> retained=vec::empty<Stored>();
    if(!vec::reserve<Stored>(ref mut retained,1).is_ok){return 6;}
    return if(vec::push<Program>(outgoing,Program{.stored=retained}).is_ok){0}else{6};
}
pub fn u32 begin_ordinary_retention(ref mut Lowered lowered){
    return unsafe{begin_ordinary_retention_raw(lowered as ptr mut void)};
}
pub fn u32 copy_ordinary_retention(ref mut Lowered lowered,ref sources::Snapshot snapshot,ref mut usize copied){
    return unsafe{copy_ordinary_retention_raw(lowered as ptr mut void,snapshot as ptr void,copied as ptr mut usize)};
}
pub fn u32 seal_ordinary_retention(ref mut Lowered lowered,usize copied){
    return unsafe{seal_ordinary_retention_raw(lowered as ptr mut void,copied)};
}
pub fn vec::Vec<Program> take_ordinary_retention(ref mut Lowered lowered){
    var vec::Vec<Program> outgoing=vec::empty<Program>();
    unsafe{take_ordinary_retention_raw(lowered as ptr mut void,ref mut outgoing as ptr mut void)};
    return outgoing;
}
@link_name("bc_runtime_engine_binding") unsafe extern C fn void binding_raw(u32 number);
// The native owner transfers the child descriptors, keeping the candidate
// itself at its heap address during destruction.
fn void dispose_compile_candidate_parts(vec::Vec<proof_work::State> proof,vec::Vec<images::Image> image,
    vec::Vec<output_work::Pending> output,vec::Vec<input_programs::Program> input,
    vec::Vec<Program> ordinary,vec::Vec<compiler::ConditionalSlot> levels){}
fn void retain_candidate_dispose_binding(){
    let vec::Vec<proof_work::State> proof=vec::empty<proof_work::State>();
    let vec::Vec<images::Image> image=vec::empty<images::Image>();
    let vec::Vec<output_work::Pending> output=vec::empty<output_work::Pending>();
    let vec::Vec<input_programs::Program> input=vec::empty<input_programs::Program>();
    let vec::Vec<Program> ordinary=vec::empty<Program>();
    let vec::Vec<compiler::ConditionalSlot> levels=vec::empty<compiler::ConditionalSlot>();
    unsafe{binding_raw(47)};dispose_compile_candidate_parts(proof,image,output,input,ordinary,levels);
}
fn void retain_seed_binding(){
    var candidate::Program code=candidate::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    var images::Builder literals=images::full_builder();
    var signature_scan::State signatures=signature_scan::indexed(0,false);
    var compiler::BodyProgress progress=compiler::begin_module_bodies();
    var lexer::State token=lexer::empty();
    var locals::Table names=locals::empty();
    var loops::State flow=loops::empty();
    var body_work::State cursor=body_work::begin(0,false);
    unsafe{binding_raw(65)};seed_lowered(ref mut code,ref mut literals,ref mut signatures,
        ref mut progress,ref mut token,ref mut names,ref mut flow,ref mut cursor,0,false);
}
pub fn void retain_proof_binding(ref entries::Entry selected){
    retain_candidate_dispose_binding();
    retain_seed_binding();
    let candidate::Program code=candidate::Program{.body=ir::empty(),.parameters=[0;128],.results=[0;16],.origins=[0;16]};
    let images::Builder builder=images::full_builder();var proof_work::State proof=proof_work::empty_ordinary();
    var vec::Vec<images::Image> storage=vec::empty<images::Image>();
    var vec::Vec<Program> outgoing=vec::empty<Program>();
    var budget::State meter=budget::empty();
    var diagnostics::Error diagnostic=diagnostics::absent(errors::absent(5,0));
    let ref modules::Index index=entries::index(selected);
    unsafe{binding_raw(50)};discard advance_proof_inner(ref code,ref storage,ref mut proof,index,ref mut meter,ref mut diagnostic);
    unsafe{binding_raw(53)};seed_proof(ref mut proof,false,false);
    unsafe{binding_raw(52)};discard begin_retention_inner(ref proof,ref mut outgoing);
    var images::FreezeWork freeze=images::freeze_work();var usize fuel=budget::unlimited();
    unsafe{binding_raw(59)};discard advance_freeze_inner(ref builder,ref mut storage,ref mut freeze,0,0,ref mut fuel,ref mut diagnostic);
}
fn diagnostics::Error error(ref entries::Entry selected,errors::Error e){
    return if(e.offset==0){diagnostics::absent(e)}else{diagnostics::map_unscoped(modules::snapshot(entries::index(selected)),e)};
}
// Verifier offsets are instruction indices; source-lowering offsets are bytes.
// Header-wide failures and image quotas have no authenticated source location.
fn diagnostics::Error admission_error(ref entries::Entry selected,programs::Error failure,ref ir::Program code){
    return proof_error(entries::index(selected),failure,code);
}
fn diagnostics::Error proof_error(ref modules::Index index,programs::Error failure,ref ir::Program code){
    let errors::Error e=compiler::public_error(failure);
    return switch(failure.kind){
        case .Literal:{diagnostics::absent(e)}
        case .Code:{if(e.offset==0 || e.offset>=code.count){diagnostics::absent(e)}
            else{let errors::Error source=errors::make(e.kind,code.offsets[e.offset]);
                if(source.offset==0){diagnostics::absent(source)}else{diagnostics::map_unscoped(modules::snapshot(index),source)}}}
    };
}
fn Result<Program,diagnostics::Error> finish_legacy(ref entries::Entry selected,ref ir::Program code,ref mut retention::Plan plan,usize deadline){
    if(!retention::admit(plan,0).is_ok){return .err(diagnostics::absent(errors::make(retention::quota_kind(),0)));}
    return switch(programs::retain_public_legacy_until(code,deadline)){
        case .ok(v):{retain(selected,v)}case .err(e):{.err(admission_error(selected,e,code))}
    };
}
fn Result<Program,diagnostics::Error> finish_references(ref entries::Entry selected,ref images::Builder builder,
    ref candidate::Program code,usize image_limit,ref mut retention::Plan plan,usize deadline){
    let usize payload=switch(images::planned_payload(builder)){case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(5,0)));}};
    if(!retention::admit(plan,payload).is_ok){return .err(diagnostics::absent(errors::make(retention::quota_kind(),0)));}
    let images::Image image=switch(images::freeze(builder,image_limit)){
        case .ok(v):{v}case .err(e):{return .err(error(selected,compiler::public_error(programs::Error{.kind=.Literal,.code=errors::make(0,0),.literal=e})));}
    };
    return switch(programs::retain_reference_returns_until(code,image,image_limit,deadline)){
        case .ok(v):{retain(selected,programs::retain_public_references(v))}
        case .err(e):{.err(admission_error(selected,e,ref code.body))}
    };
}
// Source duplication and final owning construction happen after compiler scratch
// and complete admission have returned; none of these slots burden that stack.
fn Result<Program,diagnostics::Error> retain(ref entries::Entry selected,programs::PublicProgram code){
    var vec::Vec<Stored> stored=vec::empty<Stored>();
    let usize reserved=switch(vec::reserve<Stored>(ref mut stored,1)){
        case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(15,0)));}
    };
    let sources::Snapshot retained=switch(sources::duplicate(modules::snapshot(entries::index(selected)))){
        case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(15,0)));}
    };
    let usize placed=switch(vec::push<Stored>(ref mut stored,Stored{.sources=retained,.code=code})){
        case .ok(v):{v}case .err(_):{return .err(diagnostics::absent(errors::make(15,0)));}
    };
    return .ok(Program{.stored=stored});
}
fn ref Stored stored(ref Program program){return vec::at<Stored>(ref program.stored,0);}
pub fn ref sources::Snapshot snapshot(ref Program program){return ref stored(program).sources;}
pub fn ref ir::Program body(ref Program program){return programs::public_body(ref stored(program).code);}
pub fn u8 profile(ref Program program){return programs::public_profile(ref stored(program).code);}
pub fn Result<i64,diagnostics::Error> run(ref Program program,usize fuel){
    return switch(programs::run_public(ref stored(program).code,fuel)){
        case .ok(v):{.ok(v)}case .err(e):{.err(if(e.offset==0){diagnostics::absent(e)}else{diagnostics::map_unscoped(ref stored(program).sources,e)})}
    };
}
