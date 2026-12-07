module record_evaluation_work;
import record_initializer_source_work as members;
import record_leaf_source_work as leaves;
import argument_name_work as lookup;
import value_arm_syntax as arms;
import lexer_work as tokens;
import locals as locals;
import aggregate_copy_source_work as copies;
import struct_value_source as records;
import ir as ir;
import lexer as lexer;
import functions as functions;
import std::num as num;
import errors as errors;
import metadata_budget as budget;
// Actual constructor field values. Metadata/aggregate children stay explicit:
// 1 next leaf, 2 scalar expression, 3 aggregate child, 4 leaf count, 5 advance.
pub struct State { records::Initializer initializer; usize[16] slots; usize root; usize at;
    usize depth; usize leaves; usize row; usize value; usize visits; u8 tag; u8 phase; u8 request; bool done; }
pub fn State begin(usize root,usize at,usize depth){return State{.initializer=records::initializer(root),.slots=[0;16],.root=root,.at=at,
    .depth=depth,.leaves=0,.row=0,.value=0,.visits=0,.tag=0,.phase=0,.request=0,.done=false};}
// One inferred record declaration is active in the heap compile candidate.
pub struct Declaration { State fields; members::State member; leaves::State layout; u8[16] projection_tags;
    lookup::State child_name; u8 child_phase; bool child_owned; usize child_groups; usize[16] child_slots; }
pub fn Declaration declaration(usize root,usize at,usize depth){
    return Declaration{.fields=begin(root,at,depth),.member=members::begin_next(at),.layout=leaves::begin(root,at),
        .projection_tags=[0;16],.child_name=lookup::begin(0,0,64),.child_phase=0,.child_owned=false,.child_groups=0,.child_slots=[0;16]};
}
// A projection reads validated scalar leaves in the cursor's layout order.
pub fn void begin_projection(ref mut Declaration record,usize nominal,usize at){
    record.layout=leaves::begin(nominal,at);
}
pub fn Result<usize,errors::Error> advance_projection_request(ref mut ir::Program p,
    ref mut Declaration record,ref mut copies::State copy,ref mut budget::State meter){
    let usize at=copy.at;
    if(copy.request==1){
        let usize row=record.layout.count;
        let u8 tag=leaves::next_scalar_tag(p,ref record.layout);
        let bool done=leaves::advance(p,ref mut record.layout,meter)?;
        if(record.layout.count>row){record.projection_tags[row]=tag;}
        if(done){
            let usize count=leaves::prepared(ref record.layout)?;
            discard copies::resume(copy,count)?;
        }
        return .ok(0);
    }
    if(copy.request==2){
        if(!budget::admit(meter,4096,at)?){return .ok(0);}
        let usize row=copy.row;
        let usize id=copy.source;
        let usize leaf=copy.ordinal+row;
        if(id>=p.records.count || leaf>=128 || row>=16){return .err(errors::make(5,at));}
        let u8 tag=record.projection_tags[row];
        let usize value=ir::emit(p,43,id,leaf,at)?;
        p.types[value]=tag;
        discard copies::resume(copy,value)?;
        return .ok(0);
    }
    return .err(errors::make(5,at));
}
pub fn Result<bool,errors::Error> advance_projection(ref mut ir::Program p,
    ref mut Declaration record,ref mut copies::State copy,ref mut budget::State meter){
    if(copy.request!=0){
        discard advance_projection_request(p,record,copy,meter)?;
        return .ok(false);
    }
    return copies::advance_clone(p,copy,meter);
}
pub fn Result<bool,errors::Error> advance_child_copy(ref mut ir::Program p,
    ref mut Declaration record,ref mut copies::State copy,ref mut budget::State meter){
    if(copy.request!=0){
        discard advance_projection_request(p,record,copy,meter)?;
        return .ok(false);
    }
    let usize[16] input=record.child_slots;
    return copies::advance(p,ref input,ref mut record.fields.slots,copy,meter);
}
pub fn Result<bool,errors::Error> finish_child(ref u8[] source,ref mut lexer::State s,
    ref ir::Program p,ref functions::Table signatures,ref mut Declaration record,ref mut budget::State meter){
    var records::Initializer init=record.fields.initializer;
    let bool done=members::advance(source,s,p,ref mut init,ref signatures.context,ref mut record.member,meter)?;
    record.fields.initializer=init;
    return .ok(done);
}
pub fn void begin_child_separator(ref mut Declaration record){
    record.member=members::begin_advance();
}

// Classify an aggregate field and resolve a local owner. Return 16 while
// scanning or when the selected child is a computed operand.
pub fn Result<usize,errors::Error> advance_child_name(ref u8[] source,ref lexer::State s,
    ref ir::Program p,ref locals::Table names,ref mut Declaration record,ref mut budget::State meter){
    let usize at=record.fields.at;
    if(record.child_phase==0){
        if(!budget::admit(meter,4096,at)?){return .ok(16);}
        record.child_groups=0;
        if(s.kind==40 || arms::operand_kind(source,s)!=0){record.child_phase=9;}
        else if(s.kind==2 || s.kind==5){
            record.member.scan=tokens::begin(*s);
            record.child_phase=1;
        }else{record.child_phase=6;}
        return .ok(16);
    }
    if(record.child_phase==1){
        if(tokens::advance(source,ref mut record.member.scan,meter)?){
            let lexer::State next=tokens::prepared(ref record.member.scan)?;
            if(next.kind==123){record.child_phase=6;}
            else if(next.kind==40){record.child_phase=7;}
            else if(s.kind!=2){record.child_phase=6;}
            else{
                record.child_name=lookup::begin(s.begin,s.end,64);
                record.child_phase=2;
            }
        }
        return .ok(16);
    }
    if(record.child_phase==2){
        if(lookup::advance(source,ref names.begins,ref names.ends,names.count,ref mut record.child_name,meter)?){
            let usize index=record.child_name.result;
            if(!records::binding(names,index)){return .err(errors::make(3,s.begin));}
            let usize id=names.registers[index]-144;
            if(id>=p.records.count){return .err(errors::make(3,s.begin));}
            record.child_phase=3;
            return .ok(id);
        }
        return .ok(16);
    }
    return .err(errors::make(5,at));
}

pub fn Result<copies::State,errors::Error> start_child_copy(ref lexer::State s,ref ir::Program p,
    ref mut Declaration record,usize id,records::Leaf part){
    let usize at=record.fields.at;
    let usize nominal=records::check_child_part(s,p,ref record.fields.initializer,id,part,at)?;
    let usize first=record.fields.row;
    begin_projection(record,nominal,at);
    record.child_phase=4;
    return .ok(copies::begin(1,id,nominal,part.ordinal,first,0,false,false,at,at));
}
pub fn Result<copies::State,errors::Error> start_literal_copy(ref lexer::State s,ref ir::Program p,
    ref mut Declaration record,records::Leaf part,usize[16] input){
    let usize at=record.fields.at;
    let usize nominal=records::check_child_shape(s,p,ref record.fields.initializer,part,at)?;
    let usize first=record.fields.row;
    begin_projection(record,nominal,at);
    record.child_slots=input;
    record.child_phase=4;
    record.child_owned=false;
    return .ok(copies::begin(3,16,nominal,part.ordinal,first,0,false,false,at,at));
}

pub fn Result<usize,errors::Error> advance_child_slots(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut Declaration record,
    ref mut copies::State copy,ref mut budget::State meter){
    let usize at=record.fields.at;
    if(record.child_phase==4){
        if(advance_child_copy(p,record,copy,meter)?){
            begin_child_separator(record);
            record.child_phase=5;
        }
        return .ok(0);
    }
    if(record.child_phase==5){
        if(!finish_child(source,s,p,signatures,record,meter)?){return .ok(0);}
        if(record.child_owned){
            if(!budget::admit(meter,4096,at)?){return .ok(0);}
            discard ir::record_drop(p,copy.source,at)?;
            record.child_owned=false;
        }
        let usize count=copies::prepared(copy)?;
        record.child_phase=0;
        return resume(ref mut record.fields,3,count);
    }
    return .err(errors::make(5,at));
}

// Park only at the boundary of a scalar field or a direct record CALL.
// The member scanner and layout DFS have no pending work at that boundary.
pub struct ParkedFrame { usize at; usize depth; usize visits; u8 levels; u8 leaves; u8 row; u8 tag; u8 phase; u8 groups; }
// Each nested constructor's field operand adds at least two semantic depths.
// Seventeen rows include the child request at the depth-32 boundary.
pub struct Parked { ParkedFrame[17] frames; u8[272] records; u8[272] fields; u8[272] slots; }
pub fn Parked empty_parked(){
    return Parked{.frames=[ParkedFrame{.at=0,.depth=0,.visits=0,.levels=0,.leaves=0,.row=0,.tag=0,.phase=0,.groups=0};17],
        .records=[0;272],.fields=[0;272],.slots=[0;272]};
}
fn Result<u8,errors::Error> narrow(usize value,usize at){
    let i64 wide=switch(num::i64_from_usize(value)){case .ok(v):{v}case .err(_):{return .err(errors::make(5,at));}};
    return switch(num::u8_from_i64(wide)){case .ok(v):{.ok(v)}case .err(_):{.err(errors::make(5,at))}};
}
pub fn Result<usize,errors::Error> park(ref State w,ref mut Parked saved,usize index,usize groups){
    let bool scalar=w.phase==4 && w.request==2;
    let bool record=w.phase==7 && w.request==3;
    if(index>=17 || (!scalar && !record) || w.initializer.is_shorthand){return .err(errors::make(5,w.at));}
    let u8 levels=narrow(w.initializer.depth,w.at)?;
    let u8 leaves=narrow(w.leaves,w.at)?;
    let u8 row=narrow(w.row,w.at)?;
    let u8 saved_groups=narrow(groups,w.at)?;
    saved.frames[index]=ParkedFrame{.at=w.at,.depth=w.depth,.visits=w.visits,.levels=levels,.leaves=leaves,.row=row,.tag=w.tag,.phase=w.phase,.groups=saved_groups};
    let usize start=index*16;
    var usize i=0;
    while(i<16){
        saved.records[start+i]=narrow(w.initializer.records[i],w.at)?;
        saved.fields[start+i]=narrow(w.initializer.fields[i],w.at)?;
        saved.slots[start+i]=narrow(w.slots[i],w.at)?;
        i+=1;
    }
    return .ok(index);
}
pub fn State unpark(ref Parked saved,usize index,usize value){
    let ParkedFrame header=saved.frames[index];
    let usize start=index*16;
    var State w=begin(saved.records[start] as usize,header.at,header.depth);
    w.initializer.depth=header.levels as usize;
    w.leaves=header.leaves as usize;w.row=header.row as usize;w.tag=header.tag;
    w.visits=header.visits;w.phase=header.phase;
    if(header.phase==7){w.request=3;}else{w.value=value;}
    var usize i=0;
    while(i<16){
        w.initializer.records[i]=saved.records[start+i] as usize;
        w.initializer.fields[i]=saved.fields[start+i] as usize;
        w.slots[i]=saved.slots[start+i] as usize;
        i+=1;
    }
    return w;
}
pub fn Result<usize,errors::Error> prepared(ref State w){if(!w.done){return .err(errors::make(5,w.at));}return .ok(w.leaves);}
pub fn Result<usize,errors::Error> resume(ref mut State w,u8 request,usize value){if(w.done || request==0 || request!=w.request){return .err(errors::make(5,w.at));}
    w.request=0;w.value=value;return .ok(value);}
fn Result<bool,errors::Error> ask(ref mut State w,u8 request,u8 phase){w.request=request;w.phase=phase;return .ok(false);}
pub fn Result<bool,errors::Error> advance(ref mut ir::Program p,ref mut State w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0 || w.request!=0){return .ok(false);}
    if(!budget::admit(meter,4096,w.at)?){return .ok(false);}w.visits+=1;
    if(w.phase==0){if(w.depth>32){return .err(errors::make(4,w.at));}return ask(w,4,1);}
    if(w.phase==1){w.leaves=w.value;w.phase=2;return .ok(false);}
    if(w.phase==2){let u8 phase=if(w.row<w.leaves){3}else{9};return ask(w,1,phase);}
    if(w.phase==3){if(w.tag==255){return ask(w,3,7);}let usize slot=ir::slot(p,w.tag,w.at)?;let usize row=w.row;w.slots[row]=slot;return ask(w,2,4);}
    if(w.phase==4){if(p.types[w.value]!=w.tag){return .err(errors::make(3,w.at));}w.phase=5;return .ok(false);}
    if(w.phase==5){let usize stored=ir::raw(p,18,w.slots[w.row],w.value,0,w.at)?;w.row+=1;return ask(w,5,6);}
    if(w.phase==6){w.phase=2;return .ok(false);}
    if(w.phase==7){w.row+=w.value;w.phase=2;return .ok(false);}
    if(w.phase==9){if(w.tag!=0){return .err(errors::make(3,w.at));}w.done=true;return .ok(true);}
    return .err(errors::make(5,w.at));
}

pub fn Result<bool,errors::Error> advance_fields(ref u8[] source,ref mut lexer::State s,
    ref mut ir::Program p,ref functions::Table signatures,ref mut Declaration record,ref mut budget::State meter){
    let u8 request=record.fields.request;
    if(request==0){
        let bool done=advance(p,ref mut record.fields,meter)?;
        let u8 next=record.fields.request;
        if(next==1){let usize at=record.fields.at;record.member=members::begin_next(at);}
        if(next==5){record.member=members::begin_advance();}
        return .ok(done);
    }
    if(request==4){
        if(leaves::advance(p,ref mut record.layout,meter)?){
            let usize count=leaves::prepared(ref record.layout)?;
            discard resume(ref mut record.fields,request,count)?;
        }
        return .ok(false);
    }
    if(request!=1 && request!=5){return .err(errors::make(5,s.begin));}
    var records::Initializer init=record.fields.initializer;
    let bool done=members::advance(source,s,p,ref mut init,ref signatures.context,ref mut record.member,meter)?;
    record.fields.initializer=init;
    if(done){
        if(request==1){
            record.fields.tag=members::prepared(ref record.member)?;
            if(record.fields.phase==3 && records::shorthand(ref record.fields.initializer)){
                records::rewind_shorthand(s,ref record.fields.initializer);
                records::consumed_shorthand(ref mut record.fields.initializer);
            }
        }
        discard resume(ref mut record.fields,request,0)?;
    }
    return .ok(false);
}
