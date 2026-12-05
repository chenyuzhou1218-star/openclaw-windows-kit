# OpenClaw-on-Windows health check: what makes the lobster awkward here, and how to fix it. Changes nothing by itself.
#   check.ps1                        every check (fast; no network)
#   check.ps1 -Doctor                also run OpenClaw's own read-only lint (openclaw doctor --lint) and keep its findings
#   check.ps1 -Fix <id>              show what the fix for one check would run;  add -Yes to run it (ask the user first)
#                                    ids: git-longpaths, gateway-task, launcher, pwsh
param([switch] $Doctor, [string] $Fix, [switch] $Yes)
. (Join-Path $PSScriptRoot 'lib.ps1')
try {
    if ($Doctor) {
        $j = Invoke-ClawJson @('doctor', '--lint', '--json')
        if (-not $j) { Stop-WithError 'openclaw doctor --lint --json gave no result.' }
        $find = @($j.findings | ForEach-Object { [ordered]@{ severity = $_.severity; checkId = $(if ($_.checkId) { $_.checkId } else { $_.id })
            message = $(if ($_.message) { $_.message } elseif ($_.summary) { $_.summary } else { $_.title }) } })
        [IO.File]::WriteAllText((Join-Path (Get-KitHome) 'doctor.json'), ([ordered]@{ checked = (Get-Date).ToString('yyyy-MM-dd HH:mm'); findings = $find } | ConvertTo-Json -Depth 5), $script:KitUtf8)
    }

    if ($Fix) {
        $pkg = Get-KitClawPackage
        $plan = switch ($Fix) {
            'git-longpaths' { @{ what = 'Let Git use long paths for your account'; file = 'git'; args = @('config', '--global', 'core.longpaths', 'true'); undo = 'git config --global --unset core.longpaths' } }
            'gateway-task' { @{ what = 'Re-register the Gateway Scheduled Task for the current OpenClaw install'; file = 'openclaw'; args = @('gateway', 'install', '--force'); undo = 'openclaw gateway uninstall'
                    note = 'A task that should start before login needs an administrator terminal.' } }
            'launcher' {
                if (-not $pkg -or -not $pkg.prefix) { Stop-WithError 'Could not tell where openclaw is installed.' }
                $v = 'latest'; if ($pkg.root -and (Test-Path -LiteralPath (Join-Path $pkg.root 'package.json'))) { $v = ([IO.File]::ReadAllText((Join-Path $pkg.root 'package.json')) | ConvertFrom-Json).version }
                @{ what = "Reinstall openclaw@$v into $($pkg.prefix) with its install scripts allowed (downloads about 100 MB)"; file = 'npm'
                    args = @('install', '-g', "openclaw@$v", '--allow-scripts=openclaw', '--prefix', $pkg.prefix); undo = 'none needed: same version, same place' }
            }
            'pwsh' { @{ what = 'Install PowerShell 7 (winget Microsoft.PowerShell, about 100 MB, goes to Program Files)'; file = 'winget'
                    args = @('install', '--id', 'Microsoft.PowerShell', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity'); undo = 'winget uninstall Microsoft.PowerShell' } }
            default { Stop-WithError "No automatic fix for '$Fix'. Fixable: git-longpaths, gateway-task, launcher, pwsh. The others say what to do in their fix text." }
        }
        $cmd = $plan.file + ' ' + ($plan.args -join ' ')
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; preview = $true; fix = $Fix; what = $plan.what; command = $cmd; undo = $plan.undo; note = (@($plan.note, 'Nothing changed. Run again with -Yes after the user agrees.') | Where-Object { $_ }) -join ' ' }); return }
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $out = & $plan.file @($plan.args) 2>&1 | Out-String; $code = $LASTEXITCODE } finally { $ErrorActionPreference = $old }
        if ($code) { Stop-WithError "$cmd failed ($code): $((($out.Trim()) -split "`n" | Select-Object -Last 3) -join ' ')" }
        Out-Result ([ordered]@{ ok = $true; fixed = $Fix; ran = $cmd; undo = $plan.undo; output = (($out.Trim()) -split "`n" | Select-Object -Last 5) -join "`n" }); return
    }

    Out-Result (Get-KitCheck)
} catch { Stop-WithError $_.Exception.Message }
