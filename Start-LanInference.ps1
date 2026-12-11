param(
    [ValidateSet('Coder', 'Flash', 'Inkling', 'Qwen4')][string]$Model = 'Coder',
    [switch]$SwitchModel,
    [ValidateSet(32, 64, 128, 256, 512)][int]$ContextK = 64,
    [switch]$PickContext
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ModelStorage.ps1"
if ($Model -eq 'Qwen4' -and -not $PSBoundParameters.ContainsKey('ContextK')) { $ContextK = 128 }
# Qwen4 is trained for 1M tokens and keeps KV only on 10 of 40 layers, so 512K fits the 80 GiB allocation.
$allowed = if ($Model -eq 'Qwen4') { @('32', '64', '128', '256', '512') } else { @('32', '64', '128', '256') }
if ("$ContextK" -notin $allowed) { throw "$Model supports up to $($allowed[-1])K context." }
if ($PickContext) {
    $choices = $allowed -join ', '
    do {
        $selected = (Read-Host "Context in K tokens ($choices). Press Enter for $ContextK").Trim()
        if ($selected -and $selected -notin $allowed) { Write-Host "Choose one of: $choices." }
    } while ($selected -and $selected -notin $allowed)
    if ($selected) { $ContextK = [int]$selected }
}
$contextTokens = $ContextK * 1024
$storage = Get-StorageSettings
$endpoint = & "$PSScriptRoot\Get-InferenceEndpoint.ps1"
$address = $endpoint.BindAddress
$program = $endpoint.Program
if ($address -eq '127.0.0.1') {
    Write-Host 'The approved Private LAN is unavailable. Chat and OpenCode will use this PC only.'
}
$extra = @()
if ($Model -eq 'Flash') {
    $alias = 'qwen3.8-flash-next'
    $modelFile = Find-ModelFile 'Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf' 'Flash' 'Flash Next'
    $draft = Find-ModelFile 'mtp-Qwen3.8-Flash-Next-Q8_0.gguf' 'Flash' 'Flash Next'
    $extra = @('--batch-size', '2048', '--ubatch-size', '512', '--lazy-mode', 'on',
        '--temp', '1.0', '--top-p', '0.95', '--top-k', '20', '--min-p', '0',
        '--spec-type', 'draft-mtp', '--spec-draft-n-max', '3', '--spec-draft-model', $draft)
} elseif ($Model -eq 'Inkling') {
    $alias = 'inkling-2-mini'
    $modelFile = Find-ModelFile 'Inkling-2-Mini-NVFP4.gguf' 'Inkling' 'Inkling 2 Mini'
    $draft = Find-ModelFile 'dspark-Inkling-2-Mini-Q8_0.gguf' 'Inkling' 'Inkling 2 Mini'
    $extra = @('--temp', '1.0', '--top-p', '1.0', '--top-k', '0', '--min-p', '0',
        '--spec-type', 'draft-dspark', '--spec-draft-n-max', '3', '--spec-draft-ngl', '999', '--spec-draft-model', $draft)
} elseif ($Model -eq 'Qwen4') {
    $alias = 'qwen4-35b-a3b'
    $modelFile = Find-ModelFile 'Qwen4-35B-A3B-Q8_0-00001-of-00002.gguf' 'Qwen4' 'Qwen4-35B-A3B'
    $engram = Find-ModelFile 'Qwen4-35B-A3B-Q8_0-00002-of-00002.gguf' 'Qwen4' 'Qwen4-35B-A3B'
    if ((Split-Path $engram) -ne (Split-Path $modelFile)) { throw "Keep both Qwen4 Q8_0 shards in one folder: $modelFile and $engram" }
    # Shard 2 holds only the 20B-entry n-gram (Engram/PLE) table. Keep it on the CPU side and read
    # rows from disk on demand, so it uses neither GPU memory nor resident RAM. MTP is built into shard 1.
    # Sampling follows the Qwen4 model card for thinking mode, which is the default.
    $extra = @('--batch-size', '2048', '--ubatch-size', '512',
        '--override-tensor', 'per_layer_token_embd=CPU', '--lazy-mode', 'on',
        '--temp', '1.0', '--top-p', '0.95', '--top-k', '20', '--min-p', '0',
        '--presence-penalty', '0', '--repeat-penalty', '1.0',
        '--spec-type', 'draft-mtp', '--spec-draft-n-max', '3')
} else {
    $alias = 'qwen3-coder-next'
    $modelFile = Find-ModelFile 'Qwen3-Coder-Next-Q4_K_M.gguf' 'Coder' 'Coder Next'
    $extra = @('--spec-type', 'ngram-mod')
}

$existing = Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" |
    Where-Object { ($_.ExecutablePath -in "$PSScriptRoot\cuda\llama-server.exe", $storage.OriginalRuntime) -and $_.CommandLine -match '--host (?:\d{1,3}\.){3}\d{1,3} --port 9931' }
if ($existing) {
    if ($existing.CommandLine -match ('--alias ' + [regex]::Escape($alias) + '(?:\s|$)') -and
        $existing.CommandLine -match "--ctx-size $contextTokens(?:\s|$)" -and
        $existing.CommandLine -match ('--host ' + [regex]::Escape($address) + ' --port 9931')) {
        Write-Host "$alias is already running or loading with $($ContextK)K context at http://127.0.0.1:9931/"
        foreach ($lanAddress in $endpoint.Addresses) { Write-Host "LAN chat: http://${lanAddress}:9931/" }
        exit 0
    }
    if (!$SwitchModel) { throw 'Another model is running. Use the batch file for the model you want.' }
    Write-Host 'Stopping the current model and releasing GPU memory.'
    Stop-Process -Id $existing.ProcessId
    Wait-Process -Id $existing.ProcessId -Timeout 15 -ErrorAction SilentlyContinue
}

Write-Host "Loading $alias with $($ContextK)K context. Local chat: http://127.0.0.1:9931/"
foreach ($lanAddress in $endpoint.Addresses) { Write-Host "LAN chat: http://${lanAddress}:9931/" }
Write-Host 'Keep this window open. Press Ctrl+C to stop the model.'
& $program --offline --model $modelFile --alias $alias --host $address --port 9931 --webui --no-webui-mcp-proxy --jinja --ctx-size $contextTokens --parallel 1 --flash-attn on --n-gpu-layers 999 @extra
exit $LASTEXITCODE
