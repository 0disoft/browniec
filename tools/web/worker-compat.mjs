// Keep this guard with the host while changing immutable SDK directories.
// Check the verified target's declaration before invoking an older client.
export function requireWorkerMode(targets,mode) {
    if (targets?.schema!=="brownie.targets/1" || targets.targets?.["typed-worker"]?.interface!=="typed")
        throw TypeError("invalid typed Worker target");
    const modes = targets.execution_modes?.["typed-worker"];
    if (mode==="rows" || mode==="batch") {
        if (!modes && targets.web_features?.includes("typed-worker")) return;
        if (modes?.[mode]?.budget==="row") return;
    }
    if ((mode==="session" || mode==="fuelBatch") && modes?.[mode]?.budget==="tick" &&
        modes[mode].plans===(mode==="session" ? 2 : 1)) return;
    throw new RangeError("unsupported Worker mode");
}
