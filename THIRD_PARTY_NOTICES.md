# Third-party notices

Project-owned Brownie C code, headers, tools, examples, and documentation are
licensed under Apache-2.0. See [LICENSE](LICENSE). Material with separate
license notices retains its respective terms and attribution.

## Fairy C runtime and SDK

The native Linux Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from
`v1.29.2`, revision `ad764cb92aec8d3ec202d01de338f5aa25ae2a60`, and
SDK `2.0.0`. See the Linux [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/ad764cb92aec8d3ec202d01de338f5aa25ae2a60/LICENSING.md).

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
