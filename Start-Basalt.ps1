param(
    [ValidateSet('Qwen4', 'Flash')][string]$Model = 'Qwen4',
    [ValidateSet(32, 64, 128)][int]$ContextK = 128
)
# Optional native Basalt server on 127.0.0.1:9932. The llama.cpp launchers stay the default and fallback.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ModelStorage.ps1"
$runtime = Join-Path $PSScriptRoot 'basalt\basalt-v0.11.0-windows-arm64'
$basalt = Join-Path $runtime 'bin\basalt.exe'
if (!(Test-Path -LiteralPath $basalt)) { throw "Missing $basalt. Stage Basalt v0.11.0 as described in BASALT.md." }
$file, $bytes, $alias = if ($Model -eq 'Flash') {
    'Qwen3.8-FN-UD-IQ3_XXS.basalt', 87602085467, 'flash-basalt'
} else {
    'Qwen4-35B-A3B-NVFP4.basalt', 34384266513, 'qwen4-basalt'
}
$pack = Find-ModelFile $file '' "$Model Basalt"
if ((Get-Item -LiteralPath $pack).Length -ne $bytes) { throw "Unexpected size for $pack. Re-verify it as described in BASALT.md." }
if (Get-NetTCPConnection -State Listen -LocalPort 9932 -ErrorAction SilentlyContinue) { throw 'Port 9932 is already in use.' }
if (Get-Process llama-server -ErrorAction SilentlyContinue) { throw 'Stop the llama.cpp model (Ctrl+C in its window) before starting Basalt.' }

# cuBLAS comes from the restored llama.cpp CUDA folder; PATH changes only for this window.
$env:PATH = "$PSScriptRoot\cuda;$env:PATH"
& $basalt doctor --host 127.0.0.1 --port 9932
if ($LASTEXITCODE) { throw 'Basalt prerequisites are not met. See BASALT.md.' }
Write-Host "Loading $alias with $($ContextK)K context. Local chat: http://127.0.0.1:9932/ (this PC only)"
Write-Host 'Then double-click Start OpenCode Basalt.cmd. Press Ctrl+C here to stop the model.'
& $basalt serve --model $pack --alias $alias --gpu 0 --kv int8 --max-context ($ContextK * 1024) `
    --max-running 1 --host 127.0.0.1 --port 9932
exit $LASTEXITCODE
