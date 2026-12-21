// Executed in Chrome against the packaged Worker. Keep the frame private
// until the whole tick commits, including both axes of the second sprite.
async function verifySprite({fixture,move,native}) {
    const {TypedWorker,TypedPlanSession} = await import("./brownie.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("sprite_batch_v2: "+label); };
    const hex = bytes=>Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");
    function frame(records) {
        const bytes = new Uint8Array(32);
        const view = new DataView(bytes.buffer);
        records.flat().forEach((n,i)=>view.setInt32(i*4,n,true));
        return bytes;
    }
    const expected = hex(frame(fixture.expected));
    check(expected===fixture.frameHexLE,"frame byte order");
    const typed = new TypedWorker(), session = new TypedPlanSession();
    const options = {tickTimeoutMs:1000,tickFuel:20n};
    const report = {};
    try {
        const plan = await typed.prepare(move);
        const snapshot = await session.prepare({generation:1,plans:[{key:"move",bundle:move}]});
        check(plan.bound===5 && plan.limits.fuel===5 && plan.limits.input_bytes===16 &&
            plan.limits.deadline_ms===1000 && plan.deployment_digest===snapshot.plans[0].deployment_digest,
            "move approval");
        for (const [i,reference] of native.entries()) {
            const {initial,delta} = structuredClone(fixture);
            if (i===1) {
                initial[1][0] = 2147483647;
                delta[1][0] = 1;
            }
            const rows = initial.flatMap(([x,y],j)=>[[x,delta[j][0]],[y,delta[j][1]]]);
            const steps = rows.map(args=>({key:"move",args,cap:5}));
            check(JSON.stringify(steps)===JSON.stringify(reference.steps) &&
                BigInt(reference.budget)===options.tickFuel,"native inputs");
            for (const mode of ["typed","session"]) {
                const live = frame(initial);
                const before = live.slice();
                const result = mode==="typed" ?
                    await typed.tickMany(plan,rows,{...options,batch:true,caps:[5,5,5,5]}) :
                    await session.tick(snapshot,steps,options);
                check(!result.unknown && result.spent===BigInt(reference.spent),"Fuel");
                if (result.committed) {
                    const staged = live.slice();
                    const view = new DataView(staged.buffer);
                    result.events.forEach(({value},k)=>view.setInt32(16*(k>>1)+4*(k%2),value,true));
                    live.set(staged);
                }
                const events = result.committed ? result.events : [result.event];
                check(events.length===reference.events.length,"event count");
                events.forEach((event,k)=>{
                    check(event.generation===plan.generation && (mode==="typed" || event.key==="move"),"identity");
                    for (const [field,value] of Object.entries(reference.events[k]))
                        check(event[field]===(field==="value" && value!==null ? Number(value) : value),field);
                });
                if (i===0) {
                    check(result.committed && reference.index===4 && result.spent===20n &&
                        hex(live)===expected && hex(live)!==hex(before),"commit");
                    const cells = new Uint8Array(32);
                    const view = new DataView(cells.buffer);
                    events.forEach(({value},k)=>view.setBigInt64(8*k,BigInt(value),true));
                    report[mode] = {frameHexLE:hex(live),cellsHexLE:hex(cells),spent:reference.spent};
                } else {
                    check(!result.committed && !("events" in result) && result.index===2 &&
                        result.index===reference.index && result.event.outcome==="trap" &&
                        result.spent===14n && hex(live)===hex(before),"overflow rollback");
                    report[mode].overflow = {index:result.index,spent:reference.spent,unchanged:true};
                }
            }
        }
        return report;
    } finally {
        session.close();
        typed.close();
    }
}
module.exports = {verifySprite};
