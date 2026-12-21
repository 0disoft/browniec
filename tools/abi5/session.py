"""Opt-in, single-owner native tick host for reviewed, immutable bundles."""

import hashlib
import json
import runpy
import subprocess
import sys
import threading
from contextlib import ExitStack
from pathlib import Path

from abi5 import bundle
from abi5.bundle import require


def identity(obj):
    return hashlib.sha256(
        json.dumps(obj, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


def serve(sdk, rules):
    # Only load one engine per interpreter. Never resolve a moving link here.
    sys.path.insert(0, str(sdk / "bin"))
    cli = runpy.run_path(str(sdk / "bin/brownie"))
    import tick_replay

    with ExitStack() as stack:
        lib, api = cli["open_sdk"](sdk)
        document, resolve, run = cli["replay_runtime"](lib, api, stack)
        init = json.loads(input())
        tick = init["tick"]
        names = tick_replay.validate_tick(tick, cli["BATCH_MAX"])
        plans = {}
        for name in names:
            folder = rules / name
            docs = {
                n: document(folder / (n + ".json"))
                for n in ("project", "policy", "run", "deployment")
            }
            src = cli["read"](cli["member"](folder, docs["project"]["source"], "brc"))
            require(
                identity([docs, hashlib.sha256(src).hexdigest()])
                == init["rules"][name],
                "unreviewed rule",
            )
            plans[name] = resolve(folder)
        events = []
        probe = tick_replay.execute(tick, plans, init["inputs"], run, events)
        require(
            probe["committed"] and identity([probe, events]) == init["probe"],
            "representative tick failed",
        )
        print(json.dumps({"ready": True}), flush=True)
        for line in sys.stdin:
            request = json.loads(line)
            result = tick_replay.execute(tick, plans, request["inputs"], run)
            print(json.dumps({"id": request["id"], "result": result}), flush=True)


class Session:
    def __init__(self, folder, rules, init):
        self.idle = threading.Event()
        self.idle.set()
        self.process = subprocess.Popen(
            [
                sys.executable,
                "-B",
                "-m",
                "abi5.session",
                str(folder / "native"),
                str(rules),
            ],
            cwd=bundle.TOOLS,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        )
        try:
            require(self.exchange(init) == {"ready": True}, "session approval failed")
        except BaseException:
            self.close()
            raise

    def exchange(self, obj):
        stream = self.process.stdin
        output = self.process.stdout
        assert stream is not None and output is not None
        timer = threading.Timer(10, self.process.kill)
        timer.start()
        try:
            stream.write(json.dumps(obj) + "\n")
            stream.flush()
            line = output.readline()
            require(line, "session stopped")
            return json.loads(line)
        finally:
            timer.cancel()

    def close(self, seconds=0):
        if not self.idle.wait(seconds):
            self.process.kill()
        else:
            assert self.process.stdin is not None
            self.process.stdin.close()
        try:
            self.process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        for stream in (self.process.stdin, self.process.stdout):
            if stream is not None:
                stream.close()


def evidence(plan, report, suite, base):
    require(
        report["schema"] == "brownie.tick-suite-report/1"
        and report["mode"] == "sdk"
        and report["eligible"] is True
        and report["first_blocker"] is None
        and report["sha256"]
        == identity({k: v for k, v in report.items() if k != "sha256"})
        and report["sha256"] == plan["report"],
        "unapproved report",
    )
    bindings = report["bindings"]
    require(
        identity(suite) == bindings["suite"] and "native" in suite["required_targets"],
        "wrong suite",
    )
    rows = {(r["target"], r["id"]): r for r in report["results"]}
    require(
        len(rows)
        == len(report["results"])
        == report["denominator"]
        == len(suite["cases"]) * len(suite["required_targets"]),
        "incomplete report",
    )
    selected = None
    for entry in suite["cases"]:
        for target in suite["required_targets"]:
            row = rows[target, entry["id"]]
            require(
                row["required"] is entry["required"]
                and (not entry["required"] or row["status"] == "matched"),
                "blocked case",
            )
        if entry["id"] == plan["case"] and entry["required"]:
            selected = entry
    if selected is None:
        raise ValueError("required probe missing")

    def load(name):
        require(Path(name).name == name, "invalid probe reference")
        obj = bundle.read(base / name)
        require(identity(obj) == bindings["files"][name], "probe changed")
        return obj

    case = load(selected["case"])
    inputs = load(selected["inputs"])
    return bindings, {
        "tick": case["tick"],
        "inputs": inputs,
        "probe": rows["native", plan["case"]]["candidate_digest"],
    }


class Host:
    """One router per deployment. Request IDs increase across all switches."""

    def __init__(self, root):
        self.root = root.resolve()
        self.lock = threading.Lock()
        self.writer = threading.Lock()
        self.live = None
        self.state = None
        self.last = 0

    def change(
        self, plan_file, approved, report_file, suite_file, rules, candidate=None
    ):
        with self.writer:
            plan = bundle.read(plan_file)
            require(
                identity(plan) == approved
                and plan["schema"] == "brownie.transition/1"
                and plan["action"] == ("activate" if candidate else "rollback"),
                "unapproved transition",
            )
            require(
                type(plan["generation"]) is int and plan["generation"] >= 0,
                "invalid generation",
            )
            drain = plan["drain_ms"]
            require(type(drain) is int and 0 <= drain <= 60000, "invalid drain")
            bindings, init = evidence(
                plan,
                bundle.read(report_file),
                bundle.read(suite_file),
                suite_file.parent,
            )
            engines = bindings["engines"]["native"]
            pending = None
            gate = ExitStack()

            def guard(old):
                require(
                    old
                    and (self.state is None or self.state == old)
                    and old["path"] == plan["current_path"]
                    and old.get("generation", 0) == plan["generation"]
                    and old["sha256"] == plan["current"],
                    "stale session",
                )
                if "rules" in old:
                    require(
                        old["rules"] == bindings["rules"]["active"],
                        "wrong active rules",
                    )
                info = bundle.validate(
                    self.root / old["path"], plan["current"], fresh=False
                )
                require(
                    identity(info["receipts"]["native"]) == engines["active"],
                    "wrong active engine",
                )

            def prepare(dest, state):
                nonlocal pending
                require(
                    identity(bundle.read(dest / "native/receipt.json"))
                    == engines["candidate"],
                    "wrong target engine",
                )
                state.update(
                    generation=plan["generation"] + 1,
                    transition=approved,
                    report=plan["report"],
                    rules=bindings["rules"]["candidate"],
                )
                pending = Session(
                    dest,
                    rules.resolve(),
                    {**init, "rules": bindings["rules"]["candidate"]},
                )
                gate.enter_context(self.lock)

            try:
                state = bundle.switch(
                    self.root,
                    plan["target"],
                    candidate.resolve() if candidate else None,
                    guard=guard,
                    prepare=prepare,
                )
            except BaseException:
                if pending is not None:
                    gate.close()
                    pending.close()
                raise
            old = self.live
            self.live, self.state = pending, state
            gate.close()
            if old:
                old.close(drain / 1000)
            return dict(state)

    def request(self, seq, inputs):
        with self.lock:
            live = self.live
            state = self.state
            if live is None or state is None:
                raise ValueError("no live session")
            require(
                live.idle.is_set() and type(seq) is int and seq > self.last,
                "busy or stale request",
            )
            live.idle.clear()
            self.last = seq
        try:
            response = live.exchange({"id": seq, "inputs": inputs})
            with self.lock:
                require(
                    self.live is live
                    and response["id"] == seq
                    and response["result"]["committed"] is True,
                    "discarded result",
                )
                return {
                    "generation": state["generation"],
                    "id": seq,
                    "values": response["result"]["values"],
                }
        finally:
            live.idle.set()

    def close(self):
        with self.writer:
            with self.lock:
                old, self.live = self.live, None
            if old:
                old.close()


if __name__ == "__main__":
    try:
        serve(Path(sys.argv[1]), Path(sys.argv[2]))
    except (ValueError, OSError, KeyError, TypeError, OverflowError):
        sys.exit("session approval or tick execution failed")
