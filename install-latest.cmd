@echo off
rem For the USB stick: always installs the LATEST kit from GitHub (not the copy on the stick).
powershell.exe -NoProfile -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/itamark87/claude-client-kit/main/install.ps1 | iex"
echo.
pause
