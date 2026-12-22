"""Read-only compatibility checks for ordered typed Worker requests."""

import re


def unsigned(value, maximum):
    return type(value) is int and 0 <= value <= maximum


def decimal(value, signed):
    if not isinstance(value, str) or not re.fullmatch(r"0|-?[1-9][0-9]{0,19}", value):
        return None
    n = int(value)
    low = -(1 << 63) if signed else 0
    return n if low <= n < (1 << (63 if signed else 64)) else None


def check_row(meta, args, limits, interface, cell_bytes, previous=None):
    inputs = meta["inputs"]
    if previous is not None:
        inputs = [field for field in inputs if field["name"] != previous]
    if not isinstance(args, list) or len(args) != len(inputs):
        return "argument_count", 0
    size = limits["header"]
    for field, value in zip(inputs, args, strict=True):
        kind = field["type"]
        if kind == "bytes":
            if not isinstance(value, dict) or value.keys() != {"hex"}:
                return "bytes_format", 0
            text = value["hex"]
            if (
                not isinstance(text, str)
                or len(text) % 2
                or not re.fullmatch("[0-9a-fA-F]*", text)
            ):
                return "bytes_format", 0
            count = len(text) // 2
            if count > min(
                interface["bytes_capacity"], meta["run_limits"]["input_bytes"]
            ):
                return "input_bytes", 0
            return None, size + limits["packet_header"] + count
        if kind in ("i64", "u64"):
            if type(value) in (int, float):
                return "precision" if abs(value) >= 2**53 else "decimal_required", 0
            value = decimal(value, kind == "i64")
            if value is None:
                return "integer_range", 0
        elif kind == "bool":
            if type(value) is not bool:
                return "expected_bool", 0
        elif kind != "i32" or type(value) is not int or not -(2**31) <= value < 2**31:
            return "expected_i32", 0
        bound = meta["ranges"].get(field["name"])
        if bound and not bound["min"] <= value <= bound["max"]:
            return "range_denied", 0
        size += cell_bytes
    return None, size


def forecast_fuel(doc, plans):
    """Assume every prior step returns and consumes its full proven bound."""
    budget = int(doc["tickFuel"])
    total = 0
    local = pressure = None
    for index, step in enumerate(doc["steps"]):
        plan = plans[step["key"]]
        bound = plan["fuel_upper"]
        grant = plan["run_limits"]["fuel"]
        cap = step.get("cap", 2**32 - 1)
        total += bound
        key = step["key"] if doc["mode"] in ("session", "linked") else None
        if local is None and min(cap, grant) < bound:
            local = dict(index=index, key=key, bound=bound, cap=cap, grant=grant,
                         cap_low=cap < bound, grant_low=grant < bound)
        if pressure is None and total > budget:
            pressure = dict(index=index, key=key, bound=bound, prefix_upper=str(total),
                            certain_if_reached=bound > budget)
    return dict(advisory=True, tick_fuel=str(budget), required_upper=str(total),
                first_local_limit=local, first_budget_pressure=pressure)


def inspect_snapshot(doc, spec, resolve, cell_bytes, *, forecast=False):
    mode = doc.get("mode")
    generation = doc.get("generation")
    limits = (
        spec["execution_modes"]["typed-worker"].get(mode)
        if isinstance(mode, str)
        else None
    )
    plans = {}
    diagnostics = []
    result = {
        "schema": "brownie.preflight/2",
        "target": "typed-worker",
        "authorized": False,
        "compatible": False,
        "status": "incompatible",
        "mode": mode if limits else None,
        "limits": limits,
        "diagnostics": diagnostics,
        "payload_bytes": 0,
    }

    def output():
        public = {}
        for name, meta in plans.items():
            if meta is None:
                public[name] = None
                continue
            wide = {f["name"] for f in meta["inputs"] if f["type"] in ("i64", "u64")}
            bounds = {
                field: {k: str(n) for k, n in pair.items()} if field in wide else pair
                for field, pair in meta["ranges"].items()
            }
            epoch = meta["generation"]
            public[name] = {
                **meta,
                "ranges": bounds,
                "generation": epoch if epoch < 2**53 else str(epoch),
            }
        return {**result, "plans": public}

    def stop(code, index=None, key=None):
        diagnostics.append({"code": code, "index": index, "plan": key})
        return output()

    if not limits:
        return stop("unsupported_mode")
    if doc.get("schema") != "brownie.worker-snapshot/1" or doc.keys() - {
        "schema",
        "mode",
        "generation",
        "plans",
        "steps",
        "tickFuel",
        "tickTimeoutMs",
    }:
        return stop("snapshot_format")
    if not unsigned(generation, 2**53 - 1) or not generation:
        return stop("snapshot_generation")
    result["generation"] = generation
    timeout = doc.get("tickTimeoutMs")
    if (mode != "rows" or "tickTimeoutMs" in doc) and (
        not unsigned(timeout, 60000) or not timeout
    ):
        return stop("tick_timeout")
    if forecast and limits["budget"] != "tick":
        raise ValueError("--forecast-fuel requires fuelBatch or session or linked")
    if limits["budget"] == "tick":
        if decimal(doc.get("tickFuel"), False) is None:
            return stop("tick_fuel")
    elif "tickFuel" in doc:
        return stop("budget_mode")
    definitions = doc.get("plans")
    steps = doc.get("steps")
    if (
        not isinstance(definitions, list)
        or not 1 <= len(definitions) <= limits["plans"]
    ):
        return stop("plan_count")
    if not isinstance(steps, list) or not 1 <= len(steps) <= limits["steps"]:
        return stop("step_count")
    failures = {}
    low_grants = set()
    for item in definitions:
        if not isinstance(item, dict) or item.keys() != {
            "key",
            "generation",
            "deployment_digest",
        }:
            return stop("plan_format")
        key = item["key"]
        if (
            not isinstance(key, str)
            or not re.fullmatch("[A-Za-z_][A-Za-z_0-9]{0,63}", key)
            or key in plans
        ):
            return stop("plan_key")
        try:
            meta, check = resolve(key)
        except (OSError, ValueError, OverflowError, RecursionError):
            plans[key] = None
            failures[key] = "invalid_preparation"
            continue
        plans[key] = meta
        # An insufficient grant remains incompatible. Only forecast if all
        # identities, proofs, reviews and inputs are otherwise valid.
        if forecast and {d["code"] for d in check["diagnostics"]} == {"fuel_too_low"}:
            low_grants.add(key)
        elif check["status"] != "platform_check_required":
            failures[key] = check["diagnostics"][0]["code"]
            continue
        if (
            not unsigned(item["generation"], 2**53 - 1)
            or item["generation"] != meta["generation"]
        ):
            failures[key] = "plan_generation"
        elif item["deployment_digest"] != meta["deployment_digest"]:
            failures[key] = "deployment_digest"
    for i, step in enumerate(steps):
        if not isinstance(step, dict) or step.keys() - {
            "key",
            "args",
            "generation",
            "snapshot",
            "cap",
            "previous",
        }:
            return stop("step_format", i)
        key = step.get("key")
        if not isinstance(key, str) or key not in plans:
            return stop("unknown_plan", i)
        if key in failures:
            return stop(failures[key], i, key)
        meta = plans[key]
        if meta is None:
            return stop("invalid_preparation", i, key)
        for field, expected in (
            ("snapshot", generation),
            ("generation", meta["generation"]),
        ):
            actual = step.get(field, expected)
            if type(actual) is not int or actual != expected:
                return stop(field + "_mismatch", i, key)
        previous = step.get("previous")
        if previous is not None:
            if not limits["previous"]:
                return stop("previous_unsupported", i, key)
            if not i:
                return stop("previous_first", i, key)
            field = next((f for f in meta["inputs"] if f["name"] == previous), None)
            if field is None:
                return stop("previous_field", i, key)
            if field["type"] != plans[steps[i-1]["key"]]["output"]:
                return stop("previous_type", i, key)
        if "cap" in step and (
            limits["budget"] != "tick" or not unsigned(step["cap"], 2**32 - 1)
        ):
            return stop("step_cap", i, key)
        error, size = check_row(
            meta, step.get("args"), limits, spec["interfaces"]["typed"], cell_bytes, previous
        )
        if error:
            return stop(error, i, key)
        result["payload_bytes"] += size
        if (
            limits["payload"] is not None
            and result["payload_bytes"] > limits["payload"]
        ):
            return stop("payload_limit", i, key)
    if failures:
        key = next(iter(failures))
        return stop(failures[key], None, key)
    if forecast:
        result["fuel_forecast"] = forecast_fuel(doc, plans)
        if low_grants:
            for index, step in enumerate(steps):
                if step["key"] in low_grants:
                    return stop("fuel_too_low", index, step["key"])
            return stop("fuel_too_low", key=next(k for k in plans if k in low_grants))
    result.update(compatible=True, status="platform_check_required")
    return output()


def emit_worker(report, output):
    """Write a typed factory for a compatible, reviewed snapshot, without input data."""
    import json

    if output.suffix != ".mjs":
        raise ValueError("expected --emit-worker PATH.mjs")
    types = {"i32": "number", "i64": "bigint", "u64": "bigint",
             "bool": "boolean", "bytes": "Uint8Array"}
    session = report["mode"] in ("session", "linked")
    host = "TypedPlanSession" if session else "TypedWorker"
    plans = []
    overloads = []
    for key, plan in sorted(report["plans"].items()):
        params = [[field["name"], field["type"]] for field in plan["inputs"]]
        plans.append([key, plan["deployment_digest"], plan["program_digest"],
                      plan["rule"], params, plan["output"]])
        cells = ", ".join(f"arg_{name}: {types[kind]}" for name, kind in params)
        args = f"[{cells}]"
        result = args
        if session:
            result = (f'{{key: "{key}"; args: {args}; '
                      'generation: number; snapshot: number}')
        overloads.append(f'    (key: "{key}", ...args: {args}): {result};')
    module = (
        'import {bindInputs} from "./typed-inputs.mjs";\n'
        f'const plans = {json.dumps(plans, indent=2)};\n'
        f'export function bind(worker) {{ return bindInputs(worker, plans, {json.dumps(session)}); }}\n'
    )
    declaration = (
        f'import type {{{host}}} from "./typed-client.mjs";\n'
        f'export function bind(worker: {host}): {{\n'
        + "\n".join(overloads) + "\n};\n"
    )
    created = []
    try:
        for path, text in ((output.with_suffix(".d.mts"), declaration), (output, module)):
            with path.open("x", encoding="utf-8") as stream:
                created.append(path)
                stream.write(text)
    except BaseException:
        for path in created:
            path.unlink(missing_ok=True)
        raise
