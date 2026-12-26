const fs=require("node:fs");
const http=require("node:http");
const assert=require("node:assert/strict");
const {createHash}=require("node:crypto");
const {chromium}=require("playwright");
const root=process.argv[2];
const corpus=JSON.parse(fs.readFileSync(0,"utf8"));
const profile=fs.readFileSync(root+"/profile.json");
const grant={...JSON.parse(profile).targets[2],generation:"9007199254740993",deadline_ms:5000,
    profileHash:createHash("sha256").update(profile).digest("hex")};
const assets=new Set(["profile.mjs","profile.json","worker.mjs","scalar.mjs","packet.wasm","scalar.wasm"]);
let unavailable=true;
const server=http.createServer((request,response)=>{
    const name=request.url.slice(1);
    if(!name) return response.end("<!doctype html><title>Brownie parity</title>");
    if(name==="packet.wasm" && unavailable)
        return response.writeHead(503,{"Cache-Control":"no-store"}).end("private server detail");
    if(!assets.has(name)) return response.writeHead(404).end();
    response.setHeader("Content-Type",name.endsWith(".mjs")?"text/javascript":name.endsWith(".wasm")?"application/wasm":"application/json");
    response.end(fs.readFileSync(root+"/"+name));
});
async function main(){
    await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
    const browser=await chromium.launch({channel:"chrome",headless:true});
    try {
        const page=await browser.newPage();
        let workers=0;
        page.on("worker",()=>workers++);
        page.on("pageerror",e=>console.error(e));
        await page.goto("http://127.0.0.1:"+server.address().port);
        const failure=await page.evaluate(async grant=>{
            const {approve}=await import("/profile.mjs");
            return approve(grant).then(c=>{c.close();return null;},e=>[e.message,e.code,e.asset,e.status]);
        },grant);
        assert.deepEqual(failure,["profile stopped","http","packet.wasm",503]);
        unavailable=false;
        const {first,retry,...result}=await page.evaluate(async ({grant,corpus})=>{
            const {approve}=await import("/profile.mjs");
            const client=await approve(grant);
            const events=[];
            for (const [expected,suspended,cancelled,bytes] of corpus)
                events.push(await client.run(new Uint8Array(bytes),suspended,expected,cancelled));
            const sample=new Uint8Array(corpus[0][3]);
            // Submit both calls before the Worker response can be dispatched.
            const inFlight=client.run(sample,false);
            const busy=await client.run(sample,true).then(()=>null,e=>e.message);
            if(busy!=="closed or busy") throw Error("overlapping call was not rejected as busy");
            const first=await inFlight;
            const retry=await client.run(sample,true);
            const pending=client.run(sample,false);
            client.close();
            if(await pending.then(()=>true,e=>{
                if(e.code!=="closed") throw Error("missing close cause");
                return false;
            })) throw Error("late publication");
            const restored=await approve({...grant,generation:"9007199254740994"});
            const stale=await restored.run(sample,false,grant.generation);
            const resumed=await restored.run(sample,false);
            restored.close();
            for(const patch of [{features:2},{features:4},{target:1},{memory:grant.memory-1},
                {fuel:grant.fuel-1},{deadline_ms:0},{generation:2**53+1},{profileHash:"0".repeat(64)}]){
                const allowed=await approve({...grant,...patch}).then(x=>{x.close();return true;},e=>{
                    if(e.code!==(patch.profileHash?"digest":"rejected")) throw Error("wrong approval failure");
                    return false;
                });
                if(allowed) throw Error("accepted invalid grant");
            }
            return {events,stale,resumed,first,retry};
        },{grant,corpus});
        assert.deepEqual(first,result.events[0]);
        assert.deepEqual(retry,result.events[1]);
        assert.equal(result.stale[1],"7");
        assert.equal(result.stale[8],"0");
        assert.deepEqual(result.resumed.slice(1),result.events[0].slice(1));
        assert.equal(result.resumed[0],"9007199254740994");
        assert.ok(workers>=10);
        console.log(JSON.stringify({...result,browser:browser.version(),workers}));
    }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>server.close());
