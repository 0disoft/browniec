import {cellBytes,maxBytes,modes} from "./worker-compat.mjs";
// Explicit opt-in for a new tick. Never retry a settled or interrupted request.
import {fixedPacket,linkIndex} from "./typed-batch.mjs";
import {TypedPlanSession,TypedWorker,cellToJSON,tickDiagnostics} from "./typed-client.mjs";

function binding(plan) {
    return {
        generation:String(plan.generation),deployment_digest:plan.deployment_digest,
        limits:plan.limits,bound:plan.bound,
        ranges:Object.fromEntries(Object.entries(plan.ranges ?? {}).map(([key,{min,max}])=>
            [key,{min:String(min),max:String(max)}]))
    };
}

function inputRow(params,args) {
    if (params[0]?.[1]==="bytes") return {hex:Uint8Array.prototype.toHex.call(args[0])};
    return Object.fromEntries(params.map(([name,kind],i)=>[name,cellToJSON(kind,args[i])]));
}

function observation(report) {
    const stop = report.committed ? "complete" : report.event.outcome;
    if (report.unknown!==false || !["complete","fail","trap","deferred"].includes(stop))
        return null;
    // Bounded by 4096 steps * 16,000,000 Fuel. The v1 field is a JSON integer.
    if (typeof report.spent!=="bigint" || report.spent<0n || report.spent>BigInt(Number.MAX_SAFE_INTEGER))
        return null;
    const guest = stop==="fail" || stop==="trap";
    return {
        stop,index:report.committed ? report.events.length : report.index,
        spent:Number(report.spent),unknown:false,committed:report.committed,
        error:guest ? report.event.error : 0,reason:guest ? report.event.reason : null,
        offset:guest ? report.event.offset : null,
        values:report.committed ? report.events.map(({value})=>typeof value==="boolean" ? value : String(value)) : []
    };
}

export async function recordWorkerTick(worker,handle,steps,{tickFuel,tickTimeoutMs,signal,includeInputs=false,linked=false}) {
    const multi = worker instanceof TypedPlanSession;
    if (typeof linked!=="boolean" || (linked && !multi)) throw TypeError("linked recording requires a session");
    const limits = linked ? modes.linked : multi ? modes.session : modes.fuelBatch;
    const current = multi ? worker.snapshot : worker instanceof TypedWorker && worker.plan;
    if (!current || current!==handle) throw Error("stale or unsupported Worker");
    if (typeof includeInputs!=="boolean" || !Array.isArray(steps) || !steps.length || steps.length>limits.steps)
        throw TypeError("invalid recording request");
    const tick = {schema:"brownie.tick/1",fuel:cellToJSON("u64",tickFuel),steps:[]};
    const bindings = Object.create(null), inputs = Object.create(null), refs = new Set();
    const rows = [];
    let size = 0, prior;
    const count = steps.length;
    for (let i=0;i<count;i++) {
        const step = steps[i];
        const {key,input,args,previous,generation,snapshot,cap=0xffffffff} = step;
        if (typeof input!=="string" || !/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$/.test(input) || refs.has(input))
            throw TypeError("expected unique input reference");
        if (typeof key!=="string" || !/^[A-Za-z_][A-Za-z_0-9]{0,63}$/.test(key) ||
            (!multi && rows.length && key!==rows[0].key)) throw TypeError("invalid plan key");
        const plan = multi ? handle.plans.find(p=>p.key===key) : handle;
        if (!plan || (generation!==undefined && generation!==plan.generation) ||
            (snapshot!==undefined && (!multi || snapshot!==handle.generation)) ||
            (!linked && previous!==undefined && previous!==null)) throw TypeError("unsupported step binding");
        if (!Number.isInteger(cap) || cap<0 || cap>0xffffffff) throw RangeError("invalid step cap");
        const field = linked ? linkIndex(plan,previous,prior) : -1;
        prior = plan;
        const params = plan.signature.params.filter((_,index)=>index!==field);
        if (!Array.isArray(args) || args.length!==params.length) throw TypeError("invalid arguments");
        const row = params.map((_,i)=>args[i]);
        const binary = params[0]?.[1]==="bytes";
        const packet = binary ? fixedPacket(row[0],maxBytes) : null;
        size += limits.header + (packet ? limits.packet_header+packet.byteLength : row.length*cellBytes);
        if (size>limits.payload) throw RangeError("recording exceeds tick payload limit");
        if (packet) row[0] = new Uint8Array(packet);
        refs.add(input);
        bindings[key] ??= binding(plan);
        if (includeInputs) inputs[input] = inputRow(params,row);
        tick.steps.push({plan:key,input,cap,previous:previous ?? null});
        rows.push({key,args:row,cap,previous});
    }
    const result = {tick,bindings,...(includeInputs ? {inputs} : {})};
    const options = {tickFuel,tickTimeoutMs,signal};
    let report;
    try {
        report = linked ? await worker.tickLinked(handle,rows,options) :
            multi ? await worker.tick(handle,rows,options) :
            await worker.tickMany(handle,rows.map(r=>r.args),{...options,batch:true,caps:rows.map(r=>r.cap)});
    } catch (error) {
        const stop = error?.report;
        const unavailable = stop?.status ?? (error?.name==="TimeoutError" ? "timeout" :
            error?.name==="AbortError" ? "cancelled" : null);
        if (!unavailable) throw error;
        return {...result,observed:null,unavailable,diagnostics:stop ? tickDiagnostics(handle,stop) : []};
    }
    const observed = observation(report);
    return {...result,observed,unavailable:observed ? null : report.event.outcome,
        diagnostics:tickDiagnostics(handle,report,[...refs])};
}
