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
