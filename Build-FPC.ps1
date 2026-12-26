param([string]$Fpc = 'fpc.exe')
$ErrorActionPreference = 'Stop'
$compiler = (Get-Command $Fpc -ErrorAction Stop).Source
Push-Location (Join-Path $PSScriptRoot 'parser')
try {
    $out = Join-Path $PSScriptRoot 'bin\fpc\idr'; $units = Join-Path $out 'units'
    New-Item -ItemType Directory -Force -Path $out,$units | Out-Null
    & $compiler '-B' '-Mdelphi' '-Sh' '-Fu.' "-FU$units" "-FE$out" 'NativeLensIdrImport.dpr'
    if ($LASTEXITCODE -ne 0) { throw 'FPC IDR build failed' }
    foreach ($mode in @('legacy','experimental')) {
        $out = Join-Path $PSScriptRoot "bin\fpc\$mode"; $units = Join-Path $out 'units'
        New-Item -ItemType Directory -Force -Path $out,$units | Out-Null
        $defs = @('-dI64'); if ($mode -eq 'experimental') { $defs += '-dNL_EXPERIMENTAL_MODERN_DCU' }
        & $compiler '-B' '-Mdelphi' '-Sh' '-Fu.' '-Fusrc' '-Fu80x86' "-FU$units" "-FE$out" @defs 'NativeLensDcuExport.dpr'
        if ($LASTEXITCODE -ne 0) { throw "FPC DCU build failed: $mode" }
    }
} finally { Pop-Location }
