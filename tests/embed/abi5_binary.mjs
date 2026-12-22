// Replay the same byte patterns in the installed direct scalar Wasm host.
import {readFileSync} from "node:fs";
import {join} from "node:path";
import {pathToFileURL} from "node:url";

const root = process.argv[2];
const {load} = await import(pathToFileURL(join(root, "scalar.mjs")));
const wasm = readFileSync(join(root, "scalar.wasm"));
const vm = await load("data:application/wasm;base64," + wasm.toString("base64"));
const groups = JSON.parse(readFileSync(0, "utf8"));
const events = {};
for (const [name, {source, output, cases, limit}] of Object.entries(groups)) {
    const signature = {rule: name === "ledger" ? "ledger" : "f", params: [["packet", "bytes"]], output};
    const plan = vm.prepare(source, signature, 16000000, Math.min(limit, vm.bytesCapacity));
    if (plan.status || !plan.bound) throw Error(name + " " + JSON.stringify(plan));
    for (const {id, pattern, size} of cases) {
        const bytes = new Uint8Array(size);
        if (size) Buffer.from(bytes.buffer).fill(Buffer.from(pattern, "hex"));
        const {outcome, value, error, reason, offset, fuel_used} = vm.tick(plan, [bytes]);
        events[name + "/" + id] = outcome === "denied" ? {outcome, error} :
            {outcome, value: value === null ? null : String(value), error, reason, offset, fuel_used};
    }
}
console.log(JSON.stringify(events));
