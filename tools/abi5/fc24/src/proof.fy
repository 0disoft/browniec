use ir as ir
use scalar as scalar
use cells as cells

plus_cost(a: usize,b: usize) -> usize{
    if(a==ir.unknown_bound() || b==ir.unknown_bound()){return ir.unknown_bound()}
    if(a+b>ir.fuel_max()){return ir.over_budget()}
    return a+b
}
times_cost(a: usize,b: usize) -> usize{
    if(a==0 || b==0){return 0}
    if(a==ir.unknown_bound() || b==ir.unknown_bound()){return ir.unknown_bound()}
    if(a>ir.fuel_max()/b){return ir.over_budget()}
    return a*b
}
// Only unsigned values have an interval. The full domain also represents
// unknown values. Saturation widens arithmetic facts instead of wrapping.
struct Interval { low: i64
 high: i64
 field: usize }
top() -> i64{return -1}
smaller(x: i64,y: i64) -> i64{return if(cells.less(x,y)){x}else{y}}
larger(x: i64,y: i64) -> i64{return if(cells.less(x,y)){y}else{x}}
max_size(x: usize,y: usize) -> usize{return if(x>y){x}else{y}}
sum_max(x: i64,y: i64) -> i64{
    n: i64=cells.add(x,y)
    return if(cells.less(n,x)){top()}else{n}
}
product_max(x: i64,y: i64) -> i64{
    return if(y!=0 && cells.less(cells.div(top(),y),x)){top()}else{cells.mul(x,y)}
}
distance(hi: i64,lo: i64) -> i64{return if(cells.less(lo,hi)){cells.sub(hi,lo)}else{0}}
domain(tag: u8) -> Interval{
    high: i64=if(tag==10){255}else if(tag==5){65535}else if(tag==11){4294967295}else{top()}
    return Interval{low:0,high:high,field:0}
}
intersect(a: Interval,b: Interval) -> Interval{
    lo: i64=larger(a.low,b.low)
    hi: i64=smaller(a.high,b.high)
    if(cells.less(hi,lo)){return a}
    return Interval{low:lo,high:hi,field:0}
}
equivalent(x: ir.Inst,y: ir.Inst) -> bool{
    if(x.op==30 && y.op==30){return true}
    // Record bindings are read-only. Repeated loads must agree on the
    // same record register, wire order, scalar type and field offset.
    return ir.wire(x.op) && x.op==y.op && x.tag==y.tag && x.a==y.a && x.b==y.b
}
derive(code: view []ir.Inst,constants: view []i64,pc: usize,n: usize,facts: view []Interval) -> Interval{
    x: ir.Inst=code[pc]
    full: Interval=domain(x.tag)
    if(x.op==30){return Interval{low:0,high:cells.size(n),field:0}}
    if(!scalar.unsigned_type(x.tag) || x.tag>=13){return full}
    if(x.op==1){
        v: i64=constants[code[pc].slot as usize]
        return Interval{low:v,high:v,field:0}
    }
    if(x.op==17 || (x.op==26 && scalar.unsigned_type(code[x.a].tag))){
        return intersect(full,facts[x.a])
    }
    if(x.op==2 || x.op==3 || x.op==4 || x.op==52 || x.op==53){
        a: Interval=facts[x.a]
        b: Interval=facts[x.b]
        var out: Interval=full
        if(x.op==2){out=Interval{low:sum_max(a.low,b.low),high:sum_max(a.high,b.high),field:0}}
        if(x.op==3){out=Interval{low:distance(a.low,b.high),high:distance(a.high,b.low),field:0}}
        if(x.op==4){out=Interval{low:product_max(a.low,b.low),high:product_max(a.high,b.high),field:0}}
        if(x.op==52){out=Interval{low:smaller(a.low,b.low),high:smaller(a.high,b.high),field:0}}
        if(x.op==53){out=Interval{low:larger(a.low,b.low),high:larger(a.high,b.high),field:0}}
        return intersect(full,out)
    }
    return full
}
// Only the false edge survives an unconditional rejection or return.
// A guard inside a bypassable block must never narrow the enclosing scope.
narrow_guard(code: view []ir.Inst,cmp: ir.Inst,facts: edit []Interval,written: view []bool){
    a: usize=cmp.a
    b: usize=cmp.b
    if(cmp.op<12 || cmp.op>16 || !scalar.unsigned_type(code[a].tag) || code[a].tag>=13){return}
    x: Interval=facts[a]
    y: Interval=facts[b]
    var left: Interval=x
    var right: Interval=y
    if(cmp.op==12){left=intersect(x,y)
right=intersect(y,x)}
    if(cmp.op==15 || cmp.op==16){
        delta: i64=if(cmp.op==16){1}else{0}
        left.high=smaller(x.high,distance(y.high,delta))
        right.low=larger(y.low,sum_max(x.low,delta))
    }
    if(cmp.op==13 || cmp.op==14){
        delta: i64=if(cmp.op==14){1}else{0}
        left.low=larger(x.low,sum_max(y.low,delta))
        right.high=smaller(y.high,distance(x.high,delta))
    }
    if(!written[a]){facts[a]=intersect(x,left)
facts[a].field=x.field}
    if(!written[b]){facts[b]=intersect(y,right)
facts[b].field=y.field}
}
width_bound(facts: view []Interval,lo: usize,hi: usize,n: usize) -> i64{
    return distance(smaller(cells.size(n),facts[hi].high),facts[lo].low)
}
struct Split { stop: usize
 cap: usize }
infer(code: view []ir.Inst,constants: view []i64,start: usize,end: usize,n: usize,facts: edit []Interval,written: edit []bool) -> Split{
    var pc: usize=start
    for(pc<end){
        x: ir.Inst=code[pc]
        if(x.op==18 && x.a>=start){written[x.a]=true}
        pc+=1
    }
    var split: Split=Split{stop:0,cap:n}
    var barrier: usize=start
    pc=start
    for(pc<end){
        x: ir.Inst=code[pc]
        var v: Interval=domain(x.tag)
        if(!written[pc]){
            if(x.op==0){v=facts[pc]}
            else{v=derive(code,constants,pc,n,facts)}
            if(x.op==17 || x.op==26){
                v.field=facts[x.a].field
                if(x.op==26 && scalar.unsigned_type(x.tag) && !scalar.unsigned_type(code[x.a].tag) && v.field!=0){
                    // Successful signed-to-unsigned conversions exclude negatives.
                    v=intersect(v,facts[x.a])
v.field=facts[x.a].field
                }
            }
            if(scalar.unsigned_type(x.tag) && ir.binary_numeric(x.op)){
                left: usize=facts[x.a].field
                right: usize=facts[x.b].field
                if(left==right || right==0){v.field=left}
                else if(left==0){v.field=right}
            }
            // Snapshot moves here. Later guards may not constrain earlier calls.
            if(x.op==18 && x.a<start){v=facts[x.b]}
            if(x.op==30 || (ir.wire(x.op) && code[x.a].op==54)){
                var j: usize=pc
                for(j>start){
                    j-=1
                    if(equivalent(x,code[j])){v=intersect(v,facts[j])
break}
                }
            }
        }
        if(x.op==58){v.high=width_bound(facts,x.a,x.b,n)}
        // Save the initial cursor separately. Loop-carried registers must
        // keep their full domain for expressions in the body.
        if(x.op==19 && x.a<pc && x.b!=4){
            cmp: ir.Inst=code[x.a]
            cursor: ir.Inst=code[cmp.a]
            lo: i64=if(cursor.op==17){facts[cursor.a].low}else{0}
            hi: i64=if(x.b==1){facts[cmp.b].high}else{smaller(cells.size(n),facts[cmp.b].high)}
            v.field=facts[cmp.b].field
            v.high=if(x.b==3){cells.div(distance(hi,lo),constants[code[pc].slot as usize])}else{distance(hi,lo)}
        }
        facts[pc]=v
        if(ir.branch(x.op)){
            if(pc>=barrier && x.op==20 && x.a+1==pc && x.b<=end &&
               ((x.b==pc+2 && (ir.terminal(code[pc+1].op))) ||
                (x.b==pc+3 && code[pc+1].op==1 && code[pc+2].op==8))){
                cmp: ir.Inst=code[x.a]
                narrow_guard(code,cmp,facts,written)
                if(cmp.op>=12 && cmp.op<=16){
                    if(code[cmp.a].op==30 && cells.less(facts[cmp.a].high,cells.size(split.cap))){
                        split=Split{stop:x.b,cap:cells.bounded(facts[cmp.a].high)}
                    }
                    if(code[cmp.b].op==30 && cells.less(facts[cmp.b].high,cells.size(split.cap))){
                        split=Split{stop:x.b,cap:cells.bounded(facts[cmp.b].high)}
                    }
                }
            }
            barrier=max_size(barrier,x.b)
        }
        if(x.op==19 && x.a>pc){barrier=max_size(barrier,x.a)}
        pc+=1
    }
    return split
}
iterations(code: view []ir.Inst,constants: view []i64,pc: usize,facts: view []Interval) -> usize{
    if(code[pc].b==4){return cells.bounded(constants[code[pc].slot as usize])+1}
    count: i64=facts[pc].high
    if(count==top()){return ir.unknown_bound()}
    return cells.bounded(smaller(count,cells.size(ir.over_budget())))
}
// One local summary per PC. Loop costs include nested work, so these
// explanations are not additive. A zero-length buffer requests totals only.
node_words() -> usize{return 4}
extra_words() -> usize{return 130}
explain(trace: edit []usize,pc: usize,kind: usize,at: usize,count: usize,cost: usize,field: usize,path: view []usize,slots: usize){
    if(trace.len==0){return}
    i: usize=pc*node_words()
    if(trace[i]!=0 && trace[i+3]>cost){return}
    if(trace.len>slots*node_words()){
        j: usize=slots*node_words()+pc*extra_words()
        trace[j]=field
trace[j+1]=path.len
        var k: usize=0
        for(k<path.len){trace[j+2+k]=path[k]
k+=1}
    }
    trace[i]=kind
trace[i+1]=at
trace[i+2]=count
trace[i+3]=cost
}
region_cost(code: view []ir.Inst,constants: view []i64,sites: view []usize,start: usize,end: usize,facts: view []Interval,
    suffix: edit []usize,trace: edit []usize,path: view []usize,depth: usize) -> usize{
    if(depth>32){return ir.unknown_bound()}
    var pc: usize=end
    var total: usize=0
    for(pc>start){
        pc-=1
        ins: ir.Inst=code[pc]
        if(ins.op==19 && ins.a<pc){
            if(ins.a<start){return ir.unknown_bound()}
            body: usize=region_cost(code,constants,sites,ins.a,pc,facts,suffix,trace,path,depth+1)
            count: usize=iterations(code,constants,pc,facts)
            work: usize=times_cost(count,plus_cost(body,1))
            cost: usize=plus_cost(work,if(ins.b==4){0}else{2})
            explain(trace,pc,ins.b,sites[pc],count,cost,facts[pc].field,path,code.len)
            total=plus_cost(total,cost)
            pc=ins.a
        }else{
            if(ir.terminal(ins.op)){total=0}
            if(ins.op==19){total=if(ins.a>=end){0}else{suffix[ins.a]}}
            if(ir.branch(ins.op) && ins.b<end){total=max_size(total,suffix[ins.b])}
            var local_cost: usize=ins.price as usize
            if(ins.op==9){
                local_cost=plus_cost(local_cost,cells.bounded(facts[pc].high))
                discard explain(trace,pc,6,sites[pc],1,local_cost,0,path,code.len)
            }
            if(ir.reduction(ins.op)){
                bytes: usize=cells.bounded(facts[ins.a].high)
                local_cost=plus_cost(local_cost,bytes)
                discard explain(trace,pc,5,sites[pc],bytes,local_cost,0,path,code.len)
            }
            total=plus_cost(total,local_cost)
        }
        suffix[pc]=total
    }
    return total
}
struct Proof { bound: usize
 ranges: usize
 slices: usize
 records: usize
 bounded: usize
 reductions: usize
 masks: usize
 fields: usize
 admission: usize
 cap: usize
 continuation: usize
 early: usize }
// One last argument vector per helper. The call graph is acyclic and
// each active function owns disjoint PC ranges. Bound repeated work even
// for a DAG with exponentially many distinct paths.
struct Cache {
    key: [4096]Interval
 generic: [128]usize
 last: [128]usize
    path: [128]usize
 visits: usize
 work: usize
 fallbacks: usize
}
specialize(code: view []ir.Inst,constants: view []i64,sites: view []usize,functions: view []ir.Function,
    f: usize,caller: usize,depth: usize,n: usize,facts: edit []Interval,written: edit []bool,
    suffix: edit []usize,trace: edit []usize,cache: edit Cache,out: edit Proof) -> usize{
    fun: ir.Function=functions[f]
    entry: bool=f+1==functions.len
    end: usize=if(entry){code.len}else{functions[f+1].start}
    if(!entry){
        var hit: bool=cache.last[f]!=0
        var j: usize=0
        for(j<fun.count){
            arg: Interval=facts[caller-fun.count+j]
            key: Interval=cache.key[fun.start+j]
            if(arg.low!=key.low || arg.high!=key.high || arg.field!=key.field){hit=false}
            j+=1
        }
        if(hit){return cache.last[f]}
        if(cache.visits>=256 || cache.work+end-fun.start>32768){
            cache.fallbacks+=1
            return cache.generic[f]
        }
        cache.visits+=1
cache.work+=end-fun.start
        j=0
        for(j<fun.count){
            arg: Interval=facts[caller-fun.count+j]
            cache.key[fun.start+j]=arg
            facts[fun.start+j]=arg
            j+=1
        }
        if(cache.last[f]==0 && trace.len!=0){
            j=fun.start
            for(j<end){trace[j*node_words()]=0
j+=1}
        }
    }
    split: Split=infer(code,constants,fun.start,end,n,facts,written)
    var pc: usize=fun.start+fun.count
    for(pc<end){
        if(code[pc].op==9){
            cache.path[depth]=sites[pc]
            child: usize=specialize(code,constants,sites,functions,code[pc].a,pc,depth+1,n,facts,written,suffix,trace,cache,out)
            facts[pc].high=cells.size(child)
        }
        pc+=1
    }
    if(entry && split.stop!=0){
        out.cap=split.cap
        prefix: usize=region_cost(code,constants,sites,fun.start+fun.count,split.stop,facts,suffix,trace,view cache.path[..depth],0)
        out.early=plus_cost(out.admission,prefix)
    }
    cost: usize=region_cost(code,constants,sites,fun.start+fun.count,end,facts,suffix,trace,view cache.path[..depth],0)
    cache.last[f]=cost
    return cost
}
export analyze(packed: view []ir.Encoded,constants: view []i64,sites: view []usize,functions: view []ir.Function,n: usize,trace: edit []usize,bounds: view []i64) -> [14]usize{
    var logical: [4096]ir.Inst=[ir.instruction() repeat 4096]
    var pc: usize=0
    for(pc<packed.len){
        logical[pc]=ir.logical(packed[pc])
        pc+=1
    }
    return analyze_logical(view logical[..packed.len],constants,sites,functions,n,trace,bounds)
}
analyze_logical(code: view []ir.Inst,constants: view []i64,sites: view []usize,functions: view []ir.Function,n: usize,trace: edit []usize,bounds: view []i64) -> [14]usize{
    unknown: Interval=domain(0)
    var facts: [4096]Interval=[unknown repeat 4096]
    var written: [4096]bool=[false repeat 4096]
    var suffix: [4096]usize=[0 repeat 4096]
    entry: ir.Function=functions[(functions.len-1)]
    binary: bool=ir.takes_bytes(entry,code[entry.start].tag)
    admission: usize=ir.admission_cost(binary,entry.count,n)
    var out: Proof=Proof{bound:0,ranges:0,slices:0,records:0,bounded:0,reductions:0,masks:0,fields:0,admission:admission,cap:n,continuation:0,early:0}
    var cache: Cache=Cache{key:[unknown repeat 4096],generic:[0 repeat 128],last:[0 repeat 128],path:[0 repeat 128],visits:0,work:0,fallbacks:0}
    // Analysis v2 includes uncalled functions. V3 traces only contexts
    // visited from the rule, so unused loops cannot appear as root causes.
    var f: usize=0
    for(f<functions.len){
        fun: ir.Function=functions[f]
        var j: usize=0
        for(j<fun.count){
            pos: usize=fun.start+j
            var arg: Interval=domain(code[pos].tag)
            if(f+1==functions.len && !binary){
                arg.field=j+1
                if(bounds.len!=0 && bounds[j*3]!=0){
                    arg.low=bounds[j*3+1]
arg.high=bounds[j*3+2]
                }
            }
            facts[pos]=arg
            j+=1
        }
        if(f+1<functions.len){
            end: usize=functions[f+1].start
            discard infer(code,constants,fun.start,end,n,edit  facts[..],edit  written[..])
            j=fun.start+fun.count
            for(j<end){
                if(code[j].op==9){facts[j].high=cells.size(cache.generic[code[j].a])}
                j+=1
            }
            generic: usize=region_cost(code,constants,sites,fun.start+fun.count,end,view facts[..],edit  suffix[..],trace,view cache.path[..0],0)
            cache.generic[f]=generic
        }
        f+=1
    }
    if(trace.len>node_words()*code.len){
        var pos: usize=0
        for(pos<code.len){trace[pos*node_words()]=0
pos+=1}
    }
    cost: usize=specialize(code,constants,sites,functions,functions.len-1,0,0,n,edit  facts[..],edit  written[..],edit  suffix[..],trace,edit  cache,edit  out)
    entry_fee: usize=ir.admission_cost(binary,entry.count,out.cap)
    out.continuation=plus_cost(entry_fee,cost)
    out.bound=max_size(out.early,out.continuation)
    var i: usize=0
    for(i<code.len){
        ins: ir.Inst=code[i]
        if(ins.op==19 && ins.a<i){
            if(ins.b==1){out.ranges+=1}
            if(ins.b==2){out.slices+=1}
            if(ins.b==3){out.records+=1}
            if(ins.b==4){out.bounded+=1}
        }
        if(ir.reduction(ins.op)){
            out.reductions+=1
            if(ir.mask(ins.op) || ir.field_search(ins.op)){out.masks+=1}
            if(ins.op==67 || ins.op==68){out.fields+=1}
        }
        i+=1
    }
    // Public proof counters followed by the four admission path bounds.
    var words: [14]usize=[0 repeat 14]
    words[12]=cache.visits
words[13]=cache.fallbacks
    words[0]=out.bound
words[1]=out.ranges
words[2]=out.slices
words[3]=out.records
    words[4]=out.bounded
words[5]=out.reductions
words[6]=out.masks
words[7]=out.fields
    words[8]=out.admission
words[9]=out.cap
words[10]=out.continuation
words[11]=out.early
    return words
}
