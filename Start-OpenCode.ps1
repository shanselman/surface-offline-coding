$ErrorActionPreference = 'Stop'
$address = if ($env:SURFACE_INFERENCE_LAN -eq '1') { '192.168.1.109' } else { '127.0.0.1' }
try {
    $model = (Invoke-RestMethod "http://${address}:9931/v1/models" -TimeoutSec 3).data[0].id
    $context = [int](Invoke-RestMethod "http://${address}:9931/props" -TimeoutSec 3).default_generation_settings.n_ctx
} catch {
    throw 'Start Coder Next or Flash Next and wait for the model to finish loading before starting OpenCode.'
}
if ($context -le 0) { throw 'The server did not report a valid context limit.' }
$configFile = switch ($model) {
    'qwen3-coder-next' { "$PSScriptRoot\opencode.lan.json" }
    'qwen3.8-flash-next' { "$PSScriptRoot\opencode.flash.json" }
    default { throw "Unexpected model on the Surface server: $model" }
}
$config = Get-Content $configFile -Raw | ConvertFrom-Json -AsHashtable
$config.provider.surface.options.baseURL = "http://${address}:9931/v1"
$config.provider.surface.models[$model].limit.context = $context
$env:OPENCODE_CONFIG_CONTENT = $config | ConvertTo-Json -Depth 12 -Compress
$env:OPENCODE_DISABLE_MODELS_FETCH = '1'
$env:OPENCODE_DISABLE_AUTOUPDATE = '1'
$env:OPENCODE_DISABLE_LSP_DOWNLOAD = '1'
$env:OPENCODE_DISABLE_NONDEFAULT_MODELS = '1'
$env:HTTP_PROXY = 'http://127.0.0.1:1'
$env:HTTPS_PROXY = 'http://127.0.0.1:1'
$env:NO_PROXY = '127.0.0.1,localhost,192.168.1.109'
& "$PSScriptRoot\opencode\opencode.exe" --pure @args
exit $LASTEXITCODE
