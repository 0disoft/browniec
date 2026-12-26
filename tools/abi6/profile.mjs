// The application supplies a trusted profile hash and grants. The client
// owns one Worker and at most one pending call. Termination discards state.
export async function approve(request) {
    const grant=structuredClone(request);
    const worker=new Worker(new URL("./worker.mjs",import.meta.url),{type:"module"});
    let pending,closed=false;
    function stop(code,asset,status) {
        if (closed) return;
        closed=true;
        worker.terminate();
        pending?.reject(Object.assign(Error("profile stopped"),{code,asset,status}));
        pending=undefined;
    }
    function close() { stop("closed"); }
    worker.onerror=()=>stop("worker");
    worker.onmessageerror=()=>stop("message");
    worker.onmessage=({data})=>{
        if (!pending) return stop("message");
        if (performance.now()>=pending.until) return stop("deadline");
        if (data.rejected) return stop(data.code??"rejected",data.asset,data.status);
        const {resolve}=pending;
        pending=undefined;
        resolve(data);
    };
    function send(data,ms) {
        if (closed || pending) return Promise.reject(Error("closed or busy"));
        return new Promise((resolve,reject)=>{
            const timeout=setTimeout(()=>stop("deadline"),ms);
            pending={until:performance.now()+ms,
                resolve:v=>{clearTimeout(timeout);resolve(v);},
                reject:e=>{clearTimeout(timeout);reject(e);}};
            try { worker.postMessage(data); } catch { stop("message"); }
        });
    }
    const ready=await send(grant,15000);
    if (!ready.ready) { close(); throw Error("profile unavailable"); }
    return Object.freeze({close,async run(bytes,suspended,expected=grant.generation,cancelled=false) {
        if (!(bytes instanceof Uint8Array) || bytes.length>32 || !(bytes.buffer instanceof ArrayBuffer))
            throw Error("invalid packet");
        const reply=await send({bytes:bytes.slice(),suspended,expected,cancelled},grant.deadline_ms);
        return reply.event;
    }});
}
