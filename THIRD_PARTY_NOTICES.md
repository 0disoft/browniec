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
`v3.29.0`, revision `4c6664aa4aeeb74739e9972a7dcce832c5194582`, and
SDK `2.0.0`. The incorporated project-owned Fairy C code carries
`Apache-2.0 WITH LLVM-exception`. See the Linux [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/4c6664aa4aeeb74739e9972a7dcce832c5194582/LICENSING.md).

The native Windows Brownie C CLI and C SDK use Fairy C
`v0.39.0`, revision `f08bfdbc64378eb7de3378a2d11851bd709fa4fe`, with bundled
SDK `0.9.0`. The project locks standard-library SDK `2.0.0`.
The Windows compiler archive and its embedded runtime retain their original
`Apache-2.0` notice. See the Windows [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/f08bfdbc64378eb7de3378a2d11851bd709fa4fe/LICENSING.md).

Project-owned Brownie C code on both Linux and Windows carries
`Apache-2.0 WITH LLVM-exception`. The SDK version in `fairy.lock` identifies
the project's standard library. The compiler's default SDK version comes
from `bundledSdkVersion` in `toolchain.json`.

The C SDK build embeds the pinned Fairy C runtime sources with Brownie's trap
configuration. The Windows and Linux builds set the allocator alignment to
match their respective native runtime. The authoritative input paths and
digests are in `toolchain.json` and `native/runtime-engine/transport.json`.

The distribution uses the host operating system's runtime libraries. The
Fairy C compiler and its Go and TOML dependencies are build-time inputs.
