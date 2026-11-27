module compile_type_budget;
import ir as ir;
import array_meta as arrays;
import struct_layout as records;
import types as types;
import host_catalog as catalog;
import host_program as host;
import host_wire as wire;
import value_ir as values;
import value_properties as properties;
import metadata_budget as budget;
import runtime_clock as clock;
import errors as errors;

struct Count { bool[143] seen; usize used; usize views; }

fn void add(ref mut Count count,u8 tag){
    if(!count.seen[tag as usize]){count.seen[tag as usize]=true;count.used+=1;}
}
fn void value(ref mut Count count,u8 tag){
    if(types::valid(tag)){
        add(count,tag);
        if(types::tagged(tag)){
            let u8 success=types::payload(tag,1);
            let u8 failure=types::payload(tag,0);
            add(count,success);
            if(failure!=0){add(count,failure);}
        }
    }else if(types::host_result_type(tag)){
        add(count,tag);
        add(count,tag-128);
        add(count,11);
    }
}

fn Result<usize,errors::Error> array_types(ref mut Count count,ref arrays::Catalog catalog,
    usize deadline,ref mut usize fuel){
    var usize i=0;
    while(i<catalog.count){
        discard budget::visit(fuel,deadline,0)?;
        let u8 element=catalog.elements[i];
        let usize length=catalog.lengths[i];
        add(count,element);
        var usize prior=0;
        while(prior<i){
            discard budget::visit(fuel,deadline,0)?;
            if(catalog.elements[prior]==element && catalog.lengths[prior]==length){break;}
            prior+=1;
        }
        if(prior==i){count.used+=1;}
        i+=1;
    }
    return .ok(i);
}

fn void view(ref mut Count count,usize key){
    let usize one=1;let usize bit=one<<key;
    if((count.views&bit)==0){count.views|=bit;count.used+=1;}
}
fn void slice_type(ref mut Count count,u8 element,bool exclusive){
    add(count,element);
    view(count,element as usize+if(exclusive){16}else{0});
}
fn Result<bool,errors::Error> view_types(ref mut Count count,ref ir::Program code,ref u8[] static_kinds,
    usize deadline,ref mut usize fuel){
    var usize site=0;
    while(site<16){
        discard budget::visit(fuel,deadline,0)?;
        if(code.slice_roots[site]!=0 || code.slice_origins[site]!=0){
            let u8 element=switch(ir::slice_element(code,site,0)){
                case .ok(v):{v}case .err(_):{return .ok(false);}
            };
            slice_type(count,element,ir::exclusive(code,site));
        }
        site+=1;
    }
    site=0;
    while(site<static_kinds.len){
        discard budget::visit(fuel,deadline,0)?;
        let u8 kind=static_kinds[site];
        if(kind==1 || kind==3){slice_type(count,10,false);}
        else if(kind==2){view(count,32);}
        site+=1;
    }
    return .ok(true);
}

fn usize upper_bound(ref ir::Program code){
    // 52 scalar/wrapper/nominal identities plus 12 scalar views and one text view.
    return 65+code.arrays.count;
}
pub fn Result<bool,errors::Error> fits(ref ir::Program code,ref u8[] reference_returns,ref u8[] static_kinds,
    usize limit,usize deadline,ref mut usize fuel){
    if(limit>=upper_bound(code)){return .ok(true);}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    var Count count=Count{.seen=[false;143],.used=0,.views=0};
    let bool valid=image_types(ref mut count,code,reference_returns,static_kinds,deadline,fuel)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(valid && count.used<=limit);
}
// The typed source lowerer interns its catalog in dependency order. Scalar,
// array and nominal identities can also appear in the ordinary instruction bank.
pub fn Result<bool,errors::Error> fits_values(ref values::Program unit,usize limit,usize deadline){
    let ref ir::Program code=ref unit.body;
    let ref properties::Catalog exact=ref unit.catalog;
    if(limit>=upper_bound(code)+exact.count+exact.records.count){return .ok(true);}
    var Count count=Count{.seen=[false;143],.used=0,.views=0};
    var usize fuel=budget::unlimited();
    if(!(image_types(ref mut count,code,ref unit.results,b"",deadline,ref mut fuel)?)){return .ok(false);}
    discard record_types(ref mut count,ref exact.records,code.records.layouts.count,deadline,ref mut fuel)?;
    var usize i=0;
    while(i<exact.count){
        discard budget::visit(ref mut fuel,deadline,0)?;
        let properties::Node node=exact.nodes[i];
        if(node.kind==1){add(ref mut count,node.first);}
        else if(node.kind==2){
            add(ref mut count,node.first);
            let usize n=code.arrays.count;
            var usize j=0;
            while(j<n){
                discard budget::visit(ref mut fuel,deadline,0)?;
                if(code.arrays.elements[j]==node.first && code.arrays.lengths[j]==node.extent){break;}
                j+=1;
            }
            if(j==n){count.used+=1;}
        }else if(node.kind>=4){count.used+=1;}
        i+=1;
    }
    if(typed_byte_view(unit,deadline,ref mut fuel)?){slice_type(ref mut count,10,false);}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(count.used<=limit);
}

fn Result<bool,errors::Error> typed_byte_view(ref values::Program unit,usize deadline,ref mut usize fuel){
    var usize r=0;
    while(r<unit.body.registers){
        discard budget::visit(fuel,deadline,0)?;
        if(unit.parameters[r]>=17){return .ok(true);}
        r+=1;
    }
    var usize pc=0;
    while(pc<unit.body.count){
        discard budget::visit(fuel,deadline,0)?;
        if(values::view_operation(unit.body.code[pc*8])){return .ok(true);}
        pc+=1;
    }
    return .ok(false);
}

pub fn Result<bool,errors::Error> fits_host(ref host::Program program,usize limit,usize deadline,ref mut usize fuel){
    let ref ir::Program code=host::code(program);
    if(limit>=upper_bound(code)){return .ok(true);}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    var Count count=Count{.seen=[false;143],.used=0,.views=0};
    let ref u8[] input=if(host::accepts_input(program)){b"\x03"}else{b""};
    if(!(image_types(ref mut count,code,b"",input,deadline,fuel)?)){return .ok(false);}
    let ref catalog::Catalog imports=host::imports(program);
    let usize used=host::requirements(program);
    let usize one=1;
    var usize id=0;
    while(id<catalog::count(imports)){
        discard budget::visit(fuel,deadline,0)?;
        if((used&(one<<id))!=0 && !(host_signature(ref mut count,imports,id,deadline,fuel)?)){return .ok(false);}
        id+=1;
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(count.used<=limit);
}
fn Result<bool,errors::Error> host_signature(ref mut Count count,ref catalog::Catalog imports,usize id,
    usize deadline,ref mut usize fuel){
    let u8 result=switch(catalog::result_tag(imports,id)){
        case .ok(v):{v}case .err(_):{return .ok(false);}
    };
    value(count,128+wire::register_tag(result));
    let usize argc=switch(catalog::parameter_count(imports,id)){
        case .ok(v):{v}case .err(_):{return .ok(false);}
    };
    var usize i=0;
    while(i<argc){
        discard budget::visit(fuel,deadline,0)?;
        let u8 tag=switch(catalog::parameter_tag(imports,id,i)){
            case .ok(v):{v}case .err(_):{return .ok(false);}
        };
        if(tag==7){slice_type(count,10,false);}
        else{value(count,wire::scalar_tag(tag));}
        i+=1;
    }
    return .ok(true);
}

// Nominal declarations have separate identities even with identical fields.
fn Result<bool,errors::Error> image_types(ref mut Count count,ref ir::Program code,
    ref u8[] reference_returns,ref u8[] static_kinds,usize deadline,ref mut usize fuel){
    let ref records::Catalog layouts=ref code.records.layouts;
    var usize r=0;
    while(r<code.registers){
        discard budget::visit(fuel,deadline,0)?;
        value(count,code.types[r]);
        r+=1;
    }
    var usize f=0;
    while(f<code.function_count){
        discard budget::visit(fuel,deadline,0)?;
        if(reference_returns.len==0 || reference_returns[f]==0){value(count,code.return_types[f]);}
        f+=1;
    }
    discard record_types(count,layouts,0,deadline,fuel)?;
    discard array_types(count,ref code.arrays,deadline,fuel)?;
    return view_types(count,code,static_kinds,deadline,fuel);
}

fn Result<usize,errors::Error> record_types(ref mut Count count,ref records::Catalog layouts,
    usize start,usize deadline,ref mut usize fuel){
    var usize r=start;
    while(r<layouts.count){
        discard budget::visit(fuel,deadline,0)?;
        count.used+=1;
        var usize i=0;
        while(i<layouts.fields[r] as usize){
            discard budget::visit(fuel,deadline,0)?;
            let usize field=r*16+i;
            if(layouts.kinds[field]==0){value(count,layouts.types[field]);}
            i+=1;
        }
        r+=1;
    }
    return .ok(r);
}
