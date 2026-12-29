# STATE · OBS-Forge

Latest change, 0.5.2 (2026-12-29): see the top of `CHANGELOG.md`; evidence in `QUALITY.md`. The open rows of the audit of that day are in the bundle's `PLAN.md` (T01).

**Version 0.5.2**, released 2026-12-23 (tag `v0.5.1` = 3210397). Release history: `CHANGELOG.md` and
git tags.

**Goal.** A fresh OBS install that streams or records well in one install step, on any GPU:
SDR 8-bit Rec.709, presets for Twitch/Kick/Rumble, YouTube, recording and vertical, a ready
scene collection, with no private scenes, overlays, keys or machine paths.

**Last known good.** v0.5.1 (2026-12-23): CI `verify` (full suite, powershell + pwsh) and CodeQL
green on 3210397; open alerts 0 (Dependabot, code scanning, secret scanning). The downloaded
release zip (sha256 `26041fcf...8ea2`) matches the build, installs every preset into a temp root
and verifies PASS on both shells; `Verify.ps1` against this PC's OBS config (read-only) PASS. Runtime-proven in a real OBS 33.0.3 with NVIDIA
NVENC (`tests\Runtime-Smoke.ps1 -Preset all`, 0.3.1): every preset records, the scenes and
audio devices load, and OBS logs the encoder settings the installer wrote. 0.3.2, 0.4.0
and 0.5.1 change no encoder or config output; 0.5.0 changes one stream key (`multipass` = `qres`) that has
not run in a real OBS yet (PLAN N1).

**NEXT ACTION.** PLAN N1 with OBS closed. Owner: upload `docs/presentation/social-preview.png`
as the GitHub social preview (no API).

**Open limits.**
- AMF and Quick Sync presets are not runtime-proven (no such GPU here); their keys come from
  OBS 33.0.2 source (`texture-amf.cpp`, `obs-qsv11.c`).
- OBS 33.1 (beta) is not tested yet; 33.0.3 is.
- An agent shell started by a packaged (MSIX) app cannot install into `%APPDATA%`; the
  installer refuses there by design. The real install runs from a normal terminal.

**Dead ends.** A separate record encoder next to the stream encoder (froze OBS under heavy
video-engine load: a second NVENC session died with a GPU engine timeout). `RecSplitFile`
(hybrid MP4 already survives a crash). An `-Activate` switch (would need `user.ini`, which the
ownership rules exclude).

**Map.** `Install.ps1` / `Verify.ps1` / `Uninstall.ps1` (+ `.cmd` launchers), `lib/OBSForge.psm1`
(builders, probes, install logic), `presets/presets.psd1` (catalogue), `tests/` (suite,
runtime smoke, 0.1.0 fixtures), `tools/` (release zip, screenshots, presentation), `docs/`,
`uabs-companion.json` (the Starter Bundle's entry for this pack).

**Commands.** Agent contract and gate: `AGENTS.md`. Release: `docs/RELEASE.md`. Gate result:
see the `Tests: PASS (...)` line of `tests/Run-Tests.ps1`.

**Logs.** `%LOCALAPPDATA%\OBS-Forge\logs\obs-forge.log` (installer; the pack `logs\` folder
when packaged; `OBSFORGE_LOG_DIR` overrides). OBS's own logs: `<config root>\logs`.

**Recovery.** Every install/uninstall backs up first into `backups\` (or
`%LOCALAPPDATA%\OBS-Forge\backups`); copy a profile folder back to restore it. `Uninstall.ps1`
removes only the pack's profiles and collections.
