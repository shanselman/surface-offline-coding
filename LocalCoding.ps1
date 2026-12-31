# Surface local coding: pick an engine and a model, download them, start them, and code with OpenCode or Copilot CLI.
# Double-click LocalCoding.cmd for the menu. Everything it does is also a command:
#   LocalCoding.cmd list | install <id> | start <id> | check | code [<id>] | benchmark [<id>] | stop
param(
    [Parameter(Position = 0)][ValidateSet('menu', 'list', 'install', 'start', 'check', 'code', 'benchmark', 'stop')][string]$Action = 'menu',
    [Parameter(Position = 1)][string]$Choice,
    [int]$ContextK = 0,
    [ValidateSet('', 'OpenCode', 'Copilot')][string]$Agent,
    [string]$Project,
    [string]$Prompt,
    [string]$ModelDirectory,
    [switch]$Long,
    [switch]$CodingTasks,
    [string[]]$Tasks,
    [switch]$PickContext,
    [switch]$Background,
    [switch]$Json,
    [switch]$Yes
)
# Piped from the web ("irm ... | iex"): there is no script folder yet, so download the repository and run it from there.
if (!$PSScriptRoot) {
    $target = Join-Path $env:USERPROFILE 'localcoding'
    if (Test-Path -LiteralPath "$target\.git") { Write-Host "$target is a git checkout. Update it with git pull, then run LocalCoding.cmd."; return }
    $source = if ($env:LOCALCODING_SOURCE) { $env:LOCALCODING_SOURCE } else { 'https://github.com/shanselman/surface-offline-coding/archive/refs/heads/main.zip' }
    $zip = Join-Path $env:TEMP 'localcoding.zip'
    curl.exe --fail --location --retry 3 --silent --show-error $source -o $zip
    if ($LASTEXITCODE) { Write-Host 'The download failed. Check the internet connection and try again.'; return }
    New-Item -ItemType Directory -Force $target | Out-Null
    tar.exe -xf $zip -C $target --strip-components 1
    if ($LASTEXITCODE) { Write-Host "Could not unpack to $target."; return }
    Remove-Item -LiteralPath $zip
    Write-Host "Installed to $target. Next time, double-click LocalCoding.cmd there."
    & "$target\LocalCoding.cmd"
    return
}

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Started from PowerShell 7, its module folders break the Windows PowerShell that OpenCode uses to unpack its search tool.
if ($env:PSModulePath -like "*$env:ProgramFiles\PowerShell\Modules*") { $env:PSModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine') }
$root = $PSScriptRoot
$logs = Join-Path $root 'logs'
$tools = Join-Path $root 'tools'
$uv = Join-Path $tools 'uv\uv.exe'
$basaltHome = Join-Path $root 'basalt'
$catalog = Get-Content -LiteralPath (Join-Path $root 'catalog.json') -Raw | ConvertFrom-Json
$ports = @{ 'llama.cpp' = 9931; 'Basalt' = 9932 }
$basaltPagePort = 9933  # only while Basalt also serves the home network

# Always a string: with no input, Read-Host returns nothing, and 'nothing -notmatch y' would count as a yes.
function Read-Answer([string]$Question) { return "$(Read-Host $Question)".Trim() }

# ---- Settings and model files. Models live outside this folder so the checkout can sit on a small drive.

function Get-Storage {
    $file = Join-Path $root 'storage.json'
    if (Test-Path -LiteralPath $file) { return Get-Content -LiteralPath $file -Raw | ConvertFrom-Json }
    return [pscustomobject]@{}
}
function Get-ModelDirectory {
    if ($env:LOCALCODING_MODELS) { return $env:LOCALCODING_MODELS }
    $saved = (Get-Storage).ModelDirectory
    if ($saved) { return [Environment]::ExpandEnvironmentVariables($saved) }
    return Join-Path $env:USERPROFILE 'LocalModels\localcoding'
}
function Find-ModelFile($File) {
    $storage = Get-Storage
    $folders = @((Get-ModelDirectory), (Join-Path $env:USERPROFILE 'LocalModels\localcoding'), (Join-Path $root 'models'), $storage.FlashWeights, $storage.BenchmarkModels)
    foreach ($folder in $folders) {
        if (!$folder) { continue }
        $path = Join-Path $folder (Split-Path $File.path -Leaf)
        if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).Length -eq $File.bytes) { return $path }
    }
}
# certutil ships with Windows and hashes about twice as fast as Get-FileHash in Windows PowerShell.
function Get-Sha256([string]$Path) {
    return "$(& certutil.exe -hashfile $Path SHA256 | Where-Object { $_ -match '^[0-9a-f]{64}$' })"
}
# An 80 GB file takes over a minute, so remember what passed and rehash only a file that changed since.
function Test-ModelFile([string]$Path, $File) {
    $record = Join-Path $root 'verified.json'
    $known = @{}
    if (Test-Path -LiteralPath $record) { (Get-Content -LiteralPath $record -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $known[$_.Name] = $_.Value } }
    $item = Get-Item -LiteralPath $Path
    $stamp = "$($item.Length) $($item.LastWriteTimeUtc.Ticks)"
    if ($known[$File.sha256] -eq $stamp) { return $true }
    Write-Host "Checking $($item.Name) ..."
    if ((Get-Sha256 $Path) -ne $File.sha256) { return $false }
    $known[$File.sha256] = $stamp
    $known | ConvertTo-Json | Set-Content -LiteralPath $record -Encoding UTF8
    return $true
}

# ---- This PC. LOCALCODING_TEST_PC replaces detected values so other machine sizes can be tried.

function Get-ThisPC {
    $pc = @{
        Arch = "$([Runtime.InteropServices.RuntimeInformation]::OSArchitecture)"
        MemoryGB = [math]::Round((Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum / 1GB)
        Gpu = ''; GpuGB = 0; GpuFreeGB = 0; Driver = ''; FreeGB = 0
    }
    if (Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue) {
        $line = & nvidia-smi.exe --query-gpu=name,memory.total,memory.used,driver_version --format=csv,noheader,nounits | Where-Object { $_ -match ', \d+, \d+, ' } | Select-Object -First 1
        if ($line) {
            $name, $total, $used, $driver = $line -split ', '
            $pc.Gpu = $name -replace ' \(.*'; $pc.GpuGB = [math]::Round($total / 1024, 1); $pc.GpuFreeGB = [math]::Round(($total - $used) / 1024, 1); $pc.Driver = $driver
        }
    }
    $pc.FreeGB = Get-FreeGB (Get-ModelDirectory)
    if ($env:LOCALCODING_TEST_PC) { (ConvertFrom-Json $env:LOCALCODING_TEST_PC).PSObject.Properties | ForEach-Object { $pc[$_.Name] = $_.Value } }
    return $pc
}
function Get-FreeGB([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:') { return 1e6 }
    $drive = Get-PSDrive -Name $Path.Substring(0, 1) -ErrorAction SilentlyContinue
    if (!$drive) { throw "The drive for $Path is not available. Connect it, or choose another folder: LocalCoding.cmd list -ModelDirectory C:\Models" }
    return [math]::Round($drive.Free / 1GB, 1)
}
function Assert-Supported($PC) {
    if ($PC.Arch -ne 'Arm64') { throw 'This needs an ARM64 Windows PC with an NVIDIA RTX Spark chip, such as a Surface Laptop Ultra. This PC is not ARM64.' }
    if (!$PC.GpuGB) { throw 'No NVIDIA GPU was found. Install the NVIDIA driver from Windows Update or nvidia.com, restart, and try again.' }
}

# ---- The table

# Measured contexts that fit this GPU.
function Get-Contexts($Entry, [double]$GpuGB) {
    return @($Entry.gpuGB.PSObject.Properties | Where-Object { [double]$_.Value -le $GpuGB } | ForEach-Object { [int]$_.Name } | Sort-Object)
}
# Pick the largest measured context up to the default that fits this GPU, or the smallest one if none does.
function Get-FittingContext($Entry, [double]$GpuGB) {
    $sizes = @($Entry.gpuGB.PSObject.Properties | ForEach-Object { [pscustomobject]@{ K = [int]$_.Name; GB = [double]$_.Value } } | Sort-Object K)
    $fits = @($sizes | Where-Object { $_.K -le $Entry.context -and $_.GB -le $GpuGB })
    if ($fits) { return $fits[-1] }
    return $sizes[0]
}
function Get-Rows($PC) {
    $running = @(Get-Running | ForEach-Object { $_.Entry.id })
    $rows = foreach ($entry in $catalog.choices) {
        $size = Get-FittingContext $entry $PC.GpuGB
        $fits = $size.GB -le $PC.GpuGB
        $missing = @($entry.files | Where-Object { !(Find-ModelFile $_) })
        $status = if (!$fits) { "Needs $($size.GB) GB of GPU memory" }
            elseif ($entry.id -in $running) { 'Running' }
            elseif (!$missing) { 'Downloaded' }
            else { 'Fits' }
        if ($fits -and $size.K -lt 128) { $status += ", but only $($size.K)K context; 128K is recommended for agents" }
        if ($fits -and $PC.MemoryGB -ne 128) { $status += ' (estimated)' }
        [pscustomobject]@{
            Id = $entry.id; Model = $entry.model; Engine = $entry.engine; License = $entry.license; ContextK = $size.K; Contexts = @(Get-Contexts $entry $PC.GpuGB)
            DownloadGB = [math]::Round(($entry.files | Measure-Object bytes -Sum).Sum / 1GB, 1); GpuGB = $size.GB
            FirstToken = $entry.published.firstToken32K; TokensPerSecond = $entry.published.tokensPerSecond32K; Coding = $entry.published.coding
            Fits = $fits; Status = $status; Recommended = $false
        }
    }
    $best = @($rows | Where-Object { $_.Fits -and $_.ContextK -ge 128 }) + @($rows | Where-Object Fits) | Select-Object -First 1
    if ($best) { $best.Recommended = $true }
    return $rows
}
function Show-Table($PC, $Rows) {
    Write-Host ''
    Write-Host "This PC: $($PC.MemoryGB) GB memory, $($PC.GpuGB) GB of it for the GPU ($(if ($PC.Gpu) { $PC.Gpu } else { 'no NVIDIA GPU found' })), $($PC.FreeGB) GB free for models"
    $number = 0
    $Rows | ForEach-Object {
        $number++
        [pscustomobject]@{
            '#' = $number; Model = $_.Model; Engine = $_.Engine; Download = "$($_.DownloadGB) GB"; 'GPU memory' = "$($_.GpuGB) GB"
            'First word*' = "$($_.FirstToken) s"; 'Tokens/s*' = $_.TokensPerSecond; 'Coding*' = $_.Coding
            'On this PC' = $_.Status + $(if ($_.Recommended) { ' <- recommended' })
        }
    } | Format-Table -AutoSize -Wrap | Out-String -Width 160 | Write-Host -NoNewline
    if (!($Rows | Where-Object Fits)) {
        Write-Host 'No coding model here fits this PC. Each needs more GPU memory than Windows gives the GPU now.'
        Write-Host 'On RTX Spark, that share can be changed in the NVIDIA Control Panel; Windows then has less memory for everything else.'
    }
    Write-Host '* Measured on a 128 GB Surface. First word: the wait before a reply to a new 32K-token prompt.'
    Write-Host '  Coding: small bug fixes that passed their tests, OpenCode and Copilot together. Other Surface sizes will differ.'
}

# ---- Install

# A marker written after unpacking means complete. Without one (an older install), check the version or the file size.
function Get-RuntimeMarker($Runtime) { return Join-Path (Join-Path $root $Runtime.folder) ".$(Split-Path $Runtime.url -Leaf).ok" }
function Test-Runtime($Runtime) {
    $exe = Join-Path (Join-Path $root $Runtime.folder) $Runtime.exe
    if (!(Test-Path -LiteralPath $exe)) { return $false }
    if (Test-Path -LiteralPath (Get-RuntimeMarker $Runtime)) { return $true }
    if ($Runtime.check -isnot [string]) { return (Get-Item -LiteralPath $exe).Length -eq $Runtime.check }
    if (!$Runtime.check) { return $false }
    $ErrorActionPreference = 'Continue'  # these programs print their version to stderr
    return "$(& $exe --version 2>&1)" -match [regex]::Escape($Runtime.check)
}
# Starting an engine needs only that engine. Setting up a choice also gets the agents and the Python the benchmark uses.
function Get-NeededRuntime($Entry, [bool]$Everything) {
    $kinds = @('engine')
    if ($Entry.engine -eq 'Basalt') { $kinds += 'Basalt', 'uv' }
    if ($Entry.files | Where-Object { !(Find-ModelFile $_) }) { $kinds += 'uv' }
    if ($Everything) { $kinds += 'uv', 'agent' }
    return $catalog.runtimes | Where-Object { $_.for -in $kinds }
}
function Assert-Arm64([string]$Path) {
    $stream = [IO.File]::OpenRead($Path); $reader = New-Object IO.BinaryReader $stream
    try { $stream.Position = 0x3c; $stream.Position = $reader.ReadInt32() + 4; $machine = $reader.ReadUInt16() } finally { $reader.Dispose() }
    if ($machine -ne 0xAA64) { throw "$Path is not a native ARM64 program, so it would run slowly under emulation. Nothing was started." }
}
function Install-Runtime($Runtime) {
    $folder = New-Item -ItemType Directory -Force (Join-Path $root $Runtime.folder)
    $zip = Join-Path (New-Item -ItemType Directory -Force (Join-Path $root 'downloads')).FullName (Split-Path $Runtime.url -Leaf)
    if (!(Test-Path -LiteralPath $zip) -or (Get-Sha256 $zip) -ne $Runtime.sha256) {
        Write-Host "Downloading $($Runtime.id) $($Runtime.version) ..."
        curl.exe --fail --location --retry 3 --progress-bar $Runtime.url -o $zip
        if ($LASTEXITCODE) { throw "Could not download $($Runtime.id). Check the internet connection and run this again." }
        if ((Get-Sha256 $zip) -ne $Runtime.sha256) { Remove-Item -LiteralPath $zip; throw "The $($Runtime.id) download is damaged and was deleted. Run this again." }
    }
    $strip = @()
    if ($Runtime.for -eq 'Basalt') {
        # Its zip has everything in one folder named after the version. Unpack without that folder, in place of any older version.
        $strip = '--strip-components', '1'
        if (Get-ChildItem -LiteralPath $folder.FullName -Force) {
            Write-Host "Replacing the Basalt in $($folder.FullName) with version $($Runtime.version). Models stay as they are."
            $null = Stop-Engine
            try { Get-ChildItem -LiteralPath $folder.FullName -Force | Remove-Item -Recurse -Force } catch { throw "Could not remove the older Basalt. Close anything using $($folder.FullName) and run this again." }
        }
    }
    tar.exe -xf $zip -C $folder.FullName @strip
    if ($LASTEXITCODE) { throw "Could not unpack $($Runtime.id). Close anything using $($folder.FullName) and run this again." }
    Assert-Arm64 (Join-Path $folder.FullName $Runtime.exe)
    New-Item -ItemType File -Force (Get-RuntimeMarker $Runtime) | Out-Null
    Remove-Item -LiteralPath $zip
}
# Python, its packages and the Hugging Face downloader all stay inside this folder.
function Set-UvEnvironment {
    $env:UV_CACHE_DIR = Join-Path $tools 'uv-cache'
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $tools 'python'
    $env:UV_PYTHON_PREFERENCE = 'only-managed'
    $env:UV_PYTHON = 'cpython-3.13-windows-aarch64'
    $env:HF_HOME = Join-Path $tools 'hf'
    $env:HF_HUB_DISABLE_IMPLICIT_TOKEN = '1'
}
function Get-Python {
    return (Get-ChildItem (Join-Path $tools 'python') -Filter python.exe -Recurse -ErrorAction SilentlyContinue | Where-Object FullName -notmatch '\\Lib\\' | Select-Object -First 1).FullName
}
function Test-VCRuntime {
    return !(@('vcruntime140.dll', 'msvcp140.dll') | Where-Object { !(Test-Path (Join-Path $env:SystemRoot "System32\$_")) })
}
function Install-VCRuntime {
    Write-Host 'Installing the Microsoft Visual C++ runtime. Windows will ask for permission.'
    $file = Join-Path $env:TEMP 'vc_redist.arm64.exe'
    curl.exe --fail --location --retry 3 --silent --show-error https://aka.ms/vc14/vc_redist.arm64.exe -o $file
    if ($LASTEXITCODE) { throw 'Could not download the Visual C++ runtime from Microsoft. Run this again.' }
    $signature = Get-AuthenticodeSignature -LiteralPath $file
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'The Visual C++ runtime download is not signed by Microsoft, so it was not run.' }
    $process = Start-Process $file -ArgumentList '/install', '/passive', '/norestart' -Verb RunAs -Wait -PassThru
    if (!(Test-VCRuntime)) { throw "The Visual C++ runtime did not install (code $($process.ExitCode)). Install it from https://aka.ms/vc14/vc_redist.arm64.exe and run this again." }
}
function Install-ModelFile($File) {
    $directory = (New-Item -ItemType Directory -Force (Get-ModelDirectory)).FullName
    $name = Split-Path $File.path -Leaf
    $part = Join-Path $directory "$name.part"
    Write-Host "Downloading $name ($([math]::Round($File.bytes / 1GB, 1)) GB). If it stops, run this again and it continues."
    & $uv run --no-project --with huggingface_hub==2.8.0 --with hf-xet==1.8.2 "$root\download.py" $File.repo $File.revision $File.path $File.bytes $part
    if ($LASTEXITCODE) { throw "The download of $name stopped. Run this again to continue." }
    if (!(Test-ModelFile $part $File)) { Remove-Item -LiteralPath $part; throw "$name is damaged and was deleted. Run this again to download it." }
    Move-Item -LiteralPath $part -Destination (Join-Path $directory $name)
}
function Install-Choice($Entry, $PC, [bool]$Everything = $true) {
    Assert-Supported $PC
    $size = Get-FittingContext $Entry $PC.GpuGB
    $needed = @(Get-NeededRuntime $Entry $Everything)
    $runtimes = @($needed | Where-Object { !(Test-Runtime $_) })
    $files = @($Entry.files | Where-Object { !(Find-ModelFile $_) })
    $vcMissing = !(Test-VCRuntime)
    if ($runtimes -or $files -or $vcMissing) {
        Write-Host "`nTo set up $($Entry.model) on $($Entry.engine), this will download:"
        foreach ($file in $files) { Write-Host ('  {0,7:N1} GB  {1} (license: {2})' -f ($file.bytes / 1GB), (Split-Path $file.path -Leaf), $Entry.license) }
        foreach ($runtime in $runtimes) { Write-Host ('  {0,7:N1} GB  {1} {2} (license: {3})' -f ($runtime.bytes / 1GB), $runtime.id, $runtime.version, $runtime.license) }
        if ('uv' -in $needed.id -and !(Get-Python)) { Write-Host '      0.1 GB  Python and the packages Basalt pins' }
        if ($vcMissing) { Write-Host '      0.0 GB  Microsoft Visual C++ runtime (Windows will ask for permission)' }
        $folder = Get-ModelDirectory
        $started = ($files | ForEach-Object { Get-Item -LiteralPath (Join-Path $folder "$(Split-Path $_.path -Leaf).part") -ErrorAction SilentlyContinue } | Measure-Object Length -Sum).Sum
        $needModels = (($files | Measure-Object bytes -Sum).Sum - $started) / 1GB
        $needTools = if ($runtimes) { 3 * ($runtimes | Measure-Object bytes -Sum).Sum / 1GB + 1 } else { 0 }
        $toolsFree = if ($PC.FreeGB -lt (Get-FreeGB $folder)) { $PC.FreeGB } else { Get-FreeGB $root }
        Write-Host "Models go to $folder ($($PC.FreeGB) GB free$(if ($started) { ", {0:N1} GB already downloaded" -f ($started / 1GB) })). Tools go to $root ($toolsFree GB free)."
        if ($folder.Substring(0, 1) -eq $root.Substring(0, 1)) { $needModels += $needTools; $needTools = 0 }
        if ($needModels + 2 -gt $PC.FreeGB) { throw ('This needs {0:N0} GB but only {1:N0} GB is free. Free some space, or choose another drive with -ModelDirectory D:\Models.' -f ($needModels + 2), $PC.FreeGB) }
        if ($needTools -gt $toolsFree) { throw ('The tools need {0:N0} GB but only {1:N0} GB is free on {2}' -f $needTools, $toolsFree, $root.Substring(0, 2)) }
        if ($size.GB -gt $PC.GpuGB) { Write-Host "WARNING: this model needs $($size.GB) GB of GPU memory and this PC gives the GPU $($PC.GpuGB) GB, so it will probably not start." }
        if (!$Yes -and (Read-Answer 'Download now? [y/N]') -notmatch '^y') { Write-Host 'Nothing was downloaded.'; return $false }
        foreach ($runtime in $runtimes) { Install-Runtime $runtime }
        if ($vcMissing) { Install-VCRuntime }
    }
    if ('uv' -in $needed.id) { Set-UvEnvironment }
    if ('uv' -in $needed.id -and !(Get-Python)) {
        Write-Host 'Installing Python ...'
        & $uv python install $env:UV_PYTHON --no-bin --no-registry
        if ($LASTEXITCODE) { throw 'Could not install Python. Check the internet connection and run this again.' }
    }
    if ($Entry.engine -eq 'Basalt' -and !(Test-Path -LiteralPath "$basaltHome\.venv\.ready")) {
        & $uv sync --frozen --directory $basaltHome
        if ($LASTEXITCODE) { throw 'Could not install the packages Basalt needs. Check the internet connection and run this again.' }
        New-Item -ItemType File -Force "$basaltHome\.venv\.ready" | Out-Null
    }
    foreach ($file in $files) { Install-ModelFile $file }
    foreach ($file in $Entry.files) {
        if (!$Everything) { break }
        $path = Find-ModelFile $file
        if (!(Test-ModelFile $path $file)) { throw "$path is damaged: its SHA-256 is wrong. Delete it and run this again." }
    }
    Write-Host "$($Entry.model) on $($Entry.engine) is ready."
    return $true
}

# ---- Engines

function Test-Listening([int]$Port) { [bool](Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) }

# Every model that answers. Asking the servers also finds an engine started from another window or folder.
function Get-Running {
    foreach ($port in $ports.Values) {
        if (!(Test-Listening $port)) { continue }
        try {
            $health = Invoke-RestMethod "http://127.0.0.1:$port/health" -TimeoutSec 5
            if ($health.status -ne 'ok' -and !$health.loaded) { continue }
            $id = @((Invoke-RestMethod "http://127.0.0.1:$port/v1/models" -TimeoutSec 5).data)[0].id
            $context = [int](Invoke-RestMethod "http://127.0.0.1:$port/props" -TimeoutSec 5).default_generation_settings.n_ctx
        } catch { continue }
        $entry = $catalog.choices | Where-Object alias -eq $id
        if ($entry -and $context) { [pscustomobject]@{ Entry = $entry; Context = $context; Url = "http://127.0.0.1:$port" } }
    }
}
function Find-Running($Entry, [int]$Context) {
    return Get-Running | Where-Object { $_.Entry.id -eq $Entry.id -and $_.Context -eq $Context * 1024 } | Select-Object -First 1
}
# True while this folder's engine is loading, or too busy to answer, with the same model and context.
function Test-SameEngine($Entry, [int]$Context) {
    return [bool](Get-EngineProcess | Where-Object { "$($_.CommandLine) " -match "--alias $([regex]::Escape($Entry.alias)) " -and "$($_.CommandLine) " -match "--(ctx-size|max-context) $($Context * 1024) " })
}
# Only processes from this folder (or the older runtime named in storage.json). Basalt is a tree: basalt, python, engine.
function Get-EngineProcess {
    $original = (Get-Storage).OriginalRuntime
    @(Get-CimInstance Win32_Process | Where-Object {
        $_.ExecutablePath -and ($_.ExecutablePath -eq $original -or $_.ExecutablePath -like "$root\cuda\llama-server.exe" -or
            $_.ExecutablePath -like "$root\basalt\*" -or ($_.ExecutablePath -like "$tools\python\*" -and $_.CommandLine -match 'serve\.server'))
    })
}
function Stop-Engine {
    $processes = Get-EngineProcess
    if (!$processes) { return $false }
    Write-Host 'Stopping the current model and freeing GPU memory.'
    $processes | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-EngineProcess) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
    if (Get-EngineProcess) { throw 'The current model did not stop. Close its window and try again.' }
    Start-Sleep 2
    return $true
}
function Resolve-Context($Entry, $PC) {
    $context = if ($ContextK) { $ContextK } else { (Get-FittingContext $Entry $PC.GpuGB).K }
    $allowed = @($Entry.gpuGB.PSObject.Properties.Name)
    $fitting = @(Get-Contexts $Entry $PC.GpuGB)
    if ($PickContext -and $fitting.Count -gt 1) {
        do {
            $answer = Read-Answer "Context in K tokens ($($fitting -join ', ')). Press Enter for $context"
            if ($answer -and $answer -notin $fitting) { Write-Host "Choose one of: $($fitting -join ', ')." }
        } while ($answer -and $answer -notin $fitting)
        if ($answer) { $context = [int]$answer }
    }
    if ("$context" -notin $allowed) { throw "$($Entry.model) on $($Entry.engine) was measured at $($allowed -join ', ')K context. Choose one of those." }
    return $context
}
# Runs the engine in this window until Ctrl+C.
function Start-Engine($Entry, $PC) {
    $context = Resolve-Context $Entry $PC
    $running = Find-Running $Entry $context
    if ($running) { Write-Host "$($Entry.model) is already running at $($running.Url)"; return }
    if (Test-SameEngine $Entry $context) { Write-Host "$($Entry.model) is already loading in another window."; return }
    $null = Stop-Engine
    $port = $ports[$Entry.engine]
    if (Test-Listening $port) {
        $owner = (Get-Process -Id (Get-NetTCPConnection -State Listen -LocalPort $port)[0].OwningProcess -ErrorAction SilentlyContinue).Path
        throw "Port $port is already in use by $owner. Close that program and try again."
    }
    $need = $Entry.gpuGB."$context"
    $free = (Get-ThisPC).GpuFreeGB
    # The measured figures include about 2 GB used by Windows itself.
    if ($need - 2 -gt $free) { throw "This needs about $need GB of GPU memory and $free GB is free. Close other AI apps, games or models and try again." }

    $files = @($Entry.files | ForEach-Object { Find-ModelFile $_ })
    New-Item -ItemType Directory -Force $logs | Out-Null
    $log = Join-Path $logs "$($Entry.engine).log"
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    $env:PATH = "$root\cuda;$env:PATH"
    $endpoint = & "$root\Get-InferenceEndpoint.ps1" -Engine $Entry.engine
    $shared = $endpoint.BindAddress -ne '127.0.0.1'
    $split = $shared -and $Entry.engine -eq 'Basalt' -and !$endpoint.OpenPage
    $page = if ($split) { $basaltPagePort } else { $port }
    $lines = @("Loading $($Entry.model) with $($context)K context. This takes up to a minute.", "Chat in a browser: http://127.0.0.1:$page/")
    if (!$shared) { $lines += 'Only this PC can use it. For your home network, see the README.' }
    if ($Entry.engine -eq 'Basalt') {
        Assert-Arm64 "$basaltHome\bin\basalt.exe"
        # Basalt's page can read its logs, change its settings and unload the model without a password, so the network gets the model API only,
        # unless the owner chose otherwise with Enable-LanFirewall.ps1 -OpenBasaltPage.
        $access = @('--host', $endpoint.BindAddress)
        if ($split) { $access += '--web-host', '127.0.0.1', '--web-port', "$basaltPagePort" }
        if ($endpoint.OpenPage) {
            $lines += $endpoint.Addresses | ForEach-Object { "Chat from your network: http://${_}:$port/" }
            $lines += 'WARNING: anyone on this network can read recent chats and change settings. There is no password.'
        } else { $lines += $endpoint.Addresses | ForEach-Object { "Model API from your network: http://${_}:$port/v1" } }
        $lines + 'Keep this window open. Press Ctrl+C to stop the model.' | Write-Host
        $env:PYTHONUNBUFFERED = '1'
        $ErrorActionPreference = 'Continue'  # it logs to stderr, which Windows PowerShell would treat as failure
        & "$basaltHome\bin\basalt.exe" serve --model $files[0] --alias $Entry.alias --gpu 0 --kv int8 --max-context ($context * 1024) --max-running 1 `
            --request-lines @access --port $port 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $log
    } else {
        Assert-Arm64 $endpoint.Program
        $lines += $endpoint.Addresses | ForEach-Object { "Chat from your network: http://${_}:$port/" }
        $lines + 'Keep this window open. Press Ctrl+C to stop the model.' | Write-Host
        $arguments = @($Entry.args | ForEach-Object { if ($_ -match '^\{(\d+)\}$') { $files[[int]$Matches[1]] } else { $_ } })
        & $endpoint.Program --offline --model $files[0] --alias $Entry.alias --host $endpoint.BindAddress --port $port --webui --no-webui-mcp-proxy --jinja `
            --ctx-size ($context * 1024) --parallel 1 --flash-attn on --n-gpu-layers 999 @arguments --log-file $log
    }
    if ($LASTEXITCODE) { throw "The engine stopped with code $LASTEXITCODE. Its messages are above and in $log" }
}
# Starts the engine in its own window and waits until it answers.
function Start-EngineWindow($Entry, $PC) {
    $context = Resolve-Context $Entry $PC
    $running = Find-Running $Entry $context
    if ($running) { return $running }
    $loading = Test-SameEngine $Entry $context
    if (!$loading) {
        Write-Host "Starting $($Entry.model) on $($Entry.engine) in a new window ..."
        $window = Start-Process powershell.exe -PassThru -WindowStyle Minimized -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$root\LocalCoding.ps1`" start $($Entry.id) -ContextK $context -Yes"
    }
    $deadline = (Get-Date).AddMinutes(10)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep 2
        $running = Find-Running $Entry $context
        if ($running) { return $running }
        if ($(if ($loading) { !(Test-SameEngine $Entry $context) } else { $window.HasExited })) { throw "The engine did not start. Run this to see why: LocalCoding.cmd start $($Entry.id)" }
    }
    throw "The engine was still loading after 10 minutes. See $logs"
}
# One tool call through the server: an agent can't edit files without this.
function Test-ToolCall($Running) {
    $body = @{
        model = $Running.Entry.alias; max_tokens = 2048; stream = $false
        messages = @(@{ role = 'user'; content = 'Call the save_marker tool once with marker set to SURFACE-417.' })
        tools = @(@{ type = 'function'; 'function' = @{ name = 'save_marker'; description = 'Save a marker.'
            parameters = @{ type = 'object'; properties = @{ marker = @{ type = 'string' } }; required = @('marker') } } })
    } | ConvertTo-Json -Depth 10 -Compress
    # Sampling can answer in text instead, so allow one retry.
    foreach ($attempt in 1, 2) {
        $reply = Invoke-RestMethod "$($Running.Url)/v1/chat/completions" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 300
        $call = @($reply.choices[0].message.tool_calls)[0]
        if ($call.function.name -ceq 'save_marker' -and "$($call.function.arguments)" -match 'SURFACE-417') {
            Write-Host "PASS: $($Running.Entry.alias) at $($Running.Url), $($Running.Context) tokens of context, tool calls work."
            return
        }
    }
    throw 'The model answered but did not make the tool call that agents need. Run the check again; if it keeps failing, restart the model.'
}

# ---- Agents. Settings apply to the launched program only; your own OpenCode and Copilot files are not touched.

function Set-AgentEnvironment($Running) {
    $entry = $Running.Entry
    $output = [math]::Min([int]$entry.output, [int]($Running.Context / 4))
    $env:OPENCODE_CONFIG_CONTENT = @{
        model = "surface/$($entry.alias)"; small_model = "surface/$($entry.alias)"; autoupdate = $false; share = 'disabled'; enabled_providers = @('surface')
        provider = @{ surface = @{ npm = '@ai-sdk/openai-compatible'; name = 'This Surface'; options = @{ baseURL = "$($Running.Url)/v1"; apiKey = 'local' }
            models = @{ $entry.alias = @{ name = "$($entry.model) ($($entry.engine))"; tool_call = $true; limit = @{ context = $Running.Context; output = $output } } } } }
        permission = @{ edit = 'allow'; bash = 'ask'; webfetch = 'deny'; websearch = 'deny'; external_directory = 'deny' }
    } | ConvertTo-Json -Depth 10 -Compress
    $env:OPENCODE_DISABLE_MODELS_FETCH = $env:OPENCODE_DISABLE_AUTOUPDATE = $env:OPENCODE_DISABLE_LSP_DOWNLOAD = '1'
    $env:COPILOT_HOME = Join-Path $root 'copilot-home'
    $env:COPILOT_CACHE_HOME = Join-Path $root 'copilot-home\cache'
    $env:COPILOT_OFFLINE = 'true'
    $env:COPILOT_PROVIDER_BASE_URL = "$($Running.Url)/v1"
    $env:COPILOT_MODEL = $entry.alias
    $env:COPILOT_PROVIDER_MAX_PROMPT_TOKENS = "$($Running.Context - $output - 2048)"
    $env:COPILOT_PROVIDER_MAX_OUTPUT_TOKENS = "$output"
}
function Start-Agent($Running) {
    $name = $Agent
    if (!$name) { $name = if ((Read-Answer 'Which agent? [1] OpenCode  [2] GitHub Copilot CLI. Press Enter for 1') -eq '2') { 'Copilot' } else { 'OpenCode' } }
    $folder = $Project
    if (!$folder) { $folder = (Read-Answer 'Project folder to work in (drag it here, then press Enter)').Trim('" ') }
    if (!$folder -or !(Test-Path -LiteralPath $folder -PathType Container)) { throw "Folder not found: $folder" }
    $program = $catalog.runtimes | Where-Object { $_.for -eq 'agent' -and $_.id -match $name }
    if (!(Test-Runtime $program)) { Install-Runtime $program }
    Set-AgentEnvironment $Running
    Push-Location -LiteralPath $folder
    try {
        # With -Prompt the agent runs once and may edit files in the project, but not run commands.
        if ($name -eq 'Copilot') {
            $options = if ($Prompt) { '-p', $Prompt, '--allow-tool', 'write', '--deny-tool', 'shell', '--no-ask-user' }
            & "$root\copilot\copilot.exe" --no-auto-update @options
        } elseif ($Prompt) { & "$root\opencode\opencode.exe" run --pure --model $env:COPILOT_MODEL.Insert(0, 'surface/') $Prompt }
        else { & "$root\opencode\opencode.exe" --pure }
        if ($LASTEXITCODE) { throw "$name ended with code $LASTEXITCODE." }
    } finally { Pop-Location }
}

# ---- Benchmark

function Start-Benchmark($Running) {
    $python = Get-Python
    if (!$python) { throw "Run LocalCoding.cmd install $($Running.Entry.id) first; the benchmark needs the Python it installs." }
    if ($CodingTasks) { Start-CodingTasks $Running $python; return }
    $lines = if ($Long) { 5946 } else { 1778 }
    $needed = if ($Long) { 128 } else { 64 }
    if ($Running.Context -lt $needed * 1024) { throw "This benchmark needs $($needed)K of context and the running model has $($Running.Context / 1024)K. Start it again with -ContextK $needed." }
    Write-Host "Timing one new $(if ($Long) { '112' } else { '32' })K-token prompt. This takes a few minutes at most."
    & $python "$root\benchmark_cold.py" $Running.Entry.alias "$($Running.Url)" --lines $lines --choice $Running.Entry.id
    if ($LASTEXITCODE) { throw 'The benchmark did not get a valid result. The reason is above.' }
}
function Start-CodingTasks($Running, [string]$python) {
    Write-Host "`nThe coding tasks let the model edit small JavaScript files in a temporary folder, then RUN that JavaScript to test it."
    if (!$Yes -and (Read-Answer 'Run code written by the model on this PC? [y/N]') -notmatch '^y') { return }
    Set-AgentEnvironment $Running
    $names = if ($Agent) { @($Agent) } else { 'OpenCode', 'Copilot' }
    foreach ($name in $names) {
        $options = @(if ($Tasks) { '--tasks'; $Tasks -split ',' })
        & $python "$root\compare.py" $Running.Entry.alias --agent $name @options
        if ($LASTEXITCODE) { throw "The coding tasks could not run with $name. The reason is above." }
    }
}

# ---- Menu and commands

function Get-Entry([string]$Id) {
    if ($Id -in 'basalt-flash', 'llama-flash') { throw "Flash Next is no longer offered here, so use basalt-qwen4 or basalt-glimmer instead; files you already downloaded are still in $(Get-ModelDirectory)." }
    $entry = $catalog.choices | Where-Object id -eq $Id
    if (!$entry) { throw "Choose one of: $($catalog.choices.id -join ', ')" }
    return $entry
}
# The model to act on: the one asked for, installed and started if needed, or whatever is running.
function Get-Server([string]$Id) {
    if (!$Id) {
        $running = @(Get-Running)
        if ($running.Count -gt 1) {
            $running | ForEach-Object { $i = 0 } { $i++; Write-Host "  [$i] $($_.Entry.model) on $($_.Entry.engine)" }
            $pick = Read-Answer 'More than one model is running. Which one?'
            if ($pick -notmatch "^[1-$($running.Count)]$") { throw 'Choose one of the numbers, or add the id to the command.' }
            return $running[[int]$pick - 1]
        }
        if (!$running) { throw 'No model is running. Start one from the menu, or add its id, for example: LocalCoding.cmd code basalt-qwen4' }
        return $running[0]
    }
    $entry = Get-Entry $Id
    $pc = Get-ThisPC
    if (!(Install-Choice $entry $pc)) { exit 0 }
    return Start-EngineWindow $entry $pc
}
function Show-Menu {
    $script:PickContext = $true
    while ($true) {
        $pc = Get-ThisPC
        $rows = @(Get-Rows $pc)
        Show-Table $pc $rows
        $running = Get-Running
        Write-Host "`n[1-$($rows.Count)] set up and start a model   $(if ($running) { '[C] code with it   ' })[B] benchmark   [S] stop the model   [Q] quit"
        $answer = Read-Answer 'Your choice'
        if ($answer -eq 'q' -or (!$answer -and [Console]::IsInputRedirected)) { return }
        try {
            if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $rows.Count) {
                Assert-Supported $pc
                $entry = Get-Entry $rows[[int]$answer - 1].Id
                if (Install-Choice $entry $pc) {
                    $server = Start-EngineWindow $entry $pc
                    Test-ToolCall $server
                    if ((Read-Answer 'Start coding now? [Y/n]') -notmatch '^n') { Start-Agent $server }
                }
            }
            elseif ($answer -eq 'c') { Start-Agent (Get-Server '') }
            elseif ($answer -eq 'b') {
                $server = Get-Server ''
                Start-Benchmark $server
                if ((Read-Answer 'Also run the 3 coding tasks with both agents? This can take 20 minutes. [y/N]') -match '^y') { Start-CodingTasks $server (Get-Python) }
            }
            elseif ($answer -eq 's') { if (!(Stop-Engine)) { Write-Host 'No model from this folder is running.' } }
        } catch { Write-Host "`n$($_.Exception.Message)" -ForegroundColor Yellow }
    }
}

try {
    if ($ModelDirectory) {
        $folder = [IO.Path]::GetFullPath($ModelDirectory)
        $null = Get-FreeGB $folder
        $storage = Get-Storage
        $storage | Add-Member ModelDirectory $folder -Force
        $storage | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'storage.json') -Encoding UTF8
    }
    switch ($Action) {
        'menu' { Show-Menu }
        'list' {
            $pc = Get-ThisPC; $rows = @(Get-Rows $pc)
            if ($Json) { ConvertTo-Json $rows } else { Show-Table $pc $rows; Write-Host "`nIds: $($rows.Id -join ', ')" }
        }
        'install' { $null = Install-Choice (Get-Entry $Choice) (Get-ThisPC) }
        'start' {
            $entry = Get-Entry $Choice; $pc = Get-ThisPC
            if (Install-Choice $entry $pc $false) {
                if ($Background) { $running = Start-EngineWindow $entry $pc; Write-Host "$($entry.model) is ready at $($running.Url)" } else { Start-Engine $entry $pc }
            }
        }
        'check' { Test-ToolCall (Get-Server $Choice) }
        'code' { Start-Agent (Get-Server $Choice) }
        'benchmark' { Start-Benchmark (Get-Server $Choice) }
        'stop' { if (!(Stop-Engine)) { Write-Host 'No model from this folder is running.' } }
    }
} catch {
    Write-Host "`n$($_.Exception.Message)" -ForegroundColor Yellow
    exit 1
}
