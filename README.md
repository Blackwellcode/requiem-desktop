# Requiem

A minimal gothic Windows 11 desktop theme in ember red and halo silver: a spaced weekday clock, a floating tinted dock, a matching Windows Terminal scheme and a PowerShell prompt. The accent colors come from the included wallpaper.

Version 1.2.0 - see [CHANGELOG.md](CHANGELOG.md).

![Requiem desktop on a 3440×1440 ultrawide](docs/desktop.jpg)

## Screenshots

**Floating dock and tray** (Windhawk Taskbar Styler, `DockLike` + Requiem overrides)

![Dock and tray](docs/dock.png)

**Windows Terminal** with the "Blackwell Requiem" scheme, faint wallpaper and the Requiem prompt (`terminal/palette-demo.ps1` prints the swatches)

![Windows Terminal](docs/terminal.jpg)

## Components

| Part | Tool | Source |
| :--- | :--- | :--- |
| Weekday / date / time | [Rainmeter](https://www.rainmeter.net/) 4.5+ | `rainmeter/Requiem/Requiem.ini`, layout `rainmeter/Layouts/Requiem/Rainmeter.ini` |
| Floating dock and tray | [Windhawk](https://windhawk.net/) + mod *Windows 11 Taskbar Styler*, theme `DockLike` with Requiem overrides | `windhawk/taskbar-styler-requiem.yaml` |
| Windows Terminal | color scheme + tab theme "Blackwell Requiem", acrylic, faint wallpaper | `terminal/blackwell-requiem.json`, `terminal/palette-demo.ps1` |
| PowerShell prompt | Windows PowerShell 5.1, no extra modules | `powershell/requiem-prompt.ps1` |
| Tab / profile icon | halo + ember cross, generated | `icons/requiem.png`, `icons/make-icon.ps1` |
| Wallpaper | 1376×768 | `wallpaper/requiem-desktop.jpg` |

## Palette

| Role | Hex |
| :--- | :--- |
| Void | `#000000` |
| Surface | `#100000` / `#200000` |
| Ember dark / mid / hot | `#801115` / `#8E1C21` / `#C03E45` |
| Halo silver | `#7F7E7C` / `#A0A09E` |
| Windows accent color | `#8E1C21` |

All colors are defined once in `palette.ps1`. Three accent variants share the same dark gothic structure; `apply.ps1 -Accent <Name>` selects one for the Rainmeter skin, the generated prompt, the generated Terminal scheme and the generated Windhawk file:

| Variant | Accent hot | Accent mid (Windows accent) |
| :--- | :--- | :--- |
| `Ember` (default, unchanged) | `#C03E45` | `#8E1C21` |
| `Aurelia` (gold) | `#D9A84E` | `#8A6520` |
| `Nocturne` (violet) | `#9A7BD8` | `#4B2E83` |

Without `-Accent`, the output is byte-identical to the checked-in source files. Every text color keeps a contrast of at least 4.5:1 against its background (the legacy Ember hot color is the large clock text and keeps its original value).

## Install

Requirements: Windows 11, Rainmeter, Windhawk.

```powershell
winget install --id Rainmeter.Rainmeter --exact
winget install --id RamenSoftware.Windhawk --exact
```

Get the files: download the ZIP under *Code > Download ZIP* and extract it, or clone the repository.

```powershell
git clone https://github.com/Blackwellcode/requiem-desktop.git
cd requiem-desktop
```

Windows blocks local scripts by default. Allow them for your account, and unblock the files if you downloaded the ZIP (run this in the extracted folder):

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
Get-ChildItem -Recurse -File | Unblock-File
```

`RemoteSigned` also applies to every other script you start: local ones run, downloaded ones need a signature or `Unblock-File`. `Get-ExecutionPolicy -Scope CurrentUser` shows your current value; note it for the way back.

1. **Rainmeter clock** – pick one:
   - **Package (easiest):** download `Requiem_<version>.rmskin` from [Releases](https://github.com/Blackwellcode/requiem-desktop/releases) and double-click it. Keep *Apply included layout* checked; it loads the clock at the default position and unloads other active skins (Rainmeter backs up replaced files to `Skins\@Backup`).
   - **Script (also hides desktop icons and adds autostart):**
     ```powershell
     .\apply.ps1                        # deploy skin, set layout, autostart, hide desktop icons
     .\apply.ps1 -X 10% -Y 20%          # move the clock (percent of the screen, or pixels)
     .\apply.ps1 -Accent Aurelia        # gold variant (or Nocturne for violet; Ember is the default)
     .\apply.ps1 -KeepOtherSkins        # leave your other Rainmeter skins loaded
     .\apply.ps1 -NoAutostart -SkipExplorer
     .\apply.ps1 -WhatIf                # show every change without making it
     ```

     `apply.ps1` also writes `requiem-prompt.ps1`, `blackwell-requiem.json` and `taskbar-styler-requiem.yaml` for the chosen accent next to `Rainmeter.ini` (in `%APPDATA%\Rainmeter`), plus a state protocol (`requiem-state.json`) that records the prior state of the first run for `revert.ps1`.
     `apply.ps1` finds Rainmeter via the registry, reads the skin folder from `Rainmeter.ini`, and backs that file up to `Rainmeter.ini.requiem-<timestamp>.bak` before changing it.

   The winget install of Rainmeter adds no autostart entry. `apply.ps1` creates a shortcut in your Startup folder; with the package, add one yourself (`shell:startup`) or the clock is gone after a reboot.

   The clock scales with the screen height and follows the Windows scaling level, and weekday/month names follow your Windows date format (`FormatLocale=Local`).
   Installed with the package instead of `apply.ps1`? The generated files named in the next steps do not exist then; use the files from this repo (`windhawk/`, `terminal/`, `powershell/`).
2. **Dock** – in Windhawk install *Windows 11 Taskbar Styler*, open *Settings > Text mode*, paste `taskbar-styler-requiem.yaml` from next to `Rainmeter.ini` (generated for your `-Accent`; identical to `windhawk/taskbar-styler-requiem.yaml` in this repo for the default `Ember`), save. Turn on Windows *Transparency effects* for the acrylic look.
3. **Terminal** – open Windows Terminal's `settings.json` (*Settings > Open JSON file*), keep a copy, then merge from the generated `blackwell-requiem.json` next to `Rainmeter.ini` (it matches the chosen `-Accent`; for the default `Ember` it is identical to `terminal/blackwell-requiem.json` in this repo):
   - `scheme` into the `schemes` list, `theme` into the `themes` list
   - set `"theme": "Blackwell Requiem"` at the top level
   - the entries of `profileDefaults` into `profiles.defaults`; replace `<path-to-repo>` in `backgroundImage` and `icon`. They set the acrylic, the faint wallpaper and the icon.
4. **Prompt** – add to `$PROFILE` (the generated copy next to `Rainmeter.ini` matches the chosen `-Accent`; for the default `Ember` it is identical to `powershell/requiem-prompt.ps1` in this repo):
   ```powershell
   . "$env:APPDATA\Rainmeter\requiem-prompt.ps1"
   ```
   Cross is ember when the session is elevated, silver otherwise; the arrow turns light red after a failed command.
5. **Accent color** – *Settings > Personalization > Colors > Custom colors*: the accent mid color of your variant (`#8E1C21` for `Ember`, `#8A6520` for `Aurelia`, `#4B2E83` for `Nocturne`).
6. **Wallpaper** – right-click `wallpaper/requiem-desktop.jpg` in Explorer > *Set as desktop background*.

## Revert

Undo what `apply.ps1` changed:

```powershell
.\revert.ps1            # restore the previous state, remove generated files and the autostart shortcut, show desktop icons
.\revert.ps1 -WhatIf    # show every change without making it
.\revert.ps1 -Confirm   # ask before each change
```

`revert.ps1` stops Rainmeter while it edits `Rainmeter.ini` (Rainmeter rewrites that file on exit; start it again from the Start menu afterwards so your restored layout loads). In that file it only removes the Requiem layout and loads the skins again that `apply.ps1` unloaded; skins and positions you set up since then stay. It only touches files it can prove come from Requiem: the skin and the generated prompt, Terminal and Windhawk files must match a generated variant or the hash recorded in `requiem-state.json`, and the autostart shortcut must match its recorded hash (a shortcut that `apply.ps1` did not create is kept; after an interrupted run its target decides). Files you changed after applying are reported as skipped and left unchanged. Before every overwrite or removal it writes a safety copy (`*.requiem-prerevert-*.bak`) to `%APPDATA%\Rainmeter`. If a backup recorded in the state protocol is missing, it reports that and changes nothing. Installs without a state protocol (applied before 1.2.0) are handled with the same marker checks plus the oldest `*.requiem-*.bak` files. `apply.ps1` writes the protocol before its first change, so an interrupted run can be reverted too. Running `revert.ps1` a second time reports that the revert already happened and changes nothing; if you declined steps with `-Confirm`, it undoes the rest instead. If you edited a generated prompt, Terminal or Windhawk file and then ran `apply.ps1` again, your version is not put back automatically; it is in the `.requiem-*.bak` file next to it.

If you used Rainmeter before, start it again from the Start menu; your previous skins come back. Delete the `*.requiem-*.bak` and `*.requiem-prerevert-*.bak` files in `%APPDATA%\Rainmeter` yourself once everything looks right again. Installed via the `.rmskin` package instead: Rainmeter moved the files it replaced to `Skins\@Backup`; unload *Requiem* and load your previous layout in Rainmeter's *Manage* window.

Manual steps:

- Dock: Windhawk > Windows 11 Taskbar Styler > Disable (or paste your previous styler settings back).
- Terminal: in Windows Terminal's `settings.json` remove the `Blackwell Requiem` scheme and theme, reset `theme`, and remove the entries you added to `profiles.defaults` (or restore your copy).
- Prompt: delete the `requiem-prompt.ps1` line from `$PROFILE`.
- Accent color: *Settings > Personalization > Colors*, pick your previous color or *Automatic*.
- Wallpaper: *Settings > Personalization > Background*.
- Script policy: `Set-ExecutionPolicy -Scope CurrentUser <previous value>`.

## Build the package

```powershell
.\build.ps1   # -> dist\Requiem_<version>.rmskin (version from [Metadata] in Requiem.ini)
```

An `.rmskin` is a zip archive with a 16-byte footer: the zip length as unsigned 64-bit little-endian, then `00 52 4D 53 4B 49 4E 00` ("RMSKIN"). Text files inside are UTF-16 LE.

## Notes

- Windhawk mods can break after Windows feature updates; disable or update the mod if the taskbar misbehaves.
- The wallpaper is 1376×768 and is upscaled on high-resolution and ultrawide monitors.

## Support

Requiem is free. If it stays on your desktop, you can support further work on it:

<a href="https://buymeacoffee.com/blackwellcode"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=0d1117" alt="Buy me a coffee" height="44"></a>

## License

Code and configuration: [MIT](LICENSE). The [wallpaper](wallpaper/LICENSE.md) (made with an AI image generator) and the [icon artwork](icons/LICENSE.md) are not covered by the MIT license.
