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
if (!(Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private).Enabled) { throw 'The Private firewall is disabled.' }
$existing = Get-NetFirewallRule -Name $binding.RuleName -ErrorAction SilentlyContinue
if ($existing) { $existing | Remove-NetFirewallRule }
@{
    Name=$binding.RuleName; DisplayName='Surface offline inference (approved home subnet)'
    Direction='Inbound'; Action='Allow'; Enabled='True'; Profile='Private'; InterfaceAlias=$binding.InterfaceAlias
    Protocol='TCP'; LocalPort=9931; LocalAddress=$binding.Subnet; RemoteAddress=$binding.Subnet
    Program=$binding.Program; EdgeTraversalPolicy='Block'
} | ForEach-Object { $parameters=$_; New-NetFirewallRule @parameters | Out-Null }
@{ProfileName=$binding.ProfileName; InterfaceAlias=$binding.InterfaceAlias; Subnet=$binding.Subnet} |
    ConvertTo-Json | Set-Content (Join-Path $PSScriptRoot 'lan-network.json')
"Enabled Private LAN inference on $($binding.Address):9931 for $($binding.Subnet)."
