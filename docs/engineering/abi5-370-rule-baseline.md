# Rule behavior before the Fairy C migration

The [frozen SDK](abi5-370-baseline.md) supplies the expected
[observations](../../tests/embed/abi5_rules_370.json) for Ubuntu AMD64.
The [runner](../../tools/verify_rule_baseline.py) uses the ABI 5 library,
packaged CLI and replay helper. Run from this checkout against a trusted
SDK. Keep this checkout and its inputs fixed when evaluating a candidate.

```sh
python3 -B tools/verify_rule_baseline.py build/sdk5
python3 -B tools/verify_rule_baseline.py build/sdk5-reference
python3 -B tools/verify_rule_baseline.py build/sdk5 --dump > build/observed.json
python3 -B tools/verify_rule_baseline.py --observations build/observed.json
```

The first two commands verify the library against its receipt and compare
observations. The third only captures. The last requires a complete native
record and can also accept a future adapter's normalized output. A missing
field, different type, reordered event, changed value or failed invariant
fails the check. Preserve decimal strings and nulls. Compare JSON paths,
including nested events, even if the overall stop is identical. Never
overwrite the fixture with candidate output.

| Section | Evidence | Interpretation |
|---|---|---|
| scalar | 21 cell vectors from [parity.json](../../tools/abi5/spec/parity.json) plus signed 64-bit extrema | The ordered vectors and selected profiles are hashed. Compare actual single-request ticks including stale handle denial, error, offset, Fuel and committed output. |
| policy | 12 operations on one compiled image | A bad digest and insufficient proof cap are denied. At cap 4 the proven plan rejects execution without writing an event. Ordinary approval permits a guest trap with error 8 at offset 25 after 4 Fuel. Revoking through generation 7 leaves generation 8 executable. |
| linked | Four offline three-step runs using real prepared plans | Exact budget 15 commits 44, 42, 43. Budget 9 defers at index 1 after 5 Fuel. Both failing paths stop at index 1 with Blocked at offset 36 after 9 Fuel. Only the diagnostic trace exposes 44 versus 38 at index 0. |
| interrupt | Three native-only [clock probe](../../tests/embed/abi5_tick_interrupt.c) observations | Inject deadline and release at clock reads. Check the report and untouched output bytes. In-flight revocation must leave the result intact. No wall time is compared. |

In policy, event_published includes trap diagnostics. In ticks, committed
means public output was committed. Release reports known prefix spend,
while deadline marks unknown spend. Reference runs omit the Linux native
clock probe. They cannot substitute for the native gate.

See the [binary parsing corpus](abi5-370-binary-baseline.md) for byte inputs and stream schedules.

## Recorded checks

Brownie C b2e7fdd0, Fairy C 3.30.0, ABI 5 and Fuel 4. Library SHA-256:

- Native `3dda70e8d4bff8f13191385b0d36eda07093cea6f911ebcb44a0875d2036740c`
- Reference `2098916a69a66bb6866ab58f63af29449f8073d4c7cd144cdf521e6b814bea26`
- Native observation file `ca681c6c5fd0f6ee45be9f27731aee3720fc624b4e7148ce076664d786e25614`

Both SDK checks and offline comparison passed. Eight independent mutations
to hidden value, offset, commit, deadline index, stale status, overflow
error, deferred spend and boolean type were rejected at the changed paths.
The native cells, proof, revoke, tick and tick_interrupt probes passed
with GCC C11, -Wall -Wextra -Werror and pthread. The packaged native
verify_tick_replay suite passed including its 1,000-case comparison.
This evidence covers the 3.70 controls only. It excludes a new compiler
build, browser execution, performance and binary stream migration.
