# A screenshot of every screen, at full resolution, saved as PNG.
#   screenshot.ps1                      -> Pictures\Screenshots\openclaw-<time>.png
#   screenshot.ps1 -Out "D:\shot.png"
param([string] $Out)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    Add-Type -Namespace KitNative -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -ErrorAction SilentlyContinue
    [void][KitNative.Dpi]::SetProcessDPIAware()
    if (-not $Out) {
        $dir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Screenshots'
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        $Out = Join-Path $dir ('openclaw-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.png')
    }
    $rect = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $rect.Width, $rect.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bmp.Size)
    $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Out-Result ([ordered]@{ ok = $true; path = $Out; width = $rect.Width; height = $rect.Height })
} catch { Stop-WithError $_.Exception.Message }
