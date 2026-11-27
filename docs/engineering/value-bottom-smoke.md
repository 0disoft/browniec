# Optional bottom smoke

Run a quick execution check while changing retained-value source:

```sh
python tools/verify-value-bottom-smoke.py
python tools/verify-value-bottom-smoke.py --profile development
python tools/verify-value-bottom-smoke.py --profile release
```

The default runs development and release concurrently in disjoint locked native
mirrors. Each profile builds one native image that runs 35 selected checks in
order. The receipt records the image count and the number of checks completed.

## Frozen inputs and selection

The tool snapshots current production sources, `fairy.toml`, `fairy.lock`,
`toolchain.json`, the original bottom test and the tool itself. It validates the
pinned compiler checksum, uses default stacks and rejects CL/_CL_/LINK overrides.
Production inventory is discovered from that snapshot rather than a fixed count.

The explicit allowlist controls which checks run. Missing selected tests,
duplicate declarations, effects annotations and driver collisions reject before
building. Later tests can coexist with the allowlist and run only after explicit
selection. Declaration checks ignore comments and quoted guest programs.

On Windows the tool freezes the production clock companion and generates an
ordinary fixture executable so Fairy C's Windows build can link it. The fixture
rewrites the test module header, removes test annotations from declarations and
appends the selected calls. The original test remains intact in the snapshot.
The generated project receives its own lock before the locked build.

Each invocation creates a fresh directory under `build/value-bottom-smoke/`.
Read-only inputs, manifests, compiler identity, generated-driver hashes, exact
commands, logs and native reports remain there. Final checks compare against the
frozen snapshot even if another worker advances the source checkout. Receipts
distinguish incomplete/error/pass; exit zero requires every selected profile to
pass with empty process output and no native trap.

## Execution limits

This is an optional fail-fast smoke check. It shares process/allocator state,
adds a call frame and shares one 60-second execution timeout across all 35
checks. A failed or interrupted run does not claim a completed-check count.
The separate 900-second compiler-command ceiling includes compilation.

Keep isolated depth, process, I/O, timeout and leak checks. This command does
not replace `tools/verify-value-bottom.py`, the default-stack 32/33 fixture or
full-profile/platform conformance.

## Executed evidence

Both Windows profiles passed 35 checks. The readonly-view append fixture
checks one APPEND_VIEW112 and zero APPEND104 instructions per successful
source form. Independent IR verification and execution confirm exact range
copying, named-view retention and append from a temporary owner. The fixture
also checks terminal receivers, overlapping roots and explicit borrow syntax
in both lowerers.
Local receipt: `build/value-bottom-smoke/20261127T144923Z-uu02ckoz/receipt.json`.

Both Windows profiles passed 34 checks. The terminal propagation fixture
checks matching and mismatched Result error types and mixed wrapper families
in both lowerers. It checks a named switch pattern over the nested success
type, rejects a second propagation of a known scalar and compares retained
instructions and execution to terminal baselines.
Local receipt: `build/value-bottom-smoke/20261127T143911Z-vrlp0o1f/receipt.json`.

Both Windows profiles passed 33 checks. The terminal switch fixture binds
Buffer and scalar payloads from declared Option and Result function
signatures in both lowerers. It compares retained instructions and execution
to a terminal baseline, rejects mismatched payload types and wrapper families,
and checks that a subsequent property removes the call's type hint.
Local receipt: `build/value-bottom-smoke/20261127T143012Z-x8kfzggw/receipt.json`.

Both Windows profiles passed 32 checks. The new diagnostic fixture exercises
declaration, assignment, return, discard, and expression statements in both
lowerers. It checks restored lexical bindings, loop transfers and an earlier
unhandled Result error. The standalone depth fixture accepted 32 nested
conditionals and rejected 33 with the default native stack in both profiles.
Local receipts: `build/value-bottom-smoke/20261127T142116Z-yaa_ou3a/receipt.json`
and `build/value-bottom-smoke/20261127T142131Z-_tuq3p24/receipt.json`.

Both Windows profiles passed 31 checks. The terminal switch regression
compares Option and Result patterns against terminal baselines in both
lowerers, including switch statements, value arms and loop transfers. It
checks malformed, incomplete and mixed pattern pairs and invalid arm types.
Local receipt: `build/value-bottom-smoke/20261127T140914Z-ikxm042v/receipt.json`.

Both Windows profiles passed 30 checks. The terminal binary regression compares
both lowerers with terminal baselines across precedence, short-circuit
operators, and loop transfers, and rejects invalid trailing syntax and types.
The separate default-stack regression accepted depth 32 and rejected 33 in
both profiles.
Local receipts: `build/value-bottom-smoke/20261127T140137Z-sxat0rzv/receipt.json`
and `build/value-bottom-smoke/20261127T140441Z-r6b6xabh/receipt.json`.

Both Windows profiles passed 29 checks. The terminal while-condition regression
compares both lowerers against equivalent terminal baselines, including
condition return, continue and break, surviving view use and invalid dead
bodies. Four additional loop-origin checks passed in each profile, covering
existing while and for edges, widening, zero trips and retained-root cleanup.
Local receipts: `build/value-bottom-smoke/20261127T135321Z-8l2v8zo7/receipt.json`
and `build/value-bottom-smoke/20261127T135406Z-gsad66q5/receipt.json`.

Both Windows profiles passed 28 checks. The terminal if-condition regression
covers statement and value arms, loop transfers, and type and syntax errors.
Both lowerers match terminal baselines in result, instruction and register
counts, and the selected opcode counts. The separate default-stack depth
regression accepted 32 levels and rejected 33 in both profiles.
Local receipts: `build/value-bottom-smoke/20261127T134623Z-ohdtmrgx/receipt.json`
and `build/value-bottom-smoke/20261127T134713Z-6lqyeo4o/receipt.json`.

Both Windows profiles passed 27 checks. The terminal Buffer method regression
covers all five methods with explicit arguments, including receivers ending in
a terminal call or subscript. Both lowerers match terminal baselines in result,
instruction and register counts, and the selected opcode counts. The separate
default-stack depth regression accepted 32 levels and rejected 33 in both
profiles.
Local receipts: `build/value-bottom-smoke/20261127T133943Z-ej38a5i7/receipt.json`
and `build/value-bottom-smoke/20261127T134108Z-zzezo51v/receipt.json`.

Both Windows profiles passed 26 checks. The namespace-receiver regression
compares both lowerers with terminal baselines for read, write, push, reserve
and append. It covers two terminal arguments, loop transfers and invalid
types, prefixes and arity. The updated legacy group also passed in its own
smoke image for each profile.
Local receipts: `build/value-bottom-smoke/20261127T133258Z-z_ppn9dj/receipt.json`
and `build/value-bottom-smoke/20261127T133410Z-u_s7oxoa/receipt.json`.

Both Windows profiles passed 25 checks. The nonfinal CALL argument regression
matches both lowerers against terminal baselines and exercises an earlier owned
capture, multiple terminal arguments, loop mutation, a later shared argument,
and rejection of invalid types, arity, reference prefixes and repeated moves.
Local receipt: `build/value-bottom-smoke/20261127T132741Z-v6h273me/receipt.json`.

Both Windows profiles passed 24 checks. The write-index regression checks both
lowerers against baselines with the same instruction, register and selected
opcode counts. The private byte operand can use outer bindings and contain
calls or loop transfers without publishing any of its work. The fixture covers
wrong byte types, missing operands and extra arguments.
Local receipt: `build/value-bottom-smoke/20261127T132220Z-wg2lbsl7/receipt.json`.

Both Windows profiles passed 23 checks with explicit indices and bounds on
terminal receivers. The added check verifies both lowerers against baselines
without the suffix, including chained bounds and loop transfers. The fixture
also checks type and delimiter diagnostics for malformed operands.
Local receipt: `build/value-bottom-smoke/20261127T131433Z-akvyo_fx/receipt.json`.

With terminal lower endpoints followed by explicit upper bounds, both Windows
profiles passed 22 checks. The added check compares both lowerers with the
omitted-bound baseline and checks upper-bound diagnostics.
Local receipt: `build/value-bottom-smoke/20261127T125915Z-tvsr39sa/receipt.json`.

With terminal standalone block diagnostics, both Windows profiles passed 21
checks. Both lowerers preserved outer bindings for diagnostics, kept assignments
on continuing paths, executed 32 nested standalone blocks and rejected a 33rd.
Local receipt: `build/value-bottom-smoke/20261127T125236Z-6gqdidvg/receipt.json`.

With all-terminal statement diagnostics, both Windows profiles passed 20 checks.
The added check verifies eight cases per lowerer, including arm-local names,
switch payload scope, Result subject retirement and the original arm error.
Local receipt: `build/value-bottom-smoke/20261127T123940Z-ck6m0s6i/receipt.json`.
The separate default-stack depth fixture accepted 32 nested conditionals and
rejected 33 in both profiles. Local receipt:
`build/value-bottom-smoke/20261127T124055Z-g_pysocx/receipt.json`.

With loop-transfer tail diagnostics, both Windows profiles passed 19 checks.
The added check verifies eight diagnostics and their source offsets in each
lowerer, including Result cleanup and loop backedge ownership errors.
Local receipt: `build/value-bottom-smoke/20261127T123433Z-hhtxdpjm/receipt.json`.

With explicit-return tail diagnostics, both Windows profiles passed 18 checks.
The added check verifies seven diagnostics and their source offsets in each
lowerer, including an unhandled Result on the original return.
Local receipt: `build/value-bottom-smoke/20261127T122803Z-q9s734pe/receipt.json`.
The separate depth fixture accepted 32 nested conditionals and rejected 33
in both profiles using default native stacks. Local receipt:
`build/value-bottom-smoke/20261127T123021Z-zex5g4g2/receipt.json`.

With Buffer methods that accept arguments, Windows development and /O2 each
completed 17 checks in one locked image with exit 0 and empty process output.
Local receipt: `build/value-bottom-smoke/20261127T121509Z-b_sh_xjx/receipt.json`.

With the two read-only Buffer method checks, Windows development and /O2 each
completed 15 checks in one locked image with exit 0 and empty process output.
Local receipt: `build/value-bottom-smoke/20261127T120647Z-8b_hcmxu/receipt.json`.

Windows development and /O2 each built a locked fixture with the production
clock companion and completed all 13 checks with exit 0 and empty process
output. The receipts record input, lock and executable hashes.
Local receipt: `build/value-bottom-smoke/20261127T104916Z-xwhjkjyk/receipt.json`.

The earlier tool `9981a13` passed development and release on the current
loop-integrated source. Each profile executed one driver and all ten checks;
the concurrent invocation took 43.897 seconds including locked preparation.
All 221 inputs match checkout and Git raw bytes. A separate tiny native fixture
on the same pinned compiler confirmed direct annotated calls execute in order
and propagate a late helper assertion; its one failure was expected. See
[focused evidence](../evidence/value-bottom-smoke-windows-20261107.json).

