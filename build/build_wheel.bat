@echo off
rem Runs build_wheel.ps1 regardless of the PowerShell execution policy. Arguments are passed on, e.g.
rem   build\build_wheel.bat -OSGeo4WRoot C:\OSGeo4W
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_wheel.ps1" %*
exit /b %ERRORLEVEL%
