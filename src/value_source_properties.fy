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

pub fn Result<properties::Plan,errors::Error> inspect_with_budget(ref properties::Catalog catalog,
    usize at,usize deadline,ref mut usize fuel){
    var work::State w=work::empty();
    var budget::State meter=budget::empty();
    while(!w.done){
        if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::charge(fuel,work::compile_fuel_bound(ref w),at)?;
        discard budget::reset(ref mut meter,at)?;
        switch(work::advance(catalog,ref mut w,ref mut meter)){
            case .ok(_):{}
            case .err(_):{return .err(errors::make(3,at));}
        };
    }
    return switch(work::prepared(ref w)){
        case .ok(plan):{.ok(plan)}
        case .err(_):{.err(errors::make(3,at))}
    };
}
