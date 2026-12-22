import {cellBytes,modes} from "./worker-compat.mjs";
import {writeCell,decodeCell} from "./typed-cells.mjs";

// Both endpoints use the approved signature. Only the staging buffer transfers.
const word = Uint32Array.BYTES_PER_ELEMENT;
const typed = Object.getPrototypeOf(Uint8Array.prototype);
const get = key=>Object.getOwnPropertyDescriptor(typed,key).get;
const backing = get("buffer"), offset = get("byteOffset"), length = get("byteLength");

function checkFuel(value) {
    if (typeof value!=="bigint") throw TypeError("expected BigInt tickFuel");
    if (value<0n || value>0xffffffffffffffffn) throw RangeError("expected u64 tickFuel");
}

function checkCap(cap) {
    if (!Number.isInteger(cap) || cap<0 || cap>0xffffffff) throw RangeError("expected u32 cap");
}

function stepSlot(snapshot,{key,previous,generation,snapshot:epoch},linked=false) {
    const slot = snapshot.plans.findIndex(plan=>plan.key===key);
    const plan = snapshot.plans[slot];
    if (!plan || (epoch!==undefined && epoch!==snapshot.generation) ||
        (generation!==undefined && generation!==plan.generation) ||
        (!linked && previous!==undefined && previous!==null)) throw TypeError("invalid independent step");
    return slot;
}

export function linkIndex(plan,name,prior) {
    if (name==null) return -1;
    const field = plan.signature.params.findIndex(([key])=>key===name);
    if (!prior || field<0 || plan.signature.params[field][1]!==prior.signature.output)
        throw TypeError("invalid previous field or type");
    return field;
}

function inRange(plan,name,value) {
    const range = plan.ranges?.[name];
    return !range || (value>=range.min && value<=range.max);
}

// Advisory only. No argument reads, execution, reservation or estimate of actual spend.
export function forecastFuel(handle,steps,options) {
    return forecast(handle,steps,options,false);
}

export function forecastLinkedFuel(snapshot,steps,options) {
    if (!Array.isArray(snapshot.plans)) throw TypeError("expected snapshot");
    return forecast(snapshot,steps,options,true);
}

function forecast(handle,steps,{tickFuel,caps},linked) {
    let prior;
    checkFuel(tickFuel);
    const session = Array.isArray(handle.plans);
    const count = session ? steps?.length : steps;
    const limits = linked ? modes.linked : session ? modes.session : modes.fuelBatch;
    if (session && !Array.isArray(steps)) throw TypeError("expected session steps");
    if (!Number.isInteger(count) || count<1 || count>limits.steps)
        throw RangeError("invalid step count");
    if (caps!==undefined && (session || !Array.isArray(caps) || caps.length!==count))
        throw TypeError("expected one cap per row");
    let total = 0n, local = null, pressure = null;
    for (let index=0;index<count;index++) {
        const step = session ? steps[index] : null;
        const plan = session ? handle.plans[stepSlot(handle,step,linked)] : handle;
        if (linked) linkIndex(plan,step.previous,prior);
        prior = plan;
        const key = session ? plan.key : null;
        const {bound,limits:{fuel:grant}} = plan;
        if (![bound,grant].every(n=>Number.isInteger(n) && n>0 && n<=0xffffffff))
            throw TypeError("expected proven Fuel bound and grant");
        const cap = session ? (step.cap===undefined ? 0xffffffff : step.cap) :
            (caps===undefined ? 0xffffffff : caps[index]);
        checkCap(cap);
        total += BigInt(bound);
        if (!local && Math.min(cap,grant)<bound)
            local = {index,key,bound,cap,grant,cap_low:cap<bound,grant_low:grant<bound};
        if (!pressure && total>tickFuel)
            pressure = {index,key,bound,prefix_upper:String(total),certain_if_reached:BigInt(bound)>tickFuel};
    }
    return {advisory:true,tick_fuel:String(tickFuel),required_upper:String(total),
        first_local_limit:local,first_budget_pressure:pressure};
}

export function packRows(params,rows,maxBytes,tickFuel,caps) {
    const count = rows.length;
    const shared = tickFuel!==undefined;
    const limits = shared ? modes.fuelBatch : modes.batch;
    if (!Number.isInteger(count) || count<1 || count>limits.steps) throw RangeError("invalid row count");
    const binary = params[0]?.[1]==="bytes";
    if (shared) checkFuel(tickFuel);
    if (caps!==undefined && (!shared || !Array.isArray(caps) || caps.length!==count))
        throw TypeError("expected one cap per row");
    const base = count*limits.header;
    const stride = binary ? limits.packet_header : params.length*cellBytes;
    let size = base + count*stride;
    const packets = [];
    // Snapshot fixed views first. No input bytes are copied before the sum fits.
    if (binary) {
        for (let i=0;i<count;i++) {
            const row = rows[i];
            if (!Array.isArray(row) || row.length!==1) throw TypeError("invalid row");
            const value = row[0];
            const packet = fixedPacket(value,maxBytes);
            size += packet.byteLength;
            if (size>limits.payload) throw RangeError("batch exceeds 1 MiB");
            packets.push(packet);
        }
    }
    if (size>limits.payload) throw RangeError("batch exceeds 1 MiB");
    const buffer = new ArrayBuffer(size);
    const view = new DataView(buffer);
    // Each shared step points to its cells or packet header and has a u32 cap.
    if (shared) for (let i=0;i<count;i++) {
        const cap = caps===undefined ? 0xffffffff : caps[i];
        checkCap(cap);
        view.setUint32(i*limits.header,base+i*stride,true);
        view.setUint32(i*limits.header+word,cap,true);
    }
    if (binary) {
        const data = new Uint8Array(buffer);
        let pos = base+count*stride;
        packets.forEach((packet,i)=>{
            view.setUint32(base+i*stride,pos,true);
            view.setUint32(base+i*stride+word,packet.byteLength,true);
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
                pos += cellBytes;
            }
        }
    }
    return shared ? {buffer,count,tickFuel} : {buffer,count};
}

export function executeRows({buffer,count,tickFuel},params,generation,execute,maxBytes,shared=false) {
    if (shared) checkFuel(tickFuel);
    else if (tickFuel!==undefined) throw TypeError("unexpected tickFuel");
    const limits = shared ? modes.fuelBatch : modes.batch;
    const binary = params[0]?.[1]==="bytes";
    const base = count*limits.header;
    const stride = binary ? limits.packet_header : params.length*cellBytes;
    const header = base+count*stride;
    if (!(buffer instanceof ArrayBuffer) || buffer.resizable || buffer.byteLength>limits.payload ||
        !Number.isInteger(count) || count<1 || count>limits.steps ||
        (binary ? buffer.byteLength<header : buffer.byteLength!==header))
        throw TypeError("invalid batch");
    const view = new DataView(buffer);
    let pos = header;
    function decode(i) {
        const start = base+i*stride;
        if (shared && view.getUint32(i*limits.header,true)!==start) throw TypeError("invalid step offset");
        if (!binary) return params.map(([,kind],j)=>decodeCell(kind,view.getBigUint64(start+j*cellBytes,true)));
        const size = view.getUint32(start+word,true);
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
    if (shared) return runShared(count,tickFuel,i=>({
        args:rows[i],cap:view.getUint32(i*limits.header+word,true),generation,execute
    }));
    const events = [];
    for (let i=0;i<count;i++) {
        const event = execute(decode(i));
        event.generation = generation;
        if (event.outcome!=="return") return {committed:false,index:i,event};
        events.push(event);
    }
    if (pos!==buffer.byteLength) throw TypeError("unexpected trailing bytes");
    return {committed:true,events};
}

export function fixedPacket(value,maxBytes) {
    const storage = backing.call(value);
    if (!(value instanceof Uint8Array) || !(storage instanceof ArrayBuffer) ||
        storage.resizable || storage.detached || length.call(value)>maxBytes)
        throw TypeError("expected fixed Uint8Array");
    return new Uint8Array(storage,offset.call(value),length.call(value));
}

function runShared(count,tickFuel,stepAt) {
    const events = [];
    let spent = 0n;
    for (let i=0;i<count;i++) {
        const {args,cap,generation,execute,key} = stepAt(i,events);
        const left = tickFuel-spent;
        const event = execute(args,left<BigInt(cap) ? Number(left) : cap);
        spent += BigInt(event.fuel_used ?? 0);
        event.generation = generation;
        if (key!==undefined) event.key = key;
        if (event.outcome!=="return") return {committed:false,index:i,event,spent,unknown:false};
        events.push(event);
    }
    return {committed:true,events,spent,unknown:false};
}

// Per step: snapshot slot and cap (u32 LE), then fixed cells or a
// length-prefixed packet. The approved signature determines the layout.
export function packSteps(snapshot,steps,tickFuel,maxBytes,linked=false) {
    checkFuel(tickFuel);
    const limits = linked ? modes.linked : modes.session;
    const count = steps?.length;
    if (!Array.isArray(steps) || !Number.isInteger(count) || count<1 || count>limits.steps)
        throw RangeError("invalid step count");
    let size = 0;
    const staged = [];
    for (let i=0;i<count;i++) {
        const step = steps[i];
        const slot = stepSlot(snapshot,step,linked);
        const plan = snapshot.plans[slot];
        const field = linked ? linkIndex(plan,step.previous,staged[i-1]?.plan) : -1;
        const {args,cap=0xffffffff} = step;
        checkCap(cap);
        const {params} = plan.signature;
        if (!Array.isArray(args) || args.length!==params.length-(field>=0 ? 1 : 0)) throw TypeError("invalid row");
        const packet = params[0]?.[1]==="bytes" ? fixedPacket(args[0],maxBytes) : null;
        if (linked && packet && packet.byteLength>plan.limits.input_bytes) throw TypeError("invalid packet");
        size += limits.header + (packet ? limits.packet_header+packet.byteLength : args.length*cellBytes);
        if (size>limits.payload) throw RangeError("tick exceeds 1 MiB");
        staged.push({slot,cap,packet,params,args,field,plan});
    }
    const buffer = new ArrayBuffer(size);
    const view = new DataView(buffer);
    const bytes = new Uint8Array(buffer);
    let pos = 0;
    for (const {slot,cap,packet,params,args,field,plan} of staged) {
        view.setUint32(pos,slot,true);
        view.setUint32(pos+word,cap,true);
        if (linked) view.setUint32(pos+2*word,field+1,true);
        pos += limits.header;
        if (packet) {
            view.setUint32(pos,packet.byteLength,true);
            bytes.set(packet,pos+limits.packet_header);
            pos += limits.packet_header+packet.byteLength;
        } else for (let j=0,k=0;j<params.length;j++) {
            if (j===field) continue;
            const value = args[k++];
            writeCell(view,pos,params[j][1],value);
            if (linked && !inRange(plan,params[j][0],value)) throw TypeError("input outside range");
            pos += cellBytes;
        }
    }
    // Retain only slot identities for publication checks after transfer.
    return {request:{generation:snapshot.generation,buffer,count,tickFuel},
        slots:Uint8Array.from(staged,step=>step.slot)};
}

export function executeSteps(snapshot,{generation,buffer,count,tickFuel},engines,maxBytes,linked=false) {
    checkFuel(tickFuel);
    const limits = linked ? modes.linked : modes.session;
    if (generation!==snapshot.generation || !(buffer instanceof ArrayBuffer) ||
        buffer.resizable || buffer.byteLength>limits.payload ||
        !Number.isInteger(count) || count<1 || count>limits.steps || count*limits.header>buffer.byteLength)
        throw TypeError("invalid tick");
    const view = new DataView(buffer);
    let pos = 0;
    const steps = [];
    for (let i=0;i<count;i++) {
        const slot = view.getUint32(pos,true);
        const cap = view.getUint32(pos+word,true);
        const field = linked ? view.getUint32(pos+2*word,true)-1 : -1;
        pos += limits.header;
        const plan = snapshot.plans[slot];
        if (!plan) throw TypeError("unknown plan");
        const {params} = plan.signature;
        if (field>=0 && (field>=params.length || !i || params[field][1]!==steps[i-1].output))
            throw TypeError("invalid dependency");
        const args = params.map(([name,kind],j)=>{
            if (j===field) return undefined;
            if (kind==="bytes") {
                const size = view.getUint32(pos,true);
                if (size>maxBytes || (linked && size>plan.limits.input_bytes)) throw TypeError("invalid packet");
                const packet = new Uint8Array(buffer,pos+limits.packet_header,size);
                pos += limits.packet_header+size;
                return packet;
            }
            const value = decodeCell(kind,view.getBigUint64(pos,true));
            pos += cellBytes;
            if (linked && !inRange(plan,name,value)) throw TypeError("input outside range");
            return value;
        });
        const output = plan.signature.output;
        const capped = engines[slot].capped;
        const execute = field<0 ? capped : (row,fuel)=>{
            if (fuel<plan.bound)
                return {output,outcome:"deferred",value:null,error:null,reason:null,offset:null,fuel_used:0};
            if (!inRange(plan,params[field][0],row[field]))
                return {output,outcome:"denied",value:null,error:4,reason:null,offset:null,fuel_used:null};
            return capped(row,fuel);
        };
        steps.push({key:plan.key,generation:plan.generation,cap,args,execute,field,output});
    }
    if (pos!==buffer.byteLength) throw TypeError("unexpected trailing bytes");
    const report = runShared(count,tickFuel,(i,events)=>{
        const step = steps[i];
        if (step.field>=0) step.args[step.field] = events[i-1].value;
        return step;
    });
    return {generation,...report,...(report.committed ? {} : {key:report.event.key})};
}

// Private success-only wire v1. Each LE record is 20 bytes: slot and type
// in one word, Fuel, offset, and the exact eight-byte scalar representation.
const resultFormat = "brownie.worker-results/1";
const outputs = ["bool","i32","i64","u64"];
const resultStride = 3*word+cellBytes;
export const resultThreshold = 256;

export function packResults(report,plans) {
    const {events,spent,generation} = report;
    if (!report.committed || report.unknown!==false || events.length<resultThreshold)
        throw TypeError("expected large successful tick");
    const buffer = new ArrayBuffer(events.length*resultStride);
    const view = new DataView(buffer);
    for (let i=0,pos=0;i<events.length;i++,pos+=resultStride) {
        const event = events[i];
        const slot = event.key===plans[0].key ? 0 : 1;
        const plan = plans[slot];
        if (!plan || event.key!==plan.key || event.generation!==plan.generation ||
            event.output!==plan.signature.output || event.outcome!=="return" ||
            event.error!==0 || event.reason!==null)
            throw TypeError("inconsistent success event");
        view.setUint32(pos,slot | (outputs.indexOf(event.output)<<8),true);
        view.setUint32(pos+word,event.fuel_used,true);
        view.setUint32(pos+2*word,event.offset,true);
        writeCell(view,pos+3*word,event.output,event.value);
    }
    return {format:resultFormat,buffer,generation,generations:plans.map(p=>p.generation),spent};
}

export function unpackResults(reply,handle,count,slots,budget) {
    const {format,buffer,generation,generations,spent} = reply;
    const plans = slots ? handle.plans : [handle];
    if (format!==resultFormat || !(buffer instanceof ArrayBuffer) || buffer.resizable ||
        buffer.byteLength!==count*resultStride || count<resultThreshold ||
        generation!==(slots ? handle.generation : undefined) ||
        !Array.isArray(generations) || generations.length!==plans.length ||
        plans.some((p,i)=>p.generation!==generations[i]) ||
        typeof spent!=="bigint" || spent<0n || spent>budget)
        throw TypeError("invalid packed tick");
    const view = new DataView(buffer);
    const events = new Array(count);
    let total = 0n;
    for (let i=0,pos=0;i<count;i++,pos+=resultStride) {
        const tag = view.getUint32(pos,true), slot = tag & 255;
        const plan = plans[slot], output = outputs[tag>>>8];
        const fuel_used = view.getUint32(pos+word,true);
        if (!plan || slot!==(slots ? slots[i] : 0) || output!==plan.signature.output ||
            fuel_used>plan.bound)
            throw TypeError("invalid packed event");
        const offset = view.getUint32(pos+2*word,true);
        const value = decodeCell(output,view.getBigUint64(pos+3*word,true));
        total += BigInt(fuel_used);
        const event = {generation:plan.generation,output,outcome:"return",value,
            error:0,reason:null,offset,fuel_used};
        if (slots) event.key = plan.key;
        events[i] = event;
    }
    if (total!==spent) throw TypeError("invalid packed charge");
    const result = {committed:true,events,spent,unknown:false};
    return slots ? {generation,...result} : result;
}
