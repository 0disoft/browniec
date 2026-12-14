#ifndef BC3_TEST_HEADER_H
#define BC3_TEST_HEADER_H

/* Independent positions, literals, stride and error arms. Keep length
   and count live after the guards to check the success continuation. */
#define BC3_HEADER_RULE \
    "module main;fn i32 parse(ref u8[] x){let usize n=x.len;" \
    "if(n>17){return -6;}if(n<5){return -7;}" \
    "if(x[1]!=17||x[0]!=23||x[4]!=9){return -8;}" \
    "let usize k=x[2] as usize;if(k>4||n!=5+3*k){return -9;}" \
    "return (x[n-1] as i32)+(x[k] as i32);}" \
    "pub fn i32 evaluate(ref u8[] x){return parse(ref x);}"

#endif
