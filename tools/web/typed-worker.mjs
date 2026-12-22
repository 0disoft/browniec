import {cellBytes,maxBytes,modes} from "./worker-compat.mjs";
import {checkedCell,cellFromJSON} from "./typed-cells.mjs";
import {executeRows,executeSteps,packResults,resultThreshold} from "./typed-batch.mjs";
import {loadScalar,loadScalarPair} from "./scalar.mjs";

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

// Count members before JSON.parse collapses duplicate (including escaped) names.
function parsePolicy(text) {
    requireValid(text.length<=65536);
    const tokens = text.replace(/"(?:\\.|[^"\\])*"/g,'""');
    const members = tokens.split(":").length-1;
    requireValid(!/[.eE]/.test(tokens.replace(/true|false/g,"")));
    let seen = 0;
    const value = JSON.parse(text,(_,v,context)=>{
        // Recover the original integer token before Number rounding can affect approval.
        if (typeof v==="number" && !Number.isSafeInteger(v)) {
            requireValid(typeof context?.source==="string");
            return BigInt(context.source);
        }
        if (v && typeof v==="object" && !Array.isArray(v)) seen+=Object.keys(v).length;
        return v;
    });
    requireValid(members===seen);
    return value;
}

function endpoint(kind,value) {
    if (kind==="i32") return checkedCell(kind,value);
    if (typeof value==="string") return cellFromJSON(kind,value);
    if (Number.isSafeInteger(value)) {
        value = BigInt(value);
    }
    return checkedCell(kind,value);
}

const policySchemas = ["brownie.policy/4", "brownie.policy/5"], rangeTypes = ["i32", "i64", "u64"];
const maxParams = 8;
async function validateApproval({source,deployment:d,policy,run}) {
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
    if (typeof policy==="string") policy = parsePolicy(policy);
    const constrained = policy.schema==="brownie.policy/5";
    fields(policy,constrained ? "capabilities deployment_digest generation limits ranges schema" :
        "capabilities deployment_digest generation limits schema");
    let ranges;
    if (constrained) {
        const input = policy.ranges;
        requireValid(input && Object.getPrototypeOf(input)===Object.prototype);
        const names = Object.keys(input);
        requireValid(names.length>0 && names.length<=params.length);
        ranges = names.map(name=>{
            const index = params.findIndex(([field])=>field===name);
            requireValid(index>=0 && rangeTypes.includes(params[index][1]));
            fields(input[name],"max min");
            const kind = params[index][1];
            const min = endpoint(kind,input[name].min);
            const max = endpoint(kind,input[name].max);
            requireValid(min<=max);
            return [index,min,max];
        }).sort((a,b)=>a[0]-b[0]);
    }
    fields(run,"deployment_digest generation limits schema");
    requireValid(policySchemas.includes(policy.schema) && run.schema==="brownie.run/4" &&
        Array.isArray(policy.capabilities) && !policy.capabilities.length &&
        policy.generation===run.generation && Number.isSafeInteger(run.generation) && run.generation>0);
    for (const grant of [policy,run]) {
        requireValid(grant.deployment_digest===identity);
        fields(grant.limits,"deadline_ms fuel input_bytes");
        const {fuel,deadline_ms,input_bytes} = grant.limits;
        requireValid(Number.isInteger(fuel) && fuel>=1 && fuel<=16000000 &&
            Number.isInteger(deadline_ms) && deadline_ms>=1 && deadline_ms<=60000 &&
            Number.isInteger(input_bytes) && (binary ? input_bytes>=1 && input_bytes<=maxBytes :
                input_bytes===params.length*cellBytes));
    }
    for (const k of Object.keys(run.limits)) requireValid(run.limits[k]<=policy.limits[k]);
    const signature = {rule:d.rule,params,output:d.output};
    return {source,signature,run,binary,ranges,program,identity};
}

function instantiate({source,signature,run,binary,ranges,program,identity},vm) {
    const plan = vm.prepare(source,signature,run.limits.fuel,binary ? run.limits.input_bytes : undefined,ranges);
    requireValid(plan.status===0 && plan.bound>0 && plan.bound<=run.limits.fuel);
    const info = {program_digest:program,deployment_digest:identity,generation:run.generation,
        signature,limits:run.limits,bound:plan.bound,...(ranges ? {
            ranges:Object.fromEntries(ranges.map(([i,min,max])=>[signature.params[i][0],{min,max}]))
        } : {})};
    return {info,execute:args=>vm.tick(plan,args),capped:(args,cap)=>vm.tickCapped(plan,args,cap)};
}

async function approveSession({generation,plans,shareModule=false}) {
    requireValid(typeof shareModule==="boolean");
    requireValid(Number.isSafeInteger(generation) && generation>0 &&
        Array.isArray(plans) && plans.length>=1 && plans.length<=modes.session.plans);
    const keys = new Set();
    const checked = [];
    for (const {key,bundle} of plans) {
        requireValid(typeof key==="string" && /^[A-Za-z_][A-Za-z_0-9]{0,63}$/.test(key) && !keys.has(key));
        keys.add(key);
        checked.push(await validateApproval(bundle));
    }
    const pair = shareModule && checked.length===2 ? await loadScalarPair() : null;
    const engines = [];
    for (const item of checked)
        engines.push(instantiate(item,pair ? pair[engines.length] : await loadScalar()));
    const snapshot = {generation,plans:engines.map(({info},i)=>({key:plans[i].key,...info}))};
    return {snapshot,run:(args,linked)=>executeSteps(snapshot,args,engines,maxBytes,linked)};
}

let single, session, preparing = false;
async function dispatch(op,args) {
    if (!single && !session && !preparing) {
        preparing = true;
        if (op==="prepareSession") {
            session = await approveSession(args);
            return session.snapshot;
        }
        if (op==="prepare") {
            single = instantiate(await validateApproval(args),await loadScalar());
            return single.info;
        }
    }
    if ((op==="steps" || op==="linked") && session) return session.run(args,op==="linked");
    if (op==="tick" && single) return single.execute(args);
    if ((op==="batch" || op==="fuelBatch") && single) {
        const shared = op==="fuelBatch";
        return executeRows(args,single.info.signature.params,single.info.generation,
            shared ? single.capped : single.execute,maxBytes,shared);
    }
    throw Error("invalid operation");
}

self.onmessage = async ({data:{id,op,args}})=>{
    try {
        const result = await dispatch(op,args);
        if ((op==="steps" || op==="linked" || op==="fuelBatch") && args.packedResults===true &&
            result.committed && result.events.length>=resultThreshold) {
            const packed = packResults(result,session ? session.snapshot.plans : [single.info]);
            self.postMessage({id,result:packed},[packed.buffer]);
        } else self.postMessage({id,result});
    } catch (err) {
        self.postMessage({id,failure:err instanceof WebAssembly.RuntimeError ? "Wasm trap" : "invalid approval or input"});
        self.close();
    }
};
