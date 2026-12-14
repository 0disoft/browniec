#ifndef BC3_TEST_RECORD_CALL_H
#define BC3_TEST_RECORD_CALL_H

/* The empty path must return the seed and resume the caller. */
#define BC3_RECORD_HELPER \
    "module main;fn i32 accumulate(ref u8[] x,usize n){" \
    "var usize pos=1;var u8 prev=0;var i32 s=7;" \
    "for(var usize i=0;i<n;i=i+1){let u8 k=x[pos];if(k<=prev){return -4;}" \
    "let i32 q=x[pos+1] as i32;if(q==0){return -5;}" \
    "let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);" \
    "s=s+q*w;prev=k;pos=pos+4;}return s;}"

#endif
