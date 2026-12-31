# Building in RAD Studio

Project group: `NativeLens.KB.groupproj`. It contains the IDR importer, the DCU exporter and the fixture application. Each project of the group uses the standard `Debug` and `Release` configurations.

| Project | Platform | Configuration | Output |
|---|---|---|---|
| `parser/NativeLensIdrImport.dproj` | Win32 | Debug, Release | `bin/idr` |
| `parser/NativeLensDcuExport.dproj` | Win32 | Release | `bin/legacy` |
| `parser/NativeLensDcuExport.dproj` | Win32 | Debug | `bin/experimental` (defines `I64` and `NL_EXPERIMENTAL_MODERN_DCU`) |
| `tests/NLKBFixtureApp.dproj` | Win32, Win64 | Debug, Release | `tests/fixtures/<Platform>/<Config>` |
| `parser/dcu32int.dproj` | Win32 | Release, Debug | `parser` |
| `parser/dcu32int.dproj` | Win32 | Experimental | `bin/experimental` (defines `I64` and `NL_EXPERIMENTAL_MODERN_DCU`) |

Build the exporter as a Win32 program even when it reads Win64 DCU files. Build the group in Release / Win32 for the legacy exporter and build `NativeLensDcuExport` separately in Debug / Win32 for the experimental one.

## dcu32int

`parser/dcu32int.dproj` builds the DCU32INT decompiler, which writes a DCU file as Pascal-like text. It is not part of the project group or of `Build.ps1`; open it directly.

- `Release` and `Debug` reject the DCU files of Delphi 12 and 13 (`Wrong magic`).
- `Experimental` reads them, with the same limits as the experimental exporter. BadgerMemory uses this build to read units without sources.

```
bin\experimental\dcu32int.exe <unit.dcu> -I -SIS <output file>
```

`-I` writes the interface part only. The configuration `Debug` of this project also defines `XMLx86`, which selects another disassembler; therefore the experimental reader has a configuration of its own.

The IDE metadata files (`.dsk`, `.local`, `.identcache`, `*.groupproj.local`) are not part of the repository. If the project manager fails to open the group, open `parser/NativeLensIdrImport.dpr` directly and add the other projects with *File > New > Project Group > Add Existing Project*.

`Build.ps1` builds the same programs with `dcc32` for installations where the command line compiler is available. The Community Edition refuses command line compilation; use the IDE there.
