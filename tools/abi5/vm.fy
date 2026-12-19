module vm;

import ir as ir;
import scalar as scalar;
import numeric as numeric;
import cells as cells;
import runtime_clock as clock;
import bulk as bulk;

unsafe extern C fn u32 bc5_stopped();

// The allocator keeps simultaneous functions disjoint. Only the low
// operand halves participate in dispatch. Jumps and sites use logical PCs.
fn usize destination(ir::Inst ins){return (ins.a>>20)&4095;}
pub fn usize[5] execute(ref ir::Inst[] code,ref i64[] constants,ref usize[] sites,ref ir::Function[] functions,ptr u8 data,usize length,usize fuel,usize until,usize mode,
    ref mut i64[] r,ref mut usize[] base,ref mut usize[] lengths,ref mut u8[] present,ref mut usize[] stack){
    let ref u8[] input=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let ir::Function entry=functions[(functions.len-1)];
    var usize depth=0;
    let bool binary=ir::takes_bytes(code,entry);
    if(!binary && length!=entry.count*8){return ir::event(0,0,0,10,0);}
    var usize used=ir::admission_cost(binary,entry.count,length);
    if(used>fuel){return ir::event(0,0,0,8,0);}
    var usize i=0;
    while(!binary && i<entry.count){
        var usize bits=0;
        var usize j=8;
        while(j>0){j-=1;bits=(bits<<8)|(input[i*8+j] as usize);}
        let i64 v=switch(cells::pack(bits,0)){case .ok(x):{x}case .err(_):{return ir::event(0,0,0,10,0);}};
        if(!scalar::fits(v,code[entry.start+i].tag)){return ir::event(0,0,0,10,i);}
        r[destination(code[entry.start+i])]=v;
        i+=1;
    }
    var usize pc=entry.start+entry.count;
    var usize ticks=0;
    while(pc<code.len){
        let ir::Inst ins=code[pc];
        let u8 op=ins.op;
        if(ticks%16==0 && (clock::now()>=until || unsafe{bc5_stopped()}!=0)){return ir::event(0,used,sites[pc],30,0);}
        ticks+=1;
        let usize price=ins.price as usize;
        if(fuel-used<price){return ir::event(0,used,sites[pc],8,0);}
        used+=price;
        let usize dst=destination(ins);
        let usize a=ins.a&1048575;
        let usize b=ins.b&4294967295;
        if(op==1){r[dst]=constants[ins.slot as usize];}
        else if(op==8 || (ins.pair==8 && ticks%16!=0 && used<fuel)){
            // A scalar copy immediately returned has no live destination.
            if(op!=8){used+=1;ticks+=1;}
            let i64 result=r[a];
            if(depth==0){return ir::event(result,used,0,0,0);}
            depth-=1;
            pc=stack[depth];
            let usize target=destination(code[pc]);
            r[target]=result;
            if(code[pc].tag>=16){let u8 flag=present[a];present[target]=flag;}
        }else if(op==9){
            if(depth>=stack.len){return ir::event(0,used,sites[pc],4,0);}
            stack[depth]=pc;
            depth+=1;
            pc=functions[a].start+functions[a].count;
            continue;
        }else if(op==17){let i64 x=r[a];r[dst]=x;if(ins.tag>=16){let u8 flag=present[a];present[dst]=flag;}}
        else if(op==18){
            if(scalar::view(code[ins.a>>32].tag)){
                let usize origin=base[b];let usize n=lengths[b];
                base[a]=origin;lengths[a]=n;
            }else{
                let i64 x=r[b];r[a]=x;
                if(code[ins.a>>32].tag>=16){let u8 flag=present[b];present[a]=flag;}
            }
        }
        else if(op==19){pc=a;continue;}
        else if(ir::branch(op)){
            if((r[a]==0)==(op==20)){pc=b;continue;}
        }else if(op==26){
            let i64 x=r[a];
            let bool sign=scalar::unsigned_type(code[ins.a>>32].tag)!=scalar::unsigned_type(ins.tag);
            if((x<0 && sign) || !scalar::fits(x,ins.tag)){return ir::event(0,used,sites[pc],6,0);}
            r[dst]=x;
        }else if(op==30){
            r[dst]=switch(cells::pack(length,0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],4,0);}};
        }else if(op==31){
            let usize index=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],14,0);}};
            if(index>=length){return ir::event(0,used,sites[pc],14,0);}
            r[dst]=input[index] as i64;
        }else if(op==58){
            let usize lo=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],14,0);}};
            let usize hi=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],14,0);}};
            if(hi<lo || hi>length){return ir::event(0,used,sites[pc],14,0);}
            base[dst]=lo;lengths[dst]=hi-lo;
        }else if(ir::reduction(op)){
            let usize n=lengths[a];
            var usize word=b;
            var i64 needle=0;
            if(ir::field_search(op)){
                word=switch(cells::unpack(constants[ins.slot as usize],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};
                needle=r[b];
            }
            if(((ir::extrema(op) || op==69 || op==70) && n==0) ||
               (ir::projected(op) && n%ir::projection_stride(word)!=0)){return ir::event(0,used,sites[pc],14,0);}
            if(fuel-used<n){return ir::event(0,used,sites[pc],8,0);}
            used+=n;
            if(ir::projected(op)){
                r[dst]=switch(bulk::fields(data,length,base[a],n,op,word,needle,mode,until)){
                    case .ok(v):{v}
                    case .err(e):{return ir::event(0,used,sites[pc],e.kind as usize,0);}
                };
                pc+=1;
                continue;
            }
            var usize arg=0;
            if(ir::span_pair(op)){arg=base[b];}
            else if(ir::mask(op)){arg=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};}
            let usize value=if(ir::span_pair(op) && n!=lengths[b]){0}else{bulk::reduce(data,length,base[a],n,op,arg,mode,until)};
            if(value==18446744073709551615){return ir::event(0,used,sites[pc],30,0);}
            r[dst]=switch(cells::pack(value,0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};
        }else if(ir::wire_access(op)){
            let usize pos=switch(cells::unpack(r[a],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],14,0);}};
            if(pos>length){return ir::event(0,used,sites[pc],14,0);}
            if(ir::record(op)){
                let usize width=switch(cells::unpack(constants[ins.slot as usize],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};
                if(op==54){
                    if(width>length-pos){return ir::event(0,used,sites[pc],14,0);}
                    let i64 origin=r[a];r[dst]=origin;
                }else{
                    let usize hi=switch(cells::unpack(r[b],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],14,0);}};
                    if(hi<pos || hi>length || (hi-pos)%width!=0){return ir::event(0,used,sites[pc],14,0);}
                }
            }else{
                let usize width=scalar::bits(ins.tag)/8;
                if(b>length-pos || width>length-pos-b){return ir::event(0,used,sites[pc],14,0);}
                let usize start=pos+b;
                var usize raw=0;
                var usize j=0;
                while(j<width){
                    let usize offset=if(op==55){j}else{width-1-j};
                    raw=(raw<<8)|(input[start+offset] as usize);
                    j+=1;
                }
                if(!scalar::unsigned_type(ins.tag) && width<8 && (raw>>(width*8-1))!=0){
                    let usize full=18446744073709551615;
                    raw|=full-(full>>(64-width*8));
                }
                r[dst]=switch(cells::pack(raw,0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};
            }
        }else if(op==32){
            if(r[a]>=constants[ins.slot as usize]){return ir::event(0,used,sites[pc],41,0);}
        }else if(op==33){return ir::event(0,used,a,40,b-a);}
        else if(op==42){
            base[dst]=destination(code[pc+1]);
            lengths[dst]=a;
        }else if(ir::indexed(op)){
            let usize index=switch(cells::unpack(r[b],sites[pc])){case .ok(v):{v}case .err(_):{4096}};
            if(index>=lengths[a]){return ir::event(0,used,sites[pc],14,0);}
            let usize pos=base[a]+index;
            if(op==43){let i64 v=r[pos];r[dst]=v;}
            else{
                let usize source=switch(cells::unpack(constants[ins.slot as usize],0)){case .ok(v):{v}case .err(_):{4096}};
                if(source>=code.len){return ir::event(0,used,sites[pc],5,0);}
                let i64 v=r[destination(code[source])];r[pos]=v;
            }
        }else if(op==45){
            let usize lo=b/8192;
            let usize hi=if(b%8192==4096){lengths[a]}else{b%8192};
            if(hi>lengths[a]){return ir::event(0,used,sites[pc],14,0);}
            let usize origin=base[a]+lo;
            base[dst]=origin;
            lengths[dst]=hi-lo;
        }else if(op==46){
            r[dst]=switch(cells::pack(lengths[a],0)){case .ok(x):{x}case .err(_):{return ir::event(0,used,sites[pc],5,0);}};
        }
        else if(op==34 || op==35){
            let i64 payload=if(b==0){0}else{r[a]};
            r[dst]=payload;
            present[dst]=if(op==34){1}else{0};
        }else if(op==36){r[dst]=if(present[a]!=0){1}else{0};}
        else if(op==37){let i64 payload=r[a];r[dst]=payload;}
        else if(ir::unary(op) || ir::binary_numeric(op)){
            let i64 value=switch(numeric::calc(op,r[a],r[b],code[ins.a>>32].tag,sites[pc])){
                case .ok(v):{v}case .err(e):{return ir::event(0,used,e.offset,e.kind as usize,0);}
            };
            r[dst]=value;
            if(ins.pair>=20 && ticks%16!=0 && used<fuel){
                used+=1;ticks+=1;
                pc+=1;
                if((value==0)==(ins.pair==20)){pc=code[pc].b&4294967295;continue;}
            }
        }else{return ir::event(0,used,sites[pc],5,0);}
        pc+=1;
    }
    return ir::event(0,used,0,5,0);
}
