param(
 [Parameter(Mandatory=$true)][string]$Corpus,
 [string]$Output = (Join-Path $PSScriptRoot 'results'),
 [ValidateRange(1,600)][int]$TimeoutSeconds = 25,
 [string]$RetryCsv,
 [switch]$Experimental
)
$ErrorActionPreference = 'Stop'
$mode = if ($Experimental) { 'experimental' } else { 'legacy' }
$exe = Join-Path $PSScriptRoot "bin\$mode\NativeLensDcuExport.exe"
if (!(Test-Path -LiteralPath $exe)) { throw 'Run Build.ps1 first' }
$exe = (Resolve-Path -LiteralPath $exe).Path
$Corpus = (Resolve-Path -LiteralPath $Corpus).Path
$Output = [IO.Path]::GetFullPath($Output)
if (Test-Path -LiteralPath $Output) { throw "Output already exists: $Output. Choose a fresh directory." }
New-Item -ItemType Directory -Path $Output | Out-Null
$files = @(Get-ChildItem -LiteralPath $Corpus -Recurse -File -Filter '*.dcu' | Sort-Object FullName)
if ($RetryCsv) {
  $retry=@{}
  foreach ($old in (Import-Csv -LiteralPath $RetryCsv)) {
    if ($old.status -notin @('experimental-export','legacy-export','complete-export')) { $retry[$old.path]=$true }
  }
  $files=@($files | Where-Object { $retry.ContainsKey($_.FullName) })
  if ($files.Count -eq 0) { throw 'No failed paths matched the corpus.' }
}
$rows = New-Object 'System.Collections.Generic.List[object]'
$i=0
foreach ($f in $files) {
  $i++; $sha=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  $id='{0:D6}-{1}' -f $i,$sha.Substring(0,12)
  $dir=Join-Path $Output $id; New-Item -ItemType Directory -Path $dir | Out-Null
  $dest=Join-Path $dir 'unit.jsonl'; $outlog=Join-Path $dir 'stdout.log'; $errlog=Join-Path $dir 'stderr.log'
  $status='not-run'; $errorText=''; $exit=$null; $magic=''; $routines=0; $types=0; $stop=''; $offset=''; $lineMap=''
  $timer=[Diagnostics.Stopwatch]::StartNew()
  try {
    $s=[IO.File]::OpenRead($f.FullName)
    try { $h=New-Object byte[] 8; $n=$s.Read($h,0,8) } finally { $s.Dispose() }
    if ($n -lt 8) { $status='invalid-header' }
    else {
      $magic=('{0:X8}' -f [BitConverter]::ToUInt32($h,0))
      if ($magic -eq '31554344') { $status='unsupported-delphi1' }
      elseif ($magic -in @('2400034D','2400234D','2500034D','2500234D') -and !$Experimental) { $status='experimental-disabled' }
      elseif ([BitConverter]::ToUInt32($h,4) -ne $f.Length -or $f.Length -gt 64MB) { $status='invalid-size' }
      else {
        $arguments=@(('"{0}"' -f $f.FullName), ('"{0}"' -f $dest))
        # Keep the original process handle and capture its exit code directly.
        # Async draining avoids deadlocks when the parser writes a lot of diagnostics.
        $psi=New-Object Diagnostics.ProcessStartInfo
        $psi.FileName=$exe
        $psi.Arguments=($arguments -join ' ')
        $psi.WorkingDirectory=$dir
        $psi.UseShellExecute=$false
        $psi.CreateNoWindow=$true
        $psi.RedirectStandardOutput=$true
        $psi.RedirectStandardError=$true
        $p=New-Object Diagnostics.Process
        $p.StartInfo=$psi
        try {
          if (!$p.Start()) { throw 'Could not start parser' }
          $outTask=$p.StandardOutput.ReadToEndAsync()
          $errTask=$p.StandardError.ReadToEndAsync()
          $timedOut=!$p.WaitForExit($TimeoutSeconds*1000)
          if ($timedOut) { $p.Kill() }
          $p.WaitForExit()
          $exit=$p.ExitCode
          [IO.File]::WriteAllText($outlog,$outTask.GetAwaiter().GetResult())
          [IO.File]::WriteAllText($errlog,$errTask.GetAwaiter().GetResult())
          if ($timedOut) { $status='timeout' }
          else {
            if ($exit -ne 0 -or !(Test-Path -LiteralPath $dest)) {
              $status='parser-error'
              $errorText=(Get-Content -LiteralPath $errlog -Raw)
            }
            else {
              $first=Get-Content -LiteralPath $dest -Encoding UTF8 -TotalCount 1 | ConvertFrom-Json
              $last=Get-Content -LiteralPath $dest -Encoding UTF8 -Tail 1 | ConvertFrom-Json
              if ($first.record -ne 'header' -or $first.schema -ne 1 -or $last.record -ne 'end' -or $first.magic -ne $magic -or $first.size -ne $f.Length) { $status='invalid-export' }
              else {
                $status=if (!$first.known_stop_tag -or $first.parsed_offset -ne $first.size) {'partial-grammar'} elseif ($first.experimental) {'experimental-export'} else {'legacy-export'}
                $lineMap=$first.debug_line_table_status
                if ($status -eq 'experimental-export' -and $lineMap -eq 'quarantined') { $status='experimental-export-no-line-map' }
                $routines=$last.routines; $types=$last.types; $stop=$first.stop_tag; $offset=$first.parsed_offset
              }
            }
          }
        } finally { $p.Dispose() }
      }
    }
  } catch { $status='runner-error'; $errorText=$_.Exception.Message }
  $timer.Stop()
  $row=[pscustomobject]@{id=$id;path=$f.FullName;sha256=$sha;magic=$magic;bytes=$f.Length;status=$status;exit=$exit;ms=$timer.ElapsedMilliseconds;routines=$routines;types=$types;stop_tag=$stop;parsed_offset=$offset;debug_line_table_status=$lineMap;error=$errorText}
  $rows.Add($row)
  $row | Export-Csv -LiteralPath (Join-Path $Output 'results.csv') -NoTypeInformation -Encoding UTF8 -Append
  Write-Progress -Activity 'DCU corpus' -Status "$i/$($files.Count) $($f.Name): $status" -PercentComplete (100*$i/[Math]::Max(1,$files.Count))
}
$rows | Group-Object status | Select-Object Name,Count | Format-Table -AutoSize
Write-Host "Results: $Output (successful export is NOT semantic validation)"
