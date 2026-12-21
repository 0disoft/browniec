// Validate before DataView writes, which otherwise truncate out-of-range BigInts.
export function checkedCell(kind,value) {
    if (kind==="bool" && typeof value==="boolean") return value;
    if (kind==="i32" && typeof value==="number" && (value|0)===value) return value;
    if (typeof value==="bigint") {
        if (kind==="i64" && BigInt.asIntN(64,value)===value) return value;
        if (kind==="u64" && value>=0n && value<(1n<<64n)) return value;
    }
    throw Object.assign(TypeError("expected "+kind),{code:"E9108"});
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

// Never round-trip wide cells through Number, even when they look small.
export function cellToJSON(kind,value) {
    const cell = checkedCell(kind,value);
    return typeof cell==="bigint" ? String(cell) : cell;
}

export function cellFromJSON(kind,value) {
    if (kind==="i64" || kind==="u64") {
        if (typeof value!=="string" || !/^(?:0|-?[1-9][0-9]{0,19})$/.test(value))
            throw Object.assign(TypeError("expected canonical decimal string"),{code:"E9108"});
        value = BigInt(value);
    }
    return checkedCell(kind,value);
}

const tickCodes = new Map([
    ["return",null],["fail","E9101"],["trap","E9102"],["denied","E9103"],
    ["deferred","E9104"],["timeout","E9105"],["cancelled","E9106"],
    ["closed","E9107"],["revoked","E9107"],["worker_error","E9107"]
]);

// Project only approved metadata and observed stop fields. No input rows,
// source text, successful values or arbitrary exception messages are copied.
export function tickDiagnostics(handle,report,refs=[]) {
    const multi = Array.isArray(handle.plans);
    const generation = handle.generation;
    if (!Number.isSafeInteger(generation) || generation<1 || (multi && report.generation!==generation))
        throw TypeError("mismatched generation");
    if (!Array.isArray(refs)) throw TypeError("expected input references");
    const single = report.outcome!==undefined;
    const events = single ? [report] : report.committed ? report.events : [report.event];
    let spent = report.spent;
    if (spent===undefined) {
        if (report.committed) spent = events.reduce((sum,e)=>sum+BigInt(e.fuel_used),0n);
        else if (single || report.index===0) spent = BigInt(events[0].fuel_used ?? 0);
        else spent = null; // Legacy row failures omit the successful prefix cost.
    }
    const total = spent===null ? null : cellToJSON("u64",spent);
    return events.map((event,i)=>{
        const index = single || report.committed ? i : report.index;
        const stop = event?.outcome ?? report.status;
        if (!tickCodes.has(stop)) throw TypeError("unknown tick outcome");
        const plan = multi ? handle.plans.find(p=>p.key===event?.key) : handle;
        if (event && (!plan || event.generation!==plan.generation))
            throw TypeError("mismatched plan");
        const ref = index===null ? null : refs[index] ?? null;
        if (ref!==null && (typeof ref!=="string" || !/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(ref)))
            throw TypeError("invalid input reference");
        return {
            schema:"brownie.tick-diagnostic/1",cost_model:"brownie.fuel/4",
            rule_id:plan?.signature?.rule ?? plan?.rule ?? null,plan:multi ? plan?.key ?? null : null,
            index,input_ref:ref,generation:plan?.generation ?? null,snapshot_generation:multi ? generation : null,
            stop,code:tickCodes.get(stop),status:event?.error ?? null,
            reason:stop==="fail" ? event.reason : null,
            offset:event?.error ? event.offset : null,fuel_used:event?.fuel_used ?? null,
            spent:total,unknown:total===null
        };
    });
}
