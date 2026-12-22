# Embedded rules and policy decisions · v4 preparation, stage 8

**Status** — Proposed product requirements. No new runtime, ABI, syntax or
schema is approved here. The [migration register](../engineering/abi5-370-contracts.md)
keeps ABI 5 intact. C41 covers a future decision contract and C43 covers
lossless generation transfer. Adopt a stable Fairy C v4 and establish
3.70 behavior parity before beginning Brownie C v4 implementation.

The trusted host authorizes execution and enforces the returned decision.
A business policy can deny a request even when execution succeeds.
Approval of a rule never grants the user access. A calculation returning
zero is a successful value. No applicable rule and explicit denial both
withhold access, with different explanations.

## Required behavior

All eight requirements gate the initial embedded profile. Establish R01
and R05 before R02 and R03. Evaluate R08 over that complete composition.
Use R04 and R07 evidence for R06. See the [acceptance cases](v4-policy-acceptance.csv)
for inputs and required observations. The source anchors refer to 3.70.0
at b2e7fdd0 and explain current behavior or a remaining limitation.

### R01 · Decision model

The host status and three guest outcomes cannot identify a business denial. Distinguish a successful typed value, allow, deny and no applicable rule. Only a complete authorization with an explicit allow may grant access. Keep invalid input, rule failure, trap, deferral, deadline and revocation distinct.

[include/brownie_v5.h:21](../../include/brownie_v5.h#L21) · `enum bc5_outcome` · S01, S03, S04, S05, S07, S08, S13, S18

### R02 · Composition

A pipeline forwards one scalar to the next stage. Require ordered dependencies and independent checks over one immutable input snapshot. Reject cycles and ambiguous bindings before execution. Publish only a complete final decision or proposed state change. The host owns external effects.

[tools/abi5/composition.inc:58](../../tools/abi5/composition.inc#L58) · `pipeline_row` · S01, S02, S03, S09, S12, S13

### R03 · Conflict resolution

A sequential pipeline has no vote resolution. The initial access profile requires all mandatory checks to finish, then deny overrides allow. Ignore nonmatches. If no rule applies, grant nothing. Do not infer precedence from registration or completion order.

[tools/abi5/composition.inc:15](../../tools/abi5/composition.inc#L15) · `open_stages` · S05, S06, S07, S08

### R04 · Explanation

A matching summary can hide different earlier values. Retain stable rule identities, decisive reasons, stop location, generation and confirmed or unknown Fuel. Bound optional detail and redact input and intermediate values by default. Keep a minimal explanation even when detail is truncated.

[tools/abi5/tick_replay.py:236](../../tools/abi5/tick_replay.py#L236) · `compare_steps` · S02, S05, S13, S14, S19, S20

### R05 · Input contract

A deployment digest and per-plan limits do not validate a whole composition. Bind field names, types, ranges, predecessor outputs and target capabilities to approval. Reject missing or extra fields, narrowing and lossy generation conversions before evaluation.

[tools/abi5/cli.py:377](../../tools/abi5/cli.py#L377) · `validate_policy` · S04, S09, S10, S11

### R06 · Policy lifecycle

Stage against an expected generation. Compare decisions, explanations, intermediate differences and spend before explicit publication. Bind approval to the reviewed rule set, conflict policy, input contract and cost model. Reauthorize rollback under a newer generation.

[tools/abi5/route.inc:221](../../tools/abi5/route.inc#L221) · `route_rollback` · S11, S14, S15, S16

### R07 · Determinism

Require equal logical observations for identical approved inputs, snapshot, target semantics and cost model. External facts such as time enter through host inputs. Deadlines and external cancellation are observed interruptions. Do not require repeatable wall-clock timing.

[tools/abi5/tick_suite.py:86](../../tools/abi5/tick_suite.py#L86) · `decision` · S06, S10, S12, S15, S19

### R08 · Bounded evaluation

A bound for one rule does not cover a decision. Require a conservative bound for the complete approved composition including mandatory checks, combination and required explanation. Reject unknown, overflowing or excessive bounds in strict mode. Limit optional diagnostics separately. Never convert Fuel into a time guarantee.

[tools/abi5/proof.fy:294](../../tools/abi5/proof.fy#L294) · `analyze` · S08, S16, S17, S18, S20

## Resolution and deployment gates

| Completed mandatory checks | Business result | Access |
|---|---|---|
| At least one deny, with or without allows | Deny, retain every decisive rule ID | Withheld |
| Allows and no denies | Allow | Eligible for host enforcement |
| No matches | Not applicable | Withheld |
| Any required check incomplete or invalid | No decision, report the actual stop | Withheld |

A nonmatch can continue a calculation only through an explicit fallback.
Do not sum conflicting prices, infer approval from a nonzero integer, or
use the last rule to finish as a tie-breaker. Preserve deterministic
evidence order for a fixed snapshot. Reordering independent declarations
may change the snapshot identity but must preserve the access result.
Priority ordering, voting and user callbacks are outside the initial scope.

- **Before approval** validate the complete graph, target and input ranges.
  Count mandatory work even if an earlier rule denies. Include the most
  expensive reachable branch and bounded combination work. Test the exact
  ceiling and one unit below. Keep host deadlines independent of Fuel.
  [approve_ranges](../../tools/abi5/host.c#L387) proves an individual plan.
- **Before publication** compare a pinned candidate with the active
  snapshot using the same reviewed inputs. Require explicit review of
  changed reasons, intermediate results, unknown spend or a missing case.
  Compare confirmed Fuel under the same cost model. A trace truncated
  before a required comparison is inconclusive. Do not promote on that
  evidence alone. [stage_checked](../../tools/abi5/route.inc#L118) checks
  structural changes. [Shadow execution](../../tools/abi5/shadow.inc)
  keeps the active result authoritative. Neither proves business equivalence.
- **After publication** keep a running evaluation on its acquired snapshot
  unless revoked. A failed publication leaves the active generation intact.
  Rollback reapproves prior content under a fresh generation. A result is
  a proposal to the host. No state change occurs inside a rule.

## Evidence boundary

The [12 controls](v4-policy-controls.csv) are actual results from both
[3.70 Linux SDKs](../engineering/abi5-370-baseline.md). Run each example
in a separate SDK process using the packaged CLI helpers compile_rule,
scalar_row and execute with api.approve, generation 7, Fuel 1000,
deadline 5000 ms and eight bytes per input. Source bytes matched the SDK.
The two profiles agreed on every recorded field. Values and reasons are
empty when absent. The ordinary grant does not establish a strict proof.

Shipping B01–03 and checkout B04–09 cover the threshold, membership,
clamping and named failures. In B05 a qualifying coupon reduces 30000 to
29000, triggering 3000 shipping and a charge of 32000. Checkout already
includes shipping. Do not apply it again. B10–12 test movement and damage
individually. The [rule baseline](../engineering/abi5-370-rule-baseline.md)
supplies S14's hidden values. The access example is synthetic. None of
the 20 future acceptance cases constitutes a v4 execution pass.
