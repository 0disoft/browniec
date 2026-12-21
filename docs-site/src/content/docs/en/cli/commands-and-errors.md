---
title: CLI Usage and Common Errors
description: Public browniec commands, exit codes, and quick fixes for common errors.
---

> This page covers the legacy `browniec` CLI (0.73, ABI 2) for existing projects. For new integrations, start with [your first ABI 5 rule](../../v3/first-rule/).

Use `check` to verify and `run` to execute. Both accept `--project FILE`; add `--project-32` to raise the source count from 16 to 32 within the same 4096-byte source budget. `eval-i32` calls `evaluate(i32)`. Inspection never runs the guest.

## Public Commands

<!-- cli-output:start -->
| Command | Output option | Channel | Schema |
| --- | --- | --- | --- |
| `browniec --version` | — | `stdout` | — |
| `browniec --version` | `--json` | `stdout` | `browniec.version/v1` |
| `browniec check SOURCE` | — | `stderr` | — |
| `browniec check SOURCE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check SOURCE --isolated` | — | `stderr` | — |
| `browniec check SOURCE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --source-manifest` | `--json` | `stdout` | `browniec.source-manifest/v1` |
| `browniec check --project FILE --policy FILE --run FILE --effective-config` | `--json` | `stdout` | `browniec.effective-config/v1` |
| `browniec check --project FILE --isolated` | — | `stderr` | — |
| `browniec check --project FILE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | — | `stderr` | — |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | — | `stderr` | — |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --isolated [--fuel N]` | — | `stderr` | — |
| `browniec run SOURCE --isolated [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --isolated [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --isolated [--fuel N]` | — | `stderr` | — |
| `browniec run --project FILE --isolated [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --isolated [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | — | `stderr` | — |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | — | `stderr` | — |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE` | — | `stderr` | — |
| `browniec check --project FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | — | `stderr` | — |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --isolated --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --isolated --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec eval-i32 SOURCE N [--fuel N]` | — | `stderr` | — |
| `browniec eval-i32 SOURCE N [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec eval-i32 SOURCE N [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | — | `stderr` | — |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec catalog-diff OLD NEW --deny-new-write` | — | `stdout` | — |
| `browniec catalog-diff OLD NEW` | `--json` | `stdout` | `browniec.catalog-diff/v1` |
| `browniec test-i32 SOURCE CASES [--fuel N]` | — | `stderr` | — |
| `browniec inspect SOURCE --ir` | — | `stdout` | — |
| `browniec inspect SOURCE --ir` | `--json` | `stdout` | `browniec.ir/v1` |
| `browniec inspect SOURCE --limits` | `--json` | `stdout` | `browniec.limits/v1` |
<!-- cli-output:end -->

The table shows successful output. A dash in the option column means the default text mode. Text errors go to stderr. JSON options emit a single object to stdout, including source errors.

## Exit Codes

- **`0`**: Completed cleanly (even when guest `return_i32` is non-zero)
- **`2`**: Bad CLI flags or `--fuel` out of `0..16000000`
- **`3`**: Compile/type/borrow failure or `compile_limit` exceeded
- **`4`** — Policy, unsupported mode, or isolation setup rejection (`unavailable`)
- **`5`**: Runtime trap or quota (`fuel`, `overflow`, `zero_divisor`, `bounds`, `frame_limit`)
- **`6`**: Internal compiler/VM invariant error
- **`7`**: Source file IO failure (`input_io`)

## Common Errors and Fixes

1. **`fuel` error (exit `5`) on loops or arrays**: Remember that array initialization costs `65,537` Fuel before `main()` runs. Pass `--fuel 100000` or `--fuel 1000000`.
2. **`unavailable` (exit `4`) with `--isolated`**: Windows supports single-file `check` and `run` for scalar, fixed-array, plain-record and retained byte/text programs. Linux accepts `run SOURCE --isolated` for a byte entry with `--input FILE` or `--stdin`. Setup failures and unsupported combinations stop the command.
3. **`compile_limit` (exit `3`) on larger files**: Public CLI input is capped at `4096` UTF-8 bytes, `1024` tokens, `16` functions, and `256` instructions.
4. **Runtime trap (exit `5`)**: Check `error.kind` and `byte_offset` with `--json` to spot `overflow`, `zero_divisor`, or out-of-range `bounds`.
