const {traceModule,verifyPreparation,verifyLoader} = require("./verify-preparation.cjs");
const {verifyForecast} = require("./verify-forecast.cjs");
// Ubuntu integration runner. Serve only the generated module and test assets.
const {verifyTypedReplay} = require("./verify-typed-replay.cjs");
const {verifyResults} = require("./verify-results.cjs");
const {verifyInputs} = require("./verify-inputs.cjs");
const {verifyDiagnostics} = require("./verify-diagnostics.cjs");
const {snapshotCases,compareSnapshots} = require("./verify-snapshot.cjs");
const {verifySprite} = require("./verify-sprite.cjs");
const {verifyPlanSession,verifyRecovery} = require("./verify-plan-session.cjs");
const {captureFuel,compareFuel} = require("./verify-fuel.cjs");
const {verifySingleWorker,measureSingleWorker,traceMovement,movementVectors} = require("./verify-single-worker.cjs");
const {verifyTypedBatch,measureTypedBatch} = require("./verify-typed-batch.cjs");
const {rangeFixture,verifyRanges} = require("./verify-ranges.cjs");
const {chromium} = require("playwright");
const assert = require("node:assert/strict");
const {execFileSync,spawnSync} = require("node:child_process");
const {createHash} = require("node:crypto");
const fs = require("node:fs");
const http = require("node:http");
const os = require("node:os");
const path = require("node:path");
const root = path.resolve(__dirname, "../..");
function directory(flag,fallback) {
    const i = process.argv.indexOf(flag);
    if (i < 0) return fs.realpathSync(path.join(root,fallback));
    if (!process.argv[i+1] || process.argv[i+1].startsWith("--")) throw Error("missing "+flag);
    return fs.realpathSync(process.argv[i+1]);
}
const sdk = directory("--sdk","build/sdk5");
const web = directory("--web-dir","build/web5");
const read = name => fs.readFileSync(path.join(web, name));
const record = JSON.parse(read("build.json"));
const digest = data => createHash("sha256").update(data).digest("hex");
const runtime = ["fairyc.wasm","fairyc.mjs","worker.mjs","client.mjs","movement.mjs","brownie.mjs","typed-client.mjs","worker-compat.mjs","typed-batch.mjs","typed-cells.mjs","deadline.mjs"];
const files = new Set([...runtime,"typed-inputs.mjs","typed-replay.mjs","worker-example.mjs","movement-replay.mjs","movement-client.mjs","movement-worker.mjs","typed-worker.mjs","scalar.mjs","scalar.wasm","parity.json","checkout.brc","ledger.brc","move_x_v1.mjs","verify.mjs","verify-worker.mjs","verify-batch.mjs",
    "verify-movement.mjs","build.json","benchmark.mjs"]);
for (const name of [...files,"move_x_v1.brc","damage_v1.brc","libbrownie_move.a"]) {
    if (name !== "build.json") assert.equal(digest(read(name)),record.sha256[name],name);
}
if (record.sha256["session.mjs"]) {
    assert.equal(digest(read("session.mjs")),record.sha256["session.mjs"]);
    files.add("session.mjs");
}
const receipt = JSON.parse(fs.readFileSync(sdk+"/receipt.json"));
assert.equal(receipt.profile,"native");
assert.equal(receipt.version,record.brownie);
assert.equal(receipt.compilerRevision,record.fairyRevision);
assert.equal(receipt.librarySha256,record.nativeSHA256);
assert.equal(digest(fs.readFileSync(sdk+"/lib/libbrownie.so.5")),record.nativeSHA256);
assert.deepEqual(record.imports,[]);
const source = read("move_x_v1.brc").toString();
function nativeEvents() {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-native-"));
    try {
        execFileSync("gcc",["-std=c11","-Wall","-Wextra","-Werror","-I"+sdk+"/include",
            sdk+"/examples/move_x_v1.c",sdk+"/lib/libbrownie.so.5","-Wl,-rpath,"+sdk+"/lib","-o",dir+"/move"]);
        execFileSync("gcc",["-std=c11","-Wall","-Wextra","-Werror","-I"+root+"/tools/abi5",
            __dirname+"/cells.c","-o",dir+"/cells"]);
        const bits = execFileSync(dir+"/cells",{encoding:"utf8"}).trim().split("\n").map(BigInt);
        const events = execFileSync(dir+"/move",[web+"/move_x_v1.brc"],{encoding:"utf8"}).trim().split("\n").map(line=>JSON.parse(line));
        return {bits,events};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}
const baseline = new Map();
const typedBaseline = process.argv[2]==="--typed-baseline";
if (typedBaseline || process.argv[2]==="--movement-baseline") {
    const dir = fs.realpathSync(process.argv[3]);
    const receipt = JSON.parse(fs.readFileSync(path.join(dir,"build.json")));
    assert.equal(receipt.brownie,typedBaseline ? "3.42.0" : "3.37.0");
    for (const name of typedBaseline ?
        ["typed-client.mjs","typed-worker.mjs","deadline.mjs","scalar.mjs","scalar.wasm"] :
        ["fairyc.wasm","fairyc.mjs","movement.mjs","client.mjs","worker.mjs","deadline.mjs"]) {
        const data = fs.readFileSync(path.join(dir,name));
        assert.equal(digest(data),receipt.sha256[name]);
        baseline.set("baseline/"+name,data);
    }
}
const server = http.createServer(({url},res)=>{
    res.setHeader("Cache-Control","no-store");
    if (url==="/gate" || (url==="/typed-worker.mjs" && baseline.has("typed-batch.mjs"))) {
        res.setHeader("Cross-Origin-Opener-Policy","same-origin");
        res.setHeader("Cross-Origin-Embedder-Policy","require-corp");
    }
    if (url==="/" || url==="/gate") return res.writeHead(200,{"Content-Type":"text/html"}).end("<!doctype html>");
    const name = url.slice(1);
    if (!files.has(name) && !baseline.has(name)) return res.writeHead(404).end();
    const mime = name.endsWith(".wasm") ? "application/wasm" :
        name.endsWith(".json") ? "application/json" : "text/javascript";
    res.writeHead(200,{"Content-Type":mime}).end(baseline.get(name) ?? read(name));
});

async function verify({source, bits64}) {
    const {load, EngineWorker, tickCells} = await import("./brownie.mjs");
    const {verify} = await import("./verify.mjs");
    const {verifyWorker} = await import("./verify-worker.mjs");
    const {moveSprite} = await import("./move_x_v1.mjs");
    const sprite = await moveSprite();
    if (sprite.join()!=="7,0,0,0,20,0,0,0,8,0,0,0,8,0,0,0") throw Error("sprite wire layout");
    const rect = new DataView(sprite.buffer);
    const ctx = new OffscreenCanvas(64,64).getContext("2d");
    ctx.fillStyle = "black";
    ctx.fillRect(0,0,64,64);
    ctx.fillStyle = "white";
    ctx.fillRect(...[0,4,8,12].map(i=>rect.getInt32(i,true)));
    if (ctx.getImageData(8,21,1,1).data.join()!=="255,255,255,255" ||
        ctx.getImageData(6,21,1,1).data.join()!=="0,0,0,255") throw Error("sprite position");
    const direct = await verify(undefined,source);
    const worker = await verifyWorker();
    const bytes = new Uint8Array(19).subarray(3);
    const cells = new DataView(bytes.buffer,3);
    cells.setBigInt64(0,10n,true);
    cells.setBigInt64(8,-3n,true);
    const events = [];
    const isolated = new EngineWorker();
    try {
        await isolated.start();
        for (const engine of [await load(), isolated]) {
            const approval = await engine.prepare(source,5);
            if (approval.status) throw Error("approval failed");
            const plan = engine === isolated ? approval : approval.generation;
            events.push(await tickCells(engine,plan,bytes));
            for (const bad of [bytes.subarray(1),new Uint8Array(17),new Uint8Array(16).fill(128)]) {
                try { await tickCells(engine,plan,bad); throw Error("invalid cells accepted"); }
                catch (e) { if (!(e instanceof RangeError)) throw e; }
            }
            for (const bits of bits64) {
                const actual = await engine.roundtrip(BigInt.asIntN(64,bits));
                if (BigInt.asUintN(64,actual)!==bits) throw Error("64-bit mismatch");
            }
        }
        for (const text of ["rule","rule move_x(x: i32, dx: i32): i32 { if x\n< 0 { fail Bad }\nreturn x }"]) {
            if ((await isolated.prepare(text,5)).status!==3) throw Error("invalid source accepted");
        }
        try { await isolated.prepare("é".repeat(32769),5); throw Error("oversized source"); }
        catch (e) { if (!(e instanceof RangeError)) throw e; }
        events.push(await tickCells(isolated,isolated.plan,bytes));
        const fail = await isolated.prepare("rule move_x(x: i32, dx: i32): i32 { fail Blocked }",5);
        const result = await tickCells(isolated,fail,bytes);
        if (result.outcome!=="fail" || result.x!==10 || result.error!==40 || result.fuel_used!==4)
            throw Error("failure changed state");
        // Exercise a real timer during a long VM batch without blocking the parent.
        const long = await isolated.prepare(
            "rule move_x(x: i32, dx: i32): i32 { var y := x\nfor i in 0..5000 { y += dx }\nreturn y }",
            1000000);
        if (long.status || long.bound > 1000000) throw Error("long plan rejected");
        const output = new Uint32Array(4096*6).fill(17);
        try {
            await isolated.batchInto(long,new BigInt64Array(8192),output,4096000000,{timeoutMs:5});
            throw Error("long batch did not time out");
        } catch (e) { if (e.name!=="TimeoutError") throw e; }
        if (isolated.plan || isolated.limits) throw Error("expired Worker retained");
        const fresh = await isolated.recover();
        if (fresh===long || (await isolated.tick(fresh,10,1)).x!==5010 ||
            !output.every(n=>n===17)) throw Error("failed tick leaked into recovery");
    } finally { isolated.close(); }
    return {direct,worker:[worker.move,worker.trap],events};
}

async function bench() {
    const {load,EngineWorker,rule} = await import("./brownie.mjs");
    const {benchmark,benchmarkMovement} = await import("./benchmark.mjs");
    const data = {};
    for (const worker of [false,true]) {
        const e = worker ? new EngineWorker() : await load();
        const samples = [];
        try {
            if (worker) await e.start();
            for (let i=-4;i<36;i++) {
                const start = performance.now();
                for (let j=0;j<10;j++) if ((await e.prepare(rule,5)).status) throw Error("prepare");
                if (i>=0) samples.push((performance.now()-start)*100);
            }
        } finally { if (worker) e.close(); }
        samples.sort((a,b)=>a-b);
        data[worker?"worker":"direct"] = {prepareUs:{p50:samples[17],p95:samples[34]},
            boundary:await benchmark(worker),movement:await benchmarkMovement(worker)};
    }
    return data;
}

// Exercise the exported ABI without JS type conversion.
async function verifyScalarCells(spec) {
    assert.equal(record.scalar.hostSHA256,digest(fs.readFileSync(path.join(__dirname,"scalar.c"))));
    assert.ok(read("scalar.mjs").toString().endsWith(fs.readFileSync(
        path.join(__dirname,"scalar-session.js"),"utf8")));
    const {inspect} = await import(path.join(web,"scalar.mjs"));
    const {exports:e} = await WebAssembly.instantiate(await inspect(read("scalar.wasm")));
    e.emscripten_stack_init();
    e.__set_stack_limits(e.emscripten_stack_get_base(),16);
    e._initialize();
    assert.equal(e.probe_entries,undefined);
    assert.equal(e.probe_fuel,undefined);
    const buffer = e.memory.buffer, start = e.fairy_inputs();
    const input = new DataView(buffer,start,64);
    function prepare(id,extra=0) {
        const vector = spec.vectors.find(v=>v.id===id);
        const wire = Buffer.from(spec.profiles[vector.profile].signature,"hex");
        e.fairy_begin();
        for (const byte of Buffer.from(vector.source)) e.fairy_push(byte);
        new Uint8Array(buffer,start,wire.length).set(wire);
        return e.scalar_prepare(vector.fuel,wire.length+extra);
    }
    assert.equal(prepare("add",1),1);
    assert.equal(prepare("u64"),0);
    input.setBigUint64(0,(1n<<64n)-1n,true);
    assert.equal(e.scalar_tick(e.fairy_generation(),1),0);
    assert.equal(e.fairy_event(0)>>>0,0xffffffff);
    assert.equal(e.fairy_event(1)>>>0,0xffffffff);
    assert.equal(prepare("add"),0);
    const old = e.fairy_generation();
    input.setBigInt64(0,2147483648n,true);
    input.setBigInt64(8,0n,true);
    assert.equal(e.scalar_tick(old,2),1);
    assert.equal(prepare("bool-1"),0);
    const active = e.fairy_generation();
    input.setBigInt64(0,2n,true);
    assert.equal(e.scalar_tick(old,2),5);
    assert.equal(e.scalar_tick_capped(old,2,0),5);
    assert.equal(e.scalar_tick_capped(active,1,0xffffffff),1);
    assert.equal(e.scalar_tick(active,1),1);
    input.setBigInt64(0,1n,true);
    assert.equal(e.scalar_tick(active,0),1);
    assert.equal(e.scalar_tick(active,1),0);
    assert.equal(e.fairy_event(0),1);
    const capacity = e.bytes_capacity();
    assert.equal(capacity,65536);
    assert.equal(buffer.byteLength,16777216);
    assert.equal(e.emscripten_stack_get_base()-e.emscripten_stack_get_end(),4194304);
    const sum = spec.vectors.find(v=>v.id==="web-limit");
    const wire = Buffer.from(spec.profiles.probe.signature,"hex");
    e.fairy_begin();
    for (const byte of Buffer.from(sum.source)) e.fairy_push(byte);
    const area = new Uint8Array(buffer,start,capacity);
    area.set(wire);
    assert.equal(e.scalar_prepare(sum.fuel,wire.length),1);
    assert.equal(e.bytes_prepare(sum.fuel,wire.length,capacity+1),1);
    assert.equal(e.bytes_prepare(sum.fuel,wire.length,capacity),0);
    const binary = e.fairy_generation();
    assert.equal(e.bytes_tick(active,0),5);
    assert.equal(e.scalar_tick(binary,1),1);
    area.fill(255);
    assert.equal(e.bytes_tick(binary,capacity),0);
    assert.equal(e.fairy_event(4),0);
    assert.equal(e.fairy_event(0),capacity*255);
    assert.equal(e.bytes_tick(binary,capacity+1),4);
    assert.equal(e.bytes_tick_capped(binary,capacity+1,0xffffffff),4);
    assert.equal(e.bytes_tick_capped(binary,capacity,e.fairy_bound()-1),8);
    for (let i=0;i<6;i++) assert.equal(e.fairy_event(i),0);
    assert.equal(e.bytes_tick_capped(binary,capacity,e.fairy_bound()),0);
    assert.equal(e.fairy_event(0),capacity*255);
    assert.equal(e.bytes_tick(binary,0),0);
    assert.equal(e.fairy_event(0),0);
    assert.equal(e.fairy_inputs(),start);
    assert.equal(e.memory.buffer,buffer);
    return {capacity,stagingOffset:start,memoryBytes:buffer.byteLength,stackBytes:e.emscripten_stack_get_base()};
}

function workerGrants({vectors,matrix}) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-parity-"));
    const cache = new Map();
    try {
        return vectors.map((v,i)=>{
            if (matrix["typed-worker"][v.id]==="unsupported") return null;
            const key = JSON.stringify([v.source,v.fuel,v.input_bytes]);
            if (!cache.has(key)) {
                const src = path.join(dir,"rule.brc");
                const folder = path.join(dir,String(i));
                fs.writeFileSync(src,v.source);
                execFileSync(sdk+"/bin/brownie",["prepare",src,"--output",folder,"--require-proof",
                    "--fuel",String(v.fuel),...(v.input_bytes ? ["--input-bytes",String(v.input_bytes)] : [])]);
                const json = name=>JSON.parse(fs.readFileSync(path.join(folder,name+".json")));
                cache.set(key,{source:v.source,deployment:json("deployment"),run:json("run"),
                    policy:json("policy.draft").policy});
            }
            const grant = structuredClone(cache.get(key));
            grant.run.generation = grant.policy.generation = i+1;
            return grant;
        });
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function scalarParity({vectors,profiles,matrix,grants}) {
    const {loadScalar} = await import("./scalar.mjs");
    const vm = await loadScalar();
    const rows = [];
    let previous;
    function rejects(action,kind,message) {
        try { action(); }
        catch (err) { if (err instanceof kind && (!message || err.message===message)) return; throw err; }
        throw Error("accepted invalid scalar request");
    }
    const {TypedWorker} = await import("./typed-client.mjs");
    const worker = grants && new TypedWorker();
    const options = {batch:true,tickTimeoutMs:1000};
    async function rejectType(action) {
        try { await action(); } catch (err) { if (err instanceof TypeError) return; throw err; }
        throw Error("accepted invalid u64");
    }
    async function collect(v,i) {
        if (matrix[worker ? "typed-worker" : "scalar"][v.id] === "unsupported") return null;
        const profile = profiles[v.profile];
        const plan = worker ? await worker.prepare(grants[i]) : vm.prepare(v.source,profile,v.fuel,v.input_bytes);
        if (plan.status || !plan.bound || plan.bound > v.fuel)
            throw Error("scalar approval "+v.id+" "+JSON.stringify(plan));
        if (previous && !worker) rejects(()=>vm.tick(previous,[]),Error,"stale or unapproved plan");
        const args = v.hex !== undefined ? [Uint8Array.fromHex(v.hex.repeat(v.repeat ?? 1))] : profile.params.map(([,kind],i)=>kind === "bool" ? v.cells[i]==="1" :
            kind === "i64" || kind === "u64" ? BigInt(v.cells[i]) : Number(v.cells[i]));
        if (v.id==="u64") {
            for (const bad of [-1n,1n<<64n,0,Number.MAX_SAFE_INTEGER,"1",true]) {
                if (!worker) rejects(()=>vm.tick(plan,[bad]),TypeError);
                else {
                    await rejectType(()=>worker.tick(plan,[bad]));
                    await rejectType(()=>worker.tickMany(plan,[[0n],[bad]],options));
                }
            }
            if (worker) {
                const values = [0n,1n<<63n,(1n<<64n)-1n];
                const batch = await worker.tickMany(plan,values.map(x=>[x]),options);
                if (!batch.committed || values.some((x,j)=>batch.events[j].value!==x))
                    throw Error("mixed u64 cells");
            }
        }
        const result = worker ? await worker.tick(plan,args) : vm.tick(plan,args);
        if (!worker) {
            const same = event=>Object.keys(result).every(k=>event[k]===result[k]);
            for (const cap of [plan.bound,0xffffffff]) {
                if (!same(vm.tickCapped(plan,args,cap))) throw Error("capped event mismatch "+v.id);
            }
            if (result.outcome!=="denied") {
                for (const cap of [0,plan.bound-1]) {
                    const event = vm.tickCapped(plan,args,cap);
                    if (event.outcome!=="deferred" || event.fuel_used!==0 ||
                        event.generation!==plan.generation || event.output!==result.output ||
                        event.value!==null || event.error!==null || event.offset!==null || event.reason!==null)
                        throw Error("expected pre-execution deferral "+v.id);
                }
            }
            if (!same(vm.tick(plan,args))) throw Error("cap leaked into next call "+v.id);
        }
        if (worker) {
            const batch = await worker.tickMany(plan,[args],options);
            const event = batch.committed ? batch.events[0] : batch.event;
            if (batch.committed!==(result.outcome==="return") || (!batch.committed && batch.index!==0) ||
                Object.keys(result).some(k=>event[k]!==result[k])) throw Error("worker batch mismatch "+v.id);
        }
        const {generation,value,fuel_used,...event} = result;
        if (generation !== plan.generation || (previous && generation===previous.generation))
            throw Error("scalar generation");
        if (event.outcome==="return" && typeof value !==
            ({bool:"boolean",i32:"number",i64:"bigint",u64:"bigint"})[profile.output]) throw Error("output type");
        const generation_change = previous ? "replaced" : "initial";
        previous = plan;
        return {...event,value:value===null ? null : String(typeof value==="boolean" ? +value : value),
            fuel_used:fuel_used===null ? null : String(fuel_used),completed:event.outcome==="denied" ? 0 : 1,
            committed:event.outcome==="return",generation_change};
    }
    try {
        for (const [i,v] of vectors.entries()) rows.push(await collect(v,i));
    } finally { worker?.close(); }
    if (worker) return rows;
    const src = vectors.find(v=>v.id==="below").source;
    const sig = profiles.checkout;
    const plan = vm.prepare(src,sig,1000);
    const cheap = [30000n,false,0n];
    const cost = vm.tick(plan,cheap).fuel_used;
    if (cost!==18 || plan.bound!==29 || vm.tickCapped(plan,cheap,cost).outcome!=="deferred" ||
        vm.tickCapped(plan,cheap,plan.bound).fuel_used!==cost) throw Error("checkout admission");
    for (const cap of [undefined,null,true,"29",29n,-1,1.5,Infinity,NaN,2**32])
        rejects(()=>vm.tickCapped(plan,cheap,cap),RangeError);
    for (const change of [{rule:"other"},{output:"bool"},{params:[]},
        {params:[...sig.params].reverse()},
        {params:[["subtotal","i32"],...sig.params.slice(1)]}]) {
        if (vm.prepare(src,{...sig,...change},1000).status!==1) throw Error("descriptor mismatch accepted");
    }
    if (vm.prepare("rule",sig,1000).status!==3 || vm.prepare(src,sig,1).status!==4)
        throw Error("expected rejection");
    if (vm.tick(plan,[30000n,true,1000n]).value!==32000n) throw Error("lost approved checkout");
    for (const args of [[1,true,0n],[1n,1,0n],[1n,true],[1n,true,2n**63n],[-(2n**63n)-1n,true,0n]])
        rejects(()=>vm.tick(plan,args),TypeError);
    rejects(()=>vm.tick({...plan},[0n,false,0n]),Error);
    const params = Array.from({length:8},(_,i)=>["p"+i,"i32"]);
    const eight = vm.prepare("rule last("+params.map(([k])=>k+": i32").join(", ")+"): i32 { return p7 }",
        {rule:"last",params,output:"i32"},100);
    if (eight.status || vm.tick(eight,[0,1,2,3,4,5,6,-2147483648]).value!==-2147483648)
        throw Error("eight parameters");
    rejects(()=>vm.tick(eight,[0,1,2,3,4,5,6,2147483648]),TypeError);
    rejects(()=>vm.prepare(src,{...sig,params:[...params,params[0]]},1000),TypeError);
    const zero = vm.prepare("rule constant(): i32 { return 42 }",
        {rule:"constant",params:[],output:"i32"},100);
    if (zero.status || vm.tick(zero,[]).value!==42) throw Error("zero parameters");
    const active = vm.prepare(src,sig,1000);
    if (vm.prepare("rule",sig,1000).status!==3 ||
        vm.tick(active,[-1n,false,0n]).reason!=="InvalidSubtotal") throw Error("lost source span");
    if (vm.bytesCapacity!==65536) throw Error("unexpected bytes capacity");
    const ledger = vectors.find(v=>v.id==="full");
    const binary = vm.prepare(ledger.source,profiles.ledger,ledger.fuel,261);
    if (binary.status || binary.inputBytes!==261) throw Error("bytes limit");
    rejects(()=>vm.tickCapped(plan,cheap,0),Error,"stale or unapproved plan");
    rejects(()=>vm.tickCapped(binary,[new Uint16Array(1)],binary.bound),TypeError);
    if (vm.tickCapped(binary,[new Uint8Array(262)],binary.bound).outcome!=="denied")
        throw Error("capped bytes limit");
    for (const limit of [0,-1,1.5,65537]) {
        rejects(()=>vm.prepare(ledger.source,profiles.ledger,ledger.fuel,limit),RangeError);
    }
    rejects(()=>vm.prepare(ledger.source,profiles.ledger,ledger.fuel),TypeError);
    rejects(()=>vm.prepare(ledger.source,profiles.checkout,ledger.fuel,261),TypeError);
    rejects(()=>vm.tick(binary,[new Uint16Array(1)]),TypeError);
    rejects(()=>vm.tick(binary,[new Uint8Array(new ArrayBuffer(2,{maxByteLength:8}))]),TypeError);
    const detached = new Uint8Array(2);
    structuredClone(detached,{transfer:[detached.buffer]});
    rejects(()=>vm.tick(binary,[detached]),TypeError);
    if (vm.prepare(ledger.source,profiles.ledger,1,512).status!==4) throw Error("unproven grant");
    const full = Uint8Array.fromHex(ledger.hex);
    const storage = new Uint8Array(265).fill(255);
    storage.set(full,2);
    const view = storage.subarray(2,263);
    if (vm.tick(binary,[view]).value!==596480n || view.toHex()!==ledger.hex)
        throw Error("ledger subarray");
    if (vm.tick(binary,[new Uint8Array(65537)]).outcome!=="denied" ||
        vm.tick(binary,[view.subarray(0,0)]).reason!=="Truncated" ||
        vm.tick(binary,[Uint8Array.of(70,66,1,0,137)]).value!==0n ||
        vm.tick(binary,[view]).value!==596480n) throw Error("staging reuse");
    return rows;
}

async function parity({vectors,matrix}) {
    const {load,EngineWorker} = await import("./brownie.mjs");
    const worker = new EngineWorker();
    async function collect(engine) {
        const events = [];
        let previous;
        for (const vector of vectors) {
            if (matrix[engine === worker ? "worker" : "direct"][vector.id] === "unsupported") {
                events.push(null);
                continue;
            }
            const approval = await engine.prepare(vector.source,vector.fuel);
            if (approval.status || !approval.generation) throw Error("prepare: "+vector.id);
            if (previous) {
                let stale = false;
                try { await engine.tick(previous,0,0); }
                catch (error) {
                    stale = error.message === (engine === worker ? "stale or unapproved plan" : "tick rejected: 5");
                }
                if (!stale) throw Error("replacement failed: "+vector.id);
            }
            const plan = engine === worker ? approval : approval.generation;
            const words = new Uint32Array(6);
            const input = new BigInt64Array(vector.cells.map(BigInt));
            const report = await engine.batchInto(plan,input,words,vector.fuel);
            const [low,high,used,offset,error,detail] = words;
            if (report.generation !== approval.generation || report.spent !== used ||
                !["complete","rule"].includes(report.stop)) throw Error("invalid report: "+vector.id);
            const outcome = error === 40 ? "fail" : error ? "trap" : "return";
            const source = new TextEncoder().encode(vector.source);
            const reason = outcome === "fail" ?
                new TextDecoder().decode(source.slice(offset,offset+detail)) : null;
            if ((high|0) !== (low>>31)) throw Error("noncanonical result");
            if (error && BigInt(low|0) !== input[0]) throw Error("failure changed state: "+vector.id);
            events.push({output:"i32",outcome,value:error ? null : String(low|0),error,reason,
                fuel_used:String(used),offset,completed:report.completed,committed:report.stop==="complete",
                generation_change:previous ? "replaced" : "initial"});
            previous = plan;
        }
        return events;
    }
    try {
        await worker.start();
        return {direct:await collect(await load()),worker:await collect(worker)};
    } finally { worker.close(); }
}

function preflightFixtures() {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-preflight-"));
    const cases = [];
    try {
        const cli = sdk+"/bin/brownie";
        const range = path.join(dir,"ranges.json");
        fs.writeFileSync(range,JSON.stringify({subtotal:{min:0,max:30000}}));
        const dynamic = path.join(dir,"dynamic.brc");
        fs.writeFileSync(dynamic,"rule f(n: bytes): i32 { for i in 0..n.len / 2 {}\nreturn 1 }");
        const wide = path.join(dir,"wide.brc");
        fs.writeFileSync(wide,"rule wide(n: u64): u64 { return n }");
        function fixture(name, options, status, codes, change=()=>{}) {
            const folder = path.join(dir,String(cases.length));
            const sourcePath = ({dynamic,wide})[name] ?? sdk+"/examples/"+name+".brc";
            execFileSync(cli,["prepare",sourcePath,"--output",folder,...options]);
            const file = key=>path.join(folder,key);
            const json = key=>JSON.parse(fs.readFileSync(file(key+".json")));
            const draft = json("policy.draft");
            const data = {source:fs.readFileSync(file(name+".brc"),"utf8"),
                deployment:json("deployment"),policy:draft.policy,run:json("run")};
            change(data);
            fs.writeFileSync(file(name+".brc"),data.source);
            fs.writeFileSync(file("run.json"),JSON.stringify(data.run));
            if (status==="draft") data.policy=draft;
            else fs.writeFileSync(file("policy.json"),JSON.stringify(data.policy));
            const snapshot = ()=>fs.readdirSync(folder).sort().map(f=>[f,digest(fs.readFileSync(file(f)))]);
            const before = snapshot();
            const result = spawnSync(cli,["preflight",folder,"--target","typed-worker","--json"],{encoding:"utf8"});
            const pass = status==="platform_check_required";
            assert.equal(result.status,pass ? 0 : 3,result.stderr+result.stdout);
            assert.deepEqual(snapshot(),before);
            const report = JSON.parse(result.stdout);
            assert.equal(report.schema,"brownie.preflight/1");
            assert.equal(report.status,status);
            assert.equal(report.compatible,pass);
            assert.equal(report.authorized,false);
            assert.deepEqual(report.diagnostics.map(d=>d.code),codes);
            for (const d of report.diagnostics)
                assert.ok(d.path.startsWith("$.") && "actual" in d && "limit" in d && d.fix);
            if (codes.includes("generation")) {
                assert.equal(report.diagnostics[0].actual,"9007199254740992");
                assert.equal(report.diagnostics[0].limit,"9007199254740991");
            }
            if (codes.includes("input_bytes")) {
                assert.equal(report.diagnostics[0].path,"$.policy.limits.input_bytes");
                assert.equal(report.diagnostics[0].limit,65536);
            }
            if (codes.includes("fuel_too_low"))
                assert.equal(report.diagnostics[0].limit,data.run.limits.fuel+1);
            cases.push({data,report});
        }
        const ok = "platform_check_required";
        fixture("checkout",[],ok,[]);
        fixture("checkout",[],"draft",["draft"]);
        fixture("checkout",[],"stale",["stale_deployment"],d=>d.source+=" ");
        fixture("checkout",["--ranges",range],ok,[]);
        fs.writeFileSync(range,JSON.stringify({member:{min:false,max:true}}));
        fixture("checkout",["--ranges",range],"incompatible",["range_type"]);
        fixture("checkout",["--generation","9007199254740991"],ok,[]);
        fixture("checkout",["--generation","9007199254740992"],"incompatible",["generation","generation"]);
        fixture("checkout",[],"incompatible",["fuel_too_low"],d=>d.run.limits.fuel--);
        fixture("ledger",["--input-bytes","65536"],ok,[]);
        fixture("ledger",["--input-bytes","65537"],"incompatible",["input_bytes","input_bytes"]);
        fixture("ledger",["--input-bytes","65537"],"incompatible",["input_bytes"],d=>d.run.limits.input_bytes--);
        fixture("ledger",[],"incompatible",["input_bytes","input_bytes"]);
        fixture("wide",[],ok,[]);
        fs.writeFileSync(wide,"rule mixed(a: i64, b: u64): u64 { if a < 0 { return b }\nfail Positive }");
        fixture("wide",[],ok,[]);
        fs.writeFileSync(wide,"rule wide(n: u32): u32 { return n }");
        fixture("wide",[],"incompatible",["output_type","input_type"]);
        fixture("dynamic",["--input-bytes","40","--fuel","500"],"unproven",["fuel_unknown"]);
        return cases;
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function verifyPreflight(cases) {
    const {TypedWorker} = await import("./brownie.mjs");
    for (const {data,report} of cases) {
        const worker = new TypedWorker();
        try {
            const plan = await worker.prepare(data);
            if (!report.compatible || plan.bound!==report.fuel_upper ||
                plan.deployment_digest!==report.deployment_digest || plan.program_digest!==report.program_digest)
                throw Error("preflight mismatch: "+report.status);
            if (data.deployment.rule==="mixed") {
                const row = [-1n,(1n<<64n)-1n];
                const one = await worker.tick(plan,row);
                const packed = await worker.tickMany(plan,[row,row],{batch:true,tickTimeoutMs:1000});
                if (one.value!==row[1] || !packed.committed || packed.events.length!==2 ||
                    packed.events.some(e=>e.value!==row[1] || e.fuel_used!==one.fuel_used))
                    throw Error("mixed signed and unsigned cells");
            }
        } catch (err) {
            if (report.compatible || err.message!=="invalid approval or input") throw err;
        } finally { worker.close(); }
    }
}

function approvalFixture(name, generation, ...limits) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-worker-"));
    try {
        const folder = path.join(dir,"prepared");
        execFileSync(sdk+"/bin/brownie",["prepare",sdk+"/examples/"+name+".brc","--require-proof",
            "--generation",String(generation),"--output",folder,...limits]);
        const json = file=>JSON.parse(fs.readFileSync(path.join(folder,file+".json")));
        const deployment = json("deployment"), run = json("run");
        const policy = json("policy.draft").policy;
        assert.equal(policy.generation,generation);
        assert.deepEqual(policy.capabilities,[]);
        assert.equal(policy.limits.input_bytes,name==="ledger" ? 261 : name==="checkout" ? 24 : 16);
        assert.equal(policy.limits.deadline_ms,1000);
        return {source:read(name+".brc").toString(),deployment,policy,run};
    } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}

async function verifyTyped({checkout,ledger}) {
    const {TypedWorker,createMovement} = await import("./brownie.mjs");
    const session = new TypedWorker();
    const check = (ok,label)=>{ if (!ok) throw Error("typed Worker: "+label); };
    async function rejects(promise,name) {
        try { await promise; } catch (err) { if (err.name===name) return; throw err; }
        throw Error("expected "+name);
    }
    const row = [30000n,true,1000n];
    const packet = Uint8Array.of(70,66,1,0,137);
    try {
        const initial = await session.prepare(checkout);
        check(initial.generation===7 && initial.bound===checkout.run.limits.fuel &&
            Object.isFrozen(initial.signature.params[0]),"grant");
        const good = await session.tickMany(initial,[row,[9007199254740993n,false,0n]]);
        check(good.committed && good.events[0].value===32000n && good.events[1].value===9007199254740993n,"checkout");
        const bad = await session.tickMany(initial,[row,[-1n,true,0n],row]);
        check(!bad.committed && !bad.events && bad.index===1 && bad.event.reason==="InvalidSubtotal","rule stop");
        for (const change of [
            b=>b.source+=" ",
            b=>b.deployment.inputs.reverse(),
            b=>b.run.generation++,
            b=>b.run.limits.fuel++,
            b=>b.policy.capabilities.push("file"),
            b=>b.policy={...b.policy,schema:"brownie.policy/5",ranges:[]},
            b=>b.policy={review_required:true,policy:b.policy},
            b=>b.run.limits.fuel=1,
        ]) {
            const b = structuredClone(checkout);
            change(b);
            await rejects(session.prepare(b),"Error");
            check(session.plan===initial,"candidate rollback");
        }
        await rejects(session.tick(initial,row,{timeoutMs:1001}),"RangeError");
        const pending = session.tick(initial,row);
        session.cancel();
        await rejects(pending,"AbortError");
        const fresh = await session.recover();
        await rejects(session.tick(initial,row),"Error");
        check(fresh!==initial && (await session.tick(fresh,row)).generation===7,"recovery");
        const invalidBytes = structuredClone(ledger);
        const field = ledger.deployment.inputs[0].name;
        Object.assign(invalidBytes.policy,{schema:"brownie.policy/5",ranges:{[field]:{min:0,max:1}}});
        try { await session.prepare(invalidBytes); throw Error("accepted bytes range"); }
        catch (e) { check(e.outcome==="denied" && e.error===4 && session.plan===fresh,"bytes range denial"); }
        const binary = await session.prepare(ledger);
        ledger.source = "changed";
        check((await session.tick(binary,[new Uint8Array(262)])).outcome==="denied","grant limit");
        const controller = new AbortController();
        const cancelled = session.tick(binary,[packet],{signal:controller.signal});
        controller.abort();
        await rejects(cancelled,"AbortError");
        const restored = await session.recover();
        check(restored.limits.input_bytes===261 && (await session.tick(restored,[packet])).value===0n,"bytes recovery");
        const inflight = session.tick(restored,[packet]);
        session.revoke();
        await rejects(inflight,"AbortError");
        await rejects(session.recover(),"Error");
        ledger.source = await (await fetch("./ledger.brc")).text();
        await rejects(session.prepare(ledger),"Error");
        ledger.policy.generation = ledger.run.generation = 10;
        const next = await session.prepare(ledger);
        check(next.generation===10 && (await session.tick(next,[packet])).value===0n,"new generation");
    } finally { session.close(); }

    // Advance only the host clock when real Worker replies arrive. Each call
    // takes 60 ms against 100 ms per call, but two cannot fit one 100 ms tick.
    const Native = window.Worker;
    let now = 0, calls = 0, late;
    let publication = false, reads = 0;
    window.Worker = class extends Native {
        postMessage(message,...rest) {
            if (message.op==="tick") {
                const handler = this.onmessage;
                late = ()=>handler({data:{id:message.id,result:{value:-1}}});
            }
            return super.postMessage(message,...rest);
        }
        constructor(...args) {
            super(...args);
            this.addEventListener("message",({data})=>{
                if (data.result?.outcome) { now+=60; calls++; }
            });
        }
    };
    Object.defineProperty(performance,"now",{configurable:true,value:()=>publication && ++reads>=3 ? now+100 : now});
    const timed = new TypedWorker();
    let movement;
    try {
        const plan = await timed.prepare(checkout);
        await rejects(timed.tickMany(plan,[row,row,row],{timeoutMs:100,tickTimeoutMs:100}),"TimeoutError");
        check(calls===2 && !timed.plan,"aggregate timeout");
        const expiredReply = late;
        const recovered = await timed.recover();
        expiredReply();
        check(calls===2 && (await timed.tick(recovered,row)).value===32000n && calls===3,"no replay");
        const interrupted = timed.tick(recovered,row);
        const cancelledReply = late;
        timed.cancel();
        await rejects(interrupted,"AbortError");
        const replacement = await timed.recover();
        const current = timed.tick(replacement,row);
        cancelledReply();
        check((await current).value===32000n && timed.plan===replacement,"late reply after recovery");
        const revoked = timed.tick(replacement,row);
        const revokedReply = late;
        timed.revoke();
        revokedReply();
        await rejects(revoked,"AbortError");
        check(!timed.plan,"revoked response");
        movement = await createMovement({worker:true});
        const positions = new Int32Array([4,5]);
        const changes = new Int32Array([1,1]);
        await rejects(movement.advance(positions,changes,new Uint8Array(2),10,
            {timeoutMs:100,tickTimeoutMs:100}),"TimeoutError");
        check(positions.join()==="4,5","late publication");
        movement.close();
        movement = await createMovement();
        // Grouped direct execution reads the clock at start, dispatch and commit.
        publication = true;
        await rejects(movement.advance(positions,changes,new Uint8Array(2),10,
            {grouped:true,tickTimeoutMs:100}),"TimeoutError");
        publication = false;
        check(positions.join()==="4,5","expired before commit");
        await movement.advance(positions,changes,new Uint8Array(2),10,{grouped:true});
        check(positions.join()==="5,6","next tick");
    } finally {
        movement?.close();
        timed.close();
        delete performance.now;
        window.Worker = Native;
    }
}

async function captureMovementCases() {
    const {createMovement} = await import("./brownie.mjs");
    const {movementCase,movementSources} = await import("./movement-replay.mjs");
    const game = await createMovement({worker:true,singleWorker:true});
    const modes = Uint8Array.of(0,1,2);
    const refs = ["r0","r1","r2"];
    const cases = [];
    try {
        for (const [budget,last] of [[15,1],[15,2147483647],[14,1]]) {
            const positions = Int32Array.of(10,20,30);
            const report = await game.advance(positions,Int32Array.of(-3,2,last),modes,budget);
            cases.push(movementCase(refs,modes,budget,report,positions));
        }
        cases.push(movementCase(refs,modes,15,new DOMException("expired","TimeoutError")));
    } finally { game.close(); }
    return {cases,movementSources};
}

function replayMovementCases({cases,movementSources}) {
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(),"brownie-replay-"));
    function call(...args) {
        return JSON.parse(execFileSync(sdk+"/bin/brownie",args,{cwd,timeout:10000}));
    }
    function save(name,obj) { fs.writeFileSync(path.join(cwd,name),JSON.stringify(obj)); }
    try {
        for (const [key,src] of Object.entries(movementSources)) {
            fs.writeFileSync(path.join(cwd,key+".brc"),src);
            call("prepare",key+".brc","--output",key,"--fuel","5","--require-proof");
            const {policy} = JSON.parse(fs.readFileSync(path.join(cwd,key,"policy.draft.json")));
            assert.deepEqual(policy.capabilities,[]);
            assert.equal(policy.limits.fuel,5);
            save(key+"/policy.json",policy);
        }
        assert.deepEqual(cases.map(c=>c.observed.stop),["complete","trap","deferred","deadline"]);
        for (const {tick,observed} of cases) {
            save("tick.json",tick);
            save("host.json",observed);
            const record = call("tick-record","tick.json",".","--observed","host.json");
            assert.equal(record.input_digest,null);
            save("case.json",record);
            save("inputs.json",{r0:{x:10,dx:-3},r1:{x:20,dx:2},r2:{dx:observed.stop==="trap" ? 2147483647 : 1}});
            const result = call("tick-replay","case.json",".",".","--inputs","inputs.json");
            const expected = {complete:"equal",trap:"equal",deferred:"budget_deferred",deadline:"observed_deadline"};
            assert.equal(result.classification,expected[observed.stop],JSON.stringify(result));
            assert.equal(result.reproduced,observed.stop!=="deadline");
        }
    } finally { fs.rmSync(cwd,{recursive:true,force:true}); }
}

async function main() {
    const {bits,events:expected} = nativeEvents();
    await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
    const browser = await chromium.launch({channel:"chrome",headless:true});
    try {
        const page = await browser.newPage();
        await page.goto("http://127.0.0.1:"+server.address().port);
        if (baseline.size) {
            const measurements = typedBaseline ?
                await page.evaluate(measureTypedBatch,approvalFixture("checkout",7)) :
                await page.evaluate(measureSingleWorker);
            console.log(JSON.stringify({chrome:browser.version(),cpu:os.cpus()[0].model,measurements}));
            return;
        }
        for (const name of ["parity.json","targets.json","target-matrix.json","diagnostics.json"]) {
            assert.equal(digest(read(name)),record.sha256[name]);
            assert.deepEqual(read(name),fs.readFileSync(sdk+"/spec/"+name));
        }
        const spec = JSON.parse(read("parity.json"));
        spec.matrix = JSON.parse(read("target-matrix.json"));
        assert.deepEqual(record.scalar.imports,[]);
        assert.equal(read("checkout.brc").toString(),spec.vectors.find(v=>v.id==="below").source);
        assert.equal(read("ledger.brc").toString(),spec.vectors.find(v=>v.id==="full").source);
        const bytesProfile = await verifyScalarCells(spec);
        const typed = structuredClone(spec);
        if (process.argv.includes("--wide-vectors")) {
            for (const vector of JSON.parse(fs.readFileSync(0,"utf8"))) {
                typed.vectors.push(vector);
                typed.matrix.scalar[vector.id] = typed.matrix["typed-worker"][vector.id] = "supported";
            }
        }
        const scalar = await page.evaluate(scalarParity,typed);
        if (process.argv[2] === "--vectors") {
            assert.equal(fs.realpathSync(process.argv[3]),sdk);
            const events = await page.evaluate(scalarParity,{...typed,grants:workerGrants(typed)});
            const movement = await page.evaluate(movementVectors,spec);
            baseline.set("fairyc.mjs",traceMovement(read("fairyc.mjs").toString()));
            let traced;
            try {
                traced = await page.evaluate(movementVectors,{...spec,trace:true});
                assert.deepEqual(traced.reports,movement.reports);
            } finally { baseline.delete("fairyc.mjs"); }
            console.log(JSON.stringify({scalar,"typed-worker":events,"single-worker":traced.rows,
                ...await page.evaluate(parity,spec)}));
            return;
        }
        if (files.has("session.mjs")) await page.evaluate(async ()=>{
            const {movementHost} = await import("./session.mjs");
            const host = movementHost();
            try {
                for (let i=0;i<3;i++) {
                    if (await host.change(i,"./brownie.mjs") !== i+1) throw Error("generation");
                    const x = Int32Array.of(8);
                    await host.advance(i+1,x,Int32Array.of(2),Uint8Array.of(0),5);
                    if (x[0] !== 10) throw Error("session output");
                }
            } finally { host.close(); }
        });
        const native = JSON.parse(execFileSync("/usr/bin/python3",
            ["-B",path.join(root,"tools/verify_tick_fuel.py"),sdk],{encoding:"utf8"}));
        const fuelInputs = {native,grants:{move_x_v1:approvalFixture("move_x_v1",1),
            checkout:approvalFixture("checkout",1)}};
        const tickFuelBaseline = compareFuel(fuelInputs,await page.evaluate(captureFuel,fuelInputs));
        const {rowBudgets,movement} = tickFuelBaseline;
        assert.deepEqual({rowBudgets,movement},JSON.parse(fs.readFileSync(
            path.join(root,"tests/embed/abi5_fuel_350.json"),"utf8")));
        const multi = {move:approvalFixture("move_x_v1",5),damage:approvalFixture("damage_v1",7),
            ledger:approvalFixture("ledger",9,"--input-bytes","261"),
            cases:JSON.parse(execFileSync("/usr/bin/python3",
                ["-B",path.join(root,"tools/verify_tick_session.py"),sdk],{encoding:"utf8"}))};
        const fixtureName = "sprite_batch_v2.json";
        const fixtureBytes = read(fixtureName);
        assert.equal(digest(fixtureBytes),record.sha256[fixtureName]);
        assert.deepEqual(fixtureBytes,fs.readFileSync(path.join(root,"tests/fixtures",fixtureName)));
        const fixture = JSON.parse(fixtureBytes);
        assert.deepEqual(fixture.expected,[[7,20,8,8],[34,11,6,6]]);
        const typedReplay = await verifyTypedReplay(page,sdk,fixture);
        const spriteCases = JSON.parse(execFileSync("/usr/bin/python3",
            ["-B",path.join(root,"tools/verify_tick_session.py"),sdk,path.join(web,fixtureName)],{encoding:"utf8"}));
        assert.equal(spriteCases.length,2);
        const sprite = await page.evaluate(verifySprite,{fixture,move:multi.move,native:spriteCases});
        assert.deepEqual(sprite.session,sprite.typed);
        const catalog = JSON.parse(read("diagnostics.json"));
        for (let i=1;i<=8;i++) {
            const code = "E910"+i;
            const entry = JSON.parse(execFileSync(sdk+"/bin/brownie",["explain",code]));
            assert.deepEqual(entry,{code,...catalog[code]});
        }
        const diagnostics = await page.evaluate(verifyDiagnostics,
            {move:multi.move,checkout:fuelInputs.grants.checkout,ledger:multi.ledger});
        const planSession = await page.evaluate(verifyPlanSession,multi);
        // Instrument only the second run, leaving the packaged module unchanged.
        const marker = "function prepare(text, signature, fuel, inputBytes, ranges) {";
        const scalarSource = read("scalar.mjs").toString();
        await verifyLoader(web);
        const traced = traceModule(scalarSource);
        const assets = ["typed-client.mjs","typed-worker.mjs","typed-batch.mjs","typed-cells.mjs",
            "worker-compat.mjs","deadline.mjs","scalar.mjs","scalar.wasm"];
        baseline.set("scalar.mjs",traced);
        for (const name of assets) baseline.set("replacement/"+name,name==="scalar.mjs" ? traced : read(name));
        try {
            planSession.lifecycle = await page.evaluate(verifyPreparation,multi);
        } finally {
            baseline.delete("scalar.mjs");
            for (const name of assets) baseline.delete("replacement/"+name);
        }
        assert.ok(scalarSource.includes(marker));
        baseline.set("scalar.mjs",scalarSource.replace(marker,marker+" self.postMessage({probe:true});"));
        try {
            planSession.preparations = await page.evaluate(verifyPlanSession,{...multi,probe:true});
        } finally { baseline.delete("scalar.mjs"); }
        planSession.recovery = await page.evaluate(verifyRecovery,multi);
        // Only this isolated test page pauses a real Worker between VM calls.
        const isolated = await browser.newPage();
        const charge = "spent += BigInt(event.fuel_used ?? 0);";
        const batches = read("typed-batch.mjs").toString();
        assert.ok(batches.includes(charge));
        baseline.set("typed-batch.mjs",batches.replace(charge,charge+`
            if (i===0 && key!==undefined) {
                const gate = new Int32Array(new SharedArrayBuffer(4));
                self.postMessage({firstStep:true});
                Atomics.wait(gate,0,0,5000);
            }`));
        try {
            await isolated.goto(page.url()+"gate");
            planSession.cancelAfterFirst = await isolated.evaluate(verifyRecovery,{...multi,gate:true});
        } finally {
            baseline.delete("typed-batch.mjs");
            await isolated.close();
        }
        const singleWorker = await page.evaluate(verifySingleWorker);
        replayMovementCases(await page.evaluate(captureMovementCases));
        const typedBatch = await page.evaluate(verifyTypedBatch,{move:approvalFixture("move_x_v1",5),
            checkout:approvalFixture("checkout",7),
            ledger:approvalFixture("ledger",9,"--input-bytes","261")});
        const ranges = await page.evaluate(verifyRanges,rangeFixture(sdk));
        for (const name of ["worker-example.mjs","typed-client.d.ts","typed-client.d.mts","typed-replay.d.ts","typed-replay.d.mts"]) {
            assert.equal(digest(read(name)),record.sha256[name]);
            assert.deepEqual(read(name),fs.readFileSync(path.join(sdk,"examples",name)));
        }
        assert.deepEqual(read("typed-client.d.ts"),read("typed-client.d.mts"));
        const modes = spec.matrix._modes["typed-worker"];
        assert.deepEqual(modes,JSON.parse(read("targets.json")).execution_modes["typed-worker"]);
        const {cases,bundles,modules,forecasts,linked} = snapshotCases(sdk);
        const linkedStops = await page.evaluate(require("./verify-linked.cjs").verifyLinked,{bundles,linked});
        assert.deepEqual(linkedStops,["complete","host","deferred","trap"]);
        const fuelForecast = await page.evaluate(verifyForecast,{bundles,fixtures:forecasts});
        for (const [name,source] of Object.entries(modules)) baseline.set(name,source);
        const packedResults = await page.evaluate(verifyResults,{...bundles,move:multi.move,damage:multi.damage});
        const generatedInputs = await page.evaluate(verifyInputs,bundles);
        const snapshotPreflight = await page.evaluate(compareSnapshots,{cases,bundles,modes});
        assert.deepEqual(snapshotPreflight.verified.sort(),Object.keys(modes).sort());
        const fixtures = preflightFixtures();
        await page.evaluate(verifyPreflight,fixtures);
        await page.evaluate(verifyTyped,{checkout:approvalFixture("checkout",7),
            ledger:approvalFixture("ledger",9,"--input-bytes","261")});
        const result = await page.evaluate(verify,{source,bits64:bits});
        assert.deepEqual(result.direct,expected);
        assert.deepEqual(result.worker,expected);
        for (const event of result.events) assert.deepEqual(event,expected[0]);
        const report = {packedResults,fuelForecast,generatedInputs,typedReplay,diagnostics,linkedStops,snapshotPreflight,sprite_batch_v2:sprite,tickFuelBaseline,planSession,ranges,typedBatch,preflightCases:fixtures.length,singleWorker,bytesProfile,chrome:browser.version(),cpu:os.cpus()[0].model,events:expected,
            memoryBytes:record.memoryBytes,stackBytes:record.stackBytes,
            runtimeBytes:runtime.reduce((sum,file)=>sum+read(file).length,0)};
        if (process.argv.includes("--bench")) {
            const cdp = await browser.newBrowserCDPSession();
            let peak = 0;
            const sample = async () => {
                const {processInfo} = await cdp.send("SystemInfo.getProcessInfo");
                let sum = 0;
                for (const {id} of processInfo) {
                    try {
                        const status = fs.readFileSync("/proc/"+id+"/status","utf8");
                        sum += Number(/^VmRSS:\s+(\d+)/m.exec(status)?.[1] ?? 0);
                    } catch (err) { if (err.code !== "ENOENT") throw err; }
                }
                peak = Math.max(peak,sum);
            };
            await sample();
            let error;
            const timer = setInterval(()=>sample().catch(e=>{error=e;}),250);
            try { report.timings = await page.evaluate(bench); }
            finally { clearInterval(timer); }
            if (error) throw error;
            report.sampledChromeRssKiB = peak;
        }
        console.log(JSON.stringify(report,null,2));
    } finally { await browser.close(); }
}
main().catch(err=>{console.error(err);process.exitCode=1;}).finally(()=>server.close());
