// Keep real Workers alive across the host's link changes. Each module URL
// names one immutable session, including the new session on rollback.
const http = require("node:http");
const fs = require("node:fs");
const readline = require("node:readline");
const {chromium} = require("playwright");

async function exercise({path,grant,action}) {
    const sessions = window.sessions ??= new Map();
    if (action==="linked" || action==="no_linked") {
        const base = "/"+path+"/web/";
        const linked = action==="linked";
        if (linked) window.guard = (await import(base+"worker-compat.mjs")).requireWorkerMode;
        const targets = await (await fetch(base+"targets.json")).json();
        window.guard(targets,"session");
        try {
            window.guard(targets,"linked");
            if (!linked) throw Error("silent link downgrade");
        } catch (error) {
            if (linked || !(error instanceof RangeError)) throw error;
        }
        if (!sessions.has(path)) return "unsupported";
        const {TypedPlanSession} = await import(base+"typed-client.mjs");
        const host = new TypedPlanSession();
        try {
            const snap = await host.prepare({generation:grant.run.generation,plans:[{key:"move",bundle:grant}]});
            const first = {key:"move",args:[10,-3]};
            const options = {tickTimeoutMs:1000,tickFuel:10n};
            const independent = await host.tick(snap,[first,first],options);
            if (!independent.committed || independent.events.map(e=>e.value).join()!=="7,7" ||
                independent.spent!==10n) throw Error("independent session failed");
            if (!linked) {
                try {
                    await host.tick(window.previousSnapshot,[first],options);
                    throw Error("candidate snapshot accepted after rollback");
                } catch (err) { if (err.message!=="stale snapshot") throw err; }
                return "unsupported";
            }
            window.previousSnapshot = snap;
            const report = await host.tickLinked(snap,[first,{key:"move",previous:"x",args:[2]}],options);
            if (!report.committed || report.spent!==10n || report.events.map(e=>e.value).join()!=="7,9")
                throw Error("linked handoff failed");
            return "linked";
        } finally { host.close(); }
    }
    if (action==="shared" || action==="no_shared") {
        const base = "/"+path+"/web/";
        if (action==="shared") window.guard = (await import(base+"worker-compat.mjs")).requireWorkerMode;
        const targets = await (await fetch(base+"targets.json")).json();
        if (action==="no_shared") {
            for (const mode of ["fuelBatch","session"]) {
                try { window.guard(targets,mode); }
                catch (err) { if (err instanceof RangeError) continue; throw err; }
                throw Error("silent downgrade");
            }
            window.guard(targets,"batch");
            return "unsupported";
        }
        window.guard(targets,"fuelBatch");
        const {worker,plan} = sessions.get(path);
        const report = await worker.tickMany(plan,[[10,-3],[10,-3]],
            {batch:true,tickTimeoutMs:1000,tickFuel:5n});
        if (report.committed || report.index!==1 || report.spent!==5n || report.events)
            throw Error("shared budget lost");
        return report.event.outcome;
    }
    if (action==="open" || action==="unsupported") {
        if (sessions.has(path)) throw Error("reused session");
        const {TypedWorker} = await import("/"+path+"/web/brownie.mjs");
        const worker = new TypedWorker();
        try {
            const plan = await worker.prepare(grant);
            if (action==="unsupported") throw Error("old Worker accepted policy/5");
            if (plan.generation!==grant.run.generation ||
                plan.deployment_digest!==grant.run.deployment_digest)
                throw Error("approval mismatch");
            for (const earlier of sessions.values()) {
                try {
                    await worker.tick(earlier.plan,[10,-3]);
                    throw Error("foreign handle accepted");
                } catch (err) { if (err.message!=="stale or unapproved plan") throw err; }
            }
            sessions.set(path,{worker,plan});
        } catch (err) {
            const inactive = !worker.plan;
            worker.close();
            if (action==="unsupported" && inactive && err.message==="invalid approval or input")
                return "unsupported";
            throw err;
        }
    }
    const {worker,plan} = sessions.get(path);
    if (action==="relax") {
        for (const mode of ["widen","remove"]) {
            const next = structuredClone(grant);
            if (mode==="widen") next.policy.ranges.x.max++;
            else {
                delete next.policy.ranges;
                next.policy.schema = "brownie.policy/4";
            }
            try {
                await worker.prepare(next);
                throw Error("relaxed policy accepted");
            } catch (err) {
                if (err.message!=="relaxing ranges requires a new generation" ||
                    err.outcome!=="denied" || err.error!==4) throw err;
            }
            if (worker.plan!==plan) throw Error("failed replacement lost active plan");
        }
    }
    // Check every retained plan, both before publication and after rollback.
    for (const {worker,plan} of sessions.values()) {
        if (worker.plan!==plan) throw Error("plan replaced");
        const good = await worker.tick(plan,[10,-3]);
        if (good.generation!==plan.generation || good.outcome!=="return" ||
            good.value!==7 || good.fuel_used!==5) throw Error("movement changed");
        if (plan.generation===2) {
            const bad = await worker.tick(plan,[11,-3]);
            if (bad.outcome!=="denied" || bad.error!==4 ||
                bad.value!==null || bad.fuel_used!==null) throw Error("lost range");
        }
    }
    return Array.from(sessions.values(),s=>s.plan.generation);
}

async function main() {
    const server = http.createServer((req,res)=>{
        if (req.url==="/") return res.writeHead(200,{"Content-Type":"text/html"}).end("<!doctype html>");
        if (!/^\/releases\/session-[\w-]+\/web\/[\w-]+\.(mjs|wasm|json)$/.test(req.url))
            return res.writeHead(404).end();
        fs.readFile("."+req.url,(err,bytes)=>{
            if (err) return res.writeHead(404).end();
            res.writeHead(200,{"Content-Type":req.url.endsWith(".wasm")?"application/wasm":"text/javascript"});
            res.end(bytes);
        });
    });
    await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
    let browser;
    try {
        browser = await chromium.launch({channel:"chrome",headless:true});
        const page = await browser.newPage();
        await page.goto("http://127.0.0.1:"+server.address().port);
        for await (const line of readline.createInterface({input:process.stdin})) {
            const result = await page.evaluate(exercise,JSON.parse(line));
            console.log(JSON.stringify(result));
        }
        await page.evaluate(()=>{ for (const {worker} of window.sessions.values()) worker.close(); });
    } finally {
        server.close();
        await browser?.close();
    }
}

main().catch(error=>{console.error(error); process.exitCode=1;});
