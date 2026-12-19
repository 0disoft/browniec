module numeric;

import scalar as scalar;
import arithmetic as math;
import cells as cells;
import errors as errors;

pub fn Result<i64,errors::Error> calc(u8 op,i64 a,i64 b,u8 t,usize at){
    if(op==52 || op==53){
        let bool less=if(scalar::unsigned_type(t)){cells::unpack(a,at)?<cells::unpack(b,at)?}else{a<b};
        return .ok(if(less==(op==52)){a}else{b});
    }
    if(op==50 || op==51){
        let usize width=scalar::bits(t);
        let usize mask=18446744073709551615>>(64-width);
        let usize sign=mask/2+1;
        let usize left=cells::unpack(a,at)?&mask;
        let usize right=cells::unpack(b,at)?&mask;
        let bool carry=left>mask-right;
        var usize raw=if(carry){left-(mask-right)-1}else{left+right};
        if(scalar::unsigned_type(t)){
            if(op==51 && carry){raw=mask;}
        }else{
            if(op==51 && (left&sign)==(right&sign) && (left&sign)!=(raw&sign)){
                raw=if((left&sign)==0){sign-1}else{sign};
            }
            if(raw>=sign){raw|=18446744073709551615-mask;}
        }
        return cells::pack(raw,at);
    }
    if(op>=2 && op<=7){
        // The shared signed helper checks i32/i64 minima. Narrow remainder
        // loses the overflowing quotient before the result range check.
        if(op==6 && b == -1 && ((t==3 && a == -128) || (t==4 && a == -32768))){
            return .err(errors::make(6,at));
        }
        let i64 n=if(scalar::unsigned_type(t)){math::unsigned(op,a,b,t,at)?}else{math::signed(op,a,b,t,at)?};
        if(!scalar::fits(n,t)){return .err(errors::make(6,at));}
        return .ok(n);
    }
    if(op==10){return .ok(if(a==0){1}else{0});}
    if(op==11){return .ok(if(a==b){1}else{0});}
    if(op==12){return .ok(if(a!=b){1}else{0});}
    if(scalar::unsigned_type(t)){return math::ordering(op,a,b,at);}
    let bool yes=if(op==13){a<b}else if(op==14){a<=b}else if(op==15){a>b}else{a>=b};
    return .ok(if(yes){1}else{0});
}
