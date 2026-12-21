const assert = require("node:assert/strict");
const {execFileSync,spawnSync} = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

function wideFixture(dir,generation,kind,min,max,values) {
    const cli = path.join(dir,"bin/brownie");
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-wide-"));
    try {
        const call = (...args)=>execFileSync(cli,args,{cwd,encoding:"utf8"});
        const source = `rule wide(x: ${kind}): ${kind} { return x }`;
        fs.writeFileSync(path.join(cwd,"wide.brc"),source);
        fs.writeFileSync(path.join(cwd,"limits.json"),`{"x":{"min":${min},"max":${max}}}`);
        const {analysis} = JSON.parse(call("prepare","wide.brc","--generation",String(generation),"--ranges","limits.json","--output","grant"));
        const load = name=>JSON.parse(fs.readFileSync(path.join(cwd,"grant",name+".json")));
        const raw = load("policy.draft").policy;
        // Reinsert exact tokens, since JSON.parse rounds wide endpoints.
        raw.ranges.x = {min:String(min),max:String(max)};
        const policy = JSON.stringify(raw).replace(/"(-?[0-9]+)"/g,"$1");
        fs.writeFileSync(path.join(cwd,"grant/policy.json"),policy);
        const preflight = JSON.parse(call("preflight","grant","--target","typed-worker","--json"));
        assert.ok(preflight.compatible && !preflight.authorized && preflight.fuel_upper===analysis.fuel_upper);
        fs.writeFileSync(path.join(cwd,"request.json"),JSON.stringify({
            schema:"brownie.worker-snapshot/1",mode:"session",generation:1,tickFuel:"100",tickTimeoutMs:500,
            plans:[{key:"grant",generation,deployment_digest:load("run").deployment_digest}],
            steps:[{key:"grant",args:[String(min)]}]
        }));
        const summary = JSON.parse(call("preflight",".","--target","typed-worker","--snapshot","request.json","--json"));
        assert.deepEqual(summary.plans.grant.ranges.x,{min:String(min),max:String(max)});
        const events = values.map(x=>{
            fs.writeFileSync(path.join(cwd,"row.json"),`{"x":${x}}`);
            const r = spawnSync(cli,["run","grant/project.json","--deployment","grant/deployment.json",
                "--policy","grant/policy.json","--run","grant/run.json","--input","row.json"],{cwd,encoding:"utf8"});
            if (x<min || x>max) {
                assert.equal(r.status,2);
                assert.match(r.stderr,/ABI 5 status 4/);
                return {outcome:"denied",value:null,error:4,fuel_used:null};
            }
            assert.equal(r.status,0,r.stderr);
            const event = JSON.parse(r.stdout.replace(/("value"\s*:\s*)(-?\d+)/,'$1"$2"'));
            assert.equal(event.value,String(x));
            assert.equal(event.outcome,"return");
            return {outcome:event.outcome,error:event.error,value:event.value,fuel_used:event.fuel_used};
        });
        return {data:{source,policy,run:load("run"),deployment:load("deployment")},
            kind,min:String(min),max:String(max),values:values.map(String),events,bound:analysis.fuel_upper};
    } finally { fs.rmSync(cwd,{recursive:true,force:true}); }
}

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
        const sign = 1n<<63n, end = (1n<<64n)-1n;
        const wide = [
            wideFixture(sdk,1,"i64",-sign,sign-2n,[-sign,sign-2n,-1n,0n,sign-1n]),
            wideFixture(sdk,2,"i64",-sign+1n,sign-1n,[-sign+1n,sign-1n,-sign]),
            wideFixture(sdk,3,"u64",sign-1n,end,[sign-1n,end,sign,sign-2n,0n]),
            wideFixture(sdk,4,"u64",0n,end-1n,[0n,end-1n,sign,end]),
        ];
        return {data,rows,events,bound:analysis.fuel_upper,wide};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function verifyRanges({data,rows,events,bound,wide}) {
    const {TypedWorker,cellFromJSON,cellToJSON} = await import("./typed-client.mjs");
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

    check(vm.tickCapped(active,rows[1],bound-1).outcome==="deferred" &&
        vm.tickCapped(active,rows[3],bound).outcome==="denied" &&
        vm.tickCapped(active,rows[1],bound).value===-1,"capped ranges");
    const session = new TypedWorker();
    const batch = {batch:true,tickTimeoutMs:1000};
    const matches = (e,i)=>Object.entries(events[i]).every(([key,value])=>e[key]===value);
    async function reject(promise) {
        try { await promise; } catch (e) {
            check(e.outcome==="denied" && e.error===4,"denial status");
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
            for (const options of [undefined,batch,{...batch,tickFuel:BigInt(bound)}]) {
                const stop = await session.tickMany(plan,[rows[0],row,rows[1]],options);
                check(!stop.committed && !stop.events && stop.index===1 && matches(stop.event,i),"stop "+i);
                if (options?.tickFuel) check(stop.spent===BigInt((await session.tick(plan,rows[0])).fuel_used),
                    "denial charge");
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
        for (const test of wide) {
            const {kind,data,events,values,bound} = test;
            const low = BigInt(test.min), high = BigInt(test.max);
            const rows = values.map(x=>[cellFromJSON(kind,x)]);
            const direct = vm.prepare(data.source,{rule:"wide",params:[["x",kind]],output:kind},
                data.run.limits.fuel,undefined,[[0,low,high]]);
            const plan = await session.prepare(data);
            check(plan.bound===bound && direct.bound===bound && plan.ranges.x.min===low &&
                plan.ranges.x.max===high,"exact "+kind);
            function compare(event,i) {
                const want = events[i];
                if (event.outcome==="return") check(cellToJSON(kind,event.value)===want.value,"wire integer");
                check(event.outcome===want.outcome && event.error===want.error &&
                    event.fuel_used===want.fuel_used && event.value===(want.value===null ? null : BigInt(want.value)),
                    kind+" event "+i);
            }
            for (const [i,row] of rows.entries()) {
                compare(vm.tick(direct,row),i);
                compare(vm.tickCapped(direct,row,bound),i);
                compare(await session.tick(plan,row),i);
                const result = await session.tickMany(plan,[rows[0],row,rows[1]],batch);
                if (events[i].outcome==="denied") {
                    check(!result.committed && result.index===1 && !result.events,"atomic stop");
                    compare(result.event,i);
                } else {
                    check(result.committed && result.events.length===3,"committed batch");
                    compare(result.events[0],0);
                    compare(result.events[1],i);
                    compare(result.events[2],1);
                }
            }
            const text = data.policy;
            const object = JSON.parse(text);
            object.ranges.x = {min:test.min,max:test.max};
            const big = structuredClone(object);
            big.ranges.x = {min:low,max:high};
            const bigPlan = await session.prepare({...data,policy:big});
            compare(await session.tick(bigPlan,rows[0]),0);
            const exact = await session.prepare({...data,policy:object});
            check(exact.ranges.x.min===low && exact.ranges.x.max===high,"decimal strings");
            for (const token of ['true','1.0','1e0','"1e0"','"01"','"1.0"','" 2"','null',
                kind==="i64" ? '"-9223372036854775809"' : '"-1"',
                kind==="i64" ? '9223372036854775808' : '18446744073709551616']) {
                const policy = text.replace('"min":'+test.min,'"min":'+token);
                await reject(session.prepare({...data,policy}));
            }
            await reject(session.prepare({...data,policy:text.replace('"min":','"m\\u0069n":0,"min":')}));
            await reject(session.prepare({...data,policy:JSON.parse(text)}));
            const reversed = structuredClone(object);
            reversed.ranges.x = {min:test.max,max:test.min};
            await reject(session.prepare({...data,policy:reversed}));
            check(session.plan===exact,"invalid replacement retained active");
            const relaxed = structuredClone(object);
            if (high===(kind==="u64" ? (1n<<64n)-1n : (1n<<63n)-1n))
                relaxed.ranges.x.min=String(low-1n);
            else relaxed.ranges.x.max=String(high+1n);
            await reject(session.prepare({...data,policy:relaxed}));
            const pending = session.tickMany(exact,rows,batch);
            session.cancel();
            try { await pending; throw Error("cancel ignored"); }
            catch (e) { if (e.name!=="AbortError") throw e; }
            const restored = await session.recover();
            check(restored.ranges.x.min===low && restored.ranges.x.max===high,"wide recovery");
            compare(await session.tick(restored,rows.at(-1)),rows.length-1);
            session.revoke();
        }
        return {bound,rows:rows.length,wideRows:wide.reduce((n,t)=>n+t.values.length,0)};
    } finally { session.close(); }
}

module.exports = {rangeFixture,verifyRanges};
