# STATE · OBS-Forge

**Version 0.4.0** (source, not released yet). Last known good release: v0.3.2. Release
history: `CHANGELOG.md` and git tags.

**Goal.** A fresh OBS install that streams or records well in one install step, on any GPU:
SDR 8-bit Rec.709, presets for Twitch/Kick/Rumble, YouTube, recording and vertical, a ready
scene collection, with no private scenes, overlays, keys or machine paths.

**Last known good.** v0.3.2: CI `verify` (powershell + pwsh) and CodeQL green on the tagged
commit; the downloaded release zip installs every preset and verifies PASS into a temp root.
Runtime-proven in a real OBS 33.0.3 with NVIDIA NVENC (`tests\Runtime-Smoke.ps1 -Preset all`,
0.3.1): every preset records, the scenes and audio devices load, and OBS logs the encoder
settings the installer wrote. 0.3.2 and 0.4.0 change no encoder or config output.

**NEXT ACTION.** Release 0.4.0 by `docs/RELEASE.md` (push, CI + CodeQL green, tag, zip).
Owner: upload `docs/presentation/social-preview.png` as the GitHub social preview (no API).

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
runtime smoke, 0.1.0 fixtures), `tools/` (release zip, screenshots, presentation), `docs/`.

**Commands.** Agent contract and gate: `AGENTS.md`. Release: `docs/RELEASE.md`. Gate result:
see the `Tests: PASS (...)` line of `tests/Run-Tests.ps1`.

**Logs.** `%LOCALAPPDATA%\OBS-Forge\logs\obs-forge.log` (installer; the pack `logs\` folder
when packaged; `OBSFORGE_LOG_DIR` overrides). OBS's own logs: `<config root>\logs`.

**Recovery.** Every install/uninstall backs up first into `backups\` (or
`%LOCALAPPDATA%\OBS-Forge\backups`); copy a profile folder back to restore it. `Uninstall.ps1`
removes only the pack's profiles and collections.
