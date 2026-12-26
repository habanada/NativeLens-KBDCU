param([string]$Studio = 'C:\Program Files (x86)\Embarcadero\Studio\37.0')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$dcc = Join-Path $Studio 'bin\dcc32.exe'
if (!(Test-Path -LiteralPath $dcc)) { throw "Compiler not found: $dcc" }
$bin = Join-Path $root 'bin'
New-Item -ItemType Directory -Force -Path $bin | Out-Null
Push-Location (Join-Path $root 'parser')
try {
    $idr = Join-Path $bin 'idr'
    $idrDcu = Join-Path $idr 'dcu'
    New-Item -ItemType Directory -Force -Path $idr,$idrDcu | Out-Null
    & $dcc '-B' '-NSSystem;System.Win;Winapi' "-E$idr" "-N0$idrDcu" 'NativeLensIdrImport.dpr'
    if ($LASTEXITCODE -ne 0) { throw 'IDR importer build failed' }
    foreach ($mode in @('legacy','experimental')) {
        $out = Join-Path $bin $mode
        $dcu = Join-Path $out 'dcu'
        New-Item -ItemType Directory -Force -Path $out,$dcu | Out-Null
        $defines = 'I64'
        if ($mode -eq 'experimental') { $defines += ';NL_EXPERIMENTAL_MODERN_DCU' }
        & $dcc '-B' "-D$defines" '-NSSystem;System.Win;Winapi;Data;Xml;Vcl' '-Usrc;80x86' "-E$out" "-N0$dcu" 'NativeLensDcuExport.dpr'
        if ($LASTEXITCODE -ne 0) { throw "Build failed: $mode ($LASTEXITCODE)" }
        if (!(Test-Path -LiteralPath (Join-Path $out 'NativeLensDcuExport.exe'))) { throw 'Expected EXE not found' }
    }
} finally { Pop-Location }
Write-Host "Built: $bin"
