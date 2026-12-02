param(
    [ValidateSet('Coder', 'Flash', 'Inkling')][string]$Model = 'Coder',
    [switch]$SwitchModel,
    [ValidateSet(32, 64, 128, 256)][int]$ContextK = 64,
    [switch]$PickContext
)

$ErrorActionPreference = 'Stop'
if ($PickContext) {
    $allowed = @('32', '64', '128', '256')
    $choices = $allowed -join ', '
    do {
        $selected = (Read-Host "Context in K tokens ($choices). Press Enter for $ContextK").Trim()
        if ($selected -and $selected -notin $allowed) { Write-Host "Choose one of: $choices." }
    } while ($selected -and $selected -notin $allowed)
    if ($selected) { $ContextK = [int]$selected }
}
$contextTokens = $ContextK * 1024
if (Test-Path -LiteralPath "$PSScriptRoot\storage.json") { $storage = Get-Content "$PSScriptRoot\storage.json" -Raw | ConvertFrom-Json }
$endpoint = & "$PSScriptRoot\Get-InferenceEndpoint.ps1"
$address = $endpoint.BindAddress
$program = $endpoint.Program
if ($address -eq '127.0.0.1') {
    Write-Host 'The approved Private LAN is unavailable. Chat and OpenCode will use this PC only.'
}
$extra = @()
if ($Model -eq 'Flash') {
    $alias = 'qwen3.8-flash-next'
    $directory = if ($storage.FlashWeights) { $storage.FlashWeights } else { Join-Path $PSScriptRoot 'models' }
    $modelFile = Join-Path $directory 'Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf'
    $draft = Join-Path $directory 'mtp-Qwen3.8-Flash-Next-Q8_0.gguf'
    foreach ($file in @($modelFile, $draft)) {
        if (!(Test-Path -LiteralPath $file)) { throw "Missing Flash Next model file: $file" }
    }
    $extra = @('--batch-size', '2048', '--ubatch-size', '512', '--lazy-mode', 'on',
        '--temp', '1.0', '--top-p', '0.95', '--top-k', '20', '--min-p', '0',
        '--spec-type', 'draft-mtp', '--spec-draft-n-max', '3', '--spec-draft-model', $draft)
} elseif ($Model -eq 'Inkling') {
    $alias = 'inkling-2-mini'
    $modelFile = Join-Path $PSScriptRoot 'models\Inkling-2-Mini-NVFP4.gguf'
    $draft = Join-Path $PSScriptRoot 'models\dspark-Inkling-2-Mini-Q8_0.gguf'
    foreach ($file in @($modelFile, $draft)) {
        if (!(Test-Path -LiteralPath $file)) { throw "Missing Inkling 2 Mini model file: $file" }
    }
    $extra = @('--temp', '1.0', '--top-p', '1.0', '--top-k', '0', '--min-p', '0',
        '--spec-type', 'draft-dspark', '--spec-draft-n-max', '3', '--spec-draft-ngl', '999', '--spec-draft-model', $draft)
} else {
    $alias = 'qwen3-coder-next'
    $modelFile = Join-Path $PSScriptRoot 'models\Qwen3-Coder-Next-Q4_K_M.gguf'
    if (!(Test-Path $modelFile)) { throw "Missing Coder Next model file: $modelFile" }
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
