async function openModule(module) {
    const {exports: e} = await WebAssembly.instantiate(module);
    e.emscripten_stack_init();
    const base = e.emscripten_stack_get_base() >>> 0;
    const end = e.emscripten_stack_get_end() >>> 0;
    if (end !== 0 || base !== stackBytes || base !== (e.emscripten_stack_get_current() >>> 0) ||
        e.memory.buffer.byteLength !== pages * 65536) throw Error("unexpected engine limits");
    e.__set_stack_limits(base, 16);
    e._initialize();
    const staging = e.fairy_inputs() >>> 0;
    const bytesCapacity = e.bytes_capacity() >>> 0;
    const buffer = new Uint8Array(e.memory.buffer,staging,bytesCapacity);
    const typed = Object.getPrototypeOf(Uint8Array.prototype);
    const byteLength = Object.getOwnPropertyDescriptor(typed,"byteLength").get;
    const backing = Object.getOwnPropertyDescriptor(typed,"buffer").get;
    const encoder = new TextEncoder();
    const tags = new Map([["i32",1],["bool",2],["i64",9],["u64",6]]);
    const bytesTag = 7, maxParams = 8;
    if (bytesCapacity !== 65536) throw Error("unexpected typed input capacity");
    let active, kinds, output, source;
    const diagnostic = () => ({error:e.fairy_event(4) >>> 0, offset:e.fairy_event(3) >>> 0});

    function prepare(text, signature, fuel, inputBytes, ranges) {
        if (typeof text !== "string" || text.length > 65536 ||
            !Number.isInteger(fuel) || fuel < 1 || fuel > 16000000)
            throw RangeError("invalid source or fuel");
        const bytes = encoder.encode(text);
        if (bytes.length > 65536) throw RangeError("source exceeds 65536 bytes");
        const {rule, params, output:result} = signature;
        if (!Array.isArray(params) || params.length > maxParams || !tags.has(result))
            throw TypeError("invalid scalar signature");
        const wire = [tags.get(result),params.length];
        function name(value) {
            if (typeof value !== "string" || !/^[A-Za-z_][A-Za-z_0-9]{0,63}$/.test(value))
                throw TypeError("invalid name");
            wire.push(value.length,...encoder.encode(value));
        }
        name(rule);
        const types = [];
        const binary = inputBytes !== undefined;
        if (binary && (!Number.isInteger(inputBytes) || inputBytes < 1 || inputBytes > bytesCapacity))
            throw RangeError("invalid bytes limit");
        if (binary && params.length !== 1) throw TypeError("expected one bytes parameter");
        for (const pair of params) {
            if (!Array.isArray(pair) || pair.length !== 2)
                throw TypeError("invalid parameter");
            const [key,type] = pair;
            if (binary ? type !== "bytes" : !tags.has(type))
                throw TypeError("bytes requires a single parameter and an explicit limit");
            types.push(type);
            wire.push(binary ? bytesTag : tags.get(type));
            name(key);
        }
        if (binary && types.length !== 1) throw TypeError("expected one bytes parameter");
        let constraints;
        if (ranges!==undefined) {
            if (binary || !Array.isArray(ranges) || !ranges.length || ranges.length>params.length)
                throw TypeError("invalid ranges");
            constraints = new DataView(new ArrayBuffer(ranges.length*20));
            for (let j=0;j<ranges.length;j++) {
                const [field,min,max] = ranges[j];
                if (!Number.isInteger(field) || field<0 || field>=types.length || !["i32","i64","u64"].includes(types[field]))
                    throw TypeError("invalid range field");
                constraints.setUint32(20*j,field,true);
                writeCell(constraints,20*j+4,types[field],min);
                writeCell(constraints,20*j+12,types[field],max);
            }
        }
        e.fairy_begin();
        for (let i=0; i<bytes.length; ++i)
            if (e.fairy_push(bytes[i]) !== i+1) throw Error("source copy failed");
        new Uint8Array(e.memory.buffer,staging,wire.length).set(wire);
        if (constraints) buffer.set(new Uint8Array(constraints.buffer),wire.length);
        const status = constraints ? e.ranges_prepare(fuel,wire.length,ranges.length) :
            binary ? e.bytes_prepare(fuel,wire.length,inputBytes) :
            e.scalar_prepare(fuel,wire.length);
        if (status) return {status,...diagnostic()};
        source = bytes;
        kinds = types;
        output = result;
        active = Object.freeze({status,rule,...(binary ? {inputBytes} : {}),generation:e.fairy_generation() >>> 0,bound:e.fairy_bound() >>> 0});
        return active;
    }

    const deferred = plan=>({generation:plan.generation,output,outcome:"deferred",
        value:null,error:null,reason:null,offset:null,fuel_used:0});

    function tickCapped(plan,args,cap) {
        if (!Number.isInteger(cap) || cap<0 || cap>0xffffffff)
            throw RangeError("expected a u32 Fuel cap");
        return execute(plan,args,cap);
    }

    function tick(plan,args) {
        return execute(plan,args);
    }

    function execute(plan,args,cap) {
        if (!active || active !== plan) throw Error("stale or unapproved plan");
        if (!Array.isArray(args) || args.length !== kinds.length) throw TypeError("wrong cell count");
        if (kinds[0] === "bytes") {
            const input = args[0];
            const storage = backing.call(input);
            if (!(input instanceof Uint8Array) || !(storage instanceof ArrayBuffer) ||
                storage.resizable || storage.detached)
                throw TypeError("expected fixed Uint8Array");
            const size = byteLength.call(input);
            if (active !== plan) throw Error("stale or unapproved plan");
            if (size <= plan.inputBytes) buffer.set(input);
            const length = Math.min(size,bytesCapacity+1);
            const status = cap===undefined ? e.bytes_tick(plan.generation,length) :
                e.bytes_tick_capped(plan.generation,length,cap);
            if (status===8) return deferred(plan);
            if (status === 4 && size > plan.inputBytes)
                return {generation:plan.generation,output,outcome:"denied",value:null,
                    error:status,reason:null,offset:null,fuel_used:null};
            if (status) throw Error("bytes tick rejected: "+status);
            return result(plan);
        }
        const cells = kinds.map((_,i)=>args[i]);
        if (active !== plan) throw Error("stale or unapproved plan");
        const view = new DataView(e.memory.buffer,staging,cells.length*8);
        cells.forEach((cell,i)=>writeCell(view,i*8,kinds[i],cell));
        const status = cap===undefined ? e.scalar_tick(plan.generation,cells.length) :
            e.scalar_tick_capped(plan.generation,cells.length,cap);
        if (status===8) return deferred(plan);
        if (status===4 && e.fairy_event(4)===4)
            return {generation:plan.generation,output,outcome:"denied",value:null,
                error:status,reason:null,offset:null,fuel_used:null};
        if (status) throw Error("scalar tick rejected: "+status);
        return result(plan);
    }

    function result(plan) {
        const {error,offset} = diagnostic();
        const outcome = error === 40 ? "fail" : error ? "trap" : "return";
        const reason = error === 40 ? new TextDecoder().decode(source.subarray(offset,offset+(e.fairy_event(5)>>>0))) : null;
        const bits = (BigInt(e.fairy_event(1)>>>0) << 32n) | BigInt(e.fairy_event(0)>>>0);
        const value = error ? null : decodeCell(output,bits);
        return {generation:plan.generation,output,outcome,value,error,reason,offset,fuel_used:e.fairy_event(2)>>>0};
    }
    return Object.freeze({prepare,tick,tickCapped,bytesCapacity});
}

export async function load(url=undefined) {
    return openModule(await loadVerifiedModule(url));
}

export function loadScalar() { return load(); }

// Share only the inspected code within this approval. Each call to
// openModule creates its own memory, plan, staging buffer and event state.
export async function loadScalarPair() {
    const module = await loadVerifiedModule();
    return Promise.all([openModule(module),openModule(module)]);
}
