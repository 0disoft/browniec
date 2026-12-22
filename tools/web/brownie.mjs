export {forecastLinkedFuel,forecastFuel,TypedWorker,TypedPlanSession,cellFromJSON,cellToJSON,tickDiagnostics} from "./typed-client.mjs";
// Experimental move_x_v1 bridge. The engine owns approval, the caller owns state.
export {load, batchCapacity} from "./fairyc.mjs";
export {EngineWorker} from "./client.mjs";
export {createMovement, rule} from "./movement.mjs";

export function tickCells(engine, plan, bytes, options) {
    if (!(bytes instanceof Uint8Array) || bytes.byteLength !== 16 ||
        !(bytes.buffer instanceof ArrayBuffer) || bytes.buffer.resizable)
        throw RangeError("expected two fixed little-endian cells");
    const cells = new DataView(bytes.buffer, bytes.byteOffset, 16);
    const x = cells.getBigInt64(0, true), dx = cells.getBigInt64(8, true);
    if (BigInt.asIntN(32, x) !== x || BigInt.asIntN(32, dx) !== dx)
        throw RangeError("expected sign-extended i32");
    return engine.tick(plan, Number(x), Number(dx), options);
}
