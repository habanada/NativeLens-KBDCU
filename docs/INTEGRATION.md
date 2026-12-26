# Integration with NativeLens

`integration/NativeLens.KB.Candidates.pas` is an isolated reader and index for DCU exports that were approved by the caller. It is not part of any NativeLens project.

Rules of the reader:

- The caller supplies the SHA-256 of the source DCU as provenance; the unit neither computes nor checks it.
- A routine matches only on its complete code with at least 24 bytes and a present fixup table without fixups inside the routine. All collisions are returned.
- Width hints are never used to mask bytes. Symbols and types of the analysed program are never overwritten.
- The profile key is the exact header magic and pointer size. Debug and release builds and compiler builds are kept separate by the caller.

The knowledge base engine of NativeLens (`kb/engine`, `NativeLensKB.exe`) consumes the JSONL files of this project through a manifest; see the NativeLens repository, `docs/KNOWLEDGE-BASE.md`.

## Rules for using candidates in analysis

1. Query only a verified function start with a verified compiler profile and the full function bytes.
2. Compare candidates with MAP names and keep both when they disagree. Equal code does not imply identity when several names share it.
3. Normalise arguments, `Self`, result, locations and overload signatures only from validated data; keep unknown fields unknown. Raw DCU indices are not an ABI.
4. Carry candidate records with source DCU hash, compiler profile, match length and matched evidence into reports. An experimental export is never promoted to a verified type.
