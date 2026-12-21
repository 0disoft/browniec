"""Compare the native ABI 5 SDK with the single-owner reference build."""

import argparse
import hashlib
import json
import os
import subprocess
import tempfile
from pathlib import Path

from abi5 import parity
from verify_tick_fuel import fuel_baseline
from verify_tick_session import session_cases

ROOT = Path(__file__).resolve().parents[1]


def receipt(sdk, profile):
    info = json.loads((sdk / "receipt.json").read_bytes())
    assert info["profile"] == profile and info["abiRevision"] == 5
    library = sdk / "lib/libbrownie.so.5"
    assert hashlib.sha256(library.read_bytes()).hexdigest() == info["librarySha256"]
    if profile == "scalar-reference":
        symbols = subprocess.check_output(["nm", "-D", library], text=True)
        assert "pthread_" not in symbols and "__tls_get_addr" not in symbols
        headers = subprocess.check_output(["readelf", "-lW", library], text=True)
        assert " TLS " not in headers
    return tuple(
        info[k] for k in ("version", "compilerRevision", "sourceDigest", "target")
    )


def run(sdk, work, source, *args):
    binary = work / source.stem
    subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-O2",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-I" + str(sdk / "include"),
            source,
            "-L" + str(sdk / "lib"),
            "-l:libbrownie.so.5",
            "-o",
            binary,
        ],
        check=True,
    )
    return subprocess.check_output(
        [binary, *args],
        env=dict(os.environ, LD_LIBRARY_PATH=str(sdk / "lib")),
        timeout=120,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("native", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument(
        "--web",
        action="store_true",
        help="also compare Chrome direct and Worker events",
    )
    parser.add_argument("--web-dir", type=Path, help="compare this browser bundle")
    args = parser.parse_args()
    native, ref = args.native.resolve(), args.reference.resolve()
    assert receipt(native, "native") == receipt(ref, "scalar-reference")
    parity.verify(native, ref, args.web or args.web_dir is not None, args.web_dir)
    for pattern in (
        "schemas/v5/*.json",
        "examples/typed-*.d.*",
        "examples/worker-example.mjs",
        "examples/sprite_batch_v2.json",
        "spec/diagnostics.json",
    ):
        paths = list(native.glob(pattern))
        assert paths
        for path in paths:
            assert path.read_bytes() == (ref / path.relative_to(native)).read_bytes()
    fixture = json.loads((native / "examples/sprite_batch_v2.json").read_bytes())
    for inputs in (None, fixture):
        assert session_cases(native, inputs) == session_cases(ref, inputs)
    print("PASS packaged schema, example, ordered session and sprite parity")
    assert fuel_baseline(native) == fuel_baseline(ref)
    print("PASS native/reference tick Fuel boundaries and failure reports")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        tests = ROOT / "tests/embed"
        probe = tests / "abi5_reference.c"
        expected = run(native, work, probe, "native")
        actual = run(ref, work, probe, "scalar-reference")
        assert len(expected.splitlines()) == 6150 and actual == expected
        print(
            "PASS 6150 native/reference events, capabilities, clock failure and reentry"
        )
        encoding = tests / "abi5_encoding.c"
        assert run(native, work, encoding) == run(ref, work, encoding)
        print("PASS frozen instructions, 128 functions, branch offsets and Fuel")
        cells = tests / "abi5_cells.c"
        events = run(native, work, cells, "--dump")
        assert len(events) == 27 * 104
        assert run(ref, work, cells, "--dump") == events
        print("PASS 27 identical full-width engine events and error diagnostics")
        for name in ("abi5", "abi5_bulk", "abi5_engine", "abi5_tick", "abi5_proof"):
            print(run(ref, work, tests / f"{name}.c").decode(), end="")
        subprocess.run(
            [
                "cargo",
                "test",
                "--offline",
                "--locked",
                "--test",
                "tick",
                "--",
                "--test-threads=1",
            ],
            cwd=ref / "bindings/rust-v5",
            env=dict(
                os.environ,
                LD_LIBRARY_PATH=str(ref / "lib"),
                RUSTFLAGS=f"-L native={ref}/lib",
                CARGO_TARGET_DIR=str(work / "rust"),
            ),
            check=True,
            timeout=90,
        )
        print("PASS single-owner Rust reference ticks")
        for name, inputs in (("move_x_v1", ["move_x_v1.brc"]), ("game_tick_v1", [])):

            def example(sdk, name, inputs):
                examples = sdk / "examples"
                return run(
                    sdk, work, examples / f"{name}.c", *(examples / i for i in inputs)
                )

            assert example(native, name, inputs) == example(ref, name, inputs)
            print("PASS", name, "native/reference output")


if __name__ == "__main__":
    main()
