# Quality assessment

How good the current version really is, scored from evidence. "Done" means the
tasks are finished; this file says whether the result is good. Re-assess after
every release or any change that touches what is scored here.

Version: 0.5.0
Commit: ca17bb3242f0
Date: 2026-12-22
Assessor: claude-opus-5-6; scores from the gate on both shells, the OBS 33.0.3 source and the recorded 0.3.1 runtime smoke and 0.4.0 release checks
Verdict: usable-with-gaps
Bar: OBS's own Auto-Configuration Wizard on a fresh install, and the public streamer preset packs (StreamElements / OBS.Live style setups)

| Dimension | Score | Evidence |
|---|---|---|
| Works as asked (profiles + collection for the PC's encoder, one step) | 4 | cmd: tests/Run-Tests.ps1 PASS on pwsh 7.7.1 and Windows PowerShell 5.1 (every preset x every family, install / re-run / -Force / upgrade from 0.1.0 / uninstall); run: Runtime-Smoke -Preset all in real OBS 33.0.3 NVENC at 0.3.1, every preset recorded with the logged settings equal to the JSON (no encoder output change since) |
| Output quality (encoder settings against the bar) | 4 | run: (recorded at 0.3.1, not re-run here) OBS 33.0.3 log shows P5/CBR H.264 High or HEVC Main for stream presets and HEVC CQP 18 for record presets; seen: (recorded at 0.2.0) recorded frames with centred labels in 16:9 and 9:16; bitrates follow Twitch and YouTube published tables; 0.5.0 stream `multipass` equals OBS's default (nvenc-properties.c, tag 33.0.3), not yet run in OBS |
| AMD AMF and Intel Quick Sync presets | 3 | cmd: the suite builds every preset for amf and qsv, installs all of them (-Encoder amf / qsv) and Verify passes them; keys come from OBS 33.0.2 source (texture-amf.cpp, obs-qsv11.c). Gap: never encoded by OBS on such a GPU |
| Robustness (drift, bad input, packaged shells, foreign profiles) | 4 | cmd: drift cases (legacy keys, HDR canvas, missing JSON, log errors) fail Verify with exit 1; usage errors exit 2 before any write; packaged-shell guard refuses AppData writes; foreign profiles are skipped (all in the suite) |
| Agent and script surface | 4 | cmd: Verify.ps1 -Json and Install.ps1 -List -Json parse, verdict matches exit code, stderr empty, under 8 KB with every preset; AGENTS.md flags checked against the real parameters by the suite; run: Verify.ps1 -Json on this PC's real config (read-only) PASS, 1 warning (packaged shell) |
| Install, docs and packaging | 4 | cmd: tools/Build-Release.ps1 inside the suite builds a zip with the runtime files and without tests, records or maintainer docs; run: v0.4.0 release asset (sha256 equal to the local build) installed every preset and verified PASS from the download on pwsh and 5.1; CI verify (both shells) and CodeQL green on 48dcc62, open alerts 0 |

Scores: 1 broken, 2 works in part, 3 works with clear gaps, 4 good with small
gaps, 5 matches the bar. A 4 or 5 needs evidence from running, seeing or
comparing the result, not from reading the code. The verdict can be no better
than the lowest score allows.

## Weakest points
- AMD and Intel users get presets whose encoder keys were never run on their hardware.
- Not yet re-proven on OBS 33.1 (beta out; 33.0.3 is the tested stable).

## Not checked
- Runtime smoke for 0.5.0: it launches OBS and encodes; this pass allowed no app launches (PLAN N1). `qres` itself ran in OBS 33.0.3 as the Record presets' setting.
- A real install into this PC's live OBS config: the live config was not to change in this pass, and the agent shell is packaged. Verify on the live config (read-only) passes with the 0.3.0-generated profiles.

## Next to raise the score
- One Runtime-Smoke -Preset all run on an AMD and an Intel GPU (PLAN Q1).
