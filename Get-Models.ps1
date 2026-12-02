param([ValidateSet('Coder','Flash','Inkling','Nemotron','Qwen27','All')][string]$Model = 'All')

$ErrorActionPreference = 'Stop'
$directory = New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot 'models')
$models = Get-Content (Join-Path $PSScriptRoot 'models.json') -Raw | ConvertFrom-Json
foreach ($item in ($models | Where-Object { ($Model -eq 'All' -and $_.Group -in 'Coder','Flash','Inkling') -or $_.Group -eq $Model })) {
    $file = Join-Path $directory.FullName $item.File
    if (!(Test-Path $file)) {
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
    } else {
        if ((Get-Item $file).Length -ne $item.Bytes -or (Get-FileHash $file).Hash -ne $item.SHA256) {
            throw "Existing file failed verification: $file"
        }
    }
    Write-Host "Verified $($item.File)"
}
