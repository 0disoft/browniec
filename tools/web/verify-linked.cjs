const fs = require("node:fs");
const {execFileSync} = require("node:child_process");

function linkedCases(cli,dir) {
    return [[10,-3,5,10],[100,1,5,10],[10,-3,5,9],[10,1,2147483647,15]].map(([x,dx,delta,fuel])=>{
        const inputs = {a:{x,dx},b:{dx:delta},c:{dx:0}};
        const steps = (fuel===15 ? ["a","b","c"] : ["a","b"]).map(input=>({
            input,plan:"move",cap:4294967295,previous:input==="a" ? null : "x"
        }));
        const tick = {schema:"brownie.tick/1",steps,fuel:String(fuel)};
        fs.writeFileSync(dir+"/tick.json",JSON.stringify(tick));
        fs.writeFileSync(dir+"/inputs.json",JSON.stringify(inputs));
        const {observed} = JSON.parse(execFileSync(cli,
            ["tick-record","tick.json",".","--inputs","inputs.json"],{cwd:dir}));
        return {x,dx,delta,fuel,observed};
    });
}
module.exports = {linkedCases};

module.exports.verifyLinked = async function verifyLinked({bundles,linked}) {
    const {TypedPlanSession,forecastLinkedFuel} = await import("./typed-client.mjs");
    const {packSteps,executeSteps} = await import("./typed-batch.mjs");
    const session = new TypedPlanSession();
    const prepare = (generation,...keys)=>session.prepare({generation,shareModule:true,
        plans:keys.map(key=>({key,bundle:bundles[key]}))});
    const check = (ok,label)=>{ if (!ok) throw Error("linked: "+label); };
    const options = {tickTimeoutMs:1000,tickFuel:10000n,packedResults:true};
    try {
        const snapshot = await prepare(1,"move","damage");
        for (const {x,dx,delta,fuel,observed} of linked) {
            const steps = [{key:"move",args:[x,dx]},{key:"move",previous:"x",args:[delta]}];
            if (fuel===15) steps.push({key:"move",previous:"x",args:[0]});
            const tickFuel = BigInt(fuel);
            const forecast = forecastLinkedFuel(snapshot,steps,{tickFuel});
            check(forecast.required_upper===String(5*steps.length),"forecast");
            const report = await session.tickLinked(snapshot,steps,{...options,tickFuel});
            check(report.committed===observed.committed && report.spent===BigInt(observed.spent) &&
                report.unknown===false,"CLI charge");
            if (report.committed) {
                check(report.events.map(e=>e.value).join()===observed.values.join(),"CLI values");
            } else {
                const stop = observed.stop==="host" && observed.error===4 ? "denied" : observed.stop;
                check(report.index===observed.index && report.event.outcome===stop &&
                    (report.event.error ?? 0)===observed.error && !("events" in report),"CLI stop");
            }
        }
        const first = {key:"move",args:[10,-3]};
        const chain = [first,{key:"damage",previous:"hit",args:[20]},
            {key:"move",previous:"x",args:[5]}];
        const result = await session.tickLinked(snapshot,chain,options);
        check(result.events.map(e=>e.value).join()==="7,13,18","adjacent cross-plan");
        const many = [first,...Array(255).fill({key:"move",previous:"x",args:[0]})];
        const packed = await session.tickLinked(snapshot,many,options);
        check(packed.events.length===256 && packed.events.every(e=>e.value===7) && packed.spent===1280n,"packed");

        let calls = 0;
        const engines = snapshot.plans.map(()=>({capped:()=>{
            calls++;
            return {outcome:"return",value:101,fuel_used:5};
        }}));
        const pack = steps=>packSteps(snapshot,steps,10n,261,true).request;
        const run = request=>executeSteps(snapshot,request,engines,261,true);
        for (const [offset,value] of [[8,1],[36,3],[40,101]]) {
            const request = pack([first,first]);
            new DataView(request.buffer).setUint32(offset,value,true);
            try { run(request); throw Error("accepted invalid wire"); }
            catch (e) { if (!(e instanceof TypeError)) throw e; }
            check(calls===0,"static validation before VM");
        }
        const denied = run(pack([first,{key:"move",previous:"x",args:[1]}]));
        check(calls===1 && denied.event.outcome==="denied" && denied.spent===5n,"range before VM");
        const exact = await prepare(2,"wide","flag");
        for (const [key,value] of [["wide",(1n<<64n)-1n],["flag",false]]) {
            const report = await session.tickLinked(exact,[{key,args:[value]},
                {key,previous:"x",args:[]}],options);
            check(report.events[1].value===value,"exact "+key);
        }
        return linked.map(c=>c.observed.stop);
    } finally { session.close(); }
};
