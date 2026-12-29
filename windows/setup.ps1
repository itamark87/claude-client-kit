#Requires -Version 5.1
<#
.SYNOPSIS
    Installs what a client PC needs: a temporary Claude Code session, RustDesk, Support Hub.

.DESCRIPTION
    Start it with setup.cmd (double-click, no "Run as administrator").
    A window asks what to install. RustDesk and Support Hub are always the newest release,
    and stay on the PC. If only they are ticked, nothing of this kit is left behind.
    Everything ticked downloads at the same time. Claude is set up first, then RustDesk,
    then Support Hub.
    When Claude is ticked:
      1. Creates a System Restore point (one UAC prompt, elevated child process).
      2. Records the machine's starting state in C:\ClaudeSupport\state.json.
      3. Installs Claude Code with the official native installer.
      4. Writes a launcher that keeps ALL Claude data in C:\ClaudeSupport\config
         (CLAUDE_CONFIG_DIR), so the client's own profile is never touched.
      5. Logs in (browser opens in an InPrivate window) and starts Claude Code
         in C:\ClaudeSupport\work.
    Safe to run twice: the first run's state snapshot is kept, finished steps are skipped.

.PARAMETER DryRun
    Show what would be done without changing anything.
.PARAMETER Menu
    Show the menu even when Claude Code is already running (install.ps1 uses this).
    Without it, running setup again only shows or hides Claude's window.
.PARAMETER Apps
    Skip the menu and install these, separated by commas: Claude,RustDesk,SupportHub
.PARAMETER LoginEmail
    Optional. Pre-fills the email on the claude.ai sign-in page.
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$SkipRestorePoint,
    [switch]$Menu,
    [string]$Apps = '',
    [string]$LoginEmail = '',
    # Classic mode: Claude Code in a visible window on this PC, answering in English.
    # Default: Remote Control, driven from claude.ai/code or the Claude app, window hidden.
    [switch]$Local,
    # Internal: elevated child mode that only creates the restore point.
    [switch]$RestorePointOnly,
    [switch]$EnableProtection,
    [string]$ResultFile = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ---------------------------------------------------------------------------
# Fixed locations. Keep in sync with cleanup.ps1.
# ---------------------------------------------------------------------------
$SupportRoot  = 'C:\ClaudeSupport'
$ConfigDir    = Join-Path $SupportRoot 'config'
$WorkDir      = Join-Path $SupportRoot 'work'
$StateFile    = Join-Path $SupportRoot 'state.json'
$LogFile      = Join-Path $SupportRoot 'setup.log'
$Launcher     = Join-Path $SupportRoot 'claude-support.cmd'
$RcLauncher   = Join-Path $SupportRoot 'claude-remote.cmd'
$RcPidFile    = Join-Path $SupportRoot 'remote.pid'
$RcSettings   = Join-Path $SupportRoot 'remote-settings.json'
$DownloadDir  = Join-Path $SupportRoot 'downloads'
# RustDesk, for remote access after the first (AnyDesk) connection. The newest release is
# taken from GitHub together with the SHA-256 GitHub records for the file, and the download
# must match it. If GitHub's API can't be read, this known version is used instead.
$RustDeskApi            = 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest'
$RustDeskFallbackUrl    = 'https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-x86_64.msi'
$RustDeskFallbackSha256 = 'ce62a2b8a9071c295eb7a8661854005caeca502a27d99fee377ebc5e775efa8b'
$RustDeskExe    = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
# Support Hub (Itamar's own app). The source repo is private, so its installer is published as a
# release of the public kit repo, by .github/workflows/release.yml in the support-hub repo.
$SupportHubApi = 'https://api.github.com/repos/itamark87/claude-client-kit/releases/latest'
$InstallOut   = Join-Path $SupportRoot 'install-output.log'
$InstallErr   = Join-Path $SupportRoot 'install-error.log'
$BrowserShim  = Join-Path $SupportRoot 'open-inprivate.cmd'
$ClaudeExe    = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
$VersionsDir  = Join-Path $env:USERPROFILE '.local\share\claude\versions'
$InstallerUrl = 'https://claude.ai/install.ps1'
$MinFreeMBForInstall      = 1024  # 762 MB was not enough in testing (download + copy)
$MinFreeMBForRestorePoint = 2048
$RestorePointTimeoutSec   = 300

# %TEMP% can be an 8.3 short path (C:\Users\860D~1\... for a Hebrew user name); use the
# long form so the keys match cleanup.ps1 and Remove-Item works there.
$TempDir = (Get-Item -LiteralPath $env:TEMP).FullName

# Paths whose pre-visit existence is recorded, so cleanup.ps1 removes only what we created.
$TrackedPaths = @(
    (Join-Path $env:USERPROFILE '.local\bin\claude.exe'),
    (Join-Path $env:USERPROFILE '.local\share\claude'),
    (Join-Path $env:USERPROFILE '.local\state\claude'),
    (Join-Path $env:USERPROFILE '.cache\claude'),
    (Join-Path $env:USERPROFILE '.claude'),
    (Join-Path $env:USERPROFILE '.claude.json'),
    (Join-Path $TempDir 'claude'),
    (Join-Path $env:LOCALAPPDATA 'claude-cli-nodejs'),
    (Join-Path $env:LOCALAPPDATA 'npm-cache'),
    (Join-Path $env:USERPROFILE '.local\bin'),
    (Join-Path $env:USERPROFILE '.local\share'),
    (Join-Path $env:USERPROFILE '.local\state'),
    (Join-Path $env:USERPROFILE '.local'),
    (Join-Path $env:USERPROFILE '.cache'),
    (Join-Path $env:APPDATA 'npm')
)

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
    & $Action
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

function Test-IsElevated {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-UserPath {
    # Raw value, so %VARIABLES% stay unexpanded and cleanup can compare exactly.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    try { return [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames') } finally { $key.Close() }
}

function Get-ClaudeCredentialTargets {
    # Windows Credential Manager entries that mention Claude/Anthropic (read-only).
    $lines = & cmdkey.exe /list 2>$null
    @($lines | Where-Object { $_ -match '^\s*Target:\s*(.+)$' } |
        ForEach-Object { ($_ -replace '^\s*Target:\s*', '').Trim() } |
        Where-Object { $_ -match 'claude|anthropic' })
}

function Read-TextDialog([string]$Prompt, [string]$Default = '') {
    Add-Type -AssemblyName Microsoft.VisualBasic
    return [Microsoft.VisualBasic.Interaction]::InputBox($Prompt, 'Claude Support', $Default).Trim()
}

# The Remote Control console runs hidden. Its window is found through the conhost
# process recorded in $RcPidFile (the window title can't be used: Claude Code changes it).
function Initialize-WindowApi {
    if ('ClaudeSupport.Win' -as [type]) { return }
    Add-Type -Namespace ClaudeSupport -Name Win -MemberDefinition @'
public delegate bool EnumProc(IntPtr h, IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
public static IntPtr FindConsole(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate (IntPtr h, IntPtr l) {
        uint p; GetWindowThreadProcessId(h, out p);
        if (p != pid) return true;
        var sb = new System.Text.StringBuilder(64); GetClassName(h, sb, 64);
        if (sb.ToString() == "ConsoleWindowClass") { found = h; return false; }
        return true;
    }, IntPtr.Zero);
    return found;
}
'@
}

function Get-RcWindow {
    # Returns the hidden/visible Remote Control console window, or IntPtr.Zero.
    if (-not (Test-Path -LiteralPath $RcPidFile)) { return [IntPtr]::Zero }
    $rcPid = 0
    if (-not [int]::TryParse((Get-Content -LiteralPath $RcPidFile -Raw).Trim(), [ref]$rcPid)) { return [IntPtr]::Zero }
    $p = Get-Process -Id $rcPid -ErrorAction SilentlyContinue
    if (-not $p -or $p.ProcessName -ne 'conhost') { return [IntPtr]::Zero }
    Initialize-WindowApi
    # Windows reports a console window as owned by its first client process (the cmd.exe
    # that conhost started), not by conhost itself, so look under conhost's children too.
    $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $rcPid" -ErrorAction SilentlyContinue |
        ForEach-Object { [uint32]$_.ProcessId })
    foreach ($id in @([uint32]$rcPid) + $children) {
        $h = [ClaudeSupport.Win]::FindConsole($id)
        if ($h -ne [IntPtr]::Zero) { return $h }
    }
    return [IntPtr]::Zero
}

# ---------------------------------------------------------------------------
# Restore point (runs in the elevated child)
# ---------------------------------------------------------------------------
function Test-SystemProtectionEnabled {
    # SPP lists the volumes that have System Protection on, e.g. "...:(C%3A)".
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SPP\Clients'
    $name = '{09F7EDC5-294E-4180-AF6A-FB0E6A0E9513}'
    $drive = $env:SystemDrive.TrimEnd(':')
    try {
        $value = (Get-ItemProperty -Path $key -Name $name -ErrorAction Stop).$name
        return [bool](@($value) -match "\($drive%3A\)")
    } catch { return $false }
}

function New-SupportRestorePoint {
    # No UI here: this process runs hidden, and a dialog from it can end up invisible
    # behind other windows while setup waits forever. The parent asks the questions.
    $result = [ordered]@{ status = 'unknown'; message = ''; enabledProtection = $false; lastRestorePoint = '' }
    try {
        if (-not (Test-SystemProtectionEnabled)) {
            if (-not $EnableProtection) {
                $result.status = 'protection-off'; $result.message = 'System Protection is off.'
                return $result
            }
            Enable-ComputerRestore -Drive "$env:SystemDrive\"
            $result.enabledProtection = $true
        }

        $last = Get-ComputerRestorePoint -ErrorAction SilentlyContinue |
            Sort-Object SequenceNumber | Select-Object -Last 1
        if ($last) {
            $result.lastRestorePoint = [Management.ManagementDateTimeConverter]::ToDateTime($last.CreationTime).ToString('yyyy-MM-dd HH:mm')
        }

        $desc = 'Before Itamar support session {0}' -f (Get-Date -Format 'yyyy-MM-dd')
        $warn = $null
        Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS `
            -WarningVariable warn -WarningAction SilentlyContinue
        if ($warn) {
            # Windows allows one restore point per 24 hours by default; it only warns.
            $result.status = 'throttled'; $result.message = ($warn | Out-String).Trim()
        } else {
            $result.status = 'created'
        }
    } catch {
        $result.status = 'failed'; $result.message = $_.Exception.Message
    }
    return $result
}

function New-RpResult([string]$Status, [string]$Message) {
    [pscustomobject]@{ status = $Status; message = $Message; enabledProtection = $false; lastRestorePoint = '' }
}

function Invoke-RestorePointChild([bool]$Enable) {
    # Runs this script elevated (one UAC prompt) in restore-point-only mode, with a time limit.
    $resultFile = Join-Path $SupportRoot 'restorepoint.json'
    Remove-Item $resultFile -ErrorAction SilentlyContinue
    $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
                   '-File', "`"$PSCommandPath`"", '-RestorePointOnly', '-ResultFile', "`"$resultFile`"")
    if ($Enable) { $childArgs += '-EnableProtection' }
    try {
        $proc = Start-Process powershell.exe -Verb RunAs -PassThru -ArgumentList $childArgs
    } catch {
        return New-RpResult 'declined' 'UAC prompt was declined.'
    }
    if (-not $proc.WaitForExit($RestorePointTimeoutSec * 1000)) {
        # Can't stop an elevated process from here; Windows finishes or abandons it on its own.
        return New-RpResult 'timeout' "No result after $RestorePointTimeoutSec seconds."
    }
    if (Test-Path $resultFile) {
        $r = Get-Content $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
        Remove-Item $resultFile -ErrorAction SilentlyContinue
        return $r
    }
    return New-RpResult 'failed' 'No result from elevated process.'
}

if ($RestorePointOnly) {
    $r = New-SupportRestorePoint
    $r | ConvertTo-Json | Set-Content -Path $ResultFile -Encoding UTF8
    exit 0
}

# ---------------------------------------------------------------------------
# Apps that stay on the PC: RustDesk and Support Hub
# Only the downloaded installers are temporary (in C:\ClaudeSupport\downloads).
# ---------------------------------------------------------------------------
function Get-GitHubRelease([string]$Api, [string]$AssetPattern) {
    # Newest release: the version (group 1 of the pattern, from the file name), the address,
    # and the SHA-256 that GitHub records for the file.
    $rel = Invoke-RestMethod -Uri $Api -UseBasicParsing -Headers @{ 'User-Agent' = 'claude-client-kit' } -TimeoutSec 30
    foreach ($a in @($rel.assets)) {
        if ($a.name -notmatch $AssetPattern) { continue }
        $version = [version]$Matches[1]
        if ($a.digest -match '^sha256:([0-9a-f]{64})$') {
            return [pscustomobject]@{ Version = $version; Url = $a.browser_download_url; Sha256 = $Matches[1] }
        }
    }
    throw 'no installer with a checksum in the latest release'
}

function Start-Download($rel) {
    # In a background job, so several downloads run at once. It ends with this window.
    $file = Join-Path $DownloadDir ([IO.Path]::GetFileName($rel.Url))
    New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null
    $job = Start-Job -ArgumentList $rel.Url, $file -ScriptBlock {
        param($Url, $File)
        $ErrorActionPreference = 'Stop'
        $ProgressPreference = 'SilentlyContinue'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Url -OutFile $File -UseBasicParsing
    }
    return [pscustomobject]@{ Job = $job; File = $file; Sha256 = $rel.Sha256 }
}

function Wait-Download($download) {
    # Returns the file once it is complete and matches its checksum.
    if ($download.Job.State -eq 'Running') { Say 'Waiting for its download to finish...' }
    Wait-Job $download.Job | Out-Null
    try { Receive-Job $download.Job -ErrorAction Stop | Out-Null } finally { Remove-Job $download.Job -Force }
    $hash = (Get-FileHash -LiteralPath $download.File -Algorithm SHA256).Hash
    if ($hash -ne $download.Sha256) {
        Remove-Item -LiteralPath $download.File -Force
        throw "The downloaded file does not match the checksum GitHub lists for it ($hash). Not installing it."
    }
    return $download.File
}

function Get-RustDeskVersion {
    if (-not (Test-Path -LiteralPath $RustDeskExe)) { return $null }
    try { return [version]((Get-Item -LiteralPath $RustDeskExe).VersionInfo.ProductVersion -replace '[^\d.].*$', '') }
    catch { return [version]'0.0' }
}

function Get-SupportHubVersion {
    # From "Apps & features". Found by the exe name, because the display name is Hebrew.
    # HKCU: an early install for one user only; the new installer replaces it.
    foreach ($hive in 'HKLM:', 'HKCU:') {
        foreach ($k in @(Get-ItemProperty "$hive\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue)) {
            $icon = $k.PSObject.Properties['DisplayIcon']
            if (-not $icon -or $icon.Value -notmatch '\\SupportHub\.exe') { continue }
            try { return [version]$k.DisplayVersion } catch { return [version]'0.0' }
        }
    }
    return $null
}

function Get-RustDeskRelease {
    try { return Get-GitHubRelease $RustDeskApi '^rustdesk-(\d+\.\d+\.\d+)-x86_64\.msi$' }
    catch {
        Say "RustDesk: could not read the latest release ($($_.Exception.Message)); using the known version." 'Yellow' 'WARN'
        return [pscustomobject]@{ Version = [version]([regex]::Match($RustDeskFallbackUrl, '(\d+\.\d+\.\d+)').Value); Url = $RustDeskFallbackUrl; Sha256 = $RustDeskFallbackSha256 }
    }
}

function Install-RustDesk($app, [string]$msi) {
    Say 'Installing RustDesk. Windows will ask for admin approval...' 'White'
    $p = Start-Process msiexec.exe -Verb RunAs -Wait -PassThru -ArgumentList @('/i', "`"$msi`"", '/qn', '/norestart')
    if ($p.ExitCode -notin 0, 3010) { throw "msiexec exit code $($p.ExitCode)" }
    if ($app.Have) { return "RustDesk עודכן לגרסה $($app.Release.Version)." }
    # Opened so its ID can be read.
    if (Test-Path -LiteralPath $RustDeskExe) { Start-Process $RustDeskExe }
    return "RustDesk $($app.Release.Version) הותקן."
}

function Install-SupportHub($app, [string]$exe) {
    # Not a silent install: its pages ask the client whether it should start with Windows.
    Say 'Opening the Support Hub installer. Windows will ask for admin approval. Go through its pages...' 'White'
    # Not -Wait: that also waits for the app the installer opens at the end, which stays open.
    $p = Start-Process -FilePath $exe -Verb RunAs -PassThru
    $p.WaitForExit()
    $now = Get-SupportHubVersion
    if (-not $now -or $now -lt $app.Release.Version) { throw 'The installer was closed before it finished.' }
    return "תוכנת התמיכה $now הותקנה."
}

function Start-AppDownloads {
    # Starts downloading the ticked apps, all at once, and returns them in install order.
    # An app that fails here keeps its error for Install-SelectedApps.
    $apps = @()
    if ($doRustDesk) {
        $apps += [pscustomobject]@{ Name = 'RustDesk'; Label = 'RustDesk'; Have = Get-RustDeskVersion; Release = $null; Download = $null; Error = ''
            Find = { Get-RustDeskRelease }; Install = ${function:Install-RustDesk} }
    }
    if ($doSupportHub) {
        $apps += [pscustomobject]@{ Name = 'Support Hub'; Label = 'תוכנת התמיכה'; Have = Get-SupportHubVersion; Release = $null; Download = $null; Error = ''
            Find = { Get-GitHubRelease $SupportHubApi '^SupportHub-Setup-(\d+\.\d+\.\d+)\.exe$' }; Install = ${function:Install-SupportHub} }
    }
    foreach ($app in $apps) {
        if ($DryRun) { Write-Host "[DryRun] would start downloading the newest $($app.Name)" -ForegroundColor Cyan; continue }
        try {
            $app.Release = & $app.Find
            if ($app.Have -and $app.Have -ge $app.Release.Version) { continue }
            $app.Download = Start-Download $app.Release
            Say "Downloading $($app.Name) $($app.Release.Version) in the background." 'White'
        } catch { $app.Error = $_.Exception.Message }
    }
    return $apps
}

function Install-SelectedApps($apps) {
    # Installs what Start-AppDownloads returned, one after the other. One that fails does not
    # stop the rest. Returns Hebrew lines for the last window, and sets $script:AppsFailed.
    $script:AppsFailed = $false
    foreach ($app in $apps) {
        if ($DryRun) { Write-Host "[DryRun] would install or update $($app.Name) to the newest release" -ForegroundColor Cyan; continue }
        Say "$($app.Name):" 'White'
        try {
            if ($app.Error) { throw $app.Error }
            if ($app.Download) {
                & $app.Install $app (Wait-Download $app.Download)
                Say "$($app.Name): done." 'Green'
            } else {
                Say "$($app.Name) $($app.Have) is installed and up to date." 'Green'
                "$($app.Label) $($app.Have): הגרסה המעודכנת כבר מותקנת."
            }
        } catch {
            $script:AppsFailed = $true
            Say "$($app.Name) was not installed: $($_.Exception.Message)" 'Yellow' 'WARN'
            "$($app.Label): ההתקנה לא הושלמה. $($_.Exception.Message)"
        }
    }
}

function Start-ClaudeInstaller {
    # The official installer downloads and installs in one go, so it runs in the background
    # while the questions and the restore point are handled. Wait-ClaudeInstaller finishes it.
    $cmd = "[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; irm $InstallerUrl | iex"
    $p = Start-Process powershell.exe -NoNewWindow -PassThru `
        -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) `
        -RedirectStandardOutput $InstallOut -RedirectStandardError $InstallErr
    $null = $p.Handle   # without this, ExitCode is empty after the process ends
    return $p
}

function Wait-ClaudeInstaller($process) {
    $process.WaitForExit()
    foreach ($f in @($InstallOut, $InstallErr)) {
        if (Test-Path $f) {
            $text = Get-Content $f -Raw -Encoding UTF8
            if ($text) { Write-Host $text; Write-Log "installer: $text" }
            Remove-Item $f -ErrorAction SilentlyContinue
        }
    }
    if (-not (Test-Path $ClaudeExe)) {
        throw "Installer finished (exit $($process.ExitCode)) but $ClaudeExe was not found."
    }
}

function Stop-Setup {
    # The visit was cancelled in a question. The download jobs end with this window; the Claude
    # installer is a process of its own, so stop it and what it started.
    if ($claudeInstaller -and -not $claudeInstaller.HasExited) {
        & taskkill.exe /PID $claudeInstaller.Id /T /F 2>&1 | Out-Null
    }
    exit 1
}

function Exit-ClaudeFailed([string]$Text) {
    # Claude could not be set up. The other ticked apps are still installed.
    $lines = @($Text) + @(Install-SelectedApps $selectedApps)
    Show-Dialog ($lines -join "`n`n") 'OK' 'Warning' | Out-Null
    exit 1
}

function Remove-KitLeftovers {
    # Without a Claude visit there is no cleanup step, so remove what this run downloaded.
    # state.json means a Claude visit is open: then everything waits for cleanup.cmd.
    if ($DryRun -or (Test-Path -LiteralPath $StateFile)) { return }
    foreach ($p in @($DownloadDir, (Join-Path $SupportRoot 'kit'), $LogFile)) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ((Test-Path -LiteralPath $SupportRoot) -and -not (Get-ChildItem -LiteralPath $SupportRoot -Force)) {
        Remove-Item -LiteralPath $SupportRoot -Force -ErrorAction SilentlyContinue
    }
}

function Show-Menu([bool]$ClaudeRunning) {
    # Returns the ticked names (Claude, RustDesk, SupportHub), or nothing if it was closed.
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $rd = Get-RustDeskVersion
    $hub = Get-SupportHubVersion
    $items = @(
        @{ Name = 'Claude'; Text = 'סיוע עם Claude'; Enabled = -not $ClaudeRunning
           Note = $(if ($ClaudeRunning) { 'כבר פועל במחשב הזה.' } else { 'זמני. נמחק בניקוי בסוף הביקור.' }) }
        @{ Name = 'RustDesk'; Text = 'RustDesk'; Enabled = $true
           Note = $(if ($rd) { "גרסה $rd מותקנת. סימון יעדכן אותה אם יש חדשה." } else { 'גישה מרחוק. נשאר במחשב.' }) }
        @{ Name = 'SupportHub'; Text = 'תוכנת התמיכה של איתמר'; Enabled = $true
           Note = $(if ($hub) { "גרסה $hub מותקנת. סימון יעדכן אותה אם יש חדשה." } else { 'הדרכות, קיצורים ותמיכה. נשארת במחשב.' }) }
    )
    $form = New-Object System.Windows.Forms.Form -Property @{
        Text = 'התקנה במחשב של לקוח'; RightToLeft = 'Yes'; RightToLeftLayout = $true
        Font = New-Object System.Drawing.Font('Segoe UI', 11); AutoScaleMode = 'Font'
        FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false
        StartPosition = 'CenterScreen'; TopMost = $true; AutoSize = $true; AutoSizeMode = 'GrowAndShrink'
    }
    # The table lays the rows out by their real text size, so it also fits a scaled display.
    $table = New-Object System.Windows.Forms.TableLayoutPanel -Property @{
        AutoSize = $true; ColumnCount = 1; Padding = New-Object System.Windows.Forms.Padding(20, 16, 20, 16)
    }
    $form.Controls.Add($table)
    $table.Controls.Add((New-Object System.Windows.Forms.Label -Property @{
        Text = 'מה להתקין?'; AutoSize = $true; Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
        Margin = New-Object System.Windows.Forms.Padding(3, 0, 3, 10)
    }))
    $boxes = @()
    foreach ($i in $items) {
        $box = New-Object System.Windows.Forms.CheckBox -Property @{ Text = $i.Text; Name = $i.Name; Enabled = $i.Enabled; AutoSize = $true }
        $note = New-Object System.Windows.Forms.Label -Property @{
            Text = $i.Note; AutoSize = $true; ForeColor = [System.Drawing.SystemColors]::GrayText
            Font = New-Object System.Drawing.Font('Segoe UI', 9); Margin = New-Object System.Windows.Forms.Padding(22, 0, 3, 10)
        }
        $table.Controls.Add($box); $table.Controls.Add($note)
        $boxes += $box
    }
    $buttons = New-Object System.Windows.Forms.FlowLayoutPanel -Property @{ AutoSize = $true; Margin = New-Object System.Windows.Forms.Padding(0, 8, 0, 0) }
    $ok = New-Object System.Windows.Forms.Button -Property @{ Text = 'התקן'; DialogResult = 'OK'; Enabled = $false; AutoSize = $true; MinimumSize = New-Object System.Drawing.Size(110, 34) }
    $cancel = New-Object System.Windows.Forms.Button -Property @{ Text = 'ביטול'; DialogResult = 'Cancel'; AutoSize = $true; MinimumSize = New-Object System.Drawing.Size(110, 34) }
    $buttons.Controls.Add($ok); $buttons.Controls.Add($cancel)
    $table.Controls.Add($buttons)
    $form.AcceptButton = $ok; $form.CancelButton = $cancel
    foreach ($b in $boxes) { $b.Add_CheckedChanged({ $ok.Enabled = @($boxes | Where-Object { $_.Checked }).Count -gt 0 }) }
    $form.Add_Shown({ $form.Activate() })
    try {
        if ($form.ShowDialog() -ne 'OK') { return }
        return @($boxes | Where-Object { $_.Checked } | ForEach-Object { $_.Name })
    } finally { $form.Dispose() }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
Write-Host ''
Say '=== Client PC setup ===' 'White'
if ($DryRun) { Say 'DryRun: only showing what would be done. Nothing is changed.' 'Cyan' }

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

# 1. What to do --------------------------------------------------------------
# Already running in Remote Control mode? Then this run only shows or hides its window,
# unless the menu or a list of apps was asked for.
$rcWindow = Get-RcWindow
$claudeRunning = $rcWindow -ne [IntPtr]::Zero
if ($claudeRunning -and -not $Menu -and -not $Apps) {
    if ($DryRun) { Say '[DryRun] Remote Control is running; would show or hide its window.' 'Cyan'; exit 0 }
    if ([ClaudeSupport.Win]::IsWindowVisible($rcWindow)) {
        [void][ClaudeSupport.Win]::ShowWindow($rcWindow, 0)   # SW_HIDE
        Say 'Claude Code is still running. Its window is hidden again.' 'Green'
    } else {
        [void][ClaudeSupport.Win]::ShowWindow($rcWindow, 9)   # SW_RESTORE
        [void][ClaudeSupport.Win]::SetForegroundWindow($rcWindow)
        Say 'Claude Code is running. Its window is shown. Run setup again to hide it.' 'Green'
    }
    exit 0
}

$known = @('Claude', 'RustDesk', 'SupportHub')
if ($Apps) {
    $chosen = @($Apps -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $unknown = @($chosen | Where-Object { $known -notcontains $_ })
    if ($unknown) { Say "Unknown in -Apps: $($unknown -join ', '). Use: $($known -join ', ')." 'Red' 'ERROR'; exit 1 }
} elseif ($Local) {
    $chosen = @('Claude')   # classic mode is only about Claude
} else {
    $chosen = @(Show-Menu $claudeRunning)
}
$doClaude     = ($chosen -contains 'Claude') -and -not $claudeRunning
$doRustDesk   = $chosen -contains 'RustDesk'
$doSupportHub = $chosen -contains 'SupportHub'
if (-not ($doClaude -or $doRustDesk -or $doSupportHub)) {
    Say 'Nothing to install.' 'Yellow'
    Remove-KitLeftovers
    exit 0
}
Say "To install: $($chosen -join ', ')"

# 1b. Guards ---------------------------------------------------------------
$consoleUser = (Get-CimInstance Win32_ComputerSystem).UserName
$thisUser = "$env:USERDOMAIN\$env:USERNAME"
if ($doClaude -and $consoleUser -and ($consoleUser -ne $thisUser)) {
    Say "This script runs as $thisUser, but the signed-in user is $consoleUser." 'Red' 'ERROR'
    Say 'That would install into the wrong profile. Close this and double-click setup.cmd normally.' 'Red' 'ERROR'
    exit 1
}
if ($doClaude -and (Test-IsElevated)) {
    $q = "הסקריפט רץ עם הרשאות מנהל, ולכן גם Claude Code ירוץ עם הרשאות מנהל.`n`nעדיף לסגור ולהפעיל את setup.cmd בלחיצה כפולה רגילה, בלי 'הפעל כמנהל'.`n`nלהמשיך בכל זאת?"
    if (-not $DryRun -and (Show-Dialog $q 'YesNo' 'Warning') -ne 'Yes') { exit 1 }
}

# Free space: the native install needs a few hundred MB, and a restore point on a
# nearly full disk can hang (seen in testing with 25 MB free). A rerun with Claude Code
# already installed in this visit needs neither, so it is not stopped (seen in testing
# with 746 MB free).
$freeMB = [int]((Get-PSDrive $env:SystemDrive.TrimEnd(':')).Free / 1MB)
$isRerun = (Test-Path -LiteralPath $StateFile) -and (Test-Path -LiteralPath $ClaudeExe)
if ($freeMB -lt $MinFreeMBForInstall -and -not $isRerun) {
    $msg = "יש רק $freeMB MB פנויים בכונן $env:SystemDrive. ההתקנה צריכה לפחות $MinFreeMBForInstall MB.`n`nפנה מקום ונסה שוב. לדוגמה: ניקוי הדיסק, או ריקון סל המחזור."
    Say "Only $freeMB MB free on $env:SystemDrive; at least $MinFreeMBForInstall MB is needed. Stopping." 'Red' 'ERROR'
    if (-not $DryRun) { Show-Dialog $msg 'OK' 'Error' | Out-Null }
    exit 1
}

# Internet check. Everything later downloads with Windows' own connection (not the
# browser's), so check that first. Seen on a real PC: broken IPv6 on its Wi-Fi reset every
# connection to claude.ai and github.io, while Chrome worked (it falls back to IPv4).
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
function Test-Https([string]$Url) {
    # Any HTTP answer, even an error page, means the connection itself works.
    try { Invoke-WebRequest -Uri $Url -UseBasicParsing -Method Head -TimeoutSec 20 | Out-Null; return $true }
    catch { return [bool]$_.Exception.Response }
}
$needHosts = @()
if ($doClaude) { $needHosts += 'claude.ai', 'downloads.claude.ai', 'api.anthropic.com', 'platform.claude.com' }
if ($doRustDesk -or $doSupportHub) { $needHosts += 'github.com' }
$blocked = @($needHosts | Where-Object { -not (Test-Https "https://$_") })
if ($blocked) {
    Say ("Cannot reach: " + ($blocked -join ', ')) 'Red' 'ERROR'
    # Does the same site answer over IPv4 only? Then this computer's IPv6 is broken.
    # (--ssl-no-revoke only for this test: the revocation check also failed over the broken IPv6.)
    & curl.exe -4 -s -o NUL --ssl-no-revoke --max-time 20 "https://$($blocked[0])" 2>$null
    $ipv4Works = ($LASTEXITCODE -eq 0)
    if ($ipv4Works) {
        Say 'Over IPv4 it works, so IPv6 on this computer is broken.' 'Yellow'
        $msg = "החיבור לאינטרנט במחשב הזה לא עובד עם IPv6, ולכן ההתקנה לא יכולה להוריד את התוכנות.`n(הדפדפן עובד, כי הוא עוקף את זה לבד.)`n`n" +
               "הפתרון: לכבות IPv6 בחיבור הרשת:`n1. Win+R, להקליד ncpa.cpl, ו-Enter.`n2. לחיצה ימנית על החיבור הפעיל (Wi-Fi או Ethernet), ואז Properties.`n3. להוריד את הסימון מ-Internet Protocol Version 6, ו-OK.`n`nאחר כך להפעיל שוב את ההתקנה."
    } else {
        $msg = "אין חיבור מהמחשב הזה לאתרים שההתקנה צריכה:`n" + ($blocked -join "`n") + "`n`n" +
               "אולי אין אינטרנט, או שיש סינון אינטרנט (בראוטר, אצל ספק האינטרנט, או תוכנת סינון). בלי גישה לאתרים האלה אי אפשר להתקין."
    }
    if (-not $DryRun) { Show-Dialog $msg 'OK' 'Error' | Out-Null }
    exit 1
}

# 2. Folders ---------------------------------------------------------------
foreach ($dir in @($SupportRoot) + $(if ($doClaude) { $ConfigDir, $WorkDir })) {
    if (-not (Test-Path $dir)) {
        Invoke-Step "Create folder $dir" { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    }
}
Say "Log: $LogFile"

$claudeInstaller = $null
$selectedApps = @(Start-AppDownloads)

# Without Claude: install the apps and stop here. No state file, no restore point, no cleanup.
if (-not $doClaude) {
    $appLines = @(Install-SelectedApps $selectedApps)
    if ($DryRun) { exit 0 }
    Show-Dialog ($appLines -join "`n`n") 'OK' $(if ($AppsFailed) { 'Warning' } else { 'Information' }) | Out-Null
    if ($AppsFailed) { exit 1 }   # the log stays, and the next run removes it
    Remove-KitLeftovers
    exit 0
}

# 3. Starting state (only on the first run, so a rerun can't mistake our install for the client's)
if (Test-Path $StateFile) {
    $state = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Say "Found the starting state from an earlier run ($($state.createdAt)). Keeping it as is." 'Yellow'
} else {
    $existed = [ordered]@{}
    foreach ($p in $TrackedPaths) { $existed[$p] = [bool](Test-Path -LiteralPath $p) }
    $state = [ordered]@{
        version          = 1
        createdAt        = (Get-Date).ToString('s')
        user             = $thisUser
        userProfile      = $env:USERPROFILE
        tempDir          = $TempDir
        preexisting      = [ordered]@{
            git    = [bool](Get-Command git.exe -ErrorAction SilentlyContinue)
            node   = [bool](Get-Command node.exe -ErrorAction SilentlyContinue)
            claude = [bool](Get-Command claude -ErrorAction SilentlyContinue) -or (Test-Path $ClaudeExe)
        }
        pathsExisted     = $existed
        # Left over from an earlier, removed install; cleanup deletes only versions not listed here.
        versionsBefore   = @(if (Test-Path -LiteralPath $VersionsDir) { Get-ChildItem -LiteralPath $VersionsDir -Force | ForEach-Object { [string]$_.Name } })
        userPathBefore   = Get-UserPath
        credentialTargetsBefore = @(Get-ClaudeCredentialTargets)
        restorePoint     = $null
        installedClaude  = $false
    }
    Invoke-Step "Record starting state in $StateFile" {
        $state | ConvertTo-Json -Depth 5 | Set-Content -Path $StateFile -Encoding UTF8
    }
    $state = $state | ConvertTo-Json -Depth 5 | ConvertFrom-Json
}
Say ('Before this visit: Git={0}  Node={1}  Claude={2}' -f $state.preexisting.git, $state.preexisting.node, $state.preexisting.claude)

function Save-State { if (-not $DryRun) { $state | ConvertTo-Json -Depth 5 | Set-Content -Path $StateFile -Encoding UTF8 } }

# Start Claude's installer now, so it downloads while the questions below are answered.
# All Claude data (including what the installer writes) goes to our folder.
$env:CLAUDE_CONFIG_DIR = $ConfigDir
if (-not (Test-Path $ClaudeExe)) {
    Invoke-Step "Run $InstallerUrl in the background" {
        # Recorded first: if this visit stops in the middle, cleanup still removes what was added.
        $state.installedClaude = $true
        Save-State
        $script:claudeInstaller = Start-ClaudeInstaller
        Say 'Downloading and installing Claude Code in the background.' 'White'
    }
}

# Client name and reply language, asked once per visit (a rerun reuses them).
foreach ($k in @('clientName', 'language', 'useProject', 'shortcutDir')) {
    if (-not $state.PSObject.Properties[$k]) { $state | Add-Member -NotePropertyName $k -NotePropertyValue $null }
}
if ($Local) {
    # The classic console has no right-to-left support, so a local session answers in English.
    $state.language = 'en'
} elseif ($DryRun) {
    Write-Host '[DryRun] would ask for the client name and the reply language' -ForegroundColor Cyan
} else {
    while (-not $state.clientName) {
        $state.clientName = Read-TextDialog "שם הלקוח:`n`nהשם יופיע בשם הסשן ב-claude.ai/code, כדי שתמצא אותו אחר כך."
        if (-not $state.clientName -and -not (Confirm-Dialog 'לא הוזן שם. לנסות שוב?')) { Stop-Setup }
    }
    if (-not $state.language) {
        $state.language = $(if ((Show-Dialog 'ש-Claude יענה בעברית?' 'YesNo' 'Question') -eq 'Yes') { 'he' } else { 'en' })
    }
    if (-not $state.useProject) {
        # With a claude.ai project, work starts from the project, so no session is opened here.
        $q = "יש ללקוח פרויקט ב-claude.ai?`n`nכן: לא ייפתח סשן. עובדים מהפרויקט.`nלא: ייפתח סשן בשם הלקוח."
        $state.useProject = $(if ((Show-Dialog $q 'YesNo' 'Question') -eq 'Yes') { 'yes' } else { 'no' })
    }
    Save-State
}
$SessionName = '{0} - {1}' -f $state.clientName, (Get-Date -Format 'dd.MM.yyyy')
if (-not $Local) { Say "Client: $($state.clientName). Replies in: $(if ($state.language -eq 'he') { 'Hebrew' } else { 'English' }). Computer: $env:COMPUTERNAME. Project: $($state.useProject)." }

# 4. Restore point ---------------------------------------------------------
$rpDoneToday = $state.restorePoint -and $state.restorePoint.status -in @('created', 'throttled') -and
               $state.restorePoint.date -eq (Get-Date -Format 'yyyy-MM-dd')
if ($SkipRestorePoint) {
    Say 'Skipping the restore point (-SkipRestorePoint).' 'Yellow' 'WARN'
} elseif ($rpDoneToday) {
    Say 'Restore point already handled today by an earlier run.'
} else {
    $rp = $null
    Invoke-Step 'Create a restore point (elevated helper)' {
        if ($freeMB -lt $MinFreeMBForRestorePoint) {
            $script:rp = New-RpResult 'low-disk' "Only $freeMB MB free on $env:SystemDrive."
            return
        }
        Say 'Creating a restore point. Windows will ask for admin approval; this can take a minute or two...' 'White'
        $script:rp = Invoke-RestorePointChild $false
        if ($script:rp.status -eq 'protection-off') {
            $q = "הגנת המערכת כבויה בכונן $env:SystemDrive, ולכן אי אפשר ליצור נקודת שחזור.`n`nלהפעיל אותה עכשיו? זה ישמור נקודת שחזור לפני הביקור."
            if ((Show-Dialog $q 'YesNo' 'Warning') -eq 'Yes') {
                $script:rp = Invoke-RestorePointChild $true
            } else {
                $script:rp = New-RpResult 'skipped' 'System Protection is off; user declined to enable it.'
            }
        }
    }
    if ($rp) {
        switch ($rp.status) {
            'created'   { Say 'Restore point created.' 'Green' }
            'low-disk'  { Say "WARNING: only $freeMB MB free on C:. A restore point on a nearly full disk can hang, so it was skipped." 'Yellow' 'WARN' }
            'timeout'   { Say "WARNING: the restore point did not finish within $($RestorePointTimeoutSec / 60) minutes. Continuing without it." 'Yellow' 'WARN' }
            'throttled' { Say "WARNING: Windows made no new restore point, because one was already made in the last 24 hours. Latest: $($rp.lastRestorePoint)" 'Yellow' 'WARN' }
            default     { Say "WARNING: no restore point ($($rp.status)): $($rp.message)" 'Yellow' 'WARN' }
        }
        if ($rp.enabledProtection) { Say 'System Protection was turned on for drive C, as you approved.' 'Yellow' 'WARN' }
        if ($rp.status -notin @('created', 'throttled')) {
            if (-not (Confirm-Dialog "לא נוצרה נקודת שחזור.`n`nלהמשיך בהתקנה בלי נקודת שחזור?")) { Stop-Setup }
        }
        $state.restorePoint = [pscustomobject]@{
            status = $rp.status; message = $rp.message; date = (Get-Date -Format 'yyyy-MM-dd')
            enabledProtection = $rp.enabledProtection; lastRestorePoint = $rp.lastRestorePoint
        }
        Save-State
    }
}

# 5. Install Claude Code ---------------------------------------------------
if ($claudeInstaller) {
    Say 'Finishing the Claude Code install. This can take a minute...' 'White'
    try { Wait-ClaudeInstaller $claudeInstaller }
    catch {
        Say "Claude Code was not installed: $($_.Exception.Message)" 'Red' 'ERROR'
        Exit-ClaudeFailed "ההתקנה של Claude לא הושלמה.`n$($_.Exception.Message)`n`nאפשר להפעיל את ההתקנה שוב."
    }
    Say 'Claude Code installed.' 'Green'
} elseif (-not $DryRun) {
    Say "Claude Code is already installed at $ClaudeExe. Not reinstalling."
}

# 6. Launcher and InPrivate browser shim ----------------------------------
$launcherText = @"
@echo off
rem Generated by setup.ps1. Starts Claude Code with all its data kept in $ConfigDir.
set "CLAUDE_CONFIG_DIR=$ConfigDir"
set "BROWSER=$BrowserShim"
set "DISABLE_AUTOUPDATER=1"
rem Remote Control does not work with CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC, and sessions
rem started from a claude.ai project are declined while DISABLE_TELEMETRY or DO_NOT_TRACK is
rem set (no feature flags). So only error reports are turned off.
set "DISABLE_ERROR_REPORTING=1"
rem Keep the account's claude.ai connectors (Gmail, Drive, ...) out of a client's PC.
set "ENABLE_CLAUDEAI_MCP_SERVERS=false"
cd /d "$WorkDir"
rem %USERPROFILE% rather than a literal path: .cmd files are not Unicode, and the
rem profile folder name may not be (e.g. a Hebrew user name).
"%USERPROFILE%\.local\bin\claude.exe" %*
"@
# Remote Control in one session: no other claude.ai session or project can start work here.
# The session name comes from CS_SESSION_NAME (set by setup.ps1), because a .cmd file
# can't hold a Hebrew client name. CS_RC_FLAGS is --no-create-session-in-dir when the
# client has a claude.ai project, so only threads from the project run here.
$rcLauncherText = @"
@echo off
rem Generated by setup.ps1. Remote Control for this visit; driven from claude.ai/code.
rem Server mode: one named session is ready at once, and the client's claude.ai project can
rem start more here. --settings gives those sessions the isolation deny list; the permission
rem mode of a project session is chosen on claude.ai (auto mode by default).
call "$Launcher" remote-control --spawn same-dir --capacity 3 --permission-mode default --settings "$RcSettings" --name "%CS_SESSION_NAME%" %CS_RC_FLAGS%
"@
$shimText = @"
@echo off
rem Generated by setup.ps1. Opens the login page in a private Edge window.
start "" msedge --inprivate "%~1"
"@
Invoke-Step "Write launcher $Launcher" {
    Set-Content -Path $Launcher -Value $launcherText -Encoding ASCII
    Set-Content -Path $RcLauncher -Value $rcLauncherText -Encoding ASCII
    Set-Content -Path $BrowserShim -Value $shimText -Encoding ASCII
}

# Session rules, as project files in the work folder (deleted with C:\ClaudeSupport).
# - Windows consoles cannot show Hebrew right-to-left, so Claude answers in English.
# - Recent versions start in "auto" permission mode; on a client PC every command is
#   approved by hand, so the project settings force the classic prompt-for-everything mode.
$langRule = $(if ($state.language -eq 'he') {
@'
- Reply in Hebrew. This session is driven from claude.ai or the Claude app, which show
  Hebrew correctly. File names, commands and code stay as they are.
'@
} else {
@'
- This terminal cannot display Hebrew correctly (no right-to-left support).
  Always reply in English, even when the user writes in Hebrew.
  Hebrew file names and file contents are fine to read and work with.
'@
})
$claudeMd = @'
# Support session on a client's PC

'@ + $langRule + @'
- This is a one-off support visit on this client's PC. Nothing about it belongs in any
  other project or session.
- This is someone else's computer. Change only what the user asks for, and explain
  each command before running it.
- Stop and ask the user, and wait for a clear yes, before any of these. A general
  request ("fix the printer") is not approval for a specific step:
  - deleting anything (files, folders, programs, accounts, emails, browser data);
  - installing, uninstalling or updating software;
  - changing system settings, user accounts or passwords;
  - touching the client's files beyond what the user asked for.
- Before changing or deleting a file, copy it to C:\ClaudeSupport\backup first
  (keep the original name; add a number if it exists) and say where the copy is.
  Note: C:\ClaudeSupport is deleted at the end of the visit, so if the client
  should keep a backup, say so before the visit ends.
- Prefer tools that come with Windows (PowerShell, built-in settings) over
  downloading new ones.
- You run as a normal user, not as administrator. When a command really needs
  admin rights, say so first, then run it elevated so Windows shows its approval
  (UAC) window for the user to approve:
    Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList '-NoProfile','-EncodedCommand','<base64>'
  where <base64> is the UTF-16LE Base64 of a script that ends by writing its output
  to C:\ClaudeSupport\work\admin-output.txt (for example `... *> C:\ClaudeSupport\work\admin-output.txt`).
  The elevated window's output is not visible to you, so read that file afterwards,
  then delete it. If the user declines the UAC window, Start-Process fails: stop and ask.
'@
$projSettings = '{ "permissions": { "defaultMode": "default" }, "disableClaudeAiConnectors": true }'
Invoke-Step "Write session rules in $WorkDir" {
    New-Item -ItemType Directory -Path (Join-Path $WorkDir '.claude') -Force | Out-Null
    Set-Content -Path (Join-Path $WorkDir 'CLAUDE.md') -Value $claudeMd -Encoding UTF8
    Set-Content -Path (Join-Path $WorkDir '.claude\settings.json') -Value $projSettings -Encoding ASCII
}

# Session-wide settings in the isolated config folder (user scope there, so no trust step):
# - read-only tools run without a prompt, anywhere on the PC; every change still asks.
# - Itamar's mods (kit\mods\local-mods), copied next to the session so the USB can be removed.
$KitMods     = Join-Path (Split-Path $PSScriptRoot -Parent) 'mods\local-mods'
$SessionMods = Join-Path $SupportRoot 'mods\local-mods'
$UserSettingsFile = Join-Path $ConfigDir 'settings.json'
# - isolation: a Remote Control session also gets account-wide tools (Itamar's other sessions,
#   scheduled tasks, artifacts, other Claude sessions). This visit must not see or touch them.
$IsolationDeny = @(
    'mcp__claude-code-remote', 'mcp__claude-artifacts',
    'RemoteTrigger', 'CronCreate', 'CronDelete', 'CronList',
    'SendMessage', 'ListAgents', 'ReadNotifications', 'FetchInboxMessage', 'DesignSync'
)
# - deletes always stop for approval, also in auto mode (the mode a claude.ai project session
#   runs in). Tested: catches Remove-Item on its own and inside a pipeline. Not every way to
#   delete matches a pattern; the CLAUDE.md rule covers the rest.
$AskFirst = @(
    'PowerShell(Remove-Item *)', 'PowerShell(ri *)', 'PowerShell(rm *)', 'PowerShell(rmdir *)',
    'PowerShell(rd *)', 'PowerShell(del *)', 'PowerShell(erase *)', 'PowerShell(Clear-Content *)',
    'PowerShell(Clear-RecycleBin*)', 'PowerShell(cmd /c del *)', 'PowerShell(cmd /c rd *)',
    'PowerShell(cmd /c rmdir *)', 'PowerShell(cmd.exe /c del *)', 'PowerShell(cmd.exe /c rd *)',
    'Bash(rm *)', 'Bash(rmdir *)', 'Bash(del *)', 'Bash(rd *)', 'Bash(cmd /c del *)', 'Bash(cmd /c rd *)'
)
$userSettings = [ordered]@{ permissions = [ordered]@{ allow = @('Read', 'Glob', 'Grep'); ask = $AskFirst; deny = $IsolationDeny } }
# - Itamar's own uploaded plugins/skills sync from his account into every session, with
#   descriptions about his personal life. Turn them off here. The list is fixed (the first
#   visit's session has not synced yet) plus whatever an earlier session on this PC synced.
#   Add a name here when you upload a new personal plugin or skill.
$HiddenAccountSkills = [System.Collections.Generic.List[string]]@('shifts-to-calendar', 'council')
foreach ($m in @(Get-ChildItem -Path (Join-Path $ConfigDir 'plugins\synced') -Filter manifest.json -Recurse -ErrorAction SilentlyContinue)) {
    try { foreach ($p in (Get-Content -LiteralPath $m.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).plugins) { if ($p.marketplaceKind -eq 'account_uploads') { $HiddenAccountSkills.Add($p.name) } } } catch { }
}
foreach ($m in @(Get-ChildItem -Path (Join-Path $ConfigDir 'skills\synced') -Filter manifest.json -Recurse -ErrorAction SilentlyContinue)) {
    try { foreach ($s in (Get-Content -LiteralPath $m.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).skills) { if ($s.source -notlike 'anthropic*') { $HiddenAccountSkills.Add($s.name) } } } catch { }
}
$SkillOverrides = [ordered]@{}
foreach ($n in ($HiddenAccountSkills | Where-Object { $_ } | Select-Object -Unique)) { $SkillOverrides[$n] = 'off' }
$userSettings['skillOverrides'] = $SkillOverrides
if (Test-Path -LiteralPath (Join-Path $KitMods '.claude-plugin\marketplace.json')) {
    Invoke-Step "Copy mods to $SessionMods" {
        if (-not (Test-Path -LiteralPath $SessionMods)) {
            New-Item -ItemType Directory -Path (Split-Path $SessionMods -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $KitMods -Destination $SessionMods -Recurse
        }
    }
    $market = Get-Content (Join-Path $KitMods '.claude-plugin\marketplace.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $enabled = [ordered]@{}
    foreach ($pl in $market.plugins) { $enabled["$($pl.name)@$($market.name)"] = $true }
    $userSettings['extraKnownMarketplaces'] = @{ $market.name = @{ source = [ordered]@{ source = 'directory'; path = $SessionMods } } }
    $userSettings['enabledPlugins'] = $enabled
} else {
    Say "No mods found in $KitMods. Continuing without them." 'Yellow' 'WARN'
}
Invoke-Step "Write session settings $UserSettingsFile" {
    # The installer already writes this file (e.g. autoUpdatesChannel), so merge into it.
    $merged = New-Object PSObject
    if (Test-Path -LiteralPath $UserSettingsFile) {
        try { $merged = Get-Content -LiteralPath $UserSettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        if ($null -eq $merged) { $merged = New-Object PSObject }
    }
    $allow = @($userSettings.permissions.allow)
    if ($merged.PSObject.Properties['permissions'] -and $merged.permissions.PSObject.Properties['allow']) {
        $allow = @(@($merged.permissions.allow) + $allow | Select-Object -Unique)
    }
    $perm = $(if ($merged.PSObject.Properties['permissions']) { $merged.permissions } else { New-Object PSObject })
    $perm | Add-Member -NotePropertyName allow -NotePropertyValue $allow -Force
    $ask = @($userSettings.permissions.ask)
    if ($perm.PSObject.Properties['ask']) { $ask = @(@($perm.ask) + $ask | Select-Object -Unique) }
    $perm | Add-Member -NotePropertyName ask -NotePropertyValue $ask -Force
    $deny = @($userSettings.permissions.deny)
    if ($perm.PSObject.Properties['deny']) { $deny = @(@($perm.deny) + $deny | Select-Object -Unique) }
    $perm | Add-Member -NotePropertyName deny -NotePropertyValue $deny -Force
    $merged | Add-Member -NotePropertyName permissions -NotePropertyValue $perm -Force
    foreach ($k in @('extraKnownMarketplaces', 'enabledPlugins', 'skillOverrides')) {
        if ($userSettings.Contains($k)) { $merged | Add-Member -NotePropertyName $k -NotePropertyValue $userSettings[$k] -Force }
    }
    # UTF-8 without BOM: Claude Code parses this file as strict JSON.
    [IO.File]::WriteAllText($UserSettingsFile, ($merged | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))
    # Settings for sessions that Remote Control starts (also from a claude.ai project).
    # An Edit rule covers every file-editing tool (a Write rule is ignored, with a warning).
    $rcDeny = @($IsolationDeny) + @("Edit(//$($RcSettings -replace '\\','/'))")
    $rcCfg = [ordered]@{ permissions = [ordered]@{ defaultMode = 'default'; allow = @('Read', 'Glob', 'Grep'); ask = $AskFirst; deny = $rcDeny }; skillOverrides = $SkillOverrides }
    [IO.File]::WriteAllText($RcSettings, ($rcCfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
}

# 7. Login -----------------------------------------------------------------
function Test-LoggedIn {
    & cmd.exe /c "`"$Launcher`" auth status >nul 2>nul"
    return $LASTEXITCODE -eq 0
}

if ($DryRun) {
    Write-Host '[DryRun] Sign in: claude auth login, in an InPrivate window' -ForegroundColor Cyan
} elseif (Test-LoggedIn) {
    Say 'Already signed in.' 'Green'
} else {
    $howTo = "התחברות לחשבון Claude:`n`n" +
             "1. ייפתח חלון InPrivate עם דף ההתחברות של claude.ai.`n" +
             "    אם לא נפתח: בחלון השחור יופיע קישור. פתח חלון InPrivate ב-Edge עם Ctrl+Shift+N, והדבק בו את הקישור.`n`n" +
             "2. התחבר עם אימייל, לא עם Google, כדי שסיסמה לא תוקלד במחשב הזה.`n`n" +
             "3. פתח בטלפון את המייל מ-Claude ולחץ על הקישור. בטלפון יופיע קוד בן 6 ספרות. הקלד אותו בדף ההתחברות במחשב.`n`n" +
             "4. לחץ Authorize, וסגור את חלון ה-InPrivate."
    Show-Dialog $howTo 'OK' 'Information' | Out-Null
    Write-Host ''
    Say '=== Sign in ===' 'White'
    Say 'Use email, NOT Google. Open the emailed link on your phone; it shows a 6-digit code to type here.' 'Yellow'
    Say 'If no browser window opens: open Edge InPrivate (Ctrl+Shift+N) and paste the link shown below.' 'White'
    Write-Host ''
    $loginArgs = 'auth login'
    if ($LoginEmail) { $loginArgs += " --email $LoginEmail" }
    Write-Log "STEP: claude $loginArgs"
    & cmd.exe /c "`"$Launcher`" $loginArgs"
    if (-not (Test-LoggedIn)) {
        Say 'Sign-in did not finish. Run setup.cmd again; it continues from this step.' 'Red' 'ERROR'
        Exit-ClaudeFailed "ההתחברות ל-Claude לא הושלמה.`n`nאפשר להפעיל את setup.cmd שוב, והוא ימשיך מהשלב הזה."
    }
    Say 'Signed in.' 'Green'
}

# 8. Start Claude Code -----------------------------------------------------
Write-Host ''
Say '=== Ready ===' 'Green'
Say "Claude Code works in $WorkDir. All its data is kept in $ConfigDir." 'White'
Say 'Do not use --dangerously-skip-permissions. Approve each command separately.' 'Yellow'
Say "At the end of the visit: run $(Join-Path $PSScriptRoot 'cleanup.cmd')" 'White'
Say 'To open Claude Code again: run setup.cmd again, or C:\ClaudeSupport\claude-support.cmd' 'Gray'

# Desktop folder "Claude Support" with shortcuts to setup.cmd and cleanup.cmd, so they are easy
# to find (also over AnyDesk). Made only if no folder of that name exists; state.json records
# it, and cleanup deletes exactly these two shortcuts and then the folder if it is empty.
# The shortcut names must match $ShortcutFiles in cleanup.ps1.
$shortcuts = [ordered]@{ 'הצג או הסתר את Claude.lnk' = 'setup.cmd'; 'ניקוי בסוף הביקור.lnk' = 'cleanup.cmd' }
$scDir = $state.shortcutDir
if (-not $scDir) {
    $candidate = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Claude Support'
    if (Test-Path -LiteralPath $candidate) {
        Say "A folder $candidate already exists, so no shortcut folder is made." 'Yellow' 'WARN'
    } elseif (-not $DryRun) {
        try {
            New-Item -ItemType Directory -Path $candidate -ErrorAction Stop | Out-Null
            $state.shortcutDir = $candidate; Save-State; $scDir = $candidate
        } catch { Say "Could not make the shortcut folder: $($_.Exception.Message)" 'Yellow' 'WARN' }
    }
}
if ($scDir -and (Test-Path -LiteralPath $scDir)) {
    Invoke-Step "Shortcuts to setup.cmd and cleanup.cmd in $scDir" {
        $wsh = New-Object -ComObject WScript.Shell
        foreach ($name in $shortcuts.Keys) {
            # WScript.Shell can't save a shortcut with a Hebrew name, so save it under an
            # English name and rename it.
            $tmp = Join-Path $scDir ('cs-' + $shortcuts[$name] + '.lnk')
            $lnk = $wsh.CreateShortcut($tmp)
            $lnk.TargetPath = Join-Path $PSScriptRoot $shortcuts[$name]
            $lnk.WorkingDirectory = $PSScriptRoot
            $lnk.Save()
            Move-Item -LiteralPath $tmp -Destination (Join-Path $scDir $name) -Force
        }
    }
}

if (-not $Local) {
    # Remote Control in a hidden classic console (conhost, not Windows Terminal, so the one
    # window can be hidden and shown again). Running setup.cmd again shows or hides it.
    # Its two first-run questions ("Trust <folder>?" and "Enable Remote Control?") would wait
    # forever in a hidden window, so answer them in this visit's own config first.
    Invoke-Step 'Pre-answer the Remote Control start questions' {
        $cfgFile = Join-Path $ConfigDir '.claude.json'
        $cfg = if (Test-Path -LiteralPath $cfgFile) { Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json } else { New-Object psobject }
        if (-not $cfg.PSObject.Properties['projects']) { $cfg | Add-Member -NotePropertyName projects -NotePropertyValue (New-Object psobject) }
        $key = $WorkDir -replace '\\', '/'
        if (-not $cfg.projects.PSObject.Properties[$key]) { $cfg.projects | Add-Member -NotePropertyName $key -NotePropertyValue (New-Object psobject) }
        $cfg.projects.$key | Add-Member -NotePropertyName hasTrustDialogAccepted -NotePropertyValue $true -Force
        $cfg | Add-Member -NotePropertyName remoteDialogSeen -NotePropertyValue $true -Force
        # Node can't parse a BOM, so write UTF-8 without one.
        [IO.File]::WriteAllText($cfgFile, ($cfg | ConvertTo-Json -Depth 50), (New-Object Text.UTF8Encoding $false))
    }
    Invoke-Step 'Start Claude Code with Remote Control (hidden window)' {
        $env:CS_SESSION_NAME = $SessionName
        $env:CS_RC_FLAGS = $(if ($state.useProject -eq 'yes') { '--no-create-session-in-dir' } else { '' })
        $script:con = Start-Process (Join-Path $env:SystemRoot 'System32\conhost.exe') -WindowStyle Hidden -PassThru `
            -ArgumentList @('cmd.exe', '/c', "`"$RcLauncher`"")
        Set-Content -LiteralPath $RcPidFile -Value $con.Id -Encoding ASCII
        Start-Sleep -Seconds 8
    }
    if (-not $DryRun -and $con.HasExited) {
        Say 'Remote Control stopped right after starting. Run setup.cmd -Local to see why.' 'Red' 'ERROR'
        Exit-ClaudeFailed "Claude הותקן, אבל נעצר מיד אחרי ההפעלה.`n`nכדי לראות למה, הפעל:`n$(Join-Path $PSScriptRoot 'setup.cmd') -Local"
    }
    if ($DryRun) {
        $where = ''
    } elseif ($state.useProject -eq 'yes') {
        $where = 'פתח את הפרויקט של הלקוח ב-claude.ai וכתוב מה צריך לתקן.'
        Say "Remote Control is running on computer $env:COMPUTERNAME. Work from the client's claude.ai project." 'Green'
    } else {
        $where = "פתח את claude.ai/code או את אפליקציית Claude, ובחר את הסשן:`n$SessionName"
        Say "Remote Control is running on computer $env:COMPUTERNAME. In claude.ai/code or the Claude app, open the session: $SessionName" 'Green'
    }
    Say 'Run setup.cmd again to show or hide its window.' 'Gray'

    # 9. The other ticked apps, now that Claude is usable --------------------
    $appLines = @(Install-SelectedApps $selectedApps)
    if (-not $DryRun) {
        # Full paths, each on its own line, so they can be pasted into Win+R (also over AnyDesk).
        $msg = "Claude פועל ברקע, בלי חלון.`n`nשם המחשב: $env:COMPUTERNAME`n`n$where"
        if ($appLines) { $msg += "`n`n" + ($appLines -join "`n") }
        if ($scDir) { $msg += "`n`nבשולחן העבודה יש תיקייה Claude Support עם קיצורי דרך לשני הקבצים האלה. הניקוי מוחק אותה." }
        $msg += "`n`nכדי להציג או להסתיר את החלון, הפעל שוב:`n$(Join-Path $PSScriptRoot 'setup.cmd')`n`nבסוף הביקור, הפעל (Win+R):`n$(Join-Path $PSScriptRoot 'cleanup.cmd')"
        Show-Dialog $msg 'OK' $(if ($AppsFailed) { 'Warning' } else { 'Information' }) | Out-Null
    }
    Write-Log 'setup finished'
    exit 0
}

Invoke-Step 'Start Claude Code' {
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($wt) {
        # Windows Terminal renders the Claude Code interface better than the classic console.
        Start-Process $wt.Source -ArgumentList @('-d', "`"$WorkDir`"", 'cmd.exe', '/c', "`"$Launcher`"")
    } else {
        & cmd.exe /c "`"$Launcher`""
    }
}
Write-Log 'setup finished'
