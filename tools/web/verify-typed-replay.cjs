const assert = require("node:assert/strict");
const {execFileSync,spawnSync} = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");

async function capture({grants,fixture}) {
    const {TypedWorker,TypedPlanSession} = await import("./typed-client.mjs");
    const {recordWorkerTick} = await import("./typed-replay.mjs");
    const single = new TypedWorker(), session = new TypedPlanSession();
    const options = {tickTimeoutMs:1000,tickFuel:100n,includeInputs:true};
    const records = {};
    try {
        const pair = (...keys)=>session.prepare({generation:keys[0]==="move" ? 1 : 2,
            plans:keys.map(key=>({key,bundle:grants[key]}))});
        const first = await pair("move","checkout");
        const steps = [{key:"move",input:"a",args:[123456789,3]},
            {key:"checkout",input:"b",args:[-1n,false,0n]}];
        records.hidden = await recordWorkerTick(session,first,steps,options);
        records.short = await recordWorkerTick(session,first,steps,{...options,tickFuel:5n});
        const controller = new AbortController();
        const pending = recordWorkerTick(session,first,steps,{...options,signal:controller.signal,includeInputs:false});
        controller.abort();
        const cancelled = await pending;
        if (cancelled.observed || cancelled.unavailable!=="cancelled" || "inputs" in cancelled ||
            !cancelled.diagnostics[0].unknown) throw Error("interrupted tick");
        const wide = await pair("signed","unsigned");
        records.wide = await recordWorkerTick(session,wide,[
            {key:"signed",input:"lo",args:[-(1n<<63n)]},
            {key:"signed",input:"mid",args:[9007199254740993n]},
            {key:"unsigned",input:"hi",args:[(1n<<64n)-1n]}
        ],options);
        const snapshot = await session.prepare({generation:3,
            plans:["move","stop"].map(key=>({key,bundle:grants[key]}))});
        const linked = [{key:"move",input:"origin",args:[123456789,3]},
            {key:"stop",input:"end",previous:"x",args:[]}];
        const opts = {...options,linked:true};
        records.linked = await recordWorkerTick(session,snapshot,linked,opts);
        records.linkedShort = await recordWorkerTick(session,snapshot,linked,{...opts,tickFuel:5n});
        const success = [linked[0],{key:"move",input:"next",previous:"dx",args:[1]}];
        const privateRow = await recordWorkerTick(session,snapshot,success,
            {linked:true,tickFuel:10n,tickTimeoutMs:1000});
        if ("inputs" in privateRow || privateRow.observed.values[1]!=="123456793")
            throw Error("linked input disclosure or substitution");
        records.linkedSuccess = await recordWorkerTick(session,snapshot,success,opts);
        const move = await single.prepare(grants.move);
        const axes = fixture.initial.flatMap((sprite,i)=>[0,1].map(j=>({
            key:"move",input:"axis"+(2*i+j),args:[sprite[j],fixture.delta[i][j]],cap:5
        })));
        const initial = axes[0].args[0];
        const sprite = recordWorkerTick(single,move,axes,{...options,tickFuel:20n});
        axes[0].args[0] = initial+1;
        records.sprite = await sprite;
        if (records.sprite.inputs.axis0.x!==initial) throw Error("aliased scalar recording");
        axes[0].args[0] = initial;
        axes[2].args = [2147483647,1];
        records.overflow = await recordWorkerTick(single,move,axes,{...options,tickFuel:20n});
        const ledger = await single.prepare(grants.ledger);
        const packet = {key:"ledger",input:"payload",args:[Uint8Array.of(70,66,1,0,137)]};
        const bytes = recordWorkerTick(single,ledger,[packet],{...options,tickFuel:100000n});
        packet.args[0].fill(0);
        records.bytes = await bytes;
        if (records.bytes.inputs.payload.hex!=="4642010089") throw Error("aliased byte recording");
        const denial = await recordWorkerTick(single,ledger,[{...packet,args:[new Uint8Array(262)]}],
            {tickFuel:100000n,tickTimeoutMs:1000});
        if (denial.observed!==null || denial.unavailable!=="denied" || "inputs" in denial)
            throw Error("unrepresentable host denial");
        return records;
    } finally { single.close(); session.close(); }
}

async function verifyTypedReplay(page,sdk,fixture) {
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-typed-replay-"));
    const cli = path.join(sdk,"bin/brownie");
    const call = (...args)=>JSON.parse(execFileSync(cli,args,{cwd,encoding:"utf8"}));
    const save = (name,data)=>fs.writeFileSync(path.join(cwd,name+".json"),JSON.stringify(data));
    function prepare(root,key,name,source,...options) {
        const dest = root+"/"+key;
        const file = name+".brc";
        fs.writeFileSync(path.join(cwd,file),source);
        call("prepare",file,"--generation","7","--require-proof","--output",dest,...options);
        const read = n=>JSON.parse(fs.readFileSync(path.join(cwd,dest,n+".json")));
        const {policy} = read("policy.draft");
        save(dest+"/policy",policy);
        return {source,policy,run:read("run"),deployment:read("deployment")};
    }
    const example = name=>fs.readFileSync(path.join(sdk,"examples",name+".brc"),"utf8");
    try {
        for (const folder of ["active","candidate"]) fs.mkdirSync(path.join(cwd,folder));
        const stop = "rule stop(x: i32): i32 { fail Blocked }";
        prepare("candidate","stop","stop",stop);
        const grants = {
            stop:prepare("active","stop","stop",stop),
            move:prepare("active","move","move_x_v1",example("move_x_v1")),
            checkout:prepare("active","checkout","checkout",example("checkout")),
            signed:prepare("active","signed","signed","rule echo(x: i64): i64 { return x }"),
            unsigned:prepare("active","unsigned","unsigned","rule echo(x: u64): u64 { return x }"),
            ledger:prepare("active","ledger","ledger",example("ledger"),"--input-bytes","261")
        };
        prepare("candidate","move","move_x_v1",example("move_x_v1").replace("x + dx","x - dx"));
        prepare("candidate","checkout","checkout",example("checkout"));
        const records = await page.evaluate(capture,{grants,fixture});
        const record = ["tick-record","tick.json","active","--observed","observed.json",
            "--bindings","bindings.json","--inputs","inputs.json"];
        const replay = (candidate="active",...args)=>call("tick-replay","case.json","active",candidate,
            "--inputs","inputs.json","--trace",...args);
        const reject = ()=>assert.equal(spawnSync(cli,record,{cwd}).status,2);
        for (const [name,item] of Object.entries(records)) {
            for (const key of ["tick","observed","bindings","inputs"]) save(key,item[key]);
            const baseline = call(...record);
            assert.ok(baseline.input_digest);
            assert.deepEqual(baseline.observed,item.observed);
            save("case",baseline);
            const same = replay();
            assert.equal(same.reproduced,true,name);
            assert.equal(same.classification,["short","linkedShort"].includes(name) ? "budget_deferred" : "equal");
            assert.equal(same.trace.first_difference,null);
            assert.ok(!("values" in same.observed));
            if (name==="linkedSuccess") {
                assert.deepEqual(item.inputs.next,{x:1});
                assert.equal(item.tick.steps[1].previous,"dx");
            }
            if (name==="linked") {
                assert.deepEqual(item.inputs.end,{});
                assert.equal(item.tick.steps[1].previous,"x");
                assert.deepEqual(item.observed.values,[]);
                assert.equal(item.observed.stop,"fail");
                const diff = replay("candidate");
                assert.equal(diff.classification,"equal");
                assert.equal(diff.trace.source,"offline_replay");
                assert.deepEqual(diff.trace.first_difference,{index:0,plan:"move"});
                const entry = {id:"hidden",case:"case.json",inputs:"inputs.json",required:true,
                    expected:[],max_fuel_delta:0};
                function suite(strict,status) {
                    save("suite",{schema:"brownie.tick-suite/1",required_targets:["native"],
                        ...(strict ? {profile:"strict"} : {}),cases:[entry]});
                    const r = spawnSync(cli,["tick-replay","--suite","suite.json","active","candidate"],
                        {cwd,encoding:"utf8"});
                    assert.equal(r.status,3,r.stderr+r.stdout);
                    const report = JSON.parse(r.stdout);
                    assert.equal(report.eligible,false);
                    assert.equal(report.first_blocker.status,status);
                    assert.ok(!r.stdout.includes("123456792"));
                    return report.first_blocker;
                }
                entry.candidate_digest = suite(false,"unexpected").candidate_digest;
                entry.input_digest = baseline.input_digest;
                const row = suite(true,"unexpected");
                assert.equal(row.trace_source,"offline_replay");
                assert.deepEqual(row.first_difference,diff.trace.first_difference);
                assert.deepEqual(row.changes,["0.value"]);
                save("inputs",{origin:item.inputs.origin});
                suite(true,"missing_input");
                save("inputs",{...item.inputs,origin:{x:123456788,dx:3}});
                suite(true,"input_changed");
            }
            if (name==="hidden") {
                assert.equal(item.observed.index,1);
                assert.equal(item.observed.stop,"fail");
                assert.deepEqual(item.observed.values,[]);
                const changed = replay("candidate");
                assert.equal(changed.classification,"equal");
                assert.deepEqual(changed.trace.first_difference,{index:0,plan:"move"});
                assert.ok(changed.trace.changes[0].fields.includes("value"));
                assert.ok(!JSON.stringify(changed).includes("123456792"));
                assert.equal(replay("candidate","--show-values").trace.changes[0].active.value,"123456792");
                save("inputs",{a:item.inputs.a});
                assert.equal(replay().classification,"missing_input");
                save("inputs",{...item.inputs,a:{x:123456790,dx:3}});
                assert.equal(replay().classification,"input_changed");
                save("inputs",item.inputs);
                save("bindings",{...item.bindings,move:{...item.bindings.move,generation:"8"}});
                reject();
            }
        }
        assert.equal(records.short.observed.stop,"deferred");
        assert.equal(records.short.observed.index,1);
        assert.equal(records.bytes.inputs.payload.hex,"4642010089");
        assert.deepEqual(records.sprite.observed.values,["7","20","34","11"]);
        assert.equal(records.overflow.observed.stop,"trap");
        assert.equal(records.overflow.observed.index,2);
        assert.equal(records.overflow.observed.spent,14);
        assert.deepEqual(records.wide.observed.values,["-9223372036854775808","9007199254740993","18446744073709551615"]);
        for (const key of ["tick","observed","bindings","inputs"]) save(key,records.wide[key]);
        for (const x of ["-1","01","18446744073709551616"]) {
            save("inputs",{...records.wide.inputs,hi:{x}});
            reject();
        }
        return {reproduced:Object.keys(records),hiddenDifference:{index:0,plan:"move"}};
    } finally { fs.rmSync(cwd,{recursive:true,force:true}); }
}
module.exports = {verifyTypedReplay};
