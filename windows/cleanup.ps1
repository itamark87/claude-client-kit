#Requires -Version 5.1
<#
.SYNOPSIS
    Removes everything setup.ps1 added for a Claude Code support session.

.DESCRIPTION
    Start it with cleanup.cmd (double-click, no admin needed).
      1. Logs out of the Claude account (claude auth logout).
      2. Deletes C:\ClaudeSupport\config (credentials, history, transcripts).
      3. Uninstalls Claude Code, only if setup.ps1 installed it (state.json).
      4. Deletes only the fixed paths listed below, and only those that did not
         exist before the visit. Parent folders go only if we created them and they are empty.
      5. Removes Claude entries from the user PATH / Credential Manager only if they are new.
      6. Deletes the launcher downloaded from itamarkeren.co.il/k: only ClaudeSupport.cmd
         (or "ClaudeSupport (2).cmd" and so on) in the Downloads folder, and only if it is
         our launcher (its text names claude-client-kit).
      7. Deletes the desktop folder "Claude Support" that setup made (state.json): only its two
         shortcuts, then the folder if it is empty.
      8. Verifies every path, then deletes C:\ClaudeSupport.
    Safe to run twice. Without state.json it touches nothing outside C:\ClaudeSupport.

.PARAMETER DryRun
    Show what would be done without changing anything.
#>
[CmdletBinding()]
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ---------------------------------------------------------------------------
# Fixed locations. Keep in sync with setup.ps1. No wildcards.
# ---------------------------------------------------------------------------
$SupportRoot = 'C:\ClaudeSupport'
$ConfigDir   = Join-Path $SupportRoot 'config'
$StateFile   = Join-Path $SupportRoot 'state.json'
$LogFile     = Join-Path $SupportRoot 'cleanup.log'
$ClaudeExe   = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
# %TEMP% can be an 8.3 short path (e.g. C:\Users\860D~1\... for a Hebrew user name), and
# Remove-Item in PowerShell 5.1 fails on those. Get-Item returns the long form. Same in setup.ps1.
$TempDir     = (Get-Item -LiteralPath $env:TEMP).FullName
$CliCacheDir = Join-Path $env:LOCALAPPDATA 'claude-cli-nodejs'

# Removed (recursively) only if they did not exist before the visit.
$OwnedPaths = @(
    (Join-Path $env:USERPROFILE '.local\bin\claude.exe'),
    (Join-Path $env:USERPROFILE '.local\share\claude'),
    (Join-Path $env:USERPROFILE '.local\state\claude'),
    (Join-Path $env:USERPROFILE '.cache\claude'),
    (Join-Path $env:USERPROFILE '.claude'),
    (Join-Path $env:USERPROFILE '.claude.json'),
    (Join-Path $TempDir 'claude'),
    $CliCacheDir,                                  # Claude Code's cache (MCP logs), seen in testing
    (Join-Path $env:LOCALAPPDATA 'npm-cache')      # the installer runs npm when Node.js is present
)
# Removed only if they did not exist before the visit AND are empty. Deepest first.
$ParentDirs = @(
    (Join-Path $env:USERPROFILE '.local\bin'),
    (Join-Path $env:USERPROFILE '.local\share'),
    (Join-Path $env:USERPROFILE '.local\state'),
    (Join-Path $env:USERPROFILE '.local'),
    (Join-Path $env:USERPROFILE '.cache'),
    (Join-Path $env:APPDATA 'npm')                 # created empty by that npm call
)
# When one of these folders already existed, only our session's subfolders inside it are removed.
$OwnSubDirs = @{
    (Join-Path $TempDir 'claude') = @(
        (Join-Path $TempDir 'claude\C--ClaudeSupport-work'),
        (Join-Path $TempDir 'claude\C--ClaudeSupport'))
    $CliCacheDir = @(
        (Join-Path $CliCacheDir 'Cache\C--ClaudeSupport-work'),
        (Join-Path $CliCacheDir 'Cache\C--ClaudeSupport'))
}
$OwnTempDirs = @($OwnSubDirs.Values | ForEach-Object { $_ })

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Write-Log([string]$Message, [string]$Level = 'INFO') {
    if ($DryRun -or -not (Test-Path $SupportRoot)) { return }
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

function Say([string]$Text, [string]$Color = 'Gray', [string]$Level = 'INFO') {
    Write-Host $Text -ForegroundColor $Color
    Write-Log $Text $Level
}

function Invoke-Step([string]$Description, [scriptblock]$Action) {
    if ($DryRun) { Write-Host "[DryRun] $Description" -ForegroundColor Cyan; return }
    Write-Log "STEP: $Description"
    try { & $Action } catch { Say "Error in: $Description. $($_.Exception.Message)" 'Red' 'ERROR' }
}

function Show-Dialog([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Information') {
    # Right-to-left message box, on top of every window and with keyboard focus.
    Add-Type -AssemblyName System.Windows.Forms
    # Windows keeps focus on the window the user last used (for example the browser), so a plain
    # message box can open behind it or without focus, and Enter goes elsewhere. An invisible
    # owner window, brought to the front after a tap of Alt (which lifts that lock), fixes it.
    if (-not ('CS.Fg' -as [type])) {
        Add-Type -Namespace CS -Name Fg -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
'@
    }
    $owner = New-Object System.Windows.Forms.Form -Property @{
        TopMost = $true; ShowInTaskbar = $false; FormBorderStyle = 'None'; StartPosition = 'Manual'; Opacity = 0
        Location = New-Object System.Drawing.Point(-32000, -32000); Size = New-Object System.Drawing.Size(1, 1)
    }
    $opts  = [System.Windows.Forms.MessageBoxOptions]::RtlReading -bor
             [System.Windows.Forms.MessageBoxOptions]::RightAlign
    try {
        $owner.Show()
        [CS.Fg]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [CS.Fg]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
        [CS.Fg]::SetForegroundWindow($owner.Handle) | Out-Null
        return [System.Windows.Forms.MessageBox]::Show($owner, $Text, 'Claude Support', $Buttons, $Icon,
            [System.Windows.Forms.MessageBoxDefaultButton]::Button2, $opts)
    } finally { $owner.Dispose() }
}

function Confirm-Dialog([string]$Text) {
    if ($DryRun) { Write-Host "[DryRun] would ask: $Text" -ForegroundColor Cyan; return $false }
    return (Show-Dialog $Text 'YesNo' 'Question') -eq 'Yes'
}

function Get-UserPathRegistry {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    try {
        return [pscustomobject]@{
            Value = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
            Kind  = $(if ($null -ne $key.GetValue('Path')) { $key.GetValueKind('Path') } else { 'ExpandString' })
        }
    } finally { $key.Close() }
}

function Split-PathList([string]$Value) {
    @($Value -split ';' | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim().TrimEnd('\') })
}

function Get-ClaudeCredentialTargets {
    $lines = & cmdkey.exe /list 2>$null
    @($lines | Where-Object { $_ -match '^\s*Target:\s*(.+)$' } |
        ForEach-Object { ($_ -replace '^\s*Target:\s*', '').Trim() } |
        Where-Object { $_ -match 'claude|anthropic' })
}

function Test-Existed([string]$Path) {
    # $true / $false from state.json; $null if unknown (treated as "existed", so it is kept).
    if (-not $state) { return $null }
    $prop = $state.pathsExisted.PSObject.Properties[$Path]
    if ($prop) { return [bool]$prop.Value } else { return $null }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
Write-Host ''
Say '=== Cleaning up the Claude Code support session ===' 'White'
if ($DryRun) { Say 'DryRun: only showing what would be done. Nothing is changed.' 'Cyan' }
Set-Location $env:USERPROFILE

# A click inside the classic console starts "Select" mode, which freezes the script
# until Esc is pressed. Turn QuickEdit off for this console window only.
try {
    Add-Type -Namespace ClaudeSupport -Name ConsoleMode -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out uint mode);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, uint mode);
'@
    $hIn = [ClaudeSupport.ConsoleMode]::GetStdHandle(-10)
    $mode = 0
    if ([ClaudeSupport.ConsoleMode]::GetConsoleMode($hIn, [ref]$mode)) {
        [void][ClaudeSupport.ConsoleMode]::SetConsoleMode($hIn, ($mode -band (-bnot 0x40)) -bor 0x80)
    }
} catch { }

$state = $null
if (Test-Path $StateFile) {
    $state = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Say "State loaded: setup ran at $($state.createdAt) for $($state.user)."
    if ($state.userProfile -ne $env:USERPROFILE) {
        Say "WARNING: setup ran for profile $($state.userProfile), cleanup runs for $env:USERPROFILE. Run cleanup.cmd as the same user." 'Red' 'ERROR'
        if (-not (Confirm-Dialog "הפרופיל שונה מזה שבו רץ setup.`n`nלהמשיך בכל זאת? אם תמשיך, רק התיקייה C:\ClaudeSupport תימחק.")) { exit 1 }
        $state = $null
    }
} else {
    Say 'No state.json found. Safe mode: nothing outside C:\ClaudeSupport is removed.' 'Yellow' 'WARN'
}
$weInstalledClaude = [bool]($state -and $state.installedClaude)
# Versions our installer added to a versions folder left by an earlier install. Only when we
# installed Claude (so none is the client's) and state.json lists the versions found before.
$VersionsDir = Join-Path $env:USERPROFILE '.local\share\claude\versions'
$newVersionDirs = @()
if ($weInstalledClaude -and $state.PSObject.Properties['versionsBefore'] -and (Test-Path -LiteralPath $VersionsDir)) {
    $newVersionDirs = @(Get-ChildItem -LiteralPath $VersionsDir -Force |
        Where-Object { @($state.versionsBefore) -notcontains $_.Name } | ForEach-Object { $_.FullName })
}

# 1. Stop our Claude processes so files can be deleted --------------------
$procs = @(Get-Process -Name claude -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and ($_.Path -eq $ClaudeExe -or $_.Path -like (Join-Path $env:USERPROFILE '.local\share\claude\*'))
})
if ($procs.Count -gt 0) {
    if ($weInstalledClaude) {
        Invoke-Step "Stop $($procs.Count) running Claude Code process(es)" { $procs | Stop-Process -Force; Start-Sleep -Seconds 2 }
    } else {
        Say 'Claude Code is still running. Close its window, then run cleanup.cmd again.' 'Yellow' 'WARN'
    }
}

# 2. Log out the official way ---------------------------------------------
if ((Test-Path $ClaudeExe) -and (Test-Path $ConfigDir)) {
    Invoke-Step 'Sign out: claude auth logout' {
        $env:CLAUDE_CONFIG_DIR = $ConfigDir
        & $ClaudeExe auth logout | ForEach-Object { Write-Log "logout: $_" }
        Say 'Signed out.' 'Green'
    }
} else {
    Say 'No session install or config. Skipping sign-out.'
}

# 3. Delete session data (credentials, history, transcripts) --------------
if (Test-Path $ConfigDir) {
    Invoke-Step "Delete $ConfigDir" { Remove-Item -LiteralPath $ConfigDir -Recurse -Force }
}

# 4. Program files and other fixed paths ----------------------------------
foreach ($p in $OwnedPaths) {
    if (-not (Test-Path -LiteralPath $p)) { continue }
    $existed = Test-Existed $p
    if ($existed -eq $false) {
        Invoke-Step "Delete $p" { Remove-Item -LiteralPath $p -Recurse -Force }
    } elseif ($OwnSubDirs.ContainsKey($p)) {
        foreach ($t in $OwnSubDirs[$p]) {
            if (Test-Path -LiteralPath $t) { Invoke-Step "Delete $t" { Remove-Item -LiteralPath $t -Recurse -Force } }
        }
        Say "$p existed before the visit. Only our session folders inside it are deleted." 'Yellow' 'WARN'
    } else {
        Say "$p existed before the visit, or there is no record of it. Not touched." 'Yellow' 'WARN'
    }
}
foreach ($v in $newVersionDirs) {
    if (Test-Path -LiteralPath $v) { Invoke-Step "Delete $v (added during the visit)" { Remove-Item -LiteralPath $v -Recurse -Force } }
}
foreach ($d in $ParentDirs) {
    if ((Test-Path -LiteralPath $d) -and (Test-Existed $d) -eq $false) {
        if (@(Get-ChildItem -LiteralPath $d -Force).Count -eq 0) {
            Invoke-Step "Delete empty folder $d" { Remove-Item -LiteralPath $d -Force }
        } else {
            Say "$d was created during the visit but now holds other files. Not touched." 'Yellow' 'WARN'
        }
    }
}

# 5. User PATH: remove only .local\bin entries that were added during the visit
$addedPathEntries = @()
if ($state) {
    $before = Split-PathList $state.userPathBefore
    $now = Get-UserPathRegistry
    $addedPathEntries = @(Split-PathList $now.Value | Where-Object { $before -notcontains $_ -and $_ -match '\\\.local\\bin$' })
    if ($addedPathEntries.Count -gt 0) {
        Invoke-Step "Remove $($addedPathEntries -join ', ') from the user PATH" {
            $kept = @($now.Value -split ';' | Where-Object { $addedPathEntries -notcontains $_.Trim().TrimEnd('\') })
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
            try { $key.SetValue('Path', ($kept -join ';'), $now.Kind) } finally { $key.Close() }
        }
    }
}

# 6. Windows Credential Manager: only new Claude/Anthropic entries ---------
$newCreds = @()
if ($state) {
    $newCreds = @(Get-ClaudeCredentialTargets | Where-Object { @($state.credentialTargetsBefore) -notcontains $_ })
    if ($newCreds.Count -gt 0) {
        if (Confirm-Dialog ("נמצאו פריטים חדשים של Claude במנהל האישורים של Windows:`n`n{0}`n`nלמחוק אותם?" -f ($newCreds -join "`n"))) {
            foreach ($c in $newCreds) { Invoke-Step "Delete $c from Credential Manager" { & cmdkey.exe "/delete:$c" | Out-Null } }
        }
    }
}

# 6b. The launcher downloaded from itamarkeren.co.il/k --------------------
# Only ClaudeSupport.cmd and the browser's numbered copies of it ("ClaudeSupport (2).cmd"),
# only in the Downloads folder, and only if the file is our launcher. Nothing else there.
$downloadsDir = $null
try {
    $v = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($v) { $downloadsDir = [Environment]::ExpandEnvironmentVariables($v) }
} catch { }
if (-not $downloadsDir) { $downloadsDir = Join-Path $env:USERPROFILE 'Downloads' }
$launchers = @()
if (Test-Path -LiteralPath $downloadsDir) {
    $launchers = @(Get-ChildItem -LiteralPath $downloadsDir -File -Filter 'ClaudeSupport*.cmd' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^ClaudeSupport( ?\(\d+\))?\.cmd$' -and $_.Length -lt 20KB -and
                       (Get-Content -LiteralPath $_.FullName -Raw -ErrorAction SilentlyContinue) -match 'claude-client-kit' })
}
foreach ($l in $launchers) { Invoke-Step "Delete the downloaded launcher $($l.FullName)" { Remove-Item -LiteralPath $l.FullName -Force } }

# 6c. Desktop shortcut folder made by setup (only if state.json says setup made it) --
# Names must match $shortcuts in setup.ps1. Anything else put in the folder is kept.
$ShortcutFiles = @('הצג או הסתר את Claude.lnk', 'ניקוי בסוף הביקור.lnk')
$scDir = $null
if ($state -and $state.PSObject.Properties['shortcutDir'] -and $state.shortcutDir) {
    $scDir = [string]$state.shortcutDir
    foreach ($n in $ShortcutFiles) {
        $p = Join-Path $scDir $n
        if (Test-Path -LiteralPath $p) { Invoke-Step "Delete shortcut $p" { Remove-Item -LiteralPath $p -Force } }
    }
    if ((Test-Path -LiteralPath $scDir) -and -not (Get-ChildItem -LiteralPath $scDir -Force)) {
        Invoke-Step "Delete the empty folder $scDir" { Remove-Item -LiteralPath $scDir -Force }
    }
}

# 7. Verification ---------------------------------------------------------
Write-Host ''
Say $(if ($DryRun) { '=== Check: current state (DryRun deleted nothing) ===' } else { '=== Check ===' }) 'White'
# The console shows [OK]/[FAIL] (the classic console font has no emoji); the summary dialog shows marks.
$results = New-Object System.Collections.Generic.List[string]
$allGood = $true
function Add-Check([bool]$Ok, [string]$Text) {
    $results.Add("$(if ($Ok) { '✅' } else { '❌' }) $Text")
    Say "$(if ($Ok) { '[OK]  ' } else { '[FAIL]' }) $Text" $(if ($Ok) { 'Green' } else { 'Red' })
    if (-not $Ok) { $script:allGood = $false }
}

Add-Check (-not (Test-Path $ConfigDir)) "Session data removed: $ConfigDir"
foreach ($p in $OwnedPaths + $ParentDirs) {
    $existed = Test-Existed $p
    if ($existed -eq $false) {
        Add-Check (-not (Test-Path -LiteralPath $p)) "Removed: $p"
    } elseif (Test-Path -LiteralPath $p) {
        $results.Add("ℹ️ Kept: $p (existed before the visit, or unknown)")
        Say "[KEPT] $p (existed before the visit, or unknown)"
    }
}
foreach ($t in $OwnTempDirs) { Add-Check (-not (Test-Path -LiteralPath $t)) "Removed: $t" }
foreach ($v in $newVersionDirs) { Add-Check (-not (Test-Path -LiteralPath $v)) "Removed: $v" }
foreach ($l in $launchers) { Add-Check (-not (Test-Path -LiteralPath $l.FullName)) "Removed: $($l.FullName)" }
if ($scDir) {
    if ((Test-Path -LiteralPath $scDir) -and (Get-ChildItem -LiteralPath $scDir -Force | Where-Object { $ShortcutFiles -notcontains $_.Name })) {
        $results.Add("ℹ️ Kept: $scDir (has other files in it)")
        Say "[KEPT] $scDir (has other files in it)"
        foreach ($n in $ShortcutFiles) { Add-Check (-not (Test-Path -LiteralPath (Join-Path $scDir $n))) "Removed: $(Join-Path $scDir $n)" }
    } else {
        Add-Check (-not (Test-Path -LiteralPath $scDir)) "Removed: $scDir"
    }
}
if ($state -and -not $state.preexisting.claude) {
    # Process PATH plus a fresh read of the registry PATH (the process copy may be stale).
    $env:PATH = '{0};{1};{2}' -f $env:PATH, [Environment]::GetEnvironmentVariable('PATH', 'Machine'),
        [Environment]::GetEnvironmentVariable('PATH', 'User')
    $found = @(Get-Command claude -All -ErrorAction SilentlyContinue)
    Add-Check ($found.Count -eq 0) ('claude is not on PATH' + $(if ($found) { ': ' + ($found.Source -join ', ') } else { '' }))
}
if ($state) {
    $stillAdded = @(Split-PathList (Get-UserPathRegistry).Value | Where-Object { $addedPathEntries -contains $_ })
    Add-Check ($stillAdded.Count -eq 0) 'User PATH has no Claude entries added during the visit'
    $credsLeft = @(Get-ClaudeCredentialTargets | Where-Object { @($state.credentialTargetsBefore) -notcontains $_ })
    Add-Check ($credsLeft.Count -eq 0) 'No new Claude entries in Credential Manager'
}

# 8. Remove C:\ClaudeSupport ------------------------------------------------
Write-Host ''
Say "The full log is shown above. Now deleting all of $SupportRoot, including the log." 'White'
if (Test-Path $SupportRoot) {
    if ($DryRun) { Write-Host "[DryRun] Delete $SupportRoot" -ForegroundColor Cyan }
    else {
        try { Remove-Item -LiteralPath $SupportRoot -Recurse -Force }
        catch { Write-Host "Error deleting $SupportRoot. $($_.Exception.Message)" -ForegroundColor Red }
    }
}
if (-not $DryRun) {
    $ok = -not (Test-Path $SupportRoot)
    $results.Add("$(if ($ok) { '✅' } else { '❌' }) Removed: $SupportRoot")
    Write-Host "$(if ($ok) { '[OK]  ' } else { '[FAIL]' }) Removed: $SupportRoot" -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' })
    if (-not $ok) { $allGood = $false }
}

Write-Host ''
$reminder = 'חשוב: מהטלפון, נתק סשנים פעילים בהגדרות החשבון ב-claude.ai. בנוסף, ודא שלא נשאר פתוח חלון InPrivate.'
Write-Host 'IMPORTANT: from your phone, sign out active sessions in claude.ai account settings. Make sure no InPrivate window is left open.' -ForegroundColor Yellow
if (-not $DryRun) {
    $title = $(if ($allGood) { 'הניקוי הושלם בהצלחה.' } else { 'הניקוי הסתיים עם בעיות. בדוק את השורות המסומנות ב-❌.' })
    Show-Dialog ("$title`n`n{0}`n`n{1}" -f ($results -join "`n"), $reminder) 'OK' $(if ($allGood) { 'Information' } else { 'Warning' }) | Out-Null
}

# cleanup.cmd runs a copy of this script from %TEMP%; remove that copy too.
if (-not $DryRun -and (Split-Path $PSCommandPath -Leaf) -eq 'claude-support-cleanup.ps1') {
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
}
