param(
    [Parameter(Mandatory)][string]$InterfaceAlias,
    [string]$TrustProfileName
)
$ErrorActionPreference = 'Stop'
if ($TrustProfileName) {
    $network = Get-NetConnectionProfile -InterfaceAlias $InterfaceAlias
    if ($network.Name -ne $TrustProfileName) { throw 'The connected network does not match the profile you chose to trust.' }
    if ($network.NetworkCategory -eq 'Public') {
        Set-NetConnectionProfile -InterfaceIndex $network.InterfaceIndex -NetworkCategory Private
    }
}
$binding = & "$PSScriptRoot\Get-InferenceEndpoint.ps1" -RegisterInterface $InterfaceAlias
if (!$binding.Subnet) { throw 'Connect to a trusted Private network with a /24 IPv4 address first.' }
$profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore |
    Where-Object { $_.Name -in 'Domain','Private','Public' -and $_.Enabled -eq 'True' -and $_.DefaultInboundAction -eq 'Block' })
if ($profiles.Count -ne 3) { throw 'All Windows Firewall profiles must be enabled and block inbound traffic by default.' }
$existing = Get-NetFirewallRule -Name $binding.RuleName -ErrorAction SilentlyContinue
if ($existing) { $existing | Remove-NetFirewallRule }
@{
    Name=$binding.RuleName; DisplayName='Surface offline inference (approved home subnet)'
    Direction='Inbound'; Action='Allow'; Enabled='True'; Profile='Private'
    Protocol='TCP'; LocalPort=9931; LocalAddress=$binding.Subnet; RemoteAddress=$binding.Subnet
    Program=$binding.Program; EdgeTraversalPolicy='Block'
} | ForEach-Object { $parameters=$_; New-NetFirewallRule @parameters | Out-Null }
@{Subnet=$binding.Subnet} |
    ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot 'lan-network.json')
"Enabled TCP 9931 on all interfaces connected to $($binding.Subnet) with the Private profile."
