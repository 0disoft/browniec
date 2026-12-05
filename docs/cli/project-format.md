# Explicit project metadata

Date: 2026-11-05. Accepted native metadata format: brownie.project/0.3.
This locally adopts the reviewed project source-map shape from the reference
design, with the checks below. It adopts no other external schema or command.
The [schema](../../schemas/project.schema.json) supports editors; native
project_manifest admission is authoritative for the extra semantic checks.

## Required fields

The root is exactly one JSON object with all five fields:

| Field | Value |
| --- | --- |
| schema | Exact string brownie.project/0.3 |
| name | 1..80 ASCII lowercase letters, digits and hyphens; first is a letter/digit |
| entry | Object with module and function strings |
| sources | 1..32 objects, each with module and path strings |
| requires | 0..256 unique requirement strings |

There are no defaults, optional extension fields or ignored values. Field order
is immaterial. Unknown and duplicate keys fail in every object; comparison uses
decoded strings, so Unicode escapes cannot hide a duplicate. Trailing commas,
comments, multiple roots, wrong scalar/container types, invalid UTF-8/escapes
and missing fields fail. The whole input is at most 65536 original UTF-8 bytes.
Accepted schema nesting is at most three; no recursive parse or unknown-value
walk occurs. A leading BOM fails.

Modules use canonical double-colon-separated existing language identifiers, up
to 128 bytes. Functions use one existing identifier, up to 64. Reserved words
and guest roots std/brownie fail under the existing declaration rules. Source
module identities are unique and the entry module must occur in the source map.
The [native snapshot binding](../engineering/project-sources.md) now proves each
exact member identity/header and selected public i32 entry. Complete executable
admission follows through the retained module Program. The
[native project Program](../engineering/project-program.md) now rechecks that
exact binding, retains the complete Project and admits its selected executable.

Member paths are canonical root-relative ASCII source names up to 240 bytes,
ending in lowercase .brc or .fy. The [input primitives](../engineering/project-input.md)
define the complete spelling/device checks. Duplicate paths, including ASCII
case collisions and equivalent JSON-escaped spellings, fail even on a
case-sensitive host. Module identities retain language case sensitivity.

Requirements have at least two dot-separated lowercase alphanumeric segments,
each starting with a letter; total length is at most 128 bytes. Duplicate decoded
requirements fail. These are declarations, not run grants, host registrations
or policy ceilings. Parsing a nonempty list grants nothing.

## Native ownership and limits

The parse function in project_manifest returns an opaque owning Project only
after complete schema, uniqueness and entry-map checks. It copies decoded values;
no input borrow or mutable field escapes. Read-only accessors expose project/
entry names, source module/path pairs and declared requirements. Out-of-range
source/requirement queries fail. Error offsets refer to original JSON bytes;
global entry-map failure uses offset zero.

Decoded semantic strings total at most 44816 bytes:
80 + 128 + 64 + 32*(128+240) + 256*128.
Private pool capacity is bounded by the smaller of that total and input length;
schema text is checked without retention. Fixed metadata uses 32 source pairs
and 256 requirement spans. There is no DOM or retained raw JSON copy.
Requirement uniqueness needs at most 32640 comparisons of up to 128 bytes;
source-map uniqueness needs at most 496 module/path comparisons.

Metadata accepts up to 32 sources. Ordinary CLI projects use a 16-file default
and offer a 32-file profile with `--project-32`. Both profiles allow 4096
aggregate source bytes, enforce the same per-path 240-byte limit and retain
the compiler's function, record and import limits. The expanded profile allows
4096 bytes of member paths in total. The manifest format and schema are shared.

## Availability

The [complete example](../../examples/projects/hello/project.json) includes two
source files and an explicit public i32 start entry. Use `check --project FILE`
to compile an anchored project or `run --project FILE` to execute its entry.
The Windows and Linux native collectors enforce rooted member opens, reject
prohibited aliases and snapshot bytes before compilation. Metadata admission
itself is filesystem-free. For options and platform coverage, see the
[CLI command contract](command-contract.md).

## Verification

Run `python -B tools/check-cli-contract.py --exe CLI --project-source-limit-only`
to exercise both source-count profiles. The expanded fixture selects its entry
from source index 16 and calls through index 31 to index 0. It also checks
original diagnostic offsets, aggregate source bytes at 4096/4097, file and pipe
input, and rejection of the 33rd manifest source before member acquisition.

Windows development and release each passed 20 focused native groups (13 input
primitive/name regressions plus seven metadata groups) on 154 matching verification
inputs. Both locked LF production mirrors passed. Tests cover owned decoding,
decoded duplicates, strict grammar/types, path/namespace failures, independent
32/33-source and 256/257-requirement limits, and all maximum string lengths/counts
simultaneously filling the exact 44816-byte semantic pool.

Run tools/verify-static-execution.py with --profile development and --selection
project-manifest; repeat with --profile release. See the [focused evidence](../evidence/project-manifest-windows-20261105.json).
The example/editor-schema consistency check is static only. No CLI or file-loader
execution, policy grant, isolation, allocator/OOM or Linux claim follows. The
earlier input-only receipt remains scoped to its original checkpoint.
