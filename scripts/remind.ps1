# Reminders: a one-time Windows notification at a set time, kept in Task Scheduler under \OpenClaw\ (works with OpenClaw closed).
#   remind.ps1 -Text "Drink water" -InMinutes 10
#   remind.ps1 -Text "Meeting" -At "15:30"            (today, or tomorrow if that time has passed)
#   remind.ps1 -Text "Rent" -At "2026-12-31 09:00"     (also "+20m", "+2h", "tomorrow 9:00")
#   remind.ps1 -TextFile "<file, UTF-8>" -InMinutes 10   (for text that came from a person or a web page)
#   remind.ps1 -List
#   remind.ps1 -Cancel "<name from -List>"
param([string] $Text, [string] $TextFile, [int] $InMinutes = 0, [string] $At, [switch] $List, [string] $Cancel)
. (Join-Path $PSScriptRoot 'lib.ps1')
$folder = '\OpenClaw\'
try {
    if ($List) {
        $tasks = @(Get-ScheduledTask -TaskPath $folder -ErrorAction SilentlyContinue | ForEach-Object {
            $info = $_ | Get-ScheduledTaskInfo
            [ordered]@{ name = $_.TaskName; text = $_.Description; next_run = $(if ($info.NextRunTime) { $info.NextRunTime.ToString('yyyy-MM-dd HH:mm') } else { $null }) }
        })
        Out-Result ([ordered]@{ ok = $true; reminders = $tasks }); return
    }
    if ($Cancel) {
        if (-not (Remove-KitReminder -Name $Cancel)) { Stop-WithError "No reminder named '$Cancel'. Use -List to see them." }
        Out-Result ([ordered]@{ ok = $true; cancelled = $Cancel }); return
    }
    $Text = (Read-KitText -Text $Text -TextFile $TextFile)
    if ($Text) { $Text = $Text.Trim() }
    if (-not $Text) { Stop-WithError 'Give -Text or -TextFile, and -InMinutes or -At.' }
    if ($InMinutes -gt 0) { $when = (Get-Date).AddMinutes($InMinutes) }
    elseif ($At) {
        $t = ConvertTo-KitTime $At
        $when = $t.when
        if (-not $t.has_time) { $when = $when.AddHours(9) }   # a day with no time: 09:00
    } else { Stop-WithError 'Give -InMinutes or -At.' }
    $name = New-KitReminder -Text $Text -When $when
    Out-Result ([ordered]@{ ok = $true; name = $name; at = $when.ToString('yyyy-MM-dd HH:mm'); text = $Text })
} catch { Stop-WithError $_.Exception.Message }
