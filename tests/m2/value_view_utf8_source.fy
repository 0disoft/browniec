module tests::m2::value_view_utf8_source;
import value_source as source;
import value_ir as values;
import errors as errors;
import buffer_growth as growth;
import verifier as verifier;
import vm as vm;

fn void run(ref u8[] input,usize expected_scans,bool raw){
    run_predicate(input,127,expected_scans,raw);
}
fn void run_predicate(ref u8[] input,u8 op,usize expected_scans,bool raw){
    let Result<values::Program,errors::Error> compiled=if(raw){source::compile_raw(input)}else{source::compile(input)};
    switch(compiled){
        case .err(_):{assert(false);}
        case .ok(unit):{
            var usize scans=0;
            var usize pc=0;
            while(pc<unit.body.count){
                if(unit.body.code[pc*8]==op){scans+=1;}
                pc+=1;
            }
            assert(scans==expected_scans && verifier::inspect_values(ref unit).is_ok);
            let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
            assert(switch(vm::run_values(ref unit,4000000,0,limits)){
                case .ok(v):{v==42}case .err(_):{false}
            });
        }
    };
}

@test fn void text_predicate_checks_selected_views_and_closes_temporaries(){
    let ref u8[] windows=b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(255);_ = b.push(194);_ = b.push(162);{let v=b.view();if(text::valid_utf8(v) || text::valid_utf8(v[1..2]) || !text::valid_utf8(v[1..]) || !text::valid_utf8(v[3..])){return 0;}if(v[0]!=255){return 0;}}if(!text::valid_utf8(b.view()[1..])){return 0;}b.write(0,42);return b.read(0) as i32;}";
    run(windows,5,false);
    run(windows,5,true);
}

@test fn void text_predicate_handles_calls_loops_and_terminal_arguments(){
    run(b"module main;fn bool valid(ref u8[] v){return text::valid_utf8(v);}fn i32 main(){let b=bytes::empty();let v=b.view();var n=0;while(n<2){if(!text::valid_utf8(v) || !valid(ref v)){return 0;}n+=1;}return 42;}",2,false);
    run(b"module main;fn i32 main(){let b=bytes::empty();_ = text::valid_utf8(b.view()[if(true){return 42;}else{return 0;}..]);}",0,false);
}

@test fn void text_predicate_requires_readonly_byte_views_and_bool_contexts(){
    assert(!source::compile(b"module main;fn i32 main(){_ = text::valid_utf8(42);return 42;}").is_ok);
    assert(!source::compile(b"module main;fn i32 main(){let b=bytes::empty();_ = text::valid_utf8(b);return 42;}").is_ok);
    assert(!source::compile(b"module main;fn i32 main(){let b=bytes::empty();_ = text::valid_utf8(ref mut b);return 42;}").is_ok);
    assert(!source::compile(b"module main;fn i32 main(){let b=bytes::empty();return text::valid_utf8(b.view());}").is_ok);
}

@test fn void text_equality_compares_exact_windows_and_releases_temporaries(){
    let ref u8[] guest=b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(255);_ = b.push(0);_ = b.push(255);{let v=b.view();if(!text::equal(v[..1],v[2..]) || text::equal(v[..1],v[1..2]) || text::equal(v[..1],v[..2])){return 0;}}if(!text::equal(b.view()[3..],bytes::view(ref bytes::empty()))){return 0;}b.write(0,42);return b.read(0) as i32;}";
    run_predicate(guest,128,4,false);
    run_predicate(guest,128,4,true);
}

@test fn void text_equality_keeps_the_original_left_view_during_right_evaluation(){
    let ref u8[] guest=b"module main;fn i32 main(){var a=bytes::empty();var b=bytes::empty();_ = a.push(42);_ = b.push(7);var ref u8[] v=a.view();let same=text::equal(v,if(true){v=b.view();a.view()}else{v=b.view();a.view()});a.write(0,42);if(same && v[0]==7){return a.read(0) as i32;}return 0;}";
    run_predicate(guest,128,1,false);
    run_predicate(guest,128,1,true);
}

fn void reject_equality(ref u8[] input){
    assert(!source::compile(input).is_ok);
}

@test fn void text_equality_preserves_terminal_exits_and_checks_types(){
    let ref u8[] left=b"module main;fn i32 main(){let b=bytes::empty();_ = text::equal(if(true){return 42;}else{return 0;},b.view());}";
    let ref u8[] right=b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();_ = text::equal(v,if(true){return 42;}else{return 0;});}";
    run_predicate(left,128,0,false);
    run_predicate(left,128,0,true);
    run_predicate(right,128,0,false);
    reject_equality(b"module main;fn i32 main(){_ = text::equal(if(true){return 42;}else{return 0;},3);}");
    reject_equality(b"module main;fn i32 main(){let b=bytes::empty();_ = text::equal(b.view(),ref mut b);return 42;}");
    reject_equality(b"module main;fn i32 main(){let b=bytes::empty();return text::equal(b.view(),b.view());}");
}
