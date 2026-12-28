# Surface RTX Spark offline coding

Recover the tested Windows ARM64 CUDA stack, four models, the browser chat, and OpenCode. Setup needs internet access. Once the downloads finish, the inference launcher loads local files in offline mode.

## Restore

Open PowerShell 7 on an ARM64 Windows RTX Spark PC. The tested machine used NVIDIA driver 621.24 and reported an 80 GiB GPU allocation, with 128 GiB unified memory installed. Run:

```powershell
gh repo clone shanselman/surface-offline-coding
Set-Location surface-offline-coding
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Model All
```

Use `-Model Coder` for a 45.2 GiB model download, `-Model Flash` for 91.1 GiB including the draft, `-Model Inkling` for 16.9 GiB including the draft, or `-Model Qwen4` for 55.9 GiB. Budget 215 GiB free to restore all four models and the tools. Download URLs pin the exact model revisions and verify sizes and SHA-256 hashes. The downloader can resume partial transfers and checks free space first.

Models download to `%USERPROFILE%\LocalModels\localcoding` on C: by default, so the checkout can live on a small Dev Drive. To use another folder, run `.\Get-Models.ps1 -ModelDirectory E:\Models` (or pass `-ModelDirectory` to `Setup.ps1`). This saves `ModelDirectory` in the ignored `storage.json`. The launchers and downloader also find GGUFs in the checkout's `models` folder and in an existing `FlashWeights` folder, so earlier installs keep working. If you already have these exact GGUFs, place them in any of those folders using their original filenames, then rerun setup to verify and reuse them.

Setup pins llama.cpp b13146 (needed for Qwen4) and its CUDA 13.5 ARM64 runtime, plus OpenCode 1.19.6. It verifies archives against their GitHub release digests. Use `-Model RuntimeOnly` to restore these tools separately, or run `Get-Models.ps1 -Model Flash` to add the large model later.

## Use

1. Double-click **Start Coder Next.cmd**, **Start Flash Next.cmd**, **Start Inkling Mini.cmd** or **Start Qwen4.cmd**. Press Enter for **64K** (**128K** for Qwen4), or type **32**, **64**, **128** or **256** (262,144 tokens). Qwen4 also offers **512** (524,288 tokens). Keep the server window open. Each launcher switches the model or context in this checkout. If the original installation is running already, stop its server first to free GPU memory.
2. After the model has loaded, open the chat URL printed by the launcher. The local fallback is [Llama Chat](http://127.0.0.1:9931/). Append `/v1` for the OpenAI-compatible API.
3. Double-click **Start OpenCode.cmd** and choose a project folder. OpenCode reads the live model and context limit. Reopen it after switching models or contexts.
4. Press Ctrl+C in the server window to stop it.

Setup installs the included `opencode.json` to `%USERPROFILE%\.config\opencode\opencode.json` when neither `opencode.json` nor `opencode.jsonc` is already there. The launcher uses a user JSON config with a Surface provider when available and falls back to the included profile. Models missing from the user config are taken from the included profile. All four models have tool calling enabled. The included profile allows shell commands without approval prompts and leaves OpenCode's built-in web tools disabled. The launcher leaves proxy settings alone.

### Home LAN

By default the launchers use this PC only. To approve one home network, connect to it, verify that Windows lists it as Private, and run this from administrator PowerShell using its adapter name:

```powershell
.\Enable-LanFirewall.ps1 -InterfaceAlias 'Wi-Fi'
```

If Windows marks your trusted home network Public, pass `-TrustProfileName <exact network profile name>` to have the script verify the profile name and mark it Private first.

This saves the approved /24 subnet in the ignored `lan-network.json`. The firewall rule allows this installation's executable on TCP port 9931 from that subnet on any interface with the Private profile. The server listens on all IPv4 interfaces while the scoped rule and default inbound blocking are active. Wi-Fi, Ethernet and DHCP address changes within the subnet do not require a server restart. Use the Surface's current address printed at launch or listed by Get-NetIPAddress. If firewall protection or the scoped rule is unavailable at launch, the server uses localhost. The LAN endpoint is HTTP without credentials. Keep the port off router forwarding.

Remove the rule from administrator PowerShell with:

```powershell
Remove-NetFirewallRule -Name ((& .\Get-InferenceEndpoint.ps1).RuleName)
```

## Which model?

| Model | Where it fits | Measured on this Surface |
| --- | --- | --- |
| Qwen3-Coder-Next Q4_K_M, 80B / 3B active, with n-gram self-speculation | Fast edits and short iterations | 77 output tokens/s writing new code, 93 rewriting an existing file. 1 of 3 coding patches passed. |
| Qwen3.8 Flash Next UD-IQ4_XS, 125B / 6B active, with Q8 MTP draft | Harder bugs and changes across files | 66 output tokens/s writing, 69 editing. 66.6 GiB GPU use at startup, about 29 s to load. All 3 patches passed, with 2 of 3 OpenCode runs finishing within 240 s. |
| Inkling 2 Mini NVFP4, 26.4B / 3.4B active (looped MoE), with DSpark draft | Long-context work with the most memory headroom | 48 output tokens/s writing, 56 editing. About 7 s to load. Coding patches not yet measured. |
| Qwen4-35B-A3B Q8_0, 35B / 3B active plus a 20B n-gram table, with built-in MTP | The longest contexts, up to 512K | 72 output tokens/s on a short reply at 64K. 38 GiB GPU use, about 20 s to load. Passed 3 of 3 coding tasks (see below). |

For coding, use Flash Next or Qwen4 when correctness matters; pick Qwen4 when you need more context. Use Coder Next for quick, easy-to-check edits. The three-task comparison is too small to rank Flash Next against Qwen4, and Inkling has no comparable patch results yet.

### Faster Qwen4 and Flash Next with Basalt (opt-in)

**Start Qwen4 Basalt.cmd** and **Start Flash Next Basalt.cmd** run the same models on the native [Basalt](BASALT.md) engine at 128K context, for this PC only. Measured on this Surface with the same prompts and coding tasks:

- **Qwen4:** first token about 5× sooner on 32K–112K prompts (6.3 s vs 32.8 s at 32K), about 130 tokens/s instead of about 55, and 3/3 coding tasks in 14–26 s instead of 77–208 s.
- **Flash Next** (a smaller 3-bit pack, so it fits the 80 GiB GPU allocation): first token about 3.4× sooner (16.2 s vs 54.6 s at 32K), about 68 tokens/s instead of about 38, and 3/3 coding tasks within the time limit where llama.cpp managed 1/3.

Use **Start OpenCode Basalt.cmd** with either one. Each needs a one-time download and check, described in [BASALT.md](BASALT.md). The llama.cpp launchers remain the default and fallback; use them for LAN access or contexts above 128K.

### 256K context

All three launchers offer 256K (262,144 tokens) with one slot on the 80 GiB GPU allocation. Each model was loaded at 256K and given a single synthetic repository prompt of about 236K tokens with a buggy retry check and calibration ID planted halfway through:

| Model | GPU use at 256K | Time to read 236K tokens | Result |
| --- | --- | --- | --- |
| Coder Next | 52.8 GiB | 246 s (962 tokens/s) | Correct fix and ID |
| Flash Next | 74.1 GiB | 370 s (638 tokens/s) | Found the ID, wrong operator |
| Inkling 2 Mini | 28.9 GiB | 673 s (354 tokens/s) | Correct fix and ID |

GPU use includes about 2 GiB of idle desktop use. Flash Next at 256K leaves little headroom, so close other GPU apps first. Flash Next gave the same wrong operator at 32K, 64K and 128K with thinking disabled, so its miss is not caused by the long context. Reading a full window takes minutes. OpenCode reuses the server's prompt cache between turns, so later turns only process new tokens. This is one synthetic probe per model; it doesn't measure quality across a real repository.

### Qwen4-35B-A3B and 512K context

The Qwen4 launcher uses Unsloth's Q8_0 GGUF at a pinned revision. Its second shard holds only the 20B-entry n-gram (Engram) table. The launcher keeps that table on the CPU side and reads rows from disk on demand (`-ot per_layer_token_embd=CPU --lazy-mode on`), so it doesn't take GPU memory or stay resident in RAM. Keep both shards in the same folder. Speculative decoding uses the MTP layer built into the first shard, which includes Qwen's December 7 MTP update. Sampling follows the model card's thinking-mode settings: temperature 1.0, top-p 0.95, top-k 20, min-p 0.

Qwen4 is trained for 1,048,576 tokens and keeps a KV cache on only 10 of its 40 layers, so the launcher also offers 512K. One loopback probe on this Surface, with the default 72 GiB page file:

| Context | GPU use | Probe | Result |
| --- | --- | --- | --- |
| 64K | 38.8 GiB | Short coding reply | Correct. 72 output tokens/s; MTP accepted 99 of 138 drafted tokens |
| 512K | 52.8 GiB | Passphrase at 50% of a 206,508-token prompt | Found. 1,083 tokens/s prefill (191 s), 48 tokens/s output |
| 512K | 52.8 GiB | Passphrase at 90% of a 471,249-token prompt | Found. 845 tokens/s prefill (557 s), 43 tokens/s output |

GPU use includes about 1.4 GiB of idle desktop use. The server's committed memory reached about 61 GiB during the 471K probe. If Windows reports low virtual memory at 512K, close other apps or raise the page file. The Qwen4 launcher starts at 128K by default; step up as needed. Thinking is on by default; OpenCode's output limit for Qwen4 is 16,384 tokens, capped at half the context.

### Speed settings

Each launcher uses the fastest speculative decoding measured with `benchmark_speed.py` on this Surface (median of 3 runs each, recommended sampling, 32K context):

| Model | Without speculation (write / edit) | Launcher setting (write / edit) | Also tried |
| --- | --- | --- | --- |
| Coder Next | 77 / 73 | `ngram-mod`: 74 / 93 | — |
| Flash Next | — | MTP, 3 tokens: 66 / 69 | MTP 2: 61 / 62; MTP 3 + ngram: 61 / 62 |
| Inkling 2 Mini | 38 / 37 | DSpark, 3 tokens: 48 / 56 | DSpark 2: 40 / 45; DSpark 4: 36 / 46; ngram only: 38 / 48; DSpark 2 + ngram: 46 / 54; DSpark 3 + ngram: 43 / 48 |

Results from published reports are similar: about 50 tokens/s for Inkling 2 Mini under vLLM on DGX Spark, and 56 with its drafter. The community Flash Next FP4 TensorFold engine measured 56 tokens/s on this machine, below the GGUF/MTP path. Much higher figures online come from GPUs with far more memory bandwidth, such as the RTX 5090. A larger batch did not speed up Inkling's prompt reading (740 vs 722 tokens/s at 59K).

Inkling 2 Mini's model card warns that it can loop while debugging and may delete or overwrite files without confirmation. The included OpenCode profile allows shell commands without prompts, so use it in a project under version control.

The coding comparison used a 32,768-token context and one active slot for both models. The three single-run JavaScript tasks use fresh fixtures and independently executed assertions. Flash Next took 89 s and 227 s on the completed tasks. Its cache patch independently passed the assertions after the agent timed out at 240 s. Coder Next took 21–26 s per task. These numbers characterize this sample, model quantizations and harness configuration.

Qwen4-35B-A3B passed all three tasks against the launcher's 128K server, but the 3/3 combines runs with different output limits. With the 4,096-token output limit that compare.py then applied to every model, it passed nested-ranges in 36 s and async-cache in 124 s. It failed inventory-ledger at the 240 s timeout before making any edit. A rerun with a 900 s timeout showed why: it stopped at exactly 4,096 output tokens while still reasoning. With a 16,384-token limit, which matches its OpenCode profile, it passed in 101 s after a reasoning step of about 3,830 tokens. Flash Next's results above used the old 4,096 limit. Each task was a single run. compare.py now uses each model's output limit from `opencode.json` (16,384 for Qwen4, 4,096 for the others); pass `--output` to override it.

With the relevant model running, repeat the comparison using Python 3 and Node.js:

```powershell
python .\compare.py qwen3-coder-next http://127.0.0.1:9931/v1
# Switch models with Start Flash Next.cmd, then run:
python .\compare.py qwen3.8-flash-next http://127.0.0.1:9931/v1
# Or, with Start Qwen4.cmd running:
python .\compare.py qwen4-35b-a3b http://127.0.0.1:9931/v1
```

Results and raw logs land in the ignored `comparison` directory.
For the expanded context sweep, NVIDIA DFlash2 recipe and TensorFold comparison, see [Benchmark procedure](BENCHMARKING.md).

## Use more of the hardware

- **Long repository sessions.** NVIDIA's Flash Next IQ4_XS/MTP Windows recipe targets a 262,144-token context and reports 78 GB peak GPU memory on the earlier three-shard checkpoint. The download uses the current four-shard checkpoint at NVIDIA's documented revision. This machine verified it at 32K and loads it at 256K through the launcher. Increase context in steps and measure GPU usage and time to a passing patch. OpenCode reads the context limit from the running server. [NVIDIA Flash Next Windows recipe](https://nvidia.github.io/local-ai-inference-recipes/hardware/rtx-spark/index.html?backend=llama-cpp&memory=78&memoryConfig=128&model=qwen%2Fqwen3.8-flash-next&os=windows&precision=iq4-xs&variant=vision-mtp)
- **Long context with more memory headroom.** NVIDIA's general RTX Spark playbook uses Qwen3.8-27B Q4_K_M plus a DFlash2 draft. Its Windows recipe includes 262K context. It is a useful third comparison for repo tasks that make heavy use of context. [NVIDIA Windows llama.cpp playbook](https://build.nvidia.com/rtx-spark/running-llamacpp)
- **FP4 performance experiment.** NVIDIA publishes Flash Next FP4 Local and documents a vLLM recipe for Linux DGX Spark. A community native Windows ARM64 TensorFold port reports roughly 99 tokens/s in its own test. Treat that as a separate backend experiment and measure it on the same coding tasks before relying on it. [NVIDIA FP4 checkpoint](https://huggingface.co/nvidia/Qwen3.8-Flash-Next-FP4-Local) · [Community Windows port](https://forums.developer.nvidia.com/t/99-tok-s-native-windows-arm64-inference-on-rtx-spark-qwen3-8-flash-next-fp4-recipe-one-click-release/389832)
- **A second 120B-class architecture.** Nemotron 3.5 Super VL NVFP4 has 120B total and 12B active parameters. The text-only trial below uses the upstream llama.cpp GGUF and starts at 8K context to leave room for runtime buffers. The 71.6 GiB file is optional, and this configuration has yet to be measured on the Surface. [NVIDIA model card](https://huggingface.co/nvidia/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-NVFP4) · [Upstream GGUF](https://huggingface.co/ggml-org/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-GGUF)

For the optional Nemotron trial, stop the other model first. The download goes to your model folder (by default `%USERPROFILE%\LocalModels\localcoding`):

```powershell
.\Get-Models.ps1 -Model Nemotron
.\cuda\llama-server.exe --offline --model "$env:USERPROFILE\LocalModels\localcoding\NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-NVFP4.gguf" --alias nemotron-super --host 127.0.0.1 --port 9931 --no-webui-mcp-proxy --jinja --ctx-size 8192 --parallel 1 --flash-attn on --n-gpu-layers 999
```

Run the same assertions from a second terminal with `python .\compare.py nemotron-super http://127.0.0.1:9931/v1 --context 8192`.

The Surface's 128 GiB is shared across Windows and the GPU. Use the driver-reported GPU allocation and workload measurements when picking context, quantization and concurrency. Monitor with `nvidia-smi`. For concurrent smaller jobs, the 4080 Super can host a separate compact model while the Surface runs Flash Next.
