<#
.SYNOPSIS
  Downloads the GDAL headers and import libraries matching a QGIS installation.

.DESCRIPTION
  Standalone QGIS installers (QGIS-OSGeo4W-*.msi) and OSGeo4W installs without the package
  "gdal-devel" contain no GDAL headers. The OSGeo4W server keeps every old package version, so
  this script reads the exact GDAL package of the QGIS installation from etc\setup\installed.db
  and extracts the matching gdal-devel package into a separate folder. The QGIS installation is
  not modified. Use the folder with build_wheel.ps1 -GdalRoot.

.PARAMETER QgisRoot
  QGIS/OSGeo4W installation, e.g. "C:\Program Files\QGIS 3.40.8".

.PARAMETER OutDir
  Target folder. Default: sdk\gdal-devel-<version>-<build> in the repository.

.PARAMETER Mirror
  OSGeo4W v2 mirror. Default: https://download.osgeo.org/osgeo4w/v2

.EXAMPLE
  .\build\get_gdal_sdk.ps1 -QgisRoot "C:\Program Files\QGIS 3.40.8"
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$QgisRoot,
  [string]$OutDir,
  [string]$Mirror = 'https://download.osgeo.org/osgeo4w/v2'
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$QgisRoot = (Resolve-Path $QgisRoot).Path

$db = Join-Path $QgisRoot 'etc\setup\installed.db'
if (-not (Test-Path $db)) { throw "$db not found. Is $QgisRoot a QGIS/OSGeo4W installation?" }
$entry = Get-Content $db | Where-Object { $_ -match '^gdal gdal-(\S+)-(\d+)\.tar\.bz2 ' } | Select-Object -First 1
if (-not $entry) { throw "Package 'gdal' not listed in $db" }
$version = $Matches[1]; $build = $Matches[2]
$name = "gdal-devel-$version-$build"

if (-not $OutDir) { $OutDir = Join-Path $repo "sdk\$name" }
$versionHeader = Join-Path $OutDir 'include\gdal_version.h'
if (Test-Path $versionHeader) {
  Write-Host "Already present: $OutDir"
} else {
  New-Item -ItemType Directory -Force $OutDir | Out-Null
  $archive = Join-Path $OutDir "$name.tar.bz2"
  $url = "$($Mirror.TrimEnd('/'))/x86_64/release/gdal/gdal-devel/$name.tar.bz2"
  Write-Host "Downloading $url"
  & curl.exe -fsSL -o $archive $url
  if ($LASTEXITCODE -ne 0) { throw "Download failed: $url" }
  & tar.exe -xjf $archive -C $OutDir
  if ($LASTEXITCODE -ne 0) { throw "Extracting $archive failed" }
  Remove-Item $archive
}

$header = Get-Content $versionHeader -Raw
$release = [regex]::Match($header, '#\s*define\s+GDAL_RELEASE_NAME\s+"([^"]+)"').Groups[1].Value
if ($release -ne $version) { throw "Header version $release does not match the installed GDAL $version" }
$parts = $version -split '\.'
$dll = 'gdal{0}{1:D2}.dll' -f [int]$parts[0], [int]$parts[1]
if (-not (Test-Path (Join-Path $QgisRoot "bin\$dll"))) { throw "$dll not found in $QgisRoot\bin" }

Write-Host "GDAL $version SDK for $dll : $OutDir"
Write-Host "Build with: build\build_wheel.bat -OSGeo4WRoot `"$QgisRoot`" -GdalRoot `"$OutDir`""
