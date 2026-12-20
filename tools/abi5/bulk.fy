module bulk;

import ir as ir;
import cells as cells;
import errors as errors;

unsafe extern C fn u32 bc5_width();
unsafe extern C fn u32 bc5_expired(i64 until);
unsafe extern C fn u32 bc5_stopped();
@ffi_borrow(data)
unsafe extern C fn i64 bc5_lane16(ptr u8 data,usize pos,usize mode,usize arg);
@ffi_borrow(data)
unsafe extern C fn i64 bc5_lane32(ptr u8 data,usize pos,usize mode,usize arg);

// Codec modes: sum, minimum, maximum, byte mask, pair mask,
// paired byte sums in two- or four-byte words, and byte match count.
fn i64 lane(ptr u8 data,usize pos,usize width,usize mode,usize arg){
    if(width==32){return unsafe{bc5_lane32(data,pos,mode,arg)};}
    return unsafe{bc5_lane16(data,pos,mode,arg)};
}
pub fn usize width(usize requested,usize n){
    if(n<16 || requested==1){return 1;}
    let u32 available=unsafe{bc5_width()};
    if(available==1){return 1;}
    if(n>=32 && requested!=16 && available==32){return 32;}
    return 16;
}
// 60 sum, 61 min, 62 max, 63 count, 64 find, 65 all_equal,
// 66 equal, 67/68 unsigned 16-bit field sum (LE/BE).
pub fn i64 reduce(ptr u8 data,usize length,usize start,usize n,u8 op,usize arg,usize requested,i64 until){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize w=width(requested,n);
    let bool projected=op==67 || op==68;
    let usize stride=if(projected){ir::projection_stride(arg)}else{1};
    let usize field=ir::projection_offset(arg);
    var i64 acc=if(op==61){255}else if(op==64){cells::size(n)}else if(op==65 || ir::span_pair(op)){1}else{0};
    var usize i=0;
    while(i<n){
        if(i%256==0 && (unsafe{bc5_expired(until)}!=0 || unsafe{bc5_stopped()}!=0)){return -1;}
        let usize pos=start+i;
        if(w>1 && n-i>=w){
            if(op==60){acc+=lane(data,pos,w,0,0);}
            else if(ir::extrema(op)){
                let i64 v=lane(data,pos,w,if(op==61){1}else{2},0);
                if((op==61 && v<acc) || (op==62 && v>acc)){acc=v;}
            }else if(op==63){acc+=lane(data,pos,w,7,arg);}
            else if(projected){
                let usize mode=if(stride==2){5}else{6};
                let u32 sums=cells::low(lane(data,pos,w,mode,field));
                let i64 a=cells::widen(sums&65535);
                let i64 b=cells::widen(sums>>16);
                acc+=if(op==67){a+256*b}else{256*a+b};
            }else{
                var u32 mask=cells::low(if(ir::span_pair(op)){lane(data,pos,w,4,arg+i)}else{lane(data,pos,w,3,arg)});
                if(op==64){
                    if(mask!=0){
                        var usize j=0;
                        while((mask&1)==0){j+=1;mask>>=1;}
                        return cells::size(i+j);
                    }
                }else if(mask!=if(w==32){4294967295}else{65535}){return 0;}
            }
            i+=w;
        }else{
            let i64 x=(src[pos] as i64);
            if(op==60){acc+=x;}
            else if(op==61 && x<acc){acc=x;}
            else if(op==62 && x>acc){acc=x;}
            else if(op==63 && x==cells::size(arg)){acc+=1;}
            else if(op==64 && x==cells::size(arg)){return cells::size(i);}
            else if(op==65 && x!=cells::size(arg)){return 0;}
            else if(ir::span_pair(op) && x!=(src[arg+i] as i64)){return 0;}
            else if(projected){
                let i64 a=(src[pos+field] as i64);
                let i64 b=(src[pos+field+1] as i64);
                acc+=if(op==67){a+256*b}else{256*a+b};
            }
            i+=stride;
        }
    }
    return acc;
}

// A signed field may legitimately equal -1, so cancellation cannot use
// the byte reducer's all-ones sentinel. The 1 MiB input cap bounds every
// sum to less than 2^51 even with unsigned 32-bit payloads.
pub fn Result<i64,errors::Error> fields(ptr u8 data,usize length,usize start,usize n,u8 op,usize word,i64 needle,usize requested,i64 until){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize stride=ir::projection_stride(word);
    let usize offset=ir::projection_offset(word);
    let usize size=ir::projection_width(word);
    let usize tag=ir::projection_tag(word);
    let bool signed=tag==1 || tag==3 || tag==4;
    let bool big=(word&1)!=0;
    let bool sum=op==67 || op==68;
    if(sum && tag==5 && (stride==2 || stride==4)){
        let i64 total=reduce(data,length,start,n,op,word,requested,until);
        if(total==-1){return .err(errors::make(30,0));}
        return .ok(total);
    }
    if(stride==1 && ir::field_search(op)){
        let usize key=(cells::low(needle)&255) as usize;
        let i64 result=reduce(data,length,start,n,if(op==71){63}else{64},key,requested,until);
        if(result==-1){return .err(errors::make(30,0));}
        return .ok(result);
    }
    let i64 sign=if(size==4){2147483648}else if(size==2){32768}else{128};
    let bool spaced=sum && stride==8 && tag==1 && !big;
    let usize w=if(spaced || (sum && size==stride)){width(requested,n)}else{1};
    let usize mode=if(spaced){9}else if(size==1 && !signed){0}else{8};
    let usize format=if(spaced){offset}else{size+if(signed){8}else{0}+if(big){16}else{0}};
    let i64 bias=if(signed && w>1){sign*cells::size(w/stride)}else{0};
    var usize i=0;
    var usize poll=0;
    var i64 acc=0;
    while(i<n){
        if(i>=poll){
            if(unsafe{bc5_expired(until)}!=0 || unsafe{bc5_stopped()}!=0){return .err(errors::make(30,0));}
            poll=i+256-256%stride;
        }
        if(w>1 && n-i>=w){
            let i64 part=lane(data,start+i,w,mode,format);
            acc+=part-bias;
            i+=w;
        }else{
            let usize pos=start+i+offset;
            var u32 raw=0;
            var usize j=0;
            while(j<size){
                let usize k=if(big){j}else{size-1-j};
                raw=(raw<<8)|(src[pos+k] as u32);
                j+=1;
            }
            let i64 value=cells::extend(cells::widen(raw),8*size,signed);
            if(sum){acc+=value;}
            else if(op==69 && (i==0 || value<acc)){acc=value;}
            else if(op==70 && (i==0 || value>acc)){acc=value;}
            else if(op==71 && value==needle){acc+=1;}
            else if(op==72 && value==needle){return cells::pack(i/stride,0);}
            i+=stride;
        }
    }
    if(op==72){return cells::pack(n/stride,0);}
    return .ok(acc);
}
