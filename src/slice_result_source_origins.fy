module slice_result_source_origins;
import functions as functions;
import errors as errors;
import runtime_clock as clock;
import slice_result_origin_walk as walk;
import metadata_budget as budget;

// Advisory summary fixed point only; execution still requires independent IR proof.
pub fn Result<usize,errors::Error> infer(ref u8[] source,ref mut functions::Table t){
    return infer_until(source,t,0);
}

pub fn Result<usize,errors::Error> infer_until(ref u8[] source,ref mut functions::Table t,usize deadline){
    var usize fuel=budget::unlimited();
    return infer_metered(source,t,deadline,ref mut fuel);
}

pub struct Work {
    usize round; usize function; usize unresolved; bool changed; bool done;
    bool walking; walk::BodyWork body;
}
pub fn Work empty(){return Work{.round=1,.function=0,.unresolved=16,.changed=false,.done=false,
    .walking=false,.body=walk::empty()};}

pub fn Result<usize,errors::Error> begin(ref u8[] source,ref mut functions::Table t,usize deadline){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(t.count==0 || t.count>16){return .err(errors::make(3,0));}
    t.return_slice_inputs=[0;16];
    var usize f=0;
    while(f<t.count){
        if(t.arities[f]>8 || t.bodies[f]>t.body_ends[f] || t.body_ends[f]>source.len){return .err(errors::make(3,0));}
        f+=1;
    }
    return .ok(t.count);
}

// Advance a statement or expression cursor, block boundary or fixed-point round.
// Keep declaration order and publish a summary only after its body closes.
pub fn Result<bool,errors::Error> advance(ref u8[] source,ref mut functions::Table t,ref mut Work work,
    usize deadline,ref mut usize fuel){
    if(work.done){return .ok(true);}
    var usize f=work.function;
    while(f<t.count && t.return_slice_elements[f]==0){f+=1;}
    if(f==t.count){
        if(!work.changed){
            if(work.unresolved<16){return .err(errors::make(3,t.begins[work.unresolved]));}
            work.done=true;return .ok(true);
        }
        if(work.round==17){return .err(errors::make(3,0));}
        work.round+=1;work.function=0;work.unresolved=16;work.changed=false;
        return .ok(false);
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(!work.walking){
        // Revisited bodies spend Fuel again. Include the closing brace.
        discard budget::charge(fuel,t.body_ends[f]-t.bodies[f]+1,t.bodies[f])?;
        discard walk::start(source,t,f,deadline,ref mut work.body)?;
        work.walking=true;
        return .ok(false);
    }
    if(!walk::advance(source,t,ref t.return_slice_inputs,f,ref mut work.body)?){return .ok(false);}
    let u8 found=walk::selected(ref work.body);
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    work.walking=false;
    if(found==0){if(work.unresolved==16){work.unresolved=f;}}
    else if(t.return_slice_inputs[f]!=0 && t.return_slice_inputs[f]!=found){return .err(errors::make(3,t.begins[f]));}
    else if(t.return_slice_inputs[f]==0){t.return_slice_inputs[f]=found;work.changed=true;}
    work.function=f+1;
    return .ok(false);
}

pub fn Result<usize,errors::Error> infer_metered(ref u8[] source,ref mut functions::Table t,
    usize deadline,ref mut usize fuel){
    discard begin(source,t,deadline)?;
    var Work work=empty();
    while(!work.done){discard advance(source,t,ref mut work,deadline,fuel)?;}
    return .ok(work.round);
}

// Resolve ambiguous aggregate origins using the same bounded body walk as slices.
// Unique type-compatible inputs are checked independently during body lowering.
pub fn Result<usize,errors::Error> bind_aggregate_results(ref u8[] source,ref mut functions::Table t,usize deadline,ref mut usize fuel){
    var u8[16] selected=[0;16];var usize pending=0;
    var usize f=0;var usize results=0;
    while(f<t.count){
        if(t.aggregate_results[f]!=0){
            results+=1;
            let bool writing=t.aggregate_results[f]>=128;
            var usize found=8;var usize count=0;var usize row=0;
            while(row<t.arities[f]){
                discard budget::visit(fuel,deadline,t.begins[f])?;
                let usize p=f*8+row;
                if(functions::aggregate_borrow(t,p) && (!writing || functions::mutable_aggregate(t,p)) &&
                    t.return_types[f]==t.param_types[p] && t.return_lengths[f]==t.param_lengths[p] && t.return_records[f]==t.param_records[p]){
                    found=row;count+=1;
                }
                row+=1;
            }
            if(count==0){return .err(errors::make(3,t.begins[f]));}
            if(count==1){selected[f]=byte_input(found);}else{pending+=1;}
        }
        f+=1;
    }
    while(pending!=0){
        let usize before=pending;f=0;
        while(f<t.count){
            if(t.aggregate_results[f]!=0 && selected[f]==0){
                discard budget::charge(fuel,t.body_ends[f]-t.bodies[f]+1,t.bodies[f])?;
                var walk::BodyWork body=walk::empty();
                discard walk::start(source,t,f,deadline,ref mut body)?;
                body.names.aggregate=true;body.names.result=t.aggregate_results[f]&128;
                while(!walk::advance(source,t,ref selected,f,ref mut body)?){}
                let u8 origin=walk::selected(ref body);
                if(origin>8){return .err(errors::make(3,t.begins[f]));}
                if(origin!=0){selected[f]=origin;pending-=1;}
            }
            f+=1;
        }
        if(before==pending){return .err(errors::make(3,0));}
    }
    f=0;while(f<t.count){if(selected[f]!=0){let u8 mode=t.aggregate_results[f]&128;t.aggregate_results[f]=mode|selected[f];}f+=1;}
    return .ok(results);
}
fn u8 byte_input(usize row){var u8 result=1;var usize i=0;while(i<row){result+=1;i+=1;}return result;}
