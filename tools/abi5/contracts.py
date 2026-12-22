"""Regenerate ABI 5 static definitions or check the committed copies."""

import argparse
import json
import shutil
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SPEC = HERE / "spec"


def condition(var, values):
    ids = sorted(values)
    tests = []
    while ids:
        lo = hi = ids.pop(0)
        while ids and ids[0] == hi + 1:
            hi = ids.pop(0)
        if hi - lo >= 2:
            tests.append(f"({var}>={lo} && {var}<={hi})")
        else:
            tests.extend(f"{var}=={v}" for v in range(lo, hi + 1))
    if not tests:
        raise ValueError("empty instruction or type group")
    return " || ".join(tests)


def instructions(rows, types):
    ops = {r["name"]: r["id"] for r in rows}
    if len(ops) != len(rows) or len(set(ops.values())) != len(rows):
        raise ValueError("duplicate instruction")
    for r in rows:
        if not 0 <= r["id"] <= 255 or not 1 <= r["fuel"] <= 255:
            raise ValueError(r)

    # Fused debits in vm.execute and the loop tail in proof.region_cost
    # assume one unit per return, branch, back edge and final comparison.
    for r in rows:
        if (
            r["name"] in {"return", "if_false", "if_true", "jump", "lt"}
            and r["fuel"] != 1
        ):
            raise ValueError(
                "Fuel change requires reviewing fused pairs and loop costs"
            )

    def matches(*groups):
        return condition("op", [r["id"] for r in rows if r["class"] in groups])

    code = ["pub fn u8 price_of(u8 op){"]
    for price in sorted({r["fuel"] for r in rows} - {1}, reverse=True):
        test = condition("op", [r["id"] for r in rows if r["fuel"] == price])
        code.append(f"    if({test}){{return {price};}}")
    code.extend(
        [
            "    return 1;",
            "}",
            "pub fn bool immediate(Inst ins,usize pc){",
            "    let u8 op=ins.op;",
        ]
    )
    immediates = [r["id"] for r in rows if r["immediate"] not in ("-", "backedge")]
    back = condition("op", [r["id"] for r in rows if r["immediate"] == "backedge"])
    code.append(f"    return {condition('op', immediates)} || (({back}) && ins.a<pc);")
    code.append("}")
    groups = {
        "reduction": ("reduce", "mask", "projected"),
        "binary_numeric": ("binary", "comparison"),
        "wire_access": ("wire", "record"),
    }
    for group in (
        "comparison",
        "mask",
        "projected",
        "branch",
        "terminal",
        "indexed",
        "unary",
        "record",
        "wire",
    ):
        groups[group] = (group,)
    for name, classes in groups.items():
        code.append(f"pub fn bool {name}(u8 op){{return {matches(*classes)};}}")
    for name, selected in {
        "field_search": [r["id"] for r in rows if r["b"] == "needle"],
        "span_pair": [r["id"] for r in rows if r["b"] == "span"],
        "extrema": [
            r["id"] for r in rows if r["class"] == "reduce" and r["result"] == "u8"
        ],
    }.items():
        code.append(f"pub fn bool {name}(u8 op){{return {condition('op', selected)};}}")
    code.append("pub fn u8 reduction_type(u8 op){")
    for r in rows:
        if r["class"] in groups["reduction"] and "/" not in r["result"]:
            code.append(f"    if(op=={r['id']}){{return {types[r['result']]['id']};}}")
    code.extend(["    return 0;", "}", "pub fn bool reduction_result(u8 op,u8 tag){"])
    for r in rows:
        if r["class"] in groups["reduction"] and "/" in r["result"]:
            test = condition("tag", [types[t]["id"] for t in r["result"].split("/")])
            code.append(f"    if(op=={r['id']}){{return {test};}}")
    code.extend(["    return reduction(op) && tag==reduction_type(op);", "}"])
    return "\n".join(code)


def scalar_checks(types):
    unsigned = condition(
        "t", [t["id"] for t in types.values() if t["kind"] == "unsigned"]
    )
    code = [
        f"pub fn bool unsigned_type(u8 t){{return {unsigned};}}",
        "pub fn bool fits(i64 n,u8 t){",
    ]
    cases = []
    for name, t in types.items():
        width = t["bits"]
        if not width:
            continue
        signed = t["kind"] == "signed"
        if width < 64:
            low = -(1 << (width - 1)) if signed else 0
            high = (1 << (width - int(signed))) - 1
            code.append(f"    if(t=={t['id']}){{return n>={low} && n<={high};}}")
        check = "1"
        if width == 1:
            check = "value<=1"
        elif width < 64:
            check = (
                f"value<=INT{width}_MAX || value>=(uint64_t)INT{width}_MIN"
                if signed
                else f"value<=UINT{width}_MAX"
            )
        cases.append(f"    case BC5_{name.upper()}: return {check};")
    wide = condition("t", [t["id"] for t in types.values() if t["bits"] == 64])
    code.extend([f"    return {wide};", "}", "pub fn usize bits(u8 t){"])
    for width in (8, 16, 32):
        test = condition("t", [t["id"] for t in types.values() if t["bits"] == width])
        code.append(f"    if({test}){{return {width};}}")
    code.extend(["    return 64;", "}"])
    return "\n".join(code), "\n".join(cases)


def publish(changes):
    stage = Path(tempfile.mkdtemp(dir=ROOT, prefix=".abi5-contracts-"))
    pending = []
    undo = []
    keep = False
    try:
        for i, (path, text) in enumerate(changes.items()):
            output = stage / f"{i}.new"
            output.write_text(text)
            backup = None
            if path.exists():
                backup = stage / f"{i}.old"
                backup.hardlink_to(path)
                shutil.copymode(path, output)
            pending.append((path, output, backup))
        for path, output, backup in pending:
            undo.append((path, output, backup))
            output.replace(path)
    except BaseException as original:
        failures = []
        for path, output, backup in reversed(undo):
            try:
                if output.exists():
                    continue
                if backup is None:
                    path.unlink(missing_ok=True)
                else:
                    backup.replace(path)
            except OSError as exc:
                keep = True
                failures.append(f"{backup} -> {path}: {exc}")
        if failures:
            original.add_note(
                f"Incomplete rollback in {stage}: " + " | ".join(failures)
            )
        raise
    finally:
        if not keep:
            shutil.rmtree(stage)


def parity_spec(contract):
    move = (ROOT / "examples/v3/move_x_v1.brc").read_text()
    vectors = []
    for name, body, x, dx in [
        ("add", "return x + dx", 10, -3),
        ("subtract", "return x - dx", 10, -3),
        ("extra-work", "return x + dx + 0", 10, -3),
        ("blocked", "fail Blocked", 10, -3),
        ("denied", "fail Denied", 10, -3),
        ("overflow", "return x + dx", 2147483647, 1),
        ("zero-divisor", "return x / dx", 10, 0),
    ]:
        vectors.append(
            {
                "id": name,
                "profile": "move_x",
                "source": move.replace("return x + dx", body),
                "cells": [str(x), str(dx)],
                "fuel": 100,
            }
        )
    for kind, value in [("i64", -9007199254740993), ("u64", 2**64 - 1)]:
        vectors.append(
            {
                "id": kind,
                "profile": kind,
                "source": f"rule echo(x: {kind}): {kind} {{ return x }}",
                "cells": [str(value)],
                "fuel": 100,
            }
        )
    checkout = (ROOT / "examples/v3/checkout.brc").read_text()
    for name, subtotal, member, coupon in [
        ("below", 29999, 1, 1000),
        ("threshold", 30000, 1, 1000),
        ("guest", 30000, 0, 1000),
        ("excess", 30000, 1, 30001),
        ("negative-coupon", 30000, 1, -1),
        ("negative-subtotal", -1, 0, 0),
        ("safe", 2**53 - 1, 0, 0),
        ("boundary", 2**53, 1, 0),
        ("wide", 2**53 + 1, 1, 0),
        ("maximum", 2**63 - 1, 1, 1),
    ]:
        vectors.append(
            {
                "id": name,
                "profile": "checkout",
                "source": checkout,
                "cells": list(map(str, (subtotal, member, coupon))),
                "fuel": 1000,
            }
        )
    for bit in ("0", "1"):
        vectors.append(
            {
                "id": "bool-" + bit,
                "profile": "bool",
                "source": "rule echo(x: bool): bool { return x }",
                "cells": [bit],
                "fuel": 100,
            }
        )

    def packet(ids):
        items = b"".join(bytes([i, 2, 0x34, 0x12]) for i in ids)
        body = b"FB\x01" + bytes([len(ids)]) + items
        return body + bytes([sum(body) % 251])

    ledger = (ROOT / "examples/v3/ledger.brc").read_text()
    normal = packet([1, 2])
    maximum = packet(range(1, 65))
    for name, data, limit in [
        ("ledger-ok", normal, 261),
        ("empty", b"", 261),
        ("short-header", b"FB\x01", 261),
        ("checksum", normal[:-1] + bytes([normal[-1] ^ 1]), 261),
        ("duplicate", packet([1, 1]), 261),
        ("full", maximum, 261),
        ("partial", maximum[:-1], 261),
        ("too-many", packet(range(1, 66)), 512),
        ("host-limit", maximum + b"!", 261),
        ("rule-length", maximum + b"!", 512),
    ]:
        vectors.append(
            {
                "id": name,
                "profile": "ledger",
                "source": ledger,
                "hex": data.hex(),
                "input_bytes": limit,
                "fuel": 100000,
            }
        )
    for name, expr, pattern, repeat in [
        ("bounds-trap", "i32(packet[0])", "", 1),
        ("web-limit", "sum(i32, packet)", "ff", 65536),
    ]:
        vectors.append(
            {
                "id": name,
                "profile": "probe",
                "source": f"rule probe(packet: bytes): i32 {{ return {expr} }}",
                "hex": pattern,
                "repeat": repeat,
                "input_bytes": 65536,
                "fuel": 1000000,
            }
        )
    profiles = {}
    for key, rule, kind, params in [
        ("ledger", "ledger", "i64", [("packet", "bytes")]),
        ("probe", "probe", "i32", [("packet", "bytes")]),
        ("move_x", "move_x", "i32", [("x", "i32"), ("dx", "i32")]),
        (
            "checkout",
            "checkout",
            "i64",
            [("subtotal", "i64"), ("member", "bool"), ("coupon", "i64")],
        ),
        *((t, "echo", t, [("x", t)]) for t in ("i64", "u64", "bool")),
    ]:
        types = contract["types"]
        wire = bytes([types[kind]["id"], len(params), len(rule)]) + rule.encode()
        for name, param in params:
            wire += bytes([types[param]["id"], len(name)]) + name.encode()
        profiles[key] = {
            "output": kind,
            "signature": wire.hex(),
            "rule": rule,
            "params": params,
        }
    return {
        "schema": "brownie.parity/1",
        "cost_model": contract["cost_model"],
        "encoding": {
            "cells": "decimal strings",
            "hex": "byte pattern repeated repeat times (default 1)",
            "value": "decimal string or null",
            "signature": "hex",
            "fuel_used": "decimal string",
        },
        "business": ["output", "outcome", "value", "error", "reason"],
        "precision": [
            "fuel_used",
            "offset",
            "completed",
            "committed",
            "generation_change",
        ],
        "profiles": profiles,
        "vectors": vectors,
    }


def target_matrix(spec, parity, contract):
    if spec["schema"] != "brownie.targets/1" or set(spec["targets"]) != {
        "native",
        "reference",
        "scalar",
        "typed-worker",
        "direct",
        "worker",
        "single-worker",
    }:
        raise ValueError("incomplete target declaration")
    vectors = parity["vectors"]
    if len({v["id"] for v in vectors}) != len(vectors):
        raise ValueError("duplicate parity ID")
    sources = {v["id"]: v["source"] for v in vectors}
    matrix = {}
    for name, target in spec["targets"].items():
        for key in ("generation", "interrupt", "policy", "required_extensions"):
            if key not in target:
                raise ValueError(f"{name}: missing {key}")
        if name in ("scalar", "typed-worker") and target["interface"] != "typed":
            raise ValueError(f"{name}: expected shared typed interface")
        interface = spec["interfaces"][target["interface"]]
        if "profiles" not in interface or "unsupported" not in interface:
            raise ValueError(f"{name}: missing profile declaration")
        yes, no = set(interface["profiles"]), set(interface["unsupported"])
        if yes & no or yes | no != set(parity["profiles"]):
            raise ValueError(f"{name}: incomplete or conflicting profile declaration")
        types = set(interface["scalars"])
        capacity = interface["bytes_capacity"]
        if name in ("native", "reference") and (
            no
            or types != set(contract["types"]) - {"bytes"}
            or capacity != contract["execution"]["input_bytes"]
            or interface["parameters"] != contract["language"]["parameters"]
        ):
            raise ValueError(f"{name}: incomplete ABI declaration")
        if (
            not types <= set(contract["types"]) - {"bytes"}
            or not 0 <= capacity <= contract["execution"]["input_bytes"]
            or not 0 < interface["parameters"] <= contract["language"]["parameters"]
        ):
            raise ValueError(f"{name}: invalid interface")
        for key in yes:
            p = parity["profiles"][key]
            args = [t for _, t in p["params"]]
            if (
                p["output"] not in types
                or len(args) > interface["parameters"]
                or not (
                    set(args) <= types
                    or (args == ["bytes"] and interface["bytes_capacity"])
                )
            ):
                raise ValueError(f"{name}: incompatible {key}")
        matrix[name] = {}
        modes = target.get("fixed_sources", [])
        if (name == "single-worker") != bool(modes) or not set(modes) <= sources.keys():
            raise ValueError(f"{name}: invalid fixed sources")
        fixed = {sources[key] for key in modes}
        for v in vectors:
            profile = v["profile"]
            if profile not in yes | no:
                raise ValueError(f"unknown profile {profile}")
            matrix[name][v["id"]] = (
                "supported"
                if profile in yes
                and v.get("input_bytes", 0) <= capacity
                and (not fixed or v["source"] in fixed)
                else "unsupported"
            )
    modes = spec["execution_modes"]
    typed_modes = modes["typed-worker"]
    if (
        set(typed_modes) != {"rows", "batch", "fuelBatch", "session", "linked"}
        or modes["single-worker"]["movement"]["fixed_sources"]
        != spec["targets"]["single-worker"]["fixed_sources"]
    ):
        raise ValueError("invalid execution modes")
    # Wire v1 stores offsets, slots, lengths and caps as little-endian u32.
    word = 4
    if contract["input"]["scalar_cell_bytes"] != 2 * word:
        raise ValueError("expected 64-bit Worker cells")
    for mode, limits in typed_modes.items():
        shared = mode in ("fuelBatch", "session", "linked")
        linked = mode == "linked"
        packet_words = {"rows": 0, "batch": 2, "fuelBatch": 2, "session": 1, "linked": 1}[mode]
        if (
            limits["steps"] != contract["batch_rows"]
            or limits["plans"] != (2 if mode in ("session", "linked") else 1)
            or limits["budget"] != ("tick" if shared else "row")
            or limits["header"] != ((3 if linked else 2) * word if shared else 0)
            or limits["packet_header"] != packet_words * word
            or limits["payload"] != (None if mode == "rows" else contract["execution"]["input_bytes"])
            or limits["previous"] != linked or limits["replay"] != (shared and not linked)
        ):
            raise ValueError(f"inconsistent typed mode {mode}")
    matrix["_modes"] = modes
    return matrix


def generate(write=False):
    contract = json.loads((SPEC / "contract.json").read_text())
    types = contract["types"]
    ids = {k: v["id"] for k, v in types.items()}
    if (
        len(set(ids.values())) != len(types)
        or set(ids.values()) & {0, 8}
        or not all(1 <= i <= 12 for i in ids.values())
    ):
        raise ValueError("invalid or duplicate ABI type tag")
    table = json.loads((SPEC / "instructions.json").read_text())
    rows = [dict(zip(table[0], row, strict=True)) for row in table[1:]]
    parity = parity_spec(contract)
    targets = json.loads((SPEC / "targets.json").read_text())
    matrix = target_matrix(targets, parity, contract)
    files = {
        SPEC / "parity.json": json.dumps(parity, indent=2) + "\n",
        SPEC / "target-matrix.json": json.dumps(matrix, indent=2) + "\n",
    }

    def block(path, start, end, body):
        path = HERE / path
        text = files.get(path) or path.read_text()
        i = text.index(start)
        j = text.index(end, i + len(start))
        files[path] = text[:i] + body.rstrip() + "\n" + text[j:]

    typed = targets["interfaces"]["typed"]
    tags = [(t, ids[t]) for t in typed["scalars"]]
    count = typed["parameters"]
    capacity = typed["bytes_capacity"]
    constants = ", ".join(f"{t.upper()} = {tag}" for t, tag in tags)
    block(
        "../web/scalar.c",
        "enum { ",
        "// ABI 5 wire",
        f"""enum {{ {constants}, BYTES = {ids["bytes"]}, MAX_PARAMS = {count} }};
_Static_assert(sizeof inputs == {capacity}, "typed input capacity");
static uint32_t count, tags[MAX_PARAMS], output_tag, byte_limit;
static int64_t cells[MAX_PARAMS];

static int scalar_tag(uintptr_t tag) {{
    return {" || ".join("tag == " + t.upper() for t, _ in tags)};
}}
""",
    )
    block(
        "../web/scalar-session.js",
        "    const tags =",
        "    let active",
        f"""    const tags = new Map({json.dumps(tags, separators=(",", ":"))});
    const bytesTag = {ids["bytes"]}, maxParams = {count};
    if (bytesCapacity !== {capacity}) throw Error("unexpected typed input capacity");""",
    )
    worker = targets["targets"]["typed-worker"]
    policies = [f"brownie.policy/{v}" for v in worker["policy"]]
    if worker["range_types"] != ["i32", "i64", "u64"] or policies != [
        "brownie.policy/4",
        "brownie.policy/5",
    ]:
        raise ValueError("expected Worker v4 and integer range v5 support")
    block(
        "../web/typed-worker.mjs",
        "const policySchemas =",
        "async function validateApproval(",
        f"""const policySchemas = {json.dumps(policies)}, rangeTypes = {json.dumps(worker["range_types"])};
const maxParams = {count};""",
    )
    modes = targets["execution_modes"]["typed-worker"]
    entries = [
        f"    {name}: Object.freeze({json.dumps(limits)}),"
        for name, limits in modes.items()
    ]
    block(
        "../web/worker-compat.mjs",
        "// Generated Worker contract",
        "// End Worker contract",
        "// Generated Worker contract by tools/abi5/contracts.py\n"
        f"export const cellBytes = {contract['input']['scalar_cell_bytes']}, maxBytes = {capacity};\n"
        "export const modes = Object.freeze({\n" + "\n".join(entries) + "\n});",
    )

    def update_json(path, change):
        obj = json.loads(path.read_text())
        change(obj)
        if obj != json.loads(path.read_text()):
            files[path] = json.dumps(obj, indent=2) + "\n"

    def deployment(obj):
        props = obj["properties"]
        props["output"]["enum"] = [n for n in types if n != "bytes"]
        props["inputs"]["items"]["properties"]["type"]["enum"] = list(types)
        props["inputs"]["maxItems"] = lang["parameters"]
        props["cost_model"]["const"] = contract["cost_model"]

    def limits(obj):
        for name, cap in caps.items():
            obj["properties"]["limits"]["properties"][name]["maximum"] = cap

    def scalars(obj):
        obj["scalars"] = {
            name: (
                {"values": [True, False]}
                if name == "bool"
                else {"bits": v["bits"], "signed": v["kind"] == "signed"}
            )
            for name, v in types.items()
            if name != "bytes"
        }

    lang = contract["language"]
    # Fixed-size Fairy arrays are part of the compiler design. Changing a
    # capacity needs an explicit review of all stack and workspace budgets.
    for module, declarations in {
        "ir": [
            f"Function[{lang['functions']}] fnlist",
            f"Inst[{lang['instructions']}] code",
        ],
        "syntax": [
            f"Layout[{lang['layouts']}] layouts",
            f"Field[{lang['layout_fields']}] fields",
            f"Local[{lang['locals']}] locals",
        ],
        "compiler": [
            f"s.count>={lang['parameters']}",
            f"count>{lang['array_elements']}",
        ],
    }.items():
        source = (HERE / f"{module}.fy").read_text()
        for declaration in declarations:
            if declaration not in source:
                raise ValueError(
                    f"{module}.fy disagrees with contract.json on {declaration}"
                )
    caps = contract["execution"]
    schemas = ROOT / "schemas/v4"
    update_json(schemas / "deployment.schema.json", deployment)
    for name in ("policy", "run"):
        update_json(schemas / f"{name}.schema.json", limits)
    update_json(ROOT / "schemas/v5/policy.schema.json", limits)
    update_json(SPEC / "types.json", scalars)
    doc = [
        "# Internal instructions",
        "",
        "Generated by tools/abi5/contracts.py. Fuel is the base price.",
        "Parameters are not dispatched. Reductions add the first span length in bytes.",
        "The jump immediate is present only on back edges.",
        "",
        " | ".join(table[0]),
        " | ".join(["---"] * len(table[0])),
    ]
    files[SPEC / "instructions.md"] = (
        "\n".join(doc + [" | ".join(map(str, row)) for row in table[1:]]) + "\n"
    )
    builtins = [r for r in rows if r["class"] in ("reduce", "mask")]
    names = [
        f'if(syntax::word(src,s,b"{r["name"]}")){{op={r["id"]};}}' for r in builtins
    ]
    block(
        "expressions.fy",
        "    var u8 op=0;",
        "    else{return 0;}",
        "    var u8 op=0;\n    " + "\n    else ".join(names),
    )
    block(
        "ir.fy",
        "pub fn u8 price_of",
        "\n// Operand b",
        instructions(rows, types)
        + f"\npub fn usize fuel_max(){{return {caps['fuel']};}}\npub fn i64 loop_max(){{return {caps['fuel']};}}\npub fn usize over_budget(){{return {caps['fuel'] + 1};}}\npub fn usize unknown_bound(){{return {caps['fuel'] + 2};}}",
    )
    # Analysis v2 stores cost nodes. V3 appends a separate plane of
    # field, depth and call offsets for every instruction.
    node_words = 4
    extra_words = 2 + lang["functions"]
    block(
        "proof.fy",
        "fn usize node_words()",
        "fn void explain(",
        f"fn usize node_words(){{return {node_words};}}\n"
        f"fn usize extra_words(){{return {extra_words};}}",
    )
    block(
        "host.c",
        "enum { TRACE_NODE_WORDS",
        "_Static_assert(sizeof(bc5_cost_node)",
        f"enum {{ TRACE_NODE_WORDS={node_words}, TRACE_EXTRA_WORDS={extra_words} }};",
    )
    checks, cases = scalar_checks(types)
    block("scalar.fy", "pub fn bool unsigned_type", "pub fn bool view", checks)
    block("host.c", "    case BC5_BOOL:", "    default: return 0;", cases)
    ordered = sorted(ids, key=ids.__getitem__)
    words = [f'    if(word(src,s,b"{k}")){{return {ids[k]};}}' for k in ordered]
    block("syntax.fy", '    if(word(src,s,b"i32"))', "    return 0;", "\n".join(words))
    header = "../../include/brownie_v5.h"
    macros = {
        "SOURCE_MAX": lang["source_bytes"],
        "INPUT_MAX": caps["input_bytes"],
        "FUEL_MAX": caps["fuel"],
        "MS_MAX": caps["deadline_ms"],
        "BATCH_MAX": contract["batch_rows"],
        "PARAM_MAX": lang["parameters"],
        "FUNCTION_MAX": lang["functions"],
        "INSTRUCTION_MAX": lang["instructions"],
        "CELL_BYTES": contract["input"]["scalar_cell_bytes"],
        "OVER_BUDGET": caps["fuel"] + 1,
        "UNKNOWN_BOUND": caps["fuel"] + 2,
    }
    enum = ", ".join(f"BC5_{k.upper()}={ids[k]}" for k in ordered)
    block(
        header,
        "#define BC5_SOURCE_MAX",
        "enum bc5_status",
        "\n".join(f"#define BC5_{k} {v}u" for k, v in macros.items())
        + "\nenum bc5_type {"
        + enum
        + "};",
    )
    rust = "../../bindings/rust-v5/src/lib.rs"
    setters = []
    for k in ordered:
        if k != "bytes":
            method = "boolean" if k == "bool" else k
            ty = "u64" if k == "index" else k
            setters.append(f"        {method}:{ids[k]}=>{ty}")
    block(
        rust,
        "    setters!(",
        "}",
        "    setters!(\n" + ",\n".join(setters) + "\n    );",
    )
    block(
        rust,
        "pub const BATCH_MAX:",
        "\n#[derive(Debug)]",
        f"pub const BATCH_MAX: usize = {contract['batch_rows']};",
    )
    block(
        rust,
        "        match self.fuel_upper {",
        "            n => Bound::Bounded",
        "        match self.fuel_upper {\n"
        + f"            {macros['OVER_BUDGET']:_} => Bound::OverBudget,\n            {macros['UNKNOWN_BOUND']:_} => Bound::Unknown,",
    )
    block(
        "cli.py",
        "CONTRACT = ",
        "\nTYPE_INFO =",
        "CONTRACT = " + "json.loads(r'''" + json.dumps(contract, indent=2) + "''')",
    )
    changes = {
        path: text
        for path, text in files.items()
        if not path.exists() or path.read_text() != text
    }
    if changes and write:
        publish(changes)
    elif changes:
        stale = [path.name for path in changes]
        raise ValueError(f"Run python3 tools/abi5/contracts.py --write for {stale}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    generate(parser.parse_args().write)
