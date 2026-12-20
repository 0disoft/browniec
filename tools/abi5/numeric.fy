module numeric;

import scalar as scalar;
import arithmetic as math;
import cells as cells;
import errors as errors;

pub fn Result<i64,errors::Error> calc(u8 op,i64 a,i64 b,u8 t,usize at){
    if(op==52 || op==53){
        let bool less=if(scalar::unsigned_type(t)){cells::less(a,b)}else{a<b};
        return .ok(if(less==(op==52)){a}else{b});
    }
    if(op==50 || op==51){
        let usize width=scalar::bits(t);
        let bool sign=!scalar::unsigned_type(t);
        let i64 raw=cells::extend(cells::add(a,b),width,sign);
        if(op==51){
            if(!sign && cells::less(raw,a)){return .ok(cells::extend(-1,width,false));}
            if(sign && (a<0)==(b<0) && (raw<0)!=(a<0)){
                let i64 max=cells::div(cells::extend(-1,width,false),2);
                return .ok(if(a<0){-max-1}else{max});
            }
        }
        return .ok(raw);
    }
    if(op>=2 && op<=7){
        // The shared signed helper checks i32/i64 minima. Narrow remainder
        // loses the overflowing quotient before the result range check.
        if(op==6 && b == -1 && ((t==3 && a == -128) || (t==4 && a == -32768))){
            return .err(errors::make(6,at));
        }
        let i64 n=if(scalar::unsigned_type(t)){checked(op,a,b,at)?}else{math::signed(op,a,b,t,at)?};
        if(!scalar::fits(n,t)){return .err(errors::make(6,at));}
        return .ok(n);
    }
    if(op==10){return .ok(if(a==0){1}else{0});}
    if(op==11){return .ok(if(a==b){1}else{0});}
    if(op==12){return .ok(if(a!=b){1}else{0});}
    if(scalar::unsigned_type(t)){
        let bool lt=cells::less(a,b);
        let bool result=if(op==13){lt}else if(op==14){lt || a==b}else if(op==15){!lt && a!=b}else{!lt};
        return .ok(if(result){1}else{0});
    }
    let bool yes=if(op==13){a<b}else if(op==14){a<=b}else if(op==15){a>b}else{a>=b};
    return .ok(if(yes){1}else{0});
}

fn Result<i64,errors::Error> checked(u8 op,i64 a,i64 b,usize at){
    if(op==2){
        let i64 n=cells::add(a,b);
        if(cells::less(n,a)){return .err(errors::make(6,at));}
        return .ok(n);
    }
    if(op==3){
        if(cells::less(a,b)){return .err(errors::make(6,at));}
        return .ok(cells::sub(a,b));
    }
    if(op==4){
        if(b!=0 && cells::less(cells::div(-1,b),a)){return .err(errors::make(6,at));}
        return .ok(cells::mul(a,b));
    }
    if(b==0){return .err(errors::make(7,at));}
    return .ok(if(op==5){cells::div(a,b)}else{cells::rem(a,b)});
}
