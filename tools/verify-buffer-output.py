"""Exercise the bounded Buffer result via the installed native CLI."""

import argparse
import base64
import json
from pathlib import Path
import os
import signal
import shutil
from time import monotonic, sleep
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
PROFILE = "brownie.m2-buffer-output/1"
FUEL = ["--fuel", "16000000"]


def invoke(exe, args, status=0, data=None, *, format="--json-v2"):
    result = subprocess.run([exe, *args, format], input=data, capture_output=True, timeout=15)
    assert result.returncode == status and not result.stderr, result
    assert len(result.stdout.splitlines()) == 1, result
    return json.loads(result.stdout)


def completed(report, expected):
    schema = report["schema"]
    assert schema in {"browniec.result/v1", "browniec.result/v2"}, report
    assert report == {
        "schema": schema, "profile": PROFILE, "command": "run", "status": "completed",
        "return_i32": None, "error": None, "output_b64": base64.b64encode(expected).decode("ascii"),
    }, report


def failed(report, kind):
    assert report["status"] == "error" and report["return_i32"] is None, report
    assert report["error"]["kind"] == kind and "output_b64" not in report, report


def verify_compile_budget(exe, tiny, packet_source, folder):
    # The fixed empty source reaches snapshot sealing with exactly one stage left.
    required = 4_437_681
    for fmt in ("--json", "--json-v2"):
        check = ["check", tiny, "--buffer-output", "0", "--compile-fuel"]
        assert invoke(exe, [*check, str(required)], format=fmt)["status"] == "checked"
        failed(invoke(exe, [*check, str(required - 1)], 3, format=fmt), "compile_limit")
        run = ["run", tiny, "--compile-fuel", str(required), "--buffer-output", "0"]
        completed(invoke(exe, [*run, *FUEL], format=fmt), b"")
        failed(invoke(exe, [*run, "--fuel", "0"], 5, format=fmt), "fuel")

    missing = folder / "absent.bin"
    failed(invoke(exe, ["run", packet_source, "--buffer-output", "4", "--input", missing,
                        "--compile-fuel", "0", *FUEL], 3), "compile_limit")
    completed(invoke(exe, ["run", packet_source, "--buffer-output", "4", "--stdin",
                           "--compile-fuel", "100000000", *FUEL], data=b""), b"BC\x00\x01")
    for options in (["--compile-fuel", "1"], ["--buffer-output", "0", "--compile-fuel", "-1"],
                    ["--buffer-output", "0", "--compile-fuel", "100000001"],
                    ["--buffer-output", "0", "--compile-fuel", "1", "--compile-fuel", "2"]):
        rejected = invoke(exe, ["inspect", "--route", "--", "check", missing, *options], 2)
        assert rejected["error"]["kind"] == "usage", rejected


def verify_isolated(exe, root, project, file, packet, frame):
    worker = ["run", *project, "--isolated"]
    args = [*worker, *FUEL]
    route = invoke(exe, ["inspect", "--route", "--", *args, "--stdin"])
    assert route["route"] == "linux-buffer-worker", route
    completed(invoke(exe, [*args, "--stdin"], data=packet), frame)
    completed(invoke(exe, [*args, "--input", file], format="--json"), frame)
    failed(invoke(exe, [*args, "--stdin"], 5, packet + b"x"), "output_limit")
    failed(invoke(exe, [*args, "--stdin", "--compile-fuel", "0"], 3, packet), "compile_limit")
    failed(invoke(exe, [*worker, "--fuel", "0", "--stdin"], 5, packet), "fuel")
    base = ["run", "--project", root / "project.json", "--isolated", "--stdin", *FUEL, "--buffer-output"]
    large = bytes(range(256)) * 255 + bytes(range(252))
    completed(invoke(exe, [*base, "65536"], data=large), frame[:4] + large)
    app = root / "app.brc"
    original = app.read_bytes()
    prefix = b"module app; pub fn Buffer encode(ref u8[] x){var Buffer b=bytes::empty();"
    app.write_bytes(prefix + b"return b;}")
    completed(invoke(exe, [*base, "0"], data=b""), b"")
    app.write_bytes(prefix + b"_ = b.push(42); let u8 v=x[5]; _ = b.push(v); return b;}")
    trap = invoke(exe, [*args, "--stdin"], 5, packet)
    failed(trap, "bounds")
    assert trap["error"]["location"]["path"] == "app.brc", trap
    app.write_bytes(prefix + b"var i32 i=0; while(i<16000000){i=i+1;} return b;}")
    for cancel in (True, False):
        with subprocess.Popen([exe, *args, "--input", file, "--json-v2"],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as parent:
            try:
                children = Path(f"/proc/{parent.pid}/task/{parent.pid}/children")
                deadline = monotonic() + 5
                while not (ids := children.read_text().split()):
                    assert parent.poll() is None and monotonic() < deadline
                    sleep(0.001)
                assert len(ids) == 1
                child = int(ids[0])
                if cancel:
                    parent.send_signal(signal.SIGINT)
                else:
                    os.kill(child, signal.SIGKILL)
                out, err = parent.communicate(timeout=6)
                assert not err and parent.returncode == (5 if cancel else 4), (out, err)
                failed(json.loads(out), "cancelled" if cancel else "unavailable")
                assert not Path(f"/proc/{child}").exists()
            finally:
                if parent.poll() is None:
                    parent.kill()
    app.write_bytes(original)
    print("PASS Linux Buffer worker: byte limits, trap, cancellation, worker death and cleanup")


def verify_project(exe, folder, file, packet, frame, isolated):
    root = folder / "project"
    shutil.copytree(ROOT / "examples/projects/packet-frame", root)
    manifest = root / "project.json"
    project = ["--project", manifest, "--buffer-output", str(len(frame))]
    run = ["run", *project, *FUEL]
    check = ["check", *project]
    route = invoke(exe, ["inspect", "--route", "--", *run, "--stdin"])
    assert route["route"] == "buffer-output" and route["project_profile"] == "buffer-project", route
    assert route["limits"] == {"source_files": 4, "total_source_bytes": 4096}, route
    for fmt in ("--json", "--json-v2"):
        assert invoke(exe, check, format=fmt)["status"] == "checked"
        completed(invoke(exe, [*run, "--input", file], format=fmt), frame)
        completed(invoke(exe, [*run, "--stdin"], data=packet, format=fmt), frame)
    failed(invoke(exe, [*run, "--input", folder / "missing", "--compile-fuel", "0"], 3), "compile_limit")
    report = invoke(exe, [*run, "--stdin"], 5, packet + b"x")
    failed(report, "output_limit")
    assert report["error"]["location"]["path"] == "app.brc", report
    if isolated:
        verify_isolated(exe, root, project, file, packet, frame)
        failed(invoke(exe, [*check, "--isolated"], 2), "usage")
        failed(invoke(exe, [*run, "--stdin", "--isolated", "--policy", file], 2), "usage")
    else:
        failed(invoke(exe, [*run, "--stdin", "--isolated"], 2), "usage")
    for extra in ([], ["--stdin", "--project-32"], ["--stdin", "--policy", file]):
        failed(invoke(exe, [*run, *extra], 2), "usage")

    app = root / "app.brc"
    original = app.read_text(encoding="utf-8")
    for body in ("pub fn Buffer encode(){return bytes::empty();}",
                 "pub fn i32 encode(ref u8[] data){return 0;}",
                 "fn Buffer encode(ref u8[] data){return bytes::empty();}"):
        app.write_text("module app; " + body, encoding="utf-8")
        failed(invoke(exe, check, 3), "type")
    app.write_text(original, encoding="utf-8")
    helper = root / "header.brc"
    good = helper.read_text(encoding="utf-8")
    helper.write_text(good.replace("return 1", "return unknown"), encoding="utf-8")
    report = invoke(exe, check, 3)
    failed(report, "type")
    assert report["error"]["location"]["path"] == "header.brc", report
    if isolated:
        report = invoke(exe, [*run, "--isolated", "--stdin"], 3, packet)
        failed(report, "type")
        assert report["error"]["location"]["path"] == "header.brc", report
    helper.write_text(good, encoding="utf-8")
    metadata = json.loads(manifest.read_bytes())
    metadata["sources"].reverse()
    for name in ("third", "fourth", "fifth"):
        metadata["sources"].append({"module": name, "path": name + ".brc"})
        if name != "fifth":
            (root / (name + ".brc")).write_text(f"module {name}; pub fn i32 f(){{return 0;}}", encoding="utf-8")
    manifest.write_text(json.dumps(metadata), encoding="utf-8")
    report = invoke(exe, check, 3)
    failed(report, "compile_limit")
    assert report["error"]["limit"] == {"kind": "project_sources", "maximum": 4, "actual": 5}, report
    metadata["sources"].pop()
    manifest.write_text(json.dumps(metadata), encoding="utf-8")
    completed(invoke(exe, [*run, "--stdin"], data=packet), frame)
    print("PASS project Buffer output: named entry, imports, diagnostics, limits and input ordering")


def verify(exe, folder):
    packet_source = ROOT / "examples/packet-frame.brc"
    packet = b"\x00\xff\x11"
    frame = b"BC\x00\x01" + packet
    file = folder / "packet.bin"
    file.write_bytes(packet)
    args = ["run", packet_source, "--buffer-output", str(len(frame)), *FUEL]
    for format in ("--json", "--json-v2"):
        completed(invoke(exe, [*args, "--input", file], format=format), frame)
        completed(invoke(exe, [*args, "--stdin"], data=packet, format=format), frame)
    report = invoke(exe, ["check", packet_source, "--buffer-output", "0", "--entry-input"])
    assert report["status"] == "checked" and report["profile"] == PROFILE and "output_b64" not in report, report
    failed(invoke(exe, ["run", packet_source, "--buffer-output", "6", *FUEL, "--stdin"], 5, packet), "output_limit")

    # The v0.53.0 fixture needs this exact Fuel to return 257 bytes. A short
    # output limit is diagnosed before the final Fuel charge.
    split = bytes(range(253))
    finish_fuel = 224907
    return_offset = packet_source.read_bytes().index(b"return frame;")
    completed(invoke(exe, ["run", packet_source, "--buffer-output", "257", "--fuel",
                           str(finish_fuel), "--stdin"], data=split), b"BC\x00\x01" + split)
    for limit, kind in ((257, "fuel"), (256, "output_limit")):
        report = invoke(exe, ["run", packet_source, "--buffer-output", str(limit), "--fuel",
                              str(finish_fuel - 1), "--stdin"], 5, split)
        failed(report, kind)
        assert report["error"]["location"] == {"kind": "source_byte", "offset": return_offset}, report

    boundary = bytes(range(256)) * 255 + bytes(range(252))
    completed(invoke(exe, ["run", packet_source, "--buffer-output", "65536", *FUEL, "--stdin"], data=boundary),
              b"BC\x00\x01" + boundary)
    failed(invoke(exe, ["run", packet_source, "--buffer-output", "65536", *FUEL, "--stdin"],
                  5, boundary + b"12345"), "input_limit")
    failed(invoke(exe, ["run", packet_source, "--buffer-output", "65536", *FUEL, "--stdin"],
                  5, boundary + b"1"), "array_limit")

    tiny = folder / "tiny.brc"
    tiny.write_text("module main; fn Buffer main(){return bytes::empty();}", encoding="utf-8")
    release = invoke(exe, ["inspect", "--release"])
    if tuple(map(int, release["version"].split("."))) >= (0, 57, 0):
        verify_compile_budget(exe, tiny, packet_source, folder)
    if tuple(map(int, release["version"].split("."))) >= (0, 59, 0):
        isolated = (tuple(map(int, release["version"].split("."))) >= (0, 60, 0)
                    and release["capabilities"]["platform"] == "linux")
        verify_project(exe, folder, file, packet, frame, isolated)
    completed(invoke(exe, ["run", tiny, "--buffer-output", "0", *FUEL]), b"")
    failed(invoke(exe, ["run", tiny, "--buffer-output", "0", "--fuel", "0"], 5), "fuel")
    failed(invoke(exe, ["run", tiny, *FUEL], 3), "type")

    array = folder / "array.brc"
    array.write_text(
        "module main; fn Buffer main(){let u8[4] a=[0,1,255,67];"
        "var Buffer b=bytes::empty(); _ = b.push(a[2]); return b;}", encoding="utf-8")
    completed(invoke(exe, ["run", array, "--buffer-output", "1", *FUEL]), b"\xff")

    bad_entry = folder / "wrong-result.brc"
    bad_entry.write_text("module main; fn i32 main(){return 77;}", encoding="utf-8")
    failed(invoke(exe, ["check", bad_entry, "--buffer-output", "1"], 3), "type")
    legacy = invoke(exe, ["run", bad_entry])
    assert legacy["return_i32"] == 77 and "output_b64" not in legacy, legacy

    # A fault after allocation must discard the result being assembled.
    trap = folder / "trap.brc"
    trap.write_text(
        "module main; fn Buffer main(ref u8[] input){"
        "var Buffer b=bytes::empty(); _ = b.push(91);"
        "let u8 i=input[1]; _ = b.push(i); return b;}", encoding="utf-8")
    failed(invoke(exe, ["run", trap, "--buffer-output", "8", *FUEL, "--stdin"], 5, b"x"), "bounds")

    missing = folder / "missing.brc"
    for options in (["--buffer-output", "65537"], ["--buffer-output", "1", "--isolated"],
                    ["--buffer-output", "1", "--interactive"], ["--buffer-output", "1", "--policy", missing]):
        # The CLI honors JSON once it has parsed that option.
        result = subprocess.run([exe, "run", missing, "--json-v2", *options], capture_output=True, timeout=15)
        assert result.returncode == 2 and not result.stderr, result
        failed(json.loads(result.stdout), "usage")
    approved = invoke(exe, ["inspect", "--route", "--", "run", missing, "--buffer-output", "4"])
    assert approved["route"] == "buffer-output", approved
    print("PASS Buffer output: opt-in routes, byte-exact JSON, empty and maximum output, failure without publication")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="brownie-buffer-output-") as work:
        verify(args.executable.resolve(strict=True), Path(work))
