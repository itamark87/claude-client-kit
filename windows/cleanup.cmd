@echo off
rem Double-click at the end of the visit. Removes everything setup.cmd added.
rem Dry run: cleanup.cmd -DryRun
rem The kit may be inside C:\ClaudeSupport, which cleanup deletes. So a copy of cleanup.ps1
rem runs from %TEMP% (it deletes itself), all on one line: cmd reads a batch file line by
rem line, and this file may be gone before the next line.
copy /y "%~dp0cleanup.ps1" "%TEMP%\claude-support-cleanup.ps1" >nul & cd /d "%TEMP%" & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\claude-support-cleanup.ps1" %* & echo. & pause & exit /b
