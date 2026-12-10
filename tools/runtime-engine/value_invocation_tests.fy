module tests::m2::value_invocation;
import value_source as source;
import value_program as programs;
import value_invocation as invocation;
import buffer_growth as growth;
import errors as errors;
import std::bytes as bytes;

fn programs::Program admitted(ref u8[] guest){
    switch(source::compile(guest)){
        case .ok(unit):{switch(programs::retain(ref unit)){
            case .ok(p):{return p;}
            case .err(_):{assert(false);}
        };}
        case .err(_):{assert(false);}
    };
    return programs::absent();
}
fn invocation::Invocation prepared(ref programs::Program p){
    return switch(prepare_scalar(p)){
        case .ok(v):{v}
        case .err(_):{assert(false);prepared(p)}
    };
}
fn Result<invocation::Invocation,errors::Error> prepare_scalar(ref programs::Program p){
    let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    var invocation::Preparation plan=invocation::plan_entry(p,4000000,0,limits,.none)?;
    discard invocation::admit_entry(p,ref mut plan)?;
    var bool cleanup_failed=false;
    return invocation::prepare_entry(p,plan,b"",0,ref mut cleanup_failed);
}
fn usize run_until_return(ref mut invocation::Invocation instance,ref programs::Program p,usize visits){
    var usize steps=0;
    while(steps<128){
        let invocation::Outcome event=invocation::advance(instance,p,visits,256);
        if(event.phase==1){
            assert(event.value==42 && invocation::observe(instance).done);
            return invocation::observe(instance).remaining;
        }
        assert(event.phase==0 && event.value==0);
        steps+=1;
    }
    assert(false);return 0;
}

@test fn void value_invocations_share_code_and_isolate_pending_scans(){
    let ref u8[] guest=b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(41);_ = b.push(42);_ = b.push(43);let v=b.view();if(!text::equal(v,v)){return 0;}return 42;}";
    let programs::Program p=admitted(guest);
    let programs::Program other=admitted(guest);
    var invocation::Invocation first=prepared(ref p);
    var invocation::Invocation second=prepared(ref p);
    let invocation::Progress before=invocation::observe(ref first);
    assert(invocation::advance(ref mut first,ref other,1,1).phase==4);
    assert(invocation::advance(ref mut first,ref p,0,1).phase==4);
    assert(invocation::observe(ref first).remaining==before.remaining);
    var usize visits=0;
    while(!invocation::observe(ref first).scanning && visits<128){
        assert(invocation::advance(ref mut first,ref p,1,1).phase==0);
        visits+=1;
    }
    let invocation::Progress scanning=invocation::observe(ref first);
    assert(scanning.scanning && !scanning.done);
    let usize second_fuel=run_until_return(ref mut second,ref p,64);
    assert(invocation::observe(ref first).pc==scanning.pc && invocation::observe(ref first).remaining==scanning.remaining);
    assert(invocation::advance(ref mut first,ref p,1,1).phase==0);
    assert(invocation::observe(ref first).remaining==scanning.remaining);
    let invocation::Outcome cancelled=invocation::cancel(ref mut first,ref p);
    assert(cancelled.phase==3 && cancelled.value==0 && invocation::observe(ref first).done);
    assert(invocation::advance(ref mut first,ref p,1,1).phase==4);
    assert(invocation::cancel(ref mut first,ref p).phase==4);
    var invocation::Invocation third=prepared(ref p);
    assert(run_until_return(ref mut third,ref p,1)==second_fuel);
}

fn usize failed_balance(ref programs::Program p,usize visits,u8 kind,usize debit){
    var invocation::Invocation state=prepared(p);
    let usize initial=invocation::observe(ref state).remaining;
    var usize attempt=0;
    while(attempt<128){
        let usize before=invocation::observe(ref state).remaining;
        let invocation::Outcome result=invocation::advance(ref mut state,p,visits,256);
        let invocation::Progress after=invocation::observe(ref state);
        if(result.phase==2){
            assert(result.error.kind==kind && result.value==0 && after.done && after.remaining<initial);
            if(visits==1){assert(before-after.remaining==debit);}
            assert(invocation::advance(ref mut state,p,1,256).phase==4);
            assert(invocation::observe(ref state).remaining==after.remaining);
            return after.remaining;
        }
        assert(result.phase==0);
        attempt+=1;
    }
    assert(false);return 0;
}

@test fn void guest_failure_keeps_debits_from_the_entire_batch(){
    {
        let programs::Program p=admitted(b"module main;fn i32 main(){let i32 n=0;return 42/n;}");
        assert(failed_balance(ref p,1,7,1)==failed_balance(ref p,64,7,1));
    }
    {
        let programs::Program p=admitted(b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();_ = v[0];return 42;}");
        assert(failed_balance(ref p,1,14,256)==failed_balance(ref p,64,14,256));
    }
}

@test fn void predicates_share_one_scan_allowance_per_batch(){
    let programs::Program p=admitted(b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(65);_ = b.push(66);_ = b.push(67);let v=b.view();if(!text::valid_utf8(v)){return 0;}if(!text::equal(v,v)){return 0;}return 42;}");
    var invocation::Invocation limited=prepared(ref p);
    var invocation::Invocation control=prepared(ref p);
    let invocation::Outcome first=invocation::advance(ref mut limited,ref p,64,4);
    let invocation::Progress held=invocation::observe(ref limited);
    assert(first.phase==0 && first.value==0 && held.scanning && !held.done);
    assert(programs::code(ref p).body.code[held.pc*8]==128);
    let invocation::Outcome second=invocation::advance(ref mut limited,ref p,64,2);
    assert(second.phase==1 && second.value==42 && !invocation::observe(ref limited).scanning);
    assert(invocation::observe(ref limited).remaining==run_until_return(ref mut control,ref p,64));
}

fn programs::Program admitted_buffer(){
    let ref u8[] guest=b"module main;fn Buffer main(ref u8[] data){var b=bytes::empty();_ = b.append(ref data);return b;}";
    switch(source::compile_buffer_output(guest,true)){
        case .ok(unit):{switch(programs::retain_buffer_output(ref unit,true)){
            case .ok(p):{return p;}
            case .err(_):{assert(false);}
        };}
        case .err(_):{assert(false);}
    };
    return programs::absent();
}
fn invocation::Invocation prepared_buffer(ref programs::Program p,ref u8[] input){
    return switch(invocation::prepare_buffer(p,input,4000000,growth::Limits{.object=4096,.instance=1048576,.engine=1048576})){
        case .ok(v):{v}
        case .err(_):{assert(false);prepared_buffer(p,input)}
    };
}

fn bool step_buffer(ref mut invocation::Invocation state,ref mut invocation::BufferReturn work,
    ref mut bytes::Buffer output,ref programs::Program p){
    return switch(invocation::advance_buffer(state,work,output,p,false)){
        case .ok(done):{done}
        case .err(_):{assert(false);false}
    };
}
@test fn void buffer_return_resumes_copy_and_finishes_before_publication(){
    let programs::Program p=admitted_buffer();
    var u8[600] payload=[165;600];
    payload[255]=0;payload[256]=255;payload[512]=79;payload[599]=3;
    var invocation::Invocation state=prepared_buffer(ref p,ref payload);
    var invocation::BufferReturn work=invocation::buffer_return(600);
    var bytes::Buffer output=bytes::empty();
    var usize calls=0;
    var usize copies=0;
    while(calls<512){
        let usize before=bytes::len(ref output);
        let bool done=step_buffer(ref mut state,ref mut work,ref mut output,ref p);
        let usize after=bytes::len(ref output);
        if(after>before){
            assert(!done && !invocation::observe(ref state).done);
            assert(after-before==if(copies<2){256}else{88});
            copies+=1;
        }
        if(done){
            assert(copies==3 && before==600 && invocation::observe(ref state).done);
            assert(bytes::equal(bytes::view(ref output),ref payload));
            assert(!invocation::advance_buffer(ref mut state,ref mut work,ref mut output,ref p,false).is_ok);
            return;
        }
        calls+=1;
    }
    assert(false);
}

fn bool cancel_buffer_at(ref programs::Program p,ref u8[] payload,usize copied){
    var invocation::Invocation state=prepared_buffer(p,payload);
    var invocation::BufferReturn work=invocation::buffer_return(payload.len);
    var bytes::Buffer output=bytes::empty();
    var usize steps=0;
    while(bytes::len(ref output)<copied && steps<512){
        assert(!step_buffer(ref mut state,ref mut work,ref mut output,p));
        steps+=1;
    }
    assert(bytes::len(ref output)==copied && !invocation::observe(ref state).done);
    steps=0;
    while(steps<512){
        // Signal only once. Neither a paused copy nor cleanup can resume publication.
        switch(invocation::advance_buffer(ref mut state,ref mut work,ref mut output,p,steps==0)){
            case .ok(done):{assert(!done && !invocation::observe(ref state).done);}
            case .err(e):{
                return e.kind==errors::cancelled_kind() && invocation::observe(ref state).done &&
                    bytes::len(ref output)==copied;
            }
        };
        assert(bytes::len(ref output)==copied);
        steps+=1;
    }
    return false;
}
@test fn void buffer_return_cancellation_latches_during_copy_and_cleanup(){
    let programs::Program p=admitted_buffer();
    let u8[600] payload=[42;600];
    assert(cancel_buffer_at(ref p,ref payload,0));
    assert(cancel_buffer_at(ref p,ref payload,256));
    assert(cancel_buffer_at(ref p,ref payload,600));
}
