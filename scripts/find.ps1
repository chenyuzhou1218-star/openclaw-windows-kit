# Find files by name in the user's folders (Desktop, Documents, Downloads, Pictures, Videos, Music), newest first.
#   find.ps1 -Name "*.pdf"
#   find.ps1 -Name "report" -In "D:\Work" -Max 20
param([Parameter(Mandatory)] [string] $Name, [string] $In, [int] $Max = 30)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    $pattern = $(if ($Name -match '[\*\?]') { $Name } else { "*$Name*" })
    $roots = if ($In) { @($In) } else {
        @('Desktop', 'MyDocuments', 'MyPictures', 'MyVideos', 'MyMusic' | ForEach-Object { [Environment]::GetFolderPath($_) }) +
        @(Join-Path $env:USERPROFILE 'Downloads')
    }
    $hits = foreach ($r in $roots) {
        if (Test-Path $r) { Get-ChildItem -Path $r -Filter $pattern -Recurse -File -ErrorAction SilentlyContinue }
    }
    $rows = @($hits | Sort-Object LastWriteTime -Descending | Select-Object -First $Max | ForEach-Object {
        [ordered]@{ path = $_.FullName; size_kb = [math]::Round($_.Length / 1KB, 1); modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
    })
    Out-Result ([ordered]@{ ok = $true; pattern = $pattern; searched = $roots; files = $rows })
} catch { Stop-WithError $_.Exception.Message }
