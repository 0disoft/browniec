module proof;

import ir as ir;
import scalar as scalar;
import cells as cells;

// 16000001 exceeds every grant. 16000002 denotes an unknown count.
fn usize plus_cost(usize a,usize b){
    if(a==16000002 || b==16000002){return 16000002;}
    if(a+b>16000000){return 16000001;}
    return a+b;
}
fn usize times_cost(usize a,usize b){
    if(a==0 || b==0){return 0;}
    if(a==16000002 || b==16000002){return 16000002;}
    if(a>16000000/b){return 16000001;}
    return a*b;
}
// Only unsigned values have an interval. The full domain also represents
// unknown values. Saturation widens arithmetic facts instead of wrapping.
struct Interval { usize low; usize high; }
fn usize top(){return 18446744073709551615;}
fn usize smaller(usize x,usize y){return if(x<y){x}else{y};}
fn usize larger(usize x,usize y){return if(x>y){x}else{y};}
fn usize magnitude(i64 x){
    return switch(cells::unpack(x,0)){case .ok(v):{v}case .err(_):{top()}};
}
fn usize sum_max(usize x,usize y){return if(x>top()-y){top()}else{x+y};}
fn usize product_max(usize x,usize y){return if(y!=0 && x>top()/y){top()}else{x*y};}
fn usize distance(usize hi,usize lo){return if(hi>lo){hi-lo}else{0};}
fn Interval domain(u8 tag){
    let usize high=if(tag==10){255}else if(tag==5){65535}else if(tag==11){4294967295}else{top()};
    return Interval{.low=0,.high=high};
}
fn Interval intersect(Interval a,Interval b){
    let usize lo=larger(a.low,b.low);
    let usize hi=smaller(a.high,b.high);
    if(lo>hi){return a;}
    return Interval{.low=lo,.high=hi};
}
fn bool equivalent(ir::Inst x,ir::Inst y){
    if(x.op==30 && y.op==30){return true;}
    // Record bindings are read-only. Repeated loads must agree on the
    // same record register, wire order, scalar type and field offset.
    return (x.op==55 || x.op==57) && x.op==y.op && x.tag==y.tag && x.a==y.a && x.b==y.b;
}
fn Interval derive(ref ir::Inst[] code,ref i64[] constants,usize pc,usize n,ref Interval[] facts){
    let ir::Inst x=code[pc];
    let Interval full=domain(x.tag);
    if(x.op==30){return Interval{.low=0,.high=n};}
    if(!scalar::unsigned_type(x.tag) || x.tag>=13){return full;}
    if(x.op==1){
        let usize v=magnitude(constants[code[pc].slot as usize]);
        return Interval{.low=v,.high=v};
    }
    if(x.op==17 || (x.op==26 && scalar::unsigned_type(code[x.a].tag))){
        return intersect(full,facts[x.a]);
    }
    if(x.op==2 || x.op==3 || x.op==4 || x.op==52 || x.op==53){
        let Interval a=facts[x.a];
        let Interval b=facts[x.b];
        var Interval out=full;
        if(x.op==2){out=Interval{.low=sum_max(a.low,b.low),.high=sum_max(a.high,b.high)};}
        if(x.op==3){out=Interval{.low=distance(a.low,b.high),.high=distance(a.high,b.low)};}
        if(x.op==4){out=Interval{.low=product_max(a.low,b.low),.high=product_max(a.high,b.high)};}
        if(x.op==52){out=Interval{.low=smaller(a.low,b.low),.high=smaller(a.high,b.high)};}
        if(x.op==53){out=Interval{.low=larger(a.low,b.low),.high=larger(a.high,b.high)};}
        return intersect(full,out);
    }
    return full;
}
// Only the false edge survives an unconditional rejection or return.
// A guard inside a bypassable block must never narrow the enclosing scope.
fn void narrow_guard(ref ir::Inst[] code,ir::Inst cmp,ref mut Interval[] facts,ref bool[] written){
    let usize a=cmp.a;
    let usize b=cmp.b;
    if(cmp.op<12 || cmp.op>16 || !scalar::unsigned_type(code[a].tag) || code[a].tag>=13){return;}
    let Interval x=facts[a];
    let Interval y=facts[b];
    var Interval left=x;
    var Interval right=y;
    if(cmp.op==12){left=intersect(x,y);right=intersect(y,x);}
    if(cmp.op==15 || cmp.op==16){
        let usize delta=if(cmp.op==16){1}else{0};
        left.high=smaller(x.high,distance(y.high,delta));
        right.low=larger(y.low,sum_max(x.low,delta));
    }
    if(cmp.op==13 || cmp.op==14){
        let usize delta=if(cmp.op==14){1}else{0};
        left.low=larger(x.low,sum_max(y.low,delta));
        right.high=smaller(y.high,distance(x.high,delta));
    }
    if(!written[a]){facts[a]=intersect(x,left);}
    if(!written[b]){facts[b]=intersect(y,right);}
}
fn usize width_bound(ref Interval[] facts,usize lo,usize hi,usize n){
    return distance(smaller(n,facts[hi].high),facts[lo].low);
}
struct Split { usize stop; usize cap; }
fn Split infer(ref ir::Inst[] code,ref i64[] constants,usize start,usize end,usize n,ref mut Interval[] facts,ref mut bool[] written){
    var usize pc=start;
    while(pc<end){
        let ir::Inst x=code[pc];
        if(x.op==18 && x.a>=start){written[x.a]=true;}
        pc+=1;
    }
    var Split split=Split{.stop=0,.cap=n};
    var usize barrier=start;
    pc=start;
    while(pc<end){
        let ir::Inst x=code[pc];
        var Interval v=domain(x.tag);
        if(!written[pc]){
            v=derive(code,constants,pc,n,facts);
            if(x.op==30 || ((x.op==55 || x.op==57) && code[x.a].op==54)){
                var usize j=pc;
                while(j>start){
                    j-=1;
                    if(equivalent(x,code[j])){v=intersect(v,facts[j]);break;}
                }
            }
        }
        if(x.op==58){v.high=width_bound(facts,x.a,x.b,n);}
        // Save the initial cursor separately. Loop-carried registers must
        // keep their full domain for expressions in the body.
        if(x.op==19 && x.a<pc && x.b!=4){
            let ir::Inst cmp=code[x.a];
            let ir::Inst cursor=code[cmp.a];
            let usize lo=if(cursor.op==17){facts[cursor.a].low}else{0};
            let usize hi=if(x.b==1){facts[cmp.b].high}else{smaller(n,facts[cmp.b].high)};
            v.high=if(x.b==3){distance(hi,lo)/magnitude(constants[code[pc].slot as usize])}else{distance(hi,lo)};
        }
        facts[pc]=v;
        if(x.op==20 || x.op==21){
            if(pc>=barrier && x.op==20 && x.a+1==pc && x.b<=end &&
               ((x.b==pc+2 && (code[pc+1].op==33 || code[pc+1].op==8)) ||
                (x.b==pc+3 && code[pc+1].op==1 && code[pc+2].op==8))){
                let ir::Inst cmp=code[x.a];
                narrow_guard(code,cmp,facts,written);
                if(cmp.op>=12 && cmp.op<=16){
                    if(code[cmp.a].op==30 && facts[cmp.a].high<split.cap){
                        split=Split{.stop=x.b,.cap=facts[cmp.a].high};
                    }
                    if(code[cmp.b].op==30 && facts[cmp.b].high<split.cap){
                        split=Split{.stop=x.b,.cap=facts[cmp.b].high};
                    }
                }
            }
            barrier=larger(barrier,x.b);
        }
        if(x.op==19 && x.a>pc){barrier=larger(barrier,x.a);}
        pc+=1;
    }
    return split;
}
fn usize iterations(ref ir::Inst[] code,ref i64[] constants,usize pc,ref Interval[] facts){
    if(code[pc].b==4){return magnitude(constants[code[pc].slot as usize])+1;}
    let usize count=facts[pc].high;
    if(count==top()){return 16000002;}
    return smaller(count,16000001);
}
// One local summary per PC. Loop costs include nested work, so these
// explanations are not additive. A zero-length buffer requests totals only.
fn void explain(ref mut usize[] trace,usize pc,usize kind,usize at,usize count,usize cost){
    if(trace.len==0){return;}
    let usize i=pc*4;
    trace[i]=kind;trace[i+1]=at;trace[i+2]=count;trace[i+3]=cost;
}
fn usize region_cost(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,usize start,usize end,ref Interval[] facts,
    ref usize[] costs,ref mut usize[] suffix,ref mut usize[] trace,usize depth){
    if(depth>32){return 16000002;}
    var usize pc=end;
    var usize total=0;
    while(pc>start){
        pc-=1;
        let ir::Inst ins=code[pc];
        if(ins.op==19 && ins.a<pc){
            if(ins.a<start){return 16000002;}
            let usize body=region_cost(code,constants,sites,ins.a,pc,facts,costs,suffix,trace,depth+1);
            let usize count=iterations(code,constants,pc,facts);
            let usize work=times_cost(count,plus_cost(body,1));
            let usize cost=plus_cost(work,if(ins.b==4){0}else{2});
            explain(trace,pc,ins.b,sites[pc],count,cost);
            total=plus_cost(total,cost);
            pc=ins.a;
        }else{
            if(ins.op==8 || ins.op==33){total=0;}
            if(ins.op==19){total=if(ins.a>=end){0}else{suffix[ins.a]};}
            if((ins.op==20 || ins.op==21) && ins.b<end){total=larger(total,suffix[ins.b]);}
            var usize local_cost=ins.price as usize;
            if(ins.op==9){
                local_cost=plus_cost(local_cost,costs[ins.a]);
                explain(trace,pc,6,sites[pc],1,local_cost);
            }
            if(ir::reduction(ins.op)){
                let usize bytes=facts[ins.a].high;
                local_cost=plus_cost(local_cost,bytes);
                explain(trace,pc,5,sites[pc],bytes,local_cost);
            }
            total=plus_cost(total,local_cost);
        }
        suffix[pc]=total;
    }
    return total;
}
struct Proof { usize bound; usize ranges; usize slices; usize records; usize bounded; usize reductions; usize masks; usize fields; usize admission; usize cap; usize continuation; usize early; }
pub fn usize[12] analyze(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,ref ir::Function[] functions,usize n,ref mut usize[] trace){
    let Interval unknown=domain(0);
    var Interval[4096] facts=[unknown;4096];
    var bool[4096] written=[false;4096];
    var usize[4096] suffix=[0;4096];
    var Proof out=Proof{.bound=0,.ranges=0,.slices=0,.records=0,.bounded=0,.reductions=0,.masks=0,.fields=0,.admission=0,.cap=n,.continuation=0,.early=0};
    var usize[128] costs=[0;128];
    var usize f=0;
    while(f<functions.len){
        let ir::Function fun=functions[f];
        let usize end=if(f+1==functions.len){code.len}else{functions[f+1].start};
        let Split split=infer(code,constants,fun.start,end,n,ref mut facts[..],ref mut written[..]);
        // Oversized rows can only reach the rejecting prefix. Only charge
        // the full body alongside the surviving input ceiling.
        if(f==(functions.len-1) && split.stop!=0){
            out.cap=split.cap;
            let usize prefix=region_cost(code,constants,sites,fun.start+fun.count,split.stop,ref facts[..],ref costs[..],ref mut suffix[..],trace,0);
            out.early=plus_cost(1+(n+31)/32,prefix);
        }
        let usize cost=region_cost(code,constants,sites,fun.start+fun.count,end,ref facts[..],ref costs[..],ref mut suffix[..],trace,0);
        costs[f]=cost;
        f+=1;
    }
    let ir::Function entry=functions[(functions.len-1)];
    let bool binary=entry.count==1 && code[entry.start].tag==7;
    let usize admission=1+if(binary){(n+31)/32}else{entry.count};
    out.admission=admission;
    let usize entry_fee=if(binary){1+(out.cap+31)/32}else{admission};
    out.continuation=plus_cost(entry_fee,costs[(functions.len-1)]);
    out.bound=larger(out.early,out.continuation);
    var usize i=0;
    while(i<code.len){
        let ir::Inst ins=code[i];
        if(ins.op==19 && ins.a<i){
            if(ins.b==1){out.ranges+=1;}
            if(ins.b==2){out.slices+=1;}
            if(ins.b==3){out.records+=1;}
            if(ins.b==4){out.bounded+=1;}
        }
        if(ir::reduction(ins.op)){
            out.reductions+=1;
            if(ir::mask(ins.op)){out.masks+=1;}
            if(ir::projected(ins.op)){out.fields+=1;}
        }
        i+=1;
    }
    // Public proof counters followed by the four admission path bounds.
    var usize[12] words=[0;12];
    words[0]=out.bound;words[1]=out.ranges;words[2]=out.slices;words[3]=out.records;
    words[4]=out.bounded;words[5]=out.reductions;words[6]=out.masks;words[7]=out.fields;
    words[8]=out.admission;words[9]=out.cap;words[10]=out.continuation;words[11]=out.early;
    return words;
}
