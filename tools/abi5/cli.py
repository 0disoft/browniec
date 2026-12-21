#!/usr/bin/env python3
"""Brownie 3 trusted command line host."""

import argparse
import ctypes as c
import hashlib
import io
import json
import os
import re
import stat
import sys
from contextlib import ExitStack
from pathlib import Path
from typing import ClassVar

ROOT = Path(__file__).resolve().parents[1]
U, H, V, P, F = c.c_uint32, c.c_uint64, c.c_void_p, c.POINTER, c.CFUNCTYPE
# Generated from spec/contract.json by contracts.py.
CONTRACT = json.loads(r'''{
  "schema": "brownie.limits/1",
  "abi": 5,
  "cost_model": "brownie.fuel/4",
  "profile": "linux-amd64",
  "language": {
    "source_bytes": 65536,
    "functions": 128,
    "parameters": 8,
    "locals": 512,
    "array_elements": 1024,
    "instructions": 4096,
    "layouts": 64,
    "layout_fields": 512
  },
  "execution": {
    "fuel": 16000000,
    "deadline_ms": 60000,
    "input_bytes": 1048576
  },
  "batch_rows": 4096,
  "input": {
    "scalar_cell_bytes": 8,
    "byte_order": "little",
    "bytes_parameter": "exclusive",
    "bytes_limit_min": 1
  },
  "types": {
    "bool": {
      "id": 2,
      "bits": 1,
      "kind": "boolean"
    },
    "i8": {
      "id": 3,
      "bits": 8,
      "kind": "signed"
    },
    "i16": {
      "id": 4,
      "bits": 16,
      "kind": "signed"
    },
    "i32": {
      "id": 1,
      "bits": 32,
      "kind": "signed"
    },
    "i64": {
      "id": 9,
      "bits": 64,
      "kind": "signed"
    },
    "u8": {
      "id": 10,
      "bits": 8,
      "kind": "unsigned"
    },
    "u16": {
      "id": 5,
      "bits": 16,
      "kind": "unsigned"
    },
    "u32": {
      "id": 11,
      "bits": 32,
      "kind": "unsigned"
    },
    "u64": {
      "id": 6,
      "bits": 64,
      "kind": "unsigned"
    },
    "index": {
      "id": 12,
      "bits": 64,
      "kind": "unsigned"
    },
    "bytes": {
      "id": 7,
      "bits": null,
      "kind": "view"
    }
  }
}''')

TYPE_INFO = CONTRACT["types"]
SIGNED_INTEGERS = {k for k, v in TYPE_INFO.items() if v["kind"] == "signed"}
TYPES = {v["id"]: k for k, v in TYPE_INFO.items()}
CAPS = CONTRACT["execution"]
SOURCE_MAX = CONTRACT["language"]["source_bytes"]
BATCH_MAX = CONTRACT["batch_rows"]
CELL_BYTES = CONTRACT["input"]["scalar_cell_bytes"]
OVER_BUDGET = CAPS["fuel"] + 1
UNKNOWN_BOUND = CAPS["fuel"] + 2


class Field(c.Structure):
    _fields_ = [("name", c.c_char * 65), ("type", c.c_uint8)]


class Descriptor(c.Structure):
    _fields_ = [
        ("size", U),
        ("revision", U),
        ("digest", c.c_char * 64),
        ("rule", c.c_char * 65),
        ("output", c.c_uint8),
        ("count", U),
        ("instructions", U),
        ("functions", U),
        ("cost", U),
        ("fields", Field * CONTRACT["language"]["parameters"]),
    ]


class Limits(c.Structure):
    _fields_ = [("fuel", H), ("deadline_ms", H), ("input_bytes", H)]


class Approval(c.Structure):
    _fields_ = [("digest", c.c_char * 64), ("generation", H), ("limits", Limits)]


class Result(c.Structure):
    _fields_ = [
        ("value", H),
        ("fuel", H),
        ("offset", H),
        ("generation", H),
        ("outcome", U),
        ("error", U),
        ("reason", c.c_char * 65),
    ]


class Api(c.Structure):
    _fields_ = [
        ("revision", U),
        ("size", U),
        ("compile", F(U, V, H, P(V), P(Descriptor), P(Result))),
        ("approve", F(U, V, P(Approval), P(V))),
        ("execute", F(U, V, P(Limits), V, H, P(Result))),
        ("revoke", F(U, V, H)),
        ("drop_image", F(None, V)),
        ("drop_plan", F(None, V)),
        ("migrate", F(U, V, H, V, H, P(H), P(Result))),
    ]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def open_input(path, flags):
    return os.open(path, flags | os.O_NOFOLLOW | os.O_NONBLOCK)


def read(path, cap=SOURCE_MAX):
    with open(path, "rb", opener=open_input) as file:
        require(stat.S_ISREG(os.fstat(file.fileno()).st_mode), "expected regular file")
        data = file.read(cap + 1)
        require(len(data) <= cap, "input too large")
        return data


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate key")
    return obj


def load(path):
    obj = json.loads(read(path).decode(), object_pairs_hook=unique)
    require(type(obj) is dict, "expected JSON object")
    return obj


def fields(obj, *keys):
    require(type(obj) is dict and obj.keys() == set(keys), f"expected fields {keys}")


def member(base, name, ext):
    require(
        type(name) is str
        and re.fullmatch(r"[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,230}\." + ext, name),
        "expected sibling file",
    )
    return base / name


def identity(obj):
    return hashlib.sha256(
        json.dumps(obj, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


class Diagnostic(ValueError):
    def __init__(self, detail):
        self.detail = detail
        super().__init__(
            f"{detail['file']}:{detail['line']}:{detail['column']} "
            f"{detail['code']} {detail['message']} at byte {detail['offset']}"
        )


def catalog():
    return load(ROOT / "spec/diagnostics.json")


def probe(api, src):
    im, d, e = V(), Descriptor(), Result()
    if not src or len(src) > SOURCE_MAX:
        e.error = 4
        return e
    if api.compile(src, len(src), c.byref(im), c.byref(d), c.byref(e)):
        return e
    api.drop_image(im)
    return None


def diagnose(api, filename, src, e):
    at = e.offset
    before = src[:at]
    code = f"E{e.error or 4:04d}"
    found = src[at : at + 4].decode("utf8", "replace")[:1]
    expected = None
    edit = None
    if e.error == 2:
        param = re.match(
            rb"(i8|i16|i32|i64|u8|u16|u32|u64|index|bytes|bool)[ \t]+([a-zA-Z_]\w*)(?=\s*[,)])",
            src[at:],
        )
        if param and before.rstrip().endswith((b"(", b",")):
            found = param[0].decode()
            expected = f"{param[2].decode()}: {param[1].decode()}"
            code = "E1204"
        elif found == ";" and re.match(rb";[ \t]*(?:\r?\n|}|$)", src[at:]):
            expected = ""
        if expected is not None:
            end = at + len(found)
            if probe(api, src[:at] + expected.encode() + src[end:]) is None:
                edit = {"start": at, "end": end, "replacement": expected}
    entry = catalog().get(
        code, {"message": "Compilation failed", "hint": "Review the source."}
    )
    return Diagnostic(
        dict(
            file=filename,
            code=code,
            **entry,
            offset=at,
            line=before.count(b"\n") + 1,
            column=len(before.rsplit(b"\n", 1)[-1]) + 1,
            found=found,
            expected=expected,
            fix=edit,
        )
    )


def format_source(src):
    # Preserve lexical tokens and line boundaries. Leave block-comment
    # sources intact rather than disturbing nested comments.
    if b"/*" in src:
        return src
    out = []
    depth = 0
    continuation = 0
    for line in src.decode().split("\n"):
        code, mark, comment = line.partition("//")
        code = code.strip(" \t\r")
        indent = max(0, depth - int(code.startswith("}")))
        if continuation and not code.startswith((")", "]")):
            indent += 1
        depth += code.count("{") - code.count("}")
        continuation += (
            code.count("(") + code.count("[") - code.count(")") - code.count("]")
        )
        code = re.sub(r"[ \t]*([,:])[ \t]*(?!=)", r"\1 ", code)
        code = re.sub(r"[ \t]*:=[ \t]*", " := ", code)
        code = re.sub(r"[ \t]*\{", " {", code).strip()
        if mark:
            code += ("  " if code else "") + mark + comment.rstrip("\r")
        out.append("    " * indent + code if code else "")
    return ("\n".join(out).rstrip("\n") + "\n").encode()


def edit_source(api, path, command):
    require(path.suffix == ".brc", "expected .brc source")
    src = read(path)
    error = probe(api, src)
    if error is not None:
        diag = diagnose(api, path.name, src, error)
        fix = diag.detail["fix"]
        if command != "fix" or not fix:
            raise diag
        src = src[: fix["start"]] + fix["replacement"].encode() + src[fix["end"] :]
    if command == "fmt":
        src = format_source(src)
    require(probe(api, src) is None, "edited source does not compile")
    sys.stdout.buffer.write(src)


def program_digest(src):
    return hashlib.sha256(
        b"brownie.program/4|rule/3|pure|fuel/4|"
        + hashlib.sha256(src).hexdigest().encode()
    ).hexdigest()


def compile_rule(api, stack, path):
    if path.suffix == ".brc":
        project = {"schema": "brownie.project/4", "source": path.name, "requires": []}
    else:
        project = load(path)
    fields(project, "schema", "source", "requires")
    require(
        project["schema"] == "brownie.project/4" and project["requires"] == [],
        "pure project/4 required",
    )
    src = read(member(path.parent, project["source"], "brc"))
    im, d, e = V(), Descriptor(), Result()
    status = api.compile(src, len(src), c.byref(im), c.byref(d), c.byref(e))
    if status:
        raise diagnose(api, project["source"], src, e)
    stack.callback(api.drop_image, im)
    require(
        d.size == c.sizeof(d) and d.revision == 5 and d.cost == 4, "descriptor mismatch"
    )
    digest = program_digest(src)
    require(d.digest.decode() == digest, "program identity mismatch")
    dep = {
        "schema": "brownie.deployment/4",
        "project": project,
        "program_digest": digest,
        "rule": d.rule.decode(),
        "output": TYPES[d.output],
        "cost_model": CONTRACT["cost_model"],
        "inputs": [
            {"name": f.name.decode(), "type": TYPES[f.type]}
            for f in d.fields[: d.count]
        ],
    }
    return im, d, dep


def authorize(
    api, stack, im, d, dep, deployment, policy, run, strict_lib=None, *, lib=None
):
    require(load(deployment) == dep, "stale deployment")
    a, r = load(policy), load(run)
    validate_policy(d, dep, a, r)
    return issue_plan(api, stack, im, d, dep, a, r, strict_lib, lib)


def validate_policy(d, dep, a, r):
    for name, obj in [("policy", a), ("run", r)]:
        constrained = (
            name == "policy"
            and isinstance(obj, dict)
            and obj.get("schema") == "brownie.policy/5"
        )
        fields(
            obj,
            "schema",
            "deployment_digest",
            "generation",
            "limits",
            *(["capabilities"] if name == "policy" else []),
            *(["ranges"] if constrained else []),
        )
        require(
            obj["schema"] == f"brownie.{name}/{5 if constrained else 4}"
            and obj["deployment_digest"] == identity(dep),
            "deployment identity mismatch",
        )
        require(
            type(obj["generation"]) is int and 0 < obj["generation"] < 2**64,
            "invalid generation",
        )
        lim = obj["limits"]
        fields(lim, "fuel", "deadline_ms", "input_bytes")
        for k, cap in CAPS.items():
            require(
                type(lim[k]) is int
                and (0 if k == "input_bytes" else 1) <= lim[k] <= cap,
                f"invalid {k}",
            )
        if d.count and d.fields[0].type == TYPE_INFO["bytes"]["id"]:
            require(
                lim["input_bytes"] >= CONTRACT["input"]["bytes_limit_min"],
                "expected positive input limit",
            )
        else:
            require(
                lim["input_bytes"] == d.count * CELL_BYTES,
                "expected 8 bytes per scalar",
            )
    require(
        a["capabilities"] == []
        and a["generation"] == r["generation"]
        and all(r["limits"][k] <= v for k, v in a["limits"].items()),
        "policy exceeded",
    )


def issue_plan(api, stack, im, d, dep, a, r, strict_lib, lib):
    plan = V()
    approval = Approval(d.digest, a["generation"], Limits(**a["limits"]))
    if "ranges" in a:
        ranges = scalar_ranges(a["ranges"], dep)
        table = AnalysisV3.query(lib)
        status = table.approve_ranges(
            im, c.byref(approval), ranges, len(ranges), c.byref(plan)
        )
    else:
        approve = (
            api.approve
            if strict_lib is None
            else AnalysisV2.query(strict_lib).approve_proven
        )
        status = approve(im, c.byref(approval), c.byref(plan))
    require(status == 0, "approval denied")
    stack.callback(api.drop_plan, plan)
    return plan, Limits(**r["limits"])


def pack(value, kind):
    if kind == "bool":
        require(type(value) is bool, "expected bool")
        return int(value).to_bytes(CELL_BYTES, CONTRACT["input"]["byte_order"])
    require(type(value) is int, f"expected {kind}")
    return value.to_bytes(
        CELL_BYTES, CONTRACT["input"]["byte_order"], signed=kind in SIGNED_INTEGERS
    )


def input_data(dep, path, limit):
    args = dep["inputs"]
    if args and args[0]["type"] == "bytes":
        return read(path, limit)
    return scalar_row(args, load(path))


def scalar_row(args, values):
    fields(values, *(f["name"] for f in args))
    return b"".join(pack(values[f["name"]], f["type"]) for f in args)


def execute(api, plan, limits, dep, data):
    result = Result()
    status = api.execute(plan, c.byref(limits), data, len(data), c.byref(result))
    require(status == 0, f"ABI 5 status {status}")
    return describe_result(result, dep)


def describe_result(result, dep):
    kind = dep["output"]
    value = int.from_bytes(
        result.value.to_bytes(CELL_BYTES, CONTRACT["input"]["byte_order"]),
        "little",
        signed=kind in SIGNED_INTEGERS,
    )
    return {
        "outcome": ["return", "fail", "trap"][result.outcome],
        "value": None if result.outcome else (bool(value) if kind == "bool" else value),
        "reason": result.reason.decode() or None,
        "error": result.error,
        "offset": result.offset,
        "generation": result.generation,
        "fuel_used": result.fuel,
    }


def migrate(api, path):
    source = read(path, 4096)
    target, written, diag = c.create_string_buffer(4096), H(), Result()
    status = api.migrate(
        source, len(source), target, len(target), c.byref(written), c.byref(diag)
    )
    require(
        status == 0,
        f"unsupported migration at byte {diag.offset} (status {status}, error {diag.error})",
    )
    sys.stdout.buffer.write(target.raw[: written.value])


class Extension(c.Structure):
    extension_id: ClassVar[int]
    revision: ClassVar[int]
    label: ClassVar[str]
    _fields_ = [("version", U), ("size", U), ("features", H)]

    @classmethod
    def query(cls, lib):
        table = cls()
        size = c.sizeof(table)
        lib.bc5_query_extension.argtypes = [U, U, H, V]
        require(
            lib.bc5_query_extension(
                cls.extension_id, cls.revision, size, c.byref(table)
            )
            == 0
            and table.version == cls.revision
            and table.size == size
            and table.features & (1 << (cls.extension_id - 1)),
            f"{cls.label} extension v{cls.revision} required",
        )
        return table


class Layout(c.Structure):
    _fields_ = [("name", c.c_char * 65), ("width", U), ("first", U), ("count", U)]


class WireField(c.Structure):
    _fields_ = [("name", c.c_char * 65), ("offset", U), ("type", U), ("big", U)]


class Catalog(c.Structure):
    _fields_ = [
        ("count", U),
        ("field_count", U),
        ("layouts", Layout * CONTRACT["language"]["layouts"]),
        ("fields", WireField * CONTRACT["language"]["layout_fields"]),
    ]


class Compatibility(Extension):
    extension_id, revision, label = 9, 1, "compatibility"
    _fields_ = [("compare", F(U, V, V, P(U))), ("stage_strict", V)]


class Layouts(Extension):
    extension_id, revision, label = 4, 1, "layouts"
    _fields_ = [("describe", F(U, V, P(Catalog)))]


def describe_layouts(lib, im):
    catalog = Catalog()
    require(
        Layouts.query(lib).describe(im, c.byref(catalog)) == 0,
        "layout inspection failed",
    )
    layouts = []
    for item in catalog.layouts[: catalog.count]:
        members = []
        for field in catalog.fields[item.first : item.first + item.count]:
            kind = TYPES[field.type]
            width = TYPE_INFO[kind]["bits"] // 8
            order = ("be" if field.big else "le") if width > 1 else ""
            members.append(
                {
                    "name": field.name.decode(),
                    "offset": field.offset,
                    "size": width,
                    "wire": kind + order,
                }
            )
        layouts.append(
            {"name": item.name.decode(), "size": item.width, "fields": members}
        )
    return layouts


class Stage(c.Structure):
    _fields_ = [("plan", V), ("limits", Limits)]


class PipelineResult(c.Structure):
    _fields_ = [("count", H), ("stages", Result * 8)]


class Pipeline(Extension):
    extension_id, revision, label = 5, 1, "pipeline"
    _fields_ = [
        ("open", F(U, P(Stage), H, P(V))),
        ("execute", F(U, V, V, H, P(PipelineResult))),
        ("execute_batch", V),
        ("close", F(None, V)),
    ]


def pipeline(lib, stack, jobs, path, batch_size):
    api = Pipeline.query(lib)
    stages = (Stage * len(jobs))(*(Stage(plan, limits) for plan, limits, _ in jobs))
    handle = V()
    status = api.open(stages, len(jobs), c.byref(handle))
    require(status != 1, "pipeline type mismatch")
    require(status != 2, "pipeline exceeds fuel ceiling")
    require(status == 0, f"ABI 5 status {status}")
    stack.callback(api.close, handle)
    if batch_size is not None:
        frames = PipelineStream.query(lib)
        reader = V()
        status = frames.open(handle, c.byref(reader))
        require(status == 0, f"ABI 5 status {status}")
        stack.callback(frames.close, reader)
        return feed_frames(
            frames,
            reader,
            path,
            batch_size,
            PipelineResult,
            lambda result: pipeline_result(result, jobs),
        )
    data = input_data(jobs[0][2], path, jobs[0][1].input_bytes)
    result = PipelineResult()
    status = api.execute(handle, data, len(data), c.byref(result))
    require(status != 6, "pipeline deadline")
    require(status == 0, f"ABI 5 status {status}")
    return pipeline_result(result, jobs)


def pipeline_result(result, jobs):
    events = []
    value = None
    for i in range(result.count):
        event = describe_result(result.stages[i], jobs[i][2])
        value = event.pop("value")
        events.append(event)
    failed = None if events[-1]["outcome"] == "return" else len(events) - 1
    return {"value": value, "failed_stage": failed, "stages": events}


class Progress(c.Structure):
    _fields_ = [
        ("consumed", H),
        ("produced", H),
        ("index", H),
        ("state", U),
        ("detail", U),
    ]


class PipelineStream(Extension):
    extension_id, revision, label = 10, 1, "pipeline stream"
    _fields_ = [
        ("open", F(U, V, P(V))),
        ("feed", F(U, V, V, H, U, P(PipelineResult), H, P(Progress))),
        ("close", F(None, V)),
    ]


class Stream(Extension):
    extension_id, revision, label = 6, 1, "stream"
    _fields_ = [
        ("open", F(U, V, P(Limits), P(V))),
        ("feed", F(U, V, V, H, U, P(Result), H, P(Progress))),
        ("close", F(None, V)),
    ]


def stream(lib, stack, plan, limits, dep, path, batch_size):
    require(1 <= batch_size <= BATCH_MAX, f"batch size must be 1..{BATCH_MAX}")
    api = Stream.query(lib)
    handle = V()
    status = api.open(plan, c.byref(limits), c.byref(handle))
    require(status == 0, f"ABI 5 status {status}")
    stack.callback(api.close, handle)
    return feed_frames(
        api, handle, path, batch_size, Result, lambda event: describe_result(event, dep)
    )


def feed_frames(api, handle, path, batch_size, event_type, describe):
    require(1 <= batch_size <= BATCH_MAX, f"batch size must be 1..{BATCH_MAX}")
    events = (event_type * batch_size)()
    progress = Progress()
    chunk = bytearray(65536)
    buffer = (c.c_uint8 * len(chunk)).from_buffer(chunk)
    with open(path, "rb", opener=open_input) as source:
        require(stat.S_ISREG(os.fstat(source.fileno()).st_mode), "regular file required")
        while True:
            size = source.readinto(chunk)
            offset = 0
            while True:
                status = api.feed(
                    handle,
                    c.byref(buffer, offset),
                    size - offset,
                    not size,
                    events,
                    batch_size,
                    c.byref(progress),
                )
                offset += progress.consumed
                start = progress.index - progress.produced
                if progress.produced:
                    lines = [
                        json.dumps(dict(index=start + i, **describe(events[i])))
                        for i in range(progress.produced)
                    ]
                    print("\n".join(lines), flush=True)
                if progress.detail:
                    error = (
                        "",
                        "truncated header",
                        "truncated row",
                        "oversized frame",
                    )[progress.detail]
                    raise ValueError(f"{error} {progress.index}")
                require(status != 6, "stream deadline")
                require(status == 0, f"ABI 5 status {status} at row {progress.index}")
                if progress.state == 2:
                    return
                if progress.state == 0:
                    break
                require(
                    progress.state == 1 and progress.produced, "stream made no progress"
                )


class Proof(c.Structure):
    _fields_ = [
        (name, H)
        for name in (
            "fuel_upper",
            "range_loops",
            "slice_loops",
            "record_loops",
            "bounded_loops",
            "reductions",
            "compare_masks",
            "field_sums",
            "max_lane_bytes",
        )
    ]


class Analysis(Extension):
    extension_id, revision, label = 1, 1, "analysis"
    _fields_ = [
        ("analyze", F(U, V, H, P(Proof))),
    ]


class CostNode(c.Structure):
    _fields_ = [(name, H) for name in ("kind", "offset", "count", "cost")]


class Explanation(c.Structure):
    _fields_ = [
        ("proof", Proof),
        ("admission", H),
        ("continuation_bytes", H),
        ("continuation_upper", H),
        ("early_upper", H),
        ("node_count", H),
    ]


class AnalysisV2(Analysis):
    revision = 2
    _fields_ = [
        ("explain", F(U, V, H, P(Explanation), P(CostNode), H)),
        ("approve_proven", F(U, V, P(Approval), P(V))),
    ]


class ScalarRange(c.Structure):
    _fields_ = [(name, H) for name in ("field", "minimum", "maximum")]


class Context(c.Structure):
    _fields_ = [("node", CostNode), ("field", H), ("depth", H), ("calls", H * 128)]


class Report(c.Structure):
    _fields_ = [("summary", Explanation), ("specializations", H), ("fallbacks", H)]


class AnalysisV3(AnalysisV2):
    revision = 3
    _fields_ = [
        ("analyze_ranges", F(U, V, H, P(ScalarRange), H, P(Report), P(Context), H)),
        ("approve_ranges", F(U, V, P(Approval), P(ScalarRange), H, P(V))),
    ]


def scalar_ranges(obj, dep):
    require(
        isinstance(obj, dict) and 0 < len(obj) <= len(dep["inputs"]),
        "expected scalar ranges",
    )
    indices = {f["name"]: i for i, f in enumerate(dep["inputs"])}
    ranges = (ScalarRange * len(obj))()
    for j, (key, pair) in enumerate(obj.items()):
        require(key in indices, "unknown range field")
        i = indices[key]
        kind = dep["inputs"][i]["type"]
        require(kind != "bytes", "bytes needs --input-bytes")
        fields(pair, "min", "max")
        lo, hi = pair["min"], pair["max"]
        left = int.from_bytes(pack(lo, kind), "little")
        right = int.from_bytes(pack(hi, kind), "little")
        require(lo <= hi, "reversed range")
        ranges[j] = ScalarRange(i, left, right)
    return ranges


def explain(result, nodes, report, path, dep):
    details = result.summary
    src = read(path.parent / dep["project"]["source"])
    require(
        program_digest(src) == dep["program_digest"], "source changed during analysis"
    )
    kinds = ("", "range", "bytes", "records", "while_checks", "reduction_bytes", "call")
    reasons = {OVER_BUDGET: "FUEL_LIMIT_EXCEEDED", UNKNOWN_BOUND: "UNPROVEN_RANGE"}

    def bound(value):
        return None if value in reasons else value

    entries = []
    for context in nodes[: details.node_count]:
        node = context.node
        field = dep["inputs"][context.field - 1]["name"] if context.field else None
        calls = [
            {"offset": off, "line": src.count(b"\n", 0, off) + 1}
            for off in context.calls[: context.depth]
        ]
        entries.append(
            {
                "kind": kinds[node.kind],
                "parameter": field,
                "call_path": calls,
                "offset": node.offset,
                "line": src.count(b"\n", 0, node.offset) + 1,
                "count": bound(node.count) if node.kind <= 4 else node.count,
                "local_upper": bound(node.cost),
                "reason": reasons.get(node.cost),
            }
        )
    roots = [
        e
        for e in entries
        if e["kind"] == "range"
        and e["reason"] == "UNPROVEN_RANGE"
        and e["count"] is None
    ]
    if details.proof.fuel_upper == UNKNOWN_BOUND:
        advice = "Use a guard before the call or approve a finite scalar range."
        if result.fallbacks:
            advice = "Specialization limit reached. Bound loops inside the helper."
        elif not roots or not roots[0]["parameter"]:
            advice = "Bound the loop end locally with min or a literal limit."
    elif details.proof.fuel_upper == OVER_BUDGET:
        advice = "Reduce the loop or input ceiling to fit the Fuel limit."
    else:
        advice = None
    # A representative expensive call chain. Each PC retains the most
    # expensive observed context, so never sum overlapping local costs.
    path = []
    while True:
        candidates = [e for e in entries if e["call_path"] == path and e["local_upper"]]
        hot = max(candidates, key=lambda e: e["local_upper"], default=None)
        if hot is None:
            break
        path.append({"line": hot["line"], "offset": hot["offset"]})
        if hot["kind"] != "call":
            break
    largest = max(entries, key=lambda e: e["local_upper"] or 0, default=None)
    return {
        "specializations": result.specializations,
        "fallbacks": result.fallbacks,
        "unbounded_ranges": roots,
        "suggestion": advice,
        "largest_node": largest if largest and largest["local_upper"] else None,
        "cost_path": path,
        "admission_upper": details.admission,
        "continuation_bytes": details.continuation_bytes,
        "continuation_upper": bound(details.continuation_upper),
        "early_upper": bound(details.early_upper) if details.early_upper else None,
        "recommended_fuel": report["fuel_upper"],
        "reason": reasons.get(details.proof.fuel_upper),
        "nodes": entries,
    }


def analyze(lib, im, d, n, ranges=None, *, explain_for=None):
    if n is None:
        n = (
            CAPS["input_bytes"]
            if d.count and d.fields[0].type == TYPE_INFO["bytes"]["id"]
            else CELL_BYTES * d.count
        )
    require(0 <= n <= CAPS["input_bytes"], "invalid input size")
    result = None
    nodes = None
    if ranges is None and explain_for is None:
        proof = Proof()
        require(
            Analysis.query(lib).analyze(im, n, c.byref(proof)) == 0,
            "input size mismatch",
        )
    else:
        result = Report()
        if explain_for is not None:
            nodes = (Context * d.instructions)()
        require(
            AnalysisV3.query(lib).analyze_ranges(
                im,
                n,
                ranges,
                len(ranges) if ranges is not None else 0,
                c.byref(result),
                nodes,
                d.instructions if nodes is not None else 0,
            )
            == 0,
            "invalid range or input size"
            if ranges is not None
            else "input size mismatch",
        )
        proof = result.summary.proof
    report = {field[0]: getattr(proof, field[0]) for field in Proof._fields_}
    status = {OVER_BUDGET: "over_budget", UNKNOWN_BOUND: "unknown"}
    report["status"] = status.get(proof.fuel_upper, "bounded")
    if proof.fuel_upper in status:
        report["fuel_upper"] = None
    report["input_bytes"] = n
    if explain_for is not None:
        report["explanation"] = explain(result, nodes, report, *explain_for)
    return report


def publish(folder, files):
    folder.mkdir()
    created = []
    try:
        for name, content in files.items():
            path = folder / name
            with path.open("xb") as f:
                created.append(path)
                f.write(
                    content
                    if isinstance(content, bytes)
                    else (json.dumps(content, indent=2) + "\n").encode()
                )
    except (OSError, KeyboardInterrupt) as original:
        failures = []
        for path in created:
            try:
                path.unlink(missing_ok=True)
            except OSError as exc:
                failures.append(str(exc))
        try:
            folder.rmdir()
        except OSError as exc:
            failures.append(str(exc))
        if failures:
            detail = " | ".join(failures)
            if isinstance(original, KeyboardInterrupt):
                raise KeyboardInterrupt(f"incomplete rollback: {detail}") from original
            raise OSError(f"{original} (incomplete rollback: {detail})") from original
        raise


def init_project(api, folder, template):
    name = folder.name
    require(
        re.fullmatch("[A-Za-z_][A-Za-z0-9_]{0,63}", name), "expected a rule identifier"
    )
    if template is None and name in ("shipping", "checkout", "ledger"):
        template = name
    if template:
        src = read(ROOT / "examples" / (template + ".brc"))
    else:
        src = f"rule {name}(x: i32): i32 {{\n    return x\n}}\n".encode()
    require(probe(api, src) is None, "invalid rule name or template")
    project = {"schema": "brownie.project/4", "source": name + ".brc", "requires": []}
    publish(folder, {name + ".brc": src, "project.json": project})
    return {"project": str(folder / "project.json"), "template": template or "identity"}


def preparation_limits(d, report, requested, deadline, *, require_proof=False, draft=False):
    require(report["input_bytes"] > 0 or not d.count, "expected positive input limit")
    upper = report["fuel_upper"]
    fuel = upper if requested is None else requested
    fits = None if upper is None else fuel >= upper
    if report["status"] == "over_budget":
        fits = False
    if require_proof:
        require(fits is True, "proof does not fit fuel budget")
    if draft:
        require(fuel is not None, "unproven budget: supply --fuel for review")
    require(
        (fuel is None or 1 <= fuel <= CAPS["fuel"])
        and 1 <= deadline <= CAPS["deadline_ms"],
        "invalid limits",
    )
    return fuel, fits


def limit_options(arg):
    if arg.lstrip().startswith("{"):
        require(len(arg.encode()) <= SOURCE_MAX, "input too large")
        options = json.loads(arg, object_pairs_hook=unique)
    else:
        options = load(Path(arg))
    require(
        options.keys() <= {"input_bytes", "ranges", "fuel", "deadline_ms"},
        "unexpected limit field",
    )
    for key, value in options.items():
        require(type(value) is (dict if key == "ranges" else int), f"invalid {key}")
    return options


def limit_case(lib, im, d, dep, args, options):
    constraints = options.get("ranges")
    ranges = scalar_ranges(constraints, dep) if constraints is not None else None
    report = analyze(
        lib, im, d, options.get("input_bytes"), ranges, explain_for=(args.project, dep)
    )
    deadline = options.get("deadline_ms", 1000)
    fuel, fits = preparation_limits(d, report, options.get("fuel"), deadline)
    upper = report["fuel_upper"]
    explanation = report["explanation"]
    # A fallback or multiple unresolved loops cannot identify one cause.
    roots = explanation["unbounded_ranges"]
    location = None
    if (
        report["status"] == "unknown"
        and len(roots) == 1
        and not explanation["fallbacks"]
    ):
        location = roots[0]
    reason = explanation["reason"]
    if upper is not None and not fits:
        reason = "REQUESTED_FUEL_TOO_LOW"
    case = {
        "input_bytes": report["input_bytes"],
        "ranges": constraints or {},
        "deadline_ms": deadline,
        "requested_fuel": options.get("fuel"),
        "effective_fuel": fuel,
        "status": report["status"],
        "fuel_upper": upper,
        "fits_fuel": fits,
        "first_limit": reason,
        "location": location,
        "fallbacks": explanation["fallbacks"],
    }
    if args.explain:
        case["explanation"] = explanation
    return case


def compare_limits(lib, im, d, dep, args):
    require(
        args.input_bytes is None and args.ranges is None,
        "set input_bytes and ranges inside the comparison options",
    )
    cases = []
    for side, arg in zip(("before", "after"), args.compare_limits, strict=True):
        try:
            cases.append(limit_case(lib, im, d, dep, args, limit_options(arg)))
        except (ValueError, OverflowError, OSError, RecursionError) as exc:
            raise ValueError(f"{side}: {exc}") from exc
    before, after = cases
    old, new = before["ranges"], after["ranges"]
    a, b = before["fuel_upper"], after["fuel_upper"]
    return {
        "schema": "brownie.limit-comparison/1",
        "rule": dep["rule"],
        "program_digest": dep["program_digest"],
        "cost_model": dep["cost_model"],
        "before": before,
        "after": after,
        "input_bytes_delta": after["input_bytes"] - before["input_bytes"],
        "range_changes": {
            name: {"before": old.get(name), "after": new.get(name)}
            for name in sorted(old.keys() | new.keys())
            if old.get(name) != new.get(name)
        },
        "fuel_upper_delta": b - a if a is not None and b is not None else None,
    }


def prepare(lib, im, d, dep, args):
    constraints = load(args.ranges) if args.ranges else None
    ranges = scalar_ranges(constraints, dep) if args.ranges else None
    report = analyze(lib, im, d, args.input_bytes, ranges)
    n = report["input_bytes"]
    fuel, _ = preparation_limits(
        d, report, args.fuel, args.deadline_ms,
        require_proof=args.require_proof or ranges is not None, draft=True,
    )
    require(1 <= args.generation < 2**64, "invalid generation")
    run = {
        "schema": "brownie.run/4",
        "deployment_digest": identity(dep),
        "generation": args.generation,
        "limits": {"fuel": fuel, "deadline_ms": args.deadline_ms, "input_bytes": n},
    }
    policy = dict(run, schema="brownie.policy/4", capabilities=[])
    if args.ranges:
        policy.update(schema="brownie.policy/5", ranges=constraints)
    project = dep["project"]
    name = project["source"]
    src = read(args.project.parent / name)
    require(
        program_digest(src) == dep["program_digest"],
        "source changed during preparation",
    )
    dest = args.output or args.project.with_suffix(".prepared")
    # A draft is deliberately not a valid policy/4 document.
    publish(
        dest,
        {
            name: src,
            "project.json": project,
            "deployment.json": dep,
            "run.json": run,
            "policy.draft.json": {"review_required": True, "policy": policy},
        },
    )
    return {
        "directory": str(dest),
        "deployment_digest": identity(dep),
        "review_required": True,
        "analysis": report,
    }


class StaleDeployment(ValueError):
    def __init__(self, stored, current):
        self.stored = identity(stored)
        self.current = identity(current)
        super().__init__("stale deployment")


def worker_preflight(meta, target, interface):
    issues = []

    def issue(code, path, actual, limit, fix):
        issues.append(
            {"code": code, "path": path, "actual": actual, "limit": limit, "fix": fix}
        )

    versions = [f"brownie.policy/{v}" for v in target["policy"]]
    if meta["policy_schema"] not in versions:
        issue(
            "policy_version",
            "$.policy.schema",
            meta["policy_schema"],
            versions,
            "Use a target supporting this policy. Preserve range constraints.",
        )
    for field in meta["inputs"]:
        if field["name"] in meta["ranges"] and field["type"] not in target["range_types"]:
            issue(
                "range_type",
                "$.policy.ranges." + field["name"],
                field["type"],
                target["range_types"],
                "Choose a target supporting this range type. Keep the reviewed constraints.",
            )
    scalars = interface["scalars"]
    if meta["output"] not in scalars:
        issue(
            "output_type",
            "$.deployment.output",
            meta["output"],
            scalars,
            "Choose a supported return type and prepare again.",
        )
    inputs = meta["inputs"]
    if len(inputs) > interface["parameters"]:
        issue(
            "parameter_count",
            "$.deployment.inputs",
            len(inputs),
            interface["parameters"],
            "Reduce the signature and prepare again.",
        )
    for index, field in enumerate(inputs):
        if field["type"] not in scalars and not (
            len(inputs) == 1 and field["type"] == "bytes"
        ):
            issue(
                "input_type",
                f"$.deployment.inputs[{index}].type",
                field["type"],
                scalars,
                "Use supported scalar types or one exclusive bytes input.",
            )
    generation = meta["generation"]
    ceiling = {"safe-integer": 2**53 - 1, "u64": 2**64 - 1}[target["generation"]]
    for name, limits in (
        ("policy", meta["approval_limits"]),
        ("run", meta["run_limits"]),
    ):
        if generation > ceiling:
            issue(
                "generation",
                f"$.{name}.generation",
                str(generation),
                str(ceiling),
                "Obtain a new reviewed generation without rounding or reusing IDs.",
            )
        if (
            inputs
            and inputs[0]["type"] == "bytes"
            and limits["input_bytes"] > interface["bytes_capacity"]
        ):
            issue(
                "input_bytes",
                f"$.{name}.limits.input_bytes",
                limits["input_bytes"],
                interface["bytes_capacity"],
                "Prepare with a smaller byte limit and review both grants.",
            )
    upper = meta["fuel_upper"]
    fuel = meta["run_limits"]["fuel"]
    if upper is None:
        issue(
            "fuel_" + meta["proof_status"],
            "$.run.limits.fuel",
            fuel,
            None,
            "Bound the work and re-run analyze --explain before preparation.",
        )
    elif fuel < upper:
        issue(
            "fuel_too_low",
            "$.run.limits.fuel",
            fuel,
            upper,
            "Review a run budget at least as large as the proven upper bound.",
        )
    incompatible = any(i["code"] != "fuel_unknown" for i in issues)
    if not meta["reviewed"]:
        issue(
            "draft",
            "$.policy",
            "policy.draft.json",
            "policy.json",
            "Have the host review the policy independently before deployment.",
        )
    if incompatible:
        status = "incompatible"
    elif upper is None:
        status = "unproven"
    elif not meta["reviewed"]:
        status = "draft"
    else:
        status = "platform_check_required"
    return {
        "status": status,
        "program_digest": meta["program_digest"],
        "deployment_digest": meta["deployment_digest"],
        "reviewed": meta["reviewed"],
        "proof_status": meta["proof_status"],
        "fuel_upper": upper,
        "diagnostics": issues,
    }


def preflight(lib, api, stack, args):
    spec = load(ROOT / "spec/targets.json")
    require(spec["schema"] == "brownie.targets/1", "unknown target contract")
    target = spec["targets"][args.target]
    if args.snapshot is not None:
        document, _, _ = replay_runtime(lib, api, stack)
        from worker_snapshot import emit_worker, inspect_snapshot

        def resolve(key):
            folder = args.project / key
            require(not folder.is_symlink(), "expected prepared directory")
            meta, _, _ = prepared(lib, api, stack, folder, False, False)
            check = worker_preflight(meta, target, spec["interfaces"][target["interface"]])
            return meta, check

        report = inspect_snapshot(
            document(args.snapshot), spec, resolve, CONTRACT["input"]["scalar_cell_bytes"],
            forecast=args.forecast_fuel,
        )
        if args.emit_worker is not None and report["compatible"]:
            emit_worker(report, args.emit_worker)
        return report
    require(not args.forecast_fuel, "--forecast-fuel requires --snapshot")
    require(args.emit_worker is None, "--emit-worker requires --snapshot")
    try:
        meta, _, _ = prepared(lib, api, stack, args.project, False, False)
    except StaleDeployment as exc:
        result = {
            "status": "stale",
            "diagnostics": [
                {
                    "code": "stale_deployment",
                    "path": "$.deployment",
                    "actual": exc.stored,
                    "limit": exc.current,
                    "fix": "Prepare the current source again and request a new review.",
                }
            ],
        }
    else:
        result = worker_preflight(meta, target, spec["interfaces"][target["interface"]])
    return dict(
        schema="brownie.preflight/1",
        target=args.target,
        authorized=False,
        compatible=result["status"] == "platform_check_required",
        **result,
    )


def prepared(lib, api, stack, folder, execute_rules, strict, *, approval_proof=False):
    im, d, dep = compile_rule(api, stack, folder / "project.json")
    stored = load(folder / "deployment.json")
    if stored != dep:
        raise StaleDeployment(stored, dep)
    run = load(folder / "run.json")
    try:
        policy = load(folder / "policy.json")
        reviewed = True
    except FileNotFoundError:
        require(not execute_rules, f"reviewed policy.json required in {folder}")
        draft = load(folder / "policy.draft.json")
        fields(draft, "review_required", "policy")
        require(draft["review_required"] is True, "invalid draft")
        policy = draft["policy"]
        reviewed = False
    validate_policy(d, dep, policy, run)
    ranges = scalar_ranges(policy["ranges"], dep) if "ranges" in policy else None
    bound = policy if approval_proof else run
    proof = analyze(lib, im, d, bound["limits"]["input_bytes"], ranges)
    summary = {
        "program_digest": dep["program_digest"],
        "deployment_digest": identity(dep),
        "rule": dep["rule"],
        "inputs": dep["inputs"],
        "output": dep["output"],
        "layouts": describe_layouts(lib, im),
        "cost_model": dep["cost_model"],
        "fuel_upper": proof["fuel_upper"],
        "proof_status": proof["status"],
        "policy_schema": policy["schema"],
        "reviewed": reviewed,
        "generation": policy["generation"],
        "approval_limits": policy["limits"],
        "run_limits": run["limits"],
        "ranges": policy.get("ranges", {}),
    }
    if not execute_rules:
        return summary, im, None
    plan, limits = issue_plan(
        api, stack, im, d, dep, policy, run, lib if strict else None, lib
    )
    return summary, im, (plan, limits, dep)


def compare_prepared(lib, api, stack, args):
    run = args.command == "compare"
    strict = run and args.require_proof
    old, old_image, left = prepared(lib, api, stack, args.old, run, strict)
    new, new_image, right = prepared(lib, api, stack, args.new, run, strict)
    changes = {
        key: {"old": old[key], "new": new[key]}
        for key in old
        # JSON distinguishes Boolean range endpoints from integer 0 and 1.
        if json.dumps(old[key], sort_keys=True) != json.dumps(new[key], sort_keys=True)
    }
    compatible = not ({"inputs", "output"} & changes.keys())
    report = {
        "same_interface": compatible,
        "same_layouts": "layouts" not in changes,
        "changes": changes,
    }
    if args.strict_contract:
        flags = U()
        status = Compatibility.query(lib).compare(old_image, new_image, c.byref(flags))
        require(status == 0, f"contract comparison failed: ABI 5 status {status}")
        report["contract"] = {
            "compatible": flags.value == 0,
            "reasons": [
                name
                for bit, name in ((1, "inputs"), (2, "output"), (4, "layouts"))
                if flags.value & bit
            ],
            "policy_changes": [
                key
                for key in ("policy_schema", "approval_limits", "run_limits", "ranges")
                if key in changes
            ],
        }
    if left is None or right is None:
        return report

    encode = comparison_encoder(old["inputs"], new["inputs"])
    if args.corpus is not None:
        report["corpus"] = compare_corpus(api, left, right, args, encode)
        return report
    require(args.format is None and args.max_differences is None, "expected --corpus")
    if encode is None:
        payload = read(args.input, CAPS["input_bytes"])
        rows = (payload, payload)
    else:
        rows = encode(load(args.input))
    compare = row_comparator(api, left, right)
    _, _, detail = compare(rows, include_match=True)
    report.update(detail)
    return report


def comparison_encoder(old_inputs, new_inputs):
    """Validate both signatures and prepare scalar encoding, or None for raw bytes."""
    if old_inputs and old_inputs[0]["type"] == "bytes":
        require(
            new_inputs and new_inputs[0]["type"] == "bytes", "incompatible input types"
        )
        return None

    old = {f["name"]: f["type"] for f in old_inputs}
    new = {f["name"]: f["type"] for f in new_inputs}
    require(old == new, "incompatible input fields")
    names = tuple(old)
    order = [names.index(name) for name in new] if names != tuple(new) else None
    expected = f"expected fields {names}"

    def encode(values):
        require(type(values) is dict and values.keys() == old.keys(), expected)
        cells = [pack(values[name], kind) for name, kind in old.items()]
        old_row = b"".join(cells)
        new_row = old_row if order is None else b"".join(cells[i] for i in order)
        return old_row, new_row

    return encode


def row_comparator(api, left, right):
    execute_row = api.execute
    old_plan, old_limits, old_dep = left
    new_plan, new_limits, new_dep = right
    same_type = old_dep["output"] == new_dep["output"]
    a, b = Result(), Result()
    old_out, new_out = c.byref(a), c.byref(b)
    old_cap, new_cap = c.byref(old_limits), c.byref(new_limits)

    def describe(status, event, dep):
        return {"status": status} if status else {"status": 0, **describe_result(event, dep)}

    def compare(rows, *, sample=True, include_match=False):
        x, y = rows
        first = execute_row(old_plan, old_cap, x, len(x), old_out)
        second = execute_row(new_plan, new_cap, y, len(y), new_out)
        # A rejected execution leaves its reusable result buffer untouched.
        same = delta = None
        if not first and not second:
            same = (
                same_type
                and a.outcome == b.outcome
                and a.error == b.error
                and a.reason == b.reason
                and (a.outcome != 0 or a.value == b.value)
            )
            delta = b.fuel - a.fuel
        detail = None
        if sample and (include_match or not same):
            detail = {
                "old": describe(first, a, old_dep),
                "new": describe(second, b, new_dep),
                "same_result": same,
                "fuel_delta": delta,
            }
        return same, delta, detail

    return compare


def corpus_rows(source, encode):
    if encode is None:
        while header := source.read(4):
            if len(header) != 4:
                yield None, "short_header"
                return
            size = int.from_bytes(header, "little")
            if size > CAPS["input_bytes"]:
                yield None, "oversized_frame"
                return
            payload = source.read(size)
            if len(payload) != size:
                yield None, "short_payload"
                return
            yield (payload, payload), None
        return

    decoder = json.JSONDecoder(object_pairs_hook=unique)
    while line := source.readline(SOURCE_MAX + 2):
        if len(line.removesuffix(b"\n").removesuffix(b"\r")) > SOURCE_MAX:
            while line and not line.endswith(b"\n"):
                line = source.readline(SOURCE_MAX)
            yield None, "oversized_line"
            continue
        try:
            rows = encode(decoder.decode(line.decode()))
        except (ValueError, OverflowError, RecursionError):
            yield None, "invalid_row"
            continue
        yield rows, None


def compare_corpus(api, left, right, args, encode):
    expected = "framed" if encode is None else "jsonl"
    require(args.format == expected, f"expected --format {expected}")
    limit = 10 if args.max_differences is None else args.max_differences
    require(0 <= limit <= 1000, "max differences must be 0..1000")
    counts = {"matched": 0, "different": 0, "incomparable": 0, "invalid": 0}
    samples = []
    delta = 0
    with open(args.corpus, "rb", opener=open_input) as source:
        require(stat.S_ISREG(os.fstat(source.fileno()).st_mode), "expected regular file")
        compare = row_comparator(api, left, right)
        records = corpus_rows(source, encode)
        for index, (rows, error) in enumerate(records, 1):
            if error:
                kind = "invalid"
                detail = {"error": error}
            else:
                same, fuel, detail = compare(rows, sample=len(samples) < limit)
                if same is None:
                    kind = "incomparable"
                else:
                    delta += fuel
                    kind = "matched" if same else "different"
            counts[kind] += 1
            if kind != "matched" and len(samples) < limit:
                samples.append({"row": index, "kind": kind, **detail})
    total = sum(counts.values())
    complete = total > 0 and not counts["invalid"] and not counts["incomparable"]
    return {
        "schema": "brownie.comparison/1",
        "format": expected,
        "rows": total,
        **counts,
        "complete": complete,
        "same_result": not counts["different"] if complete else None,
        "fuel_delta": delta if counts["matched"] + counts["different"] else None,
        "samples": samples,
    }


def replay_runtime(lib, api, stack):
    sys.dont_write_bytecode = True

    def document(path):
        obj = json.loads(read(path, 8 * 1024 * 1024).decode(), object_pairs_hook=unique)
        require(type(obj) is dict, "expected tick JSON object")
        return obj

    def resolve(folder):
        require(not folder.is_symlink(), "expected prepared directory")
        meta, _, job = prepared(lib, api, stack, folder, True, True, approval_proof=True)
        require(meta["fuel_upper"] is not None, "tick requires a proven bound")
        meta["generation"] = str(meta["generation"])
        return meta, job

    def run(job, cap, row):
        plan, limits, dep = job
        if dep["inputs"] and dep["inputs"][0]["type"] == "bytes":
            fields(row, "hex")
            require(type(row["hex"]) is str and len(row["hex"]) <= CAPS["input_bytes"] * 2
                    and len(row["hex"]) % 2 == 0 and re.fullmatch(r"[0-9A-Fa-f]*", row["hex"]), "expected hex bytes")
            data = bytes.fromhex(row["hex"])
        else:
            data = scalar_row(dep["inputs"], row)
        grant = Limits(cap, limits.deadline_ms, limits.input_bytes)
        result = Result()
        status = api.execute(plan, c.byref(grant), data, len(data), c.byref(result))
        return status, None if status else describe_result(result, dep)

    return document, resolve, run


def replay_command(lib, api, stack, args):
    document, resolve, run = replay_runtime(lib, api, stack)
    import tick_replay

    if getattr(args, "suite", False):
        import tick_suite

        return tick_suite.report(args, ROOT, document, read, member, identity, BATCH_MAX)
    require(not getattr(args, "active_sdk", None) and not getattr(args, "candidate_sdk", None),
            "SDK selection requires --suite")
    return tick_replay.process(args, document, resolve, run, identity, BATCH_MAX)


def invoke(lib, api, stack, args):
    if args.command == "preflight":
        return preflight(lib, api, stack, args)
    if args.command in ("tick-record", "tick-replay"):
        return replay_command(lib, api, stack, args)
    if args.command in ("diff", "compare"):
        return compare_prepared(lib, api, stack, args)
    if args.command == "init":
        return init_project(api, args.project, args.template)
    if args.command == "explain":
        code = str(args.project)
        table = catalog()
        require(code in table, "unknown diagnostic code")
        return dict(code=code, **table[code])
    if args.command in ("fix", "fmt"):
        return edit_source(api, args.project, args.command)
    if args.command == "migrate":
        return migrate(api, args.project)
    if args.command == "pipeline":
        manifest = load(args.project)
        fields(manifest, "schema", "stages")
        stages = manifest["stages"]
        require(
            manifest["schema"] == "brownie.pipeline/2"
            and type(stages) is list
            and 2 <= len(stages) <= 8,
            "expected 2..8 stages",
        )
        jobs = []
        for stage in stages:
            fields(stage, "project", "deployment", "policy", "run")
            files = {
                k: member(args.project.parent, v, "json") for k, v in stage.items()
            }
            im, d, dep = compile_rule(api, stack, files["project"])
            plan, limits = authorize(
                api,
                stack,
                im,
                d,
                dep,
                files["deployment"],
                files["policy"],
                files["run"],
                lib if args.require_proof else None,
                lib=lib,
            )
            jobs.append((plan, limits, dep))
        require(args.stream or args.batch_size is None, "--batch-size requires --stream")
        batch_size = 1 if args.stream and args.batch_size is None else args.batch_size
        return pipeline(lib, stack, jobs, args.input, batch_size)
    im, d, dep = compile_rule(api, stack, args.project)
    if args.command == "prepare":
        return prepare(lib, im, d, dep, args)
    if args.command == "analyze":
        if args.compare_limits:
            return compare_limits(lib, im, d, dep, args)
        ranges = scalar_ranges(load(args.ranges), dep) if args.ranges else None
        report = analyze(
            lib,
            im,
            d,
            args.input_bytes,
            ranges,
            explain_for=(args.project, dep) if args.explain else None,
        )
        details = report.pop("explanation", None)
        report["rule"] = dep["rule"]
        if details is not None:
            report["explanation"] = details
        return report
    if args.command == "inspect":
        if args.layouts:
            return {
                "deployment_digest": identity(dep),
                "layouts": describe_layouts(lib, im),
            }
        return dep
    if args.command == "check":
        return {
            "rule": dep["rule"],
            "deployment_digest": identity(dep),
            "instructions": d.instructions,
            "functions": d.functions,
            "inputs": dep["inputs"],
            "output": dep["output"],
        }
    plan, limits = authorize(
        api,
        stack,
        im,
        d,
        dep,
        args.deployment,
        args.policy,
        args.run,
        lib if args.require_proof else None,
        lib=lib,
    )
    if args.command == "stream":
        return stream(lib, stack, plan, limits, dep, args.input, args.batch_size)
    return execute(
        api, plan, limits, dep, input_data(dep, args.input, limits.input_bytes)
    )


class CheckedOutput(io.FileIO):
    """TextIOWrapper assumes raw writes consume the entire buffer."""

    def write(self, data):
        pending = memoryview(data)
        while pending:
            written = super().write(pending)
            if not written:
                print("brownie: error: stdout would block", file=sys.stderr)
                raise SystemExit(2)
            pending = pending[written:]
        return len(data)


def open_sdk(root):
    lib = c.CDLL(str(root / "lib/libbrownie.so.5"))
    api = Api()
    lib.bc_get_api_v5.argtypes = [U, H, P(Api)]
    require(
        lib.bc_get_api_v5(5, c.sizeof(api), c.byref(api)) == 0
        and api.revision == 5
        and api.size == c.sizeof(api),
        "ABI 5 required",
    )
    return lib, api


def main():
    if isinstance(getattr(sys.stdout, "buffer", None), io.FileIO):
        out = sys.stdout
        sys.stdout = io.TextIOWrapper(
            CheckedOutput(out.fileno(), "wb", closefd=False),
            encoding=out.encoding,
            errors=out.errors,
            line_buffering=bool(out.line_buffering),
            write_through=True,
        )
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("preflight", help="check a prepared directory without approval")
    check.add_argument("project", metavar="PREPARED", type=Path)
    check.add_argument("--target", choices=["typed-worker"], required=True)
    check.add_argument("--snapshot", type=Path, help="check a Worker request against PREPARED/<key>")
    check.add_argument("--forecast-fuel", action="store_true",
                       help="estimate shared Fuel from proven step bounds without execution")
    check.add_argument("--emit-worker", type=Path, metavar="PATH.mjs",
                       help="generate Worker input builders and .d.mts for a compatible snapshot")
    check.add_argument("--json", action="store_true")
    for action in ("tick-record", "tick-replay"):
        tick = commands.add_parser(action, help="record or compare a selected offline tick")
        tick.add_argument("case", type=Path)
        tick.add_argument("active", type=Path)
        tick.add_argument("--inputs", type=Path)
        if action == "tick-record":
            tick.add_argument("--observed", type=Path)
            tick.add_argument("--bindings", type=Path, help="check Worker plan identities with --observed")
        else:
            tick.add_argument("candidate", type=Path)
            tick.add_argument("--suite", action="store_true", help="evaluate an offline tick suite")
            tick.add_argument("--active-sdk", type=Path, help="trusted SDK prefix or bundle")
            tick.add_argument("--candidate-sdk", type=Path, help="compare SDK engines with fixed rules")
            tick.add_argument("--trace", action="store_true",
                              help="compare offline events through the first stop on either path")
            tick.add_argument("--show-values", action="store_true",
                              help="include sensitive output values with --trace")
    for action in ("diff", "compare"):
        pair = commands.add_parser(action)
        pair.add_argument("old", type=Path)
        pair.add_argument("new", type=Path)
        pair.add_argument(
            "--strict-contract",
            action="store_true",
            help="report strict route compatibility separately from policy changes",
        )
        if action == "compare":
            source = pair.add_mutually_exclusive_group(required=True)
            source.add_argument("--input", type=Path)
            source.add_argument("--corpus", type=Path)
            pair.add_argument("--format", choices=("jsonl", "framed"))
            pair.add_argument("--max-differences", type=int)
            pair.add_argument("--require-proof", action="store_true")
    limits = commands.add_parser("limits", help="show SDK limits and input types")
    limits.add_argument("--json", action="store_true")
    for name in (
        "init",
        "prepare",
        "check",
        "fmt",
        "fix",
        "explain",
        "inspect",
        "analyze",
        "run",
        "pipeline",
        "migrate",
        "stream",
    ):
        cmd = commands.add_parser(name)
        cmd.add_argument("project", type=Path)
        if name == "pipeline":
            cmd.add_argument(
                "--stream", action="store_true", help="read length-prefixed frames"
            )
        if name in ("stream", "pipeline"):
            cmd.add_argument(
                "--batch-size",
                type=int,
                default=1 if name == "stream" else None,
                help=f"rows per call (1..{BATCH_MAX})",
            )
        if name == "inspect":
            cmd.add_argument("--layouts", action="store_true")
        if name == "check":
            cmd.add_argument("--json", action="store_true")
        if name == "init":
            cmd.add_argument("--template", choices=("shipping", "checkout", "ledger"))
        if name == "analyze":
            cmd.add_argument("--explain", action="store_true")
            cmd.add_argument(
                "--compare-limits",
                nargs=2,
                metavar=("BEFORE", "AFTER"),
                help="compare two JSON objects or files (input_bytes, ranges, fuel, deadline_ms)",
            )
        if name in ("prepare", "run", "stream", "pipeline"):
            cmd.add_argument("--require-proof", action="store_true")
        if name == "prepare":
            cmd.add_argument("--output", type=Path)
            cmd.add_argument("--fuel", type=int)
            cmd.add_argument("--generation", type=int, default=1)
            cmd.add_argument("--deadline-ms", type=int, default=1000)
        if name in ("prepare", "analyze"):
            cmd.add_argument("--input-bytes", type=int)
            cmd.add_argument("--ranges", type=Path, help="inclusive scalar ranges JSON")
        if name in ("run", "stream"):
            for key in ("deployment", "policy", "run"):
                cmd.add_argument("--" + key, required=True, type=Path)
        if name in ("pipeline", "run", "stream"):
            cmd.add_argument("--input", required=True, type=Path)
    args = parser.parse_args()
    if args.command == "limits":
        if args.json:
            print(json.dumps(CONTRACT, indent=2))
        else:
            print(
                f"ABI {CONTRACT['abi']} / {CONTRACT['cost_model']} / {CONTRACT['profile']}"
            )
            for section in ("language", "execution", "input"):
                print(section)
                for key, value in CONTRACT[section].items():
                    print(f"  {key} = {value}")
            print(f"batch_rows = {BATCH_MAX}")
            print("types = " + ", ".join(TYPE_INFO))
        return
    try:
        lib, api = open_sdk(ROOT)
        with ExitStack() as stack:
            result = invoke(lib, api, stack, args)
            if getattr(args, "json", False):
                result.setdefault("diagnostics", [])
            if result is not None:
                print(json.dumps(result, indent=2))
                if getattr(args, "suite", False) and not result["eligible"]:
                    raise SystemExit(3)
                if args.command == "preflight" and not result["compatible"]:
                    raise SystemExit(3)
                if getattr(args, "corpus", None) and not result["corpus"]["complete"]:
                    raise SystemExit(3)
    except (OSError, ValueError, RecursionError, OverflowError) as exc:
        if getattr(args, "json", False):
            detail = (
                exc.detail
                if isinstance(exc, Diagnostic)
                else {"code": "E9000", "message": str(exc), "fix": None}
            )
            print(json.dumps({"diagnostics": [detail]}))
            raise SystemExit(2) from exc
        parser.error(str(exc))


if __name__ == "__main__":
    main()
