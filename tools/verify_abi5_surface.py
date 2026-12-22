"""Snapshot the ABI 5 migration boundary of a trusted Linux AMD64 bundle."""

import argparse
import ctypes as c
import hashlib
import json
import subprocess
import sys
from pathlib import Path

from jsonschema import Draft202012Validator

from verify_rule_baseline import differences

ROOT = Path(__file__).resolve().parents[1]
GOLD = ROOT / "docs/engineering/abi5-370-surface.json"
TABLES = ("analysis", "execution", "input", "layouts", "pipeline", "stream", "route",
          "telemetry", "compatibility", "pipeline_stream", "shadow", "engine_tick")


def check(ok, message):
    if not ok:
        raise ValueError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalized(path):
    data = json.loads(path.read_bytes())
    if path.name.endswith(".schema.json"):
        Draft202012Validator.check_schema(data)
    return hashlib.sha256(json.dumps(data, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def probe(sdk, native):
    path = sdk / "lib/libbrownie.so.5"
    receipt = json.loads((sdk / "receipt.json").read_bytes())
    check(receipt["profile"] == ("native" if native else "scalar-reference")
          and receipt["abiRevision"] == 5 and receipt["librarySha256"] == sha(path),
          f"unexpected SDK identity at {sdk}")
    symbols = subprocess.check_output(["nm", "-D", "--defined-only", path], text=True)
    exports = sorted(line.split()[-1] for line in symbols.splitlines()
                     if line.split()[-2] != "A")
    lib = c.CDLL(str(path))
    query = lib.bc5_query_extension
    query.argtypes = [c.c_uint32, c.c_uint32, c.c_size_t, c.c_void_p]
    query.restype = c.c_uint32
    buf = c.create_string_buffer(1024)
    lib.bc_get_api_v5.argtypes = [c.c_uint32, c.c_size_t, c.c_void_p]
    lib.bc_get_api_v5.restype = c.c_uint32
    for rev, capacity in ((4, 64), (5, 63)):
        before = bytes(buf)
        check(lib.bc_get_api_v5(rev, capacity, buf) == 1 and bytes(buf) == before,
              "invalid API request")
    check(lib.bc_get_api_v5(5, 64, buf) == 0, "ABI query")
    revision, size = c.cast(buf, c.POINTER(c.c_uint32))[:2]
    check(revision == 5 and size == 64, "unexpected API prefix")
    versions = {}
    features = None
    for number, name in enumerate(TABLES, 1):
        maximum = {1: 3, 2: 4}.get(number, 1) if native or number in (1, 2, 3, 4, 12) else 0
        sizes = []
        for version in range(1, maximum + 2):
            label = f"{sdk.name} {name} v{version}"
            c.memset(buf, 165, c.sizeof(buf))
            before = bytes(buf)
            status = query(number, version, c.sizeof(buf), buf)
            if version > maximum:
                check(status == 1 and bytes(buf) == before, label + " unsupported")
                continue
            check(status == 0, label)
            ver, length = c.cast(buf, c.POINTER(c.c_uint32))[:2]
            mask = c.c_uint64.from_buffer(buf, 8).value
            check(ver == version and 16 < length <= len(buf) and mask & (1 << (number-1)), label)
            if features is None:
                features = mask
            check(features == mask and bytes(buf)[length:] == before[length:], label + " header")
            c.memset(buf, 165, c.sizeof(buf))
            check(query(number, version, length-1, buf) == 2 and bytes(buf) == before,
                  label + " short buffer")
            check(query(number, version, length, buf) == 0, label + " exact buffer")
            sizes.append(length)
        versions[f"{number:02}-{name}"] = sizes
    return dict(exports=exports, api_bytes=size, engine=lib.bc5_engine_version(),
                engine_bits=lib.bc5_engine_features(), extension_bits=features, tables=versions)


def snapshot(bundle):
    web = bundle / "web"
    result = {}
    for profile in ("native", "reference"):
        sdk = bundle / profile
        # Load exactly one SDK per process.
        result[profile] = json.loads(subprocess.check_output(
            [sys.executable, "-B", __file__, bundle, "--probe", profile], timeout=30))
        public = {p.name: sha(p) for p in sorted((sdk / "include").glob("*.h"))}
        for version in ("v4", "v5"):
            for p in sorted((sdk / "schemas" / version).glob("*.json")):
                public[f"{version}/{p.name}"] = normalized(p)
                if version == "v5":
                    check(normalized(web / p.name) == public[f"{version}/{p.name}"], p.name)
        for name in ("contract.json", "targets.json", "target-matrix.json"):
            public[name] = normalized(sdk / "spec" / name)
            if name != "contract.json":
                check(normalized(web / name) == public[name], name)
        for name in ("typed-client", "typed-replay"):
            public[name] = sha(web / (name + ".d.ts"))
            for directory in (web, sdk / "examples"):
                for suffix in (".d.ts", ".d.mts"):
                    check(sha(directory / (name + suffix)) == public[name], name + suffix)
        check(result.setdefault("files", public) == public, "profile file mismatch")
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--dump", action="store_true")
    parser.add_argument("--probe", choices=["native", "reference"], help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.probe:
        print(json.dumps(probe(args.bundle.resolve() / args.probe, args.probe == "native")))
        sys.exit(0)
    actual = snapshot(args.bundle.resolve())
    if args.dump:
        print(json.dumps(actual, indent=2))
    else:
        changes = list(differences(json.loads(GOLD.read_bytes()), actual))
        if changes:
            sys.exit("\n".join(changes))
        print("PASS ABI 5 surface, native and reference tables, schemas and declarations")
