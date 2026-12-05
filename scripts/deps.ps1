# Unlock OpenClaw's bundled skills on Windows. Their installer recipes mostly say "brew", which Windows lacks; this finds a
# Windows way to get each missing program (an official Windows build on GitHub, npm, PyPI via uv, winget, go install).
#   deps.ps1                              every skill that is not ready, what it lacks and how to get it on Windows
#   deps.ps1 -Check <skill|all>           look the packages up online (version, size, checksum); installs nothing
#   deps.ps1 -Plan <skill>                the exact steps: source, size, where it goes, PATH change
#   deps.ps1 -Install <skill> -Yes        run that plan (ask the user first: it downloads and installs)
#   deps.ps1 -Install <skill> -Yes -DryRun    walk through the plan and print the commands without running them
#   [-ToolsDir "D:\OpenClawTools"]        where programs go (default: D: when it exists, to spare the system drive)
param([string] $Check, [string] $Plan, [string] $Install, [int] $Route = 0, [string] $ToolsDir, [switch] $Yes, [switch] $DryRun, [switch] $Refresh)
. (Join-Path $PSScriptRoot 'lib.ps1')
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# skill -> ways to get it on Windows, best first. kinds: github (official Windows build), npm, uv (PyPI), winget, go, download (the
# skill's own recipe), env (an API key the user sets), config, mac (macOS only: use the windows-kit stand-in)
$Routes = @{
    '1password'        = @(@{ kind = 'winget'; id = 'AgileBits.1Password.CLI'; bin = 'op' })
    'blogwatcher'      = @(@{ kind = 'go'; module = 'github.com/Hyaxia/blogwatcher/cmd/blogwatcher@latest'; bin = 'blogwatcher' })
    'blucli'           = @(@{ kind = 'github'; repo = 'steipete/blucli'; bin = 'blu' }, @{ kind = 'go'; module = 'github.com/steipete/blucli/cmd/blu@latest'; bin = 'blu' })
    'camsnap'          = @(@{ kind = 'github'; repo = 'steipete/camsnap'; bin = 'camsnap'; note = 'Reads RTSP/ONVIF network cameras; recording also wants ffmpeg (winget Gyan.FFmpeg).' })
    'eightctl'         = @(@{ kind = 'github'; repo = 'steipete/eightctl'; bin = 'eightctl' })
    'gemini'           = @(@{ kind = 'npm'; pkg = '@google/gemini-cli'; bin = 'gemini' })
    'gifgrep'          = @(@{ kind = 'go'; module = 'github.com/steipete/gifgrep/cmd/gifgrep@latest'; bin = 'gifgrep' })
    'gog'              = @(@{ kind = 'github'; repo = 'steipete/gogcli'; bin = 'gog' })
    'goplaces'         = @(@{ kind = 'github'; repo = 'steipete/goplaces'; bin = 'goplaces' })
    'himalaya'         = @(@{ kind = 'github'; repo = 'pimalaya/himalaya'; bin = 'himalaya'; asset = 'x86_64-windows\.zip$' })
    'mcporter'         = @(@{ kind = 'npm'; pkg = 'mcporter'; bin = 'mcporter' })
    'nano-pdf'         = @(@{ kind = 'uv'; pkg = 'nano-pdf'; bin = 'nano-pdf' })
    'obsidian'         = @(@{ kind = 'winget'; id = 'Obsidian.Obsidian'; bin = 'obsidian'; note = 'Then in Obsidian: Settings > General > Command line interface, turn it on (it registers obsidian on PATH). The app must be running.' })
    'openai-whisper'   = @(@{ kind = 'uv'; pkg = 'openai-whisper'; bin = 'whisper'; heavy = 'Pulls PyTorch (about 2-3 GB) and needs ffmpeg (winget Gyan.FFmpeg).' })
    'openhue'          = @(@{ kind = 'github'; repo = 'openhue/openhue-cli'; bin = 'openhue' })
    'oracle'           = @(@{ kind = 'npm'; pkg = '@steipete/oracle'; bin = 'oracle' })
    'ordercli'         = @(@{ kind = 'github'; repo = 'steipete/ordercli'; bin = 'ordercli' })
    'sag'              = @(@{ kind = 'github'; repo = 'steipete/sag'; bin = 'sag' })
    'songsee'          = @(@{ kind = 'go'; module = 'github.com/steipete/songsee/cmd/songsee@latest'; bin = 'songsee' })
    'sonoscli'         = @(@{ kind = 'github'; repo = 'steipete/sonoscli'; bin = 'sonos' }, @{ kind = 'go'; module = 'github.com/steipete/sonoscli/cmd/sonos@latest'; bin = 'sonos' })
    'spotify-player'   = @(@{ kind = 'github'; repo = 'steipete/spogo'; bin = 'spogo' }, @{ kind = 'github'; repo = 'aome510/spotify-player'; bin = 'spotify_player'; asset = 'windows-msvc\.zip$' })
    'summarize'        = @(@{ kind = 'npm'; pkg = '@steipete/summarize'; bin = 'summarize' })
    'trello'           = @(@{ kind = 'github'; repo = 'jqlang/jq'; bin = 'jq'; asset = '^jq-windows-amd64\.exe$' })
    'xurl'             = @(@{ kind = 'github'; repo = 'xdevplatform/xurl'; bin = 'xurl'; asset = 'Windows_x86_64\.zip$' }, @{ kind = 'npm'; pkg = '@xdevplatform/xurl'; bin = 'xurl' })
    'sherpa-onnx-tts'  = @(@{ kind = 'download'; bin = '' })
    'coding-agent'     = @(@{ kind = 'config'; note = 'Turn it on with agents.ps1 -CodingAgent (it shows the change first).' })
}
$MacOnly = @{ 'apple-notes' = 'notes.ps1'; 'bear-notes' = 'notes.ps1'; 'apple-reminders' = 'todo.ps1'; 'things-mac' = 'todo.ps1'; 'peekaboo' = 'window.ps1'
    'model-usage' = 'usage.ps1'; 'tmux' = 'jobs.ps1' }

function Get-Skills {
    $j = Invoke-ClawJson @('skills', 'list', '--json')
    if (-not $j) { Stop-WithError 'openclaw skills list --json gave no JSON. Is openclaw on PATH?' }
    return @($j.skills)
}

function Get-ToolsDir {
    if ($ToolsDir) { return $ToolsDir }
    $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='D:'" -ErrorAction SilentlyContinue
    if ($d -and $d.DriveType -eq 3 -and $d.FreeSpace -gt 5GB) { return 'D:\OpenClawTools' }
    return (Join-Path $env:USERPROFILE '.openclaw\tools')
}

function Get-Arch { if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'amd64' } }

# ---- online lookups (cached a day) ----
$cacheFile = Join-Path (Get-KitHome) 'deps-cache.json'
$cache = @{}
if ((Test-Path -LiteralPath $cacheFile) -and -not $Refresh) {
    try { ([IO.File]::ReadAllText($cacheFile, $script:KitUtf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cache[$_.Name] = $_.Value } } catch {}
}
function Save-Cache { [IO.File]::WriteAllText($cacheFile, ($cache | ConvertTo-Json -Depth 6 -Compress), $script:KitUtf8) }

function Get-Lookup {
    param($R)
    $key = $R.kind + ':' + $(switch ($R.kind) { 'github' { $R.repo } 'npm' { $R.pkg } 'uv' { $R.pkg } 'winget' { $R.id } 'go' { $R.module } default { $R.bin } })
    $hit = $cache[$key]
    if ($hit -and ((Get-Date) - [datetime]$hit.checked).TotalHours -lt 24) { return $hit }
    $info = [ordered]@{ checked = (Get-Date).ToString('s'); found = $false }
    try {
        switch ($R.kind) {
            'github' {
                $rel = Invoke-RestMethod "https://api.github.com/repos/$($R.repo)/releases/latest" -Headers @{ 'User-Agent' = 'openclaw-windows-kit' } -TimeoutSec 25
                $arch = Get-Arch
                $pat = $(if ($R.asset) { $R.asset } else { "(?i)windows[_-]?($arch|x86_64)\.zip$" })
                $a = @($rel.assets | Where-Object { $_.name -match $pat }) | Select-Object -First 1
                $sum = @($rel.assets | Where-Object { $_.name -match '(?i)checksums?\.txt$|sha256sums' }) | Select-Object -First 1
                if ($a) { $info.found = $true; $info.version = $rel.tag_name; $info.url = $a.browser_download_url; $info.file = $a.name; $info.mb = [math]::Round($a.size / 1MB, 1)
                    $info.checksums = $(if ($sum) { $sum.browser_download_url } else { $null }) }
                else { $info.note = "No Windows build in $($rel.tag_name)." }
            }
            'npm' {
                $j = (Invoke-Tool 'npm' @('view', $R.pkg, 'version', 'dist.unpackedSize', 'scripts.postinstall', 'scripts.install', '--json')) | ConvertFrom-Json
                if ($j.version) { $info.found = $true; $info.version = $j.version; $info.mb = [math]::Round([double]$j.'dist.unpackedSize' / 1MB, 1)
                    $info.install_script = [bool]($j.'scripts.postinstall' -or $j.'scripts.install') }
            }
            'uv' {
                $j = Invoke-RestMethod "https://pypi.org/pypi/$($R.pkg)/json" -TimeoutSec 25
                $info.found = $true; $info.version = $j.info.version
                $info.mb = [math]::Round((($j.urls | Measure-Object size -Maximum).Maximum) / 1MB, 2)
            }
            'winget' {
                $o = Invoke-Tool 'winget' @('show', '--id', $R.id, '--exact', '--source', 'winget', '--disable-interactivity')
                if ($o -match [regex]::Escape($R.id)) {
                    $info.found = $true
                    $v = [regex]::Match($o, '(?m)^\S[^:\r\n]{0,20}:\s*(\d+(\.\d+)+)\s*$'); if ($v.Success) { $info.version = $v.Groups[1].Value }
                    $u = [regex]::Match($o, 'https://\S+\.(msi|exe|zip|msix)\b'); if ($u.Success) {
                        $info.url = $u.Value
                        try { $h = Invoke-WebRequest $u.Value -Method Head -UseBasicParsing -TimeoutSec 20; $info.mb = [math]::Round([double]$h.Headers['Content-Length'] / 1MB, 1) } catch {}
                    }
                }
            }
            'go' { $info.found = $true; $info.note = 'Built from source with go install.' }
            default { $info.found = $true }
        }
    } catch { $info.error = $_.Exception.Message }
    $cache[$key] = $info
    return $info
}

# ---- the plan: one list of steps, each with what it does and the command it runs ----
function Get-DownloadSpecs {
    param([string] $Skill)
    $file = (Invoke-ClawJson @('skills', 'info', $Skill, '--json')).filePath
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { return @() }
    $t = [IO.File]::ReadAllText($file, $script:KitUtf8)
    $m = [regex]::Match($t, '(?s)^---.*?metadata:\s*(\{.*?\})\s*\r?\n---'); if (-not $m.Success) { return @() }
    $json = $m.Groups[1].Value -replace ',(\s*[\]\}])', '$1'
    $meta = $json | ConvertFrom-Json
    return @($meta.openclaw.install | Where-Object { $_.kind -eq 'download' -and (-not $_.os -or $_.os -contains 'win32') })
}

function New-Plan {
    param([string] $Skill, $Info)
    $tools = Get-ToolsDir
    $bin = Join-Path $tools 'bin'
    $steps = New-Object System.Collections.ArrayList
    $routes = $Routes[$Skill]
    if (-not $routes) { return [ordered]@{ ok = $false; reason = "No Windows route is known for '$Skill'." } }
    $r = $routes[[math]::Min($Route, $routes.Count - 1)]
    $look = Get-Lookup $r
    $pathDirs = @($bin)
    switch ($r.kind) {
        'github' {
            if (-not $look.found) { return [ordered]@{ ok = $false; reason = $(if ($look.note) { $look.note } else { "Could not reach GitHub for $($r.repo): $($look.error)" }) } }
            $zipName = $look.file
            [void]$steps.Add([ordered]@{ do = 'download'; what = "$zipName from github.com/$($r.repo) ($($look.version), $($look.mb) MB)"; url = $look.url; to = (Join-Path $tools "downloads\$zipName"); checksums = $look.checksums })
            [void]$steps.Add([ordered]@{ do = 'unpack'; what = "$($r.bin).exe into $bin"; from = (Join-Path $tools "downloads\$zipName"); to = (Join-Path $tools "pkgs\$Skill"); bin = $r.bin; bindir = $bin })
        }
        'npm' {
            $npmDir = Join-Path $tools 'npm'; $pathDirs = @($npmDir)
            $npmArgs = @('install', '-g', "$($r.pkg)@$($look.version)", '--prefix', $npmDir)
            $npmV = [version]((Invoke-Tool 'npm' @('--version')) -replace '[^\d\.]', '')
            if ($look.install_script -and $npmV -ge [version]'11.16') { $npmArgs += "--allow-scripts=$($r.pkg)" }   # npm 11.16+ skips install scripts unless allowed
            [void]$steps.Add([ordered]@{ do = 'run'; what = "npm package $($r.pkg) $($look.version) (about $($look.mb) MB unpacked) into $npmDir"; file = 'npm'; args = $npmArgs
                note = $(if ($look.install_script) { 'This package runs its own install script.' } else { '' }) })
        }
        'uv' {
            $uv = Get-Command uv -ErrorAction SilentlyContinue
            if (-not $uv) { return [ordered]@{ ok = $false; reason = 'Needs uv first (winget install astral-sh.uv), then try again.' } }
            $envs = [ordered]@{ UV_TOOL_DIR = (Join-Path $tools 'uv\tools'); UV_TOOL_BIN_DIR = $bin; UV_CACHE_DIR = (Join-Path $tools 'uv\cache'); UV_PYTHON_INSTALL_DIR = (Join-Path $tools 'uv\python') }
            [void]$steps.Add([ordered]@{ do = 'run'; what = "PyPI package $($r.pkg) $($look.version) with uv, tools and cache in $tools\uv"; file = $uv.Source; args = @('tool', 'install', "$($r.pkg)==$($look.version)"); env = $envs
                note = $r.heavy })
        }
        'winget' {
            [void]$steps.Add([ordered]@{ do = 'run'; what = "winget package $($r.id) $($look.version)$(if ($look.mb) { ", installer $($look.mb) MB" }) (winget may still put it on C:)"; file = 'winget'
                args = @('install', '--id', $r.id, '--exact', '--source', 'winget', '--location', (Join-Path $tools "apps\$Skill"), '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
                note = 'Installing accepts the package license and the winget source terms.' })
            $pathDirs = @()
        }
        'go' {
            $go = Get-Command go -ErrorAction SilentlyContinue
            if (-not $go) {
                $g = Get-Lookup @{ kind = 'winget'; id = 'GoLang.Go'; bin = 'go' }
                [void]$steps.Add([ordered]@{ do = 'run'; what = "Go toolchain (winget GoLang.Go $($g.version)$(if ($g.mb) { ", $($g.mb) MB" }), goes to Program Files on C:)"; file = 'winget'
                    args = @('install', '--id', 'GoLang.Go', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity'); note = 'Go is needed only to build this tool.' })
            }
            $envs = [ordered]@{ GOBIN = $bin; GOPATH = (Join-Path $tools 'go'); GOMODCACHE = (Join-Path $tools 'go\mod'); GOCACHE = (Join-Path $tools 'go\cache') }
            [void]$steps.Add([ordered]@{ do = 'run'; what = "build $($r.module) from source into $bin"; file = $(if ($go) { $go.Source } else { 'go' }); args = @('install', $r.module); env = $envs })
        }
        'download' {
            $specs = Get-DownloadSpecs $Skill
            if (-not $specs) { return [ordered]@{ ok = $false; reason = 'The skill lists no Windows download.' } }
            $base = Join-Path $tools $Skill
            foreach ($s in $specs) {
                $file = [IO.Path]::GetFileName(([Uri]$s.url).AbsolutePath)
                [void]$steps.Add([ordered]@{ do = 'download'; what = "$file ($($s.label))"; url = $s.url; to = (Join-Path $tools "downloads\$file"); sha256 = $s.sha256 })
                [void]$steps.Add([ordered]@{ do = 'untar'; what = "unpack into $base\$($s.targetDir)"; from = (Join-Path $tools "downloads\$file"); to = (Join-Path $base $s.targetDir); strip = [int]$s.stripComponents })
            }
            $model = @($specs | Where-Object { $_.targetDir -ne 'runtime' } | Select-Object -First 1)
            $vars = [ordered]@{ SHERPA_ONNX_RUNTIME_DIR = (Join-Path $base 'runtime') }
            if ($model) {   # the model archive unpacks into a folder named like the archive
                $folder = [IO.Path]::GetFileName(([Uri]$model[0].url).AbsolutePath) -replace '\.tar\.(bz2|gz)$|\.zip$', ''
                $vars.SHERPA_ONNX_MODEL_DIR = (Join-Path (Join-Path $base $model[0].targetDir) $folder)
            }
            [void]$steps.Add([ordered]@{ do = 'userenv'; what = 'set ' + (($vars.Keys) -join ' and ') + ' for your Windows account'; vars = $vars })
            $pathDirs = @()
        }
        'config' { return [ordered]@{ ok = $false; reason = $r.note } }
    }
    $add = @($pathDirs | Where-Object { $_ -and -not (Test-InUserPath $_) })
    if ($add) { [void]$steps.Add([ordered]@{ do = 'path'; what = 'add to your PATH: ' + ($add -join '; '); dirs = $add }) }
    $totalMb = $(if ($look.mb) { $look.mb } else { $null })
    return [ordered]@{ ok = $true; skill = $Skill; route = $r.kind; source = $(switch ($r.kind) { 'github' { "https://github.com/$($r.repo)" } 'npm' { "https://www.npmjs.com/package/$($r.pkg)" } 'uv' { "https://pypi.org/project/$($r.pkg)" } 'winget' { "winget:$($r.id)" } 'go' { $r.module } default { 'skill recipe' } })
        version = $look.version; size_mb = $totalMb; tools_dir = $tools; steps = $steps; note = (@($r.note, $r.heavy) | Where-Object { $_ }) -join ' '
        after = 'Restart OpenClaw (and the Gateway if it runs) so it sees the new PATH, then: openclaw skills info ' + $Skill }
}

function Test-InUserPath {
    param([string] $Dir)
    $p = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')
    return [bool](@($p -split ';' | Where-Object { $_.TrimEnd('\') -ieq $Dir.TrimEnd('\') }).Count)
}

function Format-Command { param($S) $e = ''; if ($S.env) { $e = (($S.env.Keys | ForEach-Object { "`$env:$_='$($S.env[$_])'" }) -join '; ') + '; ' }; return $e + $S.file + ' ' + (($S.args | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' ') }

# ---- running a plan ----
function Invoke-Step {
    param($S)
    switch ($S.do) {
        'download' {
            New-Item -ItemType Directory -Force -Path (Split-Path $S.to) | Out-Null
            Invoke-WebRequest $S.url -OutFile $S.to -UseBasicParsing -TimeoutSec 600
            $hash = (Get-FileHash -LiteralPath $S.to -Algorithm SHA256).Hash.ToLower()
            $want = $S.sha256
            if (-not $want -and $S.checksums) {
                $sums = (Invoke-WebRequest $S.checksums -UseBasicParsing -TimeoutSec 60).Content
                if ($sums -is [byte[]]) { $sums = [Text.Encoding]::UTF8.GetString($sums) }
                $line = ($sums -split "`n") | Where-Object { $_ -match [regex]::Escape([IO.Path]::GetFileName($S.to)) } | Select-Object -First 1
                if ($line) { $want = ($line -split '\s+')[0].ToLower() }
            }
            if ($want -and $want -ne $hash) { Remove-Item -LiteralPath $S.to -Force; throw "Checksum mismatch for $($S.url); the file was deleted." }
            return $(if ($want) { 'sha256 verified' } else { 'no checksum published' })
        }
        'unpack' {
            New-Item -ItemType Directory -Force -Path $S.to, $S.bindir | Out-Null
            if ($S.from -match '\.exe$') { Copy-Item -LiteralPath $S.from -Destination (Join-Path $S.bindir "$($S.bin).exe") -Force; return 'copied' }
            Expand-Archive -LiteralPath $S.from -DestinationPath $S.to -Force
            $exe = Get-ChildItem -LiteralPath $S.to -Recurse -Filter "$($S.bin).exe" | Select-Object -First 1
            if (-not $exe) { throw "$($S.bin).exe was not in the archive." }
            Copy-Item -LiteralPath $exe.FullName -Destination $S.bindir -Force
            return "$($exe.Name) ready"
        }
        'untar' {
            New-Item -ItemType Directory -Force -Path $S.to | Out-Null
            $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
            & $tar -xjf $S.from -C $S.to "--strip-components=$($S.strip)"
            if ($LASTEXITCODE) { throw "tar could not unpack $($S.from)." }
            return 'unpacked'
        }
        'run' {
            $old = @{}
            if ($S.env) { foreach ($k in $S.env.Keys) { $old[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $S.env[$k]); New-Item -ItemType Directory -Force -Path $S.env[$k] | Out-Null } }
            $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            try { $out = & $S.file @($S.args) 2>&1 | Out-String; $code = $LASTEXITCODE }
            finally { $ErrorActionPreference = $eap; foreach ($k in $old.Keys) { [Environment]::SetEnvironmentVariable($k, $old[$k]) } }
            if ($code) { throw "$($S.file) failed ($code): " + ($out.Trim() -split "`n" | Select-Object -Last 3) -join ' ' }
            return 'done'
        }
        'userenv' {
            $bak = Join-Path (Get-KitHome 'backups') ('env-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.json')
            $was = [ordered]@{}; foreach ($k in $S.vars.Keys) { $was[$k] = [Environment]::GetEnvironmentVariable($k, 'User') }
            [IO.File]::WriteAllText($bak, ($was | ConvertTo-Json), $script:KitUtf8)
            foreach ($k in $S.vars.Keys) { [Environment]::SetEnvironmentVariable($k, $S.vars[$k], 'User') }
            return "set; old values saved in $bak"
        }
        'path' {
            $cur = [Environment]::GetEnvironmentVariable('Path', 'User')
            $bak = Join-Path (Get-KitHome 'backups') ('path-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.txt')
            [IO.File]::WriteAllText($bak, [string]$cur, $script:KitUtf8)
            foreach ($d in $S.dirs) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
            $new = ((@($cur -split ';' | Where-Object { $_ }) + $S.dirs) -join ';')
            [Environment]::SetEnvironmentVariable('Path', $new, 'User')
            return "PATH updated; the old value is saved in $bak"
        }
    }
}

function Get-Row {
    param($S, [switch] $Online)
    $miss = $S.missing
    $row = [ordered]@{ skill = $S.name; emoji = $S.emoji; description = $S.description; status = ''; needs = [ordered]@{}; windows = @(); alternative = $null; note = '' }
    foreach ($k in 'bins', 'anyBins', 'env', 'config', 'os') { if (@($miss.$k).Count) { $row.needs[$k] = @($miss.$k) } }
    if ($MacOnly.ContainsKey($S.name)) { $row.status = 'mac-only'; $row.alternative = $MacOnly[$S.name]; return $row }
    if (@($miss.os).Count) { $row.status = 'mac-only'; $row.note = 'This skill is limited to ' + (@($miss.os) -join ', ') + '.'; return $row }
    $routes = $Routes[$S.name]
    $needBins = @($miss.bins).Count + @($miss.anyBins).Count
    if ($needBins -or ($routes -and $routes[0].kind -eq 'download' -and @($miss.env).Count)) {
        if ($routes -and $routes[0].kind -ne 'config') {
            $row.status = 'installable'
            $row.windows = @($routes | ForEach-Object {
                $rt = $_   # inside switch, $_ is the switch value
                $w = [ordered]@{ kind = $rt.kind; target = $(switch ($rt.kind) { 'github' { $rt.repo } 'npm' { $rt.pkg } 'uv' { $rt.pkg } 'winget' { $rt.id } 'go' { $rt.module } default { 'skill download' } }) }
                if ($Online) { $l = Get-Lookup $rt;$w.found = $l.found; $w.version = $l.version; $w.mb = $l.mb; if ($l.note) { $w.note = $l.note } }
                $w })
            $row.note = (@($routes[0].note, $routes[0].heavy) | Where-Object { $_ }) -join ' '
            if ($routes[0].kind -eq 'download') { $row.needs.Remove('env'); $row.note = 'The install also sets ' + (@($miss.env) -join ' and ') + ' to the downloaded folders.'; return $row }
        } else { $row.status = 'no-windows-route' }
    } elseif (@($miss.config).Count) { $row.status = 'needs-config'; $row.note = $(if ($routes) { $routes[0].note } else { '' }) }
    elseif (@($miss.env).Count) { $row.status = 'needs-key'; $row.note = "Set the key yourself, for example: openclaw config set skills.entries.$($S.name).apiKey <key> (or the env var)." }
    else { $row.status = 'other' }
    if (@($miss.env).Count -and $row.status -eq 'installable') { $row.note = ($row.note + ' Also needs ' + (@($miss.env) -join ', ') + ' set by you.').Trim() }
    return $row
}

try {
    if ($Plan -or $Install) {
        $name = $(if ($Install) { $Install } else { $Plan })
        $s = Get-Skills | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if (-not $s) { Stop-WithError "No skill named '$name'. Run deps.ps1 to see them." }
        if ($s.eligible) { Out-Result ([ordered]@{ ok = $true; skill = $name; status = 'ready'; note = 'Already ready; nothing to install.' }); return }
        $p = New-Plan $name
        Save-Cache
        if (-not $p.ok) { Stop-WithError $p.reason }
        $p.commands = @($p.steps | ForEach-Object { if ($_.do -eq 'run') { Format-Command $_ } elseif ($_.do -eq 'download') { "download $($_.url)" } else { $_.what } })
        if (-not $Install -or -not $Yes) {
            $p.preview = $true
            $p.ask = 'Nothing installed. Tell the user the source, version, size and folder above; run deps.ps1 -Install ' + $name + ' -Yes only after they agree.'
            Out-Result $p; return
        }
        $done = New-Object System.Collections.ArrayList
        foreach ($st in $p.steps) {
            if ($DryRun) { [void]$done.Add([ordered]@{ step = $st.what; result = 'dry run: not executed' }); continue }
            try { [void]$done.Add([ordered]@{ step = $st.what; result = (Invoke-Step $st) }) }
            catch { Out-Result ([ordered]@{ ok = $false; error = $_.Exception.Message; failed_at = $st.what; finished = $done }); exit 1 }
        }
        if (-not $DryRun) { [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')) }
        $ready = $null
        if (-not $DryRun) { $after = Get-Skills | Where-Object { $_.name -eq $name } | Select-Object -First 1; $ready = [bool]$after.eligible }
        Out-Result ([ordered]@{ ok = $true; skill = $name; dry_run = [bool]$DryRun; steps = $done; ready_now = $ready; after = $p.after }); return
    }

    $skills = Get-Skills
    $want = $(if ($Check -and $Check -ne 'all') { @($Check) } else { $null })
    $rows = @($skills | Where-Object { -not $_.eligible -and -not $_.disabled -and (-not $want -or $want -contains $_.name) } | ForEach-Object { Get-Row $_ -Online:([bool]$Check) })
    if ($Check) { Save-Cache }
    $count = [ordered]@{ ready = @($skills | Where-Object { $_.eligible }).Count; total = $skills.Count }
    foreach ($st in 'installable', 'needs-key', 'needs-config', 'mac-only', 'no-windows-route') { $count[$st] = @($rows | Where-Object { $_.status -eq $st }).Count }
    Out-Result ([ordered]@{ ok = $true; counts = $count; tools_dir = (Get-ToolsDir); skills = $rows
        note = 'Installing downloads software: show the user deps.ps1 -Plan <skill> and install only with their OK.' })
} catch { Stop-WithError $_.Exception.Message }
