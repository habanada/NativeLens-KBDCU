param([string]$Studio='C:\Program Files (x86)\Embarcadero\Studio\37.0')
$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
 foreach ($arch in @('32','64')) {
  foreach ($mode in @('debug','release')) {
    $dcc=Join-Path $Studio "bin\dcc$arch.exe"
    $out=Join-Path $PSScriptRoot "fixtures\win$arch\$mode"
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $opts=if ($mode -eq 'debug') { @('-$D+','-$L+','-$O-') } else { @('-$D-','-$L-','-$O+') }
    & $dcc '-B' '-GD' '-NSSystem;Winapi' "-E$out" "-N0$out" @opts 'NLKBFixtureApp.dpr'
    if ($LASTEXITCODE -ne 0) {throw "Fixture build failed: $arch $mode"}
  }
 }
} finally {Pop-Location}
