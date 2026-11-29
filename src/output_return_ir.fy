module output_return_ir;
import ir as ir;
import static_call_ir as images;
import functions as functions;
import reference_call_source as references;
import slice_result_call_ir as calls;
import errors as errors;
import types as types;
import metadata_budget as budget;

// Construction/normalization only. These descriptors contain no proof or live
// tickets. The output adapter must prove the exact normalized CFG and then
// independently ground every original borrowed-result recipe.
pub struct Signature { u8[16] elements; u8[16] parameters; bool borrowed; }
fn errors::Error invalid(usize pc){return errors::make(5,pc);}
pub fn Signature empty(){return Signature{.elements=[0;16],.parameters=[0;16],.borrowed=false};}

// Convert terminal borrowed-result identities on the private lowering
// candidate. The same function and return PC stay pinned during a search.
pub struct LowerWork { usize function; usize pc; usize search; usize count; u8 phase; }
pub fn LowerWork lower_work(){return LowerWork{.function=0,.pc=0,.search=0,.count=0,.phase=0};}

fn Result<bool,errors::Error> search_definition(ref mut ir::Program p,ref mut LowerWork w){
    let usize start=p.starts[w.function];let usize pc=w.pc;let u8 identity=p.code[pc*8+2];
    var usize remaining=16;
    while(w.search>start && remaining!=0){
        w.search-=1;remaining-=1;
        let usize at=w.search*8;
        let u8 op=p.code[at];
        if((op==57 || op==9) && p.code[at+1]==identity){
            p.code[at]=if(op==57){63}else{64};
            p.code[pc*8]=65;w.count+=1;w.pc+=1;w.phase=1;
            return .ok(false);
        }
    }
    if(w.search==start){return .err(errors::make(5,p.offsets[pc]));}
    return .ok(false);
}
pub fn Result<bool,errors::Error> advance_lower(ref mut ir::Program p,ref functions::Table signatures,
    ref mut LowerWork w,ref mut budget::State meter){
    if(w.function==0 && w.phase==0 && (p.count>256 || p.function_count>16 ||
        signatures.count!=p.function_count)){return .err(invalid(0));}
    if(w.function==p.function_count){return .ok(true);}
    if(!budget::admit(meter,4096,w.pc)?){return .ok(false);}
    if(w.phase==2){return search_definition(p,w);}
    let usize f=w.function;
    let usize end=p.ends[f];
    if(w.phase==0){
        if(p.starts[f]>=end || end>p.count){return .err(invalid(0));}
        if(signatures.return_slice_elements[f]==0 || references::result(signatures,f)){
            w.function+=1;return .ok(w.function==p.function_count);
        }
        w.pc=p.starts[f];w.phase=1;
    }
    var usize remaining=16;
    while(w.pc<end && remaining!=0){
        if(p.code[w.pc*8]==8){w.search=w.pc;w.phase=2;return .ok(false);}
        w.pc+=1;remaining-=1;
    }
    if(w.pc==end){w.function+=1;w.phase=0;}
    return .ok(w.function==p.function_count);
}
pub fn Result<usize,errors::Error> lower(ref mut ir::Program p,ref functions::Table signatures){
    var LowerWork w=lower_work();
    while(true){
        var budget::State meter=budget::empty();
        if(advance_lower(p,signatures,ref mut w,ref mut meter)?){return .ok(w.count);}
    }
    return .err(invalid(0));
}

// Bound all reads before the complete canonical proof. Infer exact result tags
// from PREPARE_VIEW and propagate through forwarding edges; cycles without a
// grounded producer fail. Claimed input positions are rechecked independently.
pub fn Result<Signature,errors::Error> signature(ref images::Program unit){
    let ref ir::Program p=ref unit.body;
    if(p.count==0 || p.count>256 || p.function_count==0 || p.function_count>16 || p.entry>=p.function_count){return .err(invalid(0));}
    // Populate local arrays before assembling the returned descriptor.
    var u8[16] elements=[0;16];var u8[16] parameters=[0;16];var bool borrowed=false;var bool[16] used=[false;16];var usize f=0;
    while(f<p.function_count){
        if(p.starts[f]>=p.ends[f] || p.ends[f]>p.count){return .err(invalid(0));}
        var usize pc=p.starts[f];
        while(pc<p.ends[f]){let usize at=pc*8;let u8 op=p.code[at];
            if(op==63 || op==64 || op==65){used[f]=true;borrowed=true;}
            if(op==63){let usize site=p.code[at+2] as usize;
                if(site>=16){return .err(invalid(pc));}let u8 tag=p.slice_elements[site];
                if(!types::scalar(tag&127) || (elements[f]!=0 && elements[f]!=tag)){return .err(invalid(pc));}
                elements[f]=tag;
            }
            if(op==64 && p.code[at+2] as usize>=p.function_count){return .err(invalid(pc));}
            pc+=1;
        }f+=1;
    }
    if(!borrowed){return .ok(Signature{.elements=elements,.parameters=parameters,.borrowed=borrowed});}
    var usize round=0;var bool changed=true;while(round<16 && changed){changed=false;f=0;while(f<p.function_count){var usize pc=p.starts[f];
        while(pc<p.ends[f]){if(p.code[pc*8]==64){let usize target=p.code[pc*8+2] as usize;let u8 tag=elements[target];
            if(!used[target] || (tag!=0 && elements[f]!=0 && tag!=elements[f])){return .err(invalid(pc));}
            if(tag!=0 && elements[f]==0){elements[f]=tag;changed=true;}
        }pc+=1;}f+=1;}round+=1;}
    f=0;while(f<16){if(used[f]){
        let u8 selected=unit.origins[f];
        if(f==p.entry || elements[f]==0 || selected==0 || selected>8 || selected as usize>p.arities[f] ||
            unit.results[f]!=0 || p.return_types[f]!=12){return .err(invalid(p.starts[f]));}
        parameters[f]=selected;
    }f+=1;}return .ok(Signature{.elements=elements,.parameters=parameters,.borrowed=borrowed});
}
// The caller retains the original immutable recipes. Only this private copy
// goes through the existing full output CFG/type/loan/image/input verifier.
pub fn Result<usize,errors::Error> normalize(ref mut images::Program unit,ref Signature signature){
    let usize rewritten=calls::rewrite(ref mut unit.body)?;var usize pc=0;
    while(pc<unit.body.count){let usize at=pc*8;let u8 op=unit.body.code[at];
        if(op==63){unit.body.code[at]=57;}else if(op==64){unit.body.code[at]=9;}else if(op==65){unit.body.code[at]=8;}
        pc+=1;
    }
    var usize f=0;while(f<16){if(signature.elements[f]!=0){unit.origins[f]=0;}f+=1;}return .ok(rewritten);
}
