module value_frame_layout;
import value_codec as codec;
import value_properties as value_properties;
import runtime_clock as clock;
import errors as errors;
import metadata_budget as budget;

pub enum Error { Metadata; Type; Layout; Deadline; Fuel; }
struct Slots {
    u8[16] types; u8[16] functions; usize[16] offsets;
    usize[16] widths; usize count; usize largest;
}
// Immutable native byte-layout metadata, never executable IR authority.
pub resource Plan { codec::Layout layout; Slots slots; cleanup { } }

pub fn Result<Plan,Error> retain(ref value_properties::Catalog catalog,
    ref u8[] types,ref u8[] functions,usize function_count){
    return retain_until(catalog,types,functions,function_count,0);
}
pub fn Result<Plan,Error> retain_until(ref value_properties::Catalog catalog,
    ref u8[] types,ref u8[] functions,usize function_count,usize deadline){
    var usize fuel=budget::unlimited();
    return retain_metered(catalog,types,functions,function_count,deadline,ref mut fuel);
}
pub fn Result<Plan,Error> retain_metered(ref value_properties::Catalog catalog,
    ref u8[] types,ref u8[] functions,usize function_count,usize deadline,ref mut usize fuel){
    if(types.len!=16 || functions.len!=16 || function_count==0 || function_count>16){return .err(.Metadata);}
    let codec::Layout layout=switch(codec::retain_metered(catalog,deadline,fuel)){
        case .ok(v):{v}
        case .err(e):{
            return .err(if(e.kind==errors::deadline_kind()){.Deadline}else if(e.kind==4){.Fuel}else{.Layout});
        }
    };
    let Slots slots=derive(ref layout,types,functions,function_count,deadline,fuel)?;
    return .ok(Plan{.layout=layout,.slots=slots});
}
fn Result<usize,Error> visit(usize deadline,ref mut usize fuel){
    if(deadline!=0 && clock::expired(deadline)){return .err(.Deadline);}
    if(!budget::charge(fuel,1,0).is_ok){return .err(.Fuel);}
    return .ok(1);
}
// Keep fallible slot derivation outside the owning Layout scope. The native
// development backend otherwise repeats large cleanup temporaries at each exit.
fn Result<Slots,Error> derive(ref codec::Layout layout,ref u8[] types,ref u8[] functions,
    usize function_count,usize deadline,ref mut usize fuel){
    var Slots slots=Slots{.types=[0;16],.functions=[0;16],.offsets=[0;16],
        .widths=[0;16],.count=function_count,.largest=0};
    var usize[16] alignments=[1;16];var usize i=0;
    while(i<16){
        discard visit(deadline,fuel)?;
        let usize function=functions[i] as usize;let u8 encoded=types[i];
        if(encoded==0){if(function!=0){return .err(.Metadata);}}
        else{
            if(function>=function_count){return .err(.Metadata);}
            let value_properties::Property shape=switch(codec::shape(layout,(encoded as usize)-1)){
                case .ok(v):{v}case .err(_):{return .err(.Type);}
            };
            let usize used=slots.widths[function];
            if(shape.alignment==0 || shape.bytes>1048576 || used>1048576){return .err(.Layout);}
            let usize padding=(shape.alignment-used%shape.alignment)%shape.alignment;
            if(padding>1048576-used){return .err(.Layout);}
            let usize at=used+padding;
            if(shape.bytes>1048576-at){return .err(.Layout);}
            slots.offsets[i]=at;slots.widths[function]=at+shape.bytes;
            slots.types[i]=encoded;slots.functions[i]=functions[i];
            if(shape.alignment>alignments[function]){alignments[function]=shape.alignment;}
            if(shape.bytes>slots.largest){slots.largest=shape.bytes;}
        }i+=1;
    }
    i=0;var usize total=0;while(i<function_count){
        discard visit(deadline,fuel)?;
        let usize used=slots.widths[i];let usize alignment=alignments[i];
        let usize padding=(alignment-used%alignment)%alignment;
        if(padding>1048576-used){return .err(.Layout);}
        let usize size=used+padding;
        if(size>1048576-total){return .err(.Layout);}
        total+=size;slots.widths[i]=size;i+=1;
    }
    return .ok(slots);
}
pub fn ref codec::Layout layout(ref Plan p){return ref p.layout;}
pub fn usize functions(ref Plan p){return p.slots.count;}
pub fn usize largest(ref Plan p){return p.slots.largest;}
pub fn Result<usize,Error> type_id(ref Plan p,usize slot,usize function){
    if(slot>=16 || function>=p.slots.count){return .err(.Metadata);}
    if(p.slots.types[slot]==0 || p.slots.functions[slot] as usize!=function){return .err(.Type);}
    return .ok((p.slots.types[slot] as usize)-1);
}
pub fn Result<usize,Error> offset(ref Plan p,usize slot){
    if(slot>=16){return .err(.Metadata);}
    if(p.slots.types[slot]==0){return .err(.Type);}
    return .ok(p.slots.offsets[slot]);
}
pub fn Result<usize,Error> width(ref Plan p,usize function){
    if(function>=p.slots.count){return .err(.Metadata);}
    return .ok(p.slots.widths[function]);
}
