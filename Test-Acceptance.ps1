# Maintainer check: drives LocalCoding.cmd the way a new user would and prints PASS / FAIL / NOT TESTED per gate.
# Gates 5, 6, 7 and 8 load models. Stop any other GPU model first; this script never stops one it did not start.
#   pwsh -File .\Test-Acceptance.ps1 -Gate 1,2,4
# The work folder has a space on purpose, and is outside %TEMP% because Windows can clean that during a long run.
param(
    [string]$Gate = '1,2,3,4,5,6,7,8,9,10',
    [string]$Work = "$env:LOCALAPPDATA\localcoding acceptance",
    [string]$Models = "$env:USERPROFILE\LocalModels\localcoding",
    [string]$Choice = 'basalt-qwen4,basalt-qwen4-small,basalt-glimmer,llama-qwen4',
    [string]$Agent = 'OpenCode,Copilot',
    [string]$Tasks = 'nested-ranges,nested-ranges,async-cache,inventory-ledger',
    [string]$Only = '.',  # a pattern for check names, such as '^5[ab]'
    [switch]$Fresh
)
$ErrorActionPreference = 'Stop'
$gates = [int[]]($Gate -split '[, ]+')
$evidence = Join-Path $PSScriptRoot 'comparison\acceptance'
$resultsFile = Join-Path $evidence 'results.json'
New-Item -ItemType Directory -Force $evidence, $Work | Out-Null
$clone = Join-Path $Work 'clone'
$profileDir = Join-Path $Work 'profile'
$emptyModels = Join-Path $profileDir 'LocalModels\localcoding'
$results = [ordered]@{}
if (Test-Path $resultsFile) {
    (Get-Content $resultsFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $results[$_.Name] = $_.Value }
}

function Save-Check([string]$Name, [string]$Status, [string]$Detail, [string]$Evidence) {
    $results[$Name] = [pscustomobject]@{ Status = $Status; Detail = $Detail; Evidence = $Evidence; Time = (Get-Date -Format s) }
    $results | ConvertTo-Json -Depth 4 | Set-Content $resultsFile -Encoding utf8
    Write-Host ('{0,-10} {1}: {2}' -f $Status, $Name, $Detail)
}
function Check([string]$Name, [scriptblock]$Test) {
    if ($Name -notmatch $Only) { return }
    $log = Join-Path $evidence (($Name -replace '[^\w.-]+', '_') + '.log')
    try { $detail = & $Test $log; Save-Check $Name 'PASS' "$($detail | Select-Object -Last 1)" $log }
    catch { Save-Check $Name 'FAIL' $_.Exception.Message $log }
}
function Assert($Condition, [string]$Message) { if (!$Condition) { throw $Message } }

# Runs a command in a child with only the PATH Windows ships with, and a new, empty user profile.
function Invoke-Clean([string]$CommandLine, [string]$Log, [hashtable]$Set = @{}, [int]$TimeoutSec = 600, [string]$InputText = '', [string]$Directory = $clone) {
    $info = [Diagnostics.ProcessStartInfo]::new("$env:SystemRoot\System32\cmd.exe", "/d /s /c `"$CommandLine`"")
    $info.WorkingDirectory = $Directory
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $info.RedirectStandardOutput = $info.RedirectStandardError = $true
    $info.Environment.Clear()
    foreach ($name in 'SystemRoot', 'SystemDrive', 'ComSpec', 'PATHEXT', 'OS', 'PROCESSOR_ARCHITECTURE', 'NUMBER_OF_PROCESSORS',
        'ProgramData', 'ProgramFiles', 'ProgramFiles(x86)', 'CommonProgramFiles', 'PUBLIC', 'USERNAME', 'USERDOMAIN', 'COMPUTERNAME', 'windir', 'ALLUSERSPROFILE') {
        $value = [Environment]::GetEnvironmentVariable($name)
        if ($value) { $info.Environment[$name] = $value }
    }
    $info.Environment['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot;$env:SystemRoot\System32\Wbem;$env:SystemRoot\System32\WindowsPowerShell\v1.0"
    $info.Environment['USERPROFILE'] = $profileDir
    $info.Environment['HOMEDRIVE'] = $profileDir.Substring(0, 2)
    $info.Environment['HOMEPATH'] = $profileDir.Substring(2)
    $info.Environment['APPDATA'] = Join-Path $profileDir 'AppData\Roaming'
    $info.Environment['LOCALAPPDATA'] = Join-Path $profileDir 'AppData\Local'
    $info.Environment['TEMP'] = $info.Environment['TMP'] = Join-Path $profileDir 'AppData\Local\Temp'
    New-Item -ItemType Directory -Force $info.Environment['TEMP'], $info.Environment['APPDATA'] | Out-Null
    foreach ($key in $Set.Keys) { $info.Environment[$key] = $Set[$key] }
    $process = [Diagnostics.Process]::Start($info)
    $out = $process.StandardOutput.ReadToEndAsync(); $err = $process.StandardError.ReadToEndAsync()
    if ($InputText) { $process.StandardInput.WriteLine($InputText) }
    $process.StandardInput.Close()
    $finished = $process.WaitForExit($TimeoutSec * 1000)
    if (!$finished) { & taskkill.exe /T /F /PID $process.Id | Out-Null }
    # An engine window started by the command can keep the pipes open, so don't wait for end of file forever.
    [Threading.Tasks.Task]::WaitAll(@($out, $err), 5000) | Out-Null
    $text = "$(if ($out.IsCompleted) { $out.Result })`n$(if ($err.IsCompleted) { $err.Result })"
    "> $CommandLine`n$text`nexit $(if ($finished) { $process.ExitCode } else { 'timeout' })" | Add-Content $Log -Encoding utf8
    [pscustomobject]@{ Code = $(if ($finished) { $process.ExitCode } else { -1 }); Text = $text }
}
function Get-Machine([int]$Memory, [int]$Gpu) {
    @{ LOCALCODING_TEST_PC = (@{ MemoryGB = $Memory; GpuGB = $Gpu; Gpu = 'NVIDIA RTX Spark N1X' } | ConvertTo-Json -Compress) }
}
function Get-EngineProcess([string]$Root = $clone) {
    Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -and $_.ExecutablePath -match ('^' + [regex]::Escape($Root) + '\\(cuda|basalt|tools\\python)\\') }
}
function Get-GpuUsed { [int]((nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)[0]) }
function Get-Catalog { Get-Content (Join-Path $clone 'catalog.json') -Raw | ConvertFrom-Json }
function Get-SystemState {
    $files = "$env:USERPROFILE\.config\opencode\opencode.json", "$env:USERPROFILE\.config\opencode\opencode.jsonc",
        "$env:USERPROFILE\.copilot\settings.json", "$env:USERPROFILE\.copilot\providers.json", "$env:USERPROFILE\.copilot\mcp-config.json" |
        ForEach-Object { "$_ $(if (Test-Path $_) { (Get-FileHash $_).Hash } else { 'absent' })" }
    [ordered]@{
        UserPath = [Environment]::GetEnvironmentVariable('PATH', 'User'); MachinePath = [Environment]::GetEnvironmentVariable('PATH', 'Machine')
        Firewall = (Get-NetFirewallRule | Sort-Object Name | ForEach-Object { "$($_.Name)|$($_.Enabled)|$($_.Action)" }) -join "`n"
        PageFile = (Get-CimInstance Win32_PageFileSetting | ForEach-Object { "$($_.Name) $($_.InitialSize) $($_.MaximumSize)" }) -join ';'
        AutoPageFile = (Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile
        GpuMemory = (nvidia-smi --query-gpu=memory.total --format=csv,noheader)[0]; AgentConfigs = $files -join "`n"
    } | ConvertTo-Json
}

if ($Fresh -and (Test-Path $Work)) { Remove-Item -LiteralPath $clone, $profileDir -Recurse -Force -ErrorAction SilentlyContinue }
if (!(Test-Path $clone)) {
    git clone --quiet --no-hardlinks $PSScriptRoot $clone
    if ($LASTEXITCODE) { throw 'git clone failed' }
} else { git -C $clone pull --quiet --ff-only; if ($LASTEXITCODE) { throw 'git pull failed' } }
$realModels = @{ LOCALCODING_MODELS = $Models }
$stateFile = Join-Path $evidence 'system-before.json'
if (!(Test-Path $stateFile) -or $Fresh) { Get-SystemState | Set-Content $stateFile -Encoding utf8 }

if (1 -in $gates) {
    Check '1 menu from a clean clone' {
        param($log)
        $run = Invoke-Clean 'LocalCoding.cmd' $log -InputText 'q'
        Assert ($run.Code -eq 0) "exit $($run.Code)"
        Assert ($run.Text -match 'Qwen4' -and $run.Text -match 'Muse Glimmer' -and $run.Text -notmatch 'Flash Next' -and $run.Text -match 'Basalt' -and $run.Text -match 'llama\.cpp') 'the table is missing a model or engine'
        'menu shown with only the PATH Windows ships with'
    }
    Check '1 a model taken off the menu' {
        param($log)
        $kept = Join-Path $emptyModels 'Qwen3.8-FN-UD-IQ3_XXS.basalt'; New-Item -ItemType Directory -Force $emptyModels | Out-Null; Set-Content $kept 'a downloaded model'
        foreach ($id in 'basalt-flash', 'llama-flash') { foreach ($action in 'install', 'start', 'code', 'benchmark') {
            $run = Invoke-Clean "LocalCoding.cmd $action $id -Yes" $log
            Assert ($run.Code -eq 1 -and $run.Text -match 'Flash Next is no longer offered' -and @($run.Text.Trim() -split "`n").Count -eq 1) "$action $id did not give one plain sentence: $($run.Text)"
        } }
        $null = Invoke-Clean 'LocalCoding.cmd list' $log
        Assert (Test-Path $kept) 'a downloaded model was deleted'; Remove-Item $kept
        'old ids give one sentence, and a downloaded file stays'
    }
    Check '1 one-line install' {
        param($log)
        $zip = Join-Path $Work 'main.zip'; $target = Join-Path $profileDir 'localcoding'
        git -C $clone archive --format=zip --prefix=surface-offline-coding-main/ -o $zip HEAD
        $command = 'powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -Raw ''' + (Join-Path $clone 'LocalCoding.ps1') + ''' | Invoke-Expression"'
        $run = Invoke-Clean $command $log -InputText 'q' -Directory $profileDir -Set @{ LOCALCODING_SOURCE = ([Uri]$zip).AbsoluteUri }
        Assert ($run.Code -eq 0 -and (Test-Path "$target\LocalCoding.cmd") -and $run.Text -match 'Qwen4') "exit $($run.Code)"
        "installed to $target and showed the menu"
    }
    Check '1 installs what the choice needs' {
        param($log)
        foreach ($id in 'basalt-qwen4', 'llama-qwen4') {
            $run = Invoke-Clean "LocalCoding.cmd install $id -Yes" $log -Set $realModels -TimeoutSec 3600
            Assert ($run.Code -eq 0) "install $id exited $($run.Code)"
        }
        foreach ($file in 'cuda\llama-server.exe', 'opencode\opencode.exe', 'copilot\copilot.exe') { Assert (Test-Path (Join-Path $clone $file)) "missing $file" }
        'engines, Python and both agents installed without git, gh, pwsh, python, uv, node or hf on PATH'
    }
    Check '1 replaces an older Basalt' {
        param($log)
        # The layout of the first releases of this repository: a folder and a marker named after the version.
        $folder = Join-Path $clone 'basalt'; $old = Join-Path $folder 'basalt-v0.0.1-windows-arm64'
        New-Item -ItemType Directory -Force "$old\bin", "$old\.venv" | Out-Null
        Copy-Item "$folder\bin\basalt.exe" "$old\bin"; Get-ChildItem $folder -Force -File -Filter '.basalt*.ok' | Rename-Item -NewName '.basalt-v0.0.1-windows-arm64.zip.ok'
        $python = (Get-ChildItem "$clone\tools\python" -Recurse -Filter python.exe | Where-Object FullName -notmatch '\\Lib\\').FullName
        $run = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log -Set $realModels -TimeoutSec 1200
        $found = @(Get-ChildItem $folder -Recurse -Force -Filter basalt.exe)
        Assert ($run.Code -eq 0 -and $run.Text -match 'Replacing the Basalt' -and $run.Text -notmatch 'Downloading .*\.basalt') "exit $($run.Code)"
        Assert ($found.Count -eq 1 -and !(Test-Path $old) -and (Test-Path "$folder\.venv\.ready")) "$($found.Count) engines left in $folder"
        Assert ("$python" -eq "$((Get-ChildItem "$clone\tools\python" -Recurse -Filter python.exe | Where-Object FullName -notmatch '\\Lib\\').FullName)") 'the Python that the firewall rule names has moved'
        'one engine left, models and Python untouched'
    }
}

if (2 -in $gates) {
    # GPU share assumed at the same 62.5% as the measured 128 GB machine; the real split on other sizes is not known.
    foreach ($size in @(24, 15), @(32, 20), @(48, 30), @(64, 40), @(128, 80)) {
        $memory, $gpu = $size
        Check "2 fit on $memory GB" {
            param($log)
            $run = Invoke-Clean 'LocalCoding.cmd list -Json' $log -Set (Get-Machine $memory $gpu)
            Assert ($run.Code -eq 0) "exit $($run.Code)"
            $rows = @(($run.Text.Substring($run.Text.IndexOf('[')) | ConvertFrom-Json))
            $recommended = @($rows | Where-Object Recommended)
            $catalogRows = (Get-Catalog).choices
            foreach ($row in $rows) {
                Assert ($row.Fits -eq ($row.GpuGB -le $gpu)) "$($row.Id) needs $($row.GpuGB) GB but Fits is $($row.Fits)"
                foreach ($p in ($catalogRows | Where-Object id -eq $row.Id).gpuGB.PSObject.Properties) {
                    Assert (([int]$p.Name -in $row.Contexts) -eq ([double]$p.Value -le $gpu)) "$($row.Id) at $($p.Name)K needs $($p.Value) GB but its contexts are $($row.Contexts -join ', ')"
                }
                Assert ($memory -eq 128 -or !$row.Fits -or $row.Status -match 'estimated') "$($row.Id) is not labelled estimated"
            }
            Assert (!($recommended | Where-Object { !$_.Fits })) 'recommended a model that does not fit'
            Assert ($recommended.Count -eq [int][bool]@($rows | Where-Object Fits).Count) 'expected exactly one recommendation when something fits'
            $table = Invoke-Clean 'LocalCoding.cmd list' $log -Set (Get-Machine $memory $gpu)
            if (!$recommended) { Assert ($table.Text -match 'No coding model here fits') 'the table does not say that nothing fits' }
            "recommended: $(if ($recommended) { $recommended[0].Id } else { 'none, and the table says so' }); fits: $(@($rows | Where-Object Fits).Id -join ', ')"
        }
    }
}

if (3 -in $gates) {
    $entry = (Get-Catalog).choices | Where-Object id -eq 'basalt-qwen4'
    $file = $entry.files[0]; $name = Split-Path $file.path -Leaf; $final = Join-Path $emptyModels $name
    Check '3 size shown before consent' {
        param($log)
        $run = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4' $log -InputText 'n'
        Assert ($run.Text -match '32\.0 GB' -and $run.Text -match 'free' -and $run.Text -match 'apache-2\.0') 'size, free space or license not shown'
        Assert (!(Test-Path $final)) 'downloaded without consent'
        Remove-Item (Join-Path $clone 'cuda') -Recurse -Force -ErrorAction SilentlyContinue
        $silent = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4' $log -TimeoutSec 60
        Assert ($silent.Text -match 'Nothing was downloaded' -and !(Test-Path (Join-Path $clone 'cuda'))) 'no answer was treated as consent'
        'shows size, free disk and license; answering n, or nothing at all, downloads nothing'
    }
    Check '3 interrupted download resumes' {
        param($log)
        $first = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log -TimeoutSec 90
        Assert ($first.Code -eq -1) 'the download finished before it could be interrupted'
        $partial = (Get-ChildItem $emptyModels -Recurse -File -Force | Measure-Object Length -Sum).Sum
        Assert ($partial -gt 100MB) "only $partial bytes before the interruption"
        $adapter = { (Get-NetAdapterStatistics | Measure-Object ReceivedBytes -Sum).Sum }
        $before = & $adapter
        $second = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log -TimeoutSec 7200
        $received = (& $adapter) - $before
        Assert ($second.Code -eq 0) "resume exited $($second.Code)"
        Assert ((Get-FileHash $final).Hash -eq $file.sha256) 'SHA-256 mismatch'
        Assert ($received -lt $file.bytes - $partial * .8) "the second run received $received bytes, so it started over"
        "interrupted at {0:N1} GB on disk; second run received {1:N1} of {2:N1} GB; SHA-256 matches" -f ($partial / 1GB), ($received / 1GB), ($file.bytes / 1GB)
    }
    Check '3 corrupted file rejected' {
        param($log)
        Assert (Test-Path $final) 'needs the downloaded pack'
        $stream = [IO.File]::Open($final, 'Open', 'ReadWrite'); $stream.Position = 1GB; $byte = $stream.ReadByte(); $stream.Position = 1GB; $stream.WriteByte($byte -bxor 255); $stream.Close()
        $run = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log
        Assert ($run.Code -ne 0 -and $run.Text -match 'damaged') "exit $($run.Code)"
        'one flipped byte is caught and named'
    }
    Remove-Item -LiteralPath $emptyModels -Recurse -Force -ErrorAction SilentlyContinue
    Check '3 pinned files' {
        param($log)
        $count = 0
        foreach ($item in (Get-Catalog).choices.files) {
            $url = "https://huggingface.co/$($item.repo)/resolve/$($item.revision)/$($item.path)"
            $head = curl.exe -sIL $url
            $size = [long](($head | Select-String '^(?:x-linked-size|content-length):\s*(\d+)').Matches | ForEach-Object { $_.Groups[1].Value } | Measure-Object -Maximum).Maximum
            $local = Join-Path $Models (Split-Path $item.path -Leaf)
            $hash = if (Test-Path $local) { (Get-FileHash $local).Hash -eq $item.sha256 } else { 'not on this disk' }
            "$($item.path) size=$size expected=$($item.bytes) hash=$hash" | Add-Content $log
            Assert ($size -eq $item.bytes) "$url reports $size bytes"
            Assert ($hash -ne $false) "$local fails its hash"
            $count++
        }
        "$count URLs have the pinned size; every copy on this disk matches its SHA-256"
    }
}

if (4 -in $gates) {
    Check '4 native ARM64 binaries' {
        param($log)
        $files = @(Get-ChildItem "$clone\cuda", "$clone\basalt", "$clone\opencode", "$clone\copilot", "$clone\tools" -Recurse -Include *.exe, *.dll, *.pyd -File)
        Assert ($files.Count -gt 20) 'engines are not installed; run gate 1 first'
        $wrong = foreach ($file in $files) {
            $stream = [IO.File]::OpenRead($file.FullName); $reader = [IO.BinaryReader]::new($stream)
            try { $stream.Position = 0x3c; $stream.Position = $reader.ReadInt32() + 4; $machine = $reader.ReadUInt16() } finally { $reader.Dispose() }
            '{0:X4} {1}' -f $machine, $file.FullName | Add-Content $log
            if ($machine -ne 0xAA64) { $file.FullName.Substring($clone.Length + 1) }
        }
        $engine = @($wrong | Where-Object { $_ -match '^(cuda|basalt\\[^\\]+\\bin)\\' -or $_ -match '(opencode|copilot|uv|python)\.exe$' })
        Assert (!$engine) "not ARM64: $($engine -join ', ')"
        "$($files.Count) binaries checked; every engine, Python and agent program is AA64$(if ($wrong) { "; $(@($wrong).Count) bundled helper files are not (see log)" })"
    }
}

if (5 -in $gates) {
    foreach ($id in $Choice -split ',') {
        $entry = (Get-Catalog).choices | Where-Object id -eq $id
        $url = "http://127.0.0.1:$(if ($entry.engine -eq 'Basalt') { 9932 } else { 9931 })"
        $engineLog = Join-Path $clone "logs\$($entry.engine).log"
        Check "5a $id server from scratch" {
            param($log)
            $null = Invoke-Clean 'LocalCoding.cmd stop' $log
            $run = Invoke-Clean "LocalCoding.cmd check $id -Yes" $log -Set $realModels -TimeoutSec 900
            Assert ($run.Code -eq 0 -and $run.Text -match "PASS: $([regex]::Escape($entry.alias)) .* (\d+) tokens") "exit $($run.Code)"
            $context = [int]$Matches[1]
            Assert ($context -ge 131072) "only $context tokens of context"
            $body = @{ model = $entry.alias; max_tokens = 8192; messages = @(@{ role = 'user'; content = 'Write a Python function is_leap(year). Reply with one code block.' }) } | ConvertTo-Json -Depth 5
            $answer = (Invoke-RestMethod "$url/v1/chat/completions" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 300).choices[0].message.content
            Add-Content $log $answer
            Assert ($answer -match 'def is_leap' -and $answer -match '400') 'the coding answer is wrong'
            Assert (Get-EngineProcess) 'the engine is not running from the clone'
            Copy-Item $engineLog (Join-Path $evidence "engine-$id.log")
            "$context tokens, tool call round trip and coding answer correct"
        }
        foreach ($agentName in $Agent -split ',') {
            Check "5b $id launches $agentName" {
                param($log)
                $project = Join-Path $Work "project-$id-$agentName"
                Remove-Item -LiteralPath $project -Recurse -Force -ErrorAction SilentlyContinue
                New-Item -ItemType Directory $project | Out-Null
                Set-Content (Join-Path $project 'greet.py') "def greet(name):`n    return 'Helo ' + name"
                $requests = [regex]::Matches((Get-Content $engineLog -Raw), 'request prompt|slot launch_slot_|new prompt').Count
                $run = Invoke-Clean "LocalCoding.cmd code $id -Agent $agentName -Project `"$project`" -Prompt `"Fix the spelling mistake in greet.py. Edit the file.`" -Yes" $log -Set $realModels -TimeoutSec 600
                Assert ($run.Code -eq 0) "exit $($run.Code)"
                Assert ((Get-Content (Join-Path $project 'greet.py') -Raw) -match "'Hello ' \+ name") 'the file was not fixed'
                $served = [regex]::Matches((Get-Content $engineLog -Raw), 'request prompt|slot launch_slot_|new prompt').Count - $requests
                Assert ($served -gt 0) 'the engine log shows no new request'
                "fixed the file; the engine log shows $served new request lines"
            }
            Check "5c $id coding tasks with $agentName" {
                param($log)
                # Card v3: two passes in a row on nested-ranges are the bar. The other two tasks are reported as they fall.
                $run = Invoke-Clean "LocalCoding.cmd benchmark $id -CodingTasks -Agent $agentName -Tasks $Tasks -Yes" $log -Set $realModels -TimeoutSec 1500
                $lines = @($run.Text -split "`r?`n" | Where-Object { $_ -match '^(PASS|FAIL)  ' } | ForEach-Object { ($_ -replace '\s+', ' ').Trim() })
                Assert ($run.Code -eq 0 -and $lines.Count -eq ($Tasks -split ',').Count) "exit $($run.Code), $($lines.Count) results"
                Assert (@($lines[0..1] -match '^PASS').Count -eq 2) ($lines -join '; ')
                $lines -join '; '
            }
        }
        Check "5d $id finds the bug at 112K" {
            param($log)
            # Replies are sampled, so a right answer can arrive in the wrong format. Up to three tries, all of them reported.
            $answers = @()
            foreach ($try in 1..3) {
                $run = Invoke-Clean "LocalCoding.cmd benchmark $id -Long -Yes" $log -Set $realModels -TimeoutSec 900
                Assert ($run.Code -eq 0) "exit $($run.Code)"
                $row = Get-Content (Join-Path $clone "comparison\cold-$id-5946.json") -Raw | ConvertFrom-Json
                # Muse Glimmer counts the same text as about 94,000 tokens; Qwen counts it as 112,000.
                Assert ($row.prompt_tokens -gt $(if ($id -eq 'basalt-glimmer') { 90000 } else { 110000 })) "the prompt was only $($row.prompt_tokens) tokens"
                if ($row.planted_fact_passed) { break }
                $answers += "try $try answered $($row.answer -replace '\s+', ' ')"
            }
            Assert $row.planted_fact_passed ($answers -join '; ')
            "try ${try}: $($row.prompt_tokens) tokens, first token $($row.first_token_seconds) s, $($row.tokens_per_second) tokens/s, $($row.gpu_used_gb) GB GPU. $($answers -join '; ')"
        }
    }
}

if (5 -in $gates) {
    Check '5e 256K from the menu' {
        param($log)
        $null = Invoke-Clean 'LocalCoding.cmd stop' $log
        $run = Invoke-Clean 'LocalCoding.cmd' $log -Set $realModels -TimeoutSec 900 -InputText "1`r`n256`r`nn`r`nq"
        Assert ($run.Code -eq 0 -and $run.Text -match 'PASS: qwen4-basalt .* 262144 tokens') "exit $($run.Code)"
        Assert ((Get-EngineProcess).CommandLine -match '--max-context 262144') 'the engine was not started at 256K'
        $null = Invoke-Clean 'LocalCoding.cmd stop' $log
        'picked model 1 and 256; the server reports 262144 tokens and tool calls work'
    }
}

if (6 -in $gates) {
    foreach ($id in 'basalt-qwen4', 'llama-qwen4') {
        Check "6 benchmark $id" {
            param($log)
            $run = Invoke-Clean "LocalCoding.cmd benchmark $id -Yes" $log -Set $realModels -TimeoutSec 1200
            Assert ($run.Code -eq 0) "exit $($run.Code)"
            $row = Get-Content (Join-Path $clone 'comparison\results.jsonl') | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object choice -eq $id | Select-Object -Last 1
            Assert ($row.first_token_seconds -gt 0 -and $row.tokens_per_second -gt 0 -and $row.cached_tokens -eq 0) 'no valid result saved'
            Assert ($run.Text -match 'Published') 'no comparison with the published numbers'
            $published = ((Get-Content "$clone\catalog.json" -Raw | ConvertFrom-Json).choices | Where-Object id -eq $id).published.firstToken32K
            if ($id -eq 'basalt-qwen4') { Assert ([math]::Abs($row.first_token_seconds - $published) -le $published * .25) "first token $($row.first_token_seconds) s is more than 25% from $published s" }
            "first token $($row.first_token_seconds) s, $($row.tokens_per_second) tokens/s"
        }
    }
}

if (7 -in $gates) {
    Check '7 second install reuses everything' {
        param($log)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $run = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log -Set $realModels
        Assert ($run.Code -eq 0 -and $run.Text -notmatch 'Downloading') "exit $($run.Code), or it downloaded again"
        "nothing downloaded, $([int]$timer.Elapsed.TotalSeconds) s"
    }
    Check '7 switching frees the GPU' {
        param($log)
        $null = Invoke-Clean 'LocalCoding.cmd stop' $log
        Start-Sleep 5; $idle = Get-GpuUsed
        $used = foreach ($id in 'llama-qwen4', 'basalt-qwen4', 'basalt-glimmer') {
            $run = Invoke-Clean "LocalCoding.cmd start $id -Background -Yes" $log -Set $realModels -TimeoutSec 400
            Assert ($run.Code -eq 0) "start $id exited $($run.Code)"
            Get-GpuUsed
        }
        Assert (!(Get-EngineProcess | Where-Object ExecutablePath -match '\\cuda\\')) 'llama.cpp is still running after switching'
        Assert ($used[1] -lt $used[0] -and $used[2] -lt $used[1] + 4000) "GPU use did not drop: $($used -join ' then ') MiB"
        $null = Invoke-Clean 'LocalCoding.cmd stop' $log
        Start-Sleep 5; $after = Get-GpuUsed
        Assert (!(Get-EngineProcess) -and $after -lt $idle + 1500) "after stop: $after MiB, idle was $idle MiB"
        "idle $idle, llama.cpp $($used[0]), Qwen4 on Basalt $($used[1]), Muse Glimmer $($used[2]), stopped $after MiB"
    }
    foreach ($id in 'basalt-qwen4', 'basalt-glimmer', 'llama-qwen4') {
        Check "7 Ctrl+C leaves nothing running ($id)" {
            param($log)
            $port = if ($id -like 'basalt*') { 9932 } else { 9931 }
            $env:LOCALCODING_MODELS = $Models
            try { $window = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$clone\LocalCoding.ps1`" start $id -Yes" -PassThru -WindowStyle Minimized } finally { Remove-Item Env:LOCALCODING_MODELS }
            $deadline = (Get-Date).AddMinutes(5); $ready = $false
            while (!$ready -and (Get-Date) -lt $deadline -and !$window.HasExited) {
                Start-Sleep 2
                try { $ready = [bool](Invoke-RestMethod "http://127.0.0.1:$port/props" -TimeoutSec 2) } catch { }
            }
            Assert $ready 'the engine did not become ready'
            $code = '[DllImport("kernel32")] public static extern bool FreeConsole(); [DllImport("kernel32")] public static extern bool AttachConsole(int p); [DllImport("kernel32")] public static extern bool SetConsoleCtrlHandler(System.IntPtr h, bool a); [DllImport("kernel32")] public static extern bool GenerateConsoleCtrlEvent(int e, int g);'
            $script = "`$k = Add-Type -Name K -Namespace W -PassThru -MemberDefinition '$code'; [void]`$k::FreeConsole(); if (!`$k::AttachConsole($($window.Id))) { exit 1 }; [void]`$k::SetConsoleCtrlHandler([IntPtr]::Zero, `$true); [void]`$k::GenerateConsoleCtrlEvent(0, 0); Start-Sleep 1"
            $sender = Start-Process powershell.exe -ArgumentList '-NoProfile', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))) -PassThru -Wait -WindowStyle Hidden
            Assert ($sender.ExitCode -eq 0) 'could not send Ctrl+C'
            $deadline = (Get-Date).AddSeconds(60)
            while ((Get-EngineProcess) -and (Get-Date) -lt $deadline) { Start-Sleep 1 }
            $left = @(Get-EngineProcess)
            Assert (!$left) "still running: $($left.Name -join ', ')"
            'every engine process exited after one Ctrl+C'
        }
    }
    Check '7 plain errors' {
        param($log)
        $cases = @(
            @{ Set = @{ LOCALCODING_TEST_PC = '{"FreeGB":5}' }; Match = 'free'; Label = 'no disk' }
            @{ Set = @{ LOCALCODING_TEST_PC = '{"GpuGB":0,"Gpu":""}' }; Match = 'NVIDIA'; Label = 'no NVIDIA GPU' }
            @{ Set = @{ LOCALCODING_TEST_PC = '{"Arch":"X64"}' }; Match = 'ARM64'; Label = 'not ARM64' }
        )
        foreach ($case in $cases) {
            $run = Invoke-Clean 'LocalCoding.cmd install basalt-qwen4 -Yes' $log -Set $case.Set
            Assert ($run.Code -ne 0 -and $run.Text -match $case.Match -and $run.Text -notmatch 'CategoryInfo|At line:') "$($case.Label): exit $($run.Code)"
        }
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 9932); $listener.Start()
        try { $run = Invoke-Clean 'LocalCoding.cmd start basalt-qwen4 -Yes' $log -Set $realModels -TimeoutSec 120 } finally { $listener.Stop() }
        Assert ($run.Code -ne 0 -and $run.Text -match '9932' -and $run.Text -notmatch 'CategoryInfo|At line:') "port in use: exit $($run.Code)"
        'no disk, no NVIDIA GPU, not ARM64 and port in use each give one plain sentence'
    }
    Check '7 system settings unchanged' {
        param($log)
        $before = Get-Content $stateFile -Raw | ConvertFrom-Json; $after = Get-SystemState | ConvertFrom-Json
        $changed = $after.PSObject.Properties.Name | Where-Object { "$($before.$_)" -ne "$($after.$_)" }
        $after | ConvertTo-Json | Set-Content $log -Encoding utf8
        Assert (!$changed) "changed: $($changed -join ', ')"
        'PATH, firewall, page file, GPU memory split and agent configs match the snapshot taken first'
    }
}

if (8 -in $gates) {
    Check '8 Start Qwen4.cmd still serves port 9931' {
        param($log)
        $env:LOCALCODING_MODELS = $Models
        try { $window = Start-Process cmd.exe -ArgumentList "/d /c `"echo.| `"$clone\Start Qwen4.cmd`"`"" -PassThru -WindowStyle Minimized } finally { Remove-Item Env:LOCALCODING_MODELS }
        $deadline = (Get-Date).AddMinutes(5); $props = $null
        while (!$props -and (Get-Date) -lt $deadline) { Start-Sleep 2; try { $props = Invoke-RestMethod http://127.0.0.1:9931/props -TimeoutSec 2 } catch { } }
        $command = (Get-EngineProcess | Where-Object Name -eq 'llama-server.exe').CommandLine
        $command | Set-Content $log
        $null = Invoke-Clean 'LocalCoding.cmd stop' $log
        Assert ($props.default_generation_settings.n_ctx -eq 131072) 'it did not serve 128K on port 9931'
        $reference = '--ctx-size 131072 --parallel 1 --flash-attn on --n-gpu-layers 999 --batch-size 2048 --ubatch-size 512 --override-tensor per_layer_token_embd=CPU --lazy-mode on --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 --presence-penalty 0 --repeat-penalty 1.0 --spec-type draft-mtp --spec-draft-n-max 3'
        Assert ($command -like "*$reference*") 'the llama.cpp arguments differ from the house server'
        'same port, model and arguments as before'
    }
}

if (9 -in $gates) {
    # Simulated firewall and network answers, seen by the scripts instead of the real cmdlets. Nothing on this PC changes.
    $simulation = @'
param([string]$Root, [string]$Case, [string]$Engine)
$program = (& "$Root\Get-InferenceEndpoint.ps1" -Engine $Engine).Program
$port = if ($Engine -eq 'Basalt') { '9932' } else { '9931' }
$net = '10.20.30.0/24'
function Get-NetConnectionProfile { [pscustomobject]@{ InterfaceIndex = 7; NetworkCategory = 'Private' } }
function Get-NetIPAddress { [pscustomobject]@{ InterfaceIndex = 7; IPAddress = '10.20.30.40'; PrefixLength = 24; AddressState = 'Preferred' } }
function Get-NetFirewallProfile { 'Domain', 'Private', 'Public' | ForEach-Object { [pscustomobject]@{ Name = $_; Enabled = $(if ($Case -eq 'firewall off' -and $_ -eq 'Private') { 'False' } else { 'True' }); DefaultInboundAction = 'Block' } } }
function Get-NetFirewallRule { if ($Case -notin 'no rule', 'register', 'register open') { [pscustomobject]@{ Enabled = 'True'; Profile = $(if ($Case -eq 'any profile') { 'Any' } else { 'Private' }); Action = 'Allow'; Direction = 'Inbound'; EdgeTraversalPolicy = 'Block' } } }
function Get-NetFirewallPortFilter { [pscustomobject]@{ LocalPort = $(if ($Case -eq 'other port') { '80' } else { $port }); Protocol = 'TCP' } }
function Get-NetFirewallAddressFilter { [pscustomobject]@{ LocalAddress = @($net); RemoteAddress = @($(if ($Case -eq 'any address') { 'Any' } else { $net })) } }
function Get-NetFirewallApplicationFilter { [pscustomobject]@{ Program = $(if ($Case -eq 'other program') { 'C:\other.exe' } else { $program }) } }
function Get-NetFirewallInterfaceFilter { [pscustomobject]@{ InterfaceAlias = 'Any' } }
function Remove-NetFirewallRule { throw 'must not remove a rule' }
function New-NetFirewallRule { param($Name, $DisplayName, $Direction, $Action, $Enabled, $Profile, $Protocol, $LocalPort, $LocalAddress, $RemoteAddress, $Program, $EdgeTraversalPolicy)
    Write-Host "RULE $LocalPort $Profile $LocalAddress $RemoteAddress $EdgeTraversalPolicy $Program" }
if ($Case -eq 'register') { & "$Root\Enable-LanFirewall.ps1" -InterfaceAlias 'Test' }
elseif ($Case -eq 'register open') { & "$Root\Enable-LanFirewall.ps1" -InterfaceAlias 'Test' -OpenBasaltPage }
else { $end = & "$Root\Get-InferenceEndpoint.ps1" -Engine $Engine; "BIND $($end.BindAddress) $($end.Addresses -join ',') page=$([bool]$end.OpenPage)" }
'@
    $simulator = Join-Path $Work 'simulate-network.ps1'; Set-Content $simulator $simulation
    $lanFile = Join-Path $clone 'lan-network.json'
    function Invoke-Simulation([string]$Case, [string]$Engine, [string]$Log) {
        $text = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $simulator -Root $clone -Case $Case -Engine $Engine 2>&1 | ForEach-Object { "$_" }
        "$Case / ${Engine}: $($text -join ' | ')" | Add-Content $Log
        return $text -join "`n"
    }
    Check '9 home network needs an approved rule' {
        param($log)
        Remove-Item $lanFile -ErrorAction SilentlyContinue
        foreach ($engine in 'llama.cpp', 'Basalt') { Assert ((Invoke-Simulation 'approved' $engine $log) -match 'BIND 127\.0\.0\.1') "$engine left this PC without lan-network.json" }
        Set-Content $lanFile '{"Subnet":"10.20.30.0/24"}'
        try {
            foreach ($engine in 'llama.cpp', 'Basalt') {
                Assert ((Invoke-Simulation 'approved' $engine $log) -match 'BIND 0\.0\.0\.0 10\.20\.30\.40') "$engine ignored an approved rule"
                foreach ($case in 'no rule', 'firewall off', 'any profile', 'other port', 'any address', 'other program') {
                    Assert ((Invoke-Simulation $case $engine $log) -match 'BIND 127\.0\.0\.1') "$engine was open to the network with: $case"
                }
            }
        } finally { Remove-Item $lanFile }
        'both engines: this PC only by default and for 6 kinds of missing or wrong protection; the network only with the exact rule'
    }
    Check '9 one command approves both engines' {
        param($log)
        try { $text = Invoke-Simulation 'register' 'llama.cpp' $log } finally { Remove-Item $lanFile -ErrorAction SilentlyContinue }
        $rules = @($text -split "`n" | Where-Object { $_ -match '^RULE' })
        Assert ($rules.Count -eq 2) "$($rules.Count) rules"
        Assert ($rules[0] -match '^RULE 9931 Private 10\.20\.30\.0/24 10\.20\.30\.0/24 Block .*\\cuda\\llama-server\.exe$') $rules[0]
        Assert ($rules[1] -match '^RULE 9932 Private 10\.20\.30\.0/24 10\.20\.30\.0/24 Block .*\\tools\\python\\cpython-3\.13\.\d+[^\\]*\\python\.exe$') $rules[1]
        'ports 9931 and 9932, Private profile, /24 only, each limited to its own program'
    }
    Check '9 the open Basalt page is a separate choice' {
        param($log)
        $protections = 'no rule', 'firewall off', 'any profile', 'other port', 'any address', 'other program'
        try {
            $null = Invoke-Simulation 'register' 'llama.cpp' $log
            Assert ((Invoke-Simulation 'approved' 'Basalt' $log) -match 'BIND 0\.0\.0\.0 .*page=False') 'the page is open by default'
            $null = Invoke-Simulation 'register open' 'llama.cpp' $log
            Get-Content $lanFile -Raw | Add-Content $log
            Assert ((Invoke-Simulation 'approved' 'Basalt' $log) -match 'BIND 0\.0\.0\.0 .*page=True') 'the switch did not open the page'
            Assert ((Invoke-Simulation 'approved' 'llama.cpp' $log) -match 'BIND 0\.0\.0\.0 .*page=False') 'the switch changed llama.cpp'
            foreach ($case in $protections) { Assert ((Invoke-Simulation $case 'Basalt' $log) -match 'BIND 127\.0\.0\.1 .*page=False') "open to the network with the switch on and: $case" }
            $null = Invoke-Simulation 'register' 'llama.cpp' $log
            Assert ((Invoke-Simulation 'approved' 'Basalt' $log) -match 'BIND 0\.0\.0\.0 .*page=False') 'running without the switch did not close the page'
        } finally { Remove-Item $lanFile -ErrorAction SilentlyContinue }
        $source = Get-Content (Join-Path $clone 'LocalCoding.ps1') -Raw
        Assert ($source.Contains('anyone on this network can read recent chats and change settings') -and $source -notmatch '--allowed-host|--cors-origin') 'the warning is missing, or a Basalt check was turned off'
        'off by default, on with the switch, off again without it; still this PC only with 6 kinds of missing or wrong protection'
    }
    Check '9 Basalt controls stay on this PC' {
        param($log)
        # The launcher's own options, with Basalt's mock engine and spare loopback ports, so no GPU and no open port.
        Assert ((Get-Content (Join-Path $clone 'LocalCoding.ps1') -Raw).Contains('if ($split) { $access += ''--web-host'', ''127.0.0.1'', ''--web-port'', "$basaltPagePort" }')) 'the launcher no longer keeps the page on this PC'
        $basalt = Join-Path $clone 'basalt\bin\basalt.exe'
        $null = Start-Process $basalt -ArgumentList 'serve --mock-engine --host 127.0.0.1 --port 19932 --web-host 127.0.0.1 --web-port 19933' -WindowStyle Hidden -PassThru -RedirectStandardOutput "$log.server" -RedirectStandardError "$log.server.err"
        try {
            $deadline = (Get-Date).AddSeconds(30); $up = $false
            while (!$up -and (Get-Date) -lt $deadline) { Start-Sleep 1; try { $up = [bool](Invoke-RestMethod http://127.0.0.1:19932/health -TimeoutSec 2) } catch { } }
            Assert $up 'the mock server did not start'
            function Get-Code([string]$Method, [string]$Path) {
                $options = @('-s', '-o', 'NUL', '-m', '5', '-w', '%{http_code}', '-X', $Method, '-H', 'Content-Type: application/json')
                if ($Method -eq 'POST') { $options += '-d', '{"messages":[{"role":"user","content":"hi"}],"max_tokens":4}' }
                $code = & curl.exe @options "http://127.0.0.1:19932$Path"
                "$Method $Path $code" | Add-Content $log
                return $code
            }
            $private = @('/', '/status', '/api-monitor', '/api/monitor', '/api/logs', '/api/state/stream', '/api/salty/config' | ForEach-Object { "GET $_" }) +
                @('/unload', '/v1/unload', '/load', '/pause', '/sleep', '/v1/vram', '/v1/cache/clear', '/v1/trace', '/api/config/read', '/api/config/save', '/api/salty/save' | ForEach-Object { "POST $_" })
            foreach ($route in $private) { $method, $path = $route -split ' '; $code = Get-Code $method $path; Assert ($code -eq '404') "$route answered $code on the network port" }
            foreach ($route in 'POST /v1/chat/completions', 'GET /v1/models', 'GET /props', 'GET /health') { $method, $path = $route -split ' '; Assert ((Get-Code $method $path) -eq '200') "$route does not work" }
            "$($private.Count) page and control routes answer 404 on the network port; the model API works"
        } finally { Get-EngineProcess | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }
    }
}

if (10 -in $gates) {
    # On first use OpenCode unpacks its search tool, ripgrep, with Windows PowerShell. No model: a scripted server asks for one file search.
    # The clone gets a spare port for this, so it never talks to a real server on 9931 or 9932.
    $starts = [ordered]@{
        'PowerShell 7' = "`"$((Get-Process -Id $PID).Path)`" -NoProfile -Command `"& '.\LocalCoding.cmd' {0}; exit `$LASTEXITCODE`""
        'Windows PowerShell' = "powershell.exe -NoProfile -Command `"& '.\LocalCoding.cmd' {0}; exit `$LASTEXITCODE`""
        'a double-click' = '.\LocalCoding.cmd {0}'
    }
    foreach ($start in $starts.Keys) {
        Check "10 OpenCode can search files, started from $start" {
            param($log)
            Remove-Item $log -ErrorAction SilentlyContinue
            $profileDir = Join-Path $Work 'search profile'; $project = Join-Path $profileDir 'project'
            if (Test-Path $profileDir) { Remove-Item -LiteralPath $profileDir -Recurse -Force }
            New-Item -ItemType Directory -Force $project | Out-Null
            'x' | Set-Content (Join-Path $project 'needle-417.txt')
            $launcher = Join-Path $clone 'LocalCoding.ps1'; $original = [IO.File]::ReadAllText($launcher)
            $portsLine = '$ports = @{ ''llama.cpp'' = 9931; ''Basalt'' = 9932 }'
            Assert ($original.Contains($portsLine)) 'the ports line in LocalCoding.ps1 changed; update this gate'
            $server = [Net.HttpListener]::new(); $server.Prefixes.Add('http://127.0.0.1:19931/'); $server.Start()
            $found = [Collections.Concurrent.ConcurrentQueue[string]]::new()
            $job = Start-ThreadJob -ArgumentList $server, $found, (Get-Catalog).choices[0].alias {
                param($server, $found, $alias)
                while ($server.IsListening) {
                    try { $context = $server.GetContext() } catch { break }
                    $body = [IO.StreamReader]::new($context.Request.InputStream).ReadToEnd(); $type = 'application/json'
                    $reply = switch ($context.Request.Url.AbsolutePath) {
                        '/health' { '{"status":"ok"}' }
                        '/v1/models' { "{`"data`":[{`"id`":`"$alias`"}]}" }
                        '/props' { '{"default_generation_settings":{"n_ctx":131072}}' }
                        default {
                            $type = 'text/event-stream'; $ask = $body | ConvertFrom-Json
                            $results = @($ask.messages | Where-Object role -eq 'tool')
                            $results | ForEach-Object { $found.Enqueue(($_.content | ConvertTo-Json -Compress -Depth 5)) }
                            $delta = if ($ask.tools -and !$results) { @{ role = 'assistant'; tool_calls = @(@{ index = 0; id = 'call_1'; type = 'function'; 'function' = @{ name = 'glob'; arguments = '{"pattern":"**/*.txt"}' } }) } }
                                else { @{ role = 'assistant'; content = 'Done.' } }
                            $end = if ($delta.tool_calls) { 'tool_calls' } else { 'stop' }
                            ($delta, $end), (@{}, $end) | ForEach-Object -Begin { $n = 0 } -Process {
                                $n++; 'data: ' + (@{ id = 'x'; object = 'chat.completion.chunk'; created = 1; model = $alias; choices = @(@{ index = 0; delta = $_[0]; finish_reason = $(if ($n -eq 2) { $end }) }) } | ConvertTo-Json -Compress -Depth 9) + "`n`n"
                            } -End { "data: [DONE]`n`n" }
                        }
                    }
                    $bytes = [Text.Encoding]::UTF8.GetBytes(-join $reply)
                    $context.Response.ContentType = $type
                    try { $context.Response.OutputStream.Write($bytes, 0, $bytes.Length); $context.Response.Close() } catch { }
                }
            }
            try {
                [IO.File]::WriteAllText($launcher, $original.Replace($portsLine, '$ports = @{ ''llama.cpp'' = 19931 }'))
                $run = Invoke-Clean ($starts[$start] -f "code -Agent OpenCode -Project '$project' -Prompt 'Find the text file.'".Replace("'", $(if ($start -eq 'a double-click') { '"' } else { "'" }))) $log
            } finally { [IO.File]::WriteAllText($launcher, $original); $server.Close(); $job | Remove-Job -Force }
            $answers = @($found.ToArray()); "search results sent back: $($answers -join ' | ')" | Add-Content $log
            Assert ($answers.Count) "OpenCode never searched; exit $($run.Code)"
            Assert ($answers[0] -match 'needle-417\.txt') "the search failed: $($answers[0])"
            Assert ($run.Code -eq 0) "exit $($run.Code)"
            Assert (Get-ChildItem $profileDir -Recurse -Force -Filter rg.exe) 'ripgrep was not unpacked in the new profile, so this proved nothing'
            'ripgrep unpacked into a new profile and the search found the file'
        }
    }
}

Write-Host ''
$results.GetEnumerator() | Sort-Object Name | ForEach-Object { [pscustomobject]@{ Gate = $_.Name; Status = $_.Value.Status; Detail = $_.Value.Detail } } | Format-Table -Wrap
Write-Host 'NOT TESTED here: a real 24, 32, 48 or 64 GB Surface, a PC without the Visual C++ runtime, and the public download link before it is published.'
Write-Host "Evidence: $evidence"
exit [int][bool]@($results.Values | Where-Object Status -eq 'FAIL').Count
