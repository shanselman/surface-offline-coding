$ErrorActionPreference = 'Stop'
$rule = 'SurfaceOfflineRepoInference9931'
$interface = Get-NetConnectionProfile -InterfaceIndex 25
if ($interface.NetworkCategory -ne 'Private' -or !(Get-NetIPAddress -InterfaceIndex 25 -AddressFamily IPv4 | Where-Object { $_.IPAddress -eq '192.168.1.109' -and $_.PrefixLength -eq 24 })) {
    throw 'The expected Private home network is unavailable.'
}
if (!(Get-NetFirewallProfile -Name Private).Enabled) { throw 'The Private firewall is disabled.' }
$program = Join-Path $PSScriptRoot 'cuda\llama-server.exe'
if (!(Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name $rule -DisplayName 'Surface offline inference (home subnet)' -Direction Inbound -Action Allow -Enabled True -Profile Private -InterfaceAlias $interface.InterfaceAlias -Protocol TCP -LocalPort 9931 -LocalAddress '192.168.1.109' -RemoteAddress '192.168.1.0/24' -Program $program -EdgeTraversalPolicy Block | Out-Null
}
Get-NetFirewallRule -Name $rule | Select-Object Name, Enabled, Profile, Action
