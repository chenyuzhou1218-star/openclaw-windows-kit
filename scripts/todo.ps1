# To-dos, like Apple Reminders / Things: lists, today, due times, done and not done. A due time also pops a Windows notification.
#   todo.ps1 -Add -TextFile <file> [-In "Work"] [-Due "2026-12-05 15:00" | "tomorrow 9:00" | "today" | "+2h"] [-NoRemind]
#   todo.ps1                         open to-dos, by list        -Today   due today or overdue      -All   with the done ones
#   todo.ps1 -In "Work"              one list                    -Lists   the lists and their counts
#   todo.ps1 -Done 3   /  -Undone 3  (several: -Done "3,4")
#   todo.ps1 -Edit 3 [-TextFile <file>] [-Due ... | -Due none] [-In "Home"]
#   todo.ps1 -Delete 3               shows it; add -Yes to delete (ask first)      -ClearDone [-Yes]  remove the done ones
#   todo.ps1 -Page [-NoOpen]         a to-do page
param([switch] $Add, [string] $Text, [string] $TextFile, [string] $In, [string] $Due, [switch] $NoRemind, [switch] $Today, [switch] $All,
    [switch] $Lists, [string] $Done, [string] $Undone, [string] $Edit, [string] $Delete, [switch] $ClearDone, [switch] $Yes, [switch] $Page, [switch] $NoOpen)
. (Join-Path $PSScriptRoot 'lib.ps1')
$store = Join-Path (Get-KitHome) 'todo.json'
$zhTodo = Get-Zh 0x5F85, 0x529E   # to-do

function Read-Store {
    if (-not (Test-Path -LiteralPath $store)) { return [ordered]@{ next_id = 1; items = (New-Object System.Collections.ArrayList) } }
    $raw = [IO.File]::ReadAllText($store, $script:KitUtf8) | ConvertFrom-Json
    $items = New-Object System.Collections.ArrayList
    foreach ($i in @($raw.items)) { if ($i) { [void]$items.Add($i) } }
    return [ordered]@{ next_id = [int]$raw.next_id; items = $items }
}

function Save-Store {
    param($S)
    $tmp = "$store.tmp"
    [IO.File]::WriteAllText($tmp, ([ordered]@{ next_id = $S.next_id; items = @($S.items) } | ConvertTo-Json -Depth 5), $script:KitUtf8)
    Move-Item -LiteralPath $tmp -Destination $store -Force
}

function Get-Ids { param([string] $Value) return @($Value -split '[,\s]+' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ }) }

function Find-Item {
    param($S, [int] $Id)
    $it = $S.items | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if (-not $it) { Stop-WithError "No to-do number $Id. Run todo.ps1 to see the numbers." }
    return $it
}

function Set-Due {
    param($Item, [string] $Value)
    if ($Item.reminder) { [void](Remove-KitReminder -Name $Item.reminder); $Item.reminder = $null }
    if (-not $Value -or $Value -eq 'none') { $Item.due = $null; $Item.due_has_time = $false; return }
    $t = ConvertTo-KitTime $Value
    $Item.due = $t.when.ToString('s'); $Item.due_has_time = [bool]$t.has_time
}

function Set-Reminder {
    param($Item)
    if ($Item.reminder) { [void](Remove-KitReminder -Name $Item.reminder); $Item.reminder = $null }
    if ($NoRemind -or $Item.done -or -not $Item.due -or -not $Item.due_has_time) { return }
    $when = [datetime]$Item.due
    if ($when -le (Get-Date).AddSeconds(30)) { return }
    $Item.reminder = New-KitReminder -Text $Item.text -When $when -Title "OpenClaw $zhTodo" -Prefix 'Todo'
}

function ConvertTo-Row {
    param($Item)
    $row = [ordered]@{ id = $Item.id; text = $Item.text; list = $Item.list; done = [bool]$Item.done; due = $null; overdue = $false; today = $false; remind = [bool]$Item.reminder }
    if ($Item.due) {
        $d = [datetime]$Item.due
        $row.due = $(if ($Item.due_has_time) { $d.ToString('yyyy-MM-dd HH:mm') } else { $d.ToString('yyyy-MM-dd') })
        $end = $(if ($Item.due_has_time) { $d } else { $d.Date.AddDays(1) })
        $row.overdue = (-not $Item.done) -and $end -lt (Get-Date)
        $row.today = $d.Date -eq (Get-Date).Date
    }
    if ($Item.done -and $Item.done_at) { $row.done_at = ([datetime]$Item.done_at).ToString('yyyy-MM-dd HH:mm') }
    return $row
}

try {
    $s = Read-Store

    if ($Add) {
        $body = Read-KitText -Text $Text -TextFile $TextFile
        if (-not $body -or -not $body.Trim()) { Stop-WithError 'Give -TextFile with the to-do.' }
        $item = [pscustomobject][ordered]@{ id = $s.next_id; text = ($body.Trim() -replace '\s*\r?\n\s*', ' '); list = $(if ($In) { $In.Trim() } else { 'Inbox' })
            due = $null; due_has_time = $false; created = (Get-Date).ToString('s'); done = $false; done_at = $null; reminder = $null }
        if ($Due) { Set-Due $item $Due }
        Set-Reminder $item
        [void]$s.items.Add($item); $s.next_id++
        Save-Store $s
        Out-Result ([ordered]@{ ok = $true; added = (ConvertTo-Row $item) }); return
    }

    if ($Done -or $Undone) {
        $changed = @()
        foreach ($id in (Get-Ids $(if ($Done) { $Done } else { $Undone }))) {
            $it = Find-Item $s $id
            $it.done = [bool]$Done
            $it.done_at = $(if ($Done) { (Get-Date).ToString('s') } else { $null })
            Set-Reminder $it
            $changed += (ConvertTo-Row $it)
        }
        if (-not $changed) { Stop-WithError 'Give the to-do number, e.g. -Done 3.' }
        Save-Store $s
        Out-Result ([ordered]@{ ok = $true; changed = $changed }); return
    }

    if ($Edit) {
        $it = Find-Item $s ([int]$Edit)
        $body = Read-KitText -Text $Text -TextFile $TextFile
        if ($body -and $body.Trim()) { $it.text = $body.Trim() -replace '\s*\r?\n\s*', ' ' }
        if ($In) { $it.list = $In.Trim() }
        if ($Due) { Set-Due $it $Due }
        Set-Reminder $it
        Save-Store $s
        Out-Result ([ordered]@{ ok = $true; edited = (ConvertTo-Row $it) }); return
    }

    if ($Delete -or $ClearDone) {
        $targets = if ($ClearDone) { @($s.items | Where-Object { $_.done }) } else { @(Get-Ids $Delete | ForEach-Object { Find-Item $s $_ }) }
        if (-not $targets) { Out-Result ([ordered]@{ ok = $true; deleted = @(); note = 'Nothing to delete.' }); return }
        $rows = @($targets | ForEach-Object { ConvertTo-Row $_ })
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; would_delete = $rows; note = 'Nothing deleted. Ask the user, then run again with -Yes.' }); return }
        foreach ($t in $targets) { if ($t.reminder) { [void](Remove-KitReminder -Name $t.reminder) }; $s.items.Remove($t) }
        Save-Store $s
        Out-Result ([ordered]@{ ok = $true; deleted = $rows }); return
    }

    $rows = @($s.items | ForEach-Object { ConvertTo-Row $_ })

    if ($Lists) {
        $groups = @($rows | Group-Object { $_.list } | ForEach-Object {
            [ordered]@{ list = $_.Name; open = @($_.Group | Where-Object { -not $_.done }).Count; done = @($_.Group | Where-Object { $_.done }).Count } })
        Out-Result ([ordered]@{ ok = $true; lists = $groups }); return
    }

    if ($Page) {
        $pg = Write-KitPage -Template 'todo.html' -Data ([ordered]@{ generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); items = $rows }) -NoOpen:$NoOpen -Width 1040 -Height 820
        Out-Result ([ordered]@{ ok = $true; path = $pg.path; opened_with = $pg.opened_with; open = @($rows | Where-Object { -not $_.done }).Count }); return
    }

    $view = $rows
    if (-not $All) { $view = @($view | Where-Object { -not $_.done }) }
    if ($In) { $view = @($view | Where-Object { $_.list -eq $In }) }
    if ($Today) { $view = @($view | Where-Object { $_.today -or $_.overdue }) }
    $view = @($view | Sort-Object @{ e = { [int][bool]$_.done } }, @{ e = { if ($_.due) { $_.due } else { '9999' } } }, @{ e = { $_.id } })
    Out-Result ([ordered]@{ ok = $true; count = $view.Count; overdue = @($view | Where-Object { $_.overdue }).Count; todos = $view; store = $store })
} catch { Stop-WithError $_.Exception.Message }
