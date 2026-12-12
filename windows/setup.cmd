@echo off
rem Double-click to start a support session. Do NOT use "Run as administrator":
rem setup.ps1 asks for admin approval (UAC) only for the restore point.
rem Dry run: setup.cmd -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
echo.
pause
