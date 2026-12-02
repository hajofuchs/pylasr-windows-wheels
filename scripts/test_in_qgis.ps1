<#
.SYNOPSIS
  Tests a pylasr wheel with a QGIS installation.

.DESCRIPTION
  1. Runs scripts\smoke_test.py (pipelines + lasR unit tests) in the QGIS Python environment
     (python-qgis[-ltr].bat).
  2. With -Gui: runs the pipelines inside the QGIS desktop application itself.
  Successful runs add the QGIS version to "qgis_tested" in <wheel>.json.

.EXAMPLE
  build\test_in_qgis.bat -OSGeo4WRoot C:\OSGeo4W -Gui
#>
[CmdletBinding()]
param(
  [string]$OSGeo4WRoot = $env:OSGEO4W_ROOT,
  [string]$Wheel,
  [switch]$Gui,
  [int]$TimeoutSeconds = 600
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $OSGeo4WRoot) { throw 'Pass -OSGeo4WRoot (QGIS/OSGeo4W installation).' }
if (-not $Wheel) {
  $Wheel = Get-ChildItem (Join-Path $repo 'dist') -Filter 'pylasr-*.whl' | Sort-Object LastWriteTime -Descending |
    Select-Object -First 1 -ExpandProperty FullName
  if (-not $Wheel) { throw 'No wheel in dist\. Build one or pass -Wheel.' }
}
$Wheel = (Resolve-Path $Wheel).Path

function Find-Launcher([string[]]$Names) {
  foreach ($n in $Names) { $p = Join-Path $OSGeo4WRoot "bin\$n"; if (Test-Path $p) { return $p } }
  throw "None of $($Names -join ', ') found in $OSGeo4WRoot\bin"
}

Write-Host "== Smoke test in QGIS Python environment: $Wheel"
$pythonQgis = Find-Launcher @('python-qgis-ltr.bat', 'python-qgis.bat')
& $env:ComSpec /d /c "`"$pythonQgis`" `"$repo\scripts\smoke_test.py`" `"$Wheel`" --suite --record"
if ($LASTEXITCODE -ne 0) { throw "Smoke test in QGIS Python environment failed (exit code $LASTEXITCODE)" }

if ($Gui) {
  Write-Host "== Smoke test inside the QGIS application"
  $qgisBat = Find-Launcher @('qgis-ltr.bat', 'qgis.bat')
  $log = Join-Path ([IO.Path]::GetTempPath()) "pylasr-qgis-gui-test-$PID.log"
  Remove-Item $log -ErrorAction SilentlyContinue
  $env:PYLASR_REPO = $repo
  $env:PYLASR_TEST_WHEEL = $Wheel
  $env:PYLASR_TEST_LOG = $log
  # qgis*.bat starts QGIS detached, so wait for the log file instead of the process
  & $env:ComSpec /d /c "`"$qgisBat`" --nologo --noplugins --code `"$repo\scripts\qgis_gui_test.py`""
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while (-not ((Test-Path $log) -and (Select-String -Path $log -Pattern '^EXIT ' -Quiet))) {
    if ((Get-Date) -gt $deadline) { throw "QGIS did not finish within $TimeoutSeconds s (log: $log)" }
    Start-Sleep -Seconds 2
  }
  $text = Get-Content $log -Raw
  Remove-Item $log
  Write-Host $text
  if ($text -notmatch "(?m)^EXIT 0\s*$") { throw 'Smoke test inside QGIS failed' }
}

Write-Host "All QGIS tests passed for $Wheel"
