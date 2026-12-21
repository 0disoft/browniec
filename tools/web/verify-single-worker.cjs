// Executed in Chrome by verify.cjs. Count host messages, not VM calls.
async function verifySingleWorker() {
    const {createMovement} = await import("./brownie.mjs");
    const check = (ok,what)=>{ if (!ok) throw Error("single Worker: "+what); };
    async function rejects(task,name) {
        try { await task; } catch (e) { if (e.name===name) return; throw e; }
        throw Error("expected "+name);
    }
    const Native = window.Worker;
    let created = 0, requests = 0, late = false, leaked = false, now = 0;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            created++;
            this.addEventListener("message",({data})=>{
                if (late && data.report) now+=200;
                if (data.report && data.report.stop!=="complete")
                    leaked ||= "positions" in data;
            });
        }
        postMessage(message,...rest) {
            requests++;
            return super.postMessage(message,...rest);
        }
    };
    const direct = await createMovement();
    let game;
    try {
        game = await createMovement({worker:true,singleWorker:true});
        check(created===1 && requests===0,"startup");
        async function compare(initial,steps,modes,budget,grouped=true) {
            const a = Int32Array.from(initial), b = a.slice();
            const dx = Int32Array.from(steps), op = Uint8Array.from(modes);
            const expected = await direct.advance(a,dx,op,budget,{grouped});
            const start = requests;
            const task = game.advance(b,dx,op,budget,{grouped});
            dx.fill(0);
            op.fill(0);
            const actual = await task;
            check(requests===start+1 && b.join()===a.join(),"request count or snapshot");
            check(JSON.stringify(actual)===JSON.stringify(expected),"report "+JSON.stringify(actual));
            if (actual.stop!=="complete") check(b.join()===initial.join(),"partial update");
            return actual;
        }
        const state = new Int32Array(1000).fill(10);
        const steps = new Int32Array(1000).fill(-3);
        const alternating = Uint8Array.from(steps,(_,i)=>i%2);
        const report = await compare(state,steps,alternating,5000);
        check(requests===1 && report.spent===5000 && report.calls===1000,"alternating");
        check((await compare(state,steps,new Uint8Array(1000),5000)).calls===1,"same plan");
        for (const grouped of [true,false]) {
            await compare([4],[3],[1],5,grouped);
            await compare([2147483647],[1],[0],5,grouped);
            await compare([10,-10,7,9,0,1,5],[-3,3,-3,5,8,2,0],[0,0,1,1,2,3,0],35,grouped);
            await compare([1,2,2147483647,3],[1,1,1,1],[0,0,0,1],20,grouped);
            await compare([2147483646,0,0],[1,1,2],[0,2,3],15,grouped);
            await compare(state,steps,alternating,4999,grouped);
            await compare([1,2],[1,1],[0,1],0,grouped);
        }
        const max = new Int32Array(4096);
        await compare(max,max,new Uint8Array(4096),20480);
        const invalid = alternating.slice();
        invalid[0] = 2;
        await rejects(game.advance(state,steps,invalid,5000),"RangeError");
        const before = requests;
        const prior = AbortSignal.abort();
        await rejects(game.advance(state,steps,alternating,5000,{signal:prior}),"AbortError");
        check(requests===before,"aborted before dispatch");
        const controller = new AbortController();
        const task = game.advance(state,steps,alternating,5000,{signal:controller.signal});
        const busy = rejects(game.advance(state,steps,alternating,5000),"Error");
        controller.abort();
        await busy;
        await rejects(task,"AbortError");
        check(state.every(x=>x===10),"cancel rollback");
        game.close();
        game = await createMovement({worker:true,singleWorker:true});
        const closing = game.advance(state,steps,alternating,5000);
        game.close();
        await rejects(closing,"AbortError");
        check(state.every(x=>x===10),"close rollback");
        game = await createMovement({worker:true,singleWorker:true});
        Object.defineProperty(performance,"now",{configurable:true,value:()=>now});
        late = true;
        await rejects(game.advance(state,steps,alternating,5000,{tickTimeoutMs:100}),"TimeoutError");
        check(state.every(x=>x===10),"late commit");
        check(!leaked,"staged state leaked");
        return {rows:1000,requests:1,spent:report.spent,dispatches:report.calls};
    } finally {
        delete performance.now;
        window.Worker = Native;
        game?.close();
        direct.close();
    }
}

async function measureSingleWorker() {
    const old = await import("./baseline/movement.mjs");
    const current = await import("./movement.mjs");
    const games = [];
    const results = [];
    try {
        games.push(await old.createMovement({worker:true}));
        games.push(await current.createMovement({worker:true,singleWorker:true}));
        for (const [count,alternating,repeats] of [[1,false,100],[1000,false,10],[1000,true,1]]) {
            const modes = Uint8Array.from({length:count},(_,i)=>alternating ? i%2 : 0);
            const delta = new Int32Array(count).fill(-3);
            const states = games.map(()=>new Int32Array(count).fill(10));
            const samples = [[],[]];
            for (let pair=-4; pair<36; pair++) {
                for (let side=0; side<2; side++) {
                    const key = (pair+side)&1;
                    const start = performance.now();
                    for (let i=0; i<repeats; i++) {
                        const r = await games[key].advance(states[key],delta,modes,count*5,{grouped:true});
                        if (r.stop!=="complete" || r.spent!==count*5 || r.calls!==(alternating ? count : 1))
                            throw Error("incorrect movement dispatch");
                    }
                    if (pair>=0) samples[key].push((performance.now()-start)*1000/repeats);
                }
                if (!states[0].every((x,i)=>x===states[1][i])) throw Error("state mismatch");
            }
            const [before,after] = samples.map(s=>s.sort((a,b)=>a-b)[Math.ceil(s.length*0.95)-1]);
            results.push({count,alternating,repeats,before,after,change:100*(after/before-1)});
        }
    } finally { for (const game of games) game.close(); }
    return results;
}

module.exports = {verifySingleWorker,measureSingleWorker};
