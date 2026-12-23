use errors as errors

extern C bc5_cell_low(value: i64) -> u32
extern C bc5_cell_high(value: i64) -> u32
extern C bc5_cell_from_words(low: u32,high: u32) -> i64
extern C bc5_bounded_word(value: usize) -> u32

export low(value: i64) -> u32{return unsafe{bc5_cell_low(value)}}
export high(value: i64) -> u32{return unsafe{bc5_cell_high(value)}}
export word(value: usize) -> u32{return unsafe{bc5_bounded_word(value)}}

extern C bc5_add(a: i64,b: i64) -> i64
extern C bc5_sub(a: i64,b: i64) -> i64
extern C bc5_mul(a: i64,b: i64) -> i64
extern C bc5_div(a: i64,b: i64) -> i64
extern C bc5_rem(a: i64,b: i64) -> i64
extern C bc5_extend(x: i64,width: u32,sign: u32) -> i64

export add(a: i64,b: i64) -> i64{return unsafe{bc5_add(a,b)}}
export sub(a: i64,b: i64) -> i64{return unsafe{bc5_sub(a,b)}}
export mul(a: i64,b: i64) -> i64{return unsafe{bc5_mul(a,b)}}
export div(a: i64,b: i64) -> i64{return unsafe{bc5_div(a,b)}}
export rem(a: i64,b: i64) -> i64{return unsafe{bc5_rem(a,b)}}
export extend(x: i64,width: usize,sign: bool) -> i64{
    return unsafe{bc5_extend(x,word(width),if(sign){1}else{0})}
}
export less(a: i64,b: i64) -> bool{
    return if((a<0)!=(b<0)){a>=0}else{a<b}
}
export widen(n: u32) -> i64{return unsafe{bc5_cell_from_words(n,0)}}
export size(n: usize) -> i64{return widen(word(n))}
// All legal offsets, counts and packed descriptors fit one word. Preserve
// the caller's own limit diagnostic for an out-of-domain guest index.
export bounded(x: i64) -> usize{
    return if(high(x)!=0){4294967295}else{low(x) as usize}
}
export pack(value: usize,offset: usize) -> result[i64, errors.Error]{
    discard offset
    return .ok(size(value))
}
export unpack(value: i64,offset: usize) -> result[usize, errors.Error]{
    discard offset
    return .ok(bounded(value))
}
export decimal(x: i64,part: usize,at: usize) -> result[i64, errors.Error]{
    if(x<0 || x>1844674407370955161 || (x==1844674407370955161 && part>5)){
        return .err(errors.make(3,at))
    }
    return .ok(add(mul(x,10),size(part)))
}
