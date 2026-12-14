@echo off
rem For the USB stick: always installs the LATEST kit from GitHub (not the copy on the stick).
rem Works on old and new Windows 10/11: TLS 1.2 is switched on first (older Windows 10 offers
rem only TLS 1.0, which GitHub refuses), and curl.exe is the fallback download. If both fail,
rem it prints why, with the Windows version and the clock (a wrong clock breaks HTTPS).
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; $u='https://itamark87.github.io/claude-client-kit/k'; $s=$null; try { $s = Invoke-RestMethod $u -UseBasicParsing } catch { Write-Host ('Download 1 failed: ' + $_.Exception.Message) -ForegroundColor Yellow; if ($_.Exception.InnerException) { Write-Host ('  ' + $_.Exception.InnerException.Message) -ForegroundColor Yellow } }; if (-not $s) { try { $s = (curl.exe -fsSL $u 2>&1 | Out-String); if ($LASTEXITCODE -ne 0) { Write-Host ('Download 2 failed: ' + $s) -ForegroundColor Yellow; $s = $null } } catch { Write-Host ('Download 2 failed: ' + $_.Exception.Message) -ForegroundColor Yellow } }; if (-not $s) { Write-Host ('Windows ' + [Environment]::OSVersion.Version + ', PowerShell ' + $PSVersionTable.PSVersion + ', clock ' + (Get-Date)); throw 'Could not download the kit.' }; Invoke-Expression $s"
echo.
pause
