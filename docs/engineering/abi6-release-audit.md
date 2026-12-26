# Brownie C 4.9.0 development audit · 2026-12-26

Scope from Brownie-C-v4.0.0-v4.9.0-roadmap.ko.md, SHA-256
`3ec5bfa6e7ed3886d074f6a44f15970944b808de257a98b595a5d94241ae0398`.
See the [protocol](../product/v4-protocol-acceptance.csv) and
[policy](../product/v4-policy-acceptance.csv) cases. This review covers
the closed profiles in the [SDK guide](../embedding/abi6.md).
It does not authorize production deployment.

## Acceptance by milestone

| Version | Implementation under tools/abi6 | Local evidence under tests/abi6 or tools/abi6 |
| --- | --- | --- |
| 4.0 | session.c, contracts.py, cli.py, lib.rs | session.c, parallel.c, consumer.rs, verify.py. Explicit reapproval, 201 shipping cases, bounds, pressure, refusal, decision tags and generation. |
| 4.1 | frame.inc and frame/src/main.fy | frames.c. All 65,536 u16 prefixes, arithmetic, two frames and parent boundaries. |
| 4.2 | packet.inc and Fairy advance | packet.c. T01–20 and T25–26. Each of 1,203 length and branch shapes of the full packet/1 descriptor at every split, peak 46 of 46 Fuel for observe. Payload values sampled. |
| 4.3 | packet.inc and session.c | stream.c and packet.c. T21–24 and T27–28, byte feeds, buffer ownership, output stalls, EOF and revocation. |
| 4.4 | policy.inc | policy.c. R01–08 and S01–20, ordered graphs, masked failures, no partial results and generation restore. |
| 4.5 | combined.inc | combined.c. Slot presence and domain, malformed frames, stale generation, failing node and deferred publication. |
| 4.6 | review.inc, review.py, isolate.py | review.py. Approved differential replay, redaction, changed limits, truncation and sandbox checks. Isolation requires explicit --isolated. |
| 4.7 | table.inc | table.c. 4,096 paired tag cases, checked failure order and sequential fallback. The [earlier measurements](abi6-tag-table.md) support sparse tables only. |
| 4.8 | segments.inc | segments.c. Tagged u16 totals, alignment, tails, split points and cancellation. [Earlier measurements](abi6-segments.md) cover the pinned source only. |
| 4.9 | cross.inc, profile.mjs, worker.mjs, cross_owner.py | verify_cross.py. 71 input rows, C and Rust on both Linux libraries and a Chrome Worker. Both return routes use a persisted local ledger. |

## Reproduction and limits

Use the [build and verification sequence](../embedding/abi6.md#build-and-try-it)
with Fairy C 4.38.0 on Ubuntu AMD64. The verifier relocates the SDK,
checks declarations and six schemas, and writes cross-verified.json only
after comparing the selected binaries and exercising recovery. A host
must approve its digest independently. The updated owner is included in
the fingerprints. Rebuild and review before using an older receipt.

The cross-target contract is packet-access only. Native and reference
share the Fairy engine. Indexed tables and segmented reductions are
outside the Worker contract. The ledger covers local decisions only.
External effects require a durable host transaction or idempotency key.

Keep ABI 5 available. Release still needs independent operator acceptance
of the toolchain transition, a clean install and rollback exercise for
the final package, and evidence for any additional shipping targets.
Local replay cannot certify Windows isolation or external effect recovery.
The full 22-condition paired study, tail latency, competitor workloads
and 100-task AI evaluation have no new results here. Performance remains
under observation. Do not treat earlier speedups as measurements of this build.

Verified implementation `1ec96b5a` with Chrome 159.0.8154.112.
Linux libbrownie.so.6 SHA-256
`6507b65a3df798f7f86375ffd10bc1b52cbf31108a938532d4ba1025adf61691`.
Cross-target receipt SHA-256
`670ccc4e1198494abfb36c6732dbff712040a280c540e8ff327595367a9b1b3d`.

In an empty temporary directory, copies of both SDKs ran parallel.c
with a cleared environment (only PATH and HOME set). All 201 comparisons
and v3 reapproval passed. The copied ABI 6 CLI migrated access.brc,
ran an independently supplied fixture grant and wrote evidence for allow
reason 11. The access.json suspended-owner fixture returned deny reason
202 from rule 20. The four-locale docs check built 38 pages.
