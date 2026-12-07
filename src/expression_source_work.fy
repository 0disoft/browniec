module expression_source_work;
import lexer as lexer;
import functions as functions;
import locals as locals;
import call_operand_work as calls;
import aggregate_call_source_work as aggregate_calls;
import operand_tail_work as tails;
import operand_preflight_work as probes;
import operand_route_work as routes;
import value_syntax_work as syntax;
import aggregate_probe_work as aggregates;
import reference_inference as references;
import aggregate_copy_source_work as copies;
import record_evaluation_work as records;
import struct_value_source as record_values;
import array_operand_work as array_values;
import slice_argument_work as slice_args;
import argument_source_work as endpoints;
import slice_capture_source_work as slices;
import array_source as array_owners;
import array_result_source as array_results;
import struct_result_source as record_results;
import reference_call_source as reference_calls;
import reference_result_source as reference_results;
import reference_result_work as byte_results;
import reference_owner_work as byte_owners;
import static_builders as views;
import static_source as view_source;
import text_source as text;
import literal_collection as literals;
import slice_result_call_source as result_calls;
import slice_result_dependency_work as dependencies;
import lexer_work as tokens;
import ir as ir;
import types as types;
import errors as errors;
import metadata_budget as budget;
// Private Pratt/group/CALL/unary/tail coordinator. Converted preflight,
// conditional/aggregate bodies and argument protocols remain legacy children.
// Source, names, capture bank and candidate IR stay pinned across advances.
pub struct Frame { usize environment; usize target; usize arity; usize count; usize operand_at; usize depth; usize left; usize slot; usize jump; usize at;
    u8 context; u8 minimum; u8 expected; u8 kind; u8 operation; u8 phase; }
// Active CALL contexts only append hidden bindings. One shared 64-row prefix
// suffices: frame counts/pending masks restore the enclosing lexical view after
// child cleanup. Unused rows are scratch; original caller names stay immutable.
// The owner pins this bank separately from semantic State construction.
// List cells contain checked register IDs 0..127, not source offsets or values.
pub struct Bank { calls::Frame[34] calls; usize[64] begins; usize[64] ends; usize[64] registers; bool[64] mutability; tails::State tail; probes::State probe; routes::State route; syntax::State syntax; aggregates::State aggregate; array_values::Frame[34] arrays; u8[1024] cells; references::State reference; copies::State clone; copies::State argument_copy; records::Declaration record; records::Parked parked_records; slice_args::State slice; slice_args::Parked[34] parked_slices; bool step_conditionals; bool step_record_conditionals;
    endpoints::State static_range; usize static_range_outer;
    usize[33] static_frames; usize static_conversions; u8 static_kind; }
pub fn Bank empty_bank(){return Bank{.calls=[calls::empty_frame();34],.begins=[0;64],.ends=[0;64],.registers=[0;64],.mutability=[false;64],.tail=tails::begin(lexer::empty(),0,0,false),.probe=probes::begin(lexer::empty(),0,false),.route=routes::begin(lexer::empty(),0),.syntax=syntax::begin(lexer::empty(),1),.aggregate=aggregates::begin(lexer::empty(),1),.arrays=[array_values::begin(0,0,0,0,false,64,0);34],.cells=[0;1024],.reference=references::begin(lexer::empty()),.clone=copies::begin(5,0,0,0,0,0,false,false,0,0),.argument_copy=copies::begin(5,0,0,0,0,0,false,false,0,0),.record=records::declaration(0,0,0),.parked_records=records::empty_parked(),.slice=slice_args::begin(lexer::empty(),0),.parked_slices=[slice_args::empty_parked();34],.step_conditionals=false,.step_record_conditionals=false,
        .static_range=endpoints::begin(lexer::empty(),4,12,0,0,0),.static_range_outer=0,
        .static_frames=[0;33],.static_conversions=0,.static_kind=0};}
pub struct State { usize[272] arguments; u8[272] parameters; Frame[34] frames; tokens::State token; usize used; usize value; usize cell_used;
    usize visits; u8 request; bool waiting; bool lexing; bool done; usize record_nesting; usize record_structure; }
fn Frame frame(usize depth,u8 minimum,u8 expected){return Frame{.environment=34,.target=0,.arity=0,.count=0,.operand_at=0,.depth=depth,.left=0,.slot=0,.jump=0,.at=0,
    .context=expected,.minimum=minimum,.expected=expected,.kind=0,.operation=0,.phase=0};}
pub fn State begin(usize depth,u8 minimum,u8 expected){var State w=State{.arguments=[0;272],.parameters=[0;272],.frames=[frame(0,1,0);34],
    .token=tokens::begin(lexer::empty()),.used=1,.value=0,.cell_used=0,.visits=0,.record_nesting=0,.record_structure=0,.request=0,.waiting=false,.lexing=false,.done=false};
    w.frames[0]=frame(depth,minimum,expected);return w;}
pub fn Frame current(ref State w){let ref Frame[] frames=ref w.frames;return frames[w.used-1];}
pub fn Result<usize,errors::Error> prepared(ref State w){if(!w.done){return .err(errors::make(5,0));}return .ok(w.value);}
pub fn Result<usize,errors::Error> resume(ref mut State w,usize value){
    if(w.done || !w.waiting || (w.request!=1 && w.request!=2)){return .err(errors::make(5,0));}w.waiting=false;w.request=0;w.value=value;return .ok(value);}
pub fn Result<usize,errors::Error> tail(ref mut State w,ref mut Bank bank,lexer::State token,usize value,u8 result_type){
    if(w.done || !w.waiting || (w.request!=1 && w.request!=2)){return .err(errors::make(5,token.begin));}
    let usize i=w.used-1;let bool primary=w.frames[i].minimum==0;
    bank.tail=tails::begin(token,value,result_type,primary);w.frames[i].phase=50;w.waiting=false;w.request=0;return .ok(0);
}
// Child classification does not evaluate or consume the grouped expression.
pub fn Result<usize,errors::Error> group(ref mut State w,u8 context){
    if(w.done || !w.waiting || w.request!=1){return .err(errors::make(5,0));}
    let usize i=w.used-1;w.frames[i].context=context;w.frames[i].phase=10;w.waiting=false;w.request=0;return .ok(0);
}
// minimum==0 is a primary-only child: postfixes precede the unary operation,
// but casts and binary operators belong to the enclosing converted expression.
pub fn Result<usize,errors::Error> unary(ref mut State w,u8 kind,u8 context,usize at){
    if(w.done || !w.waiting || w.request!=1 || (kind!=45 && kind!=33 && kind!=126)){return .err(errors::make(5,at));}
    let usize i=w.used-1;w.frames[i].kind=kind;w.frames[i].context=context;w.frames[i].operand_at=at;
    w.frames[i].phase=40;w.waiting=false;w.request=0;return .ok(0);
}
// The fixed eight-row formal plan is advisory; CALL emission rechecks IR limits.
pub fn Result<usize,errors::Error> call(ref mut State w,usize target,usize arity,ref u8[] tags,usize at){
    if(w.done || !w.waiting || w.request!=1 || target>=16 || arity>8 || tags.len!=8){return .err(errors::make(5,at));}
    let usize index=w.used-1;w.frames[index].target=target;w.frames[index].arity=arity;w.frames[index].operand_at=at;
    var usize i=0;while(i<8){w.parameters[index*8+i]=tags[i];i+=1;}
    w.frames[index].phase=20;w.waiting=false;w.request=0;return .ok(0);
}
// Flat banks avoid nested array-valued frame borrows in the pinned toolchain.
// A CALL stage loads/stores 64 binding rows and eight arguments. A CALL
// yields to a child only after finishing its token scan, so it can share w.token.
fn void save_call(ref mut State w,ref mut Bank bank,usize index,ref calls::State active){
    bank.calls[index]=calls::framing(active);
    if(active.lexing){w.token=active.token;}
    var usize row=0;
    while(row<64){let usize slot=row;bank.begins[slot]=active.names.begins[row];bank.ends[slot]=active.names.ends[row];
        bank.registers[slot]=active.names.registers[row];bank.mutability[slot]=active.names.mutable[row];row+=1;}
    row=0;while(row<8){w.arguments[index*8+row]=active.arguments[row];row+=1;}
}
pub fn void array_tail_call(ref mut State w,ref mut Bank bank,ref locals::Table names,
    lexer::State open,usize target,usize destination,usize at,usize depth,usize groups){
    let calls::State active=calls::begin(names,open,target,at,depth);
    save_call(w,bank,0,ref active);
    w.frames[0]=frame(depth,1,0);
    w.frames[0].slot=destination+1;
    w.frames[0].kind=125;
    w.frames[0].jump=groups;
    w.frames[0].phase=30;
}
pub fn Result<usize,errors::Error> names_into(ref Bank bank,usize index,ref mut locals::Table names){
    if(index>=34){return .err(errors::make(5,0));}let calls::Frame f=bank.calls[index];
    names.count=f.names_count;names.function=f.names_function;names.pending_places=f.names_pending;
    var usize row=0;while(row<64){let usize slot=row;names.begins[row]=bank.begins[slot];names.ends[row]=bank.ends[slot];
        names.registers[row]=bank.registers[slot];names.mutable[row]=bank.mutability[slot];row+=1;}return .ok(0);
}
fn void save_environment(ref mut Bank bank,usize i,ref locals::Table names){
    bank.calls[i].names_count=names.count;bank.calls[i].names_function=names.function;bank.calls[i].names_pending=names.pending_places;
    var usize row=0;while(row<64){bank.begins[row]=names.begins[row];bank.ends[row]=names.ends[row];bank.registers[row]=names.registers[row];bank.mutability[row]=names.mutable[row];row+=1;}
}
pub fn Result<usize,errors::Error> array_operand(ref mut State w,ref mut Bank bank,usize groups,u8 expected,bool literal,usize binding,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}let usize i=w.used-1;let usize depth=w.frames[i].depth;let usize start=w.cell_used;
    bank.arrays[i]=array_values::begin(at,depth,groups,expected,literal,binding,start);w.frames[i].phase=70;w.waiting=false;w.request=0;return .ok(0);
}
pub fn Result<usize,errors::Error> native_projection(ref mut State w,usize encoded,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].phase=96;
    w.frames[i].operand_at=at;
    w.frames[i].slot=encoded;
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> tagged_primary(ref mut State w,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].phase=102;
    w.frames[i].operand_at=at;
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> static_projection(ref mut State w,usize encoded,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].phase=108;
    w.frames[i].operand_at=at;
    w.frames[i].kind=if(encoded<208){1}else{2};
    w.frames[i].slot=if(encoded<208){encoded-192}else{encoded-208};
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> static_primary(ref mut State w,usize at,bool literal){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].operand_at=at;
    w.frames[i].phase=if(literal){146}else{129};
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> static_intrinsic(ref mut State w,usize at,bool equal){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].operand_at=at;
    w.frames[i].kind=129;
    w.frames[i].phase=if(equal){157}else{137};
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> utf8_predicate(ref mut State w,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].operand_at=at;
    w.frames[i].phase=166;
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> aggregate_projection(ref mut State w,usize at,usize groups,u8 kind,bool direct){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    w.frames[i].operand_at=at;
    w.frames[i].kind=kind;
    w.frames[i].arity=groups;
    w.frames[i].count=groups;
    w.frames[i].jump=groups;
    w.frames[i].operation=if(direct){1}else{0};
    w.frames[i].phase=147;
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn Result<usize,errors::Error> record_projection(ref mut State w,ref mut Bank bank,lexer::State token,
    usize id,usize nominal,usize at){
    if(!w.waiting || w.request!=1 || w.done){return .err(errors::make(5,at));}
    let usize i=w.used-1;
    bank.aggregate=aggregates::child_projection(token,nominal,at,0);
    w.frames[i].operand_at=at;
    w.frames[i].left=144+id;
    w.frames[i].kind=128;
    w.frames[i].phase=150;
    w.waiting=false;
    w.request=0;
    return .ok(0);
}
pub fn void array_declaration(ref mut State w,ref mut Bank bank,usize at,usize depth,usize groups,bool repeated,bool mutable){
    bank.arrays[0]=array_values::declaration(at,depth,groups,repeated,mutable);
    w.frames[0].phase=70;
}
pub fn void array_return_literal(ref mut State w,ref mut Bank bank,usize at,usize depth,usize groups,u8 element,usize length){
    bank.arrays[0]=array_values::return_literal(at,depth,groups,element,length);
    w.frames[0].phase=70;
}
pub fn void array_conditional_tail(ref mut State w,ref mut Bank bank,usize at,usize depth,usize groups,
    u8 element,usize length,bool mutable,usize destination){
    bank.arrays[0]=array_values::conditional_tail(at,depth,groups,element,length,mutable,destination);
    w.frames[0].phase=70;
}
fn Result<usize,errors::Error> load_call(ref State w,ref Bank bank,usize index,ref mut calls::State active){
    let calls::Frame f=bank.calls[index];calls::restore(active,f);
    if(f.lexing){active.token=w.token;}
    discard names_into(bank,index,ref mut active.names)?;
    var usize row=0;while(row<8){active.arguments[row]=w.arguments[index*8+row];row+=1;}return .ok(0);
}
pub fn Result<usize,errors::Error> captured(ref mut State w,ref mut Bank bank,ref locals::Table names,lexer::State token,usize target,usize at,usize depth){
    if(w.done || !w.waiting || w.request!=1){return .err(errors::make(5,at));}
    let usize i=w.used-1;var calls::State active=calls::begin(names,token,target,at,depth);save_call(w,bank,i,ref active);
    w.frames[i].phase=32;w.waiting=false;w.request=0;return .ok(0);
}
pub fn void captured_declaration(ref mut State w,ref mut Bank bank,ref locals::Table names,
    lexer::State open,usize target,usize destination,usize at,usize groups,bool projected){
    let usize depth=w.frames[0].depth;
    var calls::State active=calls::begin(names,open,target,at,depth);
    save_call(w,bank,0,ref active);
    w.frames[0].phase=30;w.frames[0].slot=destination+1;w.frames[0].count=groups;
    // A projected result returns at the first suffix token after CALL cleanup.
    w.frames[0].kind=if(projected){46}else{0};
}
pub fn void slice_declaration_call(ref mut State w,ref mut Bank bank,ref locals::Table names,
    lexer::State open,usize target,usize at,usize zero){
    captured_declaration(w,bank,names,open,target,176,at,0,true);
    w.frames[0].jump=zero;
}
pub fn void output_slice(ref mut State w,ref mut Bank bank,ref locals::Table names,
    lexer::State operand,u8 encoded,usize at){
    save_environment(bank,0,names);
    bank.slice=slice_args::begin(operand,encoded);
    // The effect already consumed `ref`. The output owns the captured suffix.
    bank.slice.phase=2;
    bank.slice.original.begin=at;
    w.frames[0].kind=41;
    w.frames[0].phase=79;
}
pub fn Result<usize,errors::Error> environment_into(ref State w,ref Bank bank,ref mut locals::Table names){
    let Frame f=current(w);return names_into(bank,f.environment,names);
}
pub fn bool conditional_pending(ref State w){return w.waiting && w.request==3 && current(w).phase==93;}
pub fn bool record_conditional_pending(ref State w){return w.waiting && w.request==5;}
pub fn bool scalar_conditional_pending(ref State w){return w.waiting && w.request==6;}
pub fn bool utf8_conditional_pending(ref State w){return scalar_conditional_pending(w) && current(w).phase==187;}
pub fn void defer_scalar_conditional(ref mut State w){w.request=6;}
pub fn Result<usize,errors::Error> resume_scalar_conditional(ref mut State w,ref mut Bank bank,
    lexer::State token,usize value,u8 result_type){
    if(!scalar_conditional_pending(w)){return .err(errors::make(5,token.begin));}
    if(utf8_conditional_pending(w)){
        let usize i=w.used-1;
        if(value<128 || value>=144){return .err(errors::make(3,token.begin));}
        w.frames[i].slot=value;
        w.frames[i].target=1;
        w.frames[i].phase=171;
        w.waiting=false;
        w.request=0;
        return .ok(0);
    }
    w.request=1;
    return tail(w,bank,token,value,result_type);
}
pub fn void set_conditional_context(ref mut State w,usize structure,u8 result_type){
    let usize i=w.used-1;w.frames[i].at=structure;w.frames[i].operation=result_type;
}
pub fn void resume_conditional(ref mut State w){let usize i=w.used-1;w.frames[i].phase=30;}
pub fn Result<usize,errors::Error> captured_argument(ref mut State w,ref mut Bank bank,ref locals::Table names,usize value,bool prefix){
    if(w.done || !w.waiting || w.request!=3){return .err(errors::make(5,0));}
    let usize i=w.used-1;var calls::State active=calls::empty();let usize loaded=load_call(w,bank,i,ref mut active)?;
    if(names.count<active.names.count || names.function!=active.names.function){return .err(errors::make(5,0));}
    var usize row=0;while(row<active.names.count){if(names.begins[row]!=active.names.begins[row] || names.ends[row]!=active.names.ends[row] ||
        names.registers[row]!=active.names.registers[row] || names.mutable[row]!=active.names.mutable[row]){return .err(errors::make(5,0));}row+=1;}
    let usize accepted=calls::argument(ref mut active,names,value,prefix)?;save_call(w,bank,i,ref active);
    w.waiting=false;w.request=0;return .ok(accepted);
}
// A child CALL shares the outer capture prefix and owns only its own suffix.
fn Result<bool,errors::Error> start_aggregate_argument_call(ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref locals::Table names,ref mut Bank bank,ref mut State w){
    let usize caller=w.used-1;
    let calls::Frame call=bank.calls[caller];
    let usize target=bank.aggregate.target;
    let usize groups=bank.aggregate.result.groups;
    let usize at=bank.aggregate.original.begin;
    if(w.used>=34){return .err(errors::make(4,at));}
    let usize depth=w.frames[caller].depth+groups+if(call.length!=0 && groups==0){1}else{0};
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let usize name_at=bank.aggregate.query.begin;
    let usize destination=if(call.length!=0){
        array_results::destination(signatures,target,call.tag,call.length,false,p,names.function,name_at)?
    }else{
        let usize nominal=signatures.return_records[target] as usize-1;
        144+record_results::destination(signatures,target,nominal,false,p,names.function,name_at)?
    };
    let lexer::State open=bank.aggregate.saved;
    let usize next=w.used;
    var calls::State child=calls::begin(names,open,target,at,depth);
    save_call(w,bank,next,ref child);
    w.frames[next]=frame(depth,1,0);
    w.frames[next].slot=destination+1;w.frames[next].kind=46;w.frames[next].phase=30;
    w.frames[caller].at=at;w.frames[caller].jump=groups;w.frames[caller].phase=90;
    w.waiting=false;w.request=0;w.used+=1;
    *s=open;
    return .ok(false);
}
fn Result<bool,errors::Error> finish_aggregate_argument_call(ref mut lexer::State s,
    ref ir::Program p,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize caller=w.used-1;
    let usize at=w.frames[caller].at;
    if(!budget::admit(meter,4096,at)?){return .ok(false);}
    let usize value=w.value;
    let usize groups=w.frames[caller].jump;
    if(value>=144 && s.kind==46){
        let usize nominal=p.records.records[value-144] as usize;
        bank.aggregate=aggregates::argument_projection(*s,nominal,groups);
        w.frames[caller].phase=91;
        return .ok(false);
    }
    if(groups!=0){
        w.frames[caller].jump=groups-1;
        return take(w,s,41,90);
    }
    if(value>=144 && p.records.records[value-144] as usize+1!=bank.calls[caller].record){
        return .err(errors::make(3,at));
    }
    if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,if(value>=144){at}else{s.begin}));}
    var locals::Table active=locals::empty();
    discard names_into(bank,caller,ref mut active)?;
    discard locals::declare(ref mut active,at,at,value,false)?;
    w.waiting=true;w.request=3;
    discard captured_argument(w,bank,ref active,value,false)?;
    w.frames[caller].phase=30;
    return .ok(false);
}
fn Result<bool,errors::Error> advance_projected_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut Bank bank,ref mut State w,
    ref mut budget::State meter){
    let usize caller=w.used-1;
    let usize at=w.frames[caller].at;
    if(w.frames[caller].phase==91){
        var locals::Table active=locals::empty();
        discard names_into(bank,caller,ref mut active)?;
        if(!aggregates::advance(source,p,ref active,signatures,ref mut bank.aggregate,meter)?){return .ok(false);}
        let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
        if(plan.kind==0 || plan.tag!=0 || plan.record+1!=bank.calls[caller].record){
            return .err(errors::make(3,at));
        }
        let usize source_id=w.value-144;
        let usize ordinal=bank.aggregate.ordinal;
        bank.argument_copy=copies::begin(7,source_id,plan.record,ordinal,0,active.function,false,true,at,at);
        records::begin_projection(ref mut bank.record,plan.record,at);
        *s=bank.aggregate.look;
        w.frames[caller].jump=0;w.frames[caller].phase=92;
        return .ok(false);
    }
    var copies::State copy=bank.argument_copy;
    let bool done=records::advance_projection(p,ref mut bank.record,ref mut copy,meter)?;
    bank.argument_copy=copy;
    if(done){
        w.value=144+copies::prepared(ref copy)?;
        w.frames[caller].phase=90;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_aggregate_argument(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize frame=w.used-1;
    var locals::Table active=locals::empty();
    discard names_into(bank,frame,ref mut active)?;
    if(w.frames[frame].phase==74){
        if(!bank.argument_copy.done){
            discard copies::advance_clone(p,ref mut bank.argument_copy,meter)?;
            return .ok(false);
        }
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize id=copies::prepared(ref bank.argument_copy)?;
        let usize base=if(bank.argument_copy.mode==5){128}else{144};
        let usize at=bank.argument_copy.at;
        discard locals::declare(ref mut active,at,at,base+id,false)?;
        w.waiting=true;
        discard captured_argument(w,bank,ref active,base+id,false)?;
        w.frames[frame].phase=30;
        return .ok(false);
    }
    if(!aggregates::advance(source,p,ref active,signatures,ref mut bank.aggregate,meter)?){return .ok(false);}
    let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
    w.waiting=true;
    let calls::Frame call=bank.calls[frame];
    let usize depth=w.frames[frame].depth;
    w.frames[frame].phase=30;
    if(plan.kind==0 || depth>signatures.semantic_depth || plan.groups>signatures.semantic_depth-depth){return .ok(false);}
    let usize at=bank.aggregate.original.begin;
    if(plan.kind==9){
        if(bank.step_conditionals && !signatures.scalar_host_calls){w.frames[frame].phase=93;}
        return .ok(false);
    }
    if(plan.kind==6 && call.length!=0){
        let usize start=w.cell_used;
        bank.arrays[frame]=array_values::argument(at,depth,plan.groups,call.tag,call.length,start);
        *s=bank.aggregate.look;
        w.frames[frame].phase=70;
        w.waiting=false;
        return .ok(false);
    }
    if(plan.kind==8){return start_aggregate_argument_call(s,p,signatures,ref active,bank,w);}
    if(plan.kind==7){
        if(call.record==0){return .ok(false);}
        bank.record=records::declaration(plan.record,at,depth+plan.groups);
        *s=bank.aggregate.saved;
        w.frames[frame].jump=plan.groups;
        w.waiting=false;
        return take(w,s,123,75);
    }
    if(plan.kind==6){return .ok(false);}
    let usize register=active.registers[bank.aggregate.local];
    let bool array=plan.kind==4 && call.length!=0;
    if(!array && (plan.kind!=2 || call.record==0)){return .ok(false);}
    let usize base=if(array){128}else{144};
    let usize id=register-base;
    if(!array && bank.aggregate.mode==13){
        if(plan.tag!=0 || plan.record+1!=call.record){return .err(errors::make(3,at));}
        if(plan.record!=p.records.records[id] as usize){
            if(active.count>=64){return .err(errors::make(4,at));}
            bank.argument_copy=copies::begin(7,id,plan.record,bank.aggregate.ordinal,0,active.function,false,false,at,at);
            records::begin_projection(ref mut bank.record,plan.record,at);
            *s=bank.aggregate.look;
            w.frames[frame].phase=155;
            w.waiting=false;
            return .ok(false);
        }
    }
    let bool matches=if(array){
        id<p.arrays.count && p.arrays.elements[id]==call.tag && p.arrays.lengths[id]==call.length &&
            p.array_functions[id] as usize==active.function
    }else{
        id<p.records.count && p.records.records[id] as usize==call.record-1 && p.record_functions[id] as usize==active.function
    };
    if(!matches){return .ok(false);}
    let bool mutable=if(array){p.arrays.mutable[id]}else{p.records.mutable[id]};
    *s=bank.aggregate.look;
    if(!mutable){
        discard captured_argument(w,bank,ref active,register,call.prefix)?;
        return .ok(false);
    }
    if(active.count>=64){return .err(errors::make(4,at));}
    bank.argument_copy=if(array){array_owners::begin_copy(active.function,id,call.tag,call.length,false,at)}
        else{copies::begin(4,id,call.record-1,0,0,active.function,false,false,at,at)};
    w.frames[frame].phase=74;
    w.waiting=false;
    return .ok(false);
}

pub fn Result<record_values::Leaf,errors::Error> child_projection(ref aggregates::State probe){
    let aggregates::Plan plan=aggregates::prepared(probe)?;
    return .ok(record_values::Leaf{.ordinal=probe.ordinal,.tag=plan.tag,.record=plan.record});
}

fn Result<usize,errors::Error> advance_record_argument_field(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref locals::Table names,ref mut Bank bank,
    usize environment,ref mut budget::State meter){
    let u8 phase=bank.record.child_phase;
    let usize at=bank.record.fields.at;
    if(phase==4 || phase==5){
        var copies::State copy=bank.clone;
        let usize result=records::advance_child_slots(source,s,p,signatures,ref mut bank.record,ref mut copy,meter)?;
        bank.clone=copy;
        return .ok(result);
    }
    if(phase==3 && bank.aggregate.done){
        if(!budget::admit(meter,4096,at)?){return .ok(0);}
        let usize id=bank.clone.source;
        let record_values::Leaf part=child_projection(ref bank.aggregate)?;
        let lexer::State end=bank.aggregate.look;
        *s=end;
        let copies::State started=records::start_child_copy(s,p,ref mut bank.record,id,part)?;
        bank.clone=started;
        return .ok(0);
    }
    var locals::Table active=locals::empty();
    if(environment==34){active=locals::snapshot(names);}
    else{discard names_into(bank,environment,ref mut active)?;}
    if(phase==9 && bank.aggregate.done){
        if(!budget::admit(meter,4096,at)?){return .ok(0);}
        let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
        if(plan.kind==2){
            let usize id=active.registers[bank.aggregate.local]-144;
            if(id>=p.records.count || p.record_functions[id] as usize!=active.function){return .err(errors::make(3,at));}
            let lexer::State after_name=bank.aggregate.look;
            bank.clone.source=id;
            bank.aggregate=aggregates::child_projection(after_name,p.records.records[id] as usize,at,plan.groups);
            bank.record.child_phase=3;
        }else if(plan.kind==9 && bank.step_record_conditionals && !signatures.scalar_host_calls){
            bank.record.child_phase=12;
        }else{bank.record.child_phase=if(plan.kind==8){7}else if(plan.kind==7){10}else{6};}
        return .ok(0);
    }
    if(phase==3 || phase==7 || phase==9){
        discard aggregates::advance(source,p,ref active,signatures,ref mut bank.aggregate,meter)?;
        return .ok(0);
    }
    let usize id=records::advance_child_name(source,s,p,ref active,ref mut bank.record,meter)?;
    if(id<16){
        let lexer::State next=tokens::prepared(ref bank.record.member.scan)?;
        bank.clone.source=id;
        bank.aggregate=aggregates::child_projection(next,p.records.records[id] as usize,at,0);
    }else if(bank.record.child_phase==7){bank.aggregate=aggregates::begin(*s,8);}
    else if(bank.record.child_phase==9){
        let usize depth=bank.record.fields.depth+1;
        if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        bank.aggregate=aggregates::grouped_child(*s,depth);
    }
    return .ok(0);
}

fn Result<bool,errors::Error> start_record_argument_field_call(ref mut lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref locals::Table names,ref mut Bank bank,ref mut State w,
    usize environment,ref mut budget::State meter){
    let usize at=bank.record.fields.at;
    if(!budget::admit(meter,4096,at)?){return .ok(false);}
    let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
    if(plan.kind!=8){return .err(errors::make(3,s.begin));}
    let usize caller=w.used-1;
    if(w.used>=34){return .err(errors::make(4,at));}
    let usize target=bank.aggregate.target;
    let usize nominal=signatures.return_records[target] as usize-1;
    var locals::Table active=locals::empty();
    if(environment==34){active=locals::snapshot(names);}
    else{discard names_into(bank,environment,ref mut active)?;}
    let usize name_at=bank.aggregate.query.begin;
    let usize destination=record_results::destination(signatures,target,nominal,false,p,active.function,name_at)?;
    let lexer::State open=bank.aggregate.saved;
    *s=open;
    let usize groups=plan.groups;
    let usize depth=bank.record.fields.depth+1+if(groups==0){1}else{groups};
    if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
    let records::State fields=bank.record.fields;
    discard records::park(ref fields,ref mut bank.parked_records,w.record_nesting,groups)?;
    let usize next=w.used;
    let calls::State child=calls::begin(ref active,open,target,at,depth);
    save_call(w,bank,next,ref child);
    w.frames[next]=frame(depth,1,0);
    w.frames[next].slot=145+destination;w.frames[next].kind=46;w.frames[next].phase=30;
    w.frames[caller].phase=76;
    if(groups==0){w.record_structure+=1;}
    w.record_nesting+=1;w.used+=1;
    return .ok(false);
}

// A literal publishes its staged slots to the parent only after its suffix is complete.
pub fn Result<bool,errors::Error> start_record_field_literal(ref mut lexer::State s,
    ref mut Bank bank,ref mut State w,usize depth,usize at,usize environment){
    let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
    let lexer::State open=bank.aggregate.saved;
    bank.record=records::declaration(bank.aggregate.constructor_root,at,depth+plan.groups);
    let usize i=w.used-1;
    w.frames[i]=frame(depth+plan.groups,1,0);
    w.frames[i].environment=environment;
    w.frames[i].kind=123;
    w.frames[i].jump=plan.groups;
    *s=open;
    return take(w,s,123,75);
}

// Return lowering owns the suffix and consumes it after all fields are ready.
pub fn Result<bool,errors::Error> start_record_return_literal(ref mut lexer::State s,
    ref mut Bank bank,ref mut State w,usize depth,usize at){
    discard start_record_field_literal(s,bank,w,depth,at,34)?;
    w.frames[0].count=1;
    return .ok(false);
}

// A field operand can reenter the record cursor. Preserve the parent's
// initializer and staging slots until the operand returns.
fn Result<bool,errors::Error> advance_record_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref locals::Table names,ref mut Bank bank,ref mut State w,
    ref mut budget::State meter){
    let usize caller=w.used-1;
    let u8 phase=w.frames[caller].phase;
    let bool literal=w.frames[caller].kind==123;
    let usize environment=if(literal){w.frames[caller].environment}else{caller};
    if(phase==95){
        if(!projection(source,p,names,signatures,bank,environment,meter)?){return .ok(false);}
        if(w.frames[caller].count==2){
            w.frames[caller].phase=151;
            return .ok(false);
        }
        let lexer::State end=bank.aggregate.look;
        *s=end;
        w.value=16;
        w.used-=1;w.done=w.used==0;
        return .ok(w.done);
    }
    if(phase==76){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        w.record_nesting-=1;
        let usize groups=bank.parked_records.frames[w.record_nesting].groups as usize;
        if(groups==0){w.record_structure-=1;}
        let records::State restored=records::unpark(ref bank.parked_records,w.record_nesting,w.value);
        if(restored.request==3 && w.value==16){
            let usize[16] input=bank.record.fields.slots;
            let record_values::Leaf part=child_projection(ref bank.aggregate)?;
            bank.record.fields=restored;
            let copies::State started=records::start_literal_copy(s,p,ref mut bank.record,part,input)?;
            bank.clone=started;
            w.frames[caller].phase=75;
            return .ok(false);
        }
        if(restored.request==3){
            let usize id=w.value-144;
            bank.clone.source=id;
            bank.aggregate=aggregates::child_projection(*s,p.records.records[id] as usize,restored.at,groups);
            bank.record.child_phase=3;
            bank.record.child_owned=true;
        }
        bank.record.fields=restored;
        w.frames[caller].phase=75;
        return .ok(false);
    }
    if(phase==75){
        if(bank.record.fields.request==3){
            if(bank.record.child_phase==7 && bank.aggregate.done){
                return start_record_argument_field_call(s,p,signatures,names,bank,w,environment,meter);
            }
            if(bank.record.child_phase==10){
                let usize at=bank.record.fields.at;
                if(!budget::admit(meter,4096,at)?){return .ok(false);}
                if(w.used>=34){return .err(errors::make(4,at));}
                let records::State fields=bank.record.fields;
                let usize groups=bank.aggregate.result.groups;
                discard records::park(ref fields,ref mut bank.parked_records,w.record_nesting,groups)?;
                w.frames[caller].phase=76;
                w.record_nesting+=1;w.used+=1;
                return start_record_field_literal(s,bank,w,fields.depth+1,at,environment);
            }
            discard advance_record_argument_field(source,s,p,signatures,names,bank,environment,meter)?;
            if(bank.record.child_phase==6){
                bank.record.child_phase=0;
                w.waiting=true;
                w.request=4;
            }else if(bank.record.child_phase==12){
                w.waiting=true;
                w.request=5;
            }
            return .ok(false);
        }
        if(records::advance_fields(source,s,p,signatures,ref mut bank.record,meter)?){
            w.frames[caller].phase=77;
        }else if(bank.record.fields.request==2){
            if(w.used>=34){return .err(errors::make(4,s.begin));}
            let records::State fields=bank.record.fields;
            discard records::park(ref fields,ref mut bank.parked_records,w.record_nesting,0)?;
            let usize depth=bank.record.fields.depth+2;
            let u8 tag=bank.record.fields.tag;
            let usize next=w.used;
            w.frames[next]=frame(depth,1,tag);
            w.frames[next].environment=environment;
            w.frames[caller].phase=76;
            w.record_nesting+=1;
            w.record_structure+=1;
            w.used+=1;
        }
        return .ok(false);
    }
    if(phase==77){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(literal){
            if(w.frames[caller].count==1){
                w.value=16;
                w.used=0;
                w.done=true;
                return .ok(true);
            }
            bank.aggregate=aggregates::child_projection(*s,bank.record.fields.root,bank.record.fields.at,w.frames[caller].jump);
            w.frames[caller].phase=95;
            return .ok(false);
        }
        if(bank.step_record_conditionals){
            bank.aggregate=aggregates::child_projection(*s,bank.record.fields.root,bank.record.fields.at,w.frames[caller].jump);
            w.frames[caller].phase=154;
            return .ok(false);
        }
        if(w.frames[caller].jump!=0){
            w.frames[caller].jump-=1;
            return take(w,s,41,77);
        }
        let usize root=bank.record.fields.root;
        let usize at=bank.record.fields.at;
        let calls::Frame call=bank.calls[caller];
        if(root+1!=call.record || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
        if(call.names_count>=64){return .err(errors::make(4,at));}
        bank.argument_copy=copies::begin(2,16,root,0,0,call.names_function,false,false,at,at);
        w.frames[caller].phase=78;
        return .ok(false);
    }
    if(!bank.argument_copy.done){
        if(bank.argument_copy.request==1 && bank.argument_copy.record!=bank.record.fields.root){
            var copies::State copy=bank.argument_copy;
            discard records::advance_projection_request(p,ref mut bank.record,ref mut copy,meter)?;
            bank.argument_copy=copy;
            return .ok(false);
        }
        let usize[16] input=bank.record.fields.slots;
        var usize[1] unused=[0];
        discard copies::advance(p,ref input,ref mut unused,ref mut bank.argument_copy,meter)?;
        if(bank.argument_copy.request==1 && bank.argument_copy.record==bank.record.fields.root){
            let usize count=records::prepared(ref bank.record.fields)?;
            discard copies::resume(ref mut bank.argument_copy,count)?;
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let usize at=bank.record.fields.at;
    let usize id=copies::prepared(ref bank.argument_copy)?;
    var locals::Table active=locals::empty();
    discard names_into(bank,caller,ref mut active)?;
    discard locals::declare(ref mut active,at,at,144+id,false)?;
    w.waiting=true;w.request=3;
    discard captured_argument(w,bank,ref active,144+id,false)?;
    w.frames[caller].phase=30;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_byte_view_argument(ref lexer::State s,ref mut ir::Program p,
    ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize caller=w.used-1;
    let u8 phase=w.frames[caller].phase;
    var locals::Table active=locals::empty();
    discard names_into(bank,caller,ref mut active)?;
    if(phase==87){
        let calls::Frame call=bank.calls[caller];
        let usize first=caller*8;
        if(!reference_results::call_step(p,signatures,ref active,ref w.arguments[first..first+call.arity],
            ref mut bank.slice.bytes,meter)?){return .ok(false);}
        w.value=byte_results::prepared(ref bank.slice.bytes)?;
        w.used-=1;
        w.done=w.used==0;
        return .ok(false);
    }
    if(phase==88){
        if(!byte_results::publish_advance(p,signatures,ref mut active,ref mut bank.slice.bytes,meter)?){
            save_environment(bank,caller,ref active);
            return .ok(false);
        }
        let usize at=w.frames[caller].left;
        let usize value=w.frames[caller].at;
        discard locals::declare(ref mut active,at,at,value,false)?;
    }else{
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize parent=bank.slice.endpoints.parent;
        let usize at=bank.slice.endpoints.at;
        let usize site=views::range(p,parent,bank.slice.endpoints.lo,bank.slice.endpoints.hi,at)?;
        discard views::close(p,parent,at)?;
        // The child retains its own descriptor. Keep the selected owner and
        // replace the closed parent so lexical cleanup cannot close it again.
        let usize row=active.count-1;
        active.registers[row]=192+site;
        w.frames[caller].at=192+site;
    }
    let usize value=w.frames[caller].at;
    save_environment(bank,caller,ref active);
    if(s.kind==91){
        slice_args::begin_byte_range(ref mut bank.slice,*s,value-192);
        w.frames[caller].phase=80;
    }else{
        if(s.kind!=44 && s.kind!=41){return .err(errors::make(3,w.frames[caller].left));}
        w.waiting=true;w.request=3;
        discard captured_argument(w,bank,ref active,value,false)?;
        w.frames[caller].phase=30;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_slice_argument(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize caller=w.used-1;
    let u8 phase=w.frames[caller].phase;
    if(phase==81){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let slice_args::Parked saved=bank.parked_slices[caller];
        slice_args::unpark(ref mut bank.slice,saved,*s,w.value);
        w.frames[caller].phase=80;
        return .ok(false);
    }
    if(phase==80){
        discard endpoints::advance(source,s,p,ref mut bank.slice.endpoints,meter)?;
        let u8 request=bank.slice.endpoints.request;
        if(request==1){
            if(w.used>=34){return .err(errors::make(4,s.begin));}
            let slice_args::Parked saved=slice_args::park(ref bank.slice);
            bank.parked_slices[caller]=saved;
            let usize next=w.used;
            let usize depth=w.frames[caller].depth+1;
            w.frames[next]=frame(depth,1,12);
            w.frames[next].environment=caller;
            w.frames[caller].phase=81;
            w.used+=1;
        }else if(request==2){
            if(bank.slice.endpoints.mode==4){
                w.frames[caller].phase=89;
            }else{
                slice_args::acquisition(ref mut bank.slice,*s);
                w.frames[caller].phase=82;
            }
        }
        return .ok(false);
    }
    var locals::Table active=locals::empty();
    discard names_into(bank,caller,ref mut active)?;
    if(phase==85){
        let calls::Frame call=bank.calls[caller];
        let usize first=caller*8;
        if(!result_calls::finish_step(p,ref active,signatures,ref w.arguments[first..first+call.arity],
            ref mut bank.slice.dependency,meter)?){return .ok(false);}
        w.value=dependencies::prepared(ref bank.slice.dependency)?;
        w.used-=1;
        w.done=w.used==0;
        return .ok(false);
    }
    if(phase==86){
        if(!dependencies::publish_advance(p,ref mut active,ref mut bank.slice.dependency,meter)?){
            save_environment(bank,caller,ref active);
            return .ok(false);
        }
        let usize at=w.frames[caller].left;
        let bool exclusive=(w.frames[caller].operation&128)!=0;
        let usize value=w.frames[caller].at;
        discard locals::declare(ref mut active,at,at,value,exclusive)?;
        if(s.kind==91){
            save_environment(bank,caller,ref active);
            slice_args::begin_range(ref mut bank.slice,*s,16,value-160,exclusive,at);
            w.frames[caller].phase=80;
        }else{
            return finish_native_slice(w,bank,ref active,value,s.begin);
        }
        return .ok(false);
    }
    if(phase==84){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        if(s.kind!=91 && s.kind!=44 && s.kind!=41){return .err(errors::make(3,s.begin));}
        let usize at=w.frames[caller].left;
        let bool exclusive=(w.frames[caller].operation&128)!=0;
        let usize value=w.value;
        if(value>=192){
            bank.slice.bytes=byte_results::publish_begin(value-192,at);
            w.frames[caller].at=value;
            w.frames[caller].phase=88;
            return .ok(false);
        }
        if(value>=160){
            bank.slice.dependency=dependencies::publish_begin(value,at);
            w.frames[caller].at=value;
            w.frames[caller].phase=86;
            return .ok(false);
        }
        discard locals::declare(ref mut active,at,at,value,exclusive)?;
        save_environment(bank,caller,ref active);
        slice_args::begin_range(ref mut bank.slice,*s,value-128,16,exclusive,at);
        w.frames[caller].phase=80;
        return .ok(false);
    }
    if(phase==83){
        if(!routes::advance(source,ref active,signatures,ref mut bank.route,meter)?){return .ok(false);}
        let usize target=bank.route.target;
        if(bank.route.local!=64 || target>=signatures.count){return .err(errors::make(3,bank.route.start.begin));}
        let bool generic=reference_calls::result(signatures,target);
        let usize at=bank.slice.original.begin;
        let usize depth=w.frames[caller].depth+if(generic){0}else{1};
        if(w.used>=34 || depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        let u8 encoded=bank.slice.encoded;
        let u8 returned=signatures.return_slice_elements[target];
        if(returned!=0 && returned!=encoded){return .err(errors::make(3,bank.route.start.begin));}
        let usize destination=if(generic){240}else if(returned!=0){176}else{array_results::destination(signatures,target,encoded&127,
            signatures.return_lengths[target],(encoded&128)!=0,p,active.function,at)?};
        let usize zero=if(returned!=0 && !generic){ir::integer(p,0,12,at)?}else{0};
        let lexer::State open=bank.slice.look;
        var calls::State child=calls::begin(ref active,open,target,at,depth);
        let usize next=w.used;
        save_call(w,bank,next,ref child);
        w.frames[next]=frame(depth,1,0);
        w.frames[next].slot=destination+1;w.frames[next].kind=46;w.frames[next].phase=30;w.frames[next].jump=zero;
        w.frames[caller].left=at;w.frames[caller].operation=encoded;w.frames[caller].phase=84;
        *s=open;w.used+=1;
        return .ok(false);
    }
    if(phase==79){
        let bool strict=bank.step_record_conditionals;
        let bool image=strict && reference_calls::parameter(signatures,bank.calls[caller].parameter);
        if(!slice_args::advance_source(source,s,p,ref mut active,ref mut bank.slice,image,strict,meter)?){return .ok(false);}
        if(bank.slice.phase==8){
            let Frame parent=current(w);
            w.frames[caller].left=bank.slice.original.begin;
            discard push_static_view(w,parent,caller,s.begin,parent.depth,152)?;
            w.frames[caller+1].environment=caller;
            return .ok(false);
        }
        if(bank.slice.phase==5){
            w.frames[caller].phase=80;
            return .ok(false);
        }
        if(bank.slice.phase==7){
            let usize depth=w.frames[caller].depth;
            bank.route=routes::known_call(bank.slice.name,bank.slice.look,depth);
            w.frames[caller].phase=83;
            return .ok(false);
        }
        if(bank.slice.phase==6){
            let usize depth=w.frames[caller].depth;
            let usize at=bank.slice.original.begin;
            if(depth>signatures.semantic_depth){return .err(errors::make(4,at));}
            let u8 encoded=bank.slice.encoded;
            let usize start=w.cell_used;
            bank.arrays[caller]=array_values::temporary(at,depth,encoded,start);
            w.frames[caller].phase=70;
            return .ok(false);
        }
    }else if(!slices::advance(source,s,p,ref mut active,ref mut bank.slice.capture,meter)?){return .ok(false);}
    let usize value=bank.slice.capture.value;
    return finish_native_slice(w,bank,ref active,value,s.begin);
}

fn Result<bool,errors::Error> finish_native_slice(ref mut State w,ref mut Bank bank,
    ref locals::Table active,usize value,usize offset){
    let usize caller=w.used-1;
    if(w.frames[caller].kind==41){
        if(value==0){return .err(errors::make(3,offset));}
        save_environment(bank,caller,active);
        w.value=value;
        w.used=0;
        w.done=true;
        return .ok(true);
    }
    w.frames[caller].phase=30;
    w.waiting=true;w.request=3;
    if(value!=0){discard captured_argument(w,bank,active,value,false)?;}
    return .ok(false);
}

fn Result<bool,errors::Error> take(ref mut State w,ref lexer::State s,u8 kind,u8 phase){
    if(s.kind!=kind){return .err(errors::make(2,s.begin));}
    let usize i=w.used-1;w.frames[i].phase=phase;w.token=tokens::begin(*s);w.lexing=true;return .ok(false);
}
fn u8 precedence(u8 kind) {
    if (kind == 133) { return 1; }
    if (kind == 132) { return 2; }
    if (kind == 124) { return 3; }
    if (kind == 94) { return 4; }
    if (kind == 38) { return 5; }
    if (kind == 128 || kind == 129) { return 6; }
    if (kind == 60 || kind == 62 || kind == 130 || kind == 131) { return 7; }
    if (kind == 134 || kind == 135) { return 8; }
    if (kind == 43 || kind == 45) { return 9; }
    if (kind == 42 || kind == 47 || kind == 37) { return 10; }
    return 0;
}
fn u8 opcode(u8 kind) {
    if (kind == 134) { return 31; }
    if (kind == 135) { return 32; }
    if (kind == 38) { return 28; }
    if (kind == 94) { return 29; }
    if (kind == 124) { return 30; }
    if (kind == 128) { return 11; }
    if (kind == 129) { return 12; }
    if (kind == 60) { return 13; }
    if (kind == 130) { return 14; }
    if (kind == 62) { return 15; }
    if (kind == 131) { return 16; }
    if (kind == 43) { return 2; }
    if (kind == 45) { return 3; }
    if (kind == 42) { return 4; }
    if (kind == 47) { return 5; }
    return 6;
}

// A captured dispatch restores at most 64 lexical rows within the 4096-unit
// conservative stage bound, including a single child advance.
fn Result<bool,errors::Error> projection(ref u8[] source,ref ir::Program p,ref locals::Table names,
    ref functions::Table signatures,ref mut Bank bank,usize environment,ref mut budget::State meter){
    if(environment==34){return aggregates::advance(source,p,names,signatures,ref mut bank.aggregate,meter);}
    var locals::Table active=locals::empty();let usize copied=names_into(bank,environment,ref mut active)?;
    return aggregates::advance(source,p,ref active,signatures,ref mut bank.aggregate,meter);
}
fn void request(ref mut State w,usize caller){w.frames[caller].phase=1;w.waiting=true;w.request=1;}
pub fn Result<bool,errors::Error> advance(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0){return .ok(false);}
    let u8 phase=current(w).phase;
    if(phase==73 || phase==74){return advance_aggregate_argument(source,s,p,signatures,bank,w,meter);}
    if(w.waiting){return .ok(false);}
    if(w.lexing){switch(tokens::advance(source,ref mut w.token,meter)){
        case .err(e):{*s=tokens::observed(ref w.token);return .err(e);}
        case .ok(done):{if(done){*s=tokens::prepared(ref w.token)?;w.lexing=false;}return .ok(false);}};}
    let usize caller=w.used-1;
    if((phase>=75 && phase<=78) || phase==95){return advance_record_argument(source,s,p,signatures,names,bank,w,meter);}
    if(phase>=79 && phase<=86){return advance_slice_argument(source,s,p,signatures,bank,w,meter);}
    if(phase>=87 && phase<=89){return advance_byte_view_argument(s,p,signatures,bank,w,meter);}
    if(phase==90){return finish_aggregate_argument_call(s,p,bank,w,meter);}
    if(phase==91 || phase==92){return advance_projected_argument(source,s,p,signatures,bank,w,meter);}
    if(phase>=108 && phase<=128){return advance_static_projection(source,s,p,names,signatures,bank,w,meter);}
    if(phase>=129 && phase<=146){return advance_static_atom(source,s,p,names,signatures,bank,w,meter);}
    if(phase>=147 && phase<=151 || phase==153){return advance_aggregate_projection(source,s,p,names,signatures,bank,w,meter);}
    if(phase==152){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let usize encoded=w.value;
        let usize at=w.frames[caller].left;
        let bool owned=encoded>=224;
        let usize value=encoded-if(owned){32}else{0};
        if(value<192 || value>=208 || (s.kind!=44 && s.kind!=41)){return .err(errors::make(3,at));}
        var locals::Table active=locals::empty();
        discard names_into(bank,caller,ref mut active)?;
        if(owned && signatures.reference_returns){
            bank.slice.bytes=byte_results::publish_begin(value-192,at);
            w.frames[caller].at=value;
            w.frames[caller].phase=88;
            return .ok(false);
        }
        if(owned){discard locals::declare(ref mut active,at,at,value,false)?;}
        return finish_native_slice(w,bank,ref active,value,s.begin);
    }
    if(phase==154){
        if(projection(source,p,names,signatures,bank,caller,meter)?){w.frames[caller].phase=156;}
        return .ok(false);
    }
    if(phase==156){
        if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
        let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
        let usize at=bank.record.fields.at;
        let calls::Frame call=bank.calls[caller];
        let lexer::State end=bank.aggregate.look;
        if(plan.tag!=0 || plan.record+1!=call.record || (end.kind!=44 && end.kind!=41)){return .err(errors::make(3,at));}
        if(call.names_count>=64){return .err(errors::make(4,at));}
        bank.argument_copy=copies::begin(2,16,plan.record,bank.aggregate.ordinal,0,call.names_function,false,false,at,at);
        records::begin_projection(ref mut bank.record,plan.record,at);
        *s=end;
        w.frames[caller].phase=78;
        return .ok(false);
    }
    if(phase==155){
        var copies::State copy=bank.argument_copy;
        let bool done=records::advance_projection(p,ref mut bank.record,ref mut copy,meter)?;
        bank.argument_copy=copy;
        if(done){w.frames[caller].phase=74;}
        return .ok(false);
    }
    if(phase>=157 && phase<=165){return advance_static_equal(s,p,names,bank,w,meter);}
    if(phase>=166 && phase<=189){return advance_utf8(source,s,p,names,signatures,bank,w,meter);}
    return advance_operand(source,s,p,names,signatures,bank,w,meter,caller);
}

// Record frames can be advanced from another constructor's lowering step.
// Keep the Pratt and captured CALL temporaries off that native stack.
fn Result<bool,errors::Error> advance_operand(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter,
    usize caller){
    if(w.frames[caller].phase==60){let bool done=probes::advance(source,ref mut bank.probe,meter)?;
        if(done){w.frames[caller].context=probes::prepared(ref bank.probe)?;let usize depth=w.frames[caller].depth;bank.route=routes::begin(*s,depth);
            bank.route.native_projection=bank.step_record_conditionals;w.frames[caller].phase=61;}return .ok(false);}
    if(w.frames[caller].phase==61){let usize environment=w.frames[caller].environment;var bool done=false;
        if(environment==34){done=routes::advance(source,names,signatures,ref mut bank.route,meter)?;}
        else{var locals::Table active=locals::empty();let usize copied=names_into(bank,environment,ref mut active)?;
            done=routes::advance(source,ref active,signatures,ref mut bank.route,meter)?;}
        if(done){if(bank.route.lane==0 && s.kind==40){bank.syntax=syntax::begin(*s,1);w.frames[caller].phase=62;}
            else if(bank.route.lane==15){bank.aggregate=aggregates::begin(*s,1);w.frames[caller].phase=63;}
            else if(bank.route.lane==0 && s.kind==91){bank.aggregate=aggregates::begin(*s,3);w.frames[caller].phase=65;}else{request(w,caller);}}return .ok(false);}
    if(w.frames[caller].phase==62){let bool done=syntax::advance(source,ref mut bank.syntax,meter)?;
        if(done){if(syntax::prepared(ref bank.syntax)?){bank.route.lane=5;request(w,caller);}
            else{bank.aggregate=aggregates::begin(*s,1);w.frames[caller].phase=63;}}return .ok(false);}
    if(w.frames[caller].phase>=63 && w.frames[caller].phase<=66){let usize environment=w.frames[caller].environment;
        let bool done=projection(source,p,names,signatures,bank,environment,meter)?;if(!done){return .ok(false);}
        let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;let u8 phase=w.frames[caller].phase;
        if(phase==63){if(plan.kind!=0 && plan.tag!=0){bank.route.lane=6;request(w,caller);}
            else{bank.aggregate=aggregates::begin(*s,2);w.frames[caller].phase=64;}}
        else if(phase==64){if(plan.kind>1 && (plan.suffix==91 || plan.suffix==46)){bank.route.lane=7;request(w,caller);}
            else{bank.aggregate=aggregates::begin(*s,3);w.frames[caller].phase=65;}}
        else if(phase==65){if(plan.suffix==91 || plan.suffix==46){bank.route.lane=8;request(w,caller);}
            else if(s.kind==91){bank.route.lane=10;request(w,caller);}
            else if(signatures.literals.enabled){bank.aggregate=aggregates::begin(*s,4);w.frames[caller].phase=66;}
            else{bank.route.lane=1;request(w,caller);}}
        else{bank.route.lane=if(plan.kind!=0){9}else{1};request(w,caller);}return .ok(false);}

    if(w.frames[caller].phase==71){let bool done=aggregates::advance_syntax(source,names,ref mut bank.aggregate,meter)?;
        if(done){let bool repeated=bank.aggregate.result.kind!=0;bank.arrays[caller].repeated=repeated;w.frames[caller].phase=70;}return .ok(false);}
    if(w.frames[caller].phase==72){let usize value=w.value;bank.arrays[caller].value=value;bank.arrays[caller].request=0;w.frames[caller].phase=70;return .ok(false);}
    if(w.frames[caller].phase==70){var array_values::Frame a=bank.arrays[caller];
        let usize environment=if(!a.tail && !a.terminated && (a.argument_length!=0 || a.borrowed)){caller}else{w.frames[caller].environment};
        var locals::Table active=locals::empty();
        if(environment==34){active=locals::snapshot(names);}else{let usize copied=names_into(bank,environment,ref mut active)?;}
        let bool done=array_values::advance_limited(source,s,p,ref active,ref mut a,ref mut bank.cells,ref mut w.cell_used,meter,signatures.semantic_depth)?;
        if(done){
            if(a.terminated || a.tail){w.value=a.value;w.used=0;w.done=true;return .ok(true);}
            if(a.predicate){
                w.frames[caller].slot=a.value;
                w.frames[caller].target=1;
                w.frames[caller].phase=171;
            }else if(a.borrowed){
                discard locals::declare(ref mut active,a.at,a.at,a.value,a.mutable)?;
                save_environment(bank,caller,ref active);
                slice_args::begin_range(ref mut bank.slice,*s,a.id,16,a.mutable,a.at);
                w.frames[caller].phase=80;
            }else if(a.argument_length!=0){
                discard locals::declare(ref mut active,a.at,a.at,a.value,false)?;
                w.waiting=true;w.request=3;
                discard captured_argument(w,bank,ref active,a.value,false)?;
                w.frames[caller].phase=30;
            }else{w.frames[caller].left=a.value;w.frames[caller].phase=13;}
        }
        else if(a.request==1){a.request=0;w.token=tokens::begin(*s);w.lexing=true;}
        else if(a.request==4){a.request=0;bank.aggregate=aggregates::begin(*s,5);w.frames[caller].phase=71;}
        else if(a.request==3){a.request=0;let usize hidden=locals::declare(ref mut active,a.at,a.at,128+a.id,false)?;save_environment(bank,caller,ref active);}
        else if(a.request==2){if(w.used>=34){return .err(errors::make(4,s.begin));}let usize next=w.used;
            w.frames[next]=frame(a.child_depth,1,a.expected);w.frames[next].environment=if(a.owned && a.phase==26){caller}else{environment};
            w.frames[caller].phase=72;w.used+=1;}
        bank.arrays[caller]=a;return .ok(false);}
    if(w.frames[caller].phase==50){let usize environment=w.frames[caller].environment;var bool done=false;
        if(environment==34){done=tails::advance(source,s,p,names,ref mut bank.tail,meter)?;}
        else{var locals::Table active=locals::empty();let usize copied=names_into(bank,environment,ref mut active)?;
            done=tails::advance(source,s,p,ref active,ref mut bank.tail,meter)?;}
        if(done){w.value=tails::prepared(ref bank.tail)?;w.frames[caller].phase=1;}return .ok(false);}
    if(w.frames[caller].phase==30){var calls::State active=calls::empty();let usize loaded=load_call(w,bank,caller,ref mut active)?;
        let usize slot=w.frames[caller].slot;
        let bool done=if(slot==0){calls::advance(source,s,p,signatures,ref mut active,meter)?}
            else{aggregate_calls::advance(source,s,p,signatures,slot-1,ref mut active,meter)?};
        save_call(w,bank,caller,ref active);
        if(done){
            w.frames[caller].left=calls::prepared(ref active)?;
            let u8 kind=w.frames[caller].kind;
            w.frames[caller].phase=if(slot==0){13}else if(kind==46){34}else if(kind==125){94}else{33};
        }
        else if(active.request==1){if(w.used>=34){return .err(errors::make(4,s.begin));}
            let usize depth=w.frames[caller].depth+1;let u8 tag=active.tag;let usize next=w.used;
            w.frames[caller].phase=31;w.frames[next]=frame(depth,1,tag);w.frames[next].environment=caller;w.used+=1;
        }else if(active.request==3 && slot==241){
            bank.slice.bytes=byte_results::call_begin(active.outer,active.names.count,active.target,active.at);
            w.frames[caller].phase=87;
        }else if(active.request==3 && slot==177){
            bank.slice.dependency=dependencies::finish_begin(active.outer,active.names.count,
                active.target,w.frames[caller].jump,active.at);
            w.frames[caller].phase=85;
        }else if(active.request==2){
            w.waiting=true;w.request=3;
            if(active.sliced && active.parameter<128){
                bank.slice=slice_args::begin(*s,signatures.param_slice_elements[active.parameter]);
                w.frames[caller].phase=79;
                w.waiting=false;
            }else if(!active.sliced && (s.kind==2 || s.kind==40 || (active.length!=0 && s.kind==91) || s.kind==5)){
                bank.aggregate=aggregates::begin(*s,if(active.record==0){7}else if(bank.step_record_conditionals){13}else{8});
                w.frames[caller].phase=73;
                w.waiting=false;
            }
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let usize i=w.used-1;let Frame f=current(w);let usize value=w.value;w.visits+=1;
    if(f.phase==0){
        // Keep the native primary preflight order at the default ceiling.
        let usize limit=signatures.semantic_depth;
        if(f.depth>limit && (f.minimum!=0 || limit<32)){return .err(errors::make(4,s.begin));}
        bank.probe=probes::begin(*s,f.expected,f.minimum==0);w.frames[i].phase=60;return .ok(false);}
    if(f.phase==1){w.frames[i].left=value;w.frames[i].phase=2;return .ok(false);}
    if(f.phase==2){if(f.minimum==0 || precedence(s.kind)<f.minimum){w.value=f.left;w.used-=1;w.done=w.used==0;return .ok(w.done);}
        w.frames[i].kind=s.kind;w.frames[i].operation=opcode(s.kind);w.frames[i].at=s.begin;
        w.frames[i].phase=3;w.token=tokens::begin(*s);w.lexing=true;return .ok(false);}
    if(f.phase==3){let bool logical=f.kind==132 || f.kind==133;
        if(logical){if(p.types[f.left]!=2){return .err(errors::make(3,f.at));}
            let usize slot=ir::slot(p,2,f.at)?;let usize initial=ir::raw(p,18,slot,f.left,0,f.at)?;
            let usize jump=ir::raw(p,if(f.kind==132){20}else{21},0,f.left,0,f.at)?;
            w.frames[i].slot=slot;w.frames[i].jump=jump;}
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;let u8 expected=if(logical){f.expected}else{p.types[f.left]};
        w.frames[i].phase=4;w.frames[next]=frame(f.depth+1,precedence(f.kind)+1,expected);w.frames[next].environment=f.environment;w.used+=1;return .ok(false);}
    if(f.phase==4){var usize result=0;
        if(f.kind==132 || f.kind==133){if(p.types[value]!=2){return .err(errors::make(3,f.at));}
            let usize stored=ir::raw(p,18,f.slot,value,0,f.at)?;let usize target=p.count;
            let usize patched=ir::patch(p,f.jump,target,f.at)?;result=ir::emit(p,17,f.slot,0,f.at)?;
        }else{
            if(!types::scalar(p.types[f.left]) || p.types[f.left]!=p.types[value] ||
                ((f.operation<11 || f.operation>12) && !types::integer(p.types[f.left]))){return .err(errors::make(3,f.at));}
            result=ir::emit(p,f.operation,f.left,value,f.at)?;
        }w.frames[i].left=result;w.frames[i].phase=2;return .ok(false);}
    if(f.phase==10){return take(w,s,40,11);}
    if(f.phase==11){if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;w.frames[i].phase=12;w.frames[next]=frame(f.depth+1,1,f.context);w.frames[next].environment=f.environment;w.used+=1;return .ok(false);}
    if(f.phase==12){w.frames[i].left=value;return take(w,s,41,13);}
    if(f.phase==13){w.value=f.left;w.frames[i].phase=1;w.waiting=true;w.request=2;return .ok(false);}
    if(f.phase>=96 && f.phase<=101){return advance_native_projection(source,s,p,w,f,i);}
    if(f.phase>=102 && f.phase<=107){return advance_tagged_primary(source,s,p,w,f,i);}
    if(f.phase==20){return take(w,s,s.kind,21);}
    if(f.phase==21){return take(w,s,40,22);}
    if(f.phase==22){if(s.kind==41){w.frames[i].phase=27;return .ok(false);}
        if(f.count>=8){return .err(errors::make(4,s.begin));}
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;let u8 tag=if(f.count<f.arity){w.parameters[i*8+f.count]}else{0};
        w.frames[i].phase=23;w.frames[next]=frame(f.depth+1,1,tag);w.frames[next].environment=f.environment;w.used+=1;return .ok(false);}
    if(f.phase==23){
        if(f.count>=f.arity){return .err(errors::make(3,f.operand_at));}
        let u8 expected=w.parameters[i*8+f.count];let u8 actual=p.types[value];
        if(actual!=expected){
            if(signatures.context.modules==0 && types::scalar(expected) && types::scalar(actual)){
                return .err(errors::argument_type(f.operand_at,expected,actual,signatures.param_begins[f.target*8+f.count]));
            }
            return .err(errors::make(3,f.operand_at));
        }
        w.arguments[i*8+f.count]=value;w.frames[i].count=f.count+1;w.frames[i].phase=24;return .ok(false);}
    if(f.phase==24){if(s.kind==41){w.frames[i].phase=27;return .ok(false);}return take(w,s,44,25);}
    if(f.phase==25){if(s.kind==41){return .err(errors::make(2,s.begin));}w.frames[i].phase=22;return .ok(false);}
    if(f.phase==27){if(f.count!=f.arity){return .err(errors::make(3,f.operand_at));}return take(w,s,41,28);}
    if(f.phase==28){let usize result=ir::call(p,f.target,ref w.arguments[i*8..i*8+f.count],f.operand_at)?;
        w.frames[i].left=result;w.frames[i].phase=29;return .ok(false);}
    if(f.phase==29){w.value=f.left;w.frames[i].phase=1;w.waiting=true;w.request=2;return .ok(false);}
    if(f.phase==31){var calls::State active=calls::empty();let usize loaded=load_call(w,bank,i,ref mut active)?;let usize accepted=calls::resume(ref mut active,1,value)?;save_call(w,bank,i,ref active);w.frames[i].phase=30;return .ok(false);}
    if(f.phase==32){return take(w,s,s.kind,30);}
    if(f.phase==33){
        if(f.count==0){return take(w,s,59,34);}
        w.frames[i].count=f.count-1;return take(w,s,41,33);
    }
    if(f.phase==34){w.value=f.left;w.used-=1;w.done=w.used==0;return .ok(w.done);}
    if(f.phase==94){
        if(f.jump!=0){w.frames[i].jump=f.jump-1;return take(w,s,41,94);}
        if(s.kind!=125){return .err(errors::make(2,s.begin));}
        w.value=f.left;w.used=0;w.done=true;return .ok(true);
    }
    if(f.phase==40){if(f.kind==45 && types::unsigned(f.context)){return .err(errors::make(3,f.operand_at));}
        return take(w,s,f.kind,41);}
    if(f.phase==41){if(f.kind==45 && s.kind==1){
            if(s.min_magnitude){if(f.context!=9){return .err(errors::make(3,f.operand_at));}return take(w,s,1,44);}
            if(s.value==2147483648 && f.context!=9){return take(w,s,1,45);}}
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;w.frames[i].phase=42;w.frames[next]=frame(f.depth+1,0,f.context);w.frames[next].environment=f.environment;w.used+=1;return .ok(false);}
    if(f.phase==42){if((f.kind==45 && !types::signed(p.types[value])) || (f.kind==126 && !types::integer(p.types[value])) ||
            (f.kind==33 && p.types[value]!=2)){return .err(errors::make(3,f.operand_at));}
        w.frames[i].left=value;w.frames[i].phase=43;return .ok(false);}
    if(f.phase==43){let usize result=ir::emit(p,if(f.kind==45){7}else if(f.kind==126){27}else{10},f.left,0,f.operand_at)?;
        w.frames[i].left=result;w.frames[i].phase=13;return .ok(false);}
    if(f.phase==44 || f.phase==45){let usize result=if(f.phase==44){ir::integer(p,-9223372036854775808,9,f.operand_at)?}else{ir::literal(p,-2147483648,f.operand_at)?};
        w.frames[i].left=result;w.frames[i].phase=13;return .ok(false);}
    return .err(errors::make(5,s.begin));
}

fn Result<bool,errors::Error> advance_native_projection(ref u8[] source,ref lexer::State s,ref mut ir::Program p,
    ref mut State w,Frame f,usize i){
    if(f.phase==96){
        if(s.kind!=46 && s.kind!=91){return .err(errors::make(3,s.begin));}
        return take(w,s,s.kind,if(s.kind==46){97}else{98});
    }
    if(f.phase==97){
        if(s.kind!=2 || !lexer::equal(source[s.begin..s.end],b"len")){return .err(errors::make(3,s.begin));}
        return take(w,s,2,101);
    }
    if(f.phase==98){
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;
        let usize depth=f.depth+if(f.kind==126){f.arity}else{0};
        w.frames[next]=frame(depth+1,1,12);
        w.frames[next].environment=if(f.kind==126){i}else{f.environment};
        w.frames[i].phase=99;
        w.used+=1;
        return .ok(false);
    }
    let usize at=f.operand_at;
    if(f.phase==99){
        let usize index=w.value;
        if(p.types[index]!=12){return .err(errors::make(3,at));}
        w.frames[i].left=index;
        return take(w,s,93,100);
    }
    let usize encoded=f.slot;
    w.frames[i].left=if(f.phase==101){
        if(encoded>=160){ir::slice_length(p,encoded-160,at)?}else{array_owners::length_value(p,encoded-128,at)?}
    }else{
        if(encoded>=160){ir::slice_read(p,encoded-160,f.left,at)?}else{ir::array_read(p,encoded-128,f.left,at)?}
    };
    if(f.kind==126){discard ir::array_drop(p,encoded-128,at)?;}
    w.frames[i].phase=13;
    return .ok(false);
}

fn Result<bool,errors::Error> advance_aggregate_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize i=w.used-1;
    let Frame f=current(w);
    let usize at=f.operand_at;
    if(f.phase==150){
        if(projection(source,p,names,signatures,bank,f.environment,meter)?){w.frames[i].phase=151;}
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(f.phase==147){
        if(f.depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        if(f.count!=0){
            if(f.depth+f.arity-f.count==signatures.semantic_depth){return .err(errors::make(4,s.begin));}
            w.frames[i].count=f.count-1;
            return take(w,s,40,147);
        }
        if(f.kind==123){
            let lexer::State open=bank.aggregate.saved;
            bank.record=records::declaration(bank.aggregate.constructor_root,at,f.depth+f.arity);
            w.frames[i].count=2;
            *s=open;
            return take(w,s,123,75);
        }
        if(f.kind==128){
            var locals::Table active=locals::snapshot(names);
            if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
            w.frames[i].left=active.registers[bank.aggregate.local];
            w.frames[i].phase=151;
            return .ok(false);
        }
        var locals::Table active=locals::snapshot(names);
        if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
        let bool direct=f.operation!=0;
        let usize target=if(direct){bank.route.target}else{bank.aggregate.target};
        let lexer::State open=if(direct){bank.route.look}else{bank.aggregate.saved};
        let usize site_at=if(direct){at}else{s.begin};
        let usize destination=if(f.kind==126){
            array_results::destination(signatures,target,signatures.return_types[target],
                signatures.return_lengths[target],false,p,active.function,site_at)?
        }else{
            record_results::destination(signatures,target,signatures.return_records[target] as usize-1,
                false,p,active.function,site_at)?
        };
        let usize depth=f.depth+f.arity+if(direct){1}else{0};
        if(w.used>=34){return .err(errors::make(4,at));}
        let calls::State call=calls::begin(ref active,open,target,at,depth);
        // Captures use the CALL frame's scratch. Keep the outer group's
        // closing tokens and direct-projection flag in the parent frame.
        let usize next=w.used;
        save_call(w,bank,next,ref call);
        w.frames[next]=frame(depth,1,0);
        w.frames[next].slot=if(f.kind==126){destination+1}else{145+destination};
        w.frames[next].kind=46;
        w.frames[next].phase=30;
        w.frames[i].phase=153;
        w.used+=1;
        *s=open;
        return .ok(false);
    }
    if(f.phase==153){
        let usize value=w.value;
        w.frames[i].left=value;
        w.frames[i].phase=if(f.kind==126){148}else{149};
        return .ok(false);
    }
    if(f.phase==148){
        if(f.jump!=0){w.frames[i].jump=f.jump-1;return take(w,s,41,148);}
        var locals::Table active=locals::snapshot(names);
        if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
        discard locals::declare(ref mut active,at,at,f.left,false)?;
        save_environment(bank,i,ref active);
        w.frames[i].slot=f.left;
        w.frames[i].phase=96;
        return .ok(false);
    }
    if(f.phase==149){
        if(f.operation!=0 && s.kind!=46){return .err(errors::make(3,at));}
        bank.aggregate=aggregates::child_projection(*s,p.records.records[f.left-144] as usize,at,f.jump);
        w.frames[i].phase=150;
        return .ok(false);
    }
    let aggregates::Plan plan=aggregates::prepared(ref bank.aggregate)?;
    if(plan.tag==0){return .err(errors::make(3,at));}
    let usize ordinal=bank.aggregate.ordinal;
    let value=if(f.kind==123){ir::emit(p,17,bank.record.fields.slots[ordinal],0,at)?}
        else{ir::record_read(p,f.left-144,ordinal,at)?};
    if(f.kind==127){discard ir::record_drop(p,f.left-144,at)?;}
    let lexer::State end=bank.aggregate.look;
    *s=end;
    w.frames[i].left=value;
    w.frames[i].phase=13;
    return .ok(false);
}

// View-only child frames use the same range cursor as scalar projections.
// Their result carries the lexical view encoding and its ownership bit.
fn void static_view_value(ref mut State w,usize i,usize encoded,bool owned){
    w.frames[i].kind=view_source::kind(encoded);
    w.frames[i].slot=view_source::site(encoded);
    w.frames[i].operation=if(owned){1}else{0};
    w.frames[i].phase=108;
}
fn Result<bool,errors::Error> push_static_view(ref mut State w,Frame parent,usize i,usize at,usize depth,u8 phase){
    if(w.used>=34){return .err(errors::make(4,at));}
    let usize next=w.used;
    w.frames[next]=frame(depth,255,0);
    w.frames[next].phase=129;
    w.frames[next].operand_at=at;
    w.frames[next].environment=parent.environment;
    w.frames[i].phase=phase;
    w.used+=1;
    return .ok(false);
}
fn Result<usize,errors::Error> open_literal(ref mut ir::Program p,ref literals::Index index,usize row,usize at){
    return views::open(p,index.literals[row],index.kinds[row],index.lengths[row],at);
}
fn bool static_word(ref u8[] source,ref lexer::State s,ref u8[] expected){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],expected);
}
fn Result<bool,errors::Error> advance_static_atom(ref u8[] source,ref lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize i=w.used-1;
    let Frame f=current(w);
    if(f.phase==135){
        var locals::Table active=locals::snapshot(names);
        if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
        if(!routes::advance(source,ref active,signatures,ref mut bank.route,meter)?){return .ok(false);}
        let usize local=bank.route.local;
        let usize target=bank.route.target;
        let lexer::State name=bank.route.start;
        if(local==64 && s.kind==40 && reference_calls::result(signatures,target)){
            if(w.used>=34){return .err(errors::make(4,f.operand_at));}
            let calls::State child=calls::begin(ref active,*s,target,f.operand_at,f.depth);
            let usize next=w.used;
            save_call(w,bank,next,ref child);
            w.frames[next]=frame(f.depth,1,0);
            w.frames[next].slot=241;
            w.frames[next].kind=46;
            w.frames[next].phase=30;
            w.frames[i].phase=145;
            w.used+=1;
        }else{
            if(!signatures.literals.enabled){return .err(errors::make(4,name.begin));}
            if(name.kind!=2 || !view_source::binding(ref active,local)){return .err(errors::make(3,name.begin));}
            static_view_value(w,i,active.registers[local],false);
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(f.phase==129){
        if(f.depth>signatures.semantic_depth){return .err(errors::make(4,s.begin));}
        if(static_word(source,s,b"ref")){return take(w,s,2,130);}
        w.frames[i].phase=130;
        return .ok(false);
    }
    if(f.phase==130 || f.phase==146){
        if(s.kind==40){return take(w,s,40,131);}
        if(s.kind==3 || s.kind==4){
            if(!signatures.literals.enabled){return .err(errors::make(4,s.begin));}
            let usize row=literals::find(ref signatures.literals,s.begin,s.end)?;
            if(f.phase==146){
                // Delay OPEN until a direct index is complete, as in literal_projection.
                w.frames[i].arity=row+1;
                w.frames[i].kind=1;
            }else{
                let usize site=open_literal(p,ref signatures.literals,row,s.begin)?;
                static_view_value(w,i,site+if(s.kind==3){192}else{208},true);
            }
            return take(w,s,s.kind,108);
        }
        if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
        bank.route=routes::known_call(*s,*s,f.depth);
        return take(w,s,s.kind,134);
    }
    if(f.phase==131){return push_static_view(w,f,i,s.begin,f.depth+1,132);}
    if(f.phase==132){return take(w,s,41,133);}
    if(f.phase==133){
        let usize value=w.value;
        static_view_value(w,i,if(value>=224){value-32}else{value},value>=224);
        return .ok(false);
    }
    if(f.phase==134){
        if(s.kind==58 && static_word(source,ref bank.route.start,b"text")){
            return take(w,s,58,136);
        }
        bank.route.look=*s;
        w.frames[i].phase=135;
        return .ok(false);
    }
    if(f.phase==136){return take(w,s,58,137);}
    if(f.phase==137){
        if(!static_word(source,s,b"bytes")){return .err(errors::make(2,s.begin));}
        return take(w,s,2,138);
    }
    if(f.phase==138){return take(w,s,40,139);}
    if(f.phase==139){return push_static_view(w,f,i,s.begin,f.depth+if(f.kind==129){1}else{2},140);}
    if(f.phase==140){
        let usize value=w.value;
        if(value<208 || (value>=224 && value<240)){return .err(errors::make(3,f.operand_at));}
        w.frames[i].left=value;
        return take(w,s,41,141);
    }
    if(f.phase==141){
        let bool owned=f.left>=240;
        let usize text=f.left-if(owned){240}else{208};
        let usize site=views::bytes(p,text,f.operand_at)?;
        if(owned){discard views::close(p,text,f.operand_at)?;}
        static_view_value(w,i,192+site,true);
        return .ok(false);
    }
    if(f.phase==145){
        let usize value=w.value;
        static_view_value(w,i,value,true);
        return .ok(false);
    }
    return .err(errors::make(5,s.begin));
}
fn bool byte_view(usize value){return value>=192 && value<208 || value>=224 && value<240;}
fn usize byte_site(usize value){return value-if(value>=224){224}else{192};}
fn Result<bool,errors::Error> advance_static_equal(ref mut lexer::State s,ref mut ir::Program p,
    ref locals::Table names,ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    let usize i=w.used-1;
    let Frame f=current(w);
    let usize at=f.operand_at;
    if(f.phase==157){return take(w,s,2,158);}
    if(f.phase==158){return take(w,s,40,159);}
    if(f.phase==159){return push_static_view(w,f,i,s.begin,f.depth,160);}
    if(f.phase==160){
        let usize value=w.value;
        if(!byte_view(value)){return .err(errors::make(3,at));}
        w.frames[i].left=value;
        if(value>=224){
            var locals::Table active=locals::snapshot(names);
            if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
            discard locals::declare(ref mut active,at,at,value-32,false)?;
            save_environment(bank,i,ref active);
        }
        return take(w,s,44,161);
    }
    if(f.phase==161){
        discard push_static_view(w,f,i,s.begin,f.depth,162)?;
        if(f.left>=224){w.frames[i+1].environment=i;}
        return .ok(false);
    }
    if(f.phase==162){
        let usize value=w.value;
        if(!byte_view(value)){return .err(errors::make(3,at));}
        w.frames[i].slot=value;
        return take(w,s,41,163);
    }
    if(f.phase==163){
        w.frames[i].target=views::equal(p,byte_site(f.left),byte_site(f.slot),at)?;
        w.frames[i].phase=164;
        return .ok(false);
    }
    if(f.phase==164){
        if(f.slot>=224){discard views::close(p,byte_site(f.slot),at)?;}
        w.frames[i].phase=165;
        return .ok(false);
    }
    if(f.left>=224){discard views::close(p,byte_site(f.left),at)?;}
    w.frames[i].left=f.target;
    w.frames[i].phase=13;
    return .ok(false);
}
// Keep the original whole-array, immediate-range and computed-range builders.
// Only the computed path publishes a temporary array for endpoint control flow.
fn Result<bool,errors::Error> advance_utf8(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize i=w.used-1;
    let Frame f=current(w);
    let usize at=f.operand_at;
    if(f.phase==170 || f.phase==178){
        return advance_utf8_name(source,s,p,names,signatures,bank,w,meter,f,i);
    }
    if(f.phase==174){return advance_utf8_range_probe(source,bank,w,meter,i);}
    if(f.phase==173){
        var locals::Table active=locals::empty();
        discard names_into(bank,i,ref mut active)?;
        let bool done=dependencies::publish_advance(p,ref mut active,ref mut bank.slice.dependency,meter)?;
        if(done){
            discard locals::declare(ref mut active,at,at,f.slot,ir::exclusive(p,f.slot-160))?;
            let usize rows=active.count;
            w.frames[i].count=rows;
            w.frames[i].phase=183;
        }
        save_environment(bank,i,ref active);
        return .ok(false);
    }
    if(f.phase==188){
        discard endpoints::advance(source,s,p,ref mut bank.slice.endpoints,meter)?;
        if(bank.slice.endpoints.request==1){
            if(w.used>=34){return .err(errors::make(4,s.begin));}
            let slice_args::Parked parked=slice_args::park(ref bank.slice);
            bank.parked_slices[i]=parked;
            let usize next=w.used;
            w.frames[next]=frame(f.depth+f.arity+1,1,12);
            w.frames[next].environment=if(f.target==1){i}else{f.environment};
            w.frames[i].phase=189;
            w.used+=1;
        }else if(bank.slice.endpoints.request==2){
            w.frames[i].left=bank.slice.endpoints.lo;
            w.frames[i].at=bank.slice.endpoints.hi;
            w.frames[i].phase=183;
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(f.phase==166){return take(w,s,2,167);}
    if(f.phase==167){return take(w,s,40,168);}
    if(f.phase==168){
        if(f.depth>signatures.semantic_depth){return .err(errors::make(4,at));}
        if(s.kind==40){
            if(f.depth+f.arity>=signatures.semantic_depth){return .err(errors::make(4,s.begin));}
            w.frames[i].arity=f.arity+1;
            w.frames[i].jump=f.arity+1;
            return take(w,s,40,168);
        }
        if(f.arity!=0 && (static_word(source,s,b"if") || static_word(source,s,b"switch"))){
            w.frames[i].phase=187;
            w.waiting=true;
            w.request=6;
            return .ok(false);
        }
        if(s.kind==91){
            let usize start=w.cell_used;
            let usize depth=f.depth+if(f.arity==0){1}else{f.arity};
            let usize site_at=if(f.arity==0){s.begin}else{at};
            bank.arrays[i]=array_values::predicate_literal(site_at,depth,start);
            w.frames[i].phase=70;
            return .ok(false);
        }
        if(s.kind!=2 && s.kind!=5){return .err(errors::make(3,s.begin));}
        bank.route=routes::known_call(*s,*s,f.depth);
        return take(w,s,s.kind,169);
    }
    if(f.phase==169 || f.phase==177){
        bank.route.look=*s;
        w.frames[i].phase=if(f.phase==169){170}else{178};
        return .ok(false);
    }
    if(f.phase==171){
        if(f.jump!=0){w.frames[i].jump=f.jump-1;return take(w,s,41,171);}
        w.frames[i].operation=0;
        if(s.kind==91 && f.slot<160){
            bank.route.scan=tokens::begin(*s);
            bank.route.phase=0;
            w.frames[i].phase=174;
        }else{w.frames[i].phase=183;}
        return .ok(false);
    }
    if(f.phase==172){
        let usize value=w.value;
        w.frames[i].slot=value;
        if(f.target==2){
            var locals::Table active=locals::snapshot(names);
            if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
            let usize rows=active.count;
            save_environment(bank,i,ref active);
            w.frames[i].jump=rows;
            bank.slice.dependency=dependencies::publish_begin(value,at);
            w.frames[i].phase=173;
        }else{w.frames[i].phase=171;}
        return .ok(false);
    }
    if(f.phase==175){
        w.frames[i].operation=4;
        w.frames[i].count=0;
        return take(w,s,91,176);
    }
    if(f.phase==176){
        let bool high=f.count!=0;
        let u8 next=if(high){182}else{180};
        if((!high && s.kind==46) || (high && s.kind==93)){
            let usize value=if(high){p.arrays.lengths[f.slot-128]}else{0};
            store_utf8_bound(w,f,i,value,false);
            w.frames[i].phase=next;
            return .ok(false);
        }
        if(s.kind==2){
            w.frames[i].jump=s.begin;
            bank.route=routes::known_call(*s,*s,f.depth);
            return take(w,s,2,177);
        }
        let usize value=text::endpoint_literal(s)?;
        store_utf8_bound(w,f,i,value,false);
        return take(w,s,1,next);
    }
    if(f.phase==180){return take(w,s,46,181);}
    if(f.phase==181){
        w.frames[i].count=1;
        return take(w,s,46,176);
    }
    if(f.phase==182){return take(w,s,93,183);}
    if(f.phase==183){
        if(f.target==0 && f.slot>=160 && s.kind!=41){return .err(errors::make(3,s.begin));}
        return take(w,s,41,184);
    }
    if(f.phase==184){
        let usize value=if(f.slot>=160){ir::slice_utf8(p,f.slot-160,at)?}
            else if(f.operation==0){ir::array_utf8(p,f.slot-128,at)?}
            else if(f.operation==8){ir::array_dynamic_utf8(p,f.slot-128,f.left,f.at,at)?}
            else{
                let text::Endpoint lo=text::Endpoint{.value=f.left,.dynamic=(f.operation&1)!=0};
                let text::Endpoint hi=text::Endpoint{.value=f.at,.dynamic=(f.operation&2)!=0};
                text::finish_range(p,f.slot-128,lo,hi,at)?
            };
        w.frames[i].left=value;
        w.frames[i].phase=if(f.target!=0){185}else{13};
        return .ok(false);
    }
    if(f.phase==185){
        if(f.target==1){
            discard ir::array_drop(p,f.slot-128,at)?;
        }else if(f.count>f.jump){
            let usize row=f.count-1;
            var locals::Table active=locals::empty();
            discard names_into(bank,i,ref mut active)?;
            discard array_owners::release_at(ref active,p,row,at)?;
            w.frames[i].count=row;
            return .ok(false);
        }
        w.frames[i].phase=13;
        return .ok(false);
    }
    if(f.phase==186){
        if(f.target==1){
            var locals::Table active=locals::snapshot(names);
            if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
            discard locals::declare(ref mut active,at,at,f.slot,false)?;
            save_environment(bank,i,ref active);
        }
        bank.slice.endpoints=endpoints::begin(*s,5,12,0,0,at);
        bank.slice.endpoints.root=f.slot-128;
        w.frames[i].operation=8;
        w.frames[i].phase=188;
        return .ok(false);
    }
    if(f.phase==189){
        let slice_args::Parked saved=bank.parked_slices[i];
        slice_args::unpark(ref mut bank.slice,saved,*s,w.value);
        w.frames[i].phase=188;
        return .ok(false);
    }
    return .err(errors::make(5,s.begin));
}

fn void store_utf8_bound(ref mut State w,Frame f,usize i,usize value,bool dynamic){
    if(f.count==0){w.frames[i].left=value;}else{w.frames[i].at=value;}
    if(dynamic){w.frames[i].operation=f.operation|if(f.count==0){1}else{2};}
}

fn Result<bool,errors::Error> advance_utf8_name(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut Bank bank,ref mut State w,ref mut budget::State meter,Frame f,usize i){
    var locals::Table active=locals::snapshot(names);
    if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
    if(!routes::advance(source,ref active,signatures,ref mut bank.route,meter)?){return .ok(false);}
    let usize local=bank.route.local;
    if(f.phase==178){
        let usize register=text::endpoint_binding(p,ref active,local,f.jump)?;
        let usize value=text::read_endpoint(p,register,f.jump)?;
        store_utf8_bound(w,f,i,value,true);
        w.frames[i].phase=if(f.count==0){180}else{182};
        return .ok(false);
    }
    let lexer::State name=bank.route.start;
    if(s.kind!=40){
        if(local==64){return .err(errors::make(3,name.begin));}
        let usize slot=active.registers[local];
        if(f.arity==0 && slot>=160 && slot<176){
            w.frames[i].slot=slot;
            w.frames[i].phase=183;
            return .ok(false);
        }
        if((name.kind!=2 && f.arity==0) || slot<128 || slot>=144){return .err(errors::make(3,name.begin));}
        let usize id=slot-128;
        if(id>=p.arrays.count || p.arrays.elements[id]!=10 || p.array_functions[id] as usize!=active.function){
            return .err(errors::make(3,if(f.arity==0){name.begin}else{f.operand_at}));
        }
        w.frames[i].slot=slot;
        w.frames[i].phase=171;
        return .ok(false);
    }
    let usize target=bank.route.target;
    if(local!=64 || target>=signatures.count){return .err(errors::make(3,name.begin));}
    let u8 borrowed=signatures.return_slice_elements[target];
    let bool view=f.arity==0 && borrowed!=0;
    let usize at=f.operand_at;
    if(view){
        if((borrowed&127)!=10){return .err(errors::make(3,name.begin));}
    }else if(signatures.return_lengths[target]==0 || signatures.return_types[target]!=10){
        let usize offset=if(f.arity==0 || signatures.return_lengths[target]==0){name.begin}else{at};
        return .err(errors::make(3,offset));
    }
    let usize depth=f.depth+if(f.arity==0){1}else{f.arity};
    let usize call_at=if(view || f.arity==0){name.begin}else{at};
    let usize destination=if(view){if(reference_calls::result(signatures,target)){240}else{176}}
        else{array_results::destination(signatures,target,10,signatures.return_lengths[target],false,p,active.function,name.begin)?};
    if(depth>signatures.semantic_depth || w.used>=34){return .err(errors::make(4,call_at));}
    let usize zero=if(view){ir::integer(p,0,12,call_at)?}else{0};
    let calls::State call=calls::begin(ref active,*s,target,call_at,depth);
    let usize next=w.used;
    save_call(w,bank,next,ref call);
    w.frames[next]=frame(depth,1,0);
    w.frames[next].slot=destination+1;
    w.frames[next].jump=zero;
    w.frames[next].kind=46;
    w.frames[next].phase=30;
    w.frames[i].target=if(view){2}else{1};
    w.frames[i].operand_at=if(view){call_at}else{at};
    w.frames[i].phase=172;
    w.used+=1;
    return .ok(false);
}

// Probe only the tokens needed to distinguish constant and named endpoints.
fn Result<bool,errors::Error> advance_utf8_range_probe(ref u8[] source,ref mut Bank bank,
    ref mut State w,ref mut budget::State meter,usize i){
    if(!tokens::advance(source,ref mut bank.route.scan,meter)?){return .ok(false);}
    let lexer::State look=tokens::prepared(ref bank.route.scan)?;
    let u8 step=bank.route.phase;
    let bool endpoint=look.kind==1 || look.kind==2;
    if((step<3 && look.kind==46) || ((step==0 || step==3) && endpoint)){
        bank.route.phase=if(step==0 && !endpoint){2}else{step+1};
        bank.route.scan=tokens::begin(look);
    }else{
        w.frames[i].phase=if(step>=3 && look.kind==93){175}else{186};
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_static_projection(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref locals::Table names,ref functions::Table signatures,
    ref mut Bank bank,ref mut State w,ref mut budget::State meter){
    let usize i=w.used-1;
    let Frame f=current(w);
    if(f.phase==109){
        var usize fuel=budget::unlimited();
        if(references::range_advance_metered(source,ref mut bank.reference,meter,0,ref mut fuel)?){
            w.frames[i].target=if(bank.reference.phase==24){1}else{0};
            w.frames[i].phase=110;
        }
        return .ok(false);
    }
    if(f.phase==114){
        discard endpoints::advance(source,s,p,ref mut bank.slice.endpoints,meter)?;
        if(bank.slice.endpoints.request==1){
            if(w.used>=34){return .err(errors::make(4,s.begin));}
            let slice_args::Parked parked=slice_args::park(ref bank.slice);
            bank.parked_slices[i]=parked;
            let usize next=w.used;
            w.frames[next]=frame(f.depth+1,1,12);
            w.frames[next].environment=if(f.operation!=0){i}else{f.environment};
            w.frames[i].phase=115;
            w.used+=1;
        }else if(bank.slice.endpoints.request==2){w.frames[i].phase=116;}
        return .ok(false);
    }
    if(f.phase==111 || f.phase==117 || f.phase==118){
        return advance_static_projection_ownership(p,signatures,bank,w,meter,f,i);
    }
    if(f.phase==119){
        if(byte_owners::advance(p,signatures,ref mut bank.slice.bytes.owner,meter)?){
            let usize keep=byte_owners::prepared(ref bank.slice.bytes.owner)?;
            if(keep==0){
                w.frames[i].operation=2;
                w.frames[i].phase=113;
            }else{w.frames[i].phase=120;}
        }
        return .ok(false);
    }
    if(!budget::admit(meter,4096,s.begin)?){return .ok(false);}
    if(f.phase==108){
        w.frames[i].target=0;
        if(s.kind==91){
            bank.reference=references::range_begin(*s);
            w.frames[i].phase=109;
        }else{w.frames[i].phase=110;}
        return .ok(false);
    }
    if(f.phase==110){
        if(f.minimum==255 && f.target==0){
            let usize encoded=f.slot+if(f.kind==1){192}else{208};
            w.value=encoded+if(f.operation==1){32}else{0};
            w.used-=1;
            return .ok(false);
        }
        if(f.arity!=0 && f.target!=0){
            let usize site=open_literal(p,ref signatures.literals,f.arity-1,f.operand_at)?;
            w.frames[i].arity=0;
            static_view_value(w,i,192+site,true);
            w.frames[i].phase=110;
            return .ok(false);
        }
        let usize at=if(f.target!=0){s.begin}else{f.operand_at};
        if(f.kind!=1){return .err(errors::make(3,at));}
        w.frames[i].at=at;
        if(f.operation==0){w.frames[i].phase=113;return .ok(false);}
        // A length read with no retained roots needs no hidden local row.
        if(f.target==0 && s.kind==46){
            if(signatures.reference_returns){
                bank.slice.bytes.owner=byte_owners::begin(192+f.slot,0,at);
                w.frames[i].phase=119;
            }else{
                w.frames[i].operation=2;
                w.frames[i].phase=113;
            }
        }else{w.frames[i].phase=120;}
        return .ok(false);
    }
    if(f.phase==120){
        var locals::Table active=locals::snapshot(names);
        if(f.environment!=34){discard names_into(bank,f.environment,ref mut active)?;}
        save_environment(bank,i,ref active);
        w.frames[i].count=active.count;
        if(signatures.reference_returns){
            bank.slice.bytes=byte_results::publish_begin(f.slot,f.at);
            w.frames[i].phase=111;
        }else{w.frames[i].phase=112;}
        return .ok(false);
    }
    if(f.phase==112){
        var locals::Table active=locals::empty();
        discard names_into(bank,i,ref mut active)?;
        discard locals::declare(ref mut active,f.at,f.at,192+f.slot,false)?;
        save_environment(bank,i,ref active);
        w.frames[i].phase=113;
        return .ok(false);
    }
    if(f.phase==113){
        if(f.target!=0){
            slice_args::begin_byte_range(ref mut bank.slice,*s,f.slot);
            w.frames[i].phase=114;
            return .ok(false);
        }
        if(s.kind==46){return take(w,s,46,124);}
        return take(w,s,91,125);
    }
    if(f.phase==115){
        let slice_args::Parked parked=bank.parked_slices[i];
        let usize value=w.value;
        slice_args::unpark(ref mut bank.slice,parked,*s,value);
        w.frames[i].phase=114;
        return .ok(false);
    }
    if(f.phase==116){
        let usize site=views::range(p,f.slot,bank.slice.endpoints.lo,bank.slice.endpoints.hi,f.at)?;
        w.frames[i].slot=site;
        if(f.operation==0){
            w.frames[i].operation=1;
            w.frames[i].phase=108;
        }else if(signatures.reference_returns){
            bank.slice.bytes.owner=byte_owners::begin(192+site,0,f.at);
            w.frames[i].phase=117;
        }else{start_static_projection_release(bank,w,f,i,0);}
        return .ok(false);
    }
    return advance_static_read(source,s,p,signatures,bank,w,f,i);
}

fn void start_static_projection_release(ref mut Bank bank,ref mut State w,Frame f,usize i,usize keep){
    bank.slice.bytes=byte_results::release_begin(f.count,bank.calls[i].names_count,keep,f.at);
    w.frames[i].phase=118;
}

fn Result<bool,errors::Error> advance_static_projection_ownership(ref mut ir::Program p,
    ref functions::Table signatures,ref mut Bank bank,ref mut State w,ref mut budget::State meter,Frame f,usize i){
    var locals::Table active=locals::empty();
    discard names_into(bank,i,ref mut active)?;
    if(f.phase==111){
        if(byte_results::publish_advance(p,signatures,ref mut active,ref mut bank.slice.bytes,meter)?){
            w.frames[i].phase=112;
        }
        save_environment(bank,i,ref active);
        return .ok(false);
    }
    if(f.phase==117){
        if(byte_owners::advance(p,signatures,ref mut bank.slice.bytes.owner,meter)?){
            let usize keep=byte_owners::prepared(ref bank.slice.bytes.owner)?;
            start_static_projection_release(bank,w,f,i,keep);
        }
        return .ok(false);
    }
    if(byte_results::release_advance(p,ref active,ref mut bank.slice.bytes,meter)?){
        w.frames[i].phase=if(f.target!=0){108}else{13};
    }else if(bank.slice.bytes.request==1){
        let usize released=array_owners::release_at(ref active,p,bank.slice.bytes.index,f.at)?;
        discard byte_results::resume(ref mut bank.slice.bytes,released)?;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_static_read(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut Bank bank,ref mut State w,Frame f,usize i){
    if(f.phase==124){
        if(s.kind!=2 || !lexer::equal(source[s.begin..s.end],b"len")){return .err(errors::make(2,s.begin));}
        return take(w,s,2,128);
    }
    if(f.phase==125){
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;
        w.frames[next]=frame(f.depth+1,1,12);
        w.frames[next].environment=if(f.operation!=0){i}else{f.environment};
        w.frames[i].phase=126;
        w.used+=1;
        return .ok(false);
    }
    if(f.phase==126){
        let usize value=w.value;
        if(p.types[value]!=12){return .err(errors::make(3,f.at));}
        w.frames[i].left=value;
        return take(w,s,93,127);
    }
    if(f.phase!=127 && f.phase!=128){return .err(errors::make(5,s.begin));}
    let usize site=if(f.arity!=0){open_literal(p,ref signatures.literals,f.arity-1,f.at)?}else{f.slot};
    w.frames[i].left=views::scalar(p,site,f.left,f.phase==128,f.at)?;
    if(f.operation==1){start_static_projection_release(bank,w,f,i,0);}
    else{
        if(f.operation==2 || f.arity!=0){discard views::close(p,site,f.at)?;}
        w.frames[i].phase=13;
    }
    return .ok(false);
}

fn Result<bool,errors::Error> advance_tagged_primary(ref u8[] source,ref mut lexer::State s,ref mut ir::Program p,
    ref mut State w,Frame f,usize i){
    let usize at=f.operand_at;
    let u8 expected=f.context;
    if(f.phase==102){
        if(expected!=0 && !types::tagged(expected)){return .err(errors::make(3,at));}
        return take(w,s,46,103);
    }
    if(f.phase==103){
        let bool some=s.kind==2 && lexer::equal(source[s.begin..s.end],b"some");
        let bool none=s.kind==2 && lexer::equal(source[s.begin..s.end],b"none");
        let bool ok=s.kind==2 && lexer::equal(source[s.begin..s.end],b"ok");
        let bool err=s.kind==2 && lexer::equal(source[s.begin..s.end],b"err");
        if(!(if(expected==0){some}else if(expected<=4){some || none}else{ok || err})){
            return .err(errors::make(3,at));
        }
        let u8 variant=if(some || ok){1}else{0};
        let u8 payload=if(expected==0){0}else{types::payload(expected,variant)};
        w.frames[i].operation=variant;
        w.frames[i].kind=payload;
        w.frames[i].left=0;
        return take(w,s,2,if(payload!=0 || expected==0){104}else{107});
    }
    if(f.phase==104){return take(w,s,40,105);}
    if(f.phase==105){
        if(w.used>=34){return .err(errors::make(4,s.begin));}
        let usize next=w.used;
        w.frames[next]=frame(f.depth+1,1,f.kind);
        w.frames[next].environment=f.environment;
        w.frames[i].phase=106;
        w.used+=1;
        return .ok(false);
    }
    if(f.phase==106){
        let usize value=w.value;
        if(expected!=0 && p.types[value]!=f.kind){return .err(errors::make(3,at));}
        w.frames[i].left=value;
        return take(w,s,41,107);
    }
    let usize payload=f.left;
    let u8 tag=if(expected!=0){expected}else if(p.types[payload]==1){3}else if(p.types[payload]==2){4}else{0};
    if(tag==0){return .err(errors::make(3,at));}
    w.frames[i].left=ir::construct(p,tag,f.operation,payload,at)?;
    w.frames[i].phase=13;
    return .ok(false);
}
