import {executeRows} from "./typed-batch.mjs";
import {loadScalar} from "./scalar.mjs";

const encoder = new TextEncoder();
async function digest(text) {
    const bytes = await crypto.subtle.digest("SHA-256",encoder.encode(text));
    return Array.from(new Uint8Array(bytes),n=>n.toString(16).padStart(2,"0")).join("");
}

// Accepted deployment strings are ASCII. Match the CLI's sorted compact JSON.
function canonical(value) {
    if (Array.isArray(value)) return "["+value.map(canonical).join(",")+"]";
    if (value && typeof value === "object")
        return "{"+Object.keys(value).sort().map(k=>JSON.stringify(k)+":"+canonical(value[k])).join(",")+"}";
    return JSON.stringify(value);
}
function requireValid(ok) {
    if (!ok) throw Error("unsupported or mismatched approval");
}
function fields(obj,names) {
    requireValid(obj && typeof obj==="object" && !Array.isArray(obj) &&
        Object.keys(obj).sort().join(" ")===names && Object.keys(obj).every(k=>!k.includes(" ")));
}

const policySchema = "brownie.policy/4", maxParams = 8, maxBytes = 65536;
async function approve({source,deployment:d,policy,run}) {
    fields(d,"cost_model inputs output program_digest project rule schema");
    fields(d.project,"requires schema source");
    requireValid(d.schema==="brownie.deployment/4" && d.cost_model==="brownie.fuel/4" &&
        d.project.schema==="brownie.project/4" && Array.isArray(d.project.requires) &&
        !d.project.requires.length && typeof d.project.source==="string" &&
        /^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,230}\.brc$/.test(d.project.source) &&
        typeof source==="string" && encoder.encode(source).length<=65536 &&
        Array.isArray(d.inputs) && d.inputs.length<=maxParams);
    const params = d.inputs.map(field=>{
        fields(field,"name type");
        return [field.name,field.type];
    });
    const binary = params.length===1 && params[0][1]==="bytes";
    const program = await digest("brownie.program/4|rule/3|pure|fuel/4|"+await digest(source));
    requireValid(program===d.program_digest);
    const identity = await digest(canonical(d));
    fields(policy,"capabilities deployment_digest generation limits schema");
    fields(run,"deployment_digest generation limits schema");
    requireValid(policy.schema===policySchema && run.schema==="brownie.run/4" &&
        Array.isArray(policy.capabilities) && !policy.capabilities.length &&
        policy.generation===run.generation && Number.isSafeInteger(run.generation) && run.generation>0);
    for (const grant of [policy,run]) {
        requireValid(grant.deployment_digest===identity);
        fields(grant.limits,"deadline_ms fuel input_bytes");
        const {fuel,deadline_ms,input_bytes} = grant.limits;
        requireValid(Number.isInteger(fuel) && fuel>=1 && fuel<=16000000 &&
            Number.isInteger(deadline_ms) && deadline_ms>=1 && deadline_ms<=60000 &&
            Number.isInteger(input_bytes) && (binary ? input_bytes>=1 && input_bytes<=maxBytes :
                input_bytes===params.length*8));
    }
    for (const k of Object.keys(run.limits)) requireValid(run.limits[k]<=policy.limits[k]);
    const signature = {rule:d.rule,params,output:d.output};
    const vm = await loadScalar();
    const plan = vm.prepare(source,signature,run.limits.fuel,binary ? run.limits.input_bytes : undefined);
    requireValid(plan.status===0 && plan.bound>0 && plan.bound<=run.limits.fuel);
    execute = args=>vm.tick(plan,args);
    batch = rows=>executeRows(rows,params,run.generation,execute,maxBytes);
    return {program_digest:program,deployment_digest:identity,generation:run.generation,
        signature,limits:run.limits,bound:plan.bound};
}

let execute, batch;
self.onmessage = async ({data:{id,op,args}})=>{
    try {
        if (op==="prepare" && !execute) self.postMessage({id,result:await approve(args)});
        else if (op==="tick" && execute) self.postMessage({id,result:execute(args)});
        else if (op==="batch" && batch) self.postMessage({id,result:batch(args)});
        else throw Error("invalid operation");
    } catch (err) {
        self.postMessage({id,failure:err instanceof WebAssembly.RuntimeError ? "Wasm trap" : "invalid approval or input"});
        self.close();
    }
};
