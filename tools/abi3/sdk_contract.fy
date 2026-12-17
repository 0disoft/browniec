module sdk_contract;

import ir as ir;
import errors as errors;

// ABI 3 charges one unit per original scalar instruction.
pub fn usize debit(ref ir::Program p,usize start,usize count){
    discard p;
    discard start;
    return count;
}
pub fn usize input_cost(usize n){return n;}
pub fn usize entry(){return 0;}
pub fn Result<u8[64],errors::Error> identity(u8[64] artifact){return .ok(artifact);}
