# The computer right now: CPU, memory, disks, battery, network, uptime, the apps using the most memory.
. (Join-Path $PSScriptRoot 'lib.ps1')
try { Out-Result (Get-KitStatus) } catch { Stop-WithError $_.Exception.Message }
