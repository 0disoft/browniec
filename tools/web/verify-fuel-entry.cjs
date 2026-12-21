// Run only against the temporary BC5_VERIFY_FUEL instance, never the SDK.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {pathToFileURL} = require("node:url");

async function main() {
    const spec = JSON.parse(fs.readFileSync(path.join(process.argv[2],"spec/parity.json")));
    const {inspect} = await import(pathToFileURL(path.resolve("fairyc.mjs")));
    const {exports:e} = await WebAssembly.instantiate(await inspect(fs.readFileSync("fairyc.wasm")));
    e.emscripten_stack_init();
    e.__set_stack_limits(e.emscripten_stack_get_base(),16);
    e._initialize();
    const input = new Uint8Array(e.memory.buffer,e.fairy_inputs(),e.bytes_capacity());
    let calls = 0;
    for (const id of ["add","web-limit"]) {
        const vector = spec.vectors.find(v=>v.id===id);
        const wire = Buffer.from(spec.profiles[vector.profile].signature,"hex");
        const binary = id==="web-limit";
        const grant = vector.fuel;
        e.fairy_begin();
        for (const byte of Buffer.from(vector.source)) e.fairy_push(byte);
        input.set(wire);
        assert.equal(binary ? e.bytes_prepare(grant,wire.length,64) : e.scalar_prepare(grant,wire.length),0);
        const generation = e.fairy_generation(), bound = e.fairy_bound();
        assert.ok(bound>0 && bound<grant);
        input.fill(0,0,64);
        const n = binary ? 64 : 2;
        const limited = binary ? e.bytes_tick_capped : e.scalar_tick_capped;
        const legacy = binary ? e.bytes_tick : e.scalar_tick;
        for (const cap of [bound,0,bound-1,bound+1,0xffffffff]) {
            const deferred = cap<bound;
            assert.equal(limited(generation,n,cap),deferred ? 8 : 0);
            if (deferred) {
                for (let i=0;i<6;i++) assert.equal(e.fairy_event(i),0);
            } else {
                calls++;
                assert.equal(e.probe_fuel(),Math.min(grant,cap));
                assert.equal(e.fairy_event(4),0);
            }
            assert.equal(e.probe_entries(),calls);
        }
        assert.equal(legacy(generation,n),0);
        assert.equal(e.probe_fuel(),grant);
        assert.equal(e.probe_entries(),++calls);
    }
    console.log("PASS instrumented Wasm: 4 deferrals with zero VM entries, 8 admitted calls");
}
main().catch(err=>{console.error(err);process.exitCode=1;});
