use ir as ir
use cells as cells
use errors as errors

extern C bc5_width() -> u32
extern C bc5_expired(until: i64) -> u32
extern C bc5_stopped() -> u32
@ffi_borrow(data)
extern C bc5_lane16(data: *const u8,pos: usize,mode: usize,arg: usize) -> i64
@ffi_borrow(data)
extern C bc5_lane32(data: *const u8,pos: usize,mode: usize,arg: usize) -> i64

// Codec modes: sum, minimum, maximum, byte mask, pair mask,
// paired byte sums in two- or four-byte words, and byte match count.
lane(data: *const u8,pos: usize,width: usize,mode: usize,arg: usize) -> i64{
    if(width==32){return unsafe{bc5_lane32(data,pos,mode,arg)}}
    return unsafe{bc5_lane16(data,pos,mode,arg)}
}
export width(requested: usize,n: usize) -> usize{
    if(n<16 || requested==1){return 1}
    available: u32=unsafe{bc5_width()}
    if(available==1){return 1}
    if(n>=32 && requested!=16 && available==32){return 32}
    return 16
}
// 60 sum, 61 min, 62 max, 63 count, 64 find, 65 all_equal,
// 66 equal, 67/68 unsigned 16-bit field sum (LE/BE).
export reduce(data: *const u8,length: usize,start: usize,n: usize,op: u8,arg: usize,requested: usize,until: i64) -> i64{
    src: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    w: usize=width(requested,n)
    projected: bool=op==67 || op==68
    stride: usize=if(projected){ir.projection_stride(arg)}else{1}
    field: usize=ir.projection_offset(arg)
    var acc: i64=if(op==61){255}else if(op==64){cells.size(n)}else if(op==65 || ir.span_pair(op)){1}else{0}
    var i: usize=0
    for(i<n){
        if(i%256==0 && (unsafe{bc5_expired(until)}!=0 || unsafe{bc5_stopped()}!=0)){return -1}
        pos: usize=start+i
        if(w>1 && n-i>=w){
            if(op==60){acc+=lane(data,pos,w,0,0)}
            else if(ir.extrema(op)){
                v: i64=lane(data,pos,w,if(op==61){1}else{2},0)
                if((op==61 && v<acc) || (op==62 && v>acc)){acc=v}
            }else if(op==63){acc+=lane(data,pos,w,7,arg)}
            else if(projected){
                mode: usize=if(stride==2){5}else{6}
                sums: u32=cells.low(lane(data,pos,w,mode,field))
                a: i64=cells.widen(sums&65535)
                b: i64=cells.widen(sums>>16)
                acc+=if(op==67){a+256*b}else{256*a+b}
            }else{
                var mask: u32=cells.low(if(ir.span_pair(op)){lane(data,pos,w,4,arg+i)}else{lane(data,pos,w,3,arg)})
                if(op==64){
                    if(mask!=0){
                        var j: usize=0
                        for((mask&1)==0){j+=1
mask>>=1}
                        return cells.size(i+j)
                    }
                }else if(mask!=if(w==32){4294967295}else{65535}){return 0}
            }
            i+=w
        }else{
            x: i64=(src[pos] as i64)
            if(op==60){acc+=x}
            else if(op==61 && x<acc){acc=x}
            else if(op==62 && x>acc){acc=x}
            else if(op==63 && x==cells.size(arg)){acc+=1}
            else if(op==64 && x==cells.size(arg)){return cells.size(i)}
            else if(op==65 && x!=cells.size(arg)){return 0}
            else if(ir.span_pair(op) && x!=(src[arg+i] as i64)){return 0}
            else if(projected){
                a: i64=(src[pos+field] as i64)
                b: i64=(src[pos+field+1] as i64)
                acc+=if(op==67){a+256*b}else{256*a+b}
            }
            i+=stride
        }
    }
    return acc
}

// A signed field may legitimately equal -1, so cancellation cannot use
// the byte reducer's all-ones sentinel. The 1 MiB input cap bounds every
// sum to less than 2^51 even with unsigned 32-bit payloads.
export fields(data: *const u8,length: usize,start: usize,n: usize,op: u8,word: usize,needle: i64,requested: usize,until: i64) -> result[i64, errors.Error]{
    src: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    stride: usize=ir.projection_stride(word)
    offset: usize=ir.projection_offset(word)
    size: usize=ir.projection_width(word)
    tag: usize=ir.projection_tag(word)
    signed: bool=tag==1 || tag==3 || tag==4
    big: bool=(word&1)!=0
    sum: bool=op==67 || op==68
    if(sum && tag==5 && (stride==2 || stride==4)){
        total: i64=reduce(data,length,start,n,op,word,requested,until)
        if(total==-1){return .err(errors.make(30,0))}
        return .ok(total)
    }
    if(stride==1 && ir.field_search(op)){
        key: usize=(cells.low(needle)&255) as usize
        result: i64=reduce(data,length,start,n,if(op==71){63}else{64},key,requested,until)
        if(result==-1){return .err(errors.make(30,0))}
        return .ok(result)
    }
    sign: i64=if(size==4){2147483648}else if(size==2){32768}else{128}
    spaced: bool=sum && stride==8 && tag==1 && !big
    w: usize=if(spaced || (sum && size==stride)){width(requested,n)}else{1}
    mode: usize=if(spaced){9}else if(size==1 && !signed){0}else{8}
    format: usize=if(spaced){offset}else{size+if(signed){8}else{0}+if(big){16}else{0}}
    bias: i64=if(signed && w>1){sign*cells.size(w/stride)}else{0}
    var i: usize=0
    var poll: usize=0
    var acc: i64=0
    for(i<n){
        if(i>=poll){
            if(unsafe{bc5_expired(until)}!=0 || unsafe{bc5_stopped()}!=0){return .err(errors.make(30,0))}
            poll=i+256-256%stride
        }
        if(w>1 && n-i>=w){
            part: i64=lane(data,start+i,w,mode,format)
            acc+=part-bias
            i+=w
        }else{
            pos: usize=start+i+offset
            var raw: u32=0
            var j: usize=0
            for(j<size){
                k: usize=if(big){j}else{size-1-j}
                raw=(raw<<8)|(src[pos+k] as u32)
                j+=1
            }
            value: i64=cells.extend(cells.widen(raw),8*size,signed)
            if(sum){acc+=value}
            else if(op==69 && (i==0 || value<acc)){acc=value}
            else if(op==70 && (i==0 || value>acc)){acc=value}
            else if(op==71 && value==needle){acc+=1}
            else if(op==72 && value==needle){return cells.pack(i/stride,0)}
            i+=stride
        }
    }
    if(op==72){return cells.pack(n/stride,0)}
    return .ok(acc)
}
