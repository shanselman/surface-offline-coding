# Native Basalt for Qwen4 and Flash Next (opt-in)

[Basalt](https://github.com/jesdga95/basalt) v0.11.0 runs Qwen4-35B-A3B and Qwen3.8 Flash Next natively on Windows ARM64. On this Surface, with the same prompts at 128K context, it reached the first token 4.5–5.2× sooner for Qwen4 and about 3.4× sooner for Flash Next than the matching llama.cpp launchers, and generated tokens 2.2–2.6× and 1.8–2.1× faster. It passed every coding task that llama.cpp passed, plus two Flash Next tasks that llama.cpp did not pass within the time limit (see [Qwen4 results](#qwen4-results) and [Flash Next results](#flash-next-results)). It is opt-in: the llama.cpp launchers remain the default and the fallback, and nothing here changes them, the LAN listener on port 9931, the firewall rule, the page file or the GPU memory split. Basalt serves this PC only, on `127.0.0.1:9932`. Run one engine at a time.

## Use

1. Stage the runtime and the model you want once (below).
2. Stop any llama.cpp model (Ctrl+C in its window), then double-click **Start Qwen4 Basalt.cmd** or **Start Flash Next Basalt.cmd**. It checks the runtime with `basalt doctor`, then loads the model at 128K context (about 20 s for Qwen4, 40 s for Flash Next). Chat in a browser at <http://127.0.0.1:9932/>.
3. Double-click **Start OpenCode Basalt.cmd** and choose a project folder. It is the usual OpenCode launcher pointed at port 9932.
4. Press Ctrl+C in the Basalt window to stop it. To go back, start any llama.cpp launcher.

For a different context, run `.\Start-Basalt.ps1 -Model Qwen4 -ContextK 64` (`-Model Flash` for Flash Next; 32, 64 or 128). Larger contexts were not measured with Basalt; use the llama.cpp launchers for those.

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
$env:HF_HUB_DISABLE_IMPLICIT_TOKEN = '1'
# Keep the line for each model you want: Qwen4 (32.02 GiB) and/or Flash Next (81.59 GiB).
$packs = @(
    @{ Repo = 'jesdga/Qwen4-35B-A3B-Basalt'; Name = 'Qwen4-35B-A3B-NVFP4.basalt'; Revision = 'e986e975935d96b01f491dd9f9bf4ca9dce112d5'
       Sha = '09bc931b1a7b8e2544fcc2b9d8c567f72e778fd4b4cbad0d7c21f7a74e3d07c0' }
    @{ Repo = 'jesdga/Qwen3.8-Flash-Next-Basalt'; Name = 'Qwen3.8-FN-UD-IQ3_XXS.basalt'; Revision = 'b6a694483e1b7b5608b573830874ebaac1134359'
       Sha = 'b59b35000409e7a0f1ecaaae2d6c1cbbd4a933697183cffa4724f5dcf1dd9a11' }
)
foreach ($p in $packs) {
    $pack = Join-Path $modelDir $p.Name
    if (!(Test-Path -LiteralPath $pack -PathType Leaf)) {
        hf download $p.Repo $p.Name --revision $p.Revision --local-dir $modelDir
        if ($LASTEXITCODE) { throw "Download failed: $($p.Name)" }
    }
    if ((Get-FileHash -LiteralPath $pack -Algorithm SHA256).Hash -ne $p.Sha) { throw "Checksum mismatch: $($p.Name)" }
}
```

The release's Python packages come from the public URLs and hashes pinned in its `uv.lock`; `--frozen` keeps it unchanged. The models are public packs at pinned revisions: Qwen4 [NVFP4](https://huggingface.co/jesdga/Qwen4-35B-A3B-Basalt/tree/e986e975935d96b01f491dd9f9bf4ca9dce112d5) and Flash Next [UD-IQ3_XXS](https://huggingface.co/jesdga/Qwen3.8-Flash-Next-Basalt/tree/b6a694483e1b7b5608b573830874ebaac1134359). They are saved in the same model folder as the GGUFs. The launcher checks the size at each start; the full hash check above runs once. `doctor` warns that FFmpeg is missing; that only affects video input.

The Flash Next pack is Unsloth's UD-IQ3_XXS converted by Basalt. Upstream's default NVFP4-DQ6_K pack (122.6 GiB) and the UD-IQ4_XS conversion (90.9 GiB) are larger than the 80 GiB GPU allocation and were not tried. The IQ3_XXS pack loads 51.2 GiB onto the GPU and reads the remaining experts from the file as needed.

## Qwen4 results

Measured 2026-12-28 on Windows ARM64 build 28000, driver 621.47, 80 GiB GPU allocation, Balanced power plan, one request at a time, 128K context on both engines:

- **llama.cpp:** b13146 ARM64 CUDA, Qwen4 Q8_0 (both shards from [models.json](models.json), hashes verified), built-in MTP with 3 draft tokens, the Qwen4 launcher's settings.
- **Basalt:** v0.11.0 Windows ARM64, NVFP4 pack, INT8 KV cache, 1 slot.

Both used the same synthetic prompts, and every sample reported 0 cached prompt tokens. The gate samples each started a fresh server. The first five llama.cpp 32K samples (the A/A noise-floor run) shared one server with prompt caching off, and the first Basalt 32K sample ran on its own server before the gate script existed. Thinking was on with high effort and the model card's sampling (temperature 1.0, top-p 0.95, top-k 20).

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

## Flash Next results

Same machine, day, harness and rules as the Qwen4 runs, at 128K context on both engines:

- **llama.cpp:** b13146, Unsloth UD-IQ4_XS (4 shards) with the Q8_0 MTP draft at 3 tokens (all hashes from [models.json](models.json) verified), the Flash Next launcher's settings with prompt caching off.
- **Basalt:** v0.11.0, the UD-IQ3_XXS pack above, INT8 KV cache, 1 slot.

| Cold retry-bug probe | llama.cpp | Basalt |
| --- | ---: | ---: |
| 32,816 tokens: time to first token, median (range) | 54.6 s (54.1–58.5), n=5 | 16.2 s (16.1–17.0), n=5 |
| 65,572 tokens: time to first token | 116.0 s (111.9–117.5), n=3 | 33.6 s (33.2–34.2), n=3 |
| 112,008 tokens (held out): time to first token | 199.7 s, n=1 | 58.9 s, n=1 |
| Prompt read, server-reported (32K / 64K / 112K) | 602 / 566 / 561 tok/s | 2,044 / 1,960 / 1,910 tok/s |
| Generation, client-measured median (32K / 64K / 112K) | 38.5 / 38.2 / 32.2 tok/s | 67.6 / 71.8 / 66.2 tok/s |
| Correct operator and ID (semantic / plain text exactly) | 9/9 / 9/9 | 9/9 / 9/9 |
| Peak GPU memory / Windows committed memory (sampled) | 71.4 / 103.5 GiB | 61.0 / 92.9 GiB |

| OpenCode coding tasks, 4,096-token output limit (Flash Next's profile), 240 s limit | llama.cpp | Basalt |
| --- | --- | --- |
| nested-ranges | Passed, 150.8 s | Passed, 106.2 s |
| async-cache | Failed: `AssertionError [ERR_ASSERTION]: Expected values to be strictly equal: 3 !== 2` (agent finished in 163.4 s) | Passed, 118.1 s |
| inventory-ledger | Timed out at 240 s; its patch then passed the assertions | Passed, 190.1 s |
| Tool calls | 18; 17 completed, 1 error (below) | 28, all completed, no errors |

The llama.cpp tool error was the model calling OpenCode's skill tool with an unknown name: `Skill "nonexistent" not found. Available skills: autoreview, customize-opencode`. Those skills come from this PC's user OpenCode setup, which compare.py does not hide. OpenCode parsed and ran the call; it was a bad call, not a parse failure.

**Verdict.** Basalt was 70–71% faster to first token at every depth, with no overlap between the ranges, and passed all three tasks where llama.cpp passed one inside the time limit. The probe answers were correct on both. That clears the same bar, so Flash Next also gets an opt-in Basalt launcher.

**Limits.** These measurements carry the same caveats as Qwen4, plus two more. The Basalt pack is a smaller 3-bit quantization (UD-IQ3_XXS) against llama.cpp's 4-bit UD-IQ4_XS, so some of the speed comes from moving fewer bytes. Three synthetic tasks, run once each, cannot show whether IQ3_XXS loses quality on real code. The README's earlier llama.cpp Flash Next result (all 3 patches passed, 2 of 3 agent runs within 240 s, at 32K context) came from a different context and harness version, and with one run per task the difference from today's single pass within the time limit is not conclusive. Memory was sampled only about every 6.6 s during these runs. The [older N1X fork](https://github.com/SuperDistance/basalt-rtx-spark) publishes 104.5 tok/s single-chat generation and 2,766 tok/s reading 64K for this pack with a 96 GiB GPU allocation; on this 80 GiB Surface, generation measured 66–72 tok/s on these long prompts and prompt reading about 1,960 tok/s at 64K.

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
python .\benchmark_cold.py qwen4-basalt code --lines 1778   # 32K; 3502 for 64K, 5946 for the 112K holdout
python .\compare.py qwen4-basalt http://127.0.0.1:9932/v1 --context 131072
```

For Flash Next, serve `Qwen3.8-FN-UD-IQ3_XXS.basalt` as `flash-basalt` without `--reasoning-effort`, or start llama.cpp with the Flash Next launcher's arguments (as in `Start-LanInference.ps1`) on port 9932 with `--ctx-size 131072 --no-cache-prompt --cache-ram 0`. Use the aliases `flash-basalt` and `qwen3.8-flash-next`; compare.py then applies Flash Next's 4,096-token output limit.

`benchmark_cold.py` streams one request, records time to first token, server and client rates and the answer, and exits with an error if the stream is incomplete or any prompt token was served from cache. Restart the server between probes so each one is cold. Results go to standard output and `comparison\<model>`; copy them before the next run overwrites them, and keep raw logs private. compare.py denies OpenCode shell and web tools, but its assertions run the model-edited JavaScript, so use it only on this synthetic code.

Other published figures are not results for this Surface: the desktop RTX 5090 runs Basalt on x64, and the [older N1X fork's benchmarks](https://github.com/SuperDistance/basalt-rtx-spark#qwen4-35b-a3b) used a 96 GiB GPU allocation. That fork's [release](https://github.com/SuperDistance/basalt-rtx-spark/releases/tag/v0.8.0-rtx-spark.2) is older than v0.11.0; do not use its modified second alias. Strata v0.2.44 ships Windows x64 and Linux aarch64 CUDA builds, not Windows ARM64.
