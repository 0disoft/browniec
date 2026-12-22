"""Replay synthetic binary inputs on trusted ABI 5 Linux and scalar Wasm SDKs."""

import argparse
import ctypes as c
import hashlib
import json
import runpy
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory

from verify_rule_baseline import differences

ROOT = Path(__file__).resolve().parents[1]
GOLD = ROOT / "tests/embed/abi5_binary_370.json"
LIMIT = 1 << 20
WEB = 1 << 16


def case(name, data, expected, size=None):
    return dict(id=name, pattern=data.hex(), size=len(data) if size is None else size,
                expected=str(expected))


def packet(body, count):
    data = b"FB\x01" + bytes([count]) + body
    return data + bytes([sum(data) % 251])


def groups():
    for width in (1, 2, 4, 8):
        for signed in (False, True):
            kind = ("i" if signed else "u") + str(width * 8)
            output = "u64" if kind == "u64" else "i64"
            for suffix in (("",) if width == 1 else ("le", "be")):
                for pos in range(8):
                    wire = kind + suffix
                    expr = "p.v" if kind == output else "i64(p.v)"
                    source = (f"layout P {{ v: {wire} }}\nrule f(packet: bytes): {output} {{\n"
                              f"p := read[P](packet, {pos})\nreturn {expr}\n}}")
                    raw = bytes.fromhex("8123456789abcdef")[:width]
                    if suffix == "le":
                        raw = raw[::-1]
                    num = int.from_bytes(raw, "little" if suffix == "le" else "big",
                                         signed=signed)
                    data = b"\xa5" * pos + raw
                    yield f"{wire}-{pos}", source, output, [
                        case("read", data, num), case("short", data[:-1], "trap")]

    yield "range", "rule f(packet: bytes): i64 { return sum(i64,packet[2..5]) }", "i64", [
        case("exact", b"abcde", 300), case("outside", b"abcd", "trap")]
    pattern = bytes(range(256))
    sizes = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, WEB, WEB+1, LIMIT, LIMIT+1]
    yield "sum", "rule f(packet: bytes): i64 { return sum(i64,packet) }", "i64", [
        case(str(n), pattern, sum(pattern)*(n//256) + sum(pattern[:n%256]), n)
        for n in sizes]

    for stride, pos, wire in [(2, 0, "u16le"), (4, 1, "u16be"), (5, 3, "u16le"),
                              (8, 2, "i32le"), (64, 60, "i32be")]:
        width = int(wire[1:3]) // 8
        fields = [f"a{i}: u8" for i in range(pos)] + ["v: " + wire]
        fields += [f"b{i}: u8" for i in range(stride - pos - width)]
        source = ("layout P {\n" + "\n".join(fields) + "\n}\n"
                  "rule f(packet: bytes): i64 { return sum(i64, records[P](packet).v) }")
        rows, total, cases = bytearray(), 0, []
        for i in range(1, 34):
            x = i * 997 if width == 2 else (-1)**i * (100000 + i)
            raw = x.to_bytes(width, "little" if wire.endswith("le") else "big",
                             signed=width == 4)
            rows.extend(b"\xaa"*pos + raw + b"\xbb"*(stride-pos-width))
            total += x
            if i in (1, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33):
                cases.append(case(str(i), rows, total))
        cases.append(case("partial", rows[:-1], "trap"))
        yield f"records-{stride}-{pos}", source, "i64", cases

    body = bytes.fromhex("0102341203030201")
    valid = packet(body, 2)
    cases = [case("valid", valid, 2*0x1234 + 3*0x102),
             case("checksum", valid[:-1] + bytes([valid[-1] ^ 1]), "InvalidChecksum"),
             case("extra", valid+b"x", "InvalidLength"),
             case("count", packet(body, 65), "TooManyItems"),
             case("order", packet(body[:4]*2, 2), "InvalidOrder"),
             case("quantity", packet(bytes.fromhex("01000100"), 1), "InvalidQuantity")]
    cases.extend(case(f"cut-{i}", valid[:i], "Truncated" if i < 5 else "InvalidLength")
                 for i in range(len(valid)))
    yield "ledger", (ROOT / "examples/v3/ledger.brc").read_text(), "i64", cases


def payload(row):
    raw, n = bytes.fromhex(row["pattern"]), row["size"]
    return (raw * ((n + len(raw)-1)//len(raw)))[:n] if n else b""


def normalized(cli, event, dep):
    result = cli["describe_result"](event, dep)
    del result["generation"]
    if result["value"] is not None:
        result["value"] = str(result["value"])
    return result


def streams(cli, lib, plan, limits, dep, cases):
    api = cli["Stream"].query(lib)
    frames = []
    for row in cases[:3]:
        raw = payload(row)
        frames.append(len(raw).to_bytes(4, "little") + raw)
    full = b"".join(frames)
    schedules = [("whole", full, [len(full)]), ("bytes", full, [1]*len(full)),
                 ("pressure", full, [len(full)]), ("mixed", full, [3, 8, 1, 12, 6, len(full)-30]),
                 ("header", frames[0]+b"\x04\x00", [len(frames[0])+2]),
                 ("body", full[:-1], [len(full)-1]),
                 ("oversize", (limits.input_bytes+1).to_bytes(4, "little"), [4])]
    schedules.extend((f"split-{i}", full, [i, len(full)-i]) for i in range(1, len(full)))
    for name, data, chunks in schedules:
        handle = c.c_void_p()
        assert not api.open(plan, c.byref(limits), c.byref(handle))
        calls, results = [], []
        start = end = 0
        try:
            for length in chunks:
                end += length
                while True:
                    cap = 0 if name == "pressure" and not calls else 1
                    out, p = cli["Result"](), cli["Progress"]()
                    status = api.feed(handle, data[start:end], end-start, end == len(data),
                                      c.byref(out) if cap else None, cap, c.byref(p))
                    assert p.consumed <= end-start and p.produced <= cap
                    calls.append([status, p.consumed, p.produced, p.index, p.state, p.detail])
                    start += p.consumed
                    if p.produced:
                        results.append(normalized(cli, out, dep))
                    if p.state != 1:
                        break
                    assert not status and (not cap or p.produced)
                assert start == end
            terminal = {"header": (1, 1, 1), "body": (1, 2, 2), "oversize": (2, 3, 0)}
            code, detail, count = terminal.get(name, (0, 0, 3))
            assert (status, p.detail, p.index, p.state) == (code, detail, count, 3 if code else 2)
            assert len(results) == count
            yield name, dict(hex=data.hex(), chunks=chunks, first_capacity=int(name != "pressure"),
                             calls=calls, results=results)
        finally:
            api.close(handle)


def linux(sdk, corpus, require_lane):
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    digest = hashlib.sha256((sdk / "lib/libbrownie.so.5").read_bytes()).hexdigest()
    assert receipt["librarySha256"] == digest and receipt["abiRevision"] == 5
    assert receipt["profile"] in ("native", "scalar-reference")
    native = receipt["profile"] == "native"
    cli = runpy.run_path(str(sdk / "bin/brownie"))
    lib, api = cli["open_sdk"](sdk)
    execute = lib.bc5_execute_mode
    execute.argtypes = [c.c_uint32, c.c_void_p, c.POINTER(cli["Limits"]), c.c_void_p,
                        c.c_size_t, c.POINTER(cli["Result"])]
    execute.restype = c.c_uint32
    analysis = cli["Analysis"].query(lib)
    events, traces, modes = {}, {}, set()
    for name, group in corpus.items():
        with TemporaryDirectory() as tmp, ExitStack() as stack:
            src = Path(tmp) / "rule.brc"
            src.write_text(group["source"])
            image, desc, dep = cli["compile_rule"](api, stack, src)
            assert dep["output"] == group["output"]
            limit = group["limit"]
            limits = cli["Limits"](16000000, 5000, limit)
            grant = cli["Approval"](desc.digest, 1, limits)
            plan, proof = c.c_void_p(), cli["Proof"]()
            assert not api.approve(image, c.byref(grant), c.byref(plan))
            stack.callback(api.drop_plan, plan)
            assert not analysis.analyze(image, limit, c.byref(proof))
            if name == "sum" and require_lane and proof.max_lane_bytes < require_lane:
                sys.exit(f"Required lane {require_lane} unavailable on {receipt['profile']}")
            for row in group["cases"]:
                key = name + "/" + row["id"]
                data = payload(row)
                for mode in [1, 0, 16, 32]:
                    if mode > 1 and mode > proof.max_lane_bytes:
                        continue
                    modes.add(mode)
                    event = cli["Result"]()
                    c.memset(c.byref(event), 165, c.sizeof(event))
                    before = bytes(event)
                    status = execute(mode, plan, c.byref(limits), data, len(data), c.byref(event))
                    if len(data) > limit:
                        assert name == "sum" and status == 4 and bytes(event) == before, (key, status)
                        result = {"outcome": "denied", "error": status}
                    else:
                        assert not status, (key, status)
                        result = normalized(cli, event, dep)
                        actual = result["value"] or result["reason"] or result["outcome"]
                        assert actual == row["expected"], (key, result, row["expected"])
                    assert events.setdefault(key, result) == result, (mode, key, result)
            if name == "ledger" and native:
                traces = dict(streams(cli, lib, plan, limits, dep, group["cases"]))
                ordered = [events["ledger/"+x] for x in ("valid", "checksum", "extra")]
                for trace in traces.values():
                    assert trace["results"] == ordered[:len(trace["results"])]
    print(receipt["profile"], digest, "modes", sorted(modes), file=sys.stderr)
    return native, events, traces


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk", type=Path)
    parser.add_argument("--web", type=Path)
    parser.add_argument("--require-lane", type=int, choices=(16, 32))
    parser.add_argument("--dump", action="store_true", help="capture native JSON without comparing to disk")
    args = parser.parse_args()
    corpus = {name: dict(source=src, output=output, cases=rows,
                         limit=LIMIT if name == "sum" else 512 if name == "ledger" else 4096)
              for name, src, output, rows in groups()}
    native, events, traces = linux(args.sdk.resolve(), corpus, args.require_lane)
    data = dict(groups=corpus, events=events, streams=traces)
    if args.web:
        observed = json.loads(subprocess.check_output(
            ["node", ROOT / "tests/embed/abi5_binary.mjs", args.web.resolve()],
            input=json.dumps(corpus).encode(), timeout=60))
        web_expected = events.copy()
        for row in corpus["sum"]["cases"]:
            if row["size"] > WEB:
                web_expected["sum/"+row["id"]] = {"outcome": "denied", "error": 4}
        delta = list(differences(web_expected, observed))
        if delta:
            sys.exit("\n".join(delta[:10]))
        print("PASS scalar Wasm", len(observed), file=sys.stderr)
    if args.dump:
        assert traces, "capture from native SDK only"
        # Keep one line per rule, observation or schedule for reviewable diffs.
        sections = []
        for name, section in data.items():
            lines = [f'    {json.dumps(key)}: {json.dumps(row, separators=(",", ":"))}'
                     for key, row in section.items()]
            sections.append('  "' + name + '": {\n' + ',\n'.join(lines) + '\n  }')
        print("{\n" + ",\n".join(sections) + "\n}")
    else:
        expected = json.loads(GOLD.read_bytes())
        if not native:
            expected["streams"] = {}
        delta = list(differences(expected, data))
        if delta:
            sys.exit("\n".join(delta[:10]))
        print("PASS", len(events), "binary cases,", len(traces), "stream schedules")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Assertions required")
    main()
