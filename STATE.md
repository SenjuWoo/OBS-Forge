# STATE · OBS-Forge

Updated 2026-12-01 · **0.3.2** (last known good: v0.3.2; previous v0.3.1)

**0.3.2.** MSIX redirect guard. Shells started by the Claude desktop app (MSIX
`Claude_pzs8sxrjxfjjc`) had AppData writes redirected to `%LOCALAPPDATA%\Packages\<pkg>\LocalCache`.
Measured from a Task Scheduler process (outside the container): probe writes to the
`%LOCALAPPDATA%` and `%APPDATA%` roots were redirected; `%TEMP%` and the existing
`%APPDATA%\obs-studio` were not; `GetCurrentPackageFullName` returned 15700 (no package) in the
redirected shell, so the API alone gives a false "unpackaged". The redirected installer log
(372 lines since 2026-11-24: test/temp roots plus one real apply, 2026-12-01 13:37 0.3.0 into
`%APPDATA%\obs-studio`) is kept outside AppData in the private sibling folder
`OBS-Forge-backups\2026-12-01-msix-localcache`; the LocalCache copy is deleted. The real
`%APPDATA%\obs-studio` holds the 0.3.0 profiles (markers 13:37:03), so that apply reached OBS and
nothing needed re-applying. Install/Uninstall stop before any AppData write when packaged
(API or probe); Verify warns; the log goes to the pack `logs\` when packaged.

**0.3.1.** Tested on OBS 33.0.3 (toolchain-only release: 3 commits, no encoder/config
source change). `tests/Runtime-Smoke.ps1 -Preset all` against the real OBS 33.0.3 (portable
junction copy, NVIDIA NVENC): 9 presets / 11 passes PASS - recording started, canvas format
and output resolution, all 4 scenes loaded, a recording written per pass, Desktop Audio +
Mic/Aux, logged encoder settings equal the installed JSON (stream presets P5/CBR/H.264 High or
HEVC Main; record presets HEVC CQP 18 P5). README encoder table brought in line with 0.3.0.

**0.3.0.** Stream presets record with the stream encoder on every family (`RecEncoder=none`,
no `recordEncoder.json`): one video encode. Cause: a real multistream on an RTX 4080 SUPER
froze OBS three times when its second NVENC session died with the GPU video engine timeout
(LiveKernelEvent 141, NVENC error 8) under game capture + remote-play decode + frame generation.
Record presets keep their own encoder. `tests/Run-Tests.ps1` 693 assertions PASS (PS 5.1);
the old recordEncoder golden comparisons for the stream presets were replaced by the new
contract. Not re-run here: `tests/Runtime-Smoke.ps1` (the shared path was already runtime-proven
for x264 in 0.2.0).

**Goal.** A fresh OBS install that streams or records well in one install step, on any
GPU: SDR 8-bit Rec.709, presets for Twitch/Kick/Rumble, YouTube, recording and vertical,
a ready scene collection - with no private scenes, overlays, keys or machine paths.

**Done.** 0.2.0: preset catalogue (9 presets) generated per encoder family (NVENC / AMF /
Quick Sync / x264) chosen by OBS's own probes; menu installer + `.cmd` launchers; in-place
upgrades that keep `service.json`, hotkeys and soft settings; marker files; Verify as a
doctor; vertical collection; Game Capture + audio devices in the collections; fixed NVENC
keys (F1), Verify crash (F2), silent collection (F3), label position (F4), split-file doc
claim (F5). See PLAN.md for every finding and its evidence.

**Validation.**
- `tests/Run-Tests.ps1`: 711 assertions PASS on Windows PowerShell 5.1 and PowerShell 7 (CI) (golden vs 0.1.0
  files, all presets x families, caps fallbacks, INI merge, collection geometry, clean
  install / re-run / -Force / encoder switch, all-presets x264, Verify drift cases,
  0.1.0 upgrade, foreign profile, uninstall).
- 0.3.1: `tests/Runtime-Smoke.ps1 -Preset all` PASS against the real OBS 33.0.3 (see above).
- 0.2.0: `tests/Runtime-Smoke.ps1` against the real OBS 33.0.2 (portable junction copy, NVIDIA Ada
  GPU): 1080p60, YouTube 1080p60, Record 1440p60, Vertical - record and stream encoders
  both started; OBS log shows exactly the JSON values (record P4/CQ22/HEVC Main, stream
  P5/H.264 High/CBR 6000, YouTube HEVC Main 12000, 1440p record with stream at 1920x1080,
  1080x1920 vertical), Desktop Audio and Mic/Aux loaded, 8 recordings written.
- Real recorded frames: labels centred in 16:9 and 9:16; a hybrid MP4 killed mid-record
  is playable (ffprobe: hevc Main yuv420p tv bt709, 3 AAC tracks).
- Not runtime-proven here (no such GPU): AMF and Quick Sync presets. Their keys come from
  OBS 33.0.2 source (texture-amf.cpp, obs-qsv11.c).

**NEXT ACTION.** Owner: upload `docs/presentation/social-preview.png` under GitHub Settings -> General -> Social preview (no API). Then field-test AMF / Quick Sync profiles.

**Presentation.** Logo `docs/presentation/src/logo.svg`; images regenerate with `tools\Capture-Screenshots.ps1` (real OBS, portable junction copy) then `tools\Render-Presentation.ps1` (Edge headless). `presentation_check.py --kind tool`: PASS.

**Open items.** Field-test AMF / Quick Sync profiles on real hardware. Consider an
`-Activate` switch only if users ask (it would need writing OBS's `user.ini`, which the
ownership rules exclude).

**Build / run.** No build. `Install.cmd` / `.\Install.ps1 [-Menu|-List|-Preset ..|-Encoder ..]`,
`Verify.cmd`, `Uninstall.cmd`. Tests: `powershell -NoProfile -ExecutionPolicy Bypass -File
tests\Run-Tests.ps1`; runtime: `tests\Runtime-Smoke.ps1`. Release zip:
`tools\Build-Release.ps1 -Ref <sha>`.

**Logs.** `%LOCALAPPDATA%\OBS-Forge\logs\obs-forge.log` (installer); OBS's own logs in
`<config root>\logs`.

**Recovery.** `Uninstall.ps1` removes the pack; the timestamped copy in `backups\` (or
`%LOCALAPPDATA%\OBS-Forge\backups`) is the rollback. The pack never touches other
profiles or collections.
