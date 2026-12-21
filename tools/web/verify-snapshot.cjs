const assert = require("node:assert/strict");
const {execFileSync,spawnSync} = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

function snapshotCases(sdk) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-snapshot-"));
    const cli = path.join(sdk,"bin/brownie");
    const cases = [];
    const bundles = {};
    try {
        function prepare(key,name,source,...options) {
            const folder = path.join(dir,key);
            const src = path.join(source ? dir : sdk+"/examples",name+".brc");
            if (source) fs.writeFileSync(src,source);
            execFileSync(cli,["prepare",src,"--output",folder,"--generation","7",...options]);
            const json = file=>JSON.parse(fs.readFileSync(path.join(folder,file+".json")));
            const policy = json("policy.draft").policy;
            fs.writeFileSync(path.join(folder,"policy.json"),JSON.stringify(policy));
            bundles[key] = {source:fs.readFileSync(src,"utf8"),policy,
                deployment:json("deployment"),run:json("run")};
        }
        const ranges = path.join(dir,"ranges.json");
        fs.writeFileSync(ranges,'{"x":{"min":0,"max":100}}');
        prepare("move","move_x_v1",null,"--ranges",ranges);
        prepare("damage","damage_v1");
        prepare("checkout","checkout");
        prepare("wide","wide","rule wide(x: u64): u64 { return x }");
        prepare("small","small","rule small(x: u16): u16 { return x }");
        prepare("ledger","ledger",null,"--input-bytes","261");
        const move = {key:"move",args:[10,-3],generation:7,snapshot:1};
        const pathToRequest = path.join(dir,"request.json");
        function run(steps,code,mode="session",override={}) {
            const plans = Array.from(new Set(steps.map(s=>s.key)),key=>({
                key,generation:7,deployment_digest:bundles[key].run.deployment_digest
            }));
            const request = {schema:"brownie.worker-snapshot/1",mode,generation:1,
                plans,steps,tickTimeoutMs:1000,...(["session","fuelBatch"].includes(mode) ? {tickFuel:"10000"} : {}),
                ...override};
            fs.writeFileSync(pathToRequest,JSON.stringify(request));
            const res = spawnSync(cli,["preflight",dir,"--target","typed-worker",
                "--snapshot",pathToRequest,"--json"],{encoding:"utf8"});
            assert.equal(res.status,code ? 3 : 0,res.stderr+res.stdout);
            const report = JSON.parse(res.stdout);
            assert.equal(report.schema,"brownie.preflight/2");
            assert.equal(report.authorized,false);
            assert.equal(report.compatible,!code);
            if (code) {
                assert.equal(report.diagnostics[0].code,code);
                assert.equal(report.diagnostics[0].index,steps.length-1);
            }
            if (!code && steps.every(s=>s.key==="move")) {
                assert.equal(report.payload_bytes,{rows:32,batch:32,fuelBatch:48,session:48}[mode]);
                assert.deepEqual(report.plans.move.ranges,{x:{min:0,max:100}});
            }
            cases.push({request,report});
        }
        for (const mode of ["rows","batch","fuelBatch","session"]) run([move,move],null,mode);
        run([move,{key:"damage",args:[80,12]},move]);
        run([{key:"checkout",args:["30000",false,"0"]},{key:"wide",args:["18446744073709551615"]}]);
        run([move,{key:"ledger",args:[{hex:"4642010089"}]}]);
        run([move,{key:"checkout",args:["30000",1,"0"]}],"expected_bool");
        run([move,{key:"wide",args:["18446744073709551616"]}],"integer_range");
        run([move,{...move,args:[-1,1]}],"range_denied");
        run([move,{...move,previous:"x"}],"previous_unsupported");
        run([move,{...move,snapshot:2}],"snapshot_mismatch");
        run([move,{...move,generation:6}],"generation_mismatch");
        run([move,{key:"wide",args:[2**53]}],"precision");
        run([move,{key:"small",args:[1]}],"output_type");
        run([move,{key:"ledger",args:[{hex:"00"},1]}],"argument_count");
        run([move,{key:"ledger",args:[{hex:"00".repeat(262)}]}],"input_bytes");
        // Request-level failures have no offending step. No Worker is issued.
        for (const [patch,code] of [
            [{tickFuel:"18446744073709551616"},"tick_fuel"],
            [{generation:2**53},"snapshot_generation"],
            [{mode:"batch"},"budget_mode"],
            [{steps:Array(4097).fill(move)},"step_count"],
            [{plans:[]},"plan_count"]
        ]) {
            fs.writeFileSync(pathToRequest,JSON.stringify({...cases[3].request,...patch}));
            const res = spawnSync(cli,["preflight",dir,"--target","typed-worker",
                "--snapshot",pathToRequest,"--json"],{encoding:"utf8"});
            assert.equal(res.status,3);
            assert.deepEqual(JSON.parse(res.stdout).diagnostics,[{code,index:null,plan:null}]);
        }
        return {cases,bundles};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function compareSnapshots({cases,bundles,modes}) {
    const {TypedPlanSession,TypedWorker} = await import("./typed-client.mjs");
    const {runExample} = await import("./worker-example.mjs");
    const example = new TypedPlanSession();
    try {
        const result = await runExample(example,bundles.move,bundles.damage);
        if (!result.committed || result.events.map(e=>e.value).join()!=="7,68,34")
            throw Error("packaged Worker example");
    } finally { example.close(); }
    const verified = new Set();
    for (const {request,report} of cases) {
        const {mode,generation,tickTimeoutMs} = request;
        if (JSON.stringify(report.limits)!==JSON.stringify(modes[mode])) throw Error("mode drift");
        const plans = request.plans.map(({key})=>({key,bundle:bundles[key]}));
        const steps = request.steps.map(s=>({...s,args:s.args.map(v=>typeof v==="string" ? BigInt(v) :
            typeof v==="object" ? Uint8Array.fromHex(v.hex) : v)}));
        const session = mode==="session" ? new TypedPlanSession() : new TypedWorker();
        const options = {tickTimeoutMs};
        if (request.tickFuel) options.tickFuel = BigInt(request.tickFuel);
        let admitted;
        try {
            let result;
            if (mode==="session") {
                const snapshot = await session.prepare({generation,plans});
                result = await session.tick(snapshot,steps,options);
            } else {
                const plan = await session.prepare(plans[0].bundle);
                result = await session.tickMany(plan,steps.map(s=>s.args),{...options,batch:mode!=="rows"});
            }
            admitted = result.committed;
            if (!admitted && (result.event.outcome!=="denied" || result.index!==report.diagnostics[0]?.index))
                throw Error("unexpected stop");
        } catch (e) {
            if (e.name!=="TypeError" && e.outcome!=="denied") throw e;
            admitted = false;
        } finally { session.close(); }
        if (admitted!==report.compatible) throw Error("Worker mismatch "+JSON.stringify(report.diagnostics));
        if (admitted) verified.add(mode);
    }
    return {cases:cases.length,verified:Array.from(verified)};
}
module.exports = {snapshotCases,compareSnapshots};
