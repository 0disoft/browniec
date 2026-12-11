# Embed Brownie C from Rust

`brownie-embed` loads the Brownie C SDK for Windows AMD64 or Linux GNU AMD64
and checks revision 2 and the C layout before creating an Engine. The crate
has no Cargo dependencies. Use it from a Brownie C checkout with
`brownie-embed = { path = "../browniec/bindings/rust" }` in your `Cargo.toml`.
Install the native SDK separately and pass its library file to `Library::load`.

Use a trusted SDK and trusted dependencies. Loading native code is the one
unsafe operation in the wrapper's public API. All guest work runs inside the
host process under the SDK's policy and Fuel limits. Switch SDK versions in
a fresh process and keep the SDK's native process and thread rules.

## Try the same host with either SDK

From the Brownie C checkout, provide the library and the `examples` folder
from an extracted SDK. On Windows these are inside the SDK's `embed` folder.

```sh
cargo run --manifest-path bindings/rust/Cargo.toml --locked --offline \
  --example host -- /path/to/sdk/libbrownie.so.2 /path/to/sdk/examples
```

On Windows pass `brownie-preview.dll` as the first argument. The example
returns `77` with the binary output `41 00` and exercises cancellation. When
the catalog extension is available, it also runs a staged compile, answers
one typed host request, and returns `77`. The command works with SDK v0.39.0
and reports the extension as absent there.

## Replace a byte-input project in stages

From v0.62.0, [the project example](examples/project.rs) uses the optional
`bc_get_project_compile_session_api_v3` table. The base ABI remains at
revision 2. Run it with a trusted SDK and its staged policy and run fixtures.

```sh
cargo run --manifest-path bindings/rust/Cargo.toml --locked --offline \
  --example project -- /path/to/sdk/libbrownie.so.2 /path/to/sdk/examples
```

1. Call `engine.project_compiler()?`. With `None`, the host can continue
   using its existing Program. A rejected or incompatible table is an error.
2. Call `compiler.begin(&sources, "app", "solve")?` to select a public
   `i32` entry taking `ref u8[]`. The SDK snapshots the names and sources.
   Check `compiler.limits()` for file count, individual size and total bytes.
   Engine policy can lower these ceilings.
3. Call `session.step()?` once per scheduling turn on the Engine owner
   thread. Between `ProjectProgress::Pending` steps the example serves a
   request with the old Program. No background thread is created.
4. On `ProjectProgress::Ready`, the host owns an ordinary Program. Choose
   when to switch requests to it. The example checks that the new Program
   returns 88 while the original still returns 77.

A project and a catalog candidate share one compile slot per Engine.
Dropping a pending session cancels it. Explicit `cancel()?` returns
`Some(ProjectWork)` for cleanup or `None` if already finished. A terminal
diagnostic consumes the session. A subsequent step returns
`Error::CompileSessionFinished`. Session and Program lifetimes are tied
to the Engine, independent of the source strings and compiler wrapper.

`ProjectWork` records the phase, preparation bounds, observed heap and bridge
operations and elapsed nanoseconds for one successful call. Timing can be
zero. See [staged compilation](../../docs/embedding/staged-compile.md) for
the restricted syntax, units and measurement coverage.

## Ownership and optional compilation

- `Library::engine` takes a `brownie.policy/0.3` document. `Engine::compile`
  compiles a revision 2 `main::main` entry without a host catalog.
- Programs borrow the Engine and Instances borrow the Program. Rust drops
  them in that order from the Instance up. Keep Engines and their children
  on their creating thread. The types implement neither `Send` nor `Sync`.
- `Program::instantiate` takes input bytes and an explicit `brownie.run/0.3`
  document. `Instance::step` takes nonzero work units. It returns owned bytes
  for a completed result or a host request. Reply to the same Instance with
  the exact request ID and a typed TLV. A wait event leaves the request pending.
- `Engine::catalog_compiler` returns `Ok(None)` when the optional export is
  absent. It returns an error if present but rejected or incompatible. Only
  a successfully queried compiler can begin a catalog project. The run
  document supplies its compile authority. Drop a pending session to cancel
  it, or call `cancel` to observe the SDK result. `Ready` transfers an ordinary
  Program. Pending sessions occupy the Engine's existing single compile slot.
- Diagnostics own their text and describe byte ranges in the given source
  order. The wrapper keeps explicit native limits, grants and result status
  codes available to the host.

## Verify locally

Run `cargo test --manifest-path bindings/rust/Cargo.toml --locked --offline`
to check the ownership and thread constraints. Run the old/new SDK smoke test
on Windows or Linux with a v0.39.0 library and a candidate library, using an
extracted candidate SDK `examples` directory as their shared fixture input.
The candidate must support catalog compilation and project v3. Add
`--without-project LIBRARY` to test an ABI 2 library lacking the project
v3 export. This check is separate because an SDK without catalog support
may still provide project v3.

```sh
python -B tools/verify-rust-embedding.py --previous OLD_LIBRARY \
  --candidate NEW_LIBRARY --fixtures SDK_EXAMPLES
```
