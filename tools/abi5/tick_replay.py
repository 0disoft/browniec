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


def execute(tick, plans, inputs, run):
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
        status, event = run(job, cap, row)
        if status:
            return stop("deadline" if status == 6 else "host", i, status, unknown=True)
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


def process(args, load, resolve, run, identity, max_rows):
    recording = args.command == "tick-record"
    document = load(args.case)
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
        check(not args.inputs, "choose observed or inputs")
    inputs = None
    if observed is None or not recording:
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
        active = execute(tick, plans, inputs, run)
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
        candidate = execute(tick, candidates, inputs, run)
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
