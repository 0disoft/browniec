module engine_step_tests;
import lexer as lexer;
import runtime_engine as engine;
import runtime_live_memory as live;
import runtime_program_memory as memory;
import runtime_input as inputs;
import module_output_program as programs;
import slice_result_machine as machine;
import module_entry as entries;
import module_input_entry as input_entries;
import module_index as modules;
import source_snapshot as sources;
import source_error as diagnostics;
import errors as errors;
import fuel as meter;
import std::bytes as bytes;
import engine_lifecycle_tests as lifecycle;
import runtime_policy as policy;
import runtime_run_config as configs;
import project_manifest as projects;
import anchored_source_loader as anchored;
import literal_collection as literals;
import literal_source as literal_source;
import static_image as images;
import source_context as context;
import source_context_work as collecting;
import module_source_work as module_source;
import metadata_budget as budget;
import struct_scan_work as record_scan;

import output_return_ir as return_ir;
import functions as functions;
import ir as ir;
import array_meta as arrays;
import compile_type_budget as compile_types;

// Engine.step fixtures only. The parent owns native transport and integration.
unsafe extern C fn usize probe_live();
unsafe extern C fn usize probe_live_bytes();
unsafe extern C fn usize probe_attempts();
unsafe extern C fn usize bc_runtime_engine_test_compile_next(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_freeze_position(ptr void owner,u32 cursor);
unsafe extern C fn usize bc_runtime_engine_test_compile_view_cursor(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_compile_phase(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_legacy_verifier_flow(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_legacy_reborrow_cursor(ptr void owner,u32 site);
unsafe extern C fn usize bc_runtime_engine_test_compile_fuel(ptr void owner);
unsafe extern C fn void bc_runtime_engine_test_set_compile_fuel(ptr mut void owner,usize fuel);
unsafe extern C fn u32 bc_runtime_engine_test_output_reborrow(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_finalization_cursor(ptr void owner,u32 phase);
unsafe extern C fn usize bc_runtime_engine_test_loop_patch_cursor(ptr void owner,u8 phase);
unsafe extern C fn usize bc_runtime_engine_test_body_bindings(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_post_rewind(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_body_token_visits(ptr void owner,u8 phase);
unsafe extern C fn usize bc_runtime_engine_test_body_operand_visits(ptr void owner,u8 request);
unsafe extern C fn usize bc_runtime_engine_test_declaration_header_visits(ptr void owner,u8 request);
unsafe extern C fn usize bc_runtime_engine_test_initializer_probe_visits(ptr void owner,u8 phase);
unsafe extern C fn usize bc_runtime_engine_test_body_finish_cursor(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_aggregate_cursor(ptr void owner,u8 phase);
unsafe extern C fn usize bc_runtime_engine_test_origin_cursor(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_between_cases(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_inside_nested_scope(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_origin_statements(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_array_operand(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_nested_operator(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_argument(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_binding_range(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_origin_in_range(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_borrowed_return_count(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_compile_copied(ptr void owner);
unsafe extern C fn usize bc_runtime_engine_test_compile_copy_bytes();
unsafe extern C fn usize bc_runtime_engine_test_plain_compile_copy_bytes(u32 input);
unsafe extern C fn void bc_runtime_engine_test_seed(ptr mut void owner,u32 kind);
unsafe extern C fn void bc_runtime_engine_test_proof_begin();
unsafe extern C fn void bc_runtime_engine_test_expire_in_proof(usize deadline);
unsafe extern C fn void bc_runtime_engine_test_expire_in_output_prepare(usize deadline,u8 stage);
unsafe extern C fn void bc_runtime_engine_test_output_prepare_stopped();
unsafe extern C fn void bc_runtime_engine_test_begin_direct_retention(usize deadline,u32 mode);
unsafe extern C fn void bc_runtime_engine_test_end_direct_retention();
unsafe extern C fn void bc_runtime_engine_test_expire_in_plan(usize deadline,u8 scan,u8 kind);
unsafe extern C fn void bc_runtime_engine_test_plan_stopped();
unsafe extern C fn void bc_runtime_engine_test_expire_in_ordinary_proof(usize deadline,u8 phase);
unsafe extern C fn void bc_runtime_engine_test_expire_in_context(usize deadline);
unsafe extern C fn usize bc_runtime_engine_test_context_files();
unsafe extern C fn void bc_runtime_engine_test_expire_in_feature_comment(usize deadline);
unsafe extern C fn void bc_runtime_engine_test_feature_stopped();
unsafe extern C fn void bc_runtime_engine_test_expire_in_literal(usize deadline);
unsafe extern C fn void bc_runtime_engine_test_literal_stopped();
unsafe extern C fn void bc_runtime_engine_test_expire_in_signature(usize deadline,u32 pass);
unsafe extern C fn void bc_runtime_engine_test_signature_stopped(u32 single_pass);
unsafe extern C fn void bc_runtime_engine_test_expire_in_origin(usize deadline,u32 pass);
unsafe extern C fn void bc_runtime_engine_test_origin_stopped(u32 single_pass);
unsafe extern C fn void bc_runtime_engine_test_expire_in_record_scan(usize deadline,u8 stage);
unsafe extern C fn void bc_runtime_engine_test_record_scan_stopped();
unsafe extern C fn void bc_runtime_engine_test_expire_in_body(usize deadline);
unsafe extern C fn usize bc_runtime_engine_test_conditional_cleared(ptr void owner);
unsafe extern C fn u32 bc_runtime_engine_test_conditional_between_arms(ptr void engine);
unsafe extern C fn u32 bc_runtime_engine_test_conditional_in_expression(ptr void engine,u32 expression_kind);
unsafe extern C fn void bc_runtime_engine_test_body_stopped();
unsafe extern C fn usize bc_runtime_engine_test_proof_count();
unsafe extern C fn void bc_runtime_engine_test_fail(i64 count);
unsafe extern C fn void bc_runtime_engine_test_inject_cleanup_fault();
unsafe extern C fn void bc_runtime_engine_test_toggle_execution_ledger(ptr mut void owner);
unsafe extern C fn void bc_runtime_engine_test_inject_output_fault(u32 stage);
unsafe extern C fn usize bc_runtime_engine_test_project_path(ptr mut u8 out,usize capacity);
unsafe extern C fn usize bc_runtime_engine_monotonic_ticks();
unsafe extern C fn void bc_runtime_engine_test_set_clock(usize ticks);
unsafe extern C fn void bc_runtime_engine_test_clock_advance(usize read,usize ticks);
unsafe extern C fn usize bc_runtime_engine_test_handle_count();
unsafe extern C fn void bc_runtime_engine_test_use_os_clock();
unsafe extern C fn void bc_runtime_engine_test_wait_for_clock(usize start,usize elapsed);
struct Heap { usize blocks; usize bytes; }
fn Heap heap(){return Heap{.blocks=unsafe{probe_live()},.bytes=unsafe{probe_live_bytes()}};}
fn void same_heap(ref Heap h){assert(unsafe{probe_live()}==h.blocks && unsafe{probe_live_bytes()}==h.bytes);}
fn usize id(Result<usize,engine::Error> r){return switch(r){case .ok(v):{v}case .err(_):{assert(false);0}};}
fn engine::Event event(Result<engine::Event,engine::Error> r){return switch(r){
    case .ok(v):{v}case .err(_):{assert(false);engine::Event{.kind=0,.value=0,
        .diagnostic=diagnostics::absent(errors::make(0,0)),.remaining=0,.fuel_known=false}}
};}
fn void rejected(Result<engine::Event,engine::Error> r,u32 status){switch(r){
    case .ok(_):{assert(false);}case .err(e):{assert(e.status==status);}
};}
fn void rejected_take(Result<engine::Output,engine::Error> r,u32 status){switch(r){
    case .ok(_):{assert(false);}case .err(e):{assert(e.status==status);}
};}
fn void same_diagnostic(diagnostics::Error a,diagnostics::Error b){
    assert(a.code.kind==b.code.kind && a.code.offset==b.code.offset);
    assert(a.at.source==b.at.source && a.at.start==b.at.start && a.at.end==b.at.end);
}
fn void same_event(engine::Event a,engine::Event b){
    assert(a.kind==b.kind && a.value==b.value && a.remaining==b.remaining && a.fuel_known==b.fuel_known);
    same_diagnostic(a.diagnostic,b.diagnostic);
}
fn u8 state_number(engine::InstanceState state){
    return switch(state){
        case .Ready:{0}case .Running:{1}case .WaitingHost:{2}case .Stopping:{3}case .Terminal:{4}
    };
}
fn engine::Event status_event(ref engine::Engine e,usize i,engine::InstanceState expected){
    return switch(engine::instance_status(e,i)){
        case .ok(v):{assert(state_number(v.state)==state_number(expected));v.event}
        case .err(e):{event(.err(e))}
    };
}
fn live::Observation instance(ref engine::Engine e){return switch(engine::instance_memory(e)){
    case .ok(v):{v}case .err(_):{assert(false);live::Observation{
        .instance_limit=0,.instances_limit=0,.current=0,.peak=0,.closed=false}}
};}
fn memory::Observation retained(ref engine::Engine e){return switch(engine::program_memory(e)){
    case .ok(v):{v}case .err(_):{assert(false);memory::Observation{
        .engine_limit=0,.program_limit=0,.programs_limit=0,.control_bytes=0,.program_bytes=0,
        .program_peak=0,.tracked_bytes=0,.tracked_peak=0,.closed=false,.working_limit=0,.working_peak=0,.external_bytes=0,.compile_source_bytes=0}}
};}
fn void ledger(ref engine::Engine e,usize current){
    let live::Observation l=instance(e);let memory::Observation m=retained(e);
    assert(l.current==current && current<=l.peak && l.peak<=l.instances_limit && !l.closed);
    assert(m.external_bytes==current && m.tracked_bytes==m.control_bytes+m.program_bytes+current+m.compile_source_bytes);
    assert(m.tracked_bytes<=m.tracked_peak && m.tracked_peak<=m.engine_limit && !m.closed);
}
fn void unchanged(ref engine::Engine e,live::Observation l,memory::Observation m){
    let live::Observation a=instance(e);let memory::Observation b=retained(e);
    assert(a.current==l.current && a.peak==l.peak && a.closed==l.closed);
    assert(a.instance_limit==l.instance_limit && a.instances_limit==l.instances_limit);
    assert(b.control_bytes==m.control_bytes && b.program_bytes==m.program_bytes && b.program_peak==m.program_peak);
    assert(b.external_bytes==m.external_bytes && b.tracked_bytes==m.tracked_bytes && b.tracked_peak==m.tracked_peak);
    assert(b.working_peak==m.working_peak && b.closed==m.closed);
}
fn void counts(ref mut engine::Engine e,usize codes,usize owners,usize pins){switch(engine::inspect(e)){
    case .ok(v):{assert(v.programs==codes && v.instances==owners && v.pins==pins && !v.closed);}
    case .err(_):{assert(false);}
};}
fn void destroy(ref mut engine::Engine e,usize i){assert(id(engine::destroy_instance(e,i))==i);}
fn void release(ref mut engine::Engine e,usize p){assert(id(engine::release_program(e,p))==p);}
fn void close(ref mut engine::Engine e){assert(id(engine::destroy(e))==0);}
fn Result<engine::Engine,u8> created(){return switch(engine::create(
    engine::Limits{.programs=4,.instances=4,.fuel=16000000})){
    case .ok(v):{.ok(v)}case .err(_):{.err(1)}
};}
fn Result<modules::Index,u8> indexed(ref u8[] source){
    var sources::Builder b=switch(sources::builder(4096,4096)){case .ok(v):{v}case .err(_):{return .err(2);}};
    if(!sources::add(ref mut b,b"app.brc",source).is_ok){return .err(3);}
    let sources::Snapshot s=switch(sources::freeze(ref b)){case .ok(v):{v}case .err(_):{return .err(4);}};
    return switch(modules::build(s)){case .ok(v):{.ok(v)}case .err(_):{.err(5)}};
}
fn Result<entries::Entry,u8> selected(ref u8[] source){return switch(entries::select_i32(indexed(source)?,b"app",b"chosen")){
    case .ok(v):{.ok(v)}case .err(_):{.err(6)}
};}
fn Result<input_entries::InputEntry,u8> selected_input(ref u8[] source){return switch(input_entries::select_i32_input(indexed(source)?,b"app",b"chosen")){
    case .ok(v):{.ok(v)}case .err(_):{.err(7)}
};}
fn Result<usize,u8> compiled(ref mut engine::Engine e,ref u8[] source,bool input){
    if(input){return .ok(id(engine::compile_input_output(e,selected_input(source)?,65536)));}
    return .ok(id(engine::compile_output(e,selected(source)?,65536)));
}
fn Result<inputs::Snapshot,u8> captured(ref u8[] data){
    var usize fuel=0;return switch(inputs::snapshot(data,inputs::hard_limit(),0,ref mut fuel)){
        case .ok(v):{.ok(v)}case .err(_):{.err(8)}
    };
}
fn Result<usize,u8> bound(ref mut engine::Engine e,usize p,ref u8[] data,usize fuel,usize limit){
    return .ok(id(engine::create_input_output_instance(e,p,captured(data)?,fuel,limit,true)));
}
fn Result<engine::Output,u8> take(ref mut engine::Engine e,usize i){return switch(engine::take_output(e,i)){
    case .ok(v):{.ok(v)}case .err(_):{.err(9)}
};}
fn engine::Event completion(ref engine::Output o){
    let programs::Completion c=engine::output_completion(o);
    return engine::Event{.kind=if(c.success){1}else{2},.value=c.value,.remaining=c.remaining,
        .diagnostic=c.diagnostic,.fuel_known=true};
}
fn void output_matches(ref engine::Output a,ref engine::Output b){
    same_event(completion(a),completion(b));
    let programs::Completion x=engine::output_completion(a);let programs::Completion y=engine::output_completion(b);
    assert(x.emits==y.emits && x.output_bytes==y.output_bytes);
    assert(engine::output_available(a)==engine::output_available(b));
    assert(bytes::equal(engine::output_view(a),engine::output_view(b)));
}
fn Result<engine::Output,u8> synchronous(ref mut engine::Engine e,usize p,ref u8[] data,usize fuel,usize limit){
    let usize i=bound(e,p,data,fuel,limit)?;
    let engine::Event done=event(engine::execute_once(e,i));let engine::Output o=take(e,i)?;
    same_event(done,completion(ref o));destroy(e,i);return .ok(o);
}
fn engine::Event prepare(ref mut engine::Engine e,usize i,usize p,usize limit){
    let usize before=instance(e).current;let usize charge=id(engine::required_pending_bytes(e,p,limit));
    let engine::Event pending=event(engine::prepare_instance(e,i));
    assert(pending.kind==4 && pending.value==0 && pending.fuel_known && pending.diagnostic.code.kind==0);
    same_event(pending,event(engine::observe(e,i)));ledger(e,before+charge);return pending;
}
// Deny even the first SDK allocation on every resume, including terminal seal.
fn engine::Event tick(ref mut engine::Engine e,usize i,usize quantum){
    let engine::Event before=event(engine::observe(e,i));assert(before.kind==4);
    let Heap h=heap();let usize attempts=unsafe{probe_attempts()};let usize charge=instance(e).current;
    unsafe{bc_runtime_engine_test_fail(0)};
    let Result<engine::Event,engine::Error> r=engine::step_instance(e,i,quantum);
    unsafe{bc_runtime_engine_test_fail(-1)};
    let engine::Event after=event(r);assert(unsafe{probe_attempts()}==attempts);
    assert(after.kind==4 || after.kind==1 || after.kind==2);
    assert(after.fuel_known && after.remaining<=before.remaining);
    same_event(after,event(engine::observe(e,i)));
    if(after.kind==4){same_heap(ref h);ledger(e,charge);assert(after.value==0 && after.diagnostic.code.kind==0);}
    return after;
}
fn engine::Event finish(ref mut engine::Engine e,usize i,usize quantum){
    var engine::Event state=event(engine::observe(e,i));var usize calls=0;
    while(state.kind==4){assert(calls<10000);state=tick(e,i,quantum);calls+=1;}return state;
}
fn void sealed_balance(ref engine::Engine e,ref Heap ready,usize input,bool success,usize limit){
    let usize bytes=if(success){72+limit}else{0};ledger(e,input+bytes);
    assert(unsafe{probe_live_bytes()}==ready.bytes+bytes);
    let usize blocks=if(!success){0}else if(limit==0){1}else{2};
    assert(unsafe{probe_live()}==ready.blocks+blocks);
}
fn void frozen(ref mut engine::Engine e,usize i,engine::Event first){
    let Heap h=heap();let usize attempts=unsafe{probe_attempts()};
    let live::Observation l=instance(e);let memory::Observation m=retained(e);var usize n=0;
    while(n<2){
        rejected(engine::step_instance(e,i,1),11);rejected(engine::step_instance(e,i,4096),11);
        rejected(engine::execute_once(e,i),11);same_event(first,event(engine::cancel_ready(e,i)));
        same_event(first,event(engine::observe(e,i)));
        same_event(first,status_event(e,i,.Terminal));n+=1;
    }
    assert(unsafe{probe_attempts()}==attempts);same_heap(ref h);unchanged(e,l,m);
}
fn void invalid(ref mut engine::Engine e,usize i){
    let engine::Event before=event(engine::observe(e,i));let Heap h=heap();
    let live::Observation l=instance(e);let memory::Observation m=retained(e);
    let usize attempts=unsafe{probe_attempts()};let usize[3] quanta=[0,4097,18446744073709551615];
    var usize n=0;while(n<quanta.len){
        rejected(engine::step_instance(e,i,quanta[n]),1);
        same_event(before,event(engine::observe(e,i)));same_heap(ref h);unchanged(e,l,m);n+=1;
    }
    assert(unsafe{probe_attempts()}==attempts);
}

// Group 1: fixed and mixed dispatch budgets, CALL/RET, array places and binary
// input. Lockstep with the saved carrier detects over-dispatch before terminal.
fn Result<usize,u8> fixed_and_mixed_quanta(){
    let ref u8[] source=b"module app;fn ref u8[] tail(ref u8[] data){return data[1..];}fn i32 rhs(){return 42;}pub fn i32 chosen(ref u8[] data){var a=[0,0];a[1]=rhs();var i32 n=0;while(n<4){let ref u8[] part=tail(ref data);output::emit(ref part);n+=1;}return a[1];}";
    let programs::Program code=switch(programs::compile_input(selected_input(source)?,65536)){
        case .ok(v):{v}case .err(_):{return .err(10);}
    };
    let inputs::Snapshot input=captured(b"!\x00I")?;
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let engine::Output baseline=synchronous(ref mut e,p,b"!\x00I",16000000,16)?;
    assert(completion(ref baseline).kind==1 && completion(ref baseline).value==42);
    assert(bytes::equal(engine::output_view(ref baseline),b"\x00I\x00I\x00I\x00I"));
    let usize[6] quanta=[1,2,3,7,64,4096];var usize variant=0;
    while(variant<7){
        var machine::Machine oracle=switch(engine::prepare_pending_output(ref code,ref input,16000000,16,true)){
            case .ok(v):{v}case .err(_):{return .err(11);}
        };
        let usize i=bound(ref mut e,p,b"!\x00I",16000000,16)?;
        let usize input_charge=instance(ref e).current;let Heap ready=heap();
        var engine::Event state=prepare(ref mut e,i,p,16);
        assert(state.remaining==machine::observe(ref oracle).remaining);var usize calls=0;
        while(state.kind==4){
            assert(calls<10000);let usize q=if(variant==6){quanta[calls%6]}else{quanta[variant]};
            let machine::Meta before=machine::observe(ref oracle);
            let machine::Meta expected=switch(engine::advance_pending_output(ref mut oracle,ref code,ref input,q)){
                case .ok(v):{v}case .err(_):{return .err(12);}
            };
            assert(expected.stats.last<=q && expected.stats.calls==before.stats.calls+1);
            assert(expected.stats.dispatched==before.stats.dispatched+expected.stats.last);
            state=tick(ref mut e,i,q);calls+=1;
            if(expected.phase==1){assert(state.kind==4 && state.remaining==expected.remaining && expected.stats.last>0 && expected.stats.last<=q);}
            else{assert(expected.phase==2 && state.kind==1 && state.remaining+meter::output_seal()==expected.remaining);}
        }
        if(variant==5){assert(calls>1);}if(variant==0){assert(calls>2);}
        same_event(state,completion(ref baseline));sealed_balance(ref e,ref ready,input_charge,true,16);
        frozen(ref mut e,i,state);let engine::Output result=take(ref mut e,i)?;
        ledger(ref e,input_charge);rejected_take(engine::take_output(ref mut e,i),2);
        output_matches(ref result,ref baseline);destroy(ref mut e,i);ledger(ref e,0);
        output_matches(ref result,ref baseline);variant+=1;
    }
    release(ref mut e,p);close(ref mut e);assert(inputs::view(ref input).len==3);return .ok(0);
}

// Group 2: invalid calls preserve Ready and running VMs, then completion still
// agrees with execute_once. A synchronous terminal also rejects step.
fn Result<usize,u8> wrong_state_and_invalid_quanta(){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);var i32 n=0;while(n<64){n+=1;}return 42;}";
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let engine::Output baseline=synchronous(ref mut e,p,b"prefix",16000000,9)?;
    let usize i=bound(ref mut e,p,b"prefix",16000000,9)?;
    let engine::Event ready=event(engine::observe(ref mut e,i));let Heap h=heap();
    let live::Observation ready_memory=instance(ref e);let memory::Observation ready_retained=retained(ref e);
    let usize attempts=unsafe{probe_attempts()};
    rejected(engine::step_instance(ref mut e,i,1),3);same_event(ready,event(engine::observe(ref mut e,i)));
    same_heap(ref h);unchanged(ref e,ready_memory,ready_retained);
    assert(unsafe{probe_attempts()}==attempts);invalid(ref mut e,i);
    let engine::Event pending=prepare(ref mut e,i,p,9);invalid(ref mut e,i);
    rejected(engine::prepare_instance(ref mut e,i),3);rejected(engine::execute_once(ref mut e,i),3);
    same_event(pending,event(engine::observe(ref mut e,i)));rejected_take(engine::take_output(ref mut e,i),11);
    var usize n=0;while(n<32){assert(tick(ref mut e,i,1).kind==4);n+=1;}invalid(ref mut e,i);
    let engine::Event done=finish(ref mut e,i,7);same_event(done,completion(ref baseline));frozen(ref mut e,i,done);
    let engine::Output result=take(ref mut e,i)?;output_matches(ref result,ref baseline);destroy(ref mut e,i);
    let usize sync=bound(ref mut e,p,b"prefix",16000000,9)?;
    let engine::Event synchronous_done=event(engine::execute_once(ref mut e,sync));frozen(ref mut e,sync,synchronous_done);
    destroy(ref mut e,sync);rejected(engine::step_instance(ref mut e,sync,1),2);
    let usize cancelled=bound(ref mut e,p,b"prefix",16000000,9)?;
    let engine::Event stopped=event(engine::cancel_ready(ref mut e,cancelled));frozen(ref mut e,cancelled,stopped);
    destroy(ref mut e,cancelled);release(ref mut e,p);close(ref mut e);return .ok(0);
}

// Group 3: independent saved states survive two Engine moves and released pins.
// Taking/destroying a middle owner must not alter still-running peers.
fn Result<usize,u8> interleaved_moves_and_detached_output(){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){var i32 n=0;while(n<12){n+=1;}output::emit(ref data);return 42;}";
    var engine::Engine original=created()?;let usize p=compiled(ref mut original,source,true)?;
    let engine::Output baseline=synchronous(ref mut original,p,b"B\x00",16000000,7)?;
    let usize a=bound(ref mut original,p,b"A\xFF",16000000,5)?;
    let usize before_b=instance(ref original).current;
    let usize b=bound(ref mut original,p,b"B\x00",16000000,7)?;
    let usize b_input=instance(ref original).current-before_b;
    let usize c=bound(ref mut original,p,b"C!",16000000,9)?;
    let usize inputs_charge=instance(ref original).current;
    let engine::Event pa=prepare(ref mut original,a,p,5);
    let engine::Event pb=prepare(ref mut original,b,p,7);
    let engine::Event pc=prepare(ref mut original,c,p,9);
    release(ref mut original,p);var engine::Engine moved=original;counts(ref mut moved,1,3,3);
    lifecycle::warm(ref mut moved,a);
    assert(tick(ref mut moved,a,1).kind==4);same_event(pb,event(engine::observe(ref mut moved,b)));
    assert(tick(ref mut moved,b,2).kind==4);same_event(pc,event(engine::observe(ref mut moved,c)));
    assert(tick(ref mut moved,c,3).kind==4);let engine::Event ea=event(engine::observe(ref mut moved,a));
    assert(ea.remaining<pa.remaining);var engine::Engine e=moved;
    let engine::Event eb=finish(ref mut e,b,7);same_event(eb,completion(ref baseline));
    same_event(ea,event(engine::observe(ref mut e,a)));let engine::Event ec_pending=event(engine::observe(ref mut e,c));
    let engine::Output middle=take(ref mut e,b)?;output_matches(ref middle,ref baseline);
    rejected_take(engine::take_output(ref mut e,b),2);frozen(ref mut e,b,eb);destroy(ref mut e,b);
    same_event(ec_pending,event(engine::observe(ref mut e,c)));counts(ref mut e,1,2,2);
    let engine::Event ec=finish(ref mut e,c,1);let engine::Event done_a=finish(ref mut e,a,4096);
    assert(ec.kind==1 && done_a.kind==1);frozen(ref mut e,c,ec);frozen(ref mut e,a,done_a);
    let engine::Output tail=take(ref mut e,c)?;let engine::Output front=take(ref mut e,a)?;
    assert(bytes::equal(engine::output_view(ref tail),b"C!") && bytes::equal(engine::output_view(ref front),b"A\xFF"));
    ledger(ref e,inputs_charge-b_input);destroy(ref mut e,c);destroy(ref mut e,a);
    ledger(ref e,0);counts(ref mut e,0,0,0);close(ref mut e);
    output_matches(ref middle,ref baseline);assert(bytes::equal(engine::output_view(ref front),b"A\xFF"));
    assert(bytes::equal(engine::output_view(ref tail),b"C!"));return .ok(0);
}

// Group 4: emit executes before the long loop. Cancellation drops the staged
// prefix, Core/Machine/scratch and publication slot but retains bound input.
fn Result<usize,u8> running_cancel_refund_and_first_cause(){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);var a=[1,2];var i32 n=0;while(n<64){a[0]+=1;n+=1;}return a[0];}";
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let usize i=bound(ref mut e,p,b"prefix",16000000,12)?;
    let usize input=instance(ref e).current;let Heap ready=heap();
    same_event(event(engine::observe(ref mut e,i)),status_event(ref e,i,.Ready));
    let engine::Event pending=prepare(ref mut e,i,p,12);
    lifecycle::warm(ref mut e,i);
    var usize n=0;while(n<64){assert(tick(ref mut e,i,1).kind==4);n+=1;}
    let engine::Event running=event(engine::observe(ref mut e,i));assert(running.remaining<pending.remaining);
    rejected_take(engine::take_output(ref mut e,i),11);let usize attempts=unsafe{probe_attempts()};
    let engine::Event stopped=lifecycle::stop(ref mut e,i);
    assert(stopped.kind==3 && stopped.value==0 && stopped.fuel_known && stopped.remaining==running.remaining);
    assert(stopped.diagnostic.code.kind==0 && unsafe{probe_attempts()}==attempts);
    same_heap(ref ready);ledger(ref e,input);frozen(ref mut e,i,stopped);rejected_take(engine::take_output(ref mut e,i),2);
    destroy(ref mut e,i);ledger(ref e,0);release(ref mut e,p);close(ref mut e);return .ok(0);
}

fn Result<engine::Event,u8> parity(ref u8[] source,ref u8[] data,usize budget,usize limit,usize quantum,u8 kind,u8 error,usize emits){
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let engine::Output baseline=synchronous(ref mut e,p,data,budget,limit)?;
    assert(completion(ref baseline).kind==kind && completion(ref baseline).diagnostic.code.kind==error);
    assert(engine::output_completion(ref baseline).emits==emits);
    let usize i=bound(ref mut e,p,data,budget,limit)?;let usize input=instance(ref e).current;
    let Heap ready=heap();let engine::Event pending=prepare(ref mut e,i,p,limit);
    assert(pending.remaining<=budget);var engine::Event done=pending;
    if(kind==2){
        // Once failure is latched, repeated cancellation must preserve its
        // diagnostic and Fuel and finish cleanup, rather than spin Pending.
        var usize visits=0;while(done.kind==4){assert(visits<8192);
            let usize phase=id(engine::lifecycle_phase(ref e,i));
            if(phase>=7){let usize fuel=done.remaining;let usize attempts=unsafe{probe_attempts()};
                same_event(completion(ref baseline),status_event(ref e,i,.Stopping));
                rejected_take(engine::take_output(ref mut e,i),11);
                unsafe{bc_runtime_engine_test_fail(0)};let Result<engine::Event,engine::Error> stopped=engine::cancel_ready(ref mut e,i);
                unsafe{bc_runtime_engine_test_fail(-1)};done=event(stopped);
                assert(done.remaining==fuel && unsafe{probe_attempts()}==attempts);
            }else{done=tick(ref mut e,i,quantum);}visits+=1;
        }
    }else{done=finish(ref mut e,i,quantum);}
    same_event(done,completion(ref baseline));sealed_balance(ref e,ref ready,input,kind==1,limit);
    frozen(ref mut e,i,done);let engine::Output result=take(ref mut e,i)?;
    ledger(ref e,input);output_matches(ref result,ref baseline);rejected_take(engine::take_output(ref mut e,i),2);
    destroy(ref mut e,i);ledger(ref e,0);release(ref mut e,p);close(ref mut e);
    output_matches(ref result,ref baseline);
    if(kind==2){assert(!engine::output_available(ref result) && engine::output_view(ref result).len==0);}
    return .ok(done);
}
// Group 5: trap diagnostics retain offsets/spans and the emitted prefix never
// escapes. Exact Fuel succeeds; one less fails at seal; less again at dispatch.
fn Result<usize,u8> failures_and_exact_fuel(){
    let ref u8[] trap=b"module app;fn i32 divisor(ref u8[] data){return data[0] as i32;}pub fn i32 chosen(ref u8[] data){output::emit(ref b\"prefix\");return 42/divisor(ref data);}";
    let engine::Event failed=parity(trap,b"\x00",16000000,16,1,2,7,1)?;
    assert(failed.diagnostic.code.offset!=0 && failed.remaining>0);
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);var i32 n=0;while(n<64){n+=1;}return 42;}";
    var usize price=0;
    {
        var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
        let engine::Output full=synchronous(ref mut e,p,b"prefix",16000000,16)?;
        assert(completion(ref full).kind==1);price=16000000-completion(ref full).remaining;
        release(ref mut e,p);close(ref mut e);
    }
    assert(price>meter::output_seal()+17);
    let engine::Event exact=parity(source,b"prefix",price,16,1,1,0,1)?;
    assert(exact.remaining==0 && exact.value==42);
    let engine::Event seal=parity(source,b"prefix",price-1,16,4096,2,8,1)?;
    assert(seal.diagnostic.code.offset==0 && seal.remaining==meter::output_seal()-1);
    let engine::Event dispatch=parity(source,b"prefix",price-meter::output_seal()-17,16,7,2,8,1)?;
    assert(dispatch.diagnostic.code.offset!=0);
    let engine::Event quota=parity(source,b"prefix",16000000,5,2,2,20,0)?;
    assert(quota.diagnostic.code.offset!=0);return .ok(0);
}

// Group 6: zero output capacity still keeps the normal publication Vec on
// success. Ordinary Engine destruction also reclaims a genuinely running VM.
fn Result<usize,u8> empty_output_and_running_drop(){
    let ref u8[] quiet=b"module app;pub fn i32 chosen(ref u8[] data){return 42;}";
    let engine::Event done=parity(quiet,b"",16000000,0,4096,1,0,0)?;assert(done.value==42);
    let Heap before=heap();
    {
        var engine::Engine e=created()?;
        let usize p=compiled(ref mut e,b"module app;pub fn i32 chosen(){output::emit(ref b\"prefix\");var i32 n=0;while(n<64){n+=1;}return 42;}",false)?;
        let usize i=id(engine::create_output_instance(ref mut e,p,16000000,12,true));
        let engine::Event pending=prepare(ref mut e,i,p,12);release(ref mut e,p);
        lifecycle::warm(ref mut e,i);
        var usize n=0;while(n<32){assert(tick(ref mut e,i,1).kind==4);n+=1;}
        assert(event(engine::observe(ref mut e,i)).remaining<pending.remaining);counts(ref mut e,1,1,1);
    }
    same_heap(ref before);return .ok(0);
}

fn Result<policy::Policy,u8> output_policy(bool allow){
    return output_policy_with_limit(allow,b"\"fuel\":10000000",b"\"fuel\":10000000");
}
fn Result<policy::Policy,u8> output_policy_with_limit(bool allow,ref u8[] field,ref u8[] replacement){
    let ref u8[] original=if(allow){b"{\"schema\":\"brownie.policy/0.3\",\"compile\":{\"source_bytes\":262144,\"modules\":32,\"depth\":128,\"tokens\":131072,\"functions\":4096,\"types\":4096,\"instructions\":262144,\"registers_per_function\":1024,\"working_bytes\":67108864,\"fuel\":10000000,\"deadline_ms\":2000,\"diagnostics\":32},\"engine\":{\"memory_bytes\":134217728,\"control_bytes\":1048576,\"program_bytes\":8388608,\"total_program_bytes\":67108864,\"instances_bytes\":67108864,\"max_programs\":64,\"max_instances\":64,\"max_compiles\":1},\"run\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000},\"worker\":{\"memory_bytes\":201326592,\"user_cpu_time_ms\":5000,\"max_processes\":1,\"transport_bytes\":4194304,\"startup_ms\":2000,\"io_idle_ms\":1000,\"shutdown_grace_ms\":250,\"session_ms\":10000},\"capabilities\":[\"brownie.output.emit\"]}"}else{b"{\"schema\":\"brownie.policy/0.3\",\"compile\":{\"source_bytes\":262144,\"modules\":32,\"depth\":128,\"tokens\":131072,\"functions\":4096,\"types\":4096,\"instructions\":262144,\"registers_per_function\":1024,\"working_bytes\":67108864,\"fuel\":10000000,\"deadline_ms\":2000,\"diagnostics\":32},\"engine\":{\"memory_bytes\":134217728,\"control_bytes\":1048576,\"program_bytes\":8388608,\"total_program_bytes\":67108864,\"instances_bytes\":67108864,\"max_programs\":64,\"max_instances\":64,\"max_compiles\":1},\"run\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":1048576,\"output_bytes\":1048576,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000},\"worker\":{\"memory_bytes\":201326592,\"user_cpu_time_ms\":5000,\"max_processes\":1,\"transport_bytes\":4194304,\"startup_ms\":2000,\"io_idle_ms\":1000,\"shutdown_grace_ms\":250,\"session_ms\":10000},\"capabilities\":[]}"};
    var usize at=0;
    while(at+field.len<=original.len && !bytes::equal(original[at..at+field.len],field)){at+=1;}
    assert(at+field.len<=original.len);
    var bytes::Buffer json=bytes::empty();
    assert(bytes::append(ref mut json,original[..at]).is_ok);
    assert(bytes::append(ref mut json,replacement).is_ok);
    assert(bytes::append(ref mut json,original[at+field.len..]).is_ok);
    return switch(policy::parse(bytes::view(ref json))){
        case .ok(v):{.ok(v)}case .err(_):{.err(1)}
    };
}
fn Result<configs::RunConfig,u8> run_config(ref policy::Policy ceiling,usize which){
    let ref u8[] source=if(which==0){b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"requires\":[\"brownie.output.emit\"],\"grants\":[\"brownie.output.emit\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":2,\"output_bytes\":2,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000}}"}else if(which==1){b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"requires\":[],\"grants\":[\"brownie.output.emit\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":2,\"output_bytes\":2,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000}}"}
        else if(which==2){b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"app\",\"function\":\"other\"},\"requires\":[\"brownie.output.emit\"],\"grants\":[\"brownie.output.emit\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":2,\"output_bytes\":2,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000}}"}else{b"{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"requires\":[\"brownie.output.emit\"],\"grants\":[\"brownie.output.emit\"],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":128,\"input_bytes\":2,\"output_bytes\":1,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,\"host_calls\":256,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":7000000,\"deadline_ms\":1000}}"};
    return switch(configs::parse(source,ceiling)){
        case .ok(v):{.ok(v)}case .err(_):{.err(2)}
    };
}
fn Result<engine::Engine,u8> configured_engine(policy::Policy ceiling){
    return switch(engine::create_with_policy(ceiling)){
        case .ok(v):{.ok(v)}case .err(_):{.err(3)}
    };
}
fn void rejected_id(Result<usize,engine::Error> r,u32 status){
    switch(r){case .ok(_):{assert(false);}case .err(failure):{assert(failure.status==status);}};
}
fn Result<engine::CompileStatus,u8> compile_status(Result<engine::CompileStatus,engine::Error> result){
    return switch(result){case .ok(v):{.ok(v)}case .err(_):{.err(1)}};
}
fn u8 compile_state(engine::CompileState state){
    return switch(state){case .Preparing:{0}case .Prepared:{1}case .Lowering:{6}case .Lowered:{5}case .Proving:{7}case .Completed:{2}case .Failed:{3}case .Cancelled:{4}};
}
fn Result<engine::CompileStatus,u8> prepare_compile(ref mut engine::Engine e,usize job){
    return prepare_compile_bounded(e,job,256);
}
fn Result<engine::CompileStatus,u8> prepare_compile_bounded(ref mut engine::Engine e,usize job,usize limit){
    var engine::CompileStatus progress=compile_status(engine::observe_compile(e,job))?;
    while(compile_state(progress.state)==0){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(e,job))?;
        assert(progress.batches==prior+1 && progress.batches<limit);
    }
    assert(compile_state(progress.state)==1 && progress.program==0 && progress.batches>1);
    return .ok(progress);
}
fn Result<engine::CompileStatus,u8> begin_lowering(ref mut engine::Engine e,usize job,engine::CompileStatus previous){
    var engine::CompileStatus progress=previous;
    while(compile_state(progress.state)==1){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(e,job))?;
        assert(progress.batches<2048);
        assert(progress.batches==if(compile_state(progress.state)==1){prior+1}else{prior});
    }
    assert(compile_state(progress.state)==6 && progress.program==0);
    return .ok(progress);
}
fn Result<engine::CompileStatus,u8> lower_compile(ref mut engine::Engine e,usize job,engine::CompileStatus previous){
    var engine::CompileStatus progress=begin_lowering(e,job,previous)?;
    let usize before=progress.batches;
    var usize steps=0;
    while(compile_state(progress.state)==6){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(e,job))?;
        steps+=1;
        assert(steps<4096 && progress.program==0 && progress.batches>=prior && progress.batches<=prior+1);
    }
    assert(compile_state(progress.state)==5 && progress.batches>before+1);
    return .ok(progress);
}
// The number of admitted proof batches must advance before the Program ID appears.
fn Result<engine::CompileStatus,u8> start_proof(ref mut engine::Engine e,usize job,engine::CompileStatus lowered){
    let engine::CompileStatus proving=compile_status(engine::step_compile(e,job))?;
    assert(compile_state(proving.state)==7 && proving.program==0 && proving.batches==lowered.batches);
    return .ok(proving);
}
fn Result<engine::CompileStatus,u8> complete_proof(ref mut engine::Engine e,usize job,engine::CompileStatus proving){
    let engine::CompileStatus progress=drain_proof(e,job,proving)?;
    assert(compile_state(progress.state)==2 && progress.program==1);
    return .ok(progress);
}
fn Result<engine::CompileStatus,u8> drain_proof(ref mut engine::Engine e,usize job,engine::CompileStatus proving){
    let usize before=proving.batches;
    var engine::CompileStatus progress=proving;
    var usize steps=0;
    while(compile_state(progress.state)==7){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(e,job))?;
        steps+=1;
        assert(steps<8192 && progress.batches>=prior && progress.batches<=prior+1);
        if(compile_state(progress.state)==7){assert(progress.program==0);}
    }
    assert(progress.batches>before+1);
    return .ok(progress);
}
fn Result<usize,u8> pending_compile_lifecycle(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;/* this deliberately spans more than one lexer batch to check the cursor survives a caller return */pub fn i32 chosen(){return 77;}";
    let usize cancelled=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    rejected_id(engine::begin_compile(ref mut e,selected(source)?,65536),3);
    rejected_id(engine::compile(ref mut e,selected(source)?,65536),3);
    rejected_id(engine::destroy(ref mut e),3);
    let memory::Observation held=retained(ref e);
    assert(held.compile_source_bytes>0 && unsafe{probe_live_bytes()}==idle.bytes+held.compile_source_bytes);
    let engine::CompileStatus first=compile_status(engine::step_compile(ref mut e,cancelled))?;
    assert(compile_state(first.state)==0 && first.batches==1);
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,cancelled))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==1);
    same_heap(ref idle);assert(retained(ref e).compile_source_bytes==0);
    let engine::CompileStatus again=compile_status(engine::step_compile(ref mut e,cancelled))?;
    assert(compile_state(again.state)==4 && again.batches==stopped.batches);
    assert(engine::detach_compile(ref mut e,cancelled).is_ok);
    assert(!engine::observe_compile(ref e,cancelled).is_ok);

    let usize current=id(engine::begin_compile(ref mut e,selected(source)?,65536));assert(current==cancelled+1);
    assert(!engine::step_compile(ref mut e,cancelled).is_ok);
    let engine::CompileStatus progress=prepare_compile(ref mut e,current)?;
    assert(!engine::detach_compile(ref mut e,current).is_ok);
    counts(ref mut e,0,0,0);
    let engine::CompileStatus signature=compile_status(engine::step_compile(ref mut e,current))?;
    assert(compile_state(signature.state)==1 && signature.batches==progress.batches+1 && signature.program==0);
    let engine::CompileStatus lowered=lower_compile(ref mut e,current,signature)?;
    assert(lowered.batches>signature.batches);
    let memory::Observation candidate=retained(ref e);
    assert(candidate.compile_source_bytes>held.compile_source_bytes);
    assert(unsafe{probe_live_bytes()}==idle.bytes+candidate.compile_source_bytes);
    counts(ref mut e,0,0,0);
    let engine::CompileStatus proving=start_proof(ref mut e,current,lowered)?;
    let memory::Observation proof_charge=retained(ref e);
    assert(proof_charge.compile_source_bytes>candidate.compile_source_bytes);
    assert(unsafe{probe_live_bytes()}==idle.bytes+proof_charge.compile_source_bytes);
    let engine::CompileStatus completed=complete_proof(ref mut e,current,proving)?;
    assert(retained(ref e).compile_source_bytes==0);
    assert(engine::detach_compile(ref mut e,current).is_ok);
    let usize i=id(engine::create_instance(ref mut e,completed.program,256));
    let engine::Event result=event(engine::execute_once(ref mut e,i));
    assert(result.kind==1 && result.value==77);
    destroy(ref mut e,i);release(ref mut e,completed.program);
    same_heap(ref idle);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> replace_rule_during_pending_compile(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] old_rule=b"module app;pub fn i32 chosen(ref u8[] input){return input[0] as i32;}";
    let ref u8[] new_rule=b"module app;pub fn i32 chosen(ref u8[] input){return input[0] as i32+11;}";
    let usize old_program=compiled(ref mut e,old_rule,true)?;
    let usize old_instance=bound(ref mut e,old_program,b"M",16000000,9)?;
    discard prepare(ref mut e,old_instance,old_program,9);

    let usize cancelled=id(engine::begin_compile_input_output(ref mut e,selected_input(new_rule)?,65536));
    let engine::CompileStatus first=compile_status(engine::step_compile(ref mut e,cancelled))?;
    let usize held_source=retained(ref e).compile_source_bytes;
    assert(held_source>0);
    let engine::Event old_step=tick(ref mut e,old_instance,1);
    assert(old_step.kind==4);
    assert(retained(ref e).compile_source_bytes==held_source);
    let engine::CompileStatus unchanged=compile_status(engine::observe_compile(ref e,cancelled))?;
    assert(first.batches==unchanged.batches && compile_state(first.state)==compile_state(unchanged.state));
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,cancelled))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0);
    assert(engine::detach_compile(ref mut e,cancelled).is_ok);
    assert(retained(ref e).compile_source_bytes==0);
    counts(ref mut e,1,1,1);

    let usize candidate=id(engine::begin_compile_input_output(ref mut e,selected_input(new_rule)?,65536));
    let engine::CompileStatus prepared=prepare_compile(ref mut e,candidate)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,candidate,prepared)?;
    let engine::CompileStatus proving=start_proof(ref mut e,candidate,lowered)?;
    let engine::CompileStatus completed=drain_proof(ref mut e,candidate,proving)?;
    assert(compile_state(completed.state)==2 && completed.program!=0 && completed.program!=old_program);
    assert(engine::detach_compile(ref mut e,candidate).is_ok);
    release(ref mut e,old_program);

    let usize new_instance=bound(ref mut e,completed.program,b"M",16000000,9)?;
    let engine::Event new_result=event(engine::execute_once(ref mut e,new_instance));
    let engine::Event old_result=finish(ref mut e,old_instance,7);
    assert(new_result.kind==1 && new_result.value==88 && old_result.kind==1 && old_result.value==77);
    destroy(ref mut e,old_instance);
    destroy(ref mut e,new_instance);
    release(ref mut e,completed.program);
    same_heap(ref idle);
    close(ref mut e);
    return .ok(0);
}
fn Result<usize,u8> pending_compile_candidate_cleanup(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;pub fn i32 chosen(){let ref u8[] data=b\"M\";return data[0] as i32;}";
    var usize mode=0;
    while(mode<8){
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,if(mode==2){0}else{65536}));
        let engine::CompileStatus prepared=prepare_compile(ref mut e,job)?;
        if(mode==0){
            unsafe{bc_runtime_engine_test_fail(0)};
            let engine::CompileStatus oom=compile_status(engine::step_compile(ref mut e,job))?;
            unsafe{bc_runtime_engine_test_fail(-1)};
            assert(compile_state(oom.state)==3 && oom.failure.status==6);
        }else{
            let memory::Observation source_charge=retained(ref e);
            let engine::CompileStatus progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(progress.state)==1 && progress.batches==prepared.batches+1);
            let memory::Observation candidate_charge=retained(ref e);
            assert(candidate_charge.compile_source_bytes>source_charge.compile_source_bytes);
            assert(unsafe{probe_live_bytes()}==idle.bytes+candidate_charge.compile_source_bytes);
            counts(ref mut e,0,0,0);
            if(mode==1){
                let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
                assert(compile_state(stopped.state)==4 && stopped.batches==progress.batches && stopped.program==0);
            }else{
                let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
                assert(lowered.batches>progress.batches);
                if(mode==2){
                    let engine::CompileStatus rejected=compile_status(engine::step_compile(ref mut e,job))?;
                    assert(compile_state(rejected.state)==3 && rejected.program==0);
                }else if(mode==3){
                    let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
                    let engine::CompileStatus admitted=complete_proof(ref mut e,job,proving)?;
                    let usize i=id(engine::create_instance(ref mut e,admitted.program,16000000));
                    let engine::Event result=event(engine::execute_once(ref mut e,i));
                    assert(result.kind==1 && result.value==77);
                    destroy(ref mut e,i);release(ref mut e,admitted.program);
                }else if(mode==4){
                    let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
                    let engine::CompileStatus partial=compile_status(engine::step_compile(ref mut e,job))?;
                    assert(compile_state(partial.state)==7 && partial.batches==proving.batches+1);
                    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
                    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==partial.batches);
                }else{
                    if(mode>=6){
                        let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
                        var engine::CompileStatus partial=proving;
                        while(unsafe{bc_runtime_engine_test_freeze_position(ref e as ptr void,0)}!=3){
                            partial=compile_status(engine::step_compile(ref mut e,job))?;
                            assert(compile_state(partial.state)==7 && partial.batches<8192);
                        }
                    }
                    unsafe{bc_runtime_engine_test_fail(if(mode==7){1}else{0})};
                    let engine::CompileStatus failed=compile_status(engine::step_compile(ref mut e,job))?;
                    unsafe{bc_runtime_engine_test_fail(-1)};
                    assert(compile_state(failed.state)==3 && failed.failure.status==6 && failed.program==0);
                }
            }
        }
        same_heap(ref idle);assert(retained(ref e).compile_source_bytes==0);
        assert(engine::detach_compile(ref mut e,job).is_ok);
        mode+=1;
    }
    counts(ref mut e,0,0,0);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_input_compile_lifecycle(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){let ref u8[] marker=b\"*\";return (marker[0] as i32)+(data[0] as i32);}";
    let usize cancelled=id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536));
    let engine::CompileStatus first=compile_status(engine::step_compile(ref mut e,cancelled))?;
    assert(compile_state(first.state)==0 && first.batches==1 && first.program==0);
    assert(unsafe{probe_live_bytes()}==idle.bytes+retained(ref e).compile_source_bytes);
    rejected_id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536),3);
    rejected_id(engine::destroy(ref mut e),3);
    let engine::CompileStatus preparing=prepare_compile(ref mut e,cancelled)?;
    let usize source_bytes=retained(ref e).compile_source_bytes;
    let engine::CompileStatus partial=compile_status(engine::step_compile(ref mut e,cancelled))?;
    assert(compile_state(partial.state)==1 && partial.batches==preparing.batches+1 && partial.program==0);
    let usize pending_bytes=retained(ref e).compile_source_bytes;
    assert(pending_bytes>source_bytes && unsafe{probe_live_bytes()}==idle.bytes+pending_bytes);
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,cancelled))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==partial.batches);
    assert(engine::detach_compile(ref mut e,cancelled).is_ok);
    same_heap(ref idle);assert(retained(ref e).compile_source_bytes==0);

    let usize interrupted=id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536));
    assert(interrupted==cancelled+1 && !engine::step_compile(ref mut e,cancelled).is_ok);
    let engine::CompileStatus prepared=prepare_compile(ref mut e,interrupted)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,interrupted,prepared)?;
    assert(lowered.batches>prepared.batches+1);
    let usize lowering_bytes=retained(ref e).compile_source_bytes;
    let engine::CompileStatus proving=start_proof(ref mut e,interrupted,lowered)?;
    let usize proof_bytes=retained(ref e).compile_source_bytes;
    assert(proof_bytes>lowering_bytes && unsafe{probe_live_bytes()}==idle.bytes+proof_bytes);
    let engine::CompileStatus partial_proof=compile_status(engine::step_compile(ref mut e,interrupted))?;
    assert(compile_state(partial_proof.state)==7 && partial_proof.program==0 && partial_proof.batches==proving.batches+1);
    assert(switch(engine::detach_compile(ref mut e,interrupted)){case .ok(_):{false}case .err(e):{e.status==3}});
    let engine::CompileStatus aborted=compile_status(engine::cancel_compile(ref mut e,interrupted))?;
    assert(compile_state(aborted.state)==4 && aborted.program==0 && aborted.batches==partial_proof.batches);
    assert(engine::detach_compile(ref mut e,interrupted).is_ok);
    same_heap(ref idle);assert(retained(ref e).compile_source_bytes==0);

    let usize job=id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536));
    let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus candidate=lower_compile(ref mut e,job,ready)?;
    let engine::CompileStatus started=start_proof(ref mut e,job,candidate)?;
    counts(ref mut e,0,0,0);
    let engine::CompileStatus done=complete_proof(ref mut e,job,started)?;
    assert(engine::detach_compile(ref mut e,job).is_ok && retained(ref e).compile_source_bytes==0);
    let usize i=id(engine::create_input_instance(ref mut e,done.program,captured(b"#")?,16000000));
    let engine::Event result=event(engine::execute_once(ref mut e,i));
    assert(result.kind==1 && result.value==77);
    destroy(ref mut e,i);release(ref mut e,done.program);
    same_heap(ref idle);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_plain_retention(ref u8[] source,bool input,usize mode){
    var engine::Engine e=if(mode>=4){created()?}else{configured_engine(output_policy(true)?)?};
    let Heap idle=heap();
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize job=if(input){id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536))}
        else{id(engine::begin_compile(ref mut e,selected(source)?,65536))};
    let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,job,ready)?;
    var engine::CompileStatus progress=start_proof(ref mut e,job,lowered)?;
    while(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}<12){
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches<8192);
    }
    assert(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}==12);
    let Heap proved=heap();
    let usize before=unsafe{probe_attempts()};
    if(mode<2){unsafe{bc_runtime_engine_test_fail(if(mode==0){0}else{1})};}
    progress=compile_status(engine::step_compile(ref mut e,job))?;
    if(mode<2){
        unsafe{bc_runtime_engine_test_fail(-1)};
        assert(compile_state(progress.state)==3 && progress.failure.status==6 && progress.program==0);
        assert(unsafe{probe_attempts()}==before+1+mode);
    }else{
        assert(compile_state(progress.state)==7 && progress.program==0);
        assert(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}==16);
        let Heap held=heap();
        let usize fixed=switch(memory::fixed(if(input){1}else{0})){case .ok(v):{v}case .err(_):{assert(false);0}};
        assert(held.bytes==proved.bytes+fixed && held.bytes==idle.bytes+retained(ref e).compile_source_bytes);
        assert(unsafe{probe_attempts()}==before+2);
        var usize copied=0;
        while(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}==16){
            let usize previous=progress.batches;
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            let usize next=unsafe{bc_runtime_engine_test_compile_copied(ref e as ptr void)};
            assert(next>copied && next-copied<=1024 && progress.batches==previous+1 && progress.batches<8192);
            assert(progress.program==0 && retained(ref e).program_bytes==0);
            copied=next;
            same_heap(ref held);
            if(mode==2){break;}
        }
        if(mode==2){
            assert(copied==1024);
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else{
            assert(copied==unsafe{bc_runtime_engine_test_plain_compile_copy_bytes(if(input){1}else{0})});
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}==18 &&
                unsafe{bc_runtime_engine_test_compile_copied(ref e as ptr void)}==copied);
            assert(progress.program==0 && retained(ref e).program_bytes==0);
            same_heap(ref held);
            if(mode==3){unsafe{bc_runtime_engine_test_set_clock(20000100)};}
            let engine::CompileStatus done=compile_status(engine::step_compile(ref mut e,job))?;
            assert(unsafe{probe_attempts()}==before+2 && done.batches==progress.batches);
            if(mode==3){
                assert(compile_state(done.state)==3 && done.program==0 &&
                    done.failure.status==4 && done.failure.diagnostic.code.kind==errors::deadline_kind());
            }else{
                assert(compile_state(done.state)==2 && done.program==1);
                assert(retained(ref e).program_bytes==fixed+if(mode==5){0}else{1});
                let usize i=if(input){id(engine::create_input_instance(ref mut e,done.program,captured(b"#")?,16000000))}
                    else{id(engine::create_instance(ref mut e,done.program,16000000))};
                let engine::Event result=event(engine::execute_once(ref mut e,i));
                assert(result.kind==1 && result.value==77);
                destroy(ref mut e,i);release(ref mut e,done.program);
            }
        }
    }
    assert(engine::detach_compile(ref mut e,job).is_ok);
    assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
    counts(ref mut e,0,0,0);same_heap(ref idle);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_loop_patches(){
    let ref u8[] source=b"module app;pub fn i32 chosen(){var i32 n=60;for(var i32 i=0;i<6;i=i+1){if(i==1){continue;}if(i==4){break;}var i32 j=0;while(j<3){j=j+1;if(j==1){continue;}n=n+5+0+0+0+0+0+0+0+0;break;}}return n+2;}";
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        let u8 phase=if(mode==0){35}else if(mode==1){61}else{62};
        var usize steps=0;
        while(unsafe{bc_runtime_engine_test_loop_patch_cursor(ref e as ptr void,phase)}==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<1024 && compile_state(progress.state)==6 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_loop_patch_cursor(ref e as ptr void,phase)}==16);
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize attempts=unsafe{probe_attempts()};
        let usize batches=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(unsafe{bc_runtime_engine_test_loop_patch_cursor(ref e as ptr void,phase)}==32);
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel && unsafe{probe_attempts()}==attempts);
        assert(progress.batches==batches+1 && progress.program==0 && retained(ref e).program_bytes==0);
        if(mode<2){
            let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
                else{unsafe{bc_runtime_engine_test_set_clock(start+20000000)};compile_status(engine::step_compile(ref mut e,job))?};
            assert(compile_state(stopped.state)==if(mode==0){4}else{3});
            assert(stopped.program==0 && stopped.batches==progress.batches);
            if(mode==1){assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());}
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let memory::Observation released=retained(ref e);
        assert(released.compile_source_bytes==0 && released.program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_body_bindings(){
    let ref u8[] source=b"module app;fn i32 total(i32[2] a,i32 b,i32 c,i32 d,i32 e,i32 f,i32 g,i32 h){return a[0]+a[1]+b+c+d+e+f+g+h;}pub fn i32 chosen(){let a=[20,22];return total(a,1,2,3,4,5,6,14);}";
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        var usize steps=0;
        while(unsafe{bc_runtime_engine_test_body_bindings(ref e as ptr void)}==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<1024 && compile_state(progress.state)==6 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_body_bindings(ref e as ptr void)}==1);
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize attempts=unsafe{probe_attempts()};
        let usize limit=if(mode<2){1+mode}else{8};
        var usize bound=0;
        while(bound<limit){
            let usize batches=progress.batches;
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            bound+=1;
            assert(unsafe{bc_runtime_engine_test_body_bindings(ref e as ptr void)}==bound+1);
            assert(progress.batches==batches+1 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel && unsafe{probe_attempts()}==attempts);
        assert(retained(ref e).program_bytes==0);
        if(mode<2){
            let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
                else{unsafe{bc_runtime_engine_test_set_clock(start+20000000)};compile_status(engine::step_compile(ref mut e,job))?};
            assert(compile_state(stopped.state)==if(mode==0){4}else{3});
            assert(stopped.program==0 && stopped.batches==progress.batches);
            if(mode==1){assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());}
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let memory::Observation released=retained(ref e);
        assert(released.compile_source_bytes==0 && released.program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_post_rewind(){
    let ref u8[] source=b"module app;pub fn i32 chosen(){var i32 n=75;for(var i32 i=0;i<2;i=i+1+0+0+0+0+0+0+0+0+0+0+0+0+0+0+0+0+0+0){n=n+1;}return n;}";
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        var usize remain=0;
        var usize steps=0;
        while(remain==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<1024 && compile_state(progress.state)==6 && progress.program==0);
            remain=unsafe{bc_runtime_engine_test_post_rewind(ref e as ptr void)};
        }
        assert(remain>17);
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize attempts=unsafe{probe_attempts()};
        let usize batches=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(unsafe{bc_runtime_engine_test_post_rewind(ref e as ptr void)}==remain-8);
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel && unsafe{probe_attempts()}==attempts);
        assert(progress.batches==batches+1 && progress.program==0 && retained(ref e).program_bytes==0);
        if(mode<2){
            let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
                else{unsafe{bc_runtime_engine_test_set_clock(start+20000000)};compile_status(engine::step_compile(ref mut e,job))?};
            assert(compile_state(stopped.state)==if(mode==0){4}else{3});
            assert(stopped.program==0 && stopped.batches==progress.batches);
            if(mode==1){assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());}
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let memory::Observation released=retained(ref e);
        assert(released.compile_source_bytes==0 && released.program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_body_token_scan(bool replay){
    let ref u8[] source=if(replay){
        b"module app;pub fn i32 chosen(){var i32 n=75;for(var i32 i=0;i<2;i /* The scoped lexer must look past this comment before deciding whether the first identifier is qualified. */ =i+1){n=n+1;}return n;}"
    }else{
        b"module app;pub fn i32 chosen(){return /* The scoped lexer must look past this comment before deciding whether the first identifier is qualified. */ 77;}"
    };
    let u8 phase=if(replay){11}else{8};
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,if(replay){1024}else{256})?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        var usize steps=0;
        while(unsafe{bc_runtime_engine_test_body_token_visits(ref e as ptr void,phase)}==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<1024 && compile_state(progress.state)==6 && progress.program==0);
        }
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize attempts=unsafe{probe_attempts()};
        var usize visits=1;
        var usize chunks=0;
        while(visits<=if(mode==0){16}else{32}){
            let usize batches=progress.batches;
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            let usize next=unsafe{bc_runtime_engine_test_body_token_visits(ref e as ptr void,phase)};
            assert(next>=visits && next-visits<=16);
            assert(progress.batches==batches+1 && progress.program==0);
            assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel);
            visits=next;
            chunks+=1;assert(chunks<8);
        }
        assert(unsafe{probe_attempts()}==attempts && retained(ref e).program_bytes==0);
        if(mode<2){
            let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
                else{unsafe{bc_runtime_engine_test_set_clock(start+20000000)};compile_status(engine::step_compile(ref mut e,job))?};
            assert(compile_state(stopped.state)==if(mode==0){4}else{3});
            assert(stopped.program==0 && stopped.batches==progress.batches);
            if(mode==1){assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());}
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let memory::Observation released=retained(ref e);
        assert(released.compile_source_bytes==0 && released.program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_post_operand(u8 request,bool grouped){
    let ref u8[] source=if(grouped){
        b"module app;pub fn i32 chosen(){var i32 n=75;for(var i32 i=0;i<2;((/* grouped target */i))+=(1+0+0+0+0)){n=n+1;}return n;}"
    }else{
        b"module app;pub fn i32 chosen(){var i32 n=75;for(var i32 i=0;i<2;i+=(1+0+0+0+0)){n=n+1;}return n;}"
    };
    return pending_body_operand(request,source);
}
fn Result<usize,u8> pending_control_operand(u8 request){
    let ref u8[] source=if(request==4){
        b"module app;pub fn i32 chosen(){if((1+2)==3){return 77;}else{return 0;}}"
    }else if(request==5){
        b"module app;pub fn i32 chosen(){var i32 n=75;while((n+1)<78){n+=1;}return n;}"
    }else if(request==7){
        b"module app;pub fn i32 chosen(){var i32 n=75;for(var i32 i=0;(i+1)<3;i+=1){n+=1;}return n;}"
    }else{
        b"module app;pub fn i32 chosen(){let Option<i32> maybe=.some(77);switch((maybe)){case .some(value):{return value;}case .none:{return 0;}}}"
    };
    return pending_body_operand(request,source);
}
fn Result<usize,u8> pending_body_operand(u8 request,ref u8[] source){
    return pending_body_statement(request,source,0);
}
fn usize statement_visits(ref engine::Engine e,u8 request,u8 stage){
    return unsafe{if(stage==0){bc_runtime_engine_test_body_operand_visits(e as ptr void,request)}
        else if(stage==1){bc_runtime_engine_test_declaration_header_visits(e as ptr void,request)}
        else{bc_runtime_engine_test_initializer_probe_visits(e as ptr void,stage)}};
}
fn Result<usize,u8> pending_body_statement(u8 request,ref u8[] source,u8 stage){
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let bool measured_output=stage>=92 && stage<=94;
        let bool output=stage==45 || stage==46 || (stage>=62 && stage<=72) || measured_output || stage==107;
        let usize job=if(output){id(engine::begin_compile_output(ref mut e,selected(source)?,65536))}
            else{id(engine::begin_compile(ref mut e,selected(source)?,65536))};
        if(mode==2){unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};}
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        // Nominal constructors and borrowed-return origin analysis advance before the pause point.
        let usize search_bound=if(stage==40 || stage==41 || stage>=45){4096}else{1024};
        var usize steps=0;
        while(statement_visits(ref e,request,stage)==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<search_bound && compile_state(progress.state)==6 && progress.program==0);
        }
        let usize visits=statement_visits(ref e,request,stage);
        let usize attempts=unsafe{probe_attempts()};
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize batches=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        let bool byte_scan=(stage>0 && stage<30) || stage==32 || stage==36 || stage==57;
        let usize next=statement_visits(ref e,request,stage);
        assert(next==visits+if(byte_scan){16}else{1} || stage>=99 && next==0 && compile_state(progress.state)==6);
        assert(progress.batches==batches+1 && progress.program==0 && retained(ref e).program_bytes==0);
        assert(unsafe{probe_attempts()}==attempts);
        if(mode<2){assert(fuel==budget::unlimited());}else{assert(fuel<16000000 && fuel>0);}
        let usize expected=if(mode==2 && stage!=87 && stage!=88 && stage!=89){fuel-1}else{fuel};
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==expected);
        if(mode<2){
            let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
                else{unsafe{bc_runtime_engine_test_set_clock(start+20000000)};compile_status(engine::step_compile(ref mut e,job))?};
            assert(compile_state(stopped.state)==if(mode==0){4}else{3});
            assert(stopped.program==0 && stopped.batches==progress.batches);
            if(mode==1){assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());}
            let memory::Observation released=retained(ref e);
            assert(released.compile_source_bytes==0 && released.program_bytes==0);
            same_heap(ref idle);
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=if(output){id(engine::create_output_instance(ref mut e,done.program,16000000,if(measured_output){2}else{0},true))}
                else{id(engine::create_instance(ref mut e,done.program,16000000))};
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            if(measured_output){
                let engine::Output emitted=take(ref mut e,instance)?;
                assert(bytes::equal(engine::output_view(ref emitted),b"BC"));
            }
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> rejected_statement_batches(){
    let ref u8[] source=b"module app;pub fn i32 chosen(){missing /* The leading call token must remain parked across more than one lexer batch. */ ();return 77;}";
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
    var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
    var usize scanned=0;var usize steps=0;
    while(compile_state(progress.state)==6){
        let usize visits=unsafe{bc_runtime_engine_test_body_token_visits(ref e as ptr void,46)};
        let usize batches=progress.batches;
        let usize allocations=unsafe{probe_attempts()};
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(progress.program==0 && progress.batches>=batches && progress.batches<=batches+1);
        if(visits!=0 && compile_state(progress.state)==6){
            assert(unsafe{probe_attempts()}==allocations);
            scanned+=1;
        }
        steps+=1;
        assert(steps<1024);
    }
    assert(scanned>1 && compile_state(progress.state)==3);
    let engine::Error failure=progress.failure;
    let usize at=failure.diagnostic.at.start;
    assert(failure.status==4 && failure.diagnostic.code.kind==3 && lexer::equal(source[at..at+7],b"missing"));
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);same_heap(ref idle);close(ref mut e);
    return .ok(0);
}
fn Result<usize,u8> rejected_post_call(bool grouped){
    let ref u8[] source=if(grouped){
        b"module app;fn i32 next(){return 1;}pub fn i32 chosen(){for(var i32 i=0;false;((i))=next()){return 1;}return 77;}"
    }else{
        b"module app;fn i32 next(){return 1;}pub fn i32 chosen(){for(var i32 i=0;false;i=next()){return 1;}return 77;}"
    };
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};
    let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
    var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
    var usize steps=0;
    while(compile_state(progress.state)==6){
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        steps+=1;assert(steps<1024 && progress.program==0);
    }
    assert(compile_state(progress.state)==3 && progress.failure.status==4 && progress.failure.diagnostic.code.kind==3);
    let memory::Observation released=retained(ref e);
    assert(released.compile_source_bytes==0 && released.program_bytes==0);
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);same_heap(ref idle);
    close(ref mut e);
    return .ok(0);
}
fn Result<usize,u8> pending_void_body_finish(bool explicit){
    let ref u8[] source=if(explicit){
        b"module app;fn void scratch(){let a=[0,1];let b=[1,2];let c=[2,3];return;}pub fn i32 chosen(){scratch();return 77;}"
    }else{
        b"module app;fn void scratch(){let a=[0,1];let b=[1,2];let c=[2,3];let d=[3,4];let e=[4,5];let f=[5,6];let g=[6,7];let h=[7,8];let i=[8,9];let j=[9,10];let k=0;let l=1;let m=2;let n=3;let o=4;let p=5;let q=6;}pub fn i32 chosen(){scratch();return 77;}"
    };
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        if(explicit && mode==2){unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};}
        let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        var usize steps=0;
        while(unsafe{bc_runtime_engine_test_body_finish_cursor(ref e as ptr void)}==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<4096 && compile_state(progress.state)==6 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_body_finish_cursor(ref e as ptr void)}==if(explicit){3}else{9});
        if(mode!=0){
            let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
            let usize attempts=unsafe{probe_attempts()};
            let usize batches=progress.batches;
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(unsafe{bc_runtime_engine_test_body_finish_cursor(ref e as ptr void)}==if(explicit){2}else{1});
            let usize expected=if(explicit && mode==2){fuel-1}else{fuel};
            assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==expected && unsafe{probe_attempts()}==attempts);
            assert(progress.batches==batches+1 && progress.program==0 && retained(ref e).program_bytes==0);
        }
        if(mode==0){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else if(mode==1){
            unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches);
            assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }else{
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let memory::Observation released=retained(ref e);
        assert(released.compile_source_bytes==0 && released.program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_legacy_verifier_lifecycle(){
    let ref u8[] scalar=b"module app;fn i32 adjust(i32 n){return n+35;}pub fn i32 chosen(){return adjust(42);}";
    let ref u8[] borrowed=b"module app;pub fn i32 chosen(){var a=[0,0,0];let ref mut i32[] p=ref mut a;{let ref mut i32[] c=ref mut p[1..2];c[0]=77;c[0]=77;}return p[1];}";
    var usize mode=0;
    while(mode<6){
        let usize outcome=mode%3;
        let ref u8[] source=if(mode<3){scalar}else{borrowed};
        var engine::Engine e=if(outcome<2){configured_engine(output_policy(true)?)?}else{created()?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
        let engine::CompileStatus lowered=lower_compile(ref mut e,job,ready)?;
        var engine::CompileStatus progress=start_proof(ref mut e,job,lowered)?;
        let u32 site=if(outcome==0){0}else{1};
        while(if(mode<3){unsafe{bc_runtime_engine_test_legacy_verifier_flow(ref e as ptr void)}==0}
            else{unsafe{bc_runtime_engine_test_legacy_reborrow_cursor(ref e as ptr void,site)}==0}){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches<8192);
        }
        let usize cursor=unsafe{bc_runtime_engine_test_legacy_reborrow_cursor(ref e as ptr void,site)};
        if(mode>=3){assert(cursor==if(site==0){16}else{1});}
        let usize before=progress.batches;
        let usize attempts=unsafe{probe_attempts()};
        let Heap held=heap();
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        if(mode<3){assert(unsafe{bc_runtime_engine_test_legacy_verifier_flow(ref e as ptr void)}==1);}
        else{
            let usize next=unsafe{bc_runtime_engine_test_legacy_reborrow_cursor(ref e as ptr void,site)};
            if(site==0){assert(next>cursor && next<=cursor+16);}
            else{assert(next==cursor+1);}
        }
        assert(progress.batches==before+1 && progress.program==0 && retained(ref e).program_bytes==0);
        assert(unsafe{probe_attempts()}==attempts);
        same_heap(ref held);
        if(outcome==0){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else if(outcome==1){
            unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches);
            assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }else{
            let engine::CompileStatus done=complete_proof(ref mut e,job,progress)?;
            let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
            let engine::Event result=event(engine::execute_once(ref mut e,instance));
            assert(result.kind==1 && result.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_plain_retention_lifecycle(){
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){let ref u8[] marker=b\"*\";return (marker[0] as i32)+(data[0] as i32);}";
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){let ref u8[] marker=b\"M\";return marker[0] as i32;}";
    var usize mode=0;
    while(mode<5){
        discard pending_plain_retention(input,true,mode)?;
        discard pending_plain_retention(ordinary,false,mode)?;
        mode+=1;
    }
    return pending_plain_retention(b"module app;pub fn i32 chosen(){return 77;}",false,5);
}
fn Result<usize,u8> pending_compile_scratch(ref u8[] source,bool input,usize mode){
    var engine::Engine e=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
    let Heap idle=heap();
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize job=if(input){id(engine::begin_compile_input(ref mut e,selected_input(source)?,65536))}
        else{id(engine::begin_compile(ref mut e,selected(source)?,65536))};
    let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,job,ready)?;
    var engine::CompileStatus progress=start_proof(ref mut e,job,lowered)?;
    while(unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)}==7){
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(progress.state)==7 && progress.batches<8192);
    }
    let Heap held=heap();
    let usize attempts=unsafe{probe_attempts()};
    let usize target=if(mode==0){8}else if(mode==1){11}else{12};
    var usize phase=8;
    var usize list_batches=0;
    var usize place_batches=0;
    while(phase<target || (mode==0 && list_batches==0) || (mode==1 && place_batches==0)){
        let usize prior=progress.batches;
        if(phase==8){list_batches+=1;}else{place_batches+=1;}
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        phase=unsafe{bc_runtime_engine_test_compile_phase(ref e as ptr void)};
        assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==prior+1 && progress.batches<8192);
        assert(retained(ref e).program_bytes==0 && unsafe{probe_attempts()}==attempts);
        same_heap(ref held);
    }
    assert(phase==target && list_batches>0);
    if(mode==0){
        let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
        assert(compile_state(stopped.state)==4 && stopped.program==0);
    }else if(mode==1){
        unsafe{bc_runtime_engine_test_set_clock(20000100)};
        let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(stopped.state)==3 && stopped.program==0 &&
            stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
    }else{
        assert(list_batches>1 && place_batches>1);
        var engine::CompileStatus done=progress;
        var usize steps=0;
        while(compile_state(done.state)==7){
            done=compile_status(engine::step_compile(ref mut e,job))?;
            steps+=1;assert(steps<8192);
        }
        assert(compile_state(done.state)==2 && done.program==1);
        assert(steps>1 && done.batches>progress.batches);
        assert(engine::detach_compile(ref mut e,job).is_ok);
        let usize planned=id(engine::required_execution_bytes(ref e,done.program,0));
        assert(planned>65536+128+36+if(input){18432}else{0});
        let usize synchronous=if(input){id(engine::compile_input(ref mut e,selected_input(source)?,65536))}
            else{id(engine::compile(ref mut e,selected(source)?,65536))};
        assert(id(engine::required_execution_bytes(ref e,synchronous,0))==planned);
        let usize i=if(input){id(engine::create_input_instance(ref mut e,done.program,captured(b"#")?,16000000))}
            else{id(engine::create_instance(ref mut e,done.program,16000000))};
        let engine::Event result=event(engine::execute_once(ref mut e,i));
        assert(result.kind==1 && result.value==77);
        destroy(ref mut e,i);release(ref mut e,done.program);release(ref mut e,synchronous);
    }
    if(mode!=2){assert(engine::detach_compile(ref mut e,job).is_ok);}
    assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
    counts(ref mut e,0,0,0);same_heap(ref idle);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_compile_scratch_lifecycle(){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){let i32 x=38;var a=[x,x,x,x,x,x,x,x,x];a[0]+=1;a[1]+=1;return a[0]+a[8];}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){let i32 x=38;var a=[x,x,x,x,x,x,x,x,x];a[0]+=1;a[1]+=1;return a[0]+a[8];}";
    var usize mode=0;
    while(mode<3){
        discard pending_compile_scratch(ordinary,false,mode)?;
        discard pending_compile_scratch(input,true,mode)?;
        mode+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> pending_output_freeze(){
    let ref u8[] text=b"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\xED\x95\x9C end";
    let ref u8[] payload=b"abababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababab";
    var bytes::Buffer source=bytes::empty();
    assert(bytes::append(ref mut source,b"module app;pub fn i32 chosen(){let ref str message=\"").is_ok);
    assert(bytes::append(ref mut source,text).is_ok);
    assert(bytes::append(ref mut source,b"\";output::emit(ref b\"").is_ok);
    assert(bytes::append(ref mut source,payload).is_ok);
    assert(bytes::append(ref mut source,b"\");return 77;}").is_ok);
    var usize mode=0;
    while(mode<3){
        discard try_compile_freeze(bytes::view(ref source),payload,0,mode)?;
        mode+=1;
    }
    discard pending_non_output_freeze(text,payload,false)?;
    discard pending_non_output_freeze(text,payload,true)?;
    return .ok(0);
}
fn Result<usize,u8> pending_non_output_freeze(ref u8[] text,ref u8[] payload,bool input){
    var bytes::Buffer source=bytes::empty();
    assert(bytes::append(ref mut source,if(input){b"module app;pub fn i32 chosen(ref u8[] data){"}
        else{b"module app;pub fn i32 chosen(){"}).is_ok);
    assert(bytes::append(ref mut source,b"let ref str message=\"").is_ok);
    assert(bytes::append(ref mut source,text).is_ok);
    assert(bytes::append(ref mut source,b"\";let ref u8[] payload=b\"").is_ok);
    assert(bytes::append(ref mut source,payload).is_ok);
    assert(bytes::append(ref mut source,if(input){b"\";return (payload[0] as i32)-(data[0] as i32);}"}
        else{b"\";return (payload[0] as i32)-20;}"}).is_ok);
    var usize mode=0;
    while(mode<3){
        discard try_compile_freeze(bytes::view(ref source),payload,if(input){2}else{1},mode)?;
        mode+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> try_compile_freeze(ref u8[] source,ref u8[] payload,usize route,usize mode){
    var engine::Engine owner=if(mode==2){created()?}else{configured_engine(output_policy(true)?)?};
    let Heap idle=heap();
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize job=if(route==0){id(engine::begin_compile_output(ref mut owner,selected(source)?,65536))}
        else if(route==1){id(engine::begin_compile(ref mut owner,selected(source)?,65536))}
        else{id(engine::begin_compile_input(ref mut owner,selected_input(source)?,65536))};
    let engine::CompileStatus ready=prepare_compile(ref mut owner,job)?;
    let engine::CompileStatus lowered=lower_compile(ref mut owner,job,ready)?;
    var engine::CompileStatus progress=start_proof(ref mut owner,job,lowered)?;
    let usize phase=if(mode==0){2}else{4};
    while(unsafe{bc_runtime_engine_test_freeze_position(ref owner as ptr void,0)}!=phase){
        let usize before=progress.batches;
        progress=compile_status(engine::step_compile(ref mut owner,job))?;
        assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==before+1 && progress.batches<8192);
    }
    assert(unsafe{bc_runtime_engine_test_freeze_position(ref owner as ptr void,1)}==0);
    let Heap held=heap();
    let usize attempts=unsafe{probe_attempts()};
    progress=compile_status(engine::step_compile(ref mut owner,job))?;
    let usize cursor=unsafe{bc_runtime_engine_test_freeze_position(ref owner as ptr void,1)};
    assert(cursor==if(mode==0){258}else{256});
    assert(compile_state(progress.state)==7 && progress.program==0 && unsafe{probe_attempts()}==attempts);
    same_heap(ref held);
    let memory::Observation active=retained(ref owner);
    assert(active.program_bytes==0 && held.bytes==idle.bytes+active.compile_source_bytes);
    if(mode==0){
        let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut owner,job))?;
        assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
    }else if(mode==1){
        unsafe{bc_runtime_engine_test_set_clock(20000100)};
        let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut owner,job))?;
        assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches &&
            stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
    }else{
        let engine::CompileStatus done=complete_proof(ref mut owner,job,progress)?;
        let usize instance=if(route==0){id(engine::create_output_instance(ref mut owner,done.program,16000000,payload.len,true))}
            else if(route==1){id(engine::create_instance(ref mut owner,done.program,16000000))}
            else{id(engine::create_input_instance(ref mut owner,done.program,captured(b"\x14")?,16000000))};
        let engine::Event outcome=event(engine::execute_once(ref mut owner,instance));
        assert(outcome.kind==1 && outcome.value==77);
        if(route==0){
            let engine::Output output=take(ref mut owner,instance)?;
            assert(bytes::equal(engine::output_view(ref output),payload));
        }
        destroy(ref mut owner,instance);release(ref mut owner,done.program);
    }
    assert(engine::detach_compile(ref mut owner,job).is_ok);
    assert(retained(ref owner).compile_source_bytes==0 && retained(ref owner).program_bytes==0);
    counts(ref mut owner,0,0,0);same_heap(ref idle);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    close(ref mut owner);return .ok(0);
}
fn Result<usize,errors::Error> borrowed_return_search_batches(){
    var ir::Program code=ir::empty();
    code.function_count=1;code.count=40;code.ends[0]=40;
    code.code[0]=57;code.code[8]=9;code.code[39*8]=8;
    var functions::Table signatures=functions::empty();
    signatures.count=1;signatures.return_slice_elements[0]=1;
    var return_ir::LowerWork work=return_ir::lower_work();
    var budget::State meter=budget::empty();
    while(work.phase!=2){
        discard budget::reset(ref mut meter,0)?;
        assert(!return_ir::advance_lower(ref mut code,ref signatures,ref mut work,ref mut meter)?);
    }
    assert(work.pc==39 && work.search==39);
    discard budget::reset(ref mut meter,0)?;
    assert(!return_ir::advance_lower(ref mut code,ref signatures,ref mut work,ref mut meter)?);
    assert(work.search==23 && code.code[8]==9 && code.code[39*8]==8);
    discard budget::reset(ref mut meter,0)?;
    assert(!return_ir::advance_lower(ref mut code,ref signatures,ref mut work,ref mut meter)?);
    assert(work.search==7 && code.code[8]==9 && code.code[39*8]==8);
    discard budget::reset(ref mut meter,0)?;
    assert(!return_ir::advance_lower(ref mut code,ref signatures,ref mut work,ref mut meter)?);
    assert(work.count==1 && code.code[0]==57 && code.code[8]==64 && code.code[39*8]==65);
    return .ok(work.count);
}
fn Result<usize,u8> pending_borrowed_return_lowering(){
    let ref u8[] source=b"module app;fn ref i32[] tail(ref i32[] p){let i32 unused=0;return ref p;}pub fn i32 chosen(){let i32[16] a=[77,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15];let ref i32[] b=tail(ref a);return b[0];}";
    let ref u8[] range=b"module app;fn ref u8[] tail(ref u8[] data){let i32 unused=0;return data[1..];}pub fn i32 chosen(){return 77;}";
    var usize mode=0;
    while(mode<10){
        var engine::Engine e=if(mode!=4 && mode!=9){configured_engine(output_policy(true)?)?}else{created()?};
        let Heap idle=heap();
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile_output(ref mut e,selected(if(mode>=7){range}else{source})?,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize prepaid=if(fuel==budget::unlimited()){fuel}else{fuel-4096};
        let usize batches=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==batches);
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==prepaid);
        assert(unsafe{bc_runtime_engine_test_origin_cursor(ref e as ptr void)}==0);
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==batches+1);
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==prepaid);
        assert(unsafe{bc_runtime_engine_test_origin_cursor(ref e as ptr void)}==0);
        assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==0);
        while(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==0){
            let usize prior=progress.batches;
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==prior+1);
            // The origin pass now separately advances the declaration's tokens.
            assert(progress.batches<=batches+20);
            assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==prepaid);
            assert(unsafe{bc_runtime_engine_test_origin_cursor(ref e as ptr void)}==0);
        }
        assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==1);
        let usize after_declaration=progress.batches;
        assert(after_declaration>batches+7);
        if(mode>=7){
            let usize attempts=unsafe{probe_attempts()};
            while(unsafe{bc_runtime_engine_test_origin_in_range(ref e as ptr void)}==0){
                let usize prior=progress.batches;
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==prior+1);
                // The name cursor adds its seed and two local rows (unused and data).
                assert(progress.batches<=after_declaration+16);
                assert(unsafe{bc_runtime_engine_test_origin_cursor(ref e as ptr void)}==0);
                assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==1);
            }
            assert(unsafe{probe_attempts()}==attempts);
            assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==prepaid);
        }
        if(mode<5){
            while(unsafe{bc_runtime_engine_test_borrowed_return_count(ref e as ptr void)}==0){
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches<8192);
            }
            assert(unsafe{bc_runtime_engine_test_borrowed_return_count(ref e as ptr void)}==1);
            if(mode>=2){
                let u32 stop_phase=if(mode==2){5}else{6};
                while(unsafe{bc_runtime_engine_test_finalization_cursor(ref e as ptr void,stop_phase)}==0){
                    let usize prior=progress.batches;
                    progress=compile_status(engine::step_compile(ref mut e,job))?;
                    assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches<=prior+1 && progress.batches<8192);
                }
                assert(unsafe{bc_runtime_engine_test_finalization_cursor(ref e as ptr void,stop_phase)}==if(stop_phase==5){16}else{1});
            }
        }
        assert(retained(ref e).program_bytes==0);
        if(mode==0 || mode==2 || mode==5 || mode==7){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else if(mode==1 || mode==3 || mode==6 || mode==8){
            unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches);
            assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }else{
            while(compile_state(progress.state)==6){
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(progress.program==0 && progress.batches<8192);
            }
            let engine::CompileStatus proving=start_proof(ref mut e,job,progress)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            assert(done.program==1);
            let usize i=id(engine::create_output_instance(ref mut e,done.program,16000000,0,true));
            let engine::Event outcome=event(engine::execute_once(ref mut e,i));
            assert(outcome.kind==1 && outcome.value==77);
            destroy(ref mut e,i);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        if(mode!=4 && mode!=9){assert(unsafe{bc_runtime_engine_test_compile_next(ref e as ptr void)}==1);}
        close(ref mut e);mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn bool origin_pause_point(ref engine::Engine e,u8 fixture,usize mode){
    return unsafe{
        if(fixture==0){bc_runtime_engine_test_origin_inside_nested_scope(e as ptr void)!=0}
        else if(fixture==1){bc_runtime_engine_test_origin_between_cases(e as ptr void)!=0}
        else if(fixture==2){bc_runtime_engine_test_origin_binding_range(e as ptr void)==if(mode==0){1}else{2}}
        else if(fixture==3){bc_runtime_engine_test_origin_argument(e as ptr void)==if(mode==0){1}else{2}}
        else if(fixture==4){bc_runtime_engine_test_origin_nested_operator(e as ptr void)==if(mode==0){1}else{2}}
        else{bc_runtime_engine_test_origin_array_operand(e as ptr void)==if(mode==0){1}else{2}}
    };
}
fn Result<usize,u8> pending_origin_work(u8 fixture){
    let ref u8[] source=if(fixture==1){
        b"module app;fn ref u8[] tail(ref u8[] data,bool pick){let Option<i32> maybe=.some(1);if(pick){let i32 first=0;switch(maybe){case .some(value):{let i32 second=value;}case .none:{let i32 fallback=1;}}}else if(!pick){let i32 last=2;}return data[1..];}pub fn i32 chosen(){let ref u8[] result=tail(ref b\"!M\",true);return result[0] as i32;}"
    }else if(fixture==2){
        b"module app;fn ref u8[] tail(ref u8[] data){var usize limit=data[0..].len;limit=data[1..].len;return data[limit..];}pub fn i32 chosen(){let ref u8[] result=tail(ref b\"!M\");return result[0] as i32;}"
    }else if(fixture==3){
        b"module app;fn ref u8[] tail(ref u8[] data){let usize limit=select((data[1..].len),0);return data[limit..];}fn usize select(usize width,usize unused){return width;}pub fn i32 chosen(){let ref u8[] result=tail(ref b\"!M\");return result[0] as i32;}"
    }else if(fixture==4){
        b"module app;fn ref u8[] tail(ref u8[] data){if(data.len==(1+(data[1..].len))){return data[(bound(1,0))..];}return data[..];}fn usize bound(usize first,usize second){return first+second;}pub fn i32 chosen(){let ref u8[] result=tail(ref b\"!M\");return result[0] as i32;}"
    }else if(fixture==5){
        b"module app;fn ref u8[] tail(ref u8[] data){let i32[2] items=[-(pick(1,0));2];let i32[2] offsets=[0,0];if(offsets[0]-items[1]==1){return data[1..];}return data[..];}fn i32 pick(i32 first,i32 second){return first+second;}pub fn i32 chosen(){let ref u8[] result=tail(ref b\"!M\");return result[0] as i32;}"
    }else{b"module app;fn ref u8[] tail(ref u8[] data){{let i32 first=0;{let i32 second=1;}}return data[1..];}pub fn i32 chosen(){return 77;}"};
    var usize mode=0;
    while(mode<3){
        var engine::Engine e=if(mode<2){configured_engine(output_policy(true)?)?}else{created()?};
        let Heap idle=heap();
        let usize now=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(now)};
        let usize job=id(engine::begin_compile_output(ref mut e,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
        var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
        let usize start=progress.batches;
        while(!origin_pause_point(ref e,fixture,mode)){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            // These compound expressions now also suspend within spelling and declaration lookup.
            assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches-start<160);
        }
        let usize statements=if(fixture==1){3}else if(fixture>=3 || (fixture==2 && mode==0)){0}else{1};
        assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==statements);
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let usize attempts=unsafe{probe_attempts()};
        let usize prior=progress.batches;
        if(fixture==0){
            while(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==statements){
                let usize previous=progress.batches;
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==previous+1);
                assert(progress.batches<=prior+20 && origin_pause_point(ref e,fixture,mode));
            }
            assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==statements+1);
        }else if(fixture==1 && mode!=1){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==prior+1);
            assert(!origin_pause_point(ref e,fixture,mode));
            assert(unsafe{bc_runtime_engine_test_origin_statements(ref e as ptr void)}==statements);
        }
        assert(unsafe{bc_runtime_engine_test_origin_cursor(ref e as ptr void)}==0);
        assert(unsafe{probe_attempts()}==attempts);
        assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel);
        assert(retained(ref e).program_bytes==0);
        if(mode==0){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else if(mode==1){
            unsafe{bc_runtime_engine_test_set_clock(now+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches);
            assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }else{
            while(compile_state(progress.state)==6){
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(progress.program==0 && progress.batches<8192);
            }
            let engine::CompileStatus proving=start_proof(ref mut e,job,progress)?;
            let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
            assert(done.program==1);
            let usize instance=id(engine::create_output_instance(ref mut e,done.program,16000000,0,true));
            let engine::Event outcome=event(engine::execute_once(ref mut e,instance));
            assert(outcome.kind==1 && outcome.value==77);
            destroy(ref mut e,instance);release(ref mut e,done.program);
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        if(mode<2){assert(unsafe{bc_runtime_engine_test_compile_next(ref e as ptr void)}==1);}
        close(ref mut e);mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> pending_output_compile_lifecycle(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;pub fn i32 chosen(){var a=[35,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,0];a[17]=42;output::emit(ref b\"ok\");return a[0]+a[17];}";
    let usize cancelled=id(engine::begin_compile_output(ref mut e,selected(source)?,65536));
    let engine::CompileStatus prepared=prepare_compile(ref mut e,cancelled)?;
    let engine::CompileStatus lowering=begin_lowering(ref mut e,cancelled,prepared)?;
    let usize charge=retained(ref e).compile_source_bytes;
    assert(charge>0 && unsafe{probe_live_bytes()}==idle.bytes+charge);
    let engine::CompileStatus cancelled_status=compile_status(engine::cancel_compile(ref mut e,cancelled))?;
    assert(compile_state(cancelled_status.state)==4 && cancelled_status.program==0 && cancelled_status.batches==lowering.batches);
    assert(engine::detach_compile(ref mut e,cancelled).is_ok && retained(ref e).compile_source_bytes==0);
    same_heap(ref idle);

    let usize interrupted=id(engine::begin_compile_output(ref mut e,selected(source)?,65536));
    let engine::CompileStatus ready=prepare_compile(ref mut e,interrupted)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,interrupted,ready)?;
    let usize lower_bytes=retained(ref e).compile_source_bytes;
    let engine::CompileStatus proving=start_proof(ref mut e,interrupted,lowered)?;
    let usize proof_bytes=retained(ref e).compile_source_bytes;
    assert(proof_bytes>lower_bytes && unsafe{probe_live_bytes()}==idle.bytes+proof_bytes);
    let engine::CompileStatus partial=compile_status(engine::step_compile(ref mut e,interrupted))?;
    assert(compile_state(partial.state)==7 && partial.program==0 && partial.batches==proving.batches+1);
    assert(!engine::detach_compile(ref mut e,interrupted).is_ok);
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,interrupted))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==partial.batches);
    assert(engine::detach_compile(ref mut e,interrupted).is_ok && retained(ref e).compile_source_bytes==0);
    same_heap(ref idle);

    discard cancel_output_list_plan(ref mut e,source)?;
    same_heap(ref idle);
    discard stop_output_metadata(source)?;
    discard pending_output_freeze()?;

    let usize job=id(engine::begin_compile_output(ref mut e,selected(source)?,65536));
    assert(job==interrupted+2 && !engine::step_compile(ref mut e,interrupted).is_ok);
    let engine::CompileStatus prepared_again=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus candidate=lower_compile(ref mut e,job,prepared_again)?;
    let engine::CompileStatus started=start_proof(ref mut e,job,candidate)?;
    counts(ref mut e,0,0,0);
    let engine::CompileStatus admitted=complete_proof(ref mut e,job,started)?;
    assert(engine::detach_compile(ref mut e,job).is_ok && retained(ref e).compile_source_bytes==0);
    let usize instance=id(engine::create_output_instance(ref mut e,admitted.program,16000000,2,true));
    let engine::Event done=event(engine::execute_once(ref mut e,instance));
    assert(done.kind==1 && done.value==77);
    {
        let engine::Output output=take(ref mut e,instance)?;
        assert(bytes::equal(engine::output_view(ref output),b"ok"));
    }
    destroy(ref mut e,instance);release(ref mut e,admitted.program);
    same_heap(ref idle);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> cancel_output_list_plan(ref mut engine::Engine e,ref u8[] source){
    let usize job=id(engine::begin_compile_output(e,selected(source)?,65536));
    let engine::CompileStatus ready=prepare_compile(e,job)?;
    let engine::CompileStatus lowered=lower_compile(e,job,ready)?;
    var engine::CompileStatus progress=start_proof(e,job,lowered)?;
    while(unsafe{bc_runtime_engine_test_compile_phase(e as ptr void)}==7){
        progress=compile_status(engine::step_compile(e,job))?;
        assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches<8192);
    }
    assert(unsafe{bc_runtime_engine_test_compile_phase(e as ptr void)}==8);
    let usize batches=progress.batches;
    let usize bytes=retained(e).compile_source_bytes;
    let usize attempts=unsafe{probe_attempts()};
    progress=compile_status(engine::step_compile(e,job))?;
    assert(compile_state(progress.state)==7 && progress.batches==batches+1 && progress.program==0);
    assert(unsafe{bc_runtime_engine_test_compile_phase(e as ptr void)}==8);
    assert(bytes>0 && retained(e).compile_source_bytes==bytes && unsafe{probe_attempts()}==attempts);
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(e,job))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
    assert(engine::detach_compile(e,job).is_ok && retained(e).compile_source_bytes==0 && retained(e).program_bytes==0);
    return .ok(0);
}
fn Result<usize,u8> stop_output_metadata(ref u8[] source){
    var engine::Engine owner=configured_engine(output_policy(true)?)?;
    let Heap idle=heap();
    var usize mode=0;
    while(mode<8){
        let usize phase=13+mode/2;
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile_output(ref mut owner,selected(source)?,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut owner,job)?;
        let engine::CompileStatus lowered=lower_compile(ref mut owner,job,ready)?;
        var engine::CompileStatus progress=start_proof(ref mut owner,job,lowered)?;
        while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}<phase){
            progress=compile_status(engine::step_compile(ref mut owner,job))?;
            assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches<8192);
        }
        let usize prior=progress.batches;
        let usize attempts=unsafe{probe_attempts()};
        let Heap held=heap();
        progress=compile_status(engine::step_compile(ref mut owner,job))?;
        assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==prior+1);
        if(phase==15){
            assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==16);
            let memory::Observation staged=retained(ref owner);
            let usize fixed=switch(memory::fixed(2)){case .ok(v):{v}case .err(_):{assert(false);0}};
            assert(staged.program_bytes==0 && unsafe{probe_live_bytes()}==held.bytes+fixed);
            assert(unsafe{probe_live_bytes()}==idle.bytes+staged.compile_source_bytes);
            assert(unsafe{probe_attempts()}==attempts+2);
        }else{
            assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==phase);
            assert(unsafe{probe_attempts()}==attempts);
            same_heap(ref held);
        }
        if(phase==16){
            assert(unsafe{bc_runtime_engine_test_compile_copied(ref owner as ptr void)}==1024);
            let memory::Observation staged=retained(ref owner);
            assert(staged.program_bytes==0 && unsafe{probe_live_bytes()}==idle.bytes+staged.compile_source_bytes);
        }
        if(mode%2==0){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut owner,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else{
            unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut owner,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches &&
                stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }
        assert(retained(ref owner).compile_source_bytes==0 && retained(ref owner).program_bytes==0);
        assert(engine::detach_compile(ref mut owner,job).is_ok);
        counts(ref mut owner,0,0,0);same_heap(ref idle);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    close(ref mut owner);return .ok(0);
}
fn Result<usize,u8> pending_input_output_compile_lifecycle(){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);return (data[0] as i32)+42;}";
    let usize job=id(engine::begin_compile_input_output(ref mut e,selected_input(source)?,65536));
    let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus lowered=lower_compile(ref mut e,job,ready)?;
    let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
    assert(unsafe{probe_live_bytes()}==idle.bytes+retained(ref e).compile_source_bytes);
    counts(ref mut e,0,0,0);
    let engine::CompileStatus admitted=complete_proof(ref mut e,job,proving)?;
    assert(engine::detach_compile(ref mut e,job).is_ok && retained(ref e).compile_source_bytes==0);
    let usize instance=id(engine::create_input_output_instance(ref mut e,admitted.program,captured(b"#")?,16000000,1,true));
    let engine::Event done=event(engine::execute_once(ref mut e,instance));
    assert(done.kind==1 && done.value==77);
    {
        let engine::Output output=take(ref mut e,instance)?;
        assert(bytes::equal(engine::output_view(ref output),b"#"));
    }
    destroy(ref mut e,instance);release(ref mut e,admitted.program);
    same_heap(ref idle);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_compile_deadline(){
    let policy::Policy ceiling=output_policy(true)?;
    var engine::Engine e=configured_engine(ceiling)?;
    let Heap idle=heap();
    let ref u8[] source=b"module app;pub fn i32 chosen(){var i32 n=70;while(n<77){n+=1;}return n;}";
    var usize mode=0;
    while(mode<7){
        let usize start=100+20000000*mode;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=if(mode==6){
            id(engine::begin_compile_input_output(ref mut e,selected_input(
                b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);return data[0] as i32;}")?,65536))
        }else if(mode==5){
            id(engine::begin_compile_output(ref mut e,selected(source)?,65536))
        }else if(mode>=3){
            id(engine::begin_compile_input(ref mut e,selected_input(
                b"module app;pub fn i32 chosen(ref u8[] data){return data[0] as i32;}")?,65536))
        }else{id(engine::begin_compile(ref mut e,selected(source)?,65536))};
        let engine::CompileStatus prepared=prepare_compile(ref mut e,job)?;
        let engine::CompileStatus signature=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(signature.state)==1 && signature.batches==prepared.batches+1);
        var engine::CompileStatus before_expiry=signature;
        if(mode==1 || mode>=4){
            let engine::CompileStatus lowered=lower_compile(ref mut e,job,signature)?;
            let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
            before_expiry=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(before_expiry.state)==7 && before_expiry.batches==proving.batches+1);
        }
        if(mode==2 || mode==3){
            before_expiry=begin_lowering(ref mut e,job,signature)?;
            let usize before=before_expiry.batches;
            var usize steps=0;
            while(before_expiry.batches==before){
                before_expiry=compile_status(engine::step_compile(ref mut e,job))?;
                steps+=1;assert(steps<16 && compile_state(before_expiry.state)==6 && before_expiry.program==0);
            }
            assert(before_expiry.batches==before+1);
        }
        unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
        let engine::CompileStatus expired=if(mode==0){compile_status(engine::step_compile(ref mut e,job))?}
            else{compile_status(engine::cancel_compile(ref mut e,job))?};
        assert(compile_state(expired.state)==3 && expired.batches==before_expiry.batches && expired.program==0);
        assert(expired.failure.status==4 && expired.failure.diagnostic.code.kind==errors::deadline_kind());
        let engine::CompileStatus again=compile_status(engine::cancel_compile(ref mut e,job))?;
        assert(compile_state(again.state)==3 && again.failure.status==4);
        same_diagnostic(again.failure.diagnostic,expired.failure.diagnostic);
        same_heap(ref idle);assert(retained(ref e).compile_source_bytes==0);
        assert(engine::detach_compile(ref mut e,job).is_ok);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    counts(ref mut e,0,0,0);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> configured_output(){
    let policy::Policy ceiling=output_policy(true)?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    let configs::RunConfig missing=run_config(ref ceiling,1)?;
    let configs::RunConfig other=run_config(ref ceiling,2)?;
    let configs::RunConfig narrow=run_config(ref ceiling,3)?;
    let ref u8[] source=b"module app;fn void send(ref u8[] data){output::emit(ref data);}pub fn i32 other(ref u8[] data){return 0;}pub fn i32 chosen(ref u8[] data){send(ref data);return 42;}";
    {
        var engine::Engine denied=configured_engine(output_policy(false)?)?;
        rejected_id(engine::compile_granted_output(ref mut denied,indexed(source)?,ref granted,65536),5);
        counts(ref mut denied,0,0,0);
        close(ref mut denied);
    }
    var engine::Engine e=configured_engine(ceiling)?;
    let Heap idle=heap();
    unsafe{bc_runtime_engine_test_proof_begin()};
    let usize p=id(engine::compile_granted_output(ref mut e,indexed(source)?,ref granted,65536));
    let usize proofs=unsafe{bc_runtime_engine_test_proof_count()};
    assert(proofs==1);
    counts(ref mut e,1,0,0);
    let Heap retained=heap();
    rejected_id(engine::prepare_granted_instance(ref mut e,p,ref missing,captured(b"AB")?),5);
    rejected_id(engine::prepare_granted_instance(ref mut e,p,ref other,captured(b"AB")?),5);
    rejected_id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"ABC")?),8);
    rejected_id(engine::create_input_output_instance(ref mut e,p,captured(b"AB")?,10000000,2,true),5);
    counts(ref mut e,1,0,0);
    same_heap(ref retained);
    let usize i=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"A\x00")?));
    let usize j=id(engine::prepare_granted_instance(ref mut e,p,ref narrow,captured(b"Z")?));
    counts(ref mut e,1,2,2);
    assert(event(engine::observe(ref mut e,i)).remaining==10000000-meter::output_prepare(2)-meter::input_prepare());
    assert(event(engine::observe(ref mut e,j)).remaining==7000000-meter::output_prepare(1)-meter::input_prepare());
    release(ref mut e,p);
    rejected_id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"OK")?),2);
    assert(tick(ref mut e,i,1).kind==4);
    assert(tick(ref mut e,j,1).kind==4);
    let engine::Event second=finish(ref mut e,j,2);
    let engine::Event first=finish(ref mut e,i,1);
    assert(first.kind==1 && second.kind==1 && first.value==42 && second.value==42);
    {
        let engine::Output first_output=take(ref mut e,i)?;
        let engine::Output second_output=take(ref mut e,j)?;
        assert(bytes::equal(engine::output_view(ref first_output),b"A\x00"));
        assert(bytes::equal(engine::output_view(ref second_output),b"Z"));
    }
    assert(unsafe{bc_runtime_engine_test_proof_count()}==proofs);
    destroy(ref mut e,j);
    counts(ref mut e,1,1,1);
    destroy(ref mut e,i);
    counts(ref mut e,0,0,0);
    same_heap(ref idle);
    close(ref mut e);
    return .ok(0);
}

fn Result<projects::Project,u8> project(ref u8[] source){
    return switch(projects::parse(source)){case .ok(v):{.ok(v)}case .err(_):{.err(4)}};
}
fn Result<usize,u8> anchored_output(ref mut engine::Engine e,ref u8[] root,
    ref configs::RunConfig granted,ref configs::RunConfig omitted,ref configs::RunConfig wrong_entry){
    var bytes::Buffer path=bytes::empty();
    if(!bytes::append(ref mut path,root).is_ok || !bytes::append(ref mut path,b"\\output.json").is_ok){return .err(4);}
    var u8[512] data=[0;512];
    var anchored::Root anchor=switch(anchored::open_project(bytes::view(ref path),ref mut data[..])){
        case .ok(v):{v}case .err(_):{return .err(4);}
    };
    let projects::Project manifest=project(ref data[..anchored::manifest_bytes(ref anchor)])?;
    rejected_id(engine::begin_compile_anchored_project_output(e,ref manifest,ref mut anchor,omitted,65536),5);
    rejected_id(engine::begin_compile_anchored_project_output(e,ref manifest,ref mut anchor,wrong_entry,65536),5);
    let usize job=id(engine::begin_compile_anchored_project_output(e,ref manifest,ref mut anchor,granted,65536));
    rejected_id(engine::begin_compile_anchored_project_output(e,ref manifest,ref mut anchor,granted,65536),3);
    let engine::CompileStatus admitted=finish_project_proof(e,job)?;
    assert(compile_state(admitted.state)==2 && admitted.program==3);
    rejected_id(engine::begin_compile_anchored_project_output(e,ref manifest,ref mut anchor,granted,65536),1);
    return .ok(admitted.program);
}
fn Result<engine::CompileStatus,u8> finish_project_proof(ref mut engine::Engine e,usize job){
    let engine::CompileStatus ready=prepare_compile(e,job)?;
    let engine::CompileStatus lowered=lower_compile(e,job,ready)?;
    let engine::CompileStatus proving=start_proof(e,job,lowered)?;
    counts(e,0,0,0);
    let engine::CompileStatus done=drain_proof(e,job,proving)?;
    assert(engine::detach_compile(e,job).is_ok && retained(e).compile_source_bytes==0);
    return .ok(done);
}
fn Result<usize,u8> project_output(){
    let ref u8[] declared=b"{\"schema\":\"brownie.project/0.3\",\"name\":\"fixture\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"sources\":[{\"module\":\"app\",\"path\":\"output.brc\"}],\"requires\":[\"brownie.output.emit\"]}";
    let ref u8[] undeclared=b"{\"schema\":\"brownie.project/0.3\",\"name\":\"fixture\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"sources\":[{\"module\":\"app\",\"path\":\"output.brc\"}],\"requires\":[]}";
    let ref u8[] quiet=b"{\"schema\":\"brownie.project/0.3\",\"name\":\"fixture\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"sources\":[{\"module\":\"app\",\"path\":\"quiet.brc\"}],\"requires\":[\"brownie.output.emit\"]}";
    let projects::Project unfinished=project(b"{\"schema\":\"brownie.project/0.3\",\"name\":\"fixture\",\"entry\":{\"module\":\"app\",\"function\":\"chosen\"},\"sources\":[{\"module\":\"app\",\"path\":\"output.brc\"},{\"module\":\"missing\",\"path\":\"absent.brc\"}],\"requires\":[\"brownie.output.emit\"]}")?;
    let projects::Project manifest=project(declared)?;
    let projects::Project missing=project(undeclared)?;
    let projects::Project quiet_manifest=project(quiet)?;
    let policy::Policy ceiling=output_policy(true)?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    let configs::RunConfig omitted=run_config(ref ceiling,1)?;
    let configs::RunConfig wrong_entry=run_config(ref ceiling,2)?;
    let configs::RunConfig narrow=run_config(ref ceiling,3)?;
    {
        var engine::Engine denied=configured_engine(output_policy(false)?)?;
        rejected_id(engine::compile_project_output(ref mut denied,ref manifest,b"",ref granted,65536),5);
        close(ref mut denied);
    }
    var engine::Engine e=configured_engine(ceiling)?;
    let Heap idle=heap();
    var u8[3072] path=[0;3072];
    let usize length=unsafe{bc_runtime_engine_test_project_path(ref mut path[..] as ptr mut u8,3072)};
    let ref u8[] root=ref path[..length];
    discard project_output_fuel(ref manifest,root)?;
    discard project_output_quota(ref manifest,root,b"\"instructions\":262144",b"\"instructions\":1")?;
    discard project_output_quota(ref manifest,root,b"\"registers_per_function\":1024",b"\"registers_per_function\":1")?;
    discard project_output_quota(ref manifest,root,b"\"types\":4096",b"\"types\":1")?;
    discard project_reborrow_fuel(ref manifest,root)?;
    discard project_output_type_batches(ref manifest,root)?;
    rejected_id(engine::compile_project_output(ref mut e,ref manifest,b"",ref omitted,65536),5);
    rejected_id(engine::compile_project_output(ref mut e,ref manifest,b"",ref wrong_entry,65536),5);
    rejected_id(engine::compile_project_output(ref mut e,ref manifest,b"",ref granted,65536),1);
    rejected_id(engine::compile_project_output(ref mut e,ref missing,root,ref omitted,65536),5);
    counts(ref mut e,0,0,0);
    same_heap(ref idle);
    unsafe{bc_runtime_engine_test_set_clock(100)};
    rejected_id(engine::compile_project_output(ref mut e,ref unfinished,root,ref granted,65536),1);
    let usize handles=unsafe{bc_runtime_engine_test_handle_count()};
    // The fourth sample is between the real first file and the missing second.
    unsafe{bc_runtime_engine_test_clock_advance(4,20000100)};
    rejected_compile_deadline(engine::compile_project_output(ref mut e,ref unfinished,root,ref granted,65536));
    assert(unsafe{bc_runtime_engine_test_handle_count()}==handles);
    counts(ref mut e,0,0,0);same_heap(ref idle);
    // A separate deadline expires before the first source context batch.
    unsafe{bc_runtime_engine_test_clock_advance(8,40000100)};
    rejected_compile_deadline(engine::compile_project_output(ref mut e,ref manifest,root,ref granted,65536));
    assert(unsafe{bc_runtime_engine_test_handle_count()}==handles);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    counts(ref mut e,0,0,0);same_heap(ref idle);
    let usize undeclared_job=id(engine::begin_compile_project_output(ref mut e,ref missing,root,ref omitted,65536));
    let engine::CompileStatus refused=finish_project_proof(ref mut e,undeclared_job)?;
    assert(compile_state(refused.state)==3 && refused.program==0 && refused.failure.status==5);
    same_heap(ref idle);
    let usize quiet_job=id(engine::begin_compile_project_output(ref mut e,ref quiet_manifest,root,ref granted,65536));
    let engine::CompileStatus quiet_done=finish_project_proof(ref mut e,quiet_job)?;
    let usize q=quiet_done.program;
    assert(compile_state(quiet_done.state)==2 && q==1);
    rejected_id(engine::prepare_granted_instance(ref mut e,q,ref omitted,captured(b"")?),5);
    let usize quiet_run=id(engine::prepare_granted_instance(ref mut e,q,ref granted,captured(b"")?));
    let engine::Event quiet_event=finish(ref mut e,quiet_run,2);
    assert(quiet_event.kind==1 && quiet_event.value==0);
    release(ref mut e,q);
    destroy(ref mut e,quiet_run);
    let usize p=anchored_output(ref mut e,root,ref granted,ref omitted,ref wrong_entry)?;
    rejected_id(engine::prepare_granted_instance(ref mut e,p,ref omitted,captured(b"A")?),5);
    let usize i=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"A\x00")?));
    let usize j=id(engine::prepare_granted_instance(ref mut e,p,ref narrow,captured(b"Z")?));
    counts(ref mut e,1,2,2);
    release(ref mut e,p);
    let engine::Event first=finish(ref mut e,i,1);
    let engine::Event second=finish(ref mut e,j,2);
    assert(first.kind==1 && first.value==2 && second.kind==1 && second.value==1);
    {
        let engine::Output a=take(ref mut e,i)?;
        let engine::Output b=take(ref mut e,j)?;
        assert(bytes::equal(engine::output_view(ref a),b"A\x00"));
        assert(bytes::equal(engine::output_view(ref b),b"Z"));
    }
    destroy(ref mut e,i);
    destroy(ref mut e,j);
    counts(ref mut e,0,0,0);
    same_heap(ref idle);
    let usize working=retained(ref e).working_peak;
    close(ref mut e);
    return project_output_memory(ref manifest,root,working);
}
fn Result<usize,u8> project_output_memory(ref projects::Project manifest,ref u8[] root,usize working){
    var bytes::Buffer path=bytes::empty();
    assert(bytes::append(ref mut path,root).is_ok);
    assert(bytes::append(ref mut path,b"\\output.json").is_ok);
    var u8[512] data=[0;512];
    var anchored::Root anchor=switch(anchored::open_project(bytes::view(ref path),ref mut data[..])){
        case .ok(v):{v}case .err(_):{return .err(4);}
    };
    var usize limit=working-1;
    while(limit<=working){
        var bytes::Buffer field=bytes::empty();
        assert(bytes::append(ref mut field,b"\"working_bytes\":").is_ok);
        assert(bytes::append_usize(ref mut field,limit).is_ok);
        let policy::Policy ceiling=output_policy_with_limit(true,b"\"working_bytes\":67108864",bytes::view(ref field))?;
        let configs::RunConfig granted=run_config(ref ceiling,0)?;
        var engine::Engine owner=configured_engine(ceiling)?;
        let Heap idle=heap();
        if(limit<working){
            let usize attempts=unsafe{probe_attempts()};
            let usize handles=unsafe{bc_runtime_engine_test_handle_count()};
            rejected_id(engine::begin_compile_project_output(ref mut owner,manifest,b"",ref granted,65536),8);
            rejected_id(engine::begin_compile_anchored_project_output(ref mut owner,manifest,ref mut anchor,ref granted,65536),8);
            assert(unsafe{probe_attempts()}==attempts && unsafe{bc_runtime_engine_test_handle_count()}==handles);
            assert(retained(ref owner).working_peak==0 && retained(ref owner).compile_source_bytes==0);
        }else{
            let usize job=id(engine::begin_compile_anchored_project_output(ref mut owner,manifest,ref mut anchor,ref granted,65536));
            let engine::CompileStatus done=finish_project_proof(ref mut owner,job)?;
            assert(compile_state(done.state)==2 && done.program==1);
            assert(retained(ref owner).working_peak==working);
            release(ref mut owner,done.program);
        }
        counts(ref mut owner,0,0,0);
        same_heap(ref idle);
        close(ref mut owner);
        limit+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> project_output_quota(ref projects::Project manifest,ref u8[] root,ref u8[] field,ref u8[] limit){
    let policy::Policy ceiling=output_policy_with_limit(true,field,limit)?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    var engine::Engine owner=configured_engine(ceiling)?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile_project_output(ref mut owner,manifest,root,ref granted,65536));
    let engine::CompileStatus stopped=finish_project_proof(ref mut owner,job)?;
    assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.failure.status==8);
    assert(retained(ref owner).program_bytes==0);
    same_heap(ref idle);
    counts(ref mut owner,0,0,0);
    close(ref mut owner);
    return .ok(0);
}
fn Result<usize,errors::Error> project_type_cursor_fuel(){
    var ir::Program code=ir::empty();
    code.records.layouts.count=1;
    code.records.layouts.fields[0]=16;
    var usize i=0;
    while(i<16){
        code.records.layouts.types[i]=10;
        discard arrays::declare(ref mut code.arrays,10,if(i==15){15}else{i+1},i==15,0)?;
        i+=1;
    }
    var u8[16] kinds=[0;16];
    kinds[0]=1;kinds[1]=3;kinds[15]=2;
    let usize visits=185; // 17 record visits, 136 array visits and 32 view sites.
    var usize limit=18;
    while(limit<=19){
        var usize baseline=visits;
        assert(compile_types::fits(ref code,b"",ref kinds,limit,0,ref mut baseline)?==(limit==19));
        assert(baseline==0);
        var compile_types::ImageWork work=compile_types::image_work();
        var usize fuel=visits;
        var bool done=false;
        var bool split_array=false;
        var bool split_record=false;
        while(!done){
            let usize before=fuel;
            let u8 phase=work.phase;
            let compile_types::ImageProgress progress=compile_types::advance_image(
                ref mut work,ref code,b"",ref kinds,limit,0,ref mut fuel)?;
            assert(before-fuel<=if(phase<=3){4}else{8});
            if(work.array_started){assert(work.prior>0 && work.prior<work.index);split_array=true;}
            if(work.phase==2 && work.prior!=0){assert(work.index==0);split_record=true;}
            switch(progress){
                case .Pending:{}
                case .Fits:{assert(limit==19);done=true;}
                case .Excess:{assert(limit==18);done=true;}
            };
        }
        assert(split_array && split_record && fuel==0);
        limit+=1;
    }
    var usize ordinary=16;
    let errors::Error expected=switch(compile_types::fits(ref code,b"",ref kinds,19,0,ref mut ordinary)){
        case .ok(_):{assert(false);errors::make(5,0)}case .err(e):{e}
    };
    var compile_types::ImageWork limited=compile_types::image_work();
    var usize fuel=16;
    while(limited.phase!=2 || fuel!=0){
        discard compile_types::advance_image(ref mut limited,ref code,b"",ref kinds,19,0,ref mut fuel)?;
    }
    let errors::Error staged=switch(compile_types::advance_image(ref mut limited,ref code,b"",ref kinds,19,0,ref mut fuel)){
        case .ok(_):{assert(false);errors::make(5,0)}case .err(e):{e}
    };
    assert(fuel==ordinary && ordinary==0 && expected.kind==4 && staged.kind==expected.kind &&
        staged.location==expected.location && staged.offset==expected.offset && limited.prior==16);
    return .ok(visits);
}
fn Result<usize,u8> project_output_type_batches(ref projects::Project manifest,ref u8[] root){
    let policy::Policy ceiling=output_policy_with_limit(true,b"\"types\":4096",b"\"types\":64")?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    var engine::Engine owner=configured_engine(ceiling)?;
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let usize job=id(engine::begin_compile_project_output(ref mut owner,manifest,root,ref granted,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut owner,job)?;
        let engine::CompileStatus lowered=lower_compile(ref mut owner,job,ready)?;
        var engine::CompileStatus progress=start_proof(ref mut owner,job,lowered)?;
        while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==7){
            progress=compile_status(engine::step_compile(ref mut owner,job))?;
            assert(compile_state(progress.state)==7 && progress.batches<8192 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==8);
        let usize before=progress.batches;
        progress=compile_status(engine::step_compile(ref mut owner,job))?;
        assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==9);
        assert(progress.program==0 && progress.batches==before+1);
        if(mode<2){
            let usize target=if(mode==0){8}else{16};
            let usize attempts=unsafe{probe_attempts()};
            while(unsafe{bc_runtime_engine_test_compile_view_cursor(ref owner as ptr void)}<target){
                let usize prior=progress.batches;
                let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref owner as ptr void)};
                progress=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==9);
                assert(progress.program==0 && progress.batches==prior+1 && progress.batches<8192);
                let usize cursor=unsafe{bc_runtime_engine_test_compile_view_cursor(ref owner as ptr void)};
                if(cursor!=0){assert(fuel-unsafe{bc_runtime_engine_test_compile_fuel(ref owner as ptr void)}==8);}
            }
            assert(unsafe{probe_attempts()}==attempts);
        }
        let memory::Observation held=retained(ref owner);
        assert(held.program_bytes==0 && held.compile_source_bytes>0 &&
            unsafe{probe_live_bytes()}==idle.bytes+held.compile_source_bytes);
        if(mode==0){
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut owner,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
        }else if(mode==1){
            unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
            let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut owner,job))?;
            assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches &&
                stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
        }else{
            while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==9){
                let usize prior=progress.batches;
                progress=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==prior+1 && progress.batches<8192);
            }
            assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==10);
            assert(progress.batches>before+1);
            let usize typed=progress.batches;
            progress=compile_status(engine::step_compile(ref mut owner,job))?;
            assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==11);
            assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==typed+1);
            if(mode==2){
                unsafe{bc_runtime_engine_test_set_clock(start+20000000)};
                let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.batches==progress.batches &&
                    stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
            }else{
                while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==11){
                    let usize prior=progress.batches;
                    progress=compile_status(engine::step_compile(ref mut owner,job))?;
                    assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==prior+1 && progress.batches<8192);
                }
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==12 && progress.batches>typed+1);
                progress=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==13 && progress.program==0);
                while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}<15){
                    let usize prior=progress.batches;
                    progress=compile_status(engine::step_compile(ref mut owner,job))?;
                    assert(progress.program==0 && progress.batches==prior+1 && progress.batches<8192);
                }
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==15);
                let usize prior=progress.batches;
                progress=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==16);
                assert(progress.program==0 && progress.batches==prior+1 && retained(ref owner).program_bytes==0);
                let usize attempts=unsafe{probe_attempts()};
                let Heap copy_heap=heap();
                var usize copied=0;
                while(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==16){
                    let usize previous=progress.batches;
                    progress=compile_status(engine::step_compile(ref mut owner,job))?;
                    let usize next=unsafe{bc_runtime_engine_test_compile_copied(ref owner as ptr void)};
                    assert(next>copied && next-copied<=1024);
                    copied=next;
                    assert(progress.program==0 && progress.batches==previous+1 && progress.batches<8192);
                    same_heap(ref copy_heap);
                }
                assert(copied==unsafe{bc_runtime_engine_test_compile_copy_bytes()});
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==17);
                progress=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(unsafe{bc_runtime_engine_test_compile_phase(ref owner as ptr void)}==18);
                assert(progress.program==0 && retained(ref owner).program_bytes==0);
                same_heap(ref copy_heap);
                let engine::CompileStatus done=compile_status(engine::step_compile(ref mut owner,job))?;
                assert(compile_state(done.state)==2 && done.program==1 && done.batches==progress.batches);
                assert(unsafe{probe_attempts()}==attempts && retained(ref owner).compile_source_bytes==0);
                release(ref mut owner,done.program);
            }
        }
        assert(retained(ref owner).compile_source_bytes==0 && retained(ref owner).program_bytes==0);
        assert(engine::detach_compile(ref mut owner,job).is_ok);
        same_heap(ref idle);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    close(ref mut owner);
    return .ok(0);
}
fn Result<usize,u8> project_reborrow_fuel(ref projects::Project manifest,ref u8[] root){
    let usize baseline=10000000;
    let usize price=budget::limit();
    var usize limit=baseline;
    var usize mode=0;
    while(mode<3){
        var bytes::Buffer field=bytes::empty();
        assert(bytes::append(ref mut field,b"\"fuel\":").is_ok);
        assert(bytes::append_usize(ref mut field,limit).is_ok);
        let policy::Policy ceiling=output_policy_with_limit(true,b"\"fuel\":10000000",bytes::view(ref field))?;
        let configs::RunConfig granted=run_config(ref ceiling,0)?;
        var engine::Engine e=configured_engine(ceiling)?;
        let Heap idle=heap();
        let usize job=id(engine::begin_compile_project_output(ref mut e,manifest,root,ref granted,65536));
        let engine::CompileStatus ready=prepare_compile(ref mut e,job)?;
        let engine::CompileStatus lowered=lower_compile(ref mut e,job,ready)?;
        var engine::CompileStatus progress=start_proof(ref mut e,job,lowered)?;
        while(unsafe{bc_runtime_engine_test_output_reborrow(ref e as ptr void)}==0){
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            assert(compile_state(progress.state)==7 && progress.batches<8192 && progress.program==0);
        }
        assert(unsafe{bc_runtime_engine_test_output_reborrow(ref e as ptr void)}==1);
        let usize initial=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        if(mode!=0){assert(initial==price-(mode-1));}
        let usize before=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        if(mode<2){
            assert(compile_state(progress.state)==7 && progress.batches==before+1);
            assert(unsafe{bc_runtime_engine_test_output_reborrow(ref e as ptr void)}==2);
            let usize balance=initial-price;
            var usize resumes=0;
            while(unsafe{bc_runtime_engine_test_output_reborrow(ref e as ptr void)}==2){
                let usize prior=progress.batches;
                progress=compile_status(engine::step_compile(ref mut e,job))?;
                assert(compile_state(progress.state)==7 && progress.program==0 && progress.batches==prior+1);
                assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==balance);
                resumes+=1;assert(resumes<=31);
            }
            assert(resumes>=16);
        }
        if(mode==0){
            limit=baseline-initial+price;
            let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
            assert(compile_state(stopped.state)==4 && stopped.program==0);
        }else{
            let usize charged=progress.batches;
            if(mode==1){progress=compile_status(engine::step_compile(ref mut e,job))?;}
            assert(compile_state(progress.state)==3 && progress.program==0 && progress.batches==charged);
            assert(progress.failure.status==4 && progress.failure.diagnostic.code.kind==4);
            if(mode==2){assert(progress.batches==before);}
            limit-=1;
        }
        assert(engine::detach_compile(ref mut e,job).is_ok);
        assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
        counts(ref mut e,0,0,0);same_heap(ref idle);
        close(ref mut e);mode+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> project_output_fuel(ref projects::Project manifest,ref u8[] root){
    let policy::Policy ceiling=output_policy_with_limit(true,b"\"fuel\":10000000",b"\"fuel\":5000")?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    var engine::Engine owner=configured_engine(ceiling)?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile_project_output(ref mut owner,manifest,root,ref granted,65536));
    let engine::CompileStatus first=compile_status(engine::step_compile(ref mut owner,job))?;
    assert(compile_state(first.state)==0 && first.batches==1 && first.program==0);
    let engine::CompileStatus stopped=compile_status(engine::step_compile(ref mut owner,job))?;
    assert(compile_state(stopped.state)==3 && stopped.batches==1 && stopped.program==0);
    assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==4);
    assert(engine::detach_compile(ref mut owner,job).is_ok && retained(ref owner).compile_source_bytes==0);
    same_heap(ref idle);
    counts(ref mut owner,0,0,0);
    close(ref mut owner);
    return .ok(0);
}
fn void rejected_compile_deadline(Result<usize,engine::Error> r){
    switch(r){
        case .ok(_):{assert(false);}
        case .err(failure):{assert(failure.status==4 && failure.diagnostic.code.kind==errors::deadline_kind() &&
            failure.diagnostic.code.location==errors::absent_location() && failure.diagnostic.at.source==sources::no_source().source);}
    };
}
fn Result<usize,u8> compile_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){return 42;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){return 42;}";
    let Heap idle=heap();
    let usize next=unsafe{bc_runtime_engine_test_compile_next(e as ptr void)};
    var usize mode=0;
    while(mode<4){
        unsafe{bc_runtime_engine_test_set_clock(100+mode*20000000)};
        unsafe{bc_runtime_engine_test_clock_advance(3,100+(mode+1)*20000000)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_input(e,selected_input(input)?,65536)}
            else if(mode==2){engine::compile_output(e,selected(ordinary)?,65536)}
            else{engine::compile_granted_output(e,indexed(input)?,run,65536)};
        rejected_compile_deadline(result);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    // All three staged proof routes stop at the next boundary and reclaim the image.
    mode=2;
    while(mode<5){
        let usize start=100+(mode+3)*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_proof(start+20000000)};
        let Result<usize,engine::Error> result=if(mode==2){engine::compile_output(e,selected(ordinary)?,65536)}
            else if(mode==3){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else{engine::compile_input(e,selected_input(input)?,65536)};
        rejected_compile_deadline(result);
        assert(unsafe{bc_runtime_engine_test_proof_count()}==1);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_clock_advance(3,100+9*20000000-1)};
    let usize p=id(engine::compile_input(e,selected_input(input)?,65536));
    assert(p==next);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    release(e,p);counts(e,0,0,0);same_heap(ref idle);return .ok(0);
}
fn Result<usize,u8> compile_context_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){                                return 42;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){                     return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_context(start+20000000)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile_output(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==2){engine::compile_input(e,selected_input(input)?,65536)}
            else{engine::compile(e,selected(ordinary)?,65536)};
        rejected_compile_deadline(result);
        assert(unsafe{bc_runtime_engine_test_context_files()}==1);
        assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> resumable_module_source(){
    let ref u8[] comment=b"module app;/* a long comment mentions fn ref and a fake literal and spans multiple token batches. */pub fn i32 chosen(){return 42;}";
    let ref u8[] literal=b"module app;pub fn i32 chosen(){let ref u8[] marker=b\"*\";return 42;}";
    let ref u8[] returned=b"module app;fn ref u8[] marker(ref u8[] data){return data;}pub fn i32 chosen(){return 42;}";
    var usize mode=0;
    while(mode<4){
        let ref u8[] source=if(mode==0){comment}else if(mode==1){literal}else{returned};
        let entries::Entry entry=selected(source)?;
        let ref modules::Index index=entries::index(ref entry);
        var module_source::State work=module_source::begin(mode!=3);
        var budget::State allowance=budget::empty();
        var bool handoff=false;
        while(!work.done){
            assert(budget::reset(ref mut allowance,0).is_ok);
            let usize prior=allowance.stages;
            let bool collected=work.context.done;
            assert(module_source::advance(index,ref mut work,ref mut allowance).is_ok);
            assert(allowance.stages==prior+1);
            if(!collected && work.context.done){
                handoff=true;
                assert(!work.syntax.scanning && !work.syntax.done);
                assert(work.done==(mode==3));
                assert(work.context.file==1 && work.context.result.used==source.len);
            }
            if(!work.done){
                let usize admitted=work.context.file;
                let usize cursor=work.syntax.token.scan.inner;
                let usize file=work.syntax.file;
                assert(module_source::advance(index,ref mut work,ref mut allowance).is_ok);
                assert(!work.done && work.context.file==admitted && work.syntax.file==file);
                assert(work.syntax.token.scan.inner==cursor && allowance.stages==prior+1);
            }
        }
        assert(handoff && work.syntax.done==(mode!=3) && work.syntax.result==(mode==1 || mode==2));
        let usize count=allowance.stages;
        assert(count>1 && module_source::advance(index,ref mut work,ref mut allowance).is_ok && allowance.stages==count);
        mode+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> compile_feature_deadline(ref mut engine::Engine e){
    let ref u8[] source=b"module app;/* a long comment mentions fn ref and b\"ignored\" and stays in progress after one scanner batch. */pub fn i32 chosen(){return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<2){
        let entries::Entry entry=selected(source)?;
        unsafe{bc_runtime_engine_test_set_clock(100+mode*20000000)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_feature_comment(20000100+mode*20000000)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile_output(e,entry,65536)}
            else{engine::compile(e,entry,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_feature_stopped()};
        assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        counts(e,0,0,0);
        assert(retained(e).program_bytes==0);
        same_heap(ref idle);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn void literal_transaction_deadline(){
    var images::Builder b=images::full_builder();
    assert(images::intern_bytes(ref mut b,b"seed").is_ok);
    let context::Table scope=context::empty();
    unsafe{bc_runtime_engine_test_set_clock(100)};
    unsafe{bc_runtime_engine_test_expire_in_literal(200)};
    let Result<literals::Index,literal_source::Error> result=literals::collect_scoped_until(
        ref mut b,b"b\"one\" b\"two\"",ref scope,200);
    switch(result){
        case .ok(_):{assert(false);}
        case .err(e):{
            switch(e.kind){
                case .Source:{assert(e.source.kind==errors::deadline_kind() &&
                    e.source.location==errors::absent_location());}
                case .Image:{assert(false);}
            };
        }
    };
    unsafe{bc_runtime_engine_test_literal_stopped()};
    assert(b.limit==4096 && b.catalog.count==1 && b.catalog.used==4 &&
        b.catalog.starts[0]==0 && b.catalog.ends[0]==4 && !b.catalog.text[0]);
    let ref u8[] data=ref b.data;
    assert(bytes::equal(data[..4],b"seed") && data[4]==0);
    unsafe{bc_runtime_engine_test_use_os_clock()};
}
fn Result<usize,u8> compile_literal_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){let ref u8[] first=b\"one\";let ref u8[] second=b\"two\";return 42;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){let ref u8[] first=b\"one\";let ref u8[] second=b\"two\";return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_literal(start+20000000)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile_output(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==2){engine::compile_input(e,selected_input(input)?,65536)}
            else{engine::compile(e,selected(ordinary)?,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_literal_stopped()};
        assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> compile_signature_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;fn i32 helper(){return 42;}pub fn i32 chosen(){return helper();}";
    let ref u8[] input=b"module app;fn i32 helper(){return 42;}pub fn i32 chosen(ref u8[] data){return helper();}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<5){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_signature(start+20000000,if(mode==2){2}else{1})};
        let Result<usize,engine::Error> result=if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==3){engine::compile_input(e,selected_input(input)?,65536)}
            else if(mode==4){engine::compile(e,selected(ordinary)?,65536)}
            else{engine::compile_output(e,selected(ordinary)?,65536)};
        if(mode==2){
            // Output lowering carries the first signature result to proof.
            let usize program=id(result);
            unsafe{bc_runtime_engine_test_signature_stopped(1)};
            release(e,program);
        }else{
            rejected_compile_deadline(result);
            unsafe{bc_runtime_engine_test_signature_stopped(0)};
            assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        }
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> compile_origin_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;fn ref u8[] tail(ref u8[] data){return data[1..];}pub fn i32 chosen(){return 42;}";
    let ref u8[] input=b"module app;fn ref u8[] tail(ref u8[] data){return data[1..];}pub fn i32 chosen(ref u8[] data){return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<6){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_origin(start+20000000,if(mode==2 || mode==5){2}else{1})};
        let Result<usize,engine::Error> result=if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==3){engine::compile_input(e,selected_input(input)?,65536)}
            else if(mode>=4){engine::compile(e,selected(ordinary)?,65536)}
            else{engine::compile_output(e,selected(ordinary)?,65536)};
        if(mode==2){
            // Output lowering carries the first origin inference result to proof.
            let usize program=id(result);
            unsafe{bc_runtime_engine_test_origin_stopped(1)};
            release(e,program);
        }else{
            rejected_compile_deadline(result);
            unsafe{bc_runtime_engine_test_origin_stopped(0)};
            assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        }
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}

fn Result<usize,u8> record_scan_publication_deadline(){
    let modules::Index index=indexed(b"module app;struct P{i32 x;}pub fn i32 chosen(){return 42;}")?;
    let collecting::Prepared input=switch(collecting::collect(ref index)){
        case .ok(v):{v}case .err(_):{return .err(10);}
    };
    let ref u8[] source=collecting::source(ref index);
    let ref context::Table scope=ref input.context;
    unsafe{bc_runtime_engine_test_set_clock(199)};
    switch(record_scan::scan_scoped_until(source,scope,200,16)){
        case .ok(table):{assert(table.layouts.count==1 && table.layouts.fields[0]==1);}
        case .err(_):{assert(false);}
    };
    unsafe{bc_runtime_engine_test_expire_in_record_scan(200,2)};
    switch(record_scan::scan_scoped_until(source,scope,200,16)){
        case .ok(_):{assert(false);}
        case .err(e):{assert(e.kind==errors::deadline_kind() && e.location==errors::absent_location());}
    };
    unsafe{bc_runtime_engine_test_record_scan_stopped()};
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> stop_during_aggregate_preparation(ref mut engine::Engine e,u8 phase){
    let ref u8[] source=b"module app;struct First{i32 a;}struct Second{First next;}fn i32 probe(i32[2] values,First one,Second two){return values[0]+one.a;}pub fn i32 chosen(){return 77;}";
    let Heap idle=heap();
    let usize next=unsafe{bc_runtime_engine_test_compile_next(e as ptr void)};
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize job=id(engine::begin_compile(e,selected(source)?,65536));
    let engine::CompileStatus ready=prepare_compile(e,job)?;
    var engine::CompileStatus progress=begin_lowering(e,job,ready)?;
    let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(e as ptr void)};
    let usize attempts=unsafe{probe_attempts()};
    let usize start=progress.batches;
    while(unsafe{bc_runtime_engine_test_aggregate_cursor(e as ptr void,phase)}==0){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(e,job))?;
        assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches<=prior+1 && progress.batches<start+512);
    }
    assert(unsafe{bc_runtime_engine_test_aggregate_cursor(e as ptr void,phase)}==1 && progress.batches>start);
    assert(fuel==budget::unlimited() && unsafe{bc_runtime_engine_test_compile_fuel(e as ptr void)}==fuel);
    assert(unsafe{probe_attempts()}==attempts);
    assert(retained(e).program_bytes==0);
    let bool expiry=phase==1 || phase==7;
    let engine::CompileStatus stopped=if(expiry){
        unsafe{bc_runtime_engine_test_set_clock(20000100)};
        compile_status(engine::step_compile(e,job))?
    }else{compile_status(engine::cancel_compile(e,job))?};
    assert(stopped.program==0 && stopped.batches==progress.batches);
    if(expiry){
        assert(compile_state(stopped.state)==3 && stopped.failure.status==4);
        assert(stopped.failure.diagnostic.code.kind==errors::deadline_kind());
    }else{assert(compile_state(stopped.state)==4);}
    assert(engine::detach_compile(e,job).is_ok && retained(e).compile_source_bytes==0 && retained(e).program_bytes==0);
    assert(unsafe{bc_runtime_engine_test_compile_next(e as ptr void)}==next);
    counts(e,0,0,0);same_heap(ref idle);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}

fn Result<usize,u8> compile_record_scan_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;struct P{i32 x;}pub fn i32 chosen(){return 42;}";
    let ref u8[] input=b"module app;struct P{i32 x;}pub fn i32 chosen(ref u8[] data){return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_record_scan(start+20000000,1)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile_output(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==2){engine::compile_input(e,selected_input(input)?,65536)}
            else{engine::compile(e,selected(ordinary)?,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_record_scan_stopped()};
        assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}

fn Result<usize,u8> compile_body_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){let i32 x=20+22;return x;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){let i32 x=20+22;return x;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_body(start+20000000)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile_output(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_granted_output(e,indexed(input)?,run,65536)}
            else if(mode==2){engine::compile_input(e,selected_input(input)?,65536)}
            else{engine::compile(e,selected(ordinary)?,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_body_stopped()};
        assert(unsafe{bc_runtime_engine_test_proof_count()}==0);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> conditional_argument_steps(ref u8[] source,usize mode,u32 checkpoint){
    var engine::Engine e=if(mode<2){configured_engine(output_policy(true)?)?}else{created()?};
    let Heap idle=heap();
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    if(mode==2){unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};}
    let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
    var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
    // The setup helpers already bound source and metadata preparation. Bound
    // this lowering probe by its own dispatches, including uncharged dispatches.
    var usize steps=0;
    while(unsafe{if(checkpoint!=0){bc_runtime_engine_test_conditional_in_expression(ref e as ptr void,checkpoint-1)}
        else{bc_runtime_engine_test_conditional_between_arms(ref e as ptr void)}}==0){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        steps+=1;
        assert(compile_state(progress.state)==6 && progress.program==0 && steps<8192);
        assert(progress.batches>=prior && progress.batches<=prior+1);
    }
    let Heap held=heap();
    let usize attempts=unsafe{probe_attempts()};
    let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
    if(checkpoint==32){assert(held.bytes==idle.bytes+retained(ref e).compile_source_bytes);}
    let usize batches=progress.batches;
    progress=compile_status(engine::step_compile(ref mut e,job))?;
    assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches==batches+1);
    assert(retained(ref e).program_bytes==0 && unsafe{probe_attempts()}==attempts);
    assert(unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel);
    same_heap(ref held);
    if(checkpoint!=0){assert(unsafe{bc_runtime_engine_test_conditional_in_expression(ref e as ptr void,checkpoint-1)}!=0);}
    if(mode<2){
        let engine::CompileStatus stopped=if(mode==0){compile_status(engine::cancel_compile(ref mut e,job))?}
            else{unsafe{bc_runtime_engine_test_set_clock(20000100)};compile_status(engine::step_compile(ref mut e,job))?};
        assert(compile_state(stopped.state)==if(mode==0){4}else{3});
        assert(stopped.program==0 && stopped.batches==progress.batches);
        if(mode==1){
            assert(stopped.failure.status==4 && stopped.failure.diagnostic.code.kind==errors::deadline_kind());
            assert(stopped.failure.diagnostic.at.source==sources::no_source().source);
        }
        same_heap(ref idle);
    }else{
        let engine::CompileStatus lowered=lower_compile(ref mut e,job,progress)?;
        if(checkpoint==32){assert(unsafe{probe_attempts()}==attempts);}
        let engine::CompileStatus proving=start_proof(ref mut e,job,lowered)?;
        let engine::CompileStatus done=complete_proof(ref mut e,job,proving)?;
        assert(done.program==1);
        let usize instance=id(engine::create_instance(ref mut e,done.program,16000000));
        let engine::Event result=event(engine::execute_once(ref mut e,instance));
        assert(result.kind==1 && result.value==77);
        destroy(ref mut e,instance);release(ref mut e,done.program);
    }
    assert(engine::detach_compile(ref mut e,job).is_ok);
    let memory::Observation released=retained(ref e);
    assert(released.compile_source_bytes==0 && released.program_bytes==0);
    counts(ref mut e,0,0,0);same_heap(ref idle);
    close(ref mut e);unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}

struct CompileSchedule { usize batches; usize compile_fuel; usize guest_fuel; }
fn Result<CompileSchedule,u8> compile_schedule(usize group){
    let ref u8[] source=b"module app;fn ref i32[] tail(ref i32[] p){let i32 unused=0;return ref p;}pub fn i32 chosen(){let i32[16] a=[77,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15];let ref i32[] b=tail(ref a);return b[0];}";
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile_output(ref mut e,selected(source)?,65536));
    let usize budget=16000000;
    unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,budget)};
    var engine::CompileStatus progress=compile_status(engine::observe_compile(ref e,job))?;
    var usize round=0;
    while(progress.program==0){
        let usize size=if(group==0){1+3*(round%3)}else{group};
        var usize step=0;
        while(step<size && progress.program==0){
            let usize before=progress.batches;
            assert(retained(ref e).program_bytes==0);
            progress=compile_status(engine::step_compile(ref mut e,job))?;
            let u8 state=compile_state(progress.state);
            assert(state!=3 && state!=4 && progress.batches>=before && progress.batches<=before+1 && progress.batches<8192);
            step+=1;
        }
        let usize fuel=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
        let engine::CompileStatus observed=compile_status(engine::observe_compile(ref e,job))?;
        assert(observed.program==progress.program && compile_state(observed.state)==compile_state(progress.state) &&
            observed.batches==progress.batches && unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)}==fuel);
        round+=1;
    }
    assert(compile_state(progress.state)==2 && progress.program==1 && retained(ref e).compile_source_bytes==0);
    let usize remaining=unsafe{bc_runtime_engine_test_compile_fuel(ref e as ptr void)};
    assert(remaining>0 && remaining<budget);
    let usize instance=id(engine::create_output_instance(ref mut e,progress.program,budget,0,true));
    let engine::Event result=event(engine::execute_once(ref mut e,instance));
    assert(result.kind==1 && result.value==77 && result.fuel_known);
    destroy(ref mut e,instance);
    release(ref mut e,progress.program);
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);
    same_heap(ref idle);
    close(ref mut e);
    return .ok(CompileSchedule{.batches=progress.batches,.compile_fuel=budget-remaining,.guest_fuel=budget-result.remaining});
}
fn Result<usize,u8> equivalent_compile_schedules(){
    let CompileSchedule single=compile_schedule(1)?;
    let CompileSchedule grouped=compile_schedule(8)?;
    let CompileSchedule mixed=compile_schedule(0)?;
    assert(single.batches==grouped.batches && single.compile_fuel==grouped.compile_fuel && single.guest_fuel==grouped.guest_fuel);
    assert(single.batches==mixed.batches && single.compile_fuel==mixed.compile_fuel && single.guest_fuel==mixed.guest_fuel);
    return .ok(single.batches);
}

fn Result<usize,u8> cancel_conditional_clear(ref u8[] source){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};
    var engine::CompileStatus progress=prepare_compile_bounded(ref mut e,job,1024)?;
    while(unsafe{bc_runtime_engine_test_conditional_cleared(ref e as ptr void)}==0){
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(compile_state(progress.state)<3 || compile_state(progress.state)==6);
        assert(progress.program==0 && progress.batches<8192);
    }
    assert(unsafe{bc_runtime_engine_test_conditional_cleared(ref e as ptr void)}==4096);
    let engine::CompileStatus stopped=compile_status(engine::cancel_compile(ref mut e,job))?;
    assert(compile_state(stopped.state)==4 && stopped.program==0 && stopped.batches==progress.batches);
    assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);same_heap(ref idle);close(ref mut e);
    return .ok(0);
}

fn Result<usize,u8> conditional_slot_oom(ref u8[] source,u32 checkpoint,i64 successful_allocations){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    unsafe{bc_runtime_engine_test_set_compile_fuel(ref mut e as ptr mut void,16000000)};
    let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
    var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
    while(unsafe{bc_runtime_engine_test_conditional_in_expression(ref e as ptr void,checkpoint)}==0){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        // Earlier scalar record paths now meter the field lookup in this fixture.
        assert(compile_state(progress.state)==6 && progress.program==0 && progress.batches<8192);
        assert(progress.batches>=prior && progress.batches<=prior+1);
    }
    let usize attempts=unsafe{probe_attempts()};
    unsafe{bc_runtime_engine_test_fail(successful_allocations)};
    let Result<engine::CompileStatus,engine::Error> step=engine::step_compile(ref mut e,job);
    unsafe{bc_runtime_engine_test_fail(-1)};
    let engine::CompileStatus stopped=compile_status(step)?;
    assert(compile_state(stopped.state)==3 && stopped.program==0 && stopped.failure.status==6);
    assert(unsafe{probe_attempts()}==attempts+if(successful_allocations==0){1}else{2});
    assert(retained(ref e).compile_source_bytes==0 && retained(ref e).program_bytes==0);
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);
    same_heap(ref idle);
    close(ref mut e);
    return .ok(0);
}

fn void conditional_argument_cases(ref Heap before){
    let ref u8[] array=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){let result=use((if(same(20+18)==38){[38,39]}else{[0,0]}));return result[0]+result[1];}";
    let ref u8[] record=b"module app;struct Price{i32 amount;}fn i32[2] use(Price p){return [p.amount,39];}fn Option<i32> pick(i32 n){return .some(n);}pub fn i32 chosen(){let result=use(switch(pick(19+19)){case .some(v):{Price{.amount=v}}case .none:{Price{.amount=0}}});return result[0]+result[1];}";
    let ref u8[] returned=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){let result=use(if(true){return same(20+18)+39;}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] local=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){let result=use(if(true){let i32 x=same(20+18);let y=same(x+1);[x,y]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] local_record=b"module app;struct Price{i32 amount;}fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){let result=use(if(true){let p=Price{.amount=same(20+18)};[p.amount,39]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] assignment=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var i32 x=0;let result=use(if(true){x=38;x+=same(x+1);[x,0]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] grouped=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var i32 x=0;let result=use(if(true){(((x)))=38;(((x)))+=same(x+1);[x,0]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] elements=b"module app;fn i32[2] use(i32[2] a){return a;}fn usize offset(usize n){return n;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var a=[0,0];let result=use(if(true){a[offset(0+1)]=38;a[offset(0+1)]+=same(19+20);[a[1],a[0]]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] grouped_elements=b"module app;fn i32[2] use(i32[2] a){return a;}fn usize offset(usize n){return n;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var a=[0,0];let result=use(if(true){(a)[offset(0+1)]=38;((a[offset(0+1)]))+=same(19+20);[a[1],a[0]]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] fields=b"module app;struct Price{i32 base;i32 amount;}struct Cart{i32 count;Price item;}fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var Cart cart=Cart{.count=0,.item=Price{.base=39,.amount=0}};let result=use(if(true){cart.item.amount=19;cart.item.amount+=same(18+1);[cart.item.amount,cart.item.base]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] grouped_fields=b"module app;struct Price{i32 base;i32 amount;}struct Cart{i32 count;Price item;}fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){var Cart cart=Cart{.count=0,.item=Price{.base=39,.amount=0}};let result=use(if(true){(cart).item.amount=19;((cart.item).amount)+=same(18+1);[cart.item.amount,cart.item.base]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] record_copies=b"module app;struct Price{i32 amount;}struct Cart{i32 count;Price item;}fn i32[2] use(i32[2] a){return a;}pub fn i32 chosen(){var Cart cart=Cart{.count=0,.item=Price{.amount=0}};let seed=Cart{.count=38,.item=Price{.amount=0}};let replacement=Cart{.count=0,.item=Price{.amount=39}};let result=use(if(true){cart=seed;((cart))=seed;((cart).item)=((replacement.item));[cart.count,cart.item.amount]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] control=b"module app;fn i32[2] use(i32[2] a){return a;}fn Option<i32> pick(i32 n){return .some(n);}pub fn i32 chosen(){var i32 x=0;let result=use(if(true){{var i32 i=0;while(i<4){i+=1;if(i==1){continue;}if(i==3){break;}x+=38;}for(var i32 j=0;j<2;j+=1){if(j==0){continue;}x+=39;}switch(pick(1)){case .some(v):{x+=v-1;}case .none:{x=0;}}}[x,0]}else{[0,0]});return result[0]+result[1];}";
    let ref u8[] array_tails=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32 same(i32 n){return n;}pub fn i32 chosen(){let result=use(if(false){([same(10),same(22),])}else{([same(20+18);2])});return result[0]+result[1]+1;}";
    let ref u8[] array_call_tail=b"module app;fn i32[2] use(i32[2] a){return a;}fn i32[2] make(i32 n){return [n,0];}fn i32 same(i32 n){return n;}fn i32 score(bool use_call){let seed=[17,21];let result=use(if(!use_call){((seed))}else{((make(same(19+20))))});return result[0]+result[1];}pub fn i32 chosen(){return score(false)+score(true);}";
    let ref u8[] record_projections=b"module app;struct Price{i32 base;i32 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Price p){return [p.base,p.fee];}fn i32 same(i32 n){return n;}fn Cart make(i32 n){return Cart{.count=0,.item=Price{.base=n,.fee=20}};}fn i32 score(bool call){let seed=Cart{.count=0,.item=Price{.base=17,.fee=21}};let result=use(if(!call){((seed).item)}else{((make(same(18+1)).item))});return result[0]+result[1];}pub fn i32 chosen(){return score(false)+score(true);}";
    let ref u8[] record_call_tail=b"module app;struct Price{i32 amount;}fn i32[2] use(Price p){return [p.amount,39];}fn Price make(i32 n){return Price{.amount=n};}pub fn i32 chosen(){let seed=Price{.amount=0};let result=use(if(false){seed}else{(make(20+18))});return result[0]+result[1];}";
    let ref u8[] constructor_tail=b"module app;struct Price{i32 base;i32 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Price p){return [p.base,p.fee];}fn i32 same(i32 n){return n;}fn i32 score(bool project){let result=use(if(!project){Price{.base=17,.fee=21}}else{((Cart{.count=0,.item=Price{.base=same(18+1),.fee=20}}).item)});return result[0]+result[1];}pub fn i32 chosen(){return score(false)+score(true);}";
    let ref u8[] constructor_child=b"module app;struct Price{i32 base;i32 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.base,c.item.fee];}pub fn i32 chosen(){let seed=Cart{.count=0,.item=Price{.base=18,.fee=20}};let item=Price{.base=19,.fee=20};let result=use(if(true){Cart{.count=39,.item=seed.item}}else{Cart{.count=0,.item}});return result[0]+result[1];}";
    let ref u8[] constructor_call=b"module app;struct Price{i32 base;u8 fee;}struct Cart{i32 count;Price item;}fn Price price(i32 n){return Price{.base=n,.fee=20};}fn Cart make(i32 n){return Cart{.count=0,.item=Price{.base=n,.fee=20}};}fn i32 same(i32 n){return n;}fn i32[2] use(Cart c){return [c.count+c.item.base,c.item.fee as i32];}fn i32 score(bool project){let result=use(if(project){Cart{.count=0,.item=make(same(17+2)).item}}else{Cart{.count=0,.item=price(same(16+2))}});return result[0]+result[1];}pub fn i32 chosen(){return score(true)+score(false);}";
    let ref u8[] constructor_grouped=b"module app;struct Price{i32 base;u8 fee;}struct Cart{i32 count;Price item;}fn Cart make(i32 n){return Cart{.count=0,.item=Price{.base=n,.fee=20}};}fn i32[2] use(Cart c){return [c.count+c.item.base,c.item.fee as i32];}pub fn i32 chosen(){let seed=Cart{.count=0,.item=Price{.base=18,.fee=20}};let result=use(if(true){Cart{.count=39,.item=((make(9+9)).item)}}else{Cart{.count=39,.item=((seed).item)}});return result[0]+result[1];}";
    let ref u8[] constructor_literal=b"module app;struct Price{i32 base;u8 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.base,c.item.fee as i32];}pub fn i32 chosen(){let u8 fee=20;let result=use(if(true){Cart{.count=39,.item=((Cart{.count=99,.item=Price{.base=18,.fee}}).item)}}else{Cart{.count=0,.item=(Price{.base=0,.fee})}});return result[0]+result[1];}";
    let ref u8[] declaration_fields=b"module app;struct Price{i32 base;i32 fee;}struct Cart{Price item;}fn i32 score(bool project){let seed=Cart{.item=Price{.base=17,.fee=21}};let direct=Cart{.item=if(!project){seed.item}else{Price{.base=0,.fee=0}}};let grouped=Cart{.item=((if(project){Cart{.item=Price{.base=19,.fee=20}}}else{seed})).item};return if(project){grouped.item.base+grouped.item.fee}else{direct.item.base+direct.item.fee};}pub fn i32 chosen(){return score(false)+score(true);}";
    let ref u8[] argument_fields=b"module app;struct Price{i32 base;i32 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.base,c.item.fee];}pub fn i32 chosen(){let seed=Price{.base=18,.fee=20};let result=use(Cart{.count=39,.item=((Cart{.count=0,.item=if(false){Price{.base=0,.fee=0}}else{seed}}).item)});return result[0]+result[1];}";
    let ref u8[] nested_fields=b"module app;struct Price{i32 base;i32 fee;}struct Cart{Price item;}struct Shop{Cart cart;}fn i32[2] use(Shop s){return [s.cart.item.base,s.cart.item.fee];}pub fn i32 chosen(){let seed=Price{.base=38,.fee=39};let result=use(if(true){Shop{.cart=(if(true){Cart{.item=if(false){Price{.base=0,.fee=0}}else{seed}}}else{Cart{.item=seed}})}}else{Shop{.cart=if(false){Cart{.item=seed}}else{Cart{.item=Price{.base=0,.fee=0}}}}});return result[0]+result[1];}";
    assert(conditional_slot_oom(nested_fields,32,0).is_ok);same_heap(before);
    assert(conditional_slot_oom(nested_fields,32,1).is_ok);same_heap(before);
    assert(conditional_slot_oom(nested_fields,33,0).is_ok);same_heap(before);
    assert(cancel_conditional_clear(nested_fields).is_ok);same_heap(before);
    var usize mode=0;
    while(mode<3){
        assert(conditional_argument_steps(nested_fields,mode,32).is_ok);same_heap(before);
        assert(conditional_argument_steps(declaration_fields,mode,30).is_ok);same_heap(before);
        assert(conditional_argument_steps(argument_fields,mode,31).is_ok);same_heap(before);
        assert(conditional_argument_steps(array,mode,0).is_ok);same_heap(before);
        assert(conditional_argument_steps(record,mode,0).is_ok);same_heap(before);
        assert(conditional_argument_steps(array,mode,1).is_ok);same_heap(before);
        assert(conditional_argument_steps(record,mode,1).is_ok);same_heap(before);
        assert(conditional_argument_steps(returned,mode,2).is_ok);same_heap(before);
        assert(conditional_argument_steps(local,mode,3).is_ok);same_heap(before);
        assert(conditional_argument_steps(local_record,mode,4).is_ok);same_heap(before);
        assert(conditional_argument_steps(assignment,mode,5).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped,mode,6).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped,mode,5).is_ok);same_heap(before);
        assert(conditional_argument_steps(elements,mode,7).is_ok);same_heap(before);
        assert(conditional_argument_steps(elements,mode,8).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped_elements,mode,9).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped_elements,mode,10).is_ok);same_heap(before);
        assert(conditional_argument_steps(fields,mode,11).is_ok);same_heap(before);
        assert(conditional_argument_steps(fields,mode,12).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped_fields,mode,13).is_ok);same_heap(before);
        assert(conditional_argument_steps(grouped_fields,mode,14).is_ok);same_heap(before);
        assert(conditional_argument_steps(record_copies,mode,15).is_ok);same_heap(before);
        assert(conditional_argument_steps(record_copies,mode,16).is_ok);same_heap(before);
        assert(conditional_argument_steps(control,mode,17).is_ok);same_heap(before);
        assert(conditional_argument_steps(array_tails,mode,18).is_ok);same_heap(before);
        assert(conditional_argument_steps(array_tails,mode,19).is_ok);same_heap(before);
        assert(conditional_argument_steps(array_call_tail,mode,20).is_ok);same_heap(before);
        assert(conditional_argument_steps(record_projections,mode,21).is_ok);same_heap(before);
        assert(conditional_argument_steps(record_projections,mode,22).is_ok);same_heap(before);
        assert(conditional_argument_steps(record_call_tail,mode,23).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_tail,mode,24).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_tail,mode,25).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_child,mode,26).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_call,mode,27).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_call,mode,28).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_grouped,mode,28).is_ok);same_heap(before);
        assert(conditional_argument_steps(constructor_literal,mode,29).is_ok);same_heap(before);
        mode+=1;
    }
}

fn Result<usize,u8> ordinary_proof_deadline(ref mut engine::Engine e){
    let ref u8[] legacy=b"module app;pub fn i32 chosen(){var a=[0,0];a[1]=42;let b=a;return b[1];}";
    let ref u8[] references=b"module app;pub fn i32 chosen(){let ref u8[] marker=b\"*\";var a=[0,0];a[1]=42;let b=a;return b[1];}";
    let Heap idle=heap();
    var usize mode=0;
    let u8[8] phases=[1,2,3,5,6,7,10,11];
    while(mode<16){
        let ref u8[] source=if(mode<8){legacy}else{references};
        let entries::Entry entry=selected(source)?;
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_ordinary_proof(start+20000000,phases[mode%8])};
        rejected_compile_deadline(engine::compile(e,entry,65536));
        assert(unsafe{bc_runtime_engine_test_proof_count()}==1);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> ordinary_record_proof_deadline(ref mut engine::Engine e){
    let ref u8[] ordinary=b"module app;struct P{i32 x;}struct R{P p;i32 y;}fn i32[2] relay_array(i32[2] a){return [a[0],a[1]];}fn R relay_record(R r){return R{.p=P{.x=r.p.x},.y=r.y};}pub fn i32 chosen(){let a=relay_array([20,22]);let R r=relay_record(R{.p=P{.x=a[0]},.y=a[1]});return r.p.x+r.y;}";
    let ref u8[] references=b"module app;struct P{i32 x;}struct R{P p;i32 y;}fn i32[2] relay_array(i32[2] a){return [a[0],a[1]];}fn R relay_record(R r){return R{.p=P{.x=r.p.x},.y=r.y};}pub fn i32 chosen(){let ref u8[] marker=b\"*\";let a=relay_array([20,22]);let R r=relay_record(R{.p=P{.x=a[0]},.y=a[1]});return r.p.x+r.y;}";
    let Heap idle=heap();
    var usize mode=0;
    let u8[6] phases=[8,9,15,16,17,18];
    while(mode<12){
        let ref u8[] source=if(mode<6){ordinary}else{references};
        let entries::Entry entry=selected(source)?;
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_ordinary_proof(start+20000000,phases[mode%6])};
        rejected_compile_deadline(engine::compile(e,entry,65536));
        assert(unsafe{bc_runtime_engine_test_proof_count()}==1);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> ordinary_slice_proof_deadline(ref mut engine::Engine e){
    let ref u8[] ordinary=b"module app;fn i32 set_answer(ref mut i32[] selected){selected[0]=42;return selected[0];}pub fn i32 chosen(){var i32[3] values=[0;3];let ref mut i32[] parent=ref mut values;{let ref mut i32[] child=ref mut parent[1..2];let i32 answer=set_answer(ref mut child);if(child[0]!=answer){return 0;}}return parent[1];}";
    let ref u8[] references=b"module app;fn i32 set_answer(ref mut i32[] selected){selected[0]=42;return selected[0];}pub fn i32 chosen(){let ref u8[] marker=b\"*\";var i32[3] values=[0;3];let ref mut i32[] parent=ref mut values;{let ref mut i32[] child=ref mut parent[1..2];let i32 answer=set_answer(ref mut child);if(child[0]!=answer){return 0;}}return parent[1];}";
    let Heap idle=heap();
    var usize mode=0;
    let u8[3] phases=[12,13,14];
    while(mode<6){
        let ref u8[] source=if(mode<3){ordinary}else{references};
        let entries::Entry entry=selected(source)?;
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_proof_begin()};
        unsafe{bc_runtime_engine_test_expire_in_ordinary_proof(start+20000000,phases[mode%3])};
        rejected_compile_deadline(engine::compile(e,entry,65536));
        assert(unsafe{bc_runtime_engine_test_proof_count()}==1);
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> output_prepare_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){output::emit(ref b\"one\");return 42;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref b\"one\");return 42;}";
    let Heap idle=heap();
    let u8[6] stages=[1,2,3,4,5,6];
    var usize mode=0;
    while(mode<12){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_expire_in_output_prepare(start+20000000,stages[mode%6])};
        let Result<usize,engine::Error> result=if(mode<6){engine::compile_output(e,selected(ordinary)?,65536)}
            else{engine::compile_granted_output(e,indexed(input)?,run,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_output_prepare_stopped()};
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> direct_output_retention_stops(ref mut engine::Engine e){
    let ref u8[] source=b"module app;pub fn i32 chosen(){output::emit(ref b\"ok\");return 77;}";
    let Heap idle=heap();
    let usize next=unsafe{bc_runtime_engine_test_compile_next(e as ptr void)};
    var u32 mode=1;
    while(mode<=3){
        let usize start=100+(mode as usize)*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        let entries::Entry entry=selected(source)?;
        unsafe{bc_runtime_engine_test_begin_direct_retention(start+20000000,mode)};
        rejected_compile_deadline(engine::compile_output(e,entry,65536));
        unsafe{bc_runtime_engine_test_end_direct_retention()};
        counts(e,0,0,0);same_heap(ref idle);
        let memory::Observation balance=retained(e);
        assert(balance.program_bytes==0 && balance.compile_source_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    let usize program=id(engine::compile_output(e,selected(source)?,65536));
    assert(program==next);
    release(e,program);same_heap(ref idle);

    var engine::Engine trusted=created()?;
    let Heap trusted_idle=heap();
    let usize executable=id(engine::compile_output(ref mut trusted,selected(source)?,65536));
    let usize instance=id(engine::create_output_instance(ref mut trusted,executable,16000000,2,true));
    let engine::Event result=event(engine::execute_once(ref mut trusted,instance));
    assert(result.kind==1 && result.value==77);
    {
        let engine::Output output=take(ref mut trusted,instance)?;
        assert(bytes::equal(engine::output_view(ref output),b"ok"));
    }
    destroy(ref mut trusted,instance);release(ref mut trusted,executable);same_heap(ref trusted_idle);
    close(ref mut trusted);
    return .ok(0);
}
fn Result<usize,u8> place_plan_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){return 42;}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){return 42;}";
    let ref u8[] output=b"module app;pub fn i32 chosen(){output::emit(ref b\"one\");return 42;}";
    let ref u8[] both=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref b\"one\");return 42;}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        var u8 scan=1;
        // Output preparation reuses the aggregate and record scan results.
        while(scan<=2){
            let usize start=100+(mode*2+(scan as usize)-1)*20000000;
            unsafe{bc_runtime_engine_test_set_clock(start)};
            unsafe{bc_runtime_engine_test_expire_in_plan(start+20000000,scan,0)};
            let Result<usize,engine::Error> result=if(mode==0){engine::compile(e,selected(ordinary)?,65536)}
                else if(mode==1){engine::compile_input(e,selected_input(input)?,65536)}
                else if(mode==2){engine::compile_output(e,selected(output)?,65536)}
                else{engine::compile_granted_output(e,indexed(both)?,run,65536)};
            rejected_compile_deadline(result);
            unsafe{bc_runtime_engine_test_plan_stopped()};
            counts(e,0,0,0);same_heap(ref idle);
            assert(retained(e).program_bytes==0);
            scan+=1;
        }
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> list_plan_deadline(ref mut engine::Engine e,ref configs::RunConfig run){
    let ref u8[] ordinary=b"module app;pub fn i32 chosen(){let a=[20,22];return a[0]+a[1];}";
    let ref u8[] input=b"module app;pub fn i32 chosen(ref u8[] data){let a=[20,22];return a[0]+a[1];}";
    let ref u8[] output=b"module app;pub fn i32 chosen(){output::emit(ref b\"one\");let a=[20,22];return a[0]+a[1];}";
    let ref u8[] both=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref b\"one\");let a=[20,22];return a[0]+a[1];}";
    let Heap idle=heap();
    var usize mode=0;
    while(mode<4){
        let usize start=100+mode*20000000;
        unsafe{bc_runtime_engine_test_set_clock(start)};
        unsafe{bc_runtime_engine_test_expire_in_plan(start+20000000,1,1)};
        let Result<usize,engine::Error> result=if(mode==0){engine::compile(e,selected(ordinary)?,65536)}
            else if(mode==1){engine::compile_input(e,selected_input(input)?,65536)}
            else if(mode==2){engine::compile_output(e,selected(output)?,65536)}
            else{engine::compile_granted_output(e,indexed(both)?,run,65536)};
        rejected_compile_deadline(result);
        unsafe{bc_runtime_engine_test_plan_stopped()};
        counts(e,0,0,0);same_heap(ref idle);
        assert(retained(e).program_bytes==0);
        mode+=1;
    }
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn ref u8[] ordinary_image_source(){return b"module app;pub fn i32 chosen(){let ref str marker=\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\xED\x95\x9C tail\";return 42;}";}
fn Result<usize,u8> ordinary_image_deadline(ref mut engine::Engine e){
    let Heap idle=heap();
    let entries::Entry entry=selected(ordinary_image_source())?;
    unsafe{bc_runtime_engine_test_set_clock(100)};
    unsafe{bc_runtime_engine_test_proof_begin()};
    unsafe{bc_runtime_engine_test_expire_in_ordinary_proof(20000100,4)};
    rejected_compile_deadline(engine::compile(e,entry,65536));
    assert(unsafe{bc_runtime_engine_test_proof_count()}==1);
    counts(e,0,0,0);same_heap(ref idle);
    assert(retained(e).program_bytes==0);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    return .ok(0);
}
fn Result<usize,u8> ordinary_deadline_success(ref mut engine::Engine e){
    let ref u8[] plain=b"module app;pub fn i32 chosen(){return 42;}";
    let ref u8[] references=ordinary_image_source();
    let Heap idle=heap();
    let usize next=unsafe{bc_runtime_engine_test_compile_next(e as ptr void)};
    var usize mode=0;
    while(mode<2){
        let ref u8[] source=if(mode==0){plain}else{references};
        let entries::Entry entry=selected(source)?;
        unsafe{bc_runtime_engine_test_set_clock(100)};
        unsafe{bc_runtime_engine_test_clock_advance(3,20000099)};
        let usize p=id(engine::compile(e,entry,65536));
        unsafe{bc_runtime_engine_test_use_os_clock()};
        assert(p==next+mode);
        counts(e,1,0,0);
        release(e,p);counts(e,0,0,0);same_heap(ref idle);
        mode+=1;
    }
    return .ok(0);
}
fn Result<usize,u8> configured_compile_deadline(){
    let policy::Policy ceiling=output_policy(true)?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    var engine::Engine e=configured_engine(ceiling)?;
    let usize context_checked=compile_context_deadline(ref mut e,ref granted)?;
    let usize resumable_source=resumable_module_source()?;
    let usize feature_checked=compile_feature_deadline(ref mut e)?;
    literal_transaction_deadline();
    let usize literal_checked=compile_literal_deadline(ref mut e,ref granted)?;
    let usize signature_checked=compile_signature_deadline(ref mut e,ref granted)?;
    let usize origin_checked=compile_origin_deadline(ref mut e,ref granted)?;
    let usize record_publication=record_scan_publication_deadline()?;
    discard stop_during_aggregate_preparation(ref mut e,1)?;
    discard stop_during_aggregate_preparation(ref mut e,3)?;
    discard stop_during_aggregate_preparation(ref mut e,4)?;
    discard stop_during_aggregate_preparation(ref mut e,5)?;
    discard stop_during_aggregate_preparation(ref mut e,7)?;
    let usize record_checked=compile_record_scan_deadline(ref mut e,ref granted)?;
    let usize body_checked=compile_body_deadline(ref mut e,ref granted)?;
    let usize proof_checked=ordinary_proof_deadline(ref mut e)?;
    let usize record_proof_checked=ordinary_record_proof_deadline(ref mut e)?;
    let usize slice_proof_checked=ordinary_slice_proof_deadline(ref mut e)?;
    let usize output_prepare_checked=output_prepare_deadline(ref mut e,ref granted)?;
    discard direct_output_retention_stops(ref mut e)?;
    let usize place_checked=place_plan_deadline(ref mut e,ref granted)?;
    let usize list_checked=list_plan_deadline(ref mut e,ref granted)?;
    let usize image_checked=ordinary_image_deadline(ref mut e)?;
    let usize checked=compile_deadline(ref mut e,ref granted)?;
    let usize ordinary_checked=ordinary_deadline_success(ref mut e)?;
    close(ref mut e);return .ok(0);
}
fn void deadline_result(ref mut engine::Engine e,usize i,engine::Event done,usize remaining){
    assert(done.kind==2 && done.value==0 && done.remaining==remaining && done.fuel_known);
    assert(done.diagnostic.code.kind==errors::deadline_kind() && done.diagnostic.at.source==sources::no_source().source);
    frozen(e,i,done);
    switch(engine::take_output(e,i)){
        case .ok(o):{assert(!engine::output_available(ref o) && engine::output_view(ref o).len==0);}
        case .err(_):{assert(false);}
    };
}
fn Result<usize,u8> configured_deadline(){
    let policy::Policy ceiling=output_policy(true)?;
    let configs::RunConfig granted=run_config(ref ceiling,0)?;
    var engine::Engine e=configured_engine(ceiling)?;
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);var i32 n=0;while(n<64){n+=1;}return 42;}";
    let usize p=id(engine::compile_granted_output(ref mut e,indexed(source)?,ref granted,65536));
    unsafe{bc_runtime_engine_test_set_clock(100)};
    let usize a=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"A\x00")?));
    let usize b=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"B")?));
    let usize c=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"C")?));
    lifecycle::warm(ref mut e,a);
    lifecycle::warm(ref mut e,b);
    let engine::Event success=finish(ref mut e,c,4096);
    assert(success.kind==1 && success.value==42);
    var usize n=0;
    while(n<16){assert(tick(ref mut e,a,1).kind==4 && tick(ref mut e,b,1).kind==4);n+=1;}
    unsafe{bc_runtime_engine_test_set_clock(10000099)};
    let engine::Event before=tick(ref mut e,a,1);
    assert(before.kind==4 && id(engine::lifecycle_phase(ref e,a))==5);
    same_event(before,status_event(ref e,a,.Running));
    let engine::Event cancelling=event(engine::cancel_ready(ref mut e,b));
    assert(cancelling.kind==4);
    let engine::Event cancel_cause=status_event(ref e,b,.Stopping);
    assert(cancel_cause.kind==3 && cancel_cause.remaining==cancelling.remaining);
    rejected_take(engine::take_output(ref mut e,b),11);
    unsafe{bc_runtime_engine_test_set_clock(10000100)};
    let engine::Event expiring=event(engine::cancel_ready(ref mut e,a));
    assert(expiring.kind==4 && expiring.remaining==before.remaining);
    let engine::Event expiry_cause=status_event(ref e,a,.Stopping);
    assert(expiry_cause.kind==2 && expiry_cause.diagnostic.code.kind==errors::deadline_kind());
    same_event(expiry_cause,status_event(ref e,a,.Stopping));
    same_event(cancel_cause,status_event(ref e,b,.Stopping));
    rejected_take(engine::take_output(ref mut e,a),11);
    let engine::Event expired_first=finish(ref mut e,a,1);
    same_event(expiry_cause,expired_first);
    deadline_result(ref mut e,a,expired_first,before.remaining);
    let engine::Event cancelled=lifecycle::stop(ref mut e,b);
    same_event(cancel_cause,cancelled);
    frozen(ref mut e,b,cancelled);
    rejected_take(engine::take_output(ref mut e,b),2);
    frozen(ref mut e,c,success);
    {
        let engine::Output result=take(ref mut e,c)?;
        assert(bytes::equal(engine::output_view(ref result),b"C"));
    }
    destroy(ref mut e,a);destroy(ref mut e,b);destroy(ref mut e,c);ledger(ref e,0);
    unsafe{bc_runtime_engine_test_use_os_clock()};
    let usize real=id(engine::prepare_granted_instance(ref mut e,p,ref granted,captured(b"D")?));
    let engine::Event prepared=event(engine::observe(ref mut e,real));
    let usize now=unsafe{bc_runtime_engine_monotonic_ticks()};
    unsafe{bc_runtime_engine_test_wait_for_clock(now,10000000)};
    let engine::Event expired=tick(ref mut e,real,1);
    deadline_result(ref mut e,real,expired,prepared.remaining);
    destroy(ref mut e,real);ledger(ref e,0);release(ref mut e,p);
    close(ref mut e);return .ok(0);
}
fn Result<usize,u8> rejected_poisoned_compile(ref mut engine::Engine e,ref u8[] source){
    switch(engine::compile_input_output(e,selected_input(source)?,65536)){
        case .ok(_):{assert(false);}case .err(err):{assert(err.status==14);}
    };
    return .ok(0);
}
fn Result<usize,u8> cleanup_fault_quarantines_engine(bool through_cancel){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);return 42;}";
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let usize complete=bound(ref mut e,p,b"done",16000000,8)?;
    let usize retiring=bound(ref mut e,p,b"discard",16000000,8)?;
    let usize stopping=bound(ref mut e,p,b"stop",16000000,8)?;
    let usize ready=bound(ref mut e,p,b"ready",16000000,8)?;
    discard prepare(ref mut e,complete,p,8);
    let engine::Event prior=finish(ref mut e,complete,4096);assert(prior.kind==1 && prior.value==42);
    discard prepare(ref mut e,retiring,p,8);lifecycle::warm(ref mut e,retiring);
    discard prepare(ref mut e,stopping,p,8);lifecycle::warm(ref mut e,stopping);
    assert(event(engine::cancel_ready(ref mut e,stopping)).kind==4);
    let engine::Event sibling_cause=status_event(ref e,stopping,.Stopping);
    assert(event(engine::cancel_ready(ref mut e,retiring)).kind==4);
    let engine::Event trigger=status_event(ref e,retiring,.Stopping);
    let usize job=id(if(through_cancel){engine::begin_compile_input_output(ref mut e,selected_input(source)?,65536)}
        else{engine::begin_compile(ref mut e,selected(b"module app;pub fn i32 chosen(){return 77;}")?,65536)});
    let engine::CompileStatus compile_ready=prepare_compile(ref mut e,job)?;
    let engine::CompileStatus compile_lowered=lower_compile(ref mut e,job,compile_ready)?;
    let engine::CompileStatus compile_pending=start_proof(ref mut e,job,compile_lowered)?;
    let usize compile_bytes=retained(ref e).compile_source_bytes;
    assert(compile_bytes>0);
    if(through_cancel){
        unsafe{bc_runtime_engine_test_seed(ref mut e as ptr mut void,2)};
        counts(ref mut e,1,4,4);
        rejected(engine::step_instance(ref mut e,ready,1),8);
    }
    let Heap before_fault=heap();
    let memory::Observation before_bytes=retained(ref e);
    let usize attempts=unsafe{probe_attempts()};
    unsafe{bc_runtime_engine_test_inject_cleanup_fault()};
    var engine::Event done=event(engine::observe(ref mut e,retiring));
    var usize ticks=0;
    while(done.kind==4){
        assert(ticks<128);
        done=event(if(through_cancel){engine::cancel_ready(ref mut e,retiring)}
            else{engine::step_instance(ref mut e,retiring,4096)});
        ticks+=1;
    }
    assert(unsafe{probe_attempts()}==attempts);
    same_event(trigger,done);same_event(trigger,status_event(ref e,retiring,.Terminal));
    same_event(sibling_cause,status_event(ref e,stopping,.Terminal));
    same_event(sibling_cause,event(engine::cancel_ready(ref mut e,stopping)));
    same_event(prior,event(engine::observe(ref mut e,complete)));
    let engine::Event poisoned=status_event(ref e,ready,.Terminal);
    assert(poisoned.kind==2 && poisoned.diagnostic.code.kind==errors::engine_poisoned_kind() &&
        poisoned.remaining==16000000);
    rejected(engine::step_instance(ref mut e,ready,1),14);
    rejected(engine::execute_once(ref mut e,ready),14);
    rejected(engine::prepare_instance(ref mut e,ready),14);
    let engine::CompileStatus failed_compile=compile_status(engine::observe_compile(ref e,job))?;
    assert(compile_state(failed_compile.state)==3 && failed_compile.failure.status==14);
    assert(failed_compile.program==0 && failed_compile.batches==compile_pending.batches);
    let memory::Observation after_bytes=retained(ref e);
    assert(after_bytes.compile_source_bytes==0 && after_bytes.external_bytes<before_bytes.external_bytes);
    let usize instance_refund=before_bytes.external_bytes-after_bytes.external_bytes;
    assert(unsafe{probe_live_bytes()}+instance_refund+compile_bytes==before_fault.bytes);
    assert(after_bytes.tracked_bytes+instance_refund+compile_bytes==before_bytes.tracked_bytes);
    let engine::CompileStatus stepped=compile_status(engine::step_compile(ref mut e,job))?;
    assert(compile_state(stepped.state)==3 && stepped.failure.status==14 && stepped.batches==failed_compile.batches);
    let engine::CompileStatus repeated=compile_status(engine::cancel_compile(ref mut e,job))?;
    assert(compile_state(repeated.state)==3 && repeated.failure.status==14 && repeated.batches==failed_compile.batches);
    assert(engine::detach_compile(ref mut e,job).is_ok && !engine::observe_compile(ref e,job).is_ok);
    switch(engine::create_instance(ref mut e,p,16000000)){
        case .ok(_):{assert(false);}case .err(err):{assert(err.status==14);}
    };
    discard rejected_poisoned_compile(ref mut e,source)?;
    rejected_take(engine::take_output(ref mut e,retiring),2);
    rejected_take(engine::take_output(ref mut e,stopping),2);
    rejected_take(engine::take_output(ref mut e,ready),2);
    let engine::Output saved=take(ref mut e,complete)?;
    assert(bytes::equal(engine::output_view(ref saved),b"done"));
    same_event(prior,event(engine::observe(ref mut e,complete)));
    release(ref mut e,p);
    destroy(ref mut e,retiring);destroy(ref mut e,stopping);
    destroy(ref mut e,ready);destroy(ref mut e,complete);
    ledger(ref e,0);counts(ref mut e,0,0,0);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> output_fault_quarantines_engine(bool through_cancel){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);return 42;}";
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let usize complete=bound(ref mut e,p,b"done",16000000,8)?;
    let usize running=bound(ref mut e,p,b"private",16000000,8)?;
    let usize sibling=bound(ref mut e,p,b"stop",16000000,8)?;
    discard prepare(ref mut e,complete,p,8);
    let engine::Event prior=finish(ref mut e,complete,4096);
    assert(prior.kind==1 && prior.value==42);
    discard prepare(ref mut e,running,p,8);lifecycle::warm(ref mut e,running);
    discard prepare(ref mut e,sibling,p,8);lifecycle::warm(ref mut e,sibling);
    assert(event(engine::cancel_ready(ref mut e,sibling)).kind==4);
    let engine::Event sibling_cause=status_event(ref e,sibling,.Stopping);

    if(through_cancel){assert(event(engine::cancel_ready(ref mut e,running)).kind==4);}
    let engine::Event before=status_event(ref e,running,if(through_cancel){.Stopping}else{.Running});
    let usize attempts=unsafe{probe_attempts()};
    unsafe{bc_runtime_engine_test_inject_output_fault(if(through_cancel){2}else{1})};
    if(through_cancel){rejected(engine::cancel_ready(ref mut e,running),14);}
    else{
        var bool contained=false;var usize ticks=0;
        while(!contained){
            assert(ticks<128);ticks+=1;
            switch(engine::step_instance(ref mut e,running,4096)){
                case .ok(v):{assert(v.kind==4);}
                case .err(e):{assert(e.status==14);contained=true;}
            };
        }
    }
    assert(unsafe{probe_attempts()}==attempts);
    let engine::Event terminal=status_event(ref e,running,.Terminal);
    if(through_cancel){same_event(before,terminal);}
    else{assert(terminal.kind==2 && terminal.diagnostic.code.kind==errors::engine_poisoned_kind());}
    same_event(terminal,event(engine::cancel_ready(ref mut e,running)));
    same_event(sibling_cause,status_event(ref e,sibling,.Terminal));
    same_event(prior,event(engine::observe(ref mut e,complete)));
    rejected(engine::step_instance(ref mut e,sibling,1),14);
    rejected_take(engine::take_output(ref mut e,running),2);
    let engine::Output saved=take(ref mut e,complete)?;
    assert(bytes::equal(engine::output_view(ref saved),b"done"));
    release(ref mut e,p);
    destroy(ref mut e,running);destroy(ref mut e,sibling);destroy(ref mut e,complete);
    ledger(ref e,0);counts(ref mut e,0,0,0);close(ref mut e);return .ok(0);
}
fn Result<usize,u8> pending_ledger_fault(bool through_cancel){
    let ref u8[] source=b"module app;pub fn i32 chosen(ref u8[] data){output::emit(ref data);return 42;}";
    var engine::Engine e=created()?;let usize p=compiled(ref mut e,source,true)?;
    let usize complete=bound(ref mut e,p,b"done",16000000,8)?;
    let usize target=bound(ref mut e,p,b"private",16000000,8)?;
    discard prepare(ref mut e,complete,p,8);
    let engine::Event prior=finish(ref mut e,complete,4096);
    assert(prior.kind==1 && prior.value==42);
    discard prepare(ref mut e,target,p,8);lifecycle::warm(ref mut e,target);
    assert(event(engine::cancel_ready(ref mut e,target)).kind==4);
    let engine::Event cause=status_event(ref e,target,.Stopping);
    assert(cause.kind==3);
    let Heap before=heap();
    let usize attempts=unsafe{probe_attempts()};
    let usize charge=retained(ref e).external_bytes;
    unsafe{bc_runtime_engine_test_toggle_execution_ledger(ref mut e as ptr mut void)};
    let Result<engine::Event,engine::Error> outcome=if(through_cancel){engine::cancel_ready(ref mut e,target)}
        else{engine::step_instance(ref mut e,target,4096)};
    unsafe{bc_runtime_engine_test_toggle_execution_ledger(ref mut e as ptr mut void)};
    rejected(outcome,14);
    same_heap(ref before);assert(unsafe{probe_attempts()}==attempts);ledger(ref e,charge);
    same_event(cause,status_event(ref e,target,.Terminal));
    same_event(cause,event(engine::cancel_ready(ref mut e,target)));
    same_event(prior,event(engine::observe(ref mut e,complete)));
    rejected_take(engine::take_output(ref mut e,target),2);
    {
        let engine::Output saved=take(ref mut e,complete)?;
        assert(bytes::equal(engine::output_view(ref saved),b"done"));
    }
    release(ref mut e,p);
    destroy(ref mut e,target);destroy(ref mut e,complete);
    ledger(ref e,0);counts(ref mut e,0,0,0);close(ref mut e);return .ok(0);
}
fn void initializer_probes(ref Heap before){
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let n=if /* keep the conditional initializer probe pending for several steps across this comment */ (true){77}else{0};return n;}",21).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}pub fn i32 chosen(){let price=Price /* keep the nominal record initializer probe pending for several steps across this comment */ {.amount=77};return price.amount;}",22).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let a=( /* keep grouped array classification pending across several Engine steps */ [77,0]);return a[0];}",24).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let a=[ /* keep array projection classification pending across several Engine steps */ 77,0];return a[0];}",25).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let a=[ /* keep repeat separator classification pending across several Engine steps */ 77;2];return a[1];}",26).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] prices(i32 n){return [n,0];}pub fn i32 chosen(){let a=prices( /* keep named array call classification pending across several Engine steps */ 77);let copy=a;return copy[0];}",28).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let p=(b\"M\")[ /* keep the reference range classification pending across several Engine steps */ ..];return p[0] as i32;}",29).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn ref u8[] tail(ref u8[] p){return p[1..];}pub fn i32 chosen(){let p=tail( /* keep the reference call classification pending across several Engine steps */ ref b\"!M\");return p[0] as i32;}",29).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let r=[37+1;2];var a=[(1+2),r[1],35];a[0]+=1;return a[0]+a[1]+a[2];}",30).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let a=(([19,20,38]));return a[0]+a[1]+a[2];}",30).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){var a=[39,37];var copy=a;copy[0]+=1;a[1]=0;return copy[0]+copy[1];}",31).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){var a=[38,39];let copy=((a));a[0]=0;return copy[0]+copy[1];}",31).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] make(i32 a,i32 b){return [a,b];}pub fn i32 chosen(){var a=make( /* stay inside the lowering token scan for several Engine steps while fetching the first argument */ (17+20),39);a[0]+=1;return a[0]+a[1];}",32).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] make(i32[2] a,i32 b){return [a[0],b];}pub fn i32 chosen(){var a=[38,0];let result=((make( /* stay inside the lowering token scan for several Engine steps while fetching the array argument */ a,39)));a[0]=0;return result[0]+result[1];}",32).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}pub fn i32 chosen(){var original=Price{.amount=76};var copy=original;copy.amount+=1;original.amount=0;return copy.amount;}",33).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}pub fn i32 chosen(){var original=Price{.amount=77};let copy=((original));original.amount=0;return copy.amount;}",33).is_ok);same_heap(before);
}

fn void record_call_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;i32 fee;}fn Price make(i32 n,i32 fee){return Price{.amount=n,.fee};}pub fn i32 chosen(){var price=make( /* keep the scalar argument token scan pending for more than one Engine step */ (17+20),39);price.amount+=1;return price.amount+price.fee;}",32).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}fn Price make(Price p,i32 fee){return Price{.amount=p.amount+fee};}pub fn i32 chosen(){var p=Price{.amount=38};let price=((make( /* keep the record argument token scan pending for more than one Engine step */ p,39)));p.amount=0;return price.amount;}",32).is_ok);same_heap(before);
}

fn void record_projection_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}pub fn i32 chosen(){var Cart cart=Cart{.count=0,.item=Price{.amount=37,.fee=39}};var price=cart.item;price.amount+=1;cart.item.fee=0;return price.amount+price.fee as i32;}",35).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}struct Order{Price previous;Cart cart;}pub fn i32 chosen(){var Order order=Order{.previous=Price{.amount=0,.fee=0},.cart=Cart{.count=0,.item=Price{.amount=38,.fee=39}}};let price=((order.cart).item);order.cart.item.amount=0;return price.amount+price.fee as i32;}",35).is_ok);same_heap(before);
}

fn void record_call_projection_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}pub fn i32 chosen(){var p=make( /* keep the argument scan pending while the returned record projection is pinned */ (20+17)).item;p.amount+=1;return p.amount+p.fee as i32;}fn Cart make(i32 n){return Cart{.count=0,.item=Price{.amount=n,.fee=39}};}",36).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}pub fn i32 chosen(){let p=((make(38)).item);return p.amount+p.fee as i32;}fn Cart make(i32 n){return Cart{.count=0,.item=Price{.amount=n,.fee=39}};}",35).is_ok);same_heap(before);
}

fn void named_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn i32[2] use(i32[2] a,i32 fee){return [a[0],fee];}pub fn i32 chosen(){var i32[2] a=[38,0];let Option<i32> o=.none;let result=use(((a)),switch(o){case .some(v):{v}case .none:{a[0]=0;39}});return result[0]+result[1];}",37).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] use(i32[2] a,i32 fee){return [a[0],fee];}pub fn i32 chosen(){var i32[2] a=[38,0];let Option<i32> o=.none;let result=use(((a)),( /* keep the opening token scan suspended while the outer call owns its array capture */ (switch(o){case .some(v):{v}case .none:{a[0]=0;39}})));return result[0]+result[1];}",37).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}struct Cart{Price item;}pub fn i32 chosen(){var Price p=Price{.amount=38};let Option<i32> o=.none;let result=use(p,switch(o){case .some(v):{v}case .none:{p.amount=0;39}}).item;return result.amount;}fn Cart use(Price p,i32 fee){return Cart{.item=Price{.amount=p.amount+fee}};}",37).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] use(i32[2] a,i32 fee){return [a[0],fee];}pub fn i32 chosen(){var i32[2] a=[38,0];let result=use(((a)),((if(true){[0,39]}else{[0,0]}))[ /* between the index opener and first operand */ 1+0]);if(((if(true){[0,0]}else{[0,0]})).len!=2){return 0;}return result[0]+result[1];}",37).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}struct Offer{Price price;}fn i32[2] use(i32[2] a,i32 fee){return [a[0],fee];}pub fn i32 chosen(){let i32[2] a=[38,0];let result=use(((a)),((if(true){Offer{.price=Price{.amount=39}}}else{Offer{.price=Price{.amount=0}}})).price /* across the record selector */ .amount);return result[0]+result[1];}",87).is_ok);same_heap(before);
    assert(pending_body_statement(2,b"module app;fn i32 same(i32 n){return n;}pub fn i32 chosen(){let Option<i32> o=.some(77);return if(true){same((switch(o){case .some(v):{same((if(true){v}else{0}))}case .none:{0}}))}else{0};}",88).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn void store(ref mut i32[] a,i32 n){a[0]=n;}pub fn i32 chosen(){var a=[0,0];store(ref mut a,if(true){77}else{0});_=(if(true){a[0]}else{0});return a[0];}",89).is_ok);same_heap(before);
    assert(pending_body_statement(2,b"module app;fn void store(ref mut i32[] a,i32 n){a[0]=n;}pub fn i32 chosen(){var a=[0,0];return if(true){{store(ref mut a,if(true){77}else{0});_=(if(true){a[0]}else{0});if(a[0]==2){return 0;}}a[0]}else{0};}",89).is_ok);same_heap(before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){var n=76;return if(true){{for(var i=0;i<1;i+=(1+(0+0)+0+0+0)){n+=1;}}n}else{0};}",90).is_ok);same_heap(before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){var n=76;return if(true){{for(var i=0;i<1;(i)+=(1+(0+0)+0+0+0)){((n))+=1;}}n}else{0};}",90).is_ok);same_heap(before);
    assert(pending_body_statement(2,b"module app;fn i32 score(ref mut i32[] values){return if(true){{values[0+0]+=37+1;}(values[0+0])+=38+1;values[0]}else{0};}pub fn i32 chosen(){var arr=[0,0];return score(ref mut arr);}",91).is_ok);same_heap(before);
}

fn void array_literal_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn i32 first(i32[2] a){return a[0];}fn i32[2] use(i32[2] a,i32 fee){return [a[0]+a[1],fee];}pub fn i32 chosen(){let result=use([first([19,0]),20],38);return result[0]+result[1];}",38).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] use(i32[2] a,i32 fee){return [a[1],fee];}pub fn i32 chosen(){let result=use((([17+21;2])),39);return result[0]+result[1];}",39).is_ok);same_heap(before);
}

fn void record_constructor_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;i32 fee;}fn i32 first(Price p){return p.amount;}fn i32[2] use(Price p){return [p.amount,p.fee];}pub fn i32 chosen(){let fee=39;let result=use(((Price{.amount=first(Price{.amount=38,.fee=0}),.fee})));return result[0]+result[1];}",40).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Fee{i32 value;}struct Price{i32 amount;Fee fee;}fn i32[2] use(Price p){return [p.amount,p.fee.value];}pub fn i32 chosen(){let result=use(Price{.amount=38,.fee=Fee{.value=39}});return result[0]+result[1];}",41).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let seed=Cart{.count=99,.item=Price{.amount=18,.fee=20}};let result=use(Cart{.count=39,.item=seed.item});return result[0]+result[1];}",51).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let item=Price{.amount=18,.fee=20};let result=use(Cart{.count=39,.item});return result[0]+result[1];}",51).is_ok);same_heap(before);
    let ref u8[] nested=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn Price price(i32 n){return Price{.amount=n,.fee=20};}fn Cart make(Cart c){return c;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let result=use(Cart{.count=39,.item=make(Cart{.count=0,.item=price(9+9)}).item});return result[0]+result[1];}";
    assert(pending_body_statement(1,nested,52).is_ok);same_heap(before);
    assert(pending_body_statement(1,nested,53).is_ok);same_heap(before);
    let ref u8[] grouped=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn Price price(i32 n){return Price{.amount=n,.fee=20};}fn Cart make(Cart c){return c;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let result=use(Cart{.count=39,.item=((make(Cart{.count=0,.item=((price(9+9)))})).item)});return result[0]+result[1];}";
    assert(pending_body_statement(1,grouped,52).is_ok);same_heap(before);
    assert(pending_body_statement(1,grouped,53).is_ok);same_heap(before);
    let ref u8[] literal=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let amount=18;let result=use(Cart{.count=39,.item=((Cart{.count=99,.item=(Price{.amount,.fee=20})}).item)});return result[0]+result[1];}";
    assert(pending_body_statement(1,literal,54).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 count;Price item;}fn i32[2] use(Cart c){return [c.count+c.item.amount,c.item.fee as i32];}pub fn i32 chosen(){let seed=Cart{.count=99,.item=Price{.amount=18,.fee=20}};let result=use(Cart{.count=39,.item=((seed).item)});return result[0]+result[1];}",51).is_ok);same_heap(before);
}

fn void named_slice_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn usize bound(ref i32[] a){return a.len-2;}fn i32[2] use(ref i32[] a){return [a[0],39];}pub fn i32 chosen(){let values=[0,38,0];let offsets=[0;3];let result=use(ref values[bound(ref offsets[..])..(2+1)]);return result[0]+result[1];}",43).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] use(ref mut i32[] a){a[0]+=1;return [a[0],39];}pub fn i32 chosen(){var values=[0,37,0];let ref mut i32[] parent=ref mut values;let result=use(ref mut parent[(0+1)..2]);if(parent[1]!=38){return 0;}return result[0]+result[1];}",42).is_ok);same_heap(before);
}

fn void temporary_slice_argument_steps(ref Heap before){
    let ref u8[] list=b"module app;fn usize bound(ref i32[] a){return a.len-2;}fn i32[2] use(ref i32[] a){return [a[0],39];}pub fn i32 chosen(){let result=use(ref [0,38,0][bound(ref [0;3])..]);return result[0]+result[1];}";
    assert(pending_body_statement(1,list,38).is_ok);same_heap(before);
    assert(pending_body_statement(1,list,43).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32 bump(ref mut i32[] count){count[0]+=1;return 37;}fn i32[2] use(ref mut i32[] a,i32 n){a[0]+=n;return [a[0],39];}pub fn i32 chosen(){var count=[0;1];let result=use(ref mut [bump(ref mut count);2],count[0]);return result[0]+result[1];}",39).is_ok);same_heap(before);
}

fn void returned_array_slice_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn i32[3] make(ref i32[] a){return [0,a[0],0];}fn i32[2] use(ref i32[] a){return [a[0],39];}pub fn i32 chosen(){let result=use(ref make(ref [38,0])[1..2]);return result[0]+result[1];}",44).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn i32[2] make(i32 n){return [n,0];}fn i32[2] use(ref mut i32[] a){a[0]+=1;return [a[0],39];}pub fn i32 chosen(){let result=use(ref mut make(37));return result[0]+result[1];}",44).is_ok);same_heap(before);
}

fn void returned_view_slice_argument_steps(ref Heap before){
    let ref u8[] shared=b"module app;fn ref i32[] same(ref i32[] a){return ref a;}fn i32[2] use(ref i32[] a){return [a[0],39];}pub fn i32 chosen(){let result=use(ref same(ref same(ref [0,38,0]))[1..2]);return result[0]+result[1];}";
    assert(pending_body_statement(1,shared,45).is_ok);same_heap(before);
    assert(pending_body_statement(1,shared,46).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn ref mut i32[] same(ref mut i32[] a){return ref mut a;}fn i32[2] use(ref mut i32[] a){a[0]+=1;return [a[0],39];}pub fn i32 chosen(){var values=[37,0];let result=use(ref mut same(ref mut values));if(values[0]!=38){return 0;}return result[0]+result[1];}",46).is_ok);same_heap(before);
}

fn void returned_byte_view_argument_steps(ref Heap before){
    let ref u8[] shared=b"module app;fn ref u8[] same(ref u8[] a){return a;}fn i32[2] use(ref u8[] a){return [a[0] as i32,0];}pub fn i32 chosen(){let result=use(ref same(ref same(ref b\"!M\")));return result[0]+44;}";
    assert(pending_body_statement(1,shared,47).is_ok);same_heap(before);
    let ref u8[] ranged=b"module app;fn ref u8[] same(ref u8[] a){return a;}fn i32[2] use(ref u8[] a){return [a[0] as i32,0];}fn usize offset(){return 1;}pub fn i32 chosen(){let result=use(ref same(ref [0,77,0])[offset()..][..1]);return result[0];}";
    assert(pending_body_statement(1,ranged,48).is_ok);same_heap(before);
}

fn void returned_aggregate_argument_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn i32[2] make(ref i32[] a){return [a[0],a[1]];}fn i32[2] use(i32[2] a,i32 n){return [a[0]+a[1],n];}pub fn i32 chosen(){let result=use(((make(ref [17,21]))),39);return result[0]+result[1];}",49).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Price{i32 amount;}fn Price make(i32 n){return Price{.amount=n};}fn i32[2] use(Price p,i32 fee){return [p.amount,fee];}pub fn i32 chosen(){let result=use(((make(38))),39);return result[0]+result[1];}",49).is_ok);same_heap(before);
}

fn void returned_subrecord_argument_steps(ref Heap before){
    let ref u8[] inside=b"module app;struct Price{i32 amount;u8 tax;}struct Cart{i32 count;Price item;}fn Cart make(i32 n){return Cart{.count=99,.item=Price{.amount=n,.tax=39}};}fn i32[2] use(Price p){return [p.amount,p.tax as i32];}pub fn i32 chosen(){let result=use(((make(38).item)));return result[0]+result[1];}";
    assert(pending_body_statement(1,inside,50).is_ok);same_heap(before);
    let ref u8[] outside=b"module app;struct Price{i32 amount;}struct Cart{Price item;}struct Order{i32 count;Cart cart;}fn Order make(i32 n){return Order{.count=0,.cart=Cart{.item=Price{.amount=n}}};}fn i32[2] use(Price p,i32 n){return [p.amount,n];}pub fn i32 chosen(){let result=use((((make(38)).cart).item),39);return result[0]+result[1];}";
    assert(pending_body_statement(1,outside,50).is_ok);same_heap(before);
}

fn void record_declaration_steps(ref Heap before){
    assert(pending_body_statement(1,b"module app;fn i32 base(i32 a){return a+1;}struct Price{i32 subtotal;i32 fee;}pub fn i32 chosen(){let fee=39;var price=Price{.subtotal=base(35),.fee};price.subtotal+=2;return price.subtotal+price.fee;}",34).is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;struct Fee{i32 value;}struct Price{i32 subtotal;Fee fee;}pub fn i32 chosen(){let price=((Price{.subtotal=39,.fee=Fee{.value=38},}));return price.subtotal+price.fee.value;}",34).is_ok);same_heap(before);
}

fn void indexed_assignment_steps(ref Heap before){
    assert(pending_body_operand(1,b"module app;fn usize pick(ref mut i32[] count){count[0]+=1;return 0;}pub fn i32 chosen(){var count=[0;1];var a=[38,0];a[pick(ref mut count)]+=(30+7)+(2*1);if(count[0]!=1){return 0;}return a[0];}").is_ok);same_heap(before);
    assert(pending_body_statement(1,b"module app;fn usize pick(ref mut i32[] count){count[0]+=1;return 0;}pub fn i32 chosen(){var count=[0;1];var a=[38,0];let ref mut i32[] view=ref mut a;((view[pick(ref mut count)]))+=(30+7)+(2*1);if(count[0]!=1){return 0;}return view[0];}",55).is_ok);same_heap(before);
}

fn void record_field_assignment_steps(ref Heap before){
    let ref u8[] source=b"module app;struct Price{i32 amount;}struct Cart{i32 shipping;Price price;}fn i32 fee(i32 n){return n+1;}pub fn i32 chosen(){var cart=Cart{.shipping=17,.price=Price{.amount=38}};cart.price.amount+=fee(38);if(cart.shipping!=17){return 0;}return cart.price.amount;}";
    let ref u8[] grouped=b"module app;struct Price{i32 amount;}struct Cart{i32 shipping;Price price;}fn i32 fee(i32 n){return n+1;}pub fn i32 chosen(){var cart=Cart{.shipping=17,.price=Price{.amount=38}};((cart).price.amount)+=fee(38);if(cart.shipping!=17){return 0;}return cart.price.amount;}";
    assert(pending_body_statement(1,source,55).is_ok);same_heap(before);
    assert(pending_body_statement(1,grouped,55).is_ok);same_heap(before);
}

fn void record_replacement_steps(ref Heap before){
    let ref u8[] root=b"module app;struct Price{i32 amount;i32 fee;}pub fn i32 chosen(){var price=Price{.amount=0,.fee=0};let seed=Price{.amount=38,.fee=39};price=((seed));return price.amount+price.fee;}";
    let ref u8[] child=b"module app;struct Price{i32 amount;}struct Cart{i32 fee;Price price;}pub fn i32 chosen(){var cart=Cart{.fee=39,.price=Price{.amount=0}};let seed=Cart{.fee=0,.price=Price{.amount=38}};((cart).price)=((seed).price);return cart.price.amount+cart.fee;}";
    assert(pending_body_statement(1,root,56).is_ok);same_heap(before);
    assert(pending_body_statement(1,child,56).is_ok);same_heap(before);
    assert(pending_body_statement(1,child,108).is_ok);same_heap(before);
}

fn void record_replacement_call_steps(ref Heap before){
    let ref u8[] root=b"module app;struct Price{i32 amount;}fn Price make(i32 n){return Price{.amount=n};}pub fn i32 chosen(){var price=Price{.amount=39};((price))=make( /* suspend while reading the argument before using the captured destination */ price.amount+38);return price.amount;}";
    let ref u8[] child=b"module app;struct Price{i32 amount;}struct Cart{i32 fee;Price price;}fn Cart make(i32 n){return Cart{.fee=0,.price=Price{.amount=n}};}pub fn i32 chosen(){var cart=Cart{.fee=39,.price=Price{.amount=0}};cart.price=((make( /* suspend inside the call whose result supplies the projected subrecord */ (cart.fee-1))).price);return cart.fee+cart.price.amount;}";
    assert(pending_body_statement(1,root,57).is_ok);same_heap(before);
    assert(pending_body_statement(1,child,57).is_ok);same_heap(before);
}

fn void record_replacement_literal_steps(ref Heap before){
    let ref u8[] root=b"module app;struct Price{i32 amount;i32 fee;}pub fn i32 chosen(){var price=Price{.amount=38,.fee=2};price=Price{.amount=price.amount+1,.fee=price.amount};return price.amount+price.fee;}";
    let ref u8[] child=b"module app;struct Price{i32 amount;i32 tax;}struct Cart{i32 fee;Price price;}pub fn i32 chosen(){var cart=Cart{.fee=7,.price=Price{.amount=30,.tax=10}};((cart).price)=((Cart{.fee=99,.price=Price{.amount=cart.price.amount+20,.tax=20}}).price);return cart.fee+cart.price.amount+cart.price.tax;}";
    assert(pending_body_statement(1,root,58).is_ok);same_heap(before);
    assert(pending_body_statement(1,child,59).is_ok);same_heap(before);
}

fn void record_replacement_conditional_steps(ref Heap before){
    let ref u8[] root=b"module app;struct Price{i32 amount;i32 fee;}pub fn i32 chosen(){var price=Price{.amount=38,.fee=2};price=if(price.fee==2){Price{.amount=price.amount+1,.fee=price.amount}}else{price};return price.amount+price.fee;}";
    let ref u8[] child=b"module app;struct Price{i32 amount;}struct Cart{i32 fee;Price price;}pub fn i32 chosen(){var cart=Cart{.fee=39,.price=Price{.amount=1}};let Option<i32> n=.some(38);cart.price=((switch(n){case .some(v):{Cart{.fee=0,.price=Price{.amount=v}}}case .none:{cart}}).price);return cart.fee+cart.price.amount;}";
    var usize mode=0;
    while(mode<3){
        assert(conditional_argument_steps(root,mode,0).is_ok);same_heap(before);
        assert(conditional_argument_steps(child,mode,0).is_ok);same_heap(before);
        mode+=1;
    }
}

fn void conditional_arm_record_replacement_steps(ref Heap before){
    let ref u8[] captured=b"module app;struct Price{i32 amount;}struct Cart{i32 fee;Price price;}fn Cart make(i32 n){return Cart{.fee=0,.price=Price{.amount=n}};}pub fn i32 chosen(){var cart=Cart{.fee=39,.price=Price{.amount=0}};let n=if(true){cart.price=((make(cart.fee-1)).price);cart.price.amount}else{0};return cart.fee+n;}";
    let ref u8[] literal=b"module app;struct Price{i32 amount;i32 tax;}struct Cart{i32 fee;Price price;}pub fn i32 chosen(){var cart=Cart{.fee=7,.price=Price{.amount=30,.tax=10}};let n=if(true){((cart).price)=((Cart{.fee=99,.price=Price{.amount=cart.price.amount+20,.tax=20}}).price);cart.price.amount+cart.price.tax}else{0};return cart.fee+n;}";
    let ref u8[] nested=b"module app;struct Price{i32 amount;}struct Cart{i32 fee;Price price;}pub fn i32 chosen(){var cart=Cart{.fee=39,.price=Price{.amount=0}};let n=if(true){cart.price=((if(true){Cart{.fee=0,.price=Price{.amount=38}}}else{cart}).price);cart.price.amount}else{0};return cart.fee+n;}";
    var usize mode=0;
    while(mode<3){
        assert(conditional_argument_steps(captured,mode,35).is_ok);same_heap(before);
        assert(conditional_argument_steps(literal,mode,36).is_ok);same_heap(before);
        assert(conditional_argument_steps(nested,mode,37).is_ok);same_heap(before);
        mode+=1;
    }
}

fn Result<usize,u8> rejected_record_replacement(ref u8[] source,u8 kind,ref u8[] token){
    var engine::Engine e=created()?;
    let Heap idle=heap();
    let usize job=id(engine::begin_compile(ref mut e,selected(source)?,65536));
    let engine::CompileStatus ready=prepare_compile_bounded(ref mut e,job,1024)?;
    var engine::CompileStatus progress=begin_lowering(ref mut e,job,ready)?;
    var usize steps=0;
    while(compile_state(progress.state)==6){
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        steps+=1;
        assert(progress.program==0 && progress.batches>=prior && progress.batches<=prior+1 && steps<8192);
    }
    let engine::Error failure=progress.failure;
    let usize at=failure.diagnostic.at.start;
    assert(compile_state(progress.state)==3 && failure.status==4 && failure.diagnostic.code.kind==kind);
    assert(at<=source.len && token.len<=source.len-at && lexer::equal(source[at..at+token.len],token));
    assert(engine::detach_compile(ref mut e,job).is_ok);
    counts(ref mut e,0,0,0);same_heap(ref idle);close(ref mut e);
    return .ok(0);
}

fn void rejected_conditional_record_replacement_steps(ref Heap before){
    let ref u8[] bad_argument=b"module app;struct Price{i32 amount;}struct Cart{Price price;}fn Cart make(i32 n){return Cart{.price=Price{.amount=n}};}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};let n=if(true){cart.price=((make(missing)).absent);77}else{0};return n;}";
    let ref u8[] bad_field=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};let n=if(true){cart.price=((Cart{.price=Price{.amount=missing}}).absent);77}else{0};return n;}";
    let ref u8[] bad_group=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};let n=if(true){cart.price=(Price{.amount=38}+77);77}else{0};return n;}";
    let ref u8[] bad_type=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};let n=if(true){cart.price=(if(true){38}else{39});77}else{0};return n;}";
    assert(rejected_record_replacement(bad_argument,3,b"missing").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_field,3,b"missing").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_group,2,b"+77").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_type,3,b"cart.price").is_ok);same_heap(before);
}

fn void rejected_root_record_replacement_steps(ref Heap before){
    let ref u8[] bad_argument=b"module app;struct Price{i32 amount;}struct Cart{Price price;}fn Cart make(i32 n){return Cart{.price=Price{.amount=n}};}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};cart.price=((make(missing)).absent);return 77;}";
    let ref u8[] bad_field=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};cart.price=((Cart{.price=Price{.amount=missing}}).absent);return 77;}";
    let ref u8[] bad_group=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};cart.price=(Price{.amount=38}+77);return 77;}";
    let ref u8[] bad_type=b"module app;struct Price{i32 amount;}struct Cart{Price price;}pub fn i32 chosen(){var cart=Cart{.price=Price{.amount=0}};cart.price=Cart{.price=Price{.amount=38}}+77;return 77;}";
    let ref u8[] bad_suffix=b"module app;struct Price{i32 amount;}pub fn i32 chosen(){var price=Price{.amount=0};price=Price{.amount=38}+77;return 77;}";
    assert(rejected_record_replacement(bad_argument,3,b"missing").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_field,3,b"missing").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_group,2,b"+77").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_type,3,b"cart.price").is_ok);same_heap(before);
    assert(rejected_record_replacement(bad_suffix,2,b"+77").is_ok);same_heap(before);
}

fn void conditional_initializer_steps(ref Heap before){
    let ref u8[] scalar=b"module app;fn i32 fee(i32 n){return n+1;}pub fn i32 chosen(){var n=((if(true){fee(37)}else{0}));n+=39;return n;}";
    let ref u8[] record=b"module app;struct Price{i32 amount;i32 fee;}pub fn i32 chosen(){let Option<i32> n=.some(37);var price=(switch(n){case .some(v):{Price{.amount=v,.fee=39}}case .none:{Price{.amount=0,.fee=0}}});price.amount+=1;return price.amount+price.fee;}";
    var usize mode=0;
    while(mode<3){
        assert(conditional_argument_steps(scalar,mode,0).is_ok);same_heap(before);
        assert(conditional_argument_steps(record,mode,0).is_ok);same_heap(before);
        mode+=1;
    }
}

fn void inferred_slice_initializer_steps(ref Heap before){
    let ref u8[] root=b"module app;fn usize edge(usize n){return n+1;}pub fn i32 chosen(){let a=[0,38,39,0];let p=ref a[edge(0)..edge(2)];let q=p;return q[0]+q[1];}";
    let ref u8[] reborrow=b"module app;fn usize edge(usize n){return n+1;}pub fn i32 chosen(){var a=[38,0,0];{let p=ref mut a;{let q=ref mut p[..edge(1)];q[1]=39;}}return a[0]+a[1];}";
    assert(pending_body_statement(1,root,60).is_ok);same_heap(before);
    assert(pending_body_statement(1,reborrow,61).is_ok);same_heap(before);
}

fn void inferred_returned_slice_initializer_steps(ref Heap before){
    let ref u8[] ranged=b"module app;fn ref i32[] same(ref i32[] a){return ref a;}fn usize edge(usize n){return n+1;}pub fn i32 chosen(){let p=same(ref [0,38,39,0])[edge(0)..edge(2)];return p[0]+p[1];}";
    let ref u8[] direct=b"module app;fn ref mut i32[] same(ref mut i32[] a){return ref mut a;}pub fn i32 chosen(){var a=[37,39];{let p=same(ref mut a);p[0]+=1;}return a[0]+a[1];}";
    assert(pending_body_statement(1,ranged,62).is_ok);same_heap(before);
    assert(pending_body_statement(1,ranged,63).is_ok);same_heap(before);
    assert(pending_body_statement(1,direct,63).is_ok);same_heap(before);
}

fn void inferred_static_initializer_steps(ref Heap before){
    let ref u8[] literal=b"module app;pub fn i32 chosen(){let bytes=(((ref b\"M\")));let alias=(bytes);return alias[0] as i32;}";
    let ref u8[] text=b"module app;pub fn i32 chosen(){let message=\"M\";let alias=(((message)));let bytes=text::bytes(alias);return bytes[0] as i32;}";
    let ref u8[] called=b"module app;fn ref u8[] same(ref u8[] a){return ref a;}pub fn i32 chosen(){let alias=((ref same(ref [77,0])));return alias[0] as i32;}";
    assert(pending_body_statement(1,literal,64).is_ok);same_heap(before);
    assert(pending_body_statement(1,text,64).is_ok);same_heap(before);
    assert(pending_body_statement(1,called,65).is_ok);same_heap(before);
    assert(pending_body_statement(1,called,66).is_ok);same_heap(before);
}

fn void inferred_static_initializer_range_steps(ref Heap before){
    let ref u8[] ordered=b"module app;fn usize lo(ref mut i32[] n){n[0]+=1;return 1;}fn usize hi(ref mut i32[] n){n[0]=n[0]*10+2;return 2;}pub fn i32 chosen(){var n=[0;1];let bytes=b\"AMZ\";let part=(bytes[lo(ref mut n)..hi(ref mut n)])[..1];if(n[0]!=12){return 0;}return part[0] as i32;}";
    let ref u8[] owned=b"module app;fn ref u8[] same(ref u8[] a){return ref a;}fn usize end(){return 2;}pub fn i32 chosen(){let part=same(ref [65,77,90])[1..end()];return part[0] as i32;}";
    assert(pending_body_statement(1,ordered,67).is_ok);same_heap(before);
    assert(pending_body_statement(1,owned,68).is_ok);same_heap(before);
    assert(pending_body_statement(1,owned,69).is_ok);same_heap(before);
}

fn void inferred_text_conversion_steps(ref Heap before){
    let ref u8[] owned=b"module app;pub fn i32 chosen(){let bytes=(text::bytes((\"AMZ\")))[1..2];return bytes[0] as i32;}";
    let ref u8[] alias=b"module app;pub fn i32 chosen(){let text=\"M\";let bytes=text::bytes((ref text));let again=text::bytes(text);return (bytes[0] as i32)+(again[0] as i32)-77;}";
    assert(pending_body_statement(1,owned,70).is_ok);same_heap(before);
    assert(pending_body_statement(1,alias,70).is_ok);same_heap(before);
}

fn void byte_view_return_steps(ref Heap before){
    let ref u8[] borrowed=b"module app;fn usize edge(){return 1;}fn ref u8[] tail(ref u8[] data){let other=b\"discarded\";return data[edge()..];}pub fn i32 chosen(){let out=tail(ref b\"!M\");return out[0] as i32;}";
    let ref u8[] forwarded=b"module app;fn ref u8[] same(ref u8[] data){return data;}fn ref u8[] next(ref u8[] data){let other=b\"discarded\";return same(ref data);}pub fn i32 chosen(){let out=next(ref b\"M\");return out[0] as i32;}";
    assert(pending_body_statement(2,borrowed,72).is_ok);same_heap(before);
    assert(pending_body_statement(2,borrowed,71).is_ok);same_heap(before);
    assert(pending_body_statement(2,forwarded,71).is_ok);same_heap(before);
}

fn void aggregate_return_steps(ref Heap before){
    let ref u8[] array=b"module app;fn i32[2] pick(i32[2] a){let scratch=[0,0];return a;}pub fn i32 chosen(){let a=pick([77,0]);return a[0];}";
    let ref u8[] record=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 pad;Price item;}fn Price pick(Cart cart){let scratch=[0,0];return ((cart).item);}pub fn i32 chosen(){let price=pick(Cart{.pad=1,.item=Price{.amount=38,.fee=39}});return price.amount+price.fee as i32;}";
    assert(pending_body_statement(2,array,73).is_ok);same_heap(before);
    assert(pending_body_statement(2,record,74).is_ok);same_heap(before);
    assert(pending_body_statement(2,record,84).is_ok);same_heap(before);
    let ref u8[] list=b"module app;fn i32 add(i32 a,i32 b){return a+b;}fn i32[2] pick(i32 n){return [add(n,38),39];}pub fn i32 chosen(){let a=pick(0);return a[0]+a[1];}";
    let ref u8[] repeat=b"module app;fn i32 twice(i32 n){return n+n;}fn i32[2] pick(i32 n){return [twice(n);2];}pub fn i32 chosen(){let a=pick(19);return a[0]+a[1]+1;}";
    assert(pending_body_statement(2,list,75).is_ok);same_heap(before);
    assert(pending_body_statement(2,repeat,76).is_ok);same_heap(before);
    let ref u8[] grouped_list=b"module app;fn i32[2] pick(i32 n){return (([n+38,39,]));}pub fn i32 chosen(){let a=pick(0);return a[0]+a[1];}";
    let ref u8[] grouped_repeat=b"module app;fn i32 twice(i32 n){return n+n;}fn i32[2] pick(i32 n){return (([twice(n);2]));}pub fn i32 chosen(){let a=pick(19);return a[0]+a[1]+1;}";
    assert(pending_body_statement(2,grouped_list,75).is_ok);same_heap(before);
    assert(pending_body_statement(2,grouped_repeat,77).is_ok);same_heap(before);
    let ref u8[] call=b"module app;fn i32[2] pair(i32 a,i32 b){return [a,b];}fn i32[2] pick(i32 n){return pair(n+38,39);}pub fn i32 chosen(){let a=pick(0);return a[0]+a[1];}";
    let ref u8[] grouped_call=b"module app;fn i32[2] pair(i32 a,i32[2] b){return [a,b[1]];}fn i32[2] pick(i32 n){return ((pair(n+38,[0,39])));}pub fn i32 chosen(){let a=pick(0);return a[0]+a[1];}";
    assert(pending_body_statement(2,call,78).is_ok);same_heap(before);
    assert(pending_body_statement(2,grouped_call,78).is_ok);same_heap(before);
    let ref u8[] record_call=b"module app;struct Price{i32 amount;}fn Price make(i32 n){return Price{.amount=n};}fn Price pick(i32 n){return make(n+38);}pub fn i32 chosen(){let price=pick(39);return price.amount;}";
    let ref u8[] projected_call=b"module app;struct Price{i32 amount;}struct Cart{Price item;}fn Cart make(i32 n,Price fee){return Cart{.item=Price{.amount=n+fee.amount}};}fn Price pick(i32 n){return ((make(n+38,Price{.amount=39}))).item;}pub fn i32 chosen(){let price=pick(0);return price.amount;}";
    assert(pending_body_statement(2,record_call,79).is_ok);same_heap(before);
    assert(pending_body_statement(2,projected_call,79).is_ok);same_heap(before);
    assert(pending_body_statement(2,projected_call,82).is_ok);same_heap(before);
}

fn void constructor_return_steps(ref Heap before){
    let ref u8[] literal=b"module app;struct Price{i32 amount;u8 fee;}fn Price pick(i32 n){return Price{.amount=n+38,.fee=39};}pub fn i32 chosen(){let p=pick(0);return p.amount+p.fee as i32;}";
    let ref u8[] projected=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{i32 pad;Price item;}fn Price pick(i32 n){return ((Cart{.pad=5,.item=Price{.amount=n+38,.fee=39}}).item);}pub fn i32 chosen(){let p=pick(0);return p.amount+p.fee as i32;}";
    assert(pending_body_statement(2,literal,85).is_ok);same_heap(before);
    assert(pending_body_statement(2,projected,86).is_ok);same_heap(before);
}

fn void conditional_return_steps(ref Heap before){
    let ref u8[] array=b"module app;fn i32[2] pair(i32 n){return [n,39];}fn i32[2] pick(bool yes){let spare=[0,0];return ((if(yes){pair(38)}else{spare}));}pub fn i32 chosen(){let a=pick(true);let b=pick(false);return a[0]+a[1]+b[0];}";
    let ref u8[] record=b"module app;struct Price{i32 amount;u8 fee;}struct Cart{Price item;}fn Price pick(bool yes){let spare=Cart{.item=Price{.amount=0,.fee=0}};return ((if(yes){Cart{.item=Price{.amount=38,.fee=39}}}else{spare})).item;}pub fn i32 chosen(){let a=pick(true);let b=pick(false);return a.amount+a.fee as i32+b.amount;}";
    assert(pending_body_statement(2,array,80).is_ok);same_heap(before);
    assert(pending_body_statement(2,record,81).is_ok);same_heap(before);
    assert(pending_body_statement(2,record,83).is_ok);same_heap(before);
}

fn Result<usize,u8> restricted_compile_job(){
    var engine::Engine e=configured_engine(output_policy(false)?)?;
    let Heap idle=heap();
    let usize limit=65536;
    rejected_id(engine::begin_preview_staged(ref mut e,staged_source(
        b"module main;pub fn i32 main(){return 1+2;}"),limit),5);
    same_heap(ref idle);
    let ref u8[] rule=b"module main;pub fn i32 main(ref u8[] data){return data[0] as i32;}";
    let sources::Snapshot rejected=staged_source(rule);
    unsafe{bc_runtime_engine_test_fail(0)};
    rejected_id(engine::begin_preview_staged(ref mut e,rejected,limit),6);
    unsafe{bc_runtime_engine_test_fail(-1)};
    same_heap(ref idle);
    let usize cancelled=id(engine::begin_preview_staged(ref mut e,staged_source(rule),limit));
    discard compile_status(engine::step_compile(ref mut e,cancelled))?;
    assert(compile_state(compile_status(engine::cancel_compile(ref mut e,cancelled))?.state)==4);
    assert(engine::detach_compile(ref mut e,cancelled).is_ok);
    assert(retained(ref e).compile_source_bytes==0);
    same_heap(ref idle);
    let usize job=id(engine::begin_preview_staged(ref mut e,staged_source(rule),limit));
    var engine::CompileStatus progress=compile_status(engine::observe_compile(ref e,job))?;
    var usize calls=0;
    while(compile_state(progress.state)!=2){
        assert(calls<8192 && progress.program==0 && compile_state(progress.state)!=3);
        let usize prior=progress.batches;
        progress=compile_status(engine::step_compile(ref mut e,job))?;
        assert(progress.batches>=prior && progress.batches-prior<=1);
        calls+=1;
    }
    assert(calls>1 && progress.program!=0 && retained(ref e).compile_source_bytes==0);
    assert(engine::detach_compile(ref mut e,job).is_ok);
    release(ref mut e,progress.program);
    same_heap(ref idle);
    close(ref mut e);
    return .ok(calls);
}

fn sources::Snapshot staged_source(ref u8[] source){
    var sources::Builder builder=switch(sources::builder(4096,sources::name_limit())){
        case .ok(v):{v}case .err(_):{assert(false);return staged_source(b"");}
    };
    assert(sources::add(ref mut builder,b"main",source).is_ok);
    return switch(sources::freeze(ref builder)){
        case .ok(v):{v}case .err(_):{assert(false);staged_source(b"")}
    };
}

pub fn void run(){
    assert(restricted_compile_job().is_ok);
    let Heap before=heap();
    assert(fixed_and_mixed_quanta().is_ok);same_heap(ref before);
    assert(wrong_state_and_invalid_quanta().is_ok);same_heap(ref before);
    assert(interleaved_moves_and_detached_output().is_ok);same_heap(ref before);
    assert(running_cancel_refund_and_first_cause().is_ok);same_heap(ref before);
    assert(failures_and_exact_fuel().is_ok);same_heap(ref before);
    assert(empty_output_and_running_drop().is_ok);same_heap(ref before);
    assert(configured_output().is_ok);same_heap(ref before);
    assert(project_output().is_ok);same_heap(ref before);
    assert(project_type_cursor_fuel().is_ok);same_heap(ref before);
    assert(configured_compile_deadline().is_ok);same_heap(ref before);
    conditional_argument_cases(ref before);
    assert(pending_compile_lifecycle().is_ok);same_heap(ref before);
    assert(replace_rule_during_pending_compile().is_ok);same_heap(ref before);
    assert(pending_compile_candidate_cleanup().is_ok);same_heap(ref before);
    assert(pending_compile_deadline().is_ok);same_heap(ref before);
    assert(pending_input_compile_lifecycle().is_ok);same_heap(ref before);
    assert(pending_loop_patches().is_ok);same_heap(ref before);
    assert(pending_body_bindings().is_ok);same_heap(ref before);
    assert(pending_post_rewind().is_ok);same_heap(ref before);
    assert(pending_body_token_scan(false).is_ok);same_heap(ref before);
    assert(pending_body_token_scan(true).is_ok);same_heap(ref before);
    assert(pending_post_operand(8,false).is_ok);same_heap(ref before);
    assert(pending_post_operand(9,false).is_ok);same_heap(ref before);
    assert(pending_post_operand(8,true).is_ok);same_heap(ref before);
    assert(pending_post_operand(9,true).is_ok);same_heap(ref before);
    assert(pending_control_operand(4).is_ok);same_heap(ref before);
    assert(pending_control_operand(5).is_ok);same_heap(ref before);
    assert(pending_control_operand(7).is_ok);same_heap(ref before);
    assert(pending_control_operand(10).is_ok);same_heap(ref before);
    assert(rejected_post_call(false).is_ok);same_heap(ref before);
    assert(rejected_post_call(true).is_ok);same_heap(ref before);
    assert(pending_body_operand(2,b"module app;pub fn i32 chosen(){return (40+30)+(2*3)+1;}").is_ok);same_heap(ref before);
    assert(pending_body_operand(1,b"module app;fn i32 same(i32 value){return value;}pub fn i32 chosen(){var i32 n=0;n=38;n+=same((30+7)+(2*1));return n;}").is_ok);same_heap(ref before);
    assert(pending_body_operand(1,b"module app;fn i32 same(i32 value){return value;}pub fn i32 chosen(){var i32 n=38;((/* grouped target */n))+=same((30+7)+(2*1));return n;}").is_ok);same_heap(ref before);
    indexed_assignment_steps(ref before);
    record_field_assignment_steps(ref before);
    record_replacement_steps(ref before);
    record_replacement_call_steps(ref before);
    record_replacement_literal_steps(ref before);
    record_replacement_conditional_steps(ref before);
    conditional_arm_record_replacement_steps(ref before);
    rejected_conditional_record_replacement_steps(ref before);
    rejected_root_record_replacement_steps(ref before);
    conditional_initializer_steps(ref before);
    inferred_slice_initializer_steps(ref before);
    inferred_returned_slice_initializer_steps(ref before);
    inferred_static_initializer_steps(ref before);
    inferred_static_initializer_range_steps(ref before);
    inferred_text_conversion_steps(ref before);
    byte_view_return_steps(ref before);
    aggregate_return_steps(ref before);
    constructor_return_steps(ref before);
    conditional_return_steps(ref before);
    assert(pending_body_operand(1,b"module app;pub fn i32 chosen(){let i32 n=(40+30)+(2*3)+1;return n;}").is_ok);same_heap(ref before);
    assert(pending_body_operand(6,b"module app;pub fn i32 chosen(){for(var i32 i=(30+7)+(2*1);i<40;i+=1){return i+38;}return 0;}").is_ok);same_heap(ref before);
    assert(pending_body_operand(1,b"module app;pub fn i32 chosen(){let n=(40+30)+(2*3)+1;return n;}").is_ok);same_heap(ref before);
    assert(pending_body_operand(6,b"module app;pub fn i32 chosen(){for(var i=(30+7)+(2*1);i<40;i+=1){return i+38;}return 0;}").is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let i32 n /* a long comment keeps the declaration header scan pending across several compile batches */ =77;return n;}",1).is_ok);same_heap(ref before);
    assert(pending_body_statement(6,b"module app;pub fn i32 chosen(){for(var i /* a long comment keeps the inferred declaration header scan pending across several compile batches */ =39;i<40;i+=1){return i+38;}return 0;}",1).is_ok);same_heap(ref before);
    initializer_probes(ref before);
    record_declaration_steps(ref before);
    record_call_steps(ref before);
    record_projection_steps(ref before);
    record_call_projection_steps(ref before);
    assert(rejected_statement_batches().is_ok);same_heap(ref before);
    named_argument_steps(ref before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){let a=[0,77];return a[(1+0+0+0+0)];}",95).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 value(Option<i32> o){switch(o){case .some(n):{return n;}case .none:{return 0;}}}pub fn i32 chosen(){return value(.some(38+39));}",96).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn usize lo(){return 1;}pub fn i32 chosen(){let data=b\"!MZ\";if(data[lo()..].len!=2){return 0;}return data[lo()..][0..(2+0)][0+0] as i32;}",97).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){return b\"!MZ\"[(1+0+0+0)] as i32;}",98).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn usize lo(){return 1;}pub fn i32 chosen(){return ((b\"!MZ\"[lo()..]))[0+0] as i32;}",98).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){return ((text::bytes((\"!MZ\"))))[1+0] as i32;}",98).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32[2] make(i32 n){return [0,n];}pub fn i32 chosen(){return ((make(39+38)))[1+0];}",99).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;struct Price{i32 value;}fn Price make(i32 n){return Price{.value=n};}pub fn i32 chosen(){return ((make(39+38))).value;}",100).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;struct Price{i32 value;}fn Price make(Price p){return p;}pub fn i32 chosen(){let p=Price{.value=77};return ((make(((make(p)))))).value;}",100).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;struct Price{i32 value;}pub fn i32 chosen(){return ((Price{.value=(39+38)})).value;}",101).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 first(ref u8[] data){return data[0] as i32;}pub fn i32 chosen(){return first(ref (b\"!M\"[(1+0)..]));}",102).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;struct Price{i32 value;}struct Cart{Price item;}fn i32 charge(Price p){return p.value;}pub fn i32 chosen(){let cart=Cart{.item=Price{.value=77}};return charge(((cart).item));}",103).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;pub fn i32 chosen(){return text::bytes((\"!M\"))[1+0] as i32;}",98).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}pub fn i32 chosen(){return score(text::equal(ref (b\"!M\"[(1+0)..]),ref text::bytes((\"M\"))));}",104).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}pub fn i32 chosen(){return score(text::valid_utf8([255,195,169][1+0..(2+1)]));}",105).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}fn u8[3] make(u8 n){return [n,195,169];}pub fn i32 chosen(){let usize lo=1;return score(text::valid_utf8(((make(255)))[lo..3]));}",106).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}pub fn i32 chosen(){let u8[2] a=[65;2];let ref u8[] v=ref a;return score(text::valid_utf8(v));}",106).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}fn ref mut u8[] tail(ref mut u8[] a){return ref mut a;}pub fn i32 chosen(){var u8[2] a=[195;2];return score(!text::valid_utf8(tail(ref mut a[..])));}",107).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 77;}return 0;}pub fn i32 chosen(){let Option<i32> o=.none;return score(text::valid_utf8((switch(o){case .none:{[65]}case .some(_):{[255]}})));}",106).is_ok);same_heap(ref before);
    assert(pending_body_statement(2,b"module app;fn i32 score(bool b){if(b){return 0;}return 1;}pub fn i32 chosen(){let Option<i32> o=.none;return score(text::valid_utf8([65;2][0+0..switch(o){case .some(v):{1}case .none:{return 77;}}]));}",105).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let data=b\"ABC\";output::emit(ref data[(1+0+0+0+0+0)..(3+0+0+0+0+0)]);return 77;}",92).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){let u8[3] data=[65,66,67];let view=ref data[0..];output::emit(ref view[(1+0+0+0+0+0)..]);return 77;}",93).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){output::emit(ref (b\"ABC\")[(1+0+0+0+0+0)..]);return 77;}",92).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;fn ref u8[] keep(ref u8[] data){return data;}pub fn i32 chosen(){let data=b\"ABC\";output::emit(ref keep(ref data)[(1+0+0+0+0+0)..]);return 77;}",92).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;pub fn i32 chosen(){output::emit(ref [65,66,67][(1+0+0+0)..]);return 77;}",94).is_ok);same_heap(ref before);
    assert(pending_body_statement(1,b"module app;fn u8[3] make(u8 n){return [65,n,67];}pub fn i32 chosen(){output::emit(ref make(60+6)[1..]);return 77;}",94).is_ok);same_heap(ref before);
    array_literal_argument_steps(ref before);
    record_constructor_argument_steps(ref before);
    named_slice_argument_steps(ref before);
    temporary_slice_argument_steps(ref before);
    returned_array_slice_argument_steps(ref before);
    returned_view_slice_argument_steps(ref before);
    returned_byte_view_argument_steps(ref before);
    returned_aggregate_argument_steps(ref before);
    returned_subrecord_argument_steps(ref before);
    assert(pending_void_body_finish(false).is_ok);same_heap(ref before);
    assert(pending_void_body_finish(true).is_ok);same_heap(ref before);
    assert(pending_legacy_verifier_lifecycle().is_ok);same_heap(ref before);
    assert(pending_plain_retention_lifecycle().is_ok);same_heap(ref before);
    assert(pending_compile_scratch_lifecycle().is_ok);same_heap(ref before);
    assert(borrowed_return_search_batches().is_ok);same_heap(ref before);
    assert(equivalent_compile_schedules().is_ok);same_heap(ref before);
    assert(pending_borrowed_return_lowering().is_ok);same_heap(ref before);
    assert(pending_origin_work(0).is_ok);same_heap(ref before);
    assert(pending_origin_work(1).is_ok);same_heap(ref before);
    assert(pending_origin_work(2).is_ok);same_heap(ref before);
    assert(pending_origin_work(3).is_ok);same_heap(ref before);
    assert(pending_origin_work(4).is_ok);same_heap(ref before);
    assert(pending_origin_work(5).is_ok);same_heap(ref before);
    assert(pending_output_compile_lifecycle().is_ok);same_heap(ref before);
    assert(pending_input_output_compile_lifecycle().is_ok);same_heap(ref before);
    assert(configured_deadline().is_ok);same_heap(ref before);
    assert(cleanup_fault_quarantines_engine(false).is_ok);same_heap(ref before);
    assert(cleanup_fault_quarantines_engine(true).is_ok);same_heap(ref before);
    assert(output_fault_quarantines_engine(false).is_ok);same_heap(ref before);
    assert(output_fault_quarantines_engine(true).is_ok);same_heap(ref before);
    assert(pending_ledger_fault(false).is_ok);same_heap(ref before);
    assert(pending_ledger_fault(true).is_ok);same_heap(ref before);
}
