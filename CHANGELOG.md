# Changelog

## 0.5.2 (2026-12-29)

- **Installing into a relative folder no longer deletes the profile.** `-ConfigRoot .\portable\...`
  emptied the installed profile and still reported success. A file another program holds open is
  now an error that leaves the old file in place, where it used to say `reapplied`.
- Choosing exactly one preset shows the profile and scene collection to pick, and "Open OBS now"
  opens on them. Both were blank, so OBS came up on the last used profile.

## 0.5.1 (2026-12-23)

- `uabs-companion.json` tells the Ultimate AI Starter Bundle how to find, check, install and
  remove the pack, so OBS-Forge shows up in the bundle's list of forges. It is part of the
  release zip. Presets, profiles and scripts are unchanged from 0.5.0.

## 0.5.0 (2026-12-22)

- **Better picture at the same bitrate on NVIDIA.** Stream presets use two-pass rate control
  (`multipass` = `qres`), which is OBS's own default. Until now the pack switched it off, so a
  profile was a step below what OBS picks by itself. Re-run `Install.cmd` to upgrade; your
  account, hotkeys and own settings stay.
- `docs/SETTINGS.md` describes the shared recording encoder that 0.3.0 introduced.

## 0.4.0 (2026-12-15)

- **Machine-readable doctor and listing.** `Verify.ps1 -Json` prints one compact JSON object
  (`version`, `configRoot`, `obs`, `verdict`, `fail`, `warn`, `checks` with level ok / warn /
  fail / note); `Install.ps1 -List -Json` prints the presets, the detected encoder and the OBS
  version. Exit codes are unchanged (0 PASS, 1 FAIL).
- **Usage errors exit 2.** An unknown argument, encoder or preset now stops before anything is
  probed or written, with exit 2 (was a PowerShell error, exit 1). With `-Json` it is one JSON
  object on stdout (`error`, `fix`, `next`) and nothing on stderr. `-Encoder` keeps tab
  completion.
- **`Uninstall.ps1` never waits on a prompt nobody can answer.** Without `-Force` and without a
  terminal (redirected input or `-NonInteractive`) it removes nothing and exits 2.
- `Verify.ps1` names a `-ConfigRoot` or `-ObsDir` that does not exist.
- The packaged-app (MSIX) stop and warning say "a packaged (MSIX) app such as an AI desktop
  app" instead of naming one vendor's app.
- `tools\Build-Release.ps1` hashes with .NET (a Windows PowerShell child of PowerShell 7 can
  lose `Get-FileHash`) and keeps the maintainer docs (`AGENTS.md`, `CLAUDE.md`, `QUALITY.md`,
  `docs/RELEASE.md`) out of the zip.
- Agent contract in `AGENTS.md`; release steps in `docs/RELEASE.md`. Tests cover the JSON
  output, the usage errors, the 8 KB output ceiling, the agent docs, the release zip contents
  and a public-text guard.

## 0.3.2 (2026-12-01)

- **No more invisible installs from packaged apps.** A terminal or agent shell started by an
  MSIX-packaged app (for example the Claude desktop app) can have its AppData writes redirected
  into that app's private `%LOCALAPPDATA%\Packages\<app>\LocalCache` folder. Measured on
  Windows 11: the AppData roots and new folders are redirected, `%TEMP%` is not, and an existing
  folder depends on the folder. So an install could report success while OBS never saw the
  profiles, and the installer log did land where nothing else could read it. `Install.ps1` and `Uninstall.ps1` now detect this and stop before writing
  anything under `%APPDATA%` or `%LOCALAPPDATA%`, with one line telling you to run from a normal
  terminal. Detection asks Windows for the package and confirms with a probe write, because
  child shells can lose the package identity yet keep the redirection. A config folder outside
  AppData (portable OBS) still works, and the log and backups then go to the pack folder.
- `Verify.ps1` warns when it runs packaged (it could see files OBS cannot).
- `OBSFORGE_LOG_DIR` sets the log folder.

## 0.3.1 (2026-12-01)

- Tested with OBS Studio 33.0.3. 33.0.3 changes only the build toolchain and the version
  number; every preset was re-run in a real OBS 33.0.3 with NVIDIA NVENC: the scenes load,
  a recording is written, and the encoder runs with exactly the settings the installer wrote.
- README: the encoder table now says what 0.3.0 changed. Stream presets record with the
  stream encoder; the Record presets add an HEVC CQ 18 (x264: CRF 18) recording encoder.
- `tests\Runtime-Smoke.ps1` also checks the output resolution, that every scene of the
  collection loaded, and that each pass wrote a recording. `-Preset all` runs every preset.

## 0.3.0 (2026-12-01)

- **Stream presets run one video encode.** Recordings and the replay buffer now share the
  stream encoder on every encoder family (`RecEncoder=none`, OBS "Use stream encoder"); until
  0.2.1 GPUs ran a second HEVC CQ 22 session next to the stream. Under heavy video-engine load
  (game capture + a remote-play decoder + frame generation / optical flow on the same NVIDIA
  GPU) that second session went down with a video engine timeout (Windows LiveKernelEvent 141,
  `nvEncUnlockBitstream failed: 8`) and OBS froze minutes into a multistream. Record presets
  keep their own high-quality encoder. Clips from stream presets are now at the stream bitrate.
- Upgrading from 0.2.x re-applies the stream profiles automatically and removes their
  `recordEncoder.json`; `service.json`, hotkeys and soft settings are kept as before.

## 0.2.1 (2026-11-24)

- New logo, GitHub social card and README with real OBS screenshots (main window, Output
  and Advanced settings) plus the real installer and Verify output.
- Scene backgrounds use the OBS-Forge slate (#12161F) instead of a warm near-black.
  Existing collections are not changed; `-Force` regenerates them.
- `tools\Build-Release.ps1` and the new `tools\Capture-Screenshots.ps1` /
  `tools\Render-Presentation.ps1` resolve their default output folder from the repository
  (Windows PowerShell 5.1 leaves `$PSScriptRoot` empty in parameter defaults). The release
  zip leaves the README images out.

## 0.2.0 (2026-11-24)

New

- **Presets**: 1080p60, 1080p30, 720p60, 720p30, YouTube 1080p60, YouTube 1440p60,
  Record 1080p60, Record 1440p60 and Vertical 1080x1920, from one catalogue
  (`presets/presets.psd1`). Twitch and YouTube bitrates from their own guidelines.
- **Every GPU**: the installer asks OBS's own encoder probes and writes settings for
  NVIDIA NVENC, AMD AMF, Intel Quick Sync or x264. `-Encoder` forces a family.
- **Double-click install**: `Install.cmd` shows a menu; `Verify.cmd` and `Uninstall.cmd`
  next to it. `-List`, `-Preset`, `-Launch` (opens OBS on the profile without editing
  OBS's own config).
- **Ready to stream**: the Live scene has a Game Capture (any fullscreen app); both
  collections have Desktop Audio and Mic/Aux. New `OBS-Forge Vertical` collection.
- **Safe upgrades**: re-running the installer upgrades older OBS-Forge profiles in place
  and keeps your connected account, hotkeys and settings you changed. Each profile gets an
  `obs-forge.json` marker.

Fixed

- NVENC settings used the pre-OBS-31 keys `preset2` / `psycho_aq`, which the current
  `obs_nvenc_*` encoders ignore: the recording ran preset P5 instead of P4. Now `preset` /
  `adaptive_quantization`; proven by a real NVENC encode in OBS 33.0.2.
- The scene collection had no audio devices, so switching to it gave a silent stream.
- The Starting Soon / BRB / Ending labels sat in the top-left corner instead of the centre.
- `Verify.ps1` crashed once OBS rewrote `recordEncoder.json`, reported the first instead of
  the last canvas in the log, and passed silently when the record encoder file was missing.
- Docs claimed recordings split every 15 minutes; splitting was never enabled. Docs now say
  hybrid MP4 survives a crash and how to turn splitting on.
- `-Force` used to delete the whole profile, including your connected account.

Changed

- `Verify.ps1` checks every OBS-Forge profile, whether this PC has the encoder a profile
  uses, the OBS version, the collections' audio devices, and reports `warn` for drift.
- `Uninstall.ps1` finds profiles by marker, also removes the vertical collection,
  `-Preset` / `-KeepScenes`.
- CI runs the test suite under Windows PowerShell 5.1 and PowerShell 7, installs every
  preset, verifies, uninstalls and builds the release zip.

## 0.1.0 (2026-11-24)

- First release: `OBS-Forge 1080p60` and `OBS-Forge 1080p30` profiles, pinned to SDR 8-bit
  Rec.709 (NV12 / Partial) with an H.264 High stream encoder and a light HEVC Main
  recording encoder.
- Generic `OBS-Forge` scene collection: Starting Soon, Live, BRB, Ending.
- `Install.ps1` (backs up and replaces only its own files), `Verify.ps1` (read-only colour,
  encoder and log check), `Uninstall.ps1` (removes only its own files).
- Docs: settings table and the HDR/SDR explanation with the two NVENC errors.
