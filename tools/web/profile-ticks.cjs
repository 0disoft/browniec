// Local benchmark only. Never modify or publish the staged SDK.
const fs = require("node:fs");
const path = require("node:path");
const {createHash} = require("node:crypto");

function probes(web,record) {
    const files = new Map();
    for (const name of ["typed-client.mjs","typed-worker.mjs","typed-batch.mjs","scalar.mjs","scalar.wasm"]) {
        const bytes = fs.readFileSync(path.join(web,name));
        if (createHash("sha256").update(bytes).digest("hex")!==record.sha256[name])
            throw Error("profile asset mismatch: "+name);
        if (name.endsWith(".mjs")) files.set(name,bytes.toString());
    }
    function edit(name,marker,replacement,count=1) {
        const source = files.get(name);
        if (source.split(marker).length!==count+1) throw Error("stale profile marker: "+marker);
        files.set(name,source.replaceAll(marker,replacement));
    }
    const client = "typed-client.mjs", worker = "typed-worker.mjs";
    for (const marker of ["const {request,slots} = packSteps", "const packed = packRows"])
        edit(client,marker,"const packStart = performance.now(); "+marker);
    for (const marker of ["const ms = Math.min(...snapshot.plans", "const report = await this.#request(op,live.worker,shared"])
        edit(client,marker,"globalThis.packMs = performance.now()-packStart; "+marker);
    edit(client,"worker.onmessage = ({data})=>{",
        "worker.onmessage = ({data})=>{ globalThis.receivedAt = performance.now();");

    // Return measurements only after the last request. No timing fields in normal replies.
    edit(worker,"self.onmessage = async ({data:{id,op,args}})=>{",`
const samples = [];
self.onmessage = async ({data:{id,op,args}})=>{
    if (op==="profileRead") {
        self.postMessage({samples,linear:globalThis.linear});
        return;
    }
    if (op==="steps" || op==="fuelBatch") {
        const p = globalThis.probe = {write:0,wasm:0,read:0,calls:0};
        const start = performance.now();
        const result = await dispatch(op,args);
        const end = performance.now();
        self.postMessage({id,result});
        p.post = performance.now()-end;
        p.decode = p.loop-start;
        p.assemble = end-p.loop-p.write-p.wasm-p.read;
        samples.push(p);
        return;
    }`);
    edit("typed-batch.mjs","function runShared(count,tickFuel,stepAt) {",
        "function runShared(count,tickFuel,stepAt) { globalThis.probe.loop = performance.now();");
    const scalar = "scalar.mjs";
    edit(scalar,"const staging = e.fairy_inputs() >>> 0;",
        "(globalThis.linear ??= []).push(e.memory.buffer.byteLength); const staging = e.fairy_inputs() >>> 0;");
    edit(scalar,"function execute(plan,args,cap) {",
        "function execute(plan,args,cap) { const p=globalThis.probe, begin=performance.now();");
    edit(scalar,"const status = cap===undefined ?",
        "const staged=performance.now(); const status = cap===undefined ?",2);
    edit(scalar,"if (status===8) return deferred(plan);",
        "const executed=performance.now(); if (status===8) return deferred(plan);",2);
    edit(scalar,"return result(plan);",`
        const event=result(plan);
        p.read+=performance.now()-executed;
        p.wasm+=executed-staged;
        p.write+=staged-begin;
        p.calls++;
        return event;`,2);
    return files;
}

module.exports = {probes};
