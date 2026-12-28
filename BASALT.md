# Native Basalt Qwen4 (opt-in)

[Basalt](https://github.com/jesdga95/basalt) v0.11.0 runs Qwen4-35B-A3B natively on Windows ARM64. On this Surface it read prompts 4.5–5.2× faster and generated 2.2–2.6× faster than the llama.cpp Qwen4 launcher, and it passed the same three coding tasks in less time (see [results](#surface-results)). It is opt-in: the llama.cpp launchers remain the default and the fallback, and nothing here changes them, the LAN listener on port 9931, the firewall rule, the page file or the GPU memory split. Basalt serves this PC only, on `127.0.0.1:9932`. Run one engine at a time.

## Use

1. Stage the runtime and model once (below).
2. Stop any llama.cpp model (Ctrl+C in its window), then double-click **Start Qwen4 Basalt.cmd**. It checks the runtime with `basalt doctor`, then loads the model at 128K context in about 20 s. Chat in a browser at <http://127.0.0.1:9932/>.
3. Double-click **Start OpenCode Basalt.cmd** and choose a project folder. It is the usual OpenCode launcher pointed at port 9932.
4. Press Ctrl+C in the Basalt window to stop it. To go back, start any llama.cpp launcher.

For a different context, run `.\Start-Basalt.ps1 -ContextK 64` (32, 64, 128 or 256).

## Stage and verify

Run `Setup.ps1` first; the launcher takes the ARM64 cuBLAS DLLs from its `cuda` folder. Those DLLs are byte-identical to NVIDIA's libcublas 13.10.0.20 Windows ARM64 redist ([`redistrib_13.5.0.json`](https://developer.download.nvidia.com/compute/cuda/redist/redistrib_13.5.0.json), archive SHA-256 `346c7a5a18b2b1955b48d8a9daf7b7090eba3175e3b721538b2b41ac61954685`). The launcher adds that folder to PATH for its own window only. Never add it to the user or system PATH, and never use DLLs from an x64 build. You also need native ARM64 Python 3.12–3.14 and [uv](https://docs.astral.sh/uv/).

From the checkout in PowerShell 7, stop on any error:

```powershell
$zip = Join-Path $env:TEMP 'basalt-v0.11.0-windows-arm64.zip'
Invoke-WebRequest 'https://github.com/jesdga95/basalt/releases/download/v0.11.0/basalt-v0.11.0-windows-arm64.zip' -OutFile $zip
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne
    'ea50cdd760b3433482ca5d22a0e5e05864d06523fc2e59cc18e4d6fd2f894dfc') { throw 'Basalt ZIP checksum mismatch' }
if (Test-Path -LiteralPath .\basalt\basalt-v0.11.0-windows-arm64) { throw 'Remove the old basalt folder first' }
Expand-Archive -LiteralPath $zip -DestinationPath .\basalt
Push-Location .\basalt\basalt-v0.11.0-windows-arm64
uv sync --frozen --no-python-downloads --python (Get-Command python.exe).Source
if ($LASTEXITCODE) { throw 'Basalt locked Python environment failed' }
Pop-Location

. .\ModelStorage.ps1
$modelDir = Get-ModelDirectory
$name = 'Qwen4-35B-A3B-NVFP4.basalt'
$pack = Join-Path $modelDir $name
if (!(Test-Path -LiteralPath $pack -PathType Leaf)) {
    $env:HF_HUB_DISABLE_IMPLICIT_TOKEN = '1'
    hf download jesdga/Qwen4-35B-A3B-Basalt $name --revision e986e975935d96b01f491dd9f9bf4ca9dce112d5 --local-dir $modelDir
    if ($LASTEXITCODE) { throw 'Basalt model download failed' }
}
if ((Get-FileHash -LiteralPath $pack -Algorithm SHA256).Hash -ne
    '09bc931b1a7b8e2544fcc2b9d8c567f72e778fd4b4cbad0d7c21f7a74e3d07c0') { throw 'Basalt model checksum mismatch' }
```

The release's Python packages come from the public URLs and hashes pinned in its `uv.lock`; `--frozen` keeps it unchanged. The model is the public [NVFP4 pack](https://huggingface.co/jesdga/Qwen4-35B-A3B-Basalt/tree/e986e975935d96b01f491dd9f9bf4ca9dce112d5), 32.02 GiB, saved in the same model folder as the GGUFs. The launcher checks its size at each start; the full hash check above runs once. `doctor` warns that FFmpeg is missing; that only affects video input.

## Surface results

Measured 2026-12-28 on Windows ARM64 build 28000, driver 621.47, 80 GiB GPU allocation, Balanced power plan, one request at a time, 128K context on both engines:

- **llama.cpp:** b13146 ARM64 CUDA, Qwen4 Q8_0 (both shards from [models.json](models.json), hashes verified), built-in MTP with 3 draft tokens, the Qwen4 launcher's settings.
- **Basalt:** v0.11.0 Windows ARM64, NVFP4 pack, INT8 KV cache, 1 slot.

Both used the same synthetic prompts. Each sample started a fresh server, and every sample reported 0 cached prompt tokens. Thinking was on with high effort and the model card's sampling (temperature 1.0, top-p 0.95, top-k 20).

| Cold retry-bug probe | llama.cpp | Basalt |
| --- | ---: | ---: |
| 32,786 tokens: time to first token, median (range) | 32.8 s (29.4–34.3), n=7 | 6.3 s (6.0–6.9), n=5 |
| 65,542 tokens: time to first token | 57.9 s (56.3–60.6), n=3 | 13.0 s (12.8–14.9), n=3 |
| 111,978 tokens (held out): time to first token | 109.9 s, n=1 | 24.1 s, n=1 |
| Prompt read, server-reported (32K / 64K / 112K) | 999 / 1,133 / 1,020 tok/s | 5,243 / 5,112 / 4,683 tok/s |
| Generation, client-measured median (32K / 64K / 112K) | 54.8 / 58.1 / 49.3 tok/s | 135.8 / 129.8 / 129.1 tok/s |
| Correct operator and ID, Markdown inline code allowed (32K / 64K / 112K) | 6/7, 2/3, 0/1 | 5/5, 3/3, 1/1 |
| Plain text exactly as requested | 1/11 | 0/9 |
| Peak GPU memory / Windows committed memory (sampled) | 42.5 / 77.6 GiB | 26.4 / 72.2 GiB |

| OpenCode coding tasks, 16,384-token output limit, 240 s limit | llama.cpp | Basalt |
| --- | --- | --- |
| nested-ranges | Passed, 76.9 s | Passed, 13.9 s |
| async-cache | Passed, 208.4 s | Passed, 19.8 s |
| inventory-ledger | Passed, 175.5 s | Passed, 25.6 s |
| Tool calls | 16, all completed, no errors | 12, all completed, no errors |

The three llama.cpp probe misses were right but formatted differently: a fenced code block (```` ```\n< RTX-417592\n``` ````, which the shared scorer does not unwrap) at 32K and at 64K, and `` `attempt < max` RTX-417592 `` at 112K. Both engines tend to wrap the operator in inline code, so plain-text exact matches were rare on both.

**Verdict.** The pre-registered bar was at least 25% faster median cold time to first token, or time to a passing coding patch, beyond baseline noise, with no regression in assertions, tool parsing, streaming or the planted fact. Basalt was 78–81% faster to first token at every depth, with no overlap between the ranges, and 5.5–10.5× faster to each passing patch. It passed every assertion and probe, and no tool call failed. That clears the bar, so Basalt gets an opt-in launcher. llama.cpp stays the default for its wider model choice, LAN serving and 512K Qwen4 context.

**Limits.** The coding tasks and the 112K holdout ran once per engine, so they show a direction, not a pass rate. The quantization (NVFP4 vs Q8_0), KV cache (INT8 vs F16) and speculation differ, so this compares configurations rather than engines alone. Memory was sampled about every 2 s; Windows committed memory includes other processes. Model files were probably in the OS file cache after the first load. Structured output, concurrency and contexts above 128K were not measured.

The first OpenCode run against Basalt failed all three tasks before any edit with `APIError: Cannot connect to API: ECONNREFUSED ... http://127.0.0.1:9931/v1/chat/completions`. compare.py had created the fixtures inside the checkout, so OpenCode merged the repo's `opencode.json` (port 9931) over the trial config. compare.py now creates fixtures in the system temp folder. Earlier compare.py results in the README ran against port 9931, so they reached the intended server. The first held-out request asked for 114,688 prompt tokens plus 16,384 output tokens, more than the 131,072-token window, and Basalt rejected it with HTTP 400. The holdout was rerun at 111,978 tokens on both engines.

## Repeat the comparison

The benchmark server uses Basalt's prompt and conversation caches off, so repeated probes are cold:

```powershell
$env:PATH = "$PWD\cuda;$env:PATH"
.\basalt\basalt-v0.11.0-windows-arm64\bin\basalt.exe serve --model '<model folder>\Qwen4-35B-A3B-NVFP4.basalt' `
    --alias qwen4-basalt --gpu 0 --kv int8 --max-context 131072 --max-running 1 --prompt-cache 0 `
    --conversation-cache-mib 0 --conversation-cache-disk-mib 0 --reasoning-effort high --host 127.0.0.1 --port 9932
```

The llama.cpp baseline on the same port, without prompt caching:

```powershell
.\cuda\llama-server.exe --model '<model folder>\Qwen4-35B-A3B-Q8_0-00001-of-00002.gguf' --alias qwen4-35b-a3b `
    --host 127.0.0.1 --port 9932 --offline --no-webui --no-webui-mcp-proxy --jinja --ctx-size 131072 `
    --parallel 1 --flash-attn on --n-gpu-layers 999 --batch-size 2048 --ubatch-size 512 `
    --override-tensor per_layer_token_embd=CPU --lazy-mode on --spec-type draft-mtp --spec-draft-n-max 3 `
    --temp 1 --top-p 0.95 --top-k 20 --min-p 0 --presence-penalty 0 --repeat-penalty 1 `
    --reasoning-effort high --no-cache-prompt --cache-ram 0
```

With one of them loaded, run from the checkout (`qwen4-35b-a3b` for llama.cpp):

```powershell
python .\benchmark_qwen4.py qwen4-basalt code --lines 1778   # 32K; 3502 for 64K, 5946 for the 112K holdout
python .\compare.py qwen4-basalt http://127.0.0.1:9932/v1 --context 131072
```

`benchmark_qwen4.py` streams one request, records time to first token, server and client rates and the answer, and exits with an error if the stream is incomplete or any prompt token was served from cache. Restart the server between probes so each one is cold. Results go to standard output and `comparison\<model>`; copy them before the next run overwrites them, and keep raw logs private. compare.py denies OpenCode shell and web tools, but its assertions run the model-edited JavaScript, so use it only on this synthetic code.

Other published figures are not results for this Surface: the desktop RTX 5090 runs Basalt on x64, and the [older N1X fork's benchmarks](https://github.com/SuperDistance/basalt-rtx-spark#qwen4-35b-a3b) used a 96 GiB GPU allocation. That fork's [release](https://github.com/SuperDistance/basalt-rtx-spark/releases/tag/v0.8.0-rtx-spark.2) is older than v0.11.0; do not use its modified second alias. Strata v0.2.44 ships Windows x64 and Linux aarch64 CUDA builds, not Windows ARM64.
