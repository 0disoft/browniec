// Serve instrumented copies only to the Workers created by this test.
function traceModule(source) {
    const marker = "const {exports: e} = await WebAssembly.instantiate(module);";
    if (source.split(marker).length!==2) throw Error("unexpected scalar loader");
    return `
const calls = {fetches:0,compiles:0};
const fetchAsset = globalThis.fetch.bind(globalThis);
const compile = WebAssembly.compile;
const modules = new Set(), memories = new Set(), buffers = new Set();
globalThis.fetch = (...args)=>{ calls.fetches++; return fetchAsset(...args); };
WebAssembly.compile = (...args)=>{ calls.compiles++; return compile(...args); };
` + source.replace(marker,marker+`
    modules.add(module);
    memories.add(e.memory);
    buffers.add(e.memory.buffer);
    self.postMessage({lifecycle:{...calls,modules:modules.size,memories:memories.size,
        buffers:buffers.size,bytes:e.memory.buffer.byteLength,asset:import.meta.url}});
`);
}

async function verifyPreparation({move,damage}) {
    const check = (ok,label)=>{ if (!ok) throw Error("module preparation: "+label); };
    const Native = window.Worker;
    const history = [];
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            const trace = [];
            history.push(trace);
            this.addEventListener("message",({data})=>{
                if (data.lifecycle) trace.push(data.lifecycle);
            });
        }
    };
    const sessions = [];
    try {
        const plans = [{key:"move",bundle:move},{key:"damage",bundle:damage}];
        const steps = [{key:"move",args:[10,3]},{key:"damage",args:[10,3]}];
        async function exercise(session,snapshot) {
            const r = await session.tick(snapshot,steps,{tickFuel:10n,tickTimeoutMs:1000});
            check(r.committed && r.spent===10n && r.events[0].value===13 &&
                r.events[1].value===7 && r.events[0].generation===5 &&
                r.events[1].generation===7,"independent execution");
        }
        for (const prefix of ["./","./replacement/"]) {
            const {TypedPlanSession} = await import(prefix+"typed-client.mjs");
            const session = new TypedPlanSession();
            sessions.push(session);
            const snapshot = await session.prepare({generation:1,plans,shareModule:true});
            await exercise(session,snapshot);
            if (sessions.length===1) {
                // Fail only after the second VM has been created, at plan preparation.
                const invalid = structuredClone(plans);
                invalid[1].bundle.run.limits.fuel = 1;
                const rejected = await session.prepare({generation:2,plans:invalid,shareModule:true}).then(()=>false,
                    err=>err.outcome==="denied");
                check(rejected && session.snapshot===snapshot,"failed replacement");
                await exercise(session,snapshot);
            }
        }
        await exercise(sessions[0],sessions[0].snapshot);
        const original = sessions[0];
        const separate = await original.prepare({generation:3,plans});
        await exercise(original,separate);
        const one = await original.prepare({generation:4,plans:plans.slice(0,1),shareModule:true});
        const only = await original.tick(one,steps.slice(0,1),{tickFuel:5n,tickTimeoutMs:1000});
        check(only.committed && only.events[0].value===13,"single-plan fallback");
        check(history.length===5,"automatic retry");
        for (const [i,trace] of history.entries()) {
            check(trace.length===(i===4 ? 1 : 2),"instance count");
            for (const [j,event] of trace.entries()) {
                const expected = i===3 ? j+1 : 1;
                check(event.fetches===expected && event.compiles===expected && event.modules===expected,
                    "module reuse");
                check(event.memories===j+1 && event.buffers===j+1 && event.bytes===16777216,"linear memory");
                check(new URL(event.asset).pathname===(i===2?"/replacement/scalar.mjs":"/scalar.mjs"),"SDK path");
            }
        }
        return {workers:history.length,sharedFetches:1,defaultFetches:2,memoriesPerPair:2};
    } finally {
        for (const session of sessions) session.close();
        window.Worker = Native;
    }
}

// The browser suite above exercises real asset loads. Inject failures only
// into the Node loader test and require a new explicit call after each one.
async function verifyLoader(web) {
    const assert = require("node:assert/strict");
    const {readFileSync} = require("node:fs");
    const {loadScalarPair,loadScalar,load} = await import(web+"/scalar.mjs");
    const bytes = readFileSync(web+"/scalar.wasm");
    const original = globalThis.fetch;
    const calls = [];
    try {
        globalThis.fetch = async url=>{
            calls.push(String(url));
            if (calls.length===1) return new Response(null,{status:503});
            if (calls.length===2) return new Response(Uint8Array.of(0,1,2));
            return new Response(bytes);
        };
        await assert.rejects(loadScalarPair(),/wasm fetch failed 503/);
        assert.equal(calls.length,1);
        await assert.rejects(loadScalarPair(),WebAssembly.CompileError);
        assert.equal(calls.length,2);
        const [a,b] = await loadScalarPair();
        assert.equal(calls.length,3);
        assert.notEqual(a,b);
        assert.notEqual(a,await loadScalar());
        assert.notEqual(b,await load("custom.wasm"));
        assert.equal(calls.length,5);
        assert.equal(calls[4],"custom.wasm");
    } finally { globalThis.fetch = original; }
}

module.exports = {traceModule,verifyPreparation,verifyLoader};
