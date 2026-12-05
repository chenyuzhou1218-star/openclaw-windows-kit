# Read text aloud with the voices built into Windows (offline), like sag / sherpa-onnx-tts. Chinese text picks a Chinese voice.
#   speak.ps1 -TextFile <file>                  speak in the background and return at once
#   speak.ps1 -TextFile <file> -Wait            speak, and return when done
#   speak.ps1 -TextFile <file> -Out "D:\a.wav"  save to a WAV file instead of playing it
#   speak.ps1 -TextFile <file> [-Voice "Huihui"] [-Rate -2..10] [-Volume 0..100]
#   speak.ps1 -Voices                            the voices on this PC
#   speak.ps1 -Stop                              stop what this skill is saying
param([string] $Text, [string] $TextFile, [string] $Voice, [ValidateRange(-10, 10)] [int] $Rate = 0, [ValidateRange(0, 100)] [int] $Volume = 100,
    [string] $Out, [switch] $Wait, [switch] $Voices, [switch] $Stop, [switch] $Child)
. (Join-Path $PSScriptRoot 'lib.ps1')
$pidFile = Join-Path (Get-KitHome) 'speak.json'
try {
    Add-Type -AssemblyName System.Speech
    $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
    $installed = @($synth.GetInstalledVoices() | Where-Object { $_.Enabled } | ForEach-Object { $_.VoiceInfo })

    if ($Voices) {
        Out-Result ([ordered]@{ ok = $true; voices = @($installed | ForEach-Object { [ordered]@{ name = $_.Name; culture = $_.Culture.Name; gender = [string]$_.Gender } }) }); return
    }

    if ($Stop) {
        $stopped = $false
        if (Test-Path -LiteralPath $pidFile) {
            $j = [IO.File]::ReadAllText($pidFile) | ConvertFrom-Json
            $p = Get-KitOwnProcess -ProcessId $j.pid -Started $j.started
            if ($p) { Stop-Process -Id $p.Id -Force; $stopped = $true }
            Remove-Item -LiteralPath $pidFile -Force
        }
        Out-Result ([ordered]@{ ok = $true; stopped = $stopped }); return
    }

    $body = Read-KitText -Text $Text -TextFile $TextFile
    if (-not $body -or -not $body.Trim()) { Stop-WithError 'Give -TextFile with the text to read.' }

    # the voice: asked for by name, or Chinese for text with Chinese characters, else the default
    $pick = $null
    if ($Voice) { $pick = $installed | Where-Object { $_.Name -like "*$Voice*" -or $_.Culture.Name -like "$Voice*" } | Select-Object -First 1
        if (-not $pick) { Stop-WithError ("No voice like '$Voice'. On this PC: " + (($installed | ForEach-Object { $_.Name }) -join ', ')) } }
    elseif ($body -match '[\u4e00-\u9fff]') { $pick = $installed | Where-Object { $_.Culture.Name -like 'zh*' } | Select-Object -First 1 }
    $note = ''
    if (-not $pick -and $body -match '[\u4e00-\u9fff]') { $note = 'No Chinese voice is installed: Settings > Time & language > Speech > Add voices.' }

    if (-not $Out -and -not $Wait -and -not $Child) {
        # play in a hidden process of our own, so the agent does not wait for the whole text
        $tmp = Join-Path (Get-KitHome) 'speak.txt'
        [IO.File]::WriteAllText($tmp, $body, $script:KitUtf8)
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Child', '-TextFile', "`"$tmp`"", '-Rate', "$Rate", '-Volume', "$Volume")
        if ($pick) { $argv += @('-Voice', "`"$($pick.Name)`"") }
        if (Test-Path -LiteralPath $pidFile) {   # one voice at a time
            $j = [IO.File]::ReadAllText($pidFile) | ConvertFrom-Json
            $old = Get-KitOwnProcess -ProcessId $j.pid -Started $j.started
            if ($old) { Stop-Process -Id $old.Id -Force }
        }
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argv -WindowStyle Hidden -PassThru
        [IO.File]::WriteAllText($pidFile, ([ordered]@{ pid = $p.Id; started = $p.StartTime.ToString('o') } | ConvertTo-Json), $script:KitUtf8)
        Out-Result ([ordered]@{ ok = $true; speaking = $true; voice = $(if ($pick) { $pick.Name } else { $synth.Voice.Name }); chars = $body.Length; note = $(if ($note) { $note } else { 'Playing in the background. speak.ps1 -Stop stops it.' }) }); return
    }

    if ($pick) { $synth.SelectVoice($pick.Name) }
    $synth.Rate = $Rate; $synth.Volume = $Volume
    $start = Get-Date
    if ($Out) {
        $full = [IO.Path]::GetFullPath($Out)
        $synth.SetOutputToWaveFile($full)
        $synth.Speak($body)
        $synth.SetOutputToNull()
        $synth.Dispose()
        Out-Result ([ordered]@{ ok = $true; saved = $full; kb = [math]::Round((Get-Item -LiteralPath $full).Length / 1KB); voice = $(if ($pick) { $pick.Name } else { 'default' }); note = $note }); return
    }
    $synth.SetOutputToDefaultAudioDevice()
    $synth.Speak($body)
    $used = $synth.Voice.Name
    $synth.Dispose()
    if ($Child) { exit 0 }
    Out-Result ([ordered]@{ ok = $true; spoke = $true; voice = $used; seconds = [math]::Round(((Get-Date) - $start).TotalSeconds, 1); note = $note })
} catch { Stop-WithError $_.Exception.Message }
