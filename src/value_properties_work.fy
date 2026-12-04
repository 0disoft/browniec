module value_properties_work;
import value_properties as raw;
import struct_layout_work as records;
import types as scalar;
import metadata_budget as budget;
import errors as errors;
import runtime_clock as clock;
// Owner pins the exact candidate Catalog. Record shape/dependency/layout work
// resumes in its existing kernel; canonical nodes and reserved tails use one row.
pub struct State { raw::Plan result; records::State records; usize row; usize visits; u8 phase; bool done; }
fn raw::Property blank(){return raw::Property{.bytes=0,.alignment=0,.payload_offset=0,.wrapper_depth=0,.copyable=false,.contains_buffer=false};}
fn raw::Property plain(usize size,usize alignment){return raw::Property{.bytes=size,.alignment=alignment,.payload_offset=0,.wrapper_depth=0,.copyable=true,.contains_buffer=false};}
pub fn State empty(){return State{.result=raw::Plan{.count=0,.properties=[blank();64]},.records=records::empty(),.row=0,.visits=0,.phase=0,.done=false};}
pub fn Result<raw::Plan,raw::Error> prepared(ref State w){if(!w.done){return .err(.Metadata);}return .ok(w.result);}

// Use the staged layout for both bounded callers and timed callers.
pub fn Result<raw::Inspected,errors::Error> describe_metered(ref raw::Catalog catalog,usize deadline,ref mut usize fuel){
    var State layout=empty();
    discard finish_metered(catalog,ref mut layout,deadline,fuel)?;
    return .ok(raw::Inspected{.shapes=layout.result,.records=layout.records.plan});
}

fn Result<usize,errors::Error> finish_metered(ref raw::Catalog catalog,
    ref mut State layout,usize deadline,ref mut usize fuel){
    var budget::State meter=budget::empty();
    while(!layout.done){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        let usize cost=if(layout.phase==1){records::description_fuel_bound(ref layout.records)}else{1};
        discard budget::charge(fuel,cost,0)?;
        discard budget::reset(ref mut meter,0)?;
        switch(advance(catalog,layout,ref mut meter)){
            case .ok(_):{}case .err(_):{return .err(errors::make(5,0));}
        };
    }
    return .ok(layout.result.count);
}
// Reuse control storage between private checks without constructing/copying a
// large nested layout/Plan temporary. Clear result rows in separate stages.
pub fn Result<bool,raw::Error> restart(ref mut State w){
    if(!w.done || w.records.active){return .err(.Metadata);}w.done=false;w.row=0;w.visits=0;w.phase=6;w.result.count=0;return .ok(false);
}
fn Result<raw::Property,raw::Error> wrapper(raw::Property a,raw::Property b){
    let usize alignment=if(a.alignment>b.alignment){a.alignment}else{b.alignment};
    let usize payload=if(a.bytes>b.bytes){a.bytes}else{b.bytes};
    let usize depth=if(a.wrapper_depth>b.wrapper_depth){a.wrapper_depth}else{b.wrapper_depth};
    if(depth>=4){return .err(.Depth);}if(payload>65536-alignment){return .err(.Size);}
    let usize used=alignment+payload;let usize padding=(alignment-used%alignment)%alignment;
    if(padding>65536-used){return .err(.Size);}
    return .ok(raw::Property{.bytes=used+padding,.alignment=alignment,.payload_offset=alignment,.wrapper_depth=depth+1,
        .copyable=a.copyable && b.copyable,.contains_buffer=a.contains_buffer || b.contains_buffer});
}
// Record work clears at most 640 scratch entries in its largest stage.
// Other stages inspect or prepare at most one canonical property row.
pub fn usize compile_fuel_bound(ref State w){return if(w.phase==1){1024}else{16};}
pub fn Result<bool,raw::Error> advance(ref raw::Catalog catalog,ref mut State w,ref mut budget::State meter){
    return advance_catalog(catalog,.none,w,meter);
}

// Inspect a prospective append without lending mutable access to the catalog.
pub fn Result<bool,raw::Error> advance_append(ref raw::Catalog catalog,raw::Node node,
    ref mut State w,ref mut budget::State meter){
    if(catalog.count>=64){return .err(.Metadata);}
    return advance_catalog(catalog,.some(node),w,meter);
}

fn Result<bool,raw::Error> advance_catalog(ref raw::Catalog catalog,Option<raw::Node> appended,
    ref mut State w,ref mut budget::State meter){
    if(w.done){return .ok(true);}if(meter.last!=0){return .ok(false);}
    if(w.phase==1){let bool done=switch(records::advance(ref mut w.records,ref catalog.records,meter)){
            case .ok(v):{v}case .err(_):{return .err(.Type);}};
        if(done){w.phase=2;}return .ok(false);}
    let bool admitted=switch(budget::admit(meter,4096,0)){case .ok(v):{v}case .err(_):{return .err(.Metadata);}};
    if(!admitted){return .ok(false);}
    if(w.phase==6){if(w.row==64){w.row=0;w.phase=0;return .ok(false);}let usize i=w.row;w.result.properties[i]=blank();w.row+=1;return .ok(false);}
    if(w.phase==0){if(catalog.count>64){return .err(.Metadata);}w.result.count=catalog.count+switch(appended){case .some(_):{1}case .none:{0}};
        switch(records::begin(ref mut w.records,4096)){case .ok(_):{}case .err(_):{return .err(.Type);}};w.phase=1;return .ok(false);}
    if(w.phase==2){if(w.row==64){w.done=true;return .ok(true);}let usize i=w.row;
        let raw::Node node=if(i==catalog.count){
            switch(appended){case .some(value):{value}case .none:{catalog.nodes[i]}}
        }else{catalog.nodes[i]};w.visits+=1;
        if(i>=w.result.count){if(node.kind!=0 || node.first!=0 || node.second!=0 || node.extent!=0){return .err(.Metadata);}}
        else{if(node.kind<1 || node.kind>7 || (node.kind!=2 && node.extent!=0) || (node.kind!=6 && node.second!=0)){return .err(.Metadata);}
            if(node.kind==1){if(!scalar::scalar(node.first)){return .err(.Type);}let raw::Property p=raw::array(node.first,1)?;w.result.properties[i]=p;}
            else if(node.kind==2){let raw::Property p=raw::array(node.first,node.extent)?;w.result.properties[i]=p;}
            else if(node.kind==3){let usize id=node.first as usize;if(id>=w.records.plan.count){return .err(.Type);}
                let raw::Property p=plain(w.records.plan.bytes[id],w.records.plan.alignments[id]);w.result.properties[i]=p;}
            else if(node.kind==7){if(node.first!=0){return .err(.Metadata);}w.result.properties[i]=plain(1,1);}
            else if(node.kind==4){if(node.first!=0){return .err(.Metadata);}var raw::Property p=plain(8,8);p.copyable=false;p.contains_buffer=true;w.result.properties[i]=p;}
            else{let usize a=node.first as usize;let usize b=node.second as usize;if(a>=i || (node.kind==6 && b>=i)){return .err(.Type);}
                let raw::Property first=w.result.properties[a];let raw::Property second=if(node.kind==6){w.result.properties[b]}else{plain(0,1)};
                let raw::Property p=wrapper(first,second)?;w.result.properties[i]=p;}}
        w.row+=1;return .ok(false);}
    return .err(.Metadata);
}

fn bool equivalent(raw::Node a,raw::Node b,ref usize[] classes){
    if(a.kind!=b.kind || a.extent!=b.extent){return false;}
    if(a.kind==5 || a.kind==6){return classes[a.first as usize]==classes[b.first as usize] &&
        (a.kind!=6 || classes[a.second as usize]==classes[b.second as usize]);}
    return a.first==b.first && a.second==b.second;
}
fn Result<usize,errors::Error> class_visit(usize deadline,ref mut usize fuel){
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return budget::charge(fuel,1,0);
}
// Classify independently in dependency order. Nominal records keep their
// identities, and duplicate structural nodes stop at their first match.
pub fn Result<usize,errors::Error> classify(ref raw::Catalog catalog,usize count,
    ref mut usize[] classes,usize deadline,ref mut usize fuel){
    var usize i=0;while(i<count){
        discard class_visit(deadline,fuel)?;
        var usize identity=i;var usize j=0;
        while(j<i){
            discard class_visit(deadline,fuel)?;
            if(equivalent(catalog.nodes[i],catalog.nodes[j],classes)){
                identity=classes[j];break;
            }
            j+=1;
        }
        classes[i]=identity;i+=1;
    }
    return .ok(count);
}
