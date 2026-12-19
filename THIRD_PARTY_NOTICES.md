# Third-party notices

Project-owned Brownie C code, headers, tools, examples, and documentation are
licensed under `Apache-2.0 WITH LLVM-exception` (`Copyright 2026 0disoft`).
See [LICENSE](LICENSE), [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), and
[NOTICE](NOTICE). Material with separate license notices (including the
`editors/vscode` package under `Apache-2.0`) retains its respective terms and
attribution.

## Fairy C runtime and SDK

Upstream Fairy C (`0disoft/fairyc`) updated its project-owned license to
`Apache-2.0 WITH LLVM-exception` (`Copyright 2026 0disoft`) in commit
`34a882d0d5d13cab760e7b20ddad17a28cc9918f`. The pinned revisions recorded below
retain their original declaration links and notices at those revisions.

The native Linux Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from
`v2.95.0`, revision `abaea5aedca16b2c83bfa76ea7c369b513d2cf9e`, and
SDK `2.0.0`. At that pinned revision, the incorporated project-owned Fairy C
code carried `Apache-2.0`. See the Linux [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/abaea5aedca16b2c83bfa76ea7c369b513d2cf9e/LICENSING.md).

The native Windows Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from
`v0.39.0`, revision `f08bfdbc64378eb7de3378a2d11851bd709fa4fe`, and
SDK `0.9.0`. The incorporated project-owned Fairy C code carries
Apache-2.0 and retains upstream authorship and applicable source notices. The
copy of Apache-2.0 in `LICENSE` covers both projects' Apache-licensed portions.

The C SDK build embeds the pinned Fairy C runtime sources with Brownie's trap
configuration. The Windows and Linux builds set the allocator alignment to
match their respective native runtime. The authoritative input paths and
digests are in `toolchain.json` and `native/runtime-engine/transport.json`.

See the Windows [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/f08bfdbc64378eb7de3378a2d11851bd709fa4fe/LICENSING.md).
The distribution uses the host operating system's runtime libraries. The
Fairy C compiler and its Go and TOML dependencies are build-time inputs.
