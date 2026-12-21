import {writeCell,decodeCell} from "./typed-cells.mjs";

// Both endpoints use the approved signature. Only the staging buffer transfers.
const maxPayload = 1 << 20;
const typed = Object.getPrototypeOf(Uint8Array.prototype);
const get = key=>Object.getOwnPropertyDescriptor(typed,key).get;
const backing = get("buffer"), offset = get("byteOffset"), length = get("byteLength");

function checkFuel(value) {
    if (typeof value!=="bigint") throw TypeError("expected BigInt tickFuel");
    if (value<0n || value>0xffffffffffffffffn) throw RangeError("expected u64 tickFuel");
}

export function packRows(params,rows,maxBytes,tickFuel,caps) {
    const count = rows.length;
    if (!Number.isInteger(count) || count<1 || count>4096) throw RangeError("invalid row count");
    const binary = params[0]?.[1]==="bytes";
    const shared = tickFuel!==undefined;
    if (shared) checkFuel(tickFuel);
    if (caps!==undefined && (!shared || !Array.isArray(caps) || caps.length!==count))
        throw TypeError("expected one cap per row");
    const base = shared ? count*8 : 0;
    const stride = binary ? 8 : params.length*8;
    let size = base + count*stride;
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
    // Each shared step points to its cells or packet header and has a u32 cap.
    if (shared) for (let i=0;i<count;i++) {
        const cap = caps===undefined ? 0xffffffff : caps[i];
        if (!Number.isInteger(cap) || cap<0 || cap>0xffffffff) throw RangeError("expected u32 cap");
        view.setUint32(i*8,base+i*stride,true);
        view.setUint32(i*8+4,cap,true);
    }
    if (binary) {
        const data = new Uint8Array(buffer);
        let pos = base+count*8;
        packets.forEach((packet,i)=>{
            view.setUint32(base+i*8,pos,true);
            view.setUint32(base+i*8+4,packet.byteLength,true);
            data.set(packet,pos);
            pos += packet.byteLength;
        });
    } else {
        let pos = base;
        for (let i=0;i<count;i++) {
            const row = rows[i];
            if (!Array.isArray(row) || row.length!==params.length) throw TypeError("invalid row");
            for (let j=0;j<params.length;j++) {
                writeCell(view,pos,params[j][1],row[j]);
                pos += 8;
            }
        }
    }
    return shared ? {buffer,count,tickFuel} : {buffer,count};
}

export function executeRows({buffer,count,tickFuel},params,generation,execute,maxBytes,shared=false) {
    if (shared) checkFuel(tickFuel);
    else if (tickFuel!==undefined) throw TypeError("unexpected tickFuel");
    const binary = params[0]?.[1]==="bytes";
    const base = shared ? count*8 : 0;
    const stride = binary ? 8 : params.length*8;
    const header = base+count*stride;
    if (!(buffer instanceof ArrayBuffer) || buffer.resizable || buffer.byteLength>maxPayload ||
        !Number.isInteger(count) || count<1 || count>4096 ||
        (binary ? buffer.byteLength<header : buffer.byteLength!==header))
        throw TypeError("invalid batch");
    const view = new DataView(buffer);
    let pos = header;
    function decode(i) {
        const start = base+i*stride;
        if (shared && view.getUint32(i*8,true)!==start) throw TypeError("invalid step offset");
        if (!binary) return params.map(([,kind],j)=>decodeCell(kind,view.getBigUint64(start+j*8,true)));
        const size = view.getUint32(start+4,true);
        if (view.getUint32(start,true)!==pos || size>maxBytes || pos+size>buffer.byteLength)
            throw TypeError("invalid packet");
        const packet = new Uint8Array(buffer,pos,size);
        pos += size;
        return [packet];
    }
    // Validate the entire shared request before the first VM call. Policy
    // denials and guest errors are still evaluated in execution order.
    const rows = shared ? Array.from({length:count},(_,i)=>decode(i)) : null;
    if (shared && pos!==buffer.byteLength) throw TypeError("unexpected trailing bytes");
    const events = [];
    let spent = 0n;
    for (let i=0;i<count;i++) {
        let event;
        if (shared) {
            const cap = view.getUint32(i*8+4,true);
            const left = tickFuel-spent;
            event = execute(rows[i],left<BigInt(cap) ? Number(left) : cap);
            spent += BigInt(event.fuel_used ?? 0);
        } else event = execute(decode(i));
        event.generation = generation;
        if (event.outcome!=="return") {
            const stop = {committed:false,index:i,event};
            return shared ? {...stop,spent,unknown:false} : stop;
        }
        events.push(event);
    }
    if (pos!==buffer.byteLength) throw TypeError("unexpected trailing bytes");
    return shared ? {committed:true,events,spent,unknown:false} : {committed:true,events};
}
