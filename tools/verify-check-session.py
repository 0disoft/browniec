"""Exercise the real check-session protocol and compare compilation with cache hits."""

import argparse
import json
import os
from pathlib import Path
from queue import Queue
from statistics import median
from subprocess import PIPE, Popen, run
from tempfile import TemporaryDirectory
from threading import Thread
from time import perf_counter_ns

from cli_package import runtime_environment

TIMEOUT = 15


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
    outbox = Queue()
    with Popen([exe, "check-session", "--project", manifest], stdin=PIPE, stdout=PIPE,
               stderr=PIPE, cwd=root, env=env) as session:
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
            assert answer["schema"] == "browniec.check-session/v1", answer
            assert answer["cache"] == kind, answer
            if expected is not None:
                assert (answer["exit_code"], answer["result"]) == expected, answer
            return answer

        try:
            request(b"{}\n", "miss", old)
            request(b"{}\r\n", "hit", old)
            # Preserve length and mtime while replacing the actual source bytes.
            previous = lib.stat()
            replacement = root / "replacement"
            replacement.write_bytes(bad)
            os.utime(replacement, ns=(previous.st_atime_ns, previous.st_mtime_ns))
            replacement.replace(lib)
            failure = one_shot()
            assert failure[0] == 3 and failure[1]["error"]["location"]["path"] == lib.name, failure
            request(b"{}\n", "miss", failure)
            request(b"{}\n", "hit", failure)
            lib.unlink()
            missing = one_shot()
            assert missing[0] == 7, missing
            request(b"{}\n", "bypass", missing)
            lib.write_bytes(good)
            request(b"{}\n", "miss", old)
            config["sources"].reverse()
            manifest.write_text(json.dumps(config), encoding="utf-8")
            request(b"{}\n", "miss", old)
            request(b'{"profile":"expanded"}\n', "miss", one_shot(("--project-32",)))
            request(b'{"profile":"trusted-16k"}\n', "miss", one_shot(("--project-16k",)))
            request(b'{"entry_input":true}\n', "miss", one_shot(("--entry-input",)))
            for invalid in (b"\n", b" " * 257 + b"\n", b"\x1a{}\n",
                            b'{"profile":"ordinary","profile":"expanded"}\n', b"{}{}\n"):
                diagnostic = request(invalid, "bypass")
                assert diagnostic["exit_code"] == 2 and diagnostic["result"]["error"]["kind"] == "usage", diagnostic
            request(b"{}\n", "miss", old)
            for index in range(40):
                payload = b'{"profile":"expanded"}\n' if index % 2 == 0 else b"{}\n"
                request(payload, "miss", old, cold)
                request(payload, "hit", old, hit)
            session.stdin.write(b"{}")
            session.stdin.close()
            assert json.loads(outbox.get(timeout=TIMEOUT))["cache"] == "hit"
            assert outbox.get(timeout=TIMEOUT) == b""
            assert session.wait(timeout=TIMEOUT) == 0
            assert session.stderr.read() == b""
        finally:
            if session.poll() is None:
                session.kill()
                session.wait(timeout=TIMEOUT)
            reader.join(timeout=TIMEOUT)

    print(f"PASS project check session, median miss {median(cold)/1000:.1f} us, "
          f"hit {median(hit)/1000:.1f} us (40 paired requests)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="brownie-check-session-") as tmp:
        check(args.cli.resolve(strict=True), Path(tmp))


if __name__ == "__main__":
    main()
