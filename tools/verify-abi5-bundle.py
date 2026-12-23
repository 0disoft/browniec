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
    observations = []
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
            library_hash = bundle.digest(Path(next(iter(libraries))))
            assert library_hash == bundle.read(target / "native/receipt.json")["librarySha256"]
            assert last["sha256"] == plan["target"]
            observations.append({
                "generation": last["generation"], "action": plan["action"],
                "manifest": last["sha256"], "path": last["path"],
                "library": library_hash, "report": report["sha256"],
            })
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
    return {"forward": reports[0], "reverse": reports[1], "sessions": observations}


def upgrade_workers(candidate, deployment, root, prior, sha):
    """Replay using both packaged CLIs and pin real Workers through rollback."""
    from select import select

    linked = prior["version"] == "3.60.0"
    shared = prior["version"] == "3.50.0"
    seed = deployment / prior["path"]
    old_hash = prior["sha256"]

    def save(name, obj):
        (root / name).write_text(json.dumps(obj))

    def call(folder, *args):
        return json.loads(
            subprocess.check_output(
                [folder / "native/bin/brownie", *args], cwd=root, timeout=20
            )
        )

    save("ranges.json", {"x": {"min": 0, "max": 10}})
    save("inputs.json", {"row": {"x": 10, "dx": -3}})
    save(
        "tick.json",
        {
            "schema": "brownie.tick/1",
            "fuel": "5",
            "steps": [{"plan": "move", "input": "row", "cap": 5, "previous": None}],
        },
    )

    def approve(folder, name, generation):
        dest = root / name / "move"
        dest.parent.mkdir()
        call(
            folder,
            "prepare",
            folder / "native/examples/move_x_v1.brc",
            "--output",
            dest,
            "--require-proof",
            "--generation",
            str(generation),
            "--fuel",
            "5",
            *(["--ranges", "ranges.json"] if generation == 2 else []),
        )
        policy = bundle.read(dest / "policy.draft.json")["policy"]
        assert policy["capabilities"] == [] and policy["generation"] == generation
        assert policy.get("ranges") == (
            bundle.read(root / "ranges.json") if generation == 2 else None
        )
        save(dest / "policy.json", policy)
        return {
            "source": (dest / "move_x_v1.brc").read_text(),
            "policy": policy,
            "deployment": bundle.read(dest / "deployment.json"),
            "run": bundle.read(dest / "run.json"),
        }

    def replay(folder, active, target):
        result = call(
            folder,
            "tick-replay",
            "case.json",
            active,
            target,
            "--inputs",
            "inputs.json",
        )
        assert result["reproduced"] and result["classification"] == "equal", result
        assert result["active"] == result["candidate"] == record["observed"]

    original = approve(seed, "original", 1)
    reviewed = approve(candidate, "reviewed", 2)
    record = call(
        seed, "tick-record", "tick.json", "original", "--inputs", "inputs.json"
    )
    assert record["observed"]["values"] == ["7"] and record["observed"]["spent"] == 5
    save("case.json", record)
    replay(candidate, "original", "reviewed")
    print(
        f"PASS {prior['version']} tick-record and candidate tick-replay, value 7 and Fuel 5",
        flush=True,
    )

    driver = bundle.ROOT / "tests/consumers/upgrade.cjs"
    with subprocess.Popen(
        ["node", driver],
        cwd=deployment,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    ) as chrome:

        def probe(state, action, expected, grant=None):
            sink, source = chrome.stdin, chrome.stdout
            assert sink is not None and source is not None
            sink.write(
                json.dumps({"path": state["path"], "action": action, "grant": grant})
                + "\n"
            )
            sink.flush()
            if not select([source], [], [], 30)[0]:
                chrome.kill()
                raise TimeoutError("browser rehearsal stalled")
            line = source.readline()
            assert line and json.loads(line) == expected, (line, expected)

        probe(prior, "open", [1], original)

        if linked:
            def refuse_invalid_grant(folder, state):
                invalid = {**reviewed, "run": {**reviewed["run"], "deployment_digest": "0" * 64}}
                probe(state, "unsupported", "unsupported", invalid)
                raise ValueError("candidate grant rejected")

            try:
                bundle.switch(deployment, sha, candidate, prepare=refuse_invalid_grant)
            except ValueError as exc:
                assert str(exc) == "candidate grant rejected"
            else:
                raise AssertionError("invalid candidate published")
            assert bundle.current(deployment) == prior
            assert list((deployment / "releases").iterdir()) == [seed]
            probe(prior, "check", [1])
            print("PASS rejected candidate kept the previous link and Worker", flush=True)

        def stage(folder, state):
            replay(folder, "original", "reviewed")
            probe(state, "open", [1, 2], reviewed)
            if linked:
                probe(state, "linked", "linked", reviewed)
            if shared:
                probe(state, "shared", "deferred")

        active = bundle.switch(deployment, sha, candidate, prepare=stage)
        assert bundle.current(deployment) == active
        assert active["sha256"] == sha and active["previous"]["path"] == prior["path"]
        probe(active, "relax", [1, 2], reviewed)
        rejected(lambda: bundle.switch(deployment, "0" * 64))
        assert bundle.current(deployment) == active
        probe(active, "check", [1, 2])
        print(
            "PASS promotion, rejected range widening, policy downgrade and wrong rollback digest",
            flush=True,
        )

        unavailable = "shared Fuel unavailable" if shared else "policy/5 unavailable"
        if linked:
            unavailable = "linked session unavailable"

        def incompatible(_folder, state):
            if linked:
                probe(state, "no_linked", "unsupported")
            elif shared:
                probe(state, "no_shared", "unsupported")
            else:
                probe(state, "unsupported", "unsupported", reviewed)
            raise ValueError(unavailable)

        try:
            bundle.switch(deployment, old_hash, prepare=incompatible)
        except ValueError as exc:
            assert str(exc) == unavailable
        else:
            raise AssertionError("unsupported rollback published")
        assert bundle.current(deployment) == active
        probe(active, "check", [1, 2])
        assert set((deployment / "releases").iterdir()) == {
            seed,
            deployment / active["path"],
        }

        # Separate operator decision to restore the original rule, with a new grant.
        restored_grant = None

        def restore(folder, state):
            nonlocal restored_grant
            grant = restored_grant = approve(folder, "restored", 3)
            assert grant["deployment"] == original["deployment"]
            assert {**grant["policy"], "generation": 1} == original["policy"]
            replay(folder, "original", "restored")
            probe(state, "open", [1, 2, 3], grant)

        restored = bundle.switch(deployment, old_hash, prepare=restore)
        assert bundle.current(deployment) == restored
        assert (
            restored["sha256"] == old_hash and restored["version"] == prior["version"]
        )
        bundle.validate(deployment / restored["path"], old_hash, fresh=False)
        bundle.validate(deployment / active["path"], sha, fresh=True)
        assert (
            restored["previous"]["path"] == active["path"]
            and restored["path"] != prior["path"]
        )
        probe(restored, "check", [1, 2, 3])
        if linked:
            probe(restored, "no_linked", "unsupported", grant=restored_grant)
            probe(active, "linked", "linked", reviewed)
            print("PASS 3.60 independent tick, linked rejection, stale plan and snapshot rejection", flush=True)
        if shared:
            probe(restored, "no_shared", "unsupported")
            probe(active, "shared", "deferred")
        assert chrome.stdin is not None
        chrome.stdin.close()
        assert chrome.wait(timeout=15) == 0
    print(
        f"PASS unsupported rollback blocked, explicit reapproval, fresh {prior['version']} session and retained plans",
        flush=True,
    )


def rehearse(candidate, previous, root, *, upgrade=False):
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
        *(["web/typed-batch.mjs", "web/typed-cells.mjs"] if upgrade else []),
        "web/worker-compat.mjs",
        "web/typed-replay.mjs",
        "web/typed-client.d.mts",
        "web/sprite_batch_v2.json",
        "native/schemas/v5/worker-snapshot.schema.json",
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

    if upgrade:
        if prior["version"] != upgrade:
            raise ValueError(f"expected a verified {upgrade} previous bundle")
        upgrade_workers(copy, deployment, root, prior, sha)
        return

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

    evidence = transitions(candidate, previous, deployment, root)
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
    return {"schema": "brownie.rehearsal/1", "previous": old_hash, "candidate": sha,
            "restored": restored["sha256"], **evidence}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--previous", type=Path)
    parser.add_argument("--evidence", type=Path, help="save both replay reports and 100 session identities")
    group = parser.add_mutually_exclusive_group()
    group.add_argument(
        "--upgrade-from-360",
        dest="upgrade",
        action="store_const",
        const="3.60.0",
        help="test linked sessions and explicit fallback to independent ticks",
    )
    group.add_argument(
        "--upgrade-from-350",
        dest="upgrade",
        action="store_const",
        const="3.50.0",
        help="test shared Fuel and rollback to a fresh compatible Worker",
    )
    group.add_argument(
        "--upgrade-from-340",
        dest="upgrade",
        action="store_const",
        const="3.40.0",
        help="exercise 3.40 replay, policy constraints and rollback with live Workers",
    )
    args = parser.parse_args()
    if not __debug__:
        parser.error("bundle rehearsals require Python assertions")
    if args.evidence and (args.upgrade or args.evidence.exists()):
        parser.error("--evidence requires the full switch test and a new output path")
    if args.upgrade and not args.previous:
        parser.error("upgrade requires --previous")
    candidate = args.candidate.resolve(strict=True)
    previous = args.previous.resolve(strict=True) if args.previous else candidate
    links = [
        bundle.ROOT / "build" / name for name in ("sdk5", "sdk5-reference", "web5")
    ]
    before = [os.readlink(p) if p.is_symlink() else None for p in links]
    with tempfile.TemporaryDirectory() as tmp:
        evidence = rehearse(candidate, previous, Path(tmp), upgrade=args.upgrade)
    assert before == [os.readlink(p) if p.is_symlink() else None for p in links]
    if args.evidence:
        with args.evidence.open("x") as stream:
            json.dump(evidence, stream, indent=2)
            stream.write("\n")


if __name__ == "__main__":
    main()
