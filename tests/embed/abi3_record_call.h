#ifndef BC3_TEST_RECORD_CALL_H
#define BC3_TEST_RECORD_CALL_H

/* The empty path must return the seed and resume the caller. */
#define BC3_RECORD_HELPER "module main;" BC3_ACCUMULATE
#define BC3_ACCUMULATE \
    "fn i32 accumulate(ref u8[] x,usize n){" \
    "var usize pos=1;var u8 prev=0;var i32 s=7;" \
    "for(var usize i=0;i<n;i=i+1){let u8 k=x[pos];if(k<=prev){return -4;}" \
    "let i32 q=x[pos+1] as i32;if(q==0){return -5;}" \
    "let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);" \
    "s=s+q*w;prev=k;pos=pos+4;}return s;}"

/* The caller uses the forwarded scalar after a nested checksum call. */
#define BC3_VALID \
    "fn bool valid(ref u8[] x,usize end){var i32 s=7;" \
    "for(var usize i=0;i<end;i=i+1){s=s+(x[i] as i32);}" \
    "return s%17==(x[end] as i32);}"
#define BC3_CHECKSUM_HELPERS "module main;" BC3_VALID \
    "fn i32 get(ref u8[] x,usize n){return x[n] as i32;}" \
    "fn i32 check(ref u8[] x,usize n){if(!valid(ref x,n)){return -9;}" \
    "return get(ref x,n);}"

/* Use a different checksum, seed and record start from the SDK packet. */
#define BC3_LINKED_RULE "module main;" BC3_VALID BC3_ACCUMULATE \
    "fn i32 parse(ref u8[] x){let usize n=x.len;" \
    "if(n>17){return -6;}if(n<5){return -7;}" \
    "if(x[0]!=17||x[1]!=23||x[2]!=1){return -8;}" \
    "let usize k=x[3] as usize;if(k>3||n!=5+4*k){return -9;}" \
    "if(!valid(ref x,n-1)){return -10;}return accumulate(ref x,k);}" \
    "pub fn i32 evaluate(ref u8[] x){return parse(ref x);}"

#endif
