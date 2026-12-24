# ==============================================================================
# Requiem - helpers for Rainmeter.ini and the autostart shortcut, shared by
# apply.ps1 and revert.ps1. Defines functions only; dot-sourcing changes nothing.
# ==============================================================================

# Skins with a non-zero Active value: section name -> value. Skips [Rainmeter] and [Requiem].
function Get-RainmeterActiveSkin {
    param([AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines)
    $found = [ordered]@{}
    $section = ''
    foreach ($l in $Lines) {
        if ($l -match '^\[(.+)\]$') { $section = $Matches[1]; continue }
        if ($section -in '', 'Rainmeter', 'Requiem') { continue }
        if ($l -match '^Active=(-?\d+)\s*$' -and $Matches[1] -ne '0' -and -not $found.Contains($section)) { $found[$section] = $Matches[1] }
    }
    return $found
}

# Takes the current lines and undoes only what apply.ps1 changed: the [Requiem] section goes
# back to what it was (usually: gone), and skins that apply.ps1 unloaded get their old Active
# value. If the section of such a skin is gone, it comes back from the backup. Everything set
# up later stays. $Unloaded: section name -> value.
function Get-RevertedRainmeterLine {
    param(
        [AllowEmptyCollection()][AllowEmptyString()][string[]]$Current,
        [AllowEmptyCollection()][AllowEmptyString()][string[]]$Backup,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Unloaded
    )
    $out = New-Object System.Collections.Generic.List[string]
    $present = @{}
    $section = ''
    foreach ($l in $Current) {
        if ($l -match '^\[(.+)\]$') { $section = $Matches[1]; $present[$section] = $true }
        if ($section -eq 'Requiem') { continue }
        if ($l -match '^Active=0\s*$' -and $Unloaded.Contains($section)) { $out.Add("Active=$($Unloaded[$section])"); continue }
        $out.Add($l)
    }
    while ($out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { $out.RemoveAt($out.Count - 1) }
    $earlier = New-Object System.Collections.Generic.List[string]
    $section = ''
    foreach ($l in $Backup) {
        if ($l -match '^\[(.+)\]$') { $section = $Matches[1] }
        $missing = $section -eq 'Requiem' -or ($Unloaded.Contains($section) -and -not $present.ContainsKey($section))
        if (-not $missing -or $l -eq '') { continue }
        if ($l -match '^\[' -and $earlier.Count) { $earlier.Add('') }
        $earlier.Add($l)
    }
    if ($earlier.Count) { $out.Add(''); $out.AddRange($earlier) }
    return , $out.ToArray()
}

# Releases before 1.2.0 kept no protocol. Their shortcut is recognised by its target and by its
# creation time: apply.ps1 created it right after the first Rainmeter.ini backup. A shortcut that
# the Rainmeter installer or the user created at another time is not taken for ours.
function Test-LegacyAutostart {
    param([Parameter(Mandatory = $true)][string]$Path, [string]$OldestBackup)
    if (-not $OldestBackup -or -not (Test-Path -LiteralPath $Path)) { return $false }
    if ((Split-Path $OldestBackup -Leaf) -notmatch '\.requiem-(\d{8}_\d{6})') { return $false }
    $firstRun = [datetime]::ParseExact($Matches[1], 'yyyyMMdd_HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
    $age = ((Get-Item -LiteralPath $Path -Force).CreationTime - $firstRun).TotalMinutes
    return ($age -ge -1 -and $age -le 10 -and (Test-RainmeterShortcut $Path))
}

function Test-RainmeterShortcut {
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        # CreateShortcut on an existing file only reads it; nothing is saved here.
        $target = (New-Object -ComObject WScript.Shell).CreateShortcut($Path).TargetPath
    } catch [System.Runtime.InteropServices.COMException], [System.UnauthorizedAccessException] {
        Write-Host "  -> shortcut could not be read: $Path ($($_.Exception.Message))" -ForegroundColor DarkYellow
        return $false
    }
    return [bool]($target -and ((Split-Path $target -Leaf) -eq 'Rainmeter.exe'))
}
