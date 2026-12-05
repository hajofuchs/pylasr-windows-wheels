<#
.SYNOPSIS
  Builds a pylasr wheel for QGIS on Windows with MSVC.

.DESCRIPTION
  1. Applies patches\*.patch to the lasR submodule (skipped if already applied).
  2. Builds lasR\python with MSVC against the GDAL of a QGIS/OSGeo4W installation.
  3. Verifies that pylasr.pyd only depends on DLLs provided by QGIS (GDAL, Python) or the
     Visual C++ Redistributable (MSVC runtime, vcomp140 OpenMP), i.e. nothing has to be bundled.
  4. Copies the wheel to -OutDir and writes <wheel>.json with the build information used by
     scripts\make_manifest.py.

  The wheel is named pylasr-<lasR version>+gdalXYZ-cpXY-cpXY-win_amd64.whl. It works in every QGIS
  whose Python minor version and GDAL minor version (DLL name) match.

.PARAMETER OSGeo4WRoot
  QGIS/OSGeo4W installation providing GDAL headers and import library (OSGeo4W packages "gdal"
  and "gdal-devel"). Default: $env:OSGEO4W_ROOT or common install locations.

.PARAMETER GdalRoot
  Folder with GDAL headers (include\) and import library (lib\) if -OSGeo4WRoot has none, e.g. a
  standalone QGIS installation. Create it with build\get_gdal_sdk.ps1. Default: -OSGeo4WRoot.

.PARAMETER PythonExe
  Python used for the build (CI). Default: the Python of the OSGeo4W installation. Its minor
  version determines the wheel's Python tag and must match the target QGIS.

.PARAMETER OutDir
  Output folder for the wheel and its build-info JSON. Default: dist\

.PARAMETER BuildNumber
  Rebuild of the same lasR version with changed patches: 2 gives pylasr-<version>+gdalXYZ.2-...
  Default 1 (no suffix).

.EXAMPLE
  .\build\build_wheel.ps1 -OSGeo4WRoot C:\OSGeo4W

.EXAMPLE
  .\build\get_gdal_sdk.ps1 -QgisRoot "C:\Program Files\QGIS 3.40.8"
  .\build\build_wheel.ps1 -OSGeo4WRoot "C:\Program Files\QGIS 3.40.8" -GdalRoot sdk\gdal-devel-3.11.0-1
#>
[CmdletBinding()]
param(
  [string]$OSGeo4WRoot = $env:OSGEO4W_ROOT,
  [string]$GdalRoot,
  [string]$PythonExe,
  [string]$OutDir,
  [ValidateRange(1, 999)][int]$BuildNumber = 1
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$lasr = Join-Path $repo 'lasR'
$work = Join-Path $repo 'work'
if (-not $OutDir) { $OutDir = Join-Path $repo 'dist' }
$utf8 = New-Object System.Text.UTF8Encoding $false

# Runs a native command without PowerShell 5.1 turning its stderr output into terminating errors
function Invoke-Native([scriptblock]$Command) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $out = & $Command 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $old }
  return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# Runs batch lines in one cmd.exe process (environment set by .bat files must persist)
function Invoke-Batch([string]$Name, [string[]]$Lines) {
  $bat = Join-Path $work "$Name.bat"
  [IO.File]::WriteAllLines($bat, (@('@echo off') + $Lines), [Text.Encoding]::ASCII)
  $r = Invoke-Native { & $env:ComSpec /d /c "`"$bat`"" }
  return $r
}

function Get-InstalledPackageVersion([string]$Root, [string[]]$Names) {
  $db = Join-Path $Root 'etc\setup\installed.db'
  if (-not (Test-Path $db)) { return $null }
  foreach ($line in Get-Content $db) {
    $parts = $line -split ' '
    if ($parts.Count -ge 2 -and $Names -contains $parts[0]) {
      $m = [regex]::Match($parts[1], "^$([regex]::Escape($parts[0]))-(.+?)-\d+\.tar\.bz2$")
      if ($m.Success) { return [pscustomobject]@{ Package = $parts[0]; Version = $m.Groups[1].Value } }
    }
  }
  return $null
}

# --- Locate tools -----------------------------------------------------------------------------

if (-not $OSGeo4WRoot) {
  $candidates = @('C:\OSGeo4W', (Join-Path $env:LOCALAPPDATA 'Programs\OSGeo4W')) +
    @(Get-ChildItem 'C:\Program Files\QGIS *' -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending | ForEach-Object FullName)
  $OSGeo4WRoot = $candidates | Where-Object { Test-Path (Join-Path $_ 'include\gdal.h') } | Select-Object -First 1
  if (-not $OSGeo4WRoot) { throw 'No QGIS/OSGeo4W installation with GDAL headers found. Pass -OSGeo4WRoot.' }
}
$OSGeo4WRoot = (Resolve-Path $OSGeo4WRoot).Path
if (-not $GdalRoot) { $GdalRoot = $OSGeo4WRoot }
$GdalRoot = (Resolve-Path $GdalRoot).Path
$gdalVersionHeader = Join-Path $GdalRoot 'include\gdal_version.h'
if (-not (Test-Path $gdalVersionHeader)) {
  throw "GDAL headers not found in $GdalRoot\include. Install the OSGeo4W package 'gdal-devel' or use build\get_gdal_sdk.ps1 and -GdalRoot."
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $vswhere)) { throw 'vswhere.exe not found. Install Visual Studio 2022 (Build Tools) with the C++ workload.' }
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$vcvars = Join-Path "$vsPath" 'VC\Auxiliary\Build\vcvars64.bat'
if (-not $vsPath -or -not (Test-Path $vcvars)) { throw 'MSVC x64 toolset not found (vcvars64.bat).' }

# --- GDAL version -> wheel local version label -------------------------------------------------

$header = Get-Content $gdalVersionHeader -Raw
$gdal = @{}
foreach ($k in 'MAJOR', 'MINOR', 'REV') {
  $gdal[$k] = [int][regex]::Match($header, "#\s*define\s+GDAL_VERSION_$k\s+(\d+)").Groups[1].Value
}
$gdalDll = 'gdal{0}{1:D2}.dll' -f $gdal.MAJOR, $gdal.MINOR
if (-not (Test-Path (Join-Path $OSGeo4WRoot "bin\$gdalDll"))) {
  throw "GDAL headers are version $($gdal.MAJOR).$($gdal.MINOR), but $OSGeo4WRoot\bin has no $gdalDll"
}
$localLabel = 'gdal{0}{1:D2}' -f $gdal.MAJOR, $gdal.MINOR
if ($BuildNumber -gt 1) { $localLabel = "$localLabel.$BuildNumber" }

# --- Prepare sources --------------------------------------------------------------------------

New-Item -ItemType Directory -Force $work, $OutDir | Out-Null
if (-not (Test-Path (Join-Path $lasr 'DESCRIPTION'))) {
  $r = Invoke-Native { git -C $repo submodule update --init lasR }
  if ($r.ExitCode -ne 0) { throw "git submodule update failed:`n$($r.Output -join "`n")" }
}

$patches = @(Get-ChildItem (Join-Path $repo 'patches') -Filter *.patch | Sort-Object Name)
foreach ($p in $patches) {
  if ((Invoke-Native { git -C $lasr apply --reverse --check $p.FullName }).ExitCode -eq 0) {
    Write-Host "Patch already applied: $($p.Name)"
    continue
  }
  $r = Invoke-Native { git -C $lasr apply $p.FullName }
  if ($r.ExitCode -ne 0) { throw "Patch $($p.Name) does not apply:`n$($r.Output -join "`n")" }
  Write-Host "Applied patch: $($p.Name)"
}
$lasrCommit = (Invoke-Native { git -C $lasr rev-parse HEAD }).Output | Select-Object -Last 1
$lasrVersion = ((Get-Content (Join-Path $lasr 'DESCRIPTION')) -match '^Version:')[0] -replace '^Version:\s*', ''

# --- Build ------------------------------------------------------------------------------------

if ($PythonExe) {
  $PythonExe = (Resolve-Path $PythonExe).Path
  $pythonSetup = @("set `"PATH=$(Split-Path $PythonExe);%PATH%`"", "set `"PY=$PythonExe`"")
} else {
  if (-not (Get-ChildItem (Join-Path $OSGeo4WRoot 'apps\Python3*\include\Python.h') -ErrorAction SilentlyContinue)) {
    throw "The Python of $OSGeo4WRoot has no headers (standalone QGIS installers omit them). Pass -PythonExe with any 64-bit CPython of the same minor version, e.g. from an OSGeo4W installation or python.org."
  }
  # o4w_env.bat resets PATH, so it has to run before vcvars64.bat
  $pythonSetup = @("call `"$OSGeo4WRoot\bin\o4w_env.bat`" >nul", 'set "PY=python"')
}
$envLines = $pythonSetup + @("call `"$vcvars`" >nul || exit /b 1")

$info = Invoke-Batch 'pyinfo' ($envLines + @(
  '"%PY%" -c "import sys; print(''.''.join(map(str, sys.version_info[:3])))"',
  '"%PY%" -m pip wheel --help',
  'echo VCTOOLS=%VCToolsVersion%'))
if ($info.ExitCode -ne 0) { throw "Python/MSVC environment check failed:`n$($info.Output -join "`n")" }
$pythonFull = ($info.Output | Where-Object { $_ -match '^\d+\.\d+\.\d+$' } | Select-Object -First 1)
$pyMajorMinor = ($pythonFull -split '\.')[0..1] -join '.'
$msvcVersion = (($info.Output | Where-Object { $_ -match '^VCTOOLS=' }) -replace '^VCTOOLS=', '')
$constraints = Join-Path $PSScriptRoot 'build-constraints.txt'
if ($info.Output -match '--build-constraint') {
  $constraintArg = "--build-constraint `"$constraints`""; $constraintEnv = ''
} else {
  $constraintArg = ''; $constraintEnv = "set `"PIP_CONSTRAINT=$constraints`""
}

Write-Host "lasR $lasrVersion ($lasrCommit)"
Write-Host "Python $pythonFull, GDAL $($gdal.MAJOR).$($gdal.MINOR).$($gdal.REV) from $GdalRoot, MSVC $msvcVersion"

$raw = Join-Path $work 'raw'
Remove-Item -Recurse -Force $raw, (Join-Path $lasr 'python\build') -ErrorAction SilentlyContinue
$log = Join-Path $work 'build.log'
$build = Invoke-Batch 'build' ($envLines + @(
  "set `"CMAKE_ARGS=-DGDAL_ROOT=$GdalRoot`"",
  "set PYLASR_LOCAL_VERSION=$localLabel",
  'set PYLASR_BUNDLE_RUNTIME_DATA=0',
  'set PYTHONIOENCODING=utf-8',
  $constraintEnv,
  "`"%PY%`" -m pip wheel `"$lasr\python`" --no-deps -w `"$raw`" $constraintArg -v > `"$log`" 2>&1"))
if ($build.ExitCode -ne 0) { throw "Build failed, see $log" }
$wheel = Get-ChildItem $raw -Filter 'pylasr-*.whl' | Select-Object -First 1
if (-not $wheel) { throw "No wheel produced, see $log" }
# CMake also writes the module next to setup.py; it would shadow the wheel in lasR's test runner
Remove-Item (Join-Path $lasr 'python\pylasr*.pyd') -ErrorAction SilentlyContinue

# --- Verify DLL dependencies ------------------------------------------------------------------

Add-Type -AssemblyName System.IO.Compression.FileSystem
$inspect = Join-Path $work 'inspect'
Remove-Item -Recurse -Force $inspect -ErrorAction SilentlyContinue
[IO.Compression.ZipFile]::ExtractToDirectory($wheel.FullName, $inspect)
$pyd = Get-ChildItem $inspect -Filter 'pylasr*.pyd' | Select-Object -First 1
if (-not $pyd) { throw 'Wheel contains no pylasr*.pyd' }
$unexpectedFiles = Get-ChildItem $inspect | Where-Object { $_.Name -ne $pyd.Name -and $_.Name -notlike 'pylasr-*.dist-info' }
if ($unexpectedFiles) { throw "Unexpected files in wheel: $($unexpectedFiles.Name -join ', ')" }

$dump = Invoke-Batch 'dumpbin' @("call `"$vcvars`" >nul || exit /b 1", "dumpbin /nologo /dependents `"$($pyd.FullName)`"")
$deps = @($dump.Output | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\S+\.dll$' } | Sort-Object -Unique)
$allowed = '^(gdal\d+|python3\d+|kernel32|msvcp140(_\w+)?|vcruntime140(_\d)?|vcomp140|api-ms-win-crt-[a-z0-9-]+)\.dll$'
$notAllowed = @($deps | Where-Object { $_ -notmatch $allowed })
if ($notAllowed) { throw "pylasr.pyd needs DLLs that neither QGIS nor the VC++ Redistributable provide: $($notAllowed -join ', ')" }
if (-not ($deps -contains $gdalDll)) { throw "pylasr.pyd does not link $gdalDll (dependencies: $($deps -join ', '))" }

# --- Output -----------------------------------------------------------------------------------

$dest = Join-Path $OutDir $wheel.Name
Copy-Item $wheel.FullName $dest -Force
$sha = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
$proj = Get-InstalledPackageVersion $OSGeo4WRoot @('proj9-runtime', 'proj')
$qgis = Get-InstalledPackageVersion $OSGeo4WRoot @('qgis-ltr', 'qgis')

$buildInfo = [ordered]@{
  file            = $wheel.Name
  sha256          = $sha
  size            = (Get-Item $dest).Length
  pylasr_version  = "$lasrVersion+$localLabel"
  lasr_version    = $lasrVersion
  lasr_commit     = $lasrCommit
  lasr_repository = 'https://github.com/r-lidar/lasR'
  patches         = @($patches | ForEach-Object { [ordered]@{ file = $_.Name; sha256 = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower() } })
  python          = $pyMajorMinor
  python_build    = $pythonFull
  gdal            = "$($gdal.MAJOR).$($gdal.MINOR)"
  gdal_build      = "$($gdal.MAJOR).$($gdal.MINOR).$($gdal.REV)"
  gdal_dll        = $gdalDll
  proj_build      = $(if ($proj) { $proj.Version } else { $null })
  build_env_qgis  = $(if ($qgis) { "$($qgis.Package) $($qgis.Version)" } else { $null })
  msvc            = $msvcVersion
  openmp_runtime  = 'vcomp140.dll (MSVC, OpenMP 2.0)'
  dependencies    = $deps
  qgis_tested     = @()
  build_date      = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}
[IO.File]::WriteAllText("$dest.json", ($buildInfo | ConvertTo-Json -Depth 5), $utf8)

Write-Host ''
Write-Host "Wheel     : $dest"
Write-Host "SHA256    : $sha"
Write-Host "Build info: $dest.json"
