# ==============================================================================
# Accent variant checks (read-only except for one apply/revert run against a
# fake folder tree). Run with:
#   powershell -NoProfile -File .\tests\Test-Variants.ps1
# Exit code 0 = all checks passed:
#   1. Every variant keeps text contrast >= 4.5:1 against its background
#      (the legacy Ember hot accent is large clock text and is checked
#      against the large-text level of 3:1 instead - it is byte-identical
#      to the original palette by design).
#   2. Generated Rainmeter skin, prompt, Terminal scheme and Windhawk file
#      carry the chosen accent consistently.
#   3. Ember (the default, no -Accent) generates byte-identical output to
#      the checked-in source files.
#   4. apply.ps1 -Accent Nocturne deploys that variant end to end.
# ==============================================================================
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
. (Join-Path $Root 'palette.ps1')
$Exe = (Get-Process -Id $PID).Path
$failures = New-Object System.Collections.Generic.List[string]
$TestBase = Join-Path $Root ('.test-tmp\variants-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))

function Assert-True([bool]$Condition, [string]$Message) {
    if ($Condition) { Write-Host "PASS $Message" -ForegroundColor Green }
    else { $failures.Add($Message); Write-Host "FAIL $Message" -ForegroundColor Red }
}

try {
    $names = Get-RequiemAccentNames
    Assert-True (($names -contains 'Ember') -and ($names -contains 'Aurelia') -and ($names -contains 'Nocturne')) 'palette defines Ember, Aurelia and Nocturne'
    Assert-True ($names[0] -eq 'Ember') 'Ember is the first (default) accent'

    $bogusThrows = $false
    try { Get-RequiemAccent 'Bogus' | Out-Null } catch { $bogusThrows = $true }
    Assert-True $bogusThrows 'unknown accent name is rejected'

    # --- 1. Contrast ------------------------------------------------------------
    foreach ($name in $names) {
        $a = Get-RequiemAccent $name
        foreach ($role in 'Text', 'Foreground', 'Silver', 'Dim', 'Fail') {
            $ratio = Get-RequiemContrast $a.$role $a.Background
            Assert-True ($ratio -ge 4.5) ("contrast {0} {1} vs background = {2:N2} (>= 4.5)" -f $name, $role, $ratio)
        }
        $textVsSurface = Get-RequiemContrast $a.Text $a.Surface
        Assert-True ($textVsSurface -ge 4.5) ("contrast {0} Text vs surface = {1:N2} (>= 4.5)" -f $name, $textVsSurface)
        $hotRatio = Get-RequiemContrast $a.AccentHot $a.Background
        if ($name -eq 'Ember') {
            Assert-True ($hotRatio -ge 3.0) ("contrast Ember AccentHot (large text, legacy value) = {0:N2} (>= 3.0)" -f $hotRatio)
        } else {
            Assert-True ($hotRatio -ge 4.5) ("contrast {0} AccentHot vs background = {1:N2} (>= 4.5)" -f $name, $hotRatio)
        }
    }

    # --- 2. Consistent generation --------------------------------------------------
    foreach ($name in $names) {
        $a = Get-RequiemAccent $name
        $skin = Get-RequiemSkinText $name
        Assert-True ($skin.Contains('ColorEmber=' + (ConvertTo-RgbTriplet $a.AccentHot) + ',255')) "$name`: skin uses the accent hot color"
        Assert-True ($skin.Contains('ColorText=' + (ConvertTo-RgbTriplet $a.Text) + ',255')) "$name`: skin uses the variant text color"
        Assert-True ($skin.Contains((ConvertTo-RgbTriplet $a.AccentHot) + ',170')) "$name`: skin glow shadow uses the accent hot color"

        $prompt = Get-RequiemPromptText $name
        Assert-True ($prompt.Contains('RqColor ' + (ConvertTo-RgbSpaced $a.AccentHot))) "$name`: prompt cross/arrow uses the accent hot color"
        Assert-True ($prompt.Contains('RqColor ' + (ConvertTo-RgbSpaced $a.Fail))) "$name`: prompt failure color matches the palette"

        $term = Get-RequiemTerminalText $name | ConvertFrom-Json
        Assert-True ($term.scheme.red -eq $a.AccentHot) "$name`: Terminal red slot is the accent hot color"
        Assert-True ($term.scheme.cursorColor -eq $a.AccentHot) "$name`: Terminal cursor is the accent hot color"
        Assert-True ($term.scheme.brightRed -eq $a.Fail) "$name`: Terminal bright red is the palette fail color"
        Assert-True ($term.scheme.background -eq $a.Background) "$name`: Terminal background matches the palette"
        Assert-True ($term.scheme.foreground -eq $a.Foreground) "$name`: Terminal foreground matches the palette"

        Assert-True ((Get-RequiemWindhawkText $name).Contains('Color="' + $a.AccentMid + '"')) "$name`: Windhawk edge uses the accent mid color"
    }

    # Aurelia and Nocturne must actually differ from Ember in the skin.
    Assert-True ((Get-RequiemSkinText 'Aurelia') -cne (Get-RequiemSkinText 'Ember')) 'Aurelia skin differs from Ember skin'
    Assert-True ((Get-RequiemSkinText 'Nocturne') -cne (Get-RequiemSkinText 'Ember')) 'Nocturne skin differs from Ember skin'

    # --- 3. Ember byte-identical to the checked-in sources --------------------------
    $utf8 = [System.Text.Encoding]::UTF8
    $skinSrc = [System.IO.File]::ReadAllText((Join-Path $Root 'rainmeter\Requiem\Requiem.ini'), $utf8)
    Assert-True ((Get-RequiemSkinText 'Ember') -ceq $skinSrc) 'default: generated skin text equals the source skin text'
    $todayBytes = [byte[]]([System.Text.Encoding]::Unicode.GetPreamble() + [System.Text.Encoding]::Unicode.GetBytes($skinSrc))
    Assert-True ((Get-RequiemHash (Get-RequiemSkinText 'Ember') ([System.Text.Encoding]::Unicode)) -eq (([BitConverter]::ToString(([System.Security.Cryptography.SHA256]::Create()).ComputeHash($todayBytes)) -replace '-', '').ToLowerInvariant())) 'default: deployed skin bytes equal UTF-16 LE of the source (today''s output)'

    $promptSrc = [System.IO.File]::ReadAllText((Join-Path $Root 'powershell\requiem-prompt.ps1'), $utf8)
    Assert-True ((Get-RequiemPromptText 'Ember') -ceq $promptSrc) 'default: generated prompt equals the source prompt'
    $termSrc = [System.IO.File]::ReadAllText((Join-Path $Root 'terminal\blackwell-requiem.json'), $utf8)
    Assert-True ((Get-RequiemTerminalText 'Ember') -ceq $termSrc) 'default: generated Terminal file equals the source file'
    $windhawkSrc = [System.IO.File]::ReadAllText((Join-Path $Root 'windhawk\taskbar-styler-requiem.yaml'), $utf8)
    Assert-True ((Get-RequiemWindhawkText 'Ember') -ceq $windhawkSrc) 'default: generated Windhawk file equals the source file'

    # --- 4. End-to-end apply with -Accent Nocturne -----------------------------------
    $dir = Join-Path $TestBase 'e2e'
    $rmDir = Join-Path $dir 'appdata\Rainmeter'
    $skinRoot = Join-Path $dir 'skins'
    New-Item -ItemType Directory -Force $rmDir, (Join-Path $skinRoot 'Requiem'), (Join-Path $dir 'startup') | Out-Null
    $rmExe = Join-Path $dir 'Rainmeter.exe'
    [System.IO.File]::WriteAllText($rmExe, '')
    $rmIni = Join-Path $rmDir 'Rainmeter.ini'
    [System.IO.File]::WriteAllText($rmIni, "[Rainmeter]`r`nSkinPath=$skinRoot`r`n", [System.Text.Encoding]::Unicode)
    $skinFile = Join-Path $skinRoot 'Requiem\Requiem.ini'

    $applyArgs = @('-RainmeterIniPath', $rmIni, '-SkinRootPath', $skinRoot, '-StartupPath', (Join-Path $dir 'startup'),
                   '-StatePath', (Join-Path $rmDir 'requiem-state.json'), '-PromptPath', (Join-Path $rmDir 'requiem-prompt.ps1'),
                   '-TerminalPath', (Join-Path $rmDir 'blackwell-requiem.json'), '-WindhawkPath', (Join-Path $rmDir 'taskbar-styler-requiem.yaml'),
                   '-RainmeterExePath', $rmExe, '-SkipRainmeterProcess', '-SkipExplorer', '-Accent', 'Nocturne')
    $out = @(& $Exe -NoProfile -File (Join-Path $Root 'apply.ps1') @applyArgs 2>&1)
    Assert-True ($LASTEXITCODE -eq 0) "e2e: apply -Accent Nocturne exit 0 ($($out -join ' '))"
    $nocturne = Get-RequiemAccent 'Nocturne'
    Assert-True (([System.IO.File]::ReadAllText($skinFile)).Contains('ColorEmber=' + (ConvertTo-RgbTriplet $nocturne.AccentHot) + ',255')) 'e2e: deployed skin carries the Nocturne accent'
    Assert-True (([System.IO.File]::ReadAllText((Join-Path $rmDir 'requiem-prompt.ps1'))).Contains('RqColor ' + (ConvertTo-RgbSpaced $nocturne.AccentHot))) 'e2e: generated prompt carries the Nocturne accent'
    $termE2e = [System.IO.File]::ReadAllText((Join-Path $rmDir 'blackwell-requiem.json')) | ConvertFrom-Json
    Assert-True ($termE2e.scheme.red -eq $nocturne.AccentHot) 'e2e: generated Terminal scheme carries the Nocturne accent'
    $stateE2e = Get-Content -Raw -Encoding UTF8 (Join-Path $rmDir 'requiem-state.json') | ConvertFrom-Json
    Assert-True ($stateE2e.Accent -eq 'Nocturne') 'e2e: state protocol records the chosen accent'
} finally {
    if (Test-Path $TestBase) { Remove-Item $TestBase -Recurse -Force -ErrorAction SilentlyContinue }
    $parent = Split-Path $TestBase -Parent
    if ((Test-Path $parent) -and -not (Get-ChildItem $parent -Force -ErrorAction SilentlyContinue)) { Remove-Item $parent -Force -ErrorAction SilentlyContinue }
}

if ($failures.Count) {
    $failures | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }
    exit 1
}
Write-Host 'all variant checks passed' -ForegroundColor Green
exit 0
