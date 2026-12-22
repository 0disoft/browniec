"""Offline approval evidence. Only the host chooses executable SDK paths."""

import hashlib
import json
import re
import runpy
import subprocess
import sys
from collections import Counter
from contextlib import ExitStack
from pathlib import Path
from types import SimpleNamespace

from tick_replay import check, compare_steps, number, process_case

HERE = Path(__file__).resolve().parent
PROFILES = {"native": "native", "reference": "scalar-reference"}
ERRORS = (ValueError, OSError, OverflowError, KeyError, TypeError)


def worker():
    cli = runpy.run_path(str(HERE / "brownie"))
    lib, api = cli["open_sdk"](Path(sys.argv[1]))
    with ExitStack() as stack:
        _, resolve, run = cli["replay_runtime"](lib, api, stack)
        jobs = {}
        for line in sys.stdin:
            try:
                op, key, *args = json.loads(line)
                if op == "prepare":
                    meta, job = resolve(Path(args[0]))
                    jobs[key] = job
                    result = meta
                else:
                    result = run(jobs[key], *args)
            except ERRORS:
                result = None
            print(json.dumps(result), flush=True)


def engine(base, target, document, identity):
    sdk = base if (base / "receipt.json").is_file() else base / target
    receipt = document(sdk / "receipt.json")
    library = hashlib.sha256((sdk / "lib/libbrownie.so.5").read_bytes()).hexdigest()
    check(
        receipt["abiRevision"] == 5
        and receipt["profile"] == PROFILES[target]
        and receipt["librarySha256"] == library,
        "SDK mismatch",
    )
    return sdk, identity(receipt)


class Evaluator:
    def __init__(self, stack, sdk):
        self.process = stack.enter_context(
            subprocess.Popen(
                [sys.executable, "-B", __file__, str(sdk.resolve())],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                text=True,
            )
        )
        self.plans = {}

    def ask(self, *args):
        sink, source = self.process.stdin, self.process.stdout
        assert sink is not None and source is not None
        sink.write(json.dumps(args) + "\n")
        sink.flush()
        result = json.loads(source.readline())
        check(result is not None, "evaluation failed")
        return result

    def resolve(self, key, folder):
        if key not in self.plans:
            self.plans[key] = self.ask("prepare", key, str(folder))
        return self.plans[key], (self, key)


def run(job, cap, row):
    evaluator, key = job
    return evaluator.ask("run", key, cap, row)


def decision(result, tick, paths, entry, identity):
    kind = result["classification"]
    if kind == "observed_deadline":
        return {"status": "observation_only"}
    if kind in ("incomparable", "missing_input", "input_changed", "budget_deferred"):
        return {"status": kind}
    left, right = result["active"], result["candidate"]
    trace = compare_steps(tick, paths, left, right, False)
    changes = set(trace["summary_changes"]) - {"spent"}
    for event in trace["changes"]:
        changes.update(
            f"{event['index']}.{field}"
            for field in event["fields"]
            if field != "fuel_used"
        )
    delta = abs(left["spent"] - right["spent"])
    for a, b in zip(*paths):
        delta = max(delta, abs(a["fuel_used"] - b["fuel_used"]))
    digest = identity([right, paths[1]])
    ok = (
        changes == set(entry["expected"])
        and delta <= entry["max_fuel_delta"]
        and entry.get("candidate_digest", digest) == digest
    )
    return {
        "status": "matched" if ok else "unexpected",
        "changes": sorted(changes),
        "candidate_digest": digest,
        "max_fuel_delta": delta,
        "first_difference": trace["first_difference"],
    }


def validate(suite, member, base):
    check(
        suite.keys() - {"profile"} == {"schema", "required_targets", "cases"}
        and ("profile" not in suite or suite["profile"] == "strict")
        and suite["schema"] == "brownie.tick-suite/1",
        "invalid suite",
    )
    targets = suite["required_targets"]
    check(
        type(targets) is list
        and targets
        and all(type(t) is str and t for t in targets)
        and len(set(targets)) == len(targets),
        "invalid targets",
    )
    cases = suite["cases"]
    check(type(cases) is list and cases, "empty suite")
    strict = suite.get("profile") == "strict"
    ids = set()
    for entry in cases:
        check(
            type(entry) is dict
            and entry.keys() - ({"candidate_digest", "input_digest"} if strict else {"candidate_digest"})
            == {"id", "case", "inputs", "required", "expected", "max_fuel_delta"},
            "invalid suite entry",
        )
        for field in (("input_digest", "candidate_digest") if strict else ("candidate_digest",)):
            if not strict and field not in entry:
                continue
            digest = entry.get(field)
            check(
                type(digest) is str and re.fullmatch("[0-9a-f]{64}", digest),
                f"invalid {field.replace('_', ' ')}",
            )
        name = entry["id"]
        expected = entry["expected"]
        check(
            type(name) is str
            and name
            and name not in ids
            and type(entry["required"]) is bool
            and type(expected) is list
            and all(type(f) is str and f for f in expected)
            and len(set(expected)) == len(expected)
            and number(entry["max_fuel_delta"], 2**64 - 1),
            "invalid suite policy",
        )
        ids.add(name)
        for k in ("case", "inputs"):
            member(base, entry[k], "json")
    check(any(e["required"] for e in cases), "required case missing")


def report(args, root, document, read, member, identity, max_rows):
    check(
        not (args.trace or args.show_values or args.inputs),
        "suite uses its own input references and redacted traces",
    )
    base = args.case.parent
    suite = document(args.case)
    validate(suite, member, base)
    swap = args.candidate_sdk is not None
    active = args.active_sdk or root
    rules = {"active": {}, "candidate": {}}
    files = {}

    def snapshot(path):
        if path not in files:
            files[path] = document(path)
        return files[path]

    def fingerprint(folder):
        check(not folder.is_symlink(), "invalid plan directory")
        docs = {
            n: document(folder / (n + ".json"))
            for n in ("project", "policy", "run", "deployment")
        }
        src = read(member(folder, docs["project"]["source"], "brc"))
        return identity([docs, hashlib.sha256(src).hexdigest()])

    def resolve(path):
        side = path.parent.name
        folder = getattr(args, side) / path.name
        keys = rules[side]
        if path.name not in keys:
            keys[path.name] = fingerprint(folder)
        key = keys[path.name]
        check(
            not swap or key == rules["active"][path.name],
            "SDK comparison requires identical rules",
        )
        return evaluators[side].resolve(key, folder)

    rows = []
    engines = {}
    prepared = 0
    for target in suite["required_targets"]:
        with ExitStack() as stack:
            evaluators = {}
            engines[target] = {}
            if target in PROFILES:
                try:
                    for side, sdk in (
                        ("active", active),
                        ("candidate", args.candidate_sdk or active),
                    ):
                        prefix, digest = engine(sdk, target, document, identity)
                        engines[target][side] = digest
                        evaluators[side] = (
                            evaluators["active"]
                            if side == "candidate" and not swap
                            else Evaluator(stack, prefix)
                        )
                except ERRORS:
                    pass
            for entry in suite["cases"]:
                row = {
                    "target": target,
                    "id": entry["id"],
                    "required": entry["required"],
                }
                rows.append(row)
                if len(evaluators) != 2:
                    row["status"] = "target_unavailable"
                    continue
                try:
                    case = snapshot(base / entry["case"])
                    if suite.get("profile") == "strict":
                        row["trace_source"] = "offline_replay"
                        if case.get("input_digest") != entry["input_digest"]:
                            row["status"] = "input_changed" if case.get("input_digest") else "missing_input"
                            continue
                    request = SimpleNamespace(
                        command="tick-replay",
                        inputs=base / entry["inputs"],
                        active=Path("active"),
                        candidate=Path("candidate"),
                    )
                    paths = ([], [])
                    result = process_case(
                        request, case, snapshot, resolve, run, identity, max_rows, paths
                    )
                    row.update(decision(result, case["tick"], paths, entry, identity))
                except ERRORS:
                    row["status"] = "incomparable"
            for side, digest in engines[target].items():
                sdk = active if side == "active" else args.candidate_sdk or active
                check(
                    engine(sdk, target, document, identity)[1] == digest,
                    "SDK changed during suite",
                )
            prepared += sum(len(e.plans) for e in set(evaluators.values()))
    for side, keys in rules.items():
        for name, key in keys.items():
            check(
                key == fingerprint(getattr(args, side) / name),
                "rule changed during suite",
            )
    blocked = next(
        (r for r in rows if r["required"] and r["status"] != "matched"), None
    )
    bindings = {
        "suite": identity(suite),
        "allowances": identity(
            [
                {
                    k: e[k]
                    for k in (
                        "id",
                        "required",
                        "expected",
                        "max_fuel_delta",
                        "candidate_digest",
                        "input_digest",
                    )
                    if k in e
                }
                for e in suite["cases"]
            ]
        ),
        "files": {p.name: identity(obj) for p, obj in files.items()},
        "rules": rules,
        "engines": engines,
        "driver": {
            n: hashlib.sha256((HERE / n).read_bytes()).hexdigest()
            for n in ("brownie", "tick_suite.py", "tick_replay.py")
        },
    }
    report = {
        "schema": "brownie.tick-suite-report/1",
        "mode": "sdk" if swap else "rules",
        "eligible": blocked is None,
        "first_blocker": blocked,
        "denominator": len(rows),
        "counts": dict(Counter(r["status"] for r in rows)),
        "preparations": prepared,
        "bindings": bindings,
        "results": rows,
    }
    return {**report, "sha256": identity(report)}


if __name__ == "__main__":
    worker()
