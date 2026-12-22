// Generated Worker contract by tools/abi5/contracts.py
export const cellBytes = 8, maxBytes = 65536;
export const modes = Object.freeze({
    rows: Object.freeze({"plans": 1, "budget": "row", "steps": 4096, "payload": null, "header": 0, "packet_header": 0, "previous": false, "replay": false}),
    batch: Object.freeze({"plans": 1, "budget": "row", "steps": 4096, "payload": 1048576, "header": 0, "packet_header": 8, "previous": false, "replay": false}),
    fuelBatch: Object.freeze({"plans": 1, "budget": "tick", "steps": 4096, "payload": 1048576, "header": 8, "packet_header": 8, "previous": false, "replay": true}),
    session: Object.freeze({"plans": 2, "budget": "tick", "steps": 4096, "payload": 1048576, "header": 8, "packet_header": 4, "previous": false, "replay": true}),
    linked: Object.freeze({"plans": 2, "budget": "tick", "steps": 4096, "payload": 1048576, "header": 12, "packet_header": 4, "previous": true, "replay": false}),
});
// End Worker contract

// Keep this guard with the host while changing immutable SDK directories.
// Check the verified target's declaration before invoking an older client.
export function requireWorkerMode(targets,mode) {
    if (targets?.schema!=="brownie.targets/1" || targets.targets?.["typed-worker"]?.interface!=="typed")
        throw TypeError("invalid typed Worker target");
    if (mode==="linked" && !targets.web_features?.includes("linked-session"))
        throw new RangeError("unsupported Worker mode");
    const declared = targets.execution_modes?.["typed-worker"];
    const expected = Object.hasOwn(modes,mode) && modes[mode];
    if (expected && typeof mode==="string") {
        if (!declared && expected.budget==="row" && targets.web_features?.includes("typed-worker")) return;
        const actual = declared?.[mode];
        if (actual && Object.keys(expected).every(key=>actual[key]===expected[key])) return;
    }
    throw new RangeError("unsupported Worker mode");
}
