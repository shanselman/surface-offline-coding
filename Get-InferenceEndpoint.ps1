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
$fallback = @{Address='127.0.0.1'; BindAddress='127.0.0.1'; Addresses=@(); Program=$program; RuleName=$ruleName}
$file = Join-Path $PSScriptRoot 'lan-network.json'
if ($RegisterInterface) {
    $network = Get-NetConnectionProfile -InterfaceAlias $RegisterInterface -ErrorAction SilentlyContinue |
        Where-Object NetworkCategory -eq Private | Select-Object -First 1
    if (!$network) { return $fallback }
    $ip = Get-NetIPAddress -InterfaceIndex $network.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.PrefixLength -eq 24 -and $_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike '169.254.*' } |
        Select-Object -First 1
    if (!$ip) { return $fallback }
    return @{Address=$ip.IPAddress; Program=$program; RuleName=$ruleName; Subnet=($ip.IPAddress -replace '\.\d+$', '.0/24')}
}
if (!(Test-Path -LiteralPath $file)) { return $fallback }
$subnet = (Get-Content -LiteralPath $file -Raw | ConvertFrom-Json).Subnet
if ($subnet -notmatch '^\d{1,3}\.\d{1,3}\.\d{1,3}\.0/24$') { return $fallback }
$profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore |
    Where-Object { $_.Name -in 'Domain','Private','Public' -and $_.Enabled -eq 'True' -and $_.DefaultInboundAction -eq 'Block' })
if ($profiles.Count -ne 3) { return $fallback }
$rule = Get-NetFirewallRule -PolicyStore ActiveStore -Name $ruleName -ErrorAction SilentlyContinue
if (!$rule -or $rule.Enabled -ne 'True' -or $rule.Profile -ne 'Private' -or $rule.Action -ne 'Allow' -or
    $rule.Direction -ne 'Inbound' -or $rule.EdgeTraversalPolicy -ne 'Block') { return $fallback }
$ports = $rule | Get-NetFirewallPortFilter
$addresses = $rule | Get-NetFirewallAddressFilter
$app = $rule | Get-NetFirewallApplicationFilter
$interfaces = $rule | Get-NetFirewallInterfaceFilter
$mask = $subnet.Replace('/24','/255.255.255.0')
if ($ports.LocalPort -ne '9931' -or $ports.Protocol -ne 'TCP' -or $app.Program -ne $program -or
    $interfaces.InterfaceAlias -ne 'Any' -or
    $addresses.LocalAddress.Count -ne 1 -or $addresses.RemoteAddress.Count -ne 1 -or
    $addresses.LocalAddress -notin @($subnet,$mask) -or $addresses.RemoteAddress -notin @($subnet,$mask)) {
    return $fallback
}
$privateIndexes = @(Get-NetConnectionProfile | Where-Object NetworkCategory -eq Private | ForEach-Object InterfaceIndex)
$lanAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.InterfaceIndex -in $privateIndexes -and $_.AddressState -eq 'Preferred' -and
        $_.PrefixLength -eq 24 -and ($_.IPAddress -replace '\.\d+$', '.0/24') -eq $subnet } |
    Select-Object -ExpandProperty IPAddress -Unique)
return @{Address='127.0.0.1'; BindAddress='0.0.0.0'; Addresses=$lanAddresses; Program=$program; RuleName=$ruleName; Subnet=$subnet}
