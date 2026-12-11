param(
    [ValidateSet('RuntimeOnly','Coder','Flash','Inkling','Qwen4','All')][string]$Model = 'All',
    [string]$ModelDirectory
)

$ErrorActionPreference = 'Stop'
if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {
    throw 'This setup uses native Windows ARM64 CUDA binaries.'
}
$downloads = New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot 'downloads')
$releases = @(
    @{ Repo='ggml-org/llama.cpp'; Tag='b13146'; File='llama-b13146-bin-win-cuda-13.5-arm64.zip'; Folder='cuda' }
    @{ Repo='ggml-org/llama.cpp'; Tag='b13146'; File='cudart-llama-bin-win-cuda-13.5-arm64.zip'; Folder='cuda' }
    @{ Repo='anomalyco/opencode'; Tag='v1.19.6'; File='opencode-windows-arm64.zip'; Folder='opencode' }
)
foreach ($release in $releases) {
    $info = Invoke-RestMethod "https://api.github.com/repos/$($release.Repo)/releases/tags/$($release.Tag)"
    $asset = $info.assets | Where-Object name -eq $release.File
    if ($asset.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "Missing release digest for $($release.File)" }
    $zip = Join-Path $downloads.FullName $release.File
    if (!(Test-Path $zip)) {
        curl.exe --fail --location --retry 3 --silent --show-error $asset.browser_download_url -o "$zip.part"
        if ($LASTEXITCODE) { throw "Download failed for $($release.File)" }
        if (('sha256:' + (Get-FileHash "$zip.part").Hash) -ne $asset.digest) { throw "Checksum failed for $($release.File)" }
        Move-Item -LiteralPath "$zip.part" -Destination $zip
    }
    if (('sha256:' + (Get-FileHash $zip).Hash) -ne $asset.digest) { throw "Checksum failed for $($release.File)" }
    Expand-Archive $zip (Join-Path $PSScriptRoot $release.Folder) -Force
}
if ($Model -ne 'RuntimeOnly') {
    $modelArgs = @{ Model = $Model }
    if ($ModelDirectory) { $modelArgs.ModelDirectory = $ModelDirectory }
    & (Join-Path $PSScriptRoot 'Get-Models.ps1') @modelArgs
}
& (Join-Path $PSScriptRoot 'cuda\llama-server.exe') --list-devices
if ($LASTEXITCODE) { throw 'llama.cpp device check failed.' }
& (Join-Path $PSScriptRoot 'opencode\opencode.exe') --version
if ($LASTEXITCODE) { throw 'OpenCode version check failed.' }

$configDirectory = Join-Path $env:USERPROFILE '.config\opencode'
$userConfig = Join-Path $configDirectory 'opencode.json'
if (!(Test-Path -LiteralPath $userConfig) -and !(Test-Path -LiteralPath (Join-Path $configDirectory 'opencode.jsonc'))) {
    New-Item -ItemType Directory -Force $configDirectory | Out-Null
    [IO.File]::Copy((Join-Path $PSScriptRoot 'opencode.json'), $userConfig, $false)
    Write-Host "Installed OpenCode config at $userConfig"
} else {
    Write-Host "Kept existing OpenCode config in $configDirectory"
}
