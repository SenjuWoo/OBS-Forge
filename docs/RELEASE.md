# Release (maintainer steps)

The one release path. Not shipped in the zip.

1. Bump `PackVersion` in `lib/OBSForge.psm1` (the only version file) and add the
   `## <version> (<date>)` entry at the top of `CHANGELOG.md`.
2. Gate on both shells, exit 0 (the workflow runs the same suite on both):
   `pwsh -NoProfile -File tests/Run-Tests.ps1` and
   `powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`.
   When encoder or config output changed, also `tests\Runtime-Smoke.ps1 -Preset all`
   (starts a real OBS and encodes; needs OBS closed).
3. Commit, push `main`. Wait until the `verify` workflow (powershell and pwsh legs) and
   CodeQL succeed on that exact SHA. Check alerts (Dependabot, code scanning, secret
   scanning) are zero.
4. `tools\Build-Release.ps1 -Ref <sha>` builds `dist\OBS-Forge-<version>.zip` (runtime files
   only; it fails on a missing or extra file) and prints its sha256.
5. `git tag v<version> <sha>`, push the tag, `gh release create v<version>` with the zip.
   Never move a published tag or replace a published asset; a mistake is a new patch version.
6. Download the asset from the release, compare its sha256 with step 4, unzip it to a temp
   folder and run from there: `Install.ps1 -ConfigRoot <temp> -Preset all -IgnoreRunning`,
   then `Verify.ps1 -ConfigRoot <temp>` (exit 0).
7. Update `STATE.md` (version, last known good) and re-assess `QUALITY.md` (version, commit,
   scores from what was run); the bundle's `quality_record.py check` must exit 0.
8. Install on this PC: with OBS closed, from a normal terminal (not one started by a
   packaged app), run `Install.cmd` (or `Install.ps1`) from the downloaded release, then
   `Verify.ps1` against the real config: PASS. The pack has no other installed copy.
