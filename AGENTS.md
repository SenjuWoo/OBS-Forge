# OBS-Forge · agent contract

PowerShell pack (Windows PowerShell 5.1 and 7) that writes OBS Studio profiles and a scene
collection for the encoder the PC has. No build and no install step for the pack itself: it
runs from its folder. Source of truth: `presets/presets.psd1` and `lib/OBSForge.psm1`.

## Commands (run the .ps1, never the .cmd: the .cmd launchers pause)

- Entry (read-only): `Install.ps1 -List -Json` - presets, detected encoder, OBS version.
- Doctor (read-only): `Verify.ps1 -Json -ConfigRoot <dir> -NoProbe` (both optional) -
  `verdict` PASS/FAIL and `checks` with level ok/warn/fail/note. No OBS or no log is a note.
- Plan: `Install.ps1 -List` - the presets and the encoder an install would use; writes nothing.
- Act: `Install.ps1 -ConfigRoot <dir> -Preset <ids|recommended|all> -IgnoreRunning`, optional
  `-Encoder auto|nvenc|amf|qsv|x264` and `-Force`. Remove: `Uninstall.ps1 -ConfigRoot <dir> -Force -IgnoreRunning`.
- Gate: `pwsh -NoProfile -File tests/Run-Tests.ps1` while working, and
  `powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1` before a release.
- Help: `Get-Help <script> -Detailed` reads the comment help and starts nothing.

From git-bash, run each through `powershell -NoProfile -ExecutionPolicy Bypass -File <script>`.

## Exit codes

0 ok / PASS. 1 a check failed, or the install stopped (OBS running, packaged shell).
2 usage error: unknown argument, encoder or preset; `-Json` without `-List` on Install;
Uninstall without `-Force` and no terminal to ask on. Install and Verify with `-Json` print it
as one JSON object on stdout (`ok:false`, `error`, `fix`, `next`) with stderr empty; otherwise
it is three lines on stderr. PowerShell's own binding errors (a parameter given without its
value) stay exit 1.

## Rules

- Tests and agents use a temp `-ConfigRoot` plus `-IgnoreRunning`. Never write the live
  `%APPDATA%\obs-studio` from an agent shell: a shell started by a packaged (MSIX) app gets
  AppData writes redirected where OBS never looks, so Install/Uninstall refuse AppData targets
  there (exit 1). Do not work around it; a folder outside AppData still works.
- `-Menu` prompts and `-Launch` opens OBS: not for agents.
- Line endings follow `.gitattributes` (`*.ps1`, `*.psm1`, `*.psd1`, `*.cmd` are eol=crlf).
- Default paths are resolved in the script body, not in param defaults (5.1 `$PSScriptRoot`).
- Every OBS key comes from OBS source; the reasons live in `PLAN.md` Decisions. Stream presets
  share the stream encoder on purpose, and `RecSplitFile` stays off.

## Release

Steps in `docs/RELEASE.md`. The version lives only in `lib/OBSForge.psm1` (`PackVersion`).
