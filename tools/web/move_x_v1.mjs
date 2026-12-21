import {EngineWorker, tickCells, rule} from "./brownie.mjs";

// The input cells and the engine's sprite record use distinct wire formats.
export async function moveSprite() {
    const engine = new EngineWorker();
    try {
        await engine.start();
        const plan = await engine.prepare(rule, 5);
        if (plan.status !== 0) throw Error("movement approval failed");
        const input = new DataView(new ArrayBuffer(16));
        input.setBigInt64(0, 10n, true);
        input.setBigInt64(8, -3n, true);
        const result = await tickCells(engine, plan, new Uint8Array(input.buffer), {timeoutMs:1000});
        if (result.outcome !== "return") throw Error("movement failed");
        const sprite = new DataView(new ArrayBuffer(16));
        [result.x, 20, 8, 8].forEach((value, i) => sprite.setInt32(i * 4, value, true));
        return new Uint8Array(sprite.buffer);
    } finally {
        engine.close();
    }
}
