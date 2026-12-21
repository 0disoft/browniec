// Optional cross-SDK check. Use a trusted, verified Brownie bundle and
// locally built Fairy Frames v2 modules. Neither checkout needs the other.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {resolve} from "node:path";
import {pathToFileURL} from "node:url";

const [manifest,frames,example] = process.argv.slice(2);
const read = path=>JSON.parse(readFileSync(path,"utf8"));
const fixture = read(new URL("../../tests/fixtures/sprite_batch_v2.json",import.meta.url));
assert.deepEqual(read(resolve(example,"fixture.json")),fixture);
const {initial,delta,frameHexLE} = fixture;
const {checks} = read(manifest);
assert.ok(checks.chrome.passed);
const {typed,session} = checks.chrome.sprite_batch_v2;
assert.deepEqual(typed,session);
assert.equal(typed.frameHexLE,frameHexLE);
assert.equal(typed.spent,20);
assert.deepEqual(typed.overflow,{index:2,spent:14,unchanged:true});
const cells = Uint8Array.from(Buffer.from(typed.cellsHexLE,"hex"));
assert.equal(cells.length,32);

const {applyCells} = await import(pathToFileURL(resolve(example,"positions.mjs")));
const {loadChecked} = await import(pathToFileURL(resolve(frames,"fairyc.mjs")));
const wasm = readFileSync(resolve(frames,"fairyc.wasm")).toString("base64");
const host = await loadChecked("data:application/wasm;base64,"+wasm);
const hex = frame=>Buffer.from(frame.copyTo(new Int32Array(8)).buffer).toString("hex");
try {
    const start = host.init(Int32Array.from(initial.flat()));
    const before = hex(start);
    const moved = host.tickBatch(Int32Array.from(delta.flat()),start);
    assert.equal(hex(moved),frameHexLE);
    const reset = host.applyPositions(Int32Array.from(initial.flatMap(row=>row.slice(0,2))),moved);
    assert.equal(hex(reset),before);
    const applied = applyCells(host,cells,new Int32Array(4),reset);
    assert.equal(hex(applied),frameHexLE);

    const edge = host.applyPositions(Int32Array.of(10,20,2147483647,10),applied);
    const original = hex(edge);
    assert.throws(()=>host.tickBatch(Int32Array.of(-3,0,1,1),edge),WebAssembly.RuntimeError);
    assert.equal(hex(host.frame()),original);
    console.log("PASS sprite_batch_v2: deltas, Chrome cells and overflow rollback",frameHexLE);
} finally {
    host.shutdown();
}
