// Used by generated Worker input modules. Approval remains with the Worker.
import {TypedPlanSession,TypedWorker} from "./typed-client.mjs";
import {checkedCell} from "./typed-cells.mjs";
import {fixedPacket} from "./typed-batch.mjs";

export function bindInputs(worker,expected,session) {
    if (!(worker instanceof (session ? TypedPlanSession : TypedWorker)))
        throw TypeError("wrong Worker mode");
    const current = ()=>session ? worker.snapshot : worker.plan;
    const handle = current();
    if (!handle || (session && handle.plans.length!==expected.length))
        throw Error("expected approved Worker plans");
    const plans = new Map();
    for (const [key,deployment,program,rule,params,output] of expected) {
        const plan = session ? handle.plans.find(p=>p.key===key) : handle;
        if (!plan || plan.deployment_digest!==deployment || plan.program_digest!==program ||
            plan.signature.rule!==rule || plan.signature.output!==output ||
            JSON.stringify(plan.signature.params)!==JSON.stringify(params))
            throw Error("Worker signature or deployment changed: "+key);
        plans.set(key,plan);
    }
    return (key,...args)=>{
        if (current()!==handle) throw Error("stale Worker input binding");
        const plan = plans.get(key);
        if (!plan || args.length!==plan.signature.params.length)
            throw TypeError("unexpected Worker key or argument count");
        for (const [i,[name,kind]] of plan.signature.params.entries()) {
            if (kind==="bytes") {
                args[i] = fixedPacket(args[i],plan.limits.input_bytes);
                continue;
            }
            const value = checkedCell(kind,args[i]);
            const range = plan.ranges?.[name];
            if (range && (value<range.min || value>range.max))
                throw RangeError("outside approved range: "+name);
        }
        return session ? {key,args,generation:plan.generation,snapshot:handle.generation} : args;
    };
}
