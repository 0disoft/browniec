module proof;

import ir as ir;
import scalar as scalar;
import cells as cells;

fn usize plus_cost(usize a,usize b){
    if(a==ir::unknown_bound() || b==ir::unknown_bound()){return ir::unknown_bound();}
    if(a+b>ir::fuel_max()){return ir::over_budget();}
    return a+b;
}
fn usize times_cost(usize a,usize b){
    if(a==0 || b==0){return 0;}
    if(a==ir::unknown_bound() || b==ir::unknown_bound()){return ir::unknown_bound();}
    if(a>ir::fuel_max()/b){return ir::over_budget();}
    return a*b;
}
// Only unsigned values have an interval. The full domain also represents
// unknown values. Saturation widens arithmetic facts instead of wrapping.
struct Interval { i64 low; i64 high; usize field; }
fn i64 top(){return -1;}
fn i64 smaller(i64 x,i64 y){return if(cells::less(x,y)){x}else{y};}
fn i64 larger(i64 x,i64 y){return if(cells::less(x,y)){y}else{x};}
fn usize max_size(usize x,usize y){return if(x>y){x}else{y};}
fn i64 sum_max(i64 x,i64 y){
    let i64 n=cells::add(x,y);
    return if(cells::less(n,x)){top()}else{n};
}
fn i64 product_max(i64 x,i64 y){
    return if(y!=0 && cells::less(cells::div(top(),y),x)){top()}else{cells::mul(x,y)};
}
fn i64 distance(i64 hi,i64 lo){return if(cells::less(lo,hi)){cells::sub(hi,lo)}else{0};}
fn Interval domain(u8 tag){
    let i64 high=if(tag==10){255}else if(tag==5){65535}else if(tag==11){4294967295}else{top()};
    return Interval{.low=0,.high=high,.field=0};
}
fn Interval intersect(Interval a,Interval b){
    let i64 lo=larger(a.low,b.low);
    let i64 hi=smaller(a.high,b.high);
    if(cells::less(hi,lo)){return a;}
    return Interval{.low=lo,.high=hi,.field=0};
}
fn bool equivalent(ir::Inst x,ir::Inst y){
    if(x.op==30 && y.op==30){return true;}
    // Record bindings are read-only. Repeated loads must agree on the
    // same record register, wire order, scalar type and field offset.
    return ir::wire(x.op) && x.op==y.op && x.tag==y.tag && x.a==y.a && x.b==y.b;
}
fn Interval derive(ref ir::Inst[] code,ref i64[] constants,usize pc,usize n,ref Interval[] facts){
    let ir::Inst x=code[pc];
    let Interval full=domain(x.tag);
    if(x.op==30){return Interval{.low=0,.high=cells::size(n),.field=0};}
    if(!scalar::unsigned_type(x.tag) || x.tag>=13){return full;}
    if(x.op==1){
        let i64 v=constants[code[pc].slot as usize];
        return Interval{.low=v,.high=v,.field=0};
    }
    if(x.op==17 || (x.op==26 && scalar::unsigned_type(code[x.a].tag))){
        return intersect(full,facts[x.a]);
    }
    if(x.op==2 || x.op==3 || x.op==4 || x.op==52 || x.op==53){
        let Interval a=facts[x.a];
        let Interval b=facts[x.b];
        var Interval out=full;
        if(x.op==2){out=Interval{.low=sum_max(a.low,b.low),.high=sum_max(a.high,b.high),.field=0};}
        if(x.op==3){out=Interval{.low=distance(a.low,b.high),.high=distance(a.high,b.low),.field=0};}
        if(x.op==4){out=Interval{.low=product_max(a.low,b.low),.high=product_max(a.high,b.high),.field=0};}
        if(x.op==52){out=Interval{.low=smaller(a.low,b.low),.high=smaller(a.high,b.high),.field=0};}
        if(x.op==53){out=Interval{.low=larger(a.low,b.low),.high=larger(a.high,b.high),.field=0};}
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
        let i64 delta=if(cmp.op==16){1}else{0};
        left.high=smaller(x.high,distance(y.high,delta));
        right.low=larger(y.low,sum_max(x.low,delta));
    }
    if(cmp.op==13 || cmp.op==14){
        let i64 delta=if(cmp.op==14){1}else{0};
        left.low=larger(x.low,sum_max(y.low,delta));
        right.high=smaller(y.high,distance(x.high,delta));
    }
    if(!written[a]){facts[a]=intersect(x,left);facts[a].field=x.field;}
    if(!written[b]){facts[b]=intersect(y,right);facts[b].field=y.field;}
}
fn i64 width_bound(ref Interval[] facts,usize lo,usize hi,usize n){
    return distance(smaller(cells::size(n),facts[hi].high),facts[lo].low);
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
            if(x.op==0){v=facts[pc];}
            else{v=derive(code,constants,pc,n,facts);}
            if(x.op==17 || x.op==26){
                v.field=facts[x.a].field;
                if(x.op==26 && scalar::unsigned_type(x.tag) && !scalar::unsigned_type(code[x.a].tag) && v.field!=0){
                    // Successful signed-to-unsigned conversions exclude negatives.
                    v=intersect(v,facts[x.a]);v.field=facts[x.a].field;
                }
            }
            if(scalar::unsigned_type(x.tag) && ir::binary_numeric(x.op)){
                let usize left=facts[x.a].field;
                let usize right=facts[x.b].field;
                if(left==right || right==0){v.field=left;}
                else if(left==0){v.field=right;}
            }
            // Snapshot moves here. Later guards may not constrain earlier calls.
            if(x.op==18 && x.a<start){v=facts[x.b];}
            if(x.op==30 || (ir::wire(x.op) && code[x.a].op==54)){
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
            let i64 lo=if(cursor.op==17){facts[cursor.a].low}else{0};
            let i64 hi=if(x.b==1){facts[cmp.b].high}else{smaller(cells::size(n),facts[cmp.b].high)};
            v.field=facts[cmp.b].field;
            v.high=if(x.b==3){cells::div(distance(hi,lo),constants[code[pc].slot as usize])}else{distance(hi,lo)};
        }
        facts[pc]=v;
        if(ir::branch(x.op)){
            if(pc>=barrier && x.op==20 && x.a+1==pc && x.b<=end &&
               ((x.b==pc+2 && (ir::terminal(code[pc+1].op))) ||
                (x.b==pc+3 && code[pc+1].op==1 && code[pc+2].op==8))){
                let ir::Inst cmp=code[x.a];
                narrow_guard(code,cmp,facts,written);
                if(cmp.op>=12 && cmp.op<=16){
                    if(code[cmp.a].op==30 && cells::less(facts[cmp.a].high,cells::size(split.cap))){
                        split=Split{.stop=x.b,.cap=cells::bounded(facts[cmp.a].high)};
                    }
                    if(code[cmp.b].op==30 && cells::less(facts[cmp.b].high,cells::size(split.cap))){
                        split=Split{.stop=x.b,.cap=cells::bounded(facts[cmp.b].high)};
                    }
                }
            }
            barrier=max_size(barrier,x.b);
        }
        if(x.op==19 && x.a>pc){barrier=max_size(barrier,x.a);}
        pc+=1;
    }
    return split;
}
fn usize iterations(ref ir::Inst[] code,ref i64[] constants,usize pc,ref Interval[] facts){
    if(code[pc].b==4){return cells::bounded(constants[code[pc].slot as usize])+1;}
    let i64 count=facts[pc].high;
    if(count==top()){return ir::unknown_bound();}
    return cells::bounded(smaller(count,cells::size(ir::over_budget())));
}
// One local summary per PC. Loop costs include nested work, so these
// explanations are not additive. A zero-length buffer requests totals only.
fn usize node_words(){return 4;}
fn usize extra_words(){return 130;}
fn void explain(ref mut usize[] trace,usize pc,usize kind,usize at,usize count,usize cost,usize field,ref usize[] path,usize slots){
    if(trace.len==0){return;}
    let usize i=pc*node_words();
    if(trace[i]!=0 && trace[i+3]>cost){return;}
    if(trace.len>slots*node_words()){
        let usize j=slots*node_words()+pc*extra_words();
        trace[j]=field;trace[j+1]=path.len;
        var usize k=0;
        while(k<path.len){trace[j+2+k]=path[k];k+=1;}
    }
    trace[i]=kind;trace[i+1]=at;trace[i+2]=count;trace[i+3]=cost;
}
fn usize region_cost(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,usize start,usize end,ref Interval[] facts,
    ref mut usize[] suffix,ref mut usize[] trace,ref usize[] path,usize depth){
    if(depth>32){return ir::unknown_bound();}
    var usize pc=end;
    var usize total=0;
    while(pc>start){
        pc-=1;
        let ir::Inst ins=code[pc];
        if(ins.op==19 && ins.a<pc){
            if(ins.a<start){return ir::unknown_bound();}
            let usize body=region_cost(code,constants,sites,ins.a,pc,facts,suffix,trace,path,depth+1);
            let usize count=iterations(code,constants,pc,facts);
            let usize work=times_cost(count,plus_cost(body,1));
            let usize cost=plus_cost(work,if(ins.b==4){0}else{2});
            explain(trace,pc,ins.b,sites[pc],count,cost,facts[pc].field,path,code.len);
            total=plus_cost(total,cost);
            pc=ins.a;
        }else{
            if(ir::terminal(ins.op)){total=0;}
            if(ins.op==19){total=if(ins.a>=end){0}else{suffix[ins.a]};}
            if(ir::branch(ins.op) && ins.b<end){total=max_size(total,suffix[ins.b]);}
            var usize local_cost=ins.price as usize;
            if(ins.op==9){
                local_cost=plus_cost(local_cost,cells::bounded(facts[pc].high));
                explain(trace,pc,6,sites[pc],1,local_cost,0,path,code.len);
            }
            if(ir::reduction(ins.op)){
                let usize bytes=cells::bounded(facts[ins.a].high);
                local_cost=plus_cost(local_cost,bytes);
                explain(trace,pc,5,sites[pc],bytes,local_cost,0,path,code.len);
            }
            total=plus_cost(total,local_cost);
        }
        suffix[pc]=total;
    }
    return total;
}
struct Proof { usize bound; usize ranges; usize slices; usize records; usize bounded; usize reductions; usize masks; usize fields; usize admission; usize cap; usize continuation; usize early; }
// One last argument vector per helper. The call graph is acyclic and
// each active function owns disjoint PC ranges. Bound repeated work even
// for a DAG with exponentially many distinct paths.
struct Cache {
    Interval[4096] key; usize[128] generic; usize[128] last;
    usize[128] path; usize visits; usize work; usize fallbacks;
}
fn usize specialize(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,ref ir::Function[] functions,
    usize f,usize caller,usize depth,usize n,ref mut Interval[] facts,ref mut bool[] written,
    ref mut usize[] suffix,ref mut usize[] trace,ref mut Cache cache,ref mut Proof out){
    let ir::Function fun=functions[f];
    let bool entry=f+1==functions.len;
    let usize end=if(entry){code.len}else{functions[f+1].start};
    if(!entry){
        var bool hit=cache.last[f]!=0;
        var usize j=0;
        while(j<fun.count){
            let Interval arg=facts[caller-fun.count+j];
            let Interval key=cache.key[fun.start+j];
            if(arg.low!=key.low || arg.high!=key.high || arg.field!=key.field){hit=false;}
            j+=1;
        }
        if(hit){return cache.last[f];}
        if(cache.visits>=256 || cache.work+end-fun.start>32768){
            cache.fallbacks+=1;
            return cache.generic[f];
        }
        cache.visits+=1;cache.work+=end-fun.start;
        j=0;
        while(j<fun.count){
            let Interval arg=facts[caller-fun.count+j];
            cache.key[fun.start+j]=arg;
            facts[fun.start+j]=arg;
            j+=1;
        }
        if(cache.last[f]==0 && trace.len!=0){
            j=fun.start;
            while(j<end){trace[j*node_words()]=0;j+=1;}
        }
    }
    let Split split=infer(code,constants,fun.start,end,n,facts,written);
    var usize pc=fun.start+fun.count;
    while(pc<end){
        if(code[pc].op==9){
            cache.path[depth]=sites[pc];
            let usize child=specialize(code,constants,sites,functions,code[pc].a,pc,depth+1,n,facts,written,suffix,trace,cache,out);
            facts[pc].high=cells::size(child);
        }
        pc+=1;
    }
    if(entry && split.stop!=0){
        out.cap=split.cap;
        let usize prefix=region_cost(code,constants,sites,fun.start+fun.count,split.stop,facts,suffix,trace,ref cache.path[..depth],0);
        out.early=plus_cost(out.admission,prefix);
    }
    let usize cost=region_cost(code,constants,sites,fun.start+fun.count,end,facts,suffix,trace,ref cache.path[..depth],0);
    cache.last[f]=cost;
    return cost;
}
pub fn usize[14] analyze(ref ir::Encoded[] packed,ref i64[] constants,ref usize[] sites,ref ir::Function[] functions,usize n,ref mut usize[] trace,ref i64[] bounds){
    var ir::Inst[4096] logical=[ir::instruction();4096];
    var usize pc=0;
    while(pc<packed.len){
        logical[pc]=ir::logical(packed[pc]);
        pc+=1;
    }
    return analyze_logical(ref logical[..packed.len],constants,sites,functions,n,trace,bounds);
}
fn usize[14] analyze_logical(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,ref ir::Function[] functions,usize n,ref mut usize[] trace,ref i64[] bounds){
    let Interval unknown=domain(0);
    var Interval[4096] facts=[unknown;4096];
    var bool[4096] written=[false;4096];
    var usize[4096] suffix=[0;4096];
    let ir::Function entry=functions[(functions.len-1)];
    let bool binary=ir::takes_bytes(entry,code[entry.start].tag);
    let usize admission=ir::admission_cost(binary,entry.count,n);
    var Proof out=Proof{.bound=0,.ranges=0,.slices=0,.records=0,.bounded=0,.reductions=0,.masks=0,.fields=0,.admission=admission,.cap=n,.continuation=0,.early=0};
    var Cache cache=Cache{.key=[unknown;4096],.generic=[0;128],.last=[0;128],.path=[0;128],.visits=0,.work=0,.fallbacks=0};
    // Analysis v2 includes uncalled functions. V3 traces only contexts
    // visited from the rule, so unused loops cannot appear as root causes.
    var usize f=0;
    while(f<functions.len){
        let ir::Function fun=functions[f];
        var usize j=0;
        while(j<fun.count){
            let usize pos=fun.start+j;
            var Interval arg=domain(code[pos].tag);
            if(f+1==functions.len && !binary){
                arg.field=j+1;
                if(bounds.len!=0 && bounds[j*3]!=0){
                    arg.low=bounds[j*3+1];arg.high=bounds[j*3+2];
                }
            }
            facts[pos]=arg;
            j+=1;
        }
        if(f+1<functions.len){
            let usize end=functions[f+1].start;
            discard infer(code,constants,fun.start,end,n,ref mut facts[..],ref mut written[..]);
            j=fun.start+fun.count;
            while(j<end){
                if(code[j].op==9){facts[j].high=cells::size(cache.generic[code[j].a]);}
                j+=1;
            }
            let usize generic=region_cost(code,constants,sites,fun.start+fun.count,end,ref facts[..],ref mut suffix[..],trace,ref cache.path[..0],0);
            cache.generic[f]=generic;
        }
        f+=1;
    }
    if(trace.len>node_words()*code.len){
        var usize pos=0;
        while(pos<code.len){trace[pos*node_words()]=0;pos+=1;}
    }
    let usize cost=specialize(code,constants,sites,functions,functions.len-1,0,0,n,ref mut facts[..],ref mut written[..],ref mut suffix[..],trace,ref mut cache,ref mut out);
    let usize entry_fee=ir::admission_cost(binary,entry.count,out.cap);
    out.continuation=plus_cost(entry_fee,cost);
    out.bound=max_size(out.early,out.continuation);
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
            if(ir::mask(ins.op) || ir::field_search(ins.op)){out.masks+=1;}
            if(ins.op==67 || ins.op==68){out.fields+=1;}
        }
        i+=1;
    }
    // Public proof counters followed by the four admission path bounds.
    var usize[14] words=[0;14];
    words[12]=cache.visits;words[13]=cache.fallbacks;
    words[0]=out.bound;words[1]=out.ranges;words[2]=out.slices;words[3]=out.records;
    words[4]=out.bounded;words[5]=out.reductions;words[6]=out.masks;words[7]=out.fields;
    words[8]=out.admission;words[9]=out.cap;words[10]=out.continuation;words[11]=out.early;
    return words;
}
