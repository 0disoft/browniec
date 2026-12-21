async function verifyPlanSession({move,damage,ledger,cases,probe=false}) {
    const {TypedPlanSession} = await import("./brownie.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("plan session: "+label); };
    const rejects = async promise=>{
        try { await promise; } catch { return; }
        throw Error("unexpected acceptance");
    };
    const Native = window.Worker;
    let workers = 0, prepares = 0, requests = 0, bytes = 0;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            workers++;
            this.addEventListener("message",({data})=>{ if (data.probe) prepares++; });
        }
        postMessage(message,...rest) {
            if (message.op==="steps") {
                requests++;
                bytes = message.args.buffer.byteLength;
                super.postMessage(message,...rest);
                check(message.args.buffer.detached,"transfer");
            } else super.postMessage(message,...rest);
        }
    };
    const session = new TypedPlanSession();
    const plans = [{key:"move",bundle:move},{key:"damage",bundle:damage}];
    const options = {tickTimeoutMs:1000,tickFuel:15n};
    try {
        const active = await session.prepare({generation:1,plans});
        check(Object.isFrozen(active.plans[1].limits) && active.plans.every((p,i)=>
            p.generation===plans[i].bundle.run.generation &&
            p.deployment_digest===plans[i].bundle.run.deployment_digest),"snapshot");
        const before = prepares;
        for (const {steps,budget,spent,index,events} of cases) {
            const result = await session.tick(active,steps,{...options,tickFuel:BigInt(budget)});
            check(result.spent===BigInt(spent) && !result.unknown && result.generation===1,"accounting");
            const complete = index===steps.length;
            check(result.committed===complete && bytes===72,"publication");
            if (!complete) check(!result.events && result.index===index && result.key===steps[index].key &&
                (events.length || result.event.outcome==="deferred"),"stop");
            const actual = complete ? result.events : [result.event];
            check(actual.length===(complete ? steps.length : 1),"event count");
            actual.forEach((event,i)=>{
                const key = steps[complete ? i : index].key;
                check(event.key===key && event.generation===(key==="move" ? 5 : 7),"identity");
                if (events.length) for (const [field,value] of Object.entries(events[i]))
                    check(event[field]===(field==="value" && value!==null ? Number(value) : value),field);
            });
        }
        check(workers===1 && requests===cases.length,"one Worker and one message per tick");
        if (probe) {
            check(before===2 && prepares===before,"repeated preparation");
            return {initial:before,repeated:prepares-before};
        }
        const first = {key:"move",args:[10,-3],generation:5,previous:null};
        const tick = steps=>session.tick(active,steps,options);
        for (const extra of [{previous:0},{key:"other"},{generation:4},{cap:-1},{args:[1,2n]}])
            await rejects(tick([first,{...first,...extra}]));
        await rejects(tick(Array(4097).fill(first)));
        await rejects(session.tick(structuredClone(active),[first],options));
        check(requests===cases.length,"local rejection");
        const invalid = structuredClone(plans[1]);
        invalid.bundle.run.generation++;
        for (const candidate of [[],[...plans,plans[0]],[plans[0],plans[0]],[plans[0],invalid]])
            await rejects(session.prepare({generation:2,plans:candidate}));
        await rejects(session.prepare({generation:1,plans:plans.slice().reverse()}));
        check(session.snapshot===active && (await tick([first])).committed,"failed replacement");
        const next = await session.prepare({generation:2,plans:[plans[0],{key:"ledger",bundle:ledger}]});
        await rejects(tick([first]));
        await rejects(session.prepare({generation:1,plans}));
        const packet = {key:"ledger",args:[Uint8Array.of(70,66,1,0,137)]};
        const mixed = steps=>session.tick(next,steps,{...options,tickFuel:0xffffffffffffffffn});
        check((await mixed([first,packet,first])).committed,"mixed");
        const full = Array.from({length:16},()=>({key:"ledger",args:[new Uint8Array(65524)]}));
        full[0].args[0] = new Uint8Array(65500);
        check((await mixed([first,...full])).index===1 && bytes===1048576,"combined size");
        full[0].args[0] = new Uint8Array(65501);
        await rejects(mixed([first,...full]));
        session.revoke();
        await rejects(session.prepare({generation:2,plans}));
        return {nativeCases:cases.length,stepsPerTick:3,workersPerSnapshot:1};
    } finally {
        session.close();
        window.Worker = Native;
    }
}
module.exports = {verifyPlanSession};
