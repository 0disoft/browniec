async function verifyDiagnostics({checkout,ledger,move}) {
    const {TypedWorker,TypedPlanSession,cellFromJSON,cellToJSON,tickDiagnostics} = await import("./brownie.mjs");
    const direct = await import("./scalar.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("diagnostics: "+label); };
    function reject(call) {
        try { call(); } catch (err) {
            check(err instanceof TypeError && err.code==="E9108","typed rejection");
            return;
        }
        throw Error("accepted invalid cell");
    }
    const marker = 9007199254740993n;
    const exact = [["i64",marker],["i64",-(1n<<63n)],["i64",(1n<<63n)-1n],["u64",(1n<<64n)-1n]];
    for (const [kind,value] of exact) {
        const text = JSON.stringify(cellToJSON(kind,value));
        check(text===JSON.stringify(String(value)) && cellFromJSON(kind,JSON.parse(text))===value &&
            direct.cellFromJSON(kind,JSON.parse(text))===value,"exact decimal");
    }
    for (const bad of ["","-0","+1","01"," 1","1.0","1e3","1\n",0,Number(marker),true,null])
        reject(()=>cellFromJSON("i64",bad));
    for (const [kind,value] of [["i64",-(1n<<63n)-1n],["i64",1n<<63n],["u64",-1n],["u64",1n<<64n]]) {
        reject(()=>cellFromJSON(kind,String(value)));
        reject(()=>cellToJSON(kind,value));
    }
    check(cellFromJSON("bool",false)===false && cellToJSON("i32",0)===0,"ordinary cells");
    const typed = new TypedWorker(), session = new TypedPlanSession();
    const refs = ["first","second"], rows = [[marker,false,0n],[-1n,true,0n]];
    const records = [];
    function record(handle,result) {
        const list = tickDiagnostics(handle,result,refs);
        check(list.length===1,"failure prefix");
        const [entry] = list;
        check(entry.schema==="brownie.tick-diagnostic/1" && entry.cost_model==="brownie.fuel/4" &&
            entry.input_ref===refs[entry.index],"metadata");
        records.push(entry);
        return entry;
    }
    try {
        const plan = await typed.prepare(checkout);
        const legacy = record(plan,await typed.tickMany(plan,rows));
        check(legacy.spent===null && legacy.unknown && legacy.index===1,"legacy omitted prefix");
        const options = {batch:true,tickTimeoutMs:1000,tickFuel:1000n};
        const failed = await typed.tickMany(plan,rows,options);
        const fail = record(plan,failed);
        check(fail.code==="E9101" && fail.reason==="InvalidSubtotal" && fail.status===40 &&
            fail.rule_id==="checkout" && fail.generation===checkout.run.generation &&
            fail.offset===checkout.source.indexOf("InvalidSubtotal") && fail.fuel_used===failed.event.fuel_used &&
            fail.spent===String(failed.spent) && !fail.unknown,"failure location and charges");
        const ok = await typed.tickMany(plan,[rows[0],rows[0]],options);
        const success = tickDiagnostics(plan,ok,refs);
        check(success.length===2 && success.every((r,i)=>r.stop==="return" && r.index===i &&
            r.spent===String(ok.spent) && r.status===0 && r.offset===null && r.code===null),"success");
        records.push(...success);
        const deferred = record(plan,await typed.tickMany(plan,[rows[0]],{...options,tickFuel:0n}));
        check(deferred.code==="E9104" && deferred.spent==="0" && deferred.fuel_used===0 &&
            deferred.status===null && !deferred.unknown,"zero");
        const binary = await typed.prepare(ledger);
        const secret = "SENSITIVE_PACKET_358";
        const packet = new TextEncoder().encode(secret.repeat(20));
        const denied = record(binary,await typed.tick(binary,[packet]));
        check(denied.code==="E9103" && denied.status===4 && denied.fuel_used===null &&
            denied.spent==="0" && denied.offset===null,"denial");
        const snapshot = await session.prepare({generation:12,plans:[
            {key:"price",bundle:checkout},{key:"motion",bundle:move}]});
        const stopped = await session.tick(snapshot,[{key:"price",args:rows[0]},
            {key:"motion",args:[2147483647,1]}],{tickFuel:1000n,tickTimeoutMs:1000});
        const trap = record(snapshot,stopped);
        check(trap.plan==="motion" && trap.generation===move.run.generation &&
            trap.snapshot_generation===12 && trap.index===1 && trap.rule_id==="move_x" &&
            trap.code==="E9102" && trap.status===6 && trap.offset===stopped.event.offset &&
            trap.spent===String(stopped.spent),"trap");
        const vm = await direct.loadScalar();
        const active = vm.prepare(move.source,snapshot.plans[1].signature,5);
        const [local] = direct.tickDiagnostics(active,vm.tick(active,[2147483647,1]));
        check(local.offset===trap.offset && local.rule_id===trap.rule_id && local.code===trap.code,"direct");
        records.push(local);
        const text = JSON.stringify(records);
        for (const value of [String(marker),secret,checkout.source,"2147483647","subtotal: i64",
            '"args"','"source"','"value"','"buffer"','"events"'])
            check(!text.includes(value),"sensitive data");
        return {records:records.length,exact:exact.length};
    } finally { session.close(); typed.close(); }
}
module.exports = {verifyDiagnostics};
