"""Exercise activation, broken inputs and rollback only under a temporary root."""

import argparse
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from unittest.mock import patch

from abi5 import bundle


def rejected(action):
    try:
        action()
    except (ValueError, OSError):
        return
    raise AssertionError("unexpected activation")


def smoke(folder):
    # Start independent browser sessions, each with newly prepared plans.
    output = bundle.run(
        "node",
        bundle.TOOLS / "web/verify.cjs",
        "--sdk",
        folder / "native",
        "--web-dir",
        folder / "web",
    )
    assert json.loads(output)["singleWorker"]["requests"] == 1


def transitions(candidate, previous, deployment, root):
    import signal
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier, Event

    from abi5.session import Host, identity

    cli = candidate / "native/bin/brownie"

    def call(*args):
        return json.loads(subprocess.check_output([cli, *args], cwd=root, timeout=30))

    def save(name, obj):
        path = root / name
        path.write_text(json.dumps(obj))
        return path

    (root / "rule.brc").write_text("rule f(x: i32): i32 { return x + 1 }")
    call(
        "prepare", "rule.brc", "--output", "a", "--require-proof", "--generation", "123"
    )
    policy = save("a/policy.json", bundle.read(root / "a/policy.draft.json")["policy"])
    save(
        "tick.json",
        {
            "schema": "brownie.tick/1",
            "fuel": "20",
            "steps": [{"plan": "a", "input": "r0", "cap": 15, "previous": None}],
        },
    )
    inputs = {"r0": {"x": 2}}
    save("inputs.json", inputs)
    save("case.json", call("tick-record", "tick.json", ".", "--inputs", "inputs.json"))
    suite = save(
        "suite.json",
        {
            "schema": "brownie.tick-suite/1",
            "required_targets": ["native"],
            "cases": [
                {
                    "id": "probe",
                    "case": "case.json",
                    "inputs": "inputs.json",
                    "required": True,
                    "expected": [],
                    "max_fuel_delta": 0,
                }
            ],
        },
    )

    def compare(left, right):
        return call(
            "tick-replay",
            "--suite",
            suite,
            ".",
            ".",
            "--active-sdk",
            left,
            "--candidate-sdk",
            right,
        )

    reports = [compare(previous, candidate), compare(candidate, previous)]
    host = Host(deployment)
    last = bundle.current(deployment)
    accepted = set()
    paths = set()
    try:
        for i in range(100):
            report = reports[i % 2]
            target = previous if i % 2 else candidate
            plan = {
                "schema": "brownie.transition/1",
                "action": "rollback" if i % 2 else "activate",
                "generation": i,
                "current_path": last["path"],
                "current": last["sha256"],
                "target": bundle.digest(target / bundle.MANIFEST),
                "report": report["sha256"],
                "case": "probe",
                "drain_ms": 2000 if i == 1 else 0,
            }
            args = (
                save("plan.json", plan),
                identity(plan),
                save("report.json", report),
                suite,
                root,
                None if i % 2 else candidate,
            )

            def change(args=args):
                return host.change(*args)

            if i == 0:
                save("report.json", {**report, "eligible": False})
                rejected(change)
                save("report.json", report)
                original = policy.read_bytes()
                policy.write_text("{}")
                rejected(change)
                policy.write_bytes(original)
                with patch.object(
                    Path, "replace", side_effect=OSError("pointer failure")
                ):
                    rejected(change)
                assert bundle.current(deployment) == last and host.live is None
                barrier = Barrier(2)

                def race(barrier=barrier):
                    barrier.wait(timeout=5)
                    try:
                        return change()
                    except (ValueError, OSError):
                        return None

                with ThreadPoolExecutor(2) as pool:
                    results = list(pool.map(lambda _: race(), range(2)))
                [last] = [state for state in results if state is not None]
                rejected(change)
            elif i in (1, 2):
                live = host.live
                assert live is not None
                sent = Event()
                stream = live.process.stdin
                assert stream is not None
                flush = stream.flush

                def mark_sent(sent=sent, flush=flush):
                    flush()
                    sent.set()

                with (
                    ThreadPoolExecutor(2) as pool,
                    patch.object(stream, "flush", mark_sent),
                ):
                    live.process.send_signal(signal.SIGSTOP)
                    pending = pool.submit(host.request, i * 10 + 1, inputs)
                    assert sent.wait(2)
                    if i == 1:
                        retire = live.close

                        def resume(seconds, process=live.process, retire=retire):
                            process.send_signal(signal.SIGCONT)
                            retire(seconds)

                        with patch.object(live, "close", resume):
                            last = change()
                        assert live.process.returncode == 0
                    else:
                        last = change()
                        assert live.process.returncode == -signal.SIGKILL
                    rejected(pending.result)
            else:
                last = change()
            assert last == bundle.current(deployment) and last["generation"] == i + 1
            assert last["version"] == bundle.read(target / bundle.MANIFEST)["version"]
            assert last["path"] not in paths
            paths.add(last["path"])
            live = host.live
            assert live is not None
            maps = Path(f"/proc/{live.process.pid}/maps").read_text().splitlines()
            libraries = {
                line.split(maxsplit=5)[5] for line in maps if "libbrownie.so.5" in line
            }
            assert libraries == {
                str(deployment / last["path"] / "native/lib/libbrownie.so.5")
            }
            seq = (i + 1) * 10
            rejected(lambda seq=seq: host.request(seq - 1, {"r0": {"x": 2147483647}}))
            result = host.request(seq, {"r0": {"x": i}})
            assert result == {"id": seq, "generation": i + 1, "values": [str(i + 1)]}
            assert seq not in accepted
            accepted.add(seq)
            with patch.object(live, "exchange", wraps=live.exchange) as calls:
                rejected(lambda seq=seq: host.request(seq, inputs))
                calls.assert_not_called()
        assert len(paths) == len(accepted) == 100
    finally:
        host.close()
    print(
        "PASS 100 isolated session switches, stale race, rejected evidence, failed approval, late reply, cancellation and rollback",
        flush=True,
    )


def rehearse(candidate, previous, root):
    deployment = root / "deployment"
    deployment.mkdir()
    # Seed a previously verified installation, which may predate these verifiers.
    seed = deployment / "releases/session-seed"
    seed.mkdir(parents=True)
    old_hash = bundle.digest(previous / bundle.MANIFEST)
    old = bundle.validate(previous, old_hash, fresh=False)
    for part in bundle.PARTS:
        shutil.copytree(previous / part, seed / part, symlinks=True)
    shutil.copyfile(previous / bundle.MANIFEST, seed / bundle.MANIFEST)
    prior = {
        "version": old["version"],
        "path": "releases/session-seed",
        "sha256": old_hash,
        "previous": None,
    }
    (seed / "session.json").write_text(json.dumps(prior))
    link = deployment / "current"
    link.symlink_to(prior["path"])
    sha = bundle.digest(candidate / bundle.MANIFEST)
    new = bundle.validate(candidate, sha, fresh=True)
    copy = root / "copy"
    shutil.copytree(candidate, copy, symlinks=True)

    def activate():
        return bundle.switch(deployment, sha, copy)

    rejected(lambda: bundle.switch(deployment, "0" * 64, copy))
    for name in (
        "web/worker.mjs",
        "web/typed-worker.mjs",
        "web/fairyc.wasm",
        "web/scalar.wasm",
        "native/receipt.json",
        "reference/schemas/v5/tick-replay.schema.json",
    ):
        path = copy / name
        original = path.read_bytes()
        incoming = (seed / name).read_bytes() if (seed / name).exists() else b""
        path.write_bytes(incoming if incoming != original else original + b"\n")
        rejected(activate)
        assert link.resolve() == seed
        path.write_bytes(original)
    with patch.object(bundle, "fingerprint", return_value={}):
        rejected(activate)
    with patch.object(Path, "replace", side_effect=OSError("pointer failure")):
        rejected(activate)
    assert list((deployment / "releases").iterdir()) == [seed]
    assert bundle.current(deployment) == prior
    print("PASS mixed files, stale verification and interrupted activation", flush=True)

    state = activate()
    active = link.resolve(strict=True)
    assert active != seed and state["version"] == new["version"]
    assert bundle.current(deployment) == state
    assert bundle.validate(active, sha, fresh=True) == new
    assert bundle.validate(seed, old_hash, fresh=False) == old
    smoke(active)
    rejected(lambda: bundle.switch(deployment, "0" * 64))
    assert link.resolve() == active
    restored = bundle.switch(deployment, old_hash)
    fresh = link.resolve(strict=True)
    assert fresh not in (active, seed) and restored["previous"]["path"] == state["path"]
    assert bundle.validate(fresh, old_hash, fresh=False) == old
    assert bundle.validate(active, sha, fresh=True) == new
    smoke(fresh)
    print(
        "PASS new sessions",
        prior["version"],
        "->",
        state["version"],
        "->",
        restored["version"],
        flush=True,
    )

    transitions(candidate, previous, deployment, root)
    fresh = link.resolve(strict=True)

    # Model a build with consistent packaging hashes but a Worker that fails at startup.
    worker = copy / "web/worker.mjs"
    worker.write_text('throw Error("Worker startup failure fixture");\n')
    record = copy / "web/build.json"
    obj = bundle.read(record)
    obj["sha256"]["worker.mjs"] = bundle.digest(worker)
    record.write_text(json.dumps(obj))
    try:
        bundle.verify(copy)
    except subprocess.CalledProcessError as exc:
        assert exc.cmd[0] == "node" and Path(exc.cmd[1]).name == "verify.cjs", exc
    else:
        raise AssertionError("broken Worker passed Chrome")
    assert not (copy / bundle.MANIFEST).exists()
    rejected(activate)
    assert link.resolve() == fresh
    print("PASS failed Chrome invalidates approval and preserves current")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--previous", type=Path)
    args = parser.parse_args()
    candidate = args.candidate.resolve(strict=True)
    previous = args.previous.resolve(strict=True) if args.previous else candidate
    links = [
        bundle.ROOT / "build" / name for name in ("sdk5", "sdk5-reference", "web5")
    ]
    before = [os.readlink(p) if p.is_symlink() else None for p in links]
    with tempfile.TemporaryDirectory() as tmp:
        rehearse(candidate, previous, Path(tmp))
    assert before == [os.readlink(p) if p.is_symlink() else None for p in links]


if __name__ == "__main__":
    main()
