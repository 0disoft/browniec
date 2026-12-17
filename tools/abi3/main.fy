module main;

import sdk_contract as contract;

import ir as ir;
import byte_rules as binary;
import byte_plan as layout;
import runtime_engine as engine;
import source_snapshot as sources;
import module_index as modules;
import errors as errors;
import compiler as compiler;
import verifier as verifier;
import metadata_budget as budget;
import vm_execution as vm;
import arithmetic as arithmetic;
import types as types;
import call_frame_vm as calls;
import catalog_digest as sha;
import runtime_clock as clock;

unsafe extern C fn void bc3_marker(u32 index);
unsafe extern C fn u32 bc3_revoked();
unsafe extern C fn u32 bc3_vm_stopped(usize poll_token);
@ffi_borrow(Result)
unsafe extern C fn ptr u8 bc3_witness();

// Compute a conservative upper bound on whole-block charges, including
// both possible branch outcomes and the continuation of each scalar call.
// Zero means unresolved. Each productive pass solves at least one leader.
// The schedule has at most 256 leaders. Never recurse on guest control flow.
struct Bound { usize fuel; usize depth; }
// A compact witness: edges use PC 256 for "none". Visits count repeated
// calls without expanding the potentially exponential execution tree.
struct Block { usize cost; usize offset; usize function_id; usize successor; usize callee; usize visits; }
struct Trace { Block[256] blocks; usize entry; usize reason; usize unresolved; }
fn Trace empty_trace(){
    let Block blank=Block{.cost=0,.offset=0,.function_id=0,.successor=256,.callee=256,.visits=0};
    return Trace{.blocks=[blank;256],.entry=0,.reason=0,.unresolved=256};
}
fn Bound proof(ref ir::Program p,ref usize[] costs,ref mut Trace trace,usize byte_setup){
    var usize[256] order=[0;256];
    var usize count=0;
    var usize f=0;
    while(f<p.function_count){
        var usize pc=p.starts[f];
        while(pc<p.ends[f]){
            if(costs[pc]!=0){
                if(byte_setup!=0){
                    let u8 op=p.code[pc*8];
                    let usize arity=if(op==78){p.arities[p.code[pc*8+2] as usize]}else{0};
                    trace.blocks[pc].cost=layout::charge(op,arity);
                    if(pc==p.starts[p.entry]){trace.blocks[pc].cost+=byte_setup;}
                }else{
                    trace.blocks[pc].cost=contract::debit(p,pc,costs[pc]);
                }
                trace.blocks[pc].offset=p.offsets[pc];
                trace.blocks[pc].function_id=f;
            }
            pc+=1;
        }
        f+=1;
    }
    let Bound unknown=Bound{.fuel=0,.depth=0};
    var Bound[256] solved=[unknown;256];
    let usize entry=p.starts[p.entry];
    trace.entry=entry;
    var usize pass=0;
    while(pass<p.count && solved[entry].fuel==0){
        var bool progress=false;
        var usize start=p.count;
        while(start>0){
            start-=1;
            if(costs[start]==0 || solved[start].fuel!=0){continue;}
            let usize next=start+costs[start];
            let usize at=(next-1)*8;
            let u8 op=p.code[at];
            var usize charge=trace.blocks[start].cost;
            var usize depth=1;
            if(op!=8 && op!=25){
                let usize target=if(op==19 || op==22){p.code[at+2] as usize}else{next};
                trace.blocks[start].successor=target;
                if(target>=p.count || solved[target].fuel==0){continue;}
                var Bound tail=solved[target];
                if(op==20 || op==21 || op==24){
                    let usize alternate=if(op==24){p.code[at+4] as usize}else{p.code[at+3] as usize};
                    if(alternate>=p.count || solved[alternate].fuel==0){
                        trace.blocks[start].successor=alternate;
                        continue;
                    }
                    if(solved[alternate].fuel>tail.fuel){
                        tail.fuel=solved[alternate].fuel;
                        trace.blocks[start].successor=alternate;
                    }
                    if(solved[alternate].depth>tail.depth){tail.depth=solved[alternate].depth;}
                }
                depth=tail.depth;
                charge+=tail.fuel;
                if(op==9 || op==78){
                    let usize callee=p.starts[p.code[at+2] as usize];
                    if(solved[callee].fuel==0){
                        trace.blocks[start].successor=callee;
                        continue;
                    }
                    trace.blocks[start].callee=callee;
                    charge+=solved[callee].fuel;
                    if(1+solved[callee].depth>depth){depth=1+solved[callee].depth;}
                }
            }
            // Both operands are bounded by 2^60, leaving room for addition.
            if(charge>1152921504606846976 || depth>32){
                trace.blocks[start].successor=256;
                continue;
            }
            order[count]=start;
            count+=1;
            solved[start]=Bound{.fuel=charge,.depth=depth};
            progress=true;
        }
        if(!progress){break;}
        pass+=1;
    }
    if(solved[entry].fuel==0){
        // Follow one unsolved dependency until a cycle or proof ceiling.
        var bool[256] seen=[false;256];
        var usize cursor=entry;
        trace.reason=2;
        while(cursor<p.count){
            trace.unresolved=cursor;
            if(seen[cursor]){trace.reason=1;break;}
            seen[cursor]=true;
            cursor=trace.blocks[cursor].successor;
        }
        return unknown;
    }
    trace.blocks[entry].visits=1;
    while(count>0){
        count-=1;
        let Block block=trace.blocks[order[count]];
        if(block.successor<256){trace.blocks[block.successor].visits+=block.visits;}
        if(block.callee<256){trace.blocks[block.callee].visits+=block.visits;}
    }
    return solved[entry];
}

// Private leaf instructions, produced only after verification. A zero op
// delegates uncommon or unsigned operations to the scalar interpreter.
struct Decoded { u8 op; u8 dst; u8 a; u8 b; u8 tag; u8 branch; u8 target; }
fn Decoded blank(){return Decoded{.op=0,.dst=0,.a=0,.b=0,.tag=0,.branch=0,.target=0};}
fn void prepare_leaf(ref ir::Program p,ref usize[] costs,ref mut Decoded[] code){
    var usize pc=0;
    while(pc<p.count){
        let usize at=pc*8;
        let u8 op=p.code[at];
        let u8 dst=p.code[at+1];
        let u8 a=p.code[at+2];
        let u8 b=p.code[at+3];
        var u8 kind=0;
        var u8 tag=0;
        var u8 branch=0;
        var u8 target=0;
        if(op==1 || op==8 || op==19 || op==20 || op==21){
            kind=op;
        }else if(op==17 || op==18 || op==26){
            kind=17;
        }else if(op>=2 && op<=6){
            tag=p.types[dst as usize];
            if(tag==1 || tag==9){kind=op;}
        }else if(op>=13 && op<=16 && !types::unsigned(p.types[a as usize])){
            kind=op;
            // Consume the following branch only inside this charged block.
            // Keep the comparison result live for other uses.
            if(pc+1<p.count && costs[pc+1]==0 && p.code[at+10]==dst){
                let u8 next=p.code[at+8];
                if(next==20 || next==21){
                    branch=next;
                    target=p.code[at+11];
                }
            }
        }
        code[pc]=Decoded{.op=kind,.dst=dst,.a=a,.b=b,.tag=tag,.branch=branch,.target=target};
        pc+=1;
    }
}

struct Program { ir::Program body; usize[256] costs; u8[64] digest; Bound bound; bool fast; Trace trace; Decoded[256] decoded; u8[273] fields; }
struct Event { i64 value; usize used; usize offset; u8 error; }

fn Program empty(){return Program{.body=ir::empty(),.costs=[0;256],.digest=[0;64],.bound=Bound{.fuel=0,.depth=0},.fast=false,.trace=empty_trace(),.decoded=[blank();256],.fields=[0;273]};}

// Only verified pure scalar instructions can enter this schedule. Branch
// targets, both sides of a conditional, calls and returns end a block.
// Straight-line spans are split at 16 visits for cancellation and deadlines.
fn Result<usize,errors::Error> schedule(ref ir::Program p,ref mut usize[] costs){
    var bool[256] leader=[false;256];
    var usize f=0;
    while(f<p.function_count){leader[p.starts[f]]=true;f+=1;}
    var usize pc=0;
    while(pc<p.count){
        let usize at=pc*8;
        let u8 op=p.code[at];
        if(op==0 || op>32){return .err(errors::make(5,p.offsets[pc]));}
        if(op==19 || op==22){leader[p.code[at+2] as usize]=true;}
        if(op==20 || op==21){leader[p.code[at+3] as usize]=true;}
        if(op==24){leader[p.code[at+4] as usize]=true;}
        if((op==8 || op==9 || (op>=19 && op<=22) || op==24 || op==25) && pc+1<p.count){
            leader[pc+1]=true;
        }
        pc+=1;
    }
    pc=0;
    while(pc<p.count){
        let usize start=pc;
        pc+=1;
        while(pc<p.count && !leader[pc] && pc-start<16){pc+=1;}
        costs[start]=pc-start;
    }
    return .ok(p.count);
}

// Framed source snapshot, never bytecode. One-byte scope and function
// lengths, entry bytes, then records of scope length and little-endian
// two-byte source length followed by the scope and exact source bytes.
fn Result<usize,errors::Error> lower_project(ref mut ir::Program p,ref u8[] data,u8 tag,usize deadline){
    let errors::Error bad=errors::absent(3,0);
    if(data.len<3){return .err(bad);}
    let usize scope=data[0] as usize;
    let usize name=data[1] as usize;
    let usize first=2+scope+name;
    if(scope==0 || scope>128 || name==0 || name>64 || first>=data.len){return .err(bad);}
    var sources::Builder builder=switch(sources::builder(4096,4096)){
        case .ok(v):{v}case .err(_):{return .err(bad);}
    };
    var usize at=first;
    while(at<data.len){
        if(data.len-at<3){return .err(bad);}
        let usize m=data[at] as usize;
        let usize n=data[at+1] as usize+256*(data[at+2] as usize);
        at+=3;
        if(m==0 || m>128 || n==0 || m+n>data.len-at){return .err(bad);}
        if(!sources::add(ref mut builder,data[at..at+m],data[at+m..at+m+n]).is_ok){return .err(bad);}
        at+=m+n;
    }
    let sources::Snapshot snapshot=switch(sources::freeze(ref builder)){
        case .ok(v):{v}case .err(_):{return .err(bad);}
    };
    var engine::ProjectPreparation prepared=engine::scalar_cli_preparation();
    while(engine::project_preparation_work(ref prepared,ref snapshot).phase!=5){
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        switch(engine::advance_scalar_project_with_helpers(ref mut prepared,ref snapshot,tag==9)){
            case .ok(_):{}case .err(e):{return .err(e.diagnostic.code);}
        };
    }
    let engine::StagedProjectEval selected=switch(engine::bind_staged_scalar_project(ref prepared,snapshot,data[2..2+scope],data[2+scope..first])){
        case .ok(v):{v}case .err(e):{return .err(e.diagnostic.code);}
    };
    let ref modules::Index index=engine::staged_project_index(ref selected);
    var usize fuel=modules::compile_fuel(index);
    var compiler::EvalBody body=compiler::begin_indexed_scalar_body(index,engine::staged_project_symbol(ref selected),p,deadline,ref mut fuel,tag)?;
    while(!compiler::advance_eval_body(sources::payload(modules::snapshot(index)),p,ref mut body,deadline,ref mut fuel,true)?){}
    var verifier::Validation state=verifier::begin_scalar_validation(p,deadline,ref mut fuel,tag==9)?;
    while(!verifier::advance_scalar_validation(p,ref mut state,deadline,ref mut fuel)?){}
    discard verifier::finish_scalar_validation(p,ref state,deadline,ref mut fuel)?;
    var verifier::ScalarGraphWork graph=verifier::scalar_graph_work();
    while(!verifier::advance_scalar_project_graph(p,ref mut graph,deadline,ref mut fuel)?){}
    return .ok(p.count);
}

fn Result<usize,errors::Error> seal(ref mut Program program,ref u8[] source,u8 kind,usize deadline){
    let bool project=kind>=16;
    let bool record_input=kind==10 || kind==11;
    let u8 tag=if(record_input){if(kind==10){1}else{9}}else if(project){kind-16}else{kind};
    if(source.len==0 || source.len>if(project){6400}else{4096} || (tag!=1 && tag!=9)){return .err(errors::absent(10,0));}
    if(record_input){
        var usize fuel=budget::unlimited();
        var u8[273] fields=[0;273];
        discard compiler::lower_integer_entry(source,ref mut program.body,tag,ref mut fields,deadline,ref mut fuel)?;
        discard verifier::inspect_record_entry(ref program.body,tag,deadline,ref mut fuel)?;
        program.fields=fields;
    }else if(project){
        discard lower_project(ref mut program.body,source,tag,deadline)?;
    }else{
        var usize fuel=budget::unlimited();
        discard compiler::lower_eval_scalar(source,ref mut program.body,tag,deadline,ref mut fuel)?;
        discard verifier::inspect_eval_scalar(ref program.body,tag,deadline,ref mut fuel)?;
    }
    var usize[256] costs=[0;256];
    discard schedule(ref program.body,ref mut costs)?;
    var Trace trace=empty_trace();
    let Bound bound=proof(ref program.body,ref costs,ref mut trace,0);
    program.trace=trace;
    program.fast=bound.fuel!=0 && bound.depth==1 && program.body.call_count==0;
    if(program.fast){
        var Decoded[256] decoded=[blank();256];
        prepare_leaf(ref program.body,ref costs,ref mut decoded);
        program.decoded=decoded;
    }
    program.bound=bound;
    program.costs=costs;
    let ref u8[] prefix=if(record_input){
        b"brownie.record/1|packed-le|main::evaluate|pure|fuel/3|"
    }else if(kind==17){
        b"brownie.deployment/1|project/1|i32|pure|fuel/2|"
    }else if(kind==25){
        b"brownie.deployment/1|project/1|i64|pure|fuel/2|"
    }else if(tag==1){
        b"brownie.deployment/1|scalar/1|main::evaluate|i32|pure|fuel/2|"
    }else{
        b"brownie.deployment/1|scalar/1|main::evaluate|i64|pure|fuel/2|"
    };
    let u8[64] hash=switch(sha::digest(source)){case .ok(d):{sha::hexadecimal(d)} case .err(_):{return .err(errors::absent(5,0));}};
    var u8[160] encoded=[0;160];
    var usize i=0;
    while(i<prefix.len){encoded[i]=prefix[i];i+=1;}
    while(i<prefix.len+64){encoded[i]=hash[i-prefix.len];i+=1;}
    program.digest=switch(sha::digest(ref encoded[..i])){
        case .ok(d):{sha::hexadecimal(d)}
        case .err(_):{return .err(errors::absent(5,0));}
    };
    program.digest=contract::identity(program.digest)?;
    return .ok(program.body.count);
}

fn Event failure(errors::Error e,usize used){
    return Event{.value=0,.used=used,.offset=e.offset,.error=if(e.kind==0){5}else{e.kind}};
}
fn Event compile(ref mut Program program,ptr u8 data,usize length,u8 tag,usize deadline){
    let ref u8[] source=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(seal(program,source,tag,deadline)){
        case .ok(_):{Event{.value=0,.used=0,.offset=0,.error=0}}
        case .err(e):{failure(e,0)}
    };
}

struct State {
    i64[4096] registers; usize[32] pcs; usize[32] destinations;
    usize frame; usize pc; usize remaining;
}
// Layout witness. Transport clears all reachable frames and control state.
fn State empty_state(){
    return State{.registers=[0;4096],.pcs=[0;32],.destinations=[0;32],
        .frame=0,.pc=0,.remaining=0};
}
fn void begin(ref Program program,ref mut State state,i64 argument,usize fuel){
    state.pc=program.body.starts[program.body.entry];
    state.remaining=fuel;
    state.registers[program.body.register_starts[program.body.entry]]=argument;
}

// Yield only at a leader. The next call never charges a partial block twice.
fn Result<Option<i64>,errors::Error> execute(ref ir::Program p,ref usize[] costs,ref Trace trace,
    ref mut State state,usize deadline,usize quantum){
    var usize pc=state.pc;
    var usize frame=state.frame;
    var usize[32] pcs=state.pcs;
    var usize[32] destinations=state.destinations;
    var usize blocks=0;
    while(pc<p.count && blocks<quantum){
        blocks+=1;
        if(unsafe{bc3_revoked()}!=0){return .err(errors::absent(errors::cancelled_kind(),0));}
        if(clock::expired(deadline)){return .err(errors::absent(errors::deadline_kind(),0));}
        let usize cost=costs[pc];
        if(cost==0 || cost>16 || cost>p.count-pc){return .err(errors::make(5,p.offsets[pc]));}
        let usize debit=trace.blocks[pc].cost;
        if(state.remaining<debit){return .err(errors::make(8,p.offsets[pc]));};
        state.remaining=state.remaining-debit;
        let usize base=frame*128;
        var usize left=cost;
        while(left>0){
            let u8 op=p.code[pc*8];
            if(op==8){
                let i64 value=state.registers[base+p.code[pc*8+2] as usize];
                if(frame==0){return .ok(.some(value));}
                state.registers[base-128+destinations[frame]]=value;
                pc=pcs[frame];frame-=1;
            }else if(op==9){
                pc=calls::scalar_call(p,pc,frame,ref mut state.registers,ref mut pcs,ref mut destinations)?;
                frame+=1;
            }else{
                pc=vm::scalar_next(p,pc,ref mut state.registers[base..base+128])?;
            }
            left-=1;
        }
    }
    if(pc>=p.count){return .err(errors::absent(5,0));}
    state.pc=pc;state.frame=frame;state.pcs=pcs;state.destinations=destinations;
    return .ok(.none);
}

fn Event step(ref Program program,ref mut State state,usize fuel,usize deadline,usize quantum){
    return switch(execute(ref program.body,ref program.costs,ref program.trace,state,deadline,quantum)){
        case .ok(v):{switch(v){
            case .some(value):{Event{.value=value,.used=fuel-state.remaining,.offset=0,.error=0}}
            case .none:{Event{.value=0,.used=fuel-state.remaining,.offset=0,.error=255}}
        }}
        case .err(e):{failure(e,fuel-state.remaining)}
    };
}

// Synchronous scalar leaves only. A finite depth-one proof covers the full
// budget before entry. Preserve block charges (even on arithmetic traps),
// deadline and revocation checks. The stepped VM remains the reference path.
fn Event leaf(ref Program program,i64 argument,usize fuel,usize deadline){
    if(program.body.registers<=32){
        var i64[32] small=[0;32];
        return run_leaf(program,argument,fuel,deadline,ref mut small);
    }
    var i64[128] full=[0;128];
    return run_leaf(program,argument,fuel,deadline,ref mut full);
}

// The host has already unpacked all verified fields into the entry frame.
// Use the same decoded operations and charged boundaries as scalar leaves.
fn Event record_leaf(ref Program program,ref mut State state,usize fuel,usize deadline){
    let i64 first=state.registers[program.body.register_starts[program.body.entry]];
    return run_leaf(program,first,fuel,deadline,ref mut state.registers[..128]);
}

fn Event run_leaf(ref Program program,i64 argument,usize fuel,usize deadline,ref mut i64[] registers){
    let ref ir::Program p=ref program.body;
    let usize bound=program.bound.fuel;
    if(bound==0 || bound>fuel || program.bound.depth!=1 || p.call_count!=0){
        return failure(errors::absent(5,0),0);
    }
    registers[p.register_starts[p.entry]]=argument;
    var usize pc=p.starts[p.entry];
    var usize used=0;
    // A verified call-free acyclic path visits at most p.count instructions.
    while(pc<p.count && used<bound){
        if(unsafe{bc3_revoked()}!=0){return failure(errors::absent(errors::cancelled_kind(),0),used);}
        // This synchronous SDK path has no compiler stop probe.
        if(deadline!=0 && clock::now()>=deadline){return failure(errors::absent(errors::deadline_kind(),0),used);}
        var usize left=program.costs[pc];
        if(left==0){return failure(errors::make(5,p.offsets[pc]),used);}
        used+=program.trace.blocks[pc].cost;
        while(left>0){
            let Decoded inst=program.decoded[pc];
            let u8 op=inst.op;
            let usize a=inst.a as usize;
            let usize b=inst.b as usize;
            let usize dst=inst.dst as usize;
            if(op==8){
                return Event{.value=registers[a],.used=used,.offset=0,.error=0};
            }else if(op==1){
                registers[dst]=p.constants[a];
                pc+=1;
            }else if(op==17){
                registers[dst]=registers[a];
                pc+=1;
            }else if(op==19){
                pc=a;
            }else if(op==20 || op==21){
                pc=if((registers[a]==0)==(op==20)){b}else{pc+1};
            }else if(op>=13 && op<=16){
                let i64 x=registers[a];
                let i64 y=registers[b];
                let bool yes=if(op==13){x<y}else if(op==14){x<=y}else if(op==15){x>y}else{x>=y};
                registers[dst]=if(yes){1}else{0};
                if(inst.branch==0){
                    pc+=1;
                }else{
                    pc=if(yes==(inst.branch==21)){inst.target as usize}else{pc+2};
                    left-=1;
                }
            }else if(op>=2 && op<=6){
                registers[dst]=switch(arithmetic::signed(op,registers[a],registers[b],inst.tag,p.offsets[pc])){
                    case .ok(v):{v}
                    case .err(e):{return failure(e,used);}
                };
                pc+=1;
            }else{
                pc=switch(vm::scalar_next(p,pc,registers)){
                    case .ok(v):{v}
                    case .err(e):{return failure(e,used);}
                };
            }
            left-=1;
        }
    }
    return failure(errors::absent(5,0),used);
}

fn binary::Store compile_bytes(ref mut Event diagnostic,ptr u8 data,usize length,usize deadline){
    let ref u8[] source=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    return switch(binary::compile(source,deadline)){
        case .ok(v):{v}
        case .err(e):{*diagnostic=failure(e,0);binary::empty()}
    };
}
fn Event eval_bytes(ref binary::Store store,ref mut State state,ptr u8 data,usize length,usize fuel,usize poll_token,u32 reference){
    let ref u8[] input=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    var usize remaining=fuel;
    return switch(binary::evaluate(store,ref mut state.registers,input,ref mut remaining,poll_token,reference)){
        case .ok(v):{Event{.value=v,.used=fuel-remaining,.offset=0,.error=0}}
        case .err(e):{failure(e,fuel-remaining)}
    };
}

// The serial lane has already selected a compact, non-reference plan.
fn Event compact_row(ref binary::Prepared plan,ref ir::Program code,ref mut State state,
    ptr u8 data,usize length,usize fuel,usize poll_token){
    let ref u8[] input=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    // Only complete, funded exits bypass the general result conversion.
    // A miss has not polled, charged Fuel or touched the input.
    let ref layout::Leaf leaf=ref plan.compact.leaf;
    let u8 mode=plan.compact.mode;
    if((mode>=3 || (mode==2 && length<leaf.rhs)) && (mode!=6 || leaf.index<length)){
        let usize input_cost=contract::input_cost(length);
        let usize start=input_cost+plan.entry_cost;
        if(fuel>=input_cost+plan.minimum && fuel>=start+leaf.yes_cost && fuel>=start+leaf.no_cost){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                return failure(errors::absent(errors::deadline_kind(),0),start);
            }
            if(mode>=5){
                let usize left=if(mode==6){input[leaf.index] as usize}else{length};
                let bool hit=if(leaf.op==11){left==leaf.rhs}else if(leaf.op==12){left!=leaf.rhs}
                              else if(leaf.op==45){left<leaf.rhs}else{left>leaf.rhs};
                if(!hit){return Event{.value=leaf.no,.used=start+leaf.no_cost,.offset=0,.error=0};}
            }
            return Event{.value=leaf.yes,.used=start+leaf.yes_cost,.offset=0,.error=0};
        }
    }
    var usize remaining=fuel;
    return switch(binary::compact_row(plan,code,ref mut state.registers,input,ref mut remaining,poll_token)){
        case .ok(v):{Event{.value=v,.used=fuel-remaining,.offset=0,.error=0}}
        case .err(e):{failure(e,fuel-remaining)}
    };
}

// A compact byte proof prices original instructions before specialization.
// Fold admission into the entry, which is never a legal call target.
struct ByteProof { Bound bound; Trace trace; }

// Recognize one straight-line reduction whose verified counter increases
// by one up to input.len. The final failing test also consumes Fuel.
fn usize sum_bound(ref ir::Program p,ref layout::Plan plan,usize limit,ref mut Trace trace){
    if(p.function_count!=1){return 0;}
    var usize head=256;
    var usize back=256;
    var usize branch=256;
    var usize pc=0;
    while(pc<p.count){
        let usize at=pc*8;
        let u8 op=p.code[at];
        if(op==22){
            if(back!=256){return 0;}
            back=pc;
            head=p.code[at+2] as usize;
        }else if(op==20){
            if(branch!=256){return 0;}
            branch=pc;
        }else if(op==19 || op==21 || op==78 || (op==8 && pc+1!=p.count)){return 0;}
        pc+=1;
    }
    if(head==256 || branch!=head+3 || branch>=back || back+1>=p.count ||
       plan.blocks[head]>>56!=72 || layout::length(plan.blocks[head])!=4 ||
       p.code[(head+1)*8]!=72 || p.code[branch*8+3] as usize!=back+1){return 0;}
    var usize total=0;
    pc=0;
    while(pc<p.count){
        let usize visits=if(pc<head || pc>back){1}else if(pc<=branch){limit+1}else{limit};
        trace.blocks[pc].visits=visits;
        trace.blocks[pc].successor=if(pc==back){head}else if(pc+1<p.count){pc+1}else{256};
        total+=trace.blocks[pc].cost*visits;
        pc+=1;
    }
    trace.reason=0;
    trace.unresolved=256;
    return total;
}

fn ByteProof byte_proof(ref binary::Store store,usize limit){
    var Trace trace=empty_trace();
    let ref binary::Prepared plan=binary::prepared(store);
    let ref ir::Program p=binary::body(store);
    if(!plan.compact.ready){
        trace.entry=256;
        trace.reason=3;
        return ByteProof{.bound=Bound{.fuel=0,.depth=0},.trace=trace};
    }
    var usize[256] spans=[0;256];
    var usize pc=0;
    while(pc<p.count){spans[pc]=1;pc+=1;}
    let usize setup=contract::input_cost(limit)+plan.minimum;
    var Bound bound=proof(p,ref spans,ref mut trace,setup);
    if(bound.fuel==0 && trace.reason==1){
        let usize total=sum_bound(p,ref plan.compact,limit,ref mut trace);
        if(total!=0){bound=Bound{.fuel=total,.depth=1};}
    }
    return ByteProof{.bound=bound,.trace=trace};
}

// Transport roots, never called by a host.
fn i32 main(){
    unsafe{bc3_marker(1)};
    var Program program=empty();
    let ptr u8 source=unsafe{bc3_witness()};
    unsafe{bc3_marker(2)};
    discard compile(ref mut program,source,1,1,0);
    unsafe{bc3_marker(3)};
    var State state=empty_state();
    unsafe{bc3_marker(6)};
    begin(ref program,ref mut state,0,1);
    unsafe{bc3_marker(4)};
    discard step(ref program,ref mut state,1,0,1);
    unsafe{bc3_marker(17)};
    discard record_leaf(ref program,ref mut state,1,0);
    unsafe{bc3_marker(5)};
    discard leaf(ref program,0,1,0);
    var Event diagnostic=Event{.value=0,.used=0,.offset=0,.error=0};
    unsafe{bc3_marker(7)};
    let binary::Store store=compile_bytes(ref mut diagnostic,source,1,0);
    unsafe{bc3_marker(8)};
    discard eval_bytes(ref store,ref mut state,source,1,1,0,0);
    unsafe{bc3_marker(13)};
    let ref binary::Prepared prepared=binary::prepared(ref store);
    unsafe{bc3_marker(14)};
    let ref ir::Program body=binary::body(ref store);
    unsafe{bc3_marker(15)};
    discard compact_row(prepared,body,ref mut state,source,1,1,0);
    unsafe{bc3_marker(12)};
    discard binary::eligible(ref store);
    unsafe{bc3_marker(10)};
    discard binary::scratch_bytes(ref store);
    unsafe{bc3_marker(11)};
    discard binary::reset_cells(ref store);
    unsafe{bc3_marker(16)};
    discard byte_proof(ref store,1);
    unsafe{bc3_marker(9)};
    binary::dispose(store);
    return 0;
}
