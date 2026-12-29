#requires -Version 5.1
<#
.SYNOPSIS
OBS-Forge doctor (read-only): checks every installed OBS-Forge profile, the scene
collections, the encoder this PC really has, and the newest OBS log.

.DESCRIPTION
ok   = as installed
warn = changed in OBS or worth knowing; does not fail
FAIL = will break the stream or the colours; exit code 1
note = something not checked (no OBS found, no log yet)

-Json prints one compact JSON object instead (same exit codes):
{version, configRoot, obs, verdict: PASS|FAIL, fail, warn, checks: [{level, check, message}]}
An unknown argument is a usage error: exit 2 (with -Json: one envelope with error, fix, next).

.EXAMPLE
.\Verify.ps1 -Json
.EXAMPLE
.\Verify.ps1
.EXAMPLE
.\Verify.ps1 -ConfigRoot 'D:\Portable\obs-studio\config\obs-studio'
#>
[CmdletBinding()]
param(
    [string]$ConfigRoot = (Join-Path $env:APPDATA 'obs-studio'),
    [string]$ObsDir,
    [switch]$NoProbe,
    [switch]$Json,
    [Parameter(ValueFromRemainingArguments = $true)]
    [object[]]$Rest
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'lib\OBSForge.psm1') -Force
# .NET resolves a relative path against another folder than PowerShell does.
$ConfigRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigRoot)

$Unknown = Get-ForgeUnknownArgs $Rest
if ($Unknown.Count) {
    Write-ForgeUsageError -Json:$Json -Message "unknown argument(s): $($Unknown -join ' ')" `
        -Fix 'Verify.ps1 takes -ConfigRoot <dir>, -ObsDir <dir>, -NoProbe and -Json' `
        -Next 'powershell -NoProfile -ExecutionPolicy Bypass -File Verify.ps1 -Json'
    exit 2
}

$Families = Get-ForgeFamilies
$script:Fail = 0
$script:Warn = 0
$script:Checks = New-Object System.Collections.ArrayList

function Add-Check([string]$Level, [string]$Check, [string]$Msg) {
    [void]$script:Checks.Add([ordered]@{ level = $Level; check = $Check; message = $Msg })
    if ($Json) { return }
    $Tag = @{ ok = 'ok  '; warn = 'warn'; fail = 'FAIL'; note = 'note' }[$Level]
    Write-Host "$Tag $Msg"
}
function Ok([string]$Msg, [string]$Check = 'profile') { Add-Check 'ok' $Check $Msg }
function Warn([string]$Msg, [string]$Check = 'profile') { Add-Check 'warn' $Check $Msg; $script:Warn++ }
function Bad([string]$Msg, [string]$Check = 'profile') { Add-Check 'fail' $Check $Msg; $script:Fail++ }
function Note([string]$Msg, [string]$Check) { Add-Check 'note' $Check $Msg }

function Read-Json([string]$Path) {
    try { return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json }
    catch { return $null }
}
function Prop($Obj, [string]$Name) {
    # Property value or $null, without throwing on a missing key.
    if ($null -eq $Obj) { return $null }
    $P = $Obj.PSObject.Properties[$Name]
    if ($P) { return $P.Value }
    return $null
}

if (-not $Json) { Write-Host "OBS-Forge $(Get-ForgeVersion) verify: $ConfigRoot" }
if (Test-ForgePackaged) {
    Warn 'this process runs inside an app package (MSIX): it may see AppData files that OBS cannot - run Verify from a normal terminal, not one started by a packaged (MSIX) app such as an AI desktop app' 'package'
}

# Configured paths that no longer exist are named, not hidden behind a later check.
if ($ObsDir -and -not (Test-Path -LiteralPath $ObsDir)) {
    Warn "-ObsDir $ObsDir does not exist - looking for OBS in the usual places instead" 'obs'
}
$Obs = Find-ForgeObs $ObsDir
$ObsVersion = Get-ForgeObsVersion $Obs
if ($ObsVersion) {
    if ($ObsVersion -ge [version]'31.0') { Ok "OBS $ObsVersion" 'obs' }
    else { Bad "OBS $ObsVersion is older than 31 - the obs_nvenc_* encoders do not exist there; update OBS" 'obs' }
}
else { Note 'OBS install not found (portable OBS?) - encoder availability not checked' 'obs' }
$Caps = Get-ForgeCaps -ObsDir $Obs -NoProbe:$NoProbe

# Encoder id -> family, for profiles the user re-pointed in OBS.
$IdFamily = @{}
foreach ($F in $Families.Keys) {
    if ($Families[$F].H264) { $IdFamily[$Families[$F].H264] = $F }
    if ($Families[$F].Hevc) { $IdFamily[$Families[$F].Hevc] = $F }
}
foreach ($Legacy in 'jim_nvenc', 'jim_hevc_nvenc', 'ffmpeg_nvenc', 'obs_nvenc_av1_tex') { $IdFamily[$Legacy] = 'nvenc' }
$LegacyNvencKeys = @{ preset2 = 'preset'; psycho_aq = 'adaptive_quantization' }

$Installed = Get-ForgeInstalledProfile $ConfigRoot
if (-not (Test-Path -LiteralPath $ConfigRoot)) {
    Bad "config folder $ConfigRoot does not exist - start OBS once, or pass -ConfigRoot <your OBS config folder>" 'config'
}
elseif ($Installed.Count -eq 0) { Bad "no OBS-Forge profile in $ConfigRoot\basic\profiles - run Install.ps1" 'config' }

$Presets = @{}
foreach ($P in Get-ForgePreset) { $Presets[$P.Id] = $P }

foreach ($Prof in $Installed) {
    $Name = $Prof.Name
    $Dir = $Prof.Path
    $M = $Prof.Marker
    $Preset = $Presets[$Prof.Preset]
    if ($Prof.Legacy) { Warn "$Name was installed by 0.1.0 - run Install.ps1 to upgrade (keeps your account and hotkeys)" }

    $IniPath = Join-Path $Dir 'basic.ini'
    if (-not (Test-Path -LiteralPath $IniPath)) { Bad "$Name basic.ini missing"; continue }
    $Ini = ConvertFrom-ForgeIniText ([System.IO.File]::ReadAllText($IniPath))
    $Video = @{}; if ($Ini.Contains('Video')) { $Video = $Ini['Video'] }
    $Adv = @{}; if ($Ini.Contains('AdvOut')) { $Adv = $Ini['AdvOut'] }
    $Out = @{}; if ($Ini.Contains('Output')) { $Out = $Ini['Output'] }

    # Colour: the one thing that stops an 8-bit stream encoder from starting.
    $Fmt = $Video['ColorFormat']; $Space = $Video['ColorSpace']; $Range = $Video['ColorRange']
    if ($Fmt -eq 'NV12' -and $Space -eq '709' -and $Range -eq 'Partial') {
        Ok "$Name SDR 8-bit $Space/$Fmt/$Range white=$($Video['SdrWhiteLevel'])" 'colour'
    }
    else { Bad "$Name is $Space/$Fmt/$Range - the 8-bit stream encoder needs NV12/709/Partial (docs\HDR.md)" 'colour' }

    # Canvas / fps drift against the preset.
    if ($Preset) {
        $Want = "$($Preset.Width)x$($Preset.Height)@$($Preset.Fps)"
        $Have = "$($Video['OutputCX'])x$($Video['OutputCY'])@$($Video['FPSCommon'])"
        if ($Want -eq $Have) { Ok "$Name canvas $Have" 'canvas' } else { Warn "$Name canvas is $Have, preset is $Want (changed in OBS)" 'canvas' }
    }

    if ($Out['Mode'] -ne 'Advanced') { Warn "$Name output mode is $($Out['Mode']) - the pack's separate stream/record encoders need Advanced" 'output' }

    # Stream encoder.
    $StreamId = $Adv['Encoder']
    $Family = $IdFamily[$StreamId]
    $S = Read-Json (Join-Path $Dir 'streamEncoder.json')
    if (-not $S) { Bad "$Name streamEncoder.json missing or unreadable" 'stream' }
    else {
        $Prof_ = [string](Prop $S 'profile'); $Rc = [string](Prop $S 'rate_control'); $Kbps = Prop $S 'bitrate'
        $IsStreamPreset = (-not $Preset) -or ($Preset.Record -ne 'quality')
        if ($Prof_ -match '10') { Bad "$Name stream encoder profile $Prof_ is 10-bit - an SDR 8-bit canvas cannot feed it" 'stream' }
        elseif ($Rc -ne 'CBR' -and $IsStreamPreset) { Bad "$Name stream rate control is '$Rc' - Twitch/YouTube/Kick expect CBR" 'stream' }
        else { Ok "$Name stream $StreamId $Prof_ $Rc $Kbps kbps" 'stream' }
        if ($M -and $Kbps -and [int]$Kbps -ne [int]$M.streamKbps) { Warn "$Name stream bitrate $Kbps kbps, pack set $($M.streamKbps) (changed in OBS)" 'stream' }
        if ($Family -eq 'nvenc') {
            foreach ($K in $LegacyNvencKeys.Keys) {
                if ((Prop $S $K) -ne $null -and (Prop $S $LegacyNvencKeys[$K]) -eq $null) {
                    Bad "$Name streamEncoder.json uses '$K', which OBS 31+ ignores (it reads '$($LegacyNvencKeys[$K])') - run Install.ps1" 'stream'
                }
            }
        }
    }

    # Encoder availability on this PC.
    if ($Family) {
        $Avail = Test-ForgeEncoderAvailable $Family $Caps
        if ($Avail -eq $true) { Ok "$Name encoder $($Families[$Family].Label) available on this PC" 'encoder' }
        elseif ($Avail -eq $false -and $Caps.Source -eq 'obs-probe') {
            Bad "$Name uses $($Families[$Family].Label), which OBS's encoder probe does not find on this PC - run Install.ps1 (auto-detects) or Install.ps1 -Encoder <yours>" 'encoder'
        }
        elseif ($Avail -eq $false) {
            # Only a GPU-name guess (OBS not found): worth a warning, not proof.
            Warn "$Name uses $($Families[$Family].Label); no matching GPU name seen ($(@($Caps.Gpus) -join ', ')) - OBS not found, so not probed" 'encoder'
        }
    }
    elseif ($StreamId) { Warn "$Name stream encoder '$StreamId' is not one the pack knows" 'encoder' }

    # Record encoder.
    $RecId = $Adv['RecEncoder']
    if ($RecId -eq 'none') { Ok "$Name recording shares the stream encoder" 'record' }
    elseif ($RecId) {
        $R = Read-Json (Join-Path $Dir 'recordEncoder.json')
        if (-not $R) { Bad "$Name recordEncoder.json missing or unreadable (RecEncoder=$RecId)" 'record' }
        else {
            $RProf = [string](Prop $R 'profile')
            if ($RProf -match '10') { Bad "$Name record encoder profile $RProf is 10-bit - never on an SDR canvas" 'record' }
            else {
                $Q = Prop $R 'cqp'; if ($null -eq $Q) { $Q = Prop $R 'crf' }
                $Pr = Prop $R 'preset'; if ($null -eq $Pr) { $Pr = Prop $R 'target_usage' }
                Ok "$Name record $RecId $RProf $(Prop $R 'rate_control') $Q $Pr" 'record'
            }
            if ($IdFamily[$RecId] -eq 'nvenc') {
                foreach ($K in $LegacyNvencKeys.Keys) {
                    if ((Prop $R $K) -ne $null -and (Prop $R $LegacyNvencKeys[$K]) -eq $null) {
                        Bad "$Name recordEncoder.json uses '$K', which OBS 31+ ignores (it reads '$($LegacyNvencKeys[$K])') - run Install.ps1" 'record'
                    }
                }
            }
        }
    }
}

# Scene collections: a collection without global audio devices streams silence.
$SceneDir = Join-Path $ConfigRoot 'basic\scenes'
foreach ($C in (Get-ForgePreset | ForEach-Object { $_.Collection } | Select-Object -Unique)) {
    $Path = Join-Path $SceneDir "$C.json"
    if (-not (Test-Path -LiteralPath $Path)) { continue }
    $J = Read-Json $Path
    if (-not $J) { Bad "scene collection $C is not valid JSON" 'scenes'; continue }
    $Missing = @()
    if ($null -eq (Prop $J 'DesktopAudioDevice1')) { $Missing += 'Desktop Audio' }
    if ($null -eq (Prop $J 'AuxAudioDevice1')) { $Missing += 'Mic/Aux' }
    if ($Missing.Count) { Warn "scene collection $C has no $($Missing -join ' / ') - run Install.ps1 to add them, or add them in Settings -> Audio" 'scenes' }
    else { Ok "scene collection $C has Desktop Audio and Mic/Aux" 'scenes' }
}

# Newest OBS log.
$LogDir = Join-Path $ConfigRoot 'logs'
$Log = Get-ChildItem -LiteralPath $LogDir -Filter '*.txt' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $Log) {
    Note 'no OBS log yet - run OBS once, then Verify again' 'log'
}
else {
    $Text = Get-Content -LiteralPath $Log.FullName -Raw
    $Hits = @()
    if ($Text -match 'does not support 8-bit output of Rec\.?\s?2100') { $Hits += '8-bit Rec.2100' }
    if ($Text -match 'Cannot perform 10-bit encode') { $Hits += '10-bit on 8-bit encoder' }
    if ($Text -match 'output type .* failed to start') { $Hits += 'output failed to start' }
    if ($Text -match 'Failed to (create|initialize) (the )?encoder|encoder .* failed to initialize') { $Hits += 'encoder failed to initialize' }
    if ($Hits.Count -eq 0) { Ok "log $($Log.Name): no encoder or colour errors" 'log' }
    else { Bad "log $($Log.Name): $($Hits -join ', ')" 'log' }

    # The last video reset is what OBS ran with last.
    $Fmts = [regex]::Matches($Text, '(?m)^\S*\s*format:\s+(\S+)\s*$')
    $Yuv = [regex]::Matches($Text, 'YUV mode:\s+(.+)')
    if ($Fmts.Count -gt 0 -and $Yuv.Count -gt 0) {
        Ok "log last canvas $($Fmts[$Fmts.Count - 1].Groups[1].Value) / $($Yuv[$Yuv.Count - 1].Groups[1].Value.Trim())" 'log'
    }
    $Bits = [regex]::Matches($Text, 'bits_per_color=(\d+)')
    if ($Bits.Count -gt 0 -and [int]$Bits[$Bits.Count - 1].Groups[1].Value -ge 10) {
        Ok "display is HDR ($($Bits[$Bits.Count - 1].Groups[1].Value)-bit) - the OBS canvas stays SDR and tone-maps" 'log'
    }
}

$Verdict = 'PASS'
if ($script:Fail) { $Verdict = 'FAIL' }
if ($Json) {
    $ObsText = $null
    if ($ObsVersion) { $ObsText = "$ObsVersion" }
    $Doc = [ordered]@{
        version = Get-ForgeVersion; configRoot = $ConfigRoot; obs = $ObsText
        verdict = $Verdict; fail = $script:Fail; warn = $script:Warn; checks = @($script:Checks)
    }
    [Console]::Out.WriteLine(($Doc | ConvertTo-Json -Compress -Depth 4))
    if ($script:Fail) { exit 1 }
    exit 0
}

Write-Host ''
if ($script:Fail -eq 0) {
    $W = ''
    if ($script:Warn) { $W = " ($script:Warn warning(s))" }
    Write-Host "Verify: PASS$W"
    exit 0
}
Write-Host "Verify: $script:Fail check(s) failed"
exit 1
