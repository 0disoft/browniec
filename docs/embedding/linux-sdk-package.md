# Brownie C SDK for Linux AMD64

The SDK exposes C ABI revision 2 on Linux AMD64 with glibc. Use a tar extractor
that preserves `libbrownie.so -> libbrownie.so.2`. Keep `libbrownie.so.2` next to
the compiled example or in a directory available to the system library loader.

From the extracted SDK directory, compile the example as a C11 client and run
its binary-output, typed-host-reply, and staged replacement cases.

```sh
cc -std=c11 -Wall -Wextra -Werror -Iinclude examples/sdk-host.c -L. -lbrownie \
  -Wl,-rpath,'$ORIGIN' -o sdk-host
./sdk-host bytes
./sdk-host host
./sdk-host staged examples/policy-staged.json examples/run-staged.json
```

The `bytes` and `host` cases return 77. The `bytes` case also returns the
two output bytes `41 00`. Staged replacement preserves the old request's
result (77) and serves the new request with the replacement (88).
The SDK runs inside the host process. Keep each handle on the Engine's creating
OS thread and use the run limits to bound guest execution.

`receipt.json` identifies the source revision, build profile, and Fairy C pin.
`SHA256SUMS.txt` covers regular files. Check the separate archive digest before
extraction. See `LICENSE` and `THIRD_PARTY_NOTICES.md` for licensing.

SDK v0.20.0 adds the optional typed i32 entry in
`include/brownie_scalar_entry.h`.
