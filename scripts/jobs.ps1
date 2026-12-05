# Background jobs, like tmux sessions: start a long command, come back later for its output, stop it.
#   jobs.ps1 -Start -CommandFile <file.txt> [-Name "build"] [-Cwd "D:\proj"] [-Shell powershell|cmd]
#            (the command is written to a file first, so quotes and Chinese survive)
#   jobs.ps1 -List                       every job: running or finished, exit code, how long
#   jobs.ps1 -Log <id or name> [-Tail 60]   the last lines of its output
#   jobs.ps1 -Wait <id or name> [-Seconds 60]   wait until it finishes (or the time is up), then show the tail
#   jobs.ps1 -Stop <id or name>          shows it; add -Yes to stop it and everything it started (ask first)
#   jobs.ps1 -Remove <id or name|done>   forget finished jobs and their logs (add -Yes)
param([switch] $Start, [string] $CommandFile, [string] $Command, [string] $Name, [string] $Cwd, [ValidateSet('powershell', 'cmd')] [string] $Shell = 'powershell',
    [switch] $List, [string] $Log, [int] $Tail = 60, [string] $Wait, [int] $Seconds = 60, [string] $Stop, [string] $Remove, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')
$root = Get-KitHome 'jobs'

function Get-KitJob {
    param([string] $Key)
    $dirs = @(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name)
    foreach ($d in $dirs) {
        $meta = Join-Path $d.FullName 'job.json'
        if (-not (Test-Path -LiteralPath $meta)) { continue }
        $j = [IO.File]::ReadAllText($meta, $script:KitUtf8) | ConvertFrom-Json
        if (-not $Key -or $j.id -eq $Key -or $j.name -eq $Key) { $j | Add-Member -NotePropertyName dir -NotePropertyValue $d.FullName -Force; $j }
    }
}

function Get-One {
    param([string] $Key)
    $j = @(Get-KitJob $Key)
    if (-not $j) { Stop-WithError "No job '$Key'. Run jobs.ps1 -List." }
    return $j[-1]
}

function Read-Tail {
    param($Job, [int] $Lines)
    $out = @()
    foreach ($f in 'out.log', 'err.log') {
        $p = Join-Path $Job.dir $f
        if (Test-Path -LiteralPath $p) {
            $fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')   # the job may still be writing
            try { $text = (New-Object IO.StreamReader($fs, $script:KitUtf8)).ReadToEnd() } finally { $fs.Dispose() }
            if ($text.Trim()) { $out += @($text -split "`r?`n" | ForEach-Object { if ($f -eq 'err.log') { "[err] $_" } else { $_ } }) }
        }
    }
    $out = @($out | Where-Object { $_ -ne '' -and $_ -ne '[err] ' })
    return ($out | Select-Object -Last $Lines) -join "`n"
}

function Get-State {
    param($Job)
    $exitFile = Join-Path $Job.dir 'exit.txt'
    $running = [bool](Get-KitOwnProcess -ProcessId $Job.pid -Started $Job.started_proc)
    $code = $null
    if (Test-Path -LiteralPath $exitFile) { $code = [int](([IO.File]::ReadAllText($exitFile)).Trim()) }
    $state = if ($running) { 'running' } elseif ($null -ne $code) { $(if ($code -eq 0) { 'done' } else { 'failed' }) } else { 'stopped' }
    $begin = [datetime]$Job.started
    $end = if ($running) { Get-Date } elseif (Test-Path -LiteralPath $exitFile) { (Get-Item -LiteralPath $exitFile).LastWriteTime } else { (Get-Item -LiteralPath (Join-Path $Job.dir 'job.json')).LastWriteTime }
    [ordered]@{ id = $Job.id; name = $Job.name; state = $state; exit_code = $code; pid = $Job.pid; started = $begin.ToString('yyyy-MM-dd HH:mm:ss')
        seconds = [int]($end - $begin).TotalSeconds; cwd = $Job.cwd; command = $Job.command; log = (Join-Path $Job.dir 'out.log') }
}

try {
    if ($Start) {
        $cmd = Read-KitText -Text $Command -TextFile $CommandFile
        if (-not $cmd -or -not $cmd.Trim()) { Stop-WithError 'Write the command to a file and pass -CommandFile.' }
        if (-not $Cwd) { $Cwd = (Get-Location).Path }
        if (-not (Test-Path -LiteralPath $Cwd -PathType Container)) { Stop-WithError "Folder not found: $Cwd" }
        $id = (Get-Date).ToString('MMdd-HHmmss') + '-' + (Get-Random -Maximum 100)
        if (-not $Name) { $Name = ($cmd.Trim() -split '\s+')[0] -replace '[^\w\.\-]', '' }
        $dir = Join-Path $root $id
        New-Item -ItemType Directory -Path $dir | Out-Null
        $bom = New-Object System.Text.UTF8Encoding($true)   # Windows PowerShell needs the BOM to read Chinese in a script
        $exitFile = Join-Path $dir 'exit.txt'
        if ($Shell -eq 'cmd') {
            [IO.File]::WriteAllText((Join-Path $dir 'command.cmd'), "@echo off`r`nchcp 65001 >nul`r`n" + $cmd.Trim() + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
            $call = "& cmd.exe /d /c '$dir\command.cmd'"
        } else {
            [IO.File]::WriteAllText((Join-Path $dir 'command.ps1'), $cmd.Trim() + "`r`n", $bom)
            $call = "& '$dir\command.ps1'"
        }
        # The runner writes the log itself. Redirecting with Start-Process would hand the job our own output pipe,
        # and whoever called this script would then wait for the whole job.
        $runner = @(
            '[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)'
            '$ErrorActionPreference = ''Continue'''
            "`$w = New-Object IO.StreamWriter('$dir\out.log', `$true, (New-Object System.Text.UTF8Encoding(`$false))); `$w.AutoFlush = `$true"
            '$global:LASTEXITCODE = 0; $c = 0'
            "try { $call 2>&1 | ForEach-Object { if (`$_ -is [System.Management.Automation.ErrorRecord]) { `$w.WriteLine('[err] ' + `$_.ToString()) } else { `$w.WriteLine((`$_ | Out-String).TrimEnd()) } }"
            '      if ($LASTEXITCODE) { $c = [int]$LASTEXITCODE } }'
            'catch { $w.WriteLine(''[err] '' + $_.ToString()); $c = 1 }'
            "`$w.Close(); [IO.File]::WriteAllText('$exitFile', [string]`$c)"
        ) -join "`r`n"
        [IO.File]::WriteAllText((Join-Path $dir 'runner.ps1'), $runner, $bom)
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$dir\runner.ps1`"") `
            -WorkingDirectory $Cwd -WindowStyle Hidden -PassThru
        $meta = [ordered]@{ id = $id; name = $Name; command = $cmd.Trim(); cwd = $Cwd; shell = $Shell; pid = $p.Id; started = (Get-Date).ToString('s'); started_proc = $p.StartTime.ToString('o') }
        [IO.File]::WriteAllText((Join-Path $dir 'job.json'), ($meta | ConvertTo-Json), $script:KitUtf8)
        Start-Sleep -Milliseconds 600
        $j = Get-One $id
        Out-Result ([ordered]@{ ok = $true; started = (Get-State $j); first_output = (Read-Tail $j 10) }); return
    }

    if ($Log) {
        $j = Get-One $Log
        Out-Result ([ordered]@{ ok = $true; job = (Get-State $j); output = (Read-Tail $j $Tail) }); return
    }

    if ($Wait) {
        $j = Get-One $Wait
        $until = (Get-Date).AddSeconds([math]::Min([math]::Max($Seconds, 1), 600))
        while ((Get-State $j).state -eq 'running' -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 500 }
        $st = Get-State $j
        Out-Result ([ordered]@{ ok = $true; job = $st; finished = ($st.state -ne 'running'); output = (Read-Tail $j $Tail) }); return
    }

    if ($Stop) {
        $j = Get-One $Stop
        $st = Get-State $j
        if ($st.state -ne 'running') { Out-Result ([ordered]@{ ok = $true; job = $st; note = 'It is not running.' }); return }
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; would_stop = $st; note = 'Nothing stopped. Ask the user, then run again with -Yes.' }); return }
        $proc = Get-KitOwnProcess -ProcessId $j.pid -Started $j.started_proc
        if ($proc) { [void](Invoke-Native -File 'taskkill.exe' -Arguments @('/PID', [string]$j.pid, '/T', '/F')) }
        Start-Sleep -Milliseconds 400
        Out-Result ([ordered]@{ ok = $true; stopped = (Get-State $j) }); return
    }

    if ($Remove) {
        $targets = if ($Remove -eq 'done') { @(Get-KitJob | Where-Object { (Get-State $_).state -ne 'running' }) } else { @(Get-One $Remove) }
        $rows = @($targets | ForEach-Object { Get-State $_ })
        if (@($rows | Where-Object { $_.state -eq 'running' })) { Stop-WithError 'That job is still running. Stop it first.' }
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; would_remove = $rows; note = 'Nothing removed. Run again with -Yes to delete these job logs.' }); return }
        foreach ($t in $targets) { if ($t.dir.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { Remove-Item -LiteralPath $t.dir -Recurse -Force } }
        Out-Result ([ordered]@{ ok = $true; removed = $rows }); return
    }

    $all = @(Get-KitJob | ForEach-Object { Get-State $_ })
    Out-Result ([ordered]@{ ok = $true; running = @($all | Where-Object { $_.state -eq 'running' }).Count; jobs = $all; folder = $root })
} catch { Stop-WithError $_.Exception.Message }
