# A Windows notification (the toast in the corner of the screen).
#   notify.ps1 -Title "OpenClaw" -Text "Build finished"
#   notify.ps1 -TextFile "<file with the text, UTF-8>"   (for text that came from a person or a web page)
#   (reminders run it with -TitleFile, -TextFile and -Cleanup, which deletes those two files after the toast)
param([string] $Title = 'OpenClaw', [string] $Text, [string] $TextFile, [string] $TitleFile, [switch] $Cleanup)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    $Text = (Read-KitText -Text $Text -TextFile $TextFile).Trim()
    if ($TitleFile -and (Test-Path -LiteralPath $TitleFile)) { $Title = ([IO.File]::ReadAllText($TitleFile, $script:KitUtf8)).Trim() }
    if (-not $Text) { Stop-WithError 'Give -Text or -TextFile.' }
    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
    [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
    $t = [Security.SecurityElement]::Escape($Title)
    $b = [Security.SecurityElement]::Escape($Text)
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast><visual><binding template='ToastGeneric'><text>$t</text><text>$b</text></binding></visual><audio src='ms-winsoundevent:Notification.Reminder'/></toast>")
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    # Windows PowerShell's own app id: notifications show under "Windows PowerShell" with no app to register
    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
    if ($Cleanup) {
        $rdir = Get-KitHome 'reminders'
        foreach ($f in @($TextFile, $TitleFile)) {
            if ($f -and (Test-Path -LiteralPath $f) -and ((Resolve-Path -LiteralPath $f).Path.StartsWith($rdir, [StringComparison]::OrdinalIgnoreCase))) { Remove-Item -LiteralPath $f -Force }
        }
    }
    Out-Result ([ordered]@{ ok = $true; shown = $true; title = $Title; text = $Text })
} catch { Stop-WithError $_.Exception.Message }
