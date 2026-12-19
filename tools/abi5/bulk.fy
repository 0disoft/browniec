module bulk;

import runtime_clock as clock;
import ir as ir;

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
    if(n>=32 && requested!=16 && unsafe{bc5_width()}==32){return 32;}
    return 16;
}
// 60 sum, 61 min, 62 max, 63 count, 64 find, 65 all_equal,
// 66 equal, 67/68 unsigned 16-bit field sum (LE/BE).
pub fn usize reduce(ptr u8 data,usize length,usize start,usize n,u8 op,usize arg,usize requested,usize until){
    let ref u8[] src=unsafe{byte_slice::from_raw_parts(ref length,data,length)};
    let usize w=width(requested,n);
    let bool projected=ir::projected(op);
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
