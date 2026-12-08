"""Exercise the real check-session protocol and compare compilation with cache hits."""

import argparse
from contextlib import contextmanager
import json
from math import ceil
import os
from pathlib import Path
from queue import Queue
from shutil import copytree
from statistics import median
from subprocess import PIPE, Popen, run
from tempfile import TemporaryDirectory
from threading import Thread
from time import perf_counter_ns

from cli_package import runtime_environment

ROOT = Path(__file__).resolve().parents[1]

TIMEOUT = 15


@contextmanager
def open_session(exe, manifest, env, entries=None, configured=()):
    options = [] if entries is None else ["--cache-entries", str(entries)]
    options.extend(configured)
    outbox = Queue()
    with Popen([exe, "check-session", "--project", manifest, *options], stdin=PIPE, stdout=PIPE,
               stderr=PIPE, cwd=manifest.parent, env=env) as session:
        def read_responses():
            for line in session.stdout:
                outbox.put(line)
            outbox.put(b"")

        reader = Thread(target=read_responses, daemon=True)
        reader.start()

        def request(payload, kind, expected=None, elapsed=None):
            start = perf_counter_ns()
            session.stdin.write(payload)
            session.stdin.flush()
            line = outbox.get(timeout=TIMEOUT)
            if elapsed is not None:
                elapsed.append(perf_counter_ns() - start)
            assert line, session.poll()
            answer = json.loads(line)
            assert set(answer) == {"schema", "cache", "exit_code", "result"}, answer
            version = 2 if configured else 1
            assert answer["schema"] == f"browniec.check-session/v{version}", answer
            assert answer["cache"] == kind, answer
            if expected is not None:
                assert (answer["exit_code"], answer["result"]) == expected, (expected, answer)
            return answer

        def finish(final=None):
            if final is not None:
                session.stdin.write(final)
            session.stdin.close()
            if final is not None:
                assert json.loads(outbox.get(timeout=TIMEOUT))["cache"] == "hit"
            assert outbox.get(timeout=TIMEOUT) == b""
            assert session.wait(timeout=TIMEOUT) == 0
            assert session.stderr.read() == b""

        try:
            yield request, finish
        finally:
            if session.poll() is None:
                session.kill()
                session.wait(timeout=TIMEOUT)
            reader.join(timeout=TIMEOUT)


def check(exe, root):
    manifest = root / "project.json"
    app = root / "app.brc"
    lib = root / "math.brc"
    config = {
        "schema": "brownie.project/0.3",
        "name": "example",
        "entry": {"module": "app", "function": "start"},
        "sources": [{"module": "app", "path": app.name}, {"module": "lib", "path": lib.name}],
        "requires": [],
    }
    app.write_bytes(b"module app; import lib as math; pub fn i32 start(){return math::answer();}")
    good = b"module lib; pub fn i32 answer(){return 42;}"
    bad = good.replace(b"42", b"xx")
    lib.write_bytes(good)
    manifest.write_text(json.dumps(config), encoding="utf-8")
    env = runtime_environment(root)
    cold = []
    hit = []

    def one_shot(options=()):
        result = run([exe, "check", "--project", manifest, *options, "--json-v2"],
                     cwd=root, env=env, capture_output=True, timeout=TIMEOUT)
        assert not result.stderr, result
        return result.returncode, json.loads(result.stdout)

    old = one_shot()
    assert old[0] == 0, old
    ordinary = b"{}\n"
    expanded = b'{"profile":"expanded"}\n'
    wide = b'{"profile":"trusted-16k"}\n'
    entry = b'{"entry_input":true}\n'
    expanded_entry = b'{"profile":"expanded","entry_input":true}\n'
    profile_args = {
        expanded: ("--project-32",),
        wide: ("--project-16k",),
        entry: ("--entry-input",),
        expanded_entry: ("--project-32", "--entry-input"),
    }

    results = {ordinary: old}

    def replace_library(data):
        # Preserve length and mtime while replacing the actual source bytes.
        previous = lib.stat()
        replacement = root / "replacement"
        replacement.write_bytes(data)
        os.utime(replacement, ns=(previous.st_atime_ns, previous.st_mtime_ns))
        replacement.replace(lib)

    with open_session(exe, manifest, env) as (request, finish):
        request(ordinary, "miss", old)
        request(b"{}\r\n", "hit", old)
        replace_library(bad)
        failure = one_shot()
        assert failure[0] == 3 and failure[1]["error"]["location"]["path"] == lib.name, failure
        request(ordinary, "miss", failure)
        request(ordinary, "hit", failure)
        lib.unlink()
        missing = one_shot()
        assert missing[0] == 7, missing
        request(ordinary, "bypass", missing)
        lib.write_bytes(good)
        request(ordinary, "miss", old)
        config["sources"].reverse()
        manifest.write_text(json.dumps(config), encoding="utf-8")
        request(ordinary, "miss", old)
        results.update((profile, one_shot(args)) for profile, args in profile_args.items())
        for profile in (expanded, wide, entry):
            request(profile, "miss", results[profile])
        for invalid in (b"\n", b" " * 257 + b"\n", b"\x1a{}\n",
                        b'{"profile":"ordinary","profile":"expanded"}\n', b"{}{}\n"):
            diagnostic = request(invalid, "bypass")
            assert diagnostic["exit_code"] == 2 and diagnostic["result"]["error"]["kind"] == "usage", diagnostic
        request(ordinary, "miss", old)
        for index in range(40):
            payload = expanded if index % 2 == 0 else ordinary
            request(payload, "miss", results[payload], cold)
            request(payload, "hit", results[payload], hit)
        finish(b"{}")
    print(f"PASS project check session, median miss {median(cold)/1000:.1f} us, "
          f"hit {median(hit)/1000:.1f} us (40 paired requests)")

    with open_session(exe, manifest, env, 4) as (request, finish):
        for payload in (ordinary, expanded, wide, entry):
            request(payload, "miss", results[payload])
        request(ordinary, "hit", old)
        request(expanded_entry, "miss", results[expanded_entry])
        for payload in (expanded, wide, entry, expanded_entry):
            request(payload, "hit", results[payload])
        request(ordinary, "miss", old)
        replace_library(bad)
        failure = one_shot()
        assert failure[0] == 3 and failure[1]["error"]["location"]["path"] == lib.name, failure
        request(ordinary, "miss", failure)
        request(ordinary, "hit", failure)
        lib.unlink()
        request(ordinary, "bypass", missing)
        lib.write_bytes(good)
        request(ordinary, "miss", old)
        request(entry, "miss", results[entry])
        finish()

    # The padded manifest reserves 44,816 bytes per entry. A second result
    # crosses the 64 KiB buffer limit while the four-entry limit is still free.
    manifest.write_bytes(b" " * 48_000 + json.dumps(config).encode())
    with open_session(exe, manifest, env, 4) as (request, finish):
        request(ordinary, "miss", old)
        request(expanded, "miss", results[expanded])
        request(expanded, "hit", results[expanded])
        request(ordinary, "miss", old)
        finish()
    # Two 30 KiB manifest allocations fit until one holds a 16 KiB wide buffer.
    manifest.write_bytes(b" " * 30_000 + json.dumps(config).encode())
    with open_session(exe, manifest, env, 4) as (request, finish):
        request(ordinary, "miss", old)
        request(wide, "miss", results[wide])
        request(wide, "hit", results[wide])
        request(ordinary, "miss", old)
        finish()
    manifest.write_text(json.dumps(config), encoding="utf-8")
    print("PASS opt-in cache: four-result FIFO, 64 KiB buffer budget, exact inputs and bypass invalidation")

    for capacity in (1, 2):
        times = []
        with open_session(exe, manifest, env, capacity) as (request, finish):
            for payload in (ordinary, expanded):
                request(payload, "miss", results[payload])
            for index in range(40):
                payload = ordinary if index % 2 == 0 else expanded
                request(payload, "miss" if capacity == 1 else "hit", results[payload], times)
            finish()
        p95 = sorted(times)[ceil(len(times) * 0.95) - 1]
        print(f"PASS alternating profiles, {capacity} entries: "
              f"p50 {median(times)/1000:.1f} us, p95 {p95/1000:.1f} us (40 requests)")


def check_configured(exe, root):
    copytree(ROOT / "examples/projects/configured-output", root)
    manifest, policy, settings = (root / name for name in ("project.json", "policy.json", "run.json"))
    member = root / "app.brc"
    saved_project, saved_policy, saved_run, saved_source = (
        path.read_bytes() for path in (manifest, policy, settings, member))
    env = runtime_environment(root)
    options = ["--policy", policy, "--run", settings]

    def one_shot():
        result = run([exe, "check", "--project", manifest, *options, "--json-v2"],
                     cwd=root, env=env, capture_output=True, timeout=TIMEOUT)
        assert not result.stderr, result
        return result.returncode, json.loads(result.stdout)

    check_args = ["inspect", "--route", "--", "check-session", "--project", root / "missing.json",
                  "--policy", root / "missing.policy", "--run", root / "missing.run"]
    route = run([exe, *check_args], cwd=root, env=env, capture_output=True, timeout=TIMEOUT)
    assert route.returncode == 0 and json.loads(route.stdout)["route"] == "check-session-configured", route
    bad_route = run([exe, *check_args[:-2]], cwd=root, env=env, capture_output=True, timeout=TIMEOUT)
    assert bad_route.returncode == 2 and json.loads(bad_route.stdout)["error"]["reason"] == "configuration_options"

    old = one_shot()
    assert old[0] == 0, old
    generic_request = b"{}\n"
    with open_session(exe, manifest, env, 4, configured=options) as (request, finish):
        for changed, initial in ((policy, saved_policy), (settings, saved_run), (manifest, saved_project)):
            request(generic_request, "miss" if changed == policy else "hit", old)
            changed.write_bytes(initial + b" ")
            request(generic_request, "miss", old)
            request(generic_request, "hit", old)
            changed.write_bytes(initial)
        request(generic_request, "hit", old)
        bad = request(b'{"profile":"expanded"}\n', "bypass")
        assert bad["exit_code"] == 2 and bad["result"]["error"]["kind"] == "usage"
        request(generic_request, "hit", old)

        member.write_bytes(saved_source.replace(b"return 77", b"return missing"))
        invalid = one_shot()
        assert invalid[0] == 3 and invalid[1]["error"]["location"]["path"] == member.name, invalid
        request(generic_request, "miss", invalid)
        request(generic_request, "miss", invalid)
        member.unlink()
        missing = one_shot()
        assert missing[0] == 7, missing

        # The requested entry is denied before attempting the missing member.
        denied = json.loads(saved_run)
        denied["entry"]["function"] = "wrong"
        settings.write_text(json.dumps(denied), encoding="utf-8")
        denial = one_shot()
        assert denial[0] == 4 and denial[1]["error"]["kind"] == "unavailable", denial
        request(generic_request, "bypass", denial)
        settings.write_bytes(saved_run)
        request(generic_request, "bypass", missing)
        member.write_bytes(saved_source)
        request(generic_request, "miss", old)
        request(generic_request, "hit", old)

        policy.unlink()
        request(generic_request, "bypass", one_shot())
        policy.write_bytes(saved_policy)
        request(generic_request, "miss", old)
        finish()

    with open_session(exe, manifest, env, 4, configured=options) as (request, finish):
        # Both individually fit, while two policy-padded snapshots exceed 64 KiB.
        for i in range(2):
            policy.write_bytes(b" " * (36_000 + i) + saved_policy)
            request(generic_request, "miss", old)
        request(generic_request, "hit", old)
        policy.write_bytes(b" " * 36_000 + saved_policy)
        request(generic_request, "miss", old)
        settings.write_bytes(b" " * 36_000 + saved_run)
        request(generic_request, "miss", old)
        request(generic_request, "miss", old)
        finish()

    print("PASS configured cache: fresh policy and sources, byte-exact invalidation, v2 schema, "
          "ordinary check parity, authority before missing members and 64 KiB budget")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="brownie-check-session-") as tmp:
        exe = args.cli.resolve(strict=True)
        check(exe, Path(tmp))
        check_configured(exe, Path(tmp) / 'configured')


if __name__ == "__main__":
    main()
