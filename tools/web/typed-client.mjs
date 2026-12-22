import {maxBytes,modes} from "./worker-compat.mjs";
import {checkedCell} from "./typed-cells.mjs";
export {forecastLinkedFuel,forecastFuel} from "./typed-batch.mjs";
export {cellFromJSON,cellToJSON,tickDiagnostics} from "./typed-cells.mjs";
import {packRows,packSteps,unpackResults,resultThreshold} from "./typed-batch.mjs";
import {tickDeadline} from "./deadline.mjs";

function freeze(obj) {
    if (obj && typeof obj==="object") {
        for (const v of Object.values(obj)) freeze(v);
        Object.freeze(obj);
    }
    return obj;
}
function timeout() { return new DOMException("worker deadline exceeded","TimeoutError"); }
function abort() { return new DOMException("session cancelled","AbortError"); }

function interruption(status,generation,sent) {
    const report = {generation,committed:false,index:null,key:null,status,reason:status,
        spent:sent ? null : 0n,unknown:sent};
    const error = status==="timeout" ? timeout() :
        ["cancelled","closed","revoked"].includes(status) ? abort() : Error("Worker "+status);
    return Object.assign(error,{report});
}

function checkReport(result,snapshot,slots,budget) {
    if (result.generation!==snapshot.generation || result.unknown!==false ||
        typeof result.spent!=="bigint" || result.spent<0n || result.spent>budget)
        throw Error("invalid tick report");
    function matches(event,i) {
        const plan = snapshot.plans[slots[i]];
        return event?.key===plan.key && event.generation===plan.generation;
    }
    if (result.committed===true) {
        if (!Array.isArray(result.events) || result.events.length!==slots.length)
            throw Error("incomplete tick");
        let spent = 0n;
        for (const [i,event] of result.events.entries()) {
            if (!matches(event,i) || event.outcome!=="return") throw Error("wrong step");
            spent += BigInt(event.fuel_used);
        }
        if (spent!==result.spent) throw Error("invalid tick charge");
        return result;
    }
    const {index,event} = result;
    if (result.committed!==false || "events" in result || !Number.isInteger(index) ||
        index<0 || index>=slots.length || !matches(event,index) || result.key!==event.key ||
        !["fail","trap","denied","deferred"].includes(event.outcome))
        throw Error("invalid tick stop");
    return {...result,status:event.outcome,reason:event.reason ?? event.error ?? event.outcome};
}

// One active approval. Every candidate gets its own Wasm instance so rejection
// cannot overwrite the live plan. Recovery never stores or resends tick inputs.
const multi = Symbol();
const asText = (_,value)=>typeof value==="bigint" ? String(value) : value;
export class TypedWorker {
    #multi;
    #floor = 0;
    constructor(mode) { this.#multi = mode===multi; }
    #live;
    #trusted;
    #operation;
    #closed = false;
    #sequence = 0;
    #revoked = new Map();

    get plan() { return this.#live?.plan; }

    #begin(signal) {
        if (this.#closed || this.#operation) throw Error(this.#closed ? "closed" : "busy");
        if (signal!==undefined && !(signal instanceof AbortSignal)) throw TypeError("invalid signal");
        signal?.throwIfAborted();
        const op = {signal,abort:()=>this.cancel()};
        signal?.addEventListener("abort",op.abort,{once:true});
        this.#operation = op;
        return op;
    }
    #end(op) {
        op.signal?.removeEventListener("abort",op.abort);
        if (this.#operation===op) this.#operation = undefined;
    }
    #check(op) {
        if (this.#operation!==op || op.signal?.aborted) throw abort();
    }
    cancel() {
        const op = this.#operation;
        if (!op) return;
        op.stop ??= "cancelled";
        this.#end(op);
        op.reject?.(abort());
        op.worker?.terminate();
        if (this.#live && this.#live.worker===op.worker) this.#live = undefined;
    }
    revoke() {
        const plan = this.#trusted?.plan;
        if (plan) {
            if (this.#multi) this.#floor = plan.generation;
            for (const item of plan.plans ?? [plan])
                this.#revoked.set(item.deployment_digest,Math.max(item.generation,this.#revoked.get(item.deployment_digest) ?? 0));
        }
        this.#trusted = undefined;
        if (this.#operation) this.#operation.stop = this.#closed ? "closed" : "revoked";
        this.cancel();
        this.#live?.worker.terminate();
        this.#live = undefined;
    }
    close() { this.#closed = true; this.revoke(); }

    #request(op,worker,action,args,ms) {
        this.#check(op);
        const id = ++this.#sequence;
        const end = performance.now()+ms;
        op.worker = worker;
        op.id = id;
        op.end = end;
        return new Promise((resolve,reject)=>{
            const timer = setTimeout(()=>finish(timeout()),Math.ceil(ms));
            let settled = false;
            const finish = (error,result)=>{
                if (settled) return;
                settled = true;
                clearTimeout(timer);
                worker.onmessage = worker.onerror = worker.onmessageerror = null;
                op.reject = undefined;
                if (error) reject(error);
                else resolve(result);
            };
            op.reject = finish;
            worker.onerror = worker.onmessageerror = ()=>finish(Error("worker failure"));
            worker.onmessage = ({data})=>{
                if (settled || this.#operation!==op || data?.id!==id) return;
                if (performance.now()>=end) return finish(timeout());
                if (!data.result || data.failure) {
                    const error = Error(data.failure || "invalid response");
                    if ((action==="prepare" || action==="prepareSession") && data.failure==="invalid approval or input")
                        Object.assign(error,{outcome:"denied",error:4});
                    return finish(error);
                }
                finish(null,action==="steps" || action==="linked" ? data : data.result);
            };
            try {
                const message = {id,op:action,args};
                if (action==="batch" || action==="fuelBatch" || action==="steps" || action==="linked") worker.postMessage(message,[args.buffer]);
                else worker.postMessage(message);
                op.sent = true;
            }
            catch (err) { finish(err); }
        });
    }

    async prepare(bundle,{signal,timeoutMs=5000}={}) {
        const left = tickDeadline(timeoutMs);
        const op = this.#begin(signal);
        let worker;
        try {
            const snapshot = structuredClone(bundle);
            this.#check(op);
            worker = new Worker(new URL("./typed-worker.mjs",import.meta.url),{type:"module"});
            const action = this.#multi ? "prepareSession" : "prepare";
            const plan = freeze(await this.#request(op,worker,action,snapshot,left()));
            this.#check(op);
            const current = this.#trusted?.plan;
            if (this.#multi) {
                if (plan.generation<=this.#floor || (current && (plan.generation<current.generation ||
                    (plan.generation===current.generation && JSON.stringify(plan,asText)!==JSON.stringify(current,asText)))))
                    throw Error("revoked or stale snapshot");
                for (const item of plan.plans) {
                    this.#validate(item);
                    for (const prior of current?.plans ?? []) this.#validate(item,prior);
                }
            } else this.#validate(plan,current);
            left();
            this.#live?.worker.terminate();
            this.#trusted = {snapshot,plan};
            this.#live = {worker,plan};
            return plan;
        } catch (err) {
            worker?.terminate();
            throw err;
        } finally { this.#end(op); }
    }

    #validate(plan,current) {
        const digest = plan.deployment_digest;
        if (plan.generation <= (this.#revoked.get(digest) ?? 0) ||
            (current?.deployment_digest===digest && plan.generation<current.generation))
            throw Error("revoked or stale generation");
        if (current?.deployment_digest===digest && current.generation===plan.generation && current.ranges) {
            for (const [key,{min,max}] of Object.entries(current.ranges)) {
                const next = plan.ranges?.[key];
                if (!next || next.min<min || next.max>max)
                    throw Object.assign(Error("relaxing ranges requires a new generation"),{outcome:"denied",error:4});
            }
        }
    }

    async [multi](snapshot,steps,{tickFuel,tickTimeoutMs,signal,packedResults=false}={},linked=false) {
        if (typeof packedResults!=="boolean") throw TypeError("expected boolean packedResults");
        if (tickTimeoutMs===undefined) throw TypeError("missing tickTimeoutMs");
        const remaining = tickDeadline(tickTimeoutMs);
        const live = this.#live;
        if (!this.#multi || !live || live.plan!==snapshot) throw Error("stale snapshot");
        if (signal instanceof AbortSignal && signal.aborted)
            throw interruption("cancelled",snapshot.generation,false);
        const op = this.#begin(signal);
        try {
            const {request,slots} = packSteps(snapshot,steps,tickFuel,maxBytes,linked);
            if (packedResults && request.count>=resultThreshold) request.packedResults = true;
            const ms = Math.min(...snapshot.plans.map(p=>p.limits.deadline_ms),remaining());
            const reply = await this.#request(op,live.worker,linked ? "linked" : "steps",request,ms);
            const report = request.packedResults && reply.result.committed!==false ?
                unpackResults(reply.result,snapshot,request.count,slots,tickFuel) :
                checkReport(reply.result,snapshot,slots,tickFuel);
            this.#check(op);
            if (live!==this.#live || reply.id!==op.id || report.generation!==snapshot.generation)
                throw Error("stale result");
            remaining();
            if (performance.now()>=op.end) throw timeout();
            return report;
        } catch (err) {
            if (op.worker && this.#live===live) {
                live.worker.terminate();
                this.#live = undefined;
            }
            if (op.stop || op.worker || err?.name==="TimeoutError") {
                const status = op.stop ?? (err?.name==="TimeoutError" ? "timeout" : "worker_error");
                throw interruption(status,snapshot.generation,op.sent===true);
            }
            throw err;
        } finally { this.#end(op); }
    }

    async recover(options) {
        if (!this.#trusted || this.#live) throw Error("no interrupted approval");
        return this.prepare(this.#trusted.snapshot,options);
    }

    async tick(plan,args,options) {
        const report = await this.tickMany(plan,[args],options);
        return report.committed ? report.events[0] : report.event;
    }

    async tickMany(plan,rows,{signal,tickTimeoutMs,timeoutMs,batch=false,tickFuel,caps,packedResults=false}={}) {
        if (typeof packedResults!=="boolean" || (packedResults && tickFuel===undefined))
            throw TypeError("packedResults requires shared Fuel");
        const shared = tickFuel!==undefined;
        if ((shared && !batch) || (!shared && caps!==undefined))
            throw TypeError("shared Fuel requires batch and tickFuel");
        if (typeof batch!=="boolean" || (batch && (tickTimeoutMs===undefined || timeoutMs!==undefined)))
            throw TypeError("batch requires tickTimeoutMs and no per-call timeoutMs");
        const remaining = tickDeadline(tickTimeoutMs);
        if (!this.#live || this.#live.plan!==plan) throw Error("stale or unapproved plan");
        const cap = plan.limits.deadline_ms;
        if (timeoutMs!==undefined && (!Number.isInteger(timeoutMs) || timeoutMs<1 || timeoutMs>cap))
            throw RangeError("timeout exceeds grant");
        const limits = shared ? modes.fuelBatch : batch ? modes.batch : modes.rows;
        if (!Array.isArray(rows) || !rows.length || rows.length>limits.steps) throw RangeError("invalid row count");
        const op = this.#begin(signal);
        const live = this.#live;
        try {
            if (batch) {
                const packed = packRows(plan.signature.params,rows,maxBytes,tickFuel,caps);
                if (packedResults && packed.count>=resultThreshold) packed.packedResults = true;
                const report = await this.#request(op,live.worker,shared ? "fuelBatch" : "batch",packed,Math.min(cap,remaining()));
                const result = packed.packedResults && report.committed!==false ?
                    unpackResults(report,plan,packed.count,null,tickFuel) : report;
                this.#check(op);
                remaining();
                return result;
            }
            const inputs = rows.map(args=>{
                if (!Array.isArray(args) || args.length!==plan.signature.params.length)
                    throw TypeError("invalid row");
                return plan.signature.params.map(([,kind],i)=>{
                    const v = args[i];
                    if (kind==="bytes" && v instanceof Uint8Array && v.buffer instanceof ArrayBuffer &&
                        !v.buffer.resizable && !v.buffer.detached && v.byteLength<=maxBytes)
                        return new Uint8Array(v);
                    return checkedCell(kind,v);
                });
            });
            const events = [];
            for (const args of inputs) {
                const ms = Math.min(timeoutMs ?? cap,remaining());
                const event = await this.#request(op,live.worker,"tick",args,ms);
                this.#check(op);
                event.generation = plan.generation;
                remaining();
                if (event.outcome!=="return") return {committed:false,index:events.length,event};
                events.push(event);
            }
            this.#check(op);
            remaining();
            return {committed:true,events};
        } catch (err) {
            if (op.worker && this.#live===live) {
                live.worker.terminate();
                this.#live = undefined;
            }
            throw err;
        } finally { this.#end(op); }
    }
}

export class TypedPlanSession {
    #host = new TypedWorker(multi);
    get snapshot() { return this.#host.plan; }
    prepare(approval,options) { return this.#host.prepare(approval,options); }
    tick(snapshot,steps,options) { return this.#host[multi](snapshot,steps,options); }
    tickLinked(snapshot,steps,options) { return this.#host[multi](snapshot,steps,options,true); }
    recover(options) { return this.#host.recover(options); }
    cancel() { this.#host.cancel(); }
    revoke() { this.#host.revoke(); }
    close() { this.#host.close(); }
}
