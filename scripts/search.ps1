# Search like Spotlight: file names and file contents through the Windows Search index (fast, everything indexed).
# If indexing is off, it falls back to a name-only walk of the user's folders.
#   search.ps1 -Query "invoice"                       names and contents
#   search.ps1 -Query "invoice" -NameOnly             names only
#   search.ps1 -QueryFile <file>                      the words from a file (for text from a person or a web page)
#   search.ps1 -Query "budget" -Kind document|picture|music|video|folder|email|program [-Ext pdf] [-In "D:\Work"] [-Days 30] [-Max 30]
param([string] $Query, [string] $QueryFile, [switch] $NameOnly, [string] $Kind, [string] $Ext, [string] $In, [int] $Days = 0, [int] $Max = 30)
. (Join-Path $PSScriptRoot 'lib.ps1')

function Get-Fallback {
    param([string] $Words)
    $roots = if ($In) { @($In) } else {
        @('Desktop', 'MyDocuments', 'MyPictures', 'MyVideos', 'MyMusic' | ForEach-Object { [Environment]::GetFolderPath($_) }) + @(Join-Path $env:USERPROFILE 'Downloads')
    }
    $pattern = if ($Ext) { "*$Words*.$($Ext.TrimStart('.'))" } else { "*$Words*" }
    $hits = foreach ($r in $roots) { if (Test-Path -LiteralPath $r) { Get-ChildItem -LiteralPath $r -Filter $pattern -Recurse -File -ErrorAction SilentlyContinue } }
    if ($Days -gt 0) { $hits = $hits | Where-Object { $_.LastWriteTime -ge (Get-Date).AddDays(-$Days) } }
    return @($hits | Sort-Object LastWriteTime -Descending | Select-Object -First $Max | ForEach-Object {
        [ordered]@{ path = $_.FullName; name = $_.Name; kind = $null; size_kb = [math]::Round($_.Length / 1KB, 1); modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); matched = 'name' } })
}

try {
    $words = Read-KitText -Text $Query -TextFile $QueryFile
    if (-not $words -or -not $words.Trim()) { Stop-WithError 'Give -Query (or -QueryFile) with what to look for.' }
    $words = ($words.Trim() -replace '\s+', ' ')
    if ($words.Length -gt 200) { $words = $words.Substring(0, 200) }
    $Max = [math]::Max(1, [math]::Min($Max, 200))

    $svc = Get-Service WSearch -ErrorAction SilentlyContinue
    $useIndex = $svc -and $svc.Status -eq 'Running'
    $rows = @(); $how = 'index'; $why = ''
    if ($useIndex) {
        try {
            $q = $words -replace "'", "''" -replace '"', ''
            $like = $q -replace '[%_\[]', '[$0]'
            $nameCond = "System.FileName LIKE '%$like%'"
            $terms = @($q -split ' ' | Where-Object { $_ } | ForEach-Object { "`"$_*`"" }) -join ' AND '
            $where = if ($NameOnly) { $nameCond } else { "($nameCond OR CONTAINS(*, '$terms'))" }
            if ($Kind) { $where += " AND System.Kind = '" + ($Kind.ToLower() -replace "'", '') + "'" }
            if ($Ext) { $where += " AND System.FileExtension = '." + ($Ext.TrimStart('.') -replace "'", '') + "'" }
            if ($In) { $where += " AND SCOPE = 'file:" + (([IO.Path]::GetFullPath($In)) -replace "'", "''" -replace '\\', '/') + "'" }
            if ($Days -gt 0) { $where += " AND System.DateModified >= '" + (Get-Date).AddDays(-$Days).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') + "'" }
            $sql = "SELECT TOP $Max System.ItemPathDisplay, System.ItemName, System.Size, System.DateModified, System.Kind, System.FileName FROM SYSTEMINDEX WHERE $where ORDER BY System.Search.Rank DESC"
            $conn = New-Object System.Data.OleDb.OleDbConnection "Provider=Search.CollatorDSO;Extended Properties='Application=Windows';"
            $conn.Open()
            try {
                $cmd = $conn.CreateCommand(); $cmd.CommandText = $sql; $cmd.CommandTimeout = 20
                $rd = $cmd.ExecuteReader()
                while ($rd.Read()) {
                    $path = [string]$rd['System.ItemPathDisplay']
                    if (-not $path) { continue }
                    $name = [string]$rd['System.FileName']
                    $k = $rd['System.Kind']; if ($k -is [array]) { $k = $k -join ',' }
                    $size = $rd['System.Size']; $mod = $rd['System.DateModified']
                    $rows += [ordered]@{ path = $path; name = [string]$rd['System.ItemName']; kind = [string]$k
                        size_kb = $(if ($size -is [DBNull]) { $null } else { [math]::Round([double]$size / 1KB, 1) })
                        modified = $(if ($mod -is [DBNull]) { $null } else { ([datetime]$mod).ToLocalTime().ToString('yyyy-MM-dd HH:mm') })
                        matched = $(if ($name -and $name.IndexOf($words, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 'name' } else { 'content' }) }
                }
                $rd.Close()
            } finally { $conn.Close() }
        } catch { $useIndex = $false; $why = $_.Exception.Message }
    } else { $why = 'The Windows Search service is not running.' }

    if ($useIndex -and $In -and -not $rows) { $useIndex = $false; $why = 'Nothing in the index there; that folder may not be indexed.' }
    if (-not $useIndex) { $how = 'folder-walk'; $rows = Get-Fallback $words }
    Out-Result ([ordered]@{ ok = $true; query = $words; how = $how; count = $rows.Count; results = $rows
        note = $(if ($how -eq 'index') { 'Only indexed places are searched (Settings > Privacy & security > Searching Windows).' } else { "Name-only search of your folders. $why" }) })
} catch { Stop-WithError $_.Exception.Message }
