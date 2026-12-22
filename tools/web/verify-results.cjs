// Exercise the public API and observe the transport before client-side reconstruction.
async function verifyResults({move,damage,checkout,wide,signed,flag,ledger}) {
    const {TypedPlanSession,TypedWorker} = await import("./typed-client.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("packed results: "+label); };
    const serialize = value=>JSON.stringify(value,(_,v)=>typeof v==="bigint" ? String(v)+"n" : v);
    const Native = window.Worker;
    let wire, corrupt;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            this.addEventListener("message",({data})=>{
                wire = data.result;
                if (corrupt && wire?.buffer) corrupt(wire);
            });
        }
    };
    const single = new TypedWorker(), session = new TypedPlanSession();
    const options = {tickFuel:1000000n,tickTimeoutMs:2000};
    async function compare(run,count,stop) {
        const original = await run(options);
        check(!wire.buffer,"default transport");
        const actual = await run({...options,packedResults:true});
        check(serialize(original)===serialize(actual),"public event equivalence");
        if (stop) {
            check(!actual.committed && actual.event.outcome===stop && !wire.buffer &&
                !wire.events && actual.index===128,"single stop without prefix");
        } else {
            check(actual.committed && actual.events.length===count,"success count");
            if (count<256) check(!wire.buffer && wire.events.length===count,"small fallback");
            else check(wire.format==="brownie.worker-results/1" && wire.buffer.byteLength===20*count &&
                !wire.events,"transferred success");
        }
    }
    try {
        for (const [bundle,values] of [
            [wide,[0n,2n**64n-1n]], [signed,[-(2n**63n),2n**63n-1n]], [flag,[false,true]],
            [ledger,[Uint8Array.fromHex("4642010089")]]
        ]) {
            const plan = await single.prepare(bundle);
            const rows = Array.from({length:256},(_,i)=>[values[i%values.length]]);
            await compare(opts=>single.tickMany(plan,rows,{...opts,batch:true}),rows.length);
        }
        const plan = await single.prepare(checkout);
        const rows = Array(256).fill([30000n,true,5000n]);
        rows[128] = [-1n,true,0n];
        await compare(opts=>single.tickMany(plan,rows,{...opts,batch:true}),256,"fail");
        const approval = {generation:12,plans:[{key:"move",bundle:move},{key:"damage",bundle:damage}]};
        let active = await session.prepare(approval);
        const steps = Array.from({length:4096},(_,i)=>i%2 ?
            {key:"damage",args:[10,3]} : {key:"move",args:[-2147483648,0]});
        for (const count of [1,255,256,4096])
            await compare(opts=>session.tick(active,steps.slice(0,count),opts),count);
        const trap = steps.slice(0,256);
        trap[128] = {key:"move",args:[2147483647,1]};
        await compare(opts=>session.tick(active,trap,opts),256,"trap");
        await compare(opts=>session.tick(active,steps,{...opts,tickFuel:640n}),4096,"deferred");

        const pending = session.tick(active,steps,{...options,packedResults:true});
        session.cancel();
        const interrupted = await pending.then(()=>null,e=>e.report);
        check(interrupted?.unknown && interrupted.spent===null && !interrupted.events,"cancelled spend");

        const mutations = [
            r=>r.format="unknown", r=>r.buffer=r.buffer.slice(0,-1),
            r=>new DataView(r.buffer).setUint8(0,1),
            r=>new DataView(r.buffer).setUint8(1,3),
            r=>new DataView(r.buffer).setBigUint64(12,2147483648n,true),
            r=>new DataView(r.buffer).setUint32(4,6,true),
            r=>r.generations[1]++, r=>r.generation++, r=>r.spent++
        ];
        for (const mutate of mutations) {
            active = await session.recover();
            corrupt = mutate;
            const stop = await session.tick(active,steps,{...options,packedResults:true})
                .then(()=>null,e=>e.report);
            corrupt = null;
            check(stop?.status==="worker_error" && stop.unknown && stop.spent===null &&
                !stop.events && !session.snapshot,"malformed reply published");
        }
        return {threshold:256,max:4096,malformed:mutations.length,stops:["fail","trap","deferred","cancelled"]};
    } finally {
        session.close();
        single.close();
        window.Worker = Native;
    }
}
module.exports = {verifyResults};
