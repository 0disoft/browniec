"""Stage a trusted paired reference/Web build beside the locked native SDK."""

import argparse
import hashlib
import json
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def stage(out, pair, report_sha256):
    report = pair / "pair.json"
    if digest(report) != report_sha256:
        raise ValueError("Unexpected paired report")
    data = json.loads(report.read_bytes())
    if data["schema"] != "fairyc.brownie-pair-run/v1":
        raise ValueError("Unsupported pair format")
    native = json.loads((out / "native/receipt.json").read_bytes())
    if digest(out / "native/lib/libbrownie.so.5") != native["librarySha256"]:
        raise ValueError("Native receipt mismatch")
    for profile in ("native", "reference"):
        peer = data["receipts"][profile]
        for key in ("abiRevision", "version", "compilerRevision", "sourceDigest", "target"):
            if peer[key] != native[key]:
                raise ValueError(f"Different {profile} {key}")
    if any((out / name).exists() for name in ("web", "reference")):
        raise FileExistsError("Companions already staged")
    with TemporaryDirectory(dir=out) as tmp:
        scratch = Path(tmp)
        for name, record in data["files"].items():
            path = Path(name)
            if path.is_absolute() or ".." in path.parts or not path.parts:
                raise ValueError("Invalid path in paired build")
            if path.parts[0] not in ("web", "reference"):
                continue
            src = pair / "candidate" / path
            dest = scratch / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            if name == "reference/lib/libbrownie.so":
                if record != {"link": "libbrownie.so.5"}:
                    raise ValueError("Unexpected library link")
                dest.symlink_to("libbrownie.so.5")
                continue
            if not src.is_file() or src.is_symlink():
                raise ValueError(f"Invalid companion file: {name}")
            shutil.copy2(src, dest)
            if digest(dest) != record["sha256"]:
                raise ValueError(f"Changed companion file: {name}")
        ref = data["receipts"]["reference"]
        if (json.loads((scratch / "reference/receipt.json").read_bytes()) != ref
                or digest(scratch / "reference/lib/libbrownie.so.5") != ref["librarySha256"]):
            raise ValueError("Reference receipt mismatch")
        meta = scratch / "web/build.json"
        web = json.loads(meta.read_bytes())
        if (web["verificationOnly"] is not True
                or web["nativeSHA256"] != data["receipts"]["native"]["librarySha256"]
                or web["fairyRevision"] != native["compilerRevision"]):
            raise ValueError("Web build does not match the reference pair")
        # This is a new verification-only combination. Re-run all consumer checks.
        web["nativeSHA256"] = native["librarySha256"]
        meta.write_text(json.dumps(web, indent=2) + "\n")
        for name in ("reference", "web"):
            (scratch / name).rename(out / name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("pair", type=Path)
    parser.add_argument("report_sha256")
    args = parser.parse_args()
    stage(args.output, args.pair, args.report_sha256)
