module value_source_control;
import value_source_bindings as bindings;
import value_ir as values;
import ir as ir;
import errors as errors;
import metadata_budget as budget;
import runtime_clock as clock;
import std::vec as vec;
import value_view_bindings as views;

// These are compiler CFG exits, never runtime owner snapshots. Every continuing
// arm ends in a pending forward JUMP. Terminal arms have no such instruction.
// Keep large snapshots off recursive parser frames. Scoped indices identify
// compiler-only entries in one invocation-local owning vector, never VM handles.
// One invocation-local balance for typed lowering.
// Compiler-only projection attached to an owned typed slot. The parent slot
// precedes the child, and a lexical loan controls access to the complete root.
pub struct Projection { usize parent; usize field; usize index; }
pub fn Projection no_projection(){return Projection{.parent=16,.field=0,.index=0};}
pub struct Meter { usize deadline; usize depth; usize working; usize fuel; usize low; usize shared_arguments; usize exclusive_arguments; bool aggregate_results; bool raw_comparison; Projection[16] projections;
    usize view_function; usize[64] view_declarations; usize[64] view_last_mentions; }
pub fn Meter meter(usize deadline,usize depth,usize working,usize fuel){
    return Meter{.deadline=deadline,.depth=depth,.working=working,.fuel=fuel,.low=working,.shared_arguments=0,.exclusive_arguments=0,.aggregate_results=false,.raw_comparison=false,.projections=[no_projection();16],.view_function=16,.view_declarations=[0;64],.view_last_mentions=[0;64]};
}
pub struct Exit { usize path; bool terminal; usize jump; }
// One binding State per Snapshot on the reviewed x64 compiler.
fn usize snapshot_width(){return 2336;}
pub fn Result<usize,errors::Error> save(ref mut vec::Vec<bindings::Snapshot> paths,ref bindings::State state,usize at){
    var Meter meter=meter(0,0,budget::unlimited(),budget::unlimited());
    return save_with_budget(paths,state,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<usize,errors::Error> save_with_budget(ref mut vec::Vec<bindings::Snapshot> paths,
    ref bindings::State state,usize at,usize deadline,usize working,ref mut Meter meter){
    let usize n=vec::len<bindings::Snapshot>(paths);
    if(n>=128){return .err(errors::make(4,at));}
    let bool grow=n==vec::capacity<bindings::Snapshot>(paths);
    // Building the snapshot and moving it into the vector each touch 64
    // lexical rows, 16 view rows and one header. Reserve copies the live prefix.
    let usize growth=if(grow){1+81*n}else{0};
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    discard budget::charge(ref mut meter.fuel,2*81+growth,at)?;
    if(grow){
        let usize capacity=if(n==0){8}else{n*2};
        // SDK reserve keeps the old block live until the replacement is ready.
        if(!admit_working(working,(n+capacity)*snapshot_width(),ref mut meter.low)){
            return .err(errors::absent(errors::memory_limit_kind(),0));
        }
        if(!vec::reserve<bindings::Snapshot>(paths,capacity).is_ok){return .err(errors::make(15,at));}
    }
    let bindings::Snapshot snapshot=bindings::snapshot(state);
    if(!vec::push<bindings::Snapshot>(paths,snapshot).is_ok){return .err(errors::make(15,at));}
    return .ok(n);
}
pub fn Result<usize,errors::Error> select(ref values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,usize path,usize at){
    var usize fuel=budget::unlimited();
    return select_with_budget(unit,state,paths,path,at,0,ref mut fuel);
}
pub fn Result<usize,errors::Error> select_with_budget(ref values::Program unit,ref mut bindings::State state,
    ref vec::Vec<bindings::Snapshot> paths,usize path,usize at,usize deadline,ref mut usize fuel){
    if(path>=vec::len<bindings::Snapshot>(paths)){return .err(errors::make(3,at));}
    return bindings::select_path_with_budget(unit,state,vec::at<bindings::Snapshot>(paths,path),at,deadline,fuel);
}
// Dead-code diagnostics use the same snapshot indices as the live candidate.
pub fn Result<vec::Vec<bindings::Snapshot>,errors::Error> fork_with_budget(
    ref vec::Vec<bindings::Snapshot> paths,usize at,usize deadline,usize working,ref mut Meter meter){
    var vec::Vec<bindings::Snapshot> forked=vec::empty<bindings::Snapshot>();
    let usize count=mark(paths);
    if(count>128){return .err(errors::make(4,at));}
    if(count!=0){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        var usize capacity=8;
        while(capacity<count){capacity*=2;}
        if(!admit_working(working_after_snapshots(paths,working),capacity*snapshot_width(),ref mut meter.low)){
            return .err(errors::absent(errors::memory_limit_kind(),0));
        }
        if(!vec::reserve<bindings::Snapshot>(ref mut forked,capacity).is_ok){return .err(errors::make(15,at));}
    }
    var usize i=0;
    while(i<count){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        // Copy the snapshot out of the original pool, then into the fork.
        discard budget::charge(ref mut meter.fuel,2*81,at)?;
        if(!vec::push<bindings::Snapshot>(ref mut forked,*vec::at<bindings::Snapshot>(paths,i)).is_ok){
            return .err(errors::make(15,at));
        }
        i+=1;
    }
    return .ok(forked);
}
// Record the lowest remaining allowance after admitting a heap reservation.
pub fn bool admit_working(usize working,usize bytes,ref mut usize low){
    if(bytes>working){return false;}
    let usize remaining=working-bytes;
    if(remaining<*low){*low=remaining;}
    return true;
}
pub fn usize working_after_snapshots(ref vec::Vec<bindings::Snapshot> paths,usize working){
    // Popped snapshots still occupy the vector's reserved backing.
    let usize bytes=vec::capacity<bindings::Snapshot>(paths)*snapshot_width();
    return if(bytes>working){0}else{working-bytes};
}
pub fn usize mark(ref vec::Vec<bindings::Snapshot> paths){return vec::len<bindings::Snapshot>(paths);}
pub fn Result<usize,errors::Error> release(ref mut vec::Vec<bindings::Snapshot> paths,usize mark,usize at){
    if(mark>vec::len<bindings::Snapshot>(paths)){return .err(errors::make(3,at));}
    while(vec::len<bindings::Snapshot>(paths)>mark){
        switch(vec::pop<bindings::Snapshot>(paths)){case .some(_):{}case .none:{return .err(errors::make(3,at));}};
    }return .ok(mark);
}
pub fn Result<usize,errors::Error> release_with_budget(ref mut vec::Vec<bindings::Snapshot> paths,
    usize keep,usize at,usize deadline,ref mut usize fuel){
    let usize count=mark(paths);
    if(keep>count){return .err(errors::make(3,at));}
    if(keep==count){return .ok(keep);}
    if(count>128){return .err(errors::make(4,at));}
    // Admit the entire bounded tail before popping any rows. Each pop takes
    // one snapshot out of storage, touching its bindings, views and header.
    discard budget::visit(fuel,deadline,at)?;
    discard budget::charge(fuel,81*(count-keep),at)?;
    return release(paths,keep,at);
}
pub fn Result<Exit,errors::Error> capture(ref mut vec::Vec<bindings::Snapshot> paths,ref bindings::State state,
    bool terminal,usize jump,usize at){
    var Meter meter=meter(0,0,budget::unlimited(),budget::unlimited());
    return capture_with_budget(paths,state,terminal,jump,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<Exit,errors::Error> capture_with_budget(ref mut vec::Vec<bindings::Snapshot> paths,
    ref bindings::State state,bool terminal,usize jump,usize at,usize deadline,usize working,ref mut Meter meter){
    let usize path=if(terminal){128}else{save_with_budget(paths,state,at,deadline,working,meter)?};
    return .ok(Exit{.path=path,.terminal=terminal,.jump=jump});
}
fn Result<usize,errors::Error> trim(ref mut values::Program unit,ref mut bindings::State state,
    usize common,usize at,usize deadline,ref mut usize fuel){
    let usize one=1;
    let usize kept=common|state.loop_roots;
    var usize id=state.next;
    while(id!=0){
        id-=1;
        discard budget::visit(fuel,deadline,at)?;
        let usize bit=one<<id;
        if(((state.live|state.maybe)&bit)!=0 && (kept&bit)==0){
            discard bindings::drop_with_budget(unit,state,id,at,deadline,fuel)?;
        }
    }
    return .ok(state.live);
}
// Preflight both peers before writing either when they share a destination.
fn Result<usize,errors::Error> target(ref mut ir::Program body,ref usize[] jumps,
    usize at,usize deadline,ref mut usize fuel){
    let usize pc=body.count;
    if(pc>255){return .err(errors::make(4,at));}
    var usize i=0;
    while(i<jumps.len){
        let usize jump=jumps[i];
        if(jump>=pc || body.code[jump*8]!=19){return .err(errors::make(3,at));}
        i+=1;
    }
    if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
    discard budget::charge(fuel,jumps.len,at)?;
    i=0;
    while(i<jumps.len){discard ir::patch(body,jumps[i],pc,at)?;i+=1;}
    return .ok(pc);
}
// Merge only continuing edges. If a name moved on one edge, explicitly drop its
// still-live value on the other edge and mark it Dead after the join. This admits
// legal conditional moves without reviving owners. Anonymous roots pinned by
// surviving view descriptors remain possible and use conditional cleanup later.
// A subsequent read of that maybe-moved name rejects; mutable reinitialization is
// allowed. Different surviving lexical names still reject through binder::merge.
pub fn Result<bool,errors::Error> join(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref Exit left,ref Exit right,usize at){
    var Meter meter=meter(0,0,budget::unlimited(),budget::unlimited());
    return join_with_budget(unit,state,paths,left,right,at,0,budget::unlimited(),ref mut meter);
}
pub fn Result<bool,errors::Error> join_with_budget(ref mut values::Program unit,ref mut bindings::State state,
    ref mut vec::Vec<bindings::Snapshot> paths,ref Exit left,ref Exit right,usize at,usize deadline,usize working,ref mut Meter meter){
    if(left.terminal && right.terminal){return .ok(true);}
    if(left.terminal){
        let usize selected=select_with_budget(unit,state,paths,right.path,at,deadline,ref mut meter.fuel)?;
        let usize[1] jumps=[right.jump];discard target(ref mut unit.body,ref jumps,at,deadline,ref mut meter.fuel)?;return .ok(false);
    }
    if(right.terminal){
        let usize selected=select_with_budget(unit,state,paths,left.path,at,deadline,ref mut meter.fuel)?;
        let usize[1] jumps=[left.jump];discard target(ref mut unit.body,ref jumps,at,deadline,ref mut meter.fuel)?;return .ok(false);
    }
    if(left.path>=mark(paths) || right.path>=mark(paths)){return .err(errors::make(3,at));}
    let usize a_live=vec::at<bindings::Snapshot>(paths,left.path).state.live;
    let usize b_live=vec::at<bindings::Snapshot>(paths,right.path).state.live;
    let usize a_maybe=vec::at<bindings::Snapshot>(paths,left.path).state.maybe;
    let usize b_maybe=vec::at<bindings::Snapshot>(paths,right.path).state.maybe;
    if(a_live==b_live && a_maybe==b_maybe){
        let usize selected=select_with_budget(unit,state,paths,right.path,at,deadline,ref mut meter.fuel)?;
        let usize matched=bindings::merge_with_budget(unit,state,vec::at<bindings::Snapshot>(paths,left.path),at,deadline,ref mut meter.fuel)?;
        let usize[2] jumps=[left.jump,right.jump];discard target(ref mut unit.body,ref jumps,at,deadline,ref mut meter.fuel)?;
        return .ok(false);
    }
    var usize roots=0;var usize id=0;while(id<16){
        discard budget::visit(ref mut meter.fuel,deadline,at)?;
        discard budget::charge(ref mut meter.fuel,1,at)?;
        roots|=views::local_roots(ref vec::at<bindings::Snapshot>(paths,left.path).state.views,id);
        roots|=views::local_roots(ref vec::at<bindings::Snapshot>(paths,right.path).state.views,id);id+=1;
    }
    let usize common=(a_live&b_live)|roots;
    let usize selected_left=select_with_budget(unit,state,paths,left.path,at,deadline,ref mut meter.fuel)?;
    let usize[1] left_jump=[left.jump];
    discard target(ref mut unit.body,ref left_jump,at,deadline,ref mut meter.fuel)?;
    let usize trimmed_left=trim(unit,state,common,at,deadline,ref mut meter.fuel)?;
    let usize normalized=save_with_budget(paths,state,at,deadline,working,meter)?;
    discard budget::visit(ref mut meter.fuel,deadline,at)?;
    let usize skip=ir::raw(ref mut unit.body,19,0,0,0,at)?;
    let usize selected_right=select_with_budget(unit,state,paths,right.path,at,deadline,ref mut meter.fuel)?;
    let usize[1] right_jump=[right.jump];
    discard target(ref mut unit.body,ref right_jump,at,deadline,ref mut meter.fuel)?;
    let usize trimmed_right=trim(unit,state,common,at,deadline,ref mut meter.fuel)?;
    let usize matched=bindings::merge_with_budget(unit,state,vec::at<bindings::Snapshot>(paths,normalized),at,deadline,ref mut meter.fuel)?;
    let usize[1] skip_jump=[skip];
    discard target(ref mut unit.body,ref skip_jump,at,deadline,ref mut meter.fuel)?;
    return .ok(false);
}
