module byte_fast;

import ir as ir;
import std::num as num;
import static_ir as statics;
import types as types;
import cells as cells;
import errors as errors;
import fuel as meter;
import arithmetic as arithmetic;
import bits as bits;
import shifts as shifts;

unsafe extern C fn u32 bc3_vm_stopped(usize poll_token);
unsafe extern C fn u32 bc3_sum_stopped(usize poll_token);

unsafe extern C fn u32 bc3_poll_seven(usize poll_token);

pub struct Instruction { u8 op; u8 dst; u8 a; u8 b; u8 tag; }
pub struct Leaf { usize index; usize rhs; usize yes_cost; usize no_cost; i64 yes; i64 no; u8 op; }
pub struct Header {
    usize first; usize count; usize upper;
    usize[4] indices; i64[4] limits;
    usize args; usize records; usize result;
    i64 id; i64 quantity; i64 price; i64 minimum; i64 seed;
    usize steps; usize debit;
    usize first_cost; usize second_cost; usize full_cost;
}
pub struct Checksum {
    usize start; usize setup; usize iteration; usize leave;
    i64 seed; i64 modulus; i64 limit;
}
pub struct RecordPlan {
    usize pc; usize steps; usize debit;
    u8 cursor; u8 previous; usize acc; u8 factor; bool strict;
    i64 stride; i64 delta; i64 price; i64 width;
}
pub struct Plan { RecordPlan record; Checksum checksum; bool ready; u8 mode; Instruction[256] code; usize[256] blocks; Leaf leaf; Header header; }

// Each run ends at a transfer or after at most 16 instructions. Keep
// the length and full debit in one word, separate from operand decoding.
fn usize length(usize run){return run&31;}
fn usize cost(usize run){return (run>>5)&134217727;}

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

// A forwarded header load can also identify a counted reduction. Match
// the original operands before forwarding. No intermediate may escape.
fn u8 reduction(ref ir::Program p,ref Plan plan,usize h,usize end){
    if(end<h+12 || end>h+17 || plan.code[h].op!=17 || plan.code[h].dst!=128){return 0;}
    let u8 index=plan.code[h].a;
    let usize body=h+length(plan.blocks[h]);
    if((body!=h+3 && body!=h+4) || body+9>end){return 0;}
    let usize cmp=body-2;
    let Instruction test=plan.code[cmp];
    if(p.code[cmp*8+2]!=p.code[h*8+1] || plan.code[cmp+1].op!=20 ||
       plan.code[cmp+1].a!=test.dst || plan.code[cmp+1].b as usize!=end){return 0;}
    if(body==h+4){
        let Instruction bound=plan.code[h+1];
        if((bound.op!=1 && bound.op!=72) || bound.dst!=test.b){return 0;}
    }else if(p.slots[test.b as usize]){return 0;}
    let usize inc=end-5;
    let Instruction one=plan.code[inc+1];
    let Instruction add=plan.code[inc+2];
    let Instruction store=plan.code[inc+3];
    if(plan.code[inc].op!=17 || plan.code[inc].a!=index || one.op!=1 ||
       p.constants[one.a as usize]!=1 || p.code[(inc+2)*8+2]!=p.code[inc*8+1] ||
       add.b!=one.dst || store.op!=18 || store.dst!=index || store.a!=add.dst){return 0;}
    let Instruction acc=plan.code[body];
    let Instruction save=plan.code[inc-1];
    if(acc.op!=17 || acc.a==index || save.op!=18 || save.dst!=acc.a ||
       save.a!=plan.code[inc-2].dst || p.types[acc.a as usize]!=1){return 0;}
    let usize term=body+1;
    let Instruction sum=plan.code[inc-2];
    if(inc==body+6 && test.op==45 && add.op==34 && add.tag==12){
        let Instruction read=plan.code[term+1];
        let Instruction widen=plan.code[term+2];
        if(plan.code[term].op==17 && plan.code[term].a==index &&
           read.op==71 && p.code[(term+1)*8+3]==p.code[term*8+1] &&
           widen.op==26 && widen.a==read.dst && sum.op==2 &&
           p.code[(inc-2)*8+2]==p.code[body*8+1] && sum.b==widen.dst){return 129;}
    }
    if(test.op!=13 || add.op!=2 || add.tag!=1){return 0;}
    if(inc==body+4 && plan.code[term].op==17 && plan.code[term].a==index &&
       sum.op==2 && p.code[(inc-2)*8+2]==p.code[body*8+1] &&
       p.code[(inc-2)*8+3]==p.code[term*8+1]){return 130;}
    // (acc * factor + index) % modulus, with checked i32 intermediates.
    if(inc==body+8 && plan.code[term].op==1 && plan.code[body+2].op==4 &&
       p.code[(body+2)*8+2]==p.code[body*8+1] && plan.code[body+2].b==plan.code[term].dst &&
       plan.code[body+3].op==17 && plan.code[body+3].a==index &&
       plan.code[body+4].op==2 && plan.code[body+4].a==plan.code[body+2].dst &&
       p.code[(body+4)*8+3]==p.code[(body+3)*8+1] && plan.code[body+5].op==1 &&
       sum.op==6 && sum.a==plan.code[body+4].dst && sum.b==plan.code[body+5].dst &&
       p.constants[plan.code[body+5].a as usize]>0){return 131;}
    return 0;
}

// Match the original load, optional displacement, read and widening.
// The base is a mutable usize slot. No intervening instruction may
// consume the temporary index or redefine the base.
fn usize field_span(ref ir::Program p,usize pc){
    if(pc+2>p.count || p.code[pc*8]!=17){return 0;}
    var usize read=pc+1;
    var u8 index=p.code[pc*8+1];
    if(p.code[read*8]==1){
        if(pc+4>p.count || p.code[(pc+2)*8]!=2 ||
           p.code[(pc+2)*8+2]!=index || p.code[(pc+2)*8+3]!=p.code[read*8+1]){return 0;}
        let i64 displacement=p.constants[p.code[read*8+2] as usize];
        if(displacement<0 || displacement>2147483647){return 0;}
        index=p.code[(pc+2)*8+1];
        read+=2;
    }
    if(p.code[read*8]!=71 || p.code[read*8+3]!=index){return 0;}
    let usize next=read+1;
    if(next<p.count && p.code[next*8]==26 && p.code[next*8+2]==p.code[read*8+1]){
        return next-pc+1;
    }
    return next-pc;
}

// A low byte plus 256 times the next byte is exact in i32. The two
// reads must have the same base and the original operand order.
fn bool little_pair(ref ir::Program p,usize pc,usize span){
    let usize scale=pc+span;
    if((span!=3 && span!=5) || scale+8>p.count || p.code[scale*8]!=1 ||
       p.constants[p.code[scale*8+2] as usize]!=256 || field_span(p,scale+1)!=5 ||
       p.code[(scale+1)*8+2]!=p.code[pc*8+2]){return false;}
    let i64 low=if(span==3){0}else{p.constants[p.code[(pc+1)*8+2] as usize]};
    if(p.constants[p.code[(scale+2)*8+2] as usize]!=low+1){return false;}
    let usize mul=(scale+6)*8;
    let usize add=mul+8;
    return p.code[mul]==4 && p.code[mul+2]==p.code[scale*8+1] &&
           p.code[mul+3]==p.code[(scale+5)*8+1] && p.code[add]==2 &&
           p.code[add+2]==p.code[(scale-1)*8+1] && p.code[add+3]==p.code[mul+1] &&
           p.types[p.code[add+1] as usize]==1;
}

// Test a literal or compare a byte with a previously saved byte.
// Keep its register live for subsequent users on either path.
fn bool field_guard(ref ir::Program p,ref Plan plan,usize at,ref usize[] uses,ref bool[] target){
    if(at+3>p.count || target[at] || target[at+1] || target[at+2]){return false;}
    let Instruction rhs=plan.code[at];
    let Instruction test=plan.code[at+1];
    let Instruction jump=plan.code[at+2];
    if(p.code[at*8]==17 && p.code[(at-1)*8]==71 && test.op==46){
        return uses[p.code[at*8+1] as usize]==1 && test.a==p.code[(at-1)*8+1] &&
               p.code[(at+1)*8+3]==p.code[at*8+1] && test.b==rhs.a &&
               uses[test.dst as usize]==1 && (jump.op==20 || jump.op==21) && jump.a==test.dst;
    }
    return rhs.op==1 && uses[rhs.dst as usize]==1 && p.constants[rhs.a as usize]>=0 &&
           (test.op==11 || test.op==12 || test.op==45 || test.op==47) &&
           test.a==p.code[(at-1)*8+1] && test.b==rhs.dst && uses[test.dst as usize]==1 &&
           (jump.op==20 || jump.op==21) && jump.a==test.dst;
}

// A counted record loop ends with two independent usize increments.
// Accept either an i32 sum of an already computed field, or an i32
// multiply-add followed by a saved field. Check original operands before
// relying on the forwarded plan. lower_fields checked the final increment.
fn bool counted_tail(ref ir::Program p,usize pc,usize inc){
    let usize i=pc*8;
    let u8 acc=p.code[i+2];
    let usize j=(inc-4)*8;
    let u8 pos=p.code[j+2];
    let u8 count=p.code[j+34];
    if(p.code[i]!=17 || p.types[acc as usize]!=1 || pos==count){return false;}
    if(inc==pc+7){
        if(p.code[i+8]!=2 || p.code[i+10]!=p.code[i+1] || p.code[i+16]!=18 ||
           p.code[i+17]!=acc || p.code[i+18]!=p.code[i+9]){return false;}
    }else{
        if(p.code[i+8]!=4 || p.types[p.code[i+9] as usize]!=1 || p.code[i+16]!=2 ||
           p.code[i+18]!=p.code[i+1] || p.code[i+19]!=p.code[i+9] ||
           p.code[i+24]!=18 || p.code[i+25]!=acc || p.code[i+26]!=p.code[i+17] ||
           p.code[i+32]!=18 || p.code[i+33]==acc || p.code[i+34]==acc ||
           p.code[i+33]==pos || p.code[i+33]==count){return false;}
    }
    if(p.code[j]!=17 || p.types[pos as usize]!=12 || p.code[j+8]!=1 ||
       p.code[j+16]!=2 || p.code[j+18]!=p.code[j+1] || p.code[j+19]!=p.code[j+9] ||
       p.code[j+24]!=18 || p.code[j+25]!=pos || p.code[j+26]!=p.code[j+17]){return false;}
    let i64 stride=p.constants[p.code[j+10] as usize];
    return stride>0 && stride<=2147483647;
}

// Fuse only a complete loop tail: acc += i32(input[pos + offset]),
// pos += step, backedge. The caller verified the usize step and store.
// A branch may enter at the accumulator load, never inside the tail.
fn void lower_sum(ref ir::Program p,ref mut Plan plan,usize inc,ref usize[] uses,ref bool[] target){
    var usize width=0;
    var usize pc=0;
    if(inc>=9 && length(plan.blocks[inc-9])==14 && counted_tail(p,inc-9,inc)){
        pc=inc-9;
    }else if(inc>=7 && length(plan.blocks[inc-7])==12 && counted_tail(p,inc-7,inc)){
        pc=inc-7;
        width=1;
    }else{
        if(inc<6){return;}
        width=if(p.code[(inc-4)*8]==71 && p.code[(inc-5)*8]==2){5}else{3};
        if(inc<width+3){return;}
        pc=inc-width-3;
        let usize load=pc*8;
        let usize sum=(inc-2)*8;
        let u8 acc=p.code[load+2];
        if(length(plan.blocks[pc])!=width+8 || p.code[load]!=17 || p.types[acc as usize]!=1 ||
           field_span(p,pc+1)!=width || p.code[load+10]!=p.code[inc*8+2] ||
           p.code[sum]!=2 || p.code[sum+2]!=p.code[load+1] || p.code[sum+3]!=p.code[sum-7] ||
           p.code[sum+8]!=18 || p.code[sum+9]!=acc || p.code[sum+10]!=p.code[sum+1]){return;}
    }
    var usize j=pc;
    while(j<=inc+4){
        let u8 op=p.code[j*8];
        if((j!=pc && target[j]) || (op!=18 && op!=22 && uses[p.code[j*8+1] as usize]!=1)){return;}
        j+=1;
    }
    // Prepare the cursor, accumulator and backedge together. The first
    // load reads an i32, so it cannot carry a usize load action.
    if(plan.blocks[pc]>>32!=0){return;}
    let usize descriptor=plan.blocks[pc]|((plan.code[inc].a as usize)<<32)|
                           ((plan.code[pc].a as usize)<<40)|((plan.code[inc+4].a as usize)<<48)|
                           ((128+width)<<56);
    plan.blocks[pc]=descriptor;
}

// Recognize a complete usize loop test. The original jump exits on
// false. Preserve each PC for partially funded or interrupted headers.
fn void lower_header(ref ir::Program p,ref mut Plan plan,usize h,usize end,ref usize[] uses,ref bool[] target){
    let usize n=length(plan.blocks[h]);
    if((n!=3 && n!=4 && n!=6) || h+n>end || p.code[h*8]!=17 ||
       plan.code[h].dst!=128 || p.types[plan.code[h].a as usize]!=12){return;}
    let usize cmp=h+n-2;
    let Instruction test=plan.code[cmp];
    let Instruction jump=plan.code[cmp+1];
    if(test.op!=45 || jump.op!=20 || jump.a!=test.dst || jump.b as usize!=end+1){return;}
    var u8 left=p.code[h*8+1];
    if(n==6){
        let usize i=(h+1)*8;
        if(p.code[i]!=1 || p.code[i+8]!=2 || p.code[i+10]!=left || p.code[i+11]!=p.code[i+1] ||
           p.code[i+16]!=72){return;}
        let i64 delta=p.constants[p.code[i+2] as usize];
        if(delta<0 || delta>2147483647){return;}
        left=p.code[i+9];
    }
    if(p.code[cmp*8+2]!=left){return;}
    if(n>3){
        let Instruction bound=plan.code[cmp-1];
        if((bound.op!=1 && bound.op!=72) || bound.dst!=test.b){return;}
    }
    var usize i=h;
    while(i<=cmp){
        if((i!=h && target[i]) || uses[p.code[i*8+1] as usize]!=1){return;}
        i+=1;
    }
    if(target[cmp+1]){return;}
    // Decode the bound and exit once. The header load is never a
    // forwarded store or byte read, so its operand bytes are available.
    if(plan.blocks[h]>>32!=0){return;}
    let usize kind=if(n==3){64}else if(n==6){67}else if(plan.code[cmp-1].op==72){66}else{65};
    let usize rhs=if(n==3){test.b as usize}else{plan.code[h+1].a as usize};
    let usize descriptor=plan.blocks[h]|((plan.code[h].a as usize)<<32)|(rhs<<40)|
                           ((jump.b as usize)<<48)|(kind<<56);
    plan.blocks[h]=descriptor;
}

// Discover positive constant steps at backedges. A stride is a selection
// hint only: every access checks the actual current slot, even after a
// branch or a different write. Keep the original PCs for partial debits.
fn void lower_fields(ref ir::Program p,ref mut Plan plan,ref usize[] uses,ref bool[] target){
    var bool[128] stepped=[false;128];
    var usize end=0;
    while(end<p.count){
        if(p.code[end*8]==22){
            var usize at=p.code[end*8+2] as usize;
            if(at<end){lower_header(p,plan,at,end,uses,target);}
            while(at+4<=end){
                let usize i=at*8;
                let u8 slot=p.code[i+2];
                if(p.code[i]==17 && p.types[slot as usize]==12 && p.code[i+8]==1 &&
                   p.code[i+16]==2 && p.code[i+18]==p.code[i+1] && p.code[i+19]==p.code[i+9] &&
                   p.code[i+24]==18 && p.code[i+25]==slot && p.code[i+26]==p.code[i+17]){
                    let i64 step=p.constants[p.code[i+10] as usize];
                    if(step>0){
                        stepped[slot as usize]=true;
                        // Existing reductions enter through the original backedge.
                        // Replacing that jump would disable the multi-iteration path.
                        let usize header=p.code[end*8+2] as usize;
                        if(at+4==end && plan.code[header].dst<=128){lower_sum(p,plan,at,uses,target);}
                    }
                }
                at+=1;
            }
        }
        end+=1;
    }
    var usize pc=0;
    while(pc<p.count){
        let usize width=field_span(p,pc);
        if(width!=0){
            let usize slot=p.code[pc*8+2] as usize;
            let bool pair=little_pair(p,pc,width);
            let usize span=if(pair){width+8}else{width};
            if(pair || (stepped[slot] && field_guard(p,plan,pc+width,uses,target))){
                var usize i=pc;
                while(i<pc+span){
                    if((i>pc && target[i]) || (i+1<pc+span && uses[p.code[i*8+1] as usize]!=1)){break;}
                    i+=1;
                }
                if(i==pc+span){
                    let usize out=p.code[(i-1)*8+1] as usize;
                    let usize block=plan.blocks[pc]|(out<<48)|(span<<56);
                    plan.blocks[pc]=block;
                }
            }
        }
        pc+=1;
    }
}

fn usize lower_setup(ref ir::Program p,ref mut Plan plan,usize h){
    let usize header=plan.blocks[h];
    // End the ordinary setup block before the header. Otherwise the
    // first iteration enters through the generic comparison and only
    // a backedge reaches the prepared loop. Trim every suffix together
    // so split polls, faults and partial debits keep their original PCs.
    var usize prefix=h;
    while(prefix>0 && length(plan.blocks[prefix-1])>h-prefix+1){
        if(plan.blocks[prefix-1]>>32!=0){return h;}
        prefix-=1;
    }
    let usize setup=prefix;
    while(prefix<h){
        let usize debit=cost(plan.blocks[prefix])-cost(header);
        plan.blocks[prefix]=(debit<<5)|(h-prefix);
        prefix+=1;
    }
    // A view marker followed only by literal/store pairs can initialize
    // the frame and enter the header in the same field dispatch.
    if(setup==h || p.code[setup*8]!=77 || (h-setup)%2!=1){return h;}
    var usize init=setup+1;
    while(init<h){
        let Instruction literal=plan.code[init];
        if(literal.op!=1 || literal.tag==0 || literal.tag>128){return h;}
        init+=2;
    }
    plan.blocks[setup]|=71<<56;

    return setup;
}

// Match the successful path of a complete ordered record loop. A failed
// guard resumes the original header, so its failure arm stays arbitrary.
// Tags 68..70 describe a byte sum, a scaled byte or a byte times LE16.
fn void lower_record(ref ir::Program p,ref mut Plan plan,usize h,ref usize[] uses){
    let usize header=plan.blocks[h];
    if(header>>56!=64 && header>>56!=65){return;}
    let usize end=(header>>48)&255;
    let usize key=h+length(header);
    if(key+19>end || p.code[key*8]!=17 || field_span(p,key)!=2){return;}
    let u8 pos=p.code[key*8+2];
    let u8 id=p.code[(key+1)*8+1];
    let u8 prev=p.code[(key+2)*8+2];
    let Instruction cmp=plan.code[key+3];
    let Instruction jump=plan.code[key+4];
    if(p.code[(key+2)*8]!=17 || (cmp.op!=45 && cmp.op!=46) || jump.op!=20 ||
       jump.a!=cmp.dst || cmp.a!=id || p.code[(key+3)*8+3]!=p.code[(key+2)*8+1] ||
       uses[p.code[key*8+1] as usize]!=1 || uses[id as usize]!=2 ||
       uses[p.code[(key+2)*8+1] as usize]!=1 || uses[cmp.dst as usize]!=1){return;}
    let usize next=jump.b as usize;
    let u8 index=plan.code[h].a;
    if(next<key+5 || next>=end || (length(header)==3 && plan.code[h+1].b==pos)){return;}
    var usize kind=68;
    if(next+14==end && plan.blocks[next+1]>>56==133){
        if(index!=pos || p.code[next*8]!=18 || p.code[next*8+1]!=prev ||
           p.code[next*8+2]!=id){return;}
    }else{
        let usize tail=end-14;
        if(next+5>tail || index==pos || plan.blocks[tail]>>56!=128 ||
           plan.code[tail+9].a!=index || plan.code[tail+5].a!=pos ||
           p.constants[plan.code[end-4].a as usize]!=1 ||
           p.code[(tail+4)*8+1]!=prev || p.code[(tail+4)*8+2]!=id ||
           field_span(p,next)!=5 || p.code[next*8+2]!=pos){return;}
        let u8 quantity=p.code[(next+4)*8+1];
        if(p.code[(tail+1)*8+2]!=quantity){return;}
        let u8 factor=p.code[(tail+1)*8+3];
        if(next+5==tail){
            if(p.slots[factor as usize] || uses[quantity as usize]!=1){return;}
            kind=69;
        }else{
            if(next+21>tail || plan.blocks[next]>>56!=5 ||
               plan.code[next+6].op!=11 || plan.code[next+7].op!=20 ||
               p.constants[plan.code[next+5].a as usize]!=0 || uses[quantity as usize]!=2){return;}
            let usize price=plan.code[next+7].b as usize;
            if(price<next+8 || price+13!=tail || plan.blocks[price]>>56!=13 ||
               p.code[price*8+2]!=pos || factor!=p.code[(price+12)*8+1] ||
               uses[factor as usize]!=1){return;}
            kind=70;
        }
        var usize i=next;
        while(i<next+4){
            if(uses[p.code[i*8+1] as usize]!=1){return;}
            i+=1;
        }
    }
    // Skip the failure arms when counting successful PCs. The key
    // read (op 71) has no block action. Its spare bits hold the steps
    // and debit below bit 55, leaving every original PC restartable.
    if(plan.blocks[key+1]>>32!=0){return;}
    let usize skipped=next-(key+5)+if(kind==70){(plan.code[next+7].b as usize)-(next+8)}else{0};
    let usize steps=end-h-skipped;
    let usize debit=steps+(charge(71,0)-1)*if(kind==70){4}else{2};
    if(steps>=64 || debit>=65536){return;}
    plan.blocks[key+1]|=(steps<<48)|(debit<<32);
    plan.blocks[h]=header+((kind-(header>>56))<<56);

    if(plan.record.steps==0){plan.record=record_plan(plan,p,h);}
    let usize setup=lower_setup(p,plan,h);
    if(setup==h){return;}

    // A zero-bound loop falls straight through to a slot load, view
    // close and return. Only the returned slot's last literal is live.
    if(length(header)!=3 || end+3>p.count || h-setup+5>16 ||
       p.code[end*8]!=17 || p.code[(end+1)*8]!=70 || p.code[(end+2)*8]!=8 ||
       p.code[(end+2)*8+2]!=p.code[end*8+1]){return;}
    let usize bound=(header>>40)&255;
    let usize result=p.code[end*8+2] as usize;
    var usize seed=256;
    var bool zero=false;
    var usize init=setup+1;
    while(init<h){
        let Instruction literal=plan.code[init];
        let usize slot=(literal.tag as usize)-1;
        if(slot==bound){return;}
        if(slot==index as usize){zero=p.constants[literal.a as usize]==0;}
        if(slot==result){seed=literal.a as usize;}
        init+=2;
    }
    if(zero && seed<256){
        plan.blocks[setup]|=((bound+1)<<32)|(seed<<40)|(end<<48);
    }
}

// A terminal sum % positive_literal == i32(input[bound]) has
// no live intermediates beyond its return. Match the original load
// using its raw register and require the same immutable loop bound.
fn bool checksum_exit(ref ir::Program p,ref Plan plan,usize body,usize end){
    if(end+8>p.count || length(plan.blocks[end])!=8){return false;}
    let Instruction load=plan.code[end];
    let Instruction literal=plan.code[end+1];
    let Instruction rem=plan.code[end+2];
    let Instruction read=plan.code[end+3];
    let Instruction widen=plan.code[end+4];
    let Instruction test=plan.code[end+5];
    return load.op==17 && load.a==plan.code[body].a &&
           literal.op==1 && p.constants[literal.a as usize]>0 &&
           rem.op==6 && rem.tag==1 && p.code[(end+2)*8+2]==p.code[end*8+1] && rem.b==literal.dst &&
           read.op==71 && read.b==plan.code[body-2].b &&
           widen.op==26 && widen.a==read.dst && p.types[widen.dst as usize]==1 &&
           test.op==11 && test.a==rem.dst && test.b==widen.dst &&
           p.code[(end+6)*8]==70 && plan.code[end+7].op==8 && plan.code[end+7].a==test.dst;
}

// Lower validated matches only after use counting and slot forwarding.
// A descriptor is indexed by original PC, including every possible restart.
// Bits 0..4 hold the span, 5..31 its debit, 32..39 the taken successor,
// 40..47 the optional join slot plus one, and 48..55 the branch opcode.
// Fallthrough is pc + span.
// A load instead uses 32..39 for the destination and 40..47 for the
// action: store (1), byte read (2), or byte read with widening (3).
fn void lower_blocks(ref ir::Program p,ref mut Plan plan,ref usize[] uses,ref bool[] target){
    var usize pc=0;
    while(pc<p.count){
        let Instruction inst=plan.code[pc];
        let usize span=length(plan.blocks[pc]);
        if((inst.op>=10 && inst.op<=16 || inst.op>=45 && inst.op<=48) && inst.tag>=20){
            let usize jump=pc+span-1;
            let usize slot=if(inst.tag>=23){(plan.code[pc+1].dst as usize)+1}else{0};
            let Instruction branch=plan.code[jump];
            let usize descriptor=plan.blocks[pc]|((branch.b as usize)<<32)|(slot<<40)|
                                 ((branch.op as usize)<<48);
            plan.blocks[pc]=descriptor;
            plan.code[pc].tag=branch.op;
        }else if(inst.op==17 && inst.dst==128 && inst.tag!=0 && span>=4 &&
                 !target[pc+1] && !target[pc+2] && !target[pc+3]){
            // Private op 79: forwarded load, constant, usize add, store/read.
            // Preserve both original destinations for a split or large index.
            let Instruction literal=plan.code[pc+1];
            let Instruction add=plan.code[pc+2];
            let Instruction last=plan.code[pc+3];
            if(literal.op==1 && add.op==34 && add.a==inst.a && add.b==literal.dst &&
               uses[literal.dst as usize]==1 && uses[add.dst as usize]==1 &&
               p.constants[literal.a as usize]>=0 && p.constants[literal.a as usize]<=2147483647){
                var usize action=0;
                var usize out=last.dst as usize;
                if(add.tag==12 && last.op==18 && last.a==add.dst && last.tag==0){
                    action=1;
                }else if(add.tag==13 && last.op==71 && last.b==add.dst){
                    action=2;
                    if(last.tag!=0){
                        action=3;
                        out=(last.tag as usize)-1;
                    }
                }
                if(action!=0){
                    let usize descriptor=plan.blocks[pc]|(out<<32)|(action<<40);
                    plan.blocks[pc]=descriptor;
                    plan.code[pc].op=79;
                }
            }
        }
        // The debit and poll still include forwarded loads and view
        // markers. They have no register effect in the whole-input VM.
        if(inst.op==77 || inst.op==70 || (inst.op==17 && inst.dst>=128 && inst.tag==0)){
            plan.code[pc].op=0;
        }
        pc+=1;
    }
}

// A comparison can branch directly or store its result in a short-circuit
// slot first. Some joins copy that slot into the next disjunction. Keep
// both stores and leave every join PC available to other predecessors.
fn void lower_guard(ref ir::Program p,ref mut Plan plan,usize pc,ref usize[] uses){
    let usize n=length(plan.blocks[pc]);
    if(n<2 || plan.blocks[pc]>>32!=0){return;}
    let usize end=pc+n-1;
    let Instruction jump=plan.code[end];
    if(jump.op!=20 && jump.op!=21){return;}
    let Instruction first=plan.code[pc];
    // A taken short circuit can enter directly at a boolean join.
    // Its source slot is live, even if forwarding removed the load.
    if(p.code[pc*8]==17 && p.code[end*8+2]==p.code[pc*8+1]){
        let usize readers=uses[p.code[pc*8+1] as usize];
        var usize slot=0;
        if(n==3 && readers==2 && p.code[(pc+1)*8]==18 && p.code[(pc+1)*8+2]==p.code[pc*8+1]){
            slot=(p.code[(pc+1)*8+1] as usize)+1;
        }else if(n!=2 || readers!=1){return;}
        let usize join=plan.blocks[pc]|(slot<<32)|(134<<48);
        plan.blocks[pc]=join;
        return;
    }
    if(n<3){return;}
    var usize cmp=pc;
    var usize kind=0;
    if(p.code[pc*8]==77 && n>=5 && plan.code[pc+1].op==72 &&
       plan.code[pc+2].op==1 && plan.code[pc+2].tag==131 &&
       plan.code[pc+2].b==plan.code[pc+1].dst){
        kind=1;
        cmp=pc+3;
    }else if(first.op==1 && first.tag==131){
        kind=2;
        cmp=pc+1;
    }else if(first.op==1 && first.tag==129){
        kind=3;
        cmp=pc+3;
    }else if(first.op==1 && first.tag==130){
        kind=4;
        cmp=pc+4;
    }else if(first.op==1 && n>=6 && plan.code[pc+1].op==71 &&
             plan.code[pc+1].b==first.dst && uses[first.dst as usize]==1 &&
             plan.code[pc+2].op==26 && plan.code[pc+2].a==plan.code[pc+1].dst &&
             uses[plan.code[pc+1].dst as usize]==1 && plan.code[pc+3].op==1 &&
             plan.code[pc+3].tag==131 && plan.code[pc+3].b==plan.code[pc+2].dst){
        kind=5;
        cmp=pc+4;
    }else{return;}
    if(cmp>=end){return;}
    let u8 result=plan.code[cmp].dst;
    var usize save=0;
    var usize copy=0;
    if(cmp+1==end){
        if(jump.a!=result || uses[result as usize]!=1){return;}
    }else{
        let Instruction store=plan.code[cmp+1];
        if(store.op!=18 || store.a!=result){return;}
        save=(store.dst as usize)+1;
        if(cmp+2==end){
            if(jump.a!=result || uses[result as usize]!=2){return;}
        }else{
            let usize load=(cmp+2)*8;
            if(uses[result as usize]!=1 || p.code[load]!=17 || p.code[load+2]!=store.dst ||
               p.code[end*8+2]!=p.code[load+1]){return;}
            let usize readers=uses[p.code[load+1] as usize];
            if(cmp+3==end){
                if(readers!=1){return;}
            }else if(cmp+4==end && readers==2 && p.code[load+8]==18 && p.code[load+10]==p.code[load+1]){
                copy=(p.code[load+9] as usize)+1;
            }else{return;}
        }
    }
    // Each kind fixes the operand positions. Store the comparison
    // instead of its PC offset to avoid decoding the term on every row.
    // Bits 48..50 hold the kind, 51..52 the predicate and 55 the guard.
    let u8 op=plan.code[cmp].op;
    let usize predicate=if(op==11){0}else if(op==12){1}else if(op==45){2}else{3};
    let usize descriptor=plan.blocks[pc]|(save<<32)|(copy<<40)|(predicate<<51)|(1<<55)|(kind<<48);
    plan.blocks[pc]=descriptor;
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
            let usize span=length(plan.blocks[pc]);
            if(op==1 && uses[dst]==1 && span>=2 && !target[pc+1]){
                // Literal tags above 128 cannot alias a paired store's dst+1.
                // Only elide temporaries whose sole reader is inside the match.
                let Instruction next=plan.code[pc+1];
                if(next.op==71 && next.b==inst.dst && uses[next.dst as usize]==1 &&
                   span>=4 && !target[pc+2] && !target[pc+3]){
                    let Instruction rhs=plan.code[pc+2];
                    let Instruction test=plan.code[pc+3];
                    if(rhs.op==1 && uses[rhs.dst as usize]==1 && (test.op==11 || test.op==12) &&
                       test.a==next.dst && test.b==rhs.dst){
                        plan.code[pc].tag=129;
                        plan.code[pc].b=rhs.a;
                    }
                }else if(next.op==1 && span>=5 && !target[pc+2] && !target[pc+3] && !target[pc+4]){
                    // Compare a length to base + scale * count (usize).
                    let Instruction mul=plan.code[pc+2];
                    let Instruction add=plan.code[pc+3];
                    let Instruction test=plan.code[pc+4];
                    let i64 start=p.constants[inst.a as usize];
                    let i64 scale=p.constants[next.a as usize];
                    if(mul.op==36 && mul.tag==12 && mul.a==next.dst &&
                       add.op==34 && add.a==inst.dst && add.b==mul.dst &&
                       (test.op==11 || test.op==12) && test.b==add.dst &&
                       uses[next.dst as usize]==1 && uses[mul.dst as usize]==1 &&
                       uses[add.dst as usize]==1 && start>=0 && start<=2147483647 &&
                       scale>=0 && scale<=2147483647){
                        plan.code[pc].tag=130;
                        plan.code[pc].b=mul.b;
                    }
                }else if((next.op==45 || next.op==47) && next.b==inst.dst &&
                         p.constants[inst.a as usize]>=0){
                    plan.code[pc].tag=131;
                    plan.code[pc].b=next.a;
                }
            }else if(op>=11 && op<=16 && span>=3 && uses[dst]==2 && !target[pc+1] && !target[pc+2]){
                // A short-circuit join still needs its slot, but the branch
                // can consume the comparison directly after that store.
                let Instruction save=plan.code[pc+1];
                let Instruction jump=plan.code[pc+2];
                if(save.op==18 && save.a==inst.dst && (jump.op==20 || jump.op==21) && jump.a==inst.dst){
                    plan.code[pc].tag=jump.op+3;
                }
            }
        }else if(op==17 && uses[dst]==1){
            // Forward the source slot through a straight-line region with
            // no intervening stores. Keep the load PC for Fuel and polls.
            var usize i=pc+1;
            while(i<pc+length(plan.blocks[pc]) && !target[i]){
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
        }else if(inst.op==34 && inst.tag==12 && length(plan.blocks[pc])>=2 && uses[dst]==1 &&
                 !target[pc+1] && plan.code[pc+1].op==71 && plan.code[pc+1].b==inst.dst){
            // Private tag 13 on usize addition marks a single indexed read.
            // Keep both PCs available if a poll or short debit splits them.
            plan.code[pc].tag=13;
        }else if(op==22){
            let usize h=inst.a as usize;
            let u8 kind=reduction(p,plan,h,pc+1);
            if(kind!=0){
                var usize j=h;
                while(j<pc){
                    let u8 raw=p.code[j*8];
                    if((j!=h && target[j]) || (raw!=18 && raw!=20 && uses[p.code[j*8+1] as usize]!=1)){break;}
                    j+=1;
                }
                if(j==pc && !target[pc]){
                    // A reduction has exactly two runs. Keep the combined
                    // debit and PC count below the guard and field bits.
                    let usize body=h+length(plan.blocks[h]);
                    let usize debit=cost(plan.blocks[h])+cost(plan.blocks[body]);
                    let usize steps=pc+1-h;
                    if(debit<=65535 && (kind==129 || debit==steps)){
                        plan.code[h].dst=kind;
                        plan.blocks[h]|=(debit<<32)|(steps<<48);
                    }
                }
            }
        }
        pc+=1;
    }
    lower_blocks(p,plan,ref uses,ref target);
    lower_fields(p,plan,ref uses,ref target);
    pc=0;
    while(pc<p.count){
        if(plan.code[pc].op==78){
            let Instruction call=plan.code[pc];
            // A two-argument call needs just one scalar source slot.
            if(p.arities[call.a as usize]==2){
                plan.code[pc].b=p.call_args[(call.b as usize)*8+1];
            }
            // Bits above the debit encode a two-PC continuation:
            // 1 forwards the return, 2+target branches on success.
            if(pc+2<p.count && length(plan.blocks[pc+1])==2){
                let Instruction next=plan.code[pc+1];
                let Instruction last=plan.code[pc+2];
                if(p.code[(pc+1)*8]==70 && last.op==8 && last.a==call.dst){
                    plan.blocks[pc]|=1<<32;
                }else if(next.op==10 && next.tag==20 && next.a==call.dst &&
                         last.op==20 && last.a==next.dst && uses[call.dst as usize]==1){
                    plan.blocks[pc]|=((last.b as usize)+2)<<32;
                }
            }
        }
        lower_guard(p,plan,pc,ref uses);
        lower_record(p,plan,pc,ref uses);
        if(p.code[pc*8]==17 && plan.code[pc].dst==129){
            plan.blocks[pc]|=72<<56;
            lower_setup(p,plan,pc);
        }
        pc+=1;
    }
}

// A complete constant return is a literal, optional safe i32 negation,
// view close and return. Keep all original PCs for short debits and
// polls. The internal return tag holds the original PC count.
fn void lower_returns(ref ir::Program p,ref mut Plan plan){
    let usize entry=p.starts[p.entry];
    let usize end=p.ends[p.entry];
    var usize pc=0;
    while(pc<p.count){
        let usize n=length(plan.blocks[pc]);
        if(plan.code[pc].op==78 && plan.blocks[pc]>>32>=2){
            // Private call 80: two literal stores, a register-bound byte
            // sum, then an exact checksum return and caller predicate.
            let usize f=plan.code[pc].a as usize;
            let usize start=p.starts[f];
            let usize h=start+5;
            if(p.arities[f]==2 && p.ends[f]==h+22 && plan.blocks[start]>>56==71 &&
               length(plan.blocks[start])==5 && plan.blocks[h]>>56==72 &&
               length(plan.blocks[h])==3 && plan.code[h+1].b as usize==p.register_starts[f]+1 &&
               plan.code[start+2].dst==plan.code[h+3].a && plan.code[start+4].dst==plan.code[h].a &&
               p.constants[plan.code[start+3].a as usize]==0 && checksum_exit(p,plan,h+3,h+14)){
                plan.code[pc].op=80;
                if(plan.checksum.iteration==0){plan.checksum=checksum_plan(p,plan,start);}
            }
        }
        if(plan.code[pc].op==1 && (n==3 || n==4) && p.code[(pc+n-2)*8]==70 &&
           plan.code[pc+n-1].op==8 && plan.code[pc+n-1].a==plan.code[pc+n-3].dst){
            if(n==3){plan.code[pc].op=8;plan.code[pc].tag=3;}
            else{
                let Instruction neg=plan.code[pc+1];
                let i64 value=p.constants[plan.code[pc].a as usize];
                if(neg.op==7 && neg.tag==1 && neg.a==plan.code[pc].dst &&
                   value>=0 && value<=2147483647){plan.code[pc].op=8;plan.code[pc].tag=4;}
            }
        }
        pc+=1;
    }
    // Mode zero uses normal entry. A constant leaf stores its return
    // length (3 or 4), a forwarding wrapper its entry length (2).
    if(entry+1<end && plan.code[entry+1].op==8 && plan.code[entry+1].tag!=0){
        plan.mode=plan.code[entry+1].tag;
        return;
    }
    // Two literal returns separated by a single forward branch fit
    // in the first poll window. Mode 5 tests length, 6 an indexed byte.
    let usize n=length(plan.blocks[entry]);
    if((n==5 || n==6) && entry+n<end && p.code[entry*8]==77){
        let usize yes=entry+n;
        let Instruction jump=plan.code[yes-1];
        let Instruction cmp=plan.code[yes-2];
        let Instruction rhs=plan.code[yes-3];
        let usize no=jump.b as usize;
        if(jump.op==20 && jump.a==cmp.dst && rhs.op==1 && cmp.b==rhs.dst &&
           plan.code[yes].op==8 && plan.code[yes].tag>=3 &&
           no==yes+(plan.code[yes].tag as usize) && no<end &&
           plan.code[no].op==8 && plan.code[no].tag>=3 && no+(plan.code[no].tag as usize)==end){
            let Instruction first=plan.code[entry+1];
            if(n==5 && first.op==72 && cmp.a==first.dst && p.constants[rhs.a as usize]>=0 &&
               (cmp.op==45 || cmp.op==47 || cmp.op==11 || cmp.op==12)){
                plan.mode=5;
            }else if(n==6 && first.op==1 && plan.code[entry+2].op==71 &&
                     plan.code[entry+2].b==first.dst && cmp.a==plan.code[entry+2].dst &&
                     (cmp.op==11 || cmp.op==12)){
                plan.mode=6;
            }
        }
    }
    // Only the root wrapper has no live caller whose registers could
    // alias its result. Its only argument must be the original view.
    if(end==entry+4 && p.code[entry*8]==77 && plan.code[entry+1].op==78 &&
       p.arities[plan.code[entry+1].a as usize]==1 && p.code[(entry+2)*8]==70 &&
       plan.code[entry+3].op==8 && plan.code[entry+3].a==plan.code[entry+1].dst){
        plan.mode=2;
    }
}

// Additional restrictions on a fully verified, immutable input program.
// Every function takes the original input in position zero. No other
// instruction can create a view, substitute a literal or return a reference.
pub fn Plan prepare(ref ir::Program p,ref statics::Sites sites,usize depth){
    let Instruction blank=Instruction{.op=0,.dst=0,.a=0,.b=0,.tag=0};
    let Leaf leaf=Leaf{.index=0,.rhs=0,.yes_cost=0,.no_cost=0,.yes=0,.no=0,.op=0};
    let Header header=Header{.id=0,.quantity=0,.price=0,.minimum=0,.seed=0,.steps=0,.debit=0,
                             .args=0,.records=0,.result=0,.first=0,.count=0,.upper=0,.indices=[0;4],.limits=[0;4],
                             .first_cost=0,.second_cost=0,.full_cost=0};
    let Checksum checksum=Checksum{.start=0,.setup=0,.iteration=0,.leave=0,.seed=0,.modulus=0,.limit=0};
    let RecordPlan record=RecordPlan{.pc=0,.steps=0,.debit=0,.cursor=0,.previous=0,
        .acc=0,.factor=0,.strict=false,.stride=0,.delta=0,.price=0,.width=0};
    var Plan plan=Plan{.record=record,.checksum=checksum,.ready=false,.mode=0,.leaf=leaf,.header=header,.code=[blank;256],.blocks=[0;256]};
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
        var usize run=0;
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
            let usize rest=if(run==0){0}else{cost(plan.blocks[pc+1])};
            let usize debit=charge(op,arity)+rest;
            if(debit>134217727){return plan;}
            run+=1;
            plan.blocks[pc]=(debit<<5)|run;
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
            // A call has no paired operation. Store its original PC
            // in the spare tag so the return stack needs one byte per
            // frame. IR emission caps a program at 256 instructions.
            if(op==78){
                let i64 wide=switch(num::i64_from_usize(pc)){
                    case .ok(v):{v}case .err(_):{return plan;}
                };
                tag=switch(num::u8_from_i64(wide)){
                    case .ok(v):{v}case .err(_):{return plan;}
                };
            }
            plan.code[pc]=Instruction{.op=operation,.dst=dst,.a=a,.b=operand,.tag=tag};
        }
        f+=1;
    }
    shorten(p,ref mut plan);
    lower_returns(p,ref mut plan);
    if(plan.mode>=3){prepare_leaf(p,ref mut plan);}
    else if(plan.mode==2){prepare_short_return(p,ref mut plan);}
    plan.ready=true;
    return plan;
}

// Only the fault path needs to reconstruct the unused part of a debit.
// A polling boundary or a short budget can end it before the run ends.
fn errors::Error fault(ref Plan plan,usize pc,usize stop,ref mut usize remaining,
                       usize consumed,errors::Error error){
    let usize tail=if(stop-pc<length(plan.blocks[pc])){cost(plan.blocks[stop])}else{0};
    *remaining+=cost(plan.blocks[pc])-tail-consumed;
    return error;
}

struct ResumePoint { usize pc; usize credit; }

fn Result<i64,errors::Error> reduction_limit(ref Plan plan,ref ir::Program p,ref i64[] registers,
    ref u8[] input,usize base,usize pc,usize body){
    if(body==pc+3){return .ok(registers[base+(plan.code[body-2].b as usize)]);}
    if(plan.code[pc+1].op==72){return cells::pack(input.len,0);}
    return .ok(p.constants[plan.code[pc+1].a as usize]);
}

fn Result<ResumePoint,errors::Error> run_sum(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize pc,usize available){
    var usize credit=available;
    let ResumePoint retry=ResumePoint{.pc=pc,.credit=available};
    let usize body=pc+length(plan.blocks[pc]);
    let usize steps=(plan.blocks[pc]>>48)&255;
    let usize iteration=(plan.blocks[pc]>>32)&65535;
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
        // A 16-PC poll covers one or two complete byte iterations
        // after the carry. Peel a funded first byte, then run once per
        // poll. No read may cross the next original polling boundary.
        if(credit>=steps){
            value+=input[cursor] as i64;
            cursor+=1;
            credit-=steps;
        }
        let usize gain=16-steps;
        while(cursor<stop){
            if(unsafe{bc3_sum_stopped(poll_token)}!=0){
                let usize rest=if(pc+credit<body){cost(plan.blocks[body])}else{0};
                let usize prefix=iteration-cost(plan.blocks[pc+credit])-rest;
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
    let usize header=plan.blocks[pc];
    if(*remaining<cost(header)){return .ok(ResumePoint{.pc=pc,.credit=credit});}
    if(credit<length(header)){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            *remaining-=cost(header)-cost(plan.blocks[pc+credit]);
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        credit+=16;
    };
    *remaining-=cost(header);
    return .ok(ResumePoint{.pc=pc+steps,.credit=credit-length(header)});
}

fn Result<usize,errors::Error> reduce(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize pc,usize available){
    var usize credit=available;
    let u8 kind=plan.code[pc].dst;
    let usize body=pc+length(plan.blocks[pc]);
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
fn Result<ResumePoint,errors::Error> run_header(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize pc){
    let ref Header hdr=ref plan.header;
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
        *remaining-=hdr.first_cost+cost(plan.blocks[m+6])+2;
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
fn Result<ResumePoint,errors::Error> run_guards(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize start_pc,usize available){
    var usize pc=start_pc;
    var usize credit=available;
    // The forwarding call paid two PCs. The length guards and first
    // comparison use the remaining 14. Keep the unfunded path intact.
    let ref Header hdr=ref plan.header;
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
        let usize steps=length(run);
        if(*remaining<cost(run)){break;}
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
            let Instruction branch=plan.code[pc+steps-1];
            pc=if((flag!=0)==(branch.op==21)){branch.b as usize}else{pc+steps};
            continue;
        }
        let usize predicate=(run>>51)&3;
        let Instruction first=plan.code[pc];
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
                *remaining-=cost(run)-cost(plan.blocks[pc+credit]);
                return .err(errors::absent(errors::deadline_kind(),0));
            }
            credit+=16;
        };
        *remaining-=cost(run);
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
        let Instruction jump=plan.code[pc+steps-1];
        pc=if(result==(jump.op==21)){jump.b as usize}else{pc+steps};
        continue;
    }
    return .ok(ResumePoint{.pc=pc,.credit=credit});
}

// Cache one loop per image. Other loops use the same decoder at
// entry, without allocating an additional table indexed by PC.
fn RecordPlan record_plan(ref Plan plan,ref ir::Program p,usize h){
    let usize header=plan.blocks[h];
    let usize kind=header>>56;
    let usize key=h+length(header);
    let usize next=plan.code[key+4].b as usize;
    let usize end=(header>>48)&255;
    let usize tail=if(kind==68){next+1}else{end-14};
    let usize step_pc=if(kind==68){end-4}else{end-8};
    let usize field=if(kind==68){tail+2}else{next+1};
    let usize descriptor=plan.blocks[key+1];
    let i64 delta=p.constants[plan.code[field].a as usize];
    let i64 price=if(kind==70){p.constants[plan.code[tail-12].a as usize]}else{0};
    return RecordPlan{.pc=h,.steps=descriptor>>48,.debit=(descriptor>>32)&65535,
        .cursor=plan.code[key].a,.previous=p.code[(key+2)*8+2],
        .acc=((plan.blocks[tail]>>40)&255),.factor=plan.code[tail+1].b,
        .strict=plan.code[key+3].op==46,.stride=p.constants[plan.code[step_pc].a as usize],
        .delta=delta,.price=price,.width=if(kind==70 && price+1>delta){price+1}else{delta}};
}

fn Result<usize,errors::Error> run_records(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize base,usize h,usize available,i64 start,i64 limit){
    let usize header=plan.blocks[h];
    let usize kind=header>>56;
    let usize n=length(header);
    let RecordPlan spec=if(plan.record.pc==h && plan.record.steps!=0){plan.record}else{record_plan(plan,p,h)};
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
                let usize read=charge(71,0)-1;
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
fn Result<ResumePoint,errors::Error> single_record(ref Plan plan,
    ref mut i64[] registers,ref u8[] input,ref mut usize remaining,usize poll_token,
    usize base,usize start,usize available){
    let ResumePoint retry=ResumePoint{.pc=start,.credit=available};
    let ref Header hdr=ref plan.header;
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
            let usize read=charge(71,0)-1;
            var usize prefix=cost(plan.blocks[start])+credit;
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
fn Result<ResumePoint,errors::Error> run_fields(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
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
            let usize setup=length(run);
            if(*remaining<cost(run)){break;}
            // No store can trap. A stop inside setup pays only the
            // marker and literal/store PCs preceding that poll.
            if(credit<setup){
                if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                    *remaining-=cost(run)-cost(plan.blocks[pc+credit]);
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
                let usize test=cost(plan.blocks[header]);
                let usize debit=cost(run)+test+cost(plan.blocks[end])-cost(plan.blocks[end+2]);
                if(*remaining>=debit){
                    // The setup poll above ensures credit >= setup.
                    // Pay the header and load/close, then resume the
                    // ordinary return with its original caller and PC.
                    let usize steps=setup+5;
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            let usize paid=if(credit<setup+3){
                                cost(run)+test-cost(plan.blocks[pc+credit])
                            }else{
                                cost(run)+test+cost(plan.blocks[end])-cost(plan.blocks[end+credit-setup-3])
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
                let Instruction literal=plan.code[pc];
                registers[base+(literal.tag as usize)-1]=p.constants[literal.a as usize];
                pc+=2;
            }
            *remaining-=cost(run);
            credit-=setup;
            run=plan.blocks[pc];
            span=run>>56;
        }
        if(span==72){
            return run_sum(plan,p,registers,input,remaining,poll_token,base,pc,credit);
        }
        if(span>=128){
            let usize steps=length(run);
            let usize inc=pc+steps-5;
            let usize cursor=base+((run>>32)&255);
            let usize acc=base+((run>>40)&255);
            let i64 pos=registers[cursor];
            let i64 step=p.constants[plan.code[inc+1].a as usize];
            // Prove all arithmetic before changing a slot. On a miss
            // the checked VM reports the first fault at its source PC.
            if(*remaining>=cost(run) && pos>=0 && pos<=2147483647 && step<=2147483647){
                var bool ready=false;
                var i64 value=registers[acc];
                var usize other=0;
                var i64 next=0;
                if(span<=129){
                    let Instruction term=plan.code[pc+1];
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
                            *remaining-=cost(run)-cost(plan.blocks[pc+credit]);
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=cost(run);
                    credit-=steps;
                    if(span==128){
                        let Instruction save=plan.code[pc+4];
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
            let usize steps=length(run);
            let usize index=base+((run>>32)&255);
            var i64 start=registers[index];
            if(*remaining>=cost(run) && start>=0 && start<=2147483647){
                let usize rhs=(run>>40)&255;
                var i64 limit=0;
                if(span==64 || (span>=68 && steps==3)){limit=registers[base+rhs];}
                else if(span==65 || span>=68){limit=p.constants[rhs];}
                else{limit=cells::pack(input.len,0)?;}
                if(limit>=0){
                    if(span>=68 && start<limit){
                        credit=run_records(plan,p,registers,input,remaining,poll_token,base,pc,credit,start,limit)?;
                        start=registers[index];
                        if(*remaining<cost(run)){break;}
                    }
                    if(credit<steps){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            *remaining-=cost(run)-cost(plan.blocks[pc+credit]);
                            return .err(errors::absent(errors::deadline_kind(),0));
                        }
                        credit+=16;
                    };
                    *remaining-=cost(run);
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
                        let Instruction jump=plan.code[pc+2];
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
fn Result<usize,errors::Error> fund_prefix(ref Plan plan,ref ir::Program p,usize frame,
    usize pc,usize limit,ref mut usize remaining){
    let usize full=cost(plan.blocks[pc]);
    // The entire window is known to be unaffordable. Never inspect
    // the successor of the last PC, which may end the program.
    var usize take=1;
    var usize debit=if(length(plan.blocks[pc])==1){full}else{full-cost(plan.blocks[pc+1])};
    while(take+1<limit && debit<=*remaining){
        let usize next=full-cost(plan.blocks[pc+take+1]);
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
fn Checksum checksum_plan(ref ir::Program p,ref Plan plan,usize start){
    let i64 seed=p.constants[plan.code[start+1].a as usize];
    return Checksum{.start=start,.setup=cost(plan.blocks[start]),
        .iteration=(plan.blocks[start+5]>>32)&65535,.leave=cost(plan.blocks[start+19]),
        .seed=seed,.modulus=p.constants[plan.code[start+20].a as usize],
        .limit=(2147483647-seed)/255};
}

// A miss resumes the ordinary call without paying it twice.
fn Result<ResumePoint,errors::Error> run_checksum(ref Plan plan,ref ir::Program p,
    ref u8[] input,ref mut usize remaining,usize poll_token,usize site,i64 bound,usize available){
    let ResumePoint retry=ResumePoint{.pc=site,.credit=available};
    if(bound<0 || bound>=cells::pack(input.len,0)?){return .ok(retry);}
    let usize start=p.starts[plan.code[site].a as usize];
    let usize h=start+5;
    let usize exit=h+14;
    let usize count=cells::unpack(bound,0)?;
    let Checksum check=if(start==plan.checksum.start){plan.checksum}else{checksum_plan(p,plan,start)};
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
            *remaining-=setup-cost(plan.blocks[start+credit]);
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
            let usize prefix=if(at<3){at}else{iteration-cost(plan.blocks[h+at])};
            *remaining-=setup+(i+paid/14)*iteration+prefix;
            return .err(errors::absent(errors::deadline_kind(),0));
        }
        sum+=(input[i] as i64)+(input[i+1] as i64)+(input[i+2] as i64)+(input[i+3] as i64)
            +(input[i+4] as i64)+(input[i+5] as i64)+(input[i+6] as i64)+(input[i+7] as i64);
        i+=8;
    }
    while(i<count){
        if(unsafe{bc3_sum_stopped(poll_token)}!=0){
            let usize prefix=if(credit<3){credit}else{iteration-cost(plan.blocks[h+credit])};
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
                             else if(credit<11){cost(plan.blocks[exit+credit-3])+2}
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

// Resolve both branches once. The row only needs a poll, a possible
// byte read and a debit. The original PCs handle every partial budget.
fn i64 literal_return(ref Plan plan,ref ir::Program p,usize pc){
    let i64 value=p.constants[plan.code[pc].a as usize];
    return if(plan.code[pc].tag==4){-value}else{value};
}

fn void prepare_leaf(ref ir::Program p,ref mut Plan plan){
    let usize entry=p.starts[p.entry];
    let usize debit=cost(plan.blocks[entry]);
    if(plan.mode<5){
        let i64 value=literal_return(plan,p,entry+1);
        plan.leaf.yes=value;
        plan.leaf.yes_cost=debit;
        return;
    }
    let usize yes=entry+length(plan.blocks[entry]);
    let usize no=plan.code[yes-1].b as usize;
    let usize rhs=switch(cells::unpack(p.constants[plan.code[yes-3].a as usize],0)){
        case .ok(v):{v}case .err(_):{plan.mode=0;return;}
    };
    var usize index=0;
    if(plan.mode==6){
        index=switch(cells::unpack(p.constants[plan.code[entry+1].a as usize],0)){
            case .ok(v):{v}case .err(_):{plan.mode=0;return;}
        };
    }
    let i64 hit=literal_return(plan,p,yes);
    let i64 miss=literal_return(plan,p,no);
    plan.leaf=Leaf{.index=index,.rhs=rhs,.yes_cost=debit+cost(plan.blocks[yes]),
                   .no_cost=debit+cost(plan.blocks[no]),.yes=hit,.no=miss,.op=plan.code[yes-2].op};
}

// A forwarded length range check may reject a short input before
// reading any bytes. Only fold the path through both comparisons if
// setup, both returns and the wrapper all fit in the first 16 PCs.
fn void prepare_short_return(ref ir::Program p,ref mut Plan plan){
    let usize entry=p.starts[p.entry];
    let usize f=plan.code[entry+1].a as usize;
    let usize hi=p.starts[f];
    if(hi+5>=p.ends[f] || length(plan.blocks[hi])!=5 || plan.blocks[hi]>>55!=1 ||
       ((plan.blocks[hi]>>48)&7)!=1 || plan.code[hi+3].op!=47 || plan.code[hi+4].op!=20){return;}
    let usize lo=plan.code[hi+4].b as usize;
    if(lo+3>=p.ends[f] || length(plan.blocks[lo])!=3 || plan.blocks[lo]>>55!=1 ||
       ((plan.blocks[lo]>>48)&7)!=2 || plan.code[lo].b!=plan.code[hi+1].dst ||
       plan.code[lo+1].op!=45 || plan.code[lo+2].op!=20 ||
       plan.code[lo+3].op!=8 || plan.code[lo+3].tag<3){return;}
    let i64 minimum=p.constants[plan.code[lo].a as usize];
    if(minimum<=0 || minimum>p.constants[plan.code[hi+2].a as usize]){return;}
    let usize limit=switch(cells::unpack(minimum,0)){case .ok(v):{v}case .err(_):{return;}};
    let i64 value=literal_return(plan,p,lo+3);
    plan.leaf.rhs=limit;
    plan.leaf.yes=value;
    plan.leaf.yes_cost=cost(plan.blocks[entry])+cost(plan.blocks[hi])+cost(plan.blocks[lo])+
                       cost(plan.blocks[lo+3])+cost(plan.blocks[entry+2]);
    prepare_header(p,plan,hi,lo);
}

fn bool guard_shape(ref Plan plan,usize pc,usize kind,usize steps,u8 branch){
    let usize block=plan.blocks[pc];
    return block>>55==1 && ((block>>48)&7)==kind && length(block)==steps &&
           plan.code[pc+steps-1].op==branch;
}

// Prove the two short-circuit joins and their shared slots. The
// original guard lowering already checked each comparison's operands.
fn void prepare_header(ref ir::Program p,ref mut Plan plan,usize hi,usize lo){
    let usize m=plan.code[lo+2].b as usize;
    if(m+21>=p.count || !guard_shape(plan,m,3,6,21) ||
       !guard_shape(plan,m+6,3,8,21) || !guard_shape(plan,m+14,3,7,20) ||
       !guard_shape(plan,m+11,6,3,21) || !guard_shape(plan,m+19,6,2,20) ||
       plan.code[m+5].b as usize!=m+11 || plan.code[m+13].b as usize!=m+19 ||
       plan.code[m+3].op!=12 || plan.code[m+9].op!=12 || plan.code[m+17].op!=12 ||
       plan.code[m+4].dst!=plan.code[m+11].a || plan.code[m+10].dst!=plan.code[m+11].a ||
       plan.code[m+12].dst!=plan.code[m+19].a || plan.code[m+18].dst!=plan.code[m+19].a ||
       plan.code[m+21].op!=8 || plan.code[m+21].tag<3){return;}
    let usize c=plan.code[m+20].b as usize;
    if(c+15>=p.count || !guard_shape(plan,c,5,7,21) || !guard_shape(plan,c+7,4,8,20) ||
       !guard_shape(plan,c+13,6,2,20) || plan.code[c+6].b as usize!=c+13 ||
       plan.code[c+4].op!=47 || plan.code[c+11].op!=12 ||
       plan.code[c+5].dst!=plan.code[c+13].a || plan.code[c+12].dst!=plan.code[c+13].a ||
       plan.code[c+7].b!=plan.code[c+2].dst || plan.code[c+11].a!=plan.code[hi+1].dst ||
       plan.code[c+15].op!=8 || plan.code[c+15].tag<3){return;}
    var usize i=0;
    while(i<4){
        let usize at=if(i==0){m}else if(i==1){m+6}else if(i==2){m+14}else{c};
        let usize index=switch(cells::unpack(p.constants[plan.code[at].a as usize],0)){
            case .ok(v):{v}case .err(_):{return;}
        };
        if(index>=plan.leaf.rhs){return;}
        let usize rhs=if(i==3){at+3}else{at+2};
        let i64 literal=p.constants[plan.code[rhs].a as usize];
        plan.header.indices[i]=index;
        plan.header.limits[i]=literal;
        i+=1;
    }
    let usize upper=switch(cells::unpack(p.constants[plan.code[hi+2].a as usize],0)){
        case .ok(v):{v}case .err(_):{return;}
    };
    let usize first=cost(plan.blocks[hi])+cost(plan.blocks[lo])+cost(plan.blocks[m]);
    let usize second=first+cost(plan.blocks[m+6])+cost(plan.blocks[m+14]);
    let usize full=second+cost(plan.blocks[c])+cost(plan.blocks[c+7]);
    plan.header.first=m;
    plan.header.count=c;
    plan.header.upper=upper;
    plan.header.first_cost=first;
    plan.header.second_cost=second;
    plan.header.full_cost=full;
    link_calls(p,plan,hi,c);
}

// Connect only the exact success chain. The checksum takes length-1,
// rejects with a literal and branches to a forwarded counted helper.
// Its setup descriptor already proves the zero-trip result and exit.
fn void link_calls(ref ir::Program p,ref mut Plan plan,usize hi,usize c){
    let usize args=plan.code[c+14].b as usize;
    if(args+5>=p.count || length(plan.blocks[args])!=3){return;}
    let Instruction one=plan.code[args];
    let Instruction sub=plan.code[args+1];
    let Instruction check=plan.code[args+2];
    if(one.op!=1 || p.constants[one.a as usize]!=1 || sub.op!=35 || sub.tag!=12 ||
       sub.a!=plan.code[hi+1].dst || sub.b!=one.dst || check.op!=80 || check.b!=sub.dst ||
       plan.code[args+5].op!=8 || plan.code[args+5].tag<3){return;}
    let usize records=(plan.blocks[args+2]>>32)-2;
    if(records!=args+5+(plan.code[args+5].tag as usize) ||
       plan.code[records].op!=78 || plan.blocks[records]>>32!=1 ||
       plan.code[records].b!=plan.code[c+2].dst){return;}
    let usize f=plan.code[records].a as usize;
    let usize setup=plan.blocks[p.starts[f]];
    if(p.arities[f]!=2 || setup>>56!=71 || ((setup>>32)&255)!=p.register_starts[f]+2){return;}
    let usize result=(setup>>48)&255;
    if(plan.code[result].op!=0 || plan.code[result+1].op!=0 ||
       plan.code[result+2].a!=plan.code[result].a){return;}
    // Nine setup PCs initialize offset, previous ID, accumulator and
    // counter in that order. Require the returned slot to be the sum.
    let usize start=p.starts[f];
    let usize h=start+9;
    if(length(setup)!=9 || plan.blocks[h]>>56!=70 ||
       plan.code[start+2].dst!=plan.code[h+3].a ||
       plan.code[start+4].dst!=p.code[(h+5)*8+2] ||
       plan.code[start+6].dst!=plan.code[result].a ||
       (plan.code[result].a as usize)!=((plan.blocks[result-14]>>40)&255) ||
       plan.code[start+8].dst!=plan.code[h].a){return;}
    let usize key=h+3;
    let usize field=plan.code[key+4].b as usize;
    let usize descriptor=plan.blocks[key+1];
    let i64 offset=p.constants[plan.code[start+1].a as usize];
    let i64 delta=p.constants[plan.code[field+1].a as usize];
    let i64 low=p.constants[plan.code[result-26].a as usize];
    if(offset<0 || offset>2147483647 || delta<0 || delta>2147483647 ||
       low<0 || low>2147483647){return;}
    plan.header.id=offset;
    plan.header.quantity=offset+delta;
    plan.header.price=offset+low;
    plan.header.minimum=p.constants[plan.code[start+3].a as usize]+if(plan.code[key+3].op==46){1}else{0};
    plan.header.seed=p.constants[plan.code[start+5].a as usize];
    plan.header.steps=(descriptor>>48)+5;
    plan.header.debit=cost(setup)+((descriptor>>32)&65535)+3+cost(plan.blocks[result])-cost(plan.blocks[result+2]);
    plan.header.args=args;
    plan.header.records=start;
    plan.header.result=result;
}

// Keep each debit at the same failure boundary as the saved VM. In
// particular a failed index consumes metadata but not the read itself.
pub fn Result<i64,errors::Error> run(ref Plan plan,ref ir::Program p,ref mut i64[] registers,
    ref u8[] input,ref mut usize remaining,usize poll_token){
    // A funded constant leaf needs only its first poll and debit.
    let usize entry=p.starts[p.entry];
    if((plan.mode==3 || plan.mode==4) && *remaining>=cost(plan.blocks[entry])){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            return .err(errors::absent(errors::deadline_kind(),0));
        };
        *remaining-=cost(plan.blocks[entry]);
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
    if(plan.mode==2 && *remaining>=cost(plan.blocks[pc])){
        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
            return .err(errors::absent(errors::deadline_kind(),0));
        };
        *remaining-=cost(plan.blocks[pc]);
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
            let Instruction exit=plan.code[pc];
            if(exit.op==8 && exit.tag!=0 && (frame==1 || (frame==2 && plan.mode==2))){
                let usize steps=exit.tag as usize;
                let usize leave=if(frame==2){cost(plan.blocks[entry+2])}else{0};
                let usize total=cost(run)+leave;
                if(*remaining>=total){
                    if(credit<steps+if(frame==2){2}else{0}){
                        if(unsafe{bc3_vm_stopped(poll_token)}!=0){
                            let usize unpaid=if(credit<steps){cost(plan.blocks[pc+credit])+leave}
                                               else{cost(plan.blocks[entry+2+credit-steps])};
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
        let usize full=cost(run);
        var usize take=length(run);
        var usize debit=full;
        if(take>credit){
            take=credit;
            debit-=cost(plan.blocks[pc+take]);
        }
        if(*remaining>=debit){
            *remaining-=debit;
        }else{
            take=fund_prefix(plan,p,frame,pc,take,remaining)?;
        }
        credit-=take;
        let usize stop=pc+take;
        while(pc<stop){
            let Instruction inst=plan.code[pc];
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
                    if(action!=0 && *remaining>=cost(plan.blocks[site+1])){
                        *remaining-=cost(plan.blocks[site+1]);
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
                    var usize leave=cost(plan.blocks[caller+1]);
                    if(*remaining>=leave){
                        if(credit<2){
                            // One credit pays the view close before the poll.
                            if(credit==1){
                                let usize last=cost(plan.blocks[caller+2]);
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
                        let Instruction comparison=plan.code[cmp];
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
                            let Instruction read=plan.code[pc];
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
                if(branch!=0 && pc+length(block)<=stop){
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
