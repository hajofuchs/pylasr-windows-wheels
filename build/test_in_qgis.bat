@echo off
rem Runs scripts\test_in_qgis.ps1 regardless of the PowerShell execution policy, e.g.
rem   build\test_in_qgis.bat -OSGeo4WRoot C:\OSGeo4W -Gui
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\test_in_qgis.ps1" %*
exit /b %ERRORLEVEL%
