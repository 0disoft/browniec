module bulk;

import runtime_clock as clock;
import ir as ir;
import cells as cells;
import errors as errors;

unsafe extern C fn u32 bc5_width();
unsafe extern C fn u32 bc5_stopped();
@ffi_borrow(data)
unsafe extern C fn usize bc5_lane16(ptr u8 data,usize pos,usize mode,usize arg);
@ffi_borrow(data)
unsafe extern C fn usize bc5_lane32(ptr u8 data,usize pos,usize mode,usize arg);

// Codec modes: sum, minimum, maximum, byte mask, pair mask,
// paired byte sums in two- or four-byte words, and byte match count.
fn usize lane(ptr u8 data,usize pos,usize width,usize mode,usize arg){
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
pub fn usize reduce(ptr u8 data,usize length,usize start,usize n,u8 op,usize arg,usize requested,usize until){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize w=width(requested,n);
    let bool projected=op==67 || op==68;
    let usize stride=if(projected){ir::projection_stride(arg)}else{1};
    let usize field=ir::projection_offset(arg);
    var usize acc=if(op==61){255}else if(op==64){n}else if(op==65 || ir::span_pair(op)){1}else{0};
    var usize i=0;
    while(i<n){
        if(i%256==0 && (clock::now()>=until || unsafe{bc5_stopped()}!=0)){return 18446744073709551615;}
        let usize pos=start+i;
        if(w>1 && n-i>=w){
            if(op==60){acc+=lane(data,pos,w,0,0);}
            else if(ir::extrema(op)){
                let usize v=lane(data,pos,w,if(op==61){1}else{2},0);
                if((op==61 && v<acc) || (op==62 && v>acc)){acc=v;}
            }else if(op==63){acc+=lane(data,pos,w,7,arg);}
            else if(projected){
                let usize mode=if(stride==2){5}else{6};
                let usize sums=lane(data,pos,w,mode,field);
                let usize a=sums&65535;
                let usize b=sums>>16;
                acc+=if(op==67){a+256*b}else{256*a+b};
            }else{
                var usize mask=if(ir::span_pair(op)){lane(data,pos,w,4,arg+i)}else{lane(data,pos,w,3,arg)};
                if(op==64){
                    if(mask!=0){
                        var usize j=0;
                        while((mask&1)==0){j+=1;mask>>=1;}
                        return i+j;
                    }
                }else if(mask!=if(w==32){4294967295}else{65535}){return 0;}
            }
            i+=w;
        }else{
            let usize x=src[pos] as usize;
            if(op==60){acc+=x;}
            else if(op==61 && x<acc){acc=x;}
            else if(op==62 && x>acc){acc=x;}
            else if(op==63 && x==arg){acc+=1;}
            else if(op==64 && x==arg){return i;}
            else if(op==65 && x!=arg){return 0;}
            else if(ir::span_pair(op) && x!=src[arg+i] as usize){return 0;}
            else if(projected){
                let usize a=src[pos+field] as usize;
                let usize b=src[pos+field+1] as usize;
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
pub fn Result<i64,errors::Error> fields(ptr u8 data,usize length,usize start,usize n,u8 op,usize word,i64 needle,usize requested,usize until){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize stride=ir::projection_stride(word);
    let usize offset=ir::projection_offset(word);
    let usize size=ir::projection_width(word);
    let usize tag=ir::projection_tag(word);
    let bool signed=tag==1 || tag==3 || tag==4;
    let bool big=(word&1)!=0;
    let bool sum=op==67 || op==68;
    if(sum && tag==5 && (stride==2 || stride==4)){
        let usize total=reduce(data,length,start,n,op,word,requested,until);
        if(total==18446744073709551615){return .err(errors::make(30,0));}
        return cells::pack(total,0);
    }
    if(stride==1 && ir::field_search(op)){
        let usize key=cells::unpack(needle,0)?&255;
        let usize result=reduce(data,length,start,n,if(op==71){63}else{64},key,requested,until);
        if(result==18446744073709551615){return .err(errors::make(30,0));}
        return cells::pack(result,0);
    }
    let usize sign=1<<(8*size-1);
    let bool spaced=sum && stride==8 && tag==1 && !big;
    let usize w=if(spaced || (sum && size==stride)){width(requested,n)}else{1};
    let usize mode=if(spaced){9}else if(size==1 && !signed){0}else{8};
    let usize format=if(spaced){offset}else{size+if(signed){8}else{0}+if(big){16}else{0}};
    let i64 bias=if(signed && w>1){cells::pack(sign*(w/stride),0)?}else{0};
    var usize i=0;
    var usize poll=0;
    var i64 acc=0;
    while(i<n){
        if(i>=poll){
            if(clock::now()>=until || unsafe{bc5_stopped()}!=0){return .err(errors::make(30,0));}
            poll=i+256-256%stride;
        }
        if(w>1 && n-i>=w){
            let usize part=lane(data,start+i,w,mode,format);
            acc+=cells::pack(part,0)?-bias;
            i+=w;
        }else{
            let usize pos=start+i+offset;
            var usize raw=0;
            var usize j=0;
            while(j<size){
                let usize k=if(big){j}else{size-1-j};
                raw=(raw<<8)|(src[pos+k] as usize);
                j+=1;
            }
            let i64 value=if(signed && raw>=sign){cells::pack(raw,0)?-cells::pack(sign*2,0)?}else{cells::pack(raw,0)?};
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
