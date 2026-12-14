@echo off
rem For the USB stick: always installs the LATEST kit from GitHub (not the copy on the stick).
powershell.exe -NoProfile -c "iex(curl.exe -sL https://itamark87.github.io/claude-client-kit/k|out-string)"
echo.
pause
