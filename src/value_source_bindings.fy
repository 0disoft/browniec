module value_source_bindings;
import value_ir as values;
import value_properties as properties;
import value_source_properties as source_properties;
import locals as locals;
import argument_name_work as names;
import lexer as lexer;
import errors as errors;
import metadata_budget as budget;
import value_view_bindings as views;
import ir as ir;

// Compiler metadata only; no executable authority or complete source integration.
// Keep one State with one Program for the entire lowering operation. Never reset
// its allocation cursor; use begin_alternative/select_path for separate CFG paths.
// Names refer to the caller's immutable source snapshot. Existing locals::find
// forbids ALL active shadowing.
// Static IDs are globally monotonic, including across scopes/functions/branches.
// Recursive activations still require the existing value-frame runtime; a static
// ID is not storage and must never alias another independent lexical value.
pub struct State {
    locals::Table names;
    u8[64] bindings; // 0 ordinary local, otherwise typed slot + 1
    views::State views; // Separate per-activation view IDs; shared lexical names.
    usize next; usize live; usize maybe; // Possible-only anonymous Buffers, disjoint from live.
    usize loop_roots; // Pre-existing anonymous header seeds protected on repeating edges.
    usize reads; usize writes; // Ephemeral Buffer argument loans, never guest handles.
    bool enforce_results; usize pending; // Direct Result obligations, independent of COPY ownership.
    // Compiler-only loop summary: F(p) = generated | (p & ~kills).
    // required records incoming obligations rejected by implicit cleanup.
    bool tracking; usize kills; usize generated; usize required;
}
// Checkpoints describe compile-time CFG entries/exits, never native owners.
// begin_alternative/select_path select separately reached blocks. merge compares
// exits and never restores saved liveness/cursors on a continuing path.
pub struct Snapshot { State state; }
pub fn State empty(){return State{.names=locals::empty(),.bindings=[0;64],.views=views::empty(),.next=0,.live=0,.maybe=0,.loop_roots=0,.reads=0,.writes=0,
    .enforce_results=false,.pending=0,.tracking=false,.kills=0,.generated=0,.required=0};}
pub fn Snapshot snapshot(ref State state){return Snapshot{.state=State{
    .names=locals::snapshot(ref state.names),.bindings=state.bindings,.views=state.views,.next=state.next,.live=state.live,.maybe=state.maybe,.loop_roots=state.loop_roots,.reads=state.reads,.writes=state.writes,
    .enforce_results=state.enforce_results,.pending=state.pending,.tracking=state.tracking,
    .kills=state.kills,.generated=state.generated,.required=state.required}};}
// Reserve one fixed copy of 64 lexical rows, 16 view rows and the header.
pub fn Result<usize,errors::Error> admit_snapshot_copy(usize at,usize deadline,ref mut usize fuel){
    discard budget::visit(fuel,deadline,at)?;
    return budget::charge(fuel,80,at);
}
fn usize bit(usize id){let usize one=1;return one<<id;}
// Callers admit <=64; the pinned language has no unchecked narrowing cast.
fn u8 byte(usize value){var u8 result=0;var usize i=0;while(i<value){result+=1;i+=1;}return result;}
fn errors::Error invalid(usize at){return errors::make(3,at);}
pub fn Result<usize,errors::Error> header_raw(ref values::Program unit,ref State state,usize at){
    let usize view_count=views::validate_raw(ref state.views,at)?;
    if(state.next>16 || state.names.count>64 || state.names.function>=16 ||
        state.names.function>=unit.body.function_count || unit.body.function_count>16 || state.views.function!=state.names.function ||
        unit.catalog.count>64 || state.live>=65536 || state.maybe>=65536 ||
        (state.live&state.maybe)!=0 || state.loop_roots>=65536 ||
        (state.loop_roots&(state.live|state.maybe))!=state.loop_roots || state.pending>=65536 ||
        state.reads>=65536 || state.writes>=65536 || (state.reads&state.writes)!=0 ||
        ((state.reads|state.writes)&state.live)!=(state.reads|state.writes) ||
        state.kills>=65536 || state.generated>=65536 || state.required>=65536 ||
        (!state.tracking && (state.kills!=0 || state.generated!=0 || state.required!=0)) ||
        (state.pending&state.live)!=state.pending || (!state.enforce_results && state.pending!=0)){
        return .err(invalid(at));}
    var usize i=0;while(i<16){
        if(i<state.next){if(unit.types[i]==0 || unit.types[i] as usize>unit.catalog.count ||
            unit.functions[i] as usize>=unit.body.function_count){return .err(invalid(at));}}
        else if(unit.types[i]!=0 || unit.functions[i]!=0 || ((state.live|state.maybe)&bit(i))!=0){return .err(invalid(at));}
        if(((state.live|state.maybe)&bit(i))!=0 && unit.functions[i] as usize!=state.names.function){return .err(invalid(at));}
        if((state.maybe&bit(i))!=0 && (unit.catalog.nodes[values::type_id(unit,i)].kind!=4 ||
            named_owner(state,i))){return .err(invalid(at));}
        if((state.loop_roots&bit(i))!=0 && (named_owner(state,i) ||
            unit.catalog.nodes[values::type_id(unit,i)].kind!=4)){return .err(invalid(at));}
        if((state.pending&bit(i))!=0 && unit.catalog.nodes[values::type_id(unit,i)].kind!=6){return .err(invalid(at));}
        if(((state.reads|state.writes)&bit(i))!=0 && unit.catalog.nodes[values::type_id(unit,i)].kind!=4){return .err(invalid(at));}
        i+=1;
    }
    let usize view_function=views::authenticate_raw(unit,ref state.views,at)?;
    i=0;while(i<16){let usize roots=views::local_roots(ref state.views,i);var usize owner=0;
        while(owner<16){if((roots&bit(owner))!=0 && (owner>=state.next || ((state.live|state.maybe)&bit(owner))==0 ||
            unit.catalog.nodes[values::type_id(unit,owner)].kind!=4)){return .err(invalid(at));}owner+=1;}
        i+=1;}
    i=0;while(i<64){if(state.views.names[i]!=0){let usize id=(state.views.names[i] as usize)-1;
        if(i>=state.names.count || state.bindings[i]!=0 || state.names.registers[i]!=224+id){return .err(invalid(at));}
    }i+=1;}return .ok(state.next);
}
// Shared full-state authentication for operation helpers, with no emission.
pub fn Result<usize,errors::Error> authenticate(ref values::Program unit,ref State state,usize at){
    return header(unit,state,at);
}
pub fn Result<usize,errors::Error> authenticate_with_budget(ref values::Program unit,ref State state,
    usize at,usize deadline,ref mut usize fuel){
    return header_with_budget(unit,state,at,deadline!=0 || *fuel!=budget::unlimited(),deadline,fuel);
}
fn Result<usize,errors::Error> slot(ref values::Program unit,ref State state,usize id,usize at){
    let usize checked=header(unit,state,at)?;
    if(id>=state.next || !values::slot(unit,id,state.names.function)){return .err(invalid(at));}
    return .ok(id);
}
// Opt-in belongs to the private source compiler; explicit IR helpers keep their
// original cleanup behavior. Enabling cannot retroactively exempt live values.
pub fn Result<usize,errors::Error> enable_results(ref values::Program unit,ref mut State state,usize at){
    var usize fuel=budget::unlimited();
    return enable_results_with_budget(unit,state,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> enable_results_with_budget(ref values::Program unit,ref mut State state,
    usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(state.next!=0 || (state.live|state.maybe)!=0 || state.reads!=0 || state.writes!=0 || state.names.count!=0 || state.names.pending_places!=0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    state.enforce_results=true;return .ok(0);
}
fn void result_pending(ref values::Program unit,ref mut State state,usize id){
    if(unit.catalog.nodes[values::type_id(unit,id)].kind==6){
        if(state.enforce_results){state.pending|=bit(id);}
        if(state.tracking){state.kills|=bit(id);state.generated|=bit(id);}
    }
}
fn void result_handled(ref values::Program unit,ref mut State state,usize id){
    state.pending^=state.pending&bit(id);
    if(state.tracking && unit.catalog.nodes[values::type_id(unit,id)].kind==6){
        state.generated^=state.generated&bit(id);state.kills|=bit(id);
    }
}
// Call only after the entire operation's preflight, before killing this value.
fn void result_required(ref values::Program unit,ref mut State state,usize id){
    if(state.tracking && unit.catalog.nodes[values::type_id(unit,id)].kind==6){
        state.required|=bit(id)^(bit(id)&state.kills);
    }
}
// Handling is compile-time only, including explicit discard and non-consuming
// predicates. Non-Result values have no obligation; their ownership is untouched.
pub fn Result<usize,errors::Error> handle(ref values::Program unit,ref mut State state,usize id,usize at){
    var usize fuel=budget::unlimited();
    return handle_with_budget(unit,state,id,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> handle_with_budget(ref values::Program unit,ref mut State state,
    usize id,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        ((state.reads|state.writes)&bit(id))!=0 || (state.live&bit(id))==0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    handle_admitted(unit,state,id,false);
    return .ok(id);
}
// Caller admits the live slot, loans and any move pin checks before mutation.
pub fn void handle_admitted(ref values::Program unit,ref mut State state,usize id,bool moved){
    if(moved){state.live^=bit(id);}
    result_handled(unit,state,id);
}
// keep16 denotes an ordinary return; otherwise exempt only the retained typed
// return slot. Preflight precedes all function cleanup and emits no instructions.
pub fn Result<usize,errors::Error> require_handled(ref values::Program unit,ref State state,usize keep,usize at){
    let usize checked=header(unit,state,at)?;
    if(keep>16){return .err(invalid(at));}
    var usize allowed=0;
    if(keep!=16){let usize valid=slot(unit,state,keep,at)?;
        if((state.live&bit(keep))==0){return .err(invalid(at));}allowed=state.pending&bit(keep);}
    if(state.pending!=allowed){return .err(errors::make(18,at));}return .ok(keep);
}
// Mutable exit preflight adds requirements even for currently handled Results.
// Returning keep transfers its obligation and is never implicit cleanup.
pub fn Result<usize,errors::Error> check_exit(ref values::Program unit,ref mut State state,usize keep,usize at){
    let usize checked=require_handled(unit,state,keep,at)?;
    var usize id=0;while(id<state.next){
        if(id!=keep && (state.live&bit(id))!=0){result_required(unit,state,id);}id+=1;
    }return .ok(checked);
}
// All operands and instruction capacity are admitted before this infallible
// append. ir::raw itself writes op before fallible operand conversions.
fn void append(ref mut values::Program unit,u8 op,usize dst,usize source,usize at){
    let usize pc=unit.body.count;let usize start=pc*8;
    unit.body.code[start]=op;unit.body.code[start+1]=byte(dst);
    unit.body.code[start+2]=byte(source);unit.body.code[start+3]=0;
    unit.body.code[start+4]=0;unit.body.code[start+5]=0;
    unit.body.code[start+6]=0;unit.body.code[start+7]=0;
    unit.body.offsets[pc]=at;unit.body.count=pc+1;
}
// type is a ZERO-BASED exact catalog node, not an active payload or shape class.
// Allocation yields Dead. No slot is reclaimed, even after function completion.
pub fn Result<usize,errors::Error> allocate(ref mut values::Program unit,ref mut State state,usize exact_type,usize at){
    var usize fuel=budget::unlimited();
    return allocate_with_budget(unit,state,exact_type,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> allocate_with_budget(ref mut values::Program unit,ref mut State state,
    usize exact_type,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    if(state.next==16){return .err(errors::make(4,at));}
    let properties::Plan plan=source_properties::inspect_with_budget(ref unit.catalog,at,deadline,fuel)?;
    if(exact_type>=plan.count){return .err(invalid(at));}
    return .ok(allocate_admitted(unit,state,exact_type));
}
fn usize allocate_admitted(ref mut values::Program unit,ref mut State state,usize exact_type){
    let usize id=state.next;
    unit.types[id]=byte(exact_type+1);unit.functions[id]=byte(state.names.function);
    state.next=id+1;return id;
}
// Trusted lowering hook for an already admitted initializer/formal. It emits no
// instruction. The parent must preflight its own operation before publishing it.
pub fn Result<usize,errors::Error> initialize(ref values::Program unit,ref mut State state,usize id,usize at){
    var usize fuel=budget::unlimited();
    return initialize_with_budget(unit,state,id,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> initialize_with_budget(ref values::Program unit,ref mut State state,
    usize id,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        ((state.live|state.maybe)&bit(id))!=0){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    initialize_admitted(unit,state,id);
    return .ok(id);
}
pub fn void initialize_admitted(ref values::Program unit,ref mut State state,usize id){
    state.live|=bit(id);result_pending(unit,state,id);
}
// The caller proves the type, open owner slot, and its defining instruction.
pub fn usize define_admitted(ref mut values::Program unit,ref mut State state,usize exact_type){
    let usize id=allocate_admitted(unit,state,exact_type);
    initialize_admitted(unit,state,id);
    return id;
}
pub fn Result<usize,errors::Error> enter_function(ref values::Program unit,ref mut State state,usize function,usize at){
    var usize fuel=budget::unlimited();
    return enter_function_with_budget(unit,state,function,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> enter_function_with_budget(ref values::Program unit,ref mut State state,
    usize function,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,16,at)?;
    if(function>=unit.body.function_count || state.names.count!=0 || (state.live|state.maybe)!=0 || views::count(ref state.views)!=0){return .err(invalid(at));}
    // Reserve the view-table reset before publishing the new function.
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    state.views=views::empty();state.views.function=function;
    state.names.function=function;return .ok(function);
}
// Bind an already initialized exact-type slot. Staging just the small names
// header ensures even locals::declare failure cannot expose a partial binding.
pub fn Result<usize,errors::Error> declare(ref values::Program unit,ref mut State state,
    ref u8[] source,usize begin,usize end,usize id,usize exact_type){
    var usize fuel=budget::unlimited();
    return declare_with_budget(unit,state,source,begin,end,id,exact_type,false,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> declare_with_budget(ref values::Program unit,ref mut State state,
    ref u8[] source,usize begin,usize end,usize id,usize exact_type,bool mutable,usize deadline,ref mut usize fuel){
    let usize checked=slot(unit,state,id,begin)?;
    if(!lexer::simple_with_budget(source,begin,end,deadline,fuel)? || locals::reserved(source[begin..end])){return .err(errors::make(2,begin));}
    if((state.loop_roots&bit(id))!=0 || exact_type>=unit.catalog.count || values::type_id(unit,id)!=exact_type || (state.live&bit(id))==0){return .err(invalid(begin));}
    discard unique_name(source,state,begin,end,deadline,fuel)?;
    var usize i=0;while(i<state.names.count){if(state.bindings[i] as usize==id+1){return .err(invalid(begin));}i+=1;}
    var locals::Table staged=locals::snapshot(ref state.names);
    let usize index=locals::declare(ref mut staged,begin,end,208+id,mutable)?;
    state.names=staged;state.bindings[index]=byte(id+1);return .ok(index);
}
// Same atomic declaration/uniqueness rules; mutability changes only after success.
pub fn Result<usize,errors::Error> declare_mut(ref values::Program unit,ref mut State state,
    ref u8[] source,usize begin,usize end,usize id,usize exact_type){
    var usize fuel=budget::unlimited();
    return declare_with_budget(unit,state,source,begin,end,id,exact_type,true,0,ref mut fuel);
}
// Views share the ordinary/owned name namespace, but never own a value slot.
pub fn Result<usize,errors::Error> declare_view(ref values::Program unit,ref mut State state,
    ref u8[] source,usize begin,usize end,usize id,bool mutable){
    var usize fuel=budget::unlimited();
    return declare_view_with_budget(unit,state,source,begin,end,id,mutable,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> declare_view_with_budget(ref values::Program unit,ref mut State state,
    ref u8[] source,usize begin,usize end,usize id,bool mutable,usize deadline,ref mut usize fuel){
    let usize checked=header(unit,state,begin)?;let usize roots=views::roots(ref state.views,id,begin)?;
    if(!lexer::simple_with_budget(source,begin,end,deadline,fuel)? || locals::reserved(source[begin..end])){return .err(errors::make(2,begin));}
    discard unique_name(source,state,begin,end,deadline,fuel)?;
    var usize i=0;while(i<state.names.count){if(state.views.names[i] as usize==id+1){return .err(invalid(begin));}i+=1;}
    var locals::Table staged=locals::snapshot(ref state.names);
    let usize index=locals::declare(ref mut staged,begin,end,224+id,mutable)?;
    state.names=staged;state.bindings[index]=0;state.views.names[index]=byte(id+1);return .ok(index);
}
// Ordinary, owned and view names share the same active namespace.
fn Result<usize,errors::Error> unique_name(ref u8[] source,ref State state,usize begin,usize end,
    usize deadline,ref mut usize fuel){
    discard spans(source,state,begin)?;
    let usize prior=if(deadline==0 && *fuel==budget::unlimited()){locals::find(source,ref state.names,begin,end)}
        else{names::local_metered(source,ref state.names,begin,end,deadline,fuel)?};
    if(prior!=64){return .err(invalid(begin));}
    return .ok(0);
}
pub fn Result<usize,errors::Error> lookup_view(ref u8[] source,ref State state,usize begin,usize end){
    if(state.names.count>64 || !lexer::simple(source,begin,end)){return .err(errors::make(2,begin));}
    let usize checked=spans(source,state,begin)?;let usize valid=views::validate(ref state.views,begin)?;
    let usize index=locals::find(source,ref state.names,begin,end);
    if(index==64 || state.views.names[index]==0 || state.bindings[index]!=0 ||
        state.names.registers[index]!=223+state.views.names[index] as usize){return .err(invalid(begin));}
    return .ok(index);
}
fn Result<usize,errors::Error> spans(ref u8[] source,ref State state,usize at){
    var usize i=0;while(i<state.names.count){
        if(state.names.begins[i]>state.names.ends[i] || state.names.ends[i]>source.len){return .err(invalid(at));}i+=1;
    }return .ok(state.names.count);
}
// Returns the lexical index (not slot). Missing/ordinary names are type errors;
// a moved binding remains discoverable and subsequent use rejects as Dead.
pub fn Result<usize,errors::Error> lookup(ref u8[] source,ref State state,usize begin,usize end){
    if(state.names.count>64 || !lexer::simple(source,begin,end)){return .err(errors::make(2,begin));}
    let usize checked=spans(source,state,begin)?;
    let usize index=locals::find(source,ref state.names,begin,end);
    if(index==64 || state.bindings[index]==0){return .err(invalid(begin));}return .ok(index);
}
fn Result<usize,errors::Error> binding(ref values::Program unit,ref State state,usize index,usize at){
    discard header(unit,state,at)?;
    return checked_binding(unit,state,index,at);
}
pub fn bool storage_name(usize encoded,usize index,usize slot){
    return encoded==208+slot || (encoded>=256 && encoded<320 && encoded-256<index);
}
fn Result<usize,errors::Error> checked_binding(ref values::Program unit,ref State state,usize index,usize at){
    if(index>=state.names.count || state.bindings[index]==0){return .err(invalid(at));}
    let usize id=(state.bindings[index] as usize)-1;
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        !storage_name(state.names.registers[index],index,id)){return .err(invalid(at));}
    return .ok(id);
}
enum TransferMode { Binding; Move; Capture; Discard; }
// Emits COPY89 for whole-copyable types, otherwise MOVE88, into an exact-type
// supplied Dead destination. Every rejection leaves code/count/offsets/state intact.
pub fn Result<usize,errors::Error> use_binding(ref mut values::Program unit,ref mut State state,
    usize index,usize destination,usize at){
    var usize fuel=budget::unlimited();
    return use_binding_with_budget(unit,state,index,destination,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> use_binding_with_budget(ref mut values::Program unit,ref mut State state,
    usize index,usize destination,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    let usize source=checked_binding(unit,state,index,at)?;
    if(destination>=state.next || !values::slot(unit,destination,state.names.function)){return .err(invalid(at));}
    return transfer(unit,state,destination,source,.Binding,at,limited,deadline,fuel);
}
// Capture a lexical owner into a fresh slot. The authenticated next slot
// stays Dead and unallocated until both the catalog and transfer are admitted.
pub fn Result<usize,errors::Error> capture_binding_with_budget(ref mut values::Program unit,ref mut State state,
    usize index,usize exact,usize at,usize deadline,ref mut usize fuel){
    return capture_binding(unit,state,index,exact,.Capture,at,deadline,fuel);
}
pub fn Result<usize,errors::Error> discard_binding_with_budget(ref mut values::Program unit,ref mut State state,
    usize index,usize exact,usize at,usize deadline,ref mut usize fuel){
    return capture_binding(unit,state,index,exact,.Discard,at,deadline,fuel);
}
fn Result<usize,errors::Error> capture_binding(ref mut values::Program unit,ref mut State state,
    usize index,usize exact,TransferMode mode,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    if(state.next==16){return .err(errors::make(4,at));}
    let usize source=checked_binding(unit,state,index,at)?;
    if(values::type_id(unit,source)!=exact){return .err(invalid(at));}
    let usize destination=state.next;
    return transfer(unit,state,destination,source,mode,at,limited,deadline,fuel);
}
// Preserve a copyable projected argument across the call that returns its loan.
pub fn Result<usize,errors::Error> snapshot_projected(ref mut values::Program unit,ref mut State state,
    usize source,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    if(source>=state.next || state.next>=16){return .err(errors::make(4,at));}
    let usize dst=state.next;return transfer(unit,state,dst,source,.Capture,at,limited,deadline,fuel);
}
// An anonymous branch result always moves, including a whole-copyable value.
pub fn Result<usize,errors::Error> move_value(ref mut values::Program unit,ref mut State state,
    usize destination,usize source,usize at){
    var usize fuel=budget::unlimited();
    return move_value_with_budget(unit,state,destination,source,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> move_value_with_budget(ref mut values::Program unit,ref mut State state,
    usize destination,usize source,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    if(source>=state.next || destination>=state.next || !values::slot(unit,source,state.names.function) ||
        !values::slot(unit,destination,state.names.function)){return .err(invalid(at));}
    return transfer(unit,state,destination,source,.Move,at,limited,deadline,fuel);
}
fn Result<usize,errors::Error> transfer(ref mut values::Program unit,ref mut State state,
    usize destination,usize source,TransferMode mode,usize at,bool limited,usize deadline,ref mut usize fuel){
    let bool discard_value=switch(mode){case .Discard:{true}case .Binding:{false}case .Move:{false}case .Capture:{false}};
    let bool fresh=switch(mode){case .Capture:{true}case .Discard:{true}case .Binding:{false}case .Move:{false}};
    let usize operands=bit(source)|bit(destination);
    if((state.loop_roots&operands)!=0 || views::pinned(ref state.views,source) || views::pinned(ref state.views,destination)){return .err(invalid(at));}
    if(((state.reads|state.writes)&operands)!=0 ||
        (state.live&bit(source))==0 || ((state.live|state.maybe)&bit(destination))!=0 ||
        (!fresh && unit.types[source]!=unit.types[destination])){return .err(invalid(at));}
    let properties::Plan plan=source_properties::inspect_with_budget(ref unit.catalog,at,deadline,fuel)?;
    let bool moves=switch(mode){case .Move:{true}case .Binding:{false}case .Capture:{false}case .Discard:{false}};
    let bool copied=!moves && plan.properties[values::type_id(unit,source)].copyable;
    let usize needed=if(discard_value){2}else{1};
    if(unit.body.count>256 || needed>256-unit.body.count){return .err(errors::make(4,at));}
    if(limited){discard budget::visit(fuel,deadline,at)?;}
    if(discard_value){discard budget::charge(fuel,1,at)?;}
    if(fresh){
        let u8 exact=unit.types[source];let u8 function=unit.functions[source];
        unit.types[destination]=exact;unit.functions[destination]=function;
        state.next=destination+1;
    }
    append(unit,if(copied){89}else{88},destination,source,at);
    if(!copied){state.live^=bit(source);}state.live|=bit(destination);
    result_handled(unit,state,source);result_pending(unit,state,destination);
    if(discard_value){emit_drop(unit,state,destination,true,at);}
    return .ok(destination);
}
// Replace the fixed lexical slot, or reinitialize it after a move. The RHS is
// an already captured value: MOVE consumes it even when its type is copyable.
// Admit every binding, the catalog and the ENTIRE DROP+MOVE before any write.
pub fn Result<usize,errors::Error> assign(ref mut values::Program unit,ref mut State state,
    usize index,usize source,usize at){
    var usize fuel=budget::unlimited();
    return assign_with_budget(unit,state,index,source,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> assign_with_budget(ref mut values::Program unit,ref mut State state,
    usize index,usize source,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    let usize destination=checked_binding(unit,state,index,at)?;
    if(source>=state.next || !values::slot(unit,source,state.names.function)){return .err(invalid(at));}
    if(((state.loop_roots)&(bit(source)|bit(destination)))!=0 || views::pinned(ref state.views,source) || views::pinned(ref state.views,destination)){return .err(invalid(at));}
    if(((state.reads|state.writes)&(bit(source)|bit(destination)))!=0 ||
        !state.names.mutable[index] || (state.live&bit(source))==0 || (state.maybe&bit(destination))!=0 ||
        unit.types[source]!=unit.types[destination]){return .err(invalid(at));}
    discard source_properties::inspect_with_budget(ref unit.catalog,at,deadline,fuel)?;
    var usize seen=0;var usize i=0;while(i<state.names.count){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        if(state.names.begins[i]>state.names.ends[i]){return .err(invalid(at));}
        if(state.bindings[i]!=0){let usize id=checked_binding(unit,state,i,at)?;
            if((seen&bit(id))!=0){return .err(invalid(at));}seen|=bit(id);}
        i+=1;
    }
    var usize needed=0;
    if(source!=destination && (state.pending&bit(destination))!=0){return .err(errors::make(18,at));}
    if(source!=destination){needed=1;if((state.live&bit(destination))!=0){needed+=1;}}
    if(unit.body.count>256 || needed>256-unit.body.count){return .err(errors::make(4,at));}
    if(limited){discard budget::visit(fuel,deadline,at)?;}
    if(source==destination){return .ok(destination);}
    if((state.live&bit(destination))!=0){
        result_required(unit,state,destination);result_handled(unit,state,destination);
        append(unit,90,destination,0,at);
    }
    append(unit,88,destination,source,at);
    state.live^=bit(source);state.live|=bit(destination);
    result_handled(unit,state,source);result_pending(unit,state,destination);return .ok(destination);
}
// Trusted return/call handoff hook, after ALL surrounding admission succeeds.
// For CALL copyable actuals the caller leaves them live instead of calling this.
// RETURN consumes even copyable sources. No instruction is emitted here.
pub fn Result<usize,errors::Error> consume(ref values::Program unit,ref mut State state,usize id,usize at){
    let usize checked=slot(unit,state,id,at)?;
    if((state.loop_roots&bit(id))!=0 || views::pinned(ref state.views,id)){return .err(invalid(at));}
    if(((state.reads|state.writes)&bit(id))!=0 || (state.live&bit(id))==0){return .err(invalid(at));}
    state.live^=bit(id);result_handled(unit,state,id);return .ok(id);
}
// After CALL, settle a capture's handling obligation together with its
// ownership transfer or the DROP of the caller's copy.
pub fn Result<usize,errors::Error> settle_call_capture(ref mut values::Program unit,ref mut State state,
    usize id,ref properties::Plan proof,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(id>=state.next || !values::slot(unit,id,state.names.function) ||
        (state.live&bit(id))==0 || ((state.loop_roots|state.reads|state.writes)&bit(id))!=0){
        return .err(invalid(at));
    }
    let usize exact=values::type_id(unit,id);
    if(exact>=proof.count){return .err(invalid(at));}
    let bool copyable=proof.properties[exact].copyable;
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,15,at)?;
    if(views::pinned(ref state.views,id)){return .err(invalid(at));}
    if(copyable && unit.body.count>=256){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    if(copyable){emit_drop(unit,state,id,true,at);}
    else{state.live^=bit(id);result_handled(unit,state,id);}
    return .ok(id);
}
// Idempotent cleanup. Possible-only anonymous Buffers use DROP_IF_LIVE115;
// definite values retain DROP90. Neither path changes operation prices.
pub fn Result<usize,errors::Error> drop(ref mut values::Program unit,ref mut State state,usize id,usize at){
    var usize fuel=budget::unlimited();
    return drop_with_budget(unit,state,id,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> drop_with_budget(ref mut values::Program unit,ref mut State state,
    usize id,usize at,usize deadline,ref mut usize fuel){
    return drop_value(unit,state,id,false,at,deadline,fuel);
}
pub fn Result<usize,errors::Error> discard_with_budget(ref mut values::Program unit,ref mut State state,
    usize id,usize at,usize deadline,ref mut usize fuel){
    return drop_value(unit,state,id,true,at,deadline,fuel);
}
fn Result<usize,errors::Error> drop_value(ref mut values::Program unit,ref mut State state,
    usize id,bool explicit,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(id>=state.next || !values::slot(unit,id,state.names.function)){return .err(invalid(at));}
    if(explicit && (state.live&bit(id))==0){return .err(invalid(at));}
    if((state.loop_roots&bit(id))!=0){return .err(invalid(at));}
    if(views::pinned(ref state.views,id)){return .err(invalid(at));}
    if(((state.reads|state.writes)&bit(id))!=0){return .err(invalid(at));}
    if(((state.live|state.maybe)&bit(id))==0){return .ok(id);}
    if(!explicit && (state.pending&bit(id))!=0){return .err(errors::make(18,at));}
    if(unit.body.count>=256){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    emit_drop(unit,state,id,explicit,at);
    return .ok(id);
}
fn void emit_drop(ref mut values::Program unit,ref mut State state,usize id,bool explicit,usize at){
    // Explicit discard settles the Result before implicit-drop tracking runs.
    if(explicit){result_handled(unit,state,id);}
    result_required(unit,state,id);result_handled(unit,state,id);
    append(unit,if((state.maybe&bit(id))!=0){115}else{90},id,0,at);
    state.live^=state.live&bit(id);state.maybe^=state.maybe&bit(id);
}
fn bool named_owner(ref State state,usize owner){var usize i=0;
    while(i<state.names.count){if(state.bindings[i] as usize==owner+1){return true;}i+=1;}return false;}
fn Result<usize,errors::Error> anonymous_drop(ref State state,usize owner,usize at){
    if(owner>=16){return .ok(0);}
    if((state.loop_roots&bit(owner))!=0 || named_owner(state,owner) || ((state.live|state.maybe)&bit(owner))==0){return .ok(0);}
    if(((state.reads|state.writes)&bit(owner))!=0){return .err(invalid(at));}
    if((state.pending&bit(owner))!=0){return .err(errors::make(18,at));}return .ok(1);
}
fn Result<usize,errors::Error> anonymous_drops(ref State state,usize roots,usize at){
    var usize drops=0;var usize i=0;while(i<16){
        if((roots&bit(i))!=0){drops+=anonymous_drop(state,i,at)?;}i+=1;
    }return .ok(drops);
}
fn Result<usize,errors::Error> drop_anonymous_until(ref mut values::Program unit,ref mut State state,
    usize roots,usize at,usize deadline,ref mut usize fuel){
    var usize i=16;while(i>0){i-=1;if((roots&bit(i))!=0 && (state.loop_roots&bit(i))==0 && !named_owner(state,i)){
        discard budget::prepay_until(fuel,deadline,at)?;
        let usize dropped=drop(unit,state,i,at)?;
    }}return .ok(roots);
}
// A temporary descriptor already belongs to the caller. A lexical view
// needs a separate descriptor so later rebinding cannot change its lease.
pub fn Result<usize,errors::Error> capture_view_with_budget(ref mut values::Program unit,ref mut State state,
    usize id,usize binding,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(!views::live(ref state.views,id)){return .err(invalid(at));}
    if(binding==64){return .ok(id);}
    if(binding>=state.names.count || state.views.names[binding] as usize!=id+1){return .err(invalid(at));}
    return views::alias_authenticated(unit,ref mut state.views,id,at,deadline,fuel);
}

// Close one descriptor and the anonymous owner only when its last lease ends.
// Admit the entire CLOSE+optional DROP before touching either state plane.
pub fn Result<usize,errors::Error> close_view(ref mut values::Program unit,ref mut State state,usize id,usize at){
    var usize fuel=budget::unlimited();
    return close_view_with_budget(unit,state,id,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> close_view_with_budget(ref mut values::Program unit,ref mut State state,
    usize id,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(!views::live(ref state.views,id)){return .err(invalid(at));}
    let usize owners=views::local_roots(ref state.views,id);
    var usize kept=0;var usize i=0;
    while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        if(i!=id){kept|=views::local_roots(ref state.views,i);}
        i+=1;
    }
    let usize departing=owners^(owners&kept);
    var usize dropping=0;var usize drops=0;i=0;
    while(i<16){
        if((departing&bit(i))!=0){
            discard budget::visit(fuel,deadline,at)?;
            discard budget::charge(fuel,state.names.count,at)?;
            if(anonymous_drop(state,i,at)?!=0){dropping|=bit(i);drops+=1;}
        }
        i+=1;
    }
    if(unit.body.count>256 || 1+drops>256-unit.body.count){return .err(errors::make(4,at));}
    discard budget::visit(fuel,deadline,at)?;
    // CLOSE scans all 64 view-name entries. Reserve it and every DROP together.
    discard budget::charge(fuel,65+drops,at)?;
    views::emit_close(unit,ref mut state.views,id,at);
    i=16;while(i>0){i-=1;if((dropping&bit(i))!=0){emit_drop(unit,state,i,false,at);}}
    return .ok(id);
}
// All descriptors close before any owner drops. Named owners stay for ordinary
// lexical cleanup; an immediate view over an anonymous Buffer owns its cleanup.
pub fn Result<usize,errors::Error> close_views(ref mut values::Program unit,ref mut State state,usize at){
    var usize fuel=budget::unlimited();
    return close_views_with_budget(unit,state,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> close_views_with_budget(ref mut values::Program unit,ref mut State state,
    usize at,usize deadline,ref mut usize fuel){
    discard budget::prepay_until(fuel,deadline,at)?;
    let usize checked=header(unit,state,at)?;var usize owners=0;var usize i=0;
    while(i<16){owners|=views::local_roots(ref state.views,i);i+=1;}
    let usize drops=anonymous_drops(state,owners,at)?;
    let usize closes=views::count(ref state.views);
    if(unit.body.count>256 || closes+drops>256-unit.body.count){return .err(errors::make(4,at));}
    let usize closed=views::close_all(unit,ref mut state.views,at)?;
    let usize dropped=drop_anonymous_until(unit,state,owners,at,deadline,fuel)?;
    return .ok(closed);
}
// Preserve baseline descriptors and close only newer anonymous temporaries.
// Dropping their last anonymous root is part of the same atomic admission.
pub fn Result<usize,errors::Error> close_views_since(ref mut values::Program unit,ref mut State state,
    ref views::State baseline,usize at){
    var usize fuel=budget::unlimited();
    return close_views_since_with_budget(unit,state,baseline,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> close_views_since_with_budget(ref mut values::Program unit,ref mut State state,
    ref views::State baseline,usize at,usize deadline,ref mut usize fuel){
    discard budget::prepay_until(fuel,deadline,at)?;
    let usize checked=header(unit,state,at)?;
    let usize closing=views::anonymous_since(ref state.views,baseline,at)?;
    var usize owners=0;var usize kept=0;var usize closes=0;var usize i=0;
    while(i<16){if(state.views.origins[i]!=0){let usize roots=views::local_roots(ref state.views,i);
        if((closing&bit(i))!=0){closes+=1;owners|=roots;}
        else{kept|=roots;}
    }i+=1;}
    owners^=owners&kept;let usize drops=anonymous_drops(state,owners,at)?;
    if(unit.body.count>256 || closes+drops>256-unit.body.count){return .err(errors::make(4,at));}
    let usize closed=views::close_since(unit,ref mut state.views,baseline,at)?;
    let usize dropped=drop_anonymous_until(unit,state,owners,at,deadline,fuel)?;
    return .ok(closed);
}
// RHS is an already captured anonymous view. Preserve the lexical destination
// ID/mutability while replacing its descriptor; payload remains read-only.
pub fn Result<usize,errors::Error> assign_view(ref mut values::Program unit,ref mut State state,
    usize index,usize source,usize at){
    var usize fuel=budget::unlimited();
    return assign_view_with_budget(unit,state,index,source,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> assign_view_with_budget(ref mut values::Program unit,ref mut State state,
    usize index,usize source,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    if(index>=state.names.count || state.views.names[index]==0 || !state.names.mutable[index]){return .err(invalid(at));}
    let usize destination=(state.views.names[index] as usize)-1;
    let usize new_roots=views::roots(ref state.views,source,at)?;
    var usize i=0;while(i<state.names.count){
        discard budget::visit(fuel,deadline,at)?;
        if(state.views.names[i] as usize==source+1){return .err(invalid(at));}i+=1;
    }
    let usize owners=views::local_roots(ref state.views,destination);
    var usize kept=0;i=0;while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        if(i!=destination){kept|=views::local_roots(ref state.views,i);}i+=1;
    }
    let usize departing=owners^(owners&kept);
    var usize dropping=0;var usize drops=0;i=0;
    while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        if((departing&bit(i))!=0){
            discard budget::charge(fuel,state.names.count,at)?;
            if(anonymous_drop(state,i,at)?!=0){dropping|=bit(i);drops+=1;}
        }i+=1;
    }
    // Fresh retained RHS roots in a loop get distinct cycling carriers.
    var usize fresh=0;var usize carriers=0;
    if(state.tracking){
        let usize candidates=new_roots&views::retained_roots(ref state.views,source)&
            (state.live|state.maybe)&(~state.loop_roots);
        var usize root=0;while(root<16){
            discard budget::visit(fuel,deadline,at)?;
            if((candidates&bit(root))!=0){
                discard budget::charge(fuel,state.names.count,at)?;
                if(!named_owner(state,root)){fresh|=bit(root);carriers+=1;}
            }
            root+=1;
        }
    }
    if(carriers>16-state.next || unit.body.count>256 || 2+drops+2*carriers>256-unit.body.count){
        return .err(errors::make(4,at));
    }
    if(carriers!=0){
        // Header authentication proved the roots' types are existing Buffer rows.
        discard source_properties::inspect_with_budget(ref unit.catalog,at,deadline,fuel)?;
    }
    discard budget::visit(fuel,deadline,at)?;
    // CLOSE and MOVE visit 64 names each. Each carrier writes one slot and two
    // instructions and redirects 16 descriptors. Both root loops are bounded.
    discard budget::charge(fuel,2*65+1+2*16+19*carriers+drops,at)?;
    views::emit_close(unit,ref mut state.views,destination,at);
    var usize root=0;while(root<16){
        if((fresh&bit(root))!=0){
            let bool definite=(state.live&bit(root))!=0;
            let usize exact=values::type_id(unit,root);
            let usize carrier=allocate_admitted(unit,state,exact);
            append(unit,115,carrier,0,at);
            append(unit,if(definite){88}else{129},carrier,root,at);
            views::relocate_admitted(ref mut state.views,root,carrier);
            if(definite){state.live^=bit(root)|bit(carrier);}
            else{state.maybe^=bit(root)|bit(carrier);}
        }
        root+=1;
    }
    views::emit_move(unit,ref mut state.views,source,destination,at);
    state.views.names[index]=byte(destination+1);
    root=16;while(root>0){root-=1;if((dropping&bit(root))!=0){emit_drop(unit,state,root,false,at);}}
    return .ok(destination);
}
// mark is names.count at scope entry. Admit the ENTIRE reverse cleanup before
// any DROP/name removal, including late malformed bindings or full instruction IR.
// Ordinary locals share the Table but require their parent's separate cleanup.
pub fn Result<usize,errors::Error> leave_scope(ref mut values::Program unit,ref mut State state,usize mark,usize at){
    var usize fuel=budget::unlimited();
    return leave_scope_with_budget(unit,state,mark,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> leave_scope_with_budget(ref mut values::Program unit,ref mut State state,
    usize mark,usize at,usize deadline,ref mut usize fuel){
    let bool limited=deadline!=0 || *fuel!=budget::unlimited();
    discard header_with_budget(unit,state,at,limited,deadline,fuel)?;
    if(mark>state.names.count){return .err(invalid(at));}
    var usize drops=0;var usize roots=0;var usize seen=0;var usize i=0;
    while(i<state.names.count){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        if(state.bindings[i]!=0){
            let usize id=checked_binding(unit,state,i,at)?;
            if((seen&bit(id))!=0){return .err(invalid(at));}
            seen|=bit(id);
            if(i>=mark && (state.live&bit(id))!=0){
                if(((state.reads|state.writes)&bit(id))!=0){return .err(invalid(at));}
                if((state.pending&bit(id))!=0){return .err(errors::make(18,at));}
                drops+=1;
                roots|=bit(id);
            }
        }
        i+=1;
    }
    var usize closes=0;var usize closing=0;i=mark;while(i<state.names.count){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        if(state.views.names[i]!=0){let usize id=(state.views.names[i] as usize)-1;closing|=bit(id);closes+=1;}i+=1;
    }
    var usize anonymous=0;var usize kept=0;
    i=0;while(i<16){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        if(state.views.origins[i]!=0){
            let usize owners=views::local_roots(ref state.views,i);
            if((closing&bit(i))==0){
                kept|=owners;
                if((roots&owners)!=0){return .err(invalid(at));}
            }else{anonymous|=owners;}
        }
        i+=1;
    }
    // Named CALL results can retain anonymous actuals. Their last lexical view
    // owns root cleanup, unless another (including anonymous) descriptor survives.
    anonymous^=anonymous&(kept|state.loop_roots|seen);i=0;
    while(i<16){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        if((anonymous&bit(i))!=0){drops+=anonymous_drop(state,i,at)?;}
        i+=1;
    }
    if(unit.body.count>256 || drops+closes>256-unit.body.count){return .err(errors::make(4,at));}
    // Admit the bounded publication before changing IR or lexical state.
    if(limited){
        discard budget::visit(fuel,deadline,at)?;
        discard budget::charge(fuel,state.names.count-mark+drops+closes,at)?;
    }
    // CLOSE every departing alias/range before dropping any referenced root.
    i=state.names.count;while(i>mark){i-=1;if(state.views.names[i]!=0){
        let usize id=(state.views.names[i] as usize)-1;
        let usize closed=views::close(unit,ref mut state.views,id,at)?;}}
    i=16;while(i>0){i-=1;if((anonymous&bit(i))!=0){let usize dropped=drop(unit,state,i,at)?;}}
    i=state.names.count;while(i>mark){i-=1;
        if(state.bindings[i]!=0){let usize id=(state.bindings[i] as usize)-1;
            if((state.live&bit(id))!=0){
                result_required(unit,state,id);result_handled(unit,state,id);
                append(unit,90,id,0,at);state.live^=bit(id);
            }}
        state.bindings[i]=0;state.views.names[i]=0;state.names.begins[i]=0;state.names.ends[i]=0;
        state.names.registers[i]=0;state.names.mutable[i]=false;
    }state.names.count=mark;return .ok(drops);
}
// Trusted compile-only switch to a separate, unexecuted CFG alternative. Save
// the preceding arm's exit first and clean up its lexical declarations. Entry
// bindings must still match; only liveness may differ. Preserve ALL static slot
// allocations, including private slots introduced by the preceding arm. This
// emits/rewinds no IR and grants no executable proof: the independent source CFG
// verifier must establish that the restored entry is reached on another path.
pub fn Result<usize,errors::Error> begin_alternative(ref values::Program unit,ref mut State current,
    ref Snapshot entry,usize at){
    let usize checked=header(unit,current,at)?;let ref State prior=ref entry.state;
    if(prior.next>current.next || prior.names.count!=current.names.count ||
        prior.names.function!=current.names.function || prior.names.pending_places!=current.names.pending_places ||
        prior.enforce_results!=current.enforce_results || prior.tracking!=current.tracking){
        return .err(invalid(at));}
    // Stage only the small metadata state, rebased onto the current global
    // high-water mark. The stale entry must not pass header with its old next.
    var State staged=State{.names=locals::snapshot(ref prior.names),.bindings=prior.bindings,.views=prior.views,
        .next=current.next,.live=prior.live,.maybe=prior.maybe,.loop_roots=prior.loop_roots,.reads=prior.reads,.writes=prior.writes,.enforce_results=prior.enforce_results,.pending=prior.pending,
        .tracking=prior.tracking,.kills=prior.kills,.generated=prior.generated,.required=prior.required};
    staged.views.reserved=current.views.reserved;
    let usize valid=header(unit,ref staged,at)?;
    var usize i=prior.next;while(i<16){if(((prior.live|prior.maybe)&bit(i))!=0){return .err(invalid(at));}i+=1;}
    var usize seen=0;i=0;while(i<current.names.count){
        if(prior.bindings[i]!=current.bindings[i] || prior.views.names[i]!=current.views.names[i] || prior.names.begins[i]!=current.names.begins[i] ||
            prior.names.ends[i]!=current.names.ends[i] || prior.names.registers[i]!=current.names.registers[i] ||
            prior.names.mutable[i]!=current.names.mutable[i] || prior.names.begins[i]>prior.names.ends[i]){
            return .err(invalid(at));}
        if(prior.bindings[i]!=0){
            let usize id=binding(unit,ref staged,i,at)?;
            if(id>=prior.next || (seen&bit(id))!=0){return .err(invalid(at));}seen|=bit(id);
        }i+=1;
    }
    current.names=staged.names;current.bindings=staged.bindings;current.views=staged.views;current.live=staged.live;current.maybe=staged.maybe;current.loop_roots=staged.loop_roots;current.reads=staged.reads;current.writes=staged.writes;
    current.enforce_results=staged.enforce_results;current.pending=staged.pending;
    current.kills=staged.kills;current.generated=staged.generated;current.required|=staged.required;
    return .ok(current.live);
}
// Trusted compile-only selection of an independently reached CFG block, including
// cleanup/alternative entries after a terminal return removed all current names.
// This does NOT restore runtime ownership. The complete independent value CFG
// verifier remains the executable authority. Keep code/type allocations intact.
pub fn Result<usize,errors::Error> select_path(ref values::Program unit,ref mut State current,
    ref Snapshot entry,usize at){
    var usize fuel=budget::unlimited();
    return select_path_with_budget(unit,current,entry,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> select_path_with_budget(ref values::Program unit,ref mut State current,
    ref Snapshot entry,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,current,at,deadline,fuel)?;
    let ref State prior=ref entry.state;
    if(prior.next>current.next || prior.names.function!=current.names.function ||
        prior.enforce_results!=current.enforce_results || prior.tracking!=current.tracking){return .err(invalid(at));}
    var usize i=prior.next;while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        if(((prior.live|prior.maybe)&bit(i))!=0){return .err(invalid(at));}i+=1;
    }
    // One fixed copy covers 64 lexical rows, 16 view rows and the state header.
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    var State staged=State{.names=locals::snapshot(ref prior.names),.bindings=prior.bindings,.views=prior.views,
        .next=current.next,.live=prior.live,.maybe=prior.maybe,.loop_roots=prior.loop_roots,.reads=prior.reads,.writes=prior.writes,.enforce_results=prior.enforce_results,.pending=prior.pending,
        .tracking=prior.tracking,.kills=prior.kills,.generated=prior.generated,.required=prior.required};
    staged.views.reserved=current.views.reserved;
    discard authenticate_with_budget(unit,ref staged,at,deadline,fuel)?;
    var usize seen=0;i=0;while(i<staged.names.count){
        discard budget::visit(fuel,deadline,at)?;
        if(staged.names.begins[i]>staged.names.ends[i]){return .err(invalid(at));}
        if(staged.bindings[i]!=0){let usize id=checked_binding(unit,ref staged,i,at)?;
            if(id>=prior.next || (seen&bit(id))!=0){return .err(invalid(at));}seen|=bit(id);}
        i+=1;
    }
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    current.names=staged.names;current.bindings=staged.bindings;current.views=staged.views;current.live=staged.live;current.maybe=staged.maybe;current.loop_roots=staged.loop_roots;current.reads=staged.reads;current.writes=staged.writes;
    current.enforce_results=staged.enforce_results;current.pending=staged.pending;
    current.kills=staged.kills;current.generated=staged.generated;current.required|=staged.required;
    return .ok(current.live);
}
// A join preserves differing anonymous Buffer roots needed by surviving views.
// Definite liveness meets; possible liveness unions. Other conditional moves
// are normalized by the control layer. Retention governs lexical extension at
// the frontend, not immediate full-expression view dependencies at this join.
pub fn Result<usize,errors::Error> merge(ref values::Program unit,ref mut State state,ref Snapshot other,usize at){
    var usize fuel=budget::unlimited();
    return merge_with_budget(unit,state,other,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> merge_with_budget(ref values::Program unit,ref mut State state,
    ref Snapshot other,usize at,usize deadline,ref mut usize fuel){
    discard authenticate_with_budget(unit,state,at,deadline,fuel)?;
    let ref State prior=ref other.state;
    if(prior.next>state.next || prior.names.count!=state.names.count || prior.names.function!=state.names.function ||
        prior.names.pending_places!=state.names.pending_places ||
        prior.reads!=state.reads || prior.writes!=state.writes || prior.loop_roots!=state.loop_roots ||
        prior.enforce_results!=state.enforce_results || prior.tracking!=state.tracking){return .err(invalid(at));}
    // Snapshot copies cover the lexical rows, view descriptors and header.
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    var State staged=State{.names=locals::snapshot(ref prior.names),.bindings=prior.bindings,.views=prior.views,
        .next=state.next,.live=prior.live,.maybe=prior.maybe,.loop_roots=prior.loop_roots,.reads=prior.reads,.writes=prior.writes,.enforce_results=prior.enforce_results,.pending=prior.pending,
        .tracking=prior.tracking,.kills=prior.kills,.generated=prior.generated,.required=prior.required};
    discard authenticate_with_budget(unit,ref staged,at,deadline,fuel)?;
    var usize slot_id=prior.next;while(slot_id<16){
        discard budget::visit(fuel,deadline,at)?;
        if(((prior.live|prior.maybe)&bit(slot_id))!=0){return .err(invalid(at));}slot_id+=1;
    }
    var usize i=0;while(i<state.names.count){
        discard budget::visit(fuel,deadline,at)?;
        if(prior.bindings[i]!=state.bindings[i] || prior.names.begins[i]!=state.names.begins[i] ||
            prior.names.ends[i]!=state.names.ends[i] || prior.names.registers[i]!=state.names.registers[i] ||
            prior.names.mutable[i]!=state.names.mutable[i]){return .err(invalid(at));}i+=1;
    }
    // Keep the descriptor merge private until the joined ledger authenticates.
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    staged.views=state.views;
    discard views::merge_with_budget(ref mut staged.views,ref prior.views,at,deadline,fuel)?;
    var usize roots=0;i=0;while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        roots|=views::local_roots(ref staged.views,i);i+=1;
    }
    let usize changed=(state.live^prior.live)|(state.maybe^prior.maybe);
    if((changed&roots)!=changed){return .err(invalid(at));}
    i=0;while(i<16){
        discard budget::visit(fuel,deadline,at)?;
        if((changed&bit(i))!=0){
            // The lexical tables are equal, so one scan excludes named roots.
            discard budget::charge(fuel,state.names.count,at)?;
            if(named_owner(state,i) || unit.catalog.nodes[values::type_id(unit,i)].kind!=4){return .err(invalid(at));}
        }
        i+=1;
    }
    let usize definite=state.live&prior.live;
    staged.live=definite;staged.maybe=(state.live|state.maybe|prior.live|prior.maybe)^definite;
    staged.pending|=state.pending;
    staged.kills&=state.kills;staged.generated|=state.generated;staged.required|=state.required;
    discard authenticate_with_budget(unit,ref staged,at,deadline,fuel)?;
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,80,at)?;
    state.views=staged.views;state.live=staged.live;state.maybe=staged.maybe;
    state.pending=staged.pending;state.kills=staged.kills;
    state.generated=staged.generated;state.required=staged.required;return .ok(state.live);
}

// Defer cleanup before any loop IR is emitted; never suppress an existing DROP.
pub fn Result<usize,errors::Error> protect_loop_roots(ref values::Program unit,ref mut State state,usize at){
    let usize checked=header(unit,state,at)?;var usize roots=0;var usize i=0;
    while(i<16){roots|=views::local_roots(ref state.views,i)&views::retained_roots(ref state.views,i);i+=1;}
    i=0;while(i<16){if((roots&bit(i))!=0 && !named_owner(state,i)){state.loop_roots|=bit(i);}i+=1;}
    return .ok(state.loop_roots);
}
// Every independently reached exit releases only this loop's protection. Roots
// still selected by a descriptor retain their ordinary last-alias cleanup.
pub fn Result<usize,errors::Error> release_loop_roots(ref mut values::Program unit,ref mut State state,usize outer,usize at){
    var usize fuel=budget::unlimited();
    return release_loop_roots_with_budget(unit,state,outer,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> release_loop_roots_with_budget(ref mut values::Program unit,ref mut State state,
    usize outer,usize at,usize deadline,ref mut usize fuel){
    discard budget::prepay_until(fuel,deadline,at)?;
    let usize checked=header(unit,state,at)?;
    if((outer&state.loop_roots)!=outer){return .err(invalid(at));}
    let usize released=state.loop_roots^outer;var usize roots=0;var usize i=0;
    while(i<16){roots|=views::local_roots(ref state.views,i);i+=1;}
    let usize departing=released^(released&roots);
    if(((state.reads|state.writes)&departing)!=0){return .err(invalid(at));}
    var usize drops=0;i=0;
    while(i<16){if((departing&bit(i))!=0){drops+=1;}i+=1;}
    if(unit.body.count>256 || drops>256-unit.body.count){return .err(errors::make(4,at));}
    state.loop_roots=outer;
    discard drop_anonymous_until(unit,state,departing,at,deadline,fuel)?;
    return .ok(released);
}

pub struct Auth { views::Auth view; usize at; usize row; usize owner; usize roots; u8 phase; bool done; }
pub fn Auth auth(usize at){return Auth{.view=views::auth(at,false),.at=at,.row=0,.owner=0,.roots=0,.phase=0,.done=false};}
pub fn Result<usize,errors::Error> auth_result(ref State state,ref Auth w){if(!w.done){return .err(errors::make(5,w.at));}return .ok(state.next);}
pub fn Result<bool,errors::Error> advance_auth(ref values::Program unit,ref State state,ref mut Auth w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0){return .ok(false);}
    if(w.phase==0){let bool done=views::advance_auth(ref state.views,ref mut w.view,meter)?;if(done){w.phase=1;}return .ok(false);}
    if(w.phase==3){let bool done=views::advance_program_auth(unit,ref state.views,ref mut w.view,meter)?;if(done){w.phase=4;w.row=0;}return .ok(false);}
    if(!budget::admit(meter,4096,w.at)?){return .ok(false);}let usize at=w.at;let usize i=w.row;
    // Scalar metadata reads borrow the nested records; no whole IR/catalog
    // copies wait on the active recursive type/control compiler stack.
    let ref ir::Program body=ref unit.body;let ref properties::Catalog catalog=ref unit.catalog;
    let ref locals::Table names=ref state.names;let ref views::State view_state=ref state.views;
    if(w.phase==1){    if(state.next>16 || names.count>64 || names.function>=16 ||
        names.function>=body.function_count || body.function_count>16 || view_state.function!=names.function ||
        catalog.count>64 || state.live>=65536 || state.maybe>=65536 ||
        (state.live&state.maybe)!=0 || state.loop_roots>=65536 ||
        (state.loop_roots&(state.live|state.maybe))!=state.loop_roots || state.pending>=65536 ||
        state.reads>=65536 || state.writes>=65536 || (state.reads&state.writes)!=0 ||
        ((state.reads|state.writes)&state.live)!=(state.reads|state.writes) ||
        state.kills>=65536 || state.generated>=65536 || state.required>=65536 ||
        (!state.tracking && (state.kills!=0 || state.generated!=0 || state.required!=0)) ||
        (state.pending&state.live)!=state.pending || (!state.enforce_results && state.pending!=0)){
        return .err(invalid(at));}
 w.phase=2;return .ok(false);}
    if(w.phase==2){if(i==16){w.view=views::auth(at,true);w.phase=3;return .ok(false);}        if(i<state.next){if(unit.types[i]==0 || unit.types[i] as usize>catalog.count ||
            unit.functions[i] as usize>=body.function_count){return .err(invalid(at));}}
        else if(unit.types[i]!=0 || unit.functions[i]!=0 || ((state.live|state.maybe)&bit(i))!=0){return .err(invalid(at));}
        if(((state.live|state.maybe)&bit(i))!=0 && unit.functions[i] as usize!=names.function){return .err(invalid(at));}
        if((state.maybe&bit(i))!=0 && (catalog.nodes[values::type_id(unit,i)].kind!=4 ||
            named_owner(state,i))){return .err(invalid(at));}
        if((state.loop_roots&bit(i))!=0 && (named_owner(state,i) ||
            catalog.nodes[values::type_id(unit,i)].kind!=4)){return .err(invalid(at));}
        if((state.pending&bit(i))!=0 && catalog.nodes[values::type_id(unit,i)].kind!=6){return .err(invalid(at));}
        if(((state.reads|state.writes)&bit(i))!=0 && catalog.nodes[values::type_id(unit,i)].kind!=4){return .err(invalid(at));}
 w.row+=1;return .ok(false);}
    if(w.phase==4){if(i==16){w.row=0;w.phase=6;return .ok(false);}w.roots=views::local_roots(ref state.views,i);w.owner=0;w.phase=5;return .ok(false);}
    if(w.phase==5){let usize owner=w.owner;let usize roots=w.roots;if((roots&bit(owner))!=0 && (owner>=state.next || ((state.live|state.maybe)&bit(owner))==0 ||
            catalog.nodes[values::type_id(unit,owner)].kind!=4)){return .err(invalid(at));} w.owner+=1;if(w.owner==16){w.row+=1;w.phase=4;}return .ok(false);}
    if(w.phase==6){if(i==64){w.done=true;return .ok(true);}if(view_state.names[i]!=0){let usize id=(view_state.names[i] as usize)-1;
        if(i>=names.count || state.bindings[i]!=0 || names.registers[i]!=224+id){return .err(invalid(at));}
    } w.row+=1;return .ok(false);}
    return .err(errors::make(5,at));
}
fn Result<usize,errors::Error> header(ref values::Program unit,ref State state,usize at){
    var usize fuel=budget::unlimited();
    return header_with_budget(unit,state,at,false,0,ref mut fuel);
}
fn Result<usize,errors::Error> header_with_budget(ref values::Program unit,ref State state,
    usize at,bool limited,usize deadline,ref mut usize fuel){
    var Auth w=auth(at);var budget::State meter=budget::empty();
    while(!w.done){
        if(limited){discard budget::visit(fuel,deadline,at)?;}
        discard budget::reset(ref mut meter,at)?;
        discard advance_auth(unit,state,ref mut w,ref mut meter)?;
    }
    return auth_result(state,ref w);
}
