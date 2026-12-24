# ==============================================================================
# Revert tests against a fake folder tree (no real Rainmeter, registry,
# Explorer or process changes). Run with:
#   powershell -NoProfile -File .\tests\Test-Revert.ps1
# Exit code 0 = all scenarios passed:
#   1. Normal case: apply, then revert restores the prior state.
#   2. Second revert run: reports "already reverted", changes nothing.
#   3. User-modified skin/prompt: left unchanged and reported.
#   4. Missing backup: clear error, nothing is changed.
#   5. Legacy install without state protocol: marker/hash based revert.
#   6. Upgrade from 1.1.0: revert returns to the state before the first install.
# ==============================================================================
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $Root 'palette.ps1')
$Exe = (Get-Process -Id $PID).Path
$failures = New-Object System.Collections.Generic.List[string]
$TestBase = Join-Path $Root ('.test-tmp\revert-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))

function Assert-True([bool]$Condition, [string]$Message) {
    if ($Condition) { Write-Host "PASS $Message" -ForegroundColor Green }
    else { $failures.Add($Message); Write-Host "FAIL $Message" -ForegroundColor Red }
}

function Invoke-Script([string]$ScriptName, [string[]]$ArgList) {
    # A native non-zero exit (expected in the "missing backup" case) must not
    # abort the test as NativeCommandError: keep stderr capturable, then
    # evaluate $LASTEXITCODE and the output in the caller as usual.
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandErrorActionPreference = $false
    $PSNativeCommandUseErrorActionPreference = $false
    $out = @()
    $exitCode = $null
    try {
        $out = @(& $Exe -NoProfile -File (Join-Path $Root $ScriptName) @ArgList 2>&1)
        $exitCode = $LASTEXITCODE
    } catch {
        $exitCode = $LASTEXITCODE
        if ($null -eq $exitCode -or $exitCode -eq 0) { throw }
        $out += $_.Exception.Message
    }
    $outputText = (@($out) | ForEach-Object {
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { [string]$_ }
    }) -join "`n"
    return [pscustomobject]@{ ExitCode = $exitCode; Output = $outputText }
}

function New-FakeTree([string]$Name) {
    $dir = Join-Path $TestBase $Name
    $rmDir = Join-Path $dir 'appdata\Rainmeter'
    $skinRoot = Join-Path $dir 'skins'
    $skinDir = Join-Path $skinRoot 'Requiem'
    $startup = Join-Path $dir 'startup'
    New-Item -ItemType Directory -Force $rmDir, $skinDir, $startup | Out-Null

    $rmExe = Join-Path $dir 'Rainmeter.exe'
    [System.IO.File]::WriteAllText($rmExe, '')

    $rmIni = Join-Path $rmDir 'Rainmeter.ini'
    $origRmText = "[Rainmeter]`r`nSkinPath=$skinRoot`r`n`r`n[Other]`r`nActive=1`r`n"
    [System.IO.File]::WriteAllText($rmIni, $origRmText, [System.Text.Encoding]::Unicode)

    $skinFile = Join-Path $skinDir 'Requiem.ini'
    $origSkinText = "user skin before Requiem`r`n"
    [System.IO.File]::WriteAllText($skinFile, $origSkinText, [System.Text.Encoding]::Unicode)

    return [pscustomobject]@{
        Dir           = $dir
        RmDir         = $rmDir
        RmIni         = $rmIni
        OrigRmText    = $origRmText
        SkinRoot      = $skinRoot
        SkinFile      = $skinFile
        OrigSkinText  = $origSkinText
        Startup       = $startup
        Lnk           = (Join-Path $startup 'Rainmeter.lnk')
        StatePath     = (Join-Path $rmDir 'requiem-state.json')
        PromptPath    = (Join-Path $rmDir 'requiem-prompt.ps1')
        TerminalPath  = (Join-Path $rmDir 'blackwell-requiem.json')
        WindhawkPath  = (Join-Path $rmDir 'taskbar-styler-requiem.yaml')
        RmExe         = $rmExe
    }
}

function Invoke-ApplyTree($Tree, [string]$AccentName) {
    $scriptArgs = @('-RainmeterIniPath', $Tree.RmIni, '-SkinRootPath', $Tree.SkinRoot, '-StartupPath', $Tree.Startup,
              '-StatePath', $Tree.StatePath, '-PromptPath', $Tree.PromptPath, '-TerminalPath', $Tree.TerminalPath,
              '-WindhawkPath', $Tree.WindhawkPath, '-RainmeterExePath', $Tree.RmExe,
              '-SkipRainmeterProcess', '-SkipExplorer')
    if ($AccentName) { $scriptArgs += @('-Accent', $AccentName) }
    return Invoke-Script 'apply.ps1' $scriptArgs
}

function Invoke-RevertTree($Tree) {
    $scriptArgs = @('-RainmeterIniPath', $Tree.RmIni, '-SkinRootPath', $Tree.SkinRoot, '-StartupPath', $Tree.Startup,
              '-StatePath', $Tree.StatePath, '-SkipRainmeterProcess', '-SkipExplorer')
    return Invoke-Script 'revert.ps1' $scriptArgs
}

function Get-TextHash([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

try {
    # --- 1+2. Normal case and second run ---------------------------------------
    $t = New-FakeTree 'normal'
    $r = Invoke-ApplyTree $t $null
    Assert-True ($r.ExitCode -eq 0) "normal: apply exit 0 ($($r.Output))"
    Assert-True ((Get-TextHash $t.SkinFile) -eq (Get-RequiemHash (Get-RequiemSkinText 'Ember') ([System.Text.Encoding]::Unicode))) 'normal: deployed skin is the generated Ember skin'
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni) -match '\[Requiem\]')) 'normal: Rainmeter.ini gained the Requiem layout'
    Assert-True (@(Get-ChildItem "$($t.RmIni).requiem-*.bak" -ErrorAction SilentlyContinue).Count -ge 1) 'normal: Rainmeter.ini backup written'
    Assert-True (Test-Path $t.StatePath) 'normal: state protocol written'
    $st = Get-Content -Raw -Encoding UTF8 $t.StatePath | ConvertFrom-Json
    Assert-True ($st.SkinExistedBefore -eq $true -and $st.SkinBackup) 'normal: state records prior skin and its backup'
    Assert-True (Test-Path $t.Lnk) 'normal: autostart shortcut created'
    Assert-True (Test-Path $t.PromptPath) 'normal: generated prompt written'
    Assert-True (Test-Path $t.TerminalPath) 'normal: generated Terminal scheme written'

    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -eq 0) "normal: revert exit 0 ($($r.Output))"
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $t.OrigRmText) 'normal: Rainmeter.ini restored byte-for-byte'
    Assert-True (([System.IO.File]::ReadAllText($t.SkinFile)) -eq $t.OrigSkinText) 'normal: prior skin restored'
    Assert-True (-not (Test-Path $t.Lnk)) 'normal: autostart shortcut removed'
    Assert-True (-not (Test-Path $t.PromptPath)) 'normal: generated prompt removed'
    Assert-True (-not (Test-Path $t.TerminalPath)) 'normal: generated Terminal file removed'
    Assert-True (@(Get-ChildItem "$($t.RmIni).requiem-prerevert-*.bak" -ErrorAction SilentlyContinue).Count -ge 1) 'normal: safety copy written before restore'

    Assert-True (@(Get-ChildItem $t.Startup -Force).Count -eq 0) 'normal: nothing left in the Startup folder (Windows opens every file there)'
    Assert-True (@(Get-ChildItem (Split-Path $t.SkinFile) -Force).Count -eq 1) 'normal: skin folder holds only the restored skin'

    $before = @{}
    foreach ($p in $t.RmIni, $t.SkinFile, $t.StatePath) { $before[$p] = Get-TextHash $p }
    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -eq 0) "second run: revert exit 0 ($($r.Output))"
    Assert-True ($r.Output -match 'already reverted') 'second run: reports already reverted'
    $unchanged = $true
    foreach ($p in $before.Keys) { if ((Get-TextHash $p) -ne $before[$p]) { $unchanged = $false } }
    Assert-True $unchanged 'second run: nothing changed'

    # --- 3. User-modified files --------------------------------------------------
    $t = New-FakeTree 'modified'
    $r = Invoke-ApplyTree $t $null
    Assert-True ($r.ExitCode -eq 0) "modified: apply exit 0 ($($r.Output))"
    $userSkin = ([System.IO.File]::ReadAllText($t.SkinFile)) + "user edit`r`n"
    [System.IO.File]::WriteAllText($t.SkinFile, $userSkin, [System.Text.Encoding]::Unicode)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $userPrompt = ([System.IO.File]::ReadAllText($t.PromptPath)) + "# user edit`n"
    [System.IO.File]::WriteAllText($t.PromptPath, $userPrompt, $utf8NoBom)

    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -eq 0) "modified: revert exit 0 ($($r.Output))"
    Assert-True ($r.Output -match 'SKIPPED') 'modified: skipped files are reported'
    Assert-True (([System.IO.File]::ReadAllText($t.SkinFile)) -eq $userSkin) 'modified: user skin left unchanged'
    Assert-True (([System.IO.File]::ReadAllText($t.PromptPath)) -eq $userPrompt) 'modified: user prompt left unchanged'
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $t.OrigRmText) 'modified: Rainmeter.ini still restored'
    Assert-True (-not (Test-Path $t.Lnk)) 'modified: unchanged autostart shortcut still removed'

    # --- 4. Missing backup ---------------------------------------------------------
    $t = New-FakeTree 'missing'
    $r = Invoke-ApplyTree $t $null
    Assert-True ($r.ExitCode -eq 0) "missing: apply exit 0 ($($r.Output))"
    $st = Get-Content -Raw -Encoding UTF8 $t.StatePath | ConvertFrom-Json
    Remove-Item (Join-Path $t.RmDir $st.RainmeterIniBackup) -Force
    $deployedSkin = [System.IO.File]::ReadAllText($t.SkinFile)

    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -ne 0) 'missing: revert fails when the backup is gone'
    Assert-True ($r.Output -match 'missing') 'missing: error names the missing backup'
    Assert-True (([System.IO.File]::ReadAllText($t.SkinFile)) -eq $deployedSkin) 'missing: deployed skin untouched (nothing deleted)'
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -match '\[Requiem\]') 'missing: Rainmeter.ini untouched'
    Assert-True (Test-Path $t.Lnk) 'missing: autostart shortcut untouched'

    # --- 5. Legacy install without state protocol ----------------------------------
    $t = New-FakeTree 'legacy'
    $legacyIni = "[Rainmeter]`r`nSkinPath=$($t.SkinRoot)`r`n`r`n[Requiem]`r`nActive=1`r`n"
    [System.IO.File]::WriteAllText($t.RmIni, $legacyIni, [System.Text.Encoding]::Unicode)
    [System.IO.File]::WriteAllText("$($t.RmIni).requiem-20200101_000000.bak", $t.OrigRmText, [System.Text.Encoding]::Unicode)
    [System.IO.File]::WriteAllText($t.SkinFile, (Get-RequiemSkinText 'Ember'), [System.Text.Encoding]::Unicode)
    $legacySkin = "legacy skin before Requiem`r`n"
    [System.IO.File]::WriteAllText((Join-Path $t.RmDir 'Requiem.ini.requiem-20200101_000000.bak'), $legacySkin, [System.Text.Encoding]::Unicode)
    Remove-Item $t.StatePath -Force -ErrorAction SilentlyContinue

    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -eq 0) "legacy: revert exit 0 ($($r.Output))"
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $t.OrigRmText) 'legacy: Rainmeter.ini restored from oldest backup'
    Assert-True (([System.IO.File]::ReadAllText($t.SkinFile)) -eq $legacySkin) 'legacy: prior skin restored from backup'

    $laterIni = $t.OrigRmText + "; changed later`r`n"
    [System.IO.File]::WriteAllText($t.RmIni, $laterIni, [System.Text.Encoding]::Unicode)
    $r = Invoke-RevertTree $t
    Assert-True ($r.ExitCode -eq 0 -and $r.Output -match 'Nothing to do') "legacy second run: reports nothing to do ($($r.Output))"
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $laterIni) 'legacy second run: later Rainmeter.ini changes kept'

    # --- Unreadable protocol: apply stops before changing anything ---------------------
    $t = New-FakeTree 'broken-state'
    [System.IO.File]::WriteAllText($t.StatePath, '{ broken')
    $r = Invoke-ApplyTree $t $null
    Assert-True ($r.ExitCode -ne 0 -and $r.Output -match 'unreadable') 'broken state: apply stops with a clear error'
    Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $t.OrigRmText -and ([System.IO.File]::ReadAllText($t.SkinFile)) -eq $t.OrigSkinText) 'broken state: nothing changed'

    # --- 6. Upgrade from 1.1.0 (no protocol, older comment, Version and Author lines) -------------
    $oldSkin = (Get-RequiemSkinText 'Ember') -replace '(?m)^Version=[^\r\n]*', 'Version=1.1.0' -replace '(?m)^Author=[^\r\n]*', 'Author=Someone' -replace 'requiem-desktop\.jpg', 'old-name.jpg'
    foreach ($case in 'revert only', 'apply then revert') {
        $t = New-FakeTree ('upgrade-' + ($case -replace ' ', '-'))
        [System.IO.File]::WriteAllText($t.RmIni, $legacyIni, [System.Text.Encoding]::Unicode)
        [System.IO.File]::WriteAllText("$($t.RmIni).requiem-20200101_000000.bak", $t.OrigRmText, [System.Text.Encoding]::Unicode)
        [System.IO.File]::WriteAllText($t.SkinFile, $oldSkin, [System.Text.Encoding]::Unicode)
        if ($case -eq 'apply then revert') {
            $r = Invoke-ApplyTree $t 'Nocturne'
            Assert-True ($r.ExitCode -eq 0) "upgrade ($case): apply exit 0 ($($r.Output))"
        }
        $r = Invoke-RevertTree $t
        Assert-True ($r.ExitCode -eq 0) "upgrade ($case): revert exit 0 ($($r.Output))"
        Assert-True (([System.IO.File]::ReadAllText($t.RmIni)) -eq $t.OrigRmText) "upgrade ($case): Rainmeter.ini as before the first install"
        Assert-True (-not (Test-Path (Split-Path $t.SkinFile))) "upgrade ($case): skin and its empty folder removed"
    }
} finally {
    if (Test-Path $TestBase) { Remove-Item $TestBase -Recurse -Force -ErrorAction SilentlyContinue }
    $parent = Split-Path $TestBase -Parent
    if ((Test-Path $parent) -and -not (Get-ChildItem $parent -Force -ErrorAction SilentlyContinue)) { Remove-Item $parent -Force -ErrorAction SilentlyContinue }
}

if ($failures.Count) {
    $failures | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }
    exit 1
}
Write-Host 'all revert checks passed' -ForegroundColor Green
exit 0
