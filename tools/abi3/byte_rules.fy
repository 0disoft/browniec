module byte_rules;

import sdk_contract as contract;

import std::bytes as bytes;
import std::vec as vec;
import errors as errors;
import ir as ir;
import byte_fast as fast;
import byte_plan as layout;
import source_error as diagnostics;
import source_snapshot as sources;
import module_index as modules;
import module_input_entry as entries;
import module_input_program as programs;
import retention_plan as retention;
import static_image as images;
import metadata_budget as budget;
import catalog_digest as sha;
import verifier as verifier;
import slice_result_execution as execution;
import slice_result_cursor as cursors;
import slice_result_frames as frames;
import slice_result_runtime as runtime;
import input_reference_views as views;
import runtime_output as output;
import array_vm as backing;
import array_list_vm as lists;
import place_dispatch as places;
import struct_call_vm as calls;
import call_capture_plan as captures;
import fuel as meter;
import runtime_execution_memory as memory;

unsafe extern C fn u32 bc3_vm_stopped(usize poll_token);

struct Digest { u8[64] hex; }
pub struct Prepared {
    verifier::ReferenceReturnProof proof;
    captures::Plan recipes;
    layout::Plan compact;
    lists::Requirement list;
    places::Requirement place;
    usize capacity;
    usize work;
    usize entry_cost;
    usize minimum;
    usize scratch;
}
pub resource Store { Digest digest; vec::Vec<Prepared> plans; vec::Vec<programs::Program> programs; cleanup { } }
pub fn Store empty(){return Store{.digest=Digest{.hex=[0;64]},.plans=vec::empty<Prepared>(),.programs=vec::empty<programs::Program>()};}
pub fn void dispose(Store store){}

// The four little-endian limit bytes precede the source hash in the identity.
fn Result<u8[64],errors::Error> identity(ref u8[] framed){
    let ref u8[] prefix=b"brownie.deployment/2|bytes/1|main::evaluate|i32|pure|byte-fuel/1|";
    let u8[64] hash=switch(sha::digest(framed[4..])){
        case .ok(v):{sha::hexadecimal(v)}
        case .err(_):{return .err(errors::absent(5,0));}
    };
    var u8[160] encoded=[0;160];
    var usize i=0;
    while(i<prefix.len){encoded[i]=prefix[i];i+=1;}
    var usize j=0;
    while(j<4){encoded[i+j]=framed[j];j+=1;}
    while(j<68){encoded[i+j]=hash[j-4];j+=1;}
    return switch(sha::digest(ref encoded[..i+j])){
        case .ok(v):{.ok(sha::hexadecimal(v))}
        case .err(_):{.err(errors::absent(5,0))}
    };
}

fn Result<Prepared,errors::Error> prepare(ref programs::Program program,usize deadline){
    let proof=verifier::inspect_input_returns(programs::code(program),programs::literals(program))?;
    let ref ir::Program body=ref programs::code(program).body;
    let usize capacity=if(body.arrays.count!=0 || body.records.count!=0){65536}else{0};
    let lists::Requirement list=lists::requirement(body)?;
    let places::Requirement place=places::requirement(body)?;
    let usize work=calls::cost(body,body.entry,0)?+body.arities[body.entry];
    let usize scratch=memory::scratch_bytes(ref list,ref place,capacity!=0,true)?;
    var usize allowance=budget::unlimited();
    let captures::Plan recipes=captures::prepare_metered(body,deadline,ref mut allowance)?;
    let layout::Plan compact=layout::prepare(body,ref proof.statics,recipes.frame_depth as usize);
    let usize entry_cost=contract::entry()+meter::input_prepare()+runtime::cost()+work;
    let usize minimum=entry_cost+list.cost+place.cost+if(capacity==0){0}else{1+capacity};
    return .ok(Prepared{.entry_cost=entry_cost,.minimum=minimum,.compact=compact,.proof=proof,.recipes=recipes,.list=list,.place=place,.capacity=capacity,.work=work,.scratch=scratch});
}
// inspect_input_returns proves scalar definitions at joins and backedges.
// The compact VM reads the entry slice separately, copies scalar arguments
// before each call and forwards only proven single-use values. No cell
// needs an initial value. Keep the saved VM's depth-based reset otherwise.
pub fn usize reset_cells(ref Store store){
    let ref Prepared plan=vec::at<Prepared>(ref store.plans,0);
    if(plan.compact.ready){return 0;}
    let usize depth=plan.recipes.frame_depth as usize;
    return if(depth==0 || depth>=31){4096}else{(depth+1)*128};
}
pub fn u32 eligible(ref Store store){
    let ref Prepared plan=vec::at<Prepared>(ref store.plans,0);
    return if(plan.compact.ready){1}else{0};
}
pub fn usize scratch_bytes(ref Store store){
    return vec::at<Prepared>(ref store.plans,0).scratch;
}

pub fn Result<Store,errors::Error> compile(ref u8[] framed,usize deadline){
    if(framed.len<=4 || framed.len>4100){return .err(errors::absent(10,0));}
    var sources::Builder builder=switch(sources::builder(4096,64)){
        case .ok(v):{v}case .err(_):{return .err(errors::absent(4,0));}
    };
    if(!sources::add(ref mut builder,b"main",framed[4..]).is_ok){return .err(errors::absent(1,0));}
    let sources::Snapshot snapshot=switch(sources::freeze(ref builder)){
        case .ok(v):{v}case .err(_):{return .err(errors::absent(4,0));}
    };
    let modules::Index index=switch(modules::build_metered(snapshot,false,1024,32,budget::unlimited(),deadline)){
        case .ok(v):{v}case .err(e):{return .err(diagnostics::binding(e));}
    };
    let entries::InputEntry entry=switch(entries::select_i32_input(index,b"main",b"evaluate")){
        case .ok(v):{v}case .err(e):{return .err(diagnostics::binding(e));}
    };
    var retention::Plan plan=retention::unlimited();
    let programs::Program retained=switch(programs::compile_with_retention_until(entry,
        images::metadata_charge()+images::byte_limit(),ref mut plan,deadline)){
        case .ok(v):{v}case .err(e):{return .err(e.code);}
    };
    let u8[64] digest=contract::identity(identity(framed)?)?;
    let Prepared ready=prepare(ref retained,deadline)?;
    var vec::Vec<Prepared> plans=vec::empty<Prepared>();
    if(!vec::push<Prepared>(ref mut plans,ready).is_ok){return .err(errors::absent(15,0));}
    var vec::Vec<programs::Program> items=vec::empty<programs::Program>();
    if(!vec::push<programs::Program>(ref mut items,retained).is_ok){return .err(errors::absent(15,0));};
    return .ok(Store{.digest=Digest{.hex=digest},.plans=plans,.programs=items});
}

// These borrows are valid only while the registry pins the Store.
pub fn ref Prepared prepared(ref Store store){return vec::at<Prepared>(ref store.plans,0);}
pub fn ref ir::Program body(ref Store store){
    return ref programs::code(vec::at<programs::Program>(ref store.programs,0)).body;
}

pub fn Result<i64,errors::Error> compact_row(ref Prepared plan,ref ir::Program code,
    ref mut i64[] registers,ref u8[] input,ref mut usize remaining,usize poll_token){
    let usize admission=contract::input_cost(input.len);
    if(*remaining<admission){return .err(errors::absent(8,0));};
    *remaining-=admission;
    if(*remaining<plan.minimum){return .err(errors::absent(8,0));};
    *remaining-=plan.entry_cost;
    return fast::run(ref plan.compact,code,registers,input,remaining,poll_token);
}

// Reuse the verified input dialect and saved VM. Input remains borrowed only
// during this synchronous call. No output transaction or host grant is opened.
pub fn Result<i64,errors::Error> evaluate(ref Store store,ref mut i64[] registers,ref u8[] input,ref mut usize remaining,usize poll_token,u32 reference){
    let ref Prepared plan=prepared(store);
    if(reference==0 && plan.compact.ready){
        return compact_row(plan,body(store),registers,input,remaining,poll_token);
    }
    let usize admission=contract::input_cost(input.len);
    if(*remaining<admission){return .err(errors::absent(8,0));};
    *remaining-=admission;
    if(*remaining<plan.minimum){return .err(errors::absent(8,0));}
    let ref programs::Program program=vec::at<programs::Program>(ref store.programs,0);
    let usize preparation=if(plan.capacity==0){0}else{1+plan.capacity};
    return evaluate_general(program,plan,registers,input,remaining,poll_token,preparation);
}

// Keep the saved VM's large frame and cleanup scope off the compact path.
// Reference execution also enters here, even for compact-capable plans.
fn Result<i64,errors::Error> evaluate_general(ref programs::Program program,ref Prepared plan,
    ref mut i64[] registers,ref u8[] input,ref mut usize remaining,usize poll_token,usize preparation){
    let ref images::Image image=programs::literals(program);
    let ref verifier::ReferenceReturnProof proof=ref plan.proof;
    let ref ir::Program body=ref programs::code(program).body;
    let usize capacity=plan.capacity;
    let lists::Requirement list=plan.list;
    let places::Requirement place=plan.place;
    let usize work=plan.work;
    var bytes::Buffer payload=if(capacity==0){bytes::empty()}else{backing::prepare(capacity)?};
    *remaining-=preparation;
    var views::State windows=views::open(input.len)?;
    *remaining-=contract::entry()+meter::input_prepare();
    var vec::Vec<i64> cells=lists::prepare_values(ref list)?;
    var bytes::Buffer scratch=lists::prepare_encoded(ref list)?;
    *remaining-=list.cost;
    var vec::Vec<usize> places_state=places::prepare_metered(ref place,*remaining)?;
    *remaining-=place.cost;
    var runtime::State state=runtime::empty(capacity);
    var frames::Frames bindings=frames::empty(ref state);
    var output::Transaction disabled=output::disabled();
    var cursors::Cursor cursor=cursors::empty();
    var cursors::Stats stats=cursors::stats();
    var usize[32] live=[0;32];
    var u32[512] words=[0;512];
    // Preserve the saved input dialect's zero selected origins. Only the
    // immutable call recipes and entry cost are shared between invocations.
    let u8[16] parameters=[0;16];
    discard execution::start_output_prepared(body,ref proof.statics,true,input.len,ref mut state,
        bytes::view_mut(ref mut payload),ref mut bindings,ref mut windows,remaining,
        ref mut cursor,ref mut live,ref mut words,registers,work)?;
    while(cursor.active){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            execution::abort_saved(ref mut state,capacity,ref mut places_state);
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        let next=switch(execution::step_output_cached(body,ref parameters,ref mut bindings,ref mut state,
            bytes::view_mut(ref mut payload),ref proof.statics,images::payload(image),
            ref mut cells,ref mut scratch,ref mut places_state,ref mut windows,input,
            ref proof.recipes.site_origins,remaining,ref mut disabled,ref mut cursor,
            ref mut live,ref mut words,registers,16,ref mut stats,ref plan.recipes)){
            case .ok(v):{v}
            case .err(e):{
                execution::abort_saved(ref mut state,capacity,ref mut places_state);
                return .err(e);
            }
        };
        switch(next){case .some(done):{return .ok(done.value);}case .none:{}};
    }
    return .err(errors::absent(5,0));
}
