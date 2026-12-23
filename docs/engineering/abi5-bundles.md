# Verified local SDK bundles in 3.40

Use a trusted Ubuntu AMD64 checkout and the [web toolchain](abi5-web.md).
All commands are local. There is no upload, public release or automatic
activation. The default builders still update build/sdk5, build/sdk5-reference
and build/web5 for development. The bundle commands leave those links alone.
The repository's ./brownie wrapper follows the development link.

See the [3.70 handoff](abi5-370-handoff.md) for the two-archive check,
linked Worker compatibility and rollback rehearsal from a 3.60 installation.

## Stage and verify

Choose an unused directory. Run from the repository root.

```sh
candidate=build/candidates/3.40-01
python3 -B tools/abi5-bundle.py build "$candidate"
python3 -B tools/abi5-bundle.py verify "$candidate"
```

In a configured [language 24 workspace](../../tools/abi5/fc24/README.md), the bundle command selects the development kit automatically. For the legacy language 21 workflow use either the
wrapper or these commands. Keep .build for the staged engine checks.

```sh
python3 -B tools/build-abi5.py --candidate "$candidate"
python3 -B tools/build-abi5.py --reference --candidate "$candidate"
python3 -B tools/web/build.py --candidate "$candidate"
```

Verification checks the build contract, relocated SDK, Chrome and Linux
reference comparisons. The browser checks use explicit paths. To diagnose
a candidate without issuing an approval manifest, run individual checks.

```sh
python3 -B tools/web/verify-build.py --candidate "$candidate"
/usr/bin/python3 -B tools/verify-abi5.py "$candidate/native"
node tools/web/verify.cjs --sdk "$candidate/native" --web-dir "$candidate/web"
python3 -B tools/verify-abi5-reference.py "$candidate/native" "$candidate/reference" --web-dir "$candidate/web"
```

Only the complete verify command writes bundle.json. It invalidates the
previous result before starting, compares the payload before and after
the checks, and publishes the manifest by rename. A failure requires a
fresh verification. Review both SDK receipts, web build identity, file
hashes and modes, schema files, capabilities, unsupported profiles,
test summaries and verifier hashes. Freshness is based on content and
verification code. The UTC timestamp is informational. Keep the reviewed
manifest SHA-256 separately. A digest does not authenticate its issuer.
Use operator-owned directories, trusted inputs and one writer. The tool
uses advisory locks and makes no power-loss durability guarantee.

## Per-target evidence in 3.41

The additive target_declarations field contains the packaged brownie.targets/1
document. The target_verification field partitions every target's vector IDs
into verified, unsupported and unverified. Native supplies the observed
baseline. Reference, scalar, direct, worker and (since 3.44) typed-worker
must agree on every eligible
event. A missing event or comparison error aborts verification. Unsupported
means explicitly outside the declared interface or fixed source set.
Typed Worker checks both ordinary and packed calls against the same
events. Supplemental unsigned boundary checks do not change the 33 IDs.
Single-worker movement also requires [full event parity](abi5-370-single-worker.md)
for add, subtract and overflow. Its other 30 vectors remain unsupported.
Older manifests retain their original unverified entries.

The older capabilities.web_unsupported field still lists only direct
scalar exclusions. Older bundles without the two new fields have no
per-target evidence. Edit tools/abi5/spec/targets.json and run
`python3 -B tools/abi5/contracts.py --write` before rebuilding all parts.
The generator checks every parity profile and derives the C and JavaScript
type tables from ABI tags in contract.json.

## Explicit local switch

Supply the digest approved by the operator. Keep the installation root
separate from the candidate tree. The following examples assume the
operator has set REVIEWED_SHA256 and later PREVIOUS_SHA256 explicitly.

```sh
root=build/local-deployment
python3 -B tools/abi5-bundle.py activate "$candidate" --root "$root" --approve "$REVIEWED_SHA256"
python3 -B tools/abi5-bundle.py status --root "$root"
```

Activation validates the reviewed files and verifier fingerprint, copies
the native, reference and web payloads into a new directory under releases,
then checks the copy before replacing the single current symlink. Keep
published files immutable. Neither execution defaults nor performance
options are switched by this command. The reusable native workspace and
single-Worker movement remain opt-in.

Resolve current once when creating a session. Use that fixed path for the
native library, schemas, Worker entry points and JS imports. Serve the web
directory at a URL containing the session directory name. Never serve
successive module requests from the mutable current URL. Load one Linux
profile per process. Stop admitting work on the old session, drain or
cancel outstanding ticks, then close Workers and drop old plans. The
embedding host owns this lifecycle. A symlink switch cannot interrupt
already loaded code.

## Rollback

Review the previous entry returned by status and confirm its approved
digest. Rollback validates that historical payload against its saved
manifest, even if the current checkout has newer verifiers. It copies
the prior bundle to a fresh session directory and replaces current.
The displaced release becomes the next rollback target. All older
directories remain available to pinned sessions.

```sh
python3 -B tools/abi5-bundle.py rollback --root "$root" --approve "$PREVIOUS_SHA256"
```

Start a new process or Worker and approve the selected rules again using
the appropriate policy. Do not reuse handles or replay interrupted work.
An SDK rollback has no effect on external side effects.

## Rehearsal

```sh
python3 -B tools/verify-abi5-bundle.py "$candidate" --previous "$previous"
```

Use a trusted previously verified bundle. Omit --previous to rehearse
with two copies of the candidate. The test uses a temporary installation,
runs Chrome against switched and restored paths, and deliberately breaks
a Worker in a disposable copy. Its failed Chrome subprocess is expected.
No real installation is changed.

### Upgrade from the staged 3.40.0 bundle

Use this separate mode with the verified 3.40.0 directory and a current
verified candidate. Both must be trusted. Check the manifest digests against
the reviewed copies before running the drill. Use the Chrome and Playwright
environment from the [web guide](abi5-web.md).

```sh
python3 -B tools/verify-abi5-bundle.py "$candidate" --previous "$previous" --upgrade-from-340
```

The drill uses a temporary installation. It rejects damaged payloads,
incorrect digests, stale verification and interrupted publication. The 3.40
CLI records the movement tick (10 plus −3). The candidate replays it before
publication and must reproduce the value 7 and Fuel 5. Chrome keeps the
original Worker running and checks a second approval with x in [0, 10].
Both widening that interval and deleting the constraint must fail at the
same generation. A request with x = 11 must still be denied.

The 3.40 Worker cannot load policy/5. Its rejection must leave the candidate
active and remove the failed staging directory. The fixture separately
approves the original policy at generation 3, verifies a new 3.40 Worker
before rollback and exercises all three pinned plans afterwards. This is a
simulated authorization for this test rule only. Never strip constraints to
make an older SDK accept a policy. The standard 100-transition session drill
requires newer replay APIs and remains a separate command.

## Ubuntu rehearsal, 3.40.0

The staged 3.40.0 Linux AMD64 candidate passed 52 SDK checks, the
build contract, Chrome 159.0.8154.112 and all supported comparisons
(33 reference, 32 typed web, seven each for direct and Worker movement).
Typed web u64 remains unsupported. The verified manifest SHA-256 was
`6a42b2decedff016589edbaac9c605289ac165aef41480ad8e928e4a3539add6`.
A fresh run produces a new timestamp and digest.

A disposable rehearsal used the previous 3.39.0 payload with its
matching source and the path-aware verifiers. It switched to 3.40.0
and rolled back to a new 3.39.0 directory. Chrome approved new plans
on each switched path. Mixed files, a stale verification fingerprint,
pointer replacement failure and Worker startup failure all blocked
activation. Development links stayed unchanged. Long-running host
session draining and remote deployment were outside the rehearsal.

## Optional guarded host transition (3.50)

Use one long-lived owner per local deployment on Linux. Keep all sessions,
prepared rules and suite files immutable. Never mix direct link management
with a running host. The earlier activate and rollback commands manage files
only. The opt-in Python host in `tools/abi5/session.py` runs one native tick
shape in a separate process per session. It requires both SDKs to expose
the packaged 3.49 replay runtime.

1. Verify the candidate bundle. Use its CLI to run
   `tick-replay --suite suite.json rules rules --active-sdk OLD --candidate-sdk NEW`.
   Require native and select a required case with a committed result. Review the
   suite, rule approvals, report and both manifests. Record the reverse report
   separately with OLD and NEW exchanged for a possible rollback.
2. Create a separate JSON plan like the following. The manifest digests are
   SHA-256 of exact file bytes. The report field uses its canonical sha256.
   Use the current session path and generation from status, defaulting to zero
   for a legacy installation. Review the plan and supply its canonical SHA-256
   from a trusted channel. Hashes alone do not establish trust.

```json
{
  "schema": "brownie.transition/1",
  "action": "activate",
  "generation": 0,
  "current_path": "releases/session-seed",
  "current": "<current manifest digest>",
  "target": "<candidate manifest digest>",
  "report": "<approved SDK report digest>",
  "case": "move",
  "drain_ms": 1000
}
```

3. With PYTHONPATH=tools, use the host API below. All path arguments are
   pathlib paths. Canonical hashes use abi5.session.identity. The session
   receipt stores the plan and report digests outside the bundle manifest.
   The plan only covers this exact current session, including its path.

```python
from abi5.session import Host

host = Host(root)
try:
    state = host.change(plan, approved_digest, report, suite, rules, candidate)
    result = host.request(1, {"r0": {"x": 2}})
    # Check generation again at any asynchronous external commit boundary.
    print(result)
finally:
    host.close()
```

A single request may be in flight per process. Use strictly increasing
integer IDs, including after a rejected execution. The host never retries
or transfers a request. It checks current under the deployment lock, copies
the verified payload, starts a fresh interpreter, prepares the reviewed rules
and compares the probe including its event digest before replacing current.
Failure before replacement discards the new session. Admission pauses at
the pointer swap. A displaced process may finish within drain_ms (0–60000)
or be killed. Its late replies are discarded. A 10-second transport watchdog
terminates an unresponsive child.

For compensation, review a new plan with action rollback, the updated path
and generation, reversed digests and the reverse report. Call change without
the candidate argument. This creates a new process with fresh approvals.
After a crash inspect current and reconcile with external state before
issuing a new transition. Request IDs are local to this host lifetime.
File replacement, process routing and external writes do not form a single
transaction. Persist deduplication keys and compensate external effects
in the application when needed.

The C and Rust game_tick_v1 examples accept --session. Launch a new binary
with its library search path pinned to each immutable native/lib directory.
Read the committed probe before sending tick lines. EOF retires the process.
The probe runs against a disposable world. In a browser import movementHost
from session.mjs, then call change(expectedGeneration, immutableModuleURL,
drainMs) with the reviewed brownie.mjs URL. Use advance(id, positions,
changes, modes, fuel) and close(). Rollback uses a fresh Worker at the
previous URL. The examples illustrate independent session lifetimes. The
application must check its reviewed plan before launching them. Native
suite evidence does not certify a browser workload.

### Ubuntu rehearsal, 3.50.0

The Linux AMD64 candidate passed 57 SDK checks, the web build contract,
Chrome 159.0.8154.112 and supported parity comparisons. A temporary deployment
alternated between 3.49.0 and 3.50.0 for 100 guarded transitions using a
synthetic increment rule. Each process mapped only the selected session's
library. All 100 accepted requests had the expected generation and result.
Duplicate IDs never reached the engine, and overflow, delayed and cancelled
results were discarded. Two competing transitions produced one winner.
Changed evidence, a rejected rule and a failed link replacement preserved
the running path. The 100-switch measurement covers the native Python
host. C, Rust and browser session examples have separate smoke checks.

## External consumer smoke test

Use a trusted Linux AMD64 SDK with Rust ticks and typed Worker batches.
Install GCC, Cargo, Python with the tarfile data filter, Node.js, Playwright
and Chrome. Make Playwright available to Node outside the checkout with
NODE_PATH. Use the same verified candidate for both payloads.

```sh
python3 -B tools/verify-abi5-consumers.py "$candidate"
```

The command archives only native/ and web/ and extracts them under /tmp.
To test an existing SDK archive, supply its path instead. The archive must
contain these two directories at the top level. For example, from a verified
candidate you can produce a local test archive with the following commands.

```sh
tar -C "$candidate" -czf build/consumer-sdk.tar.gz native web
python3 -B tools/verify-abi5-consumers.py build/consumer-sdk.tar.gz
```

The harness checks notices, headers, browser file hashes and the native
library identity. It compiles the packaged C example and a separate offline
Cargo application with a path dependency on the unpacked Rust binding.
Chrome loads modules over localhost from web/ only. All three consumers
use move_x_v1. The Worker test also cancels a batch, recovers the approval,
rejects the stale plan, commits 1,000 rows and checks that an overflow
publishes no partial results. No development link or active session changes.
The smoke test executes SDK code. Verify the archive's provenance separately.

### Upgrade from 3.50.0 to 3.60.0

Use a verified 3.50.0 bundle for previous. The 3.60 verification also
needs tsc on PATH and jsonschema for /usr/bin/python3. The consumer check
creates a native + web tarball, extracts it to a separate directory and
runs the packaged CLIs, declarations, browser example and replay there.

```sh
python3 -B tools/verify-abi5-bundle.py "$candidate" --previous "$previous" --upgrade-from-350
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$candidate" > ticks.jsonl
```

Choose CPU IDs available on the measurement host. Keep unrelated builds
out of the timing interval. The upgrade drill requires the host guard
from the new SDK to refuse both shared modes on the old declaration.
A separate decision to restore the compatible row policy creates a new
Worker with its own approved generation. The retained candidate still
defers the second call with five total Fuel. See the
[3.60 handoff](abi5-360-handoff.md) for scope, timings and limitations.

## Fairy 4.38 Linux migration candidate

Use the isolated language 24 path with the exact Linux consumer kit from
the reviewed 4.38 tag. The kit supplies the published compiler plus the
matching reference and web adapter, its two reviewed web descriptors
and support files. The public compiler archive alone lacks that adapter.
Use the Emscripten version from the review and the existing ABI 5 Linux
prerequisites. Keep the matching Fairy Git objects available. Use a new
absolute directory, never a live SDK or an installed release.

~~~sh
set -eo pipefail
python3 -B tools/abi5-bundle.py build "$CANDIDATE" --fairy-kit "$KIT"
python3 -B tools/verify-abi5-fc24.py "$CANDIDATE"
python3 -B tools/abi5-bundle.py verify "$CANDIDATE"
sha256sum "$CANDIDATE/bundle.json"
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -C "$CANDIDATE" -cf - native web | gzip -n > "$ARCHIVE"
python3 -B tools/verify-abi5-consumers.py "$ARCHIVE" --report "$SAMPLES"
~~~

The native build checks the full host release lock. The adapter checks a
separate, pinned serialization of the same source graph without the native
release entry. Both source trees must match the reviewed engine digest.
The reference SDK is linked from the new reference object and the same
host inputs. Both Wasm modules are rebuilt. The verification-only P0
assembly is not a deployment candidate. The integrated verifier checks
the pinned host, reference and web artifacts, then records fresh SDK,
Chrome, parity and unpacked consumer results. Keep the full staged tree
for rehearsal. The two-part archive is for consumers only. A successful
build or rehearsal does not establish independent operator acceptance.
