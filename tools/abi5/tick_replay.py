"""Explicit, offline tick records. No live route or shadow handles."""

import re


def check(ok, message):
    if not ok:
        raise ValueError(message)


def number(n, maximum):
    return type(n) is int and 0 <= n <= maximum


def validate_tick(tick, max_rows):
    check(
        type(tick) is dict
        and tick.keys() == {"schema", "steps", "fuel"}
        and tick["schema"] == "brownie.tick/1",
        "invalid tick",
    )
    fuel = tick["fuel"]
    check(
        type(fuel) is str
        and re.fullmatch(r"0|[1-9][0-9]{0,19}", fuel)
        and int(fuel) < 2**64,
        "invalid tick fuel",
    )
    steps = tick["steps"]
    check(type(steps) is list and 1 <= len(steps) <= max_rows, "invalid step count")
    names = {}
    for index, step in enumerate(steps):
        check(
            type(step) is dict and step.keys() == {"plan", "input", "cap", "previous"},
            "invalid step",
        )
        for key in ("plan", "input"):
            name = step[key]
            check(
                type(name) is str
                and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}", name),
                "invalid reference",
            )
        check(number(step["cap"], 2**32 - 1), "invalid step cap")
        field = step["previous"]
        check(
            field is None
            or (
                index
                and type(field) is str
                and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,63}", field)
            ),
            "invalid dependency",
        )
        names[step["plan"]] = None
    check(len(names) <= 256, "too many plans")
    return names


def validate_observation(obs, tick):
    check(
        type(obs) is dict
        and obs.keys()
        == {
            "stop",
            "index",
            "spent",
            "unknown",
            "committed",
            "error",
            "reason",
            "offset",
            "values",
        },
        "invalid observation",
    )
    n = len(tick["steps"])
    kind = obs["stop"]
    complete = kind == "complete"
    check(
        kind in ("complete", "fail", "trap", "deferred", "host", "deadline")
        and obs["committed"] is complete,
        "invalid stop",
    )
    check(
        number(obs["spent"], int(tick["fuel"]))
        and type(obs["unknown"]) is bool
        and (not obs["unknown"] or kind in ("host", "deadline")),
        "invalid fuel accounting",
    )
    check(
        (kind == "deadline" and obs["index"] is None)
        or (number(obs["index"], n) and (obs["index"] == n) == complete),
        "invalid stop index",
    )
    check(
        type(obs["values"]) is list
        and len(obs["values"]) == (n if complete else 0)
        and all(
            type(v) is bool
            or (type(v) is str and re.fullmatch(r"0|-?[1-9][0-9]{0,19}", v))
            for v in obs["values"]
        ),
        "invalid published values",
    )
    check(
        number(obs["error"], 2**32 - 1)
        and (obs["error"] == 0) == (kind in ("complete", "deferred")),
        "invalid error",
    )
    if kind == "fail":
        check(
            obs["error"] == 40
            and type(obs["reason"]) is str
            and 1 <= len(obs["reason"]) <= 64,
            "invalid reason",
        )
    else:
        check(obs["reason"] is None, "unexpected reason")
    check(
        number(obs["offset"], 65536)
        if kind in ("fail", "trap")
        else obs["offset"] is None,
        "invalid offset",
    )


def typed_row(meta, row):
    """Decode only declared wide fields. Preserve the original input digest."""
    check(type(row) is dict, "expected input object")
    values = row.copy()
    for field in meta["inputs"]:
        name, kind = field["name"], field["type"]
        value = values.get(name)
        if kind in ("i64", "u64") and type(value) is str:
            from worker_snapshot import decimal

            parsed = decimal(value, kind == "i64")
            check(parsed is not None, "invalid wide tick integer")
            values[name] = parsed
    return values


def validate_bindings(bindings, metadata, identity):
    expected = {}
    for key, meta in metadata.items():
        expected[key] = {
            "generation": meta["generation"],
            "deployment_digest": meta["deployment_digest"],
            "limits": meta["run_limits"],
            "bound": meta["fuel_upper"],
            "ranges": {
                name: {k: str(v) for k, v in bounds.items()}
                for name, bounds in meta["ranges"].items()
            },
        }
    check(identity(bindings) == identity(expected), "Worker approval mismatch")


def execute(tick, plans, inputs, run, trace=None):
    spent = 0
    values = []
    previous = None

    def stop(kind, index, error=0, reason=None, offset=None, unknown=False):
        return {
            "stop": kind,
            "index": index,
            "spent": spent,
            "unknown": unknown,
            "committed": kind == "complete",
            "error": error,
            "reason": reason,
            "offset": offset,
            "values": values if kind == "complete" else [],
        }

    for i, step in enumerate(tick["steps"]):
        meta, job = plans[step["plan"]]
        cap = min(step["cap"], int(tick["fuel"]) - spent, meta["run_limits"]["fuel"])
        if cap < meta["fuel_upper"]:
            return stop("deferred", i)
        row = inputs[step["input"]]
        check(type(row) is dict, "expected input object")
        if step["previous"] is not None:
            row = {**row, step["previous"]: previous}
        status, event = run(job, cap, typed_row(meta, row))
        if status:
            return stop("deadline" if status == 6 else "host", i, status, unknown=True)
        if trace is not None:
            value = event["value"]
            trace.append(
                {
                    "outcome": event["outcome"],
                    "value": value
                    if value is None or type(value) is bool
                    else str(value),
                    "error": event["error"],
                    "reason": event["reason"],
                    "fuel_used": event["fuel_used"],
                    "offset": event["offset"],
                }
            )
        spent += event["fuel_used"]
        if event["outcome"] != "return":
            return stop(
                event["outcome"], i, event["error"], event["reason"], event["offset"]
            )
        previous = event["value"]
        values.append(previous if type(previous) is bool else str(previous))
    return stop("complete", len(values))


def classify(a, b):
    if any(x["stop"] in ("deadline", "host") or x["unknown"] for x in (a, b)):
        return "incomparable"
    if "deferred" in (a["stop"], b["stop"]):
        return "budget_deferred"
    if any(a[k] != b[k] for k in ("stop", "error", "reason")):
        return "outcome_changed"
    if a["index"] != b["index"]:
        return "failure_moved"
    if a["values"] != b["values"]:
        return "value_changed"
    if a["offset"] != b["offset"]:
        return "location_changed"
    return "fuel_only" if a["spent"] != b["spent"] else "equal"


def summary(obs, show_values):
    if show_values:
        return obs
    return {key: value for key, value in obs.items() if key != "values"}


def compare_steps(tick, paths, active, candidate, show_values):
    """Only compare events produced on both paths, including guest stops."""
    left, right = paths
    changes = []
    first = None
    for i, (a, b) in enumerate(zip(left, right)):
        fields = [k for k in a if a[k] != b[k]]
        if not fields:
            continue
        step = tick["steps"][i]
        location = {"index": i, "plan": step["plan"]}
        if first is None:
            first = location
        changes.append(
            {
                **location,
                "previous": step["previous"],
                "fields": fields,
                "active": {k: a[k] for k in fields if show_values or k != "value"},
                "candidate": {k: b[k] for k in fields if show_values or k != "value"},
            }
        )
    end = min(len(left), len(right))
    # A budget or host stop has no guest event. Identify the boundary
    # without fabricating an event or comparing a one-sided suffix.
    if first is None and (
        len(left) != len(right) or active["stop"] != candidate["stop"]
    ):
        first = {"index": end, "plan": tick["steps"][end]["plan"]}
    return {
        "comparable": {"start": 0, "end_exclusive": end},
        "active_events": len(left),
        "candidate_events": len(right),
        "first_difference": first,
        "changes": changes,
        "summary_changes": [
            key
            for key in (
                "stop",
                "index",
                "error",
                "reason",
                "offset",
                "spent",
                "unknown",
                "committed",
            )
            if active[key] != candidate[key]
        ],
    }


def process(args, load, resolve, run, identity, max_rows):
    tracing = getattr(args, "trace", False)
    show_values = getattr(args, "show_values", False)
    check(not show_values or tracing, "--show-values requires --trace")
    paths = ([], []) if tracing else None
    document = load(args.case)
    result = process_case(args, document, load, resolve, run, identity, max_rows, paths)
    if not tracing:
        return result

    active, candidate = result.get("active"), result.get("candidate")
    trace = {
        "schema": "brownie.tick-trace/1",
        "source": "offline_replay",
        "values_included": show_values,
        "comparable": None,
        "first_difference": None,
        "changes": [],
        "summary_changes": [],
    }
    if active is not None and candidate is not None:
        trace.update(
            compare_steps(document["tick"], paths, active, candidate, show_values)
        )
    # v1 does not say whether the observation came from a live host or
    # an offline recording. Never attribute reconstructed steps to it.
    result["observed"] = summary(document["observed"], show_values)
    for key in ("active", "candidate"):
        if key in result:
            result[key] = summary(result[key], show_values)
    result["trace"] = trace
    return result


def process_case(args, document, load, resolve, run, identity, max_rows, paths):
    recording = args.command == "tick-record"
    if not recording:
        check(
            document.keys() == {"schema", "tick", "plans", "observed", "input_digest"}
            and document["schema"] == "brownie.tick-replay/1",
            "invalid replay file",
        )
    tick = document if recording else document["tick"]
    names = validate_tick(tick, max_rows)
    observed = None
    if not recording:
        observed = document["observed"]
        validate_observation(observed, tick)
        if observed["stop"] == "deadline":
            return {
                "classification": "observed_deadline",
                "reproduced": False,
                "observed": observed,
            }
    elif args.observed:
        observed = load(args.observed)
        validate_observation(observed, tick)
    if recording and getattr(args, "bindings", None):
        check(observed is not None, "--bindings requires --observed")
    inputs = None
    if observed is None or not recording or args.inputs:
        if args.inputs and args.inputs.exists():
            inputs = load(args.inputs)
        if inputs is None or any(s["input"] not in inputs for s in tick["steps"]):
            check(not recording, "explicit inputs or an observation required")
            return {"classification": "missing_input", "reproduced": False}
        inputs = {s["input"]: inputs[s["input"]] for s in tick["steps"]}
        if not recording and document["input_digest"] not in (None, identity(inputs)):
            return {"classification": "input_changed", "reproduced": False}
    reproduced = False
    try:
        plans = {key: resolve(args.active / key) for key in names}
        metadata = {key: pair[0] for key, pair in plans.items()}
        if recording:
            if getattr(args, "bindings", None):
                validate_bindings(load(args.bindings), metadata, identity)
            if observed is not None and inputs is not None:
                for step in tick["steps"]:
                    typed_row(metadata[step["plan"]], inputs[step["input"]])
            if observed is None:
                observed = execute(tick, plans, inputs, run)
            validate_observation(observed, tick)
            return {
                "schema": "brownie.tick-replay/1",
                "tick": tick,
                "plans": metadata,
                "observed": observed,
                "input_digest": identity(inputs) if inputs is not None else None,
            }
        if identity(metadata) != identity(document["plans"]):
            return {
                "classification": "incomparable",
                "reason": "active_changed",
                "reproduced": False,
            }
        active = execute(tick, plans, inputs, run, paths[0] if paths else None)
        if active != observed or active["stop"] in ("host", "deadline"):
            return {
                "classification": "incomparable",
                "reason": "active_not_reproduced",
                "reproduced": False,
                "active": active,
            }
        reproduced = True
        candidates = {key: resolve(args.candidate / key) for key in names}
        for key, (meta, _) in candidates.items():
            if any(
                meta[k] != metadata[key][k] for k in ("inputs", "output", "layouts")
            ):
                return {
                    "classification": "incomparable",
                    "reason": "interface_changed",
                    "reproduced": True,
                    "plan": key,
                }
        candidate = execute(tick, candidates, inputs, run, paths[1] if paths else None)
        return {
            "classification": classify(active, candidate),
            "reproduced": True,
            "active": active,
            "candidate": candidate,
            "candidate_plans": {k: v[0] for k, v in candidates.items()},
        }
    except (OSError, ValueError, OverflowError) as exc:
        if recording:
            raise
        return {
            "classification": "incomparable",
            "reason": str(exc),
            "reproduced": reproduced,
        }
