# Apps: what is open, open one, close one.
#   apps.ps1 -List                       windows that are open now
#   apps.ps1 -Find "calc"                installed apps whose name matches (Start menu)
#   apps.ps1 -Open "Calculator"          a Start menu app by name, or a program / file / URL
#   apps.ps1 -Close "notepad"            shows what would close; add -Yes to close it (ask the user first)
param([switch] $List, [string] $Find, [string] $Open, [string] $Close, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    # names follow the Windows language (Calculator has a Chinese name on Chinese Windows); the app id is the same everywhere
    if ($Find) {
        $apps = @(Get-StartApps | Where-Object { $_.Name -like "*$Find*" -or $_.AppID -like "*$Find*" } | Select-Object -First 20 | ForEach-Object { [ordered]@{ name = $_.Name; id = $_.AppID } })
        Out-Result ([ordered]@{ ok = $true; apps = $apps }); return
    }
    if ($Open) {
        $all = Get-StartApps
        $app = $all | Where-Object { $_.Name -eq $Open } | Select-Object -First 1
        if (-not $app) { $app = $all | Where-Object { $_.Name -like "*$Open*" } | Select-Object -First 1 }
        if (-not $app) { $app = $all | Where-Object { $_.AppID -like "*$Open*" } | Select-Object -First 1 }
        if ($app) {
            Start-Process "shell:AppsFolder\$($app.AppID)"
            Out-Result ([ordered]@{ ok = $true; opened = $app.Name }); return
        }
        Start-Process $Open
        Out-Result ([ordered]@{ ok = $true; opened = $Open }); return
    }
    if ($Close) {
        $procs = @(Get-Process -Name $Close -ErrorAction SilentlyContinue)
        if (-not $procs) { $procs = @(Get-Process | Where-Object { $_.MainWindowTitle -like "*$Close*" }) }
        if (-not $procs) { Stop-WithError "Nothing open matches '$Close'." }
        $rows = @($procs | ForEach-Object { [ordered]@{ pid = $_.Id; name = $_.ProcessName; window = $_.MainWindowTitle } })
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; would_close = $rows; note = 'Nothing closed. Confirm with the user, then run again with -Yes.' }); return }
        foreach ($p in $procs) { if ($p.MainWindowHandle -ne 0) { [void]$p.CloseMainWindow() } }
        Start-Sleep -Seconds 2
        $left = @($procs | Where-Object { -not $_.HasExited })
        Out-Result ([ordered]@{ ok = $true; closed = @($rows | Where-Object { $_.pid -notin $left.Id }); still_open = @($left | ForEach-Object { $_.ProcessName }); note = 'Apps were asked to close, as with the X button; one with unsaved work may still be asking.' })
        return
    }
    $wins = @(Get-Process | Where-Object { $_.MainWindowTitle } | Sort-Object ProcessName | ForEach-Object {
        [ordered]@{ pid = $_.Id; name = $_.ProcessName; window = $_.MainWindowTitle; memory_mb = [math]::Round($_.WorkingSet64 / 1MB) }
    })
    Out-Result ([ordered]@{ ok = $true; windows = $wins })
} catch { Stop-WithError $_.Exception.Message }
