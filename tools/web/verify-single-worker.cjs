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

// Observe the two private Wasm instances without extending the SDK wire format.
// Only the second, diagnostic Worker receives this in-memory loader.
function traceMovement(source) {
    function after(marker, observation) {
        if (source.split(marker).length !== 2) throw Error("unexpected movement loader: "+marker);
        source = source.replace(marker, marker+observation);
    }
    after("const {exports: e} = await WebAssembly.instantiate(module);",
        "const instance = ++instances;");
    after("const status = e.fairy_prepare(fuel);",
        "self.postMessage({approval:{instance,text,fuel,status,generation:generation()}});");
    after("const status = e.fairy_tick(plan, x, dx);",
        `self.postMessage({event:{instance,plan,x,dx,status,generation:generation(),
            words:Array.from({length:6},(_,i)=>e.fairy_event(i)>>>0)}});`);
    return "let instances = 0;\n"+source;
}

async function movementVectors({vectors,matrix,trace}) {
    const {createMovement} = await import("./brownie.mjs");
    const {movementSources} = await import("./movement-replay.mjs");
    const sources = [movementSources.add,movementSources.sub];
    const Native = window.Worker;
    const approvals = [], events = [], rows = [], reports = [];
    const seen = new Set();
    const check = (ok,what)=>{ if (!ok) throw Error("movement parity: "+what); };
    let workers = 0, game;
    window.Worker = class extends Native {
        constructor(...args) {
            super(...args);
            workers++;
            this.addEventListener("message",({data})=>{
                if (data.approval) approvals.push(data.approval);
                if (data.event) events.push(data.event);
            });
        }
    };
    try {
        game = await createMovement({worker:true,singleWorker:true});
        check(workers===1 && approvals.length===(trace?2:0),"startup");
        const plans = sources.map(text=>approvals.find(p=>p.text===text));
        if (trace) {
            check(plans.every(p=>p && !p.status && p.fuel===5 && p.generation>0) &&
                plans[0].instance!==plans[1].instance,"fixed plans");
        }
        for (const v of vectors) {
            if (matrix["single-worker"][v.id]==="unsupported") {
                rows.push(null);
                continue;
            }
            const mode = sources.indexOf(v.source);
            check(mode>=0 && v.cells.length===2 && v.cells.every(n=>String(Number(n)|0)===n),v.id);
            const [x,dx] = v.cells.map(Number);
            const positions = Int32Array.of(x);
            const report = await game.advance(positions,Int32Array.of(dx),Uint8Array.of(mode),v.fuel);
            const committed = report.stop==="complete";
            check(report.completed===1 && report.calls===1 &&
                (committed || (report.stop==="rule" && report.index===0 && positions[0]===x)),v.id);
            reports.push({id:v.id,report,x:positions[0]});
            if (!trace) continue;
            const p = plans[mode], e = events.shift();
            check(e && !events.length && e.instance===p.instance && e.plan===p.generation &&
                e.generation===p.generation && !e.status && e.x===x && e.dx===dx,v.id+" plan");
            const [low,high,used,offset,error,detail] = e.words;
            check(used===report.spent && (committed ?
                !error && (low|0)===positions[0] && (high|0)===(low>>31) :
                error===report.error && offset===report.offset),v.id+" result");
            const reason = error===40 ? new TextDecoder().decode(
                new TextEncoder().encode(v.source).slice(offset,offset+detail)) : null;
            rows.push({output:"i32",outcome:error===40?"fail":error?"trap":"return",
                value:committed?String(positions[0]):null,error,reason,fuel_used:String(used),
                offset,completed:report.completed,committed,
                generation_change:seen.has(e.instance)?"retained":"initial"});
            seen.add(e.instance);
        }
        check(workers===1 && approvals.length===(trace?2:0) && !events.length,"unexpected lifecycle");
        return {reports,rows};
    } finally {
        game?.close();
        window.Worker = Native;
    }
}

module.exports = {verifySingleWorker,measureSingleWorker,traceMovement,movementVectors};
