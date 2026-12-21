// Compare the existing row budgets and movement session against native measurements.
async function captureFuel({native,grants}) {
    const {TypedWorker,createMovement} = await import("./brownie.mjs");
    const {rule} = await import("./movement.mjs");
    if (rule!==grants.move_x_v1.source) throw Error("different movement source");
    const session = new TypedWorker();
    const typed = {};
    try {
        for (const [name,fixture] of Object.entries(native)) {
            const plan = await session.prepare(grants[name]);
            const zero = structuredClone(grants[name]);
            zero.run.limits.fuel = zero.policy.limits.fuel = 0;
            const denied = await session.prepare(zero).then(()=>false,
                e=>e.outcome==="denied" && e.error===4);
            if (!denied || session.plan!==plan) throw Error("zero approval replaced active plan");
            const row = values=>plan.signature.params.map(([,type],i)=>
                type==="i64" ? BigInt(values[i]) : values[i]);
            const rows = fixture.rows.map(row);
            const modes = {};
            for (const batch of [false,true]) {
                const options = {batch,tickTimeoutMs:1000};
                const success = await session.tickMany(plan,rows,options);
                const failure = await session.tickMany(plan,[rows[0],row(fixture.failure)],options);
                modes[batch ? "batch" : "rows"] = {success,failure};
            }
            const shared = {};
            for (const [key,test] of Object.entries(fixture.cases)) {
                // Malformed cells are rejected locally before a Worker request.
                if (key==="invalidCell") continue;
                const inputs = key==="guest" ? [rows[0],row(fixture.failure)] : rows;
                shared[key] = await session.tickMany(plan,inputs,{batch:true,tickTimeoutMs:1000,
                    tickFuel:BigInt(test.budget),caps:[plan.bound,test.cap]});
            }
            typed[name] = {bound:plan.bound,modes,shared};
        }
    } finally { session.close(); }

    const game = await createMovement({worker:true,singleWorker:true});
    const movement = {};
    try {
        const {rows,failure,cases} = native.move_x_v1;
        for (const key of ["sum","sumMinusOne","firstOnly","zero","guest"]) {
            const inputs = key==="guest" ? [rows[0],failure] : rows;
            const positions = Int32Array.from(inputs,([x])=>x);
            const changes = Int32Array.from(inputs,([,dx])=>dx);
            const report = await game.advance(positions,changes,new Uint8Array(2),Number(cases[key].budget));
            movement[key] = {report,positions:Array.from(positions)};
        }
    } finally { game.close(); }
    return {typed,movement};
}

const assert = require("node:assert/strict");

function compareFuel({native,grants},{typed,movement}) {
    const result = {native:{},rowBudgets:{},movement:{}};
    for (const [name,fixture] of Object.entries(native)) {
        const {bound,events,failed,cases} = fixture;
        const {run,deployment} = grants[name];
        assert.equal(typed[name].bound,bound);
        assert.equal(run.limits.fuel,bound);
        assert.equal(deployment.cost_model,"brownie.fuel/4");
        const expected = event=>({...event,generation:run.generation,output:deployment.output,
            value:event.value===null ? null : deployment.output==="i64" ? BigInt(event.value) : Number(event.value)});
        for (const mode of ["rows","batch"]) {
            const {success,failure} = typed[name].modes[mode];
            assert.deepEqual(success,{committed:true,events:events.map(expected)});
            assert.deepEqual(failure,{committed:false,index:1,event:expected(failed)});
        }
        for (const [key,test] of Object.entries(cases)) {
            if (key==="invalidCell") continue;
            const report = typed[name].shared[key];
            assert.equal(report.committed,test.committed);
            assert.equal(report.spent,BigInt(test.spent));
            assert.equal(report.unknown,test.unknown);
            if (report.committed) assert.deepEqual(report.events,events.map(expected));
            else {
                assert.equal(report.events,undefined);
                assert.equal(report.index,test.index);
                assert.equal(report.event.outcome,test.stop);
                if (key==="guest") assert.deepEqual(report.event,expected(failed));
                else assert.equal(report.event.fuel_used,0);
            }
        }
        result.native[name] = cases;
        const observed = typed[name].modes.rows;
        result.rowBudgets[name] = {bound,used:observed.success.events.map(e=>e.fuel_used),
            values:observed.success.events.map(e=>String(e.value)),failure:observed.failure.event.outcome,
            failureFuel:observed.failure.event.fuel_used};
    }
    const {events,cases,failed,rows,failure} = native.move_x_v1;
    for (const key of ["sum","sumMinusOne","firstOnly","zero","guest"]) {
        const {report,positions} = movement[key];
        const stop = {complete:"complete",fuel:"deferred",rule:"trap"}[report.stop];
        const actual = {stop,index:report.index ?? report.completed,spent:report.spent};
        const expected = cases[key];
        assert.deepEqual(actual,{stop:expected.stop,index:expected.index,spent:expected.spent});
        const original = [rows[0][0],key==="guest" ? failure[0] : rows[1][0]];
        assert.deepEqual(positions,expected.committed ? events.map(e=>Number(e.value)) : original);
        if (stop==="trap") {
            assert.equal(report.error,failed.error);
            assert.equal(report.offset,failed.offset);
        }
        result.movement[key] = actual;
    }
    return result;
}

module.exports = {captureFuel,compareFuel};
