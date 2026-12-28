$ErrorActionPreference = 'Stop'
$userConfig = Join-Path $env:USERPROFILE '.config\opencode\opencode.json'
if (Test-Path -LiteralPath $userConfig) {
    $config = Get-Content -LiteralPath $userConfig -Raw | ConvertFrom-Json -AsHashtable
}
if (!$config.provider.surface.models) {
    $config = Get-Content "$PSScriptRoot\opencode.json" -Raw | ConvertFrom-Json -AsHashtable
}
$port = if ($env:SURFACE_INFERENCE_PORT) { [int]$env:SURFACE_INFERENCE_PORT } else { 9931 }
$base = "http://127.0.0.1:$port"
if ($env:SURFACE_INFERENCE_LOOPBACK -eq '1') {
    $env:SURFACE_INFERENCE_KEY = Get-Content "$PSScriptRoot\api-key.txt" -Raw
    $headers = @{ Authorization = "Bearer $env:SURFACE_INFERENCE_KEY" }
    $config.provider.surface.options.apiKey = '{env:SURFACE_INFERENCE_KEY}'
} else {
    $headers = @{}
}
try {
    $model = (Invoke-RestMethod "$base/v1/models" -Headers $headers -TimeoutSec 3).data[0].id
    $context = [int](Invoke-RestMethod "$base/props" -Headers $headers -TimeoutSec 3).default_generation_settings.n_ctx
} catch {
    throw 'Start Coder Next, Flash Next, Inkling Mini or Qwen4 and wait for the model to finish loading before starting OpenCode.'
}
if (!$config.provider.surface.models.Contains($model)) {
    $bundled = (Get-Content "$PSScriptRoot\opencode.json" -Raw | ConvertFrom-Json -AsHashtable).provider.surface.models
    if (!$bundled.Contains($model)) { throw "Unexpected model on the Surface server: $model" }
    $config.provider.surface.models[$model] = $bundled[$model]
}
if ($context -le 0) { throw 'The server did not report a valid context limit.' }
$config.model = "surface/$model"
$config.small_model = $config.model
$config.provider.surface.options.baseURL = "$base/v1"
$config.provider.surface.models[$model].limit.context = $context
# Keep room for the prompt when a long thinking budget meets a small context.
$config.provider.surface.models[$model].limit.output = [Math]::Min([int]$config.provider.surface.models[$model].limit.output, [int]($context / 2))
$env:OPENCODE_CONFIG_CONTENT = $config | ConvertTo-Json -Depth 12 -Compress
$env:OPENCODE_DISABLE_MODELS_FETCH = '1'
$env:OPENCODE_DISABLE_AUTOUPDATE = '1'
$env:OPENCODE_EXPERIMENTAL_LSP_TOOL = '1'
$env:OPENCODE_DISABLE_NONDEFAULT_MODELS = '1'
& "$PSScriptRoot\opencode\opencode.exe" --pure @args
exit $LASTEXITCODE
