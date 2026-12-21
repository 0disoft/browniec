# ABI 5 browser handoff for the proposed 3.28.0

Historical baseline. See the [3.30 browser SDK and Chrome results](abi5-web.md) for the completed integration.

Brownie C stays at 3.27.0. On 2026-12-21 the Ubuntu AMD64 probe used
Fairy C commit `97faf323b2c0d0e151ae4e5b1e4f205e2ced8136`, Emscripten
3.1.69 and headless Chrome 159.0.8154.112. Only the standalone Fairy
echo function ran in Chrome. No Brownie module was produced.

## Reproduction

Build the Go CLI from that Fairy checkout with `go build -o /tmp/fairyc-web ./cmd/fairyc`.
Keep it separate from Brownie's pinned Linux compiler. In a fresh temporary
directory, copy Fairy's `examples/browser_scalar/fairy.toml` (language 23),
create `src/main.fy` with the following contents and put emcc and Node on PATH.

```text
extern C bc5_add(a: i64, b: i64) -> i64
export cell(a: i64, b: i64) -> i64 { return unsafe { bc5_add(a, b) } }
export echo(x: i64) -> i64 { return x }
```

```sh
target=wasm32-unknown-emscripten
/tmp/fairyc-web capabilities --target "$target" --json
/tmp/fairyc-web check --target "$target"
/tmp/fairyc-web experimental build-lib --target "$target" --cc emcc \
  --export main::cell=fairy_cell --output build/cell.zip
```

Source checking passes. The link request fails before emcc with
`unsupported wasm32 dependency: $p1::main::cell -> extern bc5_add`.
The real [cell codec](../../tools/abi5/cell_codec.h) supplies this primitive.
The desired link resolves it inside the module, without a JS import.
For example, the signed bit carriers -1 and 1 must yield 0 from the
raw primitive. Brownie's separate checked unsigned addition traps on this sum.

The same compiler reports `emitC=false`, `linkLibrary=true` and
rejects `experimental emit-workspace-c --target wasm32-unknown-emscripten`.
Running the target check on a copy of the generated 3.27 engine also
reports `wasm32 source checks require language 23` for language 21.
Changing the manifest alone cannot resolve the foreign call restriction.

## Positive control

Select only the independent echo function in the same workspace.

```sh
/tmp/fairyc-web experimental build-lib --target "$target" --cc emcc \
  --export main::echo=fairy_echo --release --output build/echo.zip
unzip build/echo.zip -d site
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

Run in the browser console at the server root.

```js
const {load} = await import('./fairyc.mjs')
const lib = await load()
const v = new DataView(new ArrayBuffer(8))
const xs = [0n, 1n<<31n, 1n<<32n, (1n<<53n)+1n, (1n<<63n)-1n,
            1n<<63n, 0x89abcdef01234567n, (1n<<64n)-1n]
for (const x of xs) {
  v.setBigUint64(0, x, true)
  const y = lib.fairy_echo(v.getBigInt64(0, true))
  if (BigInt.asUintN(64, y) !== x) throw Error('wrong bits')
}
```

All eight patterns passed. The control Wasm SHA-256 was
`1c704f5d9f0d3ddafd43cf9a2b05dd5b86d662c8c3db76dbef36e3a25a328623`.

## Resume criteria

Obtain a pinned Fairy browser compiler and language revision with a
supported C emission or static link command, runtime input list, memory
and stack settings, and a way to link the scalar codec and host shims.
Port the separate engine workspace to the supported language and adapt
the Linux host's 64-bit scratch slots for wasm32. Retain the native lock.

Compile the trusted [movement source](../../examples/v3/move_x_v1.brc)
through the actual Brownie verifier and VM. Compare with the
[native vectors](../../examples/v3/move_x_v1.json). The 3.27 Linux run
returned 7 with 5 Fuel. Overflow retained x = 2147483647 with error 6 at
offset 49 and 4 Fuel. Repeat the full-width cell checks through that
same engine. A direct Fairy addition or echo cannot establish this result.

## Stage 9 Worker transport probe

The [browser tests](../../tests/browser/check-worker.cjs) run independently
of the SDK. Use the positive control above and make Playwright available
to Node with Chrome installed. From the repository root, pass the absolute
path to the unpacked echo site.

```sh
node tests/browser/check-worker.cjs /path/to/site
```

The harness serves the four required files on loopback. It checks the
generated loader and Wasm digests against the trusted build record. The
loader rejects Wasm imports, shared memory and memory limits other than
the fixed 16 MiB of this control. The limit applies to Wasm linear memory.
It does not cap the browser process or JS heap.

Chrome 159.0.8154.112 passed the following sequence on Ubuntu AMD64.

1. A deliberately unanswered preparation expired. A second worker failed
   to fetch its module. Neither worker could accept more ticks.
2. A fresh worker returned two 64-bit cells. The host ignored a duplicate
   prior reply and an injected reply with the wrong generation.
3. A busy worker exceeded its 100 ms tick deadline. The host terminated
   it, rejected concurrent submissions and required explicit preparation.
4. The replacement started with zero calls. Its first tick discarded a
   reply tagged with the previous generation and ran exactly once.
   Closing rejected an outstanding request and prevented another prepare.

The Linux 3.27 engine and tick tests passed against both SDK profiles.
They cover invalid source, short and oversized inputs, explicit failure,
overflow, Fuel deferral and stale handles. The native deadline and revoke
tests also passed. Browser testing of Brownie approval, source recovery,
event parity and resource limits remains blocked on the stage 8 link.
The probe is excluded from the SDK and provides no guest-facing API.

## Stage 10 measurement handoff

The [native and browser measurements](abi5-game-batch.md) separate plan
execution from message costs. Neither changes the default SDK path.
