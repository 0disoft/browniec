module slice_result_source_origins;
import functions as functions;
import errors as errors;
import lexer as lexer;
import types as types;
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
    bool walking; walk::BodyWork body; u8[16] summaries;
}
pub fn Work empty(){return Work{.round=1,.function=0,.unresolved=16,.changed=false,.done=false,
    .walking=false,.summaries=[0;16],.body=walk::empty()};}

pub fn Result<usize,errors::Error> begin(ref u8[] source,ref mut functions::Table t,usize deadline){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    if(t.count==0 || t.count>16){return .err(errors::make(3,0));}
    var usize f=0;
    while(f<t.count){
        if(t.arities[f]>8 || t.bodies[f]>t.body_ends[f] || t.body_ends[f]>source.len){return .err(errors::make(3,0));}
        f+=1;
    }
    return .ok(t.count);
}

// Advance a statement or expression cursor, block boundary or fixed-point round.
// Keep declaration order within each round. Publish the table only once the
// fixed point is complete, so a failed or abandoned pass leaves it intact.
pub fn Result<bool,errors::Error> advance(ref u8[] source,ref mut functions::Table t,ref mut Work work,
    usize deadline,ref mut usize fuel){
    if(work.done){return .ok(true);}
    var usize f=work.function;
    while(f<t.count && t.return_slice_elements[f]==0){f+=1;}
    if(f==t.count){
        if(!work.changed){
            if(work.unresolved<16){return .err(errors::make(3,t.begins[work.unresolved]));}
            if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
            t.return_slice_inputs=work.summaries;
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
    let u8[16] summaries=work.summaries;
    if(!walk::advance(source,t,ref summaries,f,ref mut work.body)?){return .ok(false);}
    let u8 found=walk::selected(ref work.body);
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    work.walking=false;
    if(found==0){if(work.unresolved==16){work.unresolved=f;}}
    else if(work.summaries[f]!=0 && work.summaries[f]!=found){return .err(errors::make(3,t.begins[f]));}
    else if(work.summaries[f]==0){work.summaries[f]=found;work.changed=true;}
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

struct Projected {u8 origin;usize path;}
fn bool word(ref u8[] source,ref lexer::State s,ref u8[] token){
    return s.kind==2 && lexer::equal(source[s.begin..s.end],token);
}
// A direct projected return seeds the summary. Body lowering authenticates
// the selected root and projection before any return instruction is emitted.
fn Result<Projected,errors::Error> projected_return(ref u8[] source,ref functions::Table t,usize f,usize deadline,ref mut usize fuel){
    let bool writing=t.aggregate_results[f]>=128;
    let bool scalar=types::scalar(t.return_types[f]) && t.return_lengths[f]==0 && t.return_records[f]==0;
    var Projected selected=Projected{.origin=0,.path=0};
    var bool indirect=false;
    var lexer::State s=lexer::empty();s.cursor=t.bodies[f];
    while(s.cursor<t.body_ends[f]){
        discard lexer::next_metered(source,ref mut s,deadline,fuel)?;
        if(word(source,ref s,b"return")){
            var lexer::State probe=lexer::snapshot(ref s);
            discard lexer::next_metered(source,ref mut probe,deadline,fuel)?;
            if(!word(source,ref probe,b"ref")){indirect=true;continue;}
            discard lexer::next_metered(source,ref mut probe,deadline,fuel)?;
            if(writing && word(source,ref probe,b"mut")){discard lexer::next_metered(source,ref mut probe,deadline,fuel)?;}
            while(probe.kind==40){discard lexer::next_metered(source,ref mut probe,deadline,fuel)?;}
            if(probe.kind!=2){indirect=true;continue;}
            let usize begin=probe.begin;let usize end=probe.end;
            discard lexer::next_metered(source,ref mut probe,deadline,fuel)?;
            var bool direct=false;var usize row=0;
            while(row<t.arities[f]){
                let usize p=f*8+row;
                discard budget::visit(fuel,deadline,begin)?;
                if(functions::aggregate_borrow(t,p) && (!writing || functions::mutable_aggregate(t,p)) &&
                    lexer::equal(source[begin..end],source[t.param_begins[p]..t.param_ends[p]])){
                    let usize path=if(scalar && probe.kind==91 && t.param_lengths[p]!=0 && t.param_types[p]==t.return_types[f]){
                        functions::index_projection()
                    }else if(probe.kind==46 && t.param_records[p]!=0){probe.begin+1}else{0};
                    if(path!=0){
                        direct=true;
                        let u8 origin=byte_input(row);
                        if(selected.origin==0){selected=Projected{.origin=origin,.path=path};}
                        else if(selected.origin==origin && selected.path>functions::field_selection() &&
                            path>functions::field_selection() &&
                            !functions::same_field_path(source,ref t.context,selected.path,path,deadline,fuel)?){
                            selected.path=functions::field_selection();
                        }
                    }
                }
                row+=1;
            }
            indirect=indirect || !direct;
        }
    }
    // A call or a named reborrow can select a different field of the same
    // formal. Keep the formal from the seed and let lowering prove each return.
    if(indirect && selected.path>functions::field_selection()){selected.path=functions::field_selection();}
    return .ok(selected);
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
            var usize found=8;var usize count=0;var usize row=0;var bool possible_projection=false;
            var bool alternate_projection=false;
            while(row<t.arities[f]){
                discard budget::visit(fuel,deadline,t.begins[f])?;
                let usize p=f*8+row;
                if(functions::aggregate_borrow(t,p) && (t.param_records[p]!=0 || t.param_lengths[p]!=0)){possible_projection=true;}
                if(functions::aggregate_borrow(t,p) && (!writing || functions::mutable_aggregate(t,p))){
                    if(t.return_types[f]==t.param_types[p] && t.return_lengths[f]==t.param_lengths[p] && t.return_records[f]==t.param_records[p]){
                        found=row;count+=1;
                    }else if(t.param_records[p]!=0 || t.param_lengths[p]!=0){alternate_projection=true;}
                }
                row+=1;
            }
            let Projected projection=if(possible_projection){projected_return(source,t,f,deadline,fuel)?}else{Projected{.origin=0,.path=0}};
            if(projection.origin!=0){selected[f]=projection.origin;t.aggregate_projections[f]=projection.path;}
            else if(count==1 && !alternate_projection && !(t.return_lengths[f]==0 && types::scalar(t.return_types[f]))){
                selected[f]=byte_input(found);
            }else if(count==0 && !possible_projection){return .err(errors::make(3,t.begins[f]));}
            else{pending+=1;}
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
                if(origin!=0){
                    let usize path=walk::selected_path(ref body);
                    if(path==0 && t.return_lengths[f]==0 && types::scalar(t.return_types[f])){return .err(errors::make(3,t.begins[f]));}
                    selected[f]=origin;t.aggregate_projections[f]=path;pending-=1;
                }
            }
            f+=1;
        }
        if(before==pending){return .err(errors::make(3,0));}
    }
    f=0;while(f<t.count){if(selected[f]!=0){let u8 mode=t.aggregate_results[f]&128;t.aggregate_results[f]=mode|selected[f];}f+=1;}
    return .ok(results);
}
fn u8 byte_input(usize row){var u8 result=1;var usize i=0;while(i<row){result+=1;i+=1;}return result;}
