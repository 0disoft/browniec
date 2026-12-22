// Serve only the unpacked browser payload. No checkout routes or test Workers.
const {chromium} = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");

async function exercise(bundle) {
    const {TypedWorker} = await import("./brownie.mjs");
    const session = new TypedWorker();
    const options = {batch:true,tickTimeoutMs:1000};
    const row = [10,-3];
    const rows = Array.from({length:1000},()=>row);
    try {
        const first = await session.prepare(bundle);
        const pending = session.tickMany(first,rows,options);
        session.cancel();
        try {
            await pending;
            throw Error("cancelled batch returned");
        } catch (error) {
            if (error.name!=="AbortError") throw error;
        }
        if (session.plan) throw Error("cancelled plan still active");
        const plan = await session.recover();
        if (plan===first || plan.generation!==first.generation ||
            plan.deployment_digest!==first.deployment_digest) throw Error("bad recovery");
        try {
            await session.tick(first,row);
            throw Error("stale plan accepted");
        } catch (error) {
            if (error.message!=="stale or unapproved plan") throw error;
        }
        const good = await session.tickMany(plan,rows,options);
        if (!good.committed || good.events.length!==rows.length ||
            !good.events.every(e=>e.outcome==="return" && e.value===7 && e.fuel_used===5))
            throw Error("wrong movement batch");
        const bad = await session.tickMany(plan,[row,[2147483647,1],row],options);
        if (bad.committed || bad.events || bad.index!==1 || bad.event.outcome!=="trap" ||
            bad.event.value!==null || bad.event.error!==6 || bad.event.fuel_used!==4)
            throw Error("partial output on overflow");
        const after = await session.tick(plan,row);
        if (after.value!==7 || after.fuel_used!==5) throw Error("plan lost after guest trap");
        return good.events.length;
    } finally { session.close(); }
}

async function handoff({move,damage,targets,version}) {
    const {TypedPlanSession} = await import("./typed-client.mjs");
    const {runExample} = await import("./worker-example.mjs");
    const {recordWorkerTick} = await import("./typed-replay.mjs");
    const {requireWorkerMode} = await import("./worker-compat.mjs");
    requireWorkerMode(targets,"session");
    const session = new TypedPlanSession();
    try {
        const result = await runExample(session,move,damage);
        if (!result.committed || result.events.map(e=>e.value).join()!=="7,68,34") throw Error("example failed");
        const plans = [{key:"grant",bundle:move},{key:"damage",bundle:damage}];
        const snapshot = await session.prepare({generation:2,plans});
        const steps = [{key:"grant",args:[10,-3]},{key:"damage",args:[80,12]}];
        const request = {schema:"brownie.worker-snapshot/1",mode:"session",generation:2,steps,
            plans:plans.map(({key,bundle})=>({key,generation:bundle.run.generation,
                deployment_digest:bundle.run.deployment_digest})),tickTimeoutMs:1000,tickFuel:"10"};
        const linked = version!=="3.60.0";
        if (linked) {
            requireWorkerMode(targets,"linked");
            request.mode = "linked";
            steps[1] = {key:"damage",previous:"hit",args:[80]};
        } else {
            try {
                requireWorkerMode(targets,"linked");
                throw Error("unsupported link accepted");
            } catch (error) { if (!(error instanceof RangeError)) throw error; }
        }
        const options = {tickTimeoutMs:1000,tickFuel:10n};
        const capture = await recordWorkerTick(session,snapshot,steps.map((s,i)=>({...s,input:"r"+i})),
            {...options,includeInputs:true,...(linked ? {linked:true} : {})});
        if (capture.observed?.values.join()!==(linked ? "7,73" : "7,68")) throw Error("recording failed");
        const samples = {};
        const independent = [{key:"grant",args:[10,-3]},{key:"damage",args:[80,12]}];
        for (const mode of (linked ? ["tick","tickLinked"] : ["tick"])) {
            const rows = mode==="tick" ? independent : steps;
            const times = [];
            for (let i=0;i<35;i++) {
                const start = performance.now();
                const result = await session[mode](snapshot,rows,options);
                const elapsed = performance.now()-start;
                if (!result.committed || result.spent!==10n || result.events[0].value!==7 ||
                    result.events[1].value!==(mode==="tick" ? 68 : 73)) throw Error("consumer tick drift");
                if (i>=5) times.push(elapsed);
            }
            samples[mode] = times;
        }
        return {...capture,request,samples,diagnostic:capture.diagnostics[0]};
    } finally { session.close(); }
}

async function main() {
    const read = name=>fs.readFileSync("web/"+name);
    const grant = name=>JSON.parse(fs.readFileSync("grant/"+name+".json"));
    const {policy} = grant("policy.draft");
    assert.deepEqual(policy.capabilities,[]);
    assert.equal(policy.limits.fuel,5);
    const bundle = {source:read("move_x_v1.brc").toString(),policy,
        run:grant("run"),deployment:grant("deployment")};
    const served = new Set();
    const server = http.createServer((req,res)=>{
        if (req.url==="/") return res.writeHead(200,{"Content-Type":"text/html"}).end("<!doctype html>");
        const name = req.url.slice(1);
        if (!/^[a-z0-9_-]+\.(mjs|wasm)$/.test(name) || !fs.existsSync("web/"+name))
            return res.writeHead(404).end();
        served.add(name);
        res.writeHead(200,{"Content-Type":name.endsWith(".wasm")?"application/wasm":"text/javascript"});
        res.end(read(name));
    });
    await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
    let browser;
    try {
        browser = await chromium.launch({channel:"chrome",headless:true});
        const page = await browser.newPage();
        await page.goto("http://127.0.0.1:"+server.address().port);
        assert.equal(await page.evaluate(exercise,bundle),1000);
        const damageFile = name=>JSON.parse(fs.readFileSync("damage/"+name+".json"));
        const damage = {source:read("damage_v1.brc").toString(),policy:damageFile("policy.draft").policy,
            run:damageFile("run"),deployment:damageFile("deployment")};
        const version = JSON.parse(read("build.json")).brownie;
        const capture = await page.evaluate(handoff,{move:bundle,damage,version,targets:JSON.parse(read("targets.json"))});
        fs.writeFileSync("samples.json",JSON.stringify({version,chrome:browser.version(),
            cpu:require("node:os").cpus()[0].model,linked:capture.request.mode==="linked",
            milliseconds:capture.samples}));
        for (const name of ["request","diagnostic","bindings","tick","observed","inputs"])
            fs.writeFileSync(name+".json",JSON.stringify(capture[name]));
        for (const name of ["typed-client.mjs","typed-worker.mjs","typed-batch.mjs",
            "typed-cells.mjs","scalar.mjs","scalar.wasm"]) assert.ok(served.has(name),name);
        console.log("PASS external Chrome",browser.version(),"cancel, recover, 1000 rows and atomic stop");
    } finally {
        server.close();
        await browser?.close();
    }
}

main().catch(error=>{ console.error(error); process.exitCode=1; });
