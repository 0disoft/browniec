import {inspect,openModule} from "./scalar.mjs";

const unknown=2n**64n-1n;
let active;
class ProfileFailure extends Error {
    constructor(code,asset,status) {
        super(code);
        this.detail={code,asset,status};
    }
}
function requireValid(ok) {
    if (!ok) throw new ProfileFailure(active?"execution":"rejected");
}
async function verified(name,expected) {
    let bytes;
    try {
        const res=await fetch(new URL(name,import.meta.url),{redirect:"error"});
        if (!res.ok) throw new ProfileFailure("http",name,res.status);
        bytes=new Uint8Array(await res.arrayBuffer());
    } catch (error) {
        if (error instanceof ProfileFailure) throw error;
        throw new ProfileFailure("network",name);
    }
    const hash=new Uint8Array(await crypto.subtle.digest("SHA-256",bytes));
    if (Array.from(hash,b=>b.toString(16).padStart(2,"0")).join("")!==expected)
        throw new ProfileFailure("digest",name);
    return bytes;
}
function generation(text) {
    requireValid(typeof text==="string" && /^[1-9][0-9]{0,19}$/.test(text) && BigInt(text)<=unknown);
    return text;
}
async function prepare(grant) {
    const profile=JSON.parse(new TextDecoder().decode(await verified("profile.json",grant.profileHash)));
    const proof=profile.targets[2];
    requireValid(profile.schema==="brownie.cross/1" && proof.target===3 && proof.features===1 &&
        Object.keys(grant).length===8 && Object.keys(proof).every(k=>grant[k]===proof[k]) &&
        Number.isInteger(grant.deadline_ms) && grant.deadline_ms>=1 && grant.deadline_ms<=60000);
    generation(grant.generation);
    const module=await inspect(await verified("scalar.wasm",profile.wasm["scalar.wasm"]));
    const packetModule=await WebAssembly.compile(await verified("packet.wasm",profile.wasm["packet.wasm"]));
    requireValid(WebAssembly.Module.imports(packetModule).length===0);
    const {exports:parser}=await WebAssembly.instantiate(packetModule);
    // Each scalar instance checks its own fixed 256-page limit in openModule.
    requireValid(parser.memory.buffer.byteLength+2*256*65536===proof.memory);
    const nodes=[];
    let bound=4+1+profile.policy.packet.fields+2;
    for (const [i,node] of profile.policy.nodes.entries()) {
        const vm=await openModule(module);
        const signature={rule:["owner","suspension"][i],params:[["x","bool"]],output:"i32"};
        const plan=vm.prepare(node.source,signature,proof.fuel);
        requireValid(plan.status===0);
        bound+=plan.bound+3;
        nodes.push({vm,plan,node});
    }
    requireValid(bound===proof.fuel);
    active={grant,parser,nodes};
}
function run({bytes,suspended,cancelled,expected}) {
    const {parser,grant,nodes}=active;
    const start=performance.now();
    const event=[grant.generation,0,0,0,0,0,0,0,0,0,unknown,0,0,0,0,0];
    const stop=status=>{event[1]=status;return event.map(String);};
    if (generation(expected)!==grant.generation) return stop(7);
    if (!(bytes instanceof Uint8Array) || !(bytes.buffer instanceof ArrayBuffer) ||
        bytes.length>32 || (bytes.length>=2 && bytes.length>2+bytes[0]*256+bytes[1]) ||
        typeof suspended!=="boolean" || typeof cancelled!=="boolean") return stop(10);
    if (cancelled) return stop(12);
    const input=new Uint8Array(parser.memory.buffer,parser.staging(),32);
    input.set(bytes);
    const [status,error,field,offset,consumed,cost]=new BigUint64Array(
        parser.memory.buffer,parser.parse(bytes.length),6);
    event[5]=4+Number(cost);
    event[6]=consumed;
    event[9]=error;
    event[10]=field;
    event[11]=offset;
    if (status) return stop(status);
    let winner=0,tag=4,reason=0;
    for (const [i,{vm,plan,node}] of nodes.entries()) {
        const vote=vm.tick(plan,[i?suspended:Boolean(input[0])]);
        requireValid(vote.outcome==="return" && vote.fuel_used<=plan.bound);
        const next=[3,2,4][vote.value];
        requireValid(next!==undefined);
        const fuel=vote.fuel_used+3;
        event[5]+=fuel;
        event[7]++;
        event[12+2*i]=next;
        event[13+2*i]=fuel;
        if (next!==4 && (tag===4 || (tag===2 && next===3))) {
            winner=node.id;
            tag=next;
            reason=next===3?node.vote.deny:node.vote.allow;
        }
    }
    requireValid(event[5]+1<=grant.fuel);
    if (performance.now()-start>=grant.deadline_ms) throw new ProfileFailure("deadline");
    event[2]=tag; event[3]=reason; event[4]=winner; event[5]++; event[8]=1;
    return stop(0);
}
self.onmessage=async ({data})=>{
    try {
        if (!active) {
            await prepare(data);
            self.postMessage({ready:true});
        } else self.postMessage({event:run(data)});
    } catch (error) {
        const detail=error instanceof ProfileFailure?error.detail:{code:active?"execution":"prepare"};
        self.postMessage({rejected:true,...detail});
        self.close();
    }
};
