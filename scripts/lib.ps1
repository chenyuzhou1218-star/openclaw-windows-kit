# windows-kit shared helpers. Windows PowerShell 5.1, no modules to install.
# Every script prints exactly one JSON object on stdout: {"ok": true, ...} or {"ok": false, "error": "..."}.
# This file stays ASCII: Windows PowerShell reads a script without a BOM in the system code page.

$ErrorActionPreference = 'Stop'
$script:KitUtf8 = New-Object System.Text.UTF8Encoding($false)
try { [Console]::OutputEncoding = $script:KitUtf8 } catch {}
$OutputEncoding = $script:KitUtf8

function Out-Result {
    param([Parameter(Mandatory)] $Data)
    $Data | ConvertTo-Json -Depth 8
}

function Stop-WithError {
    param([string] $Message)
    Out-Result ([ordered]@{ ok = $false; error = $Message })
    exit 1
}

# Native tools (netsh, ipconfig, chcp ...) print in the console's OEM code page, not UTF-8. Read them in that code page,
# so Chinese text survives instead of turning into mojibake.
function Invoke-Native {
    param([Parameter(Mandatory)] [string] $File, [string[]] $Arguments = @())
    # the code page Windows really uses (65001 when "Beta: use UTF-8" is on), not the one the language would suggest
    $cp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -ErrorAction SilentlyContinue).OEMCP
    if (-not $cp) { $cp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage }
    $oem = [System.Text.Encoding]::GetEncoding([int]$cp)
    $before = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = $oem
        $out = & $File @Arguments 2>$null
    } finally {
        [Console]::OutputEncoding = $before
    }
    return ($out -join "`n")
}

# Run a program and return its stdout as one string. Its stderr is dropped: in Windows PowerShell 5.1 a single stderr line
# (a warning, say) would otherwise stop the script, because errors are set to Stop above.
function Invoke-Tool {
    param([Parameter(Mandatory)] [string] $File, [string[]] $Arguments = @())
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $out = & $File @Arguments 2>$null
        $global:KitLastExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $old }
    return (@($out) -join "`n")
}

# The JSON object an OpenClaw command prints (it may print log lines before it).
function Invoke-ClawJson {
    param([Parameter(Mandatory)] [string[]] $Arguments)
    $raw = Invoke-Tool -File 'openclaw' -Arguments $Arguments
    $i = $raw.IndexOf("`n{"); if ($raw.StartsWith('{')) { $i = 0 } elseif ($i -ge 0) { $i++ } else { $i = $raw.IndexOf('{') }
    $j = $raw.IndexOf("`n["); if ($raw.StartsWith('[')) { $j = 0 } elseif ($j -ge 0) { $j++ }
    if ($j -ge 0 -and ($i -lt 0 -or $j -lt $i)) { $i = $j }
    if ($i -lt 0) { return $null }
    try { return ($raw.Substring($i) | ConvertFrom-Json) } catch { return $null }
}

function Get-KitHome {
    param([string] $Sub)
    # next to OpenClaw's own folder. Not under AppData: a packaged (MSIX) app that starts these scripts would get a private
    # copy of AppData, and the pages written there would then be invisible to the browser.
    $dir = Join-Path $env:USERPROFILE '.openclaw\windows-kit'
    if ($Sub) { $dir = Join-Path $dir $Sub }
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    return $dir
}

# Text from a person or a web page arrives in a UTF-8 file (-TextFile), never on the command line.
function Read-KitText {
    param([string] $Text, [string] $TextFile)
    if ($TextFile) {
        if (-not (Test-Path -LiteralPath $TextFile)) { Stop-WithError "Text file not found: $TextFile" }
        return ([IO.File]::ReadAllText($TextFile, $script:KitUtf8)).TrimStart([char]0xFEFF)
    }
    return $Text
}

# Chinese words built from code points, because this file has to stay ASCII.
function Get-Zh { param([int[]] $Codes) return -join ($Codes | ForEach-Object { [char]$_ }) }

# "15:30", "2026-12-31 09:00", "+20m", "+2h", "today", "tomorrow" (also the Chinese words) -> when, and whether a time was given.
function ConvertTo-KitTime {
    param([Parameter(Mandatory)] [string] $Value)
    $v = $Value.Trim()
    $now = Get-Date
    $today = Get-Zh 0x4ECA, 0x5929; $tomorrow = Get-Zh 0x660E, 0x5929; $after = Get-Zh 0x540E, 0x5929
    if ($v -match '^\+(\d+)\s*(m|min|h|d)$') {
        $n = [int]$Matches[1]
        $when = switch ($Matches[2]) { 'h' { $now.AddHours($n) } 'd' { $now.AddDays($n) } default { $now.AddMinutes($n) } }
        return @{ when = $when; has_time = $true }
    }
    $day = $null; $rest = $v
    foreach ($pair in @(@('today', 0), @($today, 0), @('tomorrow', 1), @($tomorrow, 1), @($after, 2))) {
        if ($v.StartsWith($pair[0], [StringComparison]::OrdinalIgnoreCase)) { $day = $now.Date.AddDays($pair[1]); $rest = $v.Substring($pair[0].Length).Trim(); break }
    }
    if ($day) {
        if (-not $rest) { return @{ when = $day; has_time = $false } }
        $t = [datetime]::Parse($rest)
        return @{ when = $day.Add($t.TimeOfDay); has_time = $true }
    }
    $when = [datetime]::Parse($v)
    $hasTime = $v -match '\d{1,2}:\d{2}'
    if ($hasTime -and $v -notmatch '\d{4}-|\d{1,2}[/-]\d{1,2}' -and $when -lt $now) { $when = $when.AddDays(1) }
    return @{ when = $when; has_time = $hasTime }
}

# A one-time toast at a set time, kept in Task Scheduler under \OpenClaw\ so it fires with OpenClaw closed.
# The text waits in a UTF-8 file, so quotes and Chinese survive; notify.ps1 deletes that file after showing it.
function New-KitReminder {
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [datetime] $When, [string] $Title = 'OpenClaw', [string] $Prefix = 'Reminder')
    if ($When -le (Get-Date)) { Stop-WithError "That time has passed: $($When.ToString('yyyy-MM-dd HH:mm'))" }
    $name = $Prefix + ' ' + $When.ToString('yyyy-MM-dd HHmm ss') + ' ' + (Get-Random -Maximum 1000)
    $textFile = Join-Path (Get-KitHome 'reminders') ($name + '.txt')
    [IO.File]::WriteAllText($textFile, $Text, $script:KitUtf8)
    $titleFile = Join-Path (Get-KitHome 'reminders') ($name + '.title.txt')
    [IO.File]::WriteAllText($titleFile, $Title, $script:KitUtf8)
    $notify = Join-Path $PSScriptRoot 'notify.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$notify`" -TitleFile `"$titleFile`" -TextFile `"$textFile`" -Cleanup"
    $trigger = New-ScheduledTaskTrigger -Once -At $When
    $trigger.EndBoundary = $When.AddMinutes(10).ToString('s')
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -DeleteExpiredTaskAfter (New-TimeSpan -Minutes 1)
    $desc = $Text; if ($desc.Length -gt 200) { $desc = $desc.Substring(0, 200) }
    Register-ScheduledTask -TaskPath '\OpenClaw\' -TaskName $name -Action $action -Trigger $trigger -Settings $settings -Description $desc | Out-Null
    return $name
}

function Remove-KitReminder {
    param([Parameter(Mandatory)] [string] $Name)
    $task = Get-ScheduledTask -TaskPath '\OpenClaw\' -TaskName $Name -ErrorAction SilentlyContinue
    if ($task) { Unregister-ScheduledTask -TaskPath '\OpenClaw\' -TaskName $Name -Confirm:$false }
    foreach ($f in @("$Name.txt", "$Name.title.txt")) {
        $p = Join-Path (Get-KitHome 'reminders') $f
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    return [bool]$task
}

# Fill a page from ui\ with data and open it. Edge's app mode gives a clean window with no tabs or address bar.
function Write-KitPage {
    param([Parameter(Mandatory)] [string] $Template, [Parameter(Mandatory)] $Data, [string] $OutName, [switch] $NoOpen, [int] $Width = 1180, [int] $Height = 860)
    $json = ($Data | ConvertTo-Json -Depth 10 -Compress) -replace '</', '<\/'
    $tpl = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "..\ui\$Template"), $script:KitUtf8)
    $html = $tpl.Replace('__WINDOWS_KIT_DATA__', $json)
    if (-not $OutName) { $OutName = $Template }
    $out = Join-Path (Get-KitHome) $OutName
    [IO.File]::WriteAllText($out, $html, $script:KitUtf8)
    $how = $null
    if (-not $NoOpen) { $how = Open-KitWindow -Target $out -Width $Width -Height $Height }
    return [ordered]@{ path = $out; opened_with = $how }
}

function Get-KitEdge {
    foreach ($p in @((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction SilentlyContinue).'(default)',
            "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe")) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return $null
}

function Open-KitWindow {
    param([Parameter(Mandatory)] [string] $Target, [int] $Width = 1180, [int] $Height = 860)
    $edge = Get-KitEdge
    $url = $Target
    if (Test-Path -LiteralPath $Target) { $url = ([Uri](Resolve-Path -LiteralPath $Target).Path).AbsoluteUri }
    if ($edge) {
        Start-Process -FilePath $edge -ArgumentList @("--app=$url", "--window-size=$Width,$Height")
        return 'edge-app'
    }
    Start-Process $Target
    return 'default-browser'
}

# A process we started, still the same one (a PID can be reused by another program once ours has ended).
function Get-KitOwnProcess {
    param([int] $ProcessId, [string] $Started)
    $p = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
    if (-not $p) { return $null }
    try { if ($Started -and $p.StartTime.ToString('o') -ne $Started) { return $null } } catch { return $null }
    return $p
}

function Format-Uptime {
    param([TimeSpan] $Span)
    return [ordered]@{ days = $Span.Days; hours = $Span.Hours; minutes = $Span.Minutes; total_hours = [math]::Round($Span.TotalHours, 1) }
}

function Get-KitStatus {
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $memTotal = [double]$os.TotalVisibleMemorySize * 1KB
    $memFree = [double]$os.FreePhysicalMemory * 1KB

    $disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
        [ordered]@{
            drive = $_.DeviceID; label = [string]$_.VolumeName
            size_gb = [math]::Round($_.Size / 1GB, 1); free_gb = [math]::Round($_.FreeSpace / 1GB, 1)
            used_pct = if ($_.Size) { [math]::Round(100 * (1 - $_.FreeSpace / $_.Size), 1) } else { 0 }
        }
    })

    $battery = $null
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($b) {
        # BatteryStatus 2 = on AC power; 6-9 = charging
        $battery = [ordered]@{ percent = [int]$b.EstimatedChargeRemaining; plugged = ($b.BatteryStatus -in 2, 6, 7, 8, 9) }
    }

    $net = [ordered]@{ connected = $false; adapter = $null; ipv4 = $null; wifi = $null }
    try {
        $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
        if ($cfg) {
            $net.connected = $true
            $net.adapter = [string]$cfg.InterfaceAlias
            $net.ipv4 = [string]($cfg.IPv4Address | Select-Object -First 1).IPAddress
        }
    } catch {}
    $wlan = Invoke-Native -File 'netsh' -Arguments @('wlan', 'show', 'interfaces')
    $m = [regex]::Match($wlan, '(?m)^\s*SSID\s*:\s*(.+?)\s*$')
    if ($m.Success) {
        $sig = [regex]::Match($wlan, '(?m)^\s*\S*\s*:\s*(\d{1,3})%\s*$')
        $net.wifi = [ordered]@{ ssid = $m.Groups[1].Value; signal_pct = if ($sig.Success) { [int]$sig.Groups[1].Value } else { $null } }
    }

    $top = @(Get-Process | Group-Object ProcessName | ForEach-Object {
        [ordered]@{ name = $_.Name; count = $_.Count; memory_mb = [math]::Round((($_.Group | Measure-Object WorkingSet64 -Sum).Sum) / 1MB) }
    } | Sort-Object { $_.memory_mb } -Descending | Select-Object -First 6)

    return [ordered]@{
        ok = $true
        generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        os = [ordered]@{ name = [string]$os.Caption; version = [string]$os.Version; build = [string]$os.BuildNumber }
        computer = $env:COMPUTERNAME
        uptime = Format-Uptime ((Get-Date) - $os.LastBootUpTime)
        cpu = [ordered]@{ name = ([string]$cpu.Name).Trim(); cores = [int]$cpu.NumberOfCores; threads = [int]$cpu.NumberOfLogicalProcessors; load_pct = [int]$cpu.LoadPercentage }
        memory = [ordered]@{ total_gb = [math]::Round($memTotal / 1GB, 1); used_gb = [math]::Round(($memTotal - $memFree) / 1GB, 1); used_pct = [math]::Round(100 * (1 - $memFree / $memTotal), 1) }
        disks = $disks
        battery = $battery
        network = $net
        top_apps = $top
    }
}

function Compare-Version {
    param([string] $A, [string] $B)
    return ([version]($A -replace '[^\d\.]', '')).CompareTo([version]($B -replace '[^\d\.]', ''))
}

# Where the openclaw command really runs from: the .cmd shims are followed to node_modules\openclaw.
function Get-KitClawPackage {
    $c = Get-Command openclaw -ErrorAction SilentlyContinue | Where-Object { $_.CommandType -eq 'Application' } | Select-Object -First 1
    if (-not $c) { return $null }
    $file = $c.Source; $seen = 0
    while ($file -and $seen -lt 4) {
        $seen++
        $dir = Split-Path $file
        $pkg = Join-Path $dir 'node_modules\openclaw'
        if (Test-Path -LiteralPath (Join-Path $pkg 'package.json')) { return [ordered]@{ shim = $c.Source; prefix = $dir; root = $pkg } }
        $text = ''; try { $text = [IO.File]::ReadAllText($file) } catch {}
        $m = [regex]::Match($text, '"([A-Za-z]:\\[^"]+?\.(cmd|ps1|exe))"')
        if ($m.Success -and $m.Groups[1].Value -ne $file) { $file = $m.Groups[1].Value; if (-not (Test-Path -LiteralPath $file)) { return [ordered]@{ shim = $c.Source; prefix = (Split-Path $file); root = $null; broken = $file } } }
        else { $m2 = [regex]::Match($text, '(?i)([A-Za-z]:\\[^"\r\n]*?node_modules\\openclaw)\\openclaw\.mjs')
            if ($m2.Success) { return [ordered]@{ shim = $c.Source; prefix = (Split-Path (Split-Path $m2.Groups[1].Value)); root = $m2.Groups[1].Value } }
            return [ordered]@{ shim = $c.Source; prefix = $dir; root = $null } }
    }
    return [ordered]@{ shim = $c.Source; prefix = $null; root = $null }
}

# Things that trip OpenClaw up on native Windows, each with a plain fix. Read-only.
function Get-KitClawChecks {
    $out = New-Object System.Collections.ArrayList
    $pkg = Get-KitClawPackage
    if ($pkg) {
        $mjs = $(if ($pkg.root) { Join-Path $pkg.root 'openclaw.mjs' } else { $null })
        $dist = $(if ($pkg.root) { Join-Path $pkg.root 'dist' } else { $null })
        $okLaunch = $mjs -and (Test-Path -LiteralPath $mjs) -and (Test-Path -LiteralPath $dist) -and @(Get-ChildItem -LiteralPath $dist -Filter *.mjs -ErrorAction SilentlyContinue | Select-Object -First 1).Count
        $ver = $null; if ($pkg.root -and (Test-Path -LiteralPath (Join-Path $pkg.root 'package.json'))) { $ver = ([IO.File]::ReadAllText((Join-Path $pkg.root 'package.json')) | ConvertFrom-Json).version }
        [void]$out.Add([ordered]@{ id = 'launcher'; level = $(if ($okLaunch) { 'ok' } else { 'warn' }); detail = $(if ($okLaunch) { "openclaw $ver from $($pkg.root)" } else { "the openclaw command points at missing files ($(if ($pkg.broken) { $pkg.broken } else { $dist }))" })
            fix = $(if ($okLaunch) { '' } else { "Reinstall in place: npm install -g openclaw@latest --allow-scripts=openclaw --prefix `"$($pkg.prefix)`"  (check.ps1 -Fix launcher shows it)" }) })
        if ($pkg.root) {
            $pending = @((Join-Path $pkg.root '.openclaw-lifecycle-pending'), (Join-Path $pkg.root 'dist\openclaw-install-guard')) | Where-Object { Test-Path -LiteralPath $_ }
            [void]$out.Add([ordered]@{ id = 'lifecycle'; level = $(if ($pending) { 'warn' } else { 'ok' }); detail = $(if ($pending) { 'install scripts were skipped: ' + ($pending -join ', ') } else { 'install scripts ran' })
                fix = $(if ($pending) { 'npm 11.16+ skips install scripts unless allowed. Reinstall with --allow-scripts=openclaw (check.ps1 -Fix launcher).' } else { '' }) })
        }
    }
    $npmV = (Invoke-Tool 'npm' @('--version')).Trim()
    if ($npmV) {
        $new = [version]($npmV -replace '[^\d\.]', '') -ge [version]'11.16'
        [void]$out.Add([ordered]@{ id = 'npm-scripts'; level = 'info'; detail = "npm $npmV"
            fix = $(if ($new) { 'This npm blocks install scripts by default: always add --allow-scripts=openclaw when installing or updating OpenClaw with npm.' } else { 'npm runs install scripts normally.' }) })
    }

    # the Gateway's Scheduled Task: an old one pointing at another install makes updates refuse to migrate forward
    $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'OpenClaw Gateway*' })
    if (-not $tasks) {
        [void]$out.Add([ordered]@{ id = 'gateway-task'; level = 'info'; detail = 'no Gateway service registered'
            fix = 'Fine for chat in a terminal. The computer, browser and phone features need a running Gateway: openclaw gateway run (in a window), or openclaw gateway install to start it with Windows.' })
    }
    foreach ($t in $tasks) {
        $a = $t.Actions | Select-Object -First 1
        $script = [regex]::Match("$($a.Execute) $($a.Arguments)", '(?i)[A-Za-z]:\\[^"]+?\.(cmd|vbs|ps1)').Value
        $stale = $null
        if ($script -and (Test-Path -LiteralPath $script)) {
            $body = [IO.File]::ReadAllText($script)
            foreach ($m in [regex]::Matches($body, '(?i)"?([A-Za-z]:\\[^"\r\n]*?\\(openclaw\.mjs|node\.exe|dist\\[^"\r\n]+?\.(mjs|js)))"?')) { if (-not (Test-Path -LiteralPath $m.Groups[1].Value)) { $stale = $m.Groups[1].Value; break } }
            if (-not $stale -and $pkg.root) { $mm = [regex]::Match($body, '(?i)([A-Za-z]:\\[^"\r\n]*?node_modules\\openclaw)\\'); if ($mm.Success -and $mm.Groups[1].Value.TrimEnd('\') -ne $pkg.root.TrimEnd('\')) { $stale = "another install: $($mm.Groups[1].Value)" } }
        } elseif ($script) { $stale = $script }
        [void]$out.Add([ordered]@{ id = 'gateway-task'; level = $(if ($stale) { 'warn' } elseif ($t.State -eq 'Disabled') { 'warn' } else { 'ok' })
            detail = "$($t.TaskName): $($t.State)$(if ($stale) { ", points at $stale" })"
            fix = $(if ($stale) { 'The Gateway task points at an old or deleted install; updates then refuse to migrate. Re-register it: openclaw gateway install --force (check.ps1 -Fix gateway-task).' } elseif ($t.State -eq 'Disabled') { 'The task is disabled. Enable it in Task Scheduler, or run openclaw gateway install --force.' } else { '' }) })
    }

    $port = 18789
    $up = $false; try { $tcp = New-Object Net.Sockets.TcpClient; $up = $tcp.ConnectAsync('127.0.0.1', $port).Wait(600) -and $tcp.Connected; $tcp.Close() } catch {}
    [void]$out.Add([ordered]@{ id = 'gateway'; level = 'info'; detail = $(if ($up) { "Gateway listening on $port" } else { 'Gateway not running' })
        fix = $(if ($up) { '' } else { 'Only needed for the computer/browser tools, phones and chat channels: openclaw gateway run' }) })

    $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
    [void]$out.Add([ordered]@{ id = 'pwsh'; level = 'info'; detail = $(if ($pwsh) { "PowerShell 7 at $($pwsh.Source)" } else { 'only Windows PowerShell 5.1' })
        fix = $(if ($pwsh) { '' } else { 'Agent commands then run in PowerShell 5.1, where && and || do not work. Optional: winget install Microsoft.PowerShell (check.ps1 -Fix pwsh).' }) })

    # "python" that only opens the Microsoft Store: skills such as python-debugpy and nano-pdf then fail strangely
    $stub = $false
    foreach ($n in 'python3', 'python') {
        $c = Get-Command $n -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c -and $c.Source -like '*\WindowsApps\*') {
            $v = Invoke-Tool $c.Source @('--version')
            if ($global:KitLastExit -eq 9009 -or -not ($v -match 'Python \d')) { $stub = $n; break }
        }
    }
    [void]$out.Add([ordered]@{ id = 'python-alias'; level = $(if ($stub) { 'warn' } else { 'ok' }); detail = $(if ($stub) { "$stub only opens the Microsoft Store" } else { 'python works' })
        fix = $(if ($stub) { 'Install Python (winget install Python.PythonInstallManager), or turn the alias off in Settings > Apps > Advanced app settings > App execution aliases.' } else { '' }) })

    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        $lp = (Invoke-Tool 'git' @('config', '--global', 'core.longpaths')).Trim()
        [void]$out.Add([ordered]@{ id = 'git-longpaths'; level = $(if ($lp -eq 'true') { 'ok' } else { 'info' }); detail = "git core.longpaths = $(if ($lp) { $lp } else { 'not set' })"
            fix = $(if ($lp -eq 'true') { '' } else { 'Deep repositories (node_modules, worktrees) can fail to check out. check.ps1 -Fix git-longpaths sets it for your account.' }) })
    }

    $doc = Join-Path (Get-KitHome) 'doctor.json'
    if (Test-Path -LiteralPath $doc) {
        try {
            $d = [IO.File]::ReadAllText($doc, $script:KitUtf8) | ConvertFrom-Json
            foreach ($f in @($d.findings)) {
                [void]$out.Add([ordered]@{ id = 'doctor'; level = $(if ($f.severity -in 'error', 'warning') { 'warn' } else { 'info' }); detail = "openclaw doctor ($($d.checked)): $($f.message)"
                    fix = 'See: openclaw doctor --lint. Repairs: openclaw doctor --fix (it asks first).'; check = $f.checkId })
            }
        } catch {}
    }
    return $out
}

# What makes OpenClaw awkward on Windows, checked one by one. Each item: id, level (ok | warn | info), detail, fix.
function Get-KitCheck {
    $items = New-Object System.Collections.ArrayList

    $acp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -ErrorAction SilentlyContinue).ACP
    [void]$items.Add([ordered]@{ id = 'utf8'; level = $(if ($acp -eq '65001') { 'ok' } else { 'info' })
        detail = "System code page $acp"; fix = 'windows-kit scripts already read and write UTF-8; other commands may still print mojibake' })

    # OpenClaw supports Node 24.16+ and 26.1+, and asks for 24.22.1+ / 26.12.1+ (keys from the October 2026 eMudhra incident)
    $node = (Invoke-Tool 'node' @('--version')).Trim()
    if (-not $node) {
        [void]$items.Add([ordered]@{ id = 'node'; level = 'warn'; detail = 'Node.js not found'; fix = 'Install Node.js 24 LTS or 26 from nodejs.org (winget install OpenJS.NodeJS.LTS)' })
    } else {
        $v = [version]($node -replace '[^\d\.]', '')
        $level = 'ok'; $fix = ''
        if (($v.Major -eq 24 -and $v -lt [version]'24.16.0') -or ($v.Major -eq 26 -and $v -lt [version]'26.1.0') -or $v.Major -notin 24, 26) { $level = 'warn'; $fix = 'This Node version is not supported by OpenClaw. Install Node 24.22.1+ or 26.12.1+.' }
        elseif (($v.Major -eq 24 -and $v -lt [version]'24.22.1') -or ($v.Major -eq 26 -and $v -lt [version]'26.12.1')) { $level = 'warn'; $fix = 'Supported but missing security fixes: update to 24.22.1+ or 26.12.1+ and the startup warning goes away.' }
        [void]$items.Add([ordered]@{ id = 'node'; level = $level; detail = "Node.js $node"; fix = $fix })
    }

    $claw = Get-Command openclaw -ErrorAction SilentlyContinue
    [void]$items.Add([ordered]@{ id = 'openclaw'; level = $(if ($claw) { 'ok' } else { 'warn' })
        detail = $(if ($claw) { "found: $(Split-Path -Leaf $claw.Source)" } else { 'openclaw is not on PATH' })
        fix = $(if ($claw) { '' } else { 'npm install -g openclaw, then open a new terminal' }) })

    $policy = [string](Get-ExecutionPolicy)
    [void]$items.Add([ordered]@{ id = 'policy'; level = $(if ($policy -in 'Restricted', 'AllSigned') { 'info' } else { 'ok' }); detail = "Execution policy $policy"
        fix = 'windows-kit runs its scripts with -ExecutionPolicy Bypass, so nothing needs changing' })

    $long = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -ErrorAction SilentlyContinue).LongPathsEnabled
    [void]$items.Add([ordered]@{ id = 'longpaths'; level = $(if ($long -eq 1) { 'ok' } else { 'warn' }); detail = "LongPathsEnabled = $long"
        fix = $(if ($long -eq 1) { '' } else { 'Deep node_modules paths can fail. As administrator: Set-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem LongPathsEnabled 1' }) })

    $toast = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -ErrorAction SilentlyContinue).ToastEnabled
    [void]$items.Add([ordered]@{ id = 'toast'; level = $(if ($toast -eq 0) { 'warn' } else { 'ok' }); detail = $(if ($null -eq $toast) { 'ToastEnabled not set (on)' } else { "ToastEnabled = $toast" })
        fix = $(if ($toast -eq 0) { 'Settings > System > Notifications: turn notifications on, or reminders stay silent' } else { '' }) })

    $sys = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
    $freePct = [math]::Round(100 * $sys.FreeSpace / $sys.Size, 1)
    [void]$items.Add([ordered]@{ id = 'disk'; level = $(if ($freePct -lt 10) { 'warn' } else { 'ok' }); detail = "$($env:SystemDrive) $freePct% free"
        fix = $(if ($freePct -lt 10) { 'Free space on the system drive: npm caches and logs grow there' } else { '' }) })

    foreach ($it in (Get-KitClawChecks)) { [void]$items.Add($it) }

    $wsl = Get-Command wsl -ErrorAction SilentlyContinue
    [void]$items.Add([ordered]@{ id = 'wsl'; level = 'info'; detail = $(if ($wsl) { 'WSL is available' } else { 'WSL is not installed' })
        fix = 'Not needed: windows-kit works on native Windows' })

    $warn = @($items | Where-Object { $_.level -eq 'warn' }).Count
    return [ordered]@{ ok = $true; warnings = $warn; items = $items }
}
