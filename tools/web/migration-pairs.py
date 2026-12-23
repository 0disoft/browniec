"""Compare three validated migration-pair runs, reversing SDK order in run two."""

import csv
import json
import sys
from collections import defaultdict
from importlib import import_module
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory

REVISIONS = ["2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf",
             "9727260478b8cf284b676163b4e285edc2f6a7b2"]


def compare(sources, output):
    if len(sources) != 3:
        raise ValueError("expected forward, reverse, forward")
    runs = defaultdict(list)
    environment = None
    seen = set()
    for index, source in enumerate(sources):
        raw = source.read_bytes()
        if raw in seen:
            raise ValueError("repeated capture")
        seen.add(raw)
        header, *records = map(json.loads, raw.splitlines())
        reverse = index == 1
        if (header.get("experiment") != "migration-pair"
                or header["revisions"] != (REVISIONS[::-1] if reverse else REVISIONS)):
            raise ValueError("unexpected experiment or revision order")
        host = (header["cpu"], header["chrome"], header["version"], header["candidate"])
        if environment is not None and environment != host:
            raise ValueError("environment mismatch")
        environment = host
        with TemporaryDirectory() as tmp:
            import_module("summarize-ticks").summarize(source, Path(tmp) / "check.csv")
        pairs = defaultdict(dict)
        for row in records:
            key = row["count"], row["scenario"], row["mode"]
            pairs[key][row["round"], row["candidate"] != reverse] = row["p95"]
        for key, observations in pairs.items():
            runs[key].append(median(observations[r, True] / observations[r, False]
                                    for r in range(1, 6)))
    with output.open("x", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["count", "scenario", "mode", "forward", "reverse_normalized",
                         "repeat", "median", "runs_above_5pct"])
        for key, ratios in sorted(runs.items()):
            writer.writerow([*key, *ratios, median(ratios), sum(x > 1.05 for x in ratios)])


if __name__ == "__main__":
    compare([Path(p) for p in sys.argv[1:-1]], Path(sys.argv[-1]))
