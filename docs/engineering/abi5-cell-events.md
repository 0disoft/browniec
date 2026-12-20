# Fixed-width cell verification for Brownie C 3.25.0

Ubuntu Linux AMD64, 2026-12-21. Both profiles used Fairy C v2.102.0.
The private compiler and VM return arrays each contained six uint32_t
elements. Neither generated C file referenced bc3_cell_pack or bc3_cell_unpack.
The public engine record remains 104 bytes.

Run the [two SDK builds](../embedding/abi5.md#scalar-reference-profile-in-324)
and the normal ABI 5 verifier. For the additional JavaScript check, run
from the repository root with Node.js (tested with v26.15.1):

```bash
set -eo pipefail
gcc -std=c11 -Wall -Wextra -Werror -Ibuild/sdk5/include tests/embed/abi5_cells.c \
    -Lbuild/sdk5/lib -l:libbrownie.so.5 -o build/abi5_cells
for sdk in build/sdk5 build/sdk5-reference; do
    LD_LIBRARY_PATH="$sdk/lib" build/abi5_cells --dump | node tests/embed/abi5_cells.mjs
done
```

The test executes x + 0 for i64, u64 and index. It checks zero, all ones,
2^31, 2^32 - 1, 2^32, 2^53 + 1, both signed extremes and an asymmetric
word pattern. The C checks also cover a compiler diagnostic at offset
65536, failure name length, arithmetic trap offset, Fuel and generation.

The 27 concatenated records had SHA-256
`905dbe0a1ec6e36017539ad48e053daeae4801e2cbba4419ef9e261eba19273c`
for the prior 3.24.0 native SDK and both 3.25.0 builds. Node decoded both
new streams using DataView and BigInt. This checks native records offline.
No browser, wasm32 backend or 32-bit address space was tested.
