# Let OpenClaw reach for windows-kit by itself. The skill's description already does most of this; this adds a short rule
# to the workspace's AGENTS.md (loaded into every session, under "## Tools") as a backstop. Previewed, backed up, removable.
#   setup.ps1                     is the rule there?
#   setup.ps1 -AutoUse            show the block and where it would go;  add -Yes to write it (ask the user first)
#   setup.ps1 -Undo               show what would be removed;            add -Yes to remove it
#   [-Workspace "<folder>"]       another agent's workspace (default: the default agent's)
param([switch] $AutoUse, [switch] $Undo, [string] $Workspace, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')

$start = '<!-- windows-kit:auto-use -->'
$end = '<!-- /windows-kit:auto-use -->'
$scripts = $PSScriptRoot
$body = @(
    $start
    '### Windows desktop tasks (windows-kit)'
    ''
    'On this Windows PC, everyday desktop jobs go through the windows-kit skill, even when the user does not name it. Use its'
    'scripts instead of writing your own PowerShell, the computer tool, or OpenClaw automations:'
    ''
    '- PC status, memory, CPU, disk, battery, Wi-Fi: `status.ps1`'
    '- a screenshot: `screenshot.ps1` (one window: `window.ps1 -Shot "<window>"`)'
    '- "remind me in 20 minutes / at 15:30": `remind.ps1 -TextFile <file> -InMinutes 20` or `-At "15:30"` (works with the Gateway stopped)'
    '- to-dos `todo.ps1`, notes `notes.ps1`, volume / brightness / dark mode / media keys `settings.ps1`'
    '- open, switch, click or type in apps and windows: `apps.ps1`, `window.ps1`; find files: `search.ps1`'
    ''
    "Run: ``powershell -NoProfile -ExecutionPolicy Bypass -File `"$scripts\<script>.ps1`" <arguments>``. Put the user's words in a"
    'UTF-8 file and pass -TextFile. Read the skill''s SKILL.md for other arguments, and ask the user before anything it marks -Yes.'
    $end
)

function Get-Workspace {
    if ($Workspace) { return $Workspace }
    $cfg = $env:OPENCLAW_CONFIG_PATH
    if (-not $cfg) { $cfg = Join-Path $(if ($env:OPENCLAW_STATE_DIR) { $env:OPENCLAW_STATE_DIR } else { Join-Path $env:USERPROFILE '.openclaw' }) 'openclaw.json' }
    try { $w = ([IO.File]::ReadAllText($cfg, $script:KitUtf8) | ConvertFrom-Json).agents.defaults.workspace; if ($w) { return $w } } catch {}
    return (Join-Path $env:USERPROFILE '.openclaw\workspace')
}

try {
    $ws = Get-Workspace
    $file = Join-Path $ws 'AGENTS.md'
    $exists = Test-Path -LiteralPath $file
    $bytes = $(if ($exists) { [IO.File]::ReadAllBytes($file) } else { [byte[]]@() })
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $text = $(if ($exists) { [IO.File]::ReadAllText($file, $script:KitUtf8).TrimStart([char]0xFEFF) } else { '' })
    $nl = $(if ($text.Contains("`r`n")) { "`r`n" } else { "`n" })
    $has = $text.Contains($start)

    function Save-Text {
        param([string] $New)
        $bak = $null
        if ($exists) { $bak = Join-Path (Get-KitHome 'backups') ('AGENTS-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.md'); Copy-Item -LiteralPath $file -Destination $bak -Force }
        [IO.File]::WriteAllText($file, $New, (New-Object System.Text.UTF8Encoding($bom)))
        return $bak
    }

    if ($AutoUse) {
        if ($has) { Out-Result ([ordered]@{ ok = $true; already = $true; file = $file; note = 'The rule is there already.' }); return }
        $block = ($body -join $nl)
        # into the "## Tools" section (before the next "## " heading), or at the end
        $m = [regex]::Match($text, '(?m)^## Tools\s*$')
        if ($m.Success) {
            $next = [regex]::Match($text.Substring($m.Index + $m.Length), '(?m)^## ')
            $at = $(if ($next.Success) { $m.Index + $m.Length + $next.Index } else { $text.Length })
            $where = 'inside the "## Tools" section'
        } else { $at = $text.Length; $where = 'at the end' }
        $before = $text.Substring(0, $at).TrimEnd() + $nl + $nl
        $after = $text.Substring($at)
        $new = $before + $block + $nl + $(if ($after) { $nl + $after } else { '' })
        if (-not $Yes) {
            Out-Result ([ordered]@{ ok = $true; preview = $true; file = $file; where = $where; adds_chars = $block.Length; block = $block
                note = 'Nothing written. Every session of this agent will read this block. Ask the user; run again with -Yes to add it (AGENTS.md is backed up first). Remove with -Undo -Yes.' }); return
        }
        if (-not (Test-Path -LiteralPath $ws)) { Stop-WithError "Workspace folder not found: $ws" }
        $bak = Save-Text $new
        Out-Result ([ordered]@{ ok = $true; added = $true; file = $file; where = $where; backup = $bak; after = 'New sessions pick it up; a running Gateway does not need a restart.' }); return
    }

    if ($Undo) {
        if (-not $has) { Out-Result ([ordered]@{ ok = $true; removed = $false; file = $file; note = 'The rule is not there.' }); return }
        $pat = '(\r?\n){0,2}' + [regex]::Escape($start) + '[\s\S]*?' + [regex]::Escape($end) + '(\r?\n)?'
        $new = [regex]::Replace($text, $pat, $nl, 1)
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; preview = $true; file = $file; removes_chars = ($text.Length - $new.Length); note = 'Nothing changed. Run again with -Yes to remove the block (AGENTS.md is backed up first).' }); return }
        $bak = Save-Text $new
        Out-Result ([ordered]@{ ok = $true; removed = $true; file = $file; backup = $bak }); return
    }

    Out-Result ([ordered]@{ ok = $true; workspace = $ws; file = $file; agents_md = $exists; auto_use_rule = $has
        note = $(if ($has) { 'The workspace tells the agent to prefer windows-kit for desktop jobs.' } else { 'Not added. The skill is still picked up from its description; setup.ps1 -AutoUse adds a rule as a backstop.' }) })
} catch { Stop-WithError $_.Exception.Message }
