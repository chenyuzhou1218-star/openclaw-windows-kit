# Subagents and coding workers on Windows.
#   agents.ps1                         agents, subagent limits, recent subagent runs, coding-agent readiness (claude, codex, opencode, agy)
#   agents.ps1 -Runs [-Minutes 120]    subagent sessions active in the last N minutes
#   agents.ps1 -CodingAgent [-Yes]     turn on the bundled coding-agent skill (shows the change; config is backed up first)
#   agents.ps1 -SubagentModel "anthropic/claude-sonnet-5-5" [-MaxConcurrent 4] [-MaxDepth 2] [-Yes]   cheaper, tamer subagents
#   agents.ps1 -Team [-Prefix work] [-WorkspaceRoot "D:\agents"] [-Yes]   coordinator + researcher + writer + reviewer
#   agents.ps1 -Restore latest [-Yes]  put back the config saved before the last change
#   agents.ps1 -Delegate claude|codex|agy -TaskFile <task.md> -Cwd <project> [-Full] [-Yes]
#              hand a coding task to a CLI agent as a background job (jobs.ps1 shows its log); -Full skips its permission prompts
param([switch] $Runs, [int] $Minutes = 120, [switch] $CodingAgent, [string] $SubagentModel, [int] $MaxConcurrent = 0, [int] $MaxDepth = 0,
    [switch] $Team, [string] $Prefix, [string] $WorkspaceRoot, [string] $Restore, [ValidateSet('', 'claude', 'codex', 'agy', 'opencode')] [string] $Delegate = '',
    [string] $TaskFile, [string] $Cwd, [switch] $Full, [switch] $UseMainCodexLogin, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')

$script:CfgPath = $null
function Get-ConfigPath {
    if ($script:CfgPath) { return $script:CfgPath }
    $p = $env:OPENCLAW_CONFIG_PATH
    if (-not $p) { $d = $(if ($env:OPENCLAW_STATE_DIR) { $env:OPENCLAW_STATE_DIR } else { Join-Path $env:USERPROFILE '.openclaw' }); $f = Join-Path $d 'openclaw.json'; if (Test-Path -LiteralPath $f) { $p = $f } }
    if (-not $p) { $p = ((Invoke-Tool 'openclaw' @('config', 'file')).Trim() -split "`n")[-1].Trim() }
    if (-not $p) { $p = Join-Path $env:USERPROFILE '.openclaw\openclaw.json' }
    $script:CfgPath = $p; return $p
}
# read the config file directly (fast); if it is JSON5 that plain JSON cannot read, ask openclaw config get
$script:CfgObj = $null; $script:CfgTried = $false
function Get-ConfigValue {
    param([string] $Path)
    if (-not $script:CfgTried) { $script:CfgTried = $true; try { $script:CfgObj = [IO.File]::ReadAllText((Get-ConfigPath), $script:KitUtf8) | ConvertFrom-Json } catch { $script:CfgObj = $null } }
    if ($script:CfgObj) {
        $node = $script:CfgObj
        foreach ($part in ($Path -split '\.')) { if ($null -eq $node) { break }; $node = $node.$part }
        return $node
    }
    $v = Invoke-Tool 'openclaw' @('config', 'get', $Path, '--json'); if ($global:KitLastExit) { return $null }; try { return ($v | ConvertFrom-Json) } catch { return $v.Trim() }
}

function Save-ConfigBackup {
    $src = Get-ConfigPath
    $dst = Join-Path (Get-KitHome 'backups') ('openclaw-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.json')
    Copy-Item -LiteralPath $src -Destination $dst -Force
    return $dst
}

# a change is a list of (path, new value). It goes to OpenClaw as one patch file (openclaw config patch --file), so no value
# passes through command-line quoting, which Windows PowerShell 5.1 mangles. Preview validates it with --dry-run.
function New-PatchFile {
    param([object[]] $Changes)
    $root = [ordered]@{}
    foreach ($c in $Changes) {
        $node = $root; $parts = $c[0] -split '\.'
        for ($i = 0; $i -lt $parts.Count - 1; $i++) { if (-not $node.Contains($parts[$i])) { $node[$parts[$i]] = [ordered]@{} }; $node = $node[$parts[$i]] }
        $node[$parts[-1]] = $c[1]
    }
    $file = Join-Path (Get-KitHome 'backups') 'pending-patch.json'
    [IO.File]::WriteAllText($file, ($root | ConvertTo-Json -Depth 12), $script:KitUtf8)
    return $file
}

function Invoke-Change {
    param([object[]] $Changes, [string] $What)
    $rows = @($Changes | ForEach-Object { [ordered]@{ path = $_[0]; from = (Get-ConfigValue $_[0]); to = $_[1] } })
    $patch = New-PatchFile $Changes
    if (-not $Yes) {
        $dry = Invoke-Tool 'openclaw' @('config', 'patch', '--file', $patch, '--dry-run')
        $valid = ($global:KitLastExit -eq 0)
        Remove-Item -LiteralPath $patch -Force
        Out-Result ([ordered]@{ ok = $true; preview = $true; change = $What; config = (Get-ConfigPath); edits = $rows; dry_run_valid = $valid
            note = 'Nothing changed. Show the user these edits; run again with -Yes after they agree. The config is backed up first.' }); exit 0
    }
    $bak = Save-ConfigBackup
    $out = Invoke-Tool 'openclaw' @('config', 'patch', '--file', $patch)
    $code = $global:KitLastExit
    Remove-Item -LiteralPath $patch -Force
    if ($code) { Copy-Item -LiteralPath $bak -Destination (Get-ConfigPath) -Force; Stop-WithError "openclaw config patch failed, config restored from the backup. $out" }
    [void](Invoke-Tool 'openclaw' @('config', 'validate'))
    return [ordered]@{ ok = $true; changed = $What; edits = $rows; backup = $bak; valid = (-not $global:KitLastExit)
        after = 'Restart the Gateway if it runs (openclaw gateway restart) so it picks this up. Undo: agents.ps1 -Restore latest -Yes' }
}

function Get-Cli {
    param([string] $Name)
    $c = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    $row = [ordered]@{ name = $Name; installed = [bool]$c; path = $(if ($c) { $c.Source } else { $null }); signed_in = $null; note = '' }
    if (-not $c) { return $row }
    switch ($Name) {
        'claude' { try { $row.signed_in = [bool]((Invoke-Tool 'claude' @('auth', 'status', '--json')) | ConvertFrom-Json).loggedIn } catch {} }   # only the yes/no, never the account
        'codex' {
            [void](Invoke-Tool 'codex' @('login', 'status')); $row.signed_in = ($global:KitLastExit -eq 0)
            $old = $env:CODEX_HOME; $env:CODEX_HOME = Join-Path $env:USERPROFILE '.codex-coding-agent'
            try { if (Test-Path -LiteralPath $env:CODEX_HOME) { [void](Invoke-Tool 'codex' @('login', 'status')); $row.worker_home_signed_in = ($global:KitLastExit -eq 0) } else { $row.worker_home_signed_in = $false } }
            finally { $env:CODEX_HOME = $old }
            if (-not $row.worker_home_signed_in) { $row.note = 'coding-agent wants a separate Codex login in ~\.codex-coding-agent: the user runs  $env:CODEX_HOME="$HOME\.codex-coding-agent"; codex login --device-auth' }
        }
        'agy' { $row.note = 'Antigravity CLI. coding-agent does not list it, but agents.ps1 -Delegate agy can run it.' }
    }
    return $row
}

try {
    if ($Restore) {
        $dir = Get-KitHome 'backups'
        $file = $(if ($Restore -eq 'latest') { (Get-ChildItem -LiteralPath $dir -Filter 'openclaw-*.json' | Sort-Object Name -Descending | Select-Object -First 1).FullName } else { $Restore })
        if (-not $file -or -not (Test-Path -LiteralPath $file)) { Stop-WithError 'No config backup found.' }
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; preview = $true; would_restore = $file; over = (Get-ConfigPath); note = 'Run again with -Yes after the user agrees.' }); return }
        $now = Save-ConfigBackup
        Copy-Item -LiteralPath $file -Destination (Get-ConfigPath) -Force
        Out-Result ([ordered]@{ ok = $true; restored = $file; previous_saved_as = $now }); return
    }

    if ($CodingAgent) {
        $r = Invoke-Change @(, @('skills.entries.coding-agent.enabled', $true)) 'enable the coding-agent skill'
        $info = Invoke-ClawJson @('skills', 'info', 'coding-agent', '--json')
        $r.ready = [bool]$info.eligible; $r.missing = $info.missing
        Out-Result $r; return
    }

    if ($SubagentModel -or $MaxConcurrent -or $MaxDepth) {
        $ch = @()
        if ($SubagentModel) { $ch += , @('agents.defaults.subagents.model', $SubagentModel) }
        if ($MaxConcurrent) { $ch += , @('agents.defaults.subagents.maxConcurrent', [int]$MaxConcurrent) }
        if ($MaxDepth) { $ch += , @('agents.defaults.subagents.maxSpawnDepth', [int][math]::Min(5, [math]::Max(1, $MaxDepth))) }
        Out-Result (Invoke-Change $ch 'subagent defaults'); return
    }

    if ($Team) {
        $ids = @('coordinator', 'researcher', 'writer', 'reviewer') | ForEach-Object { if ($Prefix) { "$Prefix-$_" } else { $_ } }
        $have = @((Invoke-ClawJson @('agents', 'list', '--json')) | ForEach-Object { $_.id })
        $clash = @($ids | Where-Object { $have -contains $_ })
        if ($clash) { Stop-WithError ('These agent ids exist already: ' + ($clash -join ', ') + '. Use -Prefix.') }
        $argv = @('agents', 'team', 'create', '--non-interactive', '--json')
        if ($Prefix) { $argv += @('--prefix', $Prefix) }
        if ($WorkspaceRoot) { $argv += @('--workspace-root', $WorkspaceRoot) }
        if (-not $Yes) {
            Out-Result ([ordered]@{ ok = $true; preview = $true; would_create = $ids; command = 'openclaw ' + ($argv -join ' '); workspaces = $(if ($WorkspaceRoot) { $WorkspaceRoot } else { 'next to the main workspace (~\.openclaw)' })
                note = 'Creates four agents, each with its own workspace; the coordinator may hand work to the other three. Run with -Yes after the user agrees.' }); return
        }
        $bak = Save-ConfigBackup
        $res = Invoke-ClawJson $argv
        if (-not $res) { Stop-WithError "openclaw agents team create failed; the config backup is $bak" }
        Out-Result ([ordered]@{ ok = $true; created = $res; backup = $bak; talk_to = "openclaw agent --agent $($ids[0]) --message-file <file>" }); return
    }

    if ($Delegate) {
        if (-not $TaskFile -or -not (Test-Path -LiteralPath $TaskFile)) { Stop-WithError 'Write the task to a file and pass -TaskFile.' }
        if (-not $Cwd -or -not (Test-Path -LiteralPath $Cwd -PathType Container)) { Stop-WithError 'Give -Cwd: the project folder the worker may change.' }
        $cwdFull = (Resolve-Path -LiteralPath $Cwd).Path
        $state = Join-Path $env:USERPROFILE '.openclaw'
        if ($cwdFull.StartsWith($state, [StringComparison]::OrdinalIgnoreCase)) { Stop-WithError 'Coding workers must not run inside ~\.openclaw (OpenClaw''s own state).' }
        $cli = Get-Cli $Delegate
        if (-not $cli.installed) { Stop-WithError "$Delegate is not installed. deps.ps1 -Plan coding-agent lists the ways to get one." }
        $task = (Resolve-Path -LiteralPath $TaskFile).Path
        # PowerShell has no "< file" redirection: the task is piped in as UTF-8 instead, so Chinese and quotes survive
        $pipe = "`$OutputEncoding = New-Object System.Text.UTF8Encoding(`$false); Get-Content -Raw -Encoding UTF8 -LiteralPath '$task' | "
        $cmd = switch ($Delegate) {
            'claude' { $pipe + 'claude --print --permission-mode ' + $(if ($Full) { 'bypassPermissions' } else { 'acceptEdits' }) }
            'agy' { $pipe + 'agy --print ' + $(if ($Full) { '--dangerously-skip-permissions' } else { '--mode accept-edits' }) }
            'opencode' { $pipe + 'opencode run' }
            'codex' {
                $homeLine = $(if ($UseMainCodexLogin) { '' } else { "`$env:CODEX_HOME = '$env:USERPROFILE\.codex-coding-agent'; " })
                'Remove-Item Env:CODEX_API_KEY, Env:CODEX_ACCESS_TOKEN, Env:OPENAI_API_KEY -ErrorAction SilentlyContinue; ' + $homeLine + $pipe + 'codex exec ' + $(if ($Full) { '--dangerously-bypass-approvals-and-sandbox ' } else { '--sandbox workspace-write ' }) + '-'
            }
        }
        if ($Delegate -eq 'codex' -and -not $UseMainCodexLogin -and -not $cli.worker_home_signed_in) { Stop-WithError $cli.note }
        if ($Delegate -eq 'claude' -and $cli.signed_in -eq $false) { Stop-WithError 'Claude Code is not signed in: the user runs  claude  once and signs in.' }
        if (-not $Yes) {
            Out-Result ([ordered]@{ ok = $true; preview = $true; worker = $Delegate; folder = $cwdFull; task_file = $task; command = $cmd
                permissions = $(if ($Full) { 'FULL: the worker runs commands and edits files without asking' } else { 'edits files in the folder; asks or refuses before other commands' })
                note = 'Nothing started. Tell the user the folder and permissions; run with -Yes after they agree. Follow it with jobs.ps1 -Log / -Wait.' }); return
        }
        $cmdFile = Join-Path (Get-KitHome 'jobs') ('delegate-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.txt')
        [IO.File]::WriteAllText($cmdFile, $cmd, $script:KitUtf8)
        $j = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'jobs.ps1') -Start -CommandFile $cmdFile -Name "$Delegate-worker" -Cwd $cwdFull) -join "`n" | ConvertFrom-Json
        Remove-Item -LiteralPath $cmdFile -Force -ErrorAction SilentlyContinue
        if (-not $j.ok) { Stop-WithError $j.error }
        Out-Result ([ordered]@{ ok = $true; started = $j.started; follow = "jobs.ps1 -Log $($j.started.id)  /  jobs.ps1 -Wait $($j.started.id) -Seconds 300"; stop = "jobs.ps1 -Stop $($j.started.id) -Yes" }); return
    }

    # status
    $sessions = Invoke-ClawJson @('sessions', '--json', '--all-agents', '--limit', '300')
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $runsList = @(@($sessions.sessions) | Where-Object { $_.key -match ':subagent:' -and ($now - [int64]$_.updatedAt) -le $Minutes * 60000 } | ForEach-Object {
        [ordered]@{ key = $_.key; agent = $_.agentId; model = $_.model; minutes_ago = [int](($now - [int64]$_.updatedAt) / 60000); tokens = $_.totalTokens; aborted = [bool]$_.abortedLastRun } })
    if ($Runs) { Out-Result ([ordered]@{ ok = $true; minutes = $Minutes; subagent_runs = $runsList }); return }

    # agents and coding-agent readiness come from the config file and PATH: each openclaw call costs 10-20 s on a slow PC
    $defModel = Get-ConfigValue 'agents.defaults.model'; if ($defModel.primary) { $defModel = $defModel.primary }
    $entries = Get-ConfigValue 'agents.entries'
    $agents = @($(if ($entries) { $entries.PSObject.Properties } else { @() }) | ForEach-Object {
        $e = $_.Value; $m = $e.model; if ($m.primary) { $m = $m.primary }
        [ordered]@{ id = $_.Name; name = $(if ($e.identity.name) { $e.identity.name } else { $e.name }); model = $(if ($m) { $m } else { $defModel }); workspace = $e.workspace } })
    if (-not $agents) { $agents = @([ordered]@{ id = 'main'; name = 'main'; model = $defModel }) }
    $sub = Get-ConfigValue 'agents.defaults.subagents'
    $limits = [ordered]@{ model = $(if ($sub.model) { $sub.model } else { 'same as the parent' }); maxConcurrent = $(if ($sub.maxConcurrent) { $sub.maxConcurrent } else { 8 })
        maxSpawnDepth = $(if ($sub.maxSpawnDepth) { $sub.maxSpawnDepth } else { 5 }); maxChildrenPerAgent = $(if ($sub.maxChildrenPerAgent) { $sub.maxChildrenPerAgent } else { 5 })
        archiveAfterMinutes = $(if ($sub.archiveAfterMinutes) { $sub.archiveAfterMinutes } else { 60 }) }
    $clis = @('claude', 'codex', 'opencode', 'agy' | ForEach-Object { Get-Cli $_ })
    $caOn = [bool](Get-ConfigValue 'skills.entries.coding-agent.enabled')
    $caBins = [bool]@($clis | Where-Object { $_.installed -and $_.name -in 'claude', 'codex', 'opencode' }).Count
    # is the Gateway listening? a quick socket test instead of a slow status call
    $port = Get-ConfigValue 'gateway.port'; if (-not $port) { $port = 18789 }
    $gwUp = $false
    try { $tcp = New-Object Net.Sockets.TcpClient; $gwUp = $tcp.ConnectAsync('127.0.0.1', [int]$port).Wait(700) -and $tcp.Connected; $tcp.Close() } catch {}
    $jobs = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'jobs.ps1') -List) -join "`n" | ConvertFrom-Json
    Out-Result ([ordered]@{ ok = $true; agents = $agents; subagent_limits = $limits; subagent_runs = $runsList
        coding_agent = [ordered]@{ enabled = $caOn; ready = ($caOn -and $caBins); clis = $clis }
        workers = @($jobs.jobs | Where-Object { $_.name -like '*-worker' })
        gateway_running = $gwUp
        note = 'Subagents inside a chat need no setup. Long coding work goes to agents.ps1 -Delegate; check -Runs and jobs.ps1 -List for progress.' })
} catch { Stop-WithError $_.Exception.Message }
