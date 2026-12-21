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
    const encoder = new TextEncoder();
    const tags = new Map([["i32",1],["bool",2],["i64",9]]);
    let active, kinds, output, source;
    const diagnostic = () => ({error:e.fairy_event(4) >>> 0, offset:e.fairy_event(3) >>> 0});

    function prepare(text, signature, fuel) {
        if (typeof text !== "string" || text.length > 65536 ||
            !Number.isInteger(fuel) || fuel < 1 || fuel > 16000000)
            throw RangeError("invalid source or fuel");
        const bytes = encoder.encode(text);
        if (bytes.length > 65536) throw RangeError("source exceeds 65536 bytes");
        const {rule, params, output:result} = signature;
        if (!Array.isArray(params) || params.length > 8 || !tags.has(result))
            throw TypeError("invalid scalar signature");
        const wire = [tags.get(result),params.length];
        function name(value) {
            if (typeof value !== "string" || !/^[A-Za-z_][A-Za-z_0-9]{0,63}$/.test(value))
                throw TypeError("invalid name");
            wire.push(value.length,...encoder.encode(value));
        }
        name(rule);
        const types = [];
        for (const pair of params) {
            if (!Array.isArray(pair) || pair.length !== 2 || !tags.has(pair[1]))
                throw TypeError("invalid parameter");
            const [key,type] = pair;
            types.push(type);
            wire.push(tags.get(type));
            name(key);
        }
        e.fairy_begin();
        for (let i=0; i<bytes.length; ++i)
            if (e.fairy_push(bytes[i]) !== i+1) throw Error("source copy failed");
        new Uint8Array(e.memory.buffer,staging,wire.length).set(wire);
        const status = e.scalar_prepare(fuel,wire.length);
        if (status) return {status,...diagnostic()};
        source = bytes;
        kinds = types;
        output = result;
        active = Object.freeze({status,generation:e.fairy_generation() >>> 0,bound:e.fairy_bound() >>> 0});
        return active;
    }

    function encode(type,value) {
        if (type === "bool" && typeof value === "boolean") return value ? 1n : 0n;
        if (type === "i32" && (value|0) === value) return BigInt(value);
        if (type === "i64" && typeof value === "bigint" && BigInt.asIntN(64,value) === value) return value;
        throw TypeError("expected "+type);
    }

    function tick(plan,args) {
        if (!active || active !== plan) throw Error("stale or unapproved plan");
        if (!Array.isArray(args) || args.length !== kinds.length) throw TypeError("wrong cell count");
        const cells = kinds.map((kind,i)=>encode(kind,args[i]));
        if (active !== plan) throw Error("stale or unapproved plan");
        const view = new DataView(e.memory.buffer,staging,cells.length*8);
        cells.forEach((cell,i)=>view.setBigInt64(i*8,cell,true));
        const status = e.scalar_tick(plan.generation,cells.length);
        if (status) throw Error("scalar tick rejected: "+status);
        const {error,offset} = diagnostic();
        const outcome = error === 40 ? "fail" : error ? "trap" : "return";
        const reason = error === 40 ? new TextDecoder().decode(source.subarray(offset,offset+(e.fairy_event(5)>>>0))) : null;
        const bits = (BigInt(e.fairy_event(1)) << 32n) | BigInt(e.fairy_event(0)>>>0);
        const value = error ? null : output === "bool" ? bits === 1n : output === "i64" ? bits : Number(bits);
        return {generation:plan.generation,output,outcome,value,error,reason,offset,fuel_used:e.fairy_event(2)>>>0};
    }
    return Object.freeze({prepare,tick});
}

export function loadScalar() { return load(); }
