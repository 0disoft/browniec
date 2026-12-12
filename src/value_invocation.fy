module value_invocation;
import value_program as programs;
import value_runtime as values;
import value_view_runtime as view_runtime;
import value_frames as frames;
import value_frame_layout as layouts;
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
import runtime_input as input_bytes;
import runtime_clock as clock;
import scalar_codec as scalar_codec;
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
    Cleanup stopping;
    cleanup { }
}

pub struct Progress { usize pc; usize frame; usize remaining; bool scanning; bool done; }
pub fn Progress observe(ref Invocation state){
    return Progress{.pc=state.cursor.pc,.frame=state.cursor.frame,.remaining=state.cursor.remaining,
        .scanning=state.cursor.predicate.op!=0,.done=state.cursor.done};
}

// Empty SDK vectors expose their generated element width through the native
// projector. Capacity is computed here using the pinned Vec reserve contract.
@link_name("bc_value_invocation_element_width")
@ffi_borrow(owner)
unsafe extern C fn usize element_width_raw(ptr void owner);

fn usize vector_bytes(ptr void empty,usize count){
    if(count==0){return 0;}
    let usize width=unsafe{element_width_raw(empty)};
    var usize capacity=8;
    while(capacity<count){capacity*=2;}
    return capacity*width;
}

fn usize place_words(ref places::Requirement place){
    if(place.width==0){return 0;}
    if(place.aggregate){return 3+32*(18*place.width+1);}
    if(place.records){return 2+32*(14*place.width+1);}
    if(place.slices){return 1+32*(14*place.width+1);}
    return 32*(9*place.width+1);
}

@link_name("bc_value_invocation_width")
unsafe extern C fn usize width_raw();
// Preserve the original eight-slot admission charge for existing policies.
// The Engine's single-slot backing does not expand the guest heap allowance.
pub fn usize owner_vector_bytes(){return 8*unsafe{width_raw()};}

// Eager backing is charged separately from the typed heap allowance.
pub fn Result<usize,errors::Error> fixed_reservation(ref programs::Program program){
    if(!programs::present(program)){return .err(errors::make(5,0));}
    let ref ir::Program body=ref programs::code(program).body;
    let ref programs::Scratch scratch=programs::scratch(program);
    let ref lists::Requirement list=ref scratch.list;
    let ref places::Requirement place=ref scratch.place;
    let vec::Vec<arrays::State> empty_arrays_State=vec::empty<arrays::State>();
    let vec::Vec<slices::State> empty_slices_State=vec::empty<slices::State>();
    let vec::Vec<borrowed::Frames> empty_borrowed_Frames=vec::empty<borrowed::Frames>();
    let vec::Vec<authority::State> empty_authority_State=vec::empty<authority::State>();
    let vec::Vec<calls::Bindings> empty_calls_Bindings=vec::empty<calls::Bindings>();
    let vec::Vec<children::Bindings> empty_children_Bindings=vec::empty<children::Bindings>();
    let vec::Vec<records::State> empty_records_State=vec::empty<records::State>();
    let vec::Vec<i64> empty_i64=vec::empty<i64>();
    let vec::Vec<usize> empty_usize=vec::empty<usize>();
    let vec::Vec<frames::State> empty_frames_State=vec::empty<frames::State>();
    let vec::Vec<roots::State> empty_roots_State=vec::empty<roots::State>();
    let vec::Vec<bytes::Buffer> empty_bytes_Buffer=vec::empty<bytes::Buffer>();
    let vec::Vec<views::Pool> empty_views_Pool=vec::empty<views::Pool>();
    let usize fixed=vector_bytes(unsafe{ref empty_arrays_State as ptr void},1)+vector_bytes(unsafe{ref empty_slices_State as ptr void},1)+
        vector_bytes(unsafe{ref empty_borrowed_Frames as ptr void},1)+vector_bytes(unsafe{ref empty_authority_State as ptr void},1)+
        vector_bytes(unsafe{ref empty_calls_Bindings as ptr void},1)+vector_bytes(unsafe{ref empty_children_Bindings as ptr void},1)+vector_bytes(unsafe{ref empty_records_State as ptr void},1)+
        vector_bytes(unsafe{ref empty_i64 as ptr void},4096)+3*vector_bytes(unsafe{ref empty_usize as ptr void},32)+vector_bytes(unsafe{ref empty_i64 as ptr void},list.length)+list.bytes+
        vector_bytes(unsafe{ref empty_usize as ptr void},place_words(place))+vector_bytes(unsafe{ref empty_frames_State as ptr void},1)+vector_bytes(unsafe{ref empty_roots_State as ptr void},1)+
        vector_bytes(unsafe{ref empty_bytes_Buffer as ptr void},32)+vector_bytes(unsafe{ref empty_bytes_Buffer as ptr void},1)+2*vector_bytes(unsafe{ref empty_bytes_Buffer as ptr void},16)+
        vector_bytes(unsafe{ref empty_views_Pool as ptr void},if(!programs::scalar_entry(program) && view_runtime::present(body)){1}else{0});
    return .ok(fixed+owner_vector_bytes());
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

// The owning Engine pins Program storage through planning and construction.
pub resource Preparation {
    ptr void program; usize fuel; usize arena; usize array_work;
    usize input_length; values::EntryBudget entry; bool has_input; bool admitted;
    cleanup { }
}
pub fn Result<Preparation,errors::Error> plan_entry(ref programs::Program program,usize fuel,
    usize array_limit,growth::Limits limits,Option<usize> input){
    if(!programs::present(program)){return .err(errors::make(5,0));}
    let bool has_input=programs::accepts_input(program);
    let usize input_length=switch(input){
        case .none:{if(has_input){return .err(errors::make(5,0));}0}
        case .some(length):{
            if(!has_input){return .err(errors::make(5,0));}
            if(length>input_bytes::hard_limit()){return .err(errors::make(13,0));}
            length
        }
    };
    let ref ir::Program body=ref programs::code(program).body;
    let bool aggregates=body.arrays.count!=0 || body.records.count!=0;
    let usize arena=if(aggregates){array_limit}else{0};
    let values::EntryBudget entry=if(programs::scalar_entry(program)){
        values::EntryBudget{.budget=values::Budget{.values=limits,.initial=0},.minimum=0}
    }else{values::entry_budget(program,arena,limits,18446744073709551615)?};
    return .ok(Preparation{.program=unsafe{body as ptr void},.fuel=fuel,.arena=arena,
        .array_work=if(aggregates){1+arena}else{0},.input_length=input_length,.entry=entry,.has_input=has_input,.admitted=false});
}
fn bool matches(ref programs::Program program,ref Preparation plan){
    if(!programs::present(program)){return false;}
    let ref ir::Program body=ref programs::code(program).body;
    return unsafe{(body as ptr void)==plan.program};
}
pub fn Result<usize,errors::Error> admit_entry(ref programs::Program program,ref mut Preparation plan){
    if(!matches(program,plan)){return .err(errors::make(5,0));}
    let ref programs::Scratch scratch=programs::scratch(program);
    let Option<usize> input=if(plan.has_input){.some(plan.input_length)}else{.none};
    discard values::admit_entry(plan.entry,plan.fuel,
        plan.array_work+scratch.list.cost+scratch.place.cost,input)?;
    plan.admitted=true;
    return .ok(0);
}

fn Result<usize,errors::Error> check_prepare_deadline(usize deadline){
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(0);
}
// Construct each fixed table on its own stack frame before entering the VM.
fn Result<vec::Vec<arrays::State>,errors::Error> prepare_array_state(usize arena){
    var vec::Vec<arrays::State> array_state=vec::empty<arrays::State>();
    if(!vec::push<arrays::State>(ref mut array_state,arrays::empty(arena)).is_ok){return .err(errors::make(15,0));}
    return .ok(array_state);
}
fn Result<vec::Vec<slices::State>,errors::Error> prepare_loans(){
    var vec::Vec<slices::State> loans=vec::empty<slices::State>();
    if(!vec::push<slices::State>(ref mut loans,slices::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(loans);
}
fn Result<vec::Vec<borrowed::Frames>,errors::Error> prepare_borrows(){
    var vec::Vec<borrowed::Frames> borrows=vec::empty<borrowed::Frames>();
    if(!vec::push<borrowed::Frames>(ref mut borrows,borrowed::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(borrows);
}
fn Result<vec::Vec<authority::State>,errors::Error> prepare_auth(){
    var vec::Vec<authority::State> auth=vec::empty<authority::State>();
    if(!vec::push<authority::State>(ref mut auth,authority::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(auth);
}
fn Result<vec::Vec<calls::Bindings>,errors::Error> prepare_call_sites(){
    var vec::Vec<calls::Bindings> call_sites=vec::empty<calls::Bindings>();
    if(!vec::push<calls::Bindings>(ref mut call_sites,calls::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(call_sites);
}
fn Result<vec::Vec<children::Bindings>,errors::Error> prepare_child_sites(){
    var vec::Vec<children::Bindings> child_sites=vec::empty<children::Bindings>();
    if(!vec::push<children::Bindings>(ref mut child_sites,children::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(child_sites);
}
fn Result<vec::Vec<records::State>,errors::Error> prepare_record_state(){
    var vec::Vec<records::State> record_state=vec::empty<records::State>();
    if(!vec::push<records::State>(ref mut record_state,records::empty()).is_ok){return .err(errors::make(15,0));}
    return .ok(record_state);
}
pub fn Result<Invocation,errors::Error> prepare_entry(ref programs::Program program,
    Preparation plan,ref u8[] input,usize deadline,ref mut bool cleanup_failed){
    if(!plan.admitted || !matches(program,ref plan)){return .err(errors::make(5,0));}
    let u8 scalar_kind=programs::scalar_kind(program);
    let bool scalar=scalar_kind!=0;
    if(input.len!=(if(scalar){scalar_codec::width(scalar_kind)}else{plan.input_length})){return .err(errors::make(5,0));}
    let bool has_input=plan.has_input;
    let ref ir::Program body=ref programs::code(program).body;
    let usize arena=plan.arena;
    let usize preparation=plan.array_work;
    let usize fuel=plan.fuel;
    let growth::Limits limits=plan.entry.budget.values;
    let ref programs::Scratch scratch=programs::scratch(program);
    let ref lists::Requirement list=ref scratch.list;
    let ref places::Requirement place=ref scratch.place;
    let bytes::Buffer payload=if(preparation!=0){arrays::prepare(arena)?}else{bytes::empty()};
    // The sealed Program owns the verified storage decision. Empty frame
    // vectors identify this shape on resume. Keep the full quota reservation.
    let bool leaf=scalar && programs::compact_scalar(program);
    let vec::Vec<arrays::State> array_state=if(leaf){vec::empty<arrays::State>()}else{prepare_array_state(arena)?};
    let vec::Vec<slices::State> loans=if(leaf){vec::empty<slices::State>()}else{prepare_loans()?};
    let vec::Vec<borrowed::Frames> borrows=if(leaf){vec::empty<borrowed::Frames>()}else{prepare_borrows()?};
    // Scalar proofs admit no slice authority. Keep the conservative reservation
    // and pass empty views on every quantum without allocating receipt banks.
    let vec::Vec<authority::State> auth=if(scalar){vec::empty<authority::State>()}else{prepare_auth()?};
    let vec::Vec<calls::Bindings> call_sites=if(scalar){vec::empty<calls::Bindings>()}else{prepare_call_sites()?};
    let vec::Vec<children::Bindings> child_sites=if(scalar){vec::empty<children::Bindings>()}else{prepare_child_sites()?};
    let vec::Vec<records::State> record_state=if(leaf){vec::empty<records::State>()}else{prepare_record_state()?};
    discard check_prepare_deadline(deadline)?;
    // Verified scalar leaves never enter a second register frame. Preserve
    // the full admission ceiling and all 32 frames for programs with calls.
    let usize slots=if(leaf){body.registers}else if(scalar && body.call_count==0){128}else{4096};
    let lists::Requirement bank=lists::Requirement{.length=slots,.bytes=slots*8,.cost=0};
    var vec::Vec<i64> registers=lists::prepare_values(ref bank)?;
    if(scalar){
        let i64 argument=switch(scalar_codec::decode(scalar_kind,input)){
            case .ok(v):{v}case .err(_):{return .err(errors::make(5,0));}
        };
        let ref mut i64[] values=vec::view_mut_i64(ref mut registers);
        values[body.register_starts[body.entry]]=argument;
    }
    let vec::Vec<usize> return_pcs=if(leaf){vec::empty<usize>()}else{frame_words(0)?};
    let vec::Vec<usize> return_dsts=if(leaf){vec::empty<usize>()}else{frame_words(0)?};
    let vec::Vec<usize> functions=if(leaf){vec::empty<usize>()}else{frame_words(body.entry)?};
    let vec::Vec<i64> list_cells=lists::prepare_values(list)?;
    let bytes::Buffer list_scratch=lists::prepare_encoded(list)?;
    let vec::Vec<usize> place_state=places::prepare_metered(place,fuel-preparation-list.cost)?;
    var vec::Vec<frames::State> frame_state=vec::empty<frames::State>();
    var vec::Vec<roots::State> root_state=vec::empty<roots::State>();
    var vec::Vec<bytes::Buffer> frame_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> frame_scratch=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_scratch=vec::empty<bytes::Buffer>();
    discard check_prepare_deadline(deadline)?;
    var usize remaining=if(scalar){fuel}else{values::setup(program,ref mut frame_state,ref mut root_state,ref mut frame_data,
        ref mut frame_scratch,ref mut root_data,ref mut root_scratch,limits,fuel-preparation)?};
    var vec::Vec<views::Pool> pool=vec::empty<views::Pool>();
    let Option<errors::Error> input_failure=if(scalar){.none}else{switch(open_views(program,has_input,input,ref mut pool,ref frame_state,
        ref mut root_state,ref mut root_data,ref mut root_scratch,limits,ref mut remaining,deadline)){
        case .ok(bound):{
            if(bound && check_prepare_deadline(deadline).is_ok){.none}
            else{.some(errors::absent(errors::deadline_kind(),0))}
        }
        case .err(e):{.some(values::failure(e,0))}
    }};
    switch(input_failure){case .some(e):{
        let Result<i64,errors::Error> prepared_cleanup=values::finish_views(ref mut frame_state,ref mut root_state,ref mut frame_data,
            ref mut frame_scratch,ref mut root_data,ref mut root_scratch,ref mut pool,.ok(0));
        *cleanup_failed=!prepared_cleanup.is_ok;
        return .err(e);
    }case .none:{}};
    return .ok(Invocation{.program=unsafe{body as ptr void},
        .cursor=execution::begin(body,remaining-list.cost-place.cost),.limits=limits,
        .arrays=array_state,.payload=payload,.loans=loans,.borrows=borrows,.authority=auth,
        .calls=call_sites,.children=child_sites,.records=record_state,.registers=registers,
        .return_pcs=return_pcs,.return_dsts=return_dsts,.functions=functions,.list_cells=list_cells,
        .list_scratch=list_scratch,.place_state=place_state,.frames=frame_state,.roots=root_state,
        .frame_data=frame_data,.frame_scratch=frame_scratch,.root_data=root_data,.root_scratch=root_scratch,.views=pool,
        .stopping=idle_cleanup()});
}

fn Result<bool,frames::Error> open_views(ref programs::Program program,bool has_input,ref u8[] input,
    ref mut vec::Vec<views::Pool> pool,ref vec::Vec<frames::State> frame_state,
    ref mut vec::Vec<roots::State> root_state,ref mut vec::Vec<bytes::Buffer> root_data,
    ref mut vec::Vec<bytes::Buffer> root_scratch,growth::Limits limits,ref mut usize remaining,usize deadline){
    let ref ir::Program body=ref programs::code(program).body;
    discard view_runtime::setup(body,pool,frame_state,root_state,root_data,root_scratch,limits,remaining)?;
    if(!has_input){return .ok(true);}
    let usize encoded=programs::code(program).parameters[body.register_starts[body.entry]] as usize;
    if(encoded<17 || encoded>32){return .err(.State);}
    return view_runtime::bind_input(encoded-17,input,pool,frame_state,root_state,root_data,root_scratch,limits,remaining,deadline);
}

// The sidecar only projects disjoint field addresses. Policy, dispatch, and
// cleanup run in Fairy C. The immutable snapshot must remain pinned on resume.
@link_name("bc_value_invocation_drive")
@ffi_borrow(owner) @ffi_borrow(program) @ffi_borrow(result)
unsafe extern C fn void drive_raw(ptr mut void owner,ptr void program,usize visits,usize allowance,usize deadline,ptr mut void result);
@link_name("bc_value_invocation_finish_buffer")
@ffi_borrow(owner) @ffi_borrow(program) @ffi_borrow(terminal)
unsafe extern C fn void finish_buffer_raw(ptr mut void owner,ptr void program,ptr mut void terminal);

pub struct Outcome { u8 phase; bool cleanup_failed; bool stopping; i64 value; errors::Error error; }
struct Cleanup { Outcome terminal; views::Shutdown views; roots::Drain roots; frames::Abort frames;
    context::Cleanup loans; usize place; u8 phase; }
// phase: 0 pending, 1 returned, 2 guest failure, 3 cancelled, 4 invalid request.
fn Outcome outcome(u8 phase,i64 value,errors::Error failure){
    return Outcome{.phase=phase,.cleanup_failed=false,.stopping=false,.value=value,.error=failure};
}
fn Cleanup idle_cleanup(){
    return Cleanup{.terminal=outcome(0,0,errors::absent(0,0)),.views=views::idle_shutdown(),
        .roots=roots::idle_drain(),.frames=frames::idle_abort(),
        .loans=context::idle_cleanup(),.place=0,.phase=0};
}
fn Outcome timeout(){return outcome(2,0,errors::absent(errors::deadline_kind(),0));}
pub fn Outcome advance(ref mut Invocation state,ref programs::Program program,usize visits,usize allowance){
    if(state.cursor.done || visits==0 || visits>4096 || allowance==0 ||
        !programs::present(program) || programs::buffer_output(program)){
        return outcome(4,0,errors::make(5,0));
    }
    return drive(state,program,visits,allowance,0);
}
// Phase: 0 guest, 1 prepare the copy, 2 copy, 3 clean up, 4 complete.
pub struct BufferReturn {
    usize serial;
    usize binding;
    usize length;
    usize limit;
    usize offset;
    u8 phase;
}
pub fn BufferReturn buffer_return(usize output_limit){
    return BufferReturn{.serial=0,.binding=0,.length=0,.limit=output_limit,.offset=0,.phase=0};
}
pub fn Result<Invocation,errors::Error> prepare_buffer(ref programs::Program program,
    ref u8[] input,usize fuel,growth::Limits limits){
    if(!programs::buffer_output(program)){return .err(errors::absent(5,0));}
    let Option<usize> length=if(programs::accepts_input(program)){.some(input.len)}else{.none};
    var Preparation plan=plan_entry(program,fuel,0,limits,length)?;
    discard admit_entry(program,ref mut plan)?;
    var bool failed=false;
    return prepare_entry(program,plan,input,0,ref mut failed);
}

// Use the Engine's existing staged terminal cleanup without changing its
// Invocation layout or dispatching guest code after reaching the return site.
fn Result<bool,errors::Error> stop_buffer(ref mut Invocation state,ref mut BufferReturn work,
    ref programs::Program program,Outcome terminal){
    var Outcome event=terminal;
    unsafe{finish_buffer_raw(state as ptr mut void,program as ptr void,ref mut event as ptr mut void);};
    if(event.cleanup_failed || !event.stopping){return .err(errors::absent(5,0));}
    work.phase=3;
    return .ok(false);
}
fn Result<bool,errors::Error> drive_buffer(ref mut Invocation state,ref mut BufferReturn work,
    ref programs::Program program,bool cancelled,bool finishing){
    let Outcome event=drive(state,program,if(cancelled){0}else{256},256,0);
    if(event.cleanup_failed){return .err(errors::absent(5,0));}
    if(event.stopping){work.phase=3;return .ok(false);}
    if(event.phase==0){return .ok(false);}
    if(event.phase!=1){return .err(event.error);}
    work.phase=if(finishing){4}else{1};
    return .ok(finishing);
}
// The caller privately owns the destination for this Invocation. Only a
// successful terminal step authorizes publication of its initialized bytes.
pub fn Result<bool,errors::Error> advance_buffer(ref mut Invocation state,ref mut BufferReturn work,
    ref mut bytes::Buffer output,ref programs::Program program,bool cancelled){
    if(state.cursor.done || !programs::buffer_output(program)){return .err(errors::absent(5,0));}
    let ref ir::Program body=ref programs::code(program).body;
    if(unsafe{(body as ptr void)!=state.program}){return .err(errors::absent(5,0));}
    if(work.phase==0 || work.phase==3){
        let bool finishing=work.phase==3;
        return drive_buffer(state,work,program,cancelled,finishing);
    }
    if(work.phase==4){return .err(errors::absent(5,0));}
    if(cancelled){return stop_buffer(state,work,program,cancelled_buffer());}
    if(work.phase==1){
        return switch(begin_buffer_copy(state,work,program,output)){
            case .ok(_):{work.phase=2;.ok(false)}
            case .err(e):{stop_buffer(state,work,program,outcome(2,0,e))}
        };
    }
    return switch(advance_buffer_copy(state,work,output)){
        case .ok(done):{if(done){stop_buffer(state,work,program,outcome(1,0,errors::absent(0,0)))}else{.ok(false)}}
        case .err(e):{
            let errors::Error failure=return_failure(e,work.offset);
            stop_buffer(state,work,program,outcome(2,0,failure))
        }
    };
}
fn Outcome cancelled_buffer(){return outcome(3,0,errors::absent(errors::cancelled_kind(),0));}
fn Result<bool,roots::Error> advance_buffer_copy(ref Invocation state,ref BufferReturn work,ref mut bytes::Buffer output){
    return roots::advance_return(vec::at<roots::State>(ref state.roots,0),ref state.root_data,
        ref state.root_scratch,work.serial,work.binding,work.length,output);
}
fn errors::Error return_failure(roots::Error e,usize offset){
    return errors::make(switch(e){
        case .Quota:{13}case .Fuel:{8}case .Allocation:{15}
        case .State:{5}case .Binding:{5}case .Serial:{5}case .Owners:{5}case .Bounds:{5}
    },offset);
}
fn Result<usize,errors::Error> begin_buffer_copy(ref Invocation state,ref mut BufferReturn work,
    ref programs::Program program,ref mut bytes::Buffer output){
    let ref ir::Program code=ref programs::code(program).body;
    let usize pc=state.cursor.pc;
    if(pc>=code.count || code.code[pc*8]!=94 || state.cursor.frame!=0){return .err(errors::absent(5,0));}
    let usize offset=code.offsets[pc];
    let frames::Token token=values::token(ref state.frames,0,offset)?;
    let frames::Address result=frames::Address{.frame=0,.generation=token.generation,.slot=code.code[pc*8+2] as usize};
    let ref roots::State owners=vec::at<roots::State>(ref state.roots,0);
    // Only prepaid cleanup follows this final copy. No guest step can reuse the balance.
    var usize fuel=state.cursor.remaining;
    let frames::BufferKey key=switch(frames::buffer_view_key(programs::layout(program),
        vec::at<frames::State>(ref state.frames,0),ref state.frame_data,result,owners,ref state.root_data,
        ref state.root_scratch,ref mut fuel)){
        case .ok(v):{v}case .err(e):{return .err(values::failure(e,offset));}
    };
    let usize length=switch(roots::describe(owners,ref state.root_data,ref state.root_scratch,key.serial,key.binding)){
        case .ok(v):{v.length}case .err(_):{return .err(errors::make(5,offset));}
    };
    if(length>work.limit){return .err(errors::make(20,offset));}
    return switch(roots::begin_return(owners,ref state.root_data,ref state.root_scratch,
        key.serial,key.binding,state.limits,ref mut fuel,output)){
        case .ok(v):{work.serial=key.serial;work.binding=key.binding;work.length=length;work.offset=offset;.ok(v)}
        case .err(e):{.err(return_failure(e,offset))}
    };
}
pub fn Outcome cancel(ref mut Invocation state,ref programs::Program program){
    if(state.cursor.done || !programs::present(program)){return outcome(4,0,errors::make(5,0));}
    return drive(state,program,0,0,0);
}
fn Outcome drive(ref mut Invocation state,ref programs::Program program,usize visits,usize allowance,usize deadline){
    let ref ir::Program body=ref programs::code(program).body;
    if(unsafe{(body as ptr void)!=state.program}){return outcome(4,0,errors::make(5,0));}
    var Outcome result=outcome(4,0,errors::make(5,0));
    unsafe{drive_raw(state as ptr mut void,program as ptr void,visits,allowance,deadline,ref mut result as ptr mut void);};
    return result;
}

@link_name("bc_runtime_engine_binding") unsafe extern C fn void binding_raw(u32 number);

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
    ref mut vec::Vec<views::Pool> views,ref mut Cleanup stopping,usize visits,usize allowance,usize deadline,
    u32 staged,ptr void saved_program,ref mut Outcome result){
    // Retain the typed transport witness outside the valid quantum range.
    if(visits>4096){unsafe{binding_raw(64)};return;}
    if(cursor.done || !programs::present(program)){*result=outcome(4,0,errors::make(5,0));return;}
    let ref ir::Program body=ref programs::code(program).body;
    if(unsafe{(body as ptr void)!=saved_program}){*result=outcome(4,0,errors::make(5,0));return;}
    let bool buffer_terminal=staged==2;
    if(buffer_terminal && (!programs::buffer_output(program) || stopping.terminal.stopping ||
        cursor.frame!=0 || cursor.pc>=body.count || body.code[cursor.pc*8]!=94)){
        *result=outcome(4,0,errors::make(5,0));return;
    }
    if(programs::scalar_entry(program)){
        // No host, aggregate, or borrowed-value authority exists in the eval proof.
        *result=drive_scalar(program,cursor,*limits,arrays,payload,loans,borrows,auth,calls,children,records,registers,
            return_pcs,return_dsts,functions,list_cells,list_scratch,place_state,frames,roots,
            frame_data,frame_scratch,root_data,root_scratch,views,visits,allowance,deadline);
        return;
    }
    let ref mut arrays::State arena=vec::at_mut<arrays::State>(arrays,0);
    let ref mut slices::State loan=vec::at_mut<slices::State>(loans,0);
    let ref mut borrowed::Frames borrowed_frames=vec::at_mut<borrowed::Frames>(borrows,0);
    let ref mut authority::State receipts=vec::at_mut<authority::State>(auth,0);
    let ref mut calls::Bindings call_sites=vec::at_mut<calls::Bindings>(calls,0);
    let ref mut children::Bindings child_sites=vec::at_mut<children::Bindings>(children,0);
    var Outcome terminal=stopping.terminal;
    var Option<errors::Error> view_error=.none;
    let bool resuming=terminal.stopping;
    if(resuming){
        // The returned value stays private until cleanup completes. Latch a
        // stop while it can still prevent publication, without restarting cleanup.
        if(terminal.phase==1){
            if(deadline!=0 && clock::expired(deadline)){terminal=timeout();}
            else if(visits==0){terminal=outcome(3,0,errors::absent(errors::cancelled_kind(),0));}
            terminal.stopping=true;
            stopping.terminal=terminal;
        }
        if(stopping.phase==4){
            if(stopping.place!=vec::len<usize>(place_state)){
                let bool done=places::advance_abort(place_state,ref mut stopping.place);
                *result=terminal;
                if(done){stopping.phase=5;}
                return;
            }
            stopping.phase=5;
        }
        let Result<bool,errors::Error> advanced=if(stopping.phase==5){
            context::advance_cleanup(ref mut stopping.loans,child_sites,call_sites,receipts,
                borrowed_frames,loan,arena,bytes::len(payload))
        }else{advance_cleanup(stopping,programs::layout(program),views,frames,roots,
            frame_data,frame_scratch,root_data,root_scratch)};
        switch(advanced){
            case .ok(done):{if(!done){*result=terminal;return;}}
            case .err(e):{view_error=.some(e);}
        };
        terminal.stopping=false;
    }else{
        if(buffer_terminal){terminal=*result;}
        else if(deadline!=0 && clock::expired(deadline)){terminal=timeout();}
        else if(visits==0){terminal=outcome(3,0,errors::absent(errors::cancelled_kind(),0));}
        else{
            let Result<Option<i64>,errors::Error> executed=dispatch(program,cursor,*limits,arena,payload,loan,
                borrowed_frames,auth,calls,children,records,registers,return_pcs,return_dsts,functions,list_cells,
                list_scratch,place_state,frames,roots,frame_data,frame_scratch,root_data,root_scratch,views,visits,allowance,deadline);
            terminal=switch(executed){
                case .err(e):{outcome(2,0,e)}
                case .ok(v):{switch(v){
                    case .none:{outcome(0,0,errors::absent(0,0))}
                    case .some(value):{outcome(1,value,errors::absent(0,0))}
                }}
            };
            if(terminal.phase<=1 && deadline!=0 && clock::expired(deadline)){terminal=timeout();}
            if(terminal.phase==0){*result=terminal;return;}
            if(terminal.phase==1 && programs::buffer_output(program)){
                cursor.done=false;*result=terminal;return;
            }
        }
        cursor.predicate.op=0;
        if((staged!=0 || programs::buffer_output(program)) && !(terminal.phase==2 && terminal.error.kind==5)){
            switch(begin_cleanup(terminal,views,roots,vec::len<usize>(place_state))){
                case .ok(work):{
                    cursor.done=false;
                    *stopping=work;
                    *result=work.terminal;return;
                }
                case .err(e):{view_error=.some(e);}
            };
        }else{
            view_error=switch(view_runtime::shutdown(views,roots,root_data,root_scratch)){
                case .ok(_):{.none}case .err(e):{.some(values::failure(e,0))}
            };
        }
    }
    if(!resuming){places::abort(place_state);}
    // Check cleanup independently of the guest diagnostic so it can surface.
    let Result<i64,errors::Error> view_cleanup=switch(view_error){case .none:{.ok(0)}case .some(e):{.err(e)}};
    let Result<i64,errors::Error> drained=if(resuming){view_cleanup}else{
        let Result<i64,errors::Error> values_cleaned=values::finish(frames,roots,frame_data,frame_scratch,
            root_data,root_scratch,view_cleanup);
        context::finish(child_sites,call_sites,receipts,borrowed_frames,loan,arena,payload,values_cleaned)
    };
    cursor.done=true;cursor.predicate.op=0;
    *result=switch(drained){
        case .err(e):{
            if(terminal.phase==1){terminal=outcome(4,0,e);}
            terminal.cleanup_failed=true;
            terminal
        }
        case .ok(_):{
            if(terminal.phase==1 && deadline!=0 && clock::expired(deadline)){timeout()}else{terminal}
        }
    };
}


fn Result<Cleanup,errors::Error> begin_cleanup(Outcome terminal,ref vec::Vec<views::Pool> pools,
    ref vec::Vec<roots::State> stores,usize place_words){
    let usize count=vec::len<views::Pool>(pools);
    if(count>1 || vec::len<roots::State>(stores)!=1){return .err(errors::make(5,0));}
    var Cleanup work=idle_cleanup();
    work.terminal=terminal;work.terminal.stopping=true;
    work.place=place_words%32;
    if(count==0){work.phase=1;return .ok(work);}
    work.views=views::begin_shutdown(vec::at<views::Pool>(pools,0));
    return .ok(work);
}
fn Result<bool,errors::Error> advance_cleanup(ref mut Cleanup work,ref layouts::Plan layout,ref mut vec::Vec<views::Pool> pools,
    ref mut vec::Vec<frames::State> states,ref mut vec::Vec<roots::State> stores,
    ref mut vec::Vec<bytes::Buffer> frames,ref mut vec::Vec<bytes::Buffer> frame_scratch,
    ref mut vec::Vec<bytes::Buffer> data,ref mut vec::Vec<bytes::Buffer> scratch){
    if(vec::len<roots::State>(stores)!=1 || vec::len<frames::State>(states)!=1){return .err(errors::make(5,0));}
    if(work.phase==0){
        if(advance_view_cleanup(work,pools,stores,data,scratch)?){work.phase=1;}
        return .ok(false);
    }
    let ref mut roots::State store=vec::at_mut<roots::State>(stores,0);
    if(work.phase==1){
        let Result<roots::Drain,roots::Error> drain=if(work.views.roots.checked==16){
            roots::resume_drain(ref work.views.roots,store,data,scratch)
        }else{roots::begin_drain(store,data,scratch)};
        work.roots=switch(drain){
            case .ok(v):{v}case .err(_):{return .err(errors::make(5,0));}
        };
        work.phase=2;return .ok(false);
    }
    if(work.phase==2){
        switch(roots::advance_drain(ref mut work.roots,store,data,scratch)){
            case .ok(done):{if(done){work.phase=3;}}
            case .err(_):{return .err(errors::make(5,0));}
        };
        return .ok(false);
    }
    if(work.phase==3){
        switch(frames::advance_abort(ref mut work.frames,layout,vec::at_mut<frames::State>(states,0),frames,frame_scratch)){
            case .ok(done):{if(done){work.phase=4;}}
            case .err(e):{return .err(values::failure(e,0));}
        };
        return .ok(false);
    }
    return .err(errors::make(5,0));
}
fn Result<bool,errors::Error> advance_view_cleanup(ref mut Cleanup work,ref mut vec::Vec<views::Pool> pools,
    ref mut vec::Vec<roots::State> stores,ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    if(vec::len<views::Pool>(pools)!=1 || vec::len<roots::State>(stores)!=1){return .err(errors::make(5,0));}
    return switch(views::advance_shutdown(ref mut work.views,vec::at_mut<views::Pool>(pools,0),
        vec::at_mut<roots::State>(stores,0),data,scratch)){
        case .ok(v):{.ok(v)}case .err(e):{.err(values::failure(view_runtime::failure(e),0))}
    };
}

// The emitted-C fixture keeps the same typed function as the Windows binding.
pub fn void retain_native_binding(){
    let programs::Program program=programs::absent();
    var execution::Cursor cursor=execution::Cursor{.pc=0,.frame=0,.remaining=0,
        .predicate=view_runtime::idle_predicate(),.done=false};
    let growth::Limits limits=growth::Limits{.object=0,.instance=0,.engine=0};
    var vec::Vec<arrays::State> arrays=vec::empty<arrays::State>();
    var bytes::Buffer payload=bytes::empty();
    var vec::Vec<slices::State> loans=vec::empty<slices::State>();
    var vec::Vec<borrowed::Frames> borrows=vec::empty<borrowed::Frames>();
    var vec::Vec<authority::State> auth=vec::empty<authority::State>();
    var vec::Vec<calls::Bindings> call_sites=vec::empty<calls::Bindings>();
    var vec::Vec<children::Bindings> child_sites=vec::empty<children::Bindings>();
    var vec::Vec<records::State> records=vec::empty<records::State>();
    var vec::Vec<i64> registers=vec::empty<i64>();
    var vec::Vec<usize> return_pcs=vec::empty<usize>();
    var vec::Vec<usize> return_dsts=vec::empty<usize>();
    var vec::Vec<usize> functions=vec::empty<usize>();
    var vec::Vec<i64> list_cells=vec::empty<i64>();
    var bytes::Buffer list_scratch=bytes::empty();
    var vec::Vec<usize> place_state=vec::empty<usize>();
    var vec::Vec<frames::State> frames=vec::empty<frames::State>();
    var vec::Vec<roots::State> roots=vec::empty<roots::State>();
    var vec::Vec<bytes::Buffer> frame_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> frame_scratch=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_data=vec::empty<bytes::Buffer>();
    var vec::Vec<bytes::Buffer> root_scratch=vec::empty<bytes::Buffer>();
    var vec::Vec<views::Pool> views=vec::empty<views::Pool>();
    var Cleanup stopping=idle_cleanup();
    var Outcome result=outcome(4,0,errors::make(5,0));
    drive_inner(ref program,ref mut cursor,ref limits,ref mut arrays,ref mut payload,ref mut loans,
        ref mut borrows,ref mut auth,ref mut call_sites,ref mut child_sites,ref mut records,ref mut registers,
        ref mut return_pcs,ref mut return_dsts,ref mut functions,ref mut list_cells,ref mut list_scratch,
        ref mut place_state,ref mut frames,ref mut roots,ref mut frame_data,ref mut frame_scratch,
        ref mut root_data,ref mut root_scratch,ref mut views,ref mut stopping,4097,0,0,0,null,ref mut result);
}

// Verified scalar leaves need no suspended state during a synchronous call.
// Keep each VM visit bounded, including the final out-of-Fuel instruction.
pub fn bool immediate_leaf(ref programs::Program program){
    if(!programs::compact_scalar(program)){return false;}
    let ref programs::Scratch scratch=programs::scratch(program);
    return scratch.list.cost==0 && scratch.place.cost==0 && scratch.list.length==0 && scratch.place.width==0;
}
pub fn Outcome evaluate_leaf(ref programs::Program program,ref u8[] input,usize fuel,usize deadline,ref mut usize remaining){
    if(!immediate_leaf(program)){return outcome(4,0,errors::make(5,0));}
    let ref ir::Program body=ref programs::code(program).body;
    var i64[128] registers=[0;128];
    registers[body.register_starts[body.entry]]=switch(scalar_codec::decode(programs::scalar_kind(program),input)){
        case .ok(v):{v}case .err(_):{return outcome(4,0,errors::make(5,0));}
    };
    var execution::Cursor cursor=execution::begin(body,fuel);
    while(true){
        let Result<Option<i64>,errors::Error> advanced=execution::run_leaf(body,ref mut registers[..body.registers],ref mut cursor,4096,deadline);
        *remaining=cursor.remaining;
        switch(advanced){
            case .err(e):{return outcome(2,0,e);}
            case .ok(progress):{
                if(deadline!=0 && clock::expired(deadline)){return timeout();}
                switch(progress){
                    case .none:{}
                    case .some(value):{return outcome(1,value,errors::absent(0,0));}
                };
            }
        };
    }
    return outcome(4,0,errors::make(5,0));
}

fn Outcome drive_scalar(ref programs::Program program,ref mut execution::Cursor cursor,growth::Limits limits,
    ref mut vec::Vec<arrays::State> arrays,ref mut bytes::Buffer payload,ref mut vec::Vec<slices::State> loans,
    ref mut vec::Vec<borrowed::Frames> borrows,
    ref mut vec::Vec<authority::State> auth,ref mut vec::Vec<calls::Bindings> call_sites,
    ref mut vec::Vec<children::Bindings> child_sites,ref mut vec::Vec<records::State> records,
    ref mut vec::Vec<i64> registers,ref mut vec::Vec<usize> return_pcs,ref mut vec::Vec<usize> return_dsts,
    ref mut vec::Vec<usize> functions,ref mut vec::Vec<i64> list_cells,ref mut bytes::Buffer list_scratch,
    ref mut vec::Vec<usize> place_state,ref mut vec::Vec<frames::State> frames,ref mut vec::Vec<roots::State> roots,
    ref mut vec::Vec<bytes::Buffer> frame_data,ref mut vec::Vec<bytes::Buffer> frame_scratch,
    ref mut vec::Vec<bytes::Buffer> root_data,ref mut vec::Vec<bytes::Buffer> root_scratch,
    ref mut vec::Vec<views::Pool> views,usize visits,usize allowance,usize deadline){
    if(deadline!=0 && clock::expired(deadline)){return timeout();}
    if(visits==0){return outcome(3,0,errors::absent(errors::cancelled_kind(),0));}
    if(!vec::is_empty<authority::State>(auth) || !vec::is_empty<calls::Bindings>(call_sites) ||
        !vec::is_empty<children::Bindings>(child_sites)){return outcome(4,0,errors::make(5,0));}
    let ref ir::Program body=ref programs::code(program).body;
    let Result<Option<i64>,errors::Error> advanced=if(vec::is_empty<usize>(functions)){
        if(allowance==0 || !vec::is_empty<usize>(return_pcs) || !vec::is_empty<usize>(return_dsts) ||
            !vec::is_empty<arrays::State>(arrays) || !vec::is_empty<slices::State>(loans) ||
            !vec::is_empty<borrowed::Frames>(borrows) || !vec::is_empty<records::State>(records)){
            return outcome(4,0,errors::make(5,0));
        }
        execution::run_leaf(body,vec::view_mut_i64(registers),cursor,visits,deadline)
    }else{
        let programs::Program plain=programs::absent();
        var mutable::Frame[1] unused=[mutable::empty();1];
        execution::run_batch(body,vec::at_mut<arrays::State>(arrays,0),payload,
            vec::at_mut<slices::State>(loans,0),vec::at_mut<borrowed::Frames>(borrows,0),ref mut unused[..0],
            vec::view_mut<authority::State>(auth),vec::view_mut<calls::Bindings>(call_sites),
            vec::view_mut<children::Bindings>(child_sites),programs::loans(program),
            list_cells,list_scratch,place_state,ref plain,frames,roots,frame_data,frame_scratch,root_data,root_scratch,
            views,limits,vec::at_mut<records::State>(records,0),vec::view_mut_i64(registers),vec::view_mut_usize(return_pcs),
            vec::view_mut_usize(return_dsts),vec::view_mut_usize(functions),cursor,visits,allowance,deadline)
    };
    return switch(advanced){
        case .err(e):{outcome(2,0,e)}
        case .ok(progress):{
            if(deadline!=0 && clock::expired(deadline)){return timeout();}
            switch(progress){
                case .none:{outcome(0,0,errors::absent(0,0))}
                case .some(value):{outcome(1,value,errors::absent(0,0))}
            }
        }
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
    ref mut vec::Vec<views::Pool> views,usize visits,usize allowance,usize deadline){
    var mutable::Frame[1] unused=[mutable::empty();1];
    return execution::run_batch(ref programs::code(program).body,arena,payload,loan,borrows,ref mut unused[..0],
        vec::view_mut<authority::State>(auth),vec::view_mut<calls::Bindings>(calls),vec::view_mut<children::Bindings>(children),
        programs::loans(program),list_cells,list_scratch,place_state,program,frames,roots,frame_data,frame_scratch,
        root_data,root_scratch,views,limits,vec::at_mut<records::State>(records,0),vec::view_mut_i64(registers),
        vec::view_mut_usize(return_pcs),vec::view_mut_usize(return_dsts),vec::view_mut_usize(functions),cursor,visits,allowance,deadline);
}
