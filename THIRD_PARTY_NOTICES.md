# Third-party notices

Project-owned Brownie C code, headers, tools, examples, and documentation are
licensed under Apache-2.0. See [LICENSE](LICENSE). Material with separate
license notices retains its respective terms and attribution.

## Fairy C runtime and SDK

The native Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from
`v0.1.0-preview.6`, revision `740fa587075c1714bee5744090096bf511bb49c5`, and
SDK `0.0.0-stage0.88`. The incorporated project-owned Fairy C code carries
Apache-2.0 and retains upstream authorship and applicable source notices. The
copy of Apache-2.0 in `LICENSE` covers both projects' Apache-licensed portions.

The C SDK build embeds the pinned Fairy C runtime sources with Brownie's trap
configuration. The Windows and Linux builds set the allocator alignment to
match their respective native runtime. The authoritative input paths and
digests are in `toolchain.json` and `native/runtime-engine/transport.json`.

See the pinned [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/740fa587075c1714bee5744090096bf511bb49c5/LICENSING.md).
The distribution uses the host operating system's runtime libraries. The
Fairy C compiler and its Go and TOML dependencies are build-time inputs.
