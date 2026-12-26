# Linux AMD64 language 24 migration profile

This development profile builds Brownie 3.70.0, ABI 5, Engine 1, Rule 3 and Fuel 4.
The output is a development candidate. It has no deployment approval.
Keep the existing root toolchain.json and archived bundles intact.

Use the published [Fairy C v4.43.0](https://github.com/0disoft/fairyc/releases/tag/v4.43.0)
compiler from commit 68308e2596627f562d8b6558dd127d08ababeefc.
The Linux archive SHA-256 is
f901c0988f2c70fcc841449992121f6d0d856cf2917be93da9cbd7ae27a22b26.
Verify the archive before extracting it. Use the executable named fairyc
from this archive. Keep a local Fairy Git repository at the path configured
in the root toolchain.json, with the pinned commit available. Its working
tree is never compiled. The build reads the runtime sources and the two
compiler-specific bridge files from the pinned Git objects.

For the reference and Web builds, run tools/consumer-v4/package.sh
from a clean checkout of the same Fairy commit. Use the published
fairyc and fairyc-lsp in the resulting kit/bin and keep the matching
fairyc-brownie adapter. The compiler and adapter hashes are pinned
separately in this directory's toolchain.json.

## Development selection

On Linux AMD64 the local build/abi5-dev link selects a directory with
kit/bin/fairyc, kit/bin/fairyc-brownie, kit/share/brownie and an sdk link
to a verified development bundle. Use the [bundle workflow](../../../docs/engineering/abi5-bundles.md)
with an explicit --fairy-kit for the initial build. Verify the bundle
and keep the previous SDK paths before changing the development links.
Point build/sdk5, build/sdk5-reference and build/web5 to abi5-dev/sdk/native,
abi5-dev/sdk/reference and abi5-dev/sdk/web respectively. These are local
development links only. Leave deployment roots untouched.

With this selection, python3 -B tools/build-abi5.py (including --reference)
and python3 -B tools/web/build.py rebuild all three components together.
They require the matching native and Emscripten build environments.
The sdk pointer moves only after the build and contract checks succeed.
Run bundle verification separately before using any build as a candidate.
The bundle CLI also selects this kit unless an explicit kit is supplied.
To recover, stop development builds, restore the three previous SDK links,
then remove the abi5-dev selector. The historical root compiler and its
setup receipt remain available for language 21 throughout.

## Isolated native build

Run from the Brownie checkout on Linux AMD64 with the reviewed GCC toolchain.
Set FAIRYC24 to the absolute compiler path and OUT to a fresh directory.
For a native-only language 24 candidate, pass both flags below. This
explicit candidate command leaves development links untouched.

~~~sh
python3 -B tools/build-abi5.py --candidate "$OUT" --fairyc24 "$FAIRYC24"
/usr/bin/python3 -B tools/verify-abi5.py "$OUT/native"
python3 -B tools/verify_rule_baseline.py "$OUT/native"
python3 -B tools/verify_binary_baseline.py "$OUT/native" --require-lane 32
~~~

The sources under src are the reviewed language 24 engine. Their starting
point is the v3.70 language 21 port with the approved alloc declarations
on source_snapshot.freeze_wide and duplicate. Maintain this profile directly.
The parent language 21 sources remain available for legacy builds.
The two profiles have separate host and SIMD adapters. They share ABI
headers, SDK packaging, runtime generation, engine extensions and checks.

The build stages .build/native/engine and records .build/native/effects.json.
It verifies compiler bytes, SDK identity, allowed allocation effects and the
locked host release. The native compiler checks the lock against the actual
GCC and host inputs. The shared runtime generator preserves five extra blank
lines compared with the original verification kit. Only the host-release
entry in fairy.lock changed. The engine graph and output library match.
When deliberately changing inputs, prepare --host-library --release in a
disposable staged engine and review the full diff before updating fairy.lock.
Normal builds must never refresh the lock automatically.

The old build-abi5-fc24.py command forwards to the same build with the
compiler from the supplied kit. It preserves the engine and effects paths.
The kit's sealed migration and host copies are no longer build inputs.

## Reference and browser integration

Use the Fairy tag's tools/brownie-baseline/p0.sh --paired24 procedure
in VALIDATION.md with a clean matching kit, the 3.70 frozen bundle,
the published verification SDK inputs/control.json and the pinned web24 digest. PAIR is the fresh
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
