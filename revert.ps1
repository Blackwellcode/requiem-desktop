# ==============================================================================
# Requiem - undo what apply.ps1 set up.
#
# Takes the Requiem layout out of Rainmeter.ini and loads the skins again that
# apply.ps1 unloaded; skins and positions set up since then stay. Restores a
# previously replaced Requiem.ini from its backup (protocol:
# requiem-state.json next to Rainmeter.ini),
# removes the deployed skin, the generated prompt/Terminal/Windhawk files
# and the autostart shortcut apply.ps1 created, and shows the desktop icons
# again. Rainmeter is stopped while Rainmeter.ini is edited (it rewrites the
# file on exit) and is not restarted; start it from the Start menu afterwards.
#
# Safety rules:
#   - Only files proven to come from Requiem are touched: the deployed skin
#     must match a generated variant (palette.ps1; comment, Version and
#     Author lines are ignored, so earlier releases count) or the hash recorded in the
#     state protocol, generated files must match their
#     recorded hash, and the autostart shortcut must match its recorded hash
#     (legacy installs without a protocol: it must start Rainmeter.exe and
#     must have been created together with the first backup).
#   - Files changed by the user after apply keep their content and are
#     reported as skipped.
#   - Before every overwrite or removal a safety copy (*.requiem-prerevert-*.bak)
#     of the current file is written to the Rainmeter settings folder.
#   - If a backup recorded in the state protocol is missing, the script
#     reports it and changes nothing.
#   - Installs without a state protocol (apply.ps1 before 1.2.0) are handled
#     by marker and hash checks plus the oldest *.requiem-*.bak files; the
#     script reports what it cannot prove instead of deleting it.
#   - Running revert.ps1 twice is safe: the second run reports that the
#     revert already happened and changes nothing. If you decline steps with
#     -Confirm, the revert stays open and a later run undoes the rest.
#
#   -SkipExplorer          Do not show the desktop icons again.
#   -SkipRainmeterProcess  Do not stop Rainmeter (tests / headless use).
#   -WhatIf                Show what would change without changing anything.
#   -Confirm               Ask before each change.
#
# Test overrides (same names as apply.ps1): -RainmeterIniPath, -SkinRootPath,
# -StartupPath, -StatePath.
# ==============================================================================
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$RainmeterIniPath,
    [string]$SkinRootPath,
    [string]$StartupPath,
    [string]$StatePath,
    [switch]$SkipExplorer,
    [switch]$SkipRainmeterProcess
)
$ErrorActionPreference = 'Stop'

$Root = $PSScriptRoot
$RmIni = if ($RainmeterIniPath) { $RainmeterIniPath } else { Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini' }
. (Join-Path $Root 'palette.ps1')
. (Join-Path $Root 'rainmeter-ini.ps1')
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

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

$script:declined = $false
function Set-Declined {
    # Only reached when ShouldProcess said no; returns $false so the step is skipped.
    $script:declined = $true
    return $false
}

function Show-ManualSteps {
    Write-Host ''
    Write-Host 'Still to reset by hand:' -ForegroundColor DarkRed
    Write-Host '  - Rainmeter: start it from the Start menu if you want it back; your restored layout then loads.'
    Write-Host '  - Dock: Windhawk > Windows 11 Taskbar Styler > Disable, or paste your previous styler settings back.'
    Write-Host '  - Terminal: in settings.json remove the Blackwell Requiem scheme and theme and the profileDefaults entries you merged (or restore your copy).'
    Write-Host '  - Prompt: delete the requiem-prompt.ps1 line from $PROFILE.'
    Write-Host '  - Accent color: Settings > Personalization > Colors. Wallpaper: Settings > Personalization > Background.'
    Write-Host '  - Script policy: Set-ExecutionPolicy -Scope CurrentUser <previous value> if you changed it for this theme.'
    Write-Host '  - Backups: delete the *.requiem-*.bak and *.requiem-prerevert-*.bak files yourself once everything looks right.'
}

# --- Preflight (read-only) ------------------------------------------------------
$RmDir = Split-Path $RmIni
if (-not $StatePath) { $StatePath = Join-Path $RmDir 'requiem-state.json' }

$state = $null
if (Test-Path $StatePath) {
    try { $state = Get-Content -Raw -Encoding UTF8 $StatePath | ConvertFrom-Json }
    catch { throw "State protocol is unreadable: $StatePath ($($_.Exception.Message)). Nothing was changed. Fix or remove the file only if no Requiem protocol is needed." }
}
if ($state -and (Get-StateValue $state 'RevertedUtc' $null)) {
    Write-Host "Requiem was already reverted at $($state.RevertedUtc) (see $StatePath). Nothing to do." -ForegroundColor DarkGray
    Show-ManualSteps
    return
}

$hasRequiemLayout = $false
$skinPathFromIni = $null
if (Test-Path $RmIni) {
    foreach ($line in (Get-Content $RmIni -Encoding Unicode)) {
        if ($line -match '^\[Requiem\]') { $hasRequiemLayout = $true }
        if (-not $skinPathFromIni -and $line -match '^SkinPath=(.+)$') { $skinPathFromIni = ($Matches[1]).TrimEnd('\') }
    }
}

if ($SkinRootPath) { $SkinRoot = $SkinRootPath.TrimEnd('\') }
elseif ($state -and (Get-StateValue $state 'SkinRoot' $null)) { $SkinRoot = $state.SkinRoot }
elseif ($skinPathFromIni) { $SkinRoot = $skinPathFromIni }
else { $SkinRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins' }

$skinFile = if ($state -and (Get-StateValue $state 'SkinFile' $null)) { $state.SkinFile } else { Join-Path (Join-Path $SkinRoot 'Requiem') 'Requiem.ini' }
$skinDir = Split-Path $skinFile

$missingBackups = New-Object System.Collections.Generic.List[string]
$rmBackupPath = $null
$rmBackupRecorded = Get-StateValue $state 'RainmeterIniBackup' $null
if ($rmBackupRecorded) {
    $rmBackupPath = Join-Path $RmDir $rmBackupRecorded
    if (-not (Test-Path $rmBackupPath)) { $missingBackups.Add("Rainmeter.ini backup missing: $rmBackupPath") }
} else {
    $oldest = Get-ChildItem "$RmIni.requiem-[0-9]*.bak" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
    if ($oldest) { $rmBackupPath = $oldest.FullName }
    elseif ($hasRequiemLayout) { $missingBackups.Add("No Rainmeter.ini backup found next to $RmIni (expected $RmIni.requiem-*.bak)") }
}

$skinBackupPath = $null
$skinBackupRecorded = Get-StateValue $state 'SkinBackup' $null
if ($skinBackupRecorded) {
    $skinBackupPath = Join-Path $RmDir $skinBackupRecorded
    if (-not (Test-Path $skinBackupPath)) { $missingBackups.Add("Skin backup missing: $skinBackupPath") }
} elseif (-not $state) {
    $oldestSkin = Get-ChildItem (Join-Path $RmDir 'Requiem.ini.requiem-[0-9]*.bak') -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
    if ($oldestSkin) { $skinBackupPath = $oldestSkin.FullName }
}

$skinExists = Test-Path $skinFile
$skinHashNow = if ($skinExists) { Get-RequiemFileHash $skinFile } else { $null }
$skinProven = $skinExists -and $skinHashNow -and (((Get-StateValue $state 'DeployedSkinHash' $null) -eq $skinHashNow) -or (Test-RequiemSkinText ([System.IO.File]::ReadAllText($skinFile))))
$skinIsBackup = [bool]($skinExists -and $skinBackupPath -and (Test-Path $skinBackupPath) -and ((Get-RequiemFileHash $skinBackupPath) -eq $skinHashNow))
$skinUserModified = $skinExists -and $skinHashNow -and (-not $skinProven) -and (-not $skinIsBackup)
$skinAction = 'none'
$skinNeedsRestore = $false
if ($skinProven -or ($state -and $skinIsBackup)) {
    if ($skinBackupPath -and (Test-Path $skinBackupPath)) {
        $skinAction = 'restore'
        $skinBackupHash = Get-RequiemFileHash $skinBackupPath
        $skinNeedsRestore = ($null -ne $skinBackupHash -and ($skinBackupHash -ne $skinHashNow))
    } elseif ($state -and [bool](Get-StateValue $state 'SkinExistedBefore' $false)) {
        $skinAction = 'keep'
    } else {
        $skinAction = 'remove'
    }
}

$artifacts = @()
if ($state) {
    if ((Get-StateValue $state 'PromptPath' $null))   { $artifacts += [pscustomobject]@{ Label = 'prompt';   Path = $state.PromptPath;   Hash = (Get-StateValue $state 'PromptHash' $null) } }
    if ((Get-StateValue $state 'TerminalPath' $null)) { $artifacts += [pscustomobject]@{ Label = 'Terminal'; Path = $state.TerminalPath; Hash = (Get-StateValue $state 'TerminalHash' $null) } }
    if ((Get-StateValue $state 'WindhawkPath' $null)) { $artifacts += [pscustomobject]@{ Label = 'Windhawk'; Path = $state.WindhawkPath; Hash = (Get-StateValue $state 'WindhawkHash' $null) } }
}

$autostartPathResolved = if ($StartupPath) { Join-Path $StartupPath 'Rainmeter.lnk' } elseif ($state -and (Get-StateValue $state 'AutostartPath' $null)) { $state.AutostartPath } else { Join-Path ([Environment]::GetFolderPath('Startup')) 'Rainmeter.lnk' }
$autostartExists = Test-Path $autostartPathResolved
$autostartExistedBefore = [bool](Get-StateValue $state 'AutostartExistedBefore' $false)
$autostartProven = $false
$autostartUserModified = $false
$autostartHashUnreadable = $false
if ($autostartExists -and -not $autostartExistedBefore) {
    $recordedHash = Get-StateValue $state 'AutostartHash' $null
    if ($recordedHash) {
        $autostartHashNow = Get-RequiemFileHash $autostartPathResolved
        if ($null -eq $autostartHashNow) { $autostartHashUnreadable = $true }
        else { $autostartProven = ($autostartHashNow -eq $recordedHash.ToLowerInvariant()) }
    } elseif ($state) {
        # apply.ps1 was interrupted while creating the shortcut: none existed before, so the target decides.
        $autostartProven = [bool](Get-StateValue $state 'AutostartPlanned' $false) -and (Test-RainmeterShortcut $autostartPathResolved)
    } else {
        $autostartProven = Test-LegacyAutostart $autostartPathResolved $rmBackupPath
    }
    if (-not $autostartProven -and -not $autostartHashUnreadable) { $autostartUserModified = $true }
}

$iniNeedsRestore = $false
$iniIsOriginal = $true
$revertedLines = @()
if ($rmBackupPath -and (Test-Path $rmBackupPath)) {
    if (-not (Test-Path $RmIni)) { $iniNeedsRestore = $true }
    else {
        $currentLines = @(Get-Content $RmIni -Encoding Unicode)
        $backupLines = @(Get-Content $rmBackupPath -Encoding Unicode)
        if ($state) {
            $unloaded = [ordered]@{}
            foreach ($entry in @(Get-StateValue $state 'UnloadedSkins' @())) { if ($entry) { $unloaded[[string]$entry.Section] = [string]$entry.Active } }
        } else {
            $unloaded = Get-RainmeterActiveSkin $backupLines
        }
        $revertedLines = Get-RevertedRainmeterLine $currentLines $backupLines $unloaded
        $iniNeedsRestore = (($revertedLines -join "`n") -cne (($currentLines -join "`n").TrimEnd("`n")))
        # Nothing else changed since apply.ps1: put the original file back byte for byte.
        $iniIsOriginal = (($revertedLines -join "`n") -ceq (($backupLines -join "`n").TrimEnd("`n")))
    }
}
# Without protocol the layout is the only sign that Rainmeter.ini is still changed; a later run
# for steps declined earlier must not put old settings over newer ones.
if (-not $state -and -not $hasRequiemLayout -and (Test-Path $RmIni)) { $iniNeedsRestore = $false }
$showIcons = if ($state) { [bool](Get-StateValue $state 'DesktopIconsHidden' $true) } else { $true }

# Without protocol, layout and generated skin there is nothing to undo. Stop here, so a
# second run neither stops Rainmeter nor puts an old backup over newer settings.
if (-not $state -and -not $hasRequiemLayout -and ($skinAction -eq 'none') -and -not $autostartProven) {
    Write-Host 'No state protocol and no Requiem layout found (not installed, or already reverted). Nothing to do.' -ForegroundColor DarkGray
    Show-ManualSteps
    return
}

if ($missingBackups.Count -gt 0) {
    foreach ($m in $missingBackups) { Write-Host "ERROR: $m" -ForegroundColor Red }
    throw 'Required backup is missing. Nothing was changed; see the error(s) above.'
}

$NowStamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$prerevertIni = New-UniqueBackupPath "$RmIni.requiem-prerevert-$NowStamp.bak"
# Never next to the skin or the shortcut: Windows opens every file in the Startup folder at sign-in.
$prerevertSkin = New-UniqueBackupPath (Join-Path $RmDir "Requiem.ini.requiem-prerevert-$NowStamp.bak")

# --- Execute (every change inside ShouldProcess) --------------------------------
Write-Host 'Reverting Requiem...' -ForegroundColor DarkRed

if ($SkipExplorer -or -not $showIcons) {
    Write-Host '  -> desktop icons left as they are (-SkipExplorer or not hidden by apply.ps1)' -ForegroundColor DarkGray
} elseif ($PSCmdlet.ShouldProcess('Desktop icons', 'Show') -or (Set-Declined)) {
    & (Join-Path $Root 'toggle-desktop-icons.ps1') -Show
}

if ($SkipRainmeterProcess) {
    Write-Host '  -> Rainmeter process left alone (-SkipRainmeterProcess)' -ForegroundColor DarkGray
} elseif ($PSCmdlet.ShouldProcess('Rainmeter', 'Stop process') -or (Set-Declined)) {
    @(Get-Process Rainmeter -ErrorAction SilentlyContinue) | Stop-Process -Force -Confirm:$false
    Start-Sleep -Seconds 1
}

if ($iniNeedsRestore -and ($PSCmdlet.ShouldProcess($RmIni, 'Remove the Requiem layout and load the previous skins again') -or (Set-Declined))) {
    if (Test-Path $RmIni) {
        Copy-Item $RmIni $prerevertIni -Confirm:$false
        Write-Host "  -> safety copy of current Rainmeter.ini: $prerevertIni" -ForegroundColor DarkGray
    } else {
        New-Item -ItemType Directory -Force $RmDir -Confirm:$false | Out-Null
    }
    if ($iniIsOriginal) {
        Copy-Item $rmBackupPath $RmIni -Force -Confirm:$false
        Write-Host "  -> restored Rainmeter.ini from $(Split-Path $rmBackupPath -Leaf)"
    } else {
        [System.IO.File]::WriteAllLines($RmIni, [string[]]$revertedLines, [System.Text.Encoding]::Unicode)
        Write-Host '  -> Rainmeter.ini: Requiem layout removed, previous skins active again; your later changes were kept'
        Write-Host "     (the complete file from before apply.ps1 is $rmBackupPath)" -ForegroundColor DarkGray
    }
} elseif (-not $iniNeedsRestore) {
    Write-Host '  -> Rainmeter.ini: nothing to restore (already matches the backup, or no Requiem layout present)' -ForegroundColor DarkGray
}

if ($skinUserModified) {
    Write-Host "  -> SKIPPED skin $skinFile : content matches no generated Requiem skin (changed by user) - left unchanged" -ForegroundColor DarkYellow
} elseif ($skinAction -eq 'restore' -and $skinNeedsRestore -and ($PSCmdlet.ShouldProcess($skinFile, "Restore skin backup $(Split-Path $skinBackupPath -Leaf)") -or (Set-Declined))) {
    Copy-Item $skinFile $prerevertSkin -Confirm:$false
    Copy-Item $skinBackupPath $skinFile -Force -Confirm:$false
    Write-Host "  -> restored skin from $(Split-Path $skinBackupPath -Leaf) (safety copy: $prerevertSkin)"
} elseif ($skinAction -eq 'restore' -and -not $skinNeedsRestore) {
    Write-Host '  -> skin already matches its backup' -ForegroundColor DarkGray
} elseif ($skinAction -eq 'keep') {
    Write-Host '  -> skin existed before apply with identical content - left in place' -ForegroundColor DarkGray
} elseif ($skinAction -eq 'remove' -and ($PSCmdlet.ShouldProcess($skinFile, 'Remove generated skin file') -or (Set-Declined))) {
    Copy-Item $skinFile $prerevertSkin -Confirm:$false
    Remove-Item $skinFile -Confirm:$false
    Write-Host "  -> removed generated skin $skinFile (safety copy: $prerevertSkin)"
    if (-not (Get-ChildItem $skinDir -Force -ErrorAction SilentlyContinue)) {
        Remove-Item $skinDir -Confirm:$false
        Write-Host "  -> removed empty skin folder $skinDir"
    }
} elseif (-not $skinExists) {
    Write-Host '  -> skin: no deployed Requiem skin found' -ForegroundColor DarkGray
}

foreach ($art in $artifacts) {
    if (-not $art.Path -or -not (Test-Path $art.Path)) { continue }
    $artHashNow = Get-RequiemFileHash $art.Path
    if (-not $artHashNow) {
        Write-Host "  -> SKIPPED $($art.Label) file $($art.Path) : hash could not be read - left unchanged" -ForegroundColor DarkYellow
        continue
    }
    if ($art.Hash -and ($artHashNow -ne $art.Hash.ToLowerInvariant())) {
        Write-Host "  -> SKIPPED $($art.Label) file $($art.Path) : changed by user - left unchanged" -ForegroundColor DarkYellow
        continue
    }
    if ($PSCmdlet.ShouldProcess($art.Path, "Remove generated $($art.Label) file") -or (Set-Declined)) {
        $artSafety = New-UniqueBackupPath "$($art.Path).requiem-prerevert-$NowStamp.bak"
        Copy-Item $art.Path $artSafety -Confirm:$false
        Remove-Item $art.Path -Confirm:$false
        Write-Host "  -> removed generated $($art.Label) file (safety copy: $artSafety)"
    }
}

if ($autostartUserModified) {
    Write-Host "  -> SKIPPED autostart shortcut $autostartPathResolved : not proven to come from Requiem (changed by user) - left unchanged" -ForegroundColor DarkYellow
} elseif ($autostartHashUnreadable) {
    Write-Host "  -> autostart shortcut: hash unavailable - skipped" -ForegroundColor DarkGray
} elseif ($autostartExists -and $autostartExistedBefore) {
    Write-Host '  -> autostart shortcut existed before apply.ps1 - kept' -ForegroundColor DarkGray
} elseif ($autostartExists -and $autostartProven -and ($PSCmdlet.ShouldProcess($autostartPathResolved, 'Remove autostart shortcut') -or (Set-Declined))) {
    $lnkSafety = New-UniqueBackupPath (Join-Path $RmDir "Rainmeter.lnk.requiem-prerevert-$NowStamp.bak")
    Copy-Item $autostartPathResolved $lnkSafety -Confirm:$false
    Remove-Item $autostartPathResolved -Confirm:$false
    Write-Host "  -> removed autostart shortcut (safety copy: $lnkSafety)"
} elseif (-not $autostartExists) {
    Write-Host '  -> autostart shortcut: not present' -ForegroundColor DarkGray
}

if ($script:declined -and -not $WhatIfPreference) {
    # Not recorded as reverted: the protocol still holds the original state for the remaining steps.
    Write-Host '  -> some steps were declined; run revert.ps1 again to undo the rest' -ForegroundColor DarkYellow
    if (-not $state) { Write-Host '     (declined desktop icons: run toggle-desktop-icons.ps1 -Show)' -ForegroundColor DarkYellow }
} elseif ($state) {
    $state.RevertedUtc = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'
    if ($PSCmdlet.ShouldProcess($StatePath, 'Record revert in state protocol') -or (Set-Declined)) {
        [System.IO.File]::WriteAllText($StatePath, (($state | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)
    }
}

Show-ManualSteps
if ($WhatIfPreference) { Write-Host 'WhatIf: nothing was changed.' -ForegroundColor Green }
elseif ($script:declined) { Write-Host 'Requiem partly reverted.' -ForegroundColor DarkYellow }
else { Write-Host 'Requiem reverted.' -ForegroundColor Green }
