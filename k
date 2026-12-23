#Requires -Version 5.1
# Downloads the latest client kit into C:\ClaudeSupport\kit and runs its setup, which asks what
# to install: Claude, RustDesk, Support Hub.
# Paste in the client's Run dialog (right-click Start > Run):
#   powershell iex(curl.exe -sL itamark87.github.io/claude-client-kit/k|out-string)
# (curl.exe, not irm: on older Windows 10, irm offers only TLS 1.0, which GitHub refuses.)
# (k is a copy of this file that GitHub Pages serves; publish-kit.sh keeps it current.)
# cleanup.cmd later deletes C:\ClaudeSupport, including this kit. If Claude was not chosen,
# setup deletes it itself.

$ErrorActionPreference = 'Stop'
$Repo    = 'itamark87/claude-client-kit'
$Branch  = 'main'
$KitDir  = 'C:\ClaudeSupport\kit'
# Download inside C:\ClaudeSupport, not %TEMP%: with a non-English user name %TEMP% is a short
# 8.3 path (C:\Users\860D~1\...), which PowerShell's file commands fail on.
$Zip     = 'C:\ClaudeSupport\kit-download.zip'
$Extract = 'C:\ClaudeSupport\kit-download'

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'
    Write-Host "Downloading the client kit from github.com/$Repo ..." -ForegroundColor White
    New-Item -ItemType Directory -Path (Split-Path $KitDir -Parent) -Force | Out-Null
    Invoke-WebRequest -Uri "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile $Zip -UseBasicParsing
    if (Test-Path -LiteralPath $Extract) { Remove-Item -LiteralPath $Extract -Recurse -Force }
    Expand-Archive -LiteralPath $Zip -DestinationPath $Extract
    $inner = Get-ChildItem -LiteralPath $Extract -Directory | Select-Object -First 1
    if (Test-Path -LiteralPath $KitDir) { Remove-Item -LiteralPath $KitDir -Recurse -Force }
    Move-Item -LiteralPath $inner.FullName -Destination $KitDir
} finally {
    if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }
    if (Test-Path -LiteralPath $Extract) { Remove-Item -LiteralPath $Extract -Recurse -Force }
}
# Files from the internet carry a "downloaded" mark; the kit is ours, so clear it.
Get-ChildItem -LiteralPath $KitDir -Recurse -File | Unblock-File
Write-Host "Kit ready in $KitDir. Starting setup..." -ForegroundColor Green
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $KitDir 'windows\setup.ps1') -Menu
# The Run dialog's window closes when this ends; keep it open if setup stopped early.
if ($LASTEXITCODE -ne 0) { Read-Host 'Setup stopped. Press Enter to close' }
