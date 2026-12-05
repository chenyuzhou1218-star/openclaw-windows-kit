# Notes, like Apple Notes / Bear: plain Markdown files in Documents\OpenClaw Notes, readable by any editor.
#   notes.ps1 -Add -TextFile "<file, UTF-8>" [-Title "Shopping"] [-Tag work]
#   notes.ps1 -List [-Tag work]
#   notes.ps1 -Search "milk"                        title and text
#   notes.ps1 -Show "<name>"                        name from -List, or a unique part of it
#   notes.ps1 -Edit "<name>" -TextFile <file>       replace the text (the title line stays unless the file starts with "# ")
#   notes.ps1 -Append "<name>" -TextFile <file>     add to the end
#   notes.ps1 -Delete "<name>"                      shows what would go; add -Yes to move it to the Recycle Bin (ask first)
#   notes.ps1 -Export "<name>|all" [-Out <file.html|.md|.txt|.zip>]   default: a styled HTML page on the Desktop
#   notes.ps1 -Open "<name>"                        open it in the default Markdown/text editor
param([switch] $Add, [string] $Text, [string] $TextFile, [string] $Title, [string] $Tag, [switch] $List, [string] $Search, [string] $Show,
    [string] $Edit, [string] $Append, [string] $Delete, [string] $Export, [string] $Out, [string] $Open, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')
$dir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'OpenClaw Notes'

function Resolve-Note {
    param([string] $Name)
    $all = @(Get-ChildItem -LiteralPath $dir -Filter *.md)
    $hit = @($all | Where-Object { $_.Name -eq $Name -or $_.BaseName -eq $Name })
    if (-not $hit) { $hit = @($all | Where-Object { $_.Name -like "*$Name*" }) }
    if (-not $hit) { Stop-WithError "No note matches '$Name'. Use -List or -Search." }
    if ($hit.Count -gt 1) { Stop-WithError ("'$Name' matches $($hit.Count) notes: " + (($hit | Select-Object -First 8 | ForEach-Object { $_.Name }) -join ' | ') + '. Give the full name.') }
    return $hit[0]
}

function Read-Note { param($File) return [IO.File]::ReadAllText($File.FullName, $script:KitUtf8) }

function Get-NoteInfo {
    param($File)
    $text = Read-Note $File
    $title = $File.BaseName -replace '^\d{4}-\d{2}-\d{2} \d{4} ', ''
    $m = [regex]::Match($text, '(?m)^# (.+)$'); if ($m.Success) { $title = $m.Groups[1].Value.Trim() }
    $tags = @([regex]::Matches($text, '(?<![\w#])#([\w\-\u4e00-\u9fff]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    $body = ($text -replace '(?m)^# .+$', '' -replace '\s+', ' ').Trim()
    [ordered]@{ name = $File.Name; title = $title; tags = $tags; updated = $File.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
        chars = $text.Length; preview = $body.Substring(0, [math]::Min(120, $body.Length)) }
}

function ConvertTo-NoteHtml {
    param([string] $Md)
    $h = [Net.WebUtility]::HtmlEncode($Md)
    $h = [regex]::Replace($h, '(?ms)^```.*?\n(.*?)^```', { param($m) '<pre>' + $m.Groups[1].Value + '</pre>' })
    $h = [regex]::Replace($h, '(?m)^### (.+)$', '<h4>$1</h4>')
    $h = [regex]::Replace($h, '(?m)^## (.+)$', '<h3>$1</h3>')
    $h = [regex]::Replace($h, '(?m)^# (.+)$', '<h2>$1</h2>')
    $h = [regex]::Replace($h, '(?m)^\s*[-*] \[x\] (.+)$', '<div class="t done">$1</div>')
    $h = [regex]::Replace($h, '(?m)^\s*[-*] \[ \] (.+)$', '<div class="t">$1</div>')
    $h = [regex]::Replace($h, '(?m)^\s*[-*] (.+)$', '<li>$1</li>')
    $h = [regex]::Replace($h, '\*\*(.+?)\*\*', '<b>$1</b>')
    $h = [regex]::Replace($h, '`([^`]+)`', '<code>$1</code>')
    $h = [regex]::Replace($h, '(</h\d>|</div>|</li>)\n', '$1')
    $h = [regex]::Replace($h, '\n{2,}', '<br><br>')
    return ($h -replace "`n", '<br>')
}

try {
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }

    if ($Add) {
        $body = Read-KitText -Text $Text -TextFile $TextFile
        if (-not $body -or -not $body.Trim()) { Stop-WithError 'Give -TextFile with the note text.' }
        $body = $body.Trim()
        if (-not $Title) { $Title = (($body -split "`n")[0] -replace '^#+\s*', '').Trim() }
        $clean = ($Title -replace '[\\/:*?"<>|\r\n#]', ' ' -replace '\s+', ' ').Trim()
        if ($clean.Length -gt 40) { $clean = $clean.Substring(0, 40).Trim() }
        if (-not $clean) { $clean = 'note' }
        $stamp = (Get-Date).ToString('yyyy-MM-dd HHmm')
        $file = Join-Path $dir "$stamp $clean.md"
        $n = 2; while (Test-Path -LiteralPath $file) { $file = Join-Path $dir "$stamp $clean ($n).md"; $n++ }
        if ($body.StartsWith('# ')) { $content = "$body`n" } else { $content = "# $Title`n`n$body`n" }
        if ($Tag) { $content += "`n" + (($Tag -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { '#' + $_.TrimStart('#') }) -join ' ') + "`n" }
        [IO.File]::WriteAllText($file, $content, $script:KitUtf8)
        Out-Result ([ordered]@{ ok = $true; saved = $file; name = (Split-Path -Leaf $file) }); return
    }

    if ($Show) {
        $f = Resolve-Note $Show
        Out-Result ([ordered]@{ ok = $true; name = $f.Name; path = $f.FullName; text = (Read-Note $f) }); return
    }

    if ($Edit -or $Append) {
        $f = Resolve-Note $(if ($Edit) { $Edit } else { $Append })
        $new = Read-KitText -Text $Text -TextFile $TextFile
        if (-not $new) { Stop-WithError 'Give -TextFile with the new text.' }
        $new = $new.Trim()
        $old = Read-Note $f
        if ($Append) {
            $content = $old.TrimEnd() + "`n`n" + $new + "`n"
        } else {
            $head = [regex]::Match($old, '^# .+')
            if ($new.StartsWith('# ') -or -not $head.Success) { $content = "$new`n" } else { $content = $head.Value.TrimEnd() + "`n`n" + $new + "`n" }
        }
        [IO.File]::WriteAllText($f.FullName, $content, $script:KitUtf8)
        $verb = $(if ($Append) { 'appended' } else { 'edited' })
        Out-Result ([ordered]@{ ok = $true; $verb = $f.Name; chars = $content.Length }); return
    }

    if ($Delete) {
        $f = Resolve-Note $Delete
        if (-not $Yes) {
            Out-Result ([ordered]@{ ok = $true; would_delete = (Get-NoteInfo $f); note = 'Nothing deleted. Ask the user; with -Yes the note goes to the Recycle Bin, where it can be restored.' }); return
        }
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
        Out-Result ([ordered]@{ ok = $true; deleted = $f.Name; recycle_bin = $true }); return
    }

    if ($Open) {
        $f = Resolve-Note $Open
        Start-Process -FilePath $f.FullName
        Out-Result ([ordered]@{ ok = $true; opened = $f.FullName }); return
    }

    if ($Export) {
        $files = if ($Export -eq 'all') { @(Get-ChildItem -LiteralPath $dir -Filter *.md | Sort-Object LastWriteTime -Descending) } else { @(Resolve-Note $Export) }
        if (-not $files) { Stop-WithError 'There are no notes to export.' }
        if (-not $Out) { $Out = Join-Path ([Environment]::GetFolderPath('Desktop')) ('OpenClaw Notes ' + (Get-Date).ToString('yyyy-MM-dd') + '.html') }
        $ext = [IO.Path]::GetExtension($Out).ToLower()
        switch ($ext) {
            '.zip' { Compress-Archive -LiteralPath ($files | ForEach-Object { $_.FullName }) -DestinationPath $Out -Force }
            { $_ -in '.md', '.txt' } { [IO.File]::WriteAllText($Out, (($files | ForEach-Object { (Read-Note $_).Trim() }) -join "`n`n---`n`n"), $script:KitUtf8) }
            '.html' {
                $cards = ($files | ForEach-Object { $i = Get-NoteInfo $_; '<article><time>' + $i.updated + '</time>' + (ConvertTo-NoteHtml (Read-Note $_)) + '</article>' }) -join "`n"
                $page = '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>OpenClaw Notes</title><style>' +
                    'body{margin:0;background:#f3f4f6;color:#16181d;font:15px/1.7 "Segoe UI Variable Text","Segoe UI","Microsoft YaHei UI",sans-serif;padding:32px 16px}' +
                    'main{max-width:760px;margin:0 auto;display:flex;flex-direction:column;gap:16px}h1{font:600 26px "Segoe UI Variable Display","Segoe UI","Microsoft YaHei UI";margin:0 0 8px}' +
                    'article{background:#fff;border:1px solid rgba(17,24,39,.07);border-radius:16px;padding:20px 24px;box-shadow:0 8px 24px rgba(17,24,39,.05)}' +
                    'article h2{margin:0 0 8px;font-size:19px}time{float:right;color:#8b909c;font-size:12px}li{margin-left:18px}code,pre{font-family:"Cascadia Code",Consolas,monospace;background:#f3f4f6;border-radius:6px;padding:1px 5px}' +
                    'pre{padding:10px 12px;white-space:pre-wrap}.t:before{content:"\25CB  ";color:#0067c0}.t.done{color:#8b909c;text-decoration:line-through}.t.done:before{content:"\25CF  "}' +
                    '@media(prefers-color-scheme:dark){body{background:#15171b;color:#eef0f4}article{background:#1e2127;border-color:rgba(255,255,255,.07)}code,pre{background:#2b2f37}}</style></head><body><main><h1>OpenClaw Notes</h1>' +
                    $cards + '</main></body></html>'
                [IO.File]::WriteAllText($Out, $page, $script:KitUtf8)
            }
            default { Stop-WithError 'Export to a .html, .md, .txt or .zip file.' }
        }
        Out-Result ([ordered]@{ ok = $true; exported = $files.Count; path = $Out }); return
    }

    $notes = @(Get-ChildItem -LiteralPath $dir -Filter *.md | Sort-Object LastWriteTime -Descending)
    if ($Search) { $notes = @($notes | Where-Object { $_.Name -like "*$Search*" -or (Read-Note $_).IndexOf($Search, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) }
    $rows = @($notes | Select-Object -First 50 | ForEach-Object { Get-NoteInfo $_ })
    if ($Tag) { $rows = @($rows | Where-Object { $_.tags -contains $Tag.TrimStart('#') }) }
    Out-Result ([ordered]@{ ok = $true; folder = $dir; count = $rows.Count; notes = $rows })
} catch { Stop-WithError $_.Exception.Message }
