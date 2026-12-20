module cells;

import errors as errors;

unsafe extern C fn u32 bc5_cell_low(i64 value);
unsafe extern C fn u32 bc5_cell_high(i64 value);
unsafe extern C fn i64 bc5_cell_from_words(u32 low,u32 high);
unsafe extern C fn u32 bc5_bounded_word(usize value);

pub fn u32 low(i64 value){return unsafe{bc5_cell_low(value)};}
pub fn u32 high(i64 value){return unsafe{bc5_cell_high(value)};}
pub fn u32 word(usize value){return unsafe{bc5_bounded_word(value)};}

// Internal arithmetic and packed operands still use the Linux AMD64
// unsigned domain. The event path above never carries a cell through usize.
pub fn Result<i64,errors::Error> pack(usize value,usize offset){
    discard offset;
    let u32 lo=word(value&4294967295);
    let u32 hi=word(value>>32);
    return .ok(unsafe{bc5_cell_from_words(lo,hi)});
}
pub fn Result<usize,errors::Error> unpack(i64 value,usize offset){
    discard offset;
    return .ok(((high(value) as usize)<<32)|(low(value) as usize));
}
