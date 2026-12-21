import {tickDeadline} from "./deadline.mjs";

export async function openMovementWorker(validate) {
    const worker = new Worker(new URL("./movement-worker.mjs",import.meta.url),{type:"module"});
    let sequence = 0, pending, closed = false;
    function stop(error) {
        if (closed) return;
        closed = true;
        worker.terminate();
        pending?.finish(error);
    }
    function close() { stop(new DOMException("movement closed","AbortError")); }
    worker.onerror = worker.onmessageerror = ()=>stop(Error("movement Worker failed"));
    worker.onmessage = ({data})=>{
        const p = pending;
        if (closed || !p || data?.id!==p.id) return;
        try {
            if (p.id===0) {
                p.remaining();
                if (!data.ready) throw Error("movement not ready");
                return p.finish();
            }
            const {report,positions} = data;
            const {completed,spent,calls,stop:reason} = report;
            if (!Number.isInteger(completed) || completed<0 || completed>p.count ||
                !Number.isInteger(spent) || spent<0 || spent>p.budget ||
                !Number.isInteger(calls) || calls<0 || calls>completed ||
                !["complete","fuel","rule"].includes(reason) ||
                (reason==="rule" && (completed===0 || report.index!==completed-1 || !report.error)) ||
                (reason==="fuel" && completed===p.count) ||
                (reason!=="complete" && positions!==undefined))
                throw Error("invalid movement report");
            const single = p.count===1;
            const valid = single ? typeof positions==="number" && (positions|0)===positions :
                positions instanceof Int32Array && positions.length===p.count;
            if (reason==="complete" && (completed!==p.count || !valid ||
                p.output.length!==p.count)) throw Error("invalid movement output");
            p.signal?.throwIfAborted();
            p.remaining();
            if (reason==="complete") {
                if (single) p.output[0] = positions;
                else p.output.set(positions);
            }
            p.finish(null,report);
        } catch (error) { stop(error); }
    };
    function request(info,message,transfers) {
        return new Promise((resolve,reject)=>{
            const abort = ()=>stop(new DOMException("movement cancelled","AbortError"));
            const timer = setTimeout(()=>stop(new DOMException("movement deadline exceeded","TimeoutError")),
                Math.ceil(info.remaining()));
            function finish(error,report) {
                clearTimeout(timer);
                info.signal?.removeEventListener("abort",abort);
                pending = undefined;
                if (error) reject(error);
                else resolve(report);
            }
            pending = {...info,finish};
            info.signal?.addEventListener("abort",abort,{once:true});
            if (message) {
                try { worker.postMessage(message,transfers); }
                catch (error) { stop(error); }
            }
        });
    }
    await request({id:0,remaining:tickDeadline(5000)});
    async function advance(positions,changes,operations,budget,
                           {grouped=true,signal,timeoutMs=1000,tickTimeoutMs}={}) {
        if (closed || pending) throw Error(closed ? "closed" : "busy");
        const total = tickDeadline(tickTimeoutMs);
        const count = validate(positions,changes,operations,budget);
        if (signal!==undefined && !(signal instanceof AbortSignal)) throw TypeError("invalid signal");
        signal?.throwIfAborted();
        const id = ++sequence;

        const call = tickDeadline(timeoutMs);
        const remaining = ()=>Math.min(total(),call());
        const info = {id,signal,count,budget,output:positions,remaining};
        if (count===1) return request(info,{id,single:true,positions:positions[0],
            changes:changes[0],operations:operations[0],budget,grouped:!!grouped});
        const x = new Int32Array(positions), dx = new Int32Array(changes), modes = new Uint8Array(operations);
        return request(info,
            {id,positions:x,changes:dx,operations:modes,budget,grouped:!!grouped},
            [x.buffer,dx.buffer,modes.buffer]);
    }
    return Object.freeze({advance,close});
}
