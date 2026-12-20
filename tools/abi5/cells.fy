module cells;

import errors as errors;

unsafe extern C fn u32 bc5_cell_low(i64 value);
unsafe extern C fn u32 bc5_cell_high(i64 value);
unsafe extern C fn i64 bc5_cell_from_words(u32 low,u32 high);
unsafe extern C fn u32 bc5_bounded_word(usize value);

pub fn u32 low(i64 value){return unsafe{bc5_cell_low(value)};}
pub fn u32 high(i64 value){return unsafe{bc5_cell_high(value)};}
pub fn u32 word(usize value){return unsafe{bc5_bounded_word(value)};}

unsafe extern C fn i64 bc5_add(i64 a,i64 b);
unsafe extern C fn i64 bc5_sub(i64 a,i64 b);
unsafe extern C fn i64 bc5_mul(i64 a,i64 b);
unsafe extern C fn i64 bc5_div(i64 a,i64 b);
unsafe extern C fn i64 bc5_rem(i64 a,i64 b);
unsafe extern C fn i64 bc5_extend(i64 x,u32 width,u32 sign);

pub fn i64 add(i64 a,i64 b){return unsafe{bc5_add(a,b)};}
pub fn i64 sub(i64 a,i64 b){return unsafe{bc5_sub(a,b)};}
pub fn i64 mul(i64 a,i64 b){return unsafe{bc5_mul(a,b)};}
pub fn i64 div(i64 a,i64 b){return unsafe{bc5_div(a,b)};}
pub fn i64 rem(i64 a,i64 b){return unsafe{bc5_rem(a,b)};}
pub fn i64 extend(i64 x,usize width,bool sign){
    return unsafe{bc5_extend(x,word(width),if(sign){1}else{0})};
}
pub fn bool less(i64 a,i64 b){
    return if((a<0)!=(b<0)){a>=0}else{a<b};
}
pub fn i64 widen(u32 n){return unsafe{bc5_cell_from_words(n,0)};}
pub fn i64 size(usize n){return widen(word(n));}
// All legal offsets, counts and packed descriptors fit one word. Preserve
// the caller's own limit diagnostic for an out-of-domain guest index.
pub fn usize bounded(i64 x){
    return if(high(x)!=0){4294967295}else{low(x) as usize};
}
pub fn Result<i64,errors::Error> pack(usize value,usize offset){
    discard offset;
    return .ok(size(value));
}
pub fn Result<usize,errors::Error> unpack(i64 value,usize offset){
    discard offset;
    return .ok(bounded(value));
}
pub fn Result<i64,errors::Error> decimal(i64 x,usize part,usize at){
    if(x<0 || x>1844674407370955161 || (x==1844674407370955161 && part>5)){
        return .err(errors::make(3,at));
    }
    return .ok(add(mul(x,10),size(part)));
}
