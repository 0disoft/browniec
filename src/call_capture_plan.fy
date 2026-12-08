module call_capture_plan;
import ir as ir;
import errors as errors;
import metadata_budget as budget;

// Immutable recipes for this exact compiled Program. No live loan/owner state
// is cached; callers still authenticate Held receipts against these masks.
pub struct Plan {
    u32[32] pcs; u8[256] ends; u8[256] parents;
    u32[32] required; u32[32] absent; bool ready; u8 frame_depth;
}
// required: Held exists, is exclusive, !close_parent and !drop.
// absent: no Held at that site. Unmasked/unused argument parents are 16.
pub struct Entry { u8[8] ends; u8[8] parents; usize required; usize absent; }
pub fn Plan empty(){
    return Plan{.pcs=[256;32],.ends=[0;256],.parents=[16;256],
        .required=[0;32],.absent=[0;32],.ready=false,.frame_depth=0};
}
fn errors::Error invalid(usize pc){return errors::make(5,pc);}
// The cursor belongs to the same immutable, verified body on every advance.
// Scanner positions are private until the complete plan is sealed.
pub struct Work {
    Plan plan; bool[32] used; u32 pc; u8 phase;
    usize map; usize arity; usize mask; usize argument;
    usize scan; usize marker; usize end;
    u8 parent; u8 ends; usize[16] callees; bool mapped;
}
pub fn Work work(){
    return Work{.plan=empty(),.used=[false;32],.pc=0,.phase=0,
        .map=0,.arity=0,.mask=0,.argument=0,.scan=0,.marker=0,.end=0,.parent=0,.ends=0,
        .callees=[0;16],.mapped=true};
}
pub fn ref Plan result(ref Work cursor){assert(cursor.plan.ready);return ref cursor.plan;}

// Whole-Program proof remains the caller's responsibility. Independently bound
// every operand used here and reject map reuse across all four CALL forms.
pub fn Result<Plan,errors::Error> prepare(ref ir::Program p){
    var usize fuel=budget::unlimited();
    return prepare_metered(p,0,ref mut fuel);
}
pub fn Result<Plan,errors::Error> prepare_metered(ref ir::Program p,usize deadline,ref mut usize fuel){
    var Work cursor=work();
    while(!advance(ref mut cursor,p,deadline,fuel)?){}
    return .ok(cursor.plan);
}
pub fn Result<bool,errors::Error> advance(ref mut Work cursor,ref ir::Program p,usize deadline,ref mut usize fuel){
    if(p.count>256 || p.call_count>32 || p.function_count>16){return .err(invalid(0));}
    var usize steps=0;
    while(steps<16){
        let usize pc=cursor.pc as usize;
        if(pc==p.count){
            cursor.plan.frame_depth=frame_depth(cursor,p);
            cursor.plan.ready=true;
            return .ok(true);
        }
        let u8 phase=cursor.phase;
        let Result<usize,errors::Error> visited=if(phase==0){header(cursor,p,pc,deadline,fuel)}
            else if(phase==1){formal(cursor,p,pc,deadline,fuel)}
            else if(phase==2){binding(cursor,p,pc,deadline,fuel)}
            else if(phase==3){marker(cursor,p,pc,deadline,fuel)}
            else{creator(cursor,p,pc,deadline,fuel)};
        discard visited?;
        steps+=1;
    }
    return .ok(false);
}
// A frontier is the set of functions reachable after exactly depth-1 CALLs.
// A nonempty frontier beyond the function count proves a reachable cycle.
// Zero keeps the configured physical reservation. Count even dead CALLs to
// stay conservative without rescanning control flow.
fn u8 frame_depth(ref Work cursor,ref ir::Program p){
    if(!cursor.mapped || p.entry>=p.function_count){return 0;}
    let usize one=1;
    var usize frontier=one<<p.entry;
    var u8 depth=1;
    while((depth as usize)<=p.function_count){
        var usize next=0;var usize f=0;
        while(f<p.function_count){
            if((frontier&(one<<f))!=0){next|=cursor.callees[f];}
            f+=1;
        }
        if(next==0){return depth;}
        frontier=next;depth+=1;
    }
    return 0;
}
fn void record_callee(ref mut Work cursor,ref ir::Program p,usize pc,usize target){
    var usize owner=0;
    while(owner<p.function_count){
        if(p.starts[owner]<=pc && pc<p.ends[owner]){
            let usize one=1;
            cursor.callees[owner]|=one<<target;
            return;
        }
        owner+=1;
    }
    cursor.mapped=false;
}
fn Result<usize,errors::Error> header(ref mut Work cursor,ref ir::Program p,usize pc,usize deadline,ref mut usize fuel){
    discard budget::visit(fuel,deadline,pc)?;
    let usize at=pc*8;let u8 op=p.code[at];
    if(op==9 || op==64 || op==66 || op==78){
        let usize map=p.code[at+3] as usize;let usize target=p.code[at+2] as usize;
        if(map>=32 || map>=p.call_count || target>=16 || target>=p.function_count){return .err(invalid(pc));}
        let usize arity=p.call_arities[map] as usize;
        if(cursor.used[map] || arity>8 || p.arities[target]>8 || arity!=p.arities[target]){return .err(invalid(pc));}
        cursor.used[map]=true;
        record_callee(cursor,p,pc,target);
        if(op==66){
            let usize one=1;let usize mask=p.code[at+4] as usize;
            if(mask>=(one<<arity)){return .err(invalid(pc));}
            cursor.map=map;cursor.arity=arity;cursor.mask=mask;cursor.argument=0;cursor.phase=1;
            return .ok(0);
        }
    }
    cursor.pc+=1;return .ok(0);
}
fn Result<usize,errors::Error> formal(ref mut Work cursor,ref ir::Program p,usize pc,usize deadline,ref mut usize fuel){
    if(cursor.argument<cursor.arity){
        discard budget::visit(fuel,deadline,pc)?;
        let usize one=1;
        if((cursor.mask&(one<<cursor.argument))==0){cursor.argument+=1;return .ok(0);}
        let u8 source=p.call_args[cursor.map*8+cursor.argument];
        if(source<160 || source>=176){return .err(invalid(pc));}
        cursor.parent=source-160;cursor.ends=0;
    }
    cursor.scan=pc+1;cursor.phase=2;return .ok(0);
}
fn Result<usize,errors::Error> binding(ref mut Work cursor,ref ir::Program p,usize pc,usize deadline,ref mut usize fuel){
    if(cursor.scan>=p.count){return .err(invalid(pc));}
    discard budget::visit(fuel,deadline,pc)?;
    let u8 op=p.code[cursor.scan*8];
    if(op==67){
        cursor.end=cursor.scan;cursor.marker=pc+1;cursor.phase=3;
    }else{
        if(op!=68 && op!=56 && op!=37 && op!=45 && op!=86){return .err(invalid(pc));}
        cursor.scan+=1;
    }
    return .ok(0);
}
fn Result<usize,errors::Error> marker(ref mut Work cursor,ref ir::Program p,usize pc,usize deadline,ref mut usize fuel){
    let bool argument=cursor.argument<cursor.arity;
    if(cursor.marker==cursor.end){
        let usize map=cursor.map;
        if(argument){
            if(cursor.ends==0){return .err(invalid(pc));}
            let usize slot=map*8+cursor.argument;
            let u8 ends=cursor.ends;let u8 parent=cursor.parent;
            cursor.plan.ends[slot]=ends;cursor.plan.parents[slot]=parent;
            cursor.argument+=1;cursor.phase=1;
        }else{
            if((cursor.plan.required[map]&cursor.plan.absent[map])!=0){return .err(invalid(pc));}
            let u32 position=cursor.pc;
            cursor.plan.pcs[map]=position;cursor.pc+=1;cursor.phase=0;
        }
        return .ok(0);
    }
    discard budget::visit(fuel,deadline,pc)?;
    let usize at=cursor.marker*8;
    if(p.code[at]==68 && (!argument || p.code[at+1]==cursor.parent)){
        if(!argument && (p.code[at+1]>=16 || p.code[at+2]>=16)){return .err(invalid(pc));}
        cursor.scan=0;cursor.phase=4;
    }else{cursor.marker+=1;}
    return .ok(0);
}
fn Result<usize,errors::Error> creator(ref mut Work cursor,ref ir::Program p,usize pc,usize deadline,ref mut usize fuel){
    if(cursor.scan>=p.count){return .err(invalid(pc));}
    discard budget::visit(fuel,deadline,pc)?;
    let usize made=cursor.scan*8;let u8 op=p.code[made];
    let usize at=cursor.marker*8;let u8 site=p.code[at+1];
    if((op!=61 && op!=67) || p.code[made+1]!=site){cursor.scan+=1;return .ok(0);}
    if(cursor.scan>=pc || p.code[at+2]!=p.code[made+2]){return .err(invalid(pc));}
    if(cursor.argument<cursor.arity){
        if(cursor.ends>=16 || p.code[at+2]>=16){return .err(invalid(pc));}
        cursor.parent=p.code[at+2];cursor.ends+=1;
    }else{
        var u32 bit=1;var u8 shift=0;
        while(shift<site){bit*=2;shift+=1;}
        let usize map=cursor.map;
        if(op==67){cursor.plan.required[map]|=bit;}else{cursor.plan.absent[map]|=bit;}
    }
    cursor.marker+=1;cursor.phase=3;return .ok(0);
}
// Constant-size lookup only: one CALL and its eight cached arguments. The
// owning Program pins this cache with the same immutable IR; no recipe scan.
pub fn Result<Entry,errors::Error> lookup(ref Plan plan,ref ir::Program p,usize pc){
    if(!plan.ready || p.count>256 || pc>=p.count || pc>=256 ||
        p.call_count>32 || p.function_count>16){return .err(invalid(pc));}
    let usize at=pc*8;
    if(p.code[at]!=66){return .err(invalid(pc));}
    let usize map=p.code[at+3] as usize;let usize target=p.code[at+2] as usize;
    if(map>=32 || map>=p.call_count || target>=16 || target>=p.function_count){return .err(invalid(pc));}
    let usize arity=p.call_arities[map] as usize;
    if(plan.pcs[map] as usize!=pc || arity>8 || p.arities[target]>8 || arity!=p.arities[target]){return .err(invalid(pc));}
    let usize required=plan.required[map] as usize;let usize absent=plan.absent[map] as usize;
    if(required>65535 || absent>65535 || (required&absent)!=0){return .err(invalid(pc));}
    let usize one=1;let usize mask=p.code[at+4] as usize;
    if(mask>=(one<<arity)){return .err(invalid(pc));}
    var Entry entry=Entry{.ends=[0;8],.parents=[16;8],.required=required,.absent=absent};
    let usize row=map*8;var usize i=0;
    while(i<8){
        let u8 count=plan.ends[row+i];let u8 parent=plan.parents[row+i];
        if(count>16 || (count!=0 && parent>=16)){return .err(invalid(pc));}
        if(i<arity && (mask&(one<<i))!=0){
            let usize source=p.call_args[row+i] as usize;
            if(source<160 || source>=176 || count==0){return .err(invalid(pc));}
        }else if(count!=0 || parent!=16){return .err(invalid(pc));}
        entry.ends[i]=count;entry.parents[i]=parent;i+=1;
    }
    return .ok(entry);
}
