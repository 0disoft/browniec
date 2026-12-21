// Both endpoints use the approved signature. Only the staging buffer transfers.
const maxPayload = 1 << 20;
const typed = Object.getPrototypeOf(Uint8Array.prototype);
const get = key=>Object.getOwnPropertyDescriptor(typed,key).get;
const backing = get("buffer"), offset = get("byteOffset"), length = get("byteLength");

export function packRows(params,rows,maxBytes) {
    const count = rows.length;
    if (!Number.isInteger(count) || count<1 || count>4096) throw RangeError("invalid row count");
    const binary = params[0]?.[1]==="bytes";
    let size = count * (binary ? 8 : params.length*8);
    const packets = [];
    // Snapshot fixed views first. No input bytes are copied before the sum fits.
    if (binary) {
        for (let i=0;i<count;i++) {
            const row = rows[i];
            if (!Array.isArray(row) || row.length!==1) throw TypeError("invalid row");
            const value = row[0];
            const storage = backing.call(value);
            if (!(value instanceof Uint8Array) || !(storage instanceof ArrayBuffer) ||
                storage.resizable || storage.detached || length.call(value)>maxBytes)
                throw TypeError("expected fixed Uint8Array");
            const packet = new Uint8Array(storage,offset.call(value),length.call(value));
            size += packet.byteLength;
            if (size>maxPayload) throw RangeError("batch exceeds 1 MiB");
            packets.push(packet);
        }
    }
    if (size>maxPayload) throw RangeError("batch exceeds 1 MiB");
    const buffer = new ArrayBuffer(size);
    const view = new DataView(buffer);
    if (binary) {
        const data = new Uint8Array(buffer);
        let pos = count*8;
        packets.forEach((packet,i)=>{
            view.setUint32(i*8,pos,true);
            view.setUint32(i*8+4,packet.byteLength,true);
            data.set(packet,pos);
            pos += packet.byteLength;
        });
    } else {
        let pos = 0;
        for (let i=0;i<count;i++) {
            const row = rows[i];
            if (!Array.isArray(row) || row.length!==params.length) throw TypeError("invalid row");
            for (let j=0;j<params.length;j++) {
                const kind = params[j][1], v = row[j];
                if (!((kind==="i32" && typeof v==="number" && (v|0)===v) ||
                    (kind==="i64" && typeof v==="bigint" && BigInt.asIntN(64,v)===v) ||
                    (kind==="bool" && typeof v==="boolean"))) throw TypeError("expected "+kind);
                view.setBigInt64(pos,BigInt(v),true);
                pos += 8;
            }
        }
    }
    return {buffer,count};
}

export function executeRows({buffer,count},params,generation,execute,maxBytes) {
    const binary = params[0]?.[1]==="bytes";
    const header = count * (binary ? 8 : params.length*8);
    if (!(buffer instanceof ArrayBuffer) || buffer.resizable || buffer.byteLength>maxPayload ||
        !Number.isInteger(count) || count<1 || count>4096 ||
        (binary ? buffer.byteLength<header : buffer.byteLength!==header))
        throw TypeError("invalid batch");
    const view = new DataView(buffer);
    let pos = binary ? header : 0;
    const events = [];
    for (let i=0;i<count;i++) {
        let args;
        if (binary) {
            const size = view.getUint32(i*8+4,true);
            if (view.getUint32(i*8,true)!==pos || size>maxBytes || pos+size>buffer.byteLength)
                throw TypeError("invalid packet");
            args = [new Uint8Array(buffer,pos,size)];
            pos += size;
        } else {
            args = params.map(([,kind])=>{
                const v = view.getBigInt64(pos,true);
                pos += 8;
                if (kind==="bool" && v!==0n && v!==1n) throw TypeError("invalid bool");
                return kind==="bool" ? v===1n : kind==="i32" ? Number(v) : v;
            });
        }
        const event = execute(args);
        event.generation = generation;
        if (event.outcome!=="return") return {committed:false,index:i,event};
        events.push(event);
    }
    if (pos!==buffer.byteLength) throw TypeError("unexpected trailing bytes");
    return {committed:true,events};
}
