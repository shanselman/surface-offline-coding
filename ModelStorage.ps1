# Dot-source this file. Model files live outside the checkout by default so the
# repository can sit on a small Dev Drive while large GGUFs stay on C:.

function Get-StorageSettings {
    $file = Join-Path $PSScriptRoot 'storage.json'
    if (Test-Path -LiteralPath $file) { return Get-Content -LiteralPath $file -Raw | ConvertFrom-Json }
    return [pscustomobject]@{}
}

function Get-DefaultModelDirectory {
    return Join-Path $env:USERPROFILE 'LocalModels\localcoding'
}

# Where new downloads go: storage.json ModelDirectory, otherwise the C: default.
function Get-ModelDirectory {
    $storage = Get-StorageSettings
    if ($storage.ModelDirectory) { return [Environment]::ExpandEnvironmentVariables($storage.ModelDirectory) }
    return Get-DefaultModelDirectory
}

function Set-ModelDirectory([string]$Path) {
    $file = Join-Path $PSScriptRoot 'storage.json'
    $storage = if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable } else { [ordered]@{} }
    $storage.ModelDirectory = [IO.Path]::GetFullPath($Path)
    $storage | ConvertTo-Json | Set-Content -LiteralPath $file -Encoding utf8
}

# Ordered search list. Existing installs keep working: the legacy in-repo models
# folder and FlashWeights are still searched after the configured directory.
function Get-ModelSearchDirectories([string]$Group) {
    $storage = Get-StorageSettings
    $directories = @()
    if ($Group -eq 'Flash' -and $storage.FlashWeights) { $directories += $storage.FlashWeights }
    $directories += Get-ModelDirectory
    $directories += Get-DefaultModelDirectory
    $directories += Join-Path $PSScriptRoot 'models'
    if ($storage.BenchmarkModels) { $directories += $storage.BenchmarkModels }
    return $directories | Select-Object -Unique
}

function Get-ExistingModelFile([string]$File, [string]$Group) {
    return Get-ModelSearchDirectories $Group | ForEach-Object { Join-Path $_ $File } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}

function Find-ModelFile([string]$File, [string]$Group, [string]$Label) {
    $existing = Get-ExistingModelFile $File $Group
    if ($existing) { return $existing }
    $directories = Get-ModelSearchDirectories $Group
    $hint = if ($Group) { " Run .\Get-Models.ps1 -Model $Group to download it." } else { '' }
    throw "Missing $Label model file $File. Searched: $($directories -join '; ').$hint"
}
