module main;
import runtime_engine as engine;
import runtime_input as input;
import runtime_policy as policies;
import runtime_run_config as runs;
import cli_run_configuration as config;
import anchored_source_loader as anchors;
import project_manifest as manifests;
import host_catalog as host_catalog;
import std::bytes as bytes;
import std::vec as vec;
import std::process as process;
import std::io as io;
import value_source as value_source;
import value_program as value_program;
import value_invocation as invocation;
import value_view_shutdown_tests as shutdown_tests;
import array_list_vm as list_vm;
import array_layout as array_layout;
import array_owners as array_owners;
import buffer_growth as root_growth;
import value_roots as roots;
import array_slices as array_slices;
import array_vm as array_vm;
import slice_authority as slice_authority;
import slice_authority_call_vm as slice_calls;
import slice_call_vm as slice_frames;
import slice_reborrow_context as slice_context;
import slice_reborrow_vm as slice_sites;
import slice_vm as slice_vm;
import place_dispatch as place_vm;
import compiler as compiler;
import value_frame_layout as frame_layout;
import value_frames as value_frames;
import runtime_program_memory as memory;
import runtime_clock as clock;
import errors as errors;
import functions as signatures;
import argument_name_work as names;
import locals as locals;
import value_properties as properties;
import value_properties_work as property_work;
import value_type_source as annotations;
import value_view_source as view_source;
import value_source_headers as headers;
import value_source_context as context;
import lexer as lexer;
import slice_result_source_origins as origins;
import value_ir as values;
import value_flow as value_flow;
import value_view_flow as view_flow;
import value_source_bindings as bindings;
import value_source_control as branches;
import value_source_boolean as boolean;
import value_source_loops as loops;
import value_view_bindings as view_bindings;
import value_source_functions as formals;
import value_source_propagation as propagation;
import value_source_ops as value_ops;
import value_source_calls as calls;
import value_buffer_source as buffers;
import value_buffer_source_ops as buffer_ops;
import value_buffer_copy_source as buffer_copy;
import ir as ir;
import verifier as verifier;
import metadata_budget as budget;

@link_name("bc_runtime_engine_compile_fact")
unsafe extern C fn usize compile_fact(ptr void owner,u32 kind,u32 fact);


fn ref u8[] value_guest(){
    return b"module main;fn i32 main(){let b=bytes::empty();if(text::equal(b.view(),b.view())){return 42;}return 0;}";
}
fn value_program::Program verified_value_program(){
    let ref u8[] guest=value_guest();
    switch(value_source::compile(guest)){
        case .ok(unit):{switch(value_program::retain(ref unit)){case .ok(p):{return p;}case .err(_):{assert(false);} };}
        case .err(_):{assert(false);}
    };
    return value_program::absent();
}
fn usize retained_bytes(ref engine::Engine e){
    return switch(engine::program_memory(e)){case .ok(v):{v.program_bytes}case .err(_):{assert(false);0}};
}
fn usize instance_bytes(ref engine::Engine e){
    return switch(engine::instance_memory(e)){case .ok(v):{v.current}case .err(_):{assert(false);0}};
}
fn engine::Event checked_event(Result<engine::Event,engine::Error> value){
    return switch(value){
        case .ok(v):{v}
        case .err(_):{assert(false);checked_event(value)}
    };
}
fn engine::InstanceStatus checked_status(ref engine::Engine e,usize instance){
    return switch(engine::instance_status(e,instance)){
        case .ok(v):{v}case .err(_):{assert(false);checked_status(e,instance)}
    };
}
fn engine::Event settle_typed(ref mut engine::Engine e,usize instance,engine::Event first){
    return settle_typed_count(e,instance,first,0);
}
fn engine::Event settle_typed_count(ref mut engine::Engine e,usize instance,engine::Event first,usize exact){
    let engine::InstanceStatus before=checked_status(e,instance);
    if(!is_stopping(before.state)){assert(exact==0);return first;}
    let usize charged=instance_bytes(e);
    assert(first.kind==4 && first.value==0 && charged>0);
    var usize i=0;
    var engine::Event pending=first;
    while(i<266 && pending.kind==4){
        pending=if(i%2==0 && before.event.kind!=4){checked_event(engine::cancel_ready(e,instance))}
            else{checked_event(engine::step_instance(e,instance,4096))};
        i+=1;
        if(pending.kind!=4){break;}
        let engine::InstanceStatus current=checked_status(e,instance);
        assert(pending.kind==4 && pending.value==0 && pending.remaining==first.remaining);
        assert(is_stopping(current.state) && current.event.kind==before.event.kind && current.event.value==0 &&
            current.event.diagnostic.code.kind==before.event.diagnostic.code.kind && current.event.remaining==first.remaining);
        assert(checked_event(engine::observe(e,instance)).kind==4 && instance_bytes(e)==charged);
    }
    assert(exact==0 || i==exact);
    assert(pending.kind!=4 && pending.remaining==first.remaining && instance_bytes(e)<charged);
    assert(switch(checked_status(e,instance).state){
        case .Terminal:{true}case .Ready:{false}case .Running:{false}case .WaitingHost:{false}case .Stopping:{false}
    });
    return pending;
}
fn bool is_stopping(engine::InstanceState state){
    return switch(state){
        case .Stopping:{true}case .Ready:{false}case .Running:{false}case .WaitingHost:{false}case .Terminal:{false}
    };
}
fn engine::Event finish_typed_step(ref mut engine::Engine e,usize instance,usize quantum){
    let engine::Event first=checked_event(engine::step_instance(e,instance,quantum));
    return settle_typed(e,instance,first);
}
fn engine::Event finish_typed_cancel(ref mut engine::Engine e,usize instance){
    let engine::Event first=checked_event(engine::cancel_ready(e,instance));
    return settle_typed(e,instance,first);
}
fn void typed_root_cleanup(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    let root_growth::Limits limits=root_growth::Limits{.object=4096,.instance=32768,.engine=32768};
    var usize fuel=1000000;
    var roots::State store=switch(roots::open(ref mut data,ref mut scratch,limits,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var usize i=0;
    while(i<16){
        assert(roots::insert(ref mut store,ref mut data,ref mut scratch,i,b"x",limits,ref mut fuel).is_ok);
        i+=1;
    }
    let usize full=roots::metadata_charge()+16*128;
    let usize peak=store.ledger.peak;
    assert(store.ledger.used==full && peak==full+64);
    let usize slot=store.rows[15].slot;
    let usize exhausted=18446744073709551615;
    store.next=0;
    store.table.slots[slot].generation=exhausted;
    var roots::Drain work=switch(roots::begin_drain(ref store,ref data,ref scratch)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    i=0;
    while(i<15){
        assert(switch(roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        assert(work.checked==i+1 && roots::snapshot(ref store,ref data).count==16 && store.ledger.used==full);
        i+=1;
    }
    assert(!roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch).is_ok);
    assert(work.checked==15 && roots::snapshot(ref store,ref data).count==16 && store.ledger.used==full);
    store.rows[15].generation=exhausted;
    assert(roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch).is_ok);
    assert(work.checked==16 && roots::snapshot(ref store,ref data).count==16);
    store.rows[15].generation=exhausted-1;
    assert(!roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch).is_ok);
    assert(work.remaining==16 && roots::snapshot(ref store,ref data).count==16 && store.ledger.used==full);
    store.rows[15].generation=exhausted;
    i=16;
    while(i>0){
        let usize slot=store.rows[i-1].slot;
        let usize generation=store.rows[i-1].generation;
        assert(switch(roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        i-=1;
        assert(!store.table.slots[slot].live && roots::snapshot(ref store,ref data).count==i);
        assert(store.table.slots[slot].generation==if(generation==exhausted){0}else{generation+1});
        assert(store.ledger.used==roots::metadata_charge()+i*128 && store.ledger.peak==peak);
    }
    assert(switch(roots::advance_drain(ref mut work,ref mut store,ref mut data,ref mut scratch)){
        case .ok(done):{done}case .err(_):{false}
    });
    assert(store.closed && store.ledger.used==0 && store.ledger.peak==peak);
}

fn void typed_frame_cleanup(){
    let value_program::Program program=verified_value_program();
    let ref frame_layout::Plan layout=value_program::layout(ref program);
    var vec::Vec<bytes::Buffer> root_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_scratch=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    let root_growth::Limits limits=root_growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    var usize fuel=4000000;
    var roots::State store=switch(roots::open(ref mut root_data,ref mut root_scratch,limits,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var value_frames::State frames=switch(value_frames::open(layout,ref mut data,ref mut scratch,ref store,limits,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize baseline=frames.used;
    var usize i=0;
    while(i<32){
        assert(value_frames::enter(layout,ref mut frames,ref mut data,0,ref store,limits,ref mut fuel).is_ok);
        i+=1;
    }
    assert(roots::drain(ref mut store,ref mut root_data,ref mut root_scratch).is_ok);
    let usize reserved=frames.frames[31].charge;
    let usize full=frames.used;
    assert(full==baseline+32*reserved && frames.peak==full);
    frames.frames[31].charge=reserved-1;
    var value_frames::Abort work=value_frames::idle_abort();
    assert(value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch).is_ok);
    i=0;
    while(i<31){
        assert(switch(value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        assert(work.checked==i+1 && frames.depth==32 && frames.used==full);
        i+=1;
    }
    assert(!value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch).is_ok);
    assert(work.checked==31 && vec::len<bytes::Buffer>(ref data)==32 && frames.used==full);
    frames.frames[31].charge=reserved;
    assert(value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch).is_ok);
    assert(work.checked==32 && frames.depth==32);
    i=32;
    while(i>0){
        assert(switch(value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        i-=1;
        assert(frames.frames[i].generation==0 && frames.depth==i && vec::len<bytes::Buffer>(ref data)==i);
        assert(frames.used==baseline+i*reserved && frames.peak==full);
    }
    assert(switch(value_frames::advance_abort(ref mut work,layout,ref mut frames,ref mut data,ref mut scratch)){
        case .ok(done):{done}case .err(_):{false}
    });
    assert(frames.closed && frames.used==0 && frames.peak==full && vec::len<bytes::Buffer>(ref scratch)==0);
}

fn void typed_legacy_cleanup(){
    var array_vm::State state=array_vm::empty(64);
    var u8[64] data=[0;64];
    let array_layout::Array layout=switch(array_layout::scalar(10,4)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let array_owners::Token root=switch(array_owners::create(ref layout,0,ref mut data,ref mut state.owners)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var slice_vm::State loan=slice_vm::empty();
    assert(array_slices::open(ref mut loan.pool,ref mut state.owners,root,0,4,64).is_ok);
    assert(array_slices::open(ref mut loan.pool,ref mut state.owners,root,1,3,64).is_ok);
    let array_owners::Token writer=switch(array_owners::create(ref layout,0,ref mut data,ref mut state.owners)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(array_slices::open_exclusive(ref mut loan.pool,ref mut state.owners,writer,0,4,64).is_ok);
    var slice_authority::State authority=slice_authority::empty();
    var slice_calls::Bindings calls=slice_calls::empty();
    var slice_sites::Bindings sites=slice_sites::empty();
    var slice_frames::Frames frames=slice_frames::empty();
    var slice_context::Cleanup work=slice_context::idle_cleanup();
    // Prove the two extents and all 16 membership rows before visiting tickets.
    // A late duplicate writer must fail before ending any valid lease.
    let array_slices::Slot vacant=loan.pool.slots[15];
    let array_slices::Slot exclusive=loan.pool.slots[2];
    loan.pool.slots[15]=exclusive;
    var usize i=0;
    while(i<34){
        assert(slice_context::advance_cleanup(ref mut work,ref mut sites,ref mut calls,ref mut authority,
            ref mut frames,ref mut loan,ref mut state,64).is_ok);i+=1;
    }
    assert(work.phase==3 && work.index==15 && work.final_tickets==5);
    assert(!slice_context::advance_cleanup(ref mut work,ref mut sites,ref mut calls,ref mut authority,
        ref mut frames,ref mut loan,ref mut state,64).is_ok);
    assert(array_slices::live_count(ref loan.pool)==4 && state.owners.slots[root.slot].reading &&
        state.owners.slots[writer.slot].writing);
    loan.pool.slots[15]=vacant;
    work=slice_context::idle_cleanup();

    // A stale later ticket must also fail before ending the first session.
    loan.pool.slots[1].lease.generation+=1;
    i=0;
    while(i<20){
        assert(slice_context::advance_cleanup(ref mut work,ref mut sites,ref mut calls,ref mut authority,
            ref mut frames,ref mut loan,ref mut state,64).is_ok);i+=1;
    }
    assert(!slice_context::advance_cleanup(ref mut work,ref mut sites,ref mut calls,ref mut authority,
        ref mut frames,ref mut loan,ref mut state,64).is_ok);
    assert(array_slices::live_count(ref loan.pool)==3 && work.phase==3 && work.index==1 && work.final_tickets==1);
    assert(state.owners.slots[root.slot].reading && state.owners.slots[writer.slot].writing);
    loan.pool.slots[1].lease.generation-=1;
    while(i<83){
        assert(switch(slice_context::advance_cleanup(ref mut work,ref mut sites,ref mut calls,ref mut authority,
            ref mut frames,ref mut loan,ref mut state,64)){
            case .ok(done):{done==(i==82)}case .err(_):{false}
        });
        if(i>=34){assert(work.final_tickets==5);}
        assert(array_slices::live_count(ref loan.pool)==(if(i<48){3}else if(i==48){2}else if(i==49){1}else{0}));
        assert(state.owners.slots[root.slot].reading==(i<50));
        assert(state.owners.slots[writer.slot].writing==(i<48));
        i+=1;
    }
    assert(slice_context::ready(ref authority,ref calls,ref sites,ref loan,ref frames).is_ok);
}
fn usize checked_id(Result<usize,engine::Error> value){
    return switch(value){case .ok(v):{v}case .err(_):{assert(false);0}};
}
fn engine::Engine owner_with_program_limit(usize bytes){
    return switch(engine::create_with_retention(engine::Limits{.programs=1,.instances=2,.fuel=4000000},4194304,
        memory::Limits{.engine=16777216,.program=bytes,.programs=bytes})){
        case .ok(v):{v}case .err(_):{assert(false);owner_with_program_limit(bytes)}
    };
}
fn void retained_value_ownership(){
    var engine::Engine e=owner_with_program_limit(8388608);
    assert(!engine::retain_values(ref mut e,value_program::absent()).is_ok);
    assert(checked_id(engine::check_values(ref e,value_guest()))>0);
    assert(!engine::check_value_input(ref e,value_guest()).is_ok);
    let ref u8[] input_entry=b"module main;fn i32 main(ref u8[] data){return 0;}";
    assert(!engine::check_values(ref e,input_entry).is_ok);
    assert(!engine::compile_values(ref mut e,input_entry).is_ok);
    assert(!engine::compile_values(ref mut e,b"module main;fn i32 main(){return true;}").is_ok);
    assert(retained_bytes(ref e)==0 && instance_bytes(ref e)==0);
    let usize id=checked_id(engine::compile_values(ref mut e,value_guest()));
    let usize charged=retained_bytes(ref e);
    assert(charged>0);
    let usize first=checked_id(engine::create_instance(ref mut e,id,4000000));
    let usize second=checked_id(engine::create_instance(ref mut e,id,4000000));
    assert(first!=second && retained_bytes(ref e)==charged);
    assert(engine::release_program(ref mut e,id).is_ok);
    assert(!engine::create_instance(ref mut e,id,4000000).is_ok);
    assert(!engine::prepare_value_instance(ref mut e,first,1).is_ok && instance_bytes(ref e)==0);
    let engine::Event first_ready=checked_event(engine::prepare_value_instance(ref mut e,first,1048576));
    let usize reserved=instance_bytes(ref e);
    assert(reserved>1048576 && first_ready.kind==4 && first_ready.fuel_known);
    assert(checked_event(engine::prepare_value_instance(ref mut e,second,1048576)).remaining==first_ready.remaining);
    assert(instance_bytes(ref e)==2*reserved);
    let engine::Event first_pending=checked_event(engine::step_instance(ref mut e,first,1));
    assert(first_pending.kind==4 && first_pending.value==0);
    let engine::Event second_returned=finish_typed_step(ref mut e,second,64);
    assert(second_returned.kind==1 && second_returned.value==42 && instance_bytes(ref e)==reserved);
    assert(checked_event(engine::observe(ref mut e,first)).remaining==first_pending.remaining);
    let engine::Event cancelled=finish_typed_cancel(ref mut e,first);
    assert(cancelled.kind==3 && cancelled.value==0 && cancelled.remaining==first_pending.remaining);
    assert(!engine::step_instance(ref mut e,first,1).is_ok && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,second).is_ok && retained_bytes(ref e)==charged);
    assert(engine::destroy_instance(ref mut e,first).is_ok && retained_bytes(ref e)==0);
    assert(engine::destroy(ref mut e).is_ok);

    var engine::Engine exact=owner_with_program_limit(charged);
    let usize exact_id=checked_id(engine::retain_values(ref mut exact,verified_value_program()));
    assert(retained_bytes(ref exact)==charged);
    assert(engine::release_program(ref mut exact,exact_id).is_ok);
    let usize compiled=checked_id(engine::compile_values(ref mut exact,value_guest()));
    assert(compiled==exact_id+1 && retained_bytes(ref exact)==charged);
    assert(switch(engine::compile_values(ref mut exact,value_guest())){
        case .ok(_):{false}case .err(e):{e.status==8}
    });
    assert(retained_bytes(ref exact)==charged);
    assert(engine::release_program(ref mut exact,compiled).is_ok && engine::destroy(ref mut exact).is_ok);
    var engine::Engine short=owner_with_program_limit(charged-1);
    assert(engine::check_values(ref short,value_guest()).is_ok);
    typed_retention_quota_before_proof(ref mut short);
    assert(switch(engine::program_memory(ref short)){
        case .ok(v):{v.program_bytes==0 && v.program_peak==0}case .err(_):{false}
    });
    assert(switch(engine::retain_values(ref mut short,verified_value_program())){
        case .ok(_):{false}case .err(e):{e.status==8}
    });
    assert(retained_bytes(ref short)==0 && engine::destroy(ref mut short).is_ok);
}

unsafe extern C fn void bc_typed_test_fail_cleanup();

fn void typed_cleanup_first_cause(usize mode){
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize program=if(mode==2){
        checked_id(engine::compile_value_input(ref mut e,
            b"module main;fn i32 main(ref u8[] data){return data[1] as i32;}"))
    }else{checked_id(engine::compile_values(ref mut e,b"module main;fn i32 main(){return 42;}"))};
    let usize instance=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize deadline=if(mode==1){clock::now()+10000000}else{0};
    let engine::Event ready=if(mode==2){
        checked_event(engine::prepare_value_input(ref mut e,instance,1048576,0,b"*"))
    }else{checked_event(engine::prepare_value_instance_until(ref mut e,instance,1048576,deadline))};
    assert(ready.kind==4 && instance_bytes(ref e)>0);
    unsafe{bc_typed_test_fail_cleanup();};
    if(mode==1){unsafe{bc_typed_test_expire_on_read(deadline,1);};}
    let engine::Event event=if(mode<2){
        finish_typed_cancel(ref mut e,instance)
    }else{finish_typed_step(ref mut e,instance,64)};
    if(mode==1){unsafe{bc_typed_test_restore_clock();};}
    let u8 kind=if(mode==0){0}else if(mode==1){errors::deadline_kind()}else if(mode==2){14}else{errors::engine_poisoned_kind()};
    assert(event.kind==(if(mode==0){3}else{2}) && event.value==0 && event.diagnostic.code.kind==kind);
    let engine::Event repeated=finish_typed_cancel(ref mut e,instance);
    assert(repeated.kind==event.kind && repeated.diagnostic.code.kind==kind && repeated.remaining==event.remaining);
    assert(instance_bytes(ref e)==0);
    assert(switch(engine::create_instance(ref mut e,program,4000000)){
        case .ok(_):{false}case .err(e):{e.status==14}
    });
    assert(engine::destroy_instance(ref mut e,instance).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && retained_bytes(ref e)==0);
    assert(engine::destroy(ref mut e).is_ok);
}

fn void typed_stop_before_publication(usize mode){
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize program=checked_id(engine::compile_values(ref mut e,b"module main;fn i32 main(){return 42;}"));
    let usize instance=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize deadline=clock::now()+100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,10000);};
    assert(checked_event(engine::prepare_value_instance_until(ref mut e,instance,1048576,deadline)).kind==4);
    let engine::Event returned=checked_event(engine::step_instance(ref mut e,instance,64));
    let engine::InstanceStatus pending=checked_status(ref e,instance);
    assert(is_stopping(pending.state) && pending.event.kind==4 && returned.kind==4 && returned.value==0);
    let usize charged=instance_bytes(ref e);
    assert(charged>0);
    if(mode!=0){unsafe{bc_typed_test_expire_on_read(deadline,1);};}
    let engine::Event stopped=if(mode==1){checked_event(engine::step_instance(ref mut e,instance,64))}
        else{checked_event(engine::cancel_ready(ref mut e,instance))};
    let u8 kind=if(mode==0){3}else{2};
    let u8 cause=if(mode==0){0}else{errors::deadline_kind()};
    // The first stop is latched during cleanup. Later expiry or cancellation
    // preserves it and leaves the reservation in place until terminal cleanup.
    let engine::InstanceStatus latched=checked_status(ref e,instance);
    assert(is_stopping(latched.state) && latched.event.kind==kind && latched.event.diagnostic.code.kind==cause);
    assert(stopped.kind==4 && stopped.value==0 && stopped.remaining==returned.remaining && instance_bytes(ref e)==charged);
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let engine::Event terminal=settle_typed(ref mut e,instance,stopped);
    unsafe{bc_typed_test_restore_clock();};
    assert(terminal.kind==kind && terminal.value==0 && terminal.diagnostic.code.kind==cause &&
        terminal.remaining==returned.remaining && instance_bytes(ref e)==0);
    let engine::Event repeated=checked_event(engine::cancel_ready(ref mut e,instance));
    assert(repeated.kind==kind && repeated.diagnostic.code.kind==cause && repeated.remaining==returned.remaining);
    assert(engine::destroy_instance(ref mut e,instance).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && retained_bytes(ref e)==0);
    assert(engine::destroy(ref mut e).is_ok);
}

fn void typed_deadline(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize id=checked_id(engine::retain_values(ref mut e,verified_value_program()));
    let usize first=checked_id(engine::create_instance(ref mut e,id,4000000));
    let usize second=checked_id(engine::create_instance(ref mut e,id,4000000));
    assert(switch(engine::prepare_value_instance_until(ref mut e,first,1048576,clock::now())){
        case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==errors::deadline_kind()}
    });
    assert(instance_bytes(ref e)==0);
    let usize deadline=clock::now()+10000000;
    // Deadline reached after allocation of unpublished backing, before registers.
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let Result<engine::Event,engine::Error> timed=engine::prepare_value_instance_until(ref mut e,first,1048576,deadline);
    let usize reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(timed){
        case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==errors::deadline_kind()}
    });
    assert(reads==3 && instance_bytes(ref e)==0);
    let engine::Event prepared=checked_event(engine::prepare_value_instance_until(ref mut e,first,1048576,deadline));
    assert(checked_event(engine::prepare_value_instance_until(ref mut e,second,1048576,deadline)).kind==4);
    let engine::Event cancelled=finish_typed_cancel(ref mut e,second);
    assert(cancelled.kind==3);
    assert(instance_bytes(ref e)>0);
    while(clock::now()<deadline){}
    let engine::Event expired=finish_typed_step(ref mut e,first,64);
    assert(expired.kind==2 && expired.value==0 && expired.diagnostic.code.kind==errors::deadline_kind());
    assert(expired.remaining==prepared.remaining && instance_bytes(ref e)==0);
    assert(finish_typed_cancel(ref mut e,first).diagnostic.code.kind==errors::deadline_kind());
    assert(finish_typed_cancel(ref mut e,second).kind==3);
    assert(engine::destroy_instance(ref mut e,first).is_ok && engine::destroy_instance(ref mut e,second).is_ok);
    assert(engine::release_program(ref mut e,id).is_ok && engine::destroy(ref mut e).is_ok);
}

unsafe extern C fn void bc_typed_test_expire_on_read(usize deadline,usize reads);
unsafe extern C fn void bc_typed_test_advance_on_read(usize before,usize after,usize reads);
unsafe extern C fn void bc_typed_test_restore_clock();
unsafe extern C fn usize bc_typed_test_clock_reads();

fn usize measure_value_lowering(ref u8[] source,usize deadline){
    assert(value_source::compile_entry_until(source,false,deadline).is_ok);
    return unsafe{bc_typed_test_clock_reads()};
}

fn void typed_retention_quota_before_proof(ref mut engine::Engine e){
    let ref u8[] guest=value_guest();
    let usize deadline=clock::now()+100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let usize lowered=measure_value_lowering(guest,deadline);
    assert(lowered>0 && lowered<99998);
    // Expiry at preflight takes precedence, while expiry on the first proof
    // read is never observed because the retained snapshot does not fit.
    unsafe{bc_typed_test_expire_on_read(deadline,lowered+1);};
    expect_compile_timeout(engine::compile_values_until(e,guest,false,deadline));
    unsafe{bc_typed_test_expire_on_read(deadline,lowered+2);};
    assert(switch(engine::compile_values_until(e,guest,false,deadline)){
        case .ok(_):{false}case .err(e):{e.status==8}
    });
    assert(unsafe{bc_typed_test_clock_reads()}==lowered+1);
    unsafe{bc_typed_test_restore_clock();};
}

fn void typed_compile_deadline(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let ref u8[] guest=value_guest();
    let usize deadline=clock::now()+100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let usize program=checked_id(engine::compile_values_until(ref mut e,guest,false,deadline));
    let usize total=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(total>2 && total<100000);
    assert(engine::release_program(ref mut e,program).is_ok && retained_bytes(ref e)==0);
    // Expire during signatures, the final type class, the final frame row,
    // and publication. One function has 16 slot rows and one alignment row.
    var usize i=0;
    while(i<4){
        let usize stop=if(i==0){2}else if(i==1){total-21}else if(i==2){total-4}else{total};
        unsafe{bc_typed_test_expire_on_read(deadline,stop);};
        let Result<usize,engine::Error> result=engine::compile_values_until(ref mut e,guest,false,deadline);
        let usize seen=unsafe{bc_typed_test_clock_reads()};
        unsafe{bc_typed_test_restore_clock();};
        assert(switch(result){
            case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==errors::deadline_kind()}
        });
        assert(retained_bytes(ref e)==0 && instance_bytes(ref e)==0 && seen>=stop);
        i+=1;
    }
    let usize input=checked_id(engine::compile_values_until(ref mut e,
        b"module main;fn i32 main(ref u8[] data){return data[0] as i32;}",true,clock::now()+100000000));
    assert(input==program+1 && engine::release_program(ref mut e,input).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_frame_layout_deadline(){
    var properties::Catalog catalog=properties::empty();
    catalog.count=2;
    let properties::Node scalar=properties::Node{.kind=1,.first=10,.second=0,.extent=0};
    catalog.nodes[0]=scalar;
    catalog.nodes[1]=scalar;
    let u8[16] empty=[0;16];
    let usize deadline=clock::now()+100000000;
    // 100 catalog advances, two class rows, one comparison, 16 slots and two alignment rows.
    // Stop during record inspection, properties, classification and both frame phases.
    let usize[6] stops=[12,52,102,103,111,121];
    var usize i=0;
    while(i<stops.len){
        let usize stop=stops[i];
        unsafe{bc_typed_test_expire_on_read(deadline,stop);};
        let bool expired=switch(frame_layout::retain_until(ref catalog,ref empty,ref empty,2,deadline)){
            case .ok(_):{false}
            case .err(e):{switch(e){case .Deadline:{true}case .Metadata:{false}case .Type:{false}case .Layout:{false}case .Fuel:{false}}}
        };
        assert(expired && unsafe{bc_typed_test_clock_reads()}==stop);
        i+=1;
    }
    unsafe{bc_typed_test_expire_on_read(deadline,122);};
    assert(frame_layout::retain_until(ref catalog,ref empty,ref empty,2,deadline).is_ok);
    assert(unsafe{bc_typed_test_clock_reads()}==121);
    unsafe{bc_typed_test_restore_clock();};
}

fn void expect_compile_timeout(Result<usize,engine::Error> result){
    assert(switch(result){
        case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==errors::deadline_kind()}
    });
}

fn void typed_policy_compile_deadline(ref mut engine::Engine e,usize milliseconds){
    let usize start=100000000;
    let usize deadline=start+milliseconds*10000;
    let ref u8[] guest=b"module main;fn i32 main(){var b=bytes::empty();b=bytes::empty();_ = bytes::push(ref mut b,42);_ = b.copy();_ = bytes::copy(ref b.view()[0..]);_ = b.len();return 42;}";
    let ref u8[] input_guest=b"module main;fn i32 main(ref u8[] data){return data[0] as i32;}";
    let ref u8[] join_guest=b"module main;fn i32 main(){let b=if(false){bytes::empty()}else{let c=bytes::empty();c};_ = b;return 42;}";
    let ref u8[] capture_guest=b"module main;fn i32 main(){let Option<Buffer> a=.none;let b=a;_ = b;return 42;}";
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    assert(checked_id(engine::check_values(e,join_guest))>0);
    let usize join_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_advance_on_read(start,deadline,join_reads);};
    expect_compile_timeout(engine::check_values(e,join_guest));
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    assert(engine::check_values(e,capture_guest).is_ok);
    let usize capture_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_advance_on_read(start,deadline,capture_reads);};
    expect_compile_timeout(engine::check_values(e,capture_guest));
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    assert(checked_id(engine::check_values(e,guest))>0);
    let usize check_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_advance_on_read(start,deadline,check_reads);};
    expect_compile_timeout(engine::check_values(e,guest));
    unsafe{bc_typed_test_advance_on_read(start,deadline,2);};
    expect_compile_timeout(engine::check_value_input(e,input_guest));
    unsafe{bc_typed_test_advance_on_read(start,deadline,2);};
    expect_compile_timeout(engine::compile_value_input(e,input_guest));
    unsafe{bc_typed_test_advance_on_read(start,deadline,2);};
    expect_compile_timeout(engine::compile_values_until(e,guest,false,deadline+10000));
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    expect_compile_timeout(engine::compile_values_until(e,guest,false,deadline-1));
    unsafe{bc_typed_test_restore_clock();};
    let memory::Observation before=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(before.program_bytes==0 && before.program_peak==0 && instance_bytes(e)==0);
    assert(!engine::retain_values(e,verified_value_program()).is_ok);

    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    let usize first=checked_id(engine::compile_values(e,guest));
    let usize compile_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(first==1 && retained_bytes(e)>0 && engine::release_program(e,first).is_ok);
    unsafe{bc_typed_test_advance_on_read(start,deadline,compile_reads);};
    expect_compile_timeout(engine::compile_values(e,guest));
    unsafe{bc_typed_test_restore_clock();};
    assert(retained_bytes(e)==0 && instance_bytes(e)==0);

    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    let usize held=checked_id(engine::compile_values(e,guest));
    unsafe{bc_typed_test_restore_clock();};
    assert(held==first+1);
    let memory::Observation held_usage=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };

    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    assert(checked_id(engine::check_value_input(e,input_guest))>0);
    let usize input_check_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_advance_on_read(start,deadline,input_check_reads);};
    expect_compile_timeout(engine::check_value_input(e,input_guest));

    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    let usize next=checked_id(engine::compile_value_input(e,input_guest));
    let usize input_compile_reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(next==held+1 && engine::release_program(e,next).is_ok);
    let memory::Observation baseline=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(baseline.program_bytes==held_usage.program_bytes && baseline.program_bytes>0);
    unsafe{bc_typed_test_advance_on_read(start,deadline,input_compile_reads);};
    expect_compile_timeout(engine::compile_value_input(e,input_guest));
    unsafe{bc_typed_test_restore_clock();};
    let memory::Observation after=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(after.program_bytes==baseline.program_bytes && after.program_peak==baseline.program_peak);
    assert(after.tracked_bytes==baseline.tracked_bytes && after.compile_source_bytes==0 && instance_bytes(e)==0);
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    let usize retry=checked_id(engine::compile_value_input(e,input_guest));
    unsafe{bc_typed_test_restore_clock();};
    assert(retry==next+1 && engine::release_program(e,retry).is_ok);
    assert(engine::release_program(e,held).is_ok && retained_bytes(e)==0);
}

fn void expect_source_limit(Result<usize,engine::Error> result,usize at){
    assert(switch(result){
        case .ok(_):{false}
        case .err(e):{e.status==8 && e.diagnostic.code.kind==4 && e.diagnostic.code.offset==at}
    });
}

@effects(filesystem)
fn void typed_policy_register_deadline(){
    let policies::Policy policy=switch(config::read_policy(10)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let limits=policies::compile_limits(ref policy);
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] guest=b"module main;fn i32 helper(){return 1;}fn i32 main(){return 1+2;}";
    let usize start=100000000;
    let usize deadline=start+limits.deadline_ms*10000;
    var usize fuel=limits.fuel-guest.len;
    assert(guest.len<=limits.tokens && guest.len<=limits.depth);
    unsafe{bc_typed_test_advance_on_read(deadline-1,deadline-1,1);};
    let values::Program unit=switch(value_source::compile_entry_limited(guest,false,deadline,limits.depth,budget::unlimited(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize lowering=unsafe{bc_typed_test_clock_reads()};
    let ref ir::Program body=ref unit.body;
    assert(body.function_count==2 && body.register_ends[0]-body.register_starts[0]<=limits.registers_per_function);
    assert(body.register_ends[1]-body.register_starts[1]>limits.registers_per_function);
    unsafe{bc_typed_test_advance_on_read(start,deadline-1,2);};
    assert(switch(engine::check_values(ref e,guest)){case .ok(_):{false}case .err(error):{error.status==8}});

    // Two admission reads, then image entry and the first function before the second function expires.
    let usize stop=lowering+5;
    unsafe{bc_typed_test_advance_on_read(start,deadline,stop);};
    expect_compile_timeout(engine::check_values(ref e,guest));
    assert(unsafe{bc_typed_test_clock_reads()}==stop);
    unsafe{bc_typed_test_advance_on_read(start,deadline,stop);};
    expect_compile_timeout(engine::compile_values(ref mut e,guest));
    assert(unsafe{bc_typed_test_clock_reads()}==stop);
    unsafe{bc_typed_test_restore_clock();};
    let memory::Observation usage=switch(engine::program_memory(ref e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(usage.program_bytes==0 && usage.program_peak==0 && instance_bytes(ref e)==0);
    let usize first=checked_id(engine::compile_values(ref mut e,b"module main;fn i32 main(){return 42;}"));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok && engine::destroy(ref mut e).is_ok);
}

@effects(filesystem)
fn void typed_policy_token_limit(){
    let policies::Policy policy=switch(config::read_policy(5)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let usize deadline=100000000+policies::compile_limits(ref policy).deadline_ms*10000;
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] plain=b"module main;fn i32 main(){return (42+0+0);}";
    let ref u8[] over=b"module main;fn i32 main(ref u8[] data){return -42;}";
    expect_source_limit(engine::check_values(ref e,plain),plain.len-1);
    expect_source_limit(engine::compile_values(ref mut e,plain),plain.len-1);
    expect_source_limit(engine::check_value_input(ref e,over),over.len-1);
    expect_source_limit(engine::compile_value_input(ref mut e,over),over.len-1);
    unsafe{bc_typed_test_advance_on_read(100000000,deadline,2);};
    expect_compile_timeout(engine::compile_value_input(ref mut e,over));
    unsafe{bc_typed_test_restore_clock();};
    let memory::Observation usage=switch(engine::program_memory(ref e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(usage.program_bytes==0 && usage.program_peak==0 && instance_bytes(ref e)==0);
    let ref u8[] exact=b"module main; /* ignored */ fn i32 main(ref u8[] data){return 42;}";
    assert(checked_id(engine::check_value_input(ref e,exact))>0);
    let usize saved=checked_id(engine::compile_value_input(ref mut e,exact));
    assert(saved==1 && engine::release_program(ref mut e,saved).is_ok);
    let ref u8[] scalar=b"module main;fn i32 main(){return -(42+0);}";
    assert(checked_id(engine::check_values(ref e,scalar))>0);
    let usize next=checked_id(engine::compile_values(ref mut e,scalar));
    assert(next==saved+1 && engine::release_program(ref mut e,next).is_ok && engine::destroy(ref mut e).is_ok);
}

@effects(filesystem)
fn void typed_policy_depth_limit(){
    let policies::Policy policy=switch(config::read_policy(8)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] over=b"module main;fn i32 main(){if(true){return (((42)));}return 0;}";
    let ref u8[] input_over=b"module main;fn i32 main(ref u8[] data){return (((data[0] as i32)));}";
    let ref u8[] before_open=b"module main;fn i32 main(){if(true){return ((";
    let ref u8[] before_index=b"module main;fn i32 main(ref u8[] data){return (((data";
    expect_source_limit(engine::check_values(ref e,over),before_open.len);
    expect_source_limit(engine::compile_values(ref mut e,over),before_open.len);
    expect_source_limit(engine::check_value_input(ref e,input_over),before_index.len);
    expect_source_limit(engine::compile_value_input(ref mut e,input_over),before_index.len);
    let memory::Observation usage=switch(engine::program_memory(ref e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(usage.program_bytes==0 && usage.program_peak==0);

    let ref u8[] exact=b"module main;fn i32 main(){if(true){return /* {{{{{ */ ((42));}return 0;}";
    let ref u8[] input_exact=b"module main;fn i32 main(ref u8[] data){return ((data[0] as i32));}";
    assert(checked_id(engine::check_values(ref e,exact))>0);
    let usize first=checked_id(engine::compile_values(ref mut e,exact));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok);
    assert(checked_id(engine::check_value_input(ref e,input_exact))>0);
    let usize next=checked_id(engine::compile_value_input(ref mut e,input_exact));
    assert(next==first+1 && engine::release_program(ref mut e,next).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_semantic_depth(ref mut engine::Engine e,ref u8[] exact,ref u8[] over,usize offset){
    expect_source_limit(engine::check_values(e,over),offset);
    expect_source_limit(engine::compile_values(e,over),offset);
    assert(retained_bytes(e)==0);
    assert(checked_id(engine::check_values(e,exact))>0);
    let usize program=checked_id(engine::compile_values(e,exact));
    assert(engine::release_program(e,program).is_ok && retained_bytes(e)==0);
}

@effects(filesystem)
fn void typed_policy_semantic_depth(){
    let policies::Policy policy=switch(config::read_policy(8)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] exact=b"module main;fn i32 main(){return 40|0^0&1;}";
    let ref u8[] over=b"module main;fn i32 main(){return 40|0^0&1+1;}";
    typed_semantic_depth(ref mut e,exact,over,over.len-3);

    let ref u8[] input=b"module main;fn i32 main(ref u8[] data){return data[0] as i32|0^0&1+1;}";
    expect_source_limit(engine::check_value_input(ref e,input),input.len-3);
    expect_source_limit(engine::compile_value_input(ref mut e,input),input.len-3);

    assert(engine::destroy(ref mut e).is_ok);
}

@effects(filesystem)
fn void typed_policy_annotation_depth(){
    let policies::Policy policy=switch(config::read_policy(8)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] return_prefix=b"module main;fn Result<i32,Option<";
    let ref u8[] return_over=b"module main;fn Result<i32,Option<Option<i32>>> probe(){return .ok(42);}fn i32 main(){return 42;}";
    expect_source_limit(engine::check_values(ref e,return_over),return_prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,return_over),return_prefix.len);
    let ref u8[] parameter_prefix=b"module main;fn i32 probe(Option<Option<";
    let ref u8[] parameter_over=b"module main;fn i32 probe(Option<Option<Option<i32>>> arg){_ = arg;return 42;}fn i32 main(){return 42;}";
    expect_source_limit(engine::check_values(ref e,parameter_over),parameter_prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,parameter_over),parameter_prefix.len);
    let ref u8[] local_prefix=b"module main;fn i32 main(){let Option<Option<";
    let ref u8[] local_over=b"module main;fn i32 main(){let Option<Option<Option<i32>>> item=.none;_ = item;return 42;}";
    expect_source_limit(engine::check_values(ref e,local_over),local_prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,local_over),local_prefix.len);

    let ref u8[] exact=b"module main;fn Result<i32,Option<i32>> probe(Option<Option<i32>> arg){_ = arg;return .ok(42);}fn i32 main(){let Option<Option<i32>> item=.none;_ = item;return 42;}";
    assert(retained_bytes(ref e)==0 && checked_id(engine::check_values(ref e,exact))>0);
    let usize first=checked_id(engine::compile_values(ref mut e,exact));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok && engine::destroy(ref mut e).is_ok);
}

@effects(filesystem)
fn void typed_policy_leaf_depth(){
    let policies::Policy policy=switch(config::read_policy(9)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] array_prefix=b"module main;fn i32 probe(i32";
    let ref u8[] array_over=b"module main;fn i32 probe(i32[1] arg){_ = arg;return 42;}fn i32 main(){return 42;}";
    expect_source_limit(engine::check_values(ref e,array_over),array_prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,array_over),array_prefix.len);
    let ref u8[] input_prefix=b"module main;fn i32 main(";
    let ref u8[] input_over=b"module main;fn i32 main(ref u8[] data){return 42;}";
    expect_source_limit(engine::check_value_input(ref e,input_over),input_prefix.len);
    expect_source_limit(engine::compile_value_input(ref mut e,input_over),input_prefix.len);
    let ref u8[] view_prefix=b"module main;fn i32 main(){let ";
    let ref u8[] view_over=b"module main;fn i32 main(){let ref u8[] data=b\x22x\x22;return 42;}";
    expect_source_limit(engine::check_values(ref e,view_over),view_prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,view_over),view_prefix.len);
    let ref u8[] exact=b"module main;fn i32 main(){let i32 scalar=42;return scalar;}";
    assert(retained_bytes(ref e)==0 && checked_id(engine::check_values(ref e,exact))>0);
    let usize first=checked_id(engine::compile_values(ref mut e,exact));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok && engine::destroy(ref mut e).is_ok);
}

@effects(filesystem)
fn void typed_policy_record_depth(){
    let policies::Policy policy=switch(config::read_policy(8)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] prefix=b"module main;struct Leaf{i32 x;}struct Pair{Leaf leaf;}struct Tree{Pair pair;}struct ";
    let ref u8[] over=b"module main;struct Leaf{i32 x;}struct Pair{Leaf leaf;}struct Tree{Pair pair;}struct Outer{Tree tree;}fn i32 main(){return 42;}";
    expect_source_limit(engine::check_values(ref e,over),prefix.len);
    expect_source_limit(engine::compile_values(ref mut e,over),prefix.len);
    let ref u8[] forward_prefix=b"module main;struct ";
    let ref u8[] forward=b"module main;struct Outer{Tree tree;}struct Tree{Pair pair;}struct Pair{Leaf leaf;}struct Leaf{i32 x;}fn i32 main(ref u8[] data){return 42;}";
    expect_source_limit(engine::check_value_input(ref e,forward),forward_prefix.len);
    expect_source_limit(engine::compile_value_input(ref mut e,forward),forward_prefix.len);
    assert(retained_bytes(ref e)==0);

    let ref u8[] exact=b"module main;struct Tree{Pair pair;}struct Pair{Leaf leaf;}struct Leaf{i32 x;}fn i32 main(){return 42;}";
    assert(checked_id(engine::check_values(ref e,exact))>0);
    let usize first=checked_id(engine::compile_values(ref mut e,exact));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void expect_type_limit(Result<usize,engine::Error> result){
    assert(switch(result){case .ok(_):{false}case .err(e):{e.status==8}});
}

@effects(filesystem)
fn void typed_policy_type_limit(){
    let policies::Policy policy=switch(config::read_policy(6)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] input_over=b"module main;fn i32 main(ref u8[] data){return data[0] as i32;}";
    expect_type_limit(engine::check_values(ref e,value_guest()));
    expect_type_limit(engine::compile_values(ref mut e,value_guest()));
    expect_type_limit(engine::check_value_input(ref e,input_over));
    expect_type_limit(engine::compile_value_input(ref mut e,input_over));
    let memory::Observation usage=switch(engine::program_memory(ref e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(usage.program_bytes==0 && usage.program_peak==0 && instance_bytes(ref e)==0);

    let ref u8[] input_exact=b"module main;fn i32 main(ref u8[] data){return 42;}";
    assert(checked_id(engine::check_value_input(ref e,input_exact))>0);
    let usize first=checked_id(engine::compile_value_input(ref mut e,input_exact));
    assert(first==1 && engine::release_program(ref mut e,first).is_ok);
    let ref u8[] exact=b"module main;fn i32 main(){let b=bytes::empty();let Option<i32> a=.some(1);let Option<i32> c=.some(2);return 42;}";
    assert(checked_id(engine::check_values(ref e,exact))>0);
    let usize next=checked_id(engine::compile_values(ref mut e,exact));
    assert(next==first+1 && engine::release_program(ref mut e,next).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void expect_compile_fuel_limit(Result<usize,engine::Error> result){
    assert(switch(result){case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==4}});
}

fn ref u8[] returned_view_guest(){
    return b"module main;fn ref u8[] same(ref u8[] p){return ref p;}fn i32 main(ref u8[] data){let ref u8[] v=same(ref data);return v[0] as i32;}";
}

fn void typed_nested_lowering_fuel(){
    let ref u8[] guest=b"module main;fn i32 main(){if(true){return (20+22);}return 0;}";
    let usize allowance=10000000;
    var usize remaining=allowance;
    assert(value_source::compile_entry_metered(guest,false,0,ref mut remaining).is_ok);
    let usize cost=allowance-remaining;
    var usize exact=cost;
    assert(value_source::compile_entry_metered(guest,false,0,ref mut exact).is_ok && exact==0);
    // Subtract the lexer visits after the nested expression, including the
    // outer return's advisory scan, to end one unit short of a nested batch.
    let ref u8[] tail=b";}return 0;}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(tail,ref mut cursor).is_ok);
    var usize tail_fuel=budget::limit();
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut tail_fuel).is_ok);
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut tail_fuel).is_ok);
    assert(context::condition_has_block(tail,ref cursor,0,ref mut tail_fuel).is_ok);
    var lexer::State look=cursor;
    assert(lexer::next_metered(tail,ref mut look,0,ref mut tail_fuel).is_ok);
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut tail_fuel).is_ok);
    assert(value_source::binary_after_control(tail,ref cursor,1,255,0,ref mut tail_fuel).is_ok);
    assert(context::postfix_receiver(tail,ref cursor,0,ref mut tail_fuel).is_ok);
    assert(value_source::postfix_arguments_after_control(tail,ref cursor,0,ref mut tail_fuel).is_ok);
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut tail_fuel).is_ok);
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut tail_fuel).is_ok);
    // The final i32 literal also visits its existing catalog row.
    // Restore the if entry, then select its only continuing arm.
    let usize selection=2*(scope_cleanup_fuel(0,0)-33)+16+2*81;
    var usize offered=cost-(budget::limit()-tail_fuel)-2*selection-163-function_finish_fuel()-5;
    while(offered>=budget::limit()){
        var usize inside=offered;
        let errors::Error stopped=switch(value_source::compile_entry_metered(guest,false,0,ref mut inside)){
            case .ok(_):{assert(false);return;}case .err(e):{e}
        };
        assert(stopped.kind==4);
        if(stopped.offset>=35 && stopped.offset<50 && inside==budget::limit()-1){return;}
        offered-=budget::limit();
    }
    assert(false);
}

// A closing scope visits each departing name twice during preflight and
// reserves one publication unit per name and emitted CLOSE or DROP.
fn usize scope_cleanup_fuel(usize names,usize operations){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    var usize fuel=budget::limit();
    assert(bindings::leave_scope_with_budget(ref mut unit,ref mut state,0,0,0,ref mut fuel).is_ok);
    return budget::limit()-fuel+3*names+operations;
}

fn void typed_scope_cleanup_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    unit.catalog.count=1;
    unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
    var bindings::State state=bindings::empty();
    let ref u8[] names=b"owner window";
    let usize reg=switch(ir::integer(ref mut unit.body,0,12,0)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,0).is_ok);
    assert(bindings::declare(ref unit,ref mut state,names,0,5,0,0).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,reg,reg,0).is_ok);
    assert(bindings::declare_view(ref unit,ref mut state,names,6,12,0,false).is_ok);
    let usize before=unit.body.count;

    let usize exact=scope_cleanup_fuel(2,2);
    var usize fuel=exact-1;
    assert(switch(bindings::leave_scope_with_budget(ref mut unit,ref mut state,0,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==3 && unit.body.count==before && state.names.count==2 && state.live==1 && state.views.origins[0]!=0);

    let usize deadline=100000000;
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,exact-4);};
    let bool expired=switch(bindings::leave_scope_with_budget(ref mut unit,ref mut state,0,19,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==5 && unit.body.count==before && state.names.count==2 && state.live==1 && state.views.origins[0]!=0);

    fuel=exact;
    assert(bindings::leave_scope_with_budget(ref mut unit,ref mut state,0,19,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+2 && state.names.count==0 && state.live==0 && state.views.origins[0]==0);
    assert(unit.body.code[before*8]==109 && unit.body.code[(before+1)*8]==90);
}

fn void typed_function_exit_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    unit.catalog.count=1;
    unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
    var bindings::State state=bindings::empty();
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,0).is_ok);
    assert(bindings::declare(ref unit,ref mut state,b"owner",0,5,0,0).is_ok);

    let usize exact=5*budget::limit();
    var usize fuel=budget::limit()-1;
    assert(switch(propagation::finish_function_with_budget(ref mut unit,ref mut state,16,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(unit.body.count==1 && state.live==1 && state.names.count==1);

    let usize deadline=100000000;
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,4);};
    let bool expired=switch(propagation::finish_function_with_budget(ref mut unit,ref mut state,16,19,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==2*budget::limit() && unit.body.count==1 && state.live==1 && state.names.count==1);

    fuel=exact;
    assert(propagation::finish_function_with_budget(ref mut unit,ref mut state,16,19,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==2 && unit.body.code[8]==90 && state.live==0 && state.names.count==0);
}

fn void typed_return_emission_budget(){
    var ir::Program body=ir::empty();
    let usize at=19;
    let usize deadline=100000000;
    var usize fuel=0;
    assert(switch(propagation::emit_return_with_budget(ref mut body,82,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(body.count==0 && body.code[0]==0 && fuel==0);

    fuel=1;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let Result<usize,errors::Error> stopped=propagation::emit_return_with_budget(ref mut body,82,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(stopped){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(body.count==0 && body.code[0]==0 && fuel==1);

    assert(propagation::emit_return_with_budget(ref mut body,82,0,at,0,ref mut fuel).is_ok);
    assert(body.count==1 && body.code[0]==82 && fuel==0);
}

fn void typed_propagation_patch_budget(){
    let usize at=50;
    let usize deadline=100000000;
    let usize allowance=1000000;
    let usize release_cost=1+2*81;
    var usize exact=0;
    var usize reads=0;
    var usize mode=0;
    while(mode<4){
        var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
            .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
        unit.body.function_count=1;
        unit.catalog.count=2;
        unit.catalog.nodes[0]=properties::Node{.kind=1,.first=1,.second=0,.extent=0};
        unit.catalog.nodes[1]=properties::Node{.kind=5,.first=0,.second=0,.extent=0};
        var bindings::State state=bindings::empty();
        var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
        assert(bindings::allocate(ref mut unit,ref mut state,1,at).is_ok);
        unit.results[0]=1;
        let usize subject=switch(value_ops::tag(ref mut unit,ref mut state,1,16,0,at)){
            case .ok(v):{v}case .err(_):{assert(false);return;}
        };
        let usize before=unit.body.count;

        var branches::Meter meter=branches::meter(0,0,budget::unlimited(),if(mode==0){allowance}else if(mode==1){exact-release_cost-1}else{exact});
        let usize limit=if(mode==0 || mode==2){deadline}else{0};
        if(limit!=0){unsafe{bc_typed_test_expire_on_read(deadline,if(mode==0){allowance}else{reads-1});};}
        let Result<propagation::Expanded,errors::Error> result=propagation::lower_with_budget(
            ref mut unit,ref mut state,ref mut paths,subject,1,at,limit,budget::unlimited(),ref mut meter);
        if(mode==0){reads=unsafe{bc_typed_test_clock_reads()};exact=allowance-meter.fuel;}
        if(limit!=0){unsafe{bc_typed_test_restore_clock();};}
        assert(branches::mark(ref paths)==0);
        var usize jump=before;
        while(jump<unit.body.count && unit.body.code[jump*8]!=19){jump+=1;}
        assert(jump<unit.body.count && unit.body.code[(unit.body.count-1)*8]==25);
        if(mode==0 || mode==3){
            assert(result.is_ok && unit.body.code[jump*8+2] as usize==unit.body.count);
            if(mode==3){assert(meter.fuel==0);}
        }else{
            assert(switch(result){case .ok(_):{false}case .err(e):{
                if(mode==1){e.kind==4 && e.offset==at}else{e.kind==errors::deadline_kind()}
            }});
            assert(unit.body.code[jump*8+2]==0 && meter.fuel==if(mode==1){0}else{release_cost+1});
        }
        mode+=1;
    }
}

fn void typed_propagation_exit(){
    let ref u8[] guest=b"module main;fn Result<u8,u8> fail(){return .err(1);}fn Result<usize,u8> f(){var b=bytes::empty();_ = bytes::push(ref mut b,fail()?);return .ok(0);}fn i32 main(){switch(f()){case .ok(_):{return 0;}case .err(e):{if(e==1){return 42;}return 0;}}}";
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize id=checked_id(engine::compile_values(ref mut e,guest));
    let usize instance=checked_id(engine::create_instance(ref mut e,id,4000000));
    assert(checked_event(engine::prepare_value_instance(ref mut e,instance,1048576)).kind==4);
    let engine::Event result=finish_typed_step(ref mut e,instance,128);
    assert(result.kind==1 && result.value==42 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,instance).is_ok && engine::release_program(ref mut e,id).is_ok);
    assert(retained_bytes(ref e)==0 && engine::destroy(ref mut e).is_ok);
}

// The final function scans 16 views and checks the budget before both the
// scan and the function-end write.
fn usize function_finish_fuel(){return 18;}

fn void typed_statement_terminator_fuel(ref u8[] guest,usize terminator,usize exit_cost){
    let usize allowance=10000000;
    var usize remaining=allowance;
    assert(value_source::compile_entry_metered(guest,false,0,ref mut remaining).is_ok);
    let usize cost=allowance-remaining;
    var usize exact=cost;
    assert(value_source::compile_entry_metered(guest,false,0,ref mut exact).is_ok && exact==0);

    // Remove the subsequent scope cleanup and whole metadata batches until
    // the lexer falls one unit short while leaving the terminator.
    var usize offered=cost-exit_cost-function_finish_fuel()-1;
    while(offered>=budget::limit()){
        var usize short=offered;
        let errors::Error stopped=switch(value_source::compile_entry_metered(guest,false,0,ref mut short)){
            case .ok(_):{assert(false);return;}case .err(e):{e}
        };
        assert(stopped.kind==4);
        if(stopped.offset==terminator && short==0){return;}
        offered-=budget::limit();
    }
    assert(false);
}

fn void typed_statement_fuel(){
    let ref u8[] declaration=b"module main;fn i32 main(){return 42;}fn void helper(){let local=42; /* counted trivia */ }";
    let ref u8[] scalar=b"module main;fn i32 main(){return 42;}fn void helper(){var local=40;local+=2; /* counted trivia */ }";
    let ref u8[] view=b"module main;fn i32 main(){return 42;}fn void helper(){let b=bytes::empty();var ref u8[] r=bytes::view(ref b);r=bytes::view(ref b); /* counted trivia */ }";
    let ref u8[] tail=b"; /* counted trivia */ }";
    typed_statement_terminator_fuel(declaration,declaration.len-tail.len,scope_cleanup_fuel(1,0)+1);
    typed_statement_terminator_fuel(scalar,scalar.len-tail.len,scope_cleanup_fuel(1,0)+1);
    // Assignment captures the temporary view after consuming the semicolon.
    // The empty cleanup adds 32 root visits and one publication checkpoint to the same proof.
    let usize capture_proof=scope_cleanup_fuel(0,0)-33;
    // The lexical proof visits the header, 16 roots, two names and both end markers.
    let usize lexical_proof=2+17+2+1;
    // Rebinding with the same named root has no departing owner or loop carrier.
    let usize replacement=capture_proof+2+2*16+1+2*65+1+2*16;
    typed_statement_terminator_fuel(view,view.len-tail.len,scope_cleanup_fuel(2,2)+capture_proof+lexical_proof+replacement+1);
    let ref u8[] returned=b"module main;fn i32 main(){return 42; /* counted trivia */ }";
    let ref u8[] discarded=b"module main;fn i32 main(){return 42;}fn void helper(){_ = 42; /* counted trivia */ }";
    typed_statement_terminator_fuel(returned,returned.len-tail.len,1);
    typed_statement_terminator_fuel(discarded,discarded.len-tail.len,scope_cleanup_fuel(0,0)+1);
}

fn usize exact_typed_lowering_fuel(ref u8[] guest,bool input){
    let usize allowance=10000000;var usize remaining=allowance;
    assert(value_source::compile_entry_metered(guest,input,0,ref mut remaining).is_ok);
    let usize cost=allowance-remaining;
    var usize exact=cost;
    assert(value_source::compile_entry_metered(guest,input,0,ref mut exact).is_ok && exact==0);
    return cost;
}

fn void expect_typed_lexer_fuel_limit(ref u8[] guest,bool input,usize at,usize suffix){
    var usize offered=exact_typed_lowering_fuel(guest,input)-suffix-function_finish_fuel()-1;
    while(offered>=budget::limit()){
        var usize short=offered;
        let errors::Error error=switch(value_source::compile_entry_metered(guest,input,0,ref mut short)){
            case .ok(_):{assert(false);return;}case .err(e):{e}
        };
        if(error.kind==4 && error.offset==at && short==0){return;}
        offered-=budget::limit();
    }
    assert(false);
}

fn void typed_terminal_call_budget(ref u8[] guest,bool input,usize result_lookup){
    let ref u8[] tail=b") /* trivia after call */ ;}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(tail,ref mut cursor).is_ok && lexer::next(tail,ref mut cursor).is_ok);
    var usize fuel=4096;
    assert(lexer::punctuation_metered(tail,ref mut cursor,59,0,ref mut fuel).is_ok);
    expect_typed_lexer_fuel_limit(guest,input,guest.len-tail.len,4096-fuel+result_lookup);
}

fn void typed_terminal_binary_budget(){
    let ref u8[] guest=b"module main;fn i32 main(){return (if(true){return 42;}else{return 0;})+ /* trivia after operator */ 1;}";
    let ref u8[] tail=b"+ /* trivia after operator */ 1;}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(tail,ref mut cursor).is_ok && lexer::next(tail,ref mut cursor).is_ok);
    var usize fuel=4096;
    assert(value_source::binary_after_control(tail,ref cursor,1,9,0,ref mut fuel).is_ok);
    assert(value_source::binary_after_control(tail,ref cursor,10,255,0,ref mut fuel).is_ok);
    assert(context::postfix_receiver(tail,ref cursor,0,ref mut fuel).is_ok);
    assert(value_source::postfix_arguments_after_control(tail,ref cursor,0,ref mut fuel).is_ok);
    assert(lexer::next_metered(tail,ref mut cursor,0,ref mut fuel).is_ok);
    assert(lexer::punctuation_metered(tail,ref mut cursor,59,0,ref mut fuel).is_ok);
    expect_typed_lexer_fuel_limit(guest,false,guest.len-tail.len,4096-fuel+1);
}

fn void typed_primary_budget(){
    let ref u8[] literal=b"module main;fn i32 main(){return 42 /* trivia after operand */ ;}";
    let ref u8[] name=b"module main;fn i32 main(){let n=42;return n /* trivia after operand */ ;}";
    let ref u8[] tail=b" /* trivia after operand */ ;}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(tail,ref mut cursor).is_ok);
    var usize fuel=budget::limit();
    assert(lexer::punctuation_metered(tail,ref mut cursor,59,0,ref mut fuel).is_ok);
    let usize suffix=budget::limit()-fuel;
    expect_typed_lexer_fuel_limit(literal,false,literal.len-tail.len-2,suffix+1);
    expect_typed_lexer_fuel_limit(name,false,name.len-tail.len-1,suffix+4);
}

fn void typed_name_budget(){
    let ref u8[] spelling=b"abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz";
    let ref u8[] source=b"x abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz";
    let usize end=2+spelling.len;
    let usize query=end+1;
    var locals::Table table=locals::empty();
    assert(locals::declare(ref mut table,0,1,0,false).is_ok);
    assert(locals::declare(ref mut table,2,end,1,false).is_ok);
    var signatures::Table functions=signatures::empty();
    functions.count=2;functions.begins[0]=0;functions.ends[0]=1;
    functions.begins[1]=2;functions.ends[1]=end;

    var usize fuel=4;
    assert(switch(names::local_metered(source,ref table,query,source.len,0,ref mut fuel)){
        case .ok(row):{row==1}case .err(_):{false}
    } && fuel==0);
    fuel=4;
    assert(switch(names::target_metered(source,ref functions,query,source.len,0,ref mut fuel)){
        case .ok(row):{row==1}case .err(_):{false}
    } && fuel==0);
    fuel=3;
    assert(switch(names::local_metered(source,ref table,query,source.len,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==query}
    } && fuel==0);
    fuel=3;
    assert(switch(names::target_metered(source,ref functions,query,source.len,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==query}
    } && fuel==0);

    let usize deadline=100000000;
    fuel=4;
    unsafe{bc_typed_test_expire_on_read(deadline,4);};
    let bool expired=switch(names::target_metered(source,ref functions,query,source.len,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==1);
}

fn void typed_binding_name_budget(){
    // Names differ in the second 64-byte chunk. One active scalar participates
    // in the same namespace as the Buffer being declared.
    let ref u8[] source=b"abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmn abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmz";
    let usize width=66;let usize start=width+1;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;unit.catalog.count=1;
    unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
    var bindings::State state=bindings::empty();
    assert(locals::declare(ref mut state.names,0,width,0,false).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,start).is_ok);

    var usize fuel=5;
    assert(switch(bindings::declare_with_budget(ref unit,ref mut state,source,start,source.len,0,0,true,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==start}
    });
    assert(fuel==0 && state.names.count==1 && state.bindings[1]==0);

    let usize deadline=100000000;fuel=6;
    unsafe{bc_typed_test_expire_on_read(deadline,5);};
    let bool expired=switch(bindings::declare_with_budget(ref unit,ref mut state,source,start,source.len,0,0,true,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==2 && state.names.count==1 && state.bindings[1]==0);

    fuel=6;
    assert(bindings::declare_with_budget(ref unit,ref mut state,source,start,source.len,0,0,true,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.names.count==2 && state.names.mutable[1] && state.bindings[1]==1);
}

fn void typed_function_finish_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    assert(ir::literal(ref mut unit.body,42,at).is_ok);
    assert(ir::emit(ref mut unit.body,8,0,0,at).is_ok);
    let bindings::State state=bindings::empty();
    let usize exact=function_finish_fuel();
    var usize fuel=exact-1;
    assert(switch(formals::finish_with_budget(ref mut unit,ref state,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.ends[0]==0 && unit.body.register_ends[0]==0);

    var usize stop=1;
    while(stop<=2){
        fuel=exact;
        unsafe{bc_typed_test_expire_on_read(deadline,stop);};
        let bool expired=switch(formals::finish_with_budget(ref mut unit,ref state,0,at,deadline,ref mut fuel)){
            case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
        };
        unsafe{bc_typed_test_restore_clock();};
        assert(expired && fuel==exact-(stop-1)*17);
        assert(unit.body.ends[0]==0 && unit.body.register_ends[0]==0);
        stop+=1;
    }

    fuel=exact;
    assert(formals::finish_with_budget(ref mut unit,ref state,0,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.ends[0]==2 && unit.body.register_ends[0]==1);
}

fn void typed_result_enforcement_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    var usize fuel=budget::limit();
    assert(bindings::authenticate_with_budget(ref unit,ref state,at,0,ref mut fuel).is_ok);
    let usize proof=budget::limit()-fuel;
    let usize exact=proof+1;

    fuel=proof;
    assert(switch(bindings::enable_results_with_budget(ref unit,ref mut state,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && !state.enforce_results && state.pending==0);

    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,exact);};
    let bool expired=switch(bindings::enable_results_with_budget(ref unit,ref mut state,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==1 && !state.enforce_results && state.pending==0);

    fuel=exact;
    assert(bindings::enable_results_with_budget(ref unit,ref mut state,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.enforce_results && state.pending==0);
}

fn void typed_function_entry_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=2;
    var bindings::State state=bindings::empty();
    var usize fuel=budget::limit();
    assert(bindings::authenticate_with_budget(ref unit,ref state,at,0,ref mut fuel).is_ok);
    let usize auth=budget::limit()-fuel;
    let usize exact=auth+17+81;

    fuel=exact-1;
    assert(switch(bindings::enter_function_with_budget(ref unit,ref mut state,1,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==79 && state.names.function==0 && state.views.function==0);

    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+2);};
    let bool expired=switch(bindings::enter_function_with_budget(ref unit,ref mut state,1,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==81 && state.names.function==0 && state.views.function==0);

    fuel=exact;
    assert(bindings::enter_function_with_budget(ref unit,ref mut state,1,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.names.function==1 && state.views.function==1);
}

fn void typed_parameter_name_budget(){
    let ref u8[] source=b"module main;fn i32 pair(i32 abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmn,i32 abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmz){return 42;}fn i32 main(){return 42;}";
    var properties::Catalog catalog=properties::empty();
    let signatures::Table table=switch(signatures::scan_values(source,ref mut catalog)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let formals::Plan plan=switch(formals::prepare(ref catalog,ref table)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=catalog,
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=table.count;unit.body.entry=table.entry;
    unit.body.return_types[0]=1;unit.body.return_types[1]=1;
    var bindings::State state=bindings::empty();

    // Two spelling chunks per name, then one row, two comparison chunks
    // and the final row check for the unequal pair.
    let usize proof=34*1024+66*16;
    let usize lookup=3;
    var usize fuel=proof+lookup+7;
    let usize at=table.param_begins[1];
    assert(switch(formals::begin_with_budget(ref mut unit,ref mut state,source,ref table,ref plan,0,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && state.names.count==0 && unit.body.registers==0 && unit.body.arities[0]==0);

    let usize deadline=100000000;
    fuel=proof+lookup+8;
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let bool proof_expired=switch(formals::begin_with_budget(ref mut unit,ref mut state,source,ref table,ref plan,0,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(proof_expired && fuel==proof+lookup+8-16-1024);
    assert(state.names.count==0 && unit.body.registers==0 && unit.body.arities[0]==0);

    fuel=proof+lookup+8;
    // After the 100 proof advances and return lookup, stop at the first parameter lookup.
    unsafe{bc_typed_test_expire_on_read(deadline,102);};
    let bool lookup_expired=switch(formals::begin_with_budget(ref mut unit,ref mut state,source,ref table,ref plan,0,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(lookup_expired && fuel==10 && state.names.count==0 && unit.body.registers==0);

    fuel=proof+lookup+8;
    unsafe{bc_typed_test_expire_on_read(deadline,110);};
    let bool expired=switch(formals::begin_with_budget(ref mut unit,ref mut state,source,ref table,ref plan,0,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==2 && state.names.count==0 && unit.body.registers==0 && unit.body.arities[0]==0);

    var usize entry_fuel=budget::limit();
    assert(bindings::enter_function_with_budget(ref unit,ref mut state,0,at,0,ref mut entry_fuel).is_ok);
    fuel=proof+lookup+8+budget::limit()-entry_fuel+2;
    assert(formals::begin_with_budget(ref mut unit,ref mut state,source,ref table,ref plan,0,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.names.count==2 && unit.body.registers==2 && unit.body.arities[0]==2);
}

fn void typed_property_budget(){
    let ref u8[] length=b"module main;fn i32 main(){return 42;}fn void helper(ref u8[] data){_ = data.len /* trivia after property */ ;}";
    let ref u8[] predicate=b"module main;fn i32 main(){return 42;}fn void helper(){let Option<i32> n=.none;_ = n.is_none /* trivia after property */ ;}";
    let ref u8[] tail=b" /* trivia after property */ ;}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(tail,ref mut cursor).is_ok);
    var usize fuel=budget::limit();
    assert(lexer::punctuation_metered(tail,ref mut cursor,59,0,ref mut fuel).is_ok);
    let usize suffix=budget::limit()-fuel;
    // Length adds a type after i32. Predicate adds one after i32 and Option<i32>.
    let usize proof=34*1024+66*16;
    expect_typed_lexer_fuel_limit(length,false,length.len-tail.len-3,suffix+scope_cleanup_fuel(0,0)+1+proof+3+144+1);
    // TAG_TEST authenticates the ledger and proves the catalog before emission.
    let usize tag_test=scope_cleanup_fuel(0,0)-33+proof+1;
    expect_typed_lexer_fuel_limit(predicate,false,predicate.len-tail.len-7,
        suffix+scope_cleanup_fuel(1,1)+proof+4+tag_test+1);
}

fn void typed_block_lookahead_budget(){
    let ref u8[] source=b"flag /* counted trivia */ && if(true){42}else{0}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(source,ref mut cursor).is_ok);
    let usize start=cursor.cursor;
    let usize allowance=4096;var usize remaining=allowance;
    let usize deadline=100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let Result<bool,errors::Error> result=context::condition_has_block(source,ref cursor,deadline,ref mut remaining);
    let usize checkpoints=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(result){case .ok(found):{found}case .err(_):{false}});
    let usize cost=allowance-remaining;
    assert(cost>0 && checkpoints>0 && cursor.begin==0 && cursor.cursor==start);

    var usize short=cost-1;
    assert(switch(context::condition_has_block(source,ref cursor,0,ref mut short)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(short==0 && cursor.begin==0 && cursor.cursor==start);

    var usize exact=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints);};
    let Result<bool,errors::Error> expired=context::condition_has_block(source,ref cursor,deadline,ref mut exact);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(exact==0 && cursor.begin==0 && cursor.cursor==start);
    exact=cost;
    assert(switch(context::condition_has_block(source,ref cursor,0,ref mut exact)){
        case .ok(found):{found}case .err(_):{false}
    });
    assert(exact==0 && cursor.cursor==start);

    // A lexical error still belongs to actual lowering.
    let ref u8[] malformed=b"flag @";
    remaining=allowance;
    assert(switch(context::condition_has_block(malformed,ref cursor,0,ref mut remaining)){
        case .ok(found):{!found}case .err(_):{false}
    });
    assert(remaining<allowance && cursor.cursor==start);
}

fn Result<bool,errors::Error> typed_lookahead(ref u8[] source,ref lexer::State start,u8 mode,
    usize deadline,ref mut usize fuel){
    if(mode==0){return context::postfix_receiver(source,start,deadline,fuel);}
    if(mode==1){return context::tail_control(source,start,deadline,fuel);}
    if(mode==2){return context::tail_expression(source,start,deadline,fuel);}
    if(mode==3){return value_source::postfix_arguments_after_control(source,start,deadline,fuel);}
    if(mode==4){return value_source::operand_after_control(source,start,false,deadline,fuel);}
    if(mode==5){return value_source::operand_after_control(source,start,true,deadline,fuel);}
    if(mode==6){return value_source::binary_after_control(source,start,1,255,deadline,fuel);}
    return view_source::range_ahead(source,start,deadline,fuel);
}

fn void typed_expression_lookahead_budget(ref u8[] source,u8 mode){
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(source,ref mut cursor).is_ok);
    let usize start=cursor.cursor;
    let usize allowance=4096;var usize remaining=allowance;
    let usize deadline=100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let Result<bool,errors::Error> found=typed_lookahead(source,ref cursor,mode,deadline,ref mut remaining);
    let usize checkpoints=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(found){case .ok(v):{v}case .err(_):{false}});
    let usize cost=allowance-remaining;
    assert(cost>1 && checkpoints>1);

    var usize fuel=cost-1;
    assert(switch(typed_lookahead(source,ref cursor,mode,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(fuel==0 && cursor.begin==0 && cursor.cursor==start);

    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints);};
    let Result<bool,errors::Error> expired=typed_lookahead(source,ref cursor,mode,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(cursor.begin==0 && cursor.cursor==start);

    fuel=cost;
    assert(switch(typed_lookahead(source,ref cursor,mode,0,ref mut fuel)){
        case .ok(v):{v}case .err(_):{false}
    });
    assert(fuel==0 && cursor.begin==0 && cursor.cursor==start);
}

fn void typed_expression_lookaheads(){
    typed_expression_lookahead_budget(b"(x /* counted trivia */).is_ok;",0);
    typed_expression_lookahead_budget(b"if(true){42}else{/* counted trivia */ 0}}",1);
    typed_expression_lookahead_budget(b"foo(/* counted trivia */ 1) }",2);
    typed_expression_lookahead_budget(b"(if(true){return 42;}else{return 0;}) /* trivia */ [i]",3);
    typed_expression_lookahead_budget(b"(if(true){return 42;}else{return 0;}) /* trivia */ .read(i)",3);
    typed_expression_lookahead_budget(b"(if(true){return 42;}else{return 0;}) .. /* trivia */ i]",4);
    typed_expression_lookahead_budget(b"(if(true){return 42;}else{return 0;}) /* trivia */ , i)",5);
    typed_expression_lookahead_budget(b"(if(true){return 42;}else{return 0;}) /* trivia */ + i",6);
    typed_expression_lookahead_budget(b". /* trivia between range dots ......................................... */ .",7);

    // Defer a lexical error to the parser but continue to debit lookahead.
    let ref u8[] malformed=b"x . /* trivia */ @";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(malformed,ref mut cursor).is_ok);
    var u8 mode=3;
    while(mode<=6){
        var usize fuel=4096;
        assert(switch(typed_lookahead(malformed,ref cursor,mode,0,ref mut fuel)){
            case .ok(v):{!v}case .err(_):{false}
        });
        assert(fuel<4096 && cursor.begin==0 && cursor.cursor==1);
        mode+=1;
    }

    var bytes::Buffer large=bytes::empty();
    assert(bytes::append(ref mut large,b"x /*").is_ok);
    let u8[256] padding=[32;256];var usize i=0;
    while(i<16){assert(bytes::append(ref mut large,ref padding).is_ok);i+=1;}
    assert(bytes::append(ref mut large,b"*/.len;").is_ok);
    typed_expression_lookahead_budget(bytes::view(ref large),0);
}

fn void typed_boolean_compile_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    let usize left=switch(ir::boolean(ref mut unit.body,true,at)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var bindings::State state=bindings::empty();
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),2);
    assert(switch(boolean::begin_with_budget(ref mut unit,ref state,ref mut paths,132,left,at,0,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(meter.fuel==2 && unit.body.registers==1 && unit.body.count==1 && branches::mark(ref paths)==0);

    meter.fuel=3+164;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let Result<boolean::Pending,errors::Error> stopped=boolean::begin_with_budget(
        ref mut unit,ref state,ref mut paths,132,left,at,deadline,budget::unlimited(),ref mut meter);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(stopped){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(meter.fuel==3+164 && unit.body.registers==1 && unit.body.count==1 && branches::mark(ref paths)==0);

    let boolean::Pending pending=switch(boolean::begin_with_budget(ref mut unit,ref state,ref mut paths,132,left,at,0,budget::unlimited(),ref mut meter)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(meter.fuel==0 && unit.body.registers==2 && unit.body.count==3 && branches::mark(ref paths)==1);
    assert(unit.body.code[8]==18 && unit.body.code[16]==20);

    var loops::State flow=loops::empty();
    meter.fuel=1;
    assert(switch(boolean::finish(ref mut unit,ref mut state,ref mut paths,ref mut flow,pending,left,at,0,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(meter.fuel==1 && unit.body.count==3 && branches::mark(ref paths)==1);
}

fn void typed_boolean_execution(){
    let ref u8[] guest=b"module main;fn i32 main(){var n=0;let c=true || if(true){n+=1;return 0;}else{return 0;};if(c && n==0){return 42;}return 0;}";
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize id=checked_id(engine::compile_values(ref mut e,guest));
    let usize instance=checked_id(engine::create_instance(ref mut e,id,4000000));
    assert(checked_event(engine::prepare_value_instance(ref mut e,instance,1048576)).kind==4);
    let engine::Event result=finish_typed_step(ref mut e,instance,128);
    assert(result.kind==1 && result.value==42 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,instance).is_ok && engine::release_program(ref mut e,id).is_ok);
    assert(retained_bytes(ref e)==0 && engine::destroy(ref mut e).is_ok);
}

fn void typed_branch_compile_budget(){
    let ref u8[] conditional=b"module main;fn i32 main(){if(true){return 42;}else{return 0;} /* counted trivia */ }";
    let ref u8[] selection=b"module main;fn i32 main(){switch(.some(1)){case .some(n):{return n+41;}case .none:{return 0;}} /* counted trivia */ }";
    let ref u8[] tail=b"} /* counted trivia */ }";
    typed_statement_terminator_fuel(conditional,conditional.len-tail.len,0);
    // The closing switch emits the failure instruction and patches the final CASE.
    typed_statement_terminator_fuel(selection,selection.len-tail.len,2);

    let ref u8[] terminal=b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .none:{}case .some(_):{}}}";
    var usize short=exact_typed_lowering_fuel(terminal,false)-1;
    assert(switch(value_source::compile_entry_metered(terminal,false,0,ref mut short)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
}

fn void typed_standalone_block_budget(){
    let ref u8[] terminal=b"module main;fn i32 main(){{return 42;} /* trivia after block */ }";
    let ref u8[] closing=b"} /* trivia after block */ }";
    expect_typed_lexer_fuel_limit(terminal,false,terminal.len-closing.len,0);

    let ref u8[] empty=b"module main;fn i32 main(){return 42;}fn void helper(){{ /* trivia inside block */ }}";
    let ref u8[] opening=b"{ /* trivia inside block */ }}";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(opening,ref mut cursor).is_ok && lexer::next(opening,ref mut cursor).is_ok);
    var usize fuel=budget::limit();
    assert(lexer::punctuation_metered(opening,ref mut cursor,125,0,ref mut fuel).is_ok);
    expect_typed_lexer_fuel_limit(empty,false,empty.len-opening.len,budget::limit()-fuel+165+2*scope_cleanup_fuel(0,0));
}

fn void typed_loop_transfer_cleanup_budget(bool leave,bool classic){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    unit.catalog.count=1;
    unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
    var bindings::State state=bindings::empty();
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var loops::State flow=loops::empty();
    assert(loops::begin(ref unit,ref mut state,ref mut paths,ref mut flow,0,classic,17).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,0).is_ok);
    assert(bindings::declare(ref unit,ref mut state,b"owner",0,5,0,0).is_ok);

    let usize batch=budget::limit();
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),2*batch-1);
    assert(switch(loops::transfer_with_budget(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,19,0,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(meter.fuel==batch-1 && unit.body.count==1 && state.live==1 && state.names.count==1);
    assert(flow.owners[2]==0 && vec::len<bindings::Snapshot>(ref paths)==1);

    let usize deadline=100000000;
    meter.fuel=4*batch;
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let bool expired=switch(loops::transfer_with_budget(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,19,deadline,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && meter.fuel==2*batch && unit.body.count==1 && state.live==1 && state.names.count==1);
    assert(flow.owners[2]==0 && vec::len<bindings::Snapshot>(ref paths)==1);

    let bool forward=leave || classic;
    meter.fuel=4*batch+1+if(forward){163}else{0};
    assert(loops::transfer_with_budget(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,19,0,budget::unlimited(),ref mut meter).is_ok);
    assert(meter.fuel==0 && unit.body.count==3 && state.live==0 && state.names.count==0);
    assert(unit.body.code[8]==90 && unit.body.code[16]==if(forward){19}else{22});
    assert(flow.owners[2]==if(forward){1}else{0});
}

fn void typed_loop_origin_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    unit.catalog.count=1;
    unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
    var bindings::State state=bindings::empty();
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var loops::State flow=loops::empty();
    let usize reg=switch(ir::integer(ref mut unit.body,0,12,0)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,0).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,reg,reg,0).is_ok);
    let usize head=unit.body.count;
    assert(loops::begin(ref unit,ref mut state,ref mut paths,ref mut flow,head,false,17).is_ok);
    assert(ir::raw(ref mut unit.body,22,0,head,0,19).is_ok);

    // Eight reserved snapshots and eight origin rows, with one live entry in each.
    assert(vec::len<bindings::Snapshot>(ref paths)==1 && vec::capacity<bindings::Snapshot>(ref paths)==8);
    let usize working=8*(2336+272);
    // One scratch row, two convergence visits, and four post-convergence visits.
    let usize exact=budget::limit()+7;
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),exact);
    assert(switch(loops::infer_with_budget(ref mut unit,ref mut paths,ref flow,128,256,17,0,working-1,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::memory_limit_kind()}
    });
    assert(meter.fuel==7 && unit.body.count==head+1 && unit.body.code[head*8]==22);
    meter.fuel=exact-1;
    assert(switch(loops::infer_with_budget(ref mut unit,ref mut paths,ref flow,128,256,17,0,working,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(meter.fuel==0 && unit.body.count==head+1 && unit.body.code[head*8]==22);

    let usize deadline=100000000;
    meter.fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let bool expired=switch(loops::infer_with_budget(ref mut unit,ref mut paths,ref flow,128,256,17,deadline,working,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && meter.fuel==6 && unit.body.count==head+1 && unit.body.code[head*8]==22);

    meter.fuel=exact;
    assert(switch(loops::infer_with_budget(ref mut unit,ref mut paths,ref flow,128,256,17,0,working,ref mut meter)){
        case .ok(steps):{steps==1}case .err(_):{false}
    });
    assert(meter.fuel==0);
}

fn void typed_loop_carrier_patch_budget(){
    let usize at=19;
    let usize deadline=100000000;
    let usize allowance=100000;
    var usize exact=0;
    var usize reads=0;
    var usize mode=0;
    while(mode<4){
        var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
            .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
        unit.body.function_count=1;
        unit.catalog.count=1;
        unit.catalog.nodes[0]=properties::Node{.kind=4,.first=0,.second=0,.extent=0};
        var bindings::State state=bindings::empty();
        var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
        var loops::State flow=loops::empty();
        let usize reg=switch(ir::integer(ref mut unit.body,0,12,0)){
            case .ok(v):{v}case .err(_):{assert(false);return;}
        };
        assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,0).is_ok);
        assert(view_bindings::begin(ref mut unit,ref mut state.views,0,reg,reg,0).is_ok);
        let usize head=unit.body.count;
        assert(loops::begin(ref unit,ref mut state,ref mut paths,ref mut flow,head,false,17).is_ok);

        // Both reached returns own the same compiler carrier. The input view
        // closes before the split, so neither return pins that carrier.
        assert(ir::raw(ref mut unit.body,109,0,0,0,at).is_ok);
        assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
        assert(bindings::allocate(ref mut unit,ref mut state,0,at).is_ok);
        assert(ir::raw(ref mut unit.body,115,2,0,0,at).is_ok);
        assert(ir::raw(ref mut unit.body,88,2,1,0,at).is_ok);
        assert(ir::raw(ref mut unit.body,20,0,0,head+6,at).is_ok);
        let usize first=unit.body.count;
        assert(ir::raw(ref mut unit.body,82,0,0,0,at+1).is_ok);
        assert(ir::raw(ref mut unit.body,82,0,0,0,at+2).is_ok);
        let usize end=unit.body.count;

        var branches::Meter meter=branches::meter(0,0,budget::unlimited(),if(mode==0){allowance}else if(mode==1){exact-1}else{exact});
        let usize limit=if(mode==0 || mode==2){deadline}else{0};
        if(limit!=0){unsafe{bc_typed_test_expire_on_read(deadline,if(mode==0){allowance}else{reads});};}
        let Result<usize,errors::Error> result=loops::infer_with_budget(ref mut unit,ref mut paths,ref flow,128,256,at,limit,budget::unlimited(),ref mut meter);
        if(mode==0){reads=unsafe{bc_typed_test_clock_reads()};exact=allowance-meter.fuel;}
        if(limit!=0){unsafe{bc_typed_test_restore_clock();};}
        if(mode==0 || mode==3){
            assert(result.is_ok && unit.body.count==end+4);
            assert(unit.body.code[first*8]==19 && unit.body.code[(first+1)*8]==19);
            assert(unit.body.code[first*8+2] as usize==end && unit.body.code[(first+1)*8+2] as usize==end+2);
            assert(unit.body.code[end*8]==115 && unit.body.code[(end+2)*8]==115);
            assert(unit.body.code[(end+1)*8]==82 && unit.body.code[(end+3)*8]==82);
            assert(unit.body.offsets[end+1]==at+1 && unit.body.offsets[end+3]==at+2);
            if(mode==3){assert(meter.fuel==0);}
        }else{
            assert(switch(result){case .ok(_):{false}case .err(e):{
                if(mode==1){e.kind==4 && e.offset==at}else{e.kind==errors::deadline_kind()}
            }});
            assert(unit.body.count==end && unit.body.code[first*8]==82 && unit.body.code[(first+1)*8]==82);
            // Seven visited instructions, four append writes and two redirects.
            assert(meter.fuel==if(mode==1){12}else{13});
        }
        mode+=1;
    }
}

fn Result<bool,errors::Error> settle_loop_edge(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut loops::State flow,bool leave,usize deadline,ref mut usize fuel){
    if(leave){
        var branches::Meter meter=branches::meter(0,0,budget::unlimited(),*fuel);
        return switch(loops::finish_with_budget(unit,state,paths,flow,128,256,19,deadline,budget::unlimited(),ref mut meter)){
            case .ok(value):{*fuel=meter.fuel;.ok(value)}
            case .err(e):{*fuel=meter.fuel;.err(e)}
        };
    }
    return loops::post_with_budget(unit,state,paths,flow,19,deadline,fuel);
}

fn void typed_loop_edge_budget(bool leave){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var loops::State flow=loops::empty();
    assert(loops::begin(ref unit,ref mut state,ref mut paths,ref mut flow,0,true,17).is_ok);
    assert(loops::transfer(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,19).is_ok);

    let usize batch=budget::limit();
    let usize selection=2*capture_auth_checkpoints(ref unit,ref state,19)+16+2*81;
    let usize exact=if(leave){5*batch+2*selection+163+3}else{2*batch+selection+1};
    var usize fuel=2*batch-1;
    assert(switch(settle_loop_edge(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==batch-1 && unit.body.count==1 && unit.body.code[2]==0);
    assert(flow.depth==1 && flow.owners[0]==1 && flow.paths[0]==2);

    let usize deadline=100000000;
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,2);};
    let bool expired=switch(settle_loop_edge(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==exact-batch && unit.body.count==1 && unit.body.code[2]==0);
    assert(flow.depth==1 && flow.owners[0]==1 && flow.paths[0]==2);

    if(!leave){
        // The selected continue snapshot must remain paired with its jump
        // when the work reaches the patch with no Fuel left.
        fuel=exact-1;
        assert(switch(settle_loop_edge(ref mut unit,ref mut state,ref mut paths,ref mut flow,false,0,ref mut fuel)){
            case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
        });
        assert(fuel==0 && unit.body.code[2]==0 && flow.owners[0]==1 && flow.paths[0]==2);
    }

    fuel=exact;
    assert(switch(settle_loop_edge(ref mut unit,ref mut state,ref mut paths,ref mut flow,leave,0,ref mut fuel)){
        case .ok(reached):{reached}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.code[2]==1 && flow.owners[0]==0 && flow.paths[0]==0);
    if(leave){assert(flow.depth==0 && unit.body.count==2 && unit.body.code[10]==2);}
    else{assert(flow.depth==1 && unit.body.count==1);}
}

fn void typed_loop_snapshot_budget(){
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    assert(vec::reserve<bindings::Snapshot>(ref mut paths,4).is_ok);
    var bindings::State state=bindings::empty();
    var usize row=0;
    while(row<4){
        state.names.pending_places=row;
        assert(vec::push<bindings::Snapshot>(ref mut paths,bindings::snapshot(ref state)).is_ok);
        row+=1;
    }
    var loops::State flow=loops::empty();
    flow.owners[2]=1;flow.paths[2]=3;
    flow.owners[8]=2;flow.paths[8]=4;
    let usize batch=budget::limit();

    var usize fuel=2*batch-1;
    assert(switch(loops::release_with_budget(ref mut paths,ref mut flow,1,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==batch-1 && vec::len<bindings::Snapshot>(ref paths)==4);
    assert(flow.paths[2]==3 && flow.paths[8]==4 && vec::at<bindings::Snapshot>(ref paths,1).state.names.pending_places==1);

    let usize deadline=100000000;
    fuel=2*batch;
    unsafe{bc_typed_test_expire_on_read(deadline,2);};
    let bool expired=switch(loops::release_with_budget(ref mut paths,ref mut flow,1,19,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==batch && vec::len<bindings::Snapshot>(ref paths)==4);
    assert(flow.paths[2]==3 && flow.paths[8]==4 && vec::at<bindings::Snapshot>(ref paths,1).state.names.pending_places==1);

    fuel=2*batch;
    assert(switch(loops::release_with_budget(ref mut paths,ref mut flow,1,19,0,ref mut fuel)){
        case .ok(count):{count==3}case .err(_):{false}
    });
    assert(fuel==0 && vec::len<bindings::Snapshot>(ref paths)==3 && flow.paths[2]==2 && flow.paths[8]==3);
    assert(vec::at<bindings::Snapshot>(ref paths,0).state.names.pending_places==0);
    assert(vec::at<bindings::Snapshot>(ref paths,1).state.names.pending_places==2);
    assert(vec::at<bindings::Snapshot>(ref paths,2).state.names.pending_places==3);
}

fn void typed_path_release_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var bindings::State state=bindings::empty();
    var usize row=0;
    while(row<3){
        state.names.pending_places=row;
        assert(branches::save(ref mut paths,ref state,at).is_ok);
        row+=1;
    }
    let usize capacity=vec::capacity<bindings::Snapshot>(ref paths);
    let usize exact=1+2*81;
    var usize fuel=exact-1;
    assert(switch(branches::release_with_budget(ref mut paths,1,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==exact-2 && branches::mark(ref paths)==3);

    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let bool expired=switch(branches::release_with_budget(ref mut paths,1,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==exact && branches::mark(ref paths)==3);
    row=0;
    while(row<3){
        assert(vec::at<bindings::Snapshot>(ref paths,row).state.names.pending_places==row);
        row+=1;
    }

    assert(branches::release_with_budget(ref mut paths,1,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && branches::mark(ref paths)==1 && vec::capacity<bindings::Snapshot>(ref paths)==capacity);
    assert(vec::at<bindings::Snapshot>(ref paths,0).state.names.pending_places==0);
    assert(branches::release_with_budget(ref mut paths,1,at,0,ref mut fuel).is_ok && fuel==0);
}

fn void typed_path_save_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var bindings::State state=bindings::empty();
    let usize initial=8*2336;
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),164);
    assert(switch(branches::save_with_budget(ref mut paths,ref state,at,0,initial-1,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::memory_limit_kind()}
    });
    assert(branches::mark(ref paths)==0 && vec::capacity<bindings::Snapshot>(ref paths)==0);
    meter.fuel=164;
    assert(branches::save_with_budget(ref mut paths,ref state,at,0,initial,ref mut meter).is_ok && meter.fuel==0);
    let usize capacity=vec::capacity<bindings::Snapshot>(ref paths);
    var usize row=1;
    while(row<capacity){
        state.names.pending_places=row;
        meter.fuel=163;
        assert(branches::save_with_budget(ref mut paths,ref state,at,0,budget::unlimited(),ref mut meter).is_ok && meter.fuel==0);
        row+=1;
    }
    state.names.pending_places=capacity;
    let usize exact=164+81*capacity;
    meter.fuel=exact-1;
    assert(switch(branches::save_with_budget(ref mut paths,ref state,at,0,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(vec::len<bindings::Snapshot>(ref paths)==capacity && vec::capacity<bindings::Snapshot>(ref paths)==capacity);

    meter.fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let bool expired=switch(branches::save_with_budget(ref mut paths,ref state,at,deadline,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && meter.fuel==exact);
    assert(vec::len<bindings::Snapshot>(ref paths)==capacity && vec::capacity<bindings::Snapshot>(ref paths)==capacity);

    let usize growth=3*capacity*2336;
    assert(switch(branches::save_with_budget(ref mut paths,ref state,at,0,growth-1,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::memory_limit_kind()}
    });
    assert(branches::mark(ref paths)==capacity && vec::capacity<bindings::Snapshot>(ref paths)==capacity);
    meter.fuel=exact;
    assert(switch(branches::save_with_budget(ref mut paths,ref state,at,0,growth,ref mut meter)){
        case .ok(index):{index==capacity}case .err(_):{false}
    });
    assert(meter.fuel==0 && vec::len<bindings::Snapshot>(ref paths)==capacity+1);
    row=0;
    while(row<=capacity){
        assert(vec::at<bindings::Snapshot>(ref paths,row).state.names.pending_places==row);
        row+=1;
    }
}

fn Result<usize,errors::Error> typed_dead_operand_fork(ref values::Program unit,ref loops::State flow,
    usize at,usize deadline,usize working,ref mut usize fuel){
    var vec::Vec<values::Program> code=vec::empty<values::Program>();
    var vec::Vec<loops::State> loop_state=vec::empty<loops::State>();
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),*fuel);
    switch(value_source::fork_dead_operand_with_budget(
        ref mut code,ref mut loop_state,unit,flow,at,deadline,working,ref mut meter)){
        case .ok(_):{}
        case .err(e):{
            *fuel=meter.fuel;
            if(e.kind==errors::memory_limit_kind()){
                assert(vec::capacity<values::Program>(ref code)==0 && vec::capacity<loops::State>(ref loop_state)==0);
            }
            return .err(e);
        }
    };
    *fuel=meter.fuel;
    assert(vec::len<values::Program>(ref code)==1 && vec::len<loops::State>(ref loop_state)==1);
    let ref mut values::Program copied=vec::at_mut<values::Program>(ref mut code,0);
    let ref mut loops::State copied_flow=vec::at_mut<loops::State>(ref mut loop_state,0);
    assert(copied.body.offsets[255]==at && copied_flow.paths[255]==at+1);
    copied.body.offsets[255]=0;
    copied_flow.paths[255]=0;
    return .ok(0);
}
fn void typed_diagnostic_binding_copy_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var usize fuel=80;
    assert(switch(bindings::admit_snapshot_copy(at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==79);

    fuel=81;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let bool expired=switch(bindings::admit_snapshot_copy(at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==81);
    assert(bindings::admit_snapshot_copy(at,0,ref mut fuel).is_ok && fuel==0);
}

fn void typed_dead_operand_fork_budget(){
    let usize at=19;
    let usize deadline=100000000;
    let usize exact=2*budget::limit();
    let usize working=8*(15008+7432);
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.offsets[255]=at;
    var loops::State flow=loops::empty();
    flow.paths[255]=at+1;
    var usize fuel=exact-1;
    assert(switch(typed_dead_operand_fork(ref unit,ref flow,at,0,working,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==budget::limit()-1);

    var usize read=1;
    while(read<=3){
        fuel=exact;
        unsafe{bc_typed_test_expire_on_read(deadline,read);};
        let bool expired=switch(typed_dead_operand_fork(ref unit,ref flow,at,deadline,working,ref mut fuel)){
            case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
        };
        unsafe{bc_typed_test_restore_clock();};
        assert(expired && fuel==exact-(read-1)*budget::limit());
        read+=1;
    }

    fuel=exact;
    assert(switch(typed_dead_operand_fork(ref unit,ref flow,at,0,working-1,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::memory_limit_kind()}
    });
    assert(fuel==budget::limit());

    fuel=exact;
    assert(typed_dead_operand_fork(ref unit,ref flow,at,0,working,ref mut fuel).is_ok && fuel==0);
    assert(unit.body.offsets[255]==at && flow.paths[255]==at+1);
}

fn void typed_path_fork_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var bindings::State state=bindings::empty();
    state.names.pending_places=1;
    assert(branches::save(ref mut paths,ref state,at).is_ok);
    state.names.pending_places=2;
    assert(branches::save(ref mut paths,ref state,at).is_ok);

    let usize exact=1+2*163;
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),exact-1);
    assert(switch(branches::fork_with_budget(ref paths,at,0,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(meter.fuel==161 && branches::mark(ref paths)==2);

    meter.fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let bool expired=switch(branches::fork_with_budget(ref paths,at,deadline,budget::unlimited(),ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && meter.fuel==163 && branches::mark(ref paths)==2);

    let usize working=16*2336;
    meter.fuel=exact;
    assert(switch(branches::fork_with_budget(ref paths,at,0,working-1,ref mut meter)){
        case .ok(_):{false}case .err(e):{e.kind==errors::memory_limit_kind()}
    });
    assert(branches::mark(ref paths)==2 && vec::capacity<bindings::Snapshot>(ref paths)==8);

    meter.fuel=exact;
    var vec::Vec<bindings::Snapshot> forked=switch(branches::fork_with_budget(ref paths,at,0,working,ref mut meter)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(meter.fuel==0 && branches::mark(ref forked)==2);
    assert(vec::at<bindings::Snapshot>(ref forked,0).state.names.pending_places==1);
    assert(vec::at<bindings::Snapshot>(ref forked,1).state.names.pending_places==2);
    let ref mut bindings::Snapshot first=vec::at_mut<bindings::Snapshot>(ref mut forked,0);
    first.state.names.pending_places=9;
    assert(vec::at<bindings::Snapshot>(ref paths,0).state.names.pending_places==1);
    assert(vec::at<bindings::Snapshot>(ref paths,1).state.names.pending_places==2);
}

fn void typed_path_selection_budget(){
    let usize at=19;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    var bindings::State state=bindings::empty();
    let bindings::Snapshot entry=bindings::snapshot(ref state);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize exact=2*auth+16+2*81;
    var usize fuel=exact-1;
    assert(switch(bindings::select_path_with_budget(ref unit,ref mut state,ref entry,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(state.live==1 && state.next==1 && unit.body.count==1);

    let usize deadline=100000000;
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,2*auth+16+2);};
    let bool expired=switch(bindings::select_path_with_budget(ref unit,ref mut state,ref entry,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==81 && state.live==1 && state.next==1 && unit.body.count==1);

    fuel=exact;
    assert(bindings::select_path_with_budget(ref unit,ref mut state,ref entry,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.live==0 && state.next==1 && unit.body.count==1);
}

fn void typed_branch_peer_patches(){
    let usize at=19;
    let usize deadline=100000000;
    let usize allowance=100000;
    var usize exact=0;
    var usize reads=0;
    var usize mode=0;
    while(mode<4){
        var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
            .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
        unit.body.function_count=1;
        var bindings::State state=bindings::empty();
        var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
        assert(ir::raw(ref mut unit.body,19,0,0,0,at).is_ok);
        assert(ir::raw(ref mut unit.body,19,0,0,0,at).is_ok);
        let branches::Exit left=switch(branches::capture(ref mut paths,ref state,false,0,at)){
            case .ok(v):{v}case .err(_):{assert(false);return;}
        };
        let branches::Exit right=switch(branches::capture(ref mut paths,ref state,false,1,at)){
            case .ok(v):{v}case .err(_):{assert(false);return;}
        };
        var branches::Meter meter=branches::meter(0,0,budget::unlimited(),if(mode==0){allowance}else if(mode==1){exact-1}else{exact});
        let usize limit=if(mode==0 || mode==2){deadline}else{0};
        if(limit!=0){unsafe{bc_typed_test_expire_on_read(deadline,if(mode==0){allowance}else{reads});};}
        let Result<bool,errors::Error> result=branches::join_with_budget(ref mut unit,ref mut state,ref mut paths,
            ref left,ref right,at,limit,budget::unlimited(),ref mut meter);
        if(mode==0){
            reads=unsafe{bc_typed_test_clock_reads()};
            exact=allowance-meter.fuel;
        }
        if(limit!=0){unsafe{bc_typed_test_restore_clock();};}
        if(mode==0 || mode==3){
            assert(switch(result){case .ok(terminal):{!terminal}case .err(_):{false}});
            assert(unit.body.code[2]==2 && unit.body.code[10]==2);
            if(mode==3){assert(meter.fuel==0);}
        }else{
            assert(switch(result){case .ok(_):{false}case .err(e):{
                if(mode==1){e.kind==4 && e.offset==at}else{e.kind==errors::deadline_kind()}
            }});
            assert(unit.body.code[2]==0 && unit.body.code[10]==0 && meter.fuel==mode);
        }
        assert(unit.body.count==2 && branches::mark(ref paths)==2);
        mode+=1;
    }
}

fn void typed_branch_trim_budget(u8 scenario){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    var bindings::State state=bindings::empty();
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::raw(ref mut unit.body,19,0,0,0,at).is_ok);
    let branches::Exit left=switch(branches::capture(ref mut paths,ref state,false,1,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(bindings::drop(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::raw(ref mut unit.body,19,0,0,0,at).is_ok);
    let branches::Exit right=switch(branches::capture(ref mut paths,ref state,false,3,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize before=unit.body.count;
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize selection=2*auth+15+2*81;
    let usize first_drop=32+selection+1+1+auth+1;
    let usize merge=3*auth+15+32+200+4*81+16;
    let usize exact=first_drop+163+1+selection+1+1+merge+1;
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),if(scenario==0){exact}else if(scenario==1){first_drop-1}else{first_drop});
    if(scenario==2){unsafe{bc_typed_test_expire_on_read(deadline,3*auth+36);};}
    let Result<bool,errors::Error> joined=branches::join_with_budget(ref mut unit,ref mut state,ref mut paths,
        ref left,ref right,at,if(scenario==2){deadline}else{0},budget::unlimited(),ref mut meter);
    if(scenario==2){unsafe{bc_typed_test_restore_clock();};}
    if(scenario==0){
        assert(switch(joined){case .ok(terminal):{!terminal}case .err(_):{false}});
        assert(meter.fuel==0 && state.live==0 && state.maybe==0 && unit.body.count==before+2);
        assert(unit.body.code[before*8]==90 && unit.body.code[(before+1)*8]==19);
        assert(unit.body.code[10] as usize==before && unit.body.code[26] as usize==before+2);
    }else{
        assert(switch(joined){case .ok(_):{false}case .err(e):{
            if(scenario==1){e.kind==4 && e.offset==at}else{e.kind==errors::deadline_kind()}
        }});
        assert(meter.fuel==if(scenario==1){0}else{1});
        assert(state.live==1 && state.maybe==0 && unit.body.count==before);
        assert(vec::len<bindings::Snapshot>(ref paths)==2);
    }
}

fn void typed_path_merge_budget(){
    let usize at=19;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    var bindings::State state=bindings::empty();
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    // Each predecessor has one anonymous Buffer and a view of that Buffer.
    state.live=1;state.views.origins[0]=1;
    let bindings::Snapshot left=bindings::snapshot(ref state);
    state.live=2;state.views.origins[0]=2;state.views.retained=1;
    let usize before=unit.body.count;
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize inspections=14+32+200;
    let usize exact=3*auth+inspections+4*81+16;
    var usize fuel=exact-1;
    assert(switch(bindings::merge_with_budget(ref unit,ref mut state,ref left,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(state.live==2 && state.maybe==0 && state.views.origins[0]==2 && unit.body.count==before);

    let usize deadline=100000000;
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,3*auth+inspections+5);};
    let bool expired=switch(bindings::merge_with_budget(ref unit,ref mut state,ref left,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==81 && state.live==2 && state.maybe==0 && unit.body.count==before);
    assert(view_bindings::local_roots(ref state.views,0)==2 && view_bindings::retained_roots(ref state.views,0)==2);

    fuel=exact;
    assert(bindings::merge_with_budget(ref unit,ref mut state,ref left,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.live==0 && state.maybe==3 && state.next==2 && unit.body.count==before);
    assert(view_bindings::local_roots(ref state.views,0)==3 && view_bindings::retained_roots(ref state.views,0)==2);
}

fn void typed_tag_commit_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    assert(bindings::enable_results(ref unit,ref mut state,at).is_ok);
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(context::intern(ref mut unit,6,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize exact=auth+34*1024+66*16+16+1;
    let usize before=unit.body.count;
    var usize fuel=exact-1;
    let Result<usize,errors::Error> limited=value_ops::tag_with_budget(
        ref mut unit,ref mut state,1,0,1,at,0,ref mut fuel);
    assert(switch(limited){case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}});
    assert(unit.body.count==before && state.next==1 && state.live==1 && state.pending==0);
    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+100+2);};
    let Result<usize,errors::Error> expired=value_ops::tag_with_budget(
        ref mut unit,ref mut state,1,0,1,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==before && state.next==1 && state.live==1 && state.pending==0);
    fuel=exact;
    assert(value_ops::tag_with_budget(ref mut unit,ref mut state,1,0,1,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+1 && state.next==2 && state.live==2 && state.pending==2);
}

fn void typed_buffer_copy_snapshot_budget(bool staged,usize stop,usize snapshots){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let context::Value source=switch(buffers::empty(ref mut unit,ref mut state,64,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let buffers::Reference loan=switch(buffers::begin(ref unit,ref mut state,source,false,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();
    var loops::State flow=loops::empty();
    let usize deadline=if(stop!=0){100000000}else{0};
    let usize batch=budget::limit();
    // The staged copy admits all 37 services and the two snapshot cleanup batches.
    let usize stages=if(staged){39}else{2};
    let usize auth=capture_auth_checkpoints(ref unit,ref state,19);
    // Four type internings, three setup proofs, and four CASE/TAG proofs.
    // Only TAG of the copied Buffer scans the view pins before moving.
    // Restore the entry (four allocated slots) and right exit (six slots).
    let usize selections=4*auth+(16-4)+(16-6);
    // Merge the left exit (five slots), including both view shape proofs.
    let usize merging=3*auth+(16-5)+32+200;
    // Three saves, with reserve only for the first.
    // The two continuing jumps share one deadline check and spend two units.
    let usize child_cost=11*(34*1024+66*16)+19+13*auth+28+4+16+selections+4*81+merging+4*81+16+3*163+1+2;
    let usize child_reads=11*100+19+13*auth+9+4+1+selections+4+merging+5+3+1;
    // Snapshot release precedes the final DROP in both traversals.
    let usize source_drop=auth+1;
    let bool during_release=!staged || stop==37;
    let usize before_stop=if(staged && stop==2){0}
        else if(during_release){child_reads-source_drop}else{child_reads};
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),stages*batch+child_cost);
    let usize before_copy=unit.body.count;
    let usize reads=state.reads;
    if(stop!=0){unsafe{bc_typed_test_expire_on_read(deadline,stop+before_stop);};}
    let Result<context::Value,errors::Error> result=if(staged){
        buffer_copy::finish(ref mut unit,ref mut state,ref mut paths,ref mut flow,loan,64,19,deadline,budget::unlimited(),ref mut meter)
    }else{
        buffer_copy::finish_raw(ref mut unit,ref mut state,ref mut paths,ref mut flow,loan,64,19,deadline,budget::unlimited(),ref mut meter)
    };
    if(stop!=0){
        unsafe{bc_typed_test_restore_clock();};
        assert(switch(result){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
        let usize child_remaining=if(staged && stop==2){child_cost}else if(during_release){source_drop}else{0};
        assert(meter.fuel==(stages-stop+1)*batch+child_remaining &&
            vec::len<bindings::Snapshot>(ref paths)==snapshots);
        if(staged && stop==2){assert(unit.body.count==before_copy && state.reads==reads);}
    }else{
        assert(result.is_ok && meter.fuel==0 && vec::len<bindings::Snapshot>(ref paths)==0);
    }
}

fn void typed_loop_post_rewind_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    assert(ir::literal(ref mut unit.body,42,at).is_ok);
    let headers::Scratch before=headers::scratch(ref unit);
    assert(ir::literal(ref mut unit.body,77,at+1).is_ok);
    var usize fuel=3;
    assert(switch(headers::rewind_with_budget(ref mut unit,before,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==2 && unit.body.count==2 && unit.body.registers==2 && unit.body.constant_count==2);
    assert(unit.body.code[8]==1 && unit.body.offsets[1]==at+1 && unit.body.types[1]==1 && unit.body.constants[1]==77);

    fuel=4;
    unsafe{bc_typed_test_expire_on_read(deadline,1);};
    let bool expired=switch(headers::rewind_with_budget(ref mut unit,before,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==4 && unit.body.count==2 && unit.body.registers==2 && unit.body.constant_count==2);
    assert(unit.body.code[8]==1 && unit.body.offsets[1]==at+1 && unit.body.types[1]==1 && unit.body.constants[1]==77);

    assert(headers::rewind_with_budget(ref mut unit,before,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==1 && unit.body.registers==1 && unit.body.constant_count==1);
    assert(unit.body.code[0]==1 && unit.body.offsets[0]==at && unit.body.types[0]==1 && unit.body.constants[0]==42);
    assert(unit.body.code[8]==0 && unit.body.code[10]==0 && unit.body.offsets[1]==0 && unit.body.types[1]==0 && unit.body.constants[1]==0);
}

fn void typed_loop_compile_budget(){
    let ref u8[] source=b"i+=(1+2) /* counted trivia */ )";
    var lexer::State cursor=lexer::empty();
    assert(lexer::next(source,ref mut cursor).is_ok);
    let usize start=cursor.cursor;
    let usize allowance=4096;var usize remaining=allowance;
    let usize deadline=100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let Result<usize,errors::Error> result=headers::pure_with_budget(source,ref cursor,41,deadline,ref mut remaining);
    let usize checkpoints=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(result){case .ok(at):{at==source.len-1}case .err(_):{false}});
    let usize cost=allowance-remaining;
    assert(cost>0 && checkpoints>0 && cursor.begin==0 && cursor.cursor==start);
    var usize short=cost-1;
    assert(switch(headers::pure_with_budget(source,ref cursor,41,0,ref mut short)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(short==0 && cursor.begin==0 && cursor.cursor==start);
    var usize exact=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints);};
    let Result<usize,errors::Error> expired=headers::pure_with_budget(source,ref cursor,41,deadline,ref mut exact);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(cursor.begin==0 && cursor.cursor==start);
    exact=cost;
    assert(headers::pure_with_budget(source,ref cursor,41,0,ref mut exact).is_ok && exact==0);

    let ref u8[] loop=b"module main;fn i32 main(){return 42;}fn void helper(){while(false){} /* counted trivia */ }";
    let ref u8[] tail=b"} /* counted trivia */ }";
    let usize selection=2*(scope_cleanup_fuel(0,0)-33)+16+2*81;
    typed_statement_terminator_fuel(loop,loop.len-tail.len,scope_cleanup_fuel(0,0)+2*selection+168);

    let ref u8[] transfer_tail=b"; /* trivia after transfer */ }}";
    let ref u8[] leaving=b"module main;fn i32 main(){return 42;}fn void helper(){while(false){break; /* trivia after transfer */ }}";
    let ref u8[] repeating=b"module main;fn i32 main(){return 42;}fn void helper(){for(;false;){continue; /* trivia after transfer */ }}";
    var lexer::State transfer_cursor=lexer::empty();
    assert(lexer::next(transfer_tail,ref mut transfer_cursor).is_ok);
    assert(lexer::next(transfer_tail,ref mut transfer_cursor).is_ok);
    var usize transfer_fuel=budget::limit();
    assert(lexer::punctuation_metered(transfer_tail,ref mut transfer_cursor,125,0,ref mut transfer_fuel).is_ok);
    let usize suffix=budget::limit()-transfer_fuel;
    let usize empty_cleanup=scope_cleanup_fuel(0,0);
    // The break edge joins the condition's false edge before the final restore.
    let usize merge=3*(empty_cleanup-33)+16+32+200+4*81+16;
    expect_typed_lexer_fuel_limit(leaving,false,leaving.len-transfer_tail.len,suffix+empty_cleanup+3*selection+merge+2*163+8);
    expect_typed_lexer_fuel_limit(repeating,false,repeating.len-transfer_tail.len,suffix+2*empty_cleanup+3*selection+2*163+7);
}

fn void typed_annotation_fuel(){
    let ref u8[] annotation=b"  Result<i32,Option<i32>> value";
    var lexer::State initial=lexer::empty();
    assert(lexer::next(annotation,ref mut initial).is_ok && initial.begin==2);
    var lexer::State cursor=initial;
    var properties::Catalog catalog=properties::empty();
    let usize allowance=10000000;
    var usize remaining=allowance;
    assert(annotations::parse_metered(annotation,ref mut cursor,ref mut catalog,3,0,ref mut remaining).is_ok);
    let usize cost=allowance-remaining;
    assert(cost>budget::limit() && cost%budget::limit()==0 && catalog.count==3 && cursor.begin==26);

    cursor=initial;catalog=properties::empty();
    var usize short=cost-1;
    assert(switch(annotations::parse_metered(annotation,ref mut cursor,ref mut catalog,3,0,ref mut short)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==initial.begin}
    });
    assert(short==budget::limit()-1 && catalog.count==0 && cursor.begin==initial.begin && cursor.cursor==initial.cursor);

    let usize deadline=100000000;
    var usize exact=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost/budget::limit());};
    let Result<usize,errors::Error> expired=annotations::parse_metered(annotation,ref mut cursor,ref mut catalog,3,deadline,ref mut exact);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(exact==budget::limit() && catalog.count==0 && cursor.begin==initial.begin && cursor.cursor==initial.cursor);
    exact=cost;
    assert(annotations::parse_metered(annotation,ref mut cursor,ref mut catalog,3,0,ref mut exact).is_ok);
    assert(exact==0 && catalog.count==3 && cursor.begin==26);
}

fn void typed_catalog_intern_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    let usize at=19;
    let usize deadline=100000000;
    let usize allowance=100000;
    var usize fuel=allowance;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let Result<usize,errors::Error> first=context::intern_with_budget(
        ref mut unit,1,1,0,at,deadline,ref mut fuel);
    let usize reads=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(first.is_ok && reads>3 && reads<100000 && unit.catalog.count==1);
    let usize cost=allowance-fuel;

    fuel=1;
    assert(switch(context::intern_with_budget(ref mut unit,1,1,0,at,0,ref mut fuel)){
        case .ok(id):{id==0}case .err(_):{false}
    });
    assert(fuel==0 && unit.catalog.count==1);
    let properties::Node sentinel=properties::Node{.kind=17,.first=8,.second=5,.extent=23};
    unit.catalog.count=0;
    unit.catalog.nodes[0]=sentinel;
    fuel=cost-1;
    let Result<usize,errors::Error> exhausted=context::intern_with_budget(
        ref mut unit,1,1,0,at,0,ref mut fuel);
    assert(switch(exhausted){case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}});
    assert(fuel==0 && unit.catalog.count==0 && unit.catalog.nodes[0].extent==23);

    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,reads);};
    let Result<usize,errors::Error> expired=context::intern_with_budget(
        ref mut unit,1,1,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.catalog.count==0 && unit.catalog.nodes[0].kind==17 &&
        unit.catalog.nodes[0].first==8 && unit.catalog.nodes[0].second==5 && unit.catalog.nodes[0].extent==23);

    fuel=cost;
    assert(context::intern_with_budget(ref mut unit,1,1,0,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.catalog.count==1 && unit.catalog.nodes[0].kind==1);
}

fn usize capture_auth_checkpoints(ref values::Program unit,ref bindings::State state,usize at){
    var bindings::Auth auth=bindings::auth(at);
    var budget::State meter=budget::empty();
    var usize checkpoints=0;
    while(!auth.done){
        assert(budget::reset(ref mut meter,at).is_ok);
        assert(bindings::advance_auth(unit,state,ref mut auth,ref mut meter).is_ok);
        checkpoints+=1;
    }
    return checkpoints;
}

fn void typed_scalar_materialization_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,1,1,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,42,1,at).is_ok);
    let context::Value input=context::scalar(0,0);
    let usize checkpoints=capture_auth_checkpoints(ref unit,ref state,at);
    let usize cost=checkpoints+34*1024+66*16+1;
    var usize fuel=cost-1;
    assert(switch(context::as_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==1 && unit.body.code[8]==0 &&
        unit.types[0]==0 && state.next==0 && state.live==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+101);};
    let Result<usize,errors::Error> expired=context::as_value_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==1 && unit.body.code[8]==0 &&
        unit.types[0]==0 && state.next==0 && state.live==0);

    fuel=cost;
    assert(switch(context::as_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(id):{id==0}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==2 && unit.body.code[8]==97);
    assert(unit.types[0]==1 && state.next==1 && state.live==1 && state.pending==0);
}

fn void typed_scalar_read_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,1,1,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,42,1,at).is_ok);
    assert(value_ops::scalar_value(ref mut unit,ref mut state,0,0,at).is_ok);
    let context::Value input=context::owned(0,0);
    let usize checkpoints=capture_auth_checkpoints(ref unit,ref state,at);
    let usize cost=checkpoints+34*1024+66*16+2;
    var usize fuel=cost-1;
    assert(switch(context::as_scalar_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==2 && unit.body.registers==1 && unit.body.code[16]==0 && state.live==1);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+101);};
    let Result<usize,errors::Error> expired=context::as_scalar_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==2 && unit.body.count==2 && unit.body.registers==1 && unit.body.code[16]==0 && state.live==1);

    fuel=cost;
    assert(switch(context::as_scalar_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(id):{id==1}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==4 && unit.body.registers==2 && state.live==0);
    assert(unit.body.code[16]==96 && unit.body.code[24]==90 && unit.body.types[1]==1);
}

fn void typed_view_capture_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    assert(bindings::declare_view(ref unit,ref mut state,b"v",0,1,0,false).is_ok);
    assert(view_bindings::reserve(ref unit,ref mut state.views,at).is_ok);
    let context::Value input=view_source::value(0,0);
    let usize before=unit.body.count;
    let usize proof=capture_auth_checkpoints(ref unit,ref state,at);
    // Skip the live slot and the reserved slot, then admit the alias.
    let usize cost=proof+4;
    var usize fuel=cost-1;
    assert(switch(view_source::capture_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==before && unit.body.code[before*8]==0);
    assert(state.live==1 && state.views.names[0]==1 && state.views.reserved==2 && state.views.origins[2]==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost);};
    let Result<usize,errors::Error> expired=view_source::capture_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==before && unit.body.code[before*8]==0);
    assert(state.live==1 && state.views.names[0]==1 && state.views.reserved==2 && state.views.origins[2]==0);

    fuel=cost;
    assert(switch(view_source::capture_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(id):{id==2}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==before+1 && unit.body.code[before*8]==107);
    assert(state.live==1 && state.views.names[0]==1 && state.views.reserved==2 &&
        view_bindings::local_roots(ref state.views,2)==1);
}

fn void typed_view_formal_budget(){
    let usize at=19;
    let usize deadline=100000000;
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;unit.body.arities[0]=1;unit.body.registers=1;
    var view_bindings::State state=view_bindings::empty();
    state.reserved=1;
    let view_bindings::State before=state;
    var view_bindings::Auth auth=view_bindings::auth(at,true);
    var budget::State meter=budget::empty();var usize proof=0;
    while(!auth.done){
        assert(budget::reset(ref mut meter,at).is_ok);
        assert(view_bindings::advance_program_auth(ref unit,ref state,ref mut auth,ref mut meter).is_ok);
        proof+=1;
    }
    let usize exact=proof+3;
    var usize fuel=exact-1;
    assert(switch(view_bindings::formal_with_budget(ref mut unit,ref mut state,0,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.parameters[0]==0 && view_bindings::same(ref state,ref before));

    fuel=exact;
    unsafe{bc_typed_test_expire_on_read(deadline,proof+3);};
    let bool expired=switch(view_bindings::formal_with_budget(ref mut unit,ref mut state,0,0,at,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    };
    unsafe{bc_typed_test_restore_clock();};
    assert(expired && fuel==1 && unit.parameters[0]==0 && view_bindings::same(ref state,ref before));

    fuel=exact;
    assert(switch(view_bindings::formal_with_budget(ref mut unit,ref mut state,0,0,at,0,ref mut fuel)){
        case .ok(id):{id==1}case .err(_):{false}
    });
    assert(fuel==0 && unit.parameters[0]==18 && state.origins[1]==17 && state.reserved==1 && unit.body.count==0);
}

fn void typed_view_return_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;unit.body.arities[0]=2;unit.body.registers=2;
    unit.parameters[0]=17;unit.parameters[1]=18;unit.results[0]=17;
    var view_bindings::State state=view_bindings::empty();
    state.origins[0]=17;state.origins[1]=18;state.names[63]=1;
    let view_bindings::State before=state;
    let usize at=19;
    var view_bindings::Auth auth=view_bindings::auth(at,true);
    var budget::State meter=budget::empty();var usize proof=0;
    while(!auth.done){
        assert(budget::reset(ref mut meter,at).is_ok);
        assert(view_bindings::advance_program_auth(ref unit,ref state,ref mut auth,ref mut meter).is_ok);
        proof+=1;
    }
    let usize cost=proof+65;
    var usize fuel=cost;
    assert(switch(view_bindings::take_return_with_budget(ref unit,ref mut state,1,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==3 && e.offset==at}
    });
    assert(fuel==65 && view_bindings::same(ref state,ref before));

    fuel=cost-1;
    assert(switch(view_bindings::take_return_with_budget(ref unit,ref mut state,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==63 && unit.body.count==0 && view_bindings::same(ref state,ref before));

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,proof+1);};
    let Result<usize,errors::Error> expired=view_bindings::take_return_with_budget(
        ref unit,ref mut state,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==65 && unit.body.count==0 && view_bindings::same(ref state,ref before));

    fuel=cost;
    assert(switch(view_bindings::take_return_with_budget(ref unit,ref mut state,0,at,0,ref mut fuel)){
        case .ok(id):{id==0}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==0 && state.names[63]==0 && state.origins[1]==18);
    assert(!view_bindings::live(ref state,0) && view_bindings::live(ref state,1));
}

fn void typed_view_discard_budget(bool shared){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    if(shared){assert(view_bindings::alias(ref mut unit,ref mut state.views,0,at).is_ok);}
    let context::Value input=view_source::value(0,64);
    let usize before=unit.body.count;
    let usize drops=if(shared){0}else{1};
    let usize stop=capture_auth_checkpoints(ref unit,ref state,at)+16+drops+1;
    let usize writes=65+drops;
    let usize cost=stop+writes;
    var usize fuel=cost-1;
    assert(switch(context::discard_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==writes-1 && unit.body.count==before && unit.body.code[before*8]==0 &&
        state.live==1 && view_bindings::live(ref state.views,0));

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,stop);};
    let Result<usize,errors::Error> expired=context::discard_value_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==writes+1 && unit.body.count==before && unit.body.code[before*8]==0 &&
        state.live==1 && view_bindings::live(ref state.views,0));

    fuel=cost;
    assert(context::discard_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+1+drops && unit.body.code[before*8]==109);
    assert(!view_bindings::live(ref state.views,0));
    if(shared){
        assert(state.live==1 && view_bindings::live(ref state.views,1));
    }else{
        assert(state.live==0 && unit.body.code[(before+1)*8]==90);
    }
}

fn void typed_result_discard_budget(bool named){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,1,1,0,at).is_ok);
    assert(context::intern(ref mut unit,6,0,0,at).is_ok);
    assert(bindings::enable_results(ref unit,ref mut state,at).is_ok);
    state.tracking=true;
    assert(bindings::allocate(ref mut unit,ref mut state,1,at).is_ok);
    assert(bindings::initialize(ref unit,ref mut state,0,at).is_ok);
    var context::Value input=context::owned(1,0);
    if(named){
        assert(bindings::declare(ref unit,ref mut state,b"r",0,1,0,1).is_ok);
        input.binding=0;
    }
    assert(state.live==1 && state.pending==1 && state.generated==1 && state.kills==1);
    let usize checkpoints=capture_auth_checkpoints(ref unit,ref state,at);
    let usize commit_cost=if(named){2}else{1};
    let usize cost=checkpoints+commit_cost+(if(named){34*1024+66*16}else{0});
    var usize fuel=cost-1;
    assert(switch(context::discard_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==0 && unit.types[1]==0 && state.next==1 &&
        state.live==1 && state.pending==1 && state.generated==1 && state.kills==1 && state.required==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+(if(named){101}else{1}));};
    let Result<usize,errors::Error> expired=context::discard_value_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==commit_cost && unit.body.count==0 && unit.types[1]==0 && state.next==1 &&
        state.live==1 && state.pending==1 && state.generated==1 && state.kills==1 && state.required==0);

    fuel=cost;
    assert(context::discard_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==commit_cost && state.next==commit_cost &&
        state.pending==0 && state.generated==0 && state.required==0);
    if(named){
        assert(unit.body.code[0]==89 && unit.body.code[8]==90 && state.live==1 && state.kills==3);
    }else{
        assert(unit.body.code[0]==90 && state.live==0 && state.kills==1);
    }
}

fn void typed_named_capture_budget(bool copyable){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,if(copyable){1}else{4},if(copyable){1}else{0},0,at).is_ok);
    assert(bindings::allocate(ref mut unit,ref mut state,0,at).is_ok);
    assert(bindings::initialize(ref unit,ref mut state,0,at).is_ok);
    assert(bindings::declare(ref unit,ref mut state,b"n",0,1,0,0).is_ok);
    var context::Value input=context::owned(0,0);input.binding=0;
    let usize checkpoints=capture_auth_checkpoints(ref unit,ref state,at);
    let usize cost=checkpoints+34*1024+66*16+1;
    var usize fuel=cost-1;
    assert(switch(context::as_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==0 && unit.types[1]==0 && state.next==1 && state.live==1);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+101);};
    let Result<usize,errors::Error> expired=context::as_value_with_budget(
        ref mut unit,ref mut state,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==0 && unit.types[1]==0 && state.next==1 && state.live==1);

    fuel=cost;
    assert(switch(context::as_value_with_budget(ref mut unit,ref mut state,input,at,0,ref mut fuel)){
        case .ok(id):{id==1}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==1 && unit.body.code[0]==(if(copyable){89}else{88}));
    assert(unit.types[1]==1 && state.next==2 && state.live==(if(copyable){3}else{2}));
}

fn void typed_join_transfer_budget(bool named){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    let usize scalar=switch(context::intern(ref mut unit,1,1,0,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize exact=switch(context::intern(ref mut unit,5,context::byte(scalar),0,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(bindings::allocate(ref mut unit,ref mut state,exact,at).is_ok);
    assert(bindings::allocate(ref mut unit,ref mut state,exact,at).is_ok);
    assert(bindings::initialize(ref unit,ref mut state,0,at).is_ok);
    var context::Value input=context::owned(exact,0);
    if(named){
        assert(bindings::declare(ref unit,ref mut state,b"n",0,1,0,exact).is_ok);
        input.binding=0;
    }
    var context::Join output=context::Join{.exact=exact,.destination=1,.have=true};
    var bindings::Auth auth=bindings::auth(at);
    var budget::State meter=budget::empty();
    var usize checkpoints=0;
    while(!auth.done){
        assert(budget::reset(ref mut meter,at).is_ok);
        assert(bindings::advance_auth(ref unit,ref state,ref mut auth,ref mut meter).is_ok);
        checkpoints+=1;
    }
    let usize cost=checkpoints+34*1024+66*16+1;
    var usize fuel=cost-1;
    assert(switch(context::publish(ref mut unit,ref mut state,ref mut output,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==0 && state.live==1);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+101);};
    let Result<usize,errors::Error> expired=context::publish(
        ref mut unit,ref mut state,ref mut output,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==0 && state.live==1);

    fuel=cost;
    assert(context::publish(ref mut unit,ref mut state,ref mut output,input,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==1 && unit.body.code[0]==(if(named){89}else{88}));
    assert(state.live==(if(named){3}else{2}));
}

fn void typed_view_join_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    let usize deadline=100000000;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    let usize before=unit.body.count;
    let context::Value input=view_source::value(0,64);
    var context::Join output=context::joining(65);
    // Program proof, two slot probes, then admission of the reservation bit.
    let usize reservation=143+2+1;
    var usize fuel=reservation-1;
    assert(switch(context::publish(ref mut unit,ref mut state,ref mut output,input,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && !output.have && state.views.reserved==0 && unit.body.count==before);
    fuel=reservation;
    assert(view_bindings::reserve_with_budget(ref unit,ref mut state.views,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.views.reserved==2);
    output=context::Join{.exact=65,.destination=1,.have=true};

    let usize capture=capture_auth_checkpoints(ref unit,ref state,at);
    let usize move_cost=capture+143+1+64;
    fuel=move_cost;
    unsafe{bc_typed_test_expire_on_read(deadline,capture+143+1);};
    let Result<usize,errors::Error> expired_move=context::publish(
        ref mut unit,ref mut state,ref mut output,input,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_move){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==65 && unit.body.count==before && state.views.reserved==2);
    assert(view_bindings::live(ref state.views,0) && !view_bindings::live(ref state.views,1));

    fuel=move_cost;
    assert(context::publish(ref mut unit,ref mut state,ref mut output,input,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+1 && unit.body.code[before*8]==108);
    assert(!view_bindings::live(ref state.views,0) && view_bindings::local_roots(ref state.views,1)==1);

    let usize release=100+1;
    fuel=release;
    unsafe{bc_typed_test_expire_on_read(deadline,release);};
    let Result<context::Value,errors::Error> expired_release=context::joined(
        ref mut unit,ref mut state,ref output,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_release){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && state.views.reserved==2 && unit.body.count==before+1);
    fuel=release;
    assert(switch(context::joined(ref mut unit,ref mut state,ref output,at,0,ref mut fuel)){
        case .ok(v):{view_source::reference(v) && v.value==1}case .err(_):{false}
    });
    assert(fuel==0 && state.views.reserved==0 && unit.body.count==before+1);
}

fn void typed_view_replacement_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    assert(view_bindings::call_result(ref mut unit,ref mut state.views,0,at).is_ok);
    assert(bindings::close_view(ref mut unit,ref mut state,0,at).is_ok);
    assert(bindings::declare_view(ref unit,ref mut state,b"v",0,1,1,true).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,1,0,0,at).is_ok);
    assert(view_bindings::call_result(ref mut unit,ref mut state.views,0,at).is_ok);
    assert(bindings::close_view(ref mut unit,ref mut state,0,at).is_ok);
    state.tracking=true;

    let usize before=unit.body.count;
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize scans=1+3*16+2;
    let usize property_fuel=34*1024+66*16;
    let usize writes=2*65+1+2*16+19+1;
    let usize cost=auth+scans+property_fuel+1+writes;
    var usize fuel=cost-1;
    assert(switch(bindings::assign_view_with_budget(ref mut unit,ref mut state,0,2,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==writes-1 && unit.body.count==before && state.next==2 && state.live==3);
    assert(state.views.names[0]==2 && view_bindings::local_roots(ref state.views,1)==1 &&
        view_bindings::local_roots(ref state.views,2)==2 && unit.types[2]==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+1+3*16+34+66+1);};
    let Result<usize,errors::Error> expired=bindings::assign_view_with_budget(
        ref mut unit,ref mut state,0,2,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==writes+1 && unit.body.count==before && state.next==2 && state.live==3);
    assert(state.views.names[0]==2 && view_bindings::local_roots(ref state.views,1)==1 &&
        view_bindings::local_roots(ref state.views,2)==2 && unit.types[2]==0);

    fuel=cost;
    assert(switch(bindings::assign_view_with_budget(ref mut unit,ref mut state,0,2,at,0,ref mut fuel)){
        case .ok(id):{id==1}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==before+5 && state.next==3 && state.live==4);
    assert(state.views.names[0]==2 && view_bindings::local_roots(ref state.views,1)==4 &&
        view_bindings::retainable(ref state.views,1) && !view_bindings::live(ref state.views,2));
    assert(unit.body.code[before*8]==109 && unit.body.code[(before+1)*8]==115 &&
        unit.body.code[(before+2)*8]==88 && unit.body.code[(before+3)*8]==108 &&
        unit.body.code[(before+4)*8]==90);
}

fn void typed_assignment_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let context::Value destination=switch(buffers::empty(ref mut unit,ref mut state,64,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let context::Value source=switch(buffers::empty(ref mut unit,ref mut state,64,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(bindings::declare_mut(ref unit,ref mut state,b"b",0,1,destination.value,destination.exact).is_ok);

    var bindings::Auth auth=bindings::auth(19);
    var budget::State meter=budget::empty();
    var usize checkpoints=0;
    while(!auth.done){
        assert(budget::reset(ref mut meter,19).is_ok);
        assert(bindings::advance_auth(ref unit,ref state,ref mut auth,ref mut meter).is_ok);
        checkpoints+=1;
    }
    // Catalog verification completes in 100 advances. Then one name and the
    // final publication checkpoint, before either DROP or MOVE can commit.
    let usize cost=checkpoints+34*1024+66*16+2;
    let usize before=unit.body.count;
    let usize alive=state.live;
    var usize fuel=cost-1;
    assert(switch(bindings::assign_with_budget(ref mut unit,ref mut state,0,source.value,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==0 && unit.body.count==before && state.live==alive && state.bindings[0]==1);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints+102);};
    let Result<usize,errors::Error> expired=bindings::assign_with_budget(
        ref mut unit,ref mut state,0,source.value,19,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==before && state.live==alive && state.bindings[0]==1);

    fuel=cost;
    assert(bindings::assign_with_budget(ref mut unit,ref mut state,0,source.value,19,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+2 && state.live==1 && state.bindings[0]==1);
    assert(unit.body.code[before*8]==90 && unit.body.code[(before+1)*8]==88);
}

fn void typed_owner_slot_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    let usize at=19;
    let usize exact=switch(context::intern(ref mut unit,4,0,0,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var bindings::State state=bindings::empty();
    let usize deadline=100000000;
    let usize allowance=100000;
    var usize fuel=allowance;
    unsafe{bc_typed_test_expire_on_read(deadline,allowance);};
    assert(bindings::allocate_with_budget(ref mut unit,ref mut state,exact,at,deadline,ref mut fuel).is_ok);
    let usize checkpoints=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    let usize cost=allowance-fuel;
    assert(checkpoints>100 && cost>35872 && state.next==1 && state.live==0 && (unit.types[0] as usize)==exact+1);

    state=bindings::empty();unit.types[0]=0;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints);};
    let Result<usize,errors::Error> expired=bindings::allocate_with_budget(
        ref mut unit,ref mut state,exact,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==16 && state.next==0 && state.live==0 && unit.types[0]==0);
    fuel=cost-1;
    assert(switch(bindings::allocate_with_budget(ref mut unit,ref mut state,exact,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==15 && state.next==0 && state.live==0 && unit.types[0]==0);
    fuel=cost;
    assert(bindings::allocate_with_budget(ref mut unit,ref mut state,exact,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.next==1 && state.live==0 && (unit.types[0] as usize)==exact+1);
}

fn void typed_call_finish_budget(usize stop){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    let usize exact=switch(context::intern(ref mut unit,1,1,0,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize argument=switch(ir::integer(ref mut unit.body,42,1,at)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let signatures::Table table=signatures::empty();
    var formals::Plan plan=formals::Plan{.results=[0;16],.parameters=[0;128]};
    plan.results[0]=exact+1;
    let usize[1] arguments=[argument];
    let usize[1] captures=[16];
    let usize batch=budget::limit();
    // An empty record catalog takes 34 record advances. Launch, type rows and
    // completion add 66 property advances.
    let usize allowance=8*batch+34*1024+66*16;
    var usize fuel=allowance;
    let usize deadline=if(stop==0){0}else{100000000};
    if(stop!=0){unsafe{bc_typed_test_expire_on_read(deadline,stop);};}
    let Result<context::Value,errors::Error> result=calls::finish_with_budget(
        ref mut unit,ref mut state,ref table,ref plan,0,ref arguments,ref captures,1,false,at,deadline,ref mut fuel);
    if(stop!=0){
        unsafe{bc_typed_test_restore_clock();};
        assert(switch(result){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
        let usize call_work=(if(stop<=5){stop-1}else{5})*batch;
        let usize proof_work=if(stop==41){16+34*1024}else{0};
        assert(fuel==allowance-call_work-proof_work && unit.body.count==(if(stop<=5){1}else{2}));
        assert(unit.body.call_count==(if(stop==1){0}else{1}));
    }else{
        assert(switch(result){case .ok(v):{v.exact==exact && v.value==1 && !v.typed}case .err(_):{false}});
        assert(fuel==0 && unit.body.count==2 && unit.body.call_count==1 && unit.body.code[8]==9);
    }
}

fn void typed_view_call_finish_budget(u8 scenario){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    let usize before=unit.body.count;
    var signatures::Table table=signatures::empty();
    table.return_slice_inputs[0]=1;
    var formals::Plan plan=formals::Plan{.results=[0;16],.parameters=[0;128]};
    plan.results[0]=66;
    let usize[1] arguments=[224];
    let usize[1] captures=[17];
    let usize batch=budget::limit();
    let usize reservation=143+2+1;
    let usize authentication=capture_auth_checkpoints(ref unit,ref state,at);
    let usize close_cost=authentication+16+1+65;
    let usize exact=9*batch+reservation+34*1024+66*16+close_cost;
    var usize fuel=if(scenario==1){batch+reservation-1}else{exact};
    let usize deadline=if(scenario>=2){100000000}else{0};
    if(scenario==2){unsafe{bc_typed_test_expire_on_read(deadline,1+reservation);};}
    if(scenario==3){
        // Finish CALL and its type proof, then stop at the last CLOSE checkpoint.
        unsafe{bc_typed_test_expire_on_read(deadline,6+reservation+34+66+authentication+16+1);};
    }
    let Result<context::Value,errors::Error> result=calls::finish_with_budget(
        ref mut unit,ref mut state,ref table,ref plan,0,ref arguments,ref captures,1,true,at,deadline,ref mut fuel);
    if(scenario>=2){unsafe{bc_typed_test_restore_clock();};}
    if(scenario==1 || scenario==2){
        assert(switch(result){case .ok(_):{false}case .err(e):{
            if(scenario==1){e.kind==4 && e.offset==at}else{e.kind==errors::deadline_kind()}
        }});
        assert(fuel==(if(scenario==1){0}else{exact-batch-reservation+1}));
        assert(unit.body.count==before && unit.body.call_count==0 && state.live==1);
        assert(view_bindings::live(ref state.views,0) && !view_bindings::live(ref state.views,1));
        return;
    }
    assert(unit.body.call_count==1 && unit.body.code[before*8]==114 && state.live==1);
    assert(view_bindings::retainable(ref state.views,1) && view_bindings::local_roots(ref state.views,1)==1);
    if(scenario==3){
        assert(switch(result){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
        assert(fuel==3*batch+66 && unit.body.count==before+1 && view_bindings::live(ref state.views,0));
        return;
    }
    assert(switch(result){case .ok(v):{view_source::reference(v) && v.value==1}case .err(_):{false}});
    assert(fuel==0 && unit.body.count==before+2 && unit.body.code[(before+1)*8]==109);
    assert(!view_bindings::live(ref state.views,0));
}

fn void typed_call_owned_handoff_budget(bool copyable){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    let usize deadline=100000000;
    assert(context::intern(ref mut unit,1,1,0,at).is_ok);
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(context::intern(ref mut unit,6,if(copyable){0}else{1},0,at).is_ok);
    assert(bindings::enable_results(ref unit,ref mut state,at).is_ok);
    state.tracking=true;
    assert(bindings::allocate(ref mut unit,ref mut state,2,at).is_ok);
    assert(bindings::allocate(ref mut unit,ref mut state,2,at).is_ok);
    assert(bindings::initialize(ref unit,ref mut state,0,at).is_ok);
    let properties::Plan proof=switch(properties::inspect(ref unit.catalog)){
        case .ok(p):{p}case .err(_):{assert(false);return;}
    };
    assert(proof.properties[2].copyable==copyable);
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize cost=auth+16+1;
    var usize fuel=cost-1;
    assert(switch(bindings::settle_call_capture(ref mut unit,ref mut state,0,ref proof,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==0 && state.live==1 && state.pending==1 && state.generated==1);

    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+2);};
    let Result<usize,errors::Error> expired_capture=bindings::settle_call_capture(
        ref mut unit,ref mut state,0,ref proof,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_capture){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==0 && state.live==1 && state.pending==1 && state.generated==1);

    fuel=cost;
    assert(bindings::settle_call_capture(ref mut unit,ref mut state,0,ref proof,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.live==0 && state.pending==0 && state.generated==0 && state.required==0);
    if(copyable){assert(unit.body.count==1 && unit.body.code[0]==90);}else{assert(unit.body.count==0);}

    fuel=auth+1;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+1);};
    let Result<usize,errors::Error> expired_result=bindings::initialize_with_budget(
        ref unit,ref mut state,1,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_result){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && state.live==0 && state.pending==0 && state.generated==0);

    fuel=auth+1;
    assert(bindings::initialize_with_budget(ref unit,ref mut state,1,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && state.live==2 && state.pending==2 && state.generated==2);
}

fn void typed_buffer_finish_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize batch=budget::limit();
    let usize deadline=100000000;
    let usize proof=34*1024+66*16;
    let usize empty_auth=capture_auth_checkpoints(ref unit,ref state,19);
    let usize empty_cost=3*batch+2*proof+2+empty_auth+3;
    var usize fuel=empty_cost-1;
    assert(switch(buffers::empty_with_budget(ref mut unit,ref mut state,64,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==1 && unit.body.count==0 && state.next==0 && unit.types[0]==0 && state.live==0);

    unit.catalog=properties::empty();
    fuel=empty_cost;
    unsafe{bc_typed_test_expire_on_read(deadline,206+empty_auth);};
    let Result<context::Value,errors::Error> expired=buffers::empty_with_budget(
        ref mut unit,ref mut state,64,19,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==3 && unit.body.count==0 && state.next==0 && unit.types[0]==0 && state.live==0);

    unit.catalog=properties::empty();
    fuel=empty_cost;
    let context::Value source=switch(buffers::empty_with_budget(ref mut unit,ref mut state,64,19,0,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(fuel==0 && unit.body.count==1 && state.next==1);
    let buffers::Reference loan=switch(buffers::begin(ref unit,ref mut state,source,false,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize reads=state.reads;
    let usize auth=capture_auth_checkpoints(ref unit,ref state,19);
    let usize len_cost=7*batch+2*proof+3+2*auth+2;
    fuel=len_cost;
    unsafe{bc_typed_test_expire_on_read(deadline,2);};
    let Result<context::Value,errors::Error> expired_len=buffers::finish_with_budget(
        ref mut unit,ref mut state,99,loan,buffers::none(),0,0,64,19,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_len){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==len_cost-batch && unit.body.count==1 && state.reads==reads);
    fuel=len_cost;
    assert(buffers::finish_with_budget(
        ref mut unit,ref mut state,99,loan,buffers::none(),0,0,64,19,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==3 && state.reads==0 && state.live==0);
}

fn void typed_buffer_loan_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    let context::Value source=context::owned(0,0);
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize cost=auth+16+1;
    var usize fuel=cost-1;
    assert(switch(buffers::begin_with_budget(ref unit,ref mut state,source,true,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && state.reads==0 && state.writes==0 && unit.body.count==1);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+2);};
    let Result<buffers::Reference,errors::Error> expired=buffers::begin_with_budget(
        ref unit,ref mut state,source,true,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && state.reads==0 && state.writes==0 && unit.body.count==1);

    fuel=cost;
    let buffers::Reference loan=switch(buffers::begin_with_budget(ref unit,ref mut state,source,true,at,0,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(fuel==0 && loan.slot==0 && loan.writing && state.reads==0 && state.writes==1);
    assert(buffers::end(ref mut state,loan,at).is_ok && state.writes==0 && unit.body.count==1);
}

fn Result<usize,errors::Error> buffer_operation(ref mut values::Program unit,ref mut bindings::State state,
    u8 op,usize at,usize deadline,ref mut usize fuel){
    if(op==100){return buffer_ops::scalar_with_budget(unit,state,op,0,0,at,deadline,fuel);}
    if(op==101){return buffer_ops::write_with_budget(unit,state,0,0,1,at,deadline,fuel);}
    return buffer_ops::grow_with_budget(unit,state,op,3,0,1,at,deadline,fuel);
}

fn void typed_buffer_publication_budget(u8 op){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(context::intern(ref mut unit,1,12,0,at).is_ok);
    assert(context::intern(ref mut unit,1,10,0,at).is_ok);
    assert(context::intern(ref mut unit,6,1,2,at).is_ok);
    assert(bindings::enable_results(ref unit,ref mut state,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(ir::integer(ref mut unit.body,42,10,at).is_ok);
    let usize before=unit.body.count;
    let usize auth=capture_auth_checkpoints(ref unit,ref state,at);
    let usize commit=if(op==102){3}else{1};
    let usize cost=auth+34*1024+66*16+(if(op==102){16}else{0})+commit;
    var usize fuel=cost-1;
    assert(switch(buffer_operation(ref mut unit,ref mut state,op,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==(if(op==102){1}else{0}) && unit.body.count==before && unit.body.code[before*8]==0);
    assert(unit.body.registers==2 && unit.types[1]==0 && state.next==1 && state.live==1 && state.pending==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,auth+34+66+(if(op==102){2}else{1}));};
    let Result<usize,errors::Error> expired=buffer_operation(ref mut unit,ref mut state,op,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==commit && unit.body.count==before && unit.body.code[before*8]==0);
    assert(unit.body.registers==2 && unit.types[1]==0 && state.next==1 && state.live==1 && state.pending==0);

    fuel=cost;
    assert(buffer_operation(ref mut unit,ref mut state,op,at,0,ref mut fuel).is_ok);
    assert(fuel==0 && unit.body.count==before+1 && unit.body.code[before*8]==op);
    if(op==100){assert(unit.body.registers==3 && unit.body.types[2]==10);}
    if(op==102){assert(unit.types[1]==4 && state.next==2 && state.live==3 && state.pending==2);}
}

fn void typed_view_effect_budget(bool range){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let context::Value source=switch(buffers::empty(ref mut unit,ref mut state,64,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let buffers::Reference loan=switch(buffers::begin(ref unit,ref mut state,source,false,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize deadline=100000000;
    let usize batch=budget::limit();
    let usize authentication=capture_auth_checkpoints(ref unit,ref state,19);
    let usize begin_cost=authentication+34*1024+66*16+1+5;
    var usize fuel=begin_cost-1;
    let usize before=unit.body.count;
    let usize reads=state.reads;
    let usize registers=unit.body.registers;
    let usize constants=unit.body.constant_count;
    assert(switch(view_source::begin_with_budget(ref mut unit,ref mut state,loan,64,19,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==19}
    });
    assert(fuel==3 && unit.body.count==before && state.reads==reads && state.views.origins[0]==0);
    assert(unit.body.registers==registers && unit.body.constant_count==constants && unit.body.code[before*8]==0);
    fuel=begin_cost;
    unsafe{bc_typed_test_expire_on_read(deadline,authentication+34+66+2);};
    let Result<context::Value,errors::Error> expired_begin=view_source::begin_with_budget(
        ref mut unit,ref mut state,loan,64,19,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_begin){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==5 && unit.body.count==before && state.reads==reads && state.views.origins[0]==0);
    assert(unit.body.registers==registers && unit.body.constant_count==constants && unit.body.code[before*8]==0);
    fuel=begin_cost;
    let context::Value receiver=switch(view_source::begin_with_budget(
        ref mut unit,ref mut state,loan,64,19,0,ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(fuel==0 && state.reads==0 && unit.body.count==before+3);
    assert(unit.body.registers==registers+2 && unit.body.constant_count==constants+1);
    assert(unit.body.code[before*8]==1 && unit.body.code[(before+1)*8]==99 &&
        unit.body.code[(before+2)*8]==105 && view_bindings::local_roots(ref state.views,receiver.value)==1);
    let usize zero=switch(ir::integer(ref mut unit.body,0,12,19)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize count=unit.body.count;
    // Range proof walks 143 entries, probes slots 0 and 1 and admits one append.
    // Both variants authenticate the operands and again before CLOSE. The
    // index closes the last view, so it also checks and drops the anonymous owner.
    let usize cost=2*authentication+(if(range){4*batch+146+82}
        else{5*batch+144+84+34*1024+66*16+3});
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,2);};
    let Result<context::Value,errors::Error> expired_index=view_source::indexed_with_budget(
        ref mut unit,ref mut state,receiver.value,zero,zero,range,19,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired_index){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==cost-batch && unit.body.count==count);
    assert(view_bindings::roots(ref state.views,receiver.value,19).is_ok);
    fuel=cost;
    assert(switch(view_source::indexed_with_budget(
        ref mut unit,ref mut state,receiver.value,zero,zero,range,19,0,ref mut fuel)){
        case .ok(v):{view_source::reference(v)==range}case .err(_):{false}
    });
    assert(fuel==0 && !view_bindings::roots(ref state.views,receiver.value,19).is_ok);
}

fn void typed_view_scalar_publication_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    let usize before=unit.body.count;
    let usize registers=unit.body.registers;
    let usize cost=143+1;
    var usize fuel=cost-1;
    assert(switch(view_bindings::scalar_with_budget(ref mut unit,ref state.views,111,0,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==before && unit.body.registers==registers);
    assert(unit.body.code[before*8]==0 && unit.body.types[registers]==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost);};
    let Result<usize,errors::Error> expired=view_bindings::scalar_with_budget(
        ref mut unit,ref state.views,111,0,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==before && unit.body.registers==registers);
    assert(unit.body.code[before*8]==0 && unit.body.types[registers]==0);
    assert(view_bindings::local_roots(ref state.views,0)==1);

    fuel=cost;
    assert(switch(view_bindings::scalar_with_budget(ref mut unit,ref state.views,111,0,0,at,0,ref mut fuel)){
        case .ok(dst):{dst==registers}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==before+1 && unit.body.registers==registers+1);
    assert(unit.body.code[before*8]==111 && unit.body.types[registers]==10);
}

fn void typed_view_range_publication_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    assert(view_bindings::reserve(ref unit,ref mut state.views,at).is_ok);
    let usize before=unit.body.count;
    let usize cost=143+3+1;

    var usize fuel=cost-1;
    assert(switch(view_bindings::range_with_budget(ref mut unit,ref mut state.views,0,0,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0 && unit.body.count==before && unit.body.code[before*8]==0);
    assert(state.views.reserved==2 && state.views.origins[2]==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost);};
    let Result<usize,errors::Error> expired=view_bindings::range_with_budget(
        ref mut unit,ref mut state.views,0,0,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==1 && unit.body.count==before && unit.body.code[before*8]==0);
    assert(state.views.reserved==2 && state.views.origins[2]==0);

    fuel=cost;
    assert(switch(view_bindings::range_with_budget(ref mut unit,ref mut state.views,0,0,0,at,0,ref mut fuel)){
        case .ok(id):{id==2}case .err(_):{false}
    });
    assert(fuel==0 && unit.body.count==before+1 && unit.body.code[before*8]==106);
    assert(state.views.reserved==2 && view_bindings::local_roots(ref state.views,2)==1);
}

fn void typed_view_lexical_budget(){
    var values::Program unit=values::Program{.body=ir::empty(),.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
    unit.body.function_count=1;
    var bindings::State state=bindings::empty();
    let usize at=19;
    assert(context::intern(ref mut unit,4,0,0,at).is_ok);
    assert(value_ops::empty_buffer(ref mut unit,ref mut state,0,at).is_ok);
    assert(bindings::declare(ref unit,ref mut state,b"x",0,1,0,0).is_ok);
    assert(ir::integer(ref mut unit.body,0,12,at).is_ok);
    assert(view_bindings::begin(ref mut unit,ref mut state.views,0,0,0,at).is_ok);
    let usize cost=2+17+1+1;
    var usize fuel=cost-1;
    assert(switch(view_source::lexical_roots_with_budget(ref state,0,at,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==at}
    });
    assert(fuel==0);

    let usize deadline=100000000;
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,4);};
    let Result<usize,errors::Error> expired=view_source::lexical_roots_with_budget(
        ref state,0,at,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(fuel==cost-3);

    fuel=cost;
    assert(switch(view_source::lexical_roots_with_budget(ref state,0,at,0,ref mut fuel)){
        case .ok(roots):{roots==1}case .err(_):{false}
    });
    assert(fuel==0);
}

fn void typed_view_annotation_fuel(){
    let ref u8[] annotation=b"ref /* counted trivia */ u8[] view";
    var lexer::State initial=lexer::empty();
    assert(lexer::next(annotation,ref mut initial).is_ok);
    var lexer::State cursor=initial;
    let usize allowance=4096;
    let usize deadline=100000000;
    var usize remaining=allowance;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    let Result<usize,errors::Error> result=view_source::annotation(annotation,ref mut cursor,deadline,ref mut remaining);
    let usize checkpoints=unsafe{bc_typed_test_clock_reads()};
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(result){case .ok(kind):{kind==view_source::type_id()}case .err(_):{false}});
    let usize cost=allowance-remaining;
    assert(cost>0 && checkpoints>4 && cursor.begin==annotation.len-4);

    cursor=initial;
    var usize short=cost-1;
    assert(switch(view_source::annotation(annotation,ref mut cursor,0,ref mut short)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(short==0 && cursor.kind==initial.kind && cursor.begin==initial.begin && cursor.cursor==initial.cursor);

    var usize exact=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,checkpoints);};
    let Result<usize,errors::Error> expired=view_source::annotation(annotation,ref mut cursor,deadline,ref mut exact);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}});
    assert(exact==0 && cursor.kind==initial.kind && cursor.begin==initial.begin && cursor.cursor==initial.cursor);

    exact=cost;
    assert(view_source::annotation(annotation,ref mut cursor,0,ref mut exact).is_ok);
    assert(exact==0 && cursor.begin==annotation.len-4);
}

// A bare catalog needs one startup, 641 initialization units, 32 record
// rows at 17 each, a 16-unit dependency batch and 65 type/finish rows.
fn usize typed_empty_catalog_fuel(){return 1+641+32*17+16+65;}

fn void typed_frame_layout_fuel(){
    let properties::Catalog catalog=properties::empty();
    let u8[16] empty=[0;16];
    var usize fuel=typed_empty_catalog_fuel()+16+1;
    assert(frame_layout::retain_metered(ref catalog,ref empty,ref empty,1,0,ref mut fuel).is_ok && fuel==0);
    fuel=typed_empty_catalog_fuel()+16+15;
    assert(switch(frame_layout::retain_metered(ref catalog,ref empty,ref empty,16,0,ref mut fuel)){
        case .ok(_):{false}
        case .err(e):{switch(e){case .Fuel:{true}case .Deadline:{false}case .Metadata:{false}case .Type:{false}case .Layout:{false}}}
    });
    assert(fuel==0);
    fuel=typed_empty_catalog_fuel()+16+16;
    assert(frame_layout::retain_metered(ref catalog,ref empty,ref empty,16,0,ref mut fuel).is_ok && fuel==0);
}

// Use ordinary lowering for the array syntax, then admit the result through
// the typed Program verifier without adding any typed slot metadata.
fn values::Program typed_scratch_candidate(){
    let ref u8[] guest=b"module main;fn i32 main(){var i32[2] a=[20,21];a[1]+=1;return a[0]+a[1];}";
    let ir::Program body=switch(compiler::compile(guest)){
        case .ok(v):{v}case .err(_):{assert(false);ir::empty()}
    };
    return values::Program{.body=body,.catalog=properties::empty(),
        .types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};
}
fn void typed_scratch_reuse(){
    let values::Program unit=typed_scratch_candidate();
    let value_program::Program retained=switch(value_program::retain(ref unit)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let ref value_program::Scratch scratch=value_program::scratch(ref retained);
    let list_vm::Requirement list=switch(list_vm::requirement(ref unit.body)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let place_vm::Requirement place=switch(place_vm::requirement(ref unit.body)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(scratch.list.length==2 && scratch.list.bytes==8 && scratch.list.cost>0);
    assert(scratch.list.length==list.length && scratch.list.bytes==list.bytes && scratch.list.cost==list.cost);
    assert(scratch.place.width==1 && scratch.place.cost==place.cost && scratch.place.cost>0);
    assert(scratch.place.aggregate==place.aggregate && scratch.place.slices==place.slices && scratch.place.records==place.records);
    let usize fixed=switch(invocation::fixed_reservation(ref retained)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize program=checked_id(engine::retain_values(ref mut e,retained));
    let usize first=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize second=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize heap=1048576;
    let engine::Event first_ready=checked_event(engine::prepare_value_instance(ref mut e,first,heap));
    assert(first_ready.kind==4 && instance_bytes(ref e)==fixed+heap);
    let engine::Event second_ready=checked_event(engine::prepare_value_instance(ref mut e,second,heap));
    assert(second_ready.kind==4 && first_ready.remaining==second_ready.remaining);
    assert(instance_bytes(ref e)==2*(fixed+heap));
    var engine::Event left=first_ready;
    var usize steps=0;
    while(left.kind==4 && steps<192){
        left=checked_event(engine::step_instance(ref mut e,first,1));
        steps+=1;
    }
    assert(left.kind==1 && left.value==42 && instance_bytes(ref e)==fixed+heap);
    let engine::Event right=finish_typed_step(ref mut e,second,64);
    assert(right.kind==1 && right.value==42 && right.remaining==left.remaining && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,first).is_ok && engine::destroy_instance(ref mut e,second).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && retained_bytes(ref e)==0);
    assert(engine::destroy(ref mut e).is_ok);
}

fn void typed_retention_fuel(){
    var values::Program unit=switch(value_source::compile(b"module main;fn i32 main(){return 42;}")){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    // Three rows, none equivalent: three rows plus three pair comparisons.
    unit.catalog=properties::empty();
    unit.catalog.count=3;
    var usize i=0;while(i<3){
        unit.catalog.nodes[i]=properties::Node{.kind=2,.first=10,.second=0,.extent=i+1};
        i+=1;
    }
    let value_program::Program empty=value_program::absent();
    let usize width=unsafe{compile_fact(ref empty as ptr void,2,0)};
    assert(width>0);
    let usize publication=3+(width-1)/64;
    let usize allowance=1000000;
    var usize remaining=allowance;
    assert(verifier::inspect_value_entry_metered(ref unit,false,0,ref mut remaining).is_ok);
    let usize proof=allowance-remaining;
    // Retention visits three catalog type rows and three comparisons, then
    // derives sixteen slots and aligns the single function before publication.
    let usize layout=typed_empty_catalog_fuel()+6+17;
    // No list literal or aggregate place. The two place passes each visit every instruction.
    let usize scratch=2*unit.body.count;
    var usize exhausted=proof+unit.body.count-1;
    assert(switch(value_program::retain_entry_metered(ref unit,false,0,publication,ref mut exhausted)){
        case .ok(_):{false}case .err(e):{!e.layout && e.code.kind==4}
    });
    assert(exhausted==unit.body.count-1);
    var usize short=proof+scratch+layout-1;
    assert(switch(value_program::retain_entry_metered(ref unit,false,0,publication,ref mut short)){
        case .ok(_):{false}case .err(e):{!e.layout && e.code.kind==4}
    });
    assert(short==0);
    short=proof+scratch+layout+publication-1;
    assert(switch(value_program::retain_entry_metered(ref unit,false,0,publication,ref mut short)){
        case .ok(_):{false}case .err(e):{!e.layout && e.code.kind==4}
    });
    assert(short==publication-1);
    var usize exact=proof+scratch+layout+publication;
    let value_program::Program retained=switch(value_program::retain_entry_metered(ref unit,false,0,publication,ref mut exact)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(exact==0 && value_program::present(ref retained));
    let ref value_program::Scratch saved=value_program::scratch(ref retained);
    assert(saved.list.length==0 && saved.list.bytes==0 && saved.list.cost==0);
    assert(saved.place.width==0 && saved.place.cost==0);
}

fn void typed_proof_classification_fuel(){
    var values::Program unit=switch(value_source::compile(b"module main;fn i32 main(){return 42;}")){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    unit.catalog=properties::empty();
    let usize allowance=100000;
    var usize fuel=allowance;
    assert(verifier::inspect_value_entry_metered(ref unit,false,0,ref mut fuel).is_ok);
    let usize baseline=allowance-fuel;

    // Three distinct structural nodes take three rows and three comparisons.
    unit.catalog.count=3;
    var usize i=0;while(i<3){
        unit.catalog.nodes[i]=properties::Node{.kind=2,.first=10,.second=0,.extent=i+1};
        i+=1;
    }
    fuel=1+typed_empty_catalog_fuel()+5;
    assert(switch(values::prepare_entry_metered(ref unit,false,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(fuel==0);
    fuel=typed_empty_catalog_fuel()+6+451;
    assert(values::prepare_entry_metered(ref unit,false,0,ref mut fuel).is_ok && fuel==0);
    fuel=baseline+6;
    assert(verifier::inspect_value_entry_metered(ref unit,false,0,ref mut fuel).is_ok && fuel==0);
}

fn void typed_catalog_fuel(){
    var properties::Catalog catalog=properties::empty();
    var usize fuel=typed_empty_catalog_fuel();
    assert(property_work::describe_metered(ref catalog,0,ref mut fuel).is_ok && fuel==0);

    catalog.records.count=1;
    catalog.records.fields[0]=1;
    catalog.records.types[0]=10;
    // One nonempty record requires a layout and an extra dependency batch.
    let usize exact=typed_empty_catalog_fuel()+17+16;
    fuel=exact-1;
    assert(switch(property_work::describe_metered(ref catalog,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(fuel==0);
    fuel=exact;
    assert(property_work::describe_metered(ref catalog,0,ref mut fuel).is_ok && fuel==0);
}

fn void typed_structural_proof_fuel(){
    var values::Program unit=switch(value_source::compile(b"module main;fn i32 main(){return 42;}")){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    unit.catalog=properties::empty();
    let usize structure=3+16+16+128+32*9;
    let usize exact=typed_empty_catalog_fuel()+structure;
    var usize fuel=exact;
    assert(values::prepare_entry_metered(ref unit,false,0,ref mut fuel).is_ok && fuel==0);

    // Leave eight units at the final CALL row. Its malformed last argument
    // must be inspected only when all nine units are available.
    unit.body.call_args[255]=1;
    fuel=exact-2;
    assert(switch(values::prepare_entry_metered(ref unit,false,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4}
    });
    assert(fuel==8);
    fuel=exact-1;
    assert(switch(values::prepare_entry_metered(ref unit,false,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==5}
    });
    assert(fuel==0);
}

fn void typed_proof_preparation_deadline(){
    var values::Program unit=switch(value_source::compile(b"module main;fn i32 main(){return 42;}")){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    // The scalar entry uses no typed slots. Isolate the classification fixture.
    unit.catalog=properties::empty();
    let usize deadline=clock::now()+100000000;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    assert(values::prepare_entry_until(ref unit,false,deadline).is_ok);
    let usize total=unsafe{bc_typed_test_clock_reads()};
    assert(total>100 && total<100000);

    // Two new valid nodes add two classification rows and one comparison.
    let properties::Node scalar=properties::Node{.kind=1,.first=10,.second=0,.extent=0};
    unit.catalog.count=2;
    unit.catalog.nodes[0]=scalar;
    unit.catalog.nodes[1]=scalar;
    unsafe{bc_typed_test_expire_on_read(deadline,100000);};
    assert(values::prepare_entry_until(ref unit,false,deadline).is_ok);
    let usize classified=unsafe{bc_typed_test_clock_reads()};
    assert(classified==total+3);

    // An invalid final CALL row is rejected when live and remains unobserved
    // when that row's deadline expires. The last valid read seals the proof.
    unit.body.call_args[255]=1;
    assert(switch(values::prepare_entry_until(ref unit,false,deadline)){
        case .ok(_):{false}case .err(e):{e.kind==5}
    });
    unsafe{bc_typed_test_expire_on_read(deadline,classified-1);};
    assert(switch(values::prepare_entry_until(ref unit,false,deadline)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(unsafe{bc_typed_test_clock_reads()}==classified-1);

    // The verifier entry and Program header precede the catalog walk.
    unsafe{bc_typed_test_expire_on_read(deadline,13);};
    let usize admitted=1+1+641+8*17;
    var usize fuel=admitted;
    assert(switch(verifier::inspect_value_entry_metered(ref unit,false,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(fuel==0 && unsafe{bc_typed_test_clock_reads()}==13);
    unsafe{bc_typed_test_restore_clock();};
}

fn Result<usize,errors::Error> inspect_typed_flow(ref values::Program unit,ref values::Prepared proof,
    bool views,usize deadline,ref mut usize fuel){
    if(views){return view_flow::inspect_metered(unit,proof,deadline,fuel);}
    return value_flow::inspect_metered(unit,proof,deadline,fuel);
}

fn void typed_canonical_metadata_deadline(bool catalog){
    var values::Program unit=switch(value_source::compile(b"module main;fn i32 main(){return 42;}")){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize deadline=clock::now()+100000000;
    var usize previous=0;
    var usize row=0;
    while(row<16){
        if(catalog){unit.body.arrays.lengths[row]=1;}
        else{unit.body.array_functions[row]=1;}
        unsafe{bc_typed_test_expire_on_read(deadline,100000);};
        assert(switch(verifier::inspect_value_entry_until(ref unit,false,deadline)){
            case .ok(_):{false}case .err(e):{e.kind==5}
        });
        let usize stop=unsafe{bc_typed_test_clock_reads()};
        if(row!=0){assert(stop==previous+15);}

        // Expiry must win at the exact row that would reject malformed metadata.
        unsafe{bc_typed_test_expire_on_read(deadline,stop);};
        assert(switch(verifier::inspect_value_entry_until(ref unit,false,deadline)){
            case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
        });
        assert(unsafe{bc_typed_test_clock_reads()}==stop);
        unsafe{bc_typed_test_restore_clock();};
        if(catalog){unit.body.arrays.lengths[row]=0;}
        else{unit.body.array_functions[row]=0;}
        previous=stop;
        row+=15;
    }
    assert(verifier::inspect_values(ref unit).is_ok);
}

fn void typed_flow_coverage_budget(bool views){
    let values::Program unit=switch(value_source::compile(value_guest())){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let values::Prepared proof=switch(values::prepare(ref unit)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let ref ir::Program body=ref unit.body;
    assert(body.function_count==1 && body.call_count==0 && body.count>0);
    let usize deadline=clock::now()+100000000;
    let usize available=100000;
    var usize fuel=available;
    unsafe{bc_typed_test_expire_on_read(deadline,available);};
    assert(inspect_typed_flow(ref unit,ref proof,views,deadline,ref mut fuel).is_ok);
    let usize cost=available-fuel;
    assert(cost>body.count && cost<available && unsafe{bc_typed_test_clock_reads()}==cost);

    // The last charged row must be the final instruction's coverage check.
    fuel=cost-1;
    assert(switch(inspect_typed_flow(ref unit,ref proof,views,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==body.count-1}
    });
    assert(fuel==0);
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost);};
    assert(switch(inspect_typed_flow(ref unit,ref proof,views,deadline,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(fuel==1 && unsafe{bc_typed_test_clock_reads()}==cost);
    fuel=cost;
    unsafe{bc_typed_test_expire_on_read(deadline,cost+1);};
    assert(inspect_typed_flow(ref unit,ref proof,views,deadline,ref mut fuel).is_ok && fuel==0);
    unsafe{bc_typed_test_restore_clock();};
}

fn void typed_origin_fuel(){
    let ref u8[] guest=returned_view_guest();
    var properties::Catalog catalog=properties::empty();
    var signatures::Table table=switch(signatures::scan_input_values(guest,ref mut catalog)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    table.reference_returns=true;
    let usize width=table.body_ends[0]-table.bodies[0]+1;
    var usize short=2*width-1;
    let Result<usize,errors::Error> denied=origins::infer_metered(guest,ref mut table,0,ref mut short);
    assert(short==width-1);
    assert(switch(denied){case .ok(_):{false}case .err(e):{e.kind==4 && e.offset==table.bodies[0]}});
    var usize exact=2*width;
    let Result<usize,errors::Error> admitted=origins::infer_metered(guest,ref mut table,0,ref mut exact);
    assert(switch(admitted){case .ok(rounds):{rounds==2}case .err(_):{false}});
    assert(exact==0 && table.return_slice_inputs[0]==1);
}

fn void typed_origin_deadline(){
    let ref u8[] guest=b"module main;fn ref u8[] bad(ref u8[] p){return /* trivia */ ref 1;}fn i32 main(){return 42;}";
    var properties::Catalog catalog=properties::empty();
    var signatures::Table table=switch(signatures::scan_values(guest,ref mut catalog)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    table.reference_returns=true;
    let usize width=table.body_ends[0]-table.bodies[0]+1;
    var usize fuel=width;
    assert(switch(origins::infer_metered(guest,ref mut table,0,ref mut fuel)){
        case .ok(_):{false}case .err(e):{e.kind==3}
    });
    assert(fuel==0 && table.return_slice_inputs[0]==0);
    fuel=width;
    let usize deadline=100000000;
    // The first two reads admit the pass and body. Expire inside its lexer,
    // before observing the invalid return origin.
    unsafe{bc_typed_test_expire_on_read(deadline,4);};
    let Result<usize,errors::Error> expired=origins::infer_metered(guest,ref mut table,deadline,ref mut fuel);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(expired){
        case .ok(_):{false}case .err(e):{e.kind==errors::deadline_kind()}
    });
    assert(fuel==0 && table.return_slice_inputs[0]==0);
}

@effects(console,filesystem)
fn void typed_policy_working(usize argument,bool fits,ref u8[] guest){
    let policies::Policy policy=switch(config::read_policy(argument)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var engine::Engine e=switch(engine::create_with_policy(policy)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    if(fits){
        discard expect_compile_working(engine::check_value_input(ref e,guest),true,guest);
        assert(switch(engine::program_memory(ref e)){
            case .ok(v):{v.working_peak==0 && v.tracked_peak==v.control_bytes}
            case .err(_):{false}
        });
        let usize program=expect_compile_working(engine::compile_value_input(ref mut e,guest),true,guest);
        assert(program==1);
        assert(switch(engine::program_memory(ref e)){
            case .ok(v):{
                let usize largest=if(v.program_bytes>v.working_peak){v.program_bytes}else{v.working_peak};
                v.working_peak==v.working_limit && v.tracked_peak==v.control_bytes+largest
            }
            case .err(_):{false}
        });
        assert(engine::release_program(ref mut e,program).is_ok);
        assert(switch(engine::program_memory(ref e)){
            case .ok(v):{v.working_peak==v.working_limit && v.tracked_bytes==v.control_bytes}
            case .err(_):{false}
        });
    }else{
        discard expect_compile_working(engine::check_value_input(ref e,guest),false,guest);
        discard expect_compile_working(engine::compile_value_input(ref mut e,guest),false,guest);
        assert(switch(engine::program_memory(ref e)){
            case .ok(v):{v.program_bytes==0 && v.program_peak==0 &&
                v.working_peak<=v.working_limit && v.tracked_peak==v.control_bytes+v.working_peak}
            case .err(_):{false}
        });
        let usize program=checked_id(engine::compile_values(ref mut e,b"module main;fn i32 main(){return 42;}"));
        assert(program==1 && engine::release_program(ref mut e,program).is_ok);
    }
    assert(retained_bytes(ref e)==0 && engine::destroy(ref mut e).is_ok);
}

@effects(console)
fn usize expect_compile_working(Result<usize,engine::Error> result,bool fits,ref u8[] guest){
    switch(result){
        case .ok(n):{if(fits){return n;}}
        case .err(e):{
            if(!fits && e.status==8 && e.diagnostic.code.kind==errors::memory_limit_kind()){return 0;}
            discard io::write_stderr("Engine status ");
            discard io::write_stderr_usize(e.status as usize);
            discard io::write_stderr(", diagnostic ");
            discard io::write_stderr_usize(e.diagnostic.code.kind as usize);
            discard io::write_stderr(", offset ");
            discard io::write_stderr_usize(e.diagnostic.code.offset);
            discard io::write_stderr("\n");
        }
    };
    discard io::write_stderr_bytes(guest);
    discard io::write_stderr("\n");
    assert(false);
    return 0;
}

@effects(console,filesystem)
fn void typed_binary_working(){
    let ref u8[] guest=b"module main;fn i32 main(ref u8[] data){let i32 n=(if(data.len==0){39}else{74})+1;return n+(if(data.len==0){1}else{2})+1;}";
    typed_policy_working(21,true,guest);
    typed_policy_working(22,false,guest);
}

@effects(console,filesystem)
fn void typed_call_working(){
    let ref u8[] call=b"module main;fn i32 pick(i32 a,i32 b){return a;}fn i32 main(ref u8[] data){return pick(if(data.len==0){42}else{77},0);}";
    typed_policy_working(21,true,call);
    typed_policy_working(22,false,call);
    let ref u8[] diagnostic=b"module main;fn i32 pick(i32 a,i32 b,i32 c){return a;}fn i32 main(ref u8[] data){return pick(if(data.len==0){return 42;}else{return 77;},if(data.len==1){3}else{4},0);}";
    typed_policy_working(23,true,diagnostic);
    typed_policy_working(24,false,diagnostic);
}

@effects(console,filesystem)
fn void typed_builtin_operand_working(){
    let ref u8[] write=b"module main;fn i32 main(ref u8[] data){var b=bytes::empty();_ = b.push(0);b.write(if(data.len==0){0}else{1},42);return b.read(0) as i32;}";
    let ref u8[] slice=b"module main;fn i32 main(ref u8[] data){_ = data[if(data.len==0){0}else{1} .. 2];return 42;}";
    let ref u8[] terminal_receiver=b"module main;fn i32 main(ref u8[] data){_ = (if(data.len==0){return 42;}else{return 77;}).read(0);}";
    let ref u8[] terminal_text=b"module main;fn i32 main(ref u8[] data){_ = text::equal(if(data.len==0){return 42;}else{return 77;},data);}";
    typed_policy_working(21,true,write);
    typed_policy_working(22,false,write);
    typed_policy_working(21,true,slice);
    typed_policy_working(22,false,slice);
    typed_policy_working(15,true,terminal_receiver);
    typed_policy_working(16,false,terminal_receiver);
    typed_policy_working(15,true,terminal_text);
    typed_policy_working(16,false,terminal_text);
}

@effects(filesystem)
fn void typed_policy_compile_fuel(){
    let policies::Policy policy=switch(config::read_policy(7)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var engine::Engine e=switch(engine::create_with_policy(policy)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] guest=b"module main;fn i32 main(){return 42;}";
    let ref u8[] input=b"module main;fn i32 main(ref u8[] data){return 42;}";
    // The source debit leaves less than the signature scanner's first batch.
    // Even an invalid first token cannot reach the scanner at this budget.
    expect_compile_fuel_limit(engine::check_values(ref e,b"@"));
    expect_compile_fuel_limit(engine::check_values(ref e,guest));
    expect_compile_fuel_limit(engine::compile_values(ref mut e,guest));
    expect_compile_fuel_limit(engine::check_value_input(ref e,input));
    expect_compile_fuel_limit(engine::compile_value_input(ref mut e,input));
    let engine::Snapshot state=switch(engine::inspect(ref mut e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let memory::Observation usage=switch(engine::program_memory(ref e)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(state.programs==0 && state.instances==0 && usage.program_bytes==0 && usage.program_peak==0);
    assert(engine::destroy(ref mut e).is_ok);
}

fn void typed_deadline_inside_batch(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize program=checked_id(engine::retain_values(ref mut e,verified_value_program()));
    let usize timed=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize control=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize deadline=clock::now()+100000000;
    let engine::Event initial=checked_event(engine::prepare_value_instance_until(ref mut e,timed,1048576,deadline));
    assert(checked_event(engine::prepare_value_instance(ref mut e,control,1048576)).remaining==initial.remaining);
    let engine::Event one=checked_event(engine::step_instance(ref mut e,control,1));
    assert(one.kind==4 && one.remaining<initial.remaining);
    let usize reserved=instance_bytes(ref e);
    // First check at step entry, second before the first visit, third before the second visit.
    unsafe{bc_typed_test_expire_on_read(deadline,3);};
    let engine::Event expired=finish_typed_step(ref mut e,timed,4096);
    unsafe{bc_typed_test_restore_clock();};
    assert(expired.kind==2 && expired.value==0 && expired.diagnostic.code.kind==errors::deadline_kind());
    assert(expired.remaining==one.remaining && instance_bytes(ref e)==reserved/2);
    assert(checked_event(engine::cancel_ready(ref mut e,timed)).diagnostic.code.kind==errors::deadline_kind());
    let engine::Event completed=finish_typed_step(ref mut e,control,64);
    assert(completed.kind==1 && completed.value==42 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,timed).is_ok && engine::destroy_instance(ref mut e,control).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_input_check(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let ref u8[] valid=b"module main;fn i32 main(ref u8[] data){_ = data[0];return 42;}";
    assert(engine::check_value_input(ref e,valid).is_ok);
    assert(!value_source::compile(valid).is_ok);
    assert(!engine::check_value_input(ref e,b"module main;fn i32 main(){return 0;}").is_ok);
    assert(!engine::check_value_input(ref e,b"module main;fn i32 main(ref mut u8[] data){return 0;}").is_ok);
    assert(!engine::check_value_input(ref e,b"module main;fn i32 main(ref i32[] data){return 0;}").is_ok);
    assert(!engine::check_value_input(ref e,b"module main;fn i32 main(ref u8[] a,ref u8[] b){return 0;}").is_ok);
    assert(!engine::check_value_input(ref e,b"module main;fn i32 main(ref u8[] a){return true;}").is_ok);
    assert(retained_bytes(ref e)==0 && instance_bytes(ref e)==0);
    assert(engine::destroy(ref mut e).is_ok);
}

fn void typed_input_execution(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let ref u8[] guest=b"module main;fn i32 main(ref u8[] data){if(data.len==0){return 0;}if(!text::valid_utf8(data)){return 255;}return data[..][0..1][0] as i32;}";
    let usize program=checked_id(engine::compile_value_input(ref mut e,guest));
    let usize first=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize second=checked_id(engine::create_instance(ref mut e,program,4000000));
    assert(!engine::prepare_value_instance(ref mut e,first,1048576).is_ok);
    assert(!engine::prepare_value_input(ref mut e,first,1,0,b"*").is_ok);
    assert(!engine::prepare_value_input(ref mut e,first,1048576,clock::now(),b"*").is_ok);
    assert(instance_bytes(ref e)==0);
    var u8[1] caller=[42;1];
    assert(checked_event(engine::prepare_value_input(ref mut e,first,1048576,0,ref caller)).kind==4);
    caller[0]=77;
    assert(checked_event(engine::prepare_value_input(ref mut e,second,1048576,0,ref caller)).kind==4);
    caller[0]=0;
    assert(checked_event(engine::step_instance(ref mut e,first,1)).kind==4);
    let engine::Event second_result=finish_typed_step(ref mut e,second,64);
    let engine::Event first_result=finish_typed_step(ref mut e,first,64);
    assert(first_result.kind==1 && first_result.value==42);
    assert(second_result.kind==1 && second_result.value==77);
    assert(first_result.remaining==second_result.remaining && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,first).is_ok && engine::destroy_instance(ref mut e,second).is_ok);

    let usize empty=checked_id(engine::create_instance(ref mut e,program,4000000));
    let usize cancelled=checked_id(engine::create_instance(ref mut e,program,4000000));
    assert(checked_event(engine::prepare_value_input(ref mut e,empty,1048576,0,b"")).kind==4);
    assert(checked_event(engine::prepare_value_input(ref mut e,cancelled,1048576,0,b"not returned")).kind==4);
    let engine::Event first_stop=checked_event(engine::cancel_ready(ref mut e,cancelled));
    // The input root reuses the proof from closing its final view. Legacy
    // cleanup also checks its empty arena header and 16 owner rows.
    let engine::Event stopped=settle_typed_count(ref mut e,cancelled,first_stop,153);
    assert(stopped.kind==3 && stopped.value==0);
    let engine::Event empty_result=finish_typed_step(ref mut e,empty,64);
    assert(empty_result.kind==1 && empty_result.value==0 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,empty).is_ok && engine::destroy_instance(ref mut e,cancelled).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_input_memory_boundary(){
    var engine::Engine e=owner_with_program_limit(8388608);
    let usize program=checked_id(engine::compile_value_input(ref mut e,
        b"module main;fn i32 main(ref u8[] data){return data[0] as i32;}"));
    let usize instance=checked_id(engine::create_instance(ref mut e,program,4000000));
    // Controller, root/frame/view metadata, empty entry and scratch charges,
    // then an empty input owner overlapping the rounded one-byte replacement.
    let usize exact=65536+4096+12288+4096+2*64+64+128;
    assert(switch(engine::prepare_value_input(ref mut e,instance,exact-1,0,b"*")){
        case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==13}
    });
    assert(instance_bytes(ref e)==0);
    assert(checked_event(engine::prepare_value_input(ref mut e,instance,exact,0,b"*")).kind==4);
    let engine::Event result=finish_typed_step(ref mut e,instance,64);
    assert(result.kind==1 && result.value==42 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,instance).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_input_deadline_during_copy(bool cleanup_fault){
    var engine::Engine e=owner_with_program_limit(8388608);
    let ref u8[] guest=b"module main;fn i32 main(ref u8[] data){return data[4096] as i32;}";
    let usize program=checked_id(engine::compile_value_input(ref mut e,guest));
    let usize instance=checked_id(engine::create_instance(ref mut e,program,4000000));
    var bytes::Buffer caller=bytes::empty();
    assert(bytes::resize_zeroed(ref mut caller,4097).is_ok);
    let usize deadline=clock::now()+100000000;
    // After four setup checks and the first 4 KiB copy, before the last byte.
    unsafe{bc_typed_test_expire_on_read(deadline,6);};
    if(cleanup_fault){unsafe{bc_typed_test_fail_cleanup();};}
    let Result<engine::Event,engine::Error> timed=engine::prepare_value_input(ref mut e,instance,1048576,deadline,bytes::view(ref caller));
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(timed){
        case .ok(_):{false}case .err(e):{e.status==4 && e.diagnostic.code.kind==errors::deadline_kind()}
    });
    assert(instance_bytes(ref e)==0);
    if(cleanup_fault){
        let engine::Event frozen=checked_event(engine::observe(ref mut e,instance));
        assert(frozen.kind==2 && frozen.diagnostic.code.kind==errors::engine_poisoned_kind());
        assert(switch(engine::create_instance(ref mut e,program,4000000)){
            case .ok(_):{false}case .err(e):{e.status==14}
        });
        assert(engine::destroy_instance(ref mut e,instance).is_ok);
        assert(engine::release_program(ref mut e,program).is_ok && retained_bytes(ref e)==0);
        assert(engine::destroy(ref mut e).is_ok);
        return;
    }
    bytes::view_mut(ref mut caller)[4096]=77;
    assert(checked_event(engine::prepare_value_input(ref mut e,instance,1048576,deadline,bytes::view(ref caller))).kind==4);
    bytes::view_mut(ref mut caller)[4096]=0;
    let engine::Event result=finish_typed_step(ref mut e,instance,64);
    assert(result.kind==1 && result.value==77 && instance_bytes(ref e)==0);
    assert(engine::destroy_instance(ref mut e,instance).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok && engine::destroy(ref mut e).is_ok);
}

fn void typed_policy_instances(ref mut engine::Engine e,ref runs::RunConfig run,ref runs::RunConfig foreign){
    let ref u8[] guest=returned_view_guest();
    let usize program=checked_id(engine::compile_value_input(e,guest));
    assert(!engine::create_instance(e,program,4000000).is_ok);
    assert(!engine::prepare_policy_value_instance(e,program,foreign,true,b"*").is_ok);
    assert(!engine::prepare_policy_value_instance(e,program,run,false,b"").is_ok);
    assert(!engine::prepare_policy_value_instance(e,program,run,true,b"**").is_ok);
    let usize start=100000000;
    let usize deadline=start+runs::run_limits(run).deadline_ms*10000;
    unsafe{bc_typed_test_advance_on_read(start,deadline,7);};
    expect_compile_timeout(engine::prepare_policy_value_instance(e,program,run,true,b"*"));
    unsafe{bc_typed_test_restore_clock();};
    let engine::Snapshot failed=switch(engine::inspect(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(failed.programs==1 && failed.instances==0 && failed.pins==0 && instance_bytes(e)==0);
    var u8[1] caller=[42;1];
    let usize first=checked_id(engine::prepare_policy_value_instance(e,program,run,true,ref caller));
    caller[0]=77;
    let usize second=checked_id(engine::prepare_policy_value_instance(e,program,run,true,ref caller));
    caller[0]=0;
    let usize charge=runs::run_limits(run).memory_bytes;
    let usize fuel=runs::run_limits(run).fuel;
    let engine::Event prepared=checked_event(engine::observe(e,first));
    assert(first==program+1 && instance_bytes(e)==2*charge && prepared.kind==4 && prepared.remaining<fuel);
    assert(engine::release_program(e,program).is_ok);
    assert(!engine::prepare_policy_value_instance(e,program,run,true,b"*").is_ok);
    let engine::Event first_result=finish_typed_step(e,first,64);
    assert(first_result.kind==1 && first_result.value==42 && instance_bytes(e)==charge);
    let engine::Event second_result=finish_typed_step(e,second,64);
    assert(second_result.kind==1 && second_result.value==77 && second_result.remaining==first_result.remaining);
    assert(instance_bytes(e)==0 && engine::destroy_instance(e,first).is_ok && engine::destroy_instance(e,second).is_ok);
    assert(retained_bytes(e)==0);

    let usize plain=checked_id(engine::compile_values(e,value_guest()));
    unsafe{bc_typed_test_advance_on_read(start,deadline,4);};
    expect_compile_timeout(engine::prepare_policy_value_instance(e,plain,run,false,b""));
    assert(unsafe{bc_typed_test_clock_reads()}==4 && instance_bytes(e)==0);
    unsafe{bc_typed_test_restore_clock();};
    let usize expired=checked_id(engine::prepare_policy_value_instance(e,plain,run,false,b""));
    assert(expired==plain+1);
    unsafe{bc_typed_test_advance_on_read(18446744073709551614,18446744073709551614,1);};
    let engine::Event stopped=finish_typed_step(e,expired,64);
    unsafe{bc_typed_test_restore_clock();};
    assert(stopped.kind==2 && stopped.diagnostic.code.kind==errors::deadline_kind() && instance_bytes(e)==0);
    assert(engine::destroy_instance(e,expired).is_ok && engine::release_program(e,plain).is_ok);
}

fn void typed_policy_preparation_cleanup_fault(ref mut engine::Engine e,ref runs::RunConfig run){
    let usize program=checked_id(engine::compile_value_input(e,returned_view_guest()));
    let usize first=checked_id(engine::prepare_policy_value_instance(e,program,run,true,b"*"));
    let engine::Event completed=finish_typed_step(e,first,64);
    assert(completed.kind==1 && completed.value==42 && instance_bytes(e)==0);
    let usize start=100000000;
    let usize deadline=start+runs::run_limits(run).deadline_ms*10000;
    // Expire at the publication check after the input view has been bound.
    unsafe{bc_typed_test_advance_on_read(start,deadline,7);bc_typed_test_fail_cleanup();};
    expect_compile_timeout(engine::prepare_policy_value_instance(e,program,run,true,b"*"));
    assert(unsafe{bc_typed_test_clock_reads()}==7);
    unsafe{bc_typed_test_restore_clock();};
    assert(switch(engine::inspect(e)){
        case .ok(v):{v.programs==1 && v.instances==1 && v.pins==1}case .err(_):{false}
    });
    assert(instance_bytes(e)==0);
    assert(switch(engine::prepare_policy_value_instance(e,program,run,true,b"*")){
        case .ok(_):{false}case .err(e):{e.status==14}
    });
    let engine::Event frozen=checked_event(engine::observe(e,first));
    assert(frozen.kind==1 && frozen.value==42 && frozen.remaining==completed.remaining);
    assert(engine::destroy_instance(e,first).is_ok && engine::release_program(e,program).is_ok);
    assert(retained_bytes(e)==0);
}

fn void expect_compile_busy(Result<usize,engine::Error> result){
    assert(switch(result){case .ok(_):{false}case .err(e):{e.status==3}});
}

fn host_catalog::Catalog empty_host_catalog(){
    return switch(host_catalog::parse(b"{\"schema\":\"brownie.catalog/1\",\"imports\":[]}")){
        case .ok(v):{v}case .err(_):{assert(false);empty_host_catalog()}
    };
}

@effects(filesystem)
fn void typed_compilation_slot(ref mut engine::Engine e,ref manifests::Project project,
    ref u8[] path,ref runs::RunConfig run,ref runs::RunConfig typed_run){
    var u8[2048] raw=[0;2048];
    var anchors::Root anchor=switch(anchors::open_project(path,ref mut raw)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let usize start=clock::now();
    let usize job=checked_id(engine::begin_compile_anchored_project_output(e,project,ref mut anchor,run,65536));
    let memory::Observation before=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(before.compile_source_bytes>0 && before.program_bytes==0);
    let ref u8[] guest=b"module main;fn i32 main(){return 42;}";
    let ref u8[] input_guest=b"module main;fn i32 main(ref u8[] data){return 42;}";

    unsafe{bc_typed_test_advance_on_read(start,start,1);};
    expect_compile_busy(engine::check_values(e,guest));
    expect_compile_busy(engine::check_value_input(e,input_guest));
    expect_compile_busy(engine::compile_values(e,guest));
    expect_compile_busy(engine::compile_value_input(e,input_guest));
    expect_compile_busy(engine::compile_values_until(e,input_guest,true,start-1));
    expect_compile_busy(engine::compile_project(e,project,b"",65536));
    expect_compile_busy(engine::compile_project_input(e,project,b"",65536));
    expect_compile_busy(engine::compile_project_output(e,project,b"",run,65536));
    expect_compile_busy(engine::compile_anchored_project_output(e,project,ref mut anchor,run,65536));
    let u32[8] digest=[0;8];
    expect_compile_busy(engine::compile_scalar_host(e,guest,empty_host_catalog(),ref digest,typed_run));
    let ir::Program code=ir::empty();
    expect_compile_busy(engine::retain_scalar_host(e,ref code,empty_host_catalog(),ref digest,typed_run));
    assert(unsafe{bc_typed_test_clock_reads()}==0);
    let memory::Observation after=switch(engine::program_memory(e)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(after.compile_source_bytes==before.compile_source_bytes &&
        after.tracked_bytes==before.tracked_bytes && after.tracked_peak==before.tracked_peak &&
        after.program_bytes==0 && after.program_peak==before.program_peak);
    assert(switch(engine::observe_compile(e,job)){
        case .ok(v):{v.batches==0 && v.program==0}case .err(_):{false}
    });

    assert(engine::cancel_compile(e,job).is_ok);
    assert(switch(engine::program_memory(e)){case .ok(v):{v.compile_source_bytes==0}case .err(_):{false}});
    assert(checked_id(engine::check_values(e,guest))>0);
    assert(checked_id(engine::check_value_input(e,input_guest))>0);
    let usize program=checked_id(engine::compile_value_input(e,input_guest));
    assert(engine::release_program(e,program).is_ok && retained_bytes(e)==0);
    assert(engine::detach_compile(e,job).is_ok);
    unsafe{bc_typed_test_restore_clock();};
}

@effects(console,filesystem)
fn i32 main(){
    typed_policy_token_limit();
    typed_policy_depth_limit();
    typed_policy_semantic_depth();
    typed_policy_annotation_depth();
    typed_policy_leaf_depth();
    typed_policy_record_depth();
    typed_policy_type_limit();
    typed_policy_compile_fuel();
    let ref u8[] loop=b"module main;fn i32 main(ref u8[] data){var bool again=false;while(again){break;}return data[0] as i32;}";
    let ref u8[] branch=b"module main;fn i32 main(ref u8[] data){if(data.len==0){return 42;}return data[0] as i32;}";
    let ref u8[] diagnostic=b"module main;fn i32 main(ref u8[] data){return (if(data.len==0){return 42;}else{return 0;})+1;}";
    typed_policy_working(11,true,loop);
    typed_policy_working(12,false,loop);
    typed_policy_working(13,true,branch);
    typed_policy_working(14,false,branch);
    typed_policy_working(15,true,diagnostic);
    typed_policy_working(16,false,diagnostic);
    let ref u8[] block_first=b"module main;fn i32 main(ref u8[] data){{if(data.len==0){return 42;}}{if(data.len==1){return 43;}}return 77;}";
    let ref u8[] branch_first=b"module main;fn i32 main(ref u8[] data){if(data.len==0){return 42;}{var i32 x=43;}return 77;}";
    typed_policy_working(17,true,block_first);
    typed_policy_working(18,false,block_first);
    typed_policy_working(17,true,branch_first);
    typed_policy_working(18,false,branch_first);
    let ref u8[] condition=b"module main;fn i32 main(ref u8[] data){if(if(data.len==0){true}else{false}){return 42;}return 77;}";
    let ref u8[] selection=b"module main;fn i32 main(ref u8[] data){switch(.some(if(data.len==0){42}else{77})){case .some(n):{return n;}case .none:{return 0;}}}";
    let ref u8[] terminal_loop=b"module main;fn i32 main(ref u8[] data){while(if(data.len==0){return 42;}else{return 77;}){break;}}";
    typed_policy_working(17,true,condition);
    typed_policy_working(18,false,condition);
    typed_policy_working(17,true,selection);
    typed_policy_working(18,false,selection);
    typed_policy_working(19,true,terminal_loop);
    typed_policy_working(20,false,terminal_loop);
    let ref u8[] operand_first=b"module main;fn i32 main(ref u8[] data){var i32 n=if(data.len==0){42}else{77};n=if(data.len==1){43}else{n};return n;}";
    let ref u8[] paths_first=b"module main;fn i32 main(ref u8[] data){if(data.len==0){return 42;}return if(data.len==1){43}else{77};}";
    typed_policy_working(17,true,operand_first);
    typed_policy_working(18,false,operand_first);
    typed_policy_working(17,true,paths_first);
    typed_policy_working(18,false,paths_first);
    typed_binary_working();
    typed_call_working();
    typed_builtin_operand_working();
    typed_origin_fuel();
    typed_origin_deadline();
    typed_frame_layout_fuel();
    typed_retention_fuel();
    typed_scratch_reuse();
    typed_root_cleanup();
    typed_frame_cleanup();
    typed_legacy_cleanup();
    typed_proof_classification_fuel();
    typed_catalog_fuel();
    typed_structural_proof_fuel();
    typed_proof_preparation_deadline();
    typed_canonical_metadata_deadline(true);
    typed_canonical_metadata_deadline(false);
    typed_flow_coverage_budget(false);
    typed_flow_coverage_budget(true);
    typed_nested_lowering_fuel();
    typed_statement_fuel();
    typed_scope_cleanup_budget();
    typed_function_exit_budget();
    typed_return_emission_budget();
    typed_propagation_patch_budget();
    typed_propagation_exit();
    typed_terminal_binary_budget();
    typed_primary_budget();
    typed_name_budget();
    typed_binding_name_budget();
    typed_parameter_name_budget();
    typed_function_entry_budget();
    typed_result_enforcement_budget();
    typed_function_finish_budget();
    typed_property_budget();
    typed_terminal_call_budget(b"module main;fn i32 first(i32 n,ref u8[] data){return n;}fn i32 main(ref u8[] data){return first(if(true){return 42;}else{return 0;},ref data) /* trivia after call */ ;}",true,0);
    typed_terminal_call_budget(b"module main;fn i32 main(ref u8[] data){_ = text::equal(if(true){return 42;}else{return 0;},data) /* trivia after call */ ;}",true,2);
    typed_terminal_call_budget(b"module main;fn i32 main(){let s=bytes::empty();_ = (if(true){return 42;}else{return 0;}).append(ref s.view()) /* trivia after call */ ;}",false,0);
    typed_loop_compile_budget();
    typed_loop_post_rewind_budget();
    typed_loop_origin_budget();
    typed_loop_carrier_patch_budget();
    typed_loop_snapshot_budget();
    typed_path_save_budget();
    typed_path_release_budget();
    typed_path_fork_budget();
    typed_dead_operand_fork_budget();
    typed_diagnostic_binding_copy_budget();
    typed_path_selection_budget();
    typed_path_merge_budget();
    typed_branch_peer_patches();
    typed_branch_trim_budget(0);
    typed_branch_trim_budget(1);
    typed_branch_trim_budget(2);
    typed_tag_commit_budget();
    typed_buffer_copy_snapshot_budget(false,0,0);
    typed_buffer_copy_snapshot_budget(false,2,3);
    typed_buffer_copy_snapshot_budget(true,0,0);
    typed_buffer_copy_snapshot_budget(true,2,0);
    typed_buffer_copy_snapshot_budget(true,37,3);
    typed_buffer_copy_snapshot_budget(true,39,0);
    typed_loop_edge_budget(true);
    typed_loop_edge_budget(false);
    typed_loop_transfer_cleanup_budget(true,false);
    typed_loop_transfer_cleanup_budget(false,false);
    typed_loop_transfer_cleanup_budget(false,true);
    typed_boolean_compile_budget();
    typed_boolean_execution();
    typed_branch_compile_budget();
    typed_standalone_block_budget();
    typed_block_lookahead_budget();
    typed_expression_lookaheads();
    typed_annotation_fuel();
    typed_view_annotation_fuel();
    typed_catalog_intern_budget();
    typed_scalar_materialization_budget();
    typed_scalar_read_budget();
    typed_view_capture_budget();
    typed_view_formal_budget();
    typed_view_return_budget();
    typed_view_discard_budget(false);
    typed_view_discard_budget(true);
    typed_result_discard_budget(false);
    typed_result_discard_budget(true);
    typed_named_capture_budget(true);
    typed_named_capture_budget(false);
    typed_join_transfer_budget(false);
    typed_join_transfer_budget(true);
    typed_view_join_budget();
    typed_view_replacement_budget();
    typed_assignment_budget();
    typed_owner_slot_budget();
    typed_call_finish_budget(0);
    typed_call_finish_budget(1);
    typed_call_finish_budget(5);
    typed_call_finish_budget(6);
    typed_call_finish_budget(41);
    typed_view_call_finish_budget(0);
    typed_view_call_finish_budget(1);
    typed_view_call_finish_budget(2);
    typed_view_call_finish_budget(3);
    typed_call_owned_handoff_budget(false);
    typed_call_owned_handoff_budget(true);
    typed_buffer_finish_budget();
    typed_buffer_loan_budget();
    typed_buffer_publication_budget(100);
    typed_buffer_publication_budget(101);
    typed_buffer_publication_budget(102);
    typed_view_effect_budget(true);
    typed_view_effect_budget(false);
    typed_view_scalar_publication_budget();
    typed_view_range_publication_budget();
    typed_view_lexical_budget();
    retained_value_ownership();
    typed_compile_deadline();
    typed_frame_layout_deadline();
    typed_cleanup_first_cause(0);
    typed_cleanup_first_cause(1);
    typed_cleanup_first_cause(2);
    typed_cleanup_first_cause(3);
    typed_stop_before_publication(0);
    typed_stop_before_publication(1);
    typed_stop_before_publication(2);
    typed_deadline();
    typed_deadline_inside_batch();
    typed_input_check();
    typed_input_execution();
    typed_input_memory_boundary();
    typed_input_deadline_during_copy(false);
    typed_input_deadline_during_copy(true);
    shutdown_tests::shutdown_matches_original_for_all_pool_sizes_faults_partial_progress_and_retirement();
    let policies::Policy ceiling=switch(config::read_policy(1)){case .ok(v):{v}case .err(_):{return 1;}};
    let runs::RunConfig run=switch(config::read_run(2,ref ceiling)){case .ok(v):{v}case .err(_):{return 2;}};
    let runs::RunConfig typed_run=switch(config::read_run(4,ref ceiling)){case .ok(v):{v}case .err(_):{return 13;}};
    let usize compile_ms=policies::compile_limits(ref ceiling).deadline_ms;
    var engine::Engine e=switch(engine::create_with_policy(ceiling)){case .ok(v):{v}case .err(_):{return 3;}};
    typed_policy_compile_deadline(ref mut e,compile_ms);
    typed_policy_register_deadline();
    typed_policy_instances(ref mut e,ref typed_run,ref run);
    var u8[3072] path=[0;3072];
    let usize length=switch(process::arg(3,ref mut path)){case .ok(v):{v}case .err(_):{return 4;}};
    var u8[2048] raw=[0;2048];
    var anchors::Root anchor=switch(anchors::open_project(ref path[..length],ref mut raw)){
        case .ok(v):{v}case .err(_):{return 5;}
    };
    let manifests::Project project=switch(manifests::parse(ref raw[..anchors::manifest_bytes(ref anchor)])){
        case .ok(v):{v}case .err(_):{return 6;}
    };
    typed_compilation_slot(ref mut e,ref project,ref path[..length],ref run,ref typed_run);
    let usize program=switch(engine::compile_anchored_project_output(ref mut e,ref project,ref mut anchor,ref run,65536)){
        case .ok(v):{v}case .err(_):{return 7;}
    };
    var usize no_charge=0;
    let input::Snapshot payload=switch(input::snapshot(b"A\x00",2,0,ref mut no_charge)){
        case .ok(v):{v}case .err(_):{return 8;}
    };
    let usize instance=switch(engine::prepare_granted_instance(ref mut e,program,ref run,payload)){
        case .ok(v):{v}case .err(_):{return 9;}
    };
    while(true){
        let engine::Event event=switch(engine::step_instance(ref mut e,instance,4096)){
            case .ok(v):{v}case .err(_):{return 10;}
        };
        if(event.kind==4){continue;}
        if(event.kind!=1 || event.value!=77){return 11;}
        break;
    }
    let engine::Output result=switch(engine::take_output(ref mut e,instance)){
        case .ok(v):{v}case .err(_):{return 12;}
    };
    assert(engine::output_available(ref result) && bytes::equal(engine::output_view(ref result),b"A\x00"));
    assert(engine::destroy_instance(ref mut e,instance).is_ok);
    assert(engine::release_program(ref mut e,program).is_ok);
    typed_policy_preparation_cleanup_fault(ref mut e,ref typed_run);
    assert(engine::destroy(ref mut e).is_ok);
    return 0;
}
