---
title: Host Integration, Isolation, and Embedding
description: Tell apart what the public CLI runs today, what lives in internal Engine code, and what is still planned.
---

- **Projects and I/O.** `check/run --project FILE` accepts 16 sources by default, or 32 with `--project-32`. Byte rules accept a file or stdin, and configured runs can publish output under policy.
- **Host calls.** An explicit catalog and grants govern typed requests. The CLI accepts reply fixtures and supports process adapters on Windows.
- **Operating-system isolation.** Windows uses AppContainer. Linux uses a seccomp worker for a single-source byte rule with `--input FILE` or `--stdin`. Isolation setup failure returns `unavailable` (exit `4`).
- **C SDK.** Windows and Linux AMD64 support C ABI revision 2 with `brownie.h`. Engines are thread-owned, with explicit compile, step, reply, cancel, and teardown calls. C SDK execution takes place in the host process.
