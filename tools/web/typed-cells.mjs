// Validate before DataView writes, which otherwise truncate out-of-range BigInts.
export function checkedCell(kind,value) {
    if (kind==="bool" && typeof value==="boolean") return value;
    if (kind==="i32" && typeof value==="number" && (value|0)===value) return value;
    if (typeof value==="bigint") {
        if (kind==="i64" && BigInt.asIntN(64,value)===value) return value;
        if (kind==="u64" && value>=0n && value<(1n<<64n)) return value;
    }
    throw TypeError("expected "+kind);
}

export function writeCell(view,pos,kind,value) {
    const bits = BigInt(checkedCell(kind,value));
    if (kind==="u64") view.setBigUint64(pos,bits,true);
    else view.setBigInt64(pos,bits,true);
}

export function decodeCell(kind,bits) {
    if (kind==="u64") return bits;
    if (kind==="bool") {
        if (bits!==0n && bits!==1n) throw TypeError("invalid bool");
        return bits===1n;
    }
    const signed = BigInt.asIntN(64,bits);
    return kind==="i64" ? signed : checkedCell(kind,Number(signed));
}
