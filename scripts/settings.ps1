# Quick settings, like the macOS Control Center: volume, mute, brightness, dark or light mode, media keys, lock, screen off, Wi-Fi list.
#   settings.ps1                         what they are now (volume, mute, brightness, theme)
#   settings.ps1 -Volume 30 -Yes         set the volume to 30%        (without -Yes: only says what would change)
#   settings.ps1 -Mute on|off|toggle -Yes
#   settings.ps1 -Brightness 60 -Yes     built-in screens only (laptops)
#   settings.ps1 -Theme dark|light -Yes  apps and Windows together
#   settings.ps1 -Media play|pause|next|previous|stop    a media key, like the keyboard's (no -Yes needed)
#   settings.ps1 -Lock -Yes              lock the PC          settings.ps1 -ScreenOff -Yes   turn the screen off (any key wakes it)
#   settings.ps1 -Wifi                   Wi-Fi networks around (read only)
param([int] $Volume = -1, [ValidateSet('', 'on', 'off', 'toggle')] [string] $Mute = '', [int] $Brightness = -1, [ValidateSet('', 'dark', 'light')] [string] $Theme = '',
    [ValidateSet('', 'play', 'pause', 'playpause', 'next', 'previous', 'prev', 'stop')] [string] $Media = '', [switch] $Lock, [switch] $ScreenOff, [switch] $Wifi, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace KitSet {
[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown), ComImport]
interface IAudioEndpointVolume {
    int RegisterControlChangeNotify(IntPtr p); int UnregisterControlChangeNotify(IntPtr p); int GetChannelCount(out uint n);
    int SetMasterVolumeLevel(float db, ref Guid ctx); int SetMasterVolumeLevelScalar(float level, ref Guid ctx);
    int GetMasterVolumeLevel(out float db); int GetMasterVolumeLevelScalar(out float level);
    int SetChannelVolumeLevel(uint c, float db, ref Guid ctx); int SetChannelVolumeLevelScalar(uint c, float l, ref Guid ctx);
    int GetChannelVolumeLevel(uint c, out float db); int GetChannelVolumeLevelScalar(uint c, out float l);
    int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx); int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown), ComImport]
interface IMMDevice { int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown), ComImport]
interface IMMDeviceEnumerator { int EnumAudioEndpoints(int flow, int mask, out IntPtr devs); int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice dev); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

public static class S {
    static IAudioEndpointVolume Vol() {
        var en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
        IMMDevice dev;
        Marshal.ThrowExceptionForHR(en.GetDefaultAudioEndpoint(0, 1, out dev));
        Guid iid = typeof(IAudioEndpointVolume).GUID; object o;
        Marshal.ThrowExceptionForHR(dev.Activate(ref iid, 23, IntPtr.Zero, out o));
        return (IAudioEndpointVolume)o;
    }
    public static int GetVolume() { float v; Marshal.ThrowExceptionForHR(Vol().GetMasterVolumeLevelScalar(out v)); return (int)Math.Round(v * 100); }
    public static void SetVolume(int pct) { Guid g = Guid.Empty; Marshal.ThrowExceptionForHR(Vol().SetMasterVolumeLevelScalar(Math.Max(0, Math.Min(100, pct)) / 100f, ref g)); }
    public static bool GetMute() { bool m; Marshal.ThrowExceptionForHR(Vol().GetMute(out m)); return m; }
    public static void SetMute(bool m) { Guid g = Guid.Empty; Marshal.ThrowExceptionForHR(Vol().SetMute(m, ref g)); }

    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    public static void Key(byte vk) { keybd_event(vk, 0, 1, UIntPtr.Zero); keybd_event(vk, 0, 3, UIntPtr.Zero); }
    [DllImport("user32.dll")] public static extern bool LockWorkStation();
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    public static void ScreenOff() { PostMessage((IntPtr)0xFFFF, 0x0112, (IntPtr)0xF170, (IntPtr)2); }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, string l, uint flags, uint timeout, out IntPtr result);
    public static void ThemeChanged() { IntPtr r; SendMessageTimeout((IntPtr)0xFFFF, 0x001A, IntPtr.Zero, "ImmersiveColorSet", 2, 3000, out r); }
}
}
'@

$themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'

function Get-Brightness {
    try { return [int](Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1).CurrentBrightness } catch { return $null }
}

function Get-Now {
    $t = Get-ItemProperty $themeKey -ErrorAction SilentlyContinue
    $vol = $null; $muted = $null
    try { $vol = [KitSet.S]::GetVolume(); $muted = [KitSet.S]::GetMute() } catch {}
    [ordered]@{ volume = $vol; muted = $muted; brightness = (Get-Brightness)
        theme = $(if ($t.AppsUseLightTheme -eq 0) { 'dark' } else { 'light' }); system_theme = $(if ($t.SystemUsesLightTheme -eq 0) { 'dark' } else { 'light' }) }
}

function Get-Wifi {
    $cur = Invoke-Native -File 'netsh' -Arguments @('wlan', 'show', 'interfaces')
    $m = [regex]::Match($cur, '(?m)^\s*SSID\s*:\s*(.+?)\s*$'); $now = if ($m.Success) { $m.Groups[1].Value } else { $null }
    $raw = Invoke-Native -File 'netsh' -Arguments @('wlan', 'show', 'networks', 'mode=bssid')
    $nets = @()
    foreach ($block in ([regex]::Split($raw, '(?m)^(?=SSID \d+ :)') | Where-Object { $_ -match '^SSID \d+ :' })) {
        $lines = @($block -split "`r?`n" | Where-Object { $_ -match ' : ' })
        $ssid = ([regex]::Match($lines[0], ':\s?(.*)$').Groups[1].Value).Trim()
        $vals = @($lines | Select-Object -Skip 1 | ForEach-Object { ($_ -split ' : ', 2)[1].Trim() })
        $sig = [regex]::Match($block, ':\s*(\d{1,3})%')
        $nets += [ordered]@{ ssid = $(if ($ssid) { $ssid } else { '(hidden)' }); signal_pct = $(if ($sig.Success) { [int]$sig.Groups[1].Value } else { $null })
            security = $(if ($vals.Count -ge 2) { $vals[1] } else { $null }); connected = ($ssid -and $ssid -eq $now) }
    }
    $nets = @($nets | Sort-Object { $_.signal_pct } -Descending)
    $note = ''
    if (-not $nets -and $raw) { $note = (($raw -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -First 3) -join ' ' }
    return [ordered]@{ ok = $true; connected = $now; networks = $nets; note = $note }
}

function Show-Preview { param([string] $What, $From, $To)
    Out-Result ([ordered]@{ ok = $true; would_change = $What; from = $From; to = $To; note = 'Nothing changed. If the user asked for exactly this, run again with -Yes; otherwise ask first.' })
}

try {
    if ($Wifi) { Out-Result (Get-Wifi); return }

    if ($Media) {
        $vk = switch -regex ($Media) { '^(play|pause|playpause)$' { 0xB3 } '^next$' { 0xB0 } '^prev' { 0xB1 } '^stop$' { 0xB2 } }
        [KitSet.S]::Key([byte]$vk)
        Out-Result ([ordered]@{ ok = $true; pressed = $Media; note = $(if ($Media -in 'play', 'pause') { 'Play and pause are one key: it toggles whatever is playing.' } else { '' }) }); return
    }

    $now = Get-Now

    if ($Volume -ge 0) {
        $v = [math]::Min(100, $Volume)
        if (-not $Yes) { Show-Preview 'volume' $now.volume $v; return }
        [KitSet.S]::SetVolume($v)
        if ($v -gt 0 -and $now.muted) { [KitSet.S]::SetMute($false) }
        Out-Result ([ordered]@{ ok = $true; volume = [KitSet.S]::GetVolume(); muted = [KitSet.S]::GetMute(); was = $now.volume }); return
    }

    if ($Mute) {
        $to = switch ($Mute) { 'on' { $true } 'off' { $false } default { -not $now.muted } }
        if (-not $Yes) { Show-Preview 'mute' $now.muted $to; return }
        [KitSet.S]::SetMute($to)
        Out-Result ([ordered]@{ ok = $true; muted = [KitSet.S]::GetMute(); was = $now.muted }); return
    }

    if ($Brightness -ge 0) {
        if ($null -eq $now.brightness) { Stop-WithError 'This screen does not let Windows set its brightness (external monitors use their own buttons).' }
        $b = [math]::Min(100, $Brightness)
        if (-not $Yes) { Show-Preview 'brightness' $now.brightness $b; return }
        $m = Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorBrightnessMethods | Select-Object -First 1
        Invoke-CimMethod -InputObject $m -MethodName WmiSetBrightness -Arguments @{ Timeout = [uint32]1; Brightness = [byte]$b } | Out-Null
        Start-Sleep -Milliseconds 400
        Out-Result ([ordered]@{ ok = $true; brightness = (Get-Brightness); was = $now.brightness }); return
    }

    if ($Theme) {
        if (-not $Yes) { Show-Preview 'theme' $now.theme $Theme; return }
        $val = $(if ($Theme -eq 'dark') { 0 } else { 1 })
        Set-ItemProperty -Path $themeKey -Name AppsUseLightTheme -Value $val -Type DWord
        Set-ItemProperty -Path $themeKey -Name SystemUsesLightTheme -Value $val -Type DWord
        [KitSet.S]::ThemeChanged()
        Out-Result ([ordered]@{ ok = $true; theme = $Theme; was = [ordered]@{ apps = $now.theme; system = $now.system_theme } }); return
    }

    if ($Lock) {
        if (-not $Yes) { Show-Preview 'lock' 'unlocked' 'locked'; return }
        [void][KitSet.S]::LockWorkStation()
        Out-Result ([ordered]@{ ok = $true; locked = $true }); return
    }

    if ($ScreenOff) {
        if (-not $Yes) { Show-Preview 'screen' 'on' 'off (any key or mouse move turns it back on)'; return }
        [KitSet.S]::ScreenOff()
        Out-Result ([ordered]@{ ok = $true; screen = 'off' }); return
    }

    $out = [ordered]@{ ok = $true }; foreach ($k in $now.Keys) { $out[$k] = $now[$k] }
    Out-Result $out
} catch { Stop-WithError $_.Exception.Message }
