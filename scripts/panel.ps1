# The Windows panel: status, the health check, the Mac-skill-to-Windows overview, which bundled skills can be unlocked on
# Windows, and subagents, drawn as one page (about 20 s: the helpers run side by side).
#   panel.ps1            build and open it (Edge app window, or the default browser)
#   panel.ps1 -NoOpen    build it only (prints the path)
param([switch] $NoOpen)
. (Join-Path $PSScriptRoot 'lib.ps1')

# the helper scripts run side by side, so the page is ready in about the time of the slowest one
function Start-Kit {
    param([string] $Script, [string[]] $Arguments = @())
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot $Script)`" " + ($Arguments -join ' ')
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = $script:KitUtf8
    $p = [System.Diagnostics.Process]::Start($psi)
    return @{ proc = $p; out = $p.StandardOutput.ReadToEndAsync() }
}
function Receive-Kit {
    param($Job)
    try { [void]$Job.proc.WaitForExit(120000); return ($Job.out.Result | ConvertFrom-Json) } catch { return $null }
}

try {
    $kit = [ordered]@{}
    $jobs = @{ w = (Start-Kit 'window.ps1' @('-List')); t = (Start-Kit 'todo.ps1'); j = (Start-Kit 'jobs.ps1' @('-List')); u = (Start-Kit 'usage.ps1' @('-Days', '7')); s = (Start-Kit 'settings.ps1')
        d = (Start-Kit 'deps.ps1' @('-Check', 'all')); a = (Start-Kit 'agents.ps1'); x = (Start-Kit 'setup.ps1') }
    $status = Get-KitStatus; $check = Get-KitCheck
    $w = Receive-Kit $jobs.w; if ($w.ok) { $kit.windows = $w.count }
    $notesDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'OpenClaw Notes'
    $kit.notes = $(if (Test-Path -LiteralPath $notesDir) { @(Get-ChildItem -LiteralPath $notesDir -Filter *.md).Count } else { 0 })
    $t = Receive-Kit $jobs.t; if ($t.ok) { $kit.todo_open = $t.count; $kit.todo_today = @($t.todos | Where-Object { $_.today -or $_.overdue }).Count }
    $j = Receive-Kit $jobs.j; if ($j.ok) { $kit.jobs_running = $j.running }
    $u = Receive-Kit $jobs.u; if ($u.ok) { $kit.usage_7d = $u.total.total }
    $s = Receive-Kit $jobs.s; if ($s.ok) { $kit.volume = $s.volume; $kit.muted = $s.muted; $kit.theme = $s.theme }
    try {
        Add-Type -AssemblyName System.Speech
        $v = @((New-Object System.Speech.Synthesis.SpeechSynthesizer).GetInstalledVoices() | Where-Object { $_.Enabled })
        $kit.voices = $v.Count; $kit.zh_voice = [bool]($v | Where-Object { $_.VoiceInfo.Culture.Name -like 'zh*' })
    } catch {}
    $ws = Get-Service WSearch -ErrorAction SilentlyContinue
    $kit.search = [bool]($ws -and $ws.Status -eq 'Running')
    $kit.edge = [bool](Get-KitEdge)
    $x = Receive-Kit $jobs.x; if ($x.ok) { $kit.auto_use = [bool]$x.auto_use_rule }

    $deps = Receive-Kit $jobs.d; $agents = Receive-Kit $jobs.a
    $data = [ordered]@{ status = $status; check = $check; kit = $kit; deps = $(if ($deps.ok) { $deps } else { $null }); agents = $(if ($agents.ok) { $agents } else { $null }) }
    $page = Write-KitPage -Template 'panel.html' -Data $data -NoOpen:$NoOpen -Width 1200 -Height 900
    Out-Result ([ordered]@{ ok = $true; path = $page.path; opened = (-not $NoOpen); opened_with = $page.opened_with; warnings = $data.check.warnings; kit = $kit })
} catch { Stop-WithError $_.Exception.Message }
