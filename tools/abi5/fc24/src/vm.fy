use ir as ir
use scalar as scalar
use numeric as numeric
use cells as cells
use bulk as bulk

extern C bc5_expired(until: i64) -> u32
extern C bc5_stopped() -> u32

export execute(code: view []ir.Encoded,constants: view []i64,sites: view []usize,functions: view []ir.Function,data: *const u8,length: usize,fuel: usize,until: i64,mode: usize,invalid: usize,
    r: edit []i64,base: edit []usize,lengths: edit []usize,present: edit []u8,stack: edit []usize) -> [6]u32{
    input: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    entry: ir.Function=functions[(functions.len-1)]
    var depth: usize=0
    binary: bool=ir.takes_bytes(entry,code[entry.start].tag)
    if(!binary && length!=entry.count*8){return ir.event(0,0,0,10,0)}
    var used: usize=ir.admission_cost(binary,entry.count,length)
    if(used>fuel){return ir.event(0,0,0,8,0)}
    if(invalid!=0){return ir.event(0,0,0,10,invalid-1)}
    var pc: usize=entry.start+entry.count
    var ticks: usize=0
    for(pc<code.len){
        ins: ir.Encoded=code[pc]
        op: u8=ins.op
        if(ticks%16==0 && (unsafe{bc5_expired(until)}!=0 || unsafe{bc5_stopped()}!=0)){return ir.event(0,used,sites[pc],30,0)}
        ticks+=1
        price: usize=ins.price as usize
        if(fuel-used<price){return ir.event(0,used,sites[pc],8,0)}
        used+=price
        dst: usize=ir.destination(ins)
        a: usize=ins.a as usize
        b: usize=ins.b as usize
        if(op==1){r[dst]=constants[ir.constant_slot(ins) as usize]}
        else if(op==8 || (ins.pair==8 && ticks%16!=0 && used<fuel)){
            // A scalar copy immediately returned has no live destination.
            if(op!=8){used+=1
ticks+=1}
            result: i64=r[a]
            if(depth==0){return ir.event(result,used,0,0,0)}
            depth-=1
            pc=stack[depth]
            target: usize=ir.destination(code[pc])
            r[target]=result
            if(code[pc].tag>=16){flag: u8=present[a]
present[target]=flag}
        }else if(op==9){
            if(depth>=stack.len){return ir.event(0,used,sites[pc],4,0)}
            stack[depth]=pc
            depth+=1
            pc=functions[a].start+functions[a].count
            continue
        }else if(op==17){x: i64=r[a]
r[dst]=x
if(ins.tag>=16){flag: u8=present[a]
present[dst]=flag}}
        else if(op==18){
            if(scalar.view(code[ins.logical_a as usize].tag)){
                origin: usize=base[b]
n: usize=lengths[b]
                base[a]=origin
lengths[a]=n
            }else{
                x: i64=r[b]
r[a]=x
                if(code[ins.logical_a as usize].tag>=16){flag: u8=present[b]
present[a]=flag}
            }
        }
        else if(op==19){pc=a
continue}
        else if(ir.branch(op)){
            if((r[a]==0)==(op==20)){pc=b
continue}
        }else if(op==26){
            x: i64=r[a]
            sign: bool=scalar.unsigned_type(code[ins.logical_a as usize].tag)!=scalar.unsigned_type(ins.tag)
            if((x<0 && sign) || !scalar.fits(x,ins.tag)){return ir.event(0,used,sites[pc],6,0)}
            r[dst]=x
        }else if(op==30){
            r[dst]=switch(cells.pack(length,0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],4,0)}}
        }else if(op==31){
            index: usize=switch(cells.unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],14,0)}}
            if(index>=length){return ir.event(0,used,sites[pc],14,0)}
            r[dst]=input[index] as i64
        }else if(op==58){
            lo: usize=switch(cells.unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],14,0)}}
            hi: usize=switch(cells.unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],14,0)}}
            if(hi<lo || hi>length){return ir.event(0,used,sites[pc],14,0)}
            base[dst]=lo
lengths[dst]=hi-lo
        }else if(ir.reduction(op)){
            n: usize=lengths[a]
            var word: usize=b
            var needle: i64=0
            if(ir.field_search(op)){
                word=switch(cells.unpack(constants[ir.constant_slot(ins) as usize],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],5,0)}}
                needle=r[b]
            }
            if(((ir.extrema(op) || op==69 || op==70) && n==0) ||
               (ir.projected(op) && n%ir.projection_stride(word)!=0)){return ir.event(0,used,sites[pc],14,0)}
            if(fuel-used<n){return ir.event(0,used,sites[pc],8,0)}
            used+=n
            if(ir.projected(op)){
                r[dst]=switch(bulk.fields(data,length,base[a],n,op,word,needle,mode,until)){
                    case .ok(v):{v}
                    case .err(e):{return ir.event(0,used,sites[pc],e.kind as usize,0)}
                }
                pc+=1
                continue
            }
            var arg: usize=0
            if(ir.span_pair(op)){arg=base[b]}
            else if(ir.mask(op)){arg=switch(cells.unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],5,0)}}}
            value: i64=if(ir.span_pair(op) && n!=lengths[b]){0}else{bulk.reduce(data,length,base[a],n,op,arg,mode,until)}
            if(value==-1){return ir.event(0,used,sites[pc],30,0)}
            r[dst]=value
        }else if(ir.wire_access(op)){
            pos: usize=switch(cells.unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],14,0)}}
            if(pos>length){return ir.event(0,used,sites[pc],14,0)}
            if(ir.record(op)){
                width: usize=switch(cells.unpack(constants[ir.constant_slot(ins) as usize],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],5,0)}}
                if(op==54){
                    if(width>length-pos){return ir.event(0,used,sites[pc],14,0)}
                    origin: i64=r[a]
r[dst]=origin
                }else{
                    hi: usize=switch(cells.unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],14,0)}}
                    if(hi<pos || hi>length || (hi-pos)%width!=0){return ir.event(0,used,sites[pc],14,0)}
                }
            }else{
                width: usize=scalar.bits(ins.tag)/8
                if(b>length-pos || width>length-pos-b){return ir.event(0,used,sites[pc],14,0)}
                start: usize=pos+b
                var raw: i64=0
                var j: usize=0
                for(j<width){
                    offset: usize=if(op==55){j}else{width-1-j}
                    raw=cells.add(cells.mul(raw,256),input[start+offset] as i64)
                    j+=1
                }
                r[dst]=cells.extend(raw,width*8,!scalar.unsigned_type(ins.tag))
            }
        }else if(op==32){
            if(r[a]>=constants[ir.constant_slot(ins) as usize]){return ir.event(0,used,sites[pc],41,0)}
        }else if(op==33){return ir.event(0,used,a,40,b-a)}
        else if(op==42){
            base[dst]=ir.destination(code[pc+1])
            lengths[dst]=a
        }else if(ir.indexed(op)){
            index: usize=switch(cells.unpack(r[b],sites[pc])){case .ok(v):{v}case .err(_):{4096}}
            if(index>=lengths[a]){return ir.event(0,used,sites[pc],14,0)}
            pos: usize=base[a]+index
            if(op==43){v: i64=r[pos]
r[dst]=v}
            else{
                source: usize=switch(cells.unpack(constants[ir.constant_slot(ins) as usize],0)){case .ok(v):{v}case .err(_):{4096}}
                if(source>=code.len){return ir.event(0,used,sites[pc],5,0)}
                v: i64=r[ir.destination(code[source])]
r[pos]=v
            }
        }else if(op==45){
            lo: usize=b/8192
            hi: usize=if(b%8192==4096){lengths[a]}else{b%8192}
            if(hi>lengths[a]){return ir.event(0,used,sites[pc],14,0)}
            origin: usize=base[a]+lo
            base[dst]=origin
            lengths[dst]=hi-lo
        }else if(op==46){
            r[dst]=switch(cells.pack(lengths[a],0)){case .ok(x):{x}case .err(_):{return ir.event(0,used,sites[pc],5,0)}}
        }
        else if(op==34 || op==35){
            payload: i64=if(b==0){0}else{r[a]}
            r[dst]=payload
            present[dst]=if(op==34){1}else{0}
        }else if(op==36){r[dst]=if(present[a]!=0){1}else{0}}
        else if(op==37){payload: i64=r[a]
r[dst]=payload}
        else if(ir.unary(op) || ir.binary_numeric(op)){
            value: i64=switch(numeric.calc(op,r[a],r[b],code[ins.logical_a as usize].tag,sites[pc])){
                case .ok(v):{v}case .err(e):{return ir.event(0,used,e.offset,e.kind as usize,0)}
            }
            r[dst]=value
            if(ins.pair>=20 && ticks%16!=0 && used<fuel){
                used+=1
ticks+=1
                pc+=1
                if((value==0)==(ins.pair==20)){pc=code[pc].b as usize
continue}
            }
        }else{return ir.event(0,used,sites[pc],5,0)}
        pc+=1
    }
    return ir.event(0,used,0,5,0)
}
