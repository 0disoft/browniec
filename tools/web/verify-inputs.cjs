const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {spawnSync} = require("node:child_process");

function generateInputs(sdk,dir,bundles) {
    const cli = path.join(sdk,"bin/brownie");
    const request = path.join(dir,"inputs.json");
    function generate(name,mode,steps,status=0) {
        const plans = steps.map(({key})=>({
            key,generation:7,deployment_digest:bundles[key].run.deployment_digest
        }));
        fs.writeFileSync(request,JSON.stringify({
            schema:"brownie.worker-snapshot/1",mode,generation:1,plans,steps,tickTimeoutMs:1000,
            ...(mode==="session" ? {tickFuel:"10000"} : {})
        }));
        const output = path.join(dir,name+".mjs");
        const res = spawnSync(cli,["preflight",dir,"--target","typed-worker","--snapshot",
            request,"--emit-worker",output,"--json"],{encoding:"utf8"});
        assert.equal(res.status,status,res.stderr+res.stdout);
        if (status) return;
        assert.equal(JSON.parse(res.stdout).authorized,false);
        return fs.readFileSync(output,"utf8");
    }
    const steps = [{key:"move",args:[10,-3]},{key:"checkout",args:["30000",true,"5000"]}];
    const calls = generate("calls","session",steps);
    assert.ok(!calls.includes("30000"));
    const packet = generate("packet","batch",[{key:"ledger",args:[{hex:"4642010089"}]}]);
    const wide = generate("wide-row","rows",[{key:"wide",args:["18446744073709551615"]}]);
    generate("invalid","session",[{key:"move",args:[101,1]}],3);
    assert.ok(!fs.existsSync(path.join(dir,"invalid.mjs")));
    assert.ok(!fs.existsSync(path.join(dir,"invalid.d.mts")));
    fs.writeFileSync(path.join(dir,"existing.mjs"),"preserve");
    generate("existing","session",steps,2);
    assert.equal(fs.readFileSync(path.join(dir,"existing.mjs"),"utf8"),"preserve");
    assert.ok(!fs.existsSync(path.join(dir,"existing.d.mts")));

    fs.copyFileSync(path.join(sdk,"examples/typed-client.d.mts"),path.join(dir,"typed-client.d.mts"));
    fs.copyFileSync(path.join(sdk,"examples/typed-replay.d.mts"),path.join(dir,"typed-replay.d.mts"));
    const valid = `import {recordWorkerTick} from "./typed-replay.mjs";
import {bind} from "./calls.mjs";
import {bind as bytes} from "./packet.mjs";
import {bind as wide} from "./wide-row.mjs";
import {forecastLinkedFuel,forecastFuel, type TypedPlanSession,type TypedWorker,type Step} from "./typed-client.mjs";
declare const session: TypedPlanSession, worker: TypedWorker;
declare const approval: Parameters<TypedPlanSession["prepare"]>[0];
session.prepare({...approval,shareModule:true});
const step = bind(session);
const calls: Step[] = [step("checkout",30000n,true,5000n),step("move",10,-3)];
session.tick(session.snapshot!,calls,{tickFuel:100n,tickTimeoutMs:1000,packedResults:true});
worker.tickMany(worker.plan!,[[1,2]],{batch:true,tickFuel:100n,tickTimeoutMs:1000,packedResults:true});
forecastFuel(session.snapshot!,calls,{tickFuel:100n});
const chain = [step("move",10,-3),{key:"move",previous:"x",args:[5]}];
session.tickLinked(session.snapshot!,chain,{tickFuel:10n,tickTimeoutMs:1000});
forecastLinkedFuel(session.snapshot!,chain,{tickFuel:10n});
const recording = chain.map((row,i)=>({...row,input:String(i)}));
recordWorkerTick(session,session.snapshot!,recording,{linked:true,tickFuel:10n,tickTimeoutMs:1000});
forecastFuel(worker.plan!,2,{tickFuel:10n,caps:[5,5]});
const packet: [Uint8Array] = bytes(worker)("ledger",new Uint8Array(5));
const value: [bigint] = wide(worker)("wide",1n);`;
    const invalid = [
        'recordWorkerTick(session,session.snapshot!,recording,{tickFuel:10n,tickTimeoutMs:1000})',
        'recordWorkerTick(worker,worker.plan!,recording,{linked:true,tickFuel:10n,tickTimeoutMs:1000})',
        'session.tick(session.snapshot!,chain,{tickFuel:10n,tickTimeoutMs:1000})',
        'session.prepare({...approval,shareModule:1})',
        'worker.tickMany(worker.plan!,[[1,2]],{batch:true,tickTimeoutMs:1000,packedResults:true})',
        'forecastFuel(session.snapshot!,calls,{tickFuel:100})',
        'forecastFuel(worker.plan!,calls,{tickFuel:10n})',
        'step("unknown",10,-3)', 'step("move",10)', 'step("move",10n,-3)',
        'step("checkout",30000,true,5000n)', 'step("checkout",30000n,1,5000n)',
        'bytes(worker)("ledger",1)', 'wide(worker)("wide",1)', 'bind(worker)'
    ];
    fs.writeFileSync(path.join(dir,"valid.mts"),valid);
    fs.writeFileSync(path.join(dir,"invalid.mts"),[valid,...invalid].join("\n"));
    const check = file=>spawnSync("tsc",["--strict","--noEmit","--target","es2022",
        "--module","nodenext","--pretty","false",file],{cwd:dir,encoding:"utf8"});
    const ok = check("valid.mts");
    assert.equal(ok.status,0,String(ok.error ?? ok.stdout+ok.stderr));
    const bad = check("invalid.mts");
    assert.equal(bad.status,2,bad.stdout+bad.stderr);
    for (const i of invalid.keys())
        assert.ok(bad.stdout.includes("invalid.mts("+(valid.split("\n").length+i+1)+","),bad.stdout);
    return {"calls.mjs":calls,"packet.mjs":packet,"wide-row.mjs":wide};
}

async function verifyInputs(bundles) {
    const {TypedPlanSession,TypedWorker} = await import("./typed-client.mjs");
    const {bind} = await import("./calls.mjs");
    const {bind:bytes} = await import("./packet.mjs");
    const {bind:wide} = await import("./wide-row.mjs");
    const session = new TypedPlanSession(), worker = new TypedWorker();
    function reject(fn,kind) {
        try { fn(); } catch (err) { if (err instanceof kind) return; throw err; }
        throw Error("unexpected generated binding acceptance");
    }
    try {
        reject(()=>bind(session),Error);
        reject(()=>bind(worker),TypeError);
        const move = structuredClone(bundles.move);
        move.policy.generation = move.run.generation = 8;
        const plans = [{key:"move",bundle:move},{key:"checkout",bundle:bundles.checkout}];
        const snapshot = await session.prepare({generation:9,plans});
        const step = bind(session);
        const first = step("move",10,-3);
        if (first.generation!==8 || first.snapshot!==9) throw Error("stale generation");
        reject(()=>step("move",101,1),RangeError);
        reject(()=>step("checkout",1n,0,0n),TypeError);
        reject(()=>step("checkout",1n<<63n,true,0n),TypeError);
        reject(()=>step("move",10),TypeError);
        reject(()=>step("other",10,1),TypeError);
        const report = await session.tick(snapshot,[first,step("checkout",30000n,true,5000n)],
            {tickFuel:10000n,tickTimeoutMs:1000});
        if (!report.committed || report.events[0].value!==7 || report.events[1].value!==28000n)
            throw Error("generated step result");
        await session.prepare({generation:10,plans:[{key:"move",bundle:bundles.damage},plans[1]]});
        reject(()=>step("move",10,-3),Error);
        reject(()=>bind(session),Error);
        const plan = await worker.prepare(bundles.ledger);
        const row = bytes(worker);
        reject(()=>row("ledger",new Uint8Array(262)),TypeError);
        const event = await worker.tick(plan,row("ledger",Uint8Array.fromHex("4642010089")));
        if (event.outcome!=="return" || event.value!==0n) throw Error("generated byte row");
        await worker.prepare(bundles.wide);
        reject(()=>row("ledger",new Uint8Array(5)),Error);
        const u64 = wide(worker);
        reject(()=>u64("wide",-1n),TypeError);
        if (u64("wide",2n**64n-1n)[0]!==2n**64n-1n) throw Error("u64 precision");
        return {session:true,bytes:true,wide:true,stale:true};
    } finally { session.close(); worker.close(); }
}

module.exports = {generateInputs,verifyInputs};
