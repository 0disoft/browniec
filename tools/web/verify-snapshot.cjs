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
        prepare("signed","signed","rule signed(x: i64): i64 { return x }");
        prepare("flag","flag","rule flag(x: bool): bool { return x }");
        prepare("small","small","rule small(x: u16): u16 { return x }");
        prepare("ledger","ledger",null,"--input-bytes","261");
        const move = {key:"move",args:[10,-3],generation:7,snapshot:1};
        const pathToRequest = path.join(dir,"request.json");
        function run(steps,code,mode="session",override={}) {
            const plans = Array.from(new Set(steps.map(s=>s.key)),key=>({
                key,generation:7,deployment_digest:bundles[key].run.deployment_digest
            }));
            const request = {schema:"brownie.worker-snapshot/1",mode,generation:1,
                plans,steps,tickTimeoutMs:1000,...(["session","fuelBatch","linked"].includes(mode) ? {tickFuel:"10000"} : {}),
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
                assert.equal(report.payload_bytes,{rows:32,batch:32,fuelBatch:48,session:48,linked:48}[mode]);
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
        const next = {key:"move",args:[5],previous:"x"};
        run([move,next],null,"linked");
        run([next],"previous_first","linked");
        run([move,{...next,previous:"missing"}],"previous_field","linked");
        run([move,{...next,args:[10,5]}],"argument_count","linked");
        run([move,{...next,previous:"dx",args:[101]}],"range_denied","linked");
        run([move,{key:"flag",args:[],previous:"x"}],"previous_type","linked");
        run([{key:"signed",args:["1"]},{key:"wide",args:[],previous:"x"}],"previous_type","linked");
        // Request-level failures have no offending step. No Worker is issued.
        for (const [patch,code] of [
            [{tickFuel:"18446744073709551616"},"tick_fuel"],
            [{generation:2**53},"snapshot_generation"],
            [{mode:"batch"},"budget_mode"],
            [{steps:[]},"step_count"],
            [{plans:Array(3).fill(cases[3].request.plans[0])},"plan_count"],
            [{steps:Array(4097).fill(move)},"step_count"],
            [{plans:[]},"plan_count"]
        ]) {
            fs.writeFileSync(pathToRequest,JSON.stringify({...cases[3].request,...patch}));
            const res = spawnSync(cli,["preflight",dir,"--target","typed-worker",
                "--snapshot",pathToRequest,"--json"],{encoding:"utf8"});
            assert.equal(res.status,3);
            assert.deepEqual(JSON.parse(res.stdout).diagnostics,[{code,index:null,plan:null}]);
        }
        // Exercise the real CLI with the same payload sizes as the browser codecs.
        for (const [mode,overhead] of [["batch",8],["fuelBatch",16],["session",12],["linked",16]]) {
            const plan = {key:"ledger",generation:7,deployment_digest:bundles.ledger.run.deployment_digest};
            for (const delta of [-1,0,1]) {
                const packet = n=>({key:"ledger",args:[{hex:"00".repeat(n)}]});
                const steps = Array(4096).fill(packet(256-overhead));
                steps[4095] = packet(256-overhead+delta);
                const request = {...cases[3].request,mode,plans:[plan],steps};
                if (mode==="batch") delete request.tickFuel;
                fs.writeFileSync(pathToRequest,JSON.stringify(request));
                const res = spawnSync(cli,["preflight",dir,"--target","typed-worker",
                    "--snapshot",pathToRequest,"--json"],{encoding:"utf8"});
                assert.equal(res.status,delta>0 ? 3 : 0,res.stderr+res.stdout);
                const report = JSON.parse(res.stdout);
                assert.equal(report.payload_bytes,1048576+delta);
                assert.equal(report.compatible,delta<=0);
                if (delta>0) assert.deepEqual(report.diagnostics,
                    [{code:"payload_limit",index:4095,plan:"ledger"}]);
            }
        }
        const linked = require("./verify-linked.cjs").linkedCases(cli,dir);
        const forecasts = require("./verify-forecast.cjs").forecastCases(sdk,dir,bundles);
        return {cases,bundles,linked,forecasts,modules:require("./verify-inputs.cjs").generateInputs(sdk,dir,bundles)};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function compareSnapshots({cases,bundles,modes}) {
    const {TypedPlanSession,TypedWorker} = await import("./typed-client.mjs");
    const {modes:generated,requireWorkerMode} = await import("./worker-compat.mjs");
    const {packRows,packSteps,executeRows,executeSteps} = await import("./typed-batch.mjs");
    const legacy = {schema:"brownie.targets/1",web_features:["typed-worker"],
        targets:{"typed-worker":{interface:"typed"}}};
    function reject(fn,kind) {
        try { fn(); } catch (e) { if (e instanceof kind) return; throw e; }
        throw Error("unexpected Worker mode acceptance");
    }
    for (const [mode,limits] of Object.entries(modes)) {
        if (JSON.stringify(generated[mode])!==JSON.stringify(limits)) throw Error("generated limits drift");
        const target = value=>({...legacy,web_features:["typed-worker","linked-session"],execution_modes:{"typed-worker":{[mode]:value}}});
        requireWorkerMode(target(limits),mode);
        if (mode==="linked") {
            reject(()=>requireWorkerMode({...target(limits),web_features:["typed-worker"]},mode),RangeError);
            reject(()=>requireWorkerMode(target({...limits,replay:false}),mode),RangeError);
        }
        reject(()=>requireWorkerMode(target({...limits,header:99}),mode),RangeError);
        if (limits.budget==="tick") reject(()=>requireWorkerMode(legacy,mode),RangeError);
        else requireWorkerMode(legacy,mode);
    }
    const params = [["packet","bytes"]];
    const snapshot = {generation:1,plans:[{generation:7,key:"ledger",limits:{input_bytes:261},signature:{params}}]};
    for (const [mode,overhead] of [["batch",8],["fuelBatch",16],["session",12],["linked",16]]) {
        const multi = mode==="session" || mode==="linked", shared = mode==="fuelBatch";
        const pack = rows=>multi ?
            packSteps(snapshot,rows.map(args=>({key:"ledger",args})),4096n,261,mode==="linked").request :
            packRows(params,rows,261,shared ? 4096n : undefined);
        const entered = ()=>{ throw Error("oversized buffer entered VM"); };
        const decode = (req,execute)=>multi ? executeSteps(snapshot,req,[{capped:execute}],261,mode==="linked") :
            executeRows(req,params,7,execute,261,shared);
        const row = delta=>[new Uint8Array(256-overhead+delta)];
        reject(()=>pack([]),RangeError);
        reject(()=>pack(Array(4097).fill(row(0))),RangeError);
        if (pack([row(0)]).buffer.byteLength!==256) throw Error("single packet");
        const rows = Array(4096).fill(row(0));
        for (const delta of [-1,0]) {
            rows[4095] = row(delta);
            const req = pack(rows);
            if (req.buffer.byteLength!==1048576+delta) throw Error("packet boundary");
            let index = 0;
            const result = decode(req,([packet])=>{
                if (packet.length!==rows[index++][0].length) throw Error("packet length drift");
                return {outcome:"return",fuel_used:1};
            });
            if (!result.committed || index!==4096) throw Error("incomplete boundary decode");
            reject(()=>decode({...req,buffer:new ArrayBuffer(1048577)},entered),TypeError);
        }
        rows[4095] = row(1);
        reject(()=>pack(rows),RangeError);
    }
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
        const multi = mode==="session" || mode==="linked";
        const session = multi ? new TypedPlanSession() : new TypedWorker();
        const options = {tickTimeoutMs};
        if (request.tickFuel) options.tickFuel = BigInt(request.tickFuel);
        let admitted;
        try {
            let result;
            if (multi) {
                const snapshot = await session.prepare({generation,plans});
                result = mode==="linked" ? await session.tickLinked(snapshot,steps,options) :
                    await session.tick(snapshot,steps,options);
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
