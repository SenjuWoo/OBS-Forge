# PLAN · OBS-Forge

Open rows only. Finished work lives in `CHANGELOG.md` and git history.

| ID | Task | Status | Owner | Verify |
|---|---|---|---|---|
| V5 | Upload `docs/presentation/social-preview.png` as the GitHub social preview (Settings > General > Social preview) | pending | owner (no API) | `gh repo view SenjuWoo/OBS-Forge --json usesCustomOpenGraphImage` is true |
| N1 | Re-run the NVENC presets in a real OBS with `multipass` = `qres` on the stream (0.5.0) | pending | – | `tests\Runtime-Smoke.ps1 -Preset all` exit 0 and the OBS log shows `multipass: qres` for the stream encoder |
| R1 | Re-prove every preset on OBS 33.1 when it ships stable (33.1.0-beta1 out 2026-12-04; 33.0.3 is the tested stable) | pending | – | `tests\Runtime-Smoke.ps1 -Preset all` exit 0 on 33.1; diff the encoder/frontend keys against 33.0.3 source |
| Q1 | Field-test the AMF and Quick Sync presets on real hardware | pending | needs an AMD / Intel GPU | `tests\Runtime-Smoke.ps1 -Preset all -Encoder amf` (and `qsv`) exit 0 |

## Decisions

Why each OBS key is what it is. Ground truth: OBS 33.0.2 source (tag `33.0.2`, 143d46f);
33.0.3 changed only the toolchain and version.

- NVENC (`obs_nvenc_{h264,hevc,av1}_tex`) reads `preset` and `adaptive_quantization`
  (`plugins/obs-nvenc/nvenc-properties.c:16,21`); `nvenc-compat.c:20-23` maps `preset2` only
  for the pre-31 `jim_*`/`ffmpeg_nvenc` ids, so the legacy keys are a Verify FAIL.
- NVENC stream `multipass` = `qres`: OBS's default (`nvenc-properties.c`, `nvenc_defaults_base`).
  Look-ahead stays off on purpose (extra delay and GPU work); OBS turns it on where supported.
- Global audio devices load only from `DesktopAudioDevice1` / `AuxAudioDevice1`
  (`frontend/widgets/OBSBasic_SceneCollections.cpp:1007-1012,1259-1264`): the collections
  carry both.
- Split recording happens only when `AdvOut/RecSplitFile` is true
  (`frontend/utility/AdvancedOutput.cpp:819-833`). Kept off: hybrid MP4 survives a crash.
- Encoder ids and keys: NVENC `rate_control` CBR/CQP/VBR/CQVBR, `preset` p1-p7, `tune`,
  `multipass`, `profile`, `bf`, `lookahead`, `adaptive_quantization`; AMF
  `h264_texture_amf`/`h265_texture_amf` (`rate_control`, `bitrate`, `cqp`, `keyint_sec`,
  `preset` quality/balanced/speed, `profile`, `bf`); QSV `obs_qsv11_v2`/`obs_qsv11_hevc`
  (`rate_control` CBR/VBR/CQP/ICQ, `target_usage` TU1-TU7, `cqp`, `profile`, `bframes`);
  x264 `obs_x264` (`rate_control` CBR/CRF, `preset`, `profile`, `crf`).
- Capability probe: OBS's own `obs-nvenc-test.exe`, `obs-amf-test.exe`, `obs-qsv-test.exe`
  in `bin\64bit`; fallback: GPU names from WMI.
- Stream presets record with the stream encoder (`RecEncoder=none`): a second NVENC session
  under heavy video-engine load died with a GPU engine timeout and froze OBS (0.3.0).
- libobs unescapes `\\`, `\r`, `\n` in INI values (`libobs/util/config-file.c` `unescape`):
  the template has no backslashes, existing values pass through unchanged, the smoke test
  writes `/` paths.
- Text labels: `flags: 1` (OBS_FONT_BOLD); `text_gdiplus_v2` kept (OBS 33 still loads it).
- Never touched: other profiles and collections, `global.ini`, `user.ini`.
- Packaged (MSIX) shells: AppData writes are redirected into the package LocalCache, and a
  child can lose the package identity (`GetCurrentPackageFullName` = 15700) yet keep the
  redirection, so detection confirms with a probe write.
- Windows PowerShell 5.1 binds an empty `$PSScriptRoot` in param defaults: default paths
  are resolved in the script body.
- Qt ignores a UI Automation `Select` on the Settings page list; `tools\Capture-Screenshots.ps1`
  posts WM_LBUTTONDOWN/UP at the item centre instead.
