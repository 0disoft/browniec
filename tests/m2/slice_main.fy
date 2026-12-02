module tests::m2::slice_main;
import compiler as compiler;
import slice_result_ir as ir;
import slice_result_runtime as runtime;
import slice_result_execution as execution;
import array_owners as owners;
import array_slices as slices;
import errors as errors;
import vm as vm;

fn Result<usize,errors::Error> compare(ref u8[] source){
    let ir::Program p=compiler::inspect_slice_result_ir(source)?;
    // Independently run the same graph with caller-owned backing to measure
    // dispatch/cleanup fuel, excluding the fresh invocation's allocation.
    var runtime::State state=runtime::empty(64);var u8[64] data=[0;64];
    let runtime::Capture[1] captures=[runtime::capture(slices::Ticket{.slot=16,.generation=0},false,false)];
    let i64[1] values=[0];let owners::Token[1] inputs=[owners::Token{.slot=0,.generation=0}];
    let usize budget=16000000;
    let execution::Scalar baseline=vm::run_slice_scalar(ref p,p.body.entry,ref captures[..0],
        ref values[..0],ref inputs[..0],ref mut state,ref mut data,budget)?;
    let usize exact=65537+budget-baseline.remaining;
    assert(baseline.value==42 && vm::run_slice_main(ref p,exact)?==42);
    switch(vm::run_slice_main(ref p,exact-1)){case .ok(_):{assert(false);}case .err(e):{assert(e.kind==8);}};
    assert(vm::run_slice_main(ref p,exact)?==42);
    return .ok(exact);
}
@test fn void fresh_main_runs_shared_and_exclusive_returns_with_exact_fuel(){
    assert(compare(b"module main;fn ref i32[] tail(ref i32[] p){return ref p[1..];}fn i32 main(){let ref i32[] a=tail(ref [42;2]);return a[0];}").is_ok);
    assert(compare(b"module main;fn ref mut i32[] tail(ref mut i32[] p){return ref mut p[1..];}fn i32 main(){let ref mut i32[] a=tail(ref mut [0;2]);a[0]=42;return a[0];}").is_ok);
}
