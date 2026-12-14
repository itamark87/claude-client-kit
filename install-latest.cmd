@echo off
rem For the USB stick: always installs the LATEST kit from GitHub (not the copy on the stick).
rem Works on old and new Windows 10/11: TLS 1.2 is switched on first (older Windows 10 offers
rem only TLS 1.0, which GitHub refuses), and curl.exe is the fallback download.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; $u='https://itamark87.github.io/claude-client-kit/k'; try { $s = Invoke-RestMethod $u -UseBasicParsing } catch { $s = (curl.exe -sL $u | Out-String) }; if (-not $s) { throw 'Could not download the kit. Check the internet connection.' }; Invoke-Expression $s"
echo.
pause
