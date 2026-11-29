param(
    [ValidateSet('Coder', 'Flash')][string]$Model = 'Coder',
    [switch]$SwitchModel,
    [ValidateSet(32, 64, 128)][int]$ContextK = 64,
    [switch]$PickContext,
    [switch]$Lan = ($env:SURFACE_INFERENCE_LAN -eq '1')
)

$ErrorActionPreference = 'Stop'
if ($PickContext) {
    $allowed = if ($Model -eq 'Flash') { @('32', '64', '128') } else { @('32', '64') }
    $choices = $allowed -join ', '
    do {
        $selected = (Read-Host "Context in K tokens ($choices). Press Enter for $ContextK").Trim()
        if ($selected -and $selected -notin $allowed) { Write-Host "Choose one of: $choices." }
    } while ($selected -and $selected -notin $allowed)
    if ($selected) { $ContextK = [int]$selected }
}
if ($Model -eq 'Coder' -and $ContextK -eq 128) { throw 'Choose 32K or 64K for Coder Next.' }
$contextTokens = $ContextK * 1024
$address = if ($Lan) { '192.168.1.109' } else { '127.0.0.1' }
if ($Lan) {
$rule = Get-NetFirewallRule -PolicyStore ActiveStore -Name 'SurfaceOfflineRepoInference9931'
if ($rule.Enabled -ne 'True' -or $rule.Profile -ne 'Private' -or $rule.Action -ne 'Allow' -or $rule.EdgeTraversalPolicy -ne 'Block') { throw 'The required Private firewall rule is inactive.' }
$addresses = $rule | Get-NetFirewallAddressFilter
if ($addresses.LocalAddress -ne '192.168.1.109' -or ($addresses.RemoteAddress -ne '192.168.1.0/24' -and $addresses.RemoteAddress -ne '192.168.1.0/255.255.255.0')) { throw 'Unexpected firewall address scope.' }
if ((Get-NetConnectionProfile -InterfaceIndex 25).NetworkCategory -ne 'Private') { throw 'The expected network is not Private.' }
if (!(Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private).Enabled) { throw 'The Private firewall is disabled.' }
$port = $rule | Get-NetFirewallPortFilter
$app = $rule | Get-NetFirewallApplicationFilter
if ($port.LocalPort -ne '9931' -or $port.Protocol -ne 'TCP' -or $app.Program -ne "$PSScriptRoot\cuda\llama-server.exe") { throw 'Unexpected firewall port or program.' }
}
$program = "$PSScriptRoot\cuda\llama-server.exe"
$extra = @()
if ($Model -eq 'Flash') {
    $alias = 'qwen3.8-flash-next'
    $directory = Join-Path $PSScriptRoot 'models'
    $modelFile = Join-Path $directory 'Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf'
    $draft = Join-Path $directory 'mtp-Qwen3.8-Flash-Next-Q8_0.gguf'
    foreach ($source in (Get-Content (Join-Path $PSScriptRoot 'models.json') -Raw | ConvertFrom-Json | Where-Object Group -eq 'Flash')) {
        if (!(Test-Path (Join-Path $directory $source.File))) { throw "Missing Flash Next model file: $($source.File)" }
    }
    $extra = @('--batch-size', '2048', '--ubatch-size', '512', '--lazy-mode', 'on',
        '--temp', '1.0', '--top-p', '0.95', '--top-k', '20', '--min-p', '0',
        '--spec-type', 'draft-mtp', '--spec-draft-n-max', '3', '--spec-draft-model', $draft)
} else {
    $alias = 'qwen3-coder-next'
    $modelFile = Join-Path $PSScriptRoot 'models\Qwen3-Coder-Next-Q4_K_M.gguf'
    if (!(Test-Path $modelFile)) { throw "Missing Coder Next model file: $modelFile" }
}

$existing = Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" |
    Where-Object { $_.ExecutablePath -eq $program -and $_.CommandLine -match ('--host ' + [regex]::Escape($address) + ' --port 9931') }
if ($existing) {
    if ($existing.CommandLine -match ('--alias ' + [regex]::Escape($alias) + '(?:\s|$)') -and
        $existing.CommandLine -match "--ctx-size $contextTokens(?:\s|$)") {
        Write-Host "$alias is already running or loading with $($ContextK)K context at http://${address}:9931/"
        exit 0
    }
    if (!$SwitchModel) { throw 'Another model is running. Use the batch file for the model you want.' }
    Write-Host 'Stopping the current model and releasing GPU memory.'
    Stop-Process -Id $existing.ProcessId
    Wait-Process -Id $existing.ProcessId -Timeout 15 -ErrorAction SilentlyContinue
}

Write-Host "Loading $alias with $($ContextK)K context. Chat will be available at http://${address}:9931/"
Write-Host 'Keep this window open. Press Ctrl+C to stop the model.'
& $program --offline --model $modelFile --alias $alias --host $address --port 9931 --webui --no-webui-mcp-proxy --jinja --ctx-size $contextTokens --parallel 1 --flash-attn on --n-gpu-layers 999 @extra
exit $LASTEXITCODE
