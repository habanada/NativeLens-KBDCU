# NativeLens KB-DCU

Tools that turn Delphi compiler output and IDR knowledge bases into JSON Lines exports for the NativeLens knowledge base (`NativeLensKB.exe`, see the main NativeLens repository, `kb/`).

| Program | Source | Purpose |
|---|---|---|
| `NativeLensIdrImport.exe` | `parser/NativeLensIdrImport.dpr` | Reads IDR v2 knowledge base files (`syskb*.bin`, `kb*.bin`) and writes one JSONL file per database. |
| `NativeLensDcuExport.exe` | `parser/NativeLensDcuExport.dpr` | Reads one Delphi `.dcu` file and writes routines, types and named fixups as JSONL. |

Both programs are console tools written in Object Pascal. They need no runtime other than Windows. Python is used only by the optional test and diagnostic scripts in `tools/` and `tests/`.

The exports are input for `NativeLensKB.exe build`. The step from IDR files to a `.nlkb` database is described in the NativeLens repository, `docs/KNOWLEDGE-BASE.md`; `kb/tools/Import-IdrKb.ps1` calls `NativeLensIdrImport.exe`.

## Contents

```
parser/        IDR reader, DCU exporter, JSON writer, modified DCU32INT sources (parser/src)
integration/   Isolated reader and index for approved exports (NativeLens.KB.Candidates.pas)
tools/         Corpus runner, export validator, IDR reference reader, header audit
tests/         Source fixture (NLKBFixture), tool tests, recorded validation results
docs/          IDE build, export format, integration notes
Build.ps1      Command line build with dcc32 (Delphi 12 or 13)
Build-FPC.ps1, build-fpc.sh   Free Pascal build
Run-Corpus.ps1                Runs the DCU exporter over a directory of .dcu files
NativeLens.KB.groupproj       RAD Studio project group
```

## Build

RAD Studio 12 or 13: open `NativeLens.KB.groupproj` and build Release / Win32. Details and the output folders are in [docs/IDE-BUILD.md](docs/IDE-BUILD.md).

Command line, where `dcc32` is available:

```powershell
powershell -ExecutionPolicy Bypass -File .\Build.ps1
powershell -ExecutionPolicy Bypass -File .\Build.ps1 -Studio 'C:\Program Files (x86)\Embarcadero\Studio\23.0'
```

The script builds the IDR importer (`bin\idr`) and the DCU exporter twice: `bin\legacy` and `bin\experimental` (defines `I64` and `NL_EXPERIMENTAL_MODERN_DCU`). The exporter is built as a Win32 program for Win32 and Win64 input files, because the DCU32INT parser contains 32-bit assumptions.

Free Pascal: `Build-FPC.ps1` (Windows) or `build-fpc.sh` (Linux) write to `bin/fpc/`. A 32-bit target is recommended. The FPC builds are not validated.

## IDR import

```powershell
.\bin\idr\NativeLensIdrImport.exe 'D:\IDR\syskb7.bin' '.\Delphi7.jsonl' 'Delphi7.Win32'
```

Arguments: input database, output file (must not exist), compiler profile. The profile is given by the caller because the compiler field of IDR databases is often zero. Exported are routines with code bytes, mask and named fixups, calling convention, parameters, types, properties, fields, methods, constants and variables. Names use a reversible Latin-1 byte mapping. Trailing records that are not interpreted are kept as raw hex. The data of the databases is not verified.

`parser/NL.KB.Idr.pas` can also be linked into another program: `TIdrKB.Load(FileName, Profile)` loads a database and `FindCandidates(Code, Profile)` returns every whole-routine match. A routine is eligible with a named entry, at least 24 fixed bytes, only `00`/`FF` mask bytes and no fixup outside the code. The result is a candidate list; the unit never selects one match and never writes symbols back.

`tools/idr_reference.py` is an independent Python reader of the same format. `tools/check_idr_native.py` compares its output with the native importer:

```powershell
python tools\check_idr_native.py --exe bin\idr\NativeLensIdrImport.exe --directory D:\IDR
```

## DCU export

```powershell
.\bin\experimental\NativeLensDcuExport.exe 'D:\DCUs\System.Types.dcu' '.\types.jsonl'
```

The output file must not exist. `bin\legacy` accepts the formats of the original DCU32INT parser and rejects Delphi 12 and 13 files. `bin\experimental` additionally accepts the Delphi 12 and 13 headers for Win32 and Win64. The record layout of those versions is partly decoded from observed files and is not fully validated. See [docs/DCU-EXPORT.md](docs/DCU-EXPORT.md) for the output records and the status per Delphi version.

Directories and archives:

```powershell
powershell -ExecutionPolicy Bypass -File .\Run-Corpus.ps1 -Corpus 'D:\DCUs\Delphi13' -Output '.\results\d13' -Experimental
python tools\run_corpus.py --exe bin\experimental\NativeLensDcuExport.exe --experimental --output results\d13 D:\DCUs\Delphi13.zip
python tools\validate_export.py results\d13\<id>\unit.jsonl
```

Each file is processed by its own exporter process with a timeout and individual logs; `results.csv` lists SHA-256, exit status, stop tag, parsed offset and counts. Keep compiler versions, architectures and debug/release builds in separate directories, because unit names repeat. The old parser keeps global state and has not been hardened against hostile input. Use trusted files only, preferably in a disposable virtual machine. Timeouts are not a sandbox. Nothing from the input is executed.

## Tests

| File | Content |
|---|---|
| `tests/test_tools.py`, `tests/test_idr.py` | Unit tests of the Python tools with synthetic headers and databases (`python -m unittest discover tests`). |
| `tests/NLKBFixture.pas`, `NLKBFixtureApp.dpr` | Self-written fixture with overloads, inheritance, properties, fields and return types. `tests/Build-Fixture.ps1 -Studio <path>` builds Win32/Win64 Debug/Release variants; keep the results of each compiler separate. |
| `tests/idr-validation.json` | Result of the reference reader over 15 IDR v2 databases: 11,833 routines, 3,721 types, 3,959 constants, 994 variables, 29 unit entries; 75 negative tests on truncated or damaged databases. 5,174 routines meet the eligibility filter; this is not a measured recognition rate. |
| `tests/modern-prefix-summary.json` | Header and source-record prefix of 630 Delphi 12/13 DCUs decoded up to the first import tag. |

A well-formed JSONL envelope, exit code 0 or a known stop tag does not show that the declarations are correct. `semantic_validated` is `false` in every export.

## Status and limits

- IDR import and candidate matching: working, advisory only.
- DCU export for the legacy profiles: working with the limits of the DCU32INT parser.
- DCU export for Delphi 12 and 13: experimental. Declaration grammar and fixup interpretation are not validated. Debug line tables that fail the bounds check are quarantined as raw bytes (`debug_line_table_status`) instead of being interpreted.
- Not supported: Delphi 1 (16-bit), DCP/BPL and PPU import, Win64x.
- Exported declarations and code come from the libraries of the machine they were read on. Check the licence of those libraries before publishing exports or knowledge bases built from them.

## Third-party code

`parser/src` and `parser/80x86` contain DCU32INT by Alexei Hmelnov, in the form used by the IDR knowledge base builder (crypto2011), modified for this project. Changed files: `DCU32.pas`, `DCUTbl.pas`, `DCURecs.pas`, `DCU_In.pas` and `DasmDefs.pas`; the changes are marked with `NativeLens` comments. The licence and attribution are in `parser/LICENSE`. The IDR file format is documented by the IDR project (https://github.com/crypto2011/IDR); `NL.KB.Idr.pas` is written independently of the IDR sources. Zlib notices of the upstream sources are kept.

Own sources are under the MIT licence (`LICENSE`).
