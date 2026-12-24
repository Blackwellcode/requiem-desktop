# Changelog

## 1.2.0 - 2026-12-24

### Added

- `revert.ps1`: undoes what `apply.ps1` set up - takes the Requiem layout out of `Rainmeter.ini`, loads the skins again that `apply.ps1` unloaded (skins set up since then stay), restores a previously replaced skin from its backup, removes the deployed skin, the generated prompt, Terminal and Windhawk files and the autostart shortcut it created, and shows the desktop icons again if they were visible before (after an upgrade from 1.1.0 or earlier it always shows them, because those versions did not record it). Only files proven to come from Requiem (hash or marker match) are touched; user-changed files are reported and left unchanged, every overwrite or removal is preceded by a safety copy, and a missing backup aborts without changing anything. Installs made with 1.1.0 or earlier are recognised, also after an upgrade.
- Accent variants for `apply.ps1 -Accent <Name>`: `Ember` (default, the original palette), `Aurelia` (gold) and `Nocturne` (violet), applied consistently to the Rainmeter skin, the generated PowerShell prompt, the generated Windows Terminal scheme and the generated Windhawk file. All color values are defined once in `palette.ps1`. Without `-Accent` the generated output is byte-identical to the checked-in source files.
- State protocol: `apply.ps1` records the prior state of the first run before it changes anything (backups, unloaded skins, pre-existing skin and autostart shortcut, hashes of the deployed files) in `requiem-state.json` next to `Rainmeter.ini` for `revert.ps1`.
- Tests for the revert paths (normal case, second run, user-modified file, missing backup, legacy install without protocol, skins added later, interrupted run, apply after a revert) and for the accent variants (contrast of at least 4.5:1 for text colors, byte-identical default output), wired into CI.

### Fixed

- `apply.ps1` backs up a different `Requiem.ini` before replacing it.
- The prompt no longer changes `$LASTEXITCODE`.
- README: complete first install (getting the files, script policy, wallpaper, Terminal defaults).

### Changed

- Version bumped to 1.2.0 in `rainmeter/Requiem/Requiem.ini` (the `.rmskin` package name and its internal version follow from there).
