"""Require matching Windows and Linux receipts for a verified release candidate."""

import argparse
from importlib import import_module
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from cli_package import read_bounded


candidate = import_module("verify-release-candidate")
TARGETS = ("windows/amd64", "linux/amd64")


def read_receipt(path):
    with path.open("rb") as stream:
        return json.loads(read_bounded(stream, 64 * 1024, "release receipt"))


def required_stages(baseline):
    previous = f"baseline.{baseline[:8]}."
    return {
        "candidate.archives", "candidate.install", "candidate.cli", "candidate.sdk",
        "candidate.buffer-output", "candidate.worker-lifecycle", "candidate.discovery",
        *(previous + stage for stage in (
            "archives", "install", "cli", "sdk", "cli-compatibility", "c-abi", "discovery", "rollback")),
    }


def check_receipt(receipt, target, source, baseline, artifacts):
    if (receipt["schema"] != "browniec.release-check/v1" or receipt["source"] != source
            or receipt["runner"]["target"] != target or receipt["status"] != "pass"):
        raise ValueError(f"{target} receipt does not record a passing check of {source}")
    stages = {name: result["status"] for name, result in receipt["stages"].items()}
    missing = required_stages(baseline) - stages.keys()
    unsuccessful = {name for name, status in stages.items() if status != "pass"}
    if missing or unsuccessful:
        raise ValueError(f"{target} receipt has missing or unsuccessful stages: {sorted(missing | unsuccessful)}")
    if receipt["artifacts"].keys() != artifacts.keys():
        raise ValueError(f"{target} receipt must identify the candidate and the selected baseline")
    for revision, products in artifacts.items():
        if receipt["artifacts"][revision].keys() != products.keys():
            raise ValueError(f"{target} receipt has incomplete platform evidence for {revision}")
        for system, expected in products.items():
            actual = receipt["artifacts"][revision][system]
            if (actual["archives"] != expected["archives"] or actual["cli_sha256"] != expected["cli_sha256"]
                    or actual.get("tested_cli_sha256", actual["cli_sha256"]) != expected["cli_sha256"]):
                raise ValueError(f"{target} receipt does not identify the verified {system} archives for {revision}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="candidate archives and checksum manifest")
    parser.add_argument("--source", required=True, help="candidate Git ref")
    parser.add_argument("--previous", required=True, type=Path, help="baseline archives and checksum manifest")
    parser.add_argument("--previous-source", required=True, help="baseline Git ref")
    parser.add_argument("--windows-receipt", required=True, type=Path)
    parser.add_argument("--linux-receipt", required=True, type=Path)
    args = parser.parse_args()

    source = candidate.resolve_ref(args.source)
    baseline = candidate.resolve_ref(args.previous_source)
    if source == baseline or candidate.source_version(source) < (0, 53, 0):
        parser.error("select distinct revisions and a candidate at v0.53.0 or later")
    try:
        with TemporaryDirectory(prefix="browniec-release-promotion-") as temporary:
            work = Path(temporary)
            artifacts = {}
            for revision, directory in ((source, args.directory), (baseline, args.previous)):
                _, _, products = candidate.check_candidate(directory, work / revision, revision)
                artifacts[revision] = products
            for target, path in zip(TARGETS, (args.windows_receipt, args.linux_receipt), strict=True):
                check_receipt(read_receipt(path), target, source, baseline, artifacts)
    except (OSError, AttributeError, KeyError, TypeError, ValueError) as error:
        parser.exit(1, f"FAIL release promotion: {error}\n")
    print(f"PASS Windows and Linux release checks agree on {source} and baseline {baseline}")


if __name__ == "__main__":
    main()
