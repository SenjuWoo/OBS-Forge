#requires -Version 5.1
<#
OBS-Forge test suite. No dependencies; runs under Windows PowerShell 5.1 and PowerShell 7.

    powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
    pwsh -NoProfile -File tests/Run-Tests.ps1

Every install/verify/uninstall runs the real script in a child process of the same
PowerShell edition against a throw-away config root, so exit codes are tested too.
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Fixtures = Join-Path $PSScriptRoot 'fixtures\v0.1.0'
Import-Module (Join-Path $Root 'lib\OBSForge.psm1') -Force

$Host_ = (Get-Process -Id $PID).Path
$Work = Join-Path ([System.IO.Path]::GetTempPath()) ("obsforge-tests-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$env:OBSFORGE_BACKUP_ROOT = Join-Path $Work 'backups'
$env:OBSFORGE_LOG_DIR = Join-Path $Work 'logs'
# A GPU no family matches, like a CI runner: results must not depend on this PC's GPU.
$env:OBSFORGE_GPU_NAMES = 'Microsoft Basic Display Adapter'

$script:Pass = 0
$script:Failures = New-Object System.Collections.ArrayList
$script:Current = ''

function Test-Case([string]$Name, [scriptblock]$Body) {
    $script:Current = $Name
    try { & $Body }
    catch { [void]$script:Failures.Add("$Name :: threw: $($_.Exception.Message)") }
}
function Assert([bool]$Cond, [string]$Msg) {
    if ($Cond) { $script:Pass++ } else { [void]$script:Failures.Add("$($script:Current) :: $Msg") }
}
function AssertEq($Expected, $Actual, [string]$Msg) {
    Assert ("$Expected" -eq "$Actual") "$Msg (expected '$Expected', got '$Actual')"
}
function New-Root([string]$Name) {
    $R = Join-Path $Work $Name
    New-Item -ItemType Directory -Force -Path $R | Out-Null
    return $R
}
function Invoke-Script([string]$Script, [string[]]$Arguments) {
    $Args_ = @('-NoProfile', '-NonInteractive')
    if ($Host_ -match 'powershell\.exe$') { $Args_ += @('-ExecutionPolicy', 'Bypass') }
    $Args_ += @('-File', (Join-Path $Root $Script)) + $Arguments
    $Out = & $Host_ @Args_ 2>&1 | Out-String
    return @{ Code = $LASTEXITCODE; Out = $Out }
}
function Invoke-ScriptSplit([string]$Script, [string[]]$Arguments) {
    # Like Invoke-Script, but stdout and stderr apart (the -Json contract keeps stderr empty).
    $Args_ = @('-NoProfile', '-NonInteractive')
    if ($Host_ -match 'powershell\.exe$') { $Args_ += @('-ExecutionPolicy', 'Bypass') }
    $Args_ += @('-File', (Join-Path $Root $Script)) + $Arguments
    $ErrFile = Join-Path $Work ('stderr-' + [guid]::NewGuid().ToString('N') + '.txt')
    # 5.1 turns native stderr into error records; 'Stop' would throw on the first line.
    $ErrorActionPreference = 'Continue'
    $Out = & $Host_ @Args_ 2> $ErrFile | Out-String
    $Code = $LASTEXITCODE
    $Err = ''
    if (Test-Path -LiteralPath $ErrFile) { $Err = [System.IO.File]::ReadAllText($ErrFile); Remove-Item -LiteralPath $ErrFile -Force }
    return @{ Code = $Code; Out = $Out.Trim(); Err = $Err.Trim(); Bytes = [System.Text.Encoding]::UTF8.GetByteCount($Out) }
}
function Read-Json([string]$Path) { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json }
function Read-Ini([string]$Path) { ConvertFrom-ForgeIniText ([System.IO.File]::ReadAllText($Path)) }
function Norm([string]$T) { return ($T.TrimStart([char]0xFEFF) -replace "`r`n", "`n").TrimEnd() }

# A probe result like an RTX 40 card, so builds are deterministic on any machine.
$CapsNv = [ordered]@{ Source = 'obs-probe'; Gpus = @('Test GPU')
    nvenc = @{ Ok = $true; Hevc = $true; HevcBframes = 5; H264Bframes = 7 }
    amf = @{ Ok = $false; Hevc = $false }; qsv = @{ Ok = $false; Hevc = $false } }
$CapsNoHevc = [ordered]@{ Source = 'obs-probe'; Gpus = @('Old GPU')
    nvenc = @{ Ok = $true; Hevc = $false; HevcBframes = 0; H264Bframes = 0 }
    amf = @{ Ok = $false; Hevc = $false }; qsv = @{ Ok = $false; Hevc = $false } }
$CapsNone = [ordered]@{ Source = 'none'; Gpus = @()
    nvenc = @{ Ok = $false; Hevc = $false; HevcBframes = 0; H264Bframes = 0 }
    amf = @{ Ok = $false; Hevc = $false }; qsv = @{ Ok = $false; Hevc = $false } }

# ---------------------------------------------------------------------------------------
Test-Case 'preset catalogue is valid' {
    $All = @(Get-ForgePreset)
    Assert ($All.Count -ge 9) "expected at least 9 presets, got $($All.Count)"
    AssertEq $All.Count (@($All | ForEach-Object { $_.Id } | Select-Object -Unique)).Count 'preset ids are unique'
    AssertEq $All.Count (@($All | ForEach-Object { $_.Name } | Select-Object -Unique)).Count 'preset names are unique'
    foreach ($P in $All) {
        Assert ($P.Name.StartsWith('OBS-Forge ')) "$($P.Id) name prefix"
        Assert (@(24, 25, 30, 48, 50, 60) -contains $P.Fps) "$($P.Id) fps $($P.Fps)"
        Assert (($P.Width % 2) -eq 0 -and ($P.Height % 2) -eq 0) "$($P.Id) even resolution"
        Assert (@('h264', 'hevc') -contains $P.StreamCodec) "$($P.Id) stream codec"
        Assert (@('light', 'quality') -contains $P.Record) "$($P.Id) record mode"
        Assert ($P.StreamKbps -ge 1000 -and $P.StreamKbps -le 51000) "$($P.Id) bitrate range"
        Assert ([bool]$P.Collection) "$($P.Id) collection"
    }
    AssertEq '1080p60,1080p30' ((Get-ForgePreset 'recommended' | ForEach-Object { $_.Id }) -join ',') 'recommended = the 0.1.0 pair'
    AssertEq '720p60,1080p60' ((Get-ForgePreset '720p60,OBS-Forge 1080p60,720p60' | ForEach-Object { $_.Id }) -join ',') 'ids, names, de-dup'
    $Threw = $false; try { Get-ForgePreset 'nope' | Out-Null } catch { $Threw = $true }
    Assert $Threw 'unknown preset throws'
}

Test-Case 'golden: 1080p60/1080p30 NVENC match 0.1.0 except the fixed keys' {
    foreach ($Id in '1080p60', '1080p30') {
        $P = Get-ForgePreset $Id
        $B = Get-ForgeProfileBuild $P 'nvenc' $CapsNv
        $Dir = Join-Path $Fixtures "profiles\$($P.Name)"
        # 0.3.0: the replay buffer / recording shares the stream encode (one video encode), so the only
        # basic.ini difference is RecEncoder and there is no recordEncoder.json any more.
        $Golden = (Norm ([System.IO.File]::ReadAllText((Join-Path $Dir 'basic.ini')))) -replace 'RecEncoder=obs_nvenc_hevc_tex', 'RecEncoder=none'
        AssertEq $Golden (Norm (ConvertTo-ForgeIniText $B.Ini)) "$Id basic.ini identical to 0.1.0 except RecEncoder"
        Assert ($null -eq $B.Record) "$Id has no separate record encoder"
        foreach ($Pair in @(,@('streamEncoder.json', $B.Stream))) {
            $Old = Read-Json (Join-Path $Dir $Pair[0])
            $New = (ConvertTo-ForgeJson $Pair[1]) | ConvertFrom-Json
            foreach ($Prop in $Old.PSObject.Properties) {
                $Key = $Prop.Name
                if ($Key -eq 'preset2') { $Key = 'preset' }
                if ($Key -eq 'psycho_aq') { $Key = 'adaptive_quantization' }
                if ($Key -eq 'multipass') { continue }   # 0.5.0: OBS's own default instead of 'disabled'
                AssertEq $Prop.Value $New.$Key "$Id $($Pair[0]) $($Prop.Name)->$Key"
            }
            AssertEq 'qres' $New.multipass "$Id two-pass rate control"
            Assert ($null -eq $New.PSObject.Properties['preset2']) "$Id $($Pair[0]) has no legacy preset2"
            Assert ($null -eq $New.PSObject.Properties['psycho_aq']) "$Id $($Pair[0]) has no legacy psycho_aq"
        }
    }
}

Test-Case 'every preset builds for every encoder family' {
    foreach ($P in Get-ForgePreset) {
        foreach ($F in 'nvenc', 'amf', 'qsv', 'x264') {
            $B = Get-ForgeProfileBuild $P $F $CapsNv
            AssertEq $P.Name $B.Ini['General']['Name'] "$($P.Id)/$F name"
            AssertEq 'NV12/709/Partial' ("{0}/{1}/{2}" -f $B.Ini['Video']['ColorFormat'], $B.Ini['Video']['ColorSpace'], $B.Ini['Video']['ColorRange']) "$($P.Id)/$F colour"
            AssertEq "$($P.Width)x$($P.Height)" ("{0}x{1}" -f $B.Ini['Video']['OutputCX'], $B.Ini['Video']['OutputCY']) "$($P.Id)/$F canvas"
            AssertEq $B.StreamPlan.Id $B.Ini['AdvOut']['Encoder'] "$($P.Id)/$F stream encoder id"
            AssertEq $B.RecordPlan.Id $B.Ini['AdvOut']['RecEncoder'] "$($P.Id)/$F record encoder id"
            AssertEq 'CBR' $B.Stream.rate_control "$($P.Id)/$F stream CBR"
            AssertEq 2 $B.Stream.keyint_sec "$($P.Id)/$F 2 s keyframes"
            Assert (-not ($B.Stream.Contains('preset2') -or $B.Stream.Contains('psycho_aq'))) "$($P.Id)/$F no legacy NVENC keys"
            Assert ("$($B.Stream.profile)" -notmatch '10') "$($P.Id)/$F stream 8-bit"
            if ($B.Record) { Assert ("$($B.Record.profile)" -notmatch '10') "$($P.Id)/$F record 8-bit" }
            if ($F -eq 'x264') {
                AssertEq 'obs_x264' $B.StreamPlan.Id "$($P.Id) x264 stream id"
                AssertEq 'h264' $B.StreamPlan.Codec "$($P.Id) x264 has no HEVC"
                AssertEq $P.H264Kbps $B.StreamPlan.Kbps "$($P.Id) x264 falls back to H264Kbps"
                if ($P.Record -eq 'light') { AssertEq 'none' $B.RecordPlan.Id "$($P.Id) x264 light recording shares the stream encoder"; Assert ($null -eq $B.Record) 'no record json' }
            }
            else {
                AssertEq $P.StreamCodec $B.StreamPlan.Codec "$($P.Id)/$F stream codec kept"
                if ($P.Record -eq 'light') {
                    AssertEq 'none' $B.RecordPlan.Id "$($P.Id)/$F streaming preset records with the stream encoder"
                    Assert ($null -eq $B.Record) "$($P.Id)/$F no record json"
                }
                else { AssertEq 'hevc' $B.RecordPlan.Codec "$($P.Id)/$F records HEVC" }
            }
        }
    }
    $Ids = @{ nvenc = 'obs_nvenc_h264_tex'; amf = 'h264_texture_amf'; qsv = 'obs_qsv11_v2'; x264 = 'obs_x264' }
    foreach ($F in $Ids.Keys) { AssertEq $Ids[$F] (Get-ForgeProfileBuild (Get-ForgePreset '1080p60') $F $CapsNv).StreamPlan.Id "$F H.264 id" }
    $Yt = Get-ForgeProfileBuild (Get-ForgePreset 'youtube-1080p60') 'nvenc' $CapsNv
    AssertEq 'obs_nvenc_hevc_tex' $Yt.StreamPlan.Id 'YouTube streams HEVC on NVENC'
    AssertEq 'main' $Yt.Stream.profile 'YouTube HEVC is 8-bit main'
    AssertEq 2 $Yt.Stream.bf 'HEVC B-frames when the probe reports them'
    $Rec = Get-ForgeProfileBuild (Get-ForgePreset 'record-1440p60') 'nvenc' $CapsNv
    AssertEq 18 $Rec.Record.cqp 'record preset CQ 18'
    AssertEq 'p5' $Rec.Record.preset 'record preset p5'
    AssertEq '1920x1080' $Rec.Ini['AdvOut']['RescaleRes'] 'record-1440p60 streams at 1080p'
    AssertEq 'true' $Rec.Ini['AdvOut']['UseRescale'] 'rescale on'
}

Test-Case 'capability fallbacks' {
    $B = Get-ForgeProfileBuild (Get-ForgePreset 'youtube-1440p60') 'nvenc' $CapsNoHevc
    AssertEq 'h264' $B.StreamPlan.Codec 'no HEVC -> H.264 stream'
    AssertEq 34000 $B.StreamPlan.Kbps 'no HEVC -> H.264 bitrate'
    AssertEq 'none' $B.RecordPlan.Id 'streaming preset shares the stream encoder'
    AssertEq 'obs_nvenc_h264_tex' (Get-ForgeProfileBuild (Get-ForgePreset 'record-1440p60') 'nvenc' $CapsNoHevc).RecordPlan.Id 'no HEVC -> H.264 recording'
    $Q = Get-ForgeProfileBuild (Get-ForgePreset 'record-1080p60') 'nvenc' $CapsNoHevc
    AssertEq 0 $Q.Record.bf 'no B-frames when the probe reports none'
    $U = Get-ForgeProfileBuild (Get-ForgePreset 'record-1080p60') 'nvenc' $CapsNone
    AssertEq 0 $U.Record.bf 'unknown caps -> safe HEVC B-frames 0'
    AssertEq 'x264' (Select-ForgeEncoder $CapsNone) 'nothing detected -> x264'
    AssertEq 'nvenc' (Select-ForgeEncoder $CapsNv) 'NVENC first'
    $Amf = [ordered]@{ Source = 'obs-probe'; nvenc = @{ Ok = $false }; amf = @{ Ok = $true; Hevc = $true }; qsv = @{ Ok = $true; Hevc = $true } }
    AssertEq 'amf' (Select-ForgeEncoder $Amf) 'AMF before Quick Sync'
    AssertEq $false (Test-ForgeEncoderAvailable 'nvenc' $Amf) 'NVENC unavailable on AMD'
    AssertEq $true (Test-ForgeEncoderAvailable 'x264' $CapsNone) 'x264 always available'
    AssertEq '' "$(Test-ForgeEncoderAvailable 'nvenc' $CapsNone)" 'nothing probed -> unknown, not unavailable'
}

Test-Case 'INI merge keeps user keys, hotkeys and soft settings' {
    $Existing = ConvertFrom-ForgeIniText "[General]`r`nName=X`r`n[Audio]`r`nMonitoringDeviceId=mine`r`n[Video]`r`nColorSpace=2100PQ`r`n[Hotkeys]`r`nOBSBasic.StartStreaming={""bindings"":[]}`r`n"
    $T = (Get-ForgeProfileBuild (Get-ForgePreset '1080p60') 'nvenc' $CapsNv).Ini
    $M = Merge-ForgeIni $Existing $T
    AssertEq 'mine' $M['Audio']['MonitoringDeviceId'] 'soft key kept'
    AssertEq '709' $M['Video']['ColorSpace'] 'enforced key re-applied'
    AssertEq 'OBS-Forge 1080p60' $M['General']['Name'] 'name enforced'
    Assert ($M.Contains('Hotkeys')) 'hotkeys section kept'
    $Round = ConvertFrom-ForgeIniText (ConvertTo-ForgeIniText $M)
    AssertEq '{"bindings":[]}' $Round['Hotkeys']['OBSBasic.StartStreaming'] 'hotkey value survives a round trip'
}

Test-Case 'scene collection: audio, game capture, centred labels, canvas-relative' {
    foreach ($Case in @(@('OBS-Forge', 1920, 1080), @('OBS-Forge Vertical', 1080, 1920))) {
        $J = (New-ForgeCollection $Case[0] $Case[1] $Case[2]) | ConvertFrom-Json
        AssertEq $Case[0] $J.name "$($Case[0]) name"
        AssertEq 'wasapi_output_capture' $J.DesktopAudioDevice1.id 'desktop audio device'
        AssertEq 'default' $J.DesktopAudioDevice1.settings.device_id 'desktop audio = default device'
        AssertEq 'wasapi_input_capture' $J.AuxAudioDevice1.id 'mic device'
        AssertEq 'Starting Soon,Live,BRB,Ending' (($J.scene_order | ForEach-Object { $_.name }) -join ',') 'scene order'
        $Uuids = @($J.sources | ForEach-Object { $_.uuid }) + $J.DesktopAudioDevice1.uuid + $J.AuxAudioDevice1.uuid
        AssertEq $Uuids.Count (@($Uuids | Select-Object -Unique)).Count 'unique uuids'
        $Live = $J.sources | Where-Object { $_.name -eq 'Live' }
        $GameItem = $Live.settings.items | Where-Object { $_.name -eq 'Game Capture' }
        Assert ($null -ne $GameItem) 'Live has Game Capture'
        AssertEq 2 $GameItem.bounds_type 'game capture fits the canvas'
        AssertEq 'any_fullscreen' ($J.sources | Where-Object { $_.name -eq 'Game Capture' }).settings.capture_mode 'captures any fullscreen app'
        foreach ($S in 'Starting Soon', 'BRB', 'Ending') {
            $Item = ($J.sources | Where-Object { $_.name -eq $S }).settings.items | Where-Object { $_.name -eq "$S Text" }
            AssertEq 0 $Item.align "$S label origin centred"
            AssertEq ($Case[1] / 2) $Item.pos.x "$S label x centre"
            AssertEq ($Case[2] / 2) $Item.pos.y "$S label y centre"
            Assert ([math]::Abs($Item.pos_rel.x) -lt 1e-6 -and [math]::Abs($Item.pos_rel.y) -lt 1e-6) "$S relative position is the centre"
        }
        $Bg = ($J.sources | Where-Object { $_.name -eq 'BRB' }).settings.items | Where-Object { $_.name -eq 'BRB Background' }
        AssertEq 1 $Bg.bounds_type 'background stretched'
        Assert ([math]::Abs($Bg.bounds_rel.y - 2) -lt 1e-6) 'background spans the canvas height'
        Assert ([math]::Abs($Bg.bounds_rel.x - (2.0 * $Case[1] / $Case[2])) -lt 1e-5) 'background spans the canvas width'
        Assert ((New-ForgeCollection $Case[0] $Case[1] $Case[2]) -eq (New-ForgeCollection $Case[0] $Case[1] $Case[2])) 'deterministic'
    }
}

Test-Case 'a relative -ConfigRoot and a locked file never lose a profile' {
    $R = New-Root 'relative'
    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', '1080p60', '-IgnoreRunning'))
    $D = Join-Path $R 'basic\profiles\OBS-Forge 1080p60'
    Push-Location (Split-Path -Parent $R)
    try { $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', ('.\' + (Split-Path -Leaf $R)), '-NoProbe', '-Encoder', 'x264', '-Preset', '1080p60', '-Force', '-IgnoreRunning') }
    finally { Pop-Location }
    AssertEq 0 $I.Code "relative install exit`n$($I.Out)"
    AssertEq 'obs_x264' (Read-Ini (Join-Path $D 'basic.ini'))['AdvOut']['Encoder'] "the relative path wrote the real profile`n$($I.Out)"
    $Lock = [System.IO.File]::Open((Join-Path $D 'streamEncoder.json'), 'Open', 'Read', 'Read')
    try { $L = Invoke-ScriptSplit 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', '1080p60', '-Force', '-IgnoreRunning') }
    finally { $Lock.Close() }
    Assert ($L.Code -ne 0 -and "$($L.Out)$($L.Err)" -match 'could not write') "a file it could not write is a named failure`n$($L.Out)$($L.Err)"
    Assert (Test-Path -LiteralPath (Join-Path $D 'streamEncoder.json')) 'the locked file is still there'
    Assert (-not @(Get-ChildItem -LiteralPath $D -Filter '*.forge-tmp').Count) 'no temp file is left'
}

Test-Case 'clean install, verify, re-run, force, encoder switch' {
    $R = New-Root 'clean'
    $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-IgnoreRunning')
    AssertEq 0 $I.Code "install exit`n$($I.Out)"
    foreach ($N in 'OBS-Forge 1080p60', 'OBS-Forge 1080p30') {
        $D = Join-Path $R "basic\profiles\$N"
        foreach ($F in 'basic.ini', 'streamEncoder.json', 'obs-forge.json') { Assert (Test-Path -LiteralPath (Join-Path $D $F)) "$N/$F written" }
        Assert (-not (Test-Path -LiteralPath (Join-Path $D 'recordEncoder.json'))) "$N records with the stream encoder (no recordEncoder.json)"
        AssertEq 'none' (Read-Ini (Join-Path $D 'basic.ini'))['AdvOut']['RecEncoder'] "$N RecEncoder=none"
        AssertEq (Get-ForgeVersion) (Read-Json (Join-Path $D 'obs-forge.json')).version "$N marker version"
        $Bytes = [System.IO.File]::ReadAllBytes((Join-Path $D 'basic.ini'))
        Assert ($Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) "$N basic.ini has the UTF-8 BOM OBS writes"
    }
    Assert (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\OBS-Forge.json')) 'collection written'
    Assert (-not (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\OBS-Forge Vertical.json'))) 'vertical collection only with the vertical preset'

    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 0 $V.Code "verify exit`n$($V.Out)"
    Assert ($V.Out -match 'Verify: PASS') 'verify says PASS'
    Assert ($V.Out -match 'warn OBS-Forge 1080p60 uses NVIDIA NVENC; no matching GPU name') "a GPU-name guess is a warning, not a FAIL`n$($V.Out)"

    $Auto = New-Root 'auto'
    $env:OBSFORGE_GPU_NAMES = 'AMD Radeon RX 7800 XT'
    $A = Invoke-Script 'Install.ps1' @('-ConfigRoot', $Auto, '-NoProbe', '-Preset', '1080p60', '-IgnoreRunning')
    $env:OBSFORGE_GPU_NAMES = 'Microsoft Basic Display Adapter'
    AssertEq 'h264_texture_amf' (Read-Ini (Join-Path $Auto 'basic\profiles\OBS-Forge 1080p60\basic.ini'))['AdvOut']['Encoder'] "auto picks AMF from an AMD GPU name`n$($A.Out)"
    Assert ($A.Out -match 'Profile menu -> OBS-Forge 1080p60\.\s+Scene Collection menu -> OBS-Forge\.') "one preset names its profile and collection`n$($A.Out)"
    $B = Invoke-Script 'Install.ps1' @('-ConfigRoot', (New-Root 'auto2'), '-NoProbe', '-Preset', '1080p60', '-IgnoreRunning')
    Assert ($B.Out -match 'encoder: x264 \(CPU\)') "auto falls back to x264 with no known GPU`n$($B.Out)"

    $Again = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-IgnoreRunning')
    AssertEq 0 $Again.Code 're-run exit'
    Assert ($Again.Out -match 'skipped:\s+OBS-Forge 1080p60') "re-run skips an up-to-date profile`n$($Again.Out)"

    $Forced = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Force', '-IgnoreRunning')
    Assert ($Forced.Out -match 'reapplied:\s+OBS-Forge 1080p60') "-Force re-applies`n$($Forced.Out)"

    $Amd = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'amf', '-Preset', '1080p60', '-IgnoreRunning')
    Assert ($Amd.Out -match 'reapplied:\s+OBS-Forge 1080p60 \(encoder nvenc -> amf\)') "encoder switch re-applies`n$($Amd.Out)"
    AssertEq 'h264_texture_amf' (Read-Ini (Join-Path $R 'basic\profiles\OBS-Forge 1080p60\basic.ini'))['AdvOut']['Encoder'] 'AMF stream encoder written'
}

Test-Case 'all presets install with x264 and verify' {
    $R = New-Root 'all-x264'
    $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'x264', '-Preset', 'all', '-IgnoreRunning')
    AssertEq 0 $I.Code "install all exit`n$($I.Out)"
    AssertEq (@(Get-ForgePreset).Count) (@(Get-ForgeInstalledProfile $R).Count) 'every preset installed'
    Assert (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\OBS-Forge Vertical.json')) 'vertical collection written'
    $D = Join-Path $R 'basic\profiles\OBS-Forge 1080p60'
    Assert (-not (Test-Path -LiteralPath (Join-Path $D 'recordEncoder.json'))) 'x264 light: no recordEncoder.json'
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 0 $V.Code "verify all exit`n$($V.Out)"
    $L = Invoke-Script 'Install.ps1' @('-List', '-NoProbe')
    AssertEq 0 $L.Code 'list exit'
    Assert ($L.Out -match 'youtube-1440p60') 'list shows presets'
}

Test-Case 'all presets install with AMF and Quick Sync and verify' {
    foreach ($Fam in 'amf', 'qsv') {
        $R = New-Root "all-$Fam"
        $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', $Fam, '-Preset', 'all', '-IgnoreRunning')
        AssertEq 0 $I.Code "$Fam install all exit`n$($I.Out)"
        $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
        AssertEq 0 $V.Code "$Fam verify all exit`n$($V.Out)"
        Assert ($V.Out -notmatch 'FAIL') "$Fam verify has no FAIL`n$($V.Out)"
    }
}

Test-Case 'verify catches drift without crashing' {
    $R = New-Root 'drift'
    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', '1080p60,1080p30,record-1080p60', '-IgnoreRunning'))
    $D = Join-Path $R 'basic\profiles\OBS-Forge Record 1080p60'
    $Rec = Read-Json (Join-Path $D 'recordEncoder.json')

    # What OBS 33 writes after the user presses OK in Settings: new keys, no preset2.
    Set-Content -LiteralPath (Join-Path $D 'recordEncoder.json') -Value ('{ "rate_control": "CQP", "cqp": 16, "profile": "main", "preset": "' + $Rec.preset + '" }')
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 0 $V.Code "OBS-rewritten JSON passes`n$($V.Out)"
    Assert ($V.Out -notmatch 'null-valued') 'no crash on a JSON without preset2'

    # A 0.1.0-style legacy key is reported as a FAIL, not an exception.
    Set-Content -LiteralPath (Join-Path $D 'recordEncoder.json') -Value ('{ "rate_control": "CQP", "cqp": 18, "profile": "main", "preset2": "' + $Rec.preset + '" }')
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 1 $V.Code 'legacy key fails'
    Assert ($V.Out -match "FAIL .*preset2.*OBS 31\+ ignores") "legacy key message`n$($V.Out)"

    Remove-Item -LiteralPath (Join-Path $D 'recordEncoder.json')
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 1 $V.Code 'missing record JSON fails'
    Assert ($V.Out -match 'FAIL .*recordEncoder.json missing') 'missing record JSON message'

    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', '1080p60,1080p30,record-1080p60', '-Force', '-IgnoreRunning'))
    $D = Join-Path $R 'basic\profiles\OBS-Forge 1080p60'
    $Ini = Join-Path $D 'basic.ini'
    $T = [System.IO.File]::ReadAllText($Ini) -replace 'ColorSpace=709', 'ColorSpace=2100PQ' -replace 'ColorFormat=NV12', 'ColorFormat=P010'
    [System.IO.File]::WriteAllText($Ini, $T)
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 1 $V.Code 'HDR canvas fails'
    Assert ($V.Out -match 'FAIL OBS-Forge 1080p60 is 2100PQ/P010') 'HDR canvas message'

    # Log: the LAST video reset is reported.
    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Force', '-IgnoreRunning'))
    New-Item -ItemType Directory -Force -Path (Join-Path $R 'logs') | Out-Null
    $Log = @(
        '10:00:00.000: video settings reset:', '10:00:00.000: 	format:                   I444', '10:00:00.000: 	YUV mode:                 sRGB/Full',
        '10:00:05.000: video settings reset:', '10:00:05.000: 	format:                   NV12', '10:00:05.000: 	YUV mode:                 Rec. 709/Partial'
    ) -join "`r`n"
    Set-Content -LiteralPath (Join-Path $R 'logs\2026-01-01 10-00-00.txt') -Value $Log
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 0 $V.Code "clean log passes`n$($V.Out)"
    Assert ($V.Out -match 'last canvas NV12 / Rec\. 709/Partial') "reports the last reset`n$($V.Out)"
    Add-Content -LiteralPath (Join-Path $R 'logs\2026-01-01 10-00-00.txt') -Value '10:00:09.000: [obs-nvenc] NVENC Error: Cannot perform 10-bit encode on this encoder'
    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 1 $V.Code 'NVENC 10-bit error fails'
}

Test-Case 'upgrade from 0.1.0 keeps account, hotkeys, user settings and scenes' {
    $R = New-Root 'upgrade'
    Copy-Item -LiteralPath (Join-Path $Fixtures 'profiles') -Destination (Join-Path $R 'basic\profiles') -Recurse
    New-Item -ItemType Directory -Force -Path (Join-Path $R 'basic\scenes') | Out-Null
    Copy-Item -LiteralPath (Join-Path $Fixtures 'scenes\OBS-Forge.json') -Destination (Join-Path $R 'basic\scenes\OBS-Forge.json')
    $D = Join-Path $R 'basic\profiles\OBS-Forge 1080p60'
    Set-Content -LiteralPath (Join-Path $D 'service.json') -Value '{"type":"rtmp_common","settings":{"service":"Twitch","key":"live_test_key"}}'
    $Ini = Join-Path $D 'basic.ini'
    $T = [System.IO.File]::ReadAllText($Ini) -replace 'MonitoringDeviceId=default', 'MonitoringDeviceId={my-headset}'
    $T += "`r`n[Hotkeys]`r`nOBSBasic.StartStreaming={`"bindings`":[{`"key`":`"OBS_KEY_F9`"}]}`r`n"
    [System.IO.File]::WriteAllText($Ini, $T, (New-Object System.Text.UTF8Encoding($true)))

    $Pre = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 1 $Pre.Code "0.1.0 install fails verify on the ignored NVENC keys`n$($Pre.Out)"

    $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-IgnoreRunning')
    AssertEq 0 $I.Code "upgrade exit`n$($I.Out)"
    Assert ($I.Out -match 'upgraded:\s+OBS-Forge 1080p60 \(from 0\.1\.0\)') "upgrade reported`n$($I.Out)"
    Assert ($I.Out -match 'updated:\s+scene collection OBS-Forge \(added Desktop Audio \+ Mic/Aux\)') 'collection audio added'
    Assert ((Get-Content -LiteralPath (Join-Path $D 'service.json') -Raw) -match 'live_test_key') 'service.json kept'
    $After = Read-Ini $Ini
    AssertEq '{my-headset}' $After['Audio']['MonitoringDeviceId'] 'user audio setting kept'
    Assert ($After.Contains('Hotkeys') -and $After['Hotkeys']['OBSBasic.StartStreaming'] -match 'OBS_KEY_F9') 'hotkeys kept'
    $S = Read-Json (Join-Path $D 'streamEncoder.json')
    AssertEq 'p5' $S.preset 'stream preset key fixed'
    Assert ($null -eq $S.PSObject.Properties['preset2']) 'legacy key gone'
    Assert (-not (Test-Path -LiteralPath (Join-Path $D 'recordEncoder.json'))) 'upgrade drops the second record encoder'
    AssertEq 'none' $After['AdvOut']['RecEncoder'] 'upgrade: recording shares the stream encoder'
    $C = Read-Json (Join-Path $R 'basic\scenes\OBS-Forge.json')
    AssertEq 'wasapi_output_capture' $C.DesktopAudioDevice1.id 'desktop audio added to the old collection'
    AssertEq 7 (@($C.sources | Where-Object { $_.id -ne 'scene' })).Count 'old scenes untouched (no game capture injected)'
    $Backups = @(Get-ChildItem -LiteralPath $env:OBSFORGE_BACKUP_ROOT -Recurse -Filter 'service.json')
    Assert ($Backups.Count -ge 1) 'backup taken before upgrade'

    $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    AssertEq 0 $V.Code "verify after upgrade`n$($V.Out)"
}

Test-Case 'foreign profile with a pack name is not overwritten' {
    $R = New-Root 'foreign'
    $D = Join-Path $R 'basic\profiles\OBS-Forge 720p60'
    New-Item -ItemType Directory -Force -Path $D | Out-Null
    Set-Content -LiteralPath (Join-Path $D 'basic.ini') -Value "[General]`r`nName=OBS-Forge 720p60`r`n"
    $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', '720p60', '-IgnoreRunning')
    Assert ($I.Out -match 'skipped:\s+OBS-Forge 720p60 \(a profile with this name exists') "foreign skipped`n$($I.Out)"
    Assert (-not (Test-Path -LiteralPath (Join-Path $D 'streamEncoder.json'))) 'foreign folder untouched'
}

Test-Case 'uninstall removes only pack files' {
    $R = New-Root 'uninstall'
    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'qsv', '-Preset', '1080p60,vertical', '-IgnoreRunning'))
    $Mine = Join-Path $R 'basic\profiles\My Profile'
    New-Item -ItemType Directory -Force -Path $Mine | Out-Null
    Set-Content -LiteralPath (Join-Path $Mine 'basic.ini') -Value "[General]`r`nName=My Profile`r`n"
    Set-Content -LiteralPath (Join-Path $R 'basic\scenes\Mine.json') -Value '{"name":"Mine"}'
    $U = Invoke-Script 'Uninstall.ps1' @('-ConfigRoot', $R, '-Force', '-IgnoreRunning')
    AssertEq 0 $U.Code "uninstall exit`n$($U.Out)"
    AssertEq 0 (@(Get-ForgeInstalledProfile $R).Count) 'pack profiles gone'
    Assert (-not (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\OBS-Forge.json'))) 'pack collection gone'
    Assert (-not (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\OBS-Forge Vertical.json'))) 'vertical collection gone'
    Assert (Test-Path -LiteralPath $Mine) 'user profile kept'
    Assert (Test-Path -LiteralPath (Join-Path $R 'basic\scenes\Mine.json')) 'user collection kept'
    $Again = Invoke-Script 'Uninstall.ps1' @('-ConfigRoot', $R, '-Force', '-IgnoreRunning')
    AssertEq 0 $Again.Code 'second uninstall exit'
    Assert ($Again.Out -match 'Nothing to remove') 'second uninstall is a no-op'
}

Test-Case 'packaged (MSIX) process: no AppData writes' {
    # A shell started by a packaged (MSIX) app, such as an AI desktop app, gets its AppData writes
    # redirected to %LOCALAPPDATA%\Packages\<pkg>\LocalCache, where OBS never looks.
    $env:OBSFORGE_TEST_PACKAGED = '1'
    $Hidden = Join-Path $env:APPDATA ('OBS-Forge-guard-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $I = Invoke-Script 'Install.ps1' @('-ConfigRoot', $Hidden, '-Preset', '1080p60', '-IgnoreRunning', '-NoProbe')
        AssertEq 1 $I.Code "install into AppData stops when packaged`n$($I.Out)"
        Assert ($I.Out -match 'run this from a normal terminal, not one started by a packaged \(MSIX\) app') "one clear line`n$($I.Out)"
        Assert ($I.Out -notmatch 'Claude') 'the message names no single vendor app'
        Assert (-not (Test-Path -LiteralPath $Hidden)) 'install wrote nothing under AppData'
        $U = Invoke-Script 'Uninstall.ps1' @('-ConfigRoot', $Hidden, '-Force', '-IgnoreRunning')
        AssertEq 1 $U.Code "uninstall stops when packaged`n$($U.Out)"
        Assert (-not (Test-Path -LiteralPath $Hidden)) 'uninstall wrote nothing under AppData'

        # Outside AppData (%TEMP% is not redirected) it still installs; the log stays out of AppData.
        $R = New-Root 'packaged-temp'
        $I2 = Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-Preset', '1080p60', '-IgnoreRunning', '-NoProbe')
        AssertEq 0 $I2.Code "install outside AppData works when packaged`n$($I2.Out)"
        $V = Invoke-Script 'Verify.ps1' @('-ConfigRoot', $R)
        AssertEq 0 $V.Code "verify is read-only and still runs`n$($V.Out)"
        Assert ($V.Out -match 'warn .*package') "verify warns about the package`n$($V.Out)"

        AssertEq $true (Test-ForgePackaged) 'test switch forces packaged'
        $SavedLog = $env:OBSFORGE_LOG_DIR; Remove-Item Env:OBSFORGE_LOG_DIR -ErrorAction SilentlyContinue
        try { AssertEq $false (Test-ForgeAppDataPath (Get-ForgeLogDir)) 'packaged log dir is outside AppData' }
        finally { if ($SavedLog) { $env:OBSFORGE_LOG_DIR = $SavedLog } }
    }
    finally {
        Remove-Item -LiteralPath $Hidden -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item Env:OBSFORGE_TEST_PACKAGED -ErrorAction SilentlyContinue
    }
    AssertEq $true (Test-ForgeAppDataPath (Join-Path $env:APPDATA 'obs-studio')) '%APPDATA%\obs-studio is AppData'
    AssertEq $true (Test-ForgeAppDataPath (Join-Path $env:LOCALAPPDATA 'OBS-Forge\logs')) '%LOCALAPPDATA% is AppData'
    AssertEq $false (Test-ForgeAppDataPath (Join-Path ([System.IO.Path]::GetTempPath()) 'x')) '%TEMP% is exempt'
    AssertEq $false (Test-ForgeAppDataPath (Join-Path $Work 'portable\config\obs-studio')) 'portable root is not AppData'
    $env:OBSFORGE_TEST_PACKAGED = '0'
    try { AssertEq $false (Test-ForgePackaged) 'test switch forces unpackaged' }
    finally { Remove-Item Env:OBSFORGE_TEST_PACKAGED -ErrorAction SilentlyContinue }
    Assert ((Test-ForgePackaged) -is [bool]) 'real detection returns a bool'
}

Test-Case 'agent contract: -Json, usage errors (exit 2), byte ceilings' {
    $Ceiling = 8192
    $R = New-Root 'json-all'
    [void](Invoke-Script 'Install.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Encoder', 'nvenc', '-Preset', 'all', '-IgnoreRunning'))

    # Verify -Json: one compact object, verdict = exit code, nothing on stderr, bounded.
    $V = Invoke-ScriptSplit 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Json')
    AssertEq 0 $V.Code "verify -Json exit`n$($V.Out)"
    AssertEq '' $V.Err 'verify -Json: stderr empty'
    $J = $V.Out | ConvertFrom-Json
    AssertEq 'PASS' $J.verdict 'verdict PASS'
    AssertEq 0 $J.fail 'fail count 0'
    AssertEq (Get-ForgeVersion) $J.version 'version in the verdict'
    Assert (@($J.checks).Count -ge 9) 'one or more checks per profile'
    Assert (@($J.checks | Where-Object { $_.level -notin @('ok', 'warn', 'fail', 'note') }).Count -eq 0) 'levels are ok/warn/fail/note'
    Assert (@(($V.Out -split "`n")).Count -eq 1) 'compact: one line'
    Assert ($V.Bytes -lt $Ceiling) "verify -Json with every preset under $Ceiling bytes ($($V.Bytes))"
    $T = Invoke-ScriptSplit 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe')
    Assert ($T.Bytes -lt $Ceiling) "verify text with every preset under $Ceiling bytes ($($T.Bytes))"

    # A drift shows as a fail entry and exit 1.
    $Ini = Join-Path $R 'basic\profiles\OBS-Forge 1080p60\basic.ini'
    [System.IO.File]::WriteAllText($Ini, ([System.IO.File]::ReadAllText($Ini) -replace 'ColorFormat=NV12', 'ColorFormat=P010'))
    $V = Invoke-ScriptSplit 'Verify.ps1' @('-ConfigRoot', $R, '-NoProbe', '-Json')
    AssertEq 1 $V.Code 'verify -Json drift exit 1'
    $J = $V.Out | ConvertFrom-Json
    AssertEq 'FAIL' $J.verdict 'verdict FAIL'
    AssertEq 1 $J.fail 'one fail'
    $Bad = @($J.checks | Where-Object { $_.level -eq 'fail' })
    Assert ($Bad.Count -eq 1 -and $Bad[0].check -eq 'colour' -and $Bad[0].message -match 'P010') "fail entry names the colour drift`n$($V.Out)"

    # A configured path that does not exist is named.
    $V = Invoke-ScriptSplit 'Verify.ps1' @('-ConfigRoot', (Join-Path $Work 'no-such-root'), '-NoProbe', '-Json')
    AssertEq 1 $V.Code 'missing config root fails'
    Assert ($V.Out -match 'does not exist') 'missing config root named'

    # Usage errors: one envelope on stdout, stderr empty, exit 2, a runnable next command.
    $Cases = @(
        @{ S = 'Verify.ps1'; A = @('-Json', '-Bogus'); Next = 'Verify\.ps1 -Json$' },
        @{ S = 'Install.ps1'; A = @('-List', '-Json', '-Bogus', 'x'); Next = 'Install\.ps1 -List -Json$' },
        @{ S = 'Install.ps1'; A = @('-List', '-Json', '-Encoder', 'foo'); Next = 'Install\.ps1 -List -Json$' },
        @{ S = 'Install.ps1'; A = @('-List', '-Json', '-Preset', 'nope'); Next = 'Install\.ps1 -List -Json$' },
        @{ S = 'Install.ps1'; A = @('-Json', '-ConfigRoot', (Join-Path $Work 'json-no-list')); Next = 'Install\.ps1 -List -Json$' }
    )
    foreach ($C in $Cases) {
        $U = Invoke-ScriptSplit $C.S $C.A
        $Label = "$($C.S) $($C.A -join ' ')"
        AssertEq 2 $U.Code "$Label exit 2`n$($U.Out)`n$($U.Err)"
        AssertEq '' $U.Err "$Label stderr empty"
        $E = $null
        try { $E = $U.Out | ConvertFrom-Json } catch { }
        Assert ($null -ne $E -and $E.ok -eq $false -and $E.error -and $E.fix) "$Label envelope has error and fix`n$($U.Out)"
        Assert ($E -and $E.next -match $C.Next) "$Label next names the command`n$($U.Out)"
    }
    Assert (-not (Test-Path -LiteralPath (Join-Path $Work 'json-no-list'))) 'a usage error writes nothing'

    # Without -Json a usage error is text on stderr, still exit 2, still writes nothing.
    $NoWrite = Join-Path $Work 'usage-text'
    $U = Invoke-ScriptSplit 'Install.ps1' @('-ConfigRoot', $NoWrite, '-Encoder', 'foo', '-IgnoreRunning')
    AssertEq 2 $U.Code 'bad encoder exit 2'
    Assert ($U.Err -match "unknown encoder 'foo'") "bad encoder on stderr`n$($U.Err)"
    Assert (-not (Test-Path -LiteralPath $NoWrite)) 'bad encoder writes nothing'

    # Install -List -Json: every preset, bounded; the text listing too.
    $L = Invoke-ScriptSplit 'Install.ps1' @('-List', '-Json', '-NoProbe')
    AssertEq 0 $L.Code "list -Json exit`n$($L.Err)"
    AssertEq '' $L.Err 'list -Json: stderr empty'
    $LJ = $L.Out | ConvertFrom-Json
    AssertEq (@(Get-ForgePreset).Count) (@($LJ.presets).Count) 'list -Json has every preset'
    Assert ($LJ.encoder -in @('nvenc', 'amf', 'qsv', 'x264')) 'list -Json names the detected encoder'
    Assert ($L.Bytes -lt $Ceiling) "list -Json under $Ceiling bytes ($($L.Bytes))"
    $LT = Invoke-ScriptSplit 'Install.ps1' @('-List', '-NoProbe')
    Assert ($LT.Bytes -lt $Ceiling) "list text under $Ceiling bytes ($($LT.Bytes))"

    # Uninstall never waits on a prompt nobody can answer.
    $U = Invoke-ScriptSplit 'Uninstall.ps1' @('-ConfigRoot', $R, '-IgnoreRunning')
    AssertEq 2 $U.Code "uninstall without -Force, non-interactive: exit 2`n$($U.Out)"
    Assert ($U.Err -match '-Force') 'says to add -Force'
    AssertEq (@(Get-ForgePreset).Count) (@(Get-ForgeInstalledProfile $R).Count) 'nothing removed'
    $U = Invoke-ScriptSplit 'Uninstall.ps1' @('-ConfigRoot', $R, '-Preset', 'nope', '-Force', '-IgnoreRunning')
    AssertEq 2 $U.Code 'uninstall unknown preset exit 2'

    # Help starts nothing.
    foreach ($S in 'Install.ps1', 'Verify.ps1', 'Uninstall.ps1') {
        $H = Invoke-ScriptSplit $S @('-?')
        AssertEq 0 $H.Code "$S -? exit 0"
        Assert ($H.Out -notmatch 'OBS-Forge \d') "$S -? runs nothing"
        Assert ([bool](Get-Help (Join-Path $Root $S)).Synopsis) "$S has comment help"
    }
}

Test-Case 'agent docs: AGENTS.md is the one home and its commands exist' {
    $Agents = Join-Path $Root 'AGENTS.md'
    Assert (Test-Path -LiteralPath $Agents) 'AGENTS.md exists'
    Assert ((Get-Item -LiteralPath $Agents).Length -lt 6144) 'AGENTS.md under 6 KB'
    AssertEq '@AGENTS.md' ([System.IO.File]::ReadAllText((Join-Path $Root 'CLAUDE.md')).Trim()) 'CLAUDE.md is the one line @AGENTS.md'
    Assert (-not (Test-Path -LiteralPath (Join-Path $Root 'ROADMAP.md'))) 'no ROADMAP.md'
    Assert (Test-Path -LiteralPath (Join-Path $Root 'docs\RELEASE.md')) 'docs/RELEASE.md exists'
    $Text = [System.IO.File]::ReadAllText($Agents)
    $Params = @{}
    foreach ($S in 'Install.ps1', 'Verify.ps1', 'Uninstall.ps1') {
        $Params[$S] = @((Get-Command (Join-Path $Root $S)).Parameters.Keys)
    }
    $Seen = 0
    foreach ($Span in [regex]::Matches($Text, '`([^`]+)`')) {
        $Cmd = $Span.Groups[1].Value
        $M = [regex]::Match($Cmd, '(Install|Verify|Uninstall)\.ps1(.*)$')
        if (-not $M.Success) { continue }
        $S = "$($M.Groups[1].Value).ps1"
        foreach ($Flag in [regex]::Matches($M.Groups[2].Value, '(?<![\w-])-([A-Za-z]+)')) {
            $Seen++
            Assert ($Params[$S] -contains $Flag.Groups[1].Value) "AGENTS.md: $S has -$($Flag.Groups[1].Value) ($Cmd)"
        }
    }
    Assert ($Seen -ge 8) "AGENTS.md names the flags agents use ($Seen checked)"
    foreach ($F in [regex]::Matches($Text, '`((?:tests|tools|docs|lib|presets)/[\w./-]+)`')) {
        Assert (Test-Path -LiteralPath (Join-Path $Root $F.Groups[1].Value)) "AGENTS.md names a real file: $($F.Groups[1].Value)"
    }
}

Test-Case 'uabs-companion.json names real files, flags and the release zip' {
    $C = Read-Json (Join-Path $Root 'uabs-companion.json')
    AssertEq 1 $C.schema 'schema'
    AssertEq 'obs-forge' $C.id 'id'
    AssertEq (Read-Json (Join-Path $Root 'upstreams.json')).owner $C.id 'same owner id as upstreams.json'
    Assert ("OBS-Forge-$(Get-ForgeVersion).zip" -like $C.entry.install.asset) 'asset pattern matches the release zip'
    foreach ($F in @($C.entry.markers) + $C.entry.install.entrypoint + $C.entry.update.entrypoint) {
        Assert (Test-Path -LiteralPath (Join-Path $Root $F)) "names a real file: $F"
    }
    foreach ($Command in @(, @($C.entry.doctor.entrypoint)) + @(, @($C.entry.capabilities.list)) + @(, @($C.entry.uninstall.entrypoint))) {
        $At = [array]::FindIndex([string[]]$Command, [Predicate[string]] { param($Part) $Part -like '*.ps1' })
        Assert ($At -ge 0) "names a script: $($Command -join ' ')"
        $Known = @((Get-Command (Join-Path $Root $Command[$At])).Parameters.Keys)
        foreach ($Flag in @($Command | Select-Object -Skip ($At + 1))) {
            Assert ($Known -contains $Flag.TrimStart('-')) "$($Command[$At]) has $Flag"
        }
    }
}

Test-Case 'public text names no machine, user or private path' {
    # Tracked text must not carry this PC's user name, home path, drive layout or an MSIX
    # package family id. The patterns come from the environment, so this file leaks nothing.
    $Files = @()
    $Git = Get-Command git -ErrorAction SilentlyContinue
    if ($Git) { $Files = @(git -C $Root ls-files 2>$null) }
    if (-not $Files.Count) { $Files = @(Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object { $_.FullName -notmatch '\\(\.git|backups|dist|logs)\\' } | ForEach-Object { $_.FullName.Substring($Root.Length + 1) }) }
    $Files = @($Files | Where-Object { $_ -notmatch '\.(png|jpg|ico|zip)$' })
    Assert ($Files.Count -ge 20) "tracked files found ($($Files.Count))"
    $Bad = New-Object System.Collections.ArrayList
    foreach ($B in @($env:USERPROFILE, (Split-Path -Parent $Root))) {
        if ($B -and $B.Length -ge 6) { [void]$Bad.Add([regex]::Escape($B)) }
    }
    if ($env:USERNAME -and $env:USERNAME.Length -ge 4 -and $env:USERNAME -notmatch '^(runner|runneradmin|user|admin|administrator)$') {
        [void]$Bad.Add('\b' + [regex]::Escape($env:USERNAME) + '\b')
    }
    [void]$Bad.Add('(?-i)\b[A-Za-z][\w.]*_(?=[a-z]*\d)[a-z0-9]{13}\b')   # MSIX package family name
    [void]$Bad.Add('[A-Za-z]:\\Users\\(?![<%$])\w')                # a real home folder
    $Hits = @()
    foreach ($F in $Files) {
        $P = Join-Path $Root $F
        if (-not (Test-Path -LiteralPath $P)) { continue }
        $T = [System.IO.File]::ReadAllText($P)
        foreach ($Pat in $Bad) { if ($T -match $Pat) { $Hits += "$F ~ $($Matches[0])" } }
    }
    Assert ($Hits.Count -eq 0) "private text in tracked files:`n$($Hits -join "`n")"
}

Test-Case 'release zip holds runtime files only' {
    $Out = Join-Path $Work 'dist'
    $B = Invoke-Script 'tools\Build-Release.ps1' @('-OutDir', $Out)
    AssertEq 0 $B.Code "Build-Release exit`n$($B.Out)"
    $Zip = @(Get-ChildItem -LiteralPath $Out -Filter 'OBS-Forge-*.zip')
    AssertEq 1 $Zip.Count 'one zip'
    if ($Zip.Count -eq 1) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $A = [System.IO.Compression.ZipFile]::OpenRead($Zip[0].FullName)
        try { $Names = @($A.Entries | ForEach-Object { $_.FullName -replace '^[^/]+/', '' }) }
        finally { $A.Dispose() }
        foreach ($Not in 'AGENTS.md', 'CLAUDE.md', 'QUALITY.md', 'STATE.md', 'PLAN.md', 'docs/RELEASE.md') {
            Assert ($Names -notcontains $Not) "zip has no $Not"
        }
        foreach ($Need in 'Install.ps1', 'Verify.ps1', 'Uninstall.ps1', 'lib/OBSForge.psm1', 'presets/presets.psd1', 'docs/SETTINGS.md', 'uabs-companion.json') {
            Assert ($Names -contains $Need) "zip has $Need"
        }
    }
}

# ---------------------------------------------------------------------------------------
Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
$Edition = "$($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"
Write-Host ''
if ($script:Failures.Count -eq 0) {
    Write-Host "Tests: PASS ($script:Pass assertions, PowerShell $Edition)"
    exit 0
}
$script:Failures | ForEach-Object { Write-Host "FAIL $_" }
Write-Host "Tests: $($script:Failures.Count) failed, $script:Pass passed (PowerShell $Edition)"
exit 1
