module value_intern_work;
import value_properties as properties;
import value_properties_work as checking;
import metadata_budget as budget;
import runtime_clock as clock;
import errors as errors;

// The owner pins the same catalog through lookup and proof. Only publication
// requires a write, and it follows the last deadline/Fuel check.
pub struct State { properties::Node node; usize at; usize row; u8 phase; }

pub fn State begin(u8 kind,u8 first,u8 second,usize at){
    return State{.node=properties::Node{.kind=kind,.first=first,.second=second,.extent=0},.at=at,.row=0,.phase=0};
}
pub fn Result<usize,errors::Error> prepared(ref State w){
    if(w.phase!=3){return .err(errors::make(5,w.at));}
    return .ok(w.row);
}
pub fn Result<bool,errors::Error> advance_lookup(ref properties::Catalog catalog,ref mut State w,
    ref mut budget::State meter,usize deadline,ref mut usize fuel){
    if(w.phase!=0){return .ok(true);}
    if(meter.last!=0 || !budget::admit(meter,4096,w.at)?){return .ok(false);}
    if(catalog.count>64){return .err(errors::make(3,w.at));}
    if(w.row<catalog.count){
        discard budget::visit(fuel,deadline,w.at)?;
        let properties::Node node=catalog.nodes[w.row];
        if(node.kind==w.node.kind && node.first==w.node.first && node.second==w.node.second && node.extent==0){
            w.phase=3;
            return .ok(true);
        }
        w.row+=1;
        return .ok(false);
    }
    if(catalog.count==64){return .err(errors::make(4,w.at));}
    discard budget::visit(fuel,deadline,w.at)?;
    w.phase=1;
    return .ok(true);
}

// Use separate scratch for misses so an existing identity needs no catalog
// proof state on the native stack. Proof visits see a virtual final row.
pub fn Result<bool,errors::Error> advance_append(ref mut properties::Catalog catalog,ref mut State w,
    ref mut checking::State proof,ref mut budget::State meter,usize deadline,ref mut usize fuel){
    if(w.phase==3){return .ok(true);}
    if(w.phase==0 || catalog.count!=w.row){return .err(errors::make(5,w.at));}
    if(meter.last!=0){return .ok(false);}
    let bool metered=deadline!=0 || *fuel!=budget::unlimited();
    if(w.phase==1){
        if(metered){
            if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
            discard budget::charge(fuel,checking::compile_fuel_bound(proof),w.at)?;
        }
        switch(checking::advance_append(catalog,w.node,proof,meter)){
            case .ok(done):{if(done){w.phase=2;}}
            case .err(_):{return .err(errors::make(3,w.at));}
        };
        return .ok(false);
    }
    if(!budget::admit(meter,4096,w.at)?){return .ok(false);}
    if(metered){discard budget::visit(fuel,deadline,w.at)?;}
    let usize row=w.row;
    catalog.nodes[row]=w.node;
    catalog.count=row+1;
    w.phase=3;
    return .ok(true);
}
fn Result<usize,errors::Error> finish_append(ref mut properties::Catalog catalog,ref mut State w,usize deadline,ref mut usize fuel){
    var checking::State proof=checking::empty();
    var budget::State meter=budget::empty();
    while(w.phase!=3){
        discard budget::reset(ref mut meter,w.at)?;
        discard advance_append(catalog,w,ref mut proof,ref mut meter,deadline,fuel)?;
    }
    return prepared(w);
}
pub fn Result<usize,errors::Error> intern(ref mut properties::Catalog catalog,u8 kind,u8 first,u8 second,
    usize at,usize deadline,ref mut usize fuel){
    var State w=begin(kind,first,second,at);
    var budget::State meter=budget::empty();
    while(w.phase==0){
        discard budget::reset(ref mut meter,at)?;
        discard advance_lookup(catalog,ref mut w,ref mut meter,deadline,fuel)?;
    }
    if(w.phase==3){return prepared(ref w);}
    return finish_append(catalog,ref mut w,deadline,fuel);
}
