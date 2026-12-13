module byte_fast;

import ir as ir;
import static_ir as statics;
import types as types;
import cells as cells;
import errors as errors;
import fuel as meter;
import arithmetic as arithmetic;
import bits as bits;
import shifts as shifts;

unsafe extern C fn u32 bc3_vm_stopped(usize deadline);

pub struct Instruction { u8 op; u8 dst; u8 a; u8 b; u8 run; u8 tag; }
pub struct Plan { bool ready; Instruction[256] code; usize[256] suffix; }

// Total debit on success, including the dispatch unit. A transfer is
// always last in its run. No callee or branch target is charged here.
fn usize charge(u8 op,usize arity){
    if(op==8){return 1+meter::input_frame()+meter::result_leave();}
    if(op==78){
        return 1+meter::input_frame()+meter::reference_call(1,0)+meter::input_arguments(1)+meter::result_enter()+arity;
    }
    if(op==77){return 1+meter::input_metadata()+meter::reference_parameter(false);}
    if(op>=70 && op<=72){return 1+meter::input_metadata()+meter::static_instruction(op,0,0);}
    return 1;
}

// Verified temporaries have one defining PC. Count all readers, including
// calls and both sides of branches, before reducing their live ranges.
// The arrays are preparation scratch only. A jump into a pair or between
// a slot load and its consumer can reuse a prior iteration's value.
fn void shorten(ref ir::Program p,ref mut Plan plan){
    var usize[128] uses=[0;128];
    var bool[256] target=[false;256];
    var usize pc=p.count;
    while(pc>0){
        pc-=1;
        let usize at=pc*8;
        let u8 op=p.code[at];
        let usize a=p.code[at+2] as usize;
        let usize b=p.code[at+3] as usize;
        if(op==19 || op==22){target[a]=true;}
        else if(op==20 || op==21){target[b]=true;uses[a]+=1;}
        else if(op==78){
            var usize j=1;
            while(j<p.arities[a]){
                uses[p.call_args[b*8+j] as usize]+=1;
                j+=1;
            }
        }else if(op==71){uses[b]+=1;}
        else if(op!=1 && op!=70 && op!=72 && op!=77){
            uses[a]+=1;
            if((op>=2 && op<=6) || (op>=11 && op<=16) || (op>=28 && op<=32)){uses[b]+=1;}
        }
    }
    while(pc<p.count){
        let u8 op=p.code[pc*8];
        let Instruction inst=plan.code[pc];
        let usize dst=inst.dst as usize;
        if(op==1 || op==71 || (op>=10 && op<=16)){
            // These pairs may drop the producer's write only when the
            // second instruction is its sole reader. Otherwise unfuse.
            if(inst.tag!=0 && (uses[dst]!=1 || target[pc+1])){plan.code[pc].tag=0;}
        }else if(op==17 && uses[dst]==1){
            // Forward the source slot through a straight-line region with
            // no intervening stores. Keep the load PC for Fuel and polls.
            var usize i=pc+1;
            while(i<pc+(inst.run as usize) && !target[i]){
                let u8 next=p.code[i*8];
                if(next==78){break;}
                if(((next>=2 && next<=8) || (next>=10 && next<=16) || next==18 ||
                    next==20 || next==21 || (next>=26 && next<=32)) && plan.code[i].a==inst.dst){
                    plan.code[i].a=inst.a;
                    plan.code[pc].dst=128;
                    break;
                }
                if(((next>=2 && next<=6) || (next>=11 && next<=16) || (next>=28 && next<=32) ||
                    next==71) && plan.code[i].b==inst.dst){
                    plan.code[i].b=inst.a;
                    plan.code[pc].dst=128;
                    break;
                }
                if(next==18){break;}
                i+=1;
            }
        }
        pc+=1;
    }
}

// Additional restrictions on a fully verified, immutable input program.
// Every function takes the original input in position zero. No other
// instruction can create a view, substitute a literal or return a reference.
pub fn Plan prepare(ref ir::Program p,ref statics::Sites sites,usize depth){
    let Instruction blank=Instruction{.op=0,.dst=0,.a=0,.b=0,.run=0,.tag=0};
    var Plan plan=Plan{.ready=false,.code=[blank;256],.suffix=[0;256]};
    if(depth==0 || depth>31 || p.arrays.count!=0 || p.records.count!=0 || p.list_used!=0){return plan;}
    var usize f=0;
    while(f<p.function_count){
        let usize first=p.register_starts[f];
        if(p.arities[f]==0 || sites.parameters[first]!=3 || sites.results[f]!=0 ||
            !types::scalar(p.return_types[f]) || sites.formal_sites[first]==0){return plan;}
        let usize site=(sites.formal_sites[first] as usize)-1;
        if(site>=16 || sites.functions[site]!=f || sites.kinds[site]!=3 ||
            sites.definitions[site]!=p.starts[f]){return plan;}
        var usize i=1;
        while(i<p.arities[f]){
            if(sites.parameters[first+i]!=0 || p.slice_parameters[first+i]!=0 ||
                !types::scalar(p.types[first+i])){return plan;}
            i+=1;
        }
        // Decode backwards. Each PC carries its straight-line run length,
        // capped at the VM polling quantum and ending at control transfers.
        var usize pc=p.ends[f];
        var u8 run=0;
        while(pc>p.starts[f]){
            pc-=1;
            let usize at=pc*8;
            let u8 op=p.code[at];
            let u8 dst=p.code[at+1];
            let u8 a=p.code[at+2];
            let u8 b=p.code[at+3];
            if(op==77){
                if(pc!=p.starts[f] || dst as usize!=site || a as usize!=first || b!=3){return plan;}
            }else if(op==70){
                if(dst as usize!=site){return plan;}
            }else if(op==71 || op==72){
                if(a as usize!=site){return plan;}
            }else if(op==78){
                if(a as usize>=p.function_count || b as usize>=p.call_count ||
                   p.call_args[(b as usize)*8] as usize!=192+site){return plan;}
                var usize j=1;
                while(j<p.arities[a as usize]){
                    if(p.call_args[(b as usize)*8+j]>=128){return plan;}
                    j+=1;
                }
            }else if(!((op>=1 && op<=22 && op!=9) || (op>=26 && op<=32))){return plan;}
            if(op==8 || op==78 || (op>=19 && op<=22) || run==16){run=0;}
            let usize arity=if(op==78){p.arities[a as usize]}else{0};
            let usize rest=if(run==0){0}else{plan.suffix[pc+1]};
            plan.suffix[pc]=charge(op,arity)+rest;
            run+=1;
            // Only the internal plan uses op+32 for unsigned arithmetic
            // and ordering. Comparisons have a bool destination, so their
            // signedness comes from the left operand. All other opcodes
            // retain their original numbers (including the byte Fuel keys).
            var u8 tag=0;
            var u8 operation=op;
            if(op>=2 && op<=7){
                tag=p.types[dst as usize];
                if(types::unsigned(tag)){operation+=32;}
            }else if(op>=13 && op<=16){
                if(types::unsigned(p.types[a as usize])){operation+=32;}
            }else if(op>=27 && op<=32){
                tag=p.types[dst as usize];
            }
            // Keep every original PC addressable. On operations with no
            // width, tag holds either a second destination + 1 (registers
            // are below 128) or a following branch opcode. Copies and
            // constants have a spare b field for the second operand.
            var u8 operand=b;
            if(run>=2){
                let Instruction next=plan.code[pc+1];
                if(op==17 && next.op==1){
                    tag=next.dst+1;
                    operand=next.a;
                }else if((op==71 && next.op==26 || op==1 && next.op==18) && next.a==dst){
                    tag=next.dst+1;
                }else if(op==18 && next.op==22){
                    tag=22;
                    operand=next.a;
                }else if(op>=10 && op<=16 && (next.op==20 || next.op==21) && next.a==dst){
                    tag=next.op;
                }
            }
            plan.code[pc]=Instruction{.op=operation,.dst=dst,.a=a,.b=operand,.run=run,.tag=tag};
        }
        f+=1;
    }
    shorten(p,ref mut plan);
    plan.ready=true;
    return plan;
}

// Only the fault path needs to reconstruct the unused part of a debit.
// A polling boundary or a short budget can end it before the run ends.
fn errors::Error fault(ref Plan plan,usize pc,usize stop,ref mut usize remaining,
                       usize consumed,errors::Error error){
    let usize tail=if(stop-pc<plan.code[pc].run as usize){plan.suffix[stop]}else{0};
    *remaining+=plan.suffix[pc]-tail-consumed;
    return error;
}

// Keep each debit at the same failure boundary as the saved VM. In
// particular a failed index consumes metadata but not the read itself.
pub fn Result<i64,errors::Error> run(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize deadline){
    var usize[32] resume=[0;32];
    var usize frame=1;
    var usize pc=p.starts[p.entry];
    // A call, return or branch ends a run but does not reset the poll
    // interval. Split the next run when it crosses the 16-instruction bound.
    var usize credit=0;
    while(pc<p.count){
        if(credit==0){
            if(unsafe{bc3_vm_stopped(deadline)}!=0){
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit=16;
        }
        let usize base=frame*128;
        let usize length=plan.code[pc].run as usize;
        var usize take=if(length<credit){length}else{credit};
        // Exclude any instructions beyond the next polling boundary.
        let usize full=plan.suffix[pc];
        var usize debit=if(take==length){full}else{full-plan.suffix[pc+take]};
        if(*remaining<debit){
            // A fault in the affordable prefix must win over later Fuel
            // exhaustion. Advance one instruction at a time in this case.
            take=1;
            debit=if(length==1){full}else{full-plan.suffix[pc+1]};
            if(*remaining<debit){
                let u8 op=plan.code[pc].op;
                if(*remaining>0){
                    *remaining-=1;
                    if(op==78 && frame>=31){return .err(errors::make(12,p.offsets[pc]));}
                    if((op==8 && *remaining>=meter::input_frame()) ||
                       (op==78 && *remaining>=meter::input_frame()+meter::result_enter())){
                        *remaining-=meter::input_frame();
                    }
                }
                return .err(errors::make(8,p.offsets[pc]));
            }
        };
        *remaining-=debit;
        credit-=take;
        let usize stop=pc+take;
        while(pc<stop){
            let Instruction inst=plan.code[pc];
            let u8 op=inst.op;
            let usize dst=inst.dst as usize;
            let usize a=inst.a as usize;
            let usize b=inst.b as usize;
            let usize offset=p.offsets[pc];
            if(op==8){
                let i64 value=registers[base+a];
                if(frame==1){return .ok(value);}
                let usize caller=resume[frame];
                frame-=1;
                registers[frame*128+(plan.code[caller].dst as usize)]=value;
                pc=caller+1;
                break;
            }
            if(op==78){
                if(frame>=31){
                    return .err(fault(plan,pc,stop,remaining,1,errors::make(12,offset)));
                }
                frame+=1;
                resume[frame]=pc;
                let usize target=frame*128+p.register_starts[a];
                var usize j=1;
                while(j<p.arities[a]){
                    registers[target+j]=registers[base+(p.call_args[b*8+j] as usize)];
                    j+=1;
                }
                pc=p.starts[a];
                break;
            }
            if(op>=19 && op<=22){
                if(op==19 || op==22){pc=a;}
                else if((registers[base+a]==0)==(op==20)){pc=b;}
                else{pc+=1;}
                break;
            }
            if(op==77 || op==70 || op==71 || op==72){
                if(op==71){
                    // prepare proved that every view is the whole input.
                    // Negative cells unpack into the upper half, outside any packet.
                    let usize index=cells::unpack(registers[base+b],offset)?;
                    if(index>=input.len){
                        return .err(fault(plan,pc,stop,remaining,1+meter::input_metadata(),errors::make(14,offset)));
                    }
                    let i64 byte=input[index] as i64;
                    if(inst.tag!=0 && pc+1<stop){
                        registers[base+(inst.tag as usize)-1]=byte;
                        pc+=1;
                    }else{registers[base+dst]=byte;}
                }
                else if(op==72){registers[base+dst]=cells::pack(input.len,offset)?;};
            }else if(op==1){
                let i64 literal=p.constants[a];
                if(inst.tag!=0 && pc+1<stop){
                    registers[base+(inst.tag as usize)-1]=literal;
                    pc+=1;
                }else{registers[base+dst]=literal;}
            }else if(op==17 || op==18 || op==26){
                // 128 marks a forwarded load, outside the 128-cell frame.
                if(dst!=128){registers[base+dst]=registers[base+a];}
                // Only consume a pair inside the already funded poll window.
                if(inst.tag!=0 && pc+1<stop){
                    if(op==18){
                        pc=b;
                        break;
                    }
                    registers[base+(inst.tag as usize)-1]=p.constants[b];
                    pc+=1;
                }
            }else{
                let i64 left=registers[base+a];
                // Unary instructions have no second register in this frame.
                let i64 right=if(op==7 || op==10 || op==27){0}else{registers[base+b]};
                var i64 value=0;
                if(op<=7){
                    value=switch(arithmetic::signed(op,left,right,inst.tag,offset)){
                        case .ok(v):{v}
                        case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                    };
                }else if(op>=45){
                    value=arithmetic::ordering(op-32,left,right,offset)?;
                }else if(op>=34){
                    value=switch(arithmetic::unsigned(op-32,left,right,inst.tag,offset)){
                        case .ok(v):{v}
                        case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                    };
                }else if(op>=31){
                    value=switch(shifts::apply(op,left,right,inst.tag,offset)){
                        case .ok(v):{v}
                        case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                    };
                }else if(op>=27){value=bits::apply(op,left,right,inst.tag,offset)?;}
                else if(op==10){value=if(left==0){1}else{0};}
                else if(op==11){value=if(left==right){1}else{0};}
                else if(op==12){value=if(left!=right){1}else{0};}
                else if(op==13){value=if(left<right){1}else{0};}
                else if(op==14){value=if(left<=right){1}else{0};}
                else if(op==15){value=if(left>right){1}else{0};}
                else{value=if(left>=right){1}else{0};}
                // Width tags are at most 12. Only a funded, single-use
                // comparison/branch pair can consume the boolean directly.
                if(inst.tag>=20 && pc+1<stop){
                    if((value==0)==(inst.tag==20)){pc=plan.code[pc+1].b as usize;}
                    else{pc+=2;}
                    break;
                }
                registers[base+dst]=value;
            }
            pc+=1;
        }
    }
    return .err(errors::make(5,0));
}
