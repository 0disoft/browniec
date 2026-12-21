// Run against a staged SDK. One Chrome process, fresh plans for each round.
const {chromium} = require("playwright");
const {execFileSync} = require("node:child_process");
const fs = require("node:fs"), os = require("node:os"), path = require("node:path");
const http = require("node:http");

async function measure({mode,count,scenario,grants,memoryBytes,samples}) {
    const check = ok=>{ if (!ok) throw Error("invalid benchmark result"); };
    const {TypedWorker,TypedPlanSession} = await import("./typed-client.mjs");
    const {inspect} = await import("./scalar.mjs");
    const stop = scenario==="stop" ? Math.floor(count/2) : -1;
    const keys = Array.from({length:count},(_,i)=>scenario==="alternate" && i%2 ? "damage" : "move");
    const rows = keys.map((_,i)=>i===stop ? [2147483647,1] : [10,3]);
    const steps = rows.map((args,i)=>({key:keys[i],args,cap:5}));
    const shared = {tickTimeoutMs:60000,tickFuel:BigInt(count*5)};
    const packed = {batch:true,tickTimeoutMs:60000};
    const options = mode==="rows" ? {tickTimeoutMs:60000} : mode==="batch" ? packed : {...packed,...shared};
    const Native = window.Worker;
    let messages = 0, transferred = 0, prepares = 0, peak = 0;
    window.Worker = class extends Native {
        postMessage(m,...rest) {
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
            const plan = session ? await worker.prepare({generation:1,plans:Object.entries(grants).map(
                ([key,bundle])=>({key,bundle}))}) : await worker.prepare(grants.move);
            instances = session ? plan.plans.length : 1;
            run = session ? ()=>worker.tick(plan,steps,shared) : ()=>worker.tickMany(plan,rows,options);
            validate = r=>{
                if (stop<0) check(r.committed && r.events.length===count &&
                    r.events.every((e,i)=>e.value===(keys[i]==="damage"?7:13) && e.fuel_used===5));
                else check(!r.committed && !r.events && r.index===stop && r.event.error===6 && r.event.fuel_used===4);
                if (session || mode==="fuelBatch") check(r.spent===BigInt(stop<0?5*count:5*stop+4));
            };
        }
        const prepareMs = now()-start;
        const counts = [];
        const times = [];
        for (let i=0;i<=samples;i++) {
            messages=transferred=0;
            const begin = now();
            const result = raw ? run() : await run();
            times.push(now()-begin);
            validate(result);
            counts.push([messages,transferred]);
            peak = Math.max(peak,performance.memory?.usedJSHeapSize ?? 0);
        }
        check(counts.every(([n,b])=>n===counts[0][0] && b===counts[0][1]));
        check(prepares===(raw?0:1));
        const firstMs = times.shift();
        times.sort((a,b)=>a-b);
        const percentile = q=>times[Math.ceil(q*times.length)-1];
        return {mode,count,scenario,prepareMs,firstMs,p50:percentile(.5),p95:percentile(.95),p99:percentile(.99),
            messages:counts[0][0],transferBytes:counts[0][1],prepareMessages:prepares,instances,
            wasmBytes:instances*memoryBytes,mainHeapPeak:peak || null};
    } finally { worker?.close(); window.Worker=Native; }
}

async function main() {
    const root = path.resolve(process.argv[2]), web=path.join(root,"web");
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-measure-"));
    const json = file=>JSON.parse(fs.readFileSync(file));
    const record = json(path.join(web,"build.json"));
    const server = http.createServer(({url},res)=>{
        if (url==="/") return res.writeHead(200,{"Content-Type":"text/html","Cross-Origin-Opener-Policy":"same-origin",
            "Cross-Origin-Embedder-Policy":"require-corp"}).end("<!doctype html>");
        if (!/^\/[a-z-]+\.(mjs|wasm)$/.test(url)) return res.writeHead(404).end();
        res.writeHead(200,{"Content-Type":url.endsWith(".wasm")?"application/wasm":"text/javascript",
            "Cross-Origin-Embedder-Policy":"require-corp"}).end(fs.readFileSync(path.join(web,url)));
    });
    let browser;
    try {
        const grants = {};
        for (const [key,name] of [["move","move_x_v1"],["damage","damage_v1"]]) {
            const src=path.join(web,name+".brc"), dir=path.join(tmp,key);
            execFileSync(path.join(root,"native/bin/brownie"),["prepare",src,"--output",dir,"--require-proof","--fuel","5"]);
            grants[key]={source:fs.readFileSync(src,"utf8"),deployment:json(dir+"/deployment.json"),
                policy:json(dir+"/policy.draft.json").policy,run:json(dir+"/run.json")};
        }
        await new Promise(r=>server.listen(0,"127.0.0.1",r));
        browser=await chromium.launch({channel:"chrome",headless:true,args:["--enable-precise-memory-info"]});
        const page=await browser.newPage();
        await page.goto("http://127.0.0.1:"+server.address().port);
        const samples=100;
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
