# Brownie C SDK for Windows x64

The Windows SDK ships `brownie-preview.dll`, `brownie-preview.lib` and
`include/brownie.h`. The DLL retains its existing filename. The SDK
compatibility guarantee applies to the named ABI revision 2 exports declared in
`brownie.h`, with natural x64 alignment and the documented calling convention.
`include/brownie_preview.h` continues to expose separate preview extensions.
Use [staged compilation](staged-compile.md) to prepare a compatible candidate
in bounded steps while serving requests with an existing Program.
For ELF hosts, see the [Linux AMD64 SDK](linux-c-sdk.md).

## Run the samples

Extract the ZIP, open an x64 MSVC Developer Command Prompt and run this from its
`embed` directory.

```bat
cl /nologo /std:c11 /MT /W4 /WX /Iinclude examples\sdk-host.c brownie-preview.lib /Fesdk-host.exe
sdk-host bytes
sdk-host host
sdk-host staged examples\policy-staged.json examples\run-staged.json
```

The first sample runs a rule with two input bytes, including a zero byte, and
reads the same two bytes from the completed event. The second sample services
one typed `i32` request using the registered catalog import, then steps the
rule to completion. Both return 77. The sample policies and run configurations
grant only the capability used by their respective rule.
The staged sample cancels one candidate, publishes another, and returns 77 for
the existing request and 88 for the new request.

## Lifecycle and buffers

For a persistent service, see [rule replacement](rule-replacement.md).

1. Call `bc_get_abi_info_v2` and check the revision, pointer width and structure
   sizes before creating an Engine. Initialize the exact `struct_size` for
   diagnostic, entry-info and event outputs before passing them to the API.
2. Create the Engine with its policy, compile a Program, then create one or
   more Instances from that Program with a run configuration. Compilation
   copies source and catalog bytes. Instance creation copies input bytes.
   Use the existing SDK limits in `brownie.h` and the policy and run JSON.
3. Step an Instance until a terminal event. For a host request, inspect the
   import ID, consume or copy its request payload and reply with that
   Instance's exact request ID. The request view expires on the next step,
   reply, cancellation or destruction of the same Instance. The sealed output
   of a completed Instance is valid until its destruction.
4. Destroy live Instances, release Programs and destroy the Engine. Keep
   lifecycle calls on the Engine's creating OS thread. This SDK runs in the
   trusted native host process. CLI worker and AppContainer isolation are
   separate entry points.

An upgrade can replace the DLL for existing revision-2 host executables on
their next process start. Keep the previous DLL with its import library and
headers for rollback. Test with the process stopped between replacements and
keep protocol and platform restrictions in the header.

## Assemble and verify from source

Build the locked release CLI and use the optimized profile from
`python -B tools/build-embed-preview.py --profile optimized`.

```bat
python -B tools/package-windows.py --exe build\browniec.exe --embed build\embed-preview-BUILD\optimized --sdk --output brownie-c-sdk.zip
```

The packager checks the embedded DLL, import library and headers against
their build receipt and compiles and runs the examples against the extracted
DLL. Verify a recorded ZIP digest with `--verify ZIP --sha256 DIGEST`.
Use the same `--embed PROFILE_DIR --sdk` arguments to repeat the native tests
against an existing ZIP.

SDK v0.20.0 adds the optional typed i32 entry in
`include/brownie_scalar_entry.h`.
