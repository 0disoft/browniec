module value_source_properties;
import value_properties as properties;
import value_properties_work as work;
import metadata_budget as budget;
import errors as errors;
import runtime_clock as clock;
// Private compiler adapter. Runtime inspectors keep their existing path.
pub fn Result<properties::Plan,properties::Error> inspect(ref properties::Catalog catalog){
    var work::State w=work::empty();var budget::State meter=budget::empty();
    while(!w.done){switch(budget::reset(ref mut meter,0)){case .ok(_):{}case .err(_):{return .err(.Metadata);}};
        let bool done=work::advance(catalog,ref mut w,ref mut meter)?;}
    return work::prepared(ref w);
}

fn errors::Error invalid(properties::Error problem,usize at,bool signature){
    if(!signature){return errors::make(3,at);}
    let u8 kind=switch(problem){case .Metadata:{5}case .Type:{3}case .Depth:{4}case .Size:{4}};
    return errors::make(kind,at);
}
pub fn Result<properties::Plan,errors::Error> inspect_with_budget(ref properties::Catalog catalog,
    usize at,usize deadline,ref mut usize fuel){
    return inspect_metered(catalog,at,deadline,fuel,false);
}
pub fn Result<usize,errors::Error> validate_signature_with_budget(ref properties::Catalog catalog,
    usize at,usize deadline,ref mut usize fuel){
    let properties::Plan plan=inspect_metered(catalog,at,deadline,fuel,true)?;
    return .ok(plan.count);
}
fn Result<properties::Plan,errors::Error> inspect_metered(ref properties::Catalog catalog,
    usize at,usize deadline,ref mut usize fuel,bool signature){
    var work::State w=work::empty();
    return inspect_proof(catalog,ref mut w,at,deadline,fuel,signature);
}

// Keep the nested proof constructor out of the frame that returns a Plan.
// They otherwise overlap on the deepest supported source control path.
fn Result<properties::Plan,errors::Error> inspect_proof(ref properties::Catalog catalog,
    ref mut work::State w,usize at,usize deadline,ref mut usize fuel,bool signature){
    var budget::State meter=budget::empty();
    while(!w.done){
        if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::charge(fuel,work::compile_fuel_bound(w),at)?;
        discard budget::reset(ref mut meter,at)?;
        switch(work::advance(catalog,w,ref mut meter)){
            case .ok(_):{}
            case .err(e):{return .err(invalid(e,at,signature));}
        };
    }
    return switch(work::prepared(w)){
        case .ok(plan):{.ok(plan)}
        case .err(e):{.err(invalid(e,at,signature))}
    };
}
