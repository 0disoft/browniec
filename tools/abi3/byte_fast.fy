module byte_fast;

import byte_plan as layout;
import ir as ir;
import cells as cells;
import errors as errors;
import fuel as meter;
import arithmetic as arithmetic;
import bits as bits;
import shifts as shifts;

unsafe extern C fn u32 bc3_vm_stopped(usize poll_token);
unsafe extern C fn u32 bc3_sum_stopped(usize poll_token);

unsafe extern C fn u32 bc3_poll_seven(usize poll_token);

// Only the fault path needs to reconstruct the unused part of a debit.
// A polling boundary or a short budget can end it before the run ends.
fn errors::Error fault(ref layout::Plan plan,usize pc,usize stop,ref mut usize remaining,
                       usize consumed,errors::Error error){
    let usize tail=if(stop-pc<layout::length(plan.blocks[pc])){layout::cost(plan.blocks[stop])}else{0};
    *remaining+=layout::cost(plan.blocks[pc])-tail-consumed;
    return error;
}

struct ResumePoint { usize pc; usize credit; }

fn Result<i64,errors::Error> reduction_limit(ref layout::Plan plan,ref ir::Program p,ref i64[] registers,
    ref u8[] input,usize base,usize pc,usize body){
    if(body==pc+3){return .ok(registers[base+(plan.code[body-2].b as usize)]);}
    if(plan.code[pc+1].op==72){return cells::pack(input.len,0);}
    return .ok(p.constants[plan.code[pc+1].a as usize]);
}

// Reached only after the full range and the accumulator bound
// have been proved. Both checksum and byte reductions use this sum.
fn i64 seven_bytes(ref u8[] input,usize i){
    return (input[i] as i64)+(input[i+1] as i64)+(input[i+2] as i64)+(input[i+3] as i64)
           +(input[i+4] as i64)+(input[i+5] as i64)+(input[i+6] as i64);
}


fn Result<usize,errors::Error> reduce(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize pc,usize available){
    var usize credit=available;
    let u8 kind=plan.code[pc].dst;
    let usize body=pc+layout::length(plan.blocks[pc]);
    let usize steps=plan.blocks[pc]>>48;
    let usize iteration=(plan.blocks[pc]>>32)&65535;
    let usize counter=base+(plan.code[pc].a as usize);
    let usize acc=base+(plan.code[body].a as usize);
    let i64 limit=reduction_limit(plan,p,registers,input,base,pc,body)?;
    let i64 start=registers[counter];
    if(start<0 || start>=limit || *remaining<iteration){return .ok(credit);}

    // Bound the range by complete, funded iterations. Keep the partial
    // iteration at the original header for instruction-level fault order.
    let usize span=cells::unpack(limit-start,0)?;
    // The prepared debit fits 16 bits. Avoid division on fully funded
    // ordinary ranges and never multiply an unbounded guest limit.
    let usize count=if(span<=2147483647 && span*iteration<=*remaining){span}else{*remaining/iteration};
    let i64 end=start+cells::pack(count,0)?;
    var i64 value=registers[acc];
    if(kind==130){
        // The nonnegative series is monotone and its doubled sum fits
        // i64 for i32 endpoints. Polling still follows the source loop.
        let i64 result=value+(end-start)*(start+end-1)/2;
        if(result>2147483647){return .ok(credit);}
        // Every PC costs one unit. Visit only the polls in the funded
        // range, leaving a poll exactly at its end to the next header.
        let usize total=count*steps;
        while(credit<total){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                *remaining-=credit;
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit+=16;
        }
        *remaining-=total;
        registers[acc]=result;
        registers[counter]=end;
        return .ok(credit-total);
    }
    let i64 factor=p.constants[plan.code[body+1].a as usize];
    let i64 modulus=p.constants[plan.code[body+5].a as usize];
    // A 16 or 17 PC recurrence has one unit per PC. Keep the
    // original credit countdown and derive the paid prefix only on
    // a stop or a checked arithmetic fallback.
    var i64 index=start;
    while(index<end){
        let i64 product=value*factor;
        if(product< -2147483648 || product>2147483647 || product+index>2147483647){break;}
        value=(product+index)%modulus;
        if(credit==0){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                *remaining-=cells::unpack(index-start,0)?*steps;
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit=16;
        }
        if(credit<steps){
            if(unsafe{bc3_sum_stopped(poll_token)}!=0){
                *remaining-=cells::unpack(index-start,0)?*steps+credit;
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit+=16;
        }
        credit-=steps;
        index+=1;
    }
    let usize completed=if(index==end){count}else{cells::unpack(index-start,0)?};
    *remaining-=completed*steps;
    registers[acc]=value;
    registers[counter]=index;
    return .ok(credit);
}

// The first and second poll prefixes are fixed by prepare_header.
// All rejecting arms resume at a verified literal return.
fn Result<ResumePoint,errors::Error> run_header(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize pc){
    let ref layout::Header hdr=ref plan.header;
    let usize m=hdr.first;
    let bool first=(input[hdr.indices[0]] as i64)!=hdr.limits[0];
    if(unsafe{bc3_vm_stopped(poll_token)}!=0){
        *remaining-=hdr.first_cost;
        return .err(errors::absent(errors::deadline_kind(),0));
    }
    if(first){
        *remaining-=hdr.first_cost+5;
        return .ok(ResumePoint{.pc=m+21,.credit=11});
    }
    if((input[hdr.indices[1]] as i64)!=hdr.limits[1]){
        *remaining-=hdr.first_cost+layout::cost(plan.blocks[m+6])+2;
        return .ok(ResumePoint{.pc=m+21,.credit=6});
    }
    if((input[hdr.indices[2]] as i64)!=hdr.limits[2]){
        *remaining-=hdr.second_cost;
        return .ok(ResumePoint{.pc=m+21,.credit=1});
    }
    // The count index literal fills PC 32. Its byte is read only
    // after polling. A failed upper bound skips six arithmetic PCs.
    if(unsafe{bc3_vm_stopped(poll_token)}!=0){
        *remaining-=hdr.second_cost+1;
        return .err(errors::absent(errors::deadline_kind(),0));
    }
    let usize c=hdr.count;
    let i64 count=input[hdr.indices[3]] as i64;
    if(count>hdr.limits[3]){
        *remaining-=hdr.full_cost-6;
        return .ok(ResumePoint{.pc=c+15,.credit=8});
    };
    *remaining-=hdr.full_cost;
    let i64 size=cells::pack(input.len,0)?;
    if(size!=p.constants[plan.code[c+7].a as usize]+p.constants[plan.code[c+8].a as usize]*count){
        return .ok(ResumePoint{.pc=c+15,.credit=2});
    }
    // Preserve all guard outputs for arbitrary successful continuations.
    registers[base+(plan.code[pc+1].dst as usize)]=size;
    registers[base+(plan.code[m+4].dst as usize)]=0;
    registers[base+(plan.code[m+12].dst as usize)]=0;
    registers[base+(plan.code[c+2].dst as usize)]=count;
    registers[base+(plan.code[c+5].dst as usize)]=0;
    // The length guard proves the subtraction. These two unit PCs
    // end exactly at the next poll, before the normal checksum call.
    if(hdr.args!=0 && *remaining>=2){
        let usize site=hdr.args+2;
        registers[base+(plan.code[site].b as usize)]=size-1;
        *remaining-=2;
        return .ok(ResumePoint{.pc=site,.credit=0});
    }
    return .ok(ResumePoint{.pc=plan.code[c+14].b as usize,.credit=2});
}

// Follow the original short-circuit successors. Each block checks its
// own budget and range before reading, including after a taken branch.
fn Result<ResumePoint,errors::Error> run_guards(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize start_pc,usize available){
    var usize pc=start_pc;
    var usize credit=available;
    // The forwarding call paid two PCs. The length guards and first
    // comparison use the remaining 14. Keep the unfunded path intact.
    let ref layout::Header hdr=ref plan.header;
    if(hdr.first!=0 && available==14 && pc==p.starts[plan.code[p.starts[p.entry]+1].a as usize] &&
       input.len>=plan.leaf.rhs && input.len<=hdr.upper && *remaining>=hdr.full_cost){
        return run_header(plan,p,registers,input,remaining,poll_token,base,pc);
    }
    while(pc<p.count){
        let usize run=plan.blocks[pc];
        if(run>>55!=1){break;}
        let usize kind=(run>>48)&7;
        // A complete guard ends at its original conditional jump.
        // Prove bounds and arithmetic before committing any debit.
        let usize steps=layout::length(run);
        if(*remaining<layout::cost(run)){break;}
        if(kind==6){
            if(credit<steps){
                if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                    *remaining-=credit;
                    return .err(errors::absent(errors::deadline_kind(),0));
                }
                credit+=16;
            };
            *remaining-=steps;
            credit-=steps;
            let i64 flag=registers[base+(plan.code[pc].a as usize)];
            let usize slot=(run>>32)&255;
            if(slot!=0){registers[base+slot-1]=flag;}
            let layout::Instruction branch=plan.code[pc+steps-1];
            pc=if((flag!=0)==(branch.op==21)){branch.b as usize}else{pc+steps};
            continue;
        }
        let usize predicate=(run>>51)&3;
        let layout::Instruction first=plan.code[pc];
        var i64 left=0;
        var i64 right=0;
        var usize index=0;
        if(kind==1){
            left=cells::pack(input.len,0)?;
            right=p.constants[plan.code[pc+2].a as usize];
        }else if(kind==2){
            left=registers[base+(first.b as usize)];
            if(left<0){break;}
            right=p.constants[first.a as usize];
        }else if(kind==4){
            let i64 count=registers[base+(first.b as usize)];
            if(count<0 || count>2147483647){break;}
            left=registers[base+(plan.code[pc+4].a as usize)];
            right=p.constants[first.a as usize]+p.constants[plan.code[pc+1].a as usize]*count;
        }else{
            index=cells::unpack(p.constants[first.a as usize],0)?;
            if(index>=input.len){break;}
            let u8 literal=if(kind==3){first.b}else{plan.code[pc+3].a};
            right=p.constants[literal as usize];
        }
        if(credit<steps){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                *remaining-=layout::cost(run)-layout::cost(plan.blocks[pc+credit]);
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit+=16;
        };
        *remaining-=layout::cost(run);
        credit-=steps;
        if(kind==1){registers[base+(plan.code[pc+1].dst as usize)]=left;}
        if(kind==3 || kind==5){
            left=input[index] as i64;
            if(kind==5){registers[base+(plan.code[pc+2].dst as usize)]=left;}
        }
        let bool result=if(predicate==0){left==right}else if(predicate==1){left!=right}
                        else if(predicate==2){left<right}else{left>right};
        let usize save=(run>>32)&255;
        let usize copy=(run>>40)&255;
        let i64 value=if(result){1}else{0};
        if(save!=0){registers[base+save-1]=value;}
        if(copy!=0){registers[base+copy-1]=value;}
        let layout::Instruction jump=plan.code[pc+steps-1];
        pc=if(result==(jump.op==21)){jump.b as usize}else{pc+steps};
        continue;
    }
    return .ok(ResumePoint{.pc=pc,.credit=credit});
}

fn Result<usize,errors::Error> run_records(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize h,usize available,i64 start,i64 limit){
    let usize header=plan.blocks[h];
    let usize kind=header>>56;
    let usize n=layout::length(header);
    let layout::RecordPlan spec=if(plan.record.pc==h && plan.record.steps!=0){plan.record}else{layout::record_plan(plan,p,h)};
    let usize index=base+((header>>32)&255);
    let usize cursor=base+(spec.cursor as usize);
    let usize previous=base+(spec.previous as usize);
    let usize acc=base+spec.acc;
    let i64 offset=registers[cursor];
    if(limit>2147483647 || offset<0 || offset>2147483647){return .ok(available);}
    let i64 stride=spec.stride;
    if(stride<=0 || stride>2147483647){return .ok(available);}
    let i64 total=if(kind==68){(limit-start+stride-1)/stride}else{limit-start};
    let usize steps=spec.steps;
    let usize debit=spec.debit;
    var usize count=cells::unpack(total,0)?;
    if(count*debit>*remaining){count=*remaining/debit;}
    if(count==0){return .ok(available);}
    let i64 last=offset+(cells::pack(count,0)?-1)*stride+spec.width;
    if(cells::unpack(last,0)?>=input.len){return .ok(available);}
    let usize delta=cells::unpack(spec.delta,0)?;
    let usize low=cells::unpack(spec.price,0)?;
    let usize step=cells::unpack(stride,0)?;
    let i64 factor=if(kind==69){registers[base+(spec.factor as usize)]}else{1};
    let bool strict=spec.strict;
    var usize credit=available;
    var usize pos=cells::unpack(offset,0)?;
    var i64 prev=registers[previous];
    var i64 value=registers[acc];
    var usize done=0;
    while(done<count){
        if(credit==0){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                *remaining-=done*debit;
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit=16;
        }
        // These local checks inspect only the proven immutable range.
        // A failed candidate leaves the entire record to the original VM.
        let i64 id=input[pos] as i64;
        if(id<prev || (strict && id==prev)){break;}
        let i64 q=input[pos+delta] as i64;
        var i64 weight=factor;
        if(kind==70){
            if(q==0){break;}
            weight=(input[pos+low] as i64)+256*(input[pos+low+1] as i64);
        }
        let i64 product=q*weight;
        let i64 sum=value+product;
        if(product< -2147483648 || product>2147483647 || sum< -2147483648 || sum>2147483647){break;}
        while(credit<steps){
            if(unsafe{bc3_sum_stopped(poll_token)}!=0){
                // Prefix PCs count only the successful path. Each completed
                // byte read adds its metadata and access charge.
                let usize read=layout::charge(71,0)-1;
                var usize prefix=credit;
                if(credit>=n+2){prefix+=read;}
                if(credit>=n+if(kind==68){11}else{9}){prefix+=read;}
                if(kind==70 && credit>=n+17){prefix+=read;}
                if(kind==70 && credit>=n+23){prefix+=read;};
                *remaining-=done*debit+prefix;
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit+=16;
        }
        credit-=steps;
        value=sum;
        prev=id;
        pos+=step;
        done+=1;
    }
    if(done!=0){
        registers[acc]=value;
        registers[previous]=prev;
        registers[cursor]=cells::pack(pos,0)?;
        if(kind!=68){registers[index]=start+cells::pack(done,0)?;};
        *remaining-=done*debit;
    }
    return .ok(credit);
}

// The setup fits the current poll interval. Check the full debit below.
// A miss leaves the setup stores to run_fields. A hit consumes one
// complete priced record, the final test and the forwarded load/close.
fn Result<ResumePoint,errors::Error> single_record(ref layout::Plan plan,
    ref mut i64[] registers,ref u8[] input,ref mut usize remaining,usize poll_token,
    usize base,usize start,usize available){
    let ResumePoint retry=ResumePoint{.pc=start,.credit=available};
    let ref layout::Header hdr=ref plan.header;
    let usize id=cells::unpack(hdr.id,0)?;
    let usize quantity=cells::unpack(hdr.quantity,0)?;
    let usize price=cells::unpack(hdr.price,0)?;
    let usize end=hdr.result;
    if(*remaining<hdr.debit || id>=input.len || quantity>=input.len ||
       price+1>=input.len){return .ok(retry);}
    let i64 q=input[quantity] as i64;
    if((input[id] as i64)<hdr.minimum || q==0){return .ok(retry);}
    let i64 value=hdr.seed+q*((input[price] as i64)+256*(input[price+1] as i64));
    if(value>2147483647){return .ok(retry);}
    var usize credit=available-9;
    while(credit<hdr.steps){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            let usize read=layout::charge(71,0)-1;
            var usize prefix=layout::cost(plan.blocks[start])+credit;
            if(credit>=5){prefix+=read;}
            if(credit>=12){prefix+=read;}
            if(credit>=20){prefix+=read;}
            if(credit>=26){prefix+=read;};
            *remaining-=prefix;
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        credit+=16;
    }
    *remaining-=hdr.debit;
    registers[base+(plan.code[end+2].a as usize)]=value;
    return .ok(ResumePoint{.pc=end+2,.credit=credit-hdr.steps});
}

// Stay in the record loop across consecutive prepared spans. Return the
// first ordinary PC or the exact entry whose guard failed, even after a
// backedge. Only poll here when a specialized span actually follows.
fn Result<ResumePoint,errors::Error> run_fields(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize start_pc,usize available){
    var usize pc=start_pc;
    var usize credit=available;
    while(pc<p.count){
        var usize run=plan.blocks[pc];
        var usize span=run>>56;
        if(span==0){break;}
        if(credit==0){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit=16;
        }
        if(span==71){
            let usize setup=layout::length(run);
            if(*remaining<layout::cost(run)){break;}
            // No store can trap. A stop inside setup pays only the
            // marker and literal/store PCs preceding that poll.
            if(credit<setup){
                if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                    *remaining-=layout::cost(run)-layout::cost(plan.blocks[pc+credit]);
                    return .err(errors::absent(errors::deadline_kind(),0));
                }
                credit+=16;
            }
            let usize header=pc+setup;
            let usize bound=(run>>32)&255;
            if(pc==plan.header.records && plan.header.result!=0 &&
               registers[base+bound-1]==1){
                let ResumePoint one=single_record(plan,registers,input,remaining,poll_token,base,pc,credit)?;
                if(one.pc!=pc){return .ok(one);}
            }
            if(bound!=0 && registers[base+bound-1]==0){
                let usize end=(run>>48)&255;
                let usize test=layout::cost(plan.blocks[header]);
                let usize debit=layout::cost(run)+test+layout::cost(plan.blocks[end])-layout::cost(plan.blocks[end+2]);
                if(*remaining>=debit){
                    // The setup poll above ensures credit >= setup.
                    // Pay the header and load/close, then resume the
                    // ordinary return with its original caller and PC.
                    let usize steps=setup+5;
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            let usize paid=if(credit<setup+3){
                                layout::cost(run)+test-layout::cost(plan.blocks[pc+credit])
                            }else{
                                layout::cost(run)+test+layout::cost(plan.blocks[end])-layout::cost(plan.blocks[end+credit-setup-3])
                            };
                            *remaining-=paid;
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=debit;
                    credit-=steps;
                    pc=end+2;
                    registers[base+(plan.code[pc].a as usize)]=p.constants[(run>>40)&255];
                    break;
                }
            }
            pc+=1;
            while(pc<header){
                let layout::Instruction literal=plan.code[pc];
                registers[base+(literal.tag as usize)-1]=p.constants[literal.a as usize];
                pc+=2;
            }
            *remaining-=layout::cost(run);
            credit-=setup;
            run=plan.blocks[pc];
            span=run>>56;
        }
        if(span==72){
            // Keep byte sums in the field dispatcher. Short runs share
            // the setup's decoded block, credit and register bank.
            let ResumePoint retry=ResumePoint{.pc=pc,.credit=credit};
            let usize body=pc+layout::length(run);
            let usize steps=(run>>48)&255;
            let usize iteration=(run>>32)&65535;
            let usize counter=base+(plan.code[pc].a as usize);
            let usize acc=base+(plan.code[body].a as usize);
            let i64 limit=reduction_limit(plan,p,registers,input,base,pc,body)?;
            let i64 start=registers[counter];
            if(start<0 || limit<0){return .ok(retry);}
            if(start<limit){
                if(*remaining<iteration){return .ok(retry);}
                // Limit the proof to complete, funded iterations. A partial
                // iteration must re-enter at the original header for fault order.
                var usize cursor=cells::unpack(start,0)?;
                var usize stop=cells::unpack(limit,0)?;
                if(stop>input.len || (stop-cursor)*iteration>*remaining){
                    let usize funded=*remaining/iteration;
                    if(cursor>=input.len || funded>input.len-cursor){return .ok(retry);}
                    stop=cursor+funded;
                }
                let usize count=stop-cursor;
                var i64 value=registers[acc];
                if(cells::pack(count,0)?>(2147483647-value)/255){return .ok(retry);}
                // Consume the carry before grouping whole polling intervals.
                if(credit>=steps){
                    value+=input[cursor] as i64;
                    cursor+=1;
                    credit-=steps;
                }
                let usize gain=16-steps;
                // Seven polls cover 112 PCs. A 14-PC loop always finishes
                // eight bytes, a 15-PC loop finishes seven or eight. At most
                // one extra byte is covered by the carry. Short tails stay scalar.
                while(stop-cursor>=8){
                    let usize stopped=unsafe{bc3_poll_seven(poll_token)} as usize;
                    if(stopped!=0){
                        let usize paid=credit+16*(stopped-1);
                        let usize at=pc+paid%steps;
                        let usize rest=if(at<body){layout::cost(plan.blocks[body])}else{0};
                        let usize prefix=iteration-layout::cost(plan.blocks[at])-rest;
                        *remaining-=(count-(stop-cursor)+paid/steps)*iteration+prefix;
                        return .err(errors::absent(errors::deadline_kind(),0));
                    }
                    value+=seven_bytes(input,cursor);
                    cursor+=7;
                    credit+=7*gain;
                    if(credit>=steps){
                        value+=input[cursor] as i64;
                        cursor+=1;
                        credit-=steps;
                    }
                }
                while(cursor<stop){
                    if(unsafe{bc3_sum_stopped(poll_token)}!=0){
                        let usize rest=if(pc+credit<body){layout::cost(plan.blocks[body])}else{0};
                        let usize prefix=iteration-layout::cost(plan.blocks[pc+credit])-rest;
                        *remaining-=(count-(stop-cursor))*iteration+prefix;
                        return .err(errors::absent(errors::deadline_kind(),0));
                    }
                    credit+=gain;
                    value+=input[cursor] as i64;
                    cursor+=1;
                    if(credit>=steps && cursor<stop){
                        value+=input[cursor] as i64;
                        cursor+=1;
                        credit-=steps;
                    }
                }
                *remaining-=count*iteration;
                registers[acc]=value;
                registers[counter]=cells::pack(stop,0)?;
                if(registers[counter]!=limit){return .ok(ResumePoint{.pc=pc,.credit=credit});}
            }
            // The terminating comparison is false. Its prefix still counts
            // when the next poll falls between the load and branch.
            if(*remaining<layout::cost(run)){return .ok(ResumePoint{.pc=pc,.credit=credit});}
            if(credit<layout::length(run)){
                if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                    *remaining-=layout::cost(run)-layout::cost(plan.blocks[pc+credit]);
                    return .err(errors::absent(errors::deadline_kind(),0));
                }
                credit+=16;
            };
            let usize exit_debit=layout::cost(run);
            *remaining-=exit_debit;
            return .ok(ResumePoint{.pc=pc+steps,.credit=credit-layout::length(run)});
        }
        if(span>=128){
            let usize steps=layout::length(run);
            let usize inc=pc+steps-5;
            let usize cursor=base+((run>>32)&255);
            let usize acc=base+((run>>40)&255);
            let i64 pos=registers[cursor];
            let i64 step=p.constants[plan.code[inc+1].a as usize];
            // Prove all arithmetic before changing a slot. On a miss
            // the checked VM reports the first fault at its source PC.
            if(*remaining>=layout::cost(run) && pos>=0 && pos<=2147483647 && step<=2147483647){
                var bool ready=false;
                var i64 value=registers[acc];
                var usize other=0;
                var i64 next=0;
                if(span<=129){
                    let layout::Instruction term=plan.code[pc+1];
                    var i64 addend=registers[base+(term.b as usize)];
                    if(span==128){addend*=registers[base+(term.a as usize)];}
                    value+=addend;
                    other=base+(plan.code[inc-4].a as usize);
                    let i64 start=registers[other];
                    ready=addend>=-2147483648 && addend<=2147483647 &&
                          value>=-2147483648 && value<=2147483647 && start>=0 && start<=2147483647;
                    if(ready){next=start+p.constants[plan.code[inc-3].a as usize];}
                }else if(value<=2147483392){
                    let i64 offset=if(span==131){0}else{p.constants[plan.code[pc+2].a as usize]};
                    let usize index=cells::unpack(pos+offset,0)?;
                    ready=index<input.len;
                    if(ready){value+=input[index] as i64;}
                }
                if(ready){
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            *remaining-=layout::cost(run)-layout::cost(plan.blocks[pc+credit]);
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=layout::cost(run);
                    credit-=steps;
                    if(span==128){
                        let layout::Instruction save=plan.code[pc+4];
                        registers[base+(save.dst as usize)]=registers[base+(save.a as usize)];
                    }
                    if(span<=129){registers[other]=next;}
                    registers[acc]=value;
                    registers[cursor]=pos+step;
                    pc=(run>>48)&255;
                    // A completed tail can enter its prepared bound
                    // directly. The header still has its own debit and
                    // split poll, including a zero-credit entry.
                    run=plan.blocks[pc];
                    span=run>>56;
                    if(span<64 || span>=128){continue;}
                }else{break;}
            }else{break;}
        }
        if(span>=64){
            let usize steps=layout::length(run);
            let usize index=base+((run>>32)&255);
            var i64 start=registers[index];
            if(*remaining>=layout::cost(run) && start>=0 && start<=2147483647){
                let usize rhs=(run>>40)&255;
                var i64 limit=0;
                if(span==64 || (span>=68 && steps==3)){limit=registers[base+rhs];}
                else if(span==65 || span>=68){limit=p.constants[rhs];}
                else{limit=cells::pack(input.len,0)?;}
                if(limit>=0){
                    if(span>=68 && start<limit){
                        credit=run_records(plan,p,registers,input,remaining,poll_token,base,pc,credit,start,limit)?;
                        start=registers[index];
                        if(*remaining<layout::cost(run)){break;}
                    }
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            *remaining-=layout::cost(run)-layout::cost(plan.blocks[pc+credit]);
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=layout::cost(run);
                    credit-=steps;
                    let i64 delta=if(span==67){p.constants[rhs]}else{0};
                    pc=if(start+delta<limit){pc+steps}else{(run>>48)&255};
                    continue;
                }
            }
        }else{
            let usize read=meter::input_metadata()+meter::static_instruction(71,0,0);
            let bool pair=span>5;
            let usize steps=if(pair){span}else{span+3};
            let usize total=steps+read+if(pair){read}else{0};
            let i64 start=registers[base+(plan.code[pc].a as usize)];
            if(*remaining>=total && start>=0 && start<=2147483647){
                let i64 delta=if(span==2 || span==3 || span==11){0}else{p.constants[p.code[(pc+1)*8+2] as usize]};
                let usize index=cells::unpack(start+delta,0)?;
                let usize last=if(pair){index+1}else{index};
                if(last<input.len){
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            // Only completed reads pay metadata and access.
                            let usize first=if(pair){span-9}else if(span==3 || span==5){span-1}else{span};
                            var usize prefix=credit;
                            if(credit>=first){prefix+=read;}
                            if(pair && credit>=span-3){prefix+=read;};
                            *remaining-=prefix;
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=total;
                    credit-=steps;
                    var i64 value=input[index] as i64;
                    if(pair){value+=256*(input[index+1] as i64);}
                    registers[base+((run>>48)&255)]=value;
                    pc+=span;
                    if(!pair){
                        let u8 op=plan.code[pc+1].op;
                        let i64 rhs=if(op==46){registers[base+(plan.code[pc+1].b as usize)]}
                                     else{p.constants[plan.code[pc].a as usize]};
                        let layout::Instruction jump=plan.code[pc+2];
                        let bool result=if(op==11){value==rhs}else if(op==12){value!=rhs}
                                        else if(op==45){value<rhs}else if(op==46){value<=rhs}else{value>rhs};
                        pc=if(result==(jump.op==21)){jump.b as usize}else{pc+3};
                    }
                    continue;
                }
            }
        }
        break;
    }
    return .ok(ResumePoint{.pc=pc,.credit=credit});
}

// Called only when the current poll window is underfunded. Debit the
// maximal funded prefix or charge the failed instruction in source order.
fn Result<usize,errors::Error> fund_prefix(ref layout::Plan plan,ref ir::Program p,usize frame,
    usize pc,usize limit,ref mut usize remaining){
    let usize full=layout::cost(plan.blocks[pc]);
    // The entire window is known to be unaffordable. Never inspect
    // the successor of the last PC, which may end the program.
    var usize take=1;
    var usize debit=if(layout::length(plan.blocks[pc])==1){full}else{full-layout::cost(plan.blocks[pc+1])};
    while(take+1<limit && debit<=*remaining){
        let usize next=full-layout::cost(plan.blocks[pc+take+1]);
        if(next>*remaining){break;}
        debit=next;
        take+=1;
    }
    if(*remaining<debit){
        let u8 op=p.code[pc*8];
        if(*remaining>0){
            *remaining-=1;
            if(op==78 && frame>=31){return .err(errors::make(12,p.offsets[pc]));}
            if((op==8 && *remaining>=meter::input_frame()) ||
               (op==78 && *remaining>=meter::input_frame()+meter::result_enter())){
                *remaining-=meter::input_frame();
            }
        }
        return .err(errors::make(8,p.offsets[pc]));
    };
    *remaining-=debit;
    return .ok(take);
}

// The call PC has already paid its normal debit and depth check.
// Prove the entire invocation before skipping its register transfers.
// A miss resumes the ordinary call without paying it twice.
fn Result<ResumePoint,errors::Error> run_checksum(ref layout::Plan plan,ref ir::Program p,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize site,i64 bound,usize available){
    let ResumePoint retry=ResumePoint{.pc=site,.credit=available};
    if(bound<0 || bound>=cells::pack(input.len,0)?){return .ok(retry);}
    let usize start=p.starts[plan.code[site].a as usize];
    let usize h=start+5;
    let usize exit=h+14;
    let usize count=cells::unpack(bound,0)?;
    let layout::Checksum check=if(start==plan.checksum.start){plan.checksum}else{layout::checksum_plan(p,plan,start)};
    if(bound>check.limit){return .ok(retry);}
    var i64 sum=check.seed;
    let usize setup=check.setup;
    let usize iteration=check.iteration;
    let usize leave=check.leave;
    let usize total=setup+count*iteration+3+leave+2;
    if(*remaining<total){return .ok(retry);}
    var usize credit=available;
    if(credit<5){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            *remaining-=setup-layout::cost(plan.blocks[start+credit]);
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        credit+=16;
    }
    credit-=5;
    var usize i=0;
    // As in run_sum, consume the existing credit first. Each poll
    // then covers one 14-PC iteration and occasionally a second.
    if(credit>=14 && count!=0){
        sum+=input[0] as i64;
        i=1;
        credit-=14;
    }
    // Eight immutable bytes span exactly seven polls. No arithmetic
    // can fail here. Recover the original iteration and PC on a stop.
    while(count-i>=8){
        let usize stopped=unsafe{bc3_poll_seven(poll_token)} as usize;
        if(stopped!=0){
            let usize paid=credit+16*(stopped-1);
            let usize at=paid%14;
            let usize prefix=if(at<3){at}else{iteration-layout::cost(plan.blocks[h+at])};
            *remaining-=setup+(i+paid/14)*iteration+prefix;
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        sum+=seven_bytes(input,i)+(input[i+7] as i64);
        i+=8;
    }
    while(i<count){
        if(unsafe{bc3_sum_stopped(poll_token)}!=0){
            let usize prefix=if(credit<3){credit}else{iteration-layout::cost(plan.blocks[h+credit])};
            *remaining-=setup+i*iteration+prefix;
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        credit+=2;
        sum+=input[i] as i64;
        i+=1;
        if(credit>=14 && i<count){
            sum+=input[i] as i64;
            i+=1;
            credit-=14;
        }
    }
    // Final header, eight return PCs, then the caller's NOT and jump.
    if(credit<13){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            let usize unpaid=if(credit<3){3-credit+leave+2}
                             else if(credit<11){layout::cost(plan.blocks[exit+credit-3])+2}
                             else{13-credit};
            *remaining-=total-unpaid;
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        credit+=16;
    };
    *remaining-=total;
    let i64 modulus=check.modulus;
    let bool valid=sum%modulus==input[count] as i64;
    let usize next=if(valid){(plan.blocks[site]>>32)-2}else{site+3};
    return .ok(ResumePoint{.pc=next,.credit=credit-13});
}

// Keep each debit at the same failure boundary as the saved VM. In
// particular a failed index consumes metadata but not the read itself.
pub fn Result<i64,errors::Error> run(ref layout::Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token){
    // A funded constant leaf needs only its first poll and debit.
    let usize entry=p.starts[p.entry];
    if((plan.mode==3 || plan.mode==4) && *remaining>=layout::cost(plan.blocks[entry])){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            return .err(errors::absent(errors::deadline_kind(),0));
        };
        *remaining-=layout::cost(plan.blocks[entry]);
        let i64 value=p.constants[plan.code[entry+1].a as usize];
        return .ok(if(plan.mode==4){-value}else{value});
    }
    var u8[32] resume=[0;32];
    var usize frame=1;
    var usize pc=entry;
    // A call, return or branch ends a run but does not reset the poll
    // interval. Split the next run when it crosses the 16-instruction bound.
    var usize credit=0;
    // Preserve logical depth and the two entry PCs. No argument
    // transfer or return stack write is needed for the wrapper.
    if(plan.mode==2 && *remaining>=layout::cost(plan.blocks[pc])){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            return .err(errors::absent(errors::deadline_kind(),0));
        };
        *remaining-=layout::cost(plan.blocks[pc]);
        credit=14;
        frame=2;
        pc=p.starts[plan.code[pc+1].a as usize];
    }
    while(pc<p.count){
        if(credit==0){
            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit=16;
        }
        let usize base=frame*128;
        var usize run=plan.blocks[pc];
        if(run>>56!=0){
            let ResumePoint next=run_fields(plan,p,registers,input,remaining,poll_token,base,pc,credit)?;
            pc=next.pc;
            credit=next.credit;
            if(credit==0 || pc>=p.count){continue;}
            run=plan.blocks[pc];
        }
        if(run>>55==1){
            let ResumePoint next=run_guards(plan,p,registers,input,remaining,poll_token,base,pc,credit)?;
            pc=next.pc;
            credit=next.credit;
            if(pc>=p.count){continue;}
            run=plan.blocks[pc];
            // A constant guard exit and its optional root wrapper have
            // at most six PCs and one interior poll. Keep short debits
            // and live callers on the ordinary return path.
            let layout::Instruction exit=plan.code[pc];
            if(exit.op==8 && exit.tag!=0 && (frame==1 || (frame==2 && plan.mode==2))){
                let usize steps=exit.tag as usize;
                let usize leave=if(frame==2){layout::cost(plan.blocks[entry+2])}else{0};
                let usize total=layout::cost(run)+leave;
                if(*remaining>=total){
                    if(credit<steps+if(frame==2){2}else{0}){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            let usize unpaid=if(credit<steps){layout::cost(plan.blocks[pc+credit])+leave}
                                               else{layout::cost(plan.blocks[entry+2+credit-steps])};
                            *remaining-=total-unpaid;
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                    };
                    *remaining-=total;
                    let i64 literal=p.constants[exit.a as usize];
                    return .ok(if(steps==4){-literal}else{literal});
                }
            }
            if(credit==0 || run>>55>1){continue;}
        }
        let usize full=layout::cost(run);
        var usize take=layout::length(run);
        var usize debit=full;
        if(take>credit){
            take=credit;
            debit-=layout::cost(plan.blocks[pc+take]);
        }
        if(*remaining>=debit){
            *remaining-=debit;
        }else{
            take=fund_prefix(plan,p,frame,pc,take,remaining)?;
        }
        credit-=take;
        let usize stop=pc+take;
        while(pc<stop){
            let layout::Instruction inst=plan.code[pc];
            let u8 op=inst.op;
            if(op==0){
                pc+=1;
                continue;
            }
            var usize dst=inst.dst as usize;
            var i64 condition=0;
            var bool predicate=false;
            let usize a=inst.a as usize;
            let usize b=inst.b as usize;
            if(op==8){
                var i64 value=0;
                if(inst.tag==0){value=registers[base+a];}
                else{
                    value=p.constants[a];
                    if(pc+(inst.tag as usize)>stop){
                        // Only the literal is guaranteed to be paid.
                        registers[base+dst]=value;
                        pc+=1;
                        continue;
                    }
                    if(inst.tag==4){value=-value;}
                }
                // Keep the logical frame until the callee has returned.
                // A split continuation uses the ordinary resume slots.
                if(frame>1 && !(frame==2 && plan.mode==2) && credit>=2){
                    let usize site=resume[frame] as usize;
                    let usize action=plan.blocks[site]>>32;
                    if(action!=0 && *remaining>=layout::cost(plan.blocks[site+1])){
                        *remaining-=layout::cost(plan.blocks[site+1]);
                        credit-=2;
                        frame-=1;
                        if(action>1){
                            pc=if(value!=0){action-2}else{site+3};
                            break;
                        }
                    }
                }
                if(frame==1){return .ok(value);}
                // An underfunded wrapper exit resumes at its
                // view close, with the result in the original slot.
                var usize caller=0;
                if(frame==2 && plan.mode==2){
                    caller=p.starts[p.entry]+1;
                    var usize leave=layout::cost(plan.blocks[caller+1]);
                    if(*remaining>=leave){
                        if(credit<2){
                            // One credit pays the view close before the poll.
                            if(credit==1){
                                let usize last=layout::cost(plan.blocks[caller+2]);
                                *remaining-=leave-last;
                                leave=last;
                            }
                            if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                                return .err(errors::absent(errors::deadline_kind(),0));
                            };
                        };
                        *remaining-=leave;
                        return .ok(value);
                    }
                }else{caller=resume[frame] as usize;}
                frame-=1;
                registers[frame*128+(plan.code[caller].dst as usize)]=value;
                pc=caller+1;
                break;
            }
            if(op==78 || op==80){
                if(frame>=31){
                    return .err(fault(plan,pc,stop,remaining,1,errors::make(12,p.offsets[pc])));
                }
                if(op==80){
                    let ResumePoint next=run_checksum(plan,p,input,remaining,poll_token,pc,registers[base+b],credit)?;
                    if(next.pc!=pc){
                        credit=next.credit;
                        pc=next.pc;
                        break;
                    }
                }
                frame+=1;
                resume[frame]=inst.tag;
                let usize target=frame*128+p.register_starts[a];
                if(p.arities[a]==2){
                    registers[target+1]=registers[base+b];
                }else{
                    var usize j=1;
                    while(j<p.arities[a]){
                        registers[target+j]=registers[base+(p.call_args[b*8+j] as usize)];
                        j+=1;
                    }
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
            if(op==71 || op==72){
                if(op==71){
                    // prepare proved that every view is the whole input.
                    // Negative cells unpack into the upper half, outside any packet.
                    let usize index=cells::unpack(registers[base+b],p.offsets[pc])?;
                    if(index>=input.len){
                        return .err(fault(plan,pc,stop,remaining,1+meter::input_metadata(),errors::make(14,p.offsets[pc])));
                    }
                    let i64 byte=input[index] as i64;
                    if(inst.tag!=0 && pc+1<stop){
                        registers[base+(inst.tag as usize)-1]=byte;
                        pc+=1;
                    }else{registers[base+dst]=byte;}
                }
                else if(op==72){registers[base+dst]=cells::pack(input.len,p.offsets[pc])?;};
            }else if(op==1){
                let i64 literal=p.constants[a];
                if(inst.tag>128){
                    var usize cmp=pc;
                    var i64 left=0;
                    var i64 right=literal;
                    if(inst.tag==129 && pc+3<stop){
                        let usize index=cells::unpack(literal,p.offsets[pc])?;
                        if(index>=input.len){
                            return .err(fault(plan,pc+1,stop,remaining,1+meter::input_metadata(),
                                              errors::make(14,p.offsets[pc+1])));
                        }
                        left=input[index] as i64;
                        right=p.constants[b];
                        cmp=pc+3;
                    }else if(inst.tag==130 && pc+4<stop){
                        let i64 count=registers[base+b];
                        // All three operands fit 31 bits. Larger cells
                        // resume the original checked unsigned arithmetic.
                        if(count>=0 && count<=2147483647){
                            cmp=pc+4;
                            left=registers[base+(plan.code[cmp].a as usize)];
                            right=literal+p.constants[plan.code[pc+1].a as usize]*count;
                        }
                    }else if(inst.tag==131 && pc+1<stop){
                        left=registers[base+b];
                        if(left>=0){cmp=pc+1;}
                    }
                    if(cmp!=pc){
                        let layout::Instruction comparison=plan.code[cmp];
                        let u8 test=comparison.op;
                        let bool result=if(test==11){left==right}else if(test==12){left!=right}
                                        else if(test==45){left<right}else{left>right};
                        pc=cmp;
                        condition=if(result){1}else{0};
                        dst=comparison.dst as usize;
                        predicate=true;
                    }else{registers[base+dst]=literal;}
                }else if(inst.tag!=0 && pc+1<stop){
                    registers[base+(inst.tag as usize)-1]=literal;
                    pc+=1;
                }else{registers[base+dst]=literal;}
            }else if(op==17 || op==18 || op==26 || op==79){
                if(op==79 && pc+4<=stop){
                    let usize block=plan.blocks[pc];
                    let usize action=(block>>40)&255;
                    let i64 start=registers[base+a];
                    // Guard misses leave the original checked path intact.
                    if(start>=0 && start<=2147483647){
                        let usize out=base+((block>>32)&255);
                        let i64 result=start+p.constants[b];
                        if(action==1){
                            registers[out]=result;
                            pc+=4;
                            continue;
                        }
                        let usize index=cells::unpack(result,p.offsets[pc])?;
                        if(index<input.len && (action==2 || pc+5<=stop)){
                            registers[out]=input[index] as i64;
                            pc+=if(action==3){5}else{4};
                            continue;
                        }
                    }
                }
                // 128..131 mark a forwarded load, outside the 128-cell frame.
                if(dst<128){registers[base+dst]=registers[base+a];}
                // Only consume a pair inside the already funded poll window.
                if(inst.tag!=0 && pc+1<stop){
                    if(op==18){
                        pc=b;
                        if(plan.code[pc].dst>129){
                            credit=reduce(plan,p,registers,input,remaining,poll_token,base,pc,credit)?;
                        }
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
                if(op<=4 && inst.tag==1){
                    // Both operands are verified i32. Even their product
                    // fits i64, so only the guest-width check is needed.
                    value=if(op==2){left+right}else if(op==3){left-right}else{left*right};
                    if(value< -2147483648 || value>2147483647){
                        return .err(fault(plan,pc,stop,remaining,1,errors::make(6,p.offsets[pc])));
                    }
                }else if(op<=7){
                    value=switch(arithmetic::signed(op,left,right,inst.tag,p.offsets[pc])){
                        case .ok(v):{v}
                        case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                    };
                }else if(op>=45){
                    // Positive offsets and lengths have identical signed
                    // and unsigned order. Upper-half cells need the codec.
                    if(left<0 || right<0){value=arithmetic::ordering(op-32,left,right,p.offsets[pc])?;}
                    else if(op==45){value=if(left<right){1}else{0};}
                    else if(op==46){value=if(left<=right){1}else{0};}
                    else if(op==47){value=if(left>right){1}else{0};}
                    else{value=if(left>=right){1}else{0};}
                }else if(op>=34){
                    if(op==34 && inst.tag>=12 && left>=0 && right>=0 && left<=9223372036854775807-right){
                        value=left+right;
                        if(inst.tag==13 && pc+1<stop){
                            pc+=1;
                            let layout::Instruction read=plan.code[pc];
                            let usize index=cells::unpack(value,p.offsets[pc])?;
                            if(index>=input.len){
                                return .err(fault(plan,pc,stop,remaining,1+meter::input_metadata(),errors::make(14,p.offsets[pc])));
                            }
                            let i64 byte=input[index] as i64;
                            if(read.tag!=0 && pc+1<stop){
                                registers[base+(read.tag as usize)-1]=byte;
                                pc+=1;
                            }else{registers[base+(read.dst as usize)]=byte;}
                            pc+=1;
                            continue;
                        }
                    }else{
                        let u8 width=if(inst.tag==13){12}else{inst.tag};
                        value=switch(arithmetic::unsigned(op-32,left,right,width,p.offsets[pc])){
                            case .ok(v):{v}
                            case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                        };
                    }
                }else if(op>=31){
                    value=switch(shifts::apply(op,left,right,inst.tag,p.offsets[pc])){
                        case .ok(v):{v}
                        case .err(e):{return .err(fault(plan,pc,stop,remaining,1,e));}
                    };
                }else if(op>=27){value=bits::apply(op,left,right,inst.tag,p.offsets[pc])?;}
                else if(op==10){value=if(left==0){1}else{0};}
                else if(op==11){value=if(left==right){1}else{0};}
                else if(op==12){value=if(left!=right){1}else{0};}
                else if(op==13){value=if(left<right){1}else{0};}
                else if(op==14){value=if(left<=right){1}else{0};}
                else if(op==15){value=if(left>right){1}else{0};}
                else{value=if(left>=right){1}else{0};}
                if(inst.tag>=20){
                    predicate=true;
                    condition=value;
                }else{registers[base+dst]=value;}
            }
            if(predicate){
                // A complete conditional exit uses its prepared successors.
                // A split still materializes the original comparison result.
                let usize block=plan.blocks[pc];
                let usize branch=block>>48;
                if(branch!=0 && pc+layout::length(block)<=stop){
                    let usize slot=(block>>40)&255;
                    if(slot!=0){registers[base+slot-1]=condition;}
                    pc=if((condition==0)==(branch==20)){(block>>32)&255}else{stop};
                    break;
                }
                registers[base+dst]=condition;
            }
            pc+=1;
        }
    }
    return .err(errors::make(5,0));
}
