# Fairy C migration approval and recovery · stage 10

## Development and release decisions

Linux AMD64 development may use the pinned Fairy C v4.43.0 language 24
profile for ABI 5. Keep the [frozen kit](abi5-370-baseline.md) and the
legacy toolchain available for recovery. This decision covers local
development only. It grants no deployment or publication approval.

Track G08 as a performance observation. Keep the original 5% signal and
the raw controls for investigation. A timing threshold alone does not
block development or prove a regression. The four Chrome rechecks used
identical executable assets and noisy same-build controls. Keep watching
single-row stop/fuelBatch and 1000-row bytes/session in particular.
Investigate reproducible regressions against workload budgets.

Independent operator acceptance is deferred until **before formal release**.
A separate operator must authenticate and reproduce the exact release
candidate. Local checks do not satisfy this requirement. Complete the
review sheet and obtain separate authorization before production use.

## Approval record

Copy the [blank gate sheet](abi5-370-migration-gates.csv) per candidate.
Record source commit, compiler revision and artifact hash, lock changes,
manifest digests, suite and report digests, tool versions and raw evidence
paths. Mark PASS, HOLD or FAIL with reviewer and timestamp. Only ten
reviewed passes for the same candidate permit a production switch proposal. A missing,
stale or conflicting record blocks approval. Changed inputs invalidate
affected results and the transition plan. Never edit a signed-off record.

| Gate | Evidence owner in the checkout | Required result |
|---|---|---|
|G01 Toolchain|`toolchain.json`|Approve stable Linux AMD64 release, compiler hash, source revision, language, SDK and runtime identities. Review dependency lock changes.|
|G02 Build|`tools/abi5/bundle.py`|Build all three profiles in a clean candidate, verify engine and host inputs, match source receipts and inventory. No mixed payloads.|
|G03 Compatibility|`tools/verify_abi5_surface.py`|Review ABI 5, engine 1, rule 3, Fuel 4, schemas, bindings and each declared target. Zero unexplained changes and no lost coverage.|
|G04 Rules|`tools/verify_rule_baseline.py`|Match all 42 native and 39 reference observations including error sites, Fuel, interrupted output and hidden intermediate values.|
|G05 Binary|`tools/verify_binary_baseline.py`|Match 330 inputs on each supported path and 58 native stream schedules. Preserve denials, offsets, tails and consumption.|
|G06 Native|`tools/verify-abi5.py`|Retain all 58 checks, compare named coverage and investigate any changed suite. Require fresh verification and no failed checks.|
|G07 Chrome|`tools/web/verify.cjs`|Retain 24 snapshots, nine named replays, four linked stops, recovery and sprite checks. Record exclusions by target.|
|G08 Performance|`tools/bench-abi5-baseline.py`|Track repeated paired changes above 5 percent per representative condition. Preserve raw pairs, controls and web rounds.|
|G09 Consumers|`tools/verify-abi5-consumers.py`|Run C, offline Rust and real Chrome from isolated packaged files. Verify archive identity and destination capabilities.|
|G10 Recovery|`tools/verify-abi5-bundle.py`|Rehearse both directions with the pinned 3.70 payload, fresh sessions, renewed approvals, stale request rejection and protected development links.|

## Prepare and verify

1. Keep A, its original signed-off digest, the recovery kit, reviewed
   rule files and both source trees offline. Check file modes and links.
   Record the active session path and generation before any change. Use a
   clean candidate tree, a pinned control checkout and an isolated deployment
   root. Do not run verify against A. It removes the existing manifest first.
2. Review [Fairy dependencies](abi5-370-fairy-dependencies.md) and the
   [ABI register](abi5-370-contracts.md). Record the stable release, Linux
   package checksum, compiler revision, SDK, language edition, native lock
   diff and web adapter review. Inspect the full staged engine. A successful
   root CLI build alone is insufficient. Keep product changes from
   [stage 8](../product/v4-policy-requirements.md) and
   [stage 9](../product/v4-protocol-requirements.md) out of B.
3. Use the [bundle prerequisites](abi5-bundles.md) including emcc, Chrome
   and Playwright. In a future candidate checkout set B to an absolute unused
   path. Capture logs outside B. In the control checkout set A to the full
   original staged bundle. Keep its native, reference and web parts together.

```bash
# Future candidate checkout
python3 -B tools/abi5-bundle.py build "$B"
python3 -B tools/abi5-bundle.py verify "$B"
sha256sum "$B/bundle.json"
# Frozen control checkout with the preparation checks
/usr/bin/python3 -B tools/verify_abi5_surface.py "$B"
python3 -B tools/verify_rule_baseline.py "$B/native"
python3 -B tools/verify_rule_baseline.py "$B/reference"
python3 -B tools/verify_binary_baseline.py "$B/native" --web "$B/web" --require-lane 32
python3 -B tools/verify_binary_baseline.py "$B/reference"
# Candidate checkout with the same verifier fingerprint as B
python3 -B tools/verify-abi5-bundle.py "$B" --previous "$A"
```

Keep temporary space available for 100 retained sessions. On hosts with
a constrained /tmp, set TMPDIR to a fresh private directory on a larger
local volume before rehearsal. Some consumer checks additionally use
/tmp explicitly. Check per-user quota as well as filesystem free space.

Use an AVX2 machine for the full lane gate. Compare the manifest's
target_verification lists by ID, including exclusions. Native, reference,
scalar Wasm and typed Worker cover 33 each. Direct and Worker movement
cover seven each, excluding 26. Single-worker movement must match
[add, subtract and overflow](abi5-370-single-worker.md) and retain its
30 explicit exclusions. The earlier rehearsal predates this comparison.
Require the new evidence on each candidate. Preserve linked stops, cancel/recover and the sprite overflow
invariant. Compare both reports, test names and fixture identities.
The bundle verifier alone does not enforce all ten gates.

The consumer check unpacks native and web for C, Rust and Chrome. Check
the exact distribution archive separately if packaging changes. See
[handoff](abi5-370-handoff.md). The consumer --previous option and the
upgrade-from-360 Worker scenario are specific to 3.60 → 3.70. Do not use
that pairing as evidence for an unknown successor. For the real port,
exercise retained Workers and rejection of cross-session plans against
the actual destination using [the upgrade fixture](../../tests/consumers/upgrade.cjs).

## Performance monitoring rule

Use the [paired method](abi5-370-benchmarks.md) with one change at a time.
Use axis toolchain only when engine sources, host and flags are unchanged.
Otherwise label the result migration. Measure subsequent Brownie-only
changes separately. Keep machine, affinity, clocks and input corpus fixed.

- Review all 22 conditions. Primary cases are shipping-0-0, checkout-0-0,
  eight-0-0, header-1048576, checksum-1048576 and packed-1048576.
  For each run use the median of 40 paired B/A latency ratios per case.
  Normalize direction before computing the median on a reversed run.
- Proposed interpretation of repeated regression: three independent valid
  runs, including one reversed pair order. Flag for review if the same primary case
  exceeds 1.05 in at least two. Exactly 1.05 does not exceed the threshold.
  A noisy identical-copy control outside 0.95–1.05 on a primary case, missing
  results or changed workloads make that run inconclusive. Keep its data
  and obtain a replacement before deciding. No averaging across workloads.
- Keep the 28 Chrome conditions, probe-off p95, phase timing, SDK sizes,
  copy and allocation evidence separately. Review unexpected changes.
  Instrumented timing cannot substitute for adoption evidence.

The benchmark runner expects engine/src while staged bundles keep
.build/native/engine/src. Create a disposable view for each bundle outside
its tree. Use absolute source paths. Never change a verified bundle.

```bash
set -e
views=$(mktemp -d)
for side in A B; do
  src=${!side}
  mkdir "$views/$side"
  for part in native reference web; do
    ln -s "$src/$part" "$views/$side/$part"
  done
  ln -s "$src/.build/native/engine" "$views/$side/engine"
done
python3 -B tools/bench-abi5-baseline.py "$views/A" "$views/run1" --candidate "$views/B" --axis "$axis"
```

Set axis to control, toolchain or migration according to the inputs.
For a reversed pair, verify identical example sources or hold the run.
The browser --compare-web mode requires equal Fairy revisions. For a
compiler change run --profile separately per bundle with its reviewed
instrumentation and compare the original probe-off rows. Do not disable
the revision or asset checks.

## Production switch and recovery

Use one deployment owner. See [guarded sessions](abi5-bundles.md) and
[the owner implementation](../../tools/abi5/session.py). Obtain separate
authorization before an actual switch. The rehearsal uses temporary roots.

1. Produce forward and reverse SDK reports with the candidate CLI, swapping
   both SDK and rule roots. Bind the exact approved suite, inputs and required
   committed probe. Require full denominators, eligible true, no blocker,
   zero unexpected fields and zero Fuel delta for a pure port. Save both
   receipts. Archive drafts separately from host-approved policies.
2. Pin both manifest hashes from independent review. Bind action, current
   path, current generation, current and target hashes, report digest, case
   and drain_ms in brownie.transition/1. Use session.identity for canonical
   plan and report hashes. Hash manifest bytes directly. Re-read current
   under the deployment lock. A stale plan must fail without moving current.
3. Use Host.change with B to prepare a fresh process, approve the pinned
   rules and check the probe before switching. Use immutable session paths
   for all libraries and Worker URLs. Retire old hosts within the approved
   drain window. Discard late results and never retry an interrupted request
   automatically. The file-only CLI cannot perform these host steps.
4. Before publication, a failed validation, approval, probe or atomic link
   replacement leaves A serving. After publication, pause new work on an
   unexpected decision, stale result, failed consumer, broken limit or
   confirmed regression. Capture current state and check that previous
   is exactly A. If identity is uncertain, keep work paused and reconcile.
5. Create a separately reviewed rollback plan using the new path and
   generation, reversed hashes and reverse report. Call Host.change without
   a candidate. This validates historical files, creates a fresh session,
   reloads rules and rechecks the probe. Do not force the pointer back,
   reuse an old handle or run the file-only CLI beside Host.change.
   A failed recovery is a stop condition. Preserve both releases and use
   the [offline restore](abi5-370-baseline.md) in a clean prefix if needed.
6. Before resuming, check the A digest, new session path, advanced session
   generation, correct library mappings and fresh consumer results. Ensure
   stale IDs are rejected. Check external commits and deduplication records
   separately. Rollback does not undo application effects. Record the
   operator, timestamps, symptoms, preserved logs and final disposition.

## Rehearsal evidence

See the [local control record](abi5-370-rehearsal.json). This records a
same-payload drill. A new manifest reflects a verifier change, not a new
engine. No v4 build, cross-compiler performance comparison or real deployment
is certified by this run.

To reproduce this control only, use the 3.70 checkout with the stage 4
interrupt test and the installed build prerequisites. Confirm the A hash
against the frozen baseline independently before copying. The reviewed
A manifest still describes its payload. It predates the change to
tests/embed/abi5_tick_interrupt.c, so it is valid for historical recovery
but fails current verifier freshness for a new activation. Do not modify
the old manifest or bypass the freshness check.

```bash
set -e
A=$(realpath build/v370-stage10/candidate)
test "$(sha256sum "$A/bundle.json" | cut -d' ' -f1)" = 18fb8d9d05ae6b35952a56c02c40e9ac2152bfa031a0aa034e7eb15b1c250979
run=$(mktemp -d "$PWD/build/rehearsal-XXXXXX")
export TMPDIR=$(mktemp -d "$HOME/bc10-XXXXXX")
B="$run/candidate"
cp -a "$A" "$B"
python3 -B tools/abi5-bundle.py verify "$B" > "$run/verified.json"
python3 -B tools/verify-abi5-bundle.py "$B" --previous "$A"
```

Retain the newly issued manifest with its logs. The verifier hashes the
bundle and a defined list of checks. Separately retain the stage 4, 5 and
7 driver and fixture hashes. Review a new digest on every verification.
The intentionally invalid policy in the negative test can log a session
approval failure. Require a successful exit and all four rehearsal checks.
A recovery drill does not authorize use of the automatic test approvals
in a live deployment.

## Language 24 candidate rehearsal evidence

Use the integrated --fairy-kit build described in abi5-bundles.md.
Keep the installation and the verified candidate intact. For a full
session rehearsal, compare both manifest hashes with the approved inputs
and provide a new output file outside both trees.

~~~sh
python3 -B tools/verify-abi5-bundle.py "$CANDIDATE" --previous "$BASELINE" \
    --evidence "$RESULTS/recovery.json"
~~~

The optional evidence file records both replay reports, the previous,
candidate and restored manifest hashes, and the actual loaded library hash
and path for every generation. It is written only after all checks pass,
including the deliberate startup failure and preservation of SDK links.
These are local observations. Review the operator's identity and independent
reproduction separately. Never use an unauthenticated report as approval.
