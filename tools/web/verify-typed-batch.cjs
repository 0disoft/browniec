async function verifyTypedBatch({checkout,ledger,move}) {
    const {TypedWorker} = await import("./typed-client.mjs");
    const options = {batch:true,tickTimeoutMs:1000};
    const check = (ok,label)=>{ if (!ok) throw Error("typed batch: "+label); };
    const serialize = x=>JSON.stringify(x,(_,v)=>typeof v==="bigint" ? String(v)+"n" : v);
    async function rejects(task,name) {
        try { await task; } catch (err) { if (err.name===name) return; throw err; }
        throw Error("expected "+name);
    }
    const Native = window.Worker;
    let calls = 0, bytes, late, expire = false, now = 0, terminated = 0;
    window.Worker = class extends Native {
        postMessage(message,...rest) {
            if (message.op==="tick" || message.op==="batch") calls++;
            if (message.op==="batch" || message.op==="fuelBatch") {
                const handler = this.onmessage;
                late = ()=>handler({data:{id:message.id,result:{committed:true,events:[]}}});
                bytes = message.args.buffer.byteLength;
                super.postMessage(message,...rest);
                check(message.args.buffer.detached,"transfer");
                return;
            }
            super.postMessage(message,...rest);
        }
        terminate() { terminated++; super.terminate(); }
        constructor(...args) {
            super(...args);
            this.addEventListener("message",()=>{ if (expire) now+=1000; });
        }
    };
    const session = new TypedWorker();
    async function compare(plan,rows,size) {
        const expected = await session.tickMany(plan,rows);
        const before = calls;
        const report = await session.tickMany(plan,rows,options);
        check(calls===before+1 && bytes===size,"one packed request");
        check(serialize(report)===serialize(expected),"event order, value, Fuel or stop");
        return report;
    }
    try {
        const plan = await session.prepare(checkout);
        const row = [30000n,true,1000n];
        for (const count of [1,100,1000,4096]) {
            const rows = Array.from({length:count},(_,i)=>[30000n+BigInt(i),!!(i%2),BigInt(i)]);
            rows[0] = [9007199254740993n,false,0n];
            const report = await compare(plan,rows,24*count);
            check(report.committed && report.events.length===count,"checkout count");
        }
        const bad = await compare(plan,[row,[-1n,true,0n],row],72);
        check(!bad.committed && !bad.events && bad.index===1,"partial publication");
        const start = calls;
        await rejects(session.tickMany(plan,[row],{batch:true}),"TypeError");
        await rejects(session.tickMany(plan,[row],{...options,timeoutMs:100}),"TypeError");
        await rejects(session.tickMany(plan,Array(4097).fill(row),options),"RangeError");
        await rejects(session.tickMany(plan,[[1n,1,0n]],options),"TypeError");
        check(start===calls && session.plan===plan,"local rejection");
        const shared = {...options,tickFuel:0xffffffffffffffffn};
        const run = (p,inputs,opts={})=>session.tickMany(p,inputs,{...shared,...opts});
        for (const opts of [{batch:false},{tickFuel:1},{caps:[]},{caps:[1],tickFuel:undefined}])
            await rejects(run(plan,[row],opts),"TypeError");
        for (const opts of [{tickFuel:-1n},{tickFuel:1n<<64n},...[1n,1.5,-1,2**32].map(cap=>({caps:[cap]}))])
            await rejects(run(plan,[row],opts),"RangeError");
        await rejects(run(plan,[]),"RangeError");
        await rejects(run(plan,Array(4097).fill(row)),"RangeError");
        await rejects(run(plan,[row,[1n,1,0n]],{tickFuel:0n}),"TypeError");
        check((await run(plan,Array(4096).fill(row))).events.length===4096 && bytes===4096*32,"shared max");
        async function guest(p,good,bad,outcome) {
            for (const index of [0,1]) {
                const report = await run(p,index ? [good,bad] : [bad,good]);
                const prior = index ? (await session.tick(p,good)).fuel_used : 0;
                check(!report.committed && !report.events && report.index===index &&
                    report.event.outcome===outcome && report.spent===BigInt(prior+report.event.fuel_used),
                    "shared "+outcome);
            }
        }
        await guest(plan,row,[-1n,true,0n],"fail");
        const {packRows,executeRows,fixedLayout} = await import("./typed-batch.mjs");
        async function corrupt(params,input,mutate) {
            const packed = packRows(params,[input,input],65536,1n);
            mutate(new DataView(packed.buffer),packed);
            let entered = false;
            const enter = ()=>{ entered = true; throw Error("entered VM"); };
            const layouts = [null];
            if (fixedLayout && params[0]?.[1]!=="bytes")
                layouts.push({layout:fixedLayout(params),bind:()=>enter});
            for (const layout of layouts)
                await rejects(Promise.resolve().then(()=>executeRows(packed,params,1,enter,65536,true,layout)),"TypeError");
            check(!entered,"preflight");
        }
        for (const mutate of [v=>v.setUint32(8,0,true),v=>v.setBigUint64(48,2n,true),
            (_,p)=>p.tickFuel=0,(_,p)=>p.buffer=p.buffer.slice(0,-1)])
            await corrupt(plan.signature.params,row,mutate);
        const movement = await session.prepare(move);
        await guest(movement,[1,1],[2147483647,1],"trap");
        const exact = await run(movement,[[1,1],[2,1]],{tickFuel:10n});
        check(exact.committed && exact.spent===10n && bytes===48,"fixed sum");
        const trap = await compare(movement,[[-2147483648,1],[2147483647,1],[0,-1]],48);
        check(!trap.committed && trap.index===1 && trap.event.outcome==="trap" && !trap.events,"overflow");
        const binary = await session.prepare(ledger);
        const packet = Uint8Array.of(99,70,66,1,0,137,99).subarray(1,6);
        const rows = Array.from({length:1000},()=>[packet]);
        const grant = await run(binary,[[packet]]);
        check(grant.committed && grant.spent===BigInt(grant.events[0].fuel_used),"bytes charge");
        const deniedBytes = await run(binary,[[packet],[new Uint8Array(65536)]]);
        check(deniedBytes.index===1 && deniedBytes.event.outcome==="denied" &&
            deniedBytes.spent===grant.spent && !deniedBytes.events,"shared grant");
        const short = await run(binary,[[packet],[packet]],{caps:[binary.bound,0]});
        check(short.index===1 && short.event.outcome==="deferred" && short.spent===grant.spent,"bytes cap");
        await rejects(run(binary,[[new Uint8Array(65537)]]),"TypeError");
        const limit = Array.from({length:16},()=>[new Uint8Array(65520)]);
        check((await run(binary,limit)).event.outcome==="denied" && bytes===1048576,"shared byte limit");
        limit[0] = [new Uint8Array(65521)];
        await rejects(run(binary,limit),"RangeError");
        for (const mutate of [v=>v.setUint32(24,0,true),v=>v.setUint32(28,4,true),v=>v.setUint32(28,6,true)])
            await corrupt(binary.signature.params,[packet],mutate);
        check((await compare(binary,rows,13000)).committed,"ledger");
        const task = session.tickMany(binary,rows,options);
        packet[0] = 0;
        check(packet.buffer.byteLength===7 && (await task).committed,"caller ownership");
        packet[0] = 70;
        const denied = await compare(binary,[[packet],[new Uint8Array(262)],[packet]],3*8+5+262+5);
        check(denied.index===1 && denied.event.outcome==="denied" && !denied.events,"denial");
        const empty = await compare(binary,[[packet],[new Uint8Array()],[packet]],34);
        check(empty.index===1 && empty.event.reason==="Truncated" && !empty.events,"empty packet");
        const full = Array.from({length:16},()=>[new Uint8Array(65528)]);
        await compare(binary,full,1048576);
        full[0] = [new Uint8Array(65529)];
        const prior = calls;
        await rejects(session.tickMany(binary,full,options),"RangeError");
        check(calls===prior && session.plan===binary,"byte cap");
        const controller = new AbortController();
        const pending = session.tickMany(binary,rows,{...options,signal:controller.signal});
        const cancelled = late;
        controller.abort();
        await rejects(pending,"AbortError");
        const recovered = await session.recover();
        const current = session.tickMany(recovered,rows,options);
        cancelled();
        check((await current).events.length===1000 && calls===prior+2,"cancel and recover");
        Object.defineProperty(performance,"now",{configurable:true,value:()=>now});
        const before = terminated;
        expire = true;
        await rejects(session.tickMany(recovered,rows,options),"TimeoutError");
        check(!session.plan && terminated===before+1,"deadline termination");
        expire = false;
        const expired = late;
        const restored = await session.recover();
        expired();
        check(calls===prior+3,"no replay");
        const revoked = session.tickMany(restored,rows,options);
        session.revoke();
        late();
        await rejects(revoked,"AbortError");
        await rejects(session.recover(),"Error");
        return {checkoutRows:1000,requests:1,checkoutBytes:24000,ledgerBytes:13000,maxBytes:1048576};
    } finally {
        session.close();
        window.Worker = Native;
        delete performance.now;
    }
}

async function measureTypedBatch(checkout) {
    const old = await import("./baseline/typed-client.mjs");
    const current = await import("./typed-client.mjs");
    const sessions = [new old.TypedWorker(),new current.TypedWorker()];
    const measurements = [];
    const prepMs = [];
    try {
        const plans = [];
        for (const session of sessions) {
            const start = performance.now();
            plans.push(await session.prepare(checkout));
            prepMs.push(performance.now()-start);
        }
        const rows = Array.from({length:1000},()=>[30000n,true,1000n]);
        const options = {batch:true,tickTimeoutMs:1000};
        for (const count of [1,1000]) {
            const samples = [[],[]];
            const repeats = count===1 ? 100 : 1;
            for (let pair=-4;pair<36;pair++) {
                for (let side=0;side<2;side++) {
                    const k = (side+pair)&1;
                    const start = performance.now();
                    for (let r=0;r<repeats;r++) {
                        if (count===1) {
                            const event = await sessions[k].tick(plans[k],rows[0]);
                            if (event.value!==32000n) throw Error("single event");
                        } else {
                            const report = await sessions[k].tickMany(plans[k],rows,k ? options : undefined);
                            if (!report.committed || report.events.length!==count || report.events[999].value!==32000n)
                                throw Error("batch report");
                        }
                    }
                    if (pair>=0) samples[k].push((performance.now()-start)/repeats);
                }
            }
            const [before,after] = samples.map(s=>s.sort((a,b)=>a-b)[Math.ceil(s.length*0.95)-1]);
            measurements.push({count,repeats,before,after,change:100*(after/before-1)});
        }
        return {prepMs,measurements};
    } finally { for (const session of sessions) session.close(); }
}

module.exports = {verifyTypedBatch,measureTypedBatch};
