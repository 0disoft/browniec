const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {spawnSync} = require("node:child_process");

function forecastCases(sdk,dir,bundles) {
    const file = path.join(dir,"forecast.json");
    const damage = {key:"damage",args:[10,3]};
    const checkout = {key:"checkout",args:["30000",false,"0"]};
    const fixtures = [];
    function read(mode,steps,budget,status=0) {
        const plans = [...new Set(steps.map(s=>s.key))].map(key=>({
            key,generation:7,deployment_digest:bundles[key].run.deployment_digest
        }));
        const request = {schema:"brownie.worker-snapshot/1",mode,generation:1,plans,
            steps,tickTimeoutMs:1000,...(mode==="batch" ? {} : {tickFuel:String(budget)})};
        fs.writeFileSync(file,JSON.stringify(request));
        const result = spawnSync(path.join(sdk,"bin/brownie"),["preflight",dir,
            "--target","typed-worker","--snapshot",file,"--forecast-fuel","--json"],{encoding:"utf8"});
        assert.equal(result.status,status,result.stderr+result.stdout);
        const report = JSON.parse(result.stdout);
        if (status===2) return report;
        assert.equal(report.authorized,false);
        assert.equal(report.compatible,status===0);
        if (!status) fixtures.push({request,expected:report.fuel_forecast});
        return report;
    }
    for (const budget of [9,10,11,0,2n**64n-1n]) {
        const f = read("fuelBatch",[damage,damage],budget).fuel_forecast;
        assert.equal(f.required_upper,"10");
        assert.equal(f.tick_fuel,String(budget));
        assert.equal(f.first_local_limit,null);
        if (budget>=10) assert.equal(f.first_budget_pressure,null);
        else {
            assert.equal(f.first_budget_pressure.index,budget===0 ? 0 : 1);
            assert.equal(f.first_budget_pressure.certain_if_reached,budget===0);
        }
    }
    const capped = read("session",[damage,{...damage,cap:4}],10).fuel_forecast;
    assert.deepEqual(capped.first_local_limit,{
        index:1,key:"damage",bound:5,cap:4,grant:5,cap_low:true,grant_low:false
    });
    assert.equal(capped.first_budget_pressure,null);
    const branch = read("session",[checkout,damage],33).fuel_forecast;
    assert.equal(branch.required_upper,"34");
    assert.equal(branch.first_budget_pressure.index,1);
    read("fuelBatch",[damage,{...damage,args:[-2147483648,1]},damage],15);
    assert.match(read("batch",[damage],0,2).diagnostics[0].message,/fuelBatch or session/);
    assert.equal(read("session",[{...damage,cap:-1}],10,3).fuel_forecast,undefined);
    const run = path.join(dir,"damage","run.json");
    const original = fs.readFileSync(run);
    try {
        const reduced = JSON.parse(original);
        reduced.limits.fuel = 4;
        fs.writeFileSync(run,JSON.stringify(reduced));
        const rejected = read("session",[checkout,damage],100,3);
        assert.deepEqual(rejected.diagnostics,[{code:"fuel_too_low",index:1,plan:"damage"}]);
        assert.equal(rejected.fuel_forecast.first_local_limit.grant_low,true);
    } finally { fs.writeFileSync(run,original); }
    return fixtures;
}

async function verifyForecast({bundles,fixtures}) {
    const {forecastFuel,TypedPlanSession,TypedWorker} = await import("./brownie.mjs");
    const worker = new TypedWorker(), session = new TypedPlanSession();
    try {
        const plan = await worker.prepare(bundles.damage);
        let generation = 0;
        for (const {request,expected} of fixtures) {
            const {mode,steps,plans} = request;
            const options = {tickFuel:BigInt(request.tickFuel),tickTimeoutMs:1000};
            let forecast, result;
            if (mode==="session") {
                const handle = await session.prepare({generation:++generation,
                    plans:plans.map(({key})=>({key,bundle:bundles[key]}))});
                const inputs = steps.map(s=>({...s,args:s.args.map(v=>typeof v==="string" ? BigInt(v) : v)}));
                forecast = forecastFuel(handle,inputs,options);
                result = await session.tick(handle,inputs,options);
            } else {
                forecast = forecastFuel(plan,steps.length,options);
                result = await worker.tickMany(plan,steps.map(s=>s.args),{...options,batch:true});
            }
            if (JSON.stringify(forecast)!==JSON.stringify(expected)) throw Error("CLI and JS forecast differ");
            if (steps[0].key==="checkout") {
                if (!result.committed || result.spent>=33n) throw Error("short branch did not save Fuel");
            } else if (steps.length===3) {
                if (result.committed || result.index!==1 || result.event.outcome!=="trap" ||
                    result.spent!==9n || result.events) throw Error("trap accounting");
            } else if (options.tickFuel<10n || mode==="session") {
                const index = options.tickFuel===0n ? 0 : 1;
                if (result.committed || result.index!==index || result.event.outcome!=="deferred" ||
                    result.spent!==BigInt(5*index)) throw Error("deferred accounting");
            } else if (!result.committed || result.spent!==10n) throw Error("exact budget");
        }
        const large = forecastFuel({...plan,bound:16000000,limits:{fuel:16000000}},4096,
            {tickFuel:2n**64n-1n});
        if (large.required_upper!=="65536000000" || large.first_budget_pressure) throw Error("sum width");
        const capped = forecastFuel(plan,2,{tickFuel:10n,caps:[5,0]});
        if (capped.first_local_limit?.index!==1) throw Error("row cap ignored");
        return {compared:fixtures.length,large:large.required_upper};
    } finally { worker.close(); session.close(); }
}

module.exports = {forecastCases,verifyForecast};
