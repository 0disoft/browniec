"""Offline Brownie rule generation suite. Export prompts before collecting answers."""

import argparse
import ctypes as c
import json
import runpy
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory

# English specifications, reference snippets and independent Python oracles.
MAP = [
    ("double it", "v * 2", lambda v: v * 2),
    ("square it", "v * v", lambda v: v * v),
    ("subtract 3", "v - 3", lambda v: v - 3),
    ("take its absolute value", "max(v, -v)", abs),
    ("cap it at 5", "min(v, 5)", lambda v: min(v, 5)),
]
POST = [
    ("return its cube", "y * y * y", lambda y: y**3),
    ("return one minus it", "1 - y", lambda y: 1 - y),
    ("return its distance from 4", "max(y - 4, 4 - y)", lambda y: abs(y - 4)),
    ("clamp it to [-2, 3]", "min(3,max(-2,y))", lambda y: max(-2, min(3, y))),
    ("return its product with the next integer", "y * (y + 1)", lambda y: y * (y + 1)),
]
CHECK = [
    ("is negative", "v < 0", lambda v: v < 0),
    ("is even", "v % 2 == 0", lambda v: v % 2 == 0),
    ("exceeds 3", "v > 3", lambda v: v > 3),
    ("lies in [-1, 2]", "v >= -1 && v <= 2", lambda v: -1 <= v <= 2),
    ("equals 0 or 5", "v == 0 || v == 5", lambda v: v in (0, 5)),
]
REDUCE = [
    ("sum", "s += v", 0, sum),
    ("minimum", "s = min(s,v)", 2147483647, min),
    ("maximum", "s = max(s,v)", -2147483648, max),
    ("sum of squares", "s += v * v", 0, lambda vs: sum(v * v for v in vs)),
    ("last minus first", "s = v - a[0]", 0, lambda vs: vs[-1] - vs[0]),
]
NUMBERS = [-7, -2, -1, 0, 1, 3, 4, 5, 9]
PACKETS = [
    b"",
    b"\x01",
    b"\x00\x00",
    b"\xff\x80",
    b"\x01\x02\x01",
    bytes(range(33)),
    bytes([255]) * 17,
]


def rule(body, t="i32"):
    return f"rule solve(x: {t}): i32 {{\n{body}\n}}\n"


def tasks():
    for i in range(len(MAP)):
        for j in range(len(POST)):
            yield from task_set(i, j)


def task_set(i, j):
    action, expr, fn = MAP[i]
    finish, post, after = POST[j]

    def task(group, goal, sources, oracle, rows=NUMBERS):
        kind = "bytes" if isinstance(rows[0], bytes) else "i32"
        sig = f"rule solve(x: {kind}): i32"
        return (
            f"{group}-{i + 1}{j + 1}",
            sig + ". " + goal,
            kind,
            sources,
            [(x, oracle(x)) for x in rows],
        )

    yield task(
        "arithmetic",
        f"For x in [-9,9], {action}, then {finish}.",
        [rule(f"v := x\ny := {expr}\nreturn {post}")],
        lambda x: after(fn(x)),
    )
    cond, test, pred = CHECK[j]
    yield task(
        "control",
        f"For x in [-9,9], loop over integers from x-3 through x+3. If an integer {cond}, {action} and add the result to the running total initialized to x.",
        [
            rule(
                f"var s := x\nfor k in 0..7 {{\nv := x - 3 + narrow[i32](k)\nif {test} {{ s += {expr} }}\n}}\nreturn s"
            )
        ],
        lambda x: x + sum(fn(k) for k in range(x - 3, x + 4) if pred(k)),
    )
    yield task(
        "functions",
        f"Write a helper with an i64 result. For x in [-9,9], {action} inside it. Narrow its result to i32, add x and then {finish}.",
        [
            f"fn transform(v: i32): i64 {{ return i64({expr}) }}\n"
            + rule(f"y := narrow[i32](transform(x)) + x\nreturn {post}")
        ],
        lambda x: after(fn(x) + x),
    )
    stat, step, initial, reduce = REDUCE[j]
    values = [
        [1, 2, -3],
        [-5, 4, 0, 9],
        [7, 0, 3, 8, -2],
        [5, -1],
        [4, -6, 3, 1, 0, 2],
    ][i]
    literal = ", ".join("x" if k == 0 else str(v) for k, v in enumerate(values))
    yield task(
        "arrays",
        f"Create [{literal}]. Pass the full array to a slice helper returning its {stat}.",
        [
            f"fn scan(a: slice[i32]): i32 {{\nvar s: i32 = {initial}\nfor k in 0..a.len {{\nv := a[k]\n{step}\n}}\nreturn s\n}}\n"
            + rule(f"a: [{len(values)}]i32 = [{literal}]\nreturn scan(a)")
        ],
        lambda x: reduce([x, *values[1:]]),
    )
    wire = ["u8", "u16le", "i16be", "u16be", "i16le"][i]
    width = 1 if i == 0 else 2
    samples = [
        bytes.fromhex(h)
        for h in [
            "000102",
            "010003020104",
            "fffe80",
            "800001000002",
            "000000ffffff",
        ]
    ]
    if width == 1:
        samples = [b"\x01\x02", b"\xff\x07\x02\x01", bytes(range(12)), bytes(6)]

    def unpack(row):
        return [
            int.from_bytes(
                row[k + 1 : k + 1 + width],
                "little" if wire.endswith("le") else "big",
                signed=wire.startswith("i"),
            )
            for k in range(0, len(row), width + 1)
        ]

    op, update, init, combine = [
        ("sum", "s += v", 0, sum),
        ("minimum", "s = min(s,v)", 2147483647, min),
        ("maximum", "s = max(s,v)", -2147483648, max),
        (
            "count of zero values",
            "if v == 0 { s += 1 }",
            0,
            lambda a: a.count(0),
        ),
        (
            "sum of values above 2",
            "if v > 2 { s += v }",
            0,
            lambda a: sum(v for v in a if v > 2),
        ),
    ][j]
    yield task(
        "records",
        f"Nonempty complete records have a u8 tag followed by a {wire} value. Use a layout and records loop. Return the {op} of the value column.",
        [
            f"layout R {{ tag: u8\nvalue: {wire} }}\n"
            + rule(
                f"var s: i32 = {init}\nfor r in records[R](x) {{\nv := i32(r.value)\n{update}\n}}\nreturn s",
                "bytes",
            )
        ],
        lambda x: combine(unpack(x)),
        samples,
    )
    gate, guard, invalid = [
        ("fewer than two bytes", "x.len < 2", lambda b: len(b) < 2),
        ("odd length", "x.len % 2 != 0", lambda b: len(b) % 2 != 0),
        ("a zero byte", "count(x,0) != 0", lambda b: 0 in b),
        (
            "a leading 255",
            "x.len > 0 && x[0] == 255",
            lambda b: b.startswith(b"\xff"),
        ),
        ("length above 20", "x.len > 20", lambda b: len(b) > 20),
    ][i]
    label, calc, expected = [
        ("byte sum", "sum(i32,x)", sum),
        ("length", "narrow[i32](x.len)", len),
        ("number of 1 bytes", "narrow[i32](count(x,1))", lambda b: b.count(1)),
        (
            "first position of 255 or length on miss",
            "narrow[i32](find(x,255))",
            lambda b: b.find(b"\xff") if 255 in b else len(b),
        ),
        ("checksum modulo 251", "sum(i32,x) % 251", lambda b: sum(b) % 251),
    ][j]
    yield task(
        "packets",
        f"Reject packets with {gate} using fail Invalid. Otherwise return {label}.",
        [rule(f"if {guard} {{ fail Invalid }}\nreturn {calc}", "bytes")],
        lambda x: "Invalid" if invalid(x) else expected(x),
        PACKETS,
    )
    yield task(
        "errors",
        f"If x {cond}, fail InvalidInput. Otherwise {action} and return the result.",
        [rule(f"v := x\nif {test} {{ fail InvalidInput }}\nreturn {expr}")],
        lambda x: "InvalidInput" if pred(x) else fn(x),
    )
    yield task(
        "pipeline",
        f"Submit two rules with this signature. For x in [-9,9], stage 1 must {action}. Stage 2 takes the first output as x and must {finish}.",
        [rule(f"v := x\nreturn {expr}"), rule(f"y := x\nreturn {post}")],
        lambda x: (fn(x), after(fn(x))),
    )


def evaluate(sdk, answers):
    # Compile submitted .brc files only. Never run candidate host code.
    cli = runpy.run_path(str(sdk / "bin/brownie"))
    lib = c.CDLL(str(sdk / "lib/libbrownie.so.5"))
    api = cli["Api"]()
    lib.bc_get_api_v5.argtypes = [cli["U"], cli["H"], c.POINTER(type(api))]
    if lib.bc_get_api_v5(5, c.sizeof(api), c.byref(api)):
        raise RuntimeError("ABI 5 unavailable")
    failed = {}
    compiled = passed = 0
    for key, _, kind, sources, rows in tasks():
        try:
            with ExitStack() as stack:
                jobs = []
                for j in range(len(sources)):
                    path = answers / f"{key}-{j + 1}.brc"
                    im, d, dep = cli["compile_rule"](api, stack, path)
                    if (
                        dep["inputs"] != [{"name": "x", "type": kind}]
                        or dep["output"] != "i32"
                        or dep["rule"] != "solve"
                    ):
                        raise ValueError("signature")
                    limits = cli["Limits"](100000, 100, 1024 if kind == "bytes" else 8)
                    plan = cli["V"]()
                    if api.approve(
                        im, c.byref(cli["Approval"](d.digest, 1, limits)), c.byref(plan)
                    ):
                        raise ValueError("approval")
                    stack.callback(api.drop_plan, plan)
                    jobs.append((plan, limits, dep))
                compiled += 1
                for x, want in rows:
                    for job, target in zip(
                        jobs, want if isinstance(want, tuple) else (want,), strict=True
                    ):
                        data = x if isinstance(x, bytes) else cli["pack"](x, "i32")
                        event = cli["execute"](api, *job, data)
                        x = (
                            event["value"]
                            if event["outcome"] == "return"
                            else event["reason"]
                        )
                        if x != target:
                            raise ValueError(f"expected {target}, got {event}")
                passed += 1
        except (OSError, ValueError) as e:
            failed[key] = str(e)
    return {
        "total": passed + len(failed),
        "compiled": compiled,
        "passed": passed,
        "failed": failed,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("sdk", type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--export", type=Path)
    mode.add_argument("--answers", type=Path)
    mode.add_argument("--reference", action="store_true")
    args = parser.parse_args()
    bank = list(tasks())
    if len({row[1] for row in bank}) != 200 or len({row[0] for row in bank}) != 200:
        raise ValueError("invalid task bank")
    if args.export:
        with ExitStack() as rollback:
            file = args.export.open("x")
            rollback.callback(args.export.unlink, missing_ok=True)
            with file:
                for key, prompt, _, sources, _ in bank:
                    print(
                        json.dumps(
                            {
                                "id": key,
                                "prompt": prompt,
                                "files": [
                                    f"{key}-{i + 1}.brc" for i in range(len(sources))
                                ],
                            }
                        ),
                        file=file,
                    )
            rollback.pop_all()
        return
    with TemporaryDirectory() as tmp:
        folder = args.answers or Path(tmp)
        if args.reference:
            for key, _, _, sources, _ in bank:
                for j, source in enumerate(sources):
                    (folder / f"{key}-{j + 1}.brc").write_text(source)
        result = evaluate(args.sdk.resolve(), folder)
        print(json.dumps(result, indent=2))
        if result["failed"]:
            raise SystemExit(1)


if __name__ == "__main__":
    main()
