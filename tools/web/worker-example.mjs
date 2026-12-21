// Pass a new TypedPlanSession and reviewed move_x_v1 and damage_v1 bundles.
/**
 * @param {import("./typed-client.mjs").TypedPlanSession} session
 * @param {import("./typed-client.mjs").Bundle} move
 * @param {import("./typed-client.mjs").Bundle} damage
 */
export async function runExample(session,move,damage) {
    const snapshot = await session.prepare({generation:1, plans:[
        {key:"move",bundle:move}, {key:"damage",bundle:damage}
    ]});
    return session.tick(snapshot,[
        {key:"move",args:[10,-3],snapshot:1},
        {key:"damage",args:[80,12],snapshot:1},
        {key:"move",args:[30,4],snapshot:1}
    ],{tickFuel:15n,tickTimeoutMs:1000});
}
