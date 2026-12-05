# The clipboard.
#   clipboard.ps1 -Get                           text, copied files, and whether a picture is on it
#   clipboard.ps1 -SaveImage "D:\clip.png"       save a copied picture (a screenshot, say) as PNG
#   clipboard.ps1 -Set -TextFile "<file with the text, UTF-8>"   (the text never goes on the command line; it replaces what is there)
param([switch] $Get, [switch] $Set, [string] $TextFile, [string] $SaveImage)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    if ($Set) {
        if (-not $TextFile -or -not (Test-Path -LiteralPath $TextFile)) { Stop-WithError 'Give -TextFile with the text to copy.' }
        $text = Read-KitText -TextFile $TextFile
        Set-Clipboard -Value $text
        Out-Result ([ordered]@{ ok = $true; copied_chars = $text.Length }); return
    }
    if ($SaveImage) {
        $img = Get-Clipboard -Format Image -ErrorAction SilentlyContinue
        if (-not $img) { Stop-WithError 'There is no picture on the clipboard.' }
        $full = [IO.Path]::GetFullPath($SaveImage)
        $img.Save($full, [System.Drawing.Imaging.ImageFormat]::Png)
        Out-Result ([ordered]@{ ok = $true; saved = $full; width = $img.Width; height = $img.Height }); $img.Dispose(); return
    }
    $text = Get-Clipboard -Raw
    $files = @()
    if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) { $files = @([System.Windows.Forms.Clipboard]::GetFileDropList()) }
    $hasImage = [System.Windows.Forms.Clipboard]::ContainsImage()
    Out-Result ([ordered]@{ ok = $true; text = [string]$text; files = $files; has_image = $hasImage
        note = $(if ($hasImage) { 'A picture is on the clipboard: clipboard.ps1 -SaveImage <file.png> saves it.' } else { '' }) })
} catch { Stop-WithError $_.Exception.Message }
