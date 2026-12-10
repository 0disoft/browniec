module tests::m2::body_lowering;
import compiler as compiler;
import functions as functions;
import ir as ir;
import errors as errors;
import verifier as verifier;
import vm as vm;
import std::bytes as bytes;
import static_image as static_images;
import literal_collection as literal_collection;
import runtime_clock as clock;
import staged_compile_profile as staged_profile;

fn void same(ref ir::Program a,ref ir::Program b){
    {var usize i=0;while(i<2048){assert(a.code[i]==b.code[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.constants[i]==b.constants[i]);i+=1;}}
    {var usize i=0;while(i<256){assert(a.offsets[i]==b.offsets[i]);i+=1;}}
    assert(a.count==b.count);
    assert(a.registers==b.registers);
    assert(a.constant_count==b.constant_count);
    {var usize i=0;while(i<16){assert(a.starts[i]==b.starts[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.ends[i]==b.ends[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.register_starts[i]==b.register_starts[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.register_ends[i]==b.register_ends[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.arities[i]==b.arities[i]);i+=1;}}
    {var usize i=0;while(i<256){assert(a.call_args[i]==b.call_args[i]);i+=1;}}
    {var usize i=0;while(i<32){assert(a.call_arities[i]==b.call_arities[i]);i+=1;}}
    assert(a.function_count==b.function_count);
    assert(a.entry==b.entry);
    assert(a.call_count==b.call_count);
    {var usize i=0;while(i<128){assert(a.types[i]==b.types[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.return_types[i]==b.return_types[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.slots[i]==b.slots[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.array_functions[i]==b.array_functions[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.record_functions[i]==b.record_functions[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.array_parameters[i]==b.array_parameters[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.record_parameters[i]==b.record_parameters[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.array_results[i]==b.array_results[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.record_results[i]==b.record_results[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_roots[i]==b.slice_roots[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.slice_parameters[i]==b.slice_parameters[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_origins[i]==b.slice_origins[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_functions[i]==b.slice_functions[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_elements[i]==b.slice_elements[i]);i+=1;}}
    {var usize i=0;while(i<4096){assert(a.list_operands[i]==b.list_operands[i]);i+=1;}}
    assert(a.list_used==b.list_used);
    assert(a.arrays.count==b.arrays.count && a.records.count==b.records.count && a.records.layouts.count==b.records.layouts.count);
    var usize i=0;while(i<16){assert(a.arrays.elements[i]==b.arrays.elements[i] && a.arrays.lengths[i]==b.arrays.lengths[i] && a.arrays.mutable[i]==b.arrays.mutable[i]);assert(a.records.records[i]==b.records.records[i] && a.records.mutable[i]==b.records.mutable[i]);i+=1;}
    i=0;while(i<32){assert(a.records.layouts.fields[i]==b.records.layouts.fields[i]);i+=1;}
    i=0;while(i<512){assert(a.records.layouts.kinds[i]==b.records.layouts.kinds[i] && a.records.layouts.types[i]==b.records.layouts.types[i]);i+=1;}
}

@test fn void staged_eval_i32_matches_synchronous_ir_and_compile_fuel(){
    let ref u8[] source=b"module main;fn i32 evaluate(i32 x){let i32 a=x+5;let i32 b=a-2;let i32 c=b*2;let i32 d=c/2;let i32 e=d+2;let i32 f=e-3;let i32 g=f*3;let i32 h=g/3;if(h>=0){return h*2;}else{return h-2;}}";
    assert(staged_profile::admit_eval_i32(source).is_ok);
    let usize deadline=clock::now()+100000000;
    var ir::Program raw=ir::empty();var usize raw_fuel=1000000;
    assert(compiler::lower_eval_i32(source,ref mut raw,deadline,ref mut raw_fuel).is_ok);
    var ir::Program staged=ir::empty();var usize staged_fuel=1000000;
    var compiler::EvalBody work=switch(compiler::begin_eval_body(source,ref mut staged,deadline,ref mut staged_fuel)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    var bool done=false;var usize calls=0;
    while(!done && calls<12){
        done=switch(compiler::advance_eval_body(source,ref mut staged,ref mut work,deadline,ref mut staged_fuel,false)){
            case .ok(v):{v}case .err(_):{assert(false);false}
        };
        calls+=1;
    }
    assert(done && calls==10 && raw_fuel==staged_fuel);
    same(ref raw,ref staged);
}
fn void compare(ref u8[] source,bool success){compare_candidate(source,success,false);}
fn void captured(ref u8[] source,bool success){compare_candidate(source,success,true);}
fn void compare_candidate(ref u8[] source,bool success,bool aggregates){
    var functions::Table t=switch(functions::scan(source)){case .ok(v):{v}case .err(e):{
        assert(!success);switch(compiler::compile(source)){case .ok(_):{assert(false);}case .err(z):{assert(e.kind==z.kind && e.offset==z.offset);}};return;
    }};
    var ir::Program a=ir::empty();a.function_count=t.count;a.entry=t.entry;a.return_types=t.return_types;
    var ir::Program b=ir::empty();b.function_count=t.count;b.entry=t.entry;b.return_types=t.return_types;
    if(aggregates){assert(compiler::prepare_aggregates(source,ref mut t,ref mut a).is_ok);assert(compiler::prepare_aggregates(source,ref mut t,ref mut b).is_ok);same(ref a,ref b);}
    var usize f=0;while(f<t.count){
        let Result<usize,errors::Error> raw=compiler::lower_body(source,ref t,f,ref mut a,false);
        let Result<usize,errors::Error> staged=compiler::lower_body(source,ref t,f,ref mut b,true);same(ref a,ref b);
        switch(raw){case .ok(x):{assert(staged.is_ok);switch(staged){case .ok(y):{assert(x==y);}case .err(_):{assert(false);}};}
            case .err(e):{assert(!success);switch(staged){case .ok(_):{assert(false);}case .err(z):{assert(e.kind==z.kind && e.offset==z.offset);}};return;}};
        f+=1;
    }
    assert(success && verifier::verify(ref b).is_ok);
    assert(switch(vm::run_with_array_limit(ref b,10000000,65536)){case .ok(n):{n==42}case .err(_):{false}});
}
@test fn void control_continuations_match_all_raw_ir_fields_and_execute(){
    compare(b"module main;fn i32 main(){if(false){return 0;}else if(true){{return 42;}}else{return 1;}}",true);
    compare(b"module main;fn i32 main(){var i32 i=0;while(i<3){i=i+1;if(i==2){continue;}}return 42;}",true);
    compare(b"module main;fn i32 main(){for(var i32 i=0;i<3;i=i+1){if(i==1){continue;}if(i==2){break;}}return 42;}",true);
    compare(b"module main;fn i32 main(){for(;;){break;}return 42;}",true);
    compare(b"module main;fn i32 main(){for(;;){let i32[1] a=[7;1];break;}return 42;}",true);
    compare(b"module main;fn i32 main(){var i32 i=0;while(i<2){let i32[1] a=[7;1];i=i+1;continue;}return 42;}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(42);switch(o){case .some(n):{return n;}case .none:{return 0;}}}",true);
    compare(b"module main;fn i32 main(){let Result<i32,bool> o=.ok(42);switch(o){case .ok(n):{return n;}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){if(true){let i32[2] a=[20,22];}else{}return 42;}",true);
    compare(b"module main;fn void probe(){{let i32[2] a=[20,22];}}fn i32 main(){probe();return 42;}",true);
}
@test fn void invalid_control_headers_and_terminal_errors_keep_exact_offsets(){
    compare(b"module main;fn i32 main(){if(1){return 42;}else{return 0;}}",false);
    compare(b"module main;fn i32 main(){if(true)return 42;return 0;}",false);
    compare(b"module main;fn i32 main(){{return 42;return 0;}}",false);
    compare(b"module main;fn i32 main(){break;return 42;}",false);
    compare(b"module main;fn i32 main(){continue return 42;}",false);
    compare(b"module main;fn i32 main(){let Option<i32> o=.none;switch(o){case .some(return):{return 0;}case .none:{return 42;}}}",false);
    compare(b"module main;fn i32 main(){let Option<i32> o=.none;switch(o){case .ok(n):{return n;}case .none:{return 42;}}}",false);
    compare(b"module main;fn i32 main(){for(;;){return 42;}}",false);
    compare(b"module main;fn i32 main(){let Option<i32> o=.none;switch(o){case .none:{return 0;}case .none:{return 42;}}}",false);
}
fn bytes::Buffer nested(usize count){var bytes::Buffer s=bytes::empty();assert(bytes::append(ref mut s,b"module main;fn i32 main(){").is_ok);
    var usize i=0;while(i<count){assert(bytes::append(ref mut s,b"if(true){").is_ok);i+=1;}assert(bytes::append(ref mut s,b"return 42;").is_ok);
    i=0;while(i<count){assert(bytes::append(ref mut s,b"}else{return 42;}").is_ok);i+=1;}assert(bytes::append(ref mut s,b"}").is_ok);return s;}
@test fn void admitted_32_controls_and_33_error_match_without_stack_overrides(){
    let bytes::Buffer good=nested(32);compare(bytes::view(ref good),true);
    let bytes::Buffer bad=nested(33);compare(bytes::view(ref bad),false);
    // Else-if chains reach the semantic depth guard without first failing the
    // independent signature scan's 33-brace lexical limit.
    var bytes::Buffer chain=bytes::empty();assert(bytes::append(ref mut chain,b"module main;fn i32 main(){").is_ok);
    var usize i=0;while(i<32){assert(bytes::append(ref mut chain,b"if(false){return 0;}else ").is_ok);i+=1;}
    assert(bytes::append(ref mut chain,b"{return 42;}}").is_ok);compare(bytes::view(ref chain),true);
    var bytes::Buffer deeper=bytes::empty();assert(bytes::append(ref mut deeper,b"module main;fn i32 main(){").is_ok);
    i=0;while(i<33){assert(bytes::append(ref mut deeper,b"if(false){return 0;}else ").is_ok);i+=1;}
    assert(bytes::append(ref mut deeper,b"{return 42;}}").is_ok);compare(bytes::view(ref deeper),false);
}

@test fn void pratt_condition_continuations_match_raw_ir_and_short_circuit(){
    compare(b"module main;fn i32 main(){if(20+11*2==42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if((20+1)*2==42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if(50-12/3*2==42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if(false && 40/0==0){return 0;}else{return 42;}}",true);
    compare(b"module main;fn i32 main(){if(true || 40/0==0){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if(1<2 && 3>=3 || false){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if(true==false || 42!=0){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if((1<<4 | 2^3 & 7)==17){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if((20 as i64)+22==42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){if(1+true==42){return 42;}else{return 0;}}",false);
    compare(b"module main;fn i32 main(){if(true+false){return 42;}else{return 0;}}",false);
    compare(b"module main;fn i32 main(){if(1 && true){return 42;}else{return 0;}}",false);
    compare(b"module main;fn i32 main(){if(true || 1){return 42;}else{return 0;}}",false);
    compare(b"module main;fn i32 main(){if(1+){return 42;}else{return 0;}}",false);
}

@test fn void annotated_semantics_keep_raw_ir_publication_and_diagnostics(){
    compare(b"module main;fn i32 main(){let i32 x=20+11*2;return x;}",true);
    compare(b"module main;fn i32 main(){var i32 x=42;return x;}",true);
    compare(b"module main;fn i32 main(){let bool b=1<2 && true;if(b){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let i64 x=20+22;let u8 y=42;let u32 z=42;let usize n=42;return y as i32;}",true);
    compare(b"module main;fn i32 main(){let i32 x=x;return 42;}",false);
    compare(b"module main;fn i32 main(){let i32 x=1;let i32 x=42;return x;}",false);
    compare(b"module main;fn i32 main(){let i32 true=42;return 42;}",false);
    compare(b"module main;fn i32 main(){let i32 x=true;return 42;}",false);
    compare(b"module main;fn i32 main(){let i32 x 42;return 42;}",false);
    compare(b"module main;fn i32 main(){let i32 x=42 return x;}",false);
    compare(b"module main;fn i32 main(){let Option<i64> x=.none;return 42;}",false);
    // Inference and aggregate annotations retain their original semantic child.
    compare(b"module main;fn i32 main(){let x=42;return x;}",true);
}

@test fn void scalar_and_void_returns_preserve_raw_exit_ir_and_special_fallback(){
    compare(b"module main;fn i32 main(){return 20+11*2;}",true);
    compare(b"module main;fn bool yes(){return false && 40/0==0;}fn i32 main(){if(yes()){return 0;}else{return 42;}}",true);
    compare(b"module main;fn void probe(){let i32[2] a=[20,22];return;}fn i32 main(){probe();return 42;}",true);
    compare(b"module main;fn i32 main(){let i32[1] a=[20;1];let i32[1] b=[22;1];return a[0]+b[0];}",true);
    compare(b"module main;fn Result<i32,bool> answer(){return .ok(42);}fn i32 main(){let Result<i32,bool> r=answer();switch(r){case .ok(n):{return n;}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){return true;}",false);
    compare(b"module main;fn i32 main(){return 42 return 1;}",false);
    compare(b"module main;fn i32 main(){return 20+;}",false);
    compare(b"module main;fn void probe(){return 42;}fn i32 main(){probe();return 42;}",false);
}

fn bytes::Buffer declarations(usize count){var bytes::Buffer s=bytes::empty();assert(bytes::append(ref mut s,b"module main;fn i32 main(){").is_ok);
    var usize i=0;while(i<count){assert(bytes::append(ref mut s,b"let i32 ").is_ok);var usize j=0;
        while(j<=i){assert(bytes::append(ref mut s,b"x").is_ok);j+=1;}assert(bytes::append(ref mut s,b"=0;").is_ok);i+=1;}
    assert(bytes::append(ref mut s,b"return 42;}").is_ok);return s;}
@test fn void local_binding_capacity_preserves_raw_error_order(){
    let bytes::Buffer full=declarations(64);compare(bytes::view(ref full),true);
    let bytes::Buffer over=declarations(65);compare(bytes::view(ref over),false);
}

@test fn void grouped_operands_match_raw_ir_and_preserve_postfix_cast_context(){
    compare(b"module main;fn i32 main(){return ((20+1)*2);}",true);
    compare(b"module main;fn i32 main(){let i32 x=((20+11*2));return x;}",true);
    compare(b"module main;fn i32 main(){if((false && 40/0==0) || (20+22==42)){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let i64 x=(20+22) as i64;return 42;}",true);
    compare(b"module main;fn i32 main(){let Result<i32,bool> r=.ok(1);if((r).is_ok){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let i32[2] a=[20,22];return (a)[0]+(a)[1];}",true);
    compare(b"module main;fn i32 main(){return ();}",false);
    compare(b"module main;fn i32 main(){return (20+22;}",false);
    compare(b"module main;fn i32 main(){return (true+false);}",false);
    compare(b"module main;fn i32 main(){return (42).nope;}",false);
}

@test fn void scalar_call_operands_preserve_raw_arguments_suffixes_and_errors(){
    compare(b"module main;fn i32 add(i32 a,i32 b){return a+b;}fn i32 main(){return add(add(10,10),(11+11));}",true);
    compare(b"module main;fn i32 zero(){return 42;}fn i32 main(){return ((zero()));}",true);
    compare(b"module main;fn bool yes(){return true;}fn i32 main(){if(false && yes() || yes()){return 42;}else{return 0;}}",true);
    compare(b"module main;fn Result<i32,bool> answer(){return .ok(42);}fn i32 main(){if((answer()).is_ok){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 answer(){return 42;}fn i32 main(){let i64 x=answer() as i64;return 42;}",true);
    compare(b"module main;fn i32 f(i32 n){return n;}fn i32 main(){return f();}",false);
    compare(b"module main;fn i32 f(){return 0;}fn i32 main(){return f(42);}",false);
    compare(b"module main;fn i32 f(i32 n){return n;}fn i32 main(){return f(true);}",false);
    compare(b"module main;fn i32 f(i32 n){return n;}fn i32 main(){return f(42,);}",false);
    compare(b"module main;fn i32 f(i32 n){return n;}fn i32 main(){return f(20 22);}",false);
    compare(b"module main;fn i32 f(i32 n){return n;}fn i32 main(){let i32 f=0;return f(42);}",false);
    compare(b"module main;fn i32 main(){return missing(42);}",false);
}

@test fn void captured_scalar_results_keep_prefix_order_and_lexical_cleanup(){
    captured(b"module main;fn i32 take(i32[1] before,i32 stamp,i32[1] after){return before[0]*10+stamp+after[0];}fn i32 main(){var i32[1] a=[2;1];let Option<i32> o=.none;return take(a,switch(o){case .some(v):{v}case .none:{a[0]=4;18}},a);}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){let Option<i32> o=.none;return take([1;1],switch(o){case .some(v):{v}case .none:{return 42;}});}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){let i32[1] a=[20;1];return take((a),(11+11));}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){var i32[1] a=[20;1];return take(a,take(a,2));}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){return take([20;1],(22));}",true);
    captured(b"module main;struct P{i32 x;}fn i32 take(P p,i32 n){return p.x+n;}fn i32 main(){var P p=P{.x=20};return take(p,take(p,2));}",true);
    captured(b"module main;fn i32 take(ref i32[] a,i32 n){return a[0]+n;}fn i32 main(){let i32[1] a=[20;1];return take(ref a[..],22);}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){var i32[1] a=[20;1];return take(a,true);}",false);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){return take([20;1],);}",false);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){let i32[1] a=[20;1];return take(a,22,0);}",false);
}
fn bytes::Buffer nested_calls(usize depth,bool captures){var bytes::Buffer s=bytes::empty();
    if(captures){assert(bytes::append(ref mut s,b"module main;fn i32 id(i32[1] a,i32 n){return n;}fn i32 main(){let i32[1] a=[0;1];return ").is_ok);}
    else{assert(bytes::append(ref mut s,b"module main;fn i32 id(i32 n){return n;}fn i32 main(){return ").is_ok);}
    var usize i=0;while(i<depth){assert(bytes::append(ref mut s,if(captures){b"id(a,"}else{b"id("}).is_ok);i+=1;}
    assert(bytes::append(ref mut s,b"42").is_ok);i=0;while(i<depth){assert(bytes::append(ref mut s,b")").is_ok);i+=1;}
    assert(bytes::append(ref mut s,b";}").is_ok);return s;
}
fn bytes::Buffer mixed_calls(usize count){var bytes::Buffer s=bytes::empty();assert(bytes::append(ref mut s,b"module main;fn i32 id(i32 n){return n;}fn i32 main(){return ").is_ok);
    var usize i=0;while(i<count){assert(bytes::append(ref mut s,b"(id(").is_ok);i+=1;}assert(bytes::append(ref mut s,b"42").is_ok);
    i=0;while(i<count){assert(bytes::append(ref mut s,b"))").is_ok);i+=1;}assert(bytes::append(ref mut s,b";}").is_ok);return s;}
@test fn void nested_call_depth_32_and_33_preserve_default_stack_and_raw_diagnostics(){
    let bytes::Buffer mixed=mixed_calls(16);compare(bytes::view(ref mixed),true);
    let bytes::Buffer deeper=mixed_calls(17);compare(bytes::view(ref deeper),false);
    let bytes::Buffer plain=nested_calls(32,false);compare(bytes::view(ref plain),true);
    let bytes::Buffer deep=nested_calls(33,false);compare(bytes::view(ref deep),false);
    let bytes::Buffer capture=nested_calls(32,true);captured(bytes::view(ref capture),true);
    let bytes::Buffer over=nested_calls(33,true);captured(bytes::view(ref over),false);
}

@test fn void call_arity_and_site_capacity_keep_original_error_order(){
    compare(b"module main;fn i32 f(i32 a,i32 b,i32 c,i32 d,i32 e,i32 f,i32 g,i32 h){return a+b+c+d+e+f+g+h;}fn i32 main(){return f(1,2,3,4,5,6,7,14);}",true);
    compare(b"module main;fn i32 f(i32 a,i32 b,i32 c,i32 d,i32 e,i32 f,i32 g,i32 h){return a;}fn i32 main(){return f(1,2,3,4,5,6,7,8,9);}",false);
    var bytes::Buffer s=bytes::empty();assert(bytes::append(ref mut s,b"module main;fn i32 z(){return 0;}fn i32 main(){return ").is_ok);
    var usize i=0;while(i<32){assert(bytes::append(ref mut s,b"z()+").is_ok);i+=1;}assert(bytes::append(ref mut s,b"42;}").is_ok);compare(bytes::view(ref s),true);
    var bytes::Buffer over=bytes::empty();assert(bytes::append(ref mut over,b"module main;fn i32 z(){return 0;}fn i32 main(){return ").is_ok);
    i=0;while(i<33){assert(bytes::append(ref mut over,b"z()+").is_ok);i+=1;}assert(bytes::append(ref mut over,b"42;}").is_ok);compare(bytes::view(ref over),false);
}

@test fn void unary_operands_keep_raw_precedence_context_minima_and_errors(){
    compare(b"module main;fn i32 main(){return -20+62;}",true);
    compare(b"module main;fn i32 main(){return ~(-43);}",true);
    compare(b"module main;fn i32 main(){if(!!!false && !!true){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 id(i32 n){return n;}fn i32 main(){return -id(-42);}",true);
    compare(b"module main;fn i32 main(){let i64 x=-42 as i64;if(x== -42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let u8 x=~0;if(x==255){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let i32 x=-2147483648;let i64 y=-9223372036854775808;return 42;}",true);
    compare(b"module main;fn i32 main(){let i64 x=-2147483648;return 42;}",true);
    compare(b"module main;fn i32 main(){let i32 x= - -42;return x;}",true);
    compare(b"module main;fn i32 main(){let Result<i32,bool> r=.ok(1);if(!r.is_ok){return 0;}else{return 42;}}",true);
    compare(b"module main;fn i32 main(){return -true;}",false);
    compare(b"module main;fn i32 main(){return !42;}",false);
    compare(b"module main;fn i32 main(){return ~true;}",false);
    compare(b"module main;fn i32 main(){let u8 x=-1;return 42;}",false);
    compare(b"module main;fn i32 main(){return -9223372036854775808;}",false);
    compare(b"module main;fn i32 main(){return -;}",false);
    compare(b"module main;fn i32 main(){return -42.nope;}",false);
    compare(b"module main;fn i32 main(){let u8 x=1;let i64 y=-x as i64;return 42;}",false);
    compare(b"module main;fn i32 main(){let i64 x=-9223372036854775808 as i64;return 42;}",false);
    compare(b"module main;fn i32 main(){return -2147483648.nope;}",false);
}

fn bytes::Buffer nested_unary(usize count,bool calls,bool captures,bool minimum){
    var bytes::Buffer s=bytes::empty();
    assert(bytes::append(ref mut s,if(captures){b"module main;fn i32 id(i32[1] a,i32 n){return n;}fn i32 main(){let i32[1] a=[0;1];"}
        else{b"module main;fn i32 id(i32 n){return n;}fn i32 main(){"}).is_ok);
    assert(bytes::append(ref mut s,if(minimum){b"let i32 x="}else{b"return "}).is_ok);
    var usize i=0;while(i<count){assert(bytes::append(ref mut s,if(!calls){b"~"}else if(captures){b"(~id(a,"}else{b"(~id("}).is_ok);i+=1;}
    assert(bytes::append(ref mut s,if(minimum){b"-2147483648"}else if(calls){b"~~42"}else{b"42"}).is_ok);
    if(calls){i=0;while(i<count){assert(bytes::append(ref mut s,b"))").is_ok);i+=1;}}
    assert(bytes::append(ref mut s,if(minimum){b";return 42;}"}else{b";}"}).is_ok);return s;
}
@test fn void unary_depth_and_mixed_capture_exits_preserve_raw_limits_on_default_stack(){
    let bytes::Buffer full=nested_unary(32,false,false,false);compare(bytes::view(ref full),true);
    let bytes::Buffer over=nested_unary(33,false,false,false);compare(bytes::view(ref over),false);
    // Minimum literals bypass the primary child, including at depth 32.
    let bytes::Buffer minimum=nested_unary(32,false,false,true);compare(bytes::view(ref minimum),true);
    let bytes::Buffer min_over=nested_unary(33,false,false,true);compare(bytes::view(ref min_over),false);
    let bytes::Buffer mixed=nested_unary(10,true,false,false);compare(bytes::view(ref mixed),true);
    let bytes::Buffer mixed_over=nested_unary(11,true,false,false);compare(bytes::view(ref mixed_over),false);
    let bytes::Buffer capture=nested_unary(10,true,true,false);captured(bytes::view(ref capture),true);
    let bytes::Buffer capture_over=nested_unary(11,true,true,false);captured(bytes::view(ref capture_over),false);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){return -take([20;1],-62);}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn i32 main(){let Option<i32> o=.none;return take([1;1],-switch(o){case .some(v):{v}case .none:{return 42;}});}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n,i32[1] b){return a[0]*10+n+b[0];}fn i32 main(){var i32[1] a=[2;1];let Option<i32> o=.none;return take(a,-switch(o){case .some(v):{v}case .none:{a[0]=4;-18}},a);}",true);
}

@test fn void postfix_and_cast_operands_preserve_raw_ir_precedence_and_diagnostics(){
    compare(b"module main;fn Result<i32,bool> f(){return .ok(42);}fn i32 main(){if(f().is_ok){return 42;}else{return 0;}}",true);
    compare(b"module main;fn Result<i32,bool> f(){return .err(true);}fn i32 main(){if(!f().is_ok){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let u8 x=42;let i64 n=x as u32 as i64;if(n==42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn Result<i32,bool> f(){let Result<i32,bool> r=.ok(42);let i64 x=r? as i64;return .ok(42);}fn i32 main(){switch(f()){case .ok(n):{return n;}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){let i64 x=-42 as i64;if(x== -42){return 42;}else{return 0;}}",true);
    compare(b"module main;fn i32 main(){let i32 n=42;return n.is_ok;}",false);
    compare(b"module main;fn i32 main(){return 42.nope;}",false);
    compare(b"module main;fn i32 main(){return 42.;}",false);
    compare(b"module main;fn i32 main(){let i64 n=42 as bool;return 42;}",false);
    compare(b"module main;fn i32 main(){let i64 n=42 as;return 42;}",false);
    compare(b"module main;fn i32 main(){let i64 n=42 as Missing;return 42;}",false);
    compare(b"module main;fn i32 main(){let i64 n=42 as Option<i32>;return 42;}",false);
    compare(b"module main;fn i32 main(){let i64 n=42 as i64.is_ok;return 42;}",false);
    compare(b"module main;fn Result<i32,bool> f(){return .ok(42);}fn i32 main(){return f().is_ok?;}",false);
    compare(b"module main;fn i32 main(){return 42?;}",false);
}

@test fn void postfix_capture_failures_ranges_and_register_limits_preserve_raw_prefixes(){
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn Result<i32,bool> f(){let Result<i32,bool> r=.ok(22);let i32 x=take([20;1],r?);return .ok(x);}fn i32 main(){switch(f()){case .ok(n):{return n;}case .err(_):{return 0;}}}",true);
    captured(b"module main;fn i32 take(i32[1] a,i32 n){return a[0]+n;}fn Result<i32,bool> f(){let Result<i32,bool> r=.err(true);let i32 x=take([20;1],r?);return .ok(x);}fn i32 main(){switch(f()){case .ok(_):{return 0;}case .err(_):{return 42;}}}",true);
    captured(b"module main;fn i32 take(i32[1] a,bool b){if(b){return a[0]+22;}return 0;}fn i32 main(){let Result<i32,bool> r=.ok(0);return take([20;1],r.is_ok);}",true);
    captured(b"module main;fn Result<i32,bool> f(){let i32[1] a=[20;1];let Result<i32,bool> r=.err(true);let i32 n=r?;return .ok(n);}fn i32 main(){switch(f()){case .ok(_):{return 0;}case .err(_):{return 42;}}}",true);
    compare(b"module main;fn Option<i32> f(){let Option<bool> o=.some(true);let bool b=o?;return .some(42);}fn i32 main(){switch(f()){case .some(n):{return n;}case .none:{return 0;}}}",true);
    compare(b"module main;fn Option<i32> f(){let Option<bool> o=.none;let bool b=o?;return .some(0);}fn i32 main(){switch(f()){case .some(_):{return 0;}case .none:{return 42;}}}",true);
    compare(b"module main;fn Result<i32,i32> f(){let Result<bool,i32> r=.ok(true);let bool b=r?;return .ok(42);}fn i32 main(){switch(f()){case .ok(n):{return n;}case .err(_):{return 0;}}}",true);
    captured(b"module main;fn i32 first(ref i32[] a){return a[0];}fn i32 main(){let i32[1] a=[42;1];let u8 z=0;return first(ref a[(z as usize)..]);}",true);
    compare(b"module main;fn i32 main(){let Result<i32,bool> r=.ok(0);if(false && r.is_ok || true){return 42;}return 0;}",true);
    compare(b"module main;fn Result<i32,bool> f(){let Result<bool,i32> r=.ok(true);let bool b=r?;return .ok(42);}fn i32 main(){return 42;}",false);
    compare(b"module main;fn Result<i32,bool> f(){let Result<i32,bool> r=.ok(0);let bool b=r?.is_ok;return .ok(42);}fn i32 main(){return 42;}",false);
    compare(b"module main;fn i32 main(){let u8 x=42;let usize n=x as u32 as usize as usize;return 42;}",false);
    var usize count=25;while(count<=26){var bytes::Buffer s=bytes::empty();
        assert(bytes::append(ref mut s,b"module main;fn i32 main(){let Result<i32,bool> r=.ok(0);").is_ok);
        var usize i=0;while(i<count){assert(bytes::append(ref mut s,b"let bool ").is_ok);var usize j=0;while(j<=i){assert(bytes::append(ref mut s,b"b").is_ok);j+=1;}
            assert(bytes::append(ref mut s,b"=r.is_ok;").is_ok);i+=1;}
        assert(bytes::append(ref mut s,b"return 42;}").is_ok);compare(bytes::view(ref s),count==25);count+=1;
    }
}

@test fn void preflight_legacy_boundaries_and_record_binary_groups_keep_raw_ir_and_errors(){
    captured(b"module main;struct P{i32 x;}fn i32 main(){let P p=P{.x=20};return (p.x+22);}",true);
    captured(b"module main;struct P{i32 x;}fn i32 main(){let P p=P{.x=42};return (p).x;}",true);
    captured(b"module main;struct P{i32 x;}fn P make(){return P{.x=42};}fn i32 main(){return (make()).x;}",true);
    captured(b"module main;struct P{i32 x;}fn i32 main(){let P p=P{.x=20};return (p.nope+22);}",false);
    captured(b"module main;struct P{i32 x;}fn i32 main(){let P p=P{.x=20};return (p.x.nope+22);}",false);
    compare(b"module main;fn i32 main(){return (if(true){20}else{0})+22;}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(42);return (switch(o){case .some(n):{n}case .none:{0}});}",true);
    compare(b"module main;fn i32 main(){return (if(true){42}else{});}",false);
    var usize groups=31;while(groups<=32){var bytes::Buffer s=bytes::empty();
        assert(bytes::append(ref mut s,b"module main;struct P{i32 x;}fn i32 main(){let P p=P{.x=20};return ").is_ok);
        var usize i=0;while(i<groups){assert(bytes::append(ref mut s,b"(").is_ok);i+=1;}assert(bytes::append(ref mut s,b"p.x+22").is_ok);
        i=0;while(i<groups){assert(bytes::append(ref mut s,b")").is_ok);i+=1;}assert(bytes::append(ref mut s,b";}").is_ok);
        captured(bytes::view(ref s),groups==31);groups+=1;
    }
}

@test fn void staged_conditional_and_aggregate_projections_keep_raw_ir_and_failure_prefixes(){
    compare(b"module main;fn i32 main(){return (if(true){20}else{0}+22);}",true);
    compare(b"module main;fn i32 main(){return ([20,22])[0]+22;}",true);
    compare(b"module main;fn i32 main(){return [42;1][0];}",true);
    captured(b"module main;fn i32 main(){let i32[2] a=[20,22];return (a)[0]+22;}",true);
    captured(b"module main;struct I{i32 x;}struct P{I a;i32 y;}fn i32 main(){return ((P{.a=I{.x=42},.y=0}).a).x;}",true);
    captured(b"module main;struct P{i32 x;}fn i32 main(){return (P{.x=42}).bad;}",false);
    compare(b"module main;fn i32 main(){return (if(true){let i32 x=1;42}else{0});}",true);
    compare(b"module main;fn i32 main(){return (if(true){let i32 x=1;42}else{0})+missing;}",false);
    compare(b"module main;fn i32 main(){return [42;1];}",false);
    compare(b"module main;fn i32 main(){return (if(true){42}else{0}+missing);}",false);
}

@test fn void staged_array_evaluation_preserves_nested_values_wide_lists_and_failure_prefixes(){
    compare(b"module main;fn i32 id(i32 n){return n;}fn i32 main(){return ([id(20),22])[0]+22;}",true);
    compare(b"module main;fn i32 main(){return [[20,22][0],42][1];}",true);
    captured(b"module main;fn i32 main(){let i32[2] a=[20,22];return ((a))[0]+22;}",true);
    compare(b"module main;fn i32 main(){return [42,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0][0];}",true);
    compare(b"module main;fn i32 main(){return [42,][0];}",true);
    compare(b"module main;fn i32 main(){return [20+22;1][0];}",true);
    compare(b"module main;fn i32 main(){return [42,true][0];}",false);
    compare(b"module main;fn i32 main(){return [42;0][0];}",false);
    compare(b"module main;fn i32 main(){return [42;1][true];}",false);
    compare(b"module main;fn i32 main(){return [42;1].missing;}",false);
    compare(b"module main;fn i32 main(){return [42,missing][0];}",false);
    compare(b"module main;fn i32 main(){return [42;1][if(true){return 0;}else{return 0;}];}",false);
}

@test fn void staged_conditional_bodies_keep_scope_joins_control_and_error_prefixes(){
    compare(b"module main;fn i32 main(){return if(true){let i32 n=20;n+22}else{0};}",true);
    compare(b"module main;fn i32 main(){var i32 x=0;let i32 y=if(true){x=20;22}else{x=1;0};return x+y;}",true);
    compare(b"module main;fn i32 main(){return if(false){0}else if(true){if(false){0}else{42}}else{1};}",true);
    compare(b"module main;fn i32 main(){return if(true){var i32 n=0;while(n<2){n+=1;}if(n==0){n=1;}n+40}else{0};}",true);
    compare(b"module main;fn i32 main(){return 20+(if(true){22}else{return 0;});}",true);
    compare(b"module main;fn i32 main(){return (if(true){return 42;}else{return 0;});}",false);
    compare(b"module main;fn i32 main(){return if(true){42}else{true};}",false);
    compare(b"module main;fn i32 main(){return if(true){let i32 n=42;n}else{n};}",false);
    compare(b"module main;fn i32 main(){return if(true){42};}",false);
    compare(b"module main;fn i32 main(){return if(true){let i32 n=42;}else{0};}",false);
}
@test fn void staged_switch_constructor_and_aggregate_tails_keep_raw_domains(){
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(20);return switch(o){case .some(n):{n+22}case .none:{0}};}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=if(true){.some(42)}else{.none};return switch(o){case .none:{0}case .some(n):{n}};}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(20);let Option<i32> p=switch(o){case .some(n):{.some(n+22)}case .none:{.none}};return switch(p){case .some(n):{n}case .none:{0}};}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(42);return switch(o){case .some(n):{switch(o){case .none:{0}case .some(m):{m}}}case .none:{0}};}",true);
    captured(b"module main;fn i32 main(){return (if(true){[42;1]}else{[0;1]})[0];}",true);
    captured(b"module main;struct P{i32 x;}fn i32 main(){return (if(true){P{.x=42}}else{P{.x=0}}).x;}",true);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(42);return switch(o){case .some(n):{n}case .some(m):{m}};}",false);
    compare(b"module main;fn i32 main(){let Option<i32> o=.some(42);let i32 n=0;return switch(o){case .some(n):{n}case .none:{0}};}",false);
}

@test fn void staged_record_field_evaluation_keeps_slot_order_shorthand_and_failures(){
    captured(b"module main;struct P{i32 x;i32 y;}fn i32 id(i32 n){return n;}fn i32 main(){return (P{.x=id(20),.y=22}).x+22;}",true);
    captured(b"module main;struct I{i32 x;}struct P{I a;i32 y;}fn i32 main(){return (P{.a=I{.x=if(true){42}else{0}},.y=0}).a.x;}",true);
    captured(b"module main;struct P{i32 x;}fn i32 main(){let i32 x=42;return (P{.x}).x;}",true);
    captured(b"module main;struct P{i32 x;i32 y;}fn i32 main(){return (P{.x=20,.y=true}).x;}",false);
    captured(b"module main;struct P{i32 x;}fn i32 main(){return (P{.x=missing}).x;}",false);
}
fn void literal_compare(ref u8[] source,bool success){
    var functions::Table t=switch(functions::scan(source)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var static_images::Builder builder=switch(static_images::builder(4096)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    t.literals=switch(literal_collection::collect(ref mut builder,source)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var ir::Program a=ir::empty();a.function_count=t.count;a.entry=t.entry;a.return_types=t.return_types;
    var ir::Program b=a;var usize f=0;while(f<t.count){
        let Result<usize,errors::Error> raw=compiler::lower_body(source,ref t,f,ref mut a,false);
        let Result<usize,errors::Error> staged=compiler::lower_body(source,ref t,f,ref mut b,true);same(ref a,ref b);
        switch(raw){case .ok(_):{assert(staged.is_ok);}case .err(e):{assert(!success);switch(staged){case .ok(_):{assert(false);}case .err(z):{assert(e.kind==z.kind && e.offset==z.offset);}};return;}};f+=1;
    }assert(success);
}
@test fn void staged_static_index_and_cleanup_keep_complete_raw_ir(){
    literal_compare(b"module main;fn i32 main(){return (b\"*\")[0] as i32;}",true);
}
@test fn void staged_static_length_keeps_raw_ir(){
    literal_compare(b"module main;fn i32 main(){if((b\"*\").len==1){return 42;}return 0;}",true);
}
@test fn void staged_static_conditional_index_keeps_raw_ir(){
    literal_compare(b"module main;fn i32 main(){return (b\"*\")[if(true){0}else{1}] as i32;}",true);
}
@test fn void staged_static_bad_index_keeps_raw_error(){
    literal_compare(b"module main;fn i32 main(){return (b\"*\")[true] as i32;}",false);
}
@test fn void staged_static_bad_member_keeps_raw_error(){
    literal_compare(b"module main;fn i32 main(){return (b\"*\").missing as i32;}",false);
}

@test fn void nested_conditional_heads_keep_depth_30_and_31_on_default_stack(){
    var usize depth=30;while(depth<=31){var bytes::Buffer source=bytes::empty();assert(bytes::append(ref mut source,b"module main;fn i32 main(){return if(").is_ok);
        var usize i=0;while(i<depth){assert(bytes::append(ref mut source,b"if(").is_ok);i+=1;}assert(bytes::append(ref mut source,b"true").is_ok);
        i=0;while(i<depth){assert(bytes::append(ref mut source,b"){true}else{false}").is_ok);i+=1;}
        assert(bytes::append(ref mut source,b"){42}else{0};}").is_ok);let ref u8[] input=bytes::view(ref source);
        var functions::Table t=switch(functions::scan(input)){case .ok(v):{v}case .err(_):{assert(false);functions::empty()}};
        var ir::Program p=ir::empty();p.function_count=t.count;p.entry=t.entry;p.return_types=t.return_types;
        switch(compiler::lower_body(input,ref t,t.entry,ref mut p,true)){
            case .ok(_):{assert(depth==30 && verifier::verify(ref p).is_ok);assert(switch(vm::run_with_array_limit(ref p,10000000,65536)){case .ok(n):{n==42}case .err(_):{false}});}
            case .err(e):{assert(depth==31 && e.kind==4);}};depth+=1;
    }
}

@test fn void specialized_aggregate_calls_preserve_destinations_and_execute(){
    captured(b"module main;fn i32[1] make(i32 n){return [n;1];}fn i32 main(){let i32[1] a=make(42);return a[0];}",true);
    captured(b"module main;struct P{i32 x;}fn P make(i32 n){return P{.x=n};}fn i32 main(){return make(42).x;}",true);
    captured(b"module main;struct P{i32 x;}fn P take(i32[1] a,i32 n){return P{.x=a[0]+n};}fn i32 main(){return take([20;1],22).x;}",true);
    captured(b"module main;struct P{i32 x;}fn P take(P p){return p;}fn i32 main(){return take(P{.x=42}).x;}",true);
    captured(b"module main;fn i32[1] make(i32 n){return [n;1];}fn i32 main(){let i32[1] a=make(true);return a[0];}",false);
    captured(b"module main;struct P{i32 x;}fn P make(i32 n){return P{.x=n};}fn i32 main(){return make(42,).x;}",false);
}

@test fn void staged_aggregate_copy_bodies_preserve_snapshots_and_owned_children(){
    captured(b"module main;struct P{i32 x;}fn i32 take(P a,i32 n,P b){return a.x*10+n+b.x;}fn i32 main(){var P p=P{.x=2};return take(p,if(true){p.x=4;18}else{0},p);}",true);
    captured(b"module main;struct I{i32 x;}struct P{I i;i32 y;}fn P make(){return P{.i=I{.x=20},.y=0};}fn i32 main(){let I i=make().i;return i.x+22;}",true);
    captured(b"module main;struct I{i32 x;}struct P{I i;i32 y;}fn I make(){return I{.x=42};}fn i32 main(){let P p=P{.i=make(),.y=0};return p.i.x;}",true);
    captured(b"module main;struct I{i32 x;}struct P{I i;i32 y;}fn i32 main(){let I i=I{.x=42};let P p=P{.i=(i),.y=0};return p.i.x;}",true);
    captured(b"module main;struct I{i32 x;}struct P{I i;i32 y;}fn i32 main(){var P p=P{.i=I{.x=0},.y=0};p.i=(I{.x=42});return p.i.x;}",true);
}
