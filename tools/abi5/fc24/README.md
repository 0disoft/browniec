# Linux AMD64 language 24 migration profile

This opt-in port builds Brownie 3.70.0, ABI 5, Engine 1, Rule 3 and Fuel 4.
The output is a development candidate. It has no deployment approval.
Keep the existing toolchain.json, build/sdk5, build/web5 and old bundles intact.

Use the published [Fairy C v4.38.0](https://github.com/0disoft/fairyc/releases/tag/v4.38.0)
compiler from commit 9727260478b8cf284b676163b4e285edc2f6a7b2.
The Linux archive SHA-256 is
13f28df72f067171a5453d31d53d39b5bebb58e18aec413629a09eb635dba9bd.
The separate **published** verification SDK from the release owner contains
that exact compiler, the reviewed host bridge and the migration tool.
Its verification-sdk.tar.gz SHA-256 is
7c81242cb99db57c87e2983bf3482c3931a2b7eb2391a807b70f927a773d4e8f.
Verify before extraction. Use Node 26, GCC, glibc headers and binutils.
Do not substitute an earlier rehearsal archive.

## Native build

Run from the Brownie checkout with KIT pointing at the extracted
verification-sdk and OUT an unused absolute path outside that SDK.

~~~sh
python3 -B tools/build-abi5-fc24.py "$KIT" "$OUT"
/usr/bin/python3 -B tools/verify-abi5.py "$OUT/native"
python3 -B tools/verify_rule_baseline.py "$OUT/native"
python3 -B tools/verify_binary_baseline.py "$OUT/native" --require-lane 32
~~~

The builder stages the current 24 engine files through the same source
collector as the ABI 5 build. The pinned migration checks the input tree,
applies the first two edition steps, then accepts only the reviewed
--plan-effects changes to source_snapshot.freeze_wide and duplicate.
Both declare alloc. Inspect OUT/effects.json and OUT/engine/src.
The reviewed engine digest, dependency graph and host release lock must
match. A new engine or host requires a fresh review. No second copy of
the language 21 or 24 source tree is maintained in Git.

The shared library is built by fairyc build-lib --host-library --locked
--release. The standard library in this profile is 2.2.0. The compiler's
legacy identity still reports 2.0.0. The C shim and runtime are the sealed
verification SDK inputs, not an arbitrary local host source selection.
To refresh a reviewed lock, run prepare --host-library --release on a
disposable engine with the reviewed host directory and fairy.host.json.
Compare the entire regenerated lock before updating this profile.

## Reference and browser integration

Use the Fairy tag's tools/brownie-baseline/p0.sh --paired24 procedure
in VALIDATION.md with a clean matching kit, the 3.70 frozen bundle,
KIT/inputs/control.json and the pinned web24 digest. PAIR is the fresh
P0 work directory. In the trusted Fairy checkout first run

~~~sh
node tools/brownie-baseline/gate.mjs "$PAIR" --paired24 | cmp - "$PAIR/gate.json"
~~~

Use the report digest from this verified gate. Do not trust a digest
supplied alongside an unreviewed pair. Then run in Brownie

~~~sh
python3 -B tools/abi5/fc24/companions.py "$OUT" "$PAIR" "$(jq -r .report "$PAIR/gate.json")"
/usr/bin/python3 -B tools/verify_abi5_surface.py "$OUT"
python3 -B tools/verify_rule_baseline.py "$OUT/reference"
python3 -B tools/verify_binary_baseline.py "$OUT/reference"
python3 -B tools/verify_binary_baseline.py "$OUT/native" --web "$OUT/web" --require-lane 32
node tools/web/verify.cjs --sdk "$OUT/native" --web-dir "$OUT/web"
/usr/bin/python3 -B tools/verify-abi5-reference.py "$OUT/native" "$OUT/reference" --web-dir "$OUT/web"
python3 -B tools/verify-abi5-consumers.py "$OUT"
~~~

Only the reference SDK and Web files come from the reviewed pair.
Rebinding verification-only web metadata to the new host library
creates a different combination. Keep the original P0 receipts separate.
Do not treat paired adapter performance or the earlier release owner's
approval as evidence for this host. Follow docs/engineering/abi5-370-migration.md
for the remaining comparison and recovery gates. Roll back development
by discarding the isolated output after retaining evidence.
