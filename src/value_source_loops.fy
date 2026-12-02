module value_source_loops;
import value_source_bindings as bindings;
import value_source_control as branches;
import value_ir as values;
import ir as ir;
import errors as errors;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;
import value_view_bindings as views;

// Compiler metadata only. Snapshot indices never restore native owner authority.
pub struct Frame {
    usize entry; usize names; usize head; bool classic;
    bool outer_tracking; usize outer_kills; usize outer_generated; usize outer_required;
    usize generated; usize outer_roots;
}
pub struct State { usize depth; Frame[32] frames; usize[256] owners; usize[256] paths; bool[256] leaves; }
fn Frame empty_frame(){return Frame{.entry=128,.names=0,.head=0,.classic=false,.outer_tracking=false,
    .outer_kills=0,.outer_generated=0,.outer_required=0,.generated=0,.outer_roots=0};}
pub fn State empty(){return State{.depth=0,.frames=[empty_frame();32],.owners=[0;256],.paths=[0;256],.leaves=[false;256]};}
fn errors::Error invalid(usize at){return errors::make(3,at);}
fn usize position(ref values::Program unit){let ref ir::Program body=ref unit.body;return body.count;}
// Branch-local scratch may end before its break/for-continue edge is resolved.
// Keep those escaping exits in the same bounded pool, compacting their indices;
// ancestor entries and ordinary branch exits below mark stay byte-identical.
// The admitted snapshot pool has <=128 rows. Build its stable relocation map
// once, then rewrite each pending edge once; no per-snapshot transfer scans.
pub fn Result<usize,errors::Error> release(ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut State loops,usize mark,usize at){
    var usize fuel=budget::unlimited();
    return release_with_budget(paths,loops,mark,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> release_with_budget(ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut State loops,usize mark,usize at,usize deadline,ref mut usize fuel){
    let usize count=branches::mark(paths);if(mark>count){return .err(invalid(at));}
    if(mark==count){return .ok(mark);}
    // Oversized pools are only supported by the unmetered metadata oracle.
    if(count>128){
        if(deadline!=0 || *fuel!=budget::unlimited()){return .err(errors::make(4,at));}
        return release_unbounded(paths,loops,mark,at);
    }
    discard budget::prepay_until(fuel,deadline,at)?;
    if(count-mark==1){
        // The single-row path cannot relocate a retained snapshot.
        var usize pc=0;
        while(pc<256){
            if(loops.owners[pc]!=0 && loops.paths[pc]==count){return .ok(count);}
            pc+=1;
        }
        discard budget::prepay_until(fuel,deadline,at)?;
        return branches::release(paths,mark,at);
    }
    var usize[128] remap=[0;128];var bool retained=false;var usize pc=0;
    while(pc<256){let usize prior=loops.paths[pc];
        if(loops.owners[pc]!=0 && prior>mark && prior<=count){remap[prior-1]=1;retained=true;}pc+=1;}
    // Admit bounded copies, edge rewrites and pops before mutating either
    // side of the relocation. Expiry leaves the references paired with rows.
    discard budget::prepay_until(fuel,deadline,at)?;
    if(!retained){return branches::release(paths,mark,at);}
    var usize write=mark;var usize read=mark;
    while(read<count){if(remap[read]!=0){
        if(write!=read){
            let bindings::Snapshot saved=bindings::snapshot(ref vec::at<bindings::Snapshot>(paths,read).state);
            let ref mut bindings::Snapshot target=vec::at_mut<bindings::Snapshot>(paths,write);target.state=saved.state;
        }
        remap[read]=write+1;write+=1;
    }read+=1;}
    pc=0;while(pc<256){let usize prior=loops.paths[pc];
        if(loops.owners[pc]!=0 && prior>mark && prior<=count){loops.paths[pc]=remap[prior-1];}pc+=1;}
    return branches::release(paths,write,at);
}
// Out-of-profile callers retain the original general Vec behavior.
fn Result<usize,errors::Error> release_unbounded(ref mut vec::Vec<bindings::Snapshot> paths,
    ref mut State loops,usize mark,usize at){
    let usize count=branches::mark(paths);if(mark>count){return .err(invalid(at));}
    var usize write=mark;var usize read=mark;
    while(read<count){
        var bool retained=false;var usize pc=0;
        while(pc<256){if(loops.owners[pc]!=0 && loops.paths[pc]==read+1){retained=true;}pc+=1;}
        if(retained){
            if(write!=read){
                let bindings::Snapshot saved=bindings::snapshot(ref vec::at<bindings::Snapshot>(paths,read).state);
                let ref mut bindings::Snapshot target=vec::at_mut<bindings::Snapshot>(paths,write);target.state=saved.state;
            }
            pc=0;while(pc<256){if(loops.owners[pc]!=0 && loops.paths[pc]==read+1){loops.paths[pc]=write+1;}pc+=1;}
            write+=1;
        }read+=1;
    }
    return branches::release(paths,write,at);
}
pub fn Result<usize,errors::Error> begin(ref values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize head,bool classic,usize at){
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    return begin_with_budget(unit,state,paths,loops,head,classic,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<usize,errors::Error> begin_with_budget(ref values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize head,bool classic,usize at,usize deadline,usize working,ref mut branches::Meter meter){
    let usize authenticated=bindings::authenticate(unit,state,at)?;
    if(loops.depth>=32){return .err(errors::make(4,at));}
    let usize level=loops.depth;
    let usize names=state.names.count;
    let bool tracking=state.tracking;let usize kills=state.kills;
    let usize generated=state.generated;let usize required=state.required;
    let usize outer_roots=state.loop_roots;
    if(views::count(ref state.views)!=0){let usize protected=bindings::protect_loop_roots(unit,state,at)?;}
    state.tracking=true;state.kills=0;state.generated=0;state.required=0;
    let usize entry=branches::save_with_budget(paths,state,at,deadline,working,meter)?;
    loops.frames[level]=Frame{.entry=entry,.names=names,.head=head,.classic=classic,
        .outer_tracking=tracking,.outer_kills=kills,.outer_generated=generated,.outer_required=required,.generated=0,.outer_roots=outer_roots};
    loops.depth+=1;return .ok(level);
}
fn Result<usize,errors::Error> clean(ref mut values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref Frame frame,usize at,usize deadline,ref mut usize fuel){
    discard budget::prepay_until(fuel,deadline,at)?;
    let usize authenticated=bindings::authenticate(unit,state,at)?;
    if(frame.entry>=branches::mark(paths)){return .err(invalid(at));}
    state.reads=vec::at<bindings::Snapshot>(paths,frame.entry).state.reads;
    state.writes=vec::at<bindings::Snapshot>(paths,frame.entry).state.writes;
    let views::State baseline=views::loop_baseline(ref state.views,
        ref vec::at<bindings::Snapshot>(paths,frame.entry).state.views,at)?;
    // An endpoint can leave while its anonymous receiver still pins a local root.
    // Release those captures before lexical cleanup attempts to DROP that root.
    discard bindings::close_views_since_with_budget(unit,state,ref baseline,at,deadline,fuel)?;
    if(deadline==0 && *fuel==budget::unlimited()){
        discard bindings::leave_scope(unit,state,frame.names,at)?;
    }else{
        var usize batch=budget::prepay_until(fuel,deadline,at)?;
        discard bindings::leave_scope_with_budget(unit,state,frame.names,at,deadline,ref mut batch)?;
    }
    if(!views::same(ref state.views,ref baseline)){return .err(invalid(at));}
    let usize live=vec::at<bindings::Snapshot>(paths,frame.entry).state.live;
    let usize maybe=vec::at<bindings::Snapshot>(paths,frame.entry).state.maybe;
    let usize one=1;var usize id=state.next;
    // DROP changes owner liveness but cannot change retained descriptors.
    var usize retained=0;var usize v=0;while(v<16){
        retained|=views::local_roots(ref state.views,v)&views::retained_roots(ref state.views,v);v+=1;}
    while(id!=0){id-=1;if(((state.live|state.maybe)&(one<<id))!=0 && ((live|maybe)&(one<<id))==0){
        // A fresh retained anonymous Buffer is normalized at its assignment
        // site; carry its real carrier rather than attempting a pinned DROP.
        if((retained&(one<<id))==0){
            discard budget::prepay_until(fuel,deadline,at)?;
            discard bindings::drop(unit,state,id,at)?;
        }
    }}return .ok(live);
}
// Backedges preserve the pre-existing initialization lattice. Additional roots
// must be retained anonymous carriers; the independent CFG proves their cycling.
fn bool same_loop(ref bindings::State state,ref bindings::Snapshot entry){
    let usize initial=entry.state.live|entry.state.maybe;
    if((state.live&initial)!=entry.state.live || (state.maybe&initial)!=entry.state.maybe ||
        state.loop_roots!=entry.state.loop_roots){return false;}
    let usize extra=(state.live|state.maybe)^initial;var usize retained=0;var usize i=0;
    while(i<16){retained|=views::local_roots(ref state.views,i)&views::retained_roots(ref state.views,i);i+=1;}
    return (extra&retained)==extra;
}
pub fn Result<usize,errors::Error> repeat(ref mut values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize at){
    var usize fuel=budget::unlimited();
    return repeat_with_budget(unit,state,paths,loops,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> repeat_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize at,usize deadline,ref mut usize fuel){
    if(loops.depth==0 || loops.depth>32){return .err(errors::make(2,at));}
    let usize level=loops.depth-1;let Frame frame=loops.frames[level];
    discard clean(unit,state,paths,ref frame,at,deadline,fuel)?;
    discard budget::prepay_until(fuel,deadline,at)?;
    if(!same_loop(state,vec::at<bindings::Snapshot>(paths,frame.entry))){return .err(invalid(at));}
    discard budget::visit(fuel,deadline,at)?;
    loops.frames[level].generated|=state.generated;
    return ir::raw(ref mut unit.body,22,0,frame.head,0,at);
}
pub fn Result<usize,errors::Error> transfer(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut State loops,bool leave,usize at){
    var branches::Meter meter=branches::meter(0,0,budget::unlimited(),budget::unlimited());
    return transfer_with_budget(unit,state,paths,loops,leave,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<usize,errors::Error> transfer_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut State loops,bool leave,usize at,usize deadline,usize working,ref mut branches::Meter meter){
    if(loops.depth==0 || loops.depth>32){return .err(errors::make(2,at));}
    let usize level=loops.depth-1;let Frame frame=loops.frames[level];
    if(!leave && !frame.classic){return repeat_with_budget(unit,state,paths,loops,at,deadline,ref mut meter.fuel);}
    discard clean(unit,state,paths,ref frame,at,deadline,ref mut meter.fuel)?;
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    if(!leave && (!same_loop(state,vec::at<bindings::Snapshot>(paths,frame.entry)))){return .err(invalid(at));}
    let usize saved=branches::save_with_budget(paths,state,at,deadline,working,meter)?;
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    let usize pc=ir::raw(ref mut unit.body,19,0,0,0,at)?;
    loops.owners[pc]=level+1;loops.paths[pc]=saved+1;loops.leaves[pc]=leave;return .ok(pc);
}
// All for-continue edges preserve the header initialized set. Merge their Result
// summaries before emitting the one shared scalar post and backward transfer.
pub fn Result<bool,errors::Error> post_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize at,usize deadline,ref mut usize fuel){
    if(loops.depth==0 || loops.depth>32){return .err(invalid(at));}
    let usize target=position(unit);var bool any=false;var usize pc=0;
    if(target>256){return .err(invalid(at));}
    discard budget::prepay_until(fuel,deadline,at)?;
    while(pc<target){if(loops.owners[pc]==loops.depth && !loops.leaves[pc]){
        let usize saved=loops.paths[pc];if(saved==0 || saved>branches::mark(paths)){return .err(invalid(at));}
        discard budget::prepay_until(fuel,deadline,at)?;
        if(!any){let usize selected=branches::select_with_budget(unit,state,paths,saved-1,at,deadline,fuel)?;any=true;}
        else{let usize merged=bindings::merge_with_budget(unit,state,vec::at<bindings::Snapshot>(paths,saved-1),at,deadline,fuel)?;}
        discard budget::visit(fuel,deadline,at)?;
        let usize patched=ir::patch(ref mut unit.body,pc,target,at)?;
        loops.owners[pc]=0;loops.paths[pc]=0;
    }pc+=1;}return .ok(any);
}
// Source-loop inference over already emitted IR, before exit trampolines are
// lowered. No source/body replay, slot rewind or executable effect occurs here.
// Both planes only gain bits: missing retention records an unretained occurrence
// on ANY path containing that origin. This is the per-origin retention meet.
// Keep the bounded PC table on the compiler heap, off recursive parser frames.
struct Origins { usize[16] roots; usize[16] unretained; usize definite; usize possible; }
fn Origins no_origins(){return Origins{.roots=[0;16],.unretained=[0;16],.definite=0,.possible=0};}
fn usize bit(usize id){let usize one=1;return one<<id;}
fn Result<usize,errors::Error> origin_edge(ref mut vec::Vec<Origins> states,
    ref mut bool[] seen,ref mut bool[] pending,usize head,usize end,usize target,
    ref Origins incoming,usize at){
    if(target<head || target>=end){return .err(invalid(at));}
    let ref Origins prior=vec::at<Origins>(states,target-head);var usize i=0;
    while(i<16){if(seen[target] && (prior.roots[i]==0)!=(incoming.roots[i]==0)){
        return .err(invalid(at));}i+=1;}
    var bool changed=!seen[target];let ref mut Origins joined=vec::at_mut<Origins>(states,target-head);
    i=0;while(i<16){
        let usize roots=joined.roots[i]|incoming.roots[i];
        let usize missing=joined.unretained[i]|incoming.unretained[i];
        if(roots!=joined.roots[i] || missing!=joined.unretained[i]){changed=true;}
        joined.roots[i]=roots;joined.unretained[i]=missing;i+=1;
    }
    let usize must=if(seen[target]){joined.definite&incoming.definite}else{incoming.definite};
    let usize may=joined.possible|incoming.possible;
    if(must!=joined.definite || may!=joined.possible){changed=true;}
    joined.definite=must;joined.possible=may;
    seen[target]=true;if(changed){pending[target]=true;}return .ok(target);
}
fn Result<usize,errors::Error> view_transfer(ref values::Program unit,ref mut Origins row,usize pc,usize at){
    let ref ir::Program p=ref unit.body;let usize offset=pc*8;let u8 op=p.code[offset];
    let usize dst=p.code[offset+1] as usize;let usize a=p.code[offset+2] as usize;
    let usize map=p.code[offset+3] as usize;
    if(op==129 || (op==88 && unit.catalog.nodes[values::type_id(unit,a)].kind==4)){
        var usize i=0;while(i<16){if((row.roots[i]&bit(a))!=0){
            let usize renamed=(row.roots[i]^bit(a))|bit(dst);row.roots[i]=renamed;
            if((row.unretained[i]&bit(a))!=0){let usize renamed=(row.unretained[i]^bit(a))|bit(dst);row.unretained[i]=renamed;}
        }i+=1;}
    }
    if(op==105 || op==106 || op==107 || op==108 || op==114){
        if(dst>=16 || row.roots[dst]!=0){return .err(invalid(at));}
        if(op==105){if(a>=16){return .err(invalid(at));}
            row.roots[dst]=bit(a);row.unretained[dst]=bit(a);
        }else{
            var usize source=a;
            if(op==114){
                if(a>=p.function_count || map>=p.call_count || unit.results[a]<17 || unit.results[a]>24){
                    return .err(invalid(at));}
                let usize selected=(unit.results[a] as usize)-17;
                if(selected>=p.call_arities[map] as usize){return .err(invalid(at));}
                let usize actual=p.call_args[map*8+selected] as usize;
                if(actual<224 || actual>=240){return .err(invalid(at));}source=actual-224;
            }
            if(source>=16 || row.roots[source]==0){return .err(invalid(at));}
            let usize roots=row.roots[source];let usize missing=if(op==114){0}else{row.unretained[source]};
            row.roots[dst]=roots;row.unretained[dst]=missing;
            if(op==108){row.roots[source]=0;row.unretained[source]=0;}
        }
    }else if(op==109){
        if(dst>=16 || row.roots[dst]==0){return .err(invalid(at));}
        row.roots[dst]=0;row.unretained[dst]=0;
    }else if(op==110 || op==111 || op==113 || op==127 || op==128){
        if(a>=16 || row.roots[a]==0){return .err(invalid(at));}
        if(op==128){
            let usize right=p.code[offset+3] as usize;
            if(right>=16 || row.roots[right]==0){return .err(invalid(at));}
        }
    }
    if(op==9 || op==93 || op==114){var usize i=0;while(i<p.call_arities[map] as usize){
        let usize actual=p.call_args[map*8+i] as usize;
        if(actual>=208 && actual<224 && unit.catalog.nodes[values::type_id(unit,actual-208)].kind==4){
            row.definite^=row.definite&bit(actual-208);row.possible^=row.possible&bit(actual-208);
        }i+=1;}
    }
    if(op==91 && values::payload(unit,dst,p.code[offset+3] as usize,pc)?!=0 &&
        unit.catalog.nodes[values::type_id(unit,a)].kind==4){
        row.definite^=row.definite&bit(a);row.possible^=row.possible&bit(a);
    }
    if(op==92 && values::payload(unit,a,p.code[offset+3] as usize,pc)?!=0 &&
        unit.catalog.nodes[values::type_id(unit,dst)].kind==4){row.definite|=bit(dst);row.possible|=bit(dst);}
    if(op==90 || op==115){row.definite^=row.definite&bit(dst);row.possible^=row.possible&bit(dst);}
    else if(op==129){
        if((row.definite&bit(a))!=0){row.definite^=bit(a);row.definite|=bit(dst);}
        if((row.possible&bit(a))!=0){row.possible^=bit(a);row.possible|=bit(dst);}
    }
    else if(op==88 || op==89){
        if(unit.catalog.nodes[values::type_id(unit,dst)].kind==4){
            if(op==88){row.definite^=row.definite&bit(a);row.possible^=row.possible&bit(a);}
            row.definite|=bit(dst);row.possible|=bit(dst);
        }
    }else if(op==95 || ((op==9 || op==93) && unit.results[a]!=0 && unit.results[a]<=16 &&
        unit.catalog.nodes[values::type_id(unit,dst)].kind==4)){
        row.definite|=bit(dst);row.possible|=bit(dst);
    }
    return .ok(pc);
}
fn Result<usize,errors::Error> unpinned(ref Origins row,usize owner,usize at){
    if(owner>=16){return .err(invalid(at));}var usize i=0;
    while(i<16){if((row.roots[i]&bit(owner))!=0){return .err(invalid(at));}i+=1;}return .ok(owner);
}
// Recheck EVERY earlier write/move/drop against the converged origins, including
// implicit source cleanup emitted before widening. Native/independent admission
// is still mandatory; this source audit cannot turn an unsafe candidate into IR.
fn Result<usize,errors::Error> audit(ref values::Program unit,ref Origins row,usize pc,usize at){
    let ref ir::Program p=ref unit.body;let usize offset=pc*8;let u8 op=p.code[offset];
    let usize dst=p.code[offset+1] as usize;let usize a=p.code[offset+2] as usize;
    let usize b=p.code[offset+3] as usize;
    if(op==129 || op==88 || op==89 || op==90 || op==115 || op==101 || op==102 || op==103 || op==104 || op==112 || op==91 || op==92){
        let usize owner=if(op==90 || op==115 || op==101){dst}else{a};
        if(op==129 || (op==88 && unit.catalog.nodes[values::type_id(unit,a)].kind==4)){
            let usize checked=unpinned(row,dst,at)?;
        }else{let usize checked=unpinned(row,owner,at)?;}
    }
    if(op==9 || op==93 || op==114){
        if(b>=p.call_count || p.call_arities[b]>8){return .err(invalid(at));}var usize i=0;
        while(i<p.call_arities[b] as usize){let usize actual=p.call_args[b*8+i] as usize;
            if(values::argument_slot(actual)<16){let usize checked=unpinned(row,values::argument_slot(actual),at)?;}
            else if(actual>=224 && actual<240 && row.roots[actual-224]==0){return .err(invalid(at));}i+=1;
        }
    }
    if(op==8 || op==39 || op==50 || op==82 || op==94 || op==113){
        var usize keep=16;
        if(op==113){
            if(a>=16){return .err(invalid(at));}
            // The caller checks the exact selected formal using the authenticated
            // entry function; later function starts are not installed yet.
            keep=a;
        }
        var usize i=0;while(i<16){if(i!=keep && row.roots[i]!=0){return .err(invalid(at));}i+=1;}
    }
    return .ok(pc);
}
fn Result<usize,errors::Error> infer_exit(ref values::Program unit,ref mut bindings::Snapshot path,
    ref Origins row,usize at){
    let usize inferred=views::inferred(ref mut path.state.views,ref row.roots,ref row.unretained,at)?;
    let usize checked=views::authenticate(unit,ref path.state.views,at)?;
    // Project the converged Buffer initialization lattice onto this reached
    // exit. Zero-trip carriers are possible, never dummy initialized owners.
    var usize i=0;while(i<16){if(unit.types[i]!=0 && unit.functions[i] as usize==path.state.names.function){
        if(i>=path.state.next){path.state.next=i+1;}
        if(unit.catalog.nodes[values::type_id(unit,i)].kind==4){
        path.state.live^=path.state.live&bit(i);path.state.maybe^=path.state.maybe&bit(i);
        path.state.live|=row.definite&bit(i);path.state.maybe|=(row.possible^row.definite)&bit(i);
    }}i+=1;}
    i=0;while(i<16){let usize roots=views::local_roots(ref path.state.views,i);
        if((roots&(path.state.live|path.state.maybe))!=roots){return .err(invalid(at));}i+=1;
    }return .ok(inferred);
}
// Earlier terminal cleanup was lowered before a later carrier slot existed.
// Complete only those compiler-created carriers using explicit forward cleanup
// islands. Preserve the original return bytes/offset, and preflight ALL capacity
// before modifying any instruction. No source or executable effect is replayed.
fn Result<usize,errors::Error> terminal_carriers(ref mut values::Program unit,
    ref vec::Vec<Origins> states,ref bool[] seen,usize head,usize end,usize at,usize deadline,ref mut usize fuel){
    var usize carriers=0;var usize pc=head+1;
    while(pc<end){
        discard budget::visit(fuel,deadline,unit.body.offsets[pc])?;
        let usize offset=pc*8;
        if((unit.body.code[offset]==88 || unit.body.code[offset]==129) && unit.body.code[offset-8]==115 &&
            unit.body.code[offset+1]==unit.body.code[offset-7]){
            carriers|=bit(unit.body.code[offset+1] as usize);
        }pc+=1;
    }
    var usize needed=0;var usize redirects=0;pc=head;
    while(pc<end){
        discard budget::visit(fuel,deadline,unit.body.offsets[pc])?;
        let u8 op=unit.body.code[pc*8];
        if(seen[pc] && (op==8 || op==39 || op==50 || op==82 || op==94 || op==113)){
            let ref Origins row=vec::at<Origins>(states,pc-head);let usize keep=if(op==94){bit(unit.body.code[pc*8+2] as usize)}else{0};
            let usize departing=(row.possible&carriers)^(row.possible&carriers&keep);
            if(departing!=0){
                redirects+=1;needed+=1;
                var usize id=0;while(id<16){if((departing&bit(id))!=0){needed+=1;}id+=1;}
            }
        }pc+=1;
    }
    if(unit.body.count>256 || needed>256-unit.body.count){return .err(errors::make(4,at));}
    // Reserve the final scan, appended instructions and return redirects as
    // one bounded write. No budget failure may leave a partial rewrite.
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::charge(fuel,end-head+needed+redirects,unit.body.offsets[head])?;
    pc=head;while(pc<end){
        let usize offset=pc*8;let u8 op=unit.body.code[offset];
        if(seen[pc] && (op==8 || op==39 || op==50 || op==82 || op==94 || op==113)){
            let ref Origins row=vec::at<Origins>(states,pc-head);let usize keep=if(op==94){bit(unit.body.code[offset+2] as usize)}else{0};
            let usize departing=(row.possible&carriers)^(row.possible&carriers&keep);
            if(departing!=0){
                let usize target=unit.body.count;let usize origin=unit.body.offsets[pc];
                var usize id=16;while(id>0){id-=1;if((departing&bit(id))!=0){
                    let usize dropped=ir::raw(ref mut unit.body,115,id,0,0,origin)?;
                }}
                let usize copied=unit.body.count;var usize j=0;
                while(j<8){let u8 byte=unit.body.code[offset+j];unit.body.code[copied*8+j]=byte;j+=1;}
                unit.body.offsets[copied]=origin;unit.body.count=copied+1;
                j=0;while(j<8){unit.body.code[offset+j]=0;j+=1;}
                unit.body.code[offset]=19;
                let usize patched=ir::patch(ref mut unit.body,pc,target,origin)?;
            }
        }pc+=1;
    }return .ok(needed);
}
pub fn Result<usize,errors::Error> infer_with_budget(ref mut values::Program unit,
    ref mut vec::Vec<bindings::Snapshot> paths,ref State loops,usize condition,usize guard,usize at,
    usize deadline,usize working,ref mut branches::Meter meter){
    if(loops.depth==0 || loops.depth>32){return .err(invalid(at));}
    let Frame frame=loops.frames[loops.depth-1];let usize head=frame.head;let usize end=position(unit);
    if(frame.entry>=branches::mark(paths) || head>=end || end>256 ||
        unit.body.function_count>16 || unit.body.call_count>32){return .err(invalid(at));}
    if(guard!=256 && (condition>=branches::mark(paths) || guard<head || guard>=end ||
        unit.body.code[guard*8]!=20)){return .err(invalid(at));}
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    let ref views::State entry=ref vec::at<bindings::Snapshot>(paths,frame.entry).state.views;
    let usize authenticated=views::authenticate(unit,entry,at)?;
    // No header descriptor can evolve when all are Dead. Ordinary lexical view
    // cleanup already prevents body-local descriptors from escaping that shape.
    if(views::count(entry)==0){return .ok(0);}
    // SDK reserve rounds the fresh block to powers of two, starting at eight.
    // Origins has 34 usize words (272 bytes, naturally aligned on x64).
    var usize capacity=8;
    while(capacity<end-head){capacity*=2;}
    if(!branches::admit_working(branches::working_after_snapshots(paths,working),capacity*272,ref mut meter.low)){
        return .err(errors::absent(errors::memory_limit_kind(),0));
    }
    var vec::Vec<Origins> states=vec::empty<Origins>();
    if(!vec::reserve<Origins>(ref mut states,capacity).is_ok){return .err(errors::make(15,at));}
    var usize pc=head;while(pc<end){
        discard budget::visit(ref mut meter.fuel,deadline,unit.body.offsets[pc])?;
        if(!vec::push<Origins>(ref mut states,no_origins()).is_ok){return .err(errors::make(15,at));}
        pc+=1;
    }
    var Origins seed=no_origins();var usize i=0;
    let ref bindings::State initial=ref vec::at<bindings::Snapshot>(paths,frame.entry).state;
    while(i<initial.next){if(unit.catalog.nodes[values::type_id(unit,i)].kind==4){
        seed.definite|=initial.live&bit(i);seed.possible|=(initial.live|initial.maybe)&bit(i);
    }i+=1;}i=0;while(i<16){if(views::live(entry,i)){
        let usize roots=views::roots(entry,i,at)?;let usize missing=roots^views::retained_roots(entry,i);
        seed.roots[i]=roots;seed.unretained[i]=missing;
    }i+=1;}
    var bool[256] seen=[false;256];var bool[256] pending=[false;256];
    let usize started=origin_edge(ref mut states,ref mut seen,ref mut pending,head,end,head,ref seed,at)?;
    var bool again=true;var usize steps=0;
    while(again){again=false;pc=head;while(pc<end){
        // Empty scans also consume work, including the final convergence pass.
        discard budget::visit(ref mut meter.fuel,deadline,unit.body.offsets[pc])?;
        if(!pending[pc]){pc+=1;continue;}pending[pc]=false;again=true;steps+=1;
        if(steps>205056){return .err(errors::make(4,at));} // 256*(1+2*16*24+2*16)
        let ref Origins input=vec::at<Origins>(ref states,pc-head);
        let Origins before=Origins{.roots=input.roots,.unretained=input.unretained,.definite=input.definite,.possible=input.possible};
        var Origins row=Origins{.roots=before.roots,.unretained=before.unretained,.definite=before.definite,.possible=before.possible};
        let usize transferred=view_transfer(unit,ref mut row,pc,at)?;
        let usize offset=pc*8;let u8 op=unit.body.code[offset];
        if((loops.owners[pc]==loops.depth && loops.leaves[pc]) ||
            op==8 || op==39 || op==50 || op==82 || op==94 || op==113 || op==25){pc+=1;continue;}
        if(op==19 || op==20 || op==21 || op==22 || op==24 || op==92){
            if(pc!=guard){
                let usize target=if(op==19 || op==22){unit.body.code[offset+2] as usize}
                    else if(op==24 || op==92){unit.body.code[offset+4] as usize}
                    else{unit.body.code[offset+3] as usize};
                let usize merged=origin_edge(ref mut states,ref mut seen,ref mut pending,head,end,target,if(op==92){ref before}else{ref row},at)?;
            }
            if(op==19 || op==22){pc+=1;continue;}
        }
        let usize merged=origin_edge(ref mut states,ref mut seen,ref mut pending,head,end,pc+1,ref row,at)?;pc+=1;
    }}
    // Audit only after convergence. A later backedge must not make an earlier
    // mutation or compiler-generated anonymous seed DROP silently admissible.
    pc=head;while(pc<end){
        discard budget::visit(ref mut meter.fuel,deadline,unit.body.offsets[pc])?;
        if(seen[pc]){
            let ref Origins row=vec::at<Origins>(ref states,pc-head);
            let usize checked=audit(unit,row,pc,unit.body.offsets[pc])?;
            if(unit.body.code[pc*8]==113){
                let usize selected=unit.results[entry.function] as usize;
                let usize source=unit.body.code[pc*8+2] as usize;
                if(selected<17 || selected>24 || row.roots[source]!=bit(selected-1)){return .err(invalid(at));}
            }
        }
        pc+=1;
    }
    if(guard!=256){
        if(!seen[guard]){return .err(invalid(at));}
        discard budget::visit(ref mut meter.fuel,deadline,unit.body.offsets[guard])?;
        discard infer_exit(unit,vec::at_mut<bindings::Snapshot>(paths,condition),
            vec::at<Origins>(ref states,guard-head),at)?;
    }
    pc=head;while(pc<end){
        discard budget::visit(ref mut meter.fuel,deadline,unit.body.offsets[pc])?;
        if(loops.owners[pc]==loops.depth && loops.leaves[pc]){
            let usize path=loops.paths[pc];
            if(!seen[pc] || path==0 || path>branches::mark(paths)){return .err(invalid(at));}
            let usize inferred=infer_exit(unit,vec::at_mut<bindings::Snapshot>(paths,path-1),
                vec::at<Origins>(ref states,pc-head),at)?;
        }
        pc+=1;
    }
    let usize completed=terminal_carriers(unit,ref states,ref seen,head,end,at,deadline,ref mut meter.fuel)?;
    return .ok(steps);
}
fn Result<usize,errors::Error> trim(ref mut values::Program unit,ref mut bindings::State state,
    usize common,usize at,usize deadline,ref mut usize fuel){
    var usize kept=common|state.loop_roots;var usize view=0;while(view<16){kept|=views::local_roots(ref state.views,view);view+=1;}
    let usize one=1;var usize id=state.next;
    while(id!=0){id-=1;if(((state.live|state.maybe)&(one<<id))!=0 && (kept&(one<<id))==0){
        discard budget::prepay_until(fuel,deadline,at)?;
        discard bindings::drop(unit,state,id,at)?;
    }}return .ok(state.live);
}
// H = initial pending OR generated at any backedge. There are no cross-bit
// dependencies: every new Result evaluation generates its own obligation.
// Exit(p) = generated OR (p AND NOT kills), so this is the least fixed point.
pub fn Result<bool,errors::Error> finish_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref mut State loops,usize condition,usize guard,usize at,
    usize deadline,usize working,ref mut branches::Meter meter){
    if(loops.depth==0 || loops.depth>32 || (guard!=256 && condition>=branches::mark(paths))){return .err(invalid(at));}
    let usize level=loops.depth-1;let Frame frame=loops.frames[level];
    if(frame.entry>=branches::mark(paths)){return .err(invalid(at));}
    let usize pending=vec::at<bindings::Snapshot>(paths,frame.entry).state.pending|frame.generated;
    if((pending&state.required)!=0){return .err(errors::make(18,at));}
    let usize end=position(unit);
    if(end>256){return .err(invalid(at));}
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    var usize common=if(guard==256){65535}else{vec::at<bindings::Snapshot>(paths,condition).state.live};
    var usize pc=0;while(pc<end){if(loops.owners[pc]==loops.depth && loops.leaves[pc]){
        let usize path=loops.paths[pc];if(path==0 || path>branches::mark(paths)){return .err(invalid(at));}
        common&=vec::at<bindings::Snapshot>(paths,path-1).state.live;
    }pc+=1;}
    var usize[256] jumps=[256;256];var usize count=0;var usize merged=128;
    // A condition that can yield keeps its false edge for zero-trip entry.
    // A terminal condition can reach the continuation only through a break.
    var usize path=condition;var usize jump=guard;pc=0;
    while(true){
        if(jump==256){
            while(pc<end && (loops.owners[pc]!=loops.depth || !loops.leaves[pc])){pc+=1;}
            if(pc==end){break;}
            path=loops.paths[pc]-1;jump=pc;pc+=1;
        }
        discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
        let usize selected=branches::select_with_budget(unit,state,paths,path,at,deadline,ref mut meter.fuel)?;
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        let usize target=position(unit);let usize patched=ir::patch(ref mut unit.body,jump,target,at)?;
        if(jump!=guard){loops.owners[jump]=0;loops.paths[jump]=0;}
        state.pending=state.generated|(pending^(pending&state.kills));
        discard bindings::release_loop_roots_with_budget(unit,state,frame.outer_roots,at,deadline,ref mut meter.fuel)?;
        discard trim(unit,state,common,at,deadline,ref mut meter.fuel)?;
        discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
        if(merged==128){merged=branches::save_with_budget(paths,state,at,deadline,working,meter)?;}
        else{let usize matched=bindings::merge_with_budget(unit,state,vec::at<bindings::Snapshot>(paths,merged),at,deadline,ref mut meter.fuel)?;
            // Keep the joined summary in its pool slot, outside recursive frames.
            let bindings::Snapshot snapshot=bindings::snapshot(state);
            let ref mut bindings::Snapshot stored=vec::at_mut<bindings::Snapshot>(paths,merged);stored.state=snapshot.state;
        }
        if(count>=256){return .err(errors::make(4,at));}
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        jumps[count]=ir::raw(ref mut unit.body,19,0,0,0,at)?;count+=1;
        jump=256;
    }
    if(count==0){loops.depth-=1;return .ok(false);}
    discard budget::prepay_until(ref mut meter.fuel,deadline,at)?;
    let usize selected=branches::select_with_budget(unit,state,paths,merged,at,deadline,ref mut meter.fuel)?;
    let usize target=position(unit);
    if(target>255){return .err(errors::make(4,at));}
    // Every jump in this batch was emitted above with a pending destination.
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::charge(ref mut meter.fuel,count,at)?;
    var usize i=0;
    while(i<count){discard ir::patch(ref mut unit.body,jumps[i],target,at)?;i+=1;}
    let usize kills=state.kills;let usize generated=state.generated|(frame.generated^(frame.generated&kills));
    let usize required=state.required;
    if(frame.outer_tracking){
        state.kills=frame.outer_kills|kills;
        state.generated=generated|(frame.outer_generated^(frame.outer_generated&kills));
        state.required=frame.outer_required|(required^(required&frame.outer_kills));
    }else{state.tracking=false;state.kills=0;state.generated=0;state.required=0;}
    loops.depth-=1;return .ok(true);
}
