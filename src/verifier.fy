module verifier;

import errors as errors;
import runtime_clock as clock;
import metadata_budget as budget;
import ir as ir;
import types as types;
import array_meta as arrays;
import struct_meta as records;
import output_record_metadata_work as record_work;
import struct_verifier as struct_verifier;
import array_verifier as array_verifier;
import array_list_ir as lists;
import output_list_metadata_work as list_work;
import slice_parameters as slice_parameters;
import slice_reborrow_ir as reborrows;
import slice_reborrow_call_ir as reborrow_calls;
import slice_reborrow_admission_ir as executable;
import array_parameters as array_parameters;
import array_results as array_results;
import register_set as registers;
import struct_parameters as struct_parameters;
import struct_results as struct_results;
import static_ir as statics;
import static_image as images;
import static_call_ir as image_calls;
import static_call_sites as image_sites;
import reference_lifetimes as reference_lifetimes;
import place_ir as places;
import copy_ir as copying;
import value_ir as value_ir;
import value_flow as value_flow;
import value_view_flow as value_view_flow;
import output_ir as output_ir;

fn bool readable(ref ir::Program p, ref registers::Set defined, usize r, usize start, usize end) {
    return r >= start && r < end && p.types[r]!=0 && !types::host_storage(p.types[r]) && !p.slots[r] && p.array_parameters[r] == 0 && p.record_parameters[r] == 0 && p.slice_parameters[r] == 0 && registers::contains(defined, r);
}
fn bool pair(ref ir::Program p,usize r,usize start,usize end,u8 result){
    return r>=start && r<end && end-r>=2 && p.types[r]==types::host_result() &&
        p.types[r+1]==result && types::host_result_type(result) && !p.slots[r] && !p.slots[r+1];
}
fn bool merge(ref mut usize[] states, ref mut bool[] seen, ref registers::Set defined, usize target, ref mut usize[] array_states, usize live, ref mut usize[] static_states, usize static_live) {
    if (seen[target] && (array_states[target] != live || static_states[target] != static_live)) { return false; }
    array_states[target] = live;
    static_states[target] = static_live;
    let usize low = states[target * 2];
    let usize high = states[target * 2 + 1];
    states[target * 2] = if (seen[target]) { low & defined.low } else { defined.low };
    states[target * 2 + 1] = if (seen[target]) { high & defined.high } else { defined.high };
    seen[target] = true;
    return true;
}
fn Result<usize, errors::Error> function(ref ir::Program p, usize f, ref records::Prepared shapes, ref reborrows::Sites loans, ref statics::Sites static_sites, bool allow_reborrow_calls, u8 place_kind, ref mut bool[] used_calls,ref value_ir::Sites value_sites,bool host_profile,usize deadline,ref mut usize fuel) {
    let usize start = p.register_starts[f];
    let usize end = p.register_ends[f];
    let usize arity = p.arities[f];
    var usize[512] states = [0; 512];
    var bool[256] seen = [false; 256];
    var usize[256] array_states = [0; 256];
    var usize[256] static_states = [0; 256];
    var registers::Set written = registers::empty();
    var registers::Set defined = registers::empty();
    var usize i = start;
    while (i < end) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if (p.record_parameters[i] == 0 && p.slice_parameters[i] == 0 && static_sites.parameters[i]==0 && value_sites.parameters[i]==0 && !types::valid(p.types[i]) && !(host_profile && (p.types[i]==14 || types::host_storage(p.types[i])))) { return .err(errors::instruction(p.starts[f])); }
        if (i < start + arity) {
            if (p.slots[i]) { return .err(errors::instruction(p.starts[f])); }
            registers::insert(ref mut written, i);
            if (p.array_parameters[i] == 0 && p.record_parameters[i] == 0 && p.slice_parameters[i] == 0 && static_sites.parameters[i]==0 && value_sites.parameters[i]==0) { registers::insert(ref mut defined, i); }
        }
        i += 1;
    }
    let usize borrowed_entry = slice_parameters::initial(p, f)?;
    let bool entered = merge(ref mut states, ref mut seen, ref defined, p.starts[f], ref mut array_states, array_parameters::initial(p, f) | struct_parameters::initial(p, f) | borrowed_entry, ref mut static_states, 0);
    var usize pc = p.starts[f];
    // Solve the forward graph, then check each backedge preserves its target's
    // entry invariant. This bounded inductive proof needs no cyclic worklist.
    while (pc < p.ends[f]) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::prepay(fuel,pc)?;
        if (!seen[pc]) { return .err(errors::instruction(pc)); }
        defined = registers::Set { .low = states[pc * 2], .high = states[pc * 2 + 1] };
        var usize live = array_states[pc];
        var usize static_live = static_states[pc];
        let usize at = pc * 8;
        let u8 op = p.code[at];
        let usize dst = p.code[at + 1] as usize;
        let usize a = p.code[at + 2] as usize;
        let usize b = p.code[at + 3] as usize;
        if(host_profile && (op>=118 && op<=125)){
            if(dst<start || dst>=end || p.slots[dst] || registers::contains(ref written,dst) ||
                (op!=121 && p.code[at+6]!=0) || p.code[at+7]!=0){return .err(errors::instruction(pc));}
            if(op==125){
                if(dst+1>=end || !pair(p,dst,start,end,p.types[dst+1]) ||
                    registers::contains(ref written,dst+1) || b>1 || p.code[at+4]!=0 || p.code[at+5]!=0 ||
                    !readable(p,ref defined,a,start,end) || p.types[a]!=if(b==0){11}else{p.types[dst+1]-128}){
                    return .err(errors::instruction(pc));
                }
                registers::insert(ref mut defined,dst+1);registers::insert(ref mut written,dst+1);
            }else if(op==124){
                if(a<start || a+1>=end || p.types[a]!=types::host_result() ||
                    p.types[a+1]<128 || !types::host_success(p.types[a+1]-128) ||
                    !registers::contains(ref defined,a) || !registers::contains(ref defined,a+1) ||
                    b>2 || p.code[at+4]!=0 || p.code[at+5]!=0){return .err(errors::instruction(pc));}
                let u8 tag=if(b==2){2}else if(b==0){11}else{p.types[a+1]-128};
                if(p.types[dst]!=tag){return .err(errors::instruction(pc));}
            }else if(op==122){
                if(!readable(p,ref defined,a,start,end) || p.types[dst]!=p.types[a] ||
                    b!=0 || p.code[at+4]!=0 || p.code[at+5]!=0){return .err(errors::instruction(pc));}
            }else if(op==119){
                let usize offset=a+256*b;
                let usize length=p.code[at+4] as usize+256*(p.code[at+5] as usize);
                if(p.types[dst]!=14 || offset>p.list_used || length>p.list_used-offset){return .err(errors::instruction(pc));}
            }else if(op==120){
                if(p.types[dst]!=1 || !readable(p,ref defined,a,start,end) || p.types[a]!=14 ||
                    b!=0 || p.code[at+4]!=0 || p.code[at+5]!=0){return .err(errors::instruction(pc));}
            }else{
            let usize count=p.code[at+4] as usize;
            if(count>32 || a>end || count>end-a || (count==0 && a!=0) || (op!=121 && p.code[at+5]!=0)){
                return .err(errors::instruction(pc));
            }
            if(op==123){
                if(dst+1>=end || p.types[dst]!=types::host_result() || p.types[dst+1]<128 ||
                    !types::host_success(p.types[dst+1]-128) || p.slots[dst+1] ||
                    registers::contains(ref written,dst+1)){return .err(errors::instruction(pc));}
            }else if(!types::host_success(p.types[dst])){return .err(errors::instruction(pc));}
            var usize arg=a;
            while(arg<a+count){
                if(!readable(p,ref defined,arg,start,end)){return .err(errors::instruction(pc));}
                arg+=1;
            }
            if(op==121){
                let usize error_dst=p.code[at+5] as usize;
                let usize error_target=p.code[at+6] as usize;
                if(error_target<=pc+1 || error_target>=p.ends[f] || error_dst<start || error_dst>=end ||
                    p.types[error_dst]!=11 || p.slots[error_dst] || error_dst==dst ||
                    registers::contains(ref written,error_dst)){return .err(errors::instruction(pc));}
                var registers::Set error_defined=defined;
                registers::insert(ref mut error_defined,error_dst);registers::insert(ref mut written,error_dst);
                if(!merge(ref mut states,ref mut seen,ref error_defined,error_target,
                    ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            }else if(op==123){
                registers::insert(ref mut defined,dst+1);registers::insert(ref mut written,dst+1);
            }
            }
            registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            if(pc+1>=p.ends[f] || !merge(ref mut states,ref mut seen,ref defined,pc+1,
                ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if(host_profile && op==126){
            if(dst!=0 || b!=0 || p.code[at+4]!=0 || p.code[at+5]!=0 || p.code[at+6]!=0 || p.code[at+7]!=0 ||
                !readable(p,ref defined,a,start,end) || p.types[a]!=14 || pc+1>=p.ends[f] ||
                !merge(ref mut states,ref mut seen,ref defined,pc+1,ref mut array_states,live,
                    ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if(op==116){
            let usize checked=output_ir::inspect(p,static_sites,pc,f,live,static_live)?;
            if(pc+1>=p.ends[f] || !merge(ref mut states,ref mut seen,ref defined,pc+1,
                ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if(op==78){
            if(!static_sites.call_profile){return .err(errors::instruction(pc));}
            if(a>=p.function_count || a==p.entry || b>=p.call_count || used_calls[b] ||
                p.call_arities[b] as usize!=p.arities[a]){return .err(errors::instruction(pc));}
            if((live>>48)!=0){let usize preserved=reborrow_calls::inspect(p,loans,pc,f,live)?;}
            let usize checked=array_parameters::arguments_static(p,a,b,f,ref defined,live,pc,ref static_sites.parameters)?;
            if(static_sites.results[a]!=0){let usize one=1;
                if(dst>=16 || static_sites.definitions[dst]!=pc || static_sites.functions[dst]!=f ||
                    static_sites.kinds[dst]!=static_sites.results[a] || (static_live&(one<<dst))!=0){return .err(errors::instruction(pc));}
                static_live|=one<<dst;
            }else if(p.array_results[a]!=0 || p.record_results[a]!=0){
                live=if(p.record_results[a]!=0){struct_results::call(p,a,dst,f,live,pc)?}else{array_results::call(p,a,dst,f,live,pc)?};
            }else if(p.return_types[a]==13){
                if(dst!=0){return .err(errors::instruction(pc));}
            }else{
                if(dst<start || dst>=end || p.slots[dst] || registers::contains(ref written,dst) ||
                    p.types[dst]!=p.return_types[a] || !types::valid(p.types[dst])){return .err(errors::instruction(pc));}
                registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            }
            used_calls[b]=true;
            if(pc+1>=p.ends[f] || !merge(ref mut states,ref mut seen,ref defined,pc+1,
                ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if(op==79){let usize one=1;
            if(static_sites.results[f]==0 || live!=0 || a>=16 || static_live!=(one<<a) ||
                static_sites.functions[a]!=f || (static_sites.kinds[a]!=static_sites.results[f] &&
                !(static_sites.results[f]==3 && static_sites.kinds[a]==1))){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if (statics::operation(op)) {
            static_live = statics::step(p, static_sites, pc, f, ref mut defined, ref mut written, static_live)?;
            if (pc + 1 >= p.ends[f] || !merge(ref mut states, ref mut seen, ref defined, pc + 1,
                ref mut array_states, live, ref mut static_states, static_live)) { return .err(errors::instruction(pc)); }
            pc += 1; continue;
        }
        if(value_ir::operation(op)){
            if(!value_sites.enabled){return .err(errors::instruction(pc));}
            if(op==94 || op==113){
                if(live!=0 || static_live!=0 || value_sites.results[f]==0 ||
                    (op==94 && value_sites.results[f]>16) || (op==113 && value_sites.results[f]<17)){return .err(errors::instruction(pc));}
                pc+=1;continue;
            }
            if(op==93 || op==114){
                if(a>=p.function_count || a==p.entry || b>=p.call_count || used_calls[b] ||
                    p.call_arities[b] as usize!=p.arities[a]){return .err(errors::instruction(pc));}
                if((live>>48)!=0){let usize preserved=reborrow_calls::inspect(p,loans,pc,f,live)?;}
                let usize checked=array_parameters::arguments_values(p,a,b,f,ref defined,live,pc,ref value_sites.parameters)?;
                if(value_sites.results[a]!=0){
                    // Independent owner/view CFGs prove the result's separate
                    // namespace. A view result never defines a scalar word.
                }else if(p.array_results[a]!=0 || p.record_results[a]!=0){
                    live=if(p.record_results[a]!=0){struct_results::call(p,a,dst,f,live,pc)?}else{array_results::call(p,a,dst,f,live,pc)?};
                }else if(p.return_types[a]==13){if(dst!=0){return .err(errors::instruction(pc));}}
                else{
                    if(dst<start || dst>=end || p.slots[dst] || registers::contains(ref written,dst) ||
                        p.types[dst]!=p.return_types[a] || !types::valid(p.types[dst])){return .err(errors::instruction(pc));}
                    registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
                }
                used_calls[b]=true;
            }else if(op==105 || op==106){
                let usize hi=p.code[at+4] as usize;
                if(!readable(p,ref defined,b,start,end) || p.types[b]!=12 ||
                    !readable(p,ref defined,hi,start,end) || p.types[hi]!=12){return .err(errors::instruction(pc));}
            }else if(op==99 || op==100 || op==110 || op==111){
                if(dst<start || dst>=end || p.types[dst]!=if(op==99 || op==110){12}else{10} || p.slots[dst] ||
                    value_sites.parameters[dst]!=0 || p.array_parameters[dst]!=0 ||
                    p.record_parameters[dst]!=0 || p.slice_parameters[dst]!=0 ||
                    registers::contains(ref written,dst)){return .err(errors::instruction(pc));}
                if((op==100 || op==111) && (!readable(p,ref defined,b,start,end) || p.types[b]!=12)){return .err(errors::instruction(pc));}
                registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            }else if(op==101){
                if(!readable(p,ref defined,a,start,end) || p.types[a]!=12 ||
                    !readable(p,ref defined,b,start,end) || p.types[b]!=10){return .err(errors::instruction(pc));}
            }else if(op==102 || op==103){
                if(!readable(p,ref defined,b,start,end) || p.types[b]!=if(op==102){10}else{12}){return .err(errors::instruction(pc));}
            }else if(op==98 || op==127 || op==128){
                // The independent typed CFGs prove the live wrapper or view and
                // canonical operands. Define one fresh ordinary bool here.
                if(dst<start || dst>=end || p.types[dst]!=2 || p.slots[dst] ||
                    value_sites.parameters[dst]!=0 || p.array_parameters[dst]!=0 ||
                    p.record_parameters[dst]!=0 || p.slice_parameters[dst]!=0 ||
                    registers::contains(ref written,dst)){return .err(errors::instruction(pc));}
                registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            }else if(op==130 || op==131){
                if(!readable(p,ref defined,a,start,end) || (op==131 && !readable(p,ref defined,b,start,end))){return .err(errors::instruction(pc));}
            }else if(op==132){
                if(!readable(p,ref defined,b,start,end) || dst<start || dst>=end || registers::contains(ref written,dst)){return .err(errors::instruction(pc));}
                registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            }else if(op==96){
                if(dst<start || dst>=end || p.slots[dst] || registers::contains(ref written,dst) ||
                    a>=16 || value_sites.scalar_tags[a]==0 || p.types[dst]!=value_sites.scalar_tags[a]){return .err(errors::instruction(pc));}
                registers::insert(ref mut defined,dst);registers::insert(ref mut written,dst);
            }else if(op==97){
                if(dst>=16 || value_sites.scalar_tags[dst]==0 || !readable(p,ref defined,a,start,end) ||
                    p.types[a]!=value_sites.scalar_tags[dst]){return .err(errors::instruction(pc));}
            }else if(op==92){
                if(!merge(ref mut states,ref mut seen,ref defined,p.code[at+4] as usize,
                    ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            }
            if(pc+1>=p.ends[f] || !merge(ref mut states,ref mut seen,ref defined,pc+1,
                ref mut array_states,live,ref mut static_states,static_live)){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if ((op == 8 || op == 39 || op == 50 || op==82) && static_live != 0) { return .err(errors::instruction(pc)); }
        if (op < 1 || (op > 62 && op!=80 && op!=81 && op!=82 && !places::operation(op)) || (!places::operation(op) && op != 52 && ((op!=24 && op!=47 && op!=49 && op!=53 && op!=59 && op!=61 && !(op>=83 && op<=85) && p.code[at + 4] != 0) ||
            (op!=47 && !(op>=83 && op<=85 && p.code[at+4]==2) && p.code[at + 5] != 0) || p.code[at + 6] != 0 || p.code[at + 7] != 0))) { return .err(errors::instruction(pc)); }
        // Strict analysis retains its gate; executable proof may admit this CALL.
        if(op==9 && (live>>48)!=0) {
            if(!allow_reborrow_calls){return .err(errors::instruction(pc));}
            let usize preserved=reborrow_calls::inspect(p,loans,pc,f,live)?;
        }
        if (op==25) {
            if(dst!=0 || a!=0 || b!=0) {return .err(errors::instruction(pc));}
            pc+=1; continue;
        }
        if (op==24) {
            let usize target=p.code[at+4] as usize;
            if(!readable(p,ref defined,a,start,end) || !types::tagged(p.types[a]) || b>1 || target<=pc || target>=p.ends[f]) {return .err(errors::instruction(pc));}
            let u8 tag=types::payload(p.types[a],p.code[at+3]);
            if(tag==0) {if(dst!=0) {return .err(errors::instruction(pc));}}
            else if(dst<start || dst>=end || p.slots[dst] || registers::contains(ref written, dst) || p.types[dst]!=tag) {return .err(errors::instruction(pc));}
            // The mismatch path receives no payload definition.
            if (!merge(ref mut states,ref mut seen,ref defined,target,ref mut array_states,live,ref mut static_states,static_live)) {return .err(errors::instruction(pc));}
            if(tag!=0) {registers::insert(ref mut defined, dst);registers::insert(ref mut written, dst);}
            if(pc+1>=p.ends[f]) {return .err(errors::instruction(pc));}
            if (!merge(ref mut states,ref mut seen,ref defined,pc+1,ref mut array_states,live,ref mut static_states,static_live)) {return .err(errors::instruction(pc));}
            pc+=1; continue;
        }
        if(op==50) {
            if(dst!=0 || b!=0) {return .err(errors::instruction(pc));}
            let usize returned=struct_results::returned(p,a,f,live,pc)?;
            pc+=1;continue;
        }
        if(op==39) {
            if(dst!=0 || b!=0) {return .err(errors::instruction(pc));}
            let usize returned=array_results::returned(p,a,f,live,pc)?;
            pc+=1;continue;
        }
        if(op==82){
            if(p.return_types[f]!=13 || p.array_results[f]!=0 || p.record_results[f]!=0 ||
                live!=0 || dst!=0 || a!=0 || b!=0){return .err(errors::instruction(pc));}
            pc+=1;continue;
        }
        if (op == 8) {
            if(p.array_results[f]!=0 || p.record_results[f]!=0) {return .err(errors::instruction(pc));}
            if(live!=0 || dst!=0 || b!=0){return .err(errors::instruction(pc));}
            let u8 result=p.return_types[f];
            if(host_profile && types::host_result_type(result)){
                if(!pair(p,a,start,end,result) || !registers::contains(ref defined,a) || !registers::contains(ref defined,a+1)){
                    return .err(errors::instruction(pc));
                }
            }else if(!readable(p,ref defined,a,start,end) || p.types[a]!=result){
                return .err(errors::instruction(pc));
            }
            pc += 1; continue;
        }
        if (op == 22) {
            if (dst != 0 || b != 0 || a < p.starts[f] || a >= pc || !seen[a] || live != array_states[a] || static_live != static_states[a]) { return .err(errors::instruction(pc)); }
            if ((states[a * 2] & defined.low) != states[a * 2] ||
                (states[a * 2 + 1] & defined.high) != states[a * 2 + 1]) { return .err(errors::instruction(pc)); }
            pc+=1; continue;
        }
        if(places::operation(op)){
            if(p.code[at+4]>place_kind){return .err(errors::instruction(pc));}
            let usize checked=places::step(p,shapes,pc,f,ref mut defined,ref mut written,live)?;
        }else if(op==80 || op==81){
            live=array_verifier::step(p,pc,f,ref mut defined,ref mut written,live)?;
        }else if (op >= 54) {
            live = reborrows::step(p, loans, pc, f, ref mut defined, ref mut written, live)?;
        } else if(op==9 && a<p.function_count && p.return_types[a]==13){
            if(dst!=0 || b>=p.call_count || used_calls[b] || a==p.entry || p.call_arities[b] as usize!=p.arities[a]){return .err(errors::instruction(pc));}
            let usize checked=array_parameters::arguments(p,a,b,f,ref defined,live,pc)?;used_calls[b]=true;
        } else if(op==9 && a<p.function_count && (p.array_results[a]!=0 || p.record_results[a]!=0)) {
            if(b>=p.call_count || used_calls[b] || a==p.entry || p.call_arities[b] as usize!=p.arities[a]) {return .err(errors::instruction(pc));}
            let usize checked=array_parameters::arguments(p,a,b,f,ref defined,live,pc)?;
            live=if(p.record_results[a]!=0){struct_results::call(p,a,dst,f,live,pc)?}
                else{array_results::call(p,a,dst,f,live,pc)?};
            used_calls[b]=true;
        } else if (op >= 41 && op!=51 && op!=52 && op!=53) {
            live = struct_verifier::step(p, shapes, pc, f, ref mut defined, ref mut written, live)?;
        } else if (op >= 33) {
            live = array_verifier::step(p, pc, f, ref mut defined, ref mut written, live)?;
        } else if (op >= 19 && op <= 21) {
            let usize target = if (op == 19) { a } else { b };
            if (dst != 0 || target <= pc || target >= p.ends[f]) { return .err(errors::instruction(pc)); }
            if (op == 19) {
                if (b != 0) { return .err(errors::instruction(pc)); }
            } else {
                if (!readable(p, ref defined, a, start, end) || p.types[a] != 2) { return .err(errors::instruction(pc)); }
            }
            if (!merge(ref mut states, ref mut seen, ref defined, target, ref mut array_states, live, ref mut static_states, static_live)) {return .err(errors::instruction(pc));}
            if (op == 19) { pc += 1; continue; }
        } else if (op == 18) {
            if (dst < start || dst >= end || !p.slots[dst] || b != 0 || !readable(p, ref defined, a, start, end)) { return .err(errors::instruction(pc)); }
            if (p.types[dst] != p.types[a]) { return .err(errors::instruction(pc)); }
            registers::insert(ref mut defined, dst); registers::insert(ref mut written, dst);
        } else {
            if (dst < start || dst >= end || p.slots[dst] || registers::contains(ref written, dst)) { return .err(errors::instruction(pc)); }
            if (op == 1) {
                if (!types::scalar(p.types[dst])) { return .err(errors::instruction(pc)); }
                if (a >= p.constant_count || b != 0) { return .err(errors::instruction(pc)); }
                if (types::integer(p.types[dst]) && !types::fits(p.types[dst],p.constants[a])) { return .err(errors::instruction(pc)); }
                if (p.types[dst] == 2 && p.constants[a] != 0 && p.constants[a] != 1) { return .err(errors::instruction(pc)); }
            } else if (op == 26) {
                if(b!=0 || !readable(p,ref defined,a,start,end) || !types::widening(p.types[a],p.types[dst])) {return .err(errors::instruction(pc));}
            } else if (op == 23) {
                if (!types::tagged(p.types[dst]) || b>1) {return .err(errors::instruction(pc));}
                let u8 tag=types::payload(p.types[dst],p.code[at + 3]);
                if (tag==0) {if(a!=0) {return .err(errors::instruction(pc));}}
                else if (!readable(p,ref defined,a,start,end) || p.types[a]!=tag) {return .err(errors::instruction(pc));}
            } else if (op == 9) {
                if (a >= p.function_count || b >= p.call_count || used_calls[b] || ((p.arrays.count != 0 || p.records.count != 0) && a == p.entry)) { return .err(errors::instruction(pc)); }
                let usize count = p.call_arities[b] as usize;
                if(count!=p.arities[a] || count>8){return .err(errors::instruction(pc));}
                let u8 result=p.return_types[a];
                if(host_profile && types::host_result_type(result)){
                    if(!pair(p,dst,start,end,result) || registers::contains(ref written,dst+1)){
                        return .err(errors::instruction(pc));
                    }
                    registers::insert(ref mut defined,dst+1);registers::insert(ref mut written,dst+1);
                }else if(p.types[dst]!=result){return .err(errors::instruction(pc));}
                let usize checked = array_parameters::arguments(p, a, b, f, ref defined, live, pc)?;
                used_calls[b] = true;
            } else if (op == 17) {
                if (a < start || a >= end || !p.slots[a] || !registers::contains(ref defined, a) || b != 0) { return .err(errors::instruction(pc)); }
                if (p.types[dst] != p.types[a]) { return .err(errors::instruction(pc)); }
            } else {
                if (!readable(p, ref defined, a, start, end)) { return .err(errors::instruction(pc)); }
                if (op == 7 || op == 10 || op == 27) {
                    let u8 expected = if (op == 7 || op == 27) { p.types[a] } else { 2 };
                    if(op==7 && !types::signed(expected)) {return .err(errors::instruction(pc));}
                    if(op==27 && !types::integer(expected)) {return .err(errors::instruction(pc));}
                    if (b != 0 || p.types[a] != expected || p.types[dst] != expected) { return .err(errors::instruction(pc)); }
                } else {
                    if (!readable(p, ref defined, b, start, end)) { return .err(errors::instruction(pc)); }
                    if (!types::scalar(p.types[a]) || p.types[a] != p.types[b] || p.types[dst] != if (op >= 11 && op <= 16) { 2 } else { p.types[a] }) { return .err(errors::instruction(pc)); }
                    if (op != 11 && op != 12 && !types::integer(p.types[a])) { return .err(errors::instruction(pc)); }
                }
            }
            registers::insert(ref mut defined, dst); registers::insert(ref mut written, dst);
        }
        if (pc + 1 >= p.ends[f]) { return .err(errors::instruction(pc)); }
        if (!merge(ref mut states, ref mut seen, ref defined, pc + 1, ref mut array_states, live, ref mut static_states, static_live)) {return .err(errors::instruction(pc));}
        pc += 1;
    }
    i = start;
    while (i < end) { if (!registers::contains(ref written, i)) { return .err(errors::instruction(pc)); } i += 1; }
    return .ok(end - start);
}

fn Result<reborrows::Sites, errors::Error> validate(ref ir::Program p,bool allow_reborrow_calls, u8 place_kind, ref statics::Sites static_sites) {
    let value_ir::Sites values=value_ir::empty();return validate_values(p,allow_reborrow_calls,place_kind,static_sites,ref values);
}
fn Result<reborrows::Sites,errors::Error> validate_values(ref ir::Program p,bool allow_reborrow_calls,
    u8 place_kind,ref statics::Sites static_sites,ref value_ir::Sites value_sites){
    return validate_values_mode(p,allow_reborrow_calls,place_kind,static_sites,value_sites,0,false,0);
}
fn Result<reborrows::Sites,errors::Error> validate_values_mode(ref ir::Program p,bool allow_reborrow_calls,
    u8 place_kind,ref statics::Sites static_sites,ref value_ir::Sites value_sites,u8 entry_kind,bool host_profile,usize deadline){
    var usize fuel=budget::unlimited();
    return validate_values_metered(p,allow_reborrow_calls,place_kind,static_sites,value_sites,entry_kind,host_profile,deadline,ref mut fuel);
}
fn Result<reborrows::Sites,errors::Error> validate_values_metered(ref ir::Program p,bool allow_reborrow_calls,
    u8 place_kind,ref statics::Sites static_sites,ref value_ir::Sites value_sites,u8 entry_kind,bool host_profile,usize deadline,ref mut usize fuel){
    var Validation state=begin_validation(p,static_sites,value_sites,entry_kind,host_profile,deadline,fuel)?;
    while(state.next<p.function_count){
        discard validate_next_function(p,ref mut state,static_sites,value_sites,allow_reborrow_calls,place_kind,host_profile,deadline,fuel)?;
    }
    discard finish_validation(p,ref state,deadline,fuel)?;
    return .ok(state.loans);
}

pub struct Validation {
    records::Prepared shapes; reborrows::Sites loans; bool[32] used_calls; usize next;
}

fn Result<Validation,errors::Error> begin_validation(ref ir::Program p,ref statics::Sites static_sites,
    ref value_ir::Sites value_sites,u8 entry_kind,bool host_profile,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let bool buffer_output=entry_kind==6 || entry_kind==7;
    if (p.count == 0 || p.count > 256 || (!buffer_output && p.registers==0) || p.registers > 128 || p.constant_count > 128 ||
        p.function_count == 0 || p.function_count > 16 || p.entry >= p.function_count || p.call_count > 32) { return .err(errors::absent(5,0)); }
    discard budget::prepay(fuel,0)?;
    discard arrays::validate_until(ref p.arrays,deadline)?;
    if(host_profile){if(p.list_used>4096){return .err(errors::absent(5,0));}}
    else{let usize list_metadata=list_work::inspect_until(p,deadline)?;}
    let records::Prepared shapes = record_work::prepare_until(ref p.records,deadline)?;
    var usize id = 0;
    while (id < 16) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if ((id < p.arrays.count && p.array_functions[id] as usize >= p.function_count) ||
            (id >= p.arrays.count && p.array_functions[id] != 0) ||
            (id < p.records.count && p.record_functions[id] as usize >= p.function_count) ||
            (id >= p.records.count && p.record_functions[id] != 0)) { return .err(errors::absent(5,0)); }
        if (p.slice_roots[id] as usize > p.arrays.count) { return .err(errors::absent(5,0)); }
        id += 1;
    }
    let bool entry_input=entry_kind!=0 && entry_kind!=6;
    if(p.return_types[p.entry]!=(if(buffer_output){0}else if(entry_kind==5 || entry_kind==9){9}else{1})){return .err(errors::absent(5,0));}
    if(entry_input){
        let usize first=p.register_starts[p.entry];
        if(entry_kind==8 || entry_kind==9){
            let usize n=p.arities[p.entry];
            if(n==0 || n>8 || first>=p.registers || n>p.registers-first || p.arrays.count!=0 || p.records.count!=0){
                return .err(errors::absent(5,0));
            }
            var usize i=first;
            while(i<first+n){
                if((p.types[i]!=1 && p.types[i]!=9) || p.array_parameters[i]!=0 ||
                    p.record_parameters[i]!=0 || p.slice_parameters[i]!=0){return .err(errors::absent(5,0));}
                i+=1;
            }
        }else if(p.arities[p.entry]!=1 || first>=p.registers){return .err(errors::absent(5,0));}
        if(entry_kind==1 && static_sites.parameters[first]!=3){return .err(errors::absent(5,0));}
        if((entry_kind==4 || entry_kind==7) && (value_sites.parameters[first]<17 || value_sites.parameters[first]>32)){
            return .err(errors::absent(5,0));
        }
        if(entry_kind==3 && (p.types[first]!=14 || p.array_parameters[first]!=0 ||
            p.record_parameters[first]!=0 || p.slice_parameters[first]!=0)){return .err(errors::absent(5,0));}
        if((entry_kind==2 || entry_kind==5) && (p.types[first]!=(if(entry_kind==5){9}else{1}) || p.array_parameters[first]!=0 || p.record_parameters[first]!=0 ||
            p.slice_parameters[first]!=0 || p.arrays.count!=0 || p.records.count!=0)){return .err(errors::absent(5,0));}
    }
    else if(p.arities[p.entry]!=0){return .err(errors::absent(5,0));}
    var usize f = 0;
    var usize code_end = 0;
    var usize register_end = 0;
    while (f < p.function_count) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if (p.record_results[f]==0 && static_sites.results[f]==0 && value_sites.results[f]==0 && p.return_types[f]!=13 && !types::valid(p.return_types[f]) &&
            !(host_profile && types::host_result_type(p.return_types[f]))) { return .err(errors::instruction(code_end)); }
        if (p.starts[f] != code_end || p.ends[f] <= code_end || p.ends[f] > p.count ||
            p.register_starts[f] != register_end || p.register_ends[f] < register_end ||
            p.register_ends[f] > p.registers || p.arities[f] > 8 ||
            p.arities[f] > p.register_ends[f] - register_end) { return .err(errors::instruction(code_end)); }
        code_end = p.ends[f]; register_end = p.register_ends[f]; f += 1;
    }
    if (code_end != p.count || register_end != p.registers) { return .err(errors::absent(5,0)); }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::prepay(fuel,0)?;
    let usize copy_metadata=copying::metadata_until(p,deadline)?;
    let usize external_count=if(entry_kind==8 || entry_kind==9){p.arities[p.entry]}else if(entry_input){1}else{0};
    let usize borrowed_parameters = slice_parameters::metadata_arity(p,external_count,deadline)?;
    let reborrows::Sites loans = reborrows::metadata_until(p,deadline)?;
    let usize parameters = array_parameters::metadata_until(p,deadline)?;
    let usize record_parameters = struct_parameters::metadata_until(p,deadline)?;
    let usize results = array_results::metadata_until(p,deadline)?;
    let usize record_results = struct_results::metadata_until(p,deadline)?;
    return .ok(Validation{.shapes=shapes,.loans=loans,.used_calls=[false;32],.next=0});
}

fn Result<usize,errors::Error> validate_next_function(ref ir::Program p,ref mut Validation state,
    ref statics::Sites statics,ref value_ir::Sites values,bool allow_reborrow_calls,u8 place_kind,bool host_profile,
    usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let usize f=state.next;
    discard budget::prepay(fuel,p.starts[f])?;
    var bool[32] used_calls=state.used_calls;
    discard function(p,f,ref state.shapes,ref state.loans,statics,allow_reborrow_calls,place_kind,
        ref mut used_calls,values,host_profile,deadline,fuel)?;
    state.used_calls=used_calls;
    state.next+=1;
    return .ok(state.next);
}

fn Result<usize,errors::Error> finish_validation(ref ir::Program p,ref Validation state,
    usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::prepay(fuel,0)?;
    let usize selected_places=places::inspect_prepared_until(p,ref state.shapes,deadline)?;
    var usize call = 0;
    while (call < p.call_count) {
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if (!state.used_calls[call]) { return .err(errors::absent(5,0)); }
        call += 1;
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(0);
}

// Analysis only: full typed-value/Dead CFG plus the canonical scalar, ordinary
// owner/loan/CALL and pending-place proof. No retained or executable admission.
pub struct ValueProof { value_ir::Prepared values; reborrows::Sites loans; }
pub fn Result<ValueProof,errors::Error> inspect_values(ref value_ir::Program unit){
    return inspect_value_entry(unit,false);
}
pub fn Result<ValueProof,errors::Error> inspect_input_values(ref value_ir::Program unit){
    return inspect_value_entry(unit,true);
}
pub fn Result<ValueProof,errors::Error> inspect_value_entry(ref value_ir::Program unit,bool input){
    return inspect_value_entry_until(unit,input,0);
}
pub fn Result<ValueProof,errors::Error> inspect_value_entry_until(ref value_ir::Program unit,bool input,usize deadline){
    var usize fuel=budget::unlimited();
    return inspect_value_entry_metered(unit,input,deadline,ref mut fuel);
}
pub fn Result<ValueProof,errors::Error> inspect_value_entry_metered(ref value_ir::Program unit,bool input,
    usize deadline,ref mut usize fuel){
    return inspect_value_profile(unit,input,false,deadline,fuel);
}
pub fn Result<ValueProof,errors::Error> inspect_value_profile(ref value_ir::Program unit,bool input,bool buffer,
    usize deadline,ref mut usize fuel){
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let value_ir::Prepared values=value_ir::prepare_entry_profile(unit,input,buffer,deadline,fuel)?;
    let usize flow=value_flow::inspect_metered(unit,ref values,deadline,fuel)?;
    let statics::Sites statics=statics::empty();
    let u8 entry=if(buffer){if(input){7}else{6}}else if(input){4}else{0};
    let reborrows::Sites loans=validate_values_metered(ref unit.body,true,4,ref statics,ref values.sites,
        entry,false,deadline,fuel)?;
    let usize views=value_view_flow::inspect_metered(unit,ref values,deadline,fuel)?;
    if(deadline!=0 && clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(ValueProof{.values=values,.loans=loans});
}

// Ordinary entry points carry no Static authority and keep rejecting 69-79.
fn Result<reborrows::Sites,errors::Error> plain(ref ir::Program p,bool calls) {
    let statics::Sites sites = statics::empty(); return validate(p,calls,4,ref sites);
}
// Analysis-only slice-place proof carries no executable receipt, image or
// retained result authority. Executable entry points additionally prove CALL
// admission and use the metered coordinator-bound dispatch in both drivers.
pub fn Result<usize,errors::Error> inspect_slice_places(ref ir::Program p){
    let statics::Sites sites=statics::empty();
    let reborrows::Sites loans=validate(p,true,1,ref sites)?;return .ok(p.count);
}

// Analysis-only complete proof for aggregate SELECT/STORE/REPLACE. No image,
// retained Program, metered adapter or executable authority is returned.
pub fn Result<usize,errors::Error> inspect_aggregate_places(ref ir::Program p){
    let statics::Sites sites=statics::empty();
    let reborrows::Sites loans=validate(p,true,4,ref sites)?;return .ok(p.count);
}

// Record-place analysis uses the same complete proof as executable admission.
// Storage adapters alone still confer no execution or image authority.
pub fn Result<usize,errors::Error> inspect_record_places(ref ir::Program p){
    let statics::Sites sites=statics::empty();
    let reborrows::Sites loans=validate(p,true,2,ref sites)?;return .ok(p.count);
}

// Analysis-only preparation: exact image bytes plus ordinary metadata, scalar
// definitions, owners/loans and CFG proof. Static joins/backedges use their own
// live-state plane. This neither pins an image nor admits Static VM execution.
pub fn Result<statics::Sites,errors::Error> inspect_statics(ref ir::Program p,ref images::Image image) {
    let statics::Sites sites = statics::definitions(p,image)?;
    let reborrows::Sites loans = validate(p,true,4,ref sites)?; return .ok(sites);
}

// Strict inspection keeps its historical suspended-CALL analysis gate.
pub fn Result<usize, errors::Error> inspect(ref ir::Program p) {
    let reborrows::Sites sites=plain(p,false)?;return .ok(p.count);
}
// Public admission returns the exact forest produced by the complete proof.
// Unsupported derived CALL shapes reject in every function before guest effects.
fn Result<usize,errors::Error> executable_calls(ref ir::Program p,ref reborrows::Sites sites){
    return executable_calls_until(p,sites,0);
}
fn Result<usize,errors::Error> executable_calls_until(ref ir::Program p,ref reborrows::Sites sites,usize deadline){
    if(sites.count!=0){var usize pc=0;while(pc<p.count){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        if(p.code[pc*8]==9 || p.code[pc*8]==78){let usize allowed=executable::call(p,sites,pc)?;}
        pc+=1;
    }}
    return .ok(p.count);
}
// Complete executable shape proof tied to actual immutable image bytes.
pub fn Result<statics::Sites,errors::Error> verify_statics(ref ir::Program p,ref images::Image image){
    let statics::Sites sites=statics::definitions(p,image)?;
    let reborrows::Sites loans=validate(p,reborrows::present(p),4,ref sites)?;
    let usize calls=executable_calls(p,ref loans)?;return .ok(sites);
}
pub fn Result<reborrows::Sites,errors::Error> verify_sites(ref ir::Program p){
    return verify_sites_until(p,0);
}
fn Result<reborrows::Sites,errors::Error> verify_sites_until(ref ir::Program p,usize deadline){
    var usize fuel=budget::unlimited();
    return verify_sites_metered(p,deadline,ref mut fuel);
}
fn Result<reborrows::Sites,errors::Error> verify_sites_metered(ref ir::Program p,usize deadline,ref mut usize fuel){
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    let statics::Sites statics=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    let reborrows::Sites sites=validate_values_metered(p,reborrows::present(p),4,ref statics,ref values,0,false,deadline,fuel)?;
    let usize calls=executable_calls_until(p,ref sites,deadline)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(sites);
}
pub fn Result<usize, errors::Error> verify(ref ir::Program p) {
    return verify_until(p,0);
}
pub fn Result<usize,errors::Error> verify_until(ref ir::Program p,usize deadline){
    let reborrows::Sites sites=verify_sites_until(p,deadline)?;return .ok(p.count);
}
pub fn Result<usize,errors::Error> verify_eval_i32(ref ir::Program p){
    var usize fuel=budget::unlimited();
    discard inspect_eval_i32(p,0,ref mut fuel)?;
    return .ok(p.count);
}
pub fn Result<reborrows::Sites,errors::Error> inspect_eval_i32(ref ir::Program p,usize deadline,ref mut usize fuel){
    return inspect_eval_scalar(p,1,deadline,fuel);
}
pub fn Result<reborrows::Sites,errors::Error> inspect_record_entry(ref ir::Program p,u8 tag,usize deadline,ref mut usize fuel){
    let statics::Sites sites=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    let reborrows::Sites loans=validate_values_metered(p,false,4,ref sites,ref values,if(tag==1){8}else{9},false,deadline,fuel)?;
    discard executable_calls_until(p,ref loans,deadline)?;
    return .ok(loans);
}
pub fn Result<reborrows::Sites,errors::Error> inspect_eval_scalar(ref ir::Program p,u8 tag,usize deadline,ref mut usize fuel){
    let statics::Sites sites=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    let reborrows::Sites loans=validate_values_metered(p,false,4,ref sites,ref values,if(tag==1){2}else{5},false,deadline,fuel)?;
    discard executable_calls_until(p,ref loans,deadline)?;
    return .ok(loans);
}
pub fn Result<Validation,errors::Error> begin_scalar_validation(ref ir::Program p,usize deadline,ref mut usize fuel,bool wide){
    let statics::Sites statics=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    let Validation state=begin_validation(p,ref statics,ref values,if(wide){5}else{2},false,deadline,fuel)?;
    if(wide){
        var usize f=0;
        while(f<p.function_count){
            if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
            let usize argument=p.register_starts[f];
            if(p.arities[f]!=1 || p.return_types[f]!=9 || p.types[argument]!=9 || p.array_parameters[argument]!=0 ||
                p.record_parameters[argument]!=0 || p.slice_parameters[argument]!=0 || p.array_results[f]!=0 ||
                p.record_results[f]!=0){return .err(errors::instruction(p.starts[f]));}
            f+=1;
        }
    }
    return .ok(state);
}

pub fn Result<bool,errors::Error> advance_scalar_validation(ref ir::Program p,ref mut Validation state,
    usize deadline,ref mut usize fuel){
    if(state.next==p.function_count){return .ok(true);}
    let statics::Sites statics=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    discard validate_next_function(p,state,ref statics,ref values,false,4,false,deadline,fuel)?;
    return .ok(false);
}

pub fn Result<usize,errors::Error> finish_scalar_validation(ref ir::Program p,ref Validation state,
    usize deadline,ref mut usize fuel){
    discard finish_validation(p,state,deadline,fuel)?;
    return executable_calls_until(p,ref state.loans,deadline);
}

// The ordinary scalar proof runs first; its checked offsets and call targets
// let each graph batch index the IR directly.
pub struct ScalarGraphWork {
    usize[8] reach; usize owner; usize pc; usize via; u8 phase;
}

pub fn ScalarGraphWork scalar_graph_work(){
    return ScalarGraphWork{.reach=[0;8],.owner=0,.pc=0,.via=0,.phase=0};
}

pub fn Result<bool,errors::Error> advance_scalar_project_graph(ref ir::Program p,ref mut ScalarGraphWork work,
    usize deadline,ref mut usize fuel){
    if(p.function_count>8){return .err(errors::absent(5,0));}
    if(work.phase==1){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::charge(fuel,p.function_count,0)?;
        let usize bit=1;
        let usize via=work.via;
        let usize paths=work.reach[via];
        var usize owner=0;
        while(owner<p.function_count){
            if((work.reach[owner]&(bit<<via))!=0){work.reach[owner]|=paths;}
            owner+=1;
        }
        work.via+=1;
        if(work.via==p.function_count){work.phase=2;work.owner=0;work.pc=0;}
        return .ok(false);
    }
    let usize bit=1;
    var usize remaining=16;
    while(remaining!=0 && work.owner<p.function_count){
        let usize owner=work.owner;
        if(work.phase==2 && (work.reach[owner]&(bit<<owner))==0){
            work.owner+=1;
            continue;
        }
        if(work.pc<p.starts[owner]){work.pc=p.starts[owner];}
        let usize pc=work.pc;
        if(pc==p.ends[owner]){
            work.owner+=1;
            continue;
        }
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        discard budget::charge(fuel,1,p.offsets[pc])?;
        if(p.code[pc*8]==9 || p.code[pc*8]==78){
            let usize callee=p.code[pc*8+2] as usize;
            if(work.phase==0){work.reach[owner]|=bit<<callee;}
            else if((work.reach[callee]&(bit<<owner))!=0){return .err(errors::make(3,p.offsets[pc]));}
        }
        work.pc+=1;
        remaining-=1;
    }
    if(work.owner!=p.function_count){return .ok(false);}
    if(work.phase==0){work.phase=1;return .ok(false);}
    return .ok(true);
}

// Scalar host admission checks catalog types before invoking this CFG proof.
pub fn Result<usize,errors::Error> inspect_host_metered(ref ir::Program p,bool typed,usize deadline,ref mut usize fuel){
    if(!typed){
        discard verify_sites_metered(p,deadline,fuel)?;
        return .ok(p.count);
    }
    let statics::Sites static_sites=statics::empty();
    let value_ir::Sites values=value_ir::empty();
    if(p.entry>=16){return .err(errors::absent(5,0));}
    let u8 entry_kind=if(p.arities[p.entry]==0){0}else{3};
    let reborrows::Sites loans=validate_values_metered(p,false,4,ref static_sites,ref values,entry_kind,true,deadline,fuel)?;
    return .ok(p.count);
}
// Analysis-only proof does not impose the executable derived CALL subset.
pub fn Result<usize, errors::Error> inspect_reborrow_calls(ref ir::Program p) {
    let reborrows::Sites sites=plain(p,true)?;return .ok(p.count);
}

// This combines actual recipe/image origins with the canonical whole-program
// scalar/aggregate/loan proof. It does not retain an image or enable dispatch.
pub struct StaticCallProof { image_calls::Proof recipes; statics::Sites statics; reborrows::Sites loans; }
pub fn Result<StaticCallProof,errors::Error> verify_static_calls(ref image_calls::Program unit,ref images::Image image){
    let image_calls::Proof recipes=image_calls::inspect(unit,image)?;
    let statics::Sites sites=image_sites::prepare(unit,ref recipes,image)?;
    let ref ir::Program p=ref unit.body;
    let reborrows::Sites loans=validate(p,true,4,ref sites)?;
    let usize executable=executable_calls(p,ref loans)?;
    return .ok(StaticCallProof{.recipes=recipes,.statics=sites,.loans=loans});
}

// Shared byte formals may accept image or runtime-loan actuals in one signature.
// Kind 3 cannot return/escape yet. This analysis receipt deliberately has a
// separate type and does not grant retained Program or executable VM authority.
pub struct ReferenceCallProof { image_calls::Proof recipes; statics::Sites statics; reborrows::Sites loans; }
pub fn Result<ReferenceCallProof,errors::Error> inspect_reference_calls(ref image_calls::Program unit,ref images::Image image){
    let image_calls::Proof recipes=image_calls::inspect_references(unit,image)?;
    let statics::Sites sites=image_sites::prepare(unit,ref recipes,image)?;
    let ref ir::Program p=ref unit.body;
    let reborrows::Sites loans=validate(p,true,4,ref sites)?;
    let usize executable=executable_calls(p,ref loans)?;
    return .ok(ReferenceCallProof{.recipes=recipes,.statics=sites,.loans=loans});
}

// Complete analysis of generic byte results is still separate from retained
// executable admission. Local owner dependencies survive all returned aliases.
pub struct ReferenceReturnProof { image_calls::Proof recipes; statics::Sites statics; reborrows::Sites loans; usize[16] owner_roots; }
pub fn Result<ReferenceReturnProof,errors::Error> inspect_reference_returns(ref image_calls::Program unit,ref images::Image image){
    return inspect_reference_returns_until(unit,image,0);
}
pub fn Result<ReferenceReturnProof,errors::Error> inspect_reference_returns_until(
    ref image_calls::Program unit,ref images::Image image,usize deadline){
    let image_calls::Proof recipes=image_calls::inspect_reference_returns_until(unit,image,deadline)?;
    let statics::Sites sites=image_sites::prepare_until(unit,ref recipes,image,deadline)?;
    let ref ir::Program p=ref unit.body;let value_ir::Sites no_values=value_ir::empty();
    let reborrows::Sites loans=validate_values_mode(p,true,4,ref sites,ref no_values,0,false,deadline)?;
    let usize executable=executable_calls_until(p,ref loans,deadline)?;
    let usize[16] roots=reference_lifetimes::prepare_until(p,ref sites,deadline)?;
    let usize checked=reference_lifetimes::inspect_until(p,ref sites,ref roots,deadline)?;
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    return .ok(ReferenceReturnProof{.recipes=recipes,.statics=sites,.loans=loans,.owner_roots=roots});
}

// Complete canonical proof for the separate single shared-byte external input
// ABI. The ordinary/reference entry points still require zero entry arguments.
pub fn Result<ReferenceReturnProof,errors::Error> inspect_input_returns(ref image_calls::Program unit,ref images::Image image){
    let image_calls::Proof recipes=image_calls::inspect_input_returns(unit,image)?;
    let statics::Sites sites=image_sites::prepare(unit,ref recipes,image)?;
    let ref ir::Program p=ref unit.body;let value_ir::Sites no_values=value_ir::empty();
    let reborrows::Sites loans=validate_values_mode(p,true,4,ref sites,ref no_values,1,false,0)?;
    let usize executable=executable_calls(p,ref loans)?;
    let usize[16] roots=reference_lifetimes::prepare(p,ref sites)?;
    let usize checked=reference_lifetimes::inspect(p,ref sites,ref roots)?;
    return .ok(ReferenceReturnProof{.recipes=recipes,.statics=sites,.loans=loans,.owner_roots=roots});
}

// Explicit private output authority, exactly zero arguments or one shared-byte
// input ABI. No opcode rewriting: canonical validation sees every EMIT directly.
pub fn Result<ReferenceReturnProof,errors::Error> inspect_output_returns(ref image_calls::Program unit,ref images::Image image,bool input){
    let image_calls::Proof recipes=image_calls::inspect_output_returns(unit,image,input)?;
    var statics::Sites sites=image_sites::prepare(unit,ref recipes,image)?;sites.output=true;
    let ref ir::Program p=ref unit.body;let value_ir::Sites no_values=value_ir::empty();
    let reborrows::Sites loans=validate_values_mode(p,true,4,ref sites,ref no_values,if(input){1}else{0},false,0)?;
    let usize executable=executable_calls(p,ref loans)?;
    let usize[16] roots=reference_lifetimes::prepare(p,ref sites)?;
    let usize checked=reference_lifetimes::inspect(p,ref sites,ref roots)?;
    return .ok(ReferenceReturnProof{.recipes=recipes,.statics=sites,.loans=loans,.owner_roots=roots});
}
