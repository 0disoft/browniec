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

pub struct Count { usize[3] seen; usize used; usize views; }
pub struct ImageWork { Count count; usize index; u8 phase; usize prior; bool array_started; }
pub enum ImageProgress { Pending; Fits; Excess; }

fn Count empty_count(){return Count{.seen=[0;3],.used=0,.views=0};}
pub fn ImageWork image_work(){return ImageWork{.count=empty_count(),.index=0,.phase=0,.prior=0,.array_started=false};}

fn void add(ref mut Count count,u8 tag){
    let usize key=tag as usize;
    let usize word=key/64;
    let usize one=1;
    let usize bit=one<<(key%64);
    if((count.seen[word]&bit)==0){count.seen[word]|=bit;count.used+=1;}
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

fn bool same_array(ref arrays::Catalog catalog,usize a,usize b){
    return catalog.elements[a]==catalog.elements[b] && catalog.lengths[a]==catalog.lengths[b];
}

fn Result<usize,errors::Error> array_types(ref mut Count count,ref arrays::Catalog catalog,
    usize start,usize end,usize deadline,ref mut usize fuel){
    var usize i=start;
    while(i<end){
        discard budget::visit(fuel,deadline,0)?;
        let u8 element=catalog.elements[i];
        add(count,element);
        var usize prior=0;
        while(prior<i){
            discard budget::visit(fuel,deadline,0)?;
            if(same_array(catalog,i,prior)){break;}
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
fn bool slice_site(ref mut Count count,ref ir::Program code,usize site){
    if(code.slice_roots[site]==0 && code.slice_origins[site]==0){return true;}
    let u8 element=switch(ir::slice_element(code,site,0)){
        case .ok(v):{v}case .err(_):{return false;}
    };
    slice_type(count,element,ir::exclusive(code,site));
    return true;
}
fn void static_site(ref mut Count count,u8 kind){
    if(kind==1 || kind==3){slice_type(count,10,false);}
    else if(kind==2){view(count,32);}
}
fn Result<bool,errors::Error> view_sites(ref mut Count count,ref ir::Program code,ref u8[] static_kinds,
    usize start,usize end,usize deadline,ref mut usize fuel){
    var usize site=start;
    while(site<end){
        discard budget::visit(fuel,deadline,0)?;
        if(site<16){
            if(!slice_site(count,code,site)){return .ok(false);}
        }else{static_site(count,static_kinds[site-16]);}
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
    var Count count=empty_count();
    let bool valid=image_types(ref mut count,code,reference_returns,static_kinds,deadline,fuel)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(valid && count.used<=limit);
}

// Finish the current array after at most four charged visits. The declaration
// visit precedes every earlier-shape comparison, as in the synchronous path.
fn Result<usize,errors::Error> advance_array(ref mut ImageWork work,ref arrays::Catalog catalog,
    usize deadline,ref mut usize fuel){
    let usize at=work.index;
    var usize visits=0;
    if(!work.array_started){
        discard budget::visit(fuel,deadline,0)?;
        add(ref mut work.count,catalog.elements[at]);
        work.array_started=true;
        visits=1;
    }
    while(work.prior<at && visits<4){
        discard budget::visit(fuel,deadline,0)?;
        visits+=1;
        if(same_array(catalog,at,work.prior)){
            work.index+=1;work.prior=0;work.array_started=false;
            return .ok(visits);
        }
        work.prior+=1;
    }
    if(work.prior==at){
        work.count.used+=1;
        work.index+=1;work.prior=0;work.array_started=false;
    }
    return .ok(visits);
}

// The cursor includes the declaration visit, followed by its fields in order.
fn Result<usize,errors::Error> advance_record(ref mut ImageWork work,ref records::Catalog layouts,
    usize deadline,ref mut usize fuel){
    let usize index=work.index;
    let usize end=1+(layouts.fields[index] as usize);
    var usize visits=0;
    while(work.prior<end && visits<4){
        discard budget::visit(fuel,deadline,0)?;
        if(work.prior==0){work.count.used+=1;}
        else{
            let usize field=work.prior-1;
            record_field(ref mut work.count,layouts,index,field);
        }
        work.prior+=1;
        visits+=1;
    }
    if(work.prior==end){work.index+=1;work.prior=0;}
    return .ok(visits);
}

// The Engine pins the verified image and keeps the same Fuel balance across
// caller returns. Every advance keeps the synchronous visit/diagnostic order.
pub fn Result<ImageProgress,errors::Error> advance_image(ref mut ImageWork work,ref ir::Program code,
    ref u8[] reference_returns,ref u8[] static_kinds,usize limit,usize deadline,ref mut usize fuel){
    if(limit>=upper_bound(code)){return .ok(.Fits);}
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let ref records::Catalog layouts=ref code.records.layouts;
    let usize start=work.index;
    if(work.phase==0){
        let usize end=if(code.registers-start>16){start+16}else{code.registers};
        discard register_types(ref mut work.count,code,start,end,deadline,fuel)?;
        work.index=end;
        if(end==code.registers){work.phase=1;work.index=0;}
    }else if(work.phase==1){
        discard return_types(ref mut work.count,code,reference_returns,deadline,fuel)?;
        work.phase=2;
    }else if(work.phase==2 && start<layouts.count){
        discard advance_record(work,layouts,deadline,fuel)?;
    }else if(work.phase<=3){
        if(work.phase==2){work.phase=3;work.index=0;}
        if(work.index<code.arrays.count){
            discard advance_array(work,ref code.arrays,deadline,fuel)?;
        }
        if(work.index==code.arrays.count){work.phase=4;work.index=0;}
    }else{
        let usize sites=16+static_kinds.len;
        let usize end=if(sites-start>8){start+8}else{sites};
        let bool valid=view_sites(ref mut work.count,code,static_kinds,start,end,deadline,fuel)?;
        work.index=end;
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if(!valid){return .ok(.Excess);}
        if(end==sites){return .ok(if(work.count.used<=limit){.Fits}else{.Excess});}
    }
    return .ok(.Pending);
}
// The typed source lowerer interns its catalog in dependency order. Scalar,
// array and nominal identities can also appear in the ordinary instruction bank.
pub fn Result<bool,errors::Error> fits_values(ref values::Program unit,usize limit,usize deadline,ref mut usize fuel){
    let ref ir::Program code=ref unit.body;
    let ref properties::Catalog exact=ref unit.catalog;
    if(limit>=upper_bound(code)+exact.count+exact.records.count){return .ok(true);}
    var Count count=empty_count();
    if(!(image_types(ref mut count,code,ref unit.results,b"",deadline,fuel)?)){return .ok(false);}
    discard record_types(ref mut count,ref exact.records,code.records.layouts.count,exact.records.count,deadline,fuel)?;
    var usize i=0;
    while(i<exact.count){
        discard budget::visit(fuel,deadline,0)?;
        let properties::Node node=exact.nodes[i];
        if(node.kind==1){add(ref mut count,node.first);}
        else if(node.kind==2){
            add(ref mut count,node.first);
            let usize n=code.arrays.count;
            var usize j=0;
            while(j<n){
                discard budget::visit(fuel,deadline,0)?;
                if(code.arrays.elements[j]==node.first && code.arrays.lengths[j]==node.extent){break;}
                j+=1;
            }
            if(j==n){count.used+=1;}
        }else if(node.kind>=4){count.used+=1;}
        i+=1;
    }
    if(typed_byte_view(unit,deadline,fuel)?){slice_type(ref mut count,10,false);}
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
    var Count count=empty_count();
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
    discard register_types(count,code,0,code.registers,deadline,fuel)?;
    discard return_types(count,code,reference_returns,deadline,fuel)?;
    discard record_types(count,layouts,0,layouts.count,deadline,fuel)?;
    discard array_types(count,ref code.arrays,0,code.arrays.count,deadline,fuel)?;
    return view_sites(count,code,static_kinds,0,16+static_kinds.len,deadline,fuel);
}

fn Result<usize,errors::Error> register_types(ref mut Count count,ref ir::Program code,
    usize start,usize end,usize deadline,ref mut usize fuel){
    var usize r=start;
    while(r<end){
        discard budget::visit(fuel,deadline,0)?;
        value(count,code.types[r]);
        r+=1;
    }
    return .ok(r);
}

fn Result<usize,errors::Error> return_types(ref mut Count count,ref ir::Program code,
    ref u8[] reference_returns,usize deadline,ref mut usize fuel){
    var usize f=0;
    while(f<code.function_count){
        discard budget::visit(fuel,deadline,0)?;
        if(reference_returns.len==0 || reference_returns[f]==0){value(count,code.return_types[f]);}
        f+=1;
    }
    return .ok(f);
}

fn Result<usize,errors::Error> record_types(ref mut Count count,ref records::Catalog layouts,
    usize start,usize end,usize deadline,ref mut usize fuel){
    var usize r=start;
    while(r<end){
        discard budget::visit(fuel,deadline,0)?;
        count.used+=1;
        var usize i=0;
        while(i<layouts.fields[r] as usize){
            discard budget::visit(fuel,deadline,0)?;
            record_field(count,layouts,r,i);
            i+=1;
        }
        r+=1;
    }
    return .ok(r);
}

fn void record_field(ref mut Count count,ref records::Catalog layouts,usize record,usize index){
    let usize field=record*16+index;
    if(layouts.kinds[field]==0){value(count,layouts.types[field]);}
}
