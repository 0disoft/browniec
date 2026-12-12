module vm;
import ir as ir;
import errors as errors;
import metadata_budget as compile_budget;
import verifier as verifier;
import array_vm as array_vm;
import array_list_vm as list_values;
import place_dispatch as places;
import slice_vm as slices;
import slice_call_vm as borrowed;
import slice_lifecycle_vm as lifecycle;
import vm_execution as execution;
import slice_authority as authority;
import slice_authority_call_vm as calls;
import slice_reborrow_vm as children;
import slice_reborrow_ir as proof;
import slice_reborrow_context as context;
import std::bytes as bytes;
import slice_result_ir as result_ir;
import slice_result_runtime as result_runtime;
import slice_result_execution as result_execution;
import array_owners as owners;
import array_slices as slice_tickets;
import value_ir as value_ir;
import value_program as value_program;
import value_runtime as value_runtime;
import buffer_growth as value_limits;

// Native-only private dialect, independently admitted. Ordinary run/CLI and
// capability flags still reject borrowed-result source and private opcodes.
pub fn Result<result_runtime::Returned,errors::Error> run_slice_result(ref result_ir::Program p,
    usize function,ref result_runtime::Capture[] captures,ref i64[] values,
    ref mut result_runtime::State state,ref mut u8[] data,usize fuel){
    return result_execution::execute(p,function,captures,values,state,data,fuel);
}

// Formal-indexed native owned roots copy by value in the initial transaction.
// This private entry point does not enable borrowed results in public source/ABI.
pub fn Result<result_runtime::Returned,errors::Error> run_slice_result_owned(ref result_ir::Program p,
    usize function,ref result_runtime::Capture[] captures,ref i64[] values,ref owners::Token[] inputs,
    ref mut result_runtime::State state,ref mut u8[] data,usize fuel){
    return result_execution::execute_owned(p,function,captures,values,inputs,state,data,fuel);
}

// Ordinary scalar entry in the canonical returned-view coordinator. Borrowed
// source declarations remain gated publicly; this is the native caller path.
pub fn Result<result_execution::Scalar,errors::Error> run_slice_scalar(ref result_ir::Program p,
    usize function,ref result_runtime::Capture[] captures,ref i64[] values,ref owners::Token[] inputs,
    ref mut result_runtime::State state,ref mut u8[] data,usize fuel){
    return result_execution::execute_scalar(p,function,captures,values,inputs,state,data,fuel);
}

// Own all invocation state when main calls helpers returning borrowed slices.
// The entry result is a scalar. No borrowed handle outlives the backing store.
pub fn Result<i64,errors::Error> run_slice_main(ref result_ir::Program p,usize fuel){
    let ref ir::Program body=ref p.body;
    if(body.entry>=body.function_count || body.entry>=16 || body.arities[body.entry]!=0 ||
        body.return_types[body.entry]!=1 || p.elements[body.entry]!=0 ||
        body.array_results[body.entry]!=0 || body.record_results[body.entry]!=0){
        return .err(errors::make(5,0));
    }
    let usize capacity=if(body.arrays.count!=0 || body.records.count!=0){65536}else{0};
    let usize preparation=if(capacity==0){0}else{1+capacity};
    let list_values::Requirement list_plan=list_values::requirement(body)?;
    let places::Requirement place_plan=places::requirement(body)?;
    if(fuel<preparation+result_runtime::cost()+list_plan.cost+place_plan.cost){
        return .err(errors::make(8,0));
    }
    var bytes::Buffer payload=if(capacity==0){bytes::empty()}else{array_vm::prepare(capacity)?};
    var result_runtime::State state=result_runtime::empty(capacity);
    let result_runtime::Capture[1] captures=[result_runtime::capture(slice_tickets::Ticket{.slot=16,.generation=0},false,false)];
    let i64[1] values=[0];
    let owners::Token[1] inputs=[owners::Token{.slot=0,.generation=0}];
    let result_execution::Scalar result=run_slice_scalar(p,body.entry,ref captures[..0],
        ref values[..0],ref inputs[..0],ref mut state,bytes::view_mut(ref mut payload),fuel-preparation)?;
    return .ok(result.value);
}

// Guest calls use bounded VM frames, never native recursion. Register reads are
// verified per function, so reclaimed frame slots need no per-call zero-fill.
pub fn Result<i64, errors::Error> run(ref ir::Program p, usize fuel) {
    return run_with_array_limit(p, fuel, 65536);
}
pub fn Result<i64,errors::Error> eval_i32(ref ir::Program p,i64 argument,usize fuel){
    if(argument< -2147483648 || argument>2147483647){return .err(errors::absent(10,0));}
    let usize checked=verifier::verify_eval_i32(p)?;
    return eval_once(p,argument,fuel);
}

pub fn Result<i64,errors::Error> eval_i64(ref ir::Program p,i64 argument,usize fuel){
    discard verify_wide_eval(p)?;
    return eval_once(p,argument,fuel);
}
pub fn Result<i64,errors::Error> eval_i64_project(ref ir::Program p,i64 argument,usize fuel,ref mut usize compile_fuel){
    var verifier::Validation validation=verifier::begin_scalar_validation(p,0,compile_fuel,true)?;
    while(!verifier::advance_scalar_validation(p,ref mut validation,0,compile_fuel)?){}
    discard verifier::finish_scalar_validation(p,ref validation,0,compile_fuel)?;
    var verifier::ScalarGraphWork graph=verifier::scalar_graph_work();
    while(!verifier::advance_scalar_project_graph(p,ref mut graph,0,compile_fuel)?){}
    return eval_once(p,argument,fuel);
}
fn Result<usize,errors::Error> verify_wide_eval(ref ir::Program p){
    var usize fuel=compile_budget::unlimited();
    discard verifier::inspect_eval_scalar(p,9,0,ref mut fuel)?;
    return .ok(p.count);
}

pub struct EvalCase { i64 input; i64 expected; }
pub struct EvalFailure { usize row; errors::Error error; i64 actual; }

pub struct Mismatch { usize row; i64 actual; }
pub struct Mismatches { bool collect; usize count; Mismatch[16] details; }
pub fn Mismatches mismatches(bool collect){
    return Mismatches{.collect=collect,.count=0,.details=[Mismatch{.row=0,.actual=0};16]};
}

// Verify and plan the immutable Program once. Each row starts with fresh VM
// state except for register storage, whose reads are covered by the verifier.
pub fn Result<usize,EvalFailure> test_i32(ref ir::Program p,ref EvalCase[] cases,usize fuel,ref mut Mismatches misses){
    return test_scalar(p,cases,fuel,false,misses);
}
pub fn Result<usize,EvalFailure> test_i64(ref ir::Program p,ref EvalCase[] cases,usize fuel){
    var Mismatches misses=mismatches(false);
    return test_scalar(p,cases,fuel,true,ref mut misses);
}
fn Result<usize,EvalFailure> test_scalar(ref ir::Program p,ref EvalCase[] cases,usize fuel,bool wide,ref mut Mismatches misses){
    let Result<usize,errors::Error> checked=if(wide){verify_wide_eval(p)}else{verifier::verify_eval_i32(p)};
    switch(checked){
        case .ok(_):{}
        case .err(e):{return .err(EvalFailure{.row=0,.error=e,.actual=0});}
    };
    var i64[4096] registers=[0;4096];
    var Option<value_program::Scratch> scratch=.none;
    var usize i=0;
    while(i<cases.len){
        let i64 argument=cases[i].input;
        if(!wide && (argument< -2147483648 || argument>2147483647)){
            return .err(EvalFailure{.row=i+1,.error=errors::absent(10,0),.actual=0});
        }
        if(i==0){
            scratch=.some(switch(execution::plain_scratch(p)){
                case .ok(v):{v}
                case .err(e):{return .err(EvalFailure{.row=1,.error=e,.actual=0});}
            });
        }
        let i64 value=switch(eval_entry(p,argument,fuel,scratch,ref mut registers)){
            case .ok(v):{v}
            case .err(e):{return .err(EvalFailure{.row=i+1,.error=e,.actual=0});}
        };
        if(value!=cases[i].expected){
            if(!misses.collect){return .err(EvalFailure{.row=i+1,.error=errors::absent(0,0),.actual=value});}
            if(misses.count<misses.details.len){
                let usize index=misses.count;
                misses.details[index]=Mismatch{.row=i+1,.actual=value};
            }
            misses.count+=1;
        }
        i+=1;
    }
    return .ok(i);
}

fn Result<i64,errors::Error> eval_once(ref ir::Program p,i64 argument,usize fuel){
    var i64[4096] registers=[0;4096];
    return eval_entry(p,argument,fuel,.none,ref mut registers);
}

fn Result<i64,errors::Error> eval_entry(ref ir::Program p,i64 argument,usize fuel,
    Option<value_program::Scratch> scratch,ref mut i64[] registers){
    var array_vm::State arrays=array_vm::empty(0);
    var bytes::Buffer payload=bytes::empty();
    var slices::State loans=slices::empty();
    var borrowed::Frames frames=borrowed::empty();
    return execution::execute_entry(p,fuel,ref mut arrays,ref mut payload,ref mut loans,ref mut frames,argument,scratch,registers);
}
// Private native typed-value entry. Retains the complete independent proof and
// exact code/layout, then reuses ordinary aggregate/loan/place execution. Public
// source/ordinary/image admission still reject this dialect.
pub fn Result<i64,errors::Error> run_values(ref value_ir::Program unit,usize fuel,usize array_limit,value_limits::Limits limits){
    let value_program::Program program=switch(value_program::retain(unit)){
        case .ok(v):{v}case .err(e):{return .err(e.code);}
    };
    return run_retained_values(ref program,fuel,array_limit,limits);
}

// Native callers pin one proved Program and may execute it repeatedly. All
// mutable backing, authority, and Fuel belong to this invocation.
pub fn Result<i64,errors::Error> run_retained_values(ref value_program::Program program,usize fuel,
    usize array_limit,value_limits::Limits limits){
    if(!value_program::present(program) || value_program::buffer_output(program)){return .err(errors::make(5,0));}
    let ref ir::Program p=ref value_program::code(program).body;
    let bool aggregates=p.arrays.count!=0 || p.records.count!=0;
    let usize arena=if(aggregates){array_limit}else{0};
    let value_runtime::Budget budget=value_runtime::budget(program,arena,limits,fuel)?;
    let usize preparation=if(aggregates){1+arena}else{0};
    let list_values::Requirement list_plan=list_values::requirement(p)?;
    let places::Requirement place_plan=places::requirement(p)?;
    if(fuel<budget.initial+preparation+list_plan.cost+place_plan.cost){return .err(errors::make(8,0));}
    var bytes::Buffer payload=bytes::empty();if(aggregates){payload=array_vm::prepare(arena)?;}
    var array_vm::State arrays=array_vm::empty(arena);var slices::State loans=slices::empty();var borrowed::Frames frames=borrowed::empty();
    var authority::State[1] receipts=[authority::empty();1];var calls::Bindings[1] call_sites=[calls::empty();1];
    var children::Bindings[1] child_sites=[children::empty();1];
    let Result<i64,errors::Error> outcome=execution::execute_values(program,fuel-preparation,ref mut arrays,ref mut payload,
        ref mut loans,ref mut frames,ref mut receipts,ref mut call_sites,ref mut child_sites,limits);
    return context::finish(ref mut child_sites[0],ref mut call_sites[0],ref mut receipts[0],ref mut frames,ref mut loans,ref mut arrays,ref payload,outcome);
}
// Public admission supplies the exact immutable forest before Fuel/backing.
// Fresh roots need no second proof; every outcome passes through canonical drain.
fn Result<i64, errors::Error> run_canonical(ref ir::Program p, ref proof::Sites sites, usize fuel,
    ref mut array_vm::State arrays, ref mut bytes::Buffer payload,
    ref mut slices::State loans, ref mut borrowed::Frames frames) {
    var authority::State[1] receipts=[authority::empty();1];
    var calls::Bindings[1] call_sites=[calls::empty();1];
    var children::Bindings[1] child_sites=[children::empty();1];
    let Result<i64,errors::Error> outcome=execution::execute_canonical(p,sites,fuel,
        arrays,payload,loans,frames,ref mut receipts,ref mut call_sites,ref mut child_sites);
    return context::finish(ref mut child_sites[0],ref mut call_sites[0],ref mut receipts[0],frames,loans,arrays,payload,outcome);
}
pub fn Result<i64, errors::Error> run_with_array_limit(ref ir::Program p, usize fuel, usize array_limit) {
    let proof::Sites sites = verifier::verify_sites(p)?;
    var usize remaining = fuel;
    var bytes::Buffer payload = bytes::empty();
    let bool aggregates = p.arrays.count != 0 || p.records.count != 0;
    var array_vm::State arrays = array_vm::empty(if (aggregates) { array_limit } else { 0 });
    if (aggregates) {
        if (array_limit > 65536) { return .err(errors::make(13, 0)); }
        let usize preparation = 1 + array_limit;
        let list_values::Requirement list_plan=list_values::requirement(p)?;
        let places::Requirement place_plan=places::requirement(p)?;
        if (remaining < preparation+list_plan.cost+place_plan.cost) { return .err(errors::make(8, 0)); }
        remaining -= preparation;
        payload = array_vm::prepare(array_limit)?;
    }
    var slices::State loans = slices::empty();
    var borrowed::Frames frames = borrowed::empty();
    if(sites.count!=0){
        return run_canonical(p,ref sites,remaining,ref mut arrays,ref mut payload,ref mut loans,ref mut frames);
    }
    var usize site = 0;
    while (site < 16) {
        if (p.slice_roots[site] == 0 && ir::exclusive(p, site)) {
            return run_canonical(p, ref sites, remaining, ref mut arrays, ref mut payload, ref mut loans, ref mut frames);
        }
        site += 1;
    }
    let Result<i64, errors::Error> outcome = execution::execute(p, remaining, ref mut arrays, ref mut payload, ref mut loans, ref mut frames);
    return lifecycle::finish(ref mut frames, ref mut loans, ref mut arrays, ref payload, outcome);
}
