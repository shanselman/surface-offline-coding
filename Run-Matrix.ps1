param(
    [ValidateSet('Context','ProbeCorrection','ContextAndQwen','Challengers','Qwen27','Nemotron')][string]$Suite = 'Context',
    [string]$OriginalLauncher
)

$ErrorActionPreference = 'Stop'
$runner = Join-Path $PSScriptRoot 'benchmark_matrix.py'
$python = (Get-Command python.exe).Source
$pwsh = (Get-Command pwsh.exe).Source
$contextRuns = @(
    @{ Model='coder-next'; Context=32768 }
    @{ Model='flash-gguf'; Context=32768 }
    @{ Model='flash-gguf'; Context=65536 }
    @{ Model='flash-gguf'; Context=131072 }
)
$qwen = @{ Model='qwen-27b'; Context=262144; Agent=$true }
$nemotron = @{ Model='nemotron-super'; Context=8192; Agent=$true }
$runs = switch ($Suite) {
    'ContextAndQwen' { $contextRuns + $qwen }
    'Challengers' { $qwen + $nemotron }
    'Qwen27' { $qwen }
    'Nemotron' { $nemotron }
    default { $contextRuns }
}
$old = $null
if ($OriginalLauncher) {
    $OriginalLauncher = (Resolve-Path -LiteralPath $OriginalLauncher).Path
    $original = Split-Path $OriginalLauncher
    $old = Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" |
        Where-Object { $_.ExecutablePath -eq "$original\cuda\llama-server.exe" -and $_.CommandLine -match '--host (?:\d{1,3}\.){3}\d{1,3} --port 9931' }
}
try {
    if ($old) {
        Stop-Process -Id $old.ProcessId
        Wait-Process -Id $old.ProcessId -Timeout 15 -ErrorAction SilentlyContinue
    }
    $failed = @()
    foreach ($run in $runs) {
        if ($Suite -in 'ProbeCorrection', 'ContextAndQwen') {
            $metrics = Join-Path $PSScriptRoot "comparison\$($run.Model)-$($run.Context)\metrics.json"
            if (Test-Path $metrics) {
                $previous = Get-Content $metrics -Raw | ConvertFrom-Json
                if ($previous.probe_version -eq 2 -and $previous.long) { continue }
                Copy-Item -LiteralPath $metrics -Destination (Join-Path (Split-Path $metrics) 'metrics-initial.json')
            }
        }
        $arguments = @($run.Model, [string]$run.Context)
        if ($run.Agent) { $arguments += '--agent' }
        & $python $runner @arguments
        if ($LASTEXITCODE) { $failed += "$($run.Model)/$($run.Context)" }
    }
    if ($failed) { Write-Warning ('Configurations with errors: ' + ($failed -join ', ')) }
} finally {
    if ($old) {
        $restoreModel = if ($old.CommandLine -match '--alias qwen3\.8-flash-next') { 'Flash' } else { 'Coder' }
        $restoreContext = 64
        if ($old.CommandLine -match '--ctx-size (32768|65536|131072)(?:\s|$)') { $restoreContext = [int]$Matches[1] / 1024 }
        Start-Process $pwsh -ArgumentList @('-NoProfile','-File',('"' + $OriginalLauncher + '"'),'-Model',$restoreModel,'-ContextK',$restoreContext) -WindowStyle Hidden `
            -RedirectStandardError (Join-Path $original 'lan.stderr.log') -RedirectStandardOutput (Join-Path $original 'lan.stdout.log')
    }
}
