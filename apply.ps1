# ==============================================================================
# Requiem - apply the desktop setup (idempotent, safe to run repeatedly)
#
#   -X / -Y          Clock position. Pixels ("200") or percent of the screen
#                    ("7.3%"). Default: 7.3% / 17.4% (works on any resolution).
#   -Accent          Color variant: Ember (default, the original palette),
#                    Aurelia (gold) or Nocturne (violet). All colors are
#                    defined once in palette.ps1. Without -Accent the skin,
#                    prompt, Terminal scheme and Windhawk file written are
#                    byte-identical to the checked-in source files.
#   -KeepOtherSkins  Leave your other active Rainmeter skins loaded.
#   -NoAutostart     Do not create the Rainmeter shortcut in the Startup folder.
#   -SkipExplorer    Do not hide the desktop icons.
#   -WhatIf          Show what would change without changing anything.
#   -Confirm         Ask before each change.
#
# Before changing Rainmeter.ini a timestamped backup is written next to it:
#   %APPDATA%\Rainmeter\Rainmeter.ini.requiem-<yyyyMMdd_HHmmss>.bak
# A different Requiem.ini in the skin folder is backed up to the same place.
#
# A state protocol (requiem-state.json next to Rainmeter.ini) records the
# prior state of the first run (backups, unloaded skins, whether the skin and
# the autostart shortcut existed before, whether the desktop icons were
# visible, hashes of everything written). It is written before the first
# change, so revert.ps1 can also undo a run that was interrupted. Generated prompt, Terminal
# and Windhawk files are written next to Rainmeter.ini as well
# (requiem-prompt.ps1, blackwell-requiem.json, taskbar-styler-requiem.yaml);
# merge/select them as described in README.md.
#
# Test overrides (used by tests/): -RainmeterIniPath, -SkinRootPath,
# -StartupPath, -StatePath, -PromptPath, -TerminalPath, -WindhawkPath,
# -RainmeterExePath and -SkipRainmeterProcess point every write at a fake
# folder tree and skip process control. Defaults keep the behavior above.
# ==============================================================================
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$X = '7.3%',
    [string]$Y = '17.4%',
    [ValidateSet('Ember', 'Aurelia', 'Nocturne')]
    [string]$Accent = 'Ember',
    [switch]$KeepOtherSkins,
    [switch]$NoAutostart,
    [switch]$SkipExplorer,
    [string]$RainmeterIniPath,
    [string]$SkinRootPath,
    [string]$StartupPath,
    [string]$StatePath,
    [string]$PromptPath,
    [string]$TerminalPath,
    [string]$WindhawkPath,
    [string]$RainmeterExePath,
    [switch]$SkipRainmeterProcess
)
$ErrorActionPreference = 'Stop'

$Root    = $PSScriptRoot
$Config  = 'Requiem'
$SkinSrc = Join-Path $Root 'rainmeter\Requiem\Requiem.ini'
$RmIni   = if ($RainmeterIniPath) { $RainmeterIniPath } else { Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini' }

. (Join-Path $Root 'palette.ps1')
. (Join-Path $Root 'rainmeter-ini.ps1')
$AccentInfo = Get-RequiemAccent $Accent

if ($X -notmatch '^\d+(\.\d+)?%?$' -or $Y -notmatch '^\d+(\.\d+)?%?$') {
    throw "Invalid position '$X' / '$Y'. Use pixels (200) or percent (7.3%)."
}
if (-not (Test-Path $SkinSrc)) { throw "Skin source missing: $SkinSrc" }

# --- Rainmeter install location -----------------------------------------------
function Get-RainmeterExe {
    $candidates = @()
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Rainmeter', 'HKLM:\SOFTWARE\Rainmeter') {
        $item = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($item -and $item.'(default)') { $candidates += (Join-Path $item.'(default)' 'Rainmeter.exe') }
    }
    $candidates += Join-Path $env:ProgramFiles 'Rainmeter\Rainmeter.exe'
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw 'Rainmeter not found. Install it first: winget install --id Rainmeter.Rainmeter --exact'
}
if ($RainmeterExePath) {
    if (-not (Test-Path $RainmeterExePath)) { throw "Rainmeter executable not found: $RainmeterExePath" }
    $RmExe = $RainmeterExePath
} else {
    $RmExe = Get-RainmeterExe
}

function New-UniqueBackupPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    $candidate = $Path
    $i = 2
    while (Test-Path $candidate) {
        $candidate = $Path -replace '\.bak$', "-$i.bak"
        $i++
    }
    return $candidate
}

function Get-StateValue {
    param($State, [Parameter(Mandatory = $true)][string]$Name, $Default)
    if ($State -and $State.PSObject.Properties[$Name]) { return $State.$Name }
    return $Default
}

function Get-RequiemFileHash {
    param([string]$Path)
    if (-not $Path) { return $null }
    $fullPath = if ([System.IO.Path]::IsPathRooted($Path)) { $Path } else { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path) }
    if (-not [System.IO.File]::Exists($fullPath)) {
        if ($WhatIfPreference) { Write-Host "  -> WhatIf: file not found for hash check: $Path" -ForegroundColor DarkGray }
        return $null
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($fullPath)
        try {
            return ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLowerInvariant()
        } finally {
            $stream.Dispose()
        }
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        if ($WhatIfPreference) {
            Write-Host "  -> WhatIf: hash check skipped for $Path ($($_.Exception.Message))" -ForegroundColor DarkGray
            return $null
        }
        throw
    } finally {
        $sha.Dispose()
    }
}

function Stop-Rainmeter {
    $procs = @(Get-Process Rainmeter -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) { return }
    $procs | Stop-Process -Force -Confirm:$false
    foreach ($p in $procs) { $p.WaitForExit(5000) | Out-Null }
}

# --- 1. First run: let Rainmeter create its settings file ---------------------
Write-Host '[1/5] Checking Rainmeter settings...' -ForegroundColor DarkRed
if (-not (Test-Path $RmIni)) {
    if ($SkipRainmeterProcess) { throw "Rainmeter.ini not found: $RmIni (create it first, e.g. start Rainmeter once)." }
    if (-not $PSCmdlet.ShouldProcess($RmExe, 'Start Rainmeter once to create Rainmeter.ini')) {
        Write-Host "  -> $RmIni does not exist yet; the remaining steps need it." -ForegroundColor DarkGray
        return
    }
    Start-Process $RmExe
    $t = 0
    while (-not (Test-Path $RmIni) -and $t -lt 30) { Start-Sleep -Seconds 1; $t++ }
    if (-not (Test-Path $RmIni)) { throw "Rainmeter did not create $RmIni within 30 s." }
    Start-Sleep -Seconds 2
}
if (-not $StatePath) { $StatePath = Join-Path (Split-Path $RmIni) 'requiem-state.json' }
$priorState = $null
if (Test-Path $StatePath) {
    try { $priorState = Get-Content -Raw -Encoding UTF8 $StatePath | ConvertFrom-Json }
    catch { throw "State protocol is unreadable: $StatePath ($($_.Exception.Message)). It records the state before the first install; repair it, or delete it to start a new one." }
}
$revertedBefore = [bool]($priorState -and (Get-StateValue $priorState 'RevertedUtc' $null))
if ($revertedBefore) { $priorState = $null }

# Rainmeter rewrites Rainmeter.ini on exit, so it must not run while we edit it
$stoppedRainmeter = $false
if (-not $SkipRainmeterProcess -and $PSCmdlet.ShouldProcess('Rainmeter', 'Stop process')) {
    $stoppedRainmeter = [bool](Get-Process Rainmeter -ErrorAction SilentlyContinue)
    Stop-Rainmeter
}

$lines = Get-Content $RmIni -Encoding Unicode

# SkinPath comes from Rainmeter.ini (handles redirected/OneDrive Documents folders)
$skinPathLine = $lines | Where-Object { $_ -match '^SkinPath=(.+)$' } | Select-Object -First 1
if ($SkinRootPath) { $SkinRoot = $SkinRootPath.TrimEnd('\') }
elseif ($skinPathLine) { $SkinRoot = ($skinPathLine -replace '^SkinPath=', '').TrimEnd('\') }
else { $SkinRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins' }

# --- Preflight (read-only): variant content, backups, prior state -------------
$skinDir = Join-Path $SkinRoot $Config
$skinFile = Join-Path $skinDir 'Requiem.ini'
$NowStamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$skinContent = Get-RequiemSkinText $Accent
$promptContent = Get-RequiemPromptText $Accent
$terminalContent = Get-RequiemTerminalText $Accent
$windhawkContent = Get-RequiemWindhawkText $Accent
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$StateDir = Split-Path $RmIni
if (-not $PromptPath) { $PromptPath = Join-Path $StateDir 'requiem-prompt.ps1' }
if (-not $TerminalPath) { $TerminalPath = Join-Path $StateDir 'blackwell-requiem.json' }
if (-not $WindhawkPath) { $WindhawkPath = Join-Path $StateDir 'taskbar-styler-requiem.yaml' }
$autostartPathResolved = if ($StartupPath) { Join-Path $StartupPath 'Rainmeter.lnk' } else { Join-Path ([Environment]::GetFolderPath('Startup')) 'Rainmeter.lnk' }

$plannedRmBackup = New-UniqueBackupPath "$RmIni.requiem-$NowStamp.bak"
$skinExistedNow = Test-Path $skinFile
$skinBeforeText = if ($skinExistedNow) { [System.IO.File]::ReadAllText($skinFile) } else { $null }
$skinBackupPlanned = $null
if ($skinExistedNow -and ($skinBeforeText -cne $skinContent)) {
    $skinBackupPlanned = New-UniqueBackupPath (Join-Path $StateDir "Requiem.ini.requiem-$NowStamp.bak")
}
$skinExistedBefore = [bool](Get-StateValue $priorState 'SkinExistedBefore' $skinExistedNow)
$rmBackupDefault = Split-Path $plannedRmBackup -Leaf
$skinBackupDefault = if ($skinBackupPlanned) { Split-Path $skinBackupPlanned -Leaf } else { $null }

# Upgrade from a release without state protocol: Requiem is already in place, so the
# state before the first install is in the oldest backups, not in the current files.
# After a revert those old backups are history: the current files are the prior state then.
$unloaded = [ordered]@{}
$autostartDefault = Test-Path $autostartPathResolved
$iconsVisibleNow = (-not $SkipExplorer) -and ((& (Join-Path $Root 'toggle-desktop-icons.ps1') -Query) -eq 1)
$iconsHiddenDefault = $iconsVisibleNow
$legacyAutostart = $false
if (-not $priorState -and -not $revertedBefore -and ($lines -contains "[$Config]")) {
    $oldestRm = Get-ChildItem "$RmIni.requiem-[0-9]*.bak" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
    if ($oldestRm) {
        $rmBackupDefault = $oldestRm.Name
        $activeNow = Get-RainmeterActiveSkin $lines
        $activeThen = Get-RainmeterActiveSkin (Get-Content $oldestRm.FullName -Encoding Unicode)
        foreach ($name in $activeThen.Keys) { if (-not $activeNow.Contains($name)) { $unloaded[$name] = $activeThen[$name] } }
        $legacyAutostart = Test-LegacyAutostart $autostartPathResolved $oldestRm.Name
        if ($legacyAutostart) { $autostartDefault = $false }
        $iconsHiddenDefault = $true
    }
    $oldestSkin = Get-ChildItem (Join-Path $StateDir 'Requiem.ini.requiem-[0-9]*.bak') -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
    if ($oldestSkin) {
        $skinBackupDefault = $oldestSkin.Name
        $skinExistedBefore = $true
    } elseif ($oldestRm -and $skinExistedNow -and (Test-RequiemSkinText $skinBeforeText)) {
        $skinBackupDefault = $null
        $skinExistedBefore = $false
    }
}
$skinBackupRecorded = Get-StateValue $priorState 'SkinBackup' $skinBackupDefault
$rmBackupRecorded = Get-StateValue $priorState 'RainmeterIniBackup' $rmBackupDefault
$autostartExistedBefore = [bool](Get-StateValue $priorState 'AutostartExistedBefore' $autostartDefault)
# Set right before the shortcut is written (step 5), so that revert.ps1 may judge a shortcut without
# recorded hash by its target only if this script was interrupted while creating it.
$autostartPlanned = [bool]((Get-StateValue $priorState 'AutostartPlanned' $false) -and (Test-Path $autostartPathResolved))
$iconsHiddenPlanned = [bool]((Get-StateValue $priorState 'DesktopIconsHidden' $false) -or $iconsHiddenDefault)
foreach ($entry in @(Get-StateValue $priorState 'UnloadedSkins' @())) { if ($entry) { $unloaded[[string]$entry.Section] = [string]$entry.Active } }
if (-not $KeepOtherSkins) {
    $activeNow = Get-RainmeterActiveSkin $lines
    foreach ($name in $activeNow.Keys) { if (-not $unloaded.Contains($name)) { $unloaded[$name] = $activeNow[$name] } }
}
if ($priorState) {
    foreach ($name in $rmBackupRecorded, $skinBackupRecorded) {
        if ($name -and -not (Test-Path (Join-Path $StateDir $name))) {
            Write-Host "  -> WARNING: the backup of your original state is missing: $(Join-Path $StateDir $name). revert.ps1 will refuse to run until you put it back." -ForegroundColor Yellow
        }
    }
}
$appliedUtc = Get-StateValue $priorState 'AppliedUtc' (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss')

# --- Backups and state protocol (before the first change) ---------------------
$backup = $plannedRmBackup
$stateData = [ordered]@{
    Version                 = '1.2.0'
    Accent                  = $AccentInfo.Name
    AppliedUtc              = $appliedUtc
    RainmeterExe            = $RmExe
    RainmeterIni            = $RmIni
    RainmeterIniBackup      = $rmBackupRecorded
    UnloadedSkins           = @($unloaded.Keys | ForEach-Object { [ordered]@{ Section = $_; Active = $unloaded[$_] } })
    SkinRoot                = $SkinRoot
    SkinFile                = $skinFile
    SkinExistedBefore       = $skinExistedBefore
    SkinBackup              = $skinBackupRecorded
    DeployedSkinHash        = Get-RequiemHash $skinContent ([System.Text.Encoding]::Unicode)
    PromptPath              = $PromptPath
    PromptHash              = Get-RequiemHash $promptContent $utf8NoBom
    TerminalPath            = $TerminalPath
    TerminalHash            = Get-RequiemHash $terminalContent $utf8NoBom
    WindhawkPath            = $WindhawkPath
    WindhawkHash            = Get-RequiemHash $windhawkContent $utf8NoBom
    AutostartPath           = $autostartPathResolved
    AutostartExistedBefore  = $autostartExistedBefore
    AutostartHash           = $(if ($legacyAutostart) { Get-RequiemFileHash $autostartPathResolved } else { Get-StateValue $priorState 'AutostartHash' $null })
    AutostartPlanned        = $autostartPlanned
    DesktopIconsHidden      = $iconsHiddenPlanned
    RevertedUtc             = $null
}
if ($PSCmdlet.ShouldProcess($StatePath, "Back up Rainmeter.ini to $backup and write the state protocol")) {
    Copy-Item $RmIni $backup -Confirm:$false
    Write-Host "  -> backup: $backup" -ForegroundColor DarkGray
    if ($skinBackupPlanned) {
        Copy-Item $skinFile $skinBackupPlanned -Confirm:$false
        Write-Host "  -> backup: $skinBackupPlanned" -ForegroundColor DarkGray
    }
    [System.IO.File]::WriteAllText($StatePath, (($stateData | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
    Write-Host "  -> state protocol: $StatePath" -ForegroundColor DarkGray
} elseif (-not $WhatIfPreference) {
    Write-Host 'Stopped: without the backup and the state protocol nothing is changed.' -ForegroundColor DarkYellow
    if ($stoppedRainmeter -and $PSCmdlet.ShouldProcess($RmExe, 'Start Rainmeter again')) { Start-Process $RmExe }
    return
}

# --- 2. Deploy skin (UTF-16 LE, required by Rainmeter for non-ASCII) -----------
Write-Host "[2/5] Deploying skin to $SkinRoot\$Config ..." -ForegroundColor DarkRed
if ($PSCmdlet.ShouldProcess($skinFile, 'Write skin (UTF-16 LE)')) {
    New-Item -ItemType Directory -Force $skinDir -Confirm:$false | Out-Null
    [System.IO.File]::WriteAllText($skinFile, $skinContent, [System.Text.Encoding]::Unicode)
}

# Generated prompt / Terminal / Windhawk files for the chosen accent. An
# existing generated file with different content is backed up first.
Write-Host "[2/5] Writing prompt, Terminal and Windhawk files (accent $Accent)..." -ForegroundColor DarkRed
if ($PSCmdlet.ShouldProcess($PromptPath, 'Write prompt file')) {
    $promptBefore = if (Test-Path $PromptPath) { [System.IO.File]::ReadAllText($PromptPath) } else { $null }
    if ($promptBefore -cne $promptContent) {
        if (Test-Path $PromptPath) {
            $promptBackup = New-UniqueBackupPath "$PromptPath.requiem-$NowStamp.bak"
            Copy-Item $PromptPath $promptBackup -Confirm:$false
            Write-Host "  -> backup: $promptBackup" -ForegroundColor DarkGray
        }
        [System.IO.File]::WriteAllText($PromptPath, $promptContent, $utf8NoBom)
    }
}
if ($PSCmdlet.ShouldProcess($TerminalPath, 'Write Terminal scheme file')) {
    $terminalBefore = if (Test-Path $TerminalPath) { [System.IO.File]::ReadAllText($TerminalPath) } else { $null }
    if ($terminalBefore -cne $terminalContent) {
        if (Test-Path $TerminalPath) {
            $terminalBackup = New-UniqueBackupPath "$TerminalPath.requiem-$NowStamp.bak"
            Copy-Item $TerminalPath $terminalBackup -Confirm:$false
            Write-Host "  -> backup: $terminalBackup" -ForegroundColor DarkGray
        }
        [System.IO.File]::WriteAllText($TerminalPath, $terminalContent, $utf8NoBom)
    }
}
if ($PSCmdlet.ShouldProcess($WindhawkPath, 'Write Windhawk theme file')) {
    $windhawkBefore = if (Test-Path $WindhawkPath) { [System.IO.File]::ReadAllText($WindhawkPath) } else { $null }
    if ($windhawkBefore -cne $windhawkContent) {
        if (Test-Path $WindhawkPath) {
            $windhawkBackup = New-UniqueBackupPath "$WindhawkPath.requiem-$NowStamp.bak"
            Copy-Item $WindhawkPath $windhawkBackup -Confirm:$false
            Write-Host "  -> backup: $windhawkBackup" -ForegroundColor DarkGray
        }
        [System.IO.File]::WriteAllText($WindhawkPath, $windhawkContent, $utf8NoBom)
    }
}

# --- 3. Write layout into Rainmeter.ini (backup written above) ----------------
Write-Host '[3/5] Writing Rainmeter layout...' -ForegroundColor DarkRed

$out = New-Object System.Collections.Generic.List[string]
$section = ''
foreach ($l in $lines) {
    if ($l -match '^\[(.+)\]$') { $section = $Matches[1] }
    if ($section -eq $Config) { continue }
    if (-not $KeepOtherSkins -and $section -ne 'Rainmeter' -and $l -match '^Active=') { $out.Add('Active=0'); continue }
    $out.Add($l)
}
while ($out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { $out.RemoveAt($out.Count - 1) }
$out.Add('')
$out.Add("[$Config]")
$out.Add('Active=1')
$out.Add("WindowX=$X")
$out.Add("WindowY=$Y")
$out.Add('ClickThrough=1')
$out.Add('Draggable=0')
$out.Add('SnapEdges=0')
$out.Add('KeepOnScreen=1')
$out.Add('AlwaysOnTop=-2')
if ($PSCmdlet.ShouldProcess($RmIni, "Write layout [$Config] (backup: $backup)")) {
    [System.IO.File]::WriteAllLines($RmIni, $out, [System.Text.Encoding]::Unicode)
}

# --- 4. Start Rainmeter + autostart -------------------------------------------
Write-Host '[4/5] Starting Rainmeter...' -ForegroundColor DarkRed
if ($SkipRainmeterProcess) {
    Write-Host '  -> skipped (-SkipRainmeterProcess)' -ForegroundColor DarkGray
} elseif ($PSCmdlet.ShouldProcess($RmExe, 'Start Rainmeter')) {
    Start-Process $RmExe
    $t = 0
    while (-not (Get-Process Rainmeter -ErrorAction SilentlyContinue) -and $t -lt 10) { Start-Sleep -Seconds 1; $t++ }
    if (-not (Get-Process Rainmeter -ErrorAction SilentlyContinue)) { throw 'Rainmeter is not running after start.' }
}

if (-not $NoAutostart) {
    $lnk = $autostartPathResolved
    if (Test-Path $lnk) {
        Write-Host '  -> autostart already present' -ForegroundColor DarkGray
    } elseif ($PSCmdlet.ShouldProcess($lnk, 'Create autostart shortcut')) {
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sc.TargetPath = $RmExe
        $sc.WorkingDirectory = Split-Path $RmExe
        $stateData.AutostartPlanned = $true
        [System.IO.File]::WriteAllText($StatePath, (($stateData | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
        try {
            $sc.Save()
        } finally {
            # Nothing was created: a shortcut the user adds later must not count as ours.
            if (-not (Test-Path $lnk)) {
                $stateData.AutostartPlanned = $false
                [System.IO.File]::WriteAllText($StatePath, (($stateData | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
            }
        }
        $stateData.AutostartHash = Get-RequiemFileHash $lnk
        [System.IO.File]::WriteAllText($StatePath, (($stateData | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
        Write-Host "  -> autostart created: $lnk" -ForegroundColor DarkGray
    }
}

# --- 5. Hide desktop icons ----------------------------------------------------
if ($SkipExplorer) {
    Write-Host '[5/5] skipped (-SkipExplorer)' -ForegroundColor DarkGray
} elseif ($PSCmdlet.ShouldProcess('Desktop icons', 'Hide')) {
    Write-Host '[5/5] Hiding desktop icons...' -ForegroundColor DarkRed
    & (Join-Path $Root 'toggle-desktop-icons.ps1')
}

# --- State protocol again, now with the hash of the new shortcut --------------
if ($PSCmdlet.ShouldProcess($StatePath, 'Update the state protocol')) {
    [System.IO.File]::WriteAllText($StatePath, (($stateData | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
}

if ($WhatIfPreference) { Write-Host 'WhatIf: nothing was changed.' -ForegroundColor Green }
else { Write-Host 'Requiem applied.' -ForegroundColor Green }
