# ==============================================================================
# Requiem accent palette - the single definition of all theme colors.
#
# Dot-source this file to use the factories below (apply.ps1, revert.ps1 and
# the tests do):
#   . .\palette.ps1
#   $accent = Get-RequiemAccent 'Aurelia'
#   $skin   = Get-RequiemSkinText 'Aurelia'
#
# Ember is the original Requiem palette. With -Accent Ember (the default) the
# generated Rainmeter skin, prompt, Terminal scheme and Windhawk file are
# byte-identical to the checked-in source files. Aurelia (gold) and Nocturne
# (violet) keep the same dark gothic structure and only change the accent
# family; every text color keeps a contrast of at least 4.5:1 against the
# background (checked in tests/Test-Variants.ps1). The Ember AccentHot is a
# large-text clock accent and keeps its legacy value.
# ==============================================================================
$script:RequiemPaletteRoot = $PSScriptRoot

$script:RequiemAccents = [ordered]@{
    Ember = @{
        Background    = '#0A0303'
        Surface       = '#100000'
        DockTint      = '#200000'
        TabBackground = '#2A0A0C'
        Text          = '#E6E2DE'
        Foreground    = '#DCD8D4'
        Silver        = '#A0A09E'
        Dim           = '#7F7E7C'
        AccentMid     = '#8E1C21'
        AccentHot     = '#C03E45'
        AccentDark    = '#801115'
        Selection     = '#5A1418'
        Fail          = '#E05A61'
    }
    Aurelia = @{
        Background    = '#0A0703'
        Surface       = '#140D03'
        DockTint      = '#241806'
        TabBackground = '#2A1E08'
        Text          = '#EDE4D3'
        Foreground    = '#E3D9C4'
        Silver        = '#AEA69B'
        Dim           = '#8A8478'
        AccentMid     = '#8A6520'
        AccentHot     = '#D9A84E'
        AccentDark    = '#6E5016'
        Selection     = '#4A3410'
        Fail          = '#E8C47C'
    }
    Nocturne = @{
        Background    = '#070510'
        Surface       = '#0E0A1A'
        DockTint      = '#1B1233'
        TabBackground = '#1A1230'
        Text          = '#E3E0F0'
        Foreground    = '#D8D4E8'
        Silver        = '#A3A0B5'
        Dim           = '#8B89A0'
        AccentMid     = '#4B2E83'
        AccentHot     = '#9A7BD8'
        AccentDark    = '#3A2266'
        Selection     = '#2E1B52'
        Fail          = '#B79CED'
    }
}

function Get-RequiemAccentNames {
    return @($script:RequiemAccents.Keys)
}

function Get-RequiemAccent {
    param([Parameter(Mandatory = $true)][string]$Name)
    $hit = $null
    foreach ($key in $script:RequiemAccents.Keys) {
        if ($key -eq $Name) { $hit = $key; break }
    }
    if (-not $hit) {
        throw "Unknown accent '$Name'. Valid accents: $(($script:RequiemAccents.Keys) -join ', ')."
    }
    $a = $script:RequiemAccents[$hit]
    return [pscustomobject][ordered]@{
        Name          = $hit
        Background    = $a.Background
        Surface       = $a.Surface
        DockTint      = $a.DockTint
        TabBackground = $a.TabBackground
        Text          = $a.Text
        Foreground    = $a.Foreground
        Silver        = $a.Silver
        Dim           = $a.Dim
        AccentMid     = $a.AccentMid
        AccentHot     = $a.AccentHot
        AccentDark    = $a.AccentDark
        Selection     = $a.Selection
        Fail          = $a.Fail
    }
}

function ConvertTo-RgbTriplet {
    param([Parameter(Mandatory = $true)][string]$Hex)
    $h = $Hex.TrimStart('#')
    if ($h.Length -ne 6) { throw "Invalid hex color '$Hex' (expected #RRGGBB)." }
    $r = [Convert]::ToInt32($h.Substring(0, 2), 16)
    $g = [Convert]::ToInt32($h.Substring(2, 2), 16)
    $b = [Convert]::ToInt32($h.Substring(4, 2), 16)
    return '{0},{1},{2}' -f $r, $g, $b
}

function ConvertTo-RgbSpaced {
    param([Parameter(Mandatory = $true)][string]$Hex)
    return (ConvertTo-RgbTriplet $Hex).Replace(',', ' ')
}

function Get-RequiemRelativeLuminance {
    param([Parameter(Mandatory = $true)][string]$Hex)
    $h = $Hex.TrimStart('#')
    $channels = @()
    foreach ($i in 0, 2, 4) {
        $v = [Convert]::ToInt32($h.Substring($i, 2), 16) / 255.0
        if ($v -le 0.03928) { $v = $v / 12.92 } else { $v = [Math]::Pow(($v + 0.055) / 1.055, 2.4) }
        $channels += $v
    }
    return 0.2126 * $channels[0] + 0.7152 * $channels[1] + 0.0722 * $channels[2]
}

function Get-RequiemContrast {
    param(
        [Parameter(Mandatory = $true)][string]$ForegroundHex,
        [Parameter(Mandatory = $true)][string]$BackgroundHex
    )
    $l1 = Get-RequiemRelativeLuminance $ForegroundHex
    $l2 = Get-RequiemRelativeLuminance $BackgroundHex
    if ($l1 -lt $l2) { $swap = $l1; $l1 = $l2; $l2 = $swap }
    return ($l1 + 0.05) / ($l2 + 0.05)
}

function Get-RequiemHash {
    # SHA256 (lowercase hex) of the exact bytes $Encoding produces for $Text,
    # including the encoding preamble (BOM) where the encoding has one.
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true)][System.Text.Encoding]$Encoding
    )
    $bytes = [byte[]]($Encoding.GetPreamble() + $Encoding.GetBytes($Text))
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-RequiemSkinText {
    param([Parameter(Mandatory = $true)][string]$Name)
    $a = Get-RequiemAccent $Name
    $text = [System.IO.File]::ReadAllText((Join-Path $script:RequiemPaletteRoot 'rainmeter\Requiem\Requiem.ini'), [System.Text.Encoding]::UTF8)
    $text = $text.Replace('ColorText=230,226,222,255',    'ColorText='    + (ConvertTo-RgbTriplet $a.Text) + ',255')
    $text = $text.Replace('ColorSilver=160,160,158,255',  'ColorSilver='  + (ConvertTo-RgbTriplet $a.Silver) + ',255')
    $text = $text.Replace('ColorEmber=192,62,69,255',     'ColorEmber='   + (ConvertTo-RgbTriplet $a.AccentHot) + ',255')
    $text = $text.Replace('192,62,69,170', (ConvertTo-RgbTriplet $a.AccentHot) + ',170')
    return $text
}

function ConvertTo-RequiemSkinCore {
    # Skin text without the lines that differ between releases (comments,
    # Version, Author) and without line-ending differences.
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    $lines = ($Text -replace "`r`n", "`n") -split "`n" | Where-Object { $_ -notmatch '^(;|Version=|Author=)' }
    return (($lines -join "`n").TrimEnd())
}

function Test-RequiemSkinText {
    # True if $Text is an unmodified Requiem skin: any accent of this release, or
    # the skin of an earlier release, which differs only in comments, Version and Author.
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    $core = ConvertTo-RequiemSkinCore $Text
    foreach ($name in (Get-RequiemAccentNames)) {
        if ($core -ceq (ConvertTo-RequiemSkinCore (Get-RequiemSkinText $name))) { return $true }
    }
    return $false
}

function Get-RequiemPromptText {
    param([Parameter(Mandatory = $true)][string]$Name)
    $a = Get-RequiemAccent $Name
    $text = [System.IO.File]::ReadAllText((Join-Path $script:RequiemPaletteRoot 'powershell\requiem-prompt.ps1'), [System.Text.Encoding]::UTF8)
    $text = $text.Replace('RqColor 192 62 69',   'RqColor ' + (ConvertTo-RgbSpaced $a.AccentHot))
    $text = $text.Replace('RqColor 160 160 158', 'RqColor ' + (ConvertTo-RgbSpaced $a.Silver))
    $text = $text.Replace('RqColor 127 126 124', 'RqColor ' + (ConvertTo-RgbSpaced $a.Dim))
    $text = $text.Replace('RqColor 220 216 212', 'RqColor ' + (ConvertTo-RgbSpaced $a.Foreground))
    $text = $text.Replace('RqColor 224 90 97',   'RqColor ' + (ConvertTo-RgbSpaced $a.Fail))
    return $text
}

function Get-RequiemTerminalText {
    param([Parameter(Mandatory = $true)][string]$Name)
    $a = Get-RequiemAccent $Name
    $text = [System.IO.File]::ReadAllText((Join-Path $script:RequiemPaletteRoot 'terminal\blackwell-requiem.json'), [System.Text.Encoding]::UTF8)
    # 8-digit forms (with alpha) first, then the 6-digit tokens.
    $text = $text.Replace('#0A0303FF', $a.Background + 'FF')
    $text = $text.Replace('#2A0A0CFF', $a.TabBackground + 'FF')
    $text = $text.Replace('#0A0303', $a.Background)
    $text = $text.Replace('#DCD8D4', $a.Foreground)
    $text = $text.Replace('#C03E45', $a.AccentHot)
    $text = $text.Replace('#5A1418', $a.Selection)
    $text = $text.Replace('#100000', $a.Surface)
    $text = $text.Replace('#A0A09E', $a.Silver)
    $text = $text.Replace('#E05A61', $a.Fail)
    $text = $text.Replace('#E6E2DE', $a.Text)
    return $text
}

function Get-RequiemWindhawkText {
    param([Parameter(Mandatory = $true)][string]$Name)
    $a = Get-RequiemAccent $Name
    $text = [System.IO.File]::ReadAllText((Join-Path $script:RequiemPaletteRoot 'windhawk\taskbar-styler-requiem.yaml'), [System.Text.Encoding]::UTF8)
    $text = $text.Replace('#200000', $a.DockTint)
    $text = $text.Replace('#100000', $a.Surface)
    $text = $text.Replace('#8E1C21', $a.AccentMid)
    return $text
}
