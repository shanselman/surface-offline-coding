param(
    [Parameter(Mandatory)][string]$InterfaceAlias,
    [string]$TrustProfileName,
    # Also give the network Basalt's page, which has no password and can show recent chats and change settings.
    [switch]$OpenBasaltPage
)
$ErrorActionPreference = 'Stop'
if ($TrustProfileName) {
    $network = Get-NetConnectionProfile -InterfaceAlias $InterfaceAlias
    if ($network.Name -ne $TrustProfileName) { throw 'The connected network does not match the profile you chose to trust.' }
    if ($network.NetworkCategory -eq 'Public') {
        Set-NetConnectionProfile -InterfaceIndex $network.InterfaceIndex -NetworkCategory Private
    }
}
$bindings = @('llama.cpp', 'Basalt' | ForEach-Object { & "$PSScriptRoot\Get-InferenceEndpoint.ps1" -Engine $_ -RegisterInterface $InterfaceAlias })
if (!$bindings[0].Subnet) { throw 'Connect to a trusted Private network with a /24 IPv4 address first.' }
$bindings = @($bindings | Where-Object { Test-Path -LiteralPath $_.Program })
if (!$bindings) { throw 'Set up a model with LocalCoding.cmd first, then run this again.' }
$profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore |
    Where-Object { $_.Name -in 'Domain','Private','Public' -and $_.Enabled -eq 'True' -and $_.DefaultInboundAction -eq 'Block' })
if ($profiles.Count -ne 3) { throw 'All Windows Firewall profiles must be enabled and block inbound traffic by default.' }
foreach ($binding in $bindings) {
    $existing = Get-NetFirewallRule -Name $binding.RuleName -ErrorAction SilentlyContinue
    if ($existing) { $existing | Remove-NetFirewallRule }
    $parameters = @{
        Name=$binding.RuleName; DisplayName='Surface offline inference (approved home subnet)'
        Direction='Inbound'; Action='Allow'; Enabled='True'; Profile='Private'
        Protocol='TCP'; LocalPort=$binding.Port; LocalAddress=$binding.Subnet; RemoteAddress=$binding.Subnet
        Program=$binding.Program; EdgeTraversalPolicy='Block'
    }
    New-NetFirewallRule @parameters | Out-Null
    "Enabled TCP $($binding.Port) for $($binding.Program) on interfaces connected to $($binding.Subnet) with the Private profile."
}
$settings = @{Subnet=$bindings[0].Subnet}
if ($OpenBasaltPage) { $settings.BasaltPage = $true }
$settings | ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot 'lan-network.json')
