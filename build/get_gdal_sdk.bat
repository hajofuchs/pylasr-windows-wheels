@echo off
rem Runs get_gdal_sdk.ps1 regardless of the PowerShell execution policy, e.g.
rem   build\get_gdal_sdk.bat -QgisRoot "C:\Program Files\QGIS 3.40.8"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0get_gdal_sdk.ps1" %*
exit /b %ERRORLEVEL%
