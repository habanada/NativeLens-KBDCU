#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/parser"
FPC=${FPC:-fpc}
command -v "$FPC" >/dev/null || { echo 'Install Free Pascal + FCL (Debian: fp-compiler fp-units-fcl).'; exit 127; }
# FPC searches unit filenames in lower case on case-sensitive systems.
# Generate aliases outside the original source tree; no source is modified.
aliases="$(mktemp -d)"
trap 'rm -rf "$aliases"' EXIT
for src in src/*.pas 80x86/*.pas ./*.pas; do
  base="$(basename "$src" | tr '[:upper:]' '[:lower:]')"
  ln -s "$(pwd)/$src" "$aliases/$base"
done
out="$(pwd)/../bin/fpc/idr"; mkdir -p "$out/units"
"$FPC" -B -Mdelphi -Sh -Fu. -Fu"$aliases" -FU"$out/units" -FE"$out" NativeLensIdrImport.dpr
for mode in legacy experimental; do
  out="$(pwd)/../bin/fpc/$mode"; mkdir -p "$out/units"
  defs=(-dI64); [[ "$mode" == experimental ]] && defs+=(-dNL_EXPERIMENTAL_MODERN_DCU)
  "$FPC" -B -Mdelphi -Sh -Fu. -Fusrc -Fu80x86 -Fu"$aliases" -FU"$out/units" -FE"$out" "${defs[@]}" NativeLensDcuExport.dpr
 done
