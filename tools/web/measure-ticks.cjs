// Run against a staged SDK. One Chrome process, fresh plans for each round.
const {chromium} = require("playwright");
const {execFileSync} = require("node:child_process");
const fs = require("node:fs"), os = require("node:os"), path = require("node:path");
const http = require("node:http");

async function measure({mode,count,scenario,grants,memoryBytes,samples,probe=false,shareModule=false,compareReplies=false,packedResults=false}) {
    const check = ok=>{ if (!ok) throw Error("invalid benchmark result"); };
    const {TypedWorker,TypedPlanSession} = await import("./typed-client.mjs");
    const {inspect} = await import("./scalar.mjs");
    const stop = scenario==="stop" ? Math.floor(count/2) : -1;
    const binary = scenario==="bytes";
    const bound = binary ? 99 : 5;
    const used = binary ? 98 : 5;
    const keys = Array.from({length:count},(_,i)=>binary ? "ledger" : scenario==="alternate" && i%2 ? "damage" : "move");
    const rows = keys.map((_,i)=>binary ? [Uint8Array.of(70,66,1,1,1,2,0,3,144)] : i===stop ? [2147483647,1] : [10,3]);
    const steps = rows.map((args,i)=>({key:keys[i],args,cap:bound}));
    const shared = {tickTimeoutMs:60000,tickFuel:BigInt(count*bound)};
    const packed = {batch:true,tickTimeoutMs:60000};
    const options = mode==="rows" ? {tickTimeoutMs:60000} : mode==="batch" ? packed : {...packed,...shared};
    if (packedResults) {
        shared.packedResults = true;
        options.packedResults = true;
    }
    let replyBytes = 0;
    const Native = window.Worker;
    let active;
    let messages = 0, transferred = 0, prepares = 0, peak = 0;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            if (compareReplies) this.addEventListener("message",({data})=>{
                replyBytes = data.result?.buffer?.byteLength ?? 0;
            });
        }
        postMessage(m,...rest) {
            active = this;
            if (m.op==="prepare" || m.op==="prepareSession") prepares++;
            else { messages++; transferred+=m.args.buffer?.byteLength ?? 0; }
            super.postMessage(m,...rest);
        }
    };
    const now = ()=>performance.now();
    const session = mode==="session", raw = mode==="wasm";
    const worker = raw ? null : session ? new TypedPlanSession() : new TypedWorker();
    try {
        let run, validate, instances;
        const start = now();
        if (raw) {
            // Direct scalar VM baseline: no Worker or message serialization.
            const module = await inspect(await (await fetch("./scalar.wasm")).arrayBuffer());
            const plans = {};
            for (const key of new Set(keys)) {
                const {exports:e} = await WebAssembly.instantiate(module);
                e.emscripten_stack_init();
                e.__set_stack_limits(e.emscripten_stack_get_base(),16);
                e._initialize();
                check(e.memory.buffer.byteLength===memoryBytes);
                const {source,deployment} = grants[key];
                const wire = [1,2];
                for (const name of [deployment.rule,...deployment.inputs.map(p=>p.name)]) {
                    if (wire.length>2) wire.push(1);
                    wire.push(name.length,...new TextEncoder().encode(name));
                }
                e.fairy_begin();
                for (const b of new TextEncoder().encode(source)) e.fairy_push(b);
                const view = new DataView(e.memory.buffer,e.fairy_inputs(),16);
                new Uint8Array(e.memory.buffer,view.byteOffset,wire.length).set(wire);
                check(e.scalar_prepare(5,wire.length)===0 && e.fairy_bound()===5);
                plans[key] = {e,view,g:e.fairy_generation()};
            }
            instances = Object.keys(plans).length;
            const inputs = rows.map(([a,b],i)=>({...plans[keys[i]],a:BigInt(a),b:BigInt(b)}));
            run = ()=>{
                let sum=0;
                for (let i=0;i<count;i++) {
                    const {e,view,g,a,b} = inputs[i];
                    view.setBigInt64(0,a,true);
                    view.setBigInt64(8,b,true);
                    if (e.scalar_tick(g,2)!==0) throw Error("VM rejected");
                    if (e.fairy_event(4)) return [i,e.fairy_event(4),e.fairy_event(2)];
                    sum+=e.fairy_event(0);
                }
                return sum;
            };
            const expected = keys.reduce((n,k)=>n+(k==="damage"?7:13),0);
            validate = r=>check(stop<0 ? r===expected : r[0]===stop && r[1]===6 && r[2]===4);
        } else {
            const plan = session ? await worker.prepare({generation:1,...(shareModule ? {shareModule:true} : {}),plans:Object.entries(grants).map(
                ([key,bundle])=>({key,bundle}))}) : await worker.prepare(grants[keys[0]]);
            instances = session ? plan.plans.length : 1;
            run = session ? ()=>worker.tick(plan,steps,shared) : ()=>worker.tickMany(plan,rows,options);
            validate = r=>{
                if (stop<0) check(r.committed && r.events.length===count &&
                    r.events.every((e,i)=>e.outcome==="return" && e.value===(binary?1536n:keys[i]==="damage"?7:13) && e.fuel_used===used));
                else check(!r.committed && !r.events && r.event.outcome==="trap" && r.index===stop && r.event.error===6 && r.event.fuel_used===4);
                if (session || mode==="fuelBatch") check(r.spent===BigInt(stop<0?used*count:5*stop+4));
            };
        }
        const prepareMs = now()-start;
        const counts = [];
        const times = [], host = [];
        for (let i=0;i<=samples;i++) {
            messages=transferred=0;
            const begin = now();
            const result = raw ? run() : await run();
            const end = now();
            times.push(end-begin);
            if (probe) host.push({pack:globalThis.packMs,check:end-globalThis.receivedAt});
            validate(result);
            if (compareReplies)
                check(replyBytes===(packedResults && stop<0 && count>=256 ? count*20 : 0));
            counts.push([messages,transferred]);
            peak = Math.max(peak,performance.memory?.usedJSHeapSize ?? 0);
        }
        check(counts.every(([n,b])=>n===counts[0][0] && b===counts[0][1]));
        check(prepares===(raw?0:1));
        const firstMs = times.shift();
        const mean = values=>values.reduce((a,b)=>a+b,0)/values.length;
        const meanMs = mean(times);
        let phases;
        if (probe) {
            const trace = await new Promise((resolve,reject)=>{
                const timer = setTimeout(()=>reject(Error("missing Worker profile")),5000);
                active.onmessage = ({data})=>{ clearTimeout(timer); resolve(data); };
                Native.prototype.postMessage.call(active,{op:"profileRead"});
            });
            check(trace.linear.length===instances && trace.linear.every(n=>n===memoryBytes));
            check(trace.samples.length===samples+1);
            const totals = {pack:0,decode:0,write:0,wasm:0,read:0,assemble:0,post:0,check:0};
            for (let i=1;i<=samples;i++) {
                const row = {...host[i],...trace.samples[i]};
                check(row.calls===(stop<0 ? count : stop+1));
                for (const key of Object.keys(totals)) {
                    check(Number.isFinite(row[key]) && row[key]>=-1e-6);
                    totals[key]+=row[key];
                }
            }
            phases = Object.fromEntries(Object.entries(totals).map(([k,v])=>[k,v/samples]));
            phases.residual = meanMs-Object.values(phases).reduce((a,b)=>a+b,0);
        }
        times.sort((a,b)=>a-b);
        const percentile = q=>times[Math.ceil(q*times.length)-1];
        return {mode,count,scenario,...(compareReplies?{replyBytes}:{}),...(probe?{phases}:{}),meanMs,prepareMs,firstMs,p50:percentile(.5),p95:percentile(.95),p99:percentile(.99),
            messages:counts[0][0],transferBytes:counts[0][1],prepareMessages:prepares,instances,
            wasmBytes:instances*memoryBytes,mainHeapPeak:peak || null};
    } finally { worker?.close(); window.Worker=Native; }
}

// Cross-revision timing control for the two reviewed Brownie 3.70 builds.
// Pin both manifests in either order and verify identical code and rule bytes.
function verifyMigration(web, other) {
    const hash = bytes=>require("node:crypto").createHash("sha256").update(bytes).digest("hex");
    const pins = new Set([
        "098af5d2ef5fe1b9d15c7c725fa82b72dfec3e35c4f316cce7a7494ddfe953a3",
        "4fb2860865da9d5d8c8e7327b9c19f6c77b0eda6ee81a5375646b16d4d354843"
    ]);
    const inputs = [web,other].map(dir=>{
        const bytes = fs.readFileSync(path.join(dir,"build.json"));
        if (!pins.delete(hash(bytes))) throw Error("unreviewed migration pair");
        const record = JSON.parse(bytes);
        const files = fs.readdirSync(dir).filter(n=>/\.(mjs|wasm|brc)$/.test(n)).sort();
        const assets = files.map(name=>{
            const digest = hash(fs.readFileSync(path.join(dir,name)));
            if (digest !== record.sha256[name]) throw Error("migration asset mismatch: "+name);
            return [name,digest];
        });
        return {revision:record.fairyRevision,assets};
    });
    if (inputs[0].assets.length!==32 || JSON.stringify(inputs[0].assets)!==JSON.stringify(inputs[1].assets))
        throw Error("migration requires identical executable assets and rules");
    return inputs.map(input=>input.revision);
}

async function main() {
    const root = path.resolve(process.argv[2]), web=path.join(root,"web");
    const json = file=>JSON.parse(fs.readFileSync(file));
    const record = json(path.join(web,"build.json"));
    const profile = process.argv.includes("--profile");
    const migration = process.argv.includes("--migration-pair");
    const compare = process.argv.indexOf(migration ? "--migration-pair" : "--compare-web");
    const other = compare<0 ? null : path.resolve(process.argv[compare+1]);
    const compareReplies = process.argv.includes("--packed-results");
    const preparation = process.argv.includes("--prepare-pairs");
    if (migration && (process.argv.includes("--compare-web") || preparation || compareReplies || profile))
        throw Error("migration pairing is a separate uninstrumented comparison");
    const revisions = migration && verifyMigration(web,other);
    if (preparation && (!other || compareReplies)) throw Error("expected two SDKs for preparation");
    if (preparation && !json(path.join(other,"targets.json")).web_features.includes("shared-module"))
        throw Error("candidate does not declare shared-module support");
    if (compareReplies && !other) throw Error("--packed-results requires --compare-web");
    if (profile && other) throw Error("compare only without probes");
    const candidate = other && json(path.join(other,"build.json"));
    if (candidate && (candidate.memoryBytes!==record.memoryBytes ||
        (!migration && candidate.fairyRevision!==record.fairyRevision))) throw Error("incompatible web comparison");
    const assets = profile ? require("./profile-ticks.cjs").probes(web,record) : null;
    const server = http.createServer(({url},res)=>{
        const diagnostic = (profile || other) && url.startsWith("/probe/");
        if (diagnostic) url = url.slice(6);
        if (url==="/") return res.writeHead(200,{"Content-Type":"text/html","Cross-Origin-Opener-Policy":"same-origin",
            "Cross-Origin-Embedder-Policy":"require-corp"}).end("<!doctype html>");
        if (!/^\/[a-z-]+\.(mjs|wasm)$/.test(url)) return res.writeHead(404).end();
        res.writeHead(200,{"Content-Type":url.endsWith(".wasm")?"application/wasm":"text/javascript",
            "Cross-Origin-Embedder-Policy":"require-corp"}).end((diagnostic && assets?.get(url.slice(1))) || fs.readFileSync(path.join(diagnostic && other ? other : web,url)));
    });
    let browser;
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-measure-"));
    try {
        const grants = {};
        for (const [key,name] of [["move","move_x_v1"],["damage","damage_v1"]]) {
            const src=path.join(web,name+".brc"), dir=path.join(tmp,key);
            execFileSync(path.join(root,"native/bin/brownie"),["prepare",src,"--output",dir,"--require-proof","--fuel","5"]);
            grants[key]={source:fs.readFileSync(src,"utf8"),deployment:json(dir+"/deployment.json"),
                policy:json(dir+"/policy.draft.json").policy,run:json(dir+"/run.json")};
        }
        if (profile || (other && !preparation)) {
            const src=path.join(web,"ledger.brc"), dir=path.join(tmp,"ledger");
            execFileSync(path.join(root,"native/bin/brownie"),["prepare",src,"--output",dir,"--require-proof","--input-bytes","9"]);
            grants.ledger={source:fs.readFileSync(src,"utf8"),deployment:json(dir+"/deployment.json"),
                policy:json(dir+"/policy.draft.json").policy,run:json(dir+"/run.json")};
        }
        await new Promise(r=>server.listen(0,"127.0.0.1",r));
        browser=await chromium.launch({channel:"chrome",headless:true,args:["--enable-precise-memory-info"]});
        const page=await browser.newPage();
        await page.goto("http://127.0.0.1:"+server.address().port);
        const samples=100;
        if (profile || other) {
            const diagnostic=await browser.newPage();
            await diagnostic.goto(page.url()+"probe/");
            if (!await page.evaluate(()=>crossOriginIsolated) || !await diagnostic.evaluate(()=>crossOriginIsolated))
                throw Error("profiling needs isolated clocks");
            if (preparation) {
                const rounds = 5, pairs = 12;
                console.log(JSON.stringify({version:record.brownie,candidate:candidate.brownie,
                    experiment:"prepare-pairs",cpu:os.cpus()[0].model,chrome:browser.version(),
                    samples,rounds,pairs,unit:"ms",isolated:true}));
                // Recreate the Worker and approve both rules on every trial.
                for (let round=1;round<=rounds;round++) for (let pair=1;pair<=pairs;pair++) {
                    for (const second of (round+pair)%2 ? [true,false] : [false,true]) {
                        const result = await (second?diagnostic:page).evaluate(measure,{
                            mode:"session",scenario:"alternate",count:1000,grants,shareModule:second,
                            memoryBytes:record.memoryBytes,samples
                        });
                        if (result.instances!==2 || result.messages!==1 || result.transferBytes!==24000)
                            throw Error("unexpected paired preparation");
                        console.log(JSON.stringify({round,pair,candidate:second,...result}));
                    }
                }
                return;
            }
            const meta={version:record.brownie,
                ...(other ? {candidate:candidate.brownie,experiment:compareReplies?"packed-results":candidate.experiment} : {}),cpu:os.cpus()[0].model,chrome:browser.version(),
                ...(migration ? {experiment:"migration-pair",revisions} : {}),
                samples,rounds:5,unit:"ms",isolated:true};
            console.log(JSON.stringify(meta));
            for (let round=1;round<=meta.rounds;round++) for (const count of [1,100,1000,4096])
                for (const scenario of ["same","alternate","stop","bytes"]) {
                    const pair = scenario==="bytes" ? {ledger:grants.ledger,damage:grants.damage} :
                        {move:grants.move,damage:grants.damage};
                    const modes = scenario==="alternate" ? ["session"] : ["session","fuelBatch"];
                    for (const mode of round%2 ? modes : modes.reverse()) {
                        let baseline;
                        for (const second of round%2 ? [false,true] : [true,false]) {
                            const result=await (second?diagnostic:page).evaluate(measure,
                                {mode,count,scenario,grants:pair,memoryBytes:record.memoryBytes,samples,probe:profile && second,
                                compareReplies,packedResults:compareReplies && second});
                            if (result.messages!==1 || (baseline && baseline.transferBytes!==result.transferBytes))
                                throw Error("unexpected request size");
                            baseline=result;
                            console.log(JSON.stringify({round,...(other ? {candidate:second} : {probe:second}),...result}));
                        }
                    }
                }
            return;
        }
        console.log(JSON.stringify({version:record.brownie,cpu:os.cpus()[0].model,chrome:browser.version(),
            samples,rounds:5,unit:"ms",isolated:await page.evaluate(()=>crossOriginIsolated)}));
        for(let round=0;round<5;round++) for (const count of [1,100,1000,4096])
            for (const scenario of ["same","alternate","stop"]) {
                const modes=scenario==="alternate" ? ["session","wasm"] : ["rows","batch","fuelBatch","session","wasm"];
                for(let j=0;j<modes.length;j++) {
                    const mode=modes[(j+round)%modes.length];
                    const result=await page.evaluate(measure,{mode,count,scenario,grants,memoryBytes:record.memoryBytes,samples});
                    console.log(JSON.stringify({round:round+1,...result}));
                }
            }
    } finally { await browser?.close(); server.close(); fs.rmSync(tmp,{recursive:true,force:true}); }
}
main().catch(err=>{console.error(err);process.exitCode=1;});
