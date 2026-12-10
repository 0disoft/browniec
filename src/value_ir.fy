module value_ir;
import ir as ir;
import value_properties as properties;
import value_properties_work as work;
import runtime_clock as clock;
import errors as errors;
import metadata_budget as budget;

// Typed value extension of the actual eight-byte IR. Only the independently
// retained private value VM admits it; ordinary/image/reference routes reject.
// Value IDs are a separate 16-slot frame domain.
// 88 MOVE dst,a; 89 COPY dst,a; 90 DROP dst; 91 TAG_BUILD dst,a,variant;
// 92 CASE dst,a,variant,byte4=mismatch PC; 93 CALL dst,callee,map;
// 94 RETURN 0,a; 95 EMPTY_BUFFER dst; 96 SCALAR_READ scalar-dst,a;
// 97 SCALAR_VALUE dst,scalar-a; 98 TAG_TEST bool-dst,a,variant.
// 99 BUFFER_LEN scalar-dst,a; 100 BUFFER_READ scalar-dst,a,index-reg;
// 101 BUFFER_WRITE dst,index-reg,byte-reg; 102 BUFFER_PUSH result-dst,a,byte-reg;
// 103 BUFFER_RESERVE result-dst,a,capacity-reg; 104 BUFFER_APPEND result-dst,a,b.
// 105 VIEW_BEGIN view-dst,Buffer-a,lo-reg,byte4=hi-reg;
// 106 VIEW_RANGE view-dst,parent-view,lo-reg,byte4=hi-reg;
// 107 VIEW_ALIAS view-dst,view-a; 108 VIEW_MOVE view-dst,view-a;
// 109 VIEW_CLOSE view-dst; 110 VIEW_LEN usize-dst,view-a;
// 111 VIEW_READ u8-dst,view-a,index-reg;
// 112 APPEND_VIEW result-dst,Buffer-a,view-b. Views use a separate 16-slot frame
// domain; no view words inhabit canonical values or scalar registers.
// 113 VIEW_RETURN 0,view-a,0; 114 VIEW_CALL view-dst,callee,map.
// 115 DROP_IF_LIVE Buffer-dst,0,0: retire a physically present owner only.
// 127 VIEW_UTF8 bool-dst,view-a,0: validate the exact borrowed byte window.
// 128 VIEW_EQUAL bool-dst,left-view,right-view: compare exact readonly byte windows.
// 130..132 fill/write/read frame-owned scalar arrays. 133 initializes a plain
// record; 134 inserts a field; 135 projects a field into a fresh typed slot.
// Buffer mutations retain owners; results are exact Result<usize,u8>.
// TAG_TEST only inspects a live wrapper; it never defines/consumes a value slot.
// Except CASE/VIEW_BEGIN/VIEW_RANGE byte4, bytes4..7 are zero.
// Variant1 means some/ok, variant0 none/err, matching existing IR (not a new
// serialized tag layout). CASE none uses dst0; TAG_BUILD none uses a0.
// CALL actuals: 208+value slot, 224+view ID, 240+mutable aggregate slot.
// parameters: 0 ordinary, 1..16 owning ID+1, 17..32 shared u8 view ID+17.
// results: 0 ordinary, 1..16 owning anchor+1, 17..24 selected view arg ordinal+17.
pub struct Program {
    ir::Program body; properties::Catalog catalog;
    u8[16] types; u8[16] functions; u8[128] parameters; u8[16] results;
}
// Only verifier's private canonical path consumes this independently prepared
// metadata. A public copyable analysis result confers no executable authority.
pub struct Sites { bool enabled; u8[128] parameters; u8[16] results; u8[16] scalar_tags; }
pub struct Prepared { properties::Plan properties; usize[64] classes; Sites sites; }
pub fn Sites empty(){return Sites{.enabled=false,.parameters=[0;128],.results=[0;16],.scalar_tags=[0;16]};}
pub fn bool operation(u8 op){return (op>=88 && op<=115) || (op>=127 && op<=135);}
pub fn bool view_operation(u8 op){return (op>=105 && op<=114) || op==127 || op==128;}
fn errors::Error invalid(usize pc){return errors::make(5,pc);}
pub fn bool slot(ref Program unit,usize id,usize f){
    return id<16 && unit.types[id]!=0 && unit.functions[id] as usize==f;
}
pub fn usize type_id(ref Program unit,usize id){return (unit.types[id] as usize)-1;}
pub fn bool same(ref Program unit,ref Prepared proof,usize a,usize b){
    return proof.classes[type_id(unit,a)]==proof.classes[type_id(unit,b)];
}
pub fn bool copyable(ref Program unit,ref Prepared proof,usize id){return proof.properties.properties[type_id(unit,id)].copyable;}
pub fn Result<usize,errors::Error> payload(ref Program unit,usize id,usize variant,usize pc){
    let properties::Node node=unit.catalog.nodes[type_id(unit,id)];
    if(variant>1 || (node.kind!=5 && node.kind!=6)){return .err(invalid(pc));}
    return .ok(if(node.kind==5 && variant==0){0}else{
        (if(variant==1){node.first as usize}else{node.second as usize})+1
    });
}
fn bool buffer(ref Program unit,usize id,usize f){
    return slot(unit,id,f) && unit.catalog.nodes[type_id(unit,id)].kind==4;
}
fn bool scalar_register(ref Program unit,usize id,usize f,u8 tag){
    let ref ir::Program p=ref unit.body;
    return id>=p.register_starts[f] && id<p.register_ends[f] && p.types[id]==tag &&
        !p.slots[id] && unit.parameters[id]==0 && p.array_parameters[id]==0 &&
        p.record_parameters[id]==0 && p.slice_parameters[id]==0;
}
fn bool buffer_result(ref Program unit,usize id,usize f){
    if(!slot(unit,id,f)){return false;}
    let properties::Node node=unit.catalog.nodes[type_id(unit,id)];
    if(node.kind!=6){return false;}
    let properties::Node ok=unit.catalog.nodes[node.first as usize];
    let properties::Node err=unit.catalog.nodes[node.second as usize];
    return ok.kind==1 && ok.first==12 && ((err.kind==1 && err.first==10) || err.kind==7);
}
pub fn Result<Prepared,errors::Error> prepare(ref Program unit){
    return prepare_entry(unit,false);
}
pub fn Result<Prepared,errors::Error> prepare_entry(ref Program unit,bool input){
    return prepare_entry_until(unit,input,0);
}
fn Result<properties::Plan,errors::Error> prepare_properties(ref properties::Catalog catalog,
    usize deadline,ref mut usize fuel){
    if(deadline!=0 || *fuel!=budget::unlimited()){
        let properties::Inspected layout=work::describe_metered(catalog,deadline,fuel)?;
        return .ok(layout.shapes);
    }
    return switch(properties::inspect(catalog)){case .ok(v):{.ok(v)}case .err(_):{.err(invalid(0))}};
}
fn Result<usize,errors::Error> visit(usize deadline,ref mut usize fuel,usize work){
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return budget::charge(fuel,work,0);
}
pub fn Result<Prepared,errors::Error> prepare_entry_until(ref Program unit,bool input,usize deadline){
    var usize fuel=budget::unlimited();
    return prepare_entry_metered(unit,input,deadline,ref mut fuel);
}
pub fn Result<Prepared,errors::Error> prepare_entry_metered(ref Program unit,bool input,
    usize deadline,ref mut usize fuel){
    return prepare_entry_profile(unit,input,false,deadline,fuel);
}
pub fn Result<Prepared,errors::Error> prepare_entry_profile(ref Program unit,bool input,bool buffer,
    usize deadline,ref mut usize fuel){
    discard visit(deadline,fuel,1)?;
    let ref ir::Program p=ref unit.body;
    if(p.count==0 || p.count>256 || (!buffer && p.registers==0) || p.registers>128 || p.constant_count>128 ||
        p.function_count==0 || p.function_count>16 || p.entry>=p.function_count || p.call_count>32){return .err(invalid(0));}
    let properties::Plan shapes=prepare_properties(ref unit.catalog,deadline,fuel)?;
    var Prepared proof=Prepared{.properties=shapes,.classes=[0;64],.sites=empty()};
    proof.sites.enabled=true;proof.sites.parameters=unit.parameters;proof.sites.results=unit.results;
    discard work::classify(ref unit.catalog,shapes.count,ref mut proof.classes,deadline,fuel)?;
    var usize i=0;while(i<16){
        discard visit(deadline,fuel,1)?;
        let usize encoded=unit.types[i] as usize;
        if(encoded>shapes.count || (encoded==0 && unit.functions[i]!=0) ||
            (encoded!=0 && unit.functions[i] as usize>=p.function_count)){return .err(invalid(0));}
        if(encoded!=0 && unit.catalog.nodes[encoded-1].kind==1){proof.sites.scalar_tags[i]=unit.catalog.nodes[encoded-1].first;}
        i+=1;
    }
    var usize code=0;var usize registers=0;var usize formals=0;var usize f=0;let usize one=1;
    while(f<16){
        discard visit(deadline,fuel,1)?;
        let usize result=unit.results[f] as usize;
        if(f>=p.function_count){if(result!=0 || p.starts[f]!=0 || p.ends[f]!=0 ||
            p.register_starts[f]!=0 || p.register_ends[f]!=0 || p.arities[f]!=0 ||
            p.return_types[f]!=0 || p.array_results[f]!=0 || p.record_results[f]!=0){return .err(invalid(0));}}
        else{
            if(p.starts[f]!=code || p.ends[f]<=code || p.ends[f]>p.count || p.register_starts[f]!=registers ||
                p.register_ends[f]<registers || p.register_ends[f]>p.registers || p.arities[f]>8 ||
                p.arities[f]>p.register_ends[f]-registers){return .err(invalid(code));}
            if(result!=0){
                if(result>24 || p.return_types[f]!=0 || p.array_results[f]!=0 ||
                    p.record_results[f]!=0){return .err(invalid(code));}
                if(result<=16){if(!slot(unit,result-1,f)){return .err(invalid(code));}}
                else if(result-17>=p.arities[f] ||
                    unit.parameters[registers+result-17]<17 || unit.parameters[registers+result-17]>32){return .err(invalid(code));}
            }
            var usize views=0;
            var usize r=registers;while(r<p.register_ends[f]){
                discard visit(deadline,fuel,1)?;
                let usize value=unit.parameters[r] as usize;
                if(value!=0){
                    if(value>32 || r>=registers+p.arities[f] || p.types[r]!=0 || p.slots[r] ||
                        p.array_parameters[r]!=0 || p.record_parameters[r]!=0 || p.slice_parameters[r]!=0){return .err(invalid(code));}
                    if(value<=16){
                        if(!slot(unit,value-1,f) || (formals&(one<<(value-1)))!=0){return .err(invalid(code));}
                        formals|=one<<(value-1);
                    }else{
                        if((views&(one<<(value-17)))!=0){return .err(invalid(code));}
                        views|=one<<(value-17);
                    }
                }r+=1;
            }
            code=p.ends[f];registers=p.register_ends[f];
        }f+=1;
    }
    discard visit(deadline,fuel,1)?;
    let usize result=unit.results[p.entry] as usize;
    let bool valid_result=if(buffer){
        p.return_types[p.entry]==0 && result>0 && result<=16 && unit.catalog.nodes[type_id(unit,result-1)].kind==4
    }else{p.return_types[p.entry]==1 && result==0};
    if(code!=p.count || registers!=p.registers || !valid_result || p.arities[p.entry]!=(if(input){1}else{0})){
        return .err(invalid(0));
    }
    if(input){
        let usize formal=unit.parameters[p.register_starts[p.entry]] as usize;
        if(formal<17 || formal>32){return .err(invalid(0));}
    }
    i=p.registers;while(i<128){
        discard visit(deadline,fuel,1)?;
        if(unit.parameters[i]!=0){return .err(invalid(0));}i+=1;
    }
    i=0;while(i<32){
        // Charge the arity and the eight argument checks as one bounded row.
        discard visit(deadline,fuel,9)?;
        let usize count=p.call_arities[i] as usize;
        if(count>8 || (i>=p.call_count && count!=0)){return .err(invalid(0));}
        var usize j=0;while(j<8){
            if((i>=p.call_count || j>=count) && p.call_args[i*8+j]!=0){return .err(invalid(0));}j+=1;
        }i+=1;
    }
    discard visit(deadline,fuel,1)?;
    return .ok(proof);
}
pub fn usize argument_slot(usize actual){
    if(actual>=240 && actual<256){return actual-240;}
    if(actual>=208 && actual<224){return actual-208;}
    return 16;
}
// Structural CALL proof also runs before CFG traversal, including dead sites.
// Only the independent owner/view planes can establish actual liveness.
pub fn Result<usize,errors::Error> call(ref Program unit,ref Prepared proof,usize pc,usize f){
    let ref ir::Program p=ref unit.body;let usize at=pc*8;let u8 op=p.code[at];
    let usize dst=p.code[at+1] as usize;let usize target=p.code[at+2] as usize;let usize map=p.code[at+3] as usize;
    if((op!=9 && op!=93 && op!=114) || target>=p.function_count || target==p.entry ||
        map>=p.call_count || p.call_arities[map] as usize!=p.arities[target] ||
        p.code[at+4]!=0 || p.code[at+5]!=0 || p.code[at+6]!=0 || p.code[at+7]!=0){return .err(invalid(pc));}
    let usize result=unit.results[target] as usize;var bool extended=result!=0;
    var usize readers=0;var usize writers=0;let usize one=1;
    var usize i=0;while(i<8){let usize actual=p.call_args[map*8+i] as usize;
        if(i<p.arities[target]){let usize formal=unit.parameters[p.register_starts[target]+i] as usize;
            if(formal!=0){extended=true;
                if(formal<=16){
                    let usize id=argument_slot(actual);
                    if(!slot(unit,id,f) || !same(unit,proof,id,formal-1)){return .err(invalid(pc));}
                    let usize mask=one<<id;
                    if((writers&mask)!=0){return .err(invalid(pc));}
                    if(actual>=240){
                        let u8 kind=unit.catalog.nodes[type_id(unit,id)].kind;
                        if((kind!=1 && kind!=2 && kind!=3) || !copyable(unit,proof,id) || (readers&mask)!=0){return .err(invalid(pc));}
                        writers|=mask;
                    }else{readers|=mask;}
                }else if(actual<224 || actual>=240){return .err(invalid(pc));}
            }else if(actual>=208 || (actual<128 && unit.parameters[actual]!=0)){return .err(invalid(pc));}
        }else if(actual!=0){return .err(invalid(pc));}i+=1;
    }
    if(op!=if(result>=17){114}else if(extended){93}else{9}){return .err(invalid(pc));}
    if(result>=17){if(dst>=16){return .err(invalid(pc));}}
    else if(result!=0){if(!slot(unit,dst,f) || !same(unit,proof,dst,result-1)){return .err(invalid(pc));}}
    else if(p.return_types[target]==13 && dst!=0){return .err(invalid(pc));}
    return .ok(map);
}
// Check every new operation, including dead blocks, before any liveness proof.
pub fn Result<usize,errors::Error> instruction(ref Program unit,ref Prepared proof,usize pc,usize f){
    let ref ir::Program p=ref unit.body;let usize at=pc*8;let u8 op=p.code[at];
    let usize dst=p.code[at+1] as usize;let usize a=p.code[at+2] as usize;let usize b=p.code[at+3] as usize;
    if(!operation(op) || (op!=92 && op!=105 && op!=106 && p.code[at+4]!=0) || p.code[at+5]!=0 || p.code[at+6]!=0 || p.code[at+7]!=0){return .err(invalid(pc));}
    if(op>=133){
        let usize rec=if(op==135){a}else{dst};
        if(!slot(unit,rec,f)){return .err(invalid(pc));}
        let properties::Node n=unit.catalog.nodes[type_id(unit,rec)];
        if(n.kind!=3){return .err(invalid(pc));}
        if(op==133){if(a!=0 || b!=0){return .err(invalid(pc));}}
        else{
            let usize child=if(op==135){dst}else{a};
            if(child==rec || !slot(unit,child,f) || b>=unit.catalog.records.fields[n.first as usize] as usize){return .err(invalid(pc));}
            let usize field=(n.first as usize)*16+b;
            let properties::Node member=unit.catalog.nodes[type_id(unit,child)];
            if(member.kind!=if(unit.catalog.records.kinds[field]==0){1}else{3} ||
                member.first!=unit.catalog.records.types[field]){return .err(invalid(pc));}
        }
    }else if(op>=130){
        // FILL array,scalar; STORE array,index,value; READ scalar,array,index.
        let usize array=if(op==132){a}else{dst};
        if(!slot(unit,array,f)){return .err(invalid(pc));}
        let properties::Node n=unit.catalog.nodes[type_id(unit,array)];
        if(n.kind!=2){return .err(invalid(pc));}
        if(op==130 && (b!=0 || !scalar_register(unit,a,f,n.first))){return .err(invalid(pc));}
        if(op==131 && (!scalar_register(unit,a,f,12) || !scalar_register(unit,b,f,n.first))){return .err(invalid(pc));}
        if(op==132 && (!scalar_register(unit,b,f,12) || !scalar_register(unit,dst,f,n.first))){return .err(invalid(pc));}
    }else if(op==127 || op==128){
        if(!scalar_register(unit,dst,f,2) || a>=16 || (op==127 && b!=0) || (op==128 && b>=16)){
            return .err(invalid(pc));}
    }else if(op==129){
        if(dst==a || b!=0 || !buffer(unit,dst,f) || !buffer(unit,a,f)){return .err(invalid(pc));}
    }else if(op==115){
        if(!buffer(unit,dst,f) || a!=0 || b!=0){return .err(invalid(pc));}
    }else if(op==113){
        if(dst!=0 || a>=16 || b!=0 || unit.results[f]<17 || unit.results[f]>24){return .err(invalid(pc));}
    }else if(op==114){return call(unit,proof,pc,f);
    }else if(op==112){
        if(!buffer_result(unit,dst,f) || !buffer(unit,a,f) || b>=16){return .err(invalid(pc));}
    }else if(op>=105){
        if(op==105 || op==106){
            if(dst>=16 || (op==105 && !buffer(unit,a,f)) || (op==106 && a>=16) ||
                !scalar_register(unit,b,f,12) || !scalar_register(unit,p.code[at+4] as usize,f,12)){
                return .err(invalid(pc));}
        }else if(op==107 || op==108){
            if(dst>=16 || a>=16 || dst==a || b!=0){return .err(invalid(pc));}
        }else if(op==109){
            if(dst>=16 || a!=0 || b!=0){return .err(invalid(pc));}
        }else{
            if(a>=16 || !scalar_register(unit,dst,f,if(op==110){12}else{10}) ||
                (op==110 && b!=0) || (op==111 && !scalar_register(unit,b,f,12))){return .err(invalid(pc));}
        }
    }else if(op>=99){
        if(op==101){
            if(!buffer(unit,dst,f) || !scalar_register(unit,a,f,12) ||
                !scalar_register(unit,b,f,10)){return .err(invalid(pc));}
        }else{
            if(!buffer(unit,a,f)){return .err(invalid(pc));}
            if(op==99 || op==100){
                if(!scalar_register(unit,dst,f,if(op==99){12}else{10}) ||
                    (op==99 && b!=0) || (op==100 && !scalar_register(unit,b,f,12))){return .err(invalid(pc));}
            }else{
                if(!buffer_result(unit,dst,f)){return .err(invalid(pc));}
                if(op==104){if(a==b || !buffer(unit,b,f)){return .err(invalid(pc));}}
                else if(!scalar_register(unit,b,f,if(op==102){10}else{12})){return .err(invalid(pc));}
            }
        }
    }else if(op==93){
        return call(unit,proof,pc,f);
    }else if(op==94){
        if(dst!=0 || b!=0 || !slot(unit,a,f) || unit.results[f]==0 || unit.results[f]>16 ||
            !same(unit,proof,a,(unit.results[f] as usize)-1)){return .err(invalid(pc));}
    }else if(op==98){
        if(!slot(unit,a,f) || b>1 || dst<p.register_starts[f] || dst>=p.register_ends[f] ||
            p.types[dst]!=2 || p.slots[dst] || unit.parameters[dst]!=0 ||
            p.array_parameters[dst]!=0 || p.record_parameters[dst]!=0 || p.slice_parameters[dst]!=0){return .err(invalid(pc));}
        let usize child=payload(unit,a,b,pc)?;
    }else if(op==96){
        if(!slot(unit,a,f) || b!=0 || proof.sites.scalar_tags[a]==0 || dst<p.register_starts[f] ||
            dst>=p.register_ends[f] || p.types[dst]!=proof.sites.scalar_tags[a]){return .err(invalid(pc));}
    }else{
        if(op==92){
            if(!slot(unit,a,f) || b>1 || p.code[at+4] as usize<=pc || p.code[at+4] as usize>=p.ends[f]){return .err(invalid(pc));}
            let usize child=payload(unit,a,b,pc)?;
            if(child==0){if(dst!=0){return .err(invalid(pc));}}
            else if(!slot(unit,dst,f) || proof.classes[type_id(unit,dst)]!=proof.classes[child-1]){return .err(invalid(pc));}
        }else{
            if(!slot(unit,dst,f)){return .err(invalid(pc));}
            if(op==88 || op==89){
                if(b!=0 || !slot(unit,a,f) || !same(unit,proof,dst,a) || (op==89 && !copyable(unit,proof,a))){return .err(invalid(pc));}
            }else if(op==90 || op==95){
                if(a!=0 || b!=0 || (op==95 && unit.catalog.nodes[type_id(unit,dst)].kind!=4)){return .err(invalid(pc));}
            }else if(op==91){
                let usize child=payload(unit,dst,b,pc)?;
                if(child==0){if(a!=0){return .err(invalid(pc));}}
                else if(!slot(unit,a,f) || proof.classes[type_id(unit,a)]!=proof.classes[child-1]){return .err(invalid(pc));}
            }else if(op==97){
                if(b!=0 || proof.sites.scalar_tags[dst]==0 || a<p.register_starts[f] || a>=p.register_ends[f] ||
                    p.types[a]!=proof.sites.scalar_tags[dst]){return .err(invalid(pc));}
            }
        }
    }return .ok(pc);
}
