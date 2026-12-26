# DCU export format

`NativeLensDcuExport.exe <input.dcu> <output.jsonl>` writes versioned UTF-8 JSON Lines without a BOM. The output file must not exist.

## Records

| `record` | Content |
|---|---|
| `header` | Magic, compiler profile, pointer width, stop tag (`stop_tag`, `known_stop_tag`), parsed offset, `experimental`, `semantic_validated` (always `false`), `parser_revision`, `schema`, debug line table status (`debug_line_table_status`: `absent`, `decoded`, `quarantined`). |
| dependencies | Imported units as raw records. Type references and imports are local to the DCU that contains them. |
| types | Raw IDs, names, size hints, member declarations. |
| routines | Raw name, argument and local lists, return and class type references, calling and method kind, the complete code bytes if inside the file and the budget, named fixups with width hints (`-1` when the width is unknown). |
| other declarations | Global variables and constants as available metadata, not necessarily with values. |
| footer | Record counts. |

Raw indices and flags are not normalised ABI locations and not reliable field offsets for every compiler version. Code is omitted instead of truncated when it lies outside the allowed range. Names in old ANSI DCUs follow the system code page of the machine. A normal stop tag does not prove that the whole file was covered.

## Status per Delphi version

| Magic (Win32 / Win64) | Delphi | Status |
|---|---|---|
| older headers accepted by DCU32INT | up to 10.x | `bin/legacy` and `bin/experimental` |
| `4D 03 00 24` / `4D 23 00 24` | 12 | `bin/experimental` only, grammar not validated |
| `4D 03 00 25` / `4D 23 00 25` | 13 | `bin/experimental` only, grammar not validated |

Delphi 1 (16-bit) files are not supported.

## Debug line tables of Delphi 12 and 13

Tables whose accumulated offsets leave the code block are read with a bounded count and checked arithmetic. If an offset is out of range the whole table is quarantined: the header reports the raw entry count, the first failing index, the file offset and size, and the table bytes as hex (at most 1 MiB), and the legacy disassembly and source mapping routines do not see it. No offset is clamped or skipped. With the default settings out-of-range line offsets fail the parse. Setting `NL_DCU_ALLOW_UNMAPPED_LINES=1` enables the quarantine for knowledge base use. The runner reports such files as `experimental-export-no-line-map`.

## Corpus runner status values

| Status | Meaning |
|---|---|
| `legacy-export`, `experimental-export` | The process returned a structurally valid envelope. Not a statement about correctness. |
| `experimental-export-no-line-map` | Export with a quarantined line table. |
| `partial-grammar` | The stop tag is not recognised. |
| `experimental-disabled` | A Delphi 12/13 file was given to a legacy build. |
| `invalid-header` | The file is shorter than a header. |
| `invalid-size` | The length field of the header does not match the file size. |
| `invalid-export` | The output failed the structural check. |
| `parser-error` | The exporter exited with an error. |
| `timeout` | The exporter exceeded the time limit. |
| `runner-error`, `not-run` | The runner failed or did not process the file. |

## Environment variables

All variables are read by the exporter and are off unless set to `1`.

| Variable | Effect |
|---|---|
| `NL_DCU_INDEX_PROBE` | Enables the experimental declaration index reading of Delphi 13 Win32 files. Ignored while `NL_DCU_CONST10_PROBE` is set. |
| `NL_DCU_CONST10_PROBE` | Enables the experimental constant record probe. |
| `NL_DCU_ALIAS_PROBE` | Enables the experimental type alias probe. |
| `NL_DCU_ALLOW_UNMAPPED_LINES` | Quarantines an out-of-range debug line table instead of failing. |
| `NL_DCU_TRACE` | Writes parser trace output. |

## Validation

`tools/validate_export.py <unit.jsonl>` checks counts, IDs, code sizes and fixup bounds, reports unknown width hints and rejects files that claim semantic validation. It does not interpret DCU grammar. Compare decoded names, field offsets and machine bytes with the source, a MAP file or the linked program before using exports for matching; `tests/NLKBFixture.pas` is a small program for that purpose.
