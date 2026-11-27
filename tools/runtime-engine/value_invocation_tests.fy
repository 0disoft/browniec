module tests::m2::value_invocation;
import value_source as source;
import value_program as programs;
import value_invocation as invocation;
import buffer_growth as growth;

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
    return switch(invocation::prepare(p,4000000,0,growth::Limits{.object=4096,.instance=1048576,.engine=1048576})){
        case .ok(v):{v}
        case .err(_):{assert(false);prepared(p)}
    };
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
