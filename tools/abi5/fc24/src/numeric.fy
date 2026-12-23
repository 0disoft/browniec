use scalar as scalar
use arithmetic as math
use cells as cells
use errors as errors

export calc(op: u8,a: i64,b: i64,t: u8,at: usize) -> result[i64, errors.Error]{
    if(op==52 || op==53){
        less: bool=if(scalar.unsigned_type(t)){cells.less(a,b)}else{a<b}
        return .ok(if(less==(op==52)){a}else{b})
    }
    if(op==50 || op==51){
        width: usize=scalar.bits(t)
        sign: bool=!scalar.unsigned_type(t)
        raw: i64=cells.extend(cells.add(a,b),width,sign)
        if(op==51){
            if(!sign && cells.less(raw,a)){return .ok(cells.extend(-1,width,false))}
            if(sign && (a<0)==(b<0) && (raw<0)!=(a<0)){
                max: i64=cells.div(cells.extend(-1,width,false),2)
                return .ok(if(a<0){-max-1}else{max})
            }
        }
        return .ok(raw)
    }
    if(op>=2 && op<=7){
        // The shared signed helper checks i32/i64 minima. Narrow remainder
        // loses the overflowing quotient before the result range check.
        if(op==6 && b == -1 && ((t==3 && a == -128) || (t==4 && a == -32768))){
            return .err(errors.make(6,at))
        }
        n: i64=if(scalar.unsigned_type(t)){try checked(op,a,b,at)}else{try math.signed(op,a,b,t,at)}
        if(!scalar.fits(n,t)){return .err(errors.make(6,at))}
        return .ok(n)
    }
    if(op==10){return .ok(if(a==0){1}else{0})}
    if(op==11){return .ok(if(a==b){1}else{0})}
    if(op==12){return .ok(if(a!=b){1}else{0})}
    if(scalar.unsigned_type(t)){
        lt: bool=cells.less(a,b)
        result: bool=if(op==13){lt}else if(op==14){lt || a==b}else if(op==15){!lt && a!=b}else{!lt}
        return .ok(if(result){1}else{0})
    }
    yes: bool=if(op==13){a<b}else if(op==14){a<=b}else if(op==15){a>b}else{a>=b}
    return .ok(if(yes){1}else{0})
}

checked(op: u8,a: i64,b: i64,at: usize) -> result[i64, errors.Error]{
    if(op==2){
        n: i64=cells.add(a,b)
        if(cells.less(n,a)){return .err(errors.make(6,at))}
        return .ok(n)
    }
    if(op==3){
        if(cells.less(a,b)){return .err(errors.make(6,at))}
        return .ok(cells.sub(a,b))
    }
    if(op==4){
        if(b!=0 && cells.less(cells.div(-1,b),a)){return .err(errors.make(6,at))}
        return .ok(cells.mul(a,b))
    }
    if(b==0){return .err(errors.make(7,at))}
    return .ok(if(op==5){cells.div(a,b)}else{cells.rem(a,b)})
}
