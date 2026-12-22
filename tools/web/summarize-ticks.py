"""Validate paired measure-ticks.cjs --profile or --compare-web JSONL and export per-round CSV."""
import csv
import json
import math
import sys
from pathlib import Path
from statistics import median

PHASES = "pack decode write wasm read assemble post check residual".split()


def preparations(header, records, output):
    if header["pairs"] != 12:
        raise ValueError("expected twelve approval pairs per round")
    expected = {(i, j, variant) for i in range(1, 6) for j in range(1, 13) for variant in (False, True)}
    for r in records:
        key = (r["round"], r["pair"], r["candidate"])
        if key not in expected:
            raise ValueError(f"unexpected approval trial {key}")
        expected.remove(key)
        if (r["scenario"], r["mode"], r["count"], r["instances"], r["wasmBytes"],
            r["prepareMessages"], r["messages"], r["transferBytes"]) != (
            "alternate", "session", 1000, 2, 33554432, 1, 1, 24000
        ):
            raise ValueError("different execution workload")
        if not (0 < r["p50"] <= r["p95"] <= r["p99"] and r["prepareMs"] > 0 and r["firstMs"] > 0):
            raise ValueError("invalid timing")
    if expected:
        raise ValueError("incomplete preparation comparison")
    print(header)
    print("round metric baseline candidate delta%")
    for i in [1, 2, 3, 4, 5, None]:
        rows = [r for r in records if i is None or r["round"] == i]
        for field in ("prepareMs", "firstMs", "p50", "p95", "p99"):
            a, b = [median(r[field] for r in rows if r["candidate"] == v) for v in (False, True)]
            print(i or "all", field, f"{a:.4f} {b:.4f} {100*(b/a-1):+.2f}")
    export(records, output, True)


def summarize(source, output):
    header, *records = map(json.loads, source.read_text().splitlines())
    if (header["unit"], header["isolated"], header["rounds"], header["samples"]) != ("ms", True, 5, 100):
        raise ValueError("expected five isolated 100-sample rounds")
    if header.get("experiment") == "prepare-pairs":
        return preparations(header, records, output)
    comparison = "candidate" in header
    variant = "candidate" if comparison else "probe"
    pairs = {}
    for row in records:
        key = (row["count"], row["scenario"], row["mode"])
        sample = (row["round"], row[variant])
        group = pairs.setdefault(key, {})
        if sample in group:
            raise ValueError(f"duplicate {key} {sample}")
        group[sample] = row
        session = row["mode"] == "session"
        stride = (21 if session else 25) if row["scenario"] == "bytes" else 24
        if (row["messages"], row["prepareMessages"], row["transferBytes"], row["instances"]) != (
            1, 1, row["count"] * stride, 2 if session else 1
        ):
            raise ValueError(f"unexpected transport for {key}")
        if header.get("experiment") == "packed-results":
            packed = row["candidate"] and row["count"] >= 256 and row["scenario"] != "stop"
            if row["replyBytes"] != (20 * row["count"] if packed else 0):
                raise ValueError(f"unexpected result transport for {key}")
        if row["wasmBytes"] != row["instances"] * 16777216:
            raise ValueError("unexpected linear memory")
        if not 0 < row["p50"] <= row["p95"] <= row["p99"]:
            raise ValueError("invalid timing distribution")
        phases = row.pop("phases", {})
        if set(phases) != (set(PHASES) if not comparison and row["probe"] else set()):
            raise ValueError("unexpected phases")
        if phases and not math.isclose(sum(phases.values()), row["meanMs"], abs_tol=1e-8):
            raise ValueError("phase accounting mismatch")
        row.update(phases)
    expected = {
        (count, scenario, mode)
        for count in (1, 100, 1000, 4096)
        for scenario in ("same", "stop", "alternate", "bytes")
        for mode in ("session", "fuelBatch")
        if mode == "session" or scenario != "alternate"
    }
    samples = {(i, flag) for i in range(1, 6) for flag in (False, True)}
    if pairs.keys() != expected or any(group.keys() != samples for group in pairs.values()):
        raise ValueError("incomplete profile")
    print(header)
    if comparison:
        print("count scenario mode p95-base p95-candidate delta% worst-round% p99-base p99-candidate")
    else:
        print("count scenario mode p95-off p95-on paired-mean-overhead% mean-on", *PHASES)
    for key, group in sorted(pairs.items()):
        off, on = [[group[i, flag] for i in range(1, 6)] for flag in (False, True)]
        values = [median(r["p95"] for r in rows) for rows in (off, on)]
        if comparison:
            worst = max(100 * (b["p95"] / a["p95"] - 1) for a, b in zip(off, on))
            values.extend([100 * (values[1] / values[0] - 1), worst])
            values.extend(median(r["p99"] for r in rows) for rows in (off, on))
        else:
            values.append(median(100 * (b["meanMs"] / a["meanMs"] - 1) for a, b in zip(off, on)))
            values.extend(median(r[field] for r in on) for field in ["meanMs", *PHASES])
        print(*key, *(f"{v:.4f}" for v in values))
    export(records, output, comparison)


def export(records, output, comparison):
    with output.open("w", newline="") as stream:
        columns = [k for k in records[0] if k not in PHASES] + ([] if comparison else PHASES)
        writer = csv.DictWriter(stream, fieldnames=columns, lineterminator="\n")
        writer.writeheader()
        for row in records:
            writer.writerow({k:round(v, 7) if isinstance(v, float) else v for k, v in row.items()})


if __name__ == "__main__":
    summarize(Path(sys.argv[1]), Path(sys.argv[2]))
