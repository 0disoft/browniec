const assert = require("node:assert/strict");
const {execFileSync,spawnSync} = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

function rangeFixture(sdk) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-ranges-"));
    try {
        const cli = path.join(sdk,"bin/brownie");
        const call = (...args)=>JSON.parse(execFileSync(cli,args,{cwd:dir}));
        const source = "rule walk(x: i32, n: i32): i32 { for i in 0..narrow[index](n) {}\nreturn x }";
        fs.writeFileSync(path.join(dir,"walk.brc"),source);
        fs.writeFileSync(path.join(dir,"ranges.json"),JSON.stringify({n:{min:2,max:8},x:{min:-4,max:-1}}));
        assert.equal(call("analyze","walk.brc").status,"unknown");
        const {analysis} = call("prepare","walk.brc","--ranges","ranges.json","--output","grant");
        assert.equal(analysis.fuel_upper,58);
        const load = name=>JSON.parse(fs.readFileSync(path.join(dir,"grant",name+".json")));
        const data = {source,policy:load("policy.draft").policy,run:load("run"),deployment:load("deployment")};
        fs.writeFileSync(path.join(dir,"grant/policy.json"),JSON.stringify(data.policy));
        const report = call("preflight","grant","--target","typed-worker","--json");
        assert.ok(report.compatible && !report.authorized);
        assert.equal(report.fuel_upper,analysis.fuel_upper);
        const rows = [[-4,2],[-1,8],[-5,2],[0,8],[-2,1],[-2,9]];
        const events = rows.map(([x,n],i)=>{
            fs.writeFileSync(path.join(dir,"row.json"),JSON.stringify({x,n}));
            const result = spawnSync(cli,["run","grant/project.json","--deployment","grant/deployment.json",
                "--policy","grant/policy.json","--run","grant/run.json","--input","row.json"],
                {cwd:dir,encoding:"utf8"});
            if (i<2) {
                assert.equal(result.status,0,result.stderr);
                const event = JSON.parse(result.stdout);
                assert.equal(event.value,x);
                return event;
            }
            assert.equal(result.status,2);
            assert.match(result.stderr,/ABI 5 status 4/);
            return {outcome:"denied",error:4,fuel_used:null,value:null};
        });
        return {data,rows,events,bound:analysis.fuel_upper};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function verifyRanges({data,rows,events,bound}) {
    const {TypedWorker} = await import("./typed-client.mjs");
    const {loadScalar} = await import("./scalar.mjs");
    const check = (ok,label)=>{ if (!ok) throw Error("ranges: "+label); };
    const vm = await loadScalar();
    const signature = {rule:"walk",params:[["x","i32"],["n","i32"]],output:"i32"};
    const ranges = [[0,-4,-1],[1,2,8]];
    const prepare = (items,fuel=bound)=>vm.prepare(data.source,signature,fuel,undefined,items);
    const active = prepare(ranges);
    check(active.status===0 && active.bound===bound,"proof");
    check(prepare([[1,2,8],[1,2,8]]).status===1,"duplicate index");
    check(prepare([[1,8,2]]).status===1,"reversed interval");
    check(prepare(ranges,bound-1).status===4,"short budget");
    check(prepare(undefined).status===4,"missing bounds");
    check(vm.tick(active,rows[1]).value===-1 && vm.tick(active,rows[3]).outcome==="denied","slot retained");

    const session = new TypedWorker();
    const batch = {batch:true,tickTimeoutMs:1000};
    const matches = (e,i)=>Object.entries(events[i]).every(([key,value])=>e[key]===value);
    async function reject(promise) {
        try { await promise; } catch (e) {
            if (e.message==="invalid approval or input" || e.message==="relaxing ranges requires a new generation") return;
            throw e;
        }
        throw Error("accepted invalid approval");
    }
    try {
        const plan = await session.prepare(data);
        check(plan.bound===bound && Object.isFrozen(plan.ranges.n),"approved ranges");
        for (const [i,row] of rows.entries()) {
            check(matches(await session.tick(plan,row),i),"Linux parity "+i);
            if (i<2) continue;
            for (const options of [undefined,batch]) {
                const stop = await session.tickMany(plan,[rows[0],row,rows[1]],options);
                check(!stop.committed && !stop.events && stop.index===1 && matches(stop.event,i),"stop "+i);
            }
        }
        const good = await session.tickMany(plan,rows.slice(0,2),batch);
        check(good.committed && good.events.length===2 && good.events.every(matches),"packed endpoints");
        for (const mutate of [
            b=>delete b.policy.ranges,
            b=>b.policy.ranges={},
            b=>b.policy.ranges.extra={min:0,max:1},
            b=>b.policy.ranges.x={min:-1,max:-4},
            b=>b.policy.ranges.x.min=-2147483649,
            b=>b.policy.ranges.n.max=2147483648,
            b=>b.policy.ranges.n.max=8.5,
            b=>b.policy.ranges.n.min=true,
            b=>b.policy.ranges.x.min="-4",
            b=>b.policy.ranges.x.extra=1,
            b=>b.policy.schema="brownie.policy/4",
            b=>delete b.policy.ranges.x,
            b=>b.run.limits.fuel--,
            b=>b.policy=JSON.stringify(b.policy).replace('"min":2','"min":1,"min":2'),
            b=>b.policy=JSON.stringify(b.policy).replace('"min":2','"min":2.00000000000000001'),
        ]) {
            const b = structuredClone(data);
            mutate(b);
            await reject(session.prepare(b));
            check(session.plan===plan && matches(await session.tick(plan,rows[3]),3),"failed replacement");
        }
        const text = JSON.stringify(data.policy);
        const next = await session.prepare({...data,policy:text});
        const pending = session.tickMany(next,rows,batch);
        session.cancel();
        try { await pending; throw Error("cancel ignored"); }
        catch (e) { if (e.name!=="AbortError") throw e; }
        // Corrupt only the outgoing recovery copy. Each fresh Worker must
        // reject it without damaging the trusted snapshot retained by the host.
        const Native = window.Worker;
        try {
            for (const mutate of [
                b=>b.source+=" ",
                b=>b.policy=JSON.stringify({...data.policy,ranges:{}}),
                b=>b.policy=JSON.stringify({...data.policy,capabilities:["file"]}),
            ]) {
                window.Worker = class extends Native {
                    postMessage(message,...rest) {
                        const copy = structuredClone(message);
                        if (copy.op==="prepare") mutate(copy.args);
                        super.postMessage(copy,...rest);
                    }
                };
                await reject(session.recover());
                check(!session.plan,"recovery activated invalid grant");
            }
        } finally { window.Worker = Native; }
        const restored = await session.recover();
        check(restored!==next && restored.bound===bound && restored.ranges.x.min===-4,"reproved");
        const report = await session.tickMany(restored,[rows[0],rows[3]],batch);
        check(!report.committed && report.index===1 && matches(report.event,3),"restored guard");
        const full = structuredClone(data);
        full.policy.generation = full.run.generation = 2;
        full.policy.ranges.x = {min:-2147483648,max:2147483647};
        const updated = await session.prepare(full);
        for (const x of [-2147483648,2147483647])
            check((await session.tick(updated,[x,8])).value===x,"signed extremes");
        return {bound,rows:rows.length};
    } finally { session.close(); }
}

module.exports = {rangeFixture,verifyRanges};
