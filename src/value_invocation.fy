module value_invocation;
import value_program as programs;
import value_runtime as values;
import value_view_runtime as view_runtime;
import value_frames as frames;
import value_roots as roots;
import value_buffer_views as views;
import buffer_growth as growth;
import vm_execution as execution;
import array_vm as arrays;
import array_list_vm as lists;
import place_dispatch as places;
import struct_vm as records;
import slice_vm as slices;
import slice_call_vm as borrowed;
import slice_mutable_call_vm as mutable;
import slice_authority as authority;
import slice_authority_call_vm as calls;
import slice_reborrow_vm as children;
import slice_reborrow_context as context;
import ir as ir;
import errors as errors;
import std::bytes as bytes;
import std::vec as vec;

// The caller pins the original Program snapshot for this object's lifetime.
// A saved address authenticates that borrow; it is never dereferenced.
pub resource Invocation {
    ptr void program;
    execution::Cursor cursor;
    growth::Limits limits;
    vec::Vec<arrays::State> arrays;
    bytes::Buffer payload;
    vec::Vec<slices::State> loans;
    vec::Vec<borrowed::Frames> borrows;
    vec::Vec<authority::State> authority;
    vec::Vec<calls::Bindings> calls;
    vec::Vec<children::Bindings> children;
    vec::Vec<records::State> records;
    vec::Vec<i64> registers;
    vec::Vec<usize> return_pcs;
    vec::Vec<usize> return_dsts;
    vec::Vec<usize> functions;
    vec::Vec<i64> list_cells;
    bytes::Buffer list_scratch;
    vec::Vec<usize> place_state;
    vec::Vec<frames::State> frames;
    vec::Vec<roots::State> roots;
    vec::Vec<bytes::Buffer> frame_data;
    vec::Vec<bytes::Buffer> frame_scratch;
    vec::Vec<bytes::Buffer> root_data;
    vec::Vec<bytes::Buffer> root_scratch;
    vec::Vec<views::Pool> views;
    cleanup { }
}

pub struct Progress { usize pc; usize frame; usize remaining; bool scanning; bool done; }
pub fn Progress observe(ref Invocation state){
    return Progress{.pc=state.cursor.pc,.frame=state.cursor.frame,.remaining=state.cursor.remaining,
        .scanning=state.cursor.predicate.op!=0,.done=state.cursor.done};
}

fn Result<vec::Vec<usize>,errors::Error> frame_words(usize first){
    var vec::Vec<usize> cells=vec::empty<usize>();
    if(!vec::reserve<usize>(ref mut cells,32).is_ok){return .err(errors::make(15,0));}
    var usize i=0;while(i<32){
        if(!vec::push<usize>(ref mut cells,if(i==0){first}else{0}).is_ok){return .err(errors::make(15,0));}
        i+=1;
    }
    return .ok(cells);
}

pub fn Result<Invocation,errors::Error> prepare(ref programs::Program program,
    usize fuel,usize array_limit,growth::Limits limits){
    if(!programs::present(program)){return .err(errors::make(5,0));}
    let ref ir::Program body=ref programs::code(program).body;
    let bool aggregates=body.arrays.count!=0 || body.records.count!=0;
    let usize arena=if(aggregates){array_limit}else{0};
    let values::Budget budget=values::budget(program,arena,limits,fuel)?;
    let usize preparation=if(aggregates){1+arena}else{0};
    let lists::Requirement list=lists::requirement(body)?;
    let places::Requirement place=places::requirement(body)?;
    if(fuel<budget.initial+preparation+list.cost+place.cost){return .err(errors::make(8,0));}
    let bytes::Buffer payload=if(aggregates){arrays::prepare(arena)?}else{bytes::empty()};
    var vec::Vec<arrays::State> array_state=vec::empty<arrays::State>();
    if(!vec::push<arrays::State>(ref mut array_state,arrays::empty(arena)).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<slices::State> loans=vec::empty<slices::State>();
    if(!vec::push<slices::State>(ref mut loans,slices::empty()).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<borrowed::Frames> borrows=vec::empty<borrowed::Frames>();
    if(!vec::push<borrowed::Frames>(ref mut borrows,borrowed::empty()).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<authority::State> auth=vec::empty<authority::State>();
    if(!vec::push<authority::State>(ref mut auth,authority::empty()).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<calls::Bindings> call_sites=vec::empty<calls::Bindings>();
    if(!vec::push<calls::Bindings>(ref mut call_sites,calls::empty()).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<children::Bindings> child_sites=vec::empty<children::Bindings>();
    if(!vec::push<children::Bindings>(ref mut child_sites,children::empty()).is_ok){return .err(errors::make(15,0));}
    var vec::Vec<records::State> record_state=vec::empty<records::State>();
    if(!vec::push<records::State>(ref mut record_state,records::empty()).is_ok){return .err(errors::make(15,0));}
    let lists::Requirement bank=lists::Requirement{.length=4096,.bytes=32768,.cost=0};
    let vec::Vec<i64> registers=lists::prepare_values(ref bank)?;
    let vec::Vec<usize> return_pcs=frame_words(0)?;
    let vec::Vec<usize> return_dsts=frame_words(0)?;
    let vec::Vec<usize> functions=frame_words(body.entry)?;
    let vec::Vec<i64> list_cells=lists::prepare_values(ref list)?;
    let bytes::Buffer list_scratch=lists::prepare_encoded(ref list)?;
    let vec::Vec<usize> place_state=places::prepare_metered(ref place,fuel-preparation-list.cost)?;
    var vec::Vec<frames::State> frame_state=vec::empty<frames::State>();
    var vec::Vec<roots::State> root_state=vec::empty<roots::State>();
    var vec::Vec<bytes::Buffer> frame_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> frame_scratch=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_scratch=vec::empty<bytes::Buffer>();
    var usize remaining=values::setup(program,ref mut frame_state,ref mut root_state,ref mut frame_data,
        ref mut frame_scratch,ref mut root_data,ref mut root_scratch,budget.values,fuel-preparation)?;
    var vec::Vec<views::Pool> pool=vec::empty<views::Pool>();
    switch(view_runtime::setup(body,ref mut pool,ref frame_state,ref mut root_state,
        ref root_data,ref root_scratch,budget.values,ref mut remaining)){
        case .ok(_):{}case .err(e):{
            discard values::finish_views(ref mut frame_state,ref mut root_state,ref mut frame_data,
                ref mut frame_scratch,ref mut root_data,ref mut root_scratch,ref mut pool,.err(values::failure(e,0)));
            return .err(values::failure(e,0));
        }
    };
    return .ok(Invocation{.program=unsafe{body as ptr void},
        .cursor=execution::begin(body,remaining-list.cost-place.cost),.limits=budget.values,
        .arrays=array_state,.payload=payload,.loans=loans,.borrows=borrows,.authority=auth,
        .calls=call_sites,.children=child_sites,.records=record_state,.registers=registers,
        .return_pcs=return_pcs,.return_dsts=return_dsts,.functions=functions,.list_cells=list_cells,
        .list_scratch=list_scratch,.place_state=place_state,.frames=frame_state,.roots=root_state,
        .frame_data=frame_data,.frame_scratch=frame_scratch,.root_data=root_data,.root_scratch=root_scratch,.views=pool});
}

// The sidecar only projects disjoint field addresses. Policy, dispatch, and
// cleanup run in Fairy C. The immutable snapshot must remain pinned on resume.
@link_name("bc_value_invocation_drive")
unsafe extern C fn void drive_raw(ptr mut void owner,ptr void program,usize visits,usize allowance,ptr mut void result);

pub struct Outcome { u8 phase; i64 value; errors::Error error; }
// phase: 0 pending, 1 returned, 2 guest failure, 3 cancelled, 4 invalid request.
fn Outcome outcome(u8 phase,i64 value,errors::Error failure){
    return Outcome{.phase=phase,.value=value,.error=failure};
}
pub fn Outcome advance(ref mut Invocation state,ref programs::Program program,usize visits,usize allowance){
    if(state.cursor.done || visits==0 || visits>4096 || allowance==0 || !programs::present(program)){
        return outcome(4,0,errors::make(5,0));
    }
    return drive(state,program,visits,allowance);
}
pub fn Outcome cancel(ref mut Invocation state,ref programs::Program program){
    if(state.cursor.done || !programs::present(program)){return outcome(4,0,errors::make(5,0));}
    return drive(state,program,0,0);
}
fn Outcome drive(ref mut Invocation state,ref programs::Program program,usize visits,usize allowance){
    let ref ir::Program body=ref programs::code(program).body;
    if(unsafe{(body as ptr void)!=state.program}){return outcome(4,0,errors::make(5,0));}
    var Outcome result=outcome(4,0,errors::make(5,0));
    unsafe{drive_raw(state as ptr mut void,program as ptr void,visits,allowance,ref mut result as ptr mut void);};
    return result;
}

fn void drive_inner(ref programs::Program program,ref mut execution::Cursor cursor,
    ref growth::Limits limits,ref mut vec::Vec<arrays::State> arrays,ref mut bytes::Buffer payload,
    ref mut vec::Vec<slices::State> loans,ref mut vec::Vec<borrowed::Frames> borrows,
    ref mut vec::Vec<authority::State> auth,ref mut vec::Vec<calls::Bindings> calls,
    ref mut vec::Vec<children::Bindings> children,ref mut vec::Vec<records::State> records,
    ref mut vec::Vec<i64> registers,ref mut vec::Vec<usize> return_pcs,
    ref mut vec::Vec<usize> return_dsts,ref mut vec::Vec<usize> functions,
    ref mut vec::Vec<i64> list_cells,ref mut bytes::Buffer list_scratch,ref mut vec::Vec<usize> place_state,
    ref mut vec::Vec<frames::State> frames,ref mut vec::Vec<roots::State> roots,
    ref mut vec::Vec<bytes::Buffer> frame_data,ref mut vec::Vec<bytes::Buffer> frame_scratch,
    ref mut vec::Vec<bytes::Buffer> root_data,ref mut vec::Vec<bytes::Buffer> root_scratch,
    ref mut vec::Vec<views::Pool> views,usize visits,usize allowance,ref mut Outcome result){
    let ref mut arrays::State arena=vec::at_mut<arrays::State>(arrays,0);
    let ref mut slices::State loan=vec::at_mut<slices::State>(loans,0);
    let ref mut borrowed::Frames borrowed_frames=vec::at_mut<borrowed::Frames>(borrows,0);
    let Result<Option<i64>,errors::Error> executed=if(visits==0){.err(errors::absent(errors::cancelled_kind(),0))}
        else{dispatch(program,cursor,*limits,arena,payload,loan,borrowed_frames,auth,calls,children,records,
            registers,return_pcs,return_dsts,functions,list_cells,list_scratch,place_state,
            frames,roots,frame_data,frame_scratch,root_data,root_scratch,views,visits,allowance)};
    var Outcome terminal=outcome(0,0,errors::make(0,0));
    switch(executed){
        case .err(e):{terminal=outcome(if(visits==0){3}else{2},0,e);}
        case .ok(v):{switch(v){
            case .none:{*result=terminal;return;}
            case .some(value):{terminal=outcome(1,value,errors::make(0,0));}
        };}
    };
    places::abort(place_state);
    // Check cleanup independently of the guest diagnostic so it can surface.
    let Result<i64,errors::Error> values_cleaned=values::finish_views(frames,roots,frame_data,frame_scratch,
        root_data,root_scratch,views,.ok(0));
    let ref mut authority::State receipts=vec::at_mut<authority::State>(auth,0);
    let ref mut calls::Bindings call_sites=vec::at_mut<calls::Bindings>(calls,0);
    let ref mut children::Bindings child_sites=vec::at_mut<children::Bindings>(children,0);
    let Result<i64,errors::Error> drained=context::finish(child_sites,call_sites,receipts,borrowed_frames,
        loan,arena,payload,values_cleaned);
    cursor.done=true;cursor.predicate.op=0;
    *result=switch(drained){
        case .err(e):{outcome(4,0,e)}
        case .ok(_):{terminal}
    };
}

fn Result<Option<i64>,errors::Error> dispatch(ref programs::Program program,ref mut execution::Cursor cursor,
    growth::Limits limits,ref mut arrays::State arena,ref mut bytes::Buffer payload,
    ref mut slices::State loan,ref mut borrowed::Frames borrows,ref mut vec::Vec<authority::State> auth,
    ref mut vec::Vec<calls::Bindings> calls,ref mut vec::Vec<children::Bindings> children,
    ref mut vec::Vec<records::State> records,ref mut vec::Vec<i64> registers,ref mut vec::Vec<usize> return_pcs,
    ref mut vec::Vec<usize> return_dsts,ref mut vec::Vec<usize> functions,ref mut vec::Vec<i64> list_cells,
    ref mut bytes::Buffer list_scratch,ref mut vec::Vec<usize> place_state,ref mut vec::Vec<frames::State> frames,
    ref mut vec::Vec<roots::State> roots,ref mut vec::Vec<bytes::Buffer> frame_data,ref mut vec::Vec<bytes::Buffer> frame_scratch,
    ref mut vec::Vec<bytes::Buffer> root_data,ref mut vec::Vec<bytes::Buffer> root_scratch,
    ref mut vec::Vec<views::Pool> views,usize visits,usize allowance){
    var mutable::Frame[1] unused=[mutable::empty();1];
    return execution::run_batch(ref programs::code(program).body,arena,payload,loan,borrows,ref mut unused[..0],
        vec::view_mut<authority::State>(auth),vec::view_mut<calls::Bindings>(calls),vec::view_mut<children::Bindings>(children),
        programs::loans(program),list_cells,list_scratch,place_state,program,frames,roots,frame_data,frame_scratch,
        root_data,root_scratch,views,limits,vec::at_mut<records::State>(records,0),vec::view_mut_i64(registers),
        vec::view_mut_usize(return_pcs),vec::view_mut_usize(return_dsts),vec::view_mut_usize(functions),cursor,visits,allowance);
}
