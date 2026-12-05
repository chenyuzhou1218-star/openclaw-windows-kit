# A canvas: show an HTML page, Markdown, or a web address in its own clean window (Edge app mode: no tabs, no address bar).
#   canvas.ps1 -File "D:\out\report.html"            an HTML page you wrote
#   canvas.ps1 -File "notes.md" [-Title "Plan"]      Markdown, typeset (headings, lists, tables, code, checkboxes)
#   canvas.ps1 -TextFile <file.md>                   the same, for Markdown you just wrote to a file
#   canvas.ps1 -Url "https://example.com"            a site in an app window
#   canvas.ps1 ... [-Width 900] [-Height 760]
#   Close it with: window.ps1 -List, then apps.ps1 -Close "<title>" (or the user closes it).
param([string] $File, [string] $TextFile, [string] $Url, [string] $Title, [int] $Width = 960, [int] $Height = 780)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    $src = $(if ($File) { $File } else { $TextFile })
    if ($Url) {
        if ($Url -notmatch '^https?://') { Stop-WithError 'Give a web address that starts with http:// or https://.' }
        $how = Open-KitWindow -Target $Url -Width $Width -Height $Height
        Out-Result ([ordered]@{ ok = $true; shown = $Url; opened_with = $how }); return
    }
    if (-not $src) { Stop-WithError 'Give -File (an .html or .md file), -TextFile, or -Url.' }
    if (-not (Test-Path -LiteralPath $src)) { Stop-WithError "File not found: $src" }
    $full = (Resolve-Path -LiteralPath $src).Path
    $ext = [IO.Path]::GetExtension($full).ToLower()
    if ($ext -in '.html', '.htm', '.svg', '.png', '.jpg', '.jpeg', '.gif', '.webp', '.pdf') {
        $how = Open-KitWindow -Target $full -Width $Width -Height $Height
        Out-Result ([ordered]@{ ok = $true; shown = $full; opened_with = $how }); return
    }
    $md = Read-KitText -TextFile $full
    if (-not $Title) {
        $m = [regex]::Match($md, '(?m)^#\s+(.+)$')
        $Title = $(if ($m.Success) { $m.Groups[1].Value.Trim() } else { [IO.Path]::GetFileNameWithoutExtension($full) })
    }
    $name = 'canvas-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.html'
    [void](Get-KitHome 'canvas')
    $page = Write-KitPage -Template 'canvas.html' -Data ([ordered]@{ title = $Title; markdown = $md; source = $full; generated = (Get-Date).ToString('yyyy-MM-dd HH:mm') }) `
        -OutName "canvas\$name" -Width $Width -Height $Height
    # keep the last 20 canvases
    Get-ChildItem -LiteralPath (Get-KitHome 'canvas') -Filter 'canvas-*.html' | Sort-Object Name -Descending | Select-Object -Skip 20 | Remove-Item -Force
    Out-Result ([ordered]@{ ok = $true; shown = $page.path; title = $Title; opened_with = $page.opened_with })
} catch { Stop-WithError $_.Exception.Message }
