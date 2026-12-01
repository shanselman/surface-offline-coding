param([string]$RegisterInterface)
$program = Join-Path $PSScriptRoot 'cuda\llama-server.exe'
$hash = [Security.Cryptography.SHA256]::Create()
try {
    $bytes = [Text.Encoding]::UTF8.GetBytes($program.ToLowerInvariant())
    $id = [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-', '').Substring(0, 16)
} finally {
    $hash.Dispose()
}
$ruleName = "SurfaceOfflineInference-$id"
$storageFile = Join-Path $PSScriptRoot 'storage.json'
if (Test-Path -LiteralPath $storageFile) {
    $storage = Get-Content -LiteralPath $storageFile -Raw | ConvertFrom-Json
    if ($storage.LanRuleName) { $ruleName = $storage.LanRuleName }
}
$fallback = @{Address='127.0.0.1'; Program=$program; RuleName=$ruleName}
$networkProfile = $null
$file = Join-Path $PSScriptRoot 'lan-network.json'
if ($RegisterInterface) {
    $networkProfile = Get-NetConnectionProfile -InterfaceAlias $RegisterInterface -ErrorAction SilentlyContinue |
        Where-Object NetworkCategory -eq Private | Select-Object -First 1
} elseif (Test-Path -LiteralPath $file) {
    $saved = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    $networkProfile = Get-NetConnectionProfile -InterfaceAlias $saved.InterfaceAlias -ErrorAction SilentlyContinue |
        Where-Object { $_.NetworkCategory -eq 'Private' -and $_.Name -eq $saved.ProfileName } |
        Select-Object -First 1
}
if (!$networkProfile) { return $fallback }
$ip = Get-NetIPAddress -InterfaceIndex $networkProfile.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.PrefixLength -eq 24 -and $_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike '169.254.*' } |
    Select-Object -First 1
if (!$ip) { return $fallback }
$subnet = $ip.IPAddress -replace '\.\d+$', '.0/24'
$result = @{Address=$ip.IPAddress; Program=$program; RuleName=$ruleName; ProfileName=$networkProfile.Name;
            InterfaceAlias=$networkProfile.InterfaceAlias; Subnet=$subnet}
if ($RegisterInterface) { return $result }
if ($subnet -ne $saved.Subnet -or !(Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private).Enabled) {
    return $fallback
}
$rule = Get-NetFirewallRule -PolicyStore ActiveStore -Name $ruleName -ErrorAction SilentlyContinue
if (!$rule -or $rule.Enabled -ne 'True' -or $rule.Profile -ne 'Private' -or $rule.Action -ne 'Allow' -or
    $rule.Direction -ne 'Inbound' -or $rule.EdgeTraversalPolicy -ne 'Block') { return $fallback }
$ports = $rule | Get-NetFirewallPortFilter
$addresses = $rule | Get-NetFirewallAddressFilter
$app = $rule | Get-NetFirewallApplicationFilter
$mask = $subnet.Replace('/24','/255.255.255.0')
if ($ports.LocalPort -ne '9931' -or $ports.Protocol -ne 'TCP' -or $app.Program -ne $program -or
    $addresses.LocalAddress.Count -ne 1 -or $addresses.RemoteAddress.Count -ne 1 -or
    $addresses.LocalAddress -notin @($subnet,$mask) -or $addresses.RemoteAddress -notin @($subnet,$mask)) {
    return $fallback
}
return $result
