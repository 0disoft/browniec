module tests::m2::value_bottom_source;
import value_source as source;
import value_source_context as context;
import value_ir as values;
import verifier as verifier;
import vm as vm;
import buffer_growth as growth;
import ir as ir;
import compiler as public_compiler;

fn values::Program compiled(ref u8[] input){return switch(source::compile(input)){
    case .ok(p):{p}case .err(_):{assert(false);compiled(input)}
};}
fn void value(ref u8[] input){
    let values::Program p=compiled(input);
    assert(verifier::inspect_values(ref p).is_ok);
    let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    assert(switch(vm::run_values(ref p,10000000,0,limits)){case .ok(v):{v==42}case .err(_):{false}});
}
fn void rejected(ref u8[] input){assert(switch(source::compile(input)){
    case .ok(_):{false}case .err(e):{e.offset<=input.len}
});}
fn usize count(ref values::Program p,u8 op){let ref ir::Program body=ref p.body;
    var usize i=0;var usize n=0;while(i<body.count){if(body.code[i*8]==op){n+=1;}i+=1;}return n;
}

@test fn void bottom_is_distinct_from_void_and_accepts_any_expected_domain(){
    let context::Value b=context::bottom();let context::Value v=context::nothing();
    assert(b.bottom && !b.nothing && !b.typed && b.binding==64 && b.value==256);
    assert(v.nothing && !v.bottom);
    assert(context::expected(b,0,0).is_ok && context::expected(b,65,0).is_ok);
    assert(!context::expected(v,0,0).is_ok && !context::expected(v,65,0).is_ok);
}
@test fn void both_return_if_and_switch_need_no_destination_or_outer_return(){
    let values::Program p=compiled(b"module main;fn i32 main(){return if(true){return 42;}else{return 0;};}");
    assert(verifier::inspect_values(ref p).is_ok);
    assert(count(ref p,8)==2 && count(ref p,18)==0 && count(ref p,17)==0);
    value(b"module main;fn i32 main(){return if(false){return 0;}else{return 42;};}");
    value(b"module main;fn i32 main(){return switch(.some(1)){case .some(n):{return n+41;}case .none:{return 0;}};}");
    value(b"module main;fn i32 main(){let Option<i32> o=.none;return switch(o){case .some(_):{return 0;}case .none:{return 42;}};}");
}
@test fn void nested_bottom_tails_and_else_if_suffixes_compose(){
    value(b"module main;fn i32 main(){return if(true){if(false){return 0;}else{return 42;}}else{0};}");
    value(b"module main;fn i32 main(){return if(false){0}else if(false){return 0;}else{return 42;};}");
    value(b"module main;fn i32 main(){return if(false){if(true){return 0;}else{return 0;}}else{42};}");
    value(b"module main;fn i32 main(){return switch(.some(1)){case .some(_):{if(true){return 42;}else{return 0;}}case .none:{0}};}");
    value(b"module main;fn i32 main(){return if(true){switch(.some(1)){case .some(_):{return 42;}case .none:{return 0;}}}else{0};}");
}
@test fn void declarations_discard_and_assignments_do_not_capture_dead_results(){
    value(b"module main;fn i32 main(){let i32 dead=if(true){return 42;}else{return 0;};}");
    value(b"module main;fn i32 main(){let dead=switch(.some(1)){case .some(_):{return 42;}case .none:{return 0;}};}");
    value(b"module main;fn i32 main(){_ = if(false){return 0;}else{return 42;};}");
    value(b"module main;fn i32 main(){var n=0;n=if(true){return 42;}else{return 0;};}");
    value(b"module main;fn i32 main(){var b=bytes::empty();b=if(true){return 42;}else{return 0;};}");
    value(b"module main;fn i32 main(){let b=bytes::empty();var v=bytes::view(ref b);v=if(true){return 42;}else{return 0;};}");
}
@test fn void owned_and_view_return_contexts_preserve_real_terminal_cleanup(){
    value(b"module main;fn Buffer make(bool c){let scratch=bytes::empty();return if(c){return bytes::empty();}else{return bytes::empty();};}fn i32 main(){let b=make(true);if(bytes::len(ref b)==0){return 42;}return 0;}");
    value(b"module main;fn Option<Buffer> make(){return .some(if(true){return .none;}else{return .some(bytes::empty());});}fn i32 main(){switch(make()){case .some(_):{return 0;}case .none:{return 42;}}}");
    // Regression: fully terminal shared returns used to require a join value.
    value(b"module main;fn ref u8[] pick(ref u8[] v,bool c){return if(c){return v;}else{return v[..];};}fn i32 main(){let b=bytes::empty();let r=pick(ref bytes::view(ref b),true);if(r.len==0){return 42;}return 0;}");
    value(b"module main;fn ref u8[] pick(ref u8[] v,bool c){return if(c){return v;}else{return v[..];};}fn i32 main(){let b=bytes::empty();let r=pick(ref bytes::view(ref b),false);if(r.len==0){return 42;}return 0;}");
    value(b"module main;fn ref u8[] pick(ref u8[] v){return switch(.some(1)){case .some(_):{return v;}case .none:{return v[..];}};}fn i32 main(){let b=bytes::empty();let r=pick(ref bytes::view(ref b));if(r.len==0){return 42;}return 0;}");
}
@test fn void operand_and_last_call_argument_bottom_skip_enclosing_work(){
    value(b"module main;fn i32 main(){return 1+(if(true){return 42;}else{return 0;});}");
    value(b"module main;fn i32 main(){return -(if(false){return 0;}else{return 42;});}");
    value(b"module main;fn i32 never(Buffer b,i32 n){return 0;}fn i32 main(){return never(bytes::empty(),if(true){return 42;}else{return 0;});}");
    value(b"module main;fn i32 never(ref u8[] v,i32 n){return 0;}fn i32 main(){return never(ref bytes::view(ref bytes::empty()),if(true){return 42;}else{return 0;});}");
}
fn void terminal_property(ref u8[] input,bool raw,usize expected_drops){
    let values::Program p=switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(v):{v}case .err(_):{assert(false);compiled(input)}
    };
    assert(count(ref p,98)==0 && count(ref p,110)==0 && count(ref p,8)==2);
    assert(count(ref p,90)==expected_drops);
    assert(verifier::inspect_values(ref p).is_ok);
    let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    assert(switch(vm::run_values(ref p,10000000,0,limits)){case .ok(v):{v==42}case .err(_):{false}});
}

@test fn void final_properties_of_terminal_receivers_validate_without_reading_values(){
    var usize i=0;
    while(i<2){
        terminal_property(b"module main;fn i32 main(){let b=bytes::empty();let dead=(if(true){return 42;}else{return 0;}).len;}",i==0,2);
        terminal_property(b"module main;fn i32 main(){let dead=(if(false){return 0;}else{return 42;}).is_ok;}",i==0,0);
        terminal_property(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).is_err;}",i==0,0);
        terminal_property(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).is_some;}",i==0,0);
        terminal_property(b"module main;fn i32 main(){let dead=(if(false){return 0;}else{return 42;}).is_none;}",i==0,0);
        terminal_property(b"module main;fn i32 main(){let b=bytes::empty();let dead=(if(true){return 42;}else{return 0;}).len.is_some.is_ok;}",i==0,2);
        i+=1;
    }
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).oops;}");
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).;}");
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).is_ok();}");
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).len.is_some.unknown;}");
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;}).len.is_some();}");
    value(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;})[0];}");
    rejected(b"module main;fn i32 main(){let dead=(if(true){return 42;}else{return 0;})?;}");
    rejected(b"module main;fn void run(){}fn i32 main(){let dead=run().len;return 42;}");
}

@test fn void short_circuit_bottom_keeps_skip_edge_and_never_replays_effects(){
    value(b"module main;fn i32 main(){var n=0;let c=false && if(true){n+=1;return 0;}else{return 0;};if(!c && n==0){return 42;}return 0;}");
    value(b"module main;fn i32 main(){var n=0;let c=true || if(true){n+=1;return 0;}else{return 0;};if(c && n==0){return 42;}return 0;}");
    value(b"module main;fn i32 main(){let c=true && if(true){return 42;}else{return 0;};return 0;}");
    value(b"module main;fn i32 main(){let c=false || if(false){return 0;}else{return 42;};return 0;}");
}

fn values::Program lowered(ref u8[] input,bool raw){
    return switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(p):{p}case .err(_):{assert(false);compiled(input)}
    };
}

struct TerminalCounts { usize instructions; usize registers; usize[13] operations; }
fn TerminalCounts terminal_counts(ref u8[] input,bool raw){
    let values::Program p=lowered(input,raw);
    assert(verifier::inspect_values(ref p).is_ok);
    let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    assert(switch(vm::run_values(ref p,10000000,0,limits)){case .ok(v):{v==42}case .err(_):{false}});
    return TerminalCounts{.instructions=p.body.count,.registers=p.body.registers,
        .operations=[count(ref p,90),count(ref p,92),count(ref p,94),count(ref p,98),
            count(ref p,99),count(ref p,100),count(ref p,101),count(ref p,102),count(ref p,103),
            count(ref p,104),count(ref p,106),count(ref p,110),count(ref p,111)]};
}

fn void terminal_equivalent(ref u8[] input,ref u8[] baseline,bool raw){
    let TerminalCounts actual=terminal_counts(input,raw);
    let TerminalCounts expected=terminal_counts(baseline,raw);
    assert(actual.instructions==expected.instructions && actual.registers==expected.registers);
    var usize i=0;
    while(i<actual.operations.len){assert(actual.operations[i]==expected.operations[i]);i+=1;}
}

@test fn void readonly_buffer_methods_reuse_namespace_operations(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn Buffer make(){return bytes::empty();}fn i32 main(){if((make()).len()==0){return 42;}return 0;}",
            b"module main;fn Buffer make(){return bytes::empty();}fn i32 main(){if(bytes::len(ref (make()))==0){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);if(b.view()[0]==42){return 42;}return 0;}",
            b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);if(bytes::view(ref b)[0]==42){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);let r=b.copy();bytes::write(ref mut b,0,0);switch(r){case .ok(c):{if(c.view()[0]==42){return 42;}return 0;}case .err(_):{return 0;}}}",
            b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);let r=bytes::copy(ref b);bytes::write(ref mut b,0,0);switch(r){case .ok(c):{if(bytes::view(ref c)[0]==42){return 42;}return 0;}case .err(_):{return 0;}}}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();_ = (if(true){return 42;}else{return 0;}).copy().view().len();}",
            b"module main;fn i32 main(){let b=bytes::empty();_ = if(true){return 42;}else{return 0;};}",raw);
        i+=1;
    }
}
fn void method_rejected(ref u8[] input,bool raw){
    assert(switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(_):{false}case .err(e):{e.offset<input.len}
    });
}
@test fn void readonly_buffer_methods_validate_arguments_and_receivers(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.len(1);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.copy;return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.view().len();return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();let unused=b.copy();return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::reserve(ref mut b,b.len());return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;}).view(1);}",raw);
        i+=1;
    }
}

@test fn void buffer_methods_with_arguments_reuse_namespace_operations(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();var s=bytes::empty();_ = b.reserve(8);_ = b.push(7);b.write(0,40);_ = s.push(2);let r=b.append(ref s);if(r.is_ok && b.read(b.len()-1)==2 && b.read(0)==40 && s.read(0)==2){return 42;}return 0;}",
            b"module main;fn i32 main(){var b=bytes::empty();var s=bytes::empty();_ = bytes::reserve(ref mut b,8);_ = bytes::push(ref mut b,7);bytes::write(ref mut b,0,40);_ = bytes::push(ref mut s,2);let r=bytes::append(ref mut b,ref s);if(r.is_ok && bytes::read(ref b,bytes::len(ref b)-1)==2 && bytes::read(ref b,0)==40 && bytes::read(ref s,0)==2){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let r=(bytes::empty()).append(ref bytes::empty());if(r.is_ok){return 42;}return 0;}",
            b"module main;fn i32 main(){let r=bytes::append(ref mut (bytes::empty()),ref bytes::empty());if(r.is_ok){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(0);_ = b.push(0);var usize n=0;b.write(if(true){n+=1;0}else{1},if(n==1){n+=1;42}else{0});if(n==2 && b.read(0)==42){return 42;}return 0;}",
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(0);_ = b.push(0);var usize n=0;bytes::write(ref mut b,if(true){n+=1;0}else{1},if(n==1){n+=1;42}else{0});if(n==2 && b.read(0)==42){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();b.write(0,if(true){return 42;}else{return 0;});}",
            b"module main;fn i32 main(){var b=bytes::empty();bytes::write(ref mut b,0,if(true){return 42;}else{return 0;});}",raw);
        i+=1;
    }
}

fn void append_view_once(ref u8[] input,bool raw){
    let values::Program p=lowered(input,raw);
    assert(count(ref p,112)==1 && count(ref p,104)==0);
    assert(verifier::inspect_values(ref p).is_ok);
    let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
    assert(switch(vm::run_values(ref p,10000000,0,limits)){case .ok(v):{v==42}case .err(_):{false}});
}

@test fn void buffer_append_accepts_readonly_byte_views(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        append_view_once(b"module main;fn i32 main(){var b=bytes::empty();var s=bytes::empty();_ = b.push(40);_ = s.push(9);_ = s.push(2);let v=s.view()[1..];let r=bytes::append(ref mut b,ref v);switch(r){case .ok(n):{if(n==2 && b.read(0)==40 && b.read(1)==2 && v[0]==2 && s.len()==2){return 42;}return 0;}case .err(_):{return 0;}}}",raw);
        append_view_once(b"module main;fn Buffer make(){var s=bytes::empty();_ = s.push(42);return s;}fn i32 main(){var b=bytes::empty();let r=b.append(ref make().view());if(r.is_ok && b.read(0)==42){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let s=bytes::empty();_ = (if(true){return 42;}else{return 0;}).append(ref s.view());}",
            b"module main;fn i32 main(){let s=bytes::empty();_ = if(true){return 42;}else{return 0;};}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();_ = b.append(ref b.view());return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let v=b.view();_ = bytes::append(ref mut b,ref v);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let s=bytes::empty();_ = b.append(ref mut s.view());return 42;}",raw);
        i+=1;
    }
}

@test fn void buffer_methods_with_arguments_require_ordered_loans_and_exact_types(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.push(1);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();_ = b.reserve(b.len());return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();_ = b.append(ref b);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let s=bytes::empty();_ = b.append(s);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let s=bytes::empty();_ = b.append(ref mut s);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let i=0;b.write(i,42);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.read();return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();b.write(0,42,1);return 42;}",raw);
        method_rejected(b"module main;fn i32 main(){var b=bytes::empty();let unused=b.reserve(8);return 42;}",raw);
        i+=1;
    }
}

fn void propagation_rejected(ref u8[] input,bool raw){
    assert(switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(_):{false}case .err(e):{e.kind==3 && e.offset<input.len}
    });
}

@test fn void final_propagation_of_terminal_receivers_uses_existing_exit(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn Option<i32> f(){let b=bytes::empty();return (if(true){return .some(42);}else{return .none;})?;}fn i32 main(){switch(f()){case .some(n):{return n;}case .none:{return 0;}}}",
            b"module main;fn Option<i32> f(){let b=bytes::empty();return (if(true){return .some(42);}else{return .none;});}fn i32 main(){switch(f()){case .some(n):{return n;}case .none:{return 0;}}}",raw);
        terminal_equivalent(
            b"module main;fn Result<i32,u32> f(){return (if(false){return .ok(0);}else{return .err(42);}).is_ok??.len?;}fn i32 main(){switch(f()){case .ok(n):{return n;}case .err(e):{if(e==42){return 42;}return 0;}}}",
            b"module main;fn Result<i32,u32> f(){return (if(false){return .ok(0);}else{return .err(42);});}fn i32 main(){switch(f()){case .ok(n):{return n;}case .err(e):{if(e==42){return 42;}return 0;}}}",raw);
        propagation_rejected(b"module main;fn i32 main(){return (if(true){return 42;}else{return 0;})?;}",raw);
        propagation_rejected(b"module main;fn i32 main(){return (if(true){return 42;}else{return 0;}).len.is_ok?;}",raw);
        propagation_rejected(b"module main;fn Option<i32> f(){return (if(true){return .some(42);}else{return .none;})?.unknown;}fn i32 main(){return 42;}",raw);
        propagation_rejected(b"module main;fn void f(){return (if(true){return;}else{return;})?;}fn i32 main(){return 42;}",raw);
        propagation_rejected(b"module main;fn void f(){}fn Option<i32> g(){return .some(f()?);}fn i32 main(){return 42;}",raw);
        i+=1;
    }
}
fn void terminal_slice_rejected(ref u8[] input,bool raw){
    assert(switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(_):{false}case .err(e):{e.kind==2 && e.offset<input.len}
    });
}

@test fn void terminal_slice_with_omitted_bounds_uses_existing_exit(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();_ = (if(false){return 0;}else{return 42;})[..].len;}",
            b"module main;fn i32 main(){let b=bytes::empty();_ = if(false){return 0;}else{return 42;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();let v=bytes::view(ref b);_ = v[if(true){return 42;}else{return 0;} ..];}",
            b"module main;fn i32 main(){let b=bytes::empty();let v=bytes::view(ref b);_ = v[if(true){return 42;}else{return 0;}];}",raw);
        tail_error(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})[.];}",raw,3,68);
        i+=1;
    }
}
@test fn void terminal_lower_endpoint_checks_the_upper_bound_without_emitting_it(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn usize bound(usize n){return n+1;}fn i32 main(){let usize n=7;let b=bytes::empty();let v=b.view();_ = v[1 + if(true){return 42;}else{return 0;} .. bound(n)];}",
            b"module main;fn usize bound(usize n){return n+1;}fn i32 main(){let usize n=7;let b=bytes::empty();let v=b.view();_ = v[1 + if(true){return 42;}else{return 0;} ..];}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();while(true){_ = v[if(true){break;}else{continue;} .. if(true){break;}else{continue;}];}return 42;}",
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();while(true){_ = v[if(true){break;}else{continue;} ..];}return 42;}",raw);
        tail_error(b"module main;fn i32 main(){let b=bytes::empty();_ = b.view()[if(true){return 42;}else{return 0;} .. false];}",raw,3,104);
        terminal_slice_rejected(b"module main;fn i32 main(){let b=bytes::empty();_ = b.view()[if(true){return 42;}else{return 0;} .. 1 2];}",raw);
        i+=1;
    }
}
@test fn void terminal_buffer_write_index_checks_byte_without_writing(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn u8 byte(u8 n){return n+1;}fn i32 main(){var b=bytes::empty();let u8 n=7;bytes::write(ref mut b,if(true){return 42;}else{return 0;},byte(n));}",
            b"module main;fn u8 byte(u8 n){return n+1;}fn i32 main(){var b=bytes::empty();let u8 n=7;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(40);var i=0;while(i<2){i+=1;b.write(if(i==1){continue;}else{break;},if(true){i+=100;continue;}else{break;});}if(b.read(0)!=40){return 0;}b.write(0,42);if(i==2 && b.read(0)==42){return 42;}return 0;}",
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(40);var i=0;while(i<2){i+=1;_ = if(i==1){continue;}else{break;};}if(b.read(0)!=40){return 0;}b.write(0,42);if(i==2 && b.read(0)==42){return 42;}return 0;}",raw);
        tail_error(b"module main;fn i32 main(){var b=bytes::empty();bytes::write(ref mut b,if(true){return 42;}else{return 0;},false);}",raw,3,111);
        tail_error(b"module main;fn i32 main(){var b=bytes::empty();b.write(if(true){return 42;}else{return 0;});}",raw,2,90);
        tail_error(b"module main;fn i32 main(){var b=bytes::empty();b.write(if(true){return 42;}else{return 0;},);}",raw,2,91);
        tail_error(b"module main;fn i32 main(){var b=bytes::empty();b.write(if(true){return 42;}else{return 0;},1,2);}",raw,2,92);
        i+=1;
    }
}

fn void rejected_by_lowerer(ref u8[] input,bool raw){
    assert(switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(_):{false}case .err(e):{e.offset<input.len}
    });
}

@test fn void nonfinal_call_bottom_checks_remaining_arguments(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 next(i32 n){return n+1;}fn i32 sink(i32 a,i32 b,ref u8[] v){return a+b;}fn i32 main(){let i32 n=7;let b=bytes::empty();return sink(if(true){return 42;}else{return 0;},next(n),ref b.view());}",
            b"module main;fn i32 next(i32 n){return n+1;}fn i32 sink(i32 a,i32 b,ref u8[] v){return a+b;}fn i32 main(){let i32 n=7;let b=bytes::empty();return if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn void sink(i32 a,i32 b,i32 c){}fn i32 main(){var n=0;while(n<2){n+=1;sink(if(n==1){continue;}else{break;},if(true){n+=100;break;}else{continue;},n);}if(n==2){return 42;}return 0;}",
            b"module main;fn void sink(i32 a,i32 b,i32 c){}fn i32 main(){var n=0;while(n<2){n+=1;_ = if(n==1){continue;}else{break;};}if(n==2){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 sink(Buffer b,i32 n,i32 end){return n;}fn i32 other(Buffer b,i32 n){return n;}fn i32 main(){let b=bytes::empty();return sink(b,if(true){return 42;}else{return 0;},7);}",
            b"module main;fn i32 sink(Buffer b,i32 n,i32 end){return n;}fn i32 other(Buffer b,i32 n){return n;}fn i32 main(){let b=bytes::empty();return other(b,if(true){return 42;}else{return 0;});}",raw);
        rejected_by_lowerer(b"module main;fn i32 sink(i32 a,ref u8[] b){return a;}fn i32 main(){let b=bytes::empty();return sink(if(true){return 42;}else{return 0;},b.view());}",raw);
        rejected_by_lowerer(b"module main;fn i32 sink(i32 a,i32 b){return a+b;}fn i32 main(){return sink(if(true){return 42;}else{return 0;},false);}",raw);
        rejected_by_lowerer(b"module main;fn i32 sink(i32 a,i32 b){return a+b;}fn i32 main(){return sink(if(true){return 42;}else{return 0;});}",raw);
        rejected_by_lowerer(b"module main;fn i32 sink(i32 a,i32 b){return a+b;}fn i32 main(){return sink(if(true){return 42;}else{return 0;},1,2);}",raw);
        rejected_by_lowerer(b"module main;fn i32 sink(i32 a,Buffer b,Buffer c){return a;}fn i32 main(){let b=bytes::empty();return sink(if(true){return 42;}else{return 0;},b,b);}",raw);
        i+=1;
    }
}

@test fn void terminal_buffer_receivers_check_namespace_arguments(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=1;_ = bytes::read(ref if(true){return 42;}else{return 0;},n);}",
            b"module main;fn i32 main(){let usize n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let u8 n=1;_ = brownie::bytes::push(ref mut if(true){return 42;}else{return 0;},n);}",
            b"module main;fn i32 main(){let u8 n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=1;_ = bytes::reserve(ref mut if(true){return 42;}else{return 0;},n);}",
            b"module main;fn i32 main(){let usize n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();_ = brownie::bytes::append(ref mut if(true){return 42;}else{return 0;},ref b);}",
            b"module main;fn i32 main(){let b=bytes::empty();_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let u8 n=7;bytes::write(ref mut if(true){return 42;}else{return 0;},if(true){return 0;}else{return 0;},n);}",
            b"module main;fn i32 main(){let u8 n=7;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = bytes::reserve(ref mut if(n==1){continue;}else{break;},if(true){n+=100;break;}else{continue;});}if(n==2){return 42;}return 0;}",
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = if(n==1){continue;}else{break;};}if(n==2){return 42;}return 0;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = bytes::read(ref if(true){return 42;}else{return 0;},false);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = bytes::push(ref mut if(true){return 42;}else{return 0;});}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = bytes::reserve(ref if(true){return 42;}else{return 0;},0);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){let b=bytes::empty();_ = bytes::append(ref mut if(true){return 42;}else{return 0;},ref mut b);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){bytes::write(ref mut if(true){return 42;}else{return 0;},0,false);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){bytes::write(ref mut if(true){return 42;}else{return 0;},0,1,2);}",raw);
        i+=1;
    }
}

@test fn void terminal_buffer_method_receivers_check_arguments(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=1;_ = (if(true){return 42;}else{return 0;}).read(n);}",
            b"module main;fn i32 main(){let usize n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let u8 n=1;_ = (if(true){return 42;}else{return 0;}).push(n);}",
            b"module main;fn i32 main(){let u8 n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=1;_ = (if(true){return 42;}else{return 0;}).reserve(n);}",
            b"module main;fn i32 main(){let usize n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();_ = (if(true){return 42;}else{return 0;}).append(ref b);}",
            b"module main;fn i32 main(){let b=bytes::empty();_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let u8 n=7;(if(true){return 42;}else{return 0;}).write(if(true){return 0;}else{return 0;},n);}",
            b"module main;fn i32 main(){let u8 n=7;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn Buffer make(i32 n){return bytes::empty();}fn i32 main(){let usize n=1;_ = make(if(true){return 42;}else{return 0;}).read(n);}",
            b"module main;fn Buffer make(i32 n){return bytes::empty();}fn i32 main(){let usize n=1;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();_ = v[if(true){return 42;}else{return 0;}].len.reserve(0);}",
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();_ = v[if(true){return 42;}else{return 0;}];}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;}).write(0,false);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;}).read();}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){let b=bytes::empty();_ = (if(true){return 42;}else{return 0;}).append(b);}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;}).push(1,2);}",raw);
        i+=1;
    }
}

@test fn void terminal_view_receiver_checks_explicit_indices_and_ranges(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn usize bound(usize n){return n+1;}fn i32 main(){let usize n=7;_ = (if(true){return 42;}else{return 0;})[bound(n)];}",
            b"module main;fn usize bound(usize n){return n+1;}fn i32 main(){let usize n=7;_ = (if(true){return 42;}else{return 0;});}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=7;_ = (if(false){return 0;}else{return 42;})[n..n+1][..n][n..].len;}",
            b"module main;fn i32 main(){let usize n=7;_ = (if(false){return 0;}else{return 42;});}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();let usize n=7;_ = v[if(true){return 42;}else{return 0;}][n];}",
            b"module main;fn i32 main(){let b=bytes::empty();let v=b.view();let usize n=7;_ = v[if(true){return 42;}else{return 0;}];}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let usize n=7;while(true){_ = (if(true){break;}else{continue;})[if(true){continue;}else{break;} .. n];}return 42;}",
            b"module main;fn i32 main(){let usize n=7;while(true){_ = (if(true){break;}else{continue;});}return 42;}",raw);
        tail_error(b"module main;fn i32 main(){let usize n=2;_ = (if(true){return 42;}else{return 0;})[false..n];}",raw,3,87);
        tail_error(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})[1..false];}",raw,3,76);
        tail_error(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})[1 2];}",raw,2,70);
        tail_error(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})[];}",raw,2,68);
        i+=1;
    }
}
@test fn void terminal_if_conditions_check_unreached_arms(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;if(if(true){return 42;}else{return 0;}){_ = later(n);}else{_ = n;}}",
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let i32 n=7;return if(if(false){return 0;}else{return 42;}){n}else if(true){1}else{2};}",
            b"module main;fn i32 main(){let i32 n=7;_ = if(false){return 0;}else{return 42;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;if(if(n==1){continue;}else{break;}){n+=100;break;}}if(n==2){return 42;}return 0;}",
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = if(n==1){continue;}else{break;};}if(n==2){return 42;}return 0;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){if(if(true){return 42;}else{return 0;}){let i32 n=false;}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){return if(if(true){return 42;}else{return 0;}){1}else{false};}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){return if(if(true){return 42;}else{return 0;}){1};}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){if(if(true){return 42;}else{return 0;}){else{}}}",raw);
        i+=1;
    }
}

@test fn void terminal_while_conditions_use_only_real_loop_exits(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=42;while(if(true){return n;}else{return 0;}){_ = later(n);break;}}",
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=42;_ = if(true){return n;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var n=0;while(if(n==0){n+=1;continue;}else{n+=41;break;}){n+=100;continue;}return n;}",
            b"module main;fn i32 main(){var n=0;while(if(n==0){n+=1;continue;}else{n+=41;break;}){}return n;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(42);let v=b.view();var n=0;while(if(n==0){n+=1;continue;}else{break;}){_ = v[0];}if(v[0]==42 && n==1){return 42;}return 0;}",
            b"module main;fn i32 main(){var b=bytes::empty();_ = b.push(42);let v=b.view();var n=0;while(if(n==0){n+=1;continue;}else{break;}){}if(v[0]==42 && n==1){return 42;}return 0;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){while(if(true){return 42;}else{return 0;}){let i32 bad=false;}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){while(if(true){return 42;}else{return 0;}){break;}return 1;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){var b=bytes::empty();let v=b.view();while(if(true){return 42;}else{return 0;}){b.write(0,1);}}",raw);
        i+=1;
    }
}

@test fn void terminal_switch_subject_checks_discarded_payload_arms(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;switch(if(true){return 42;}else{return 0;}){case .none:{_ = later(n);}case .some(_):{_ = n;}}}",
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){let i32 n=7;return switch(if(false){return 0;}else{return 42;}){case .err(_):{n}case .ok(_):{n+1}};}",
            b"module main;fn i32 main(){let i32 n=7;return if(false){return 0;}else{return 42;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;switch(if(n==1){continue;}else{break;}){case .some(_):{n+=100;break;}case .none:{continue;}}}if(n==2){return 42;}return 0;}",
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = if(n==1){continue;}else{break;};}if(n==2){return 42;}return 0;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){return switch(if(true){return 42;}else{return 0;}){case .some(_):{1}case .none:{false}};}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .some(_):{}case .some(_):{}}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .ok(_):{}case .none:{}}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .some(n):{}case .none:{}}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .some:{ }case .none:{}}}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){switch(if(true){return 42;}else{return 0;}){case .none:{}}}",raw);
        i+=1;
    }
}

@test fn void terminal_switch_call_subjects_check_declared_payload_types(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn Option<Buffer> pick(i32 n){return .none;}fn i32 main(){switch((pick(if(true){return 42;}else{return 0;}))){case .some(b):{_ = b.len();}case .none:{}}}",
            b"module main;fn Option<Buffer> pick(i32 n){return .none;}fn i32 main(){_ = if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn Result<i32,bool> pick(i32 n){return .ok(n);}fn i32 main(){return switch(pick(if(false){return 0;}else{return 42;})){case .ok(n):{n+1}case .err(flag):{if(flag){1}else{0}}};}",
            b"module main;fn Result<i32,bool> pick(i32 n){return .ok(n);}fn i32 main(){_ = if(false){return 0;}else{return 42;};}",raw);
        rejected_by_lowerer(b"module main;fn Option<bool> pick(i32 n){return .none;}fn i32 main(){switch(pick(if(true){return 42;}else{return 0;})){case .some(flag):{let i32 n=flag;}case .none:{}}}",raw);
        rejected_by_lowerer(b"module main;fn Option<bool> pick(i32 n){return .none;}fn i32 main(){switch(pick(if(true){return 42;}else{return 0;})){case .ok(_):{}case .err(_):{}}}",raw);
        rejected_by_lowerer(b"module main;fn Option<bool> pick(i32 n){return .none;}fn i32 main(){switch(pick(if(true){return 42;}else{return 0;}).is_some){case .some(flag):{}case .none:{}}}",raw);
        i+=1;
    }
}

@test fn void terminal_binary_operands_check_the_remaining_precedence_chain(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;return (if(true){return 42;}else{return 0;})+later(n)*2-3;}",
            b"module main;fn i32 later(i32 n){return n+1;}fn i32 main(){let i32 n=7;return if(true){return 42;}else{return 0;};}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){return 1+ - - (if(true){return 42;}else{return 0;})+9;}",
            b"module main;fn i32 main(){return 1+ - - (if(true){return 42;}else{return 0;});}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = (if(n==1){continue;}else{break;}) && (if(true){n+=100;break;}else{continue;}) || n==0;}if(n==2){return 42;}return 0;}",
            b"module main;fn i32 main(){var n=0;while(n<2){n+=1;_ = if(n==1){continue;}else{break;};}if(n==2){return 42;}return 0;}",raw);
        terminal_equivalent(
            b"module main;fn i32 main(){_ = 1 < (if(true){return 42;}else{return 0;}) || false;}",
            b"module main;fn i32 main(){_ = 1 < (if(true){return 42;}else{return 0;});}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})+false;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})&&3;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = 1+(if(true){return 42;}else{return 0;})+false;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})+;}",raw);
        rejected_by_lowerer(b"module main;fn i32 main(){_ = (if(true){return 42;}else{return 0;})+1*missing;}",raw);
        i+=1;
    }
}

@test fn void all_terminal_loop_value_arms_retain_break_continue_and_outer_mutations(){
    value(b"module main;fn i32 main(){var n=0;while(n<2){let dead=if(n==0){n+=1;continue;}else{n+=41;break;};}return n;}");
    value(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,7);var n=0;while(n<2){let v=bytes::view(ref b);let dead=if(n==0){n+=1;continue;}else{break;};}bytes::write(ref mut b,0,42);if(bytes::read(ref b,0)==42){return 42;}return 0;}");
    value(b"module main;fn i32 main(){var n=0;for(var i=0;i<2;i+=1){let dead=switch(.some(i)){case .some(k):{n+=21;continue;}case .none:{break;}};}return n;}");
}
@test fn void void_and_malformed_or_unreachable_trailing_source_stay_errors(){
    rejected(b"module main;fn void noop(){}fn i32 main(){let i32 n=noop();return 42;}");
    rejected(b"module main;fn void noop(){}fn i32 main(){return if(true){noop();}else{noop();};}");
    rejected(b"module main;fn i32 main(){return if(true){return 42;}else{return false;};}");
    rejected(b"module main;fn i32 main(){return if(true){return 42;}else{return 0;} + ;}");
    rejected(b"module main;fn i32 main(){let n=if(true){return 42;}else{return 0;};let i32 bad=false;}");
    rejected(b"module main;fn i32 main(){return if(true){return 42;}else{return 0;};garbage( ;}");
    rejected(b"module main;fn i32 main(){return switch(.some(1)){case .some(_):{return 42;}case .some(_):{return 0;}};}");
    rejected(b"module main;fn i32 main(){return if(true){return 42;};}");
    rejected(b"module main;fn i32 main(){let Result<i32,u8> pending=.ok(1);return if(true){return 42;}else{return 0;};}");
}
fn void tail_error(ref u8[] input,bool raw,u8 kind,usize at){
    assert(switch(if(raw){source::compile_raw(input)}else{source::compile(input)}){
        case .ok(_):{false}case .err(e):{e.kind==kind && e.offset==at}
    });
}
@test fn void terminal_operand_tails_use_statement_entry_bindings(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        tail_error(b"module main;fn i32 main(){let i32 n=42;let i32 dead=if(true){return n;}else{return 0;};let i32 rest=n;}",raw,2,87);
        tail_error(b"module main;fn i32 main(){var n=0;n=if(true){return 42;}else{return 0;};let bool rest=n;}",raw,3,87);
        tail_error(b"module main;fn i32 main(){let i32 n=42;return if(true){return n;}else{return 0;};let bool rest=n;}",raw,3,96);
        tail_error(b"module main;fn i32 main(){let b=bytes::empty();_ = if(true){return 42;}else{return 0;};_ = b.len();}",raw,2,87);
        tail_error(b"module main;fn i32 main(){let i32 n=42;(if(true){return n;}else{return 0;});let bool rest=n;}",raw,3,91);
        tail_error(b"module main;fn i32 main(){while(true){let i32 n=42;_ = if(true){break;}else{continue;};let bool rest=n;}return 42;}",raw,3,102);
        tail_error(b"module main;fn i32 main(){let Result<i32,u8> pending=.ok(1);let i32 dead=if(true){return 42;}else{return 0;};let i32 bad=false;}",raw,18,82);
        i+=1;
    }
}
@test fn void terminal_propagation_uses_declared_wrapper_types(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        terminal_equivalent(
            b"module main;fn Option<Option<i32>> pick(i32 n){return .some(.some(n));}fn Option<i32> wrap(){switch(pick(if(true){return .some(42);}else{return .none;})?){case .some(n):{return .some(n);}case .none:{return .none;}}}fn i32 main(){switch(wrap()){case .some(n):{return n;}case .none:{return 0;}}}",
            b"module main;fn Option<Option<i32>> pick(i32 n){return .some(.some(n));}fn Option<i32> wrap(){_ = if(true){return .some(42);}else{return .none;};}fn i32 main(){switch(wrap()){case .some(n):{return n;}case .none:{return 0;}}}",raw);
        terminal_equivalent(
            b"module main;fn Result<i64,bool> pick(i32 n){return .err(false);}fn Result<i32,bool> wrap(){_ = pick(if(true){return .ok(42);}else{return .err(false);})?;}fn i32 main(){switch(wrap()){case .ok(n):{return n;}case .err(_):{return 0;}}}",
            b"module main;fn Result<i64,bool> pick(i32 n){return .err(false);}fn Result<i32,bool> wrap(){_ = if(true){return .ok(42);}else{return .err(false);};}fn i32 main(){switch(wrap()){case .ok(n):{return n;}case .err(_):{return 0;}}}",raw);
        tail_error(b"module main;fn Result<i32,u8> pick(i32 n){return .ok(n);}fn Result<i32,bool> wrap(){_ = pick(if(true){return .ok(42);}else{return .err(false);})?;}fn i32 main(){return 42;}",raw,3,144);
        tail_error(b"module main;fn Option<i32> pick(i32 n){return .some(n);}fn Result<i32,u8> wrap(){_ = pick(if(true){return .ok(42);}else{return .err(0);})?;}fn i32 main(){return 42;}",raw,3,137);
        tail_error(b"module main;fn Option<i32> pick(i32 n){return .some(n);}fn Option<i32> wrap(){_ = pick(if(true){return .some(42);}else{return .none;})??;}fn i32 main(){return 42;}",raw,3,135);
        i+=1;
    }
}

@test fn void explicit_return_tail_checks_types_and_preserves_the_original_exit_error(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        tail_error(b"module main;fn i32 main(){let i32 n=42;return n;let i32 rest=n;}",raw,2,48);
        tail_error(b"module main;fn i32 main(){let i32 n=42;return n;let bool rest=n;}",raw,3,63);
        tail_error(b"module main;fn i32 main(){return 42;let i32 n=7;let i32 rest=;}",raw,2,61);
        tail_error(b"module main;fn void f(){return;let i32 n=false;}fn i32 main(){return 42;}",raw,3,46);
        tail_error(b"module main;fn i32 main(){let Result<i32,u8> pending=.ok(1);return 42;let i32 bad=false;}",raw,18,60);
        tail_error(b"module main;fn i32 main(){let b=bytes::empty();return 42;_ = b.len();}",raw,2,57);
        tail_error(b"module main;fn i32 main(){let b=bytes::empty();return 42;_ = b.reserve(1);}",raw,3,62);
        i+=1;
    }
}
@test fn void loop_transfer_tail_checks_types_and_preserves_the_original_exit_error(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        tail_error(b"module main;fn i32 main(){while(true){let i32 n=42;break;let i32 rest=n;}return 42;}",raw,2,57);
        tail_error(b"module main;fn i32 main(){while(true){let i32 n=42;continue;let bool rest=n;}return 42;}",raw,3,75);
        tail_error(b"module main;fn i32 main(){for(var i=0;i<1;i+=1){continue;let i32 n=i;let i32 rest=;}return 42;}",raw,2,82);
        tail_error(b"module main;fn i32 main(){while(true){{let b=bytes::empty();break;_ = b.len();}}return 42;}",raw,2,66);
        tail_error(b"module main;fn i32 main(){break;let i32 n=false;return 42;}",raw,2,26);
        tail_error(b"module main;fn i32 main(){continue;let i32 n=false;return 42;}",raw,2,26);
        tail_error(b"module main;fn i32 main(){while(true){let Result<i32,u8> r=.ok(1);break;let i32 n=false;}return 42;}",raw,18,66);
        tail_error(b"module main;fn i32 main(){let b=bytes::empty();while(true){_ = b;continue;let i32 n=false;}return 42;}",raw,3,65);
        i+=1;
    }
}
@test fn void terminal_control_tail_uses_bindings_from_before_the_arms(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        tail_error(b"module main;fn i32 main(){let i32 n=42;if(true){return n;}else{return 0;}let i32 unreachable=n;}",raw,2,73);
        tail_error(b"module main;fn i32 main(){let i32 n=42;if(false){return 0;}else if(true){return n;}else{return 0;}let bool unreachable=n;}",raw,3,120);
        tail_error(b"module main;fn i32 main(){if(true){return 42;}else{let i32 local=0;return local;}_ = local;}",raw,3,85);
        tail_error(b"module main;fn i32 main(){let i32 n=42;switch(.some(n)){case .some(k):{return k;}case .none:{return 0;}}let bool unreachable=n;}",raw,3,126);
        tail_error(b"module main;fn i32 main(){switch(.some(42)){case .none:{return 0;}case .some(k):{return k;}}_ = k;}",raw,3,96);
        tail_error(b"module main;fn i32 main(){let Result<i32,u8> r=.ok(42);switch(r){case .ok(k):{return k;}case .err(_):{return 0;}}return 1;}",raw,2,113);
        tail_error(b"module main;fn i32 main(){while(true){let i32 n=42;if(true){break;}else{continue;}let i32 unreachable=n;}return 42;}",raw,2,82);
        tail_error(b"module main;fn i32 main(){switch(.some(42)){case .some(k):{return k;}case .some(_):{return 0;}}let bool unreachable=1;}",raw,3,26);
        i+=1;
    }
}
@test fn void terminal_standalone_block_tails_use_the_outer_scope(){
    var usize i=0;
    while(i<2){
        let bool raw=i==0;
        tail_error(b"module main;fn i32 main(){let i32 n=42;{return n;}let i32 unreachable=n;}",raw,2,50);
        tail_error(b"module main;fn i32 main(){let i32 n=42;{{return n;}}let bool unreachable=n;}",raw,3,74);
        tail_error(b"module main;fn i32 main(){{let i32 inner=42;return inner;}_ = inner;}",raw,3,62);
        tail_error(b"module main;fn i32 main(){while(true){let i32 n=42;{break;}let bool unreachable=n;}return 42;}",raw,3,81);
        tail_error(b"module main;fn i32 main(){{return false;}let bool unreachable=1;}",raw,3,39);
        tail_error(b"module main;fn i32 main(){{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{return 42;}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}",raw,4,58);
        discard terminal_counts(b"module main;fn i32 main(){{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{{return 42;}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}}",raw);
        discard terminal_counts(b"module main;fn i32 main(){var n=1;{n=42;}return n;}",raw);
        i+=1;
    }
}
@test fn void independent_cfg_proof_still_rejects_tampered_returns(){
    var values::Program p=compiled(b"module main;fn i32 main(){return if(true){return 42;}else{return 0;};}");
    assert(verifier::inspect_values(ref p).is_ok);
    var usize i=0;var bool changed=false;while(i<p.body.count){
        if(p.body.code[i*8]==8){p.body.code[i*8+2]=127;changed=true;break;}i+=1;
    }assert(changed && !verifier::inspect_values(ref p).is_ok);
    assert(!public_compiler::compile(b"module main;fn i32 main(){return if(true){return 42;}else{return 0;};}").is_ok);
}
