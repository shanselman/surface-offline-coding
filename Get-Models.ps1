param(
    [ValidateSet('Coder','Flash','Inkling','Qwen4','Nemotron','Qwen27','All')][string]$Model = 'All',
    [string]$ModelDirectory
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ModelStorage.ps1')
if ($ModelDirectory) {
    Set-ModelDirectory $ModelDirectory
    Write-Host "Saved model directory $(Get-ModelDirectory) to storage.json"
}
$directory = New-Item -ItemType Directory -Force (Get-ModelDirectory)
Write-Host "New model downloads go to $($directory.FullName)"
$models = Get-Content (Join-Path $PSScriptRoot 'models.json') -Raw | ConvertFrom-Json
$selected = @($models | Where-Object { ($Model -eq 'All' -and $_.Group -in 'Coder','Flash','Inkling','Qwen4') -or $_.Group -eq $Model })

$missing = 0
foreach ($item in $selected) {
    if (!(Get-ExistingModelFile $item.File $item.Group)) {
        $missing += $item.Bytes - [long](Get-Item (Join-Path $directory.FullName "$($item.File).part") -ErrorAction SilentlyContinue).Length
    }
}
$free = if ($directory.FullName -match '^[A-Za-z]:') { (Get-PSDrive -Name $directory.FullName.Substring(0, 1)).Free } else { [long]::MaxValue }
if ($missing -gt $free) {
    throw ('Downloads need {0:N1} GiB but {1} has {2:N1} GiB free. Free space or run .\Get-Models.ps1 -ModelDirectory <folder on another drive>.' -f ($missing / 1GB), $directory.FullName, ($free / 1GB))
}

foreach ($item in $selected) {
    $existing = Get-ExistingModelFile $item.File $item.Group
    if ($existing) {
        if ((Get-Item -LiteralPath $existing).Length -ne $item.Bytes -or (Get-FileHash -LiteralPath $existing).Hash -ne $item.SHA256) {
            throw "Existing file failed verification: $existing"
        }
        Write-Host "Verified $existing"
        continue
    }
    $file = Join-Path $directory.FullName $item.File
    Write-Host "Downloading $($item.File) with resume enabled."
    for ($attempt = 1; $attempt -le 40; $attempt++) {
        if ((Get-Item "$file.part" -ErrorAction SilentlyContinue).Length -eq $item.Bytes) { break }
        $url = $item.Url + '?download=true&attempt=' + [guid]::NewGuid().ToString('N')
        curl.exe --fail --location --http1.1 --connect-timeout 20 --max-time 90 --speed-time 25 --speed-limit 65536 --continue-at - --silent --show-error $url -o "$file.part"
        if ($LASTEXITCODE -eq 0) { break }
    }
    if ((Get-Item "$file.part" -ErrorAction SilentlyContinue).Length -ne $item.Bytes) { throw "Incomplete download for $($item.File). Re-run to resume." }
    if ((Get-FileHash "$file.part").Hash -ne $item.SHA256) { throw "Checksum mismatch for $($item.File). Remove its .part file before retrying." }
    Move-Item -LiteralPath "$file.part" -Destination $file
    Write-Host "Verified $file"
}
