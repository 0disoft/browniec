module sdk_contract;

import ir as ir;
import errors as errors;
import catalog_digest as sha;

// Fuel 3: a block boundary plus its operations. Calls reserve a frame,
// division and remainder include the checked arithmetic surcharge.
pub fn usize debit(ref ir::Program p,usize start,usize count){
    var usize units=1;
    var usize i=0;
    while(i<count){
        let u8 op=p.code[(start+i)*8];
        units+=if(op==9){8}else if(op==5 || op==6){4}else{1};
        i+=1;
    }
    return units;
}

// Charge input admission by started 32-byte spans. The verified byte
// operations still charge their individual access and lifetime costs.
pub fn usize input_cost(usize n){return (n+31)/32;}
pub fn usize entry(){return 2;}

// The inner artifact already binds source framing, entry, type and length.
pub fn Result<u8[64],errors::Error> identity(u8[64] artifact){
    let ref u8[] prefix=b"brownie.deployment/3|typed/1|pure|fuel/3|";
    var u8[128] buffer=[0;128];
    var usize i=0;
    while(i<prefix.len){buffer[i]=prefix[i];i+=1;}
    while(i<prefix.len+64){buffer[i]=artifact[i-prefix.len];i+=1;}
    return switch(sha::digest(ref buffer[..i])){
        case .ok(v):{.ok(sha::hexadecimal(v))}
        case .err(_):{.err(errors::absent(5,0))}
    };
}
