# Interactive console

Run the take-stones game using the native Windows or Linux AMD64 CLI. Type a
number and press Enter at each prompt. Take the last stone to win, or enter `0`
to leave. The game lives in a single Brownie C source file.

```powershell
./build/browniec.exe run examples/take-stones.brc --interactive
```

```sh
./build/browniec run examples/take-stones.brc --interactive
```

Use `module main` with an entry of `fn i32 main()` and
`import host::console as console;`. The executable supplies the catalog and
grants the console capability for the selected run. Use this mode with trusted
local source. Console execution uses text mode, with the built-in console as
its only capability. Sandboxed workers, JSON output, and external host
configuration are incompatible with the console commands.

A [two-file version of the game](../../examples/projects/interactive-stones/project.json)
keeps the computer's moves in a separate guest module. The project manifest
names the entry function, lists relative source paths, and must require
exactly `console.interactive`. The entry must be a visible `i32` function
with no parameters. The ordinary host project compiler allows up to 16
sources and 4,096 bytes of source in total.

```sh
browniec console run --project examples/projects/interactive-stones/project.json
browniec run --project examples/projects/interactive-stones/project.json --interactive
```

Both forms accept `--timeout-ms N`. Use `browniec console run SOURCE` for
a single source.

| Call | Successful result |
| --- | --- |
| `console::write(ref u8[])` | `Result<i32,u32>` with value `0`. Writes up to 4,096 UTF-8 bytes to stdout immediately, without adding a newline. |
| `console::read_line()` | `Result<brownie::bytes::Buffer,u32>` with up to 256 bytes. A line ends at LF or CRLF. The returned bytes exclude the delimiter. EOF after data ends a final unterminated line. |
| `console::read_i32()` | `Result<i32,u32>` with a signed 32-bit integer. A leading minus is allowed. All remaining characters must be ASCII decimal digits. |

Both reads return error `1` at EOF before any bytes and error `2` for an
overlong line. An overlong line is consumed through its delimiter or EOF.
Error `3` reports I/O failure or invalid UTF-8 on write. `read_i32` returns
error `4` for invalid decimal text or an out-of-range value. A blank line is
a successful empty `read_line` result.

The run allows up to 256 console calls and waits for input without a time
limit by default. Use `--timeout-ms N` to set a time limit for the entire run,
including time waiting for input. `N` is a decimal integer from 1 through
4,294,967,295. For example, `--timeout-ms 60000` sets a 60-second limit.
Ctrl+C cancels a run at the terminal. Output already written is
visible after cancellation or another run failure. A normal completion exits
with status 0 and leaves stdout to the guest. Runtime failures use the existing
text diagnostics and exit codes.

Run `python -B tools/verify-interactive-cli.py build/browniec` against a native
build for the console regression tests. On Windows use `build/browniec.exe`.
Add `--long-wait` to test completing a partially entered line after 60 seconds.

## Check and test a console program

`browniec console check SOURCE` compiles with the built-in console catalog
and checks the entry point without executing any guest code. It reports
`checked` on stderr after a successful check.

`browniec console test SOURCE INPUT EXPECTED` runs a scripted scenario in
the same CLI process. INPUT and EXPECTED are local files of up to 4,096 bytes
each. INPUT uses the same LF, CRLF, line length and EOF rules as the interactive
route. EXPECTED contains the exact output bytes, including any newlines the
guest writes. The test uses only the built-in console imports.

The command prints `PASS console scenario` and exits 0 after normal guest
completion if the output matches and the guest consumed all input. It exits
1 for a mismatch and prints the first differing output offset, or the first
unconsumed input offset, on stderr. Offsets are zero-based. An output mismatch
takes precedence when both differ. Compile, runtime and file errors retain
their usual diagnostic exit codes. The command never reads terminal input,
and the compared guest output stays off stdout.

The check and test commands also accept `--project FILE` in place of SOURCE.
They use the same manifest, capability checks, and compiler as live play.

Run `python -B tools/verify-console-scenarios.py build/browniec` to verify the
commands against a native build. Use `build/browniec.exe` on Windows.
