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
            if (!complete) check(result.status===result.event.outcome &&
                result.reason===(result.status==="trap" ? 6 : "deferred"),"stop reason");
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
        const {packSteps,executeSteps,fixedLayout} = await import("./typed-batch.mjs");
        const {request} = packSteps(active,[first,first],10n,65536);
        new DataView(request.buffer).setBigUint64(request.buffer.byteLength-8,0x80000000n,true);
        let entered = 0;
        const enter = ()=>{ entered++; throw Error("unexpected VM entry"); };
        const engines = active.plans.map(p=>({capped:enter,
            fixed:fixedLayout && {layout:fixedLayout(p.signature.params),bind:()=>enter}}));
        try { executeSteps(active,request,engines,65536); throw Error("invalid final cell accepted"); }
        catch (err) { if (!(err instanceof TypeError)) throw err; }
        check(entered===0,"final cell preflight");
        const mutable = [10,-3];
        const pending = tick([{key:"move",args:mutable}]);
        mutable[0] = 100;
        await rejects(tick([first]));
        check((await pending).events[0].value===7,"request owns staged input");
        check((await tick([{key:"move",args:mutable}])).events[0].value===97,"fresh staging");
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

// Intercept real replies at the boundary between delivery and publication.
async function verifyRecovery({move,damage,gate=false}) {
    const {TypedPlanSession} = await import("./brownie.mjs");
    const {tickDiagnostics} = await import("./typed-client.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("recovery: "+label); };
    const session = new TypedPlanSession();
    const plans = [{key:"move",bundle:move},{key:"damage",bundle:damage}];
    const approval = {generation:1,plans};
    const steps = [{key:"move",args:[10,-3]},{key:"damage",args:[80,12]}];
    const options = {tickTimeoutMs:2000,tickFuel:10n};
    const Native = window.Worker;
    let now = 0, requests = 0, preparations = 0, onReply, onStep;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            this.addEventListener("message",e=>{
                if (e.data.firstStep && onStep) onStep();
                if (!e.data.result?.events || !onReply) return;
                e.stopImmediatePropagation();
                const hook = onReply;
                onReply = undefined;
                hook(this.onmessage,e.data,this);
            });
        }
        postMessage(message,...rest) {
            if (message.op==="steps") requests++;
            if (message.op==="prepareSession") preparations++;
            super.postMessage(message,...rest);
        }
    };
    async function rejected(task) {
        try { await task; } catch (err) { return err; }
        throw Error("unexpected success");
    }
    async function interrupted(task,status,unknown=true) {
        const err = await rejected(task);
        const r = err.report;
        const [record] = tickDiagnostics(active,r);
        check(record.stop===status && record.plan===null && record.index===null &&
            record.input_ref===null && record.generation===null && record.snapshot_generation===1 &&
            record.fuel_used===null && record.unknown===unknown && record.spent===(unknown ? null : "0") &&
            record.code===(status==="timeout" ? "E9105" : status==="cancelled" ? "E9106" : "E9107"),
            "interruption diagnostic");
        check(err.name===(status==="timeout" ? "TimeoutError" :
            status==="worker_error" ? "Error" : "AbortError"),"exception "+status);
        check(r && r.committed===false && r.generation===1 && r.status===status &&
            r.reason===status && r.index===null && r.key===null && r.unknown===unknown &&
            r.spent===(unknown ? null : 0n) && !("events" in r) && !("event" in r),"report "+status);
    }
    let active;
    const tick = (opts={})=>session.tick(active,steps,{...options,...opts});
    async function recover() {
        check(!session.snapshot,"discard interrupted Worker");
        const before = requests, old = active;
        active = await session.recover();
        check(active!==old && requests===before,"replay");
        await rejected(session.tick(old,steps,options));
    }
    try {
        active = await session.prepare(approval);
        if (gate) {
            const controller = new AbortController();
            let paused = false;
            onStep = ()=>{
                paused = true;
                controller.abort();
            };
            await interrupted(tick({signal:controller.signal}),"cancelled");
            check(paused && requests===1 && !session.snapshot,"abort after first step");
            await recover();
            check(requests===1 && preparations===2,"no replay after first step");
            return true;
        }
        await interrupted(tick({signal:AbortSignal.abort()}),"cancelled",false);
        check(!requests && session.snapshot===active,"early abort");
        Object.defineProperty(performance,"now",{configurable:true,value:()=>now});
        const slow = {get key(){ now+=2100; return "move"; },args:[10,-3]};
        await interrupted(session.tick(active,[slow],options),"timeout",false);
        check(!requests && session.snapshot===active,"staging timeout");
        const stopped = await tick({tickFuel:9n});
        check(stopped.status==="deferred" && stopped.reason==="deferred" && stopped.index===1 &&
            stopped.key==="damage" && stopped.spent===5n && !stopped.unknown && !stopped.events,"known stop");
        const invalid = structuredClone(approval);
        invalid.plans[1].bundle.source+=" ";
        await rejected(session.prepare(invalid));
        check(active===session.snapshot,"replacement rollback");
        let late;
        onReply = (deliver,data)=>{
            late = ()=>deliver({data});
            session.cancel();
        };
        const pending = tick();
        check((await rejected(session.prepare(approval))).message==="busy","replacement lock");
        await interrupted(pending,"cancelled");
        await recover();
        const fresh = session.tick(active,[{key:"damage",args:[99,3]}],options);
        late();
        const result = await fresh;
        check(result.events.length===1 && result.events[0].value===96,"late response");
        onReply = (deliver,data)=>{
            deliver({data});
            session.cancel();
        };
        await interrupted(tick(),"cancelled");
        await recover();
        for (const [limit,elapsed] of [[2000,1000],[500,500]]) {
            // Ack before expiry, then cross the plan or total deadline before publication.
            onReply = (deliver,data)=>{ deliver({data}); now+=elapsed; };
            await interrupted(tick({tickTimeoutMs:limit}),"timeout");
            await recover();
        }
        for (const corrupt of [data=>data.id++,data=>data.result.generation++,
            data=>data.result.events.reverse(),data=>data.result.events.pop(),
            data=>data.result.events[0].generation++]) {
            onReply = (deliver,data)=>{ deliver({data}); corrupt(data); };
            await interrupted(tick(),"worker_error");
            await recover();
        }
        // Exercise the actual timer separately by withholding a completed reply.
        onReply = ()=>{};
        await interrupted(tick({tickTimeoutMs:100}),"timeout");
        onReply = undefined;
        await recover();
        onReply = (_,__,worker)=>worker.dispatchEvent(new Event("error"));
        await interrupted(tick(),"worker_error");
        await recover();
        const closing = new TypedPlanSession();
        const handle = await closing.prepare(approval);
        onReply = ()=>closing.close();
        await interrupted(closing.tick(handle,steps,options),"closed");
        await rejected(closing.recover());
        await rejected(closing.prepare(approval));
        onReply = ()=>session.revoke();
        await interrupted(tick(),"revoked");
        await rejected(session.recover());
        return {requests,preparations};
    } finally {
        session.close();
        delete performance.now;
        window.Worker = Native;
    }
}

module.exports.verifyRecovery = verifyRecovery;
