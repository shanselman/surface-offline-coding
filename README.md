# Surface RTX Spark offline coding

Recover the tested Windows ARM64 CUDA stack, three models, the browser chat, and OpenCode. Setup needs internet access. Once the downloads finish, the inference launcher loads local files in offline mode.

## Restore

Open PowerShell 7 on an ARM64 Windows RTX Spark PC. The tested machine used NVIDIA driver 621.24 and reported an 80 GiB GPU allocation, with 128 GiB unified memory installed. Run:

```powershell
gh repo clone shanselman/surface-offline-coding
Set-Location surface-offline-coding
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Model All
```

Use `-Model Coder` for a 45.2 GiB model download, `-Model Flash` for 91.1 GiB including the draft, or `-Model Inkling` for 16.4 GiB. Budget 160 GiB free to restore all three models and the tools. Download URLs pin the exact model revisions and verify sizes and SHA-256 hashes. The downloader can resume partial transfers. If you already have these exact GGUFs, place them in `models` using their original filenames, then rerun setup to verify and reuse them.

Setup pins llama.cpp b12843 and its CUDA 13.5 ARM64 runtime, plus OpenCode 1.19.6. It verifies archives against their GitHub release digests. Use `-Model RuntimeOnly` to restore these tools separately, or run `Get-Models.ps1 -Model Flash` to add the large model later.

## Use

1. Double-click **Start Coder Next.cmd**, **Start Flash Next.cmd** or **Start Inkling Mini.cmd**. Press Enter for **64K**, or type **32**, **128** or **256** (262,144 tokens). Keep the server window open. Each launcher switches the model or context in this checkout. If the original installation is running already, stop its server first to free GPU memory.
2. After the model has loaded, open the chat URL printed by the launcher. The local fallback is [Llama Chat](http://127.0.0.1:9931/). Append `/v1` for the OpenAI-compatible API.
3. Double-click **Start OpenCode.cmd** and choose a project folder. OpenCode reads the live model and context limit. Reopen it after switching models or contexts.
4. Press Ctrl+C in the server window to stop it.

Setup installs the included `opencode.json` to `%USERPROFILE%\.config\opencode\opencode.json` when neither `opencode.json` nor `opencode.jsonc` is already there. The launcher uses a user JSON config with a Surface provider when available and falls back to the included profile. Models missing from the user config are taken from the included profile. All three models have tool calling enabled. The included profile allows shell commands without approval prompts and leaves OpenCode's built-in web tools disabled. The launcher leaves proxy settings alone.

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
| Qwen3-Coder-Next Q4_K_M, 80B / 3B active | Fast edits and short iterations | 74 output tokens/s on a short API test. 1 of 3 coding patches passed. |
| Qwen3.8 Flash Next UD-IQ4_XS, 125B / 6B active, with Q8 MTP draft | Harder bugs and changes across files | 66.6 GiB GPU use at startup, about 29 s to load. All 3 patches passed, with 2 of 3 OpenCode runs finishing within 240 s. |
| Inkling 2 Mini NVFP4, 26.4B / 3.4B active (looped MoE) | Long-context work with the most memory headroom | 25 GiB GPU use at 256K, about 7 s to load, 42 output tokens/s on a short API test. Coding patches not yet measured. |

All three load at 256K context with one slot on the 80 GiB GPU allocation: Coder Next uses about 53 GiB, Flash Next about 74 GiB and Inkling 2 Mini about 25 GiB, including about 2 GiB of idle desktop use. Flash Next at 256K leaves little headroom, so close other GPU apps first. These are load and short-request checks; long-prompt accuracy and prefill time at 256K have not been measured. Prefill is slow at this size: Flash Next took about 200 s for a 118K-token prompt.

Inkling 2 Mini's model card warns that it can loop while debugging and may delete or overwrite files without confirmation. The included OpenCode profile allows shell commands without prompts, so use it in a project under version control.

The coding comparison used a 32,768-token context and one active slot for both models. The three single-run JavaScript tasks use fresh fixtures and independently executed assertions. Flash Next took 89 s and 227 s on the completed tasks. Its cache patch independently passed the assertions after the agent timed out at 240 s. Coder Next took 21–26 s per task. These numbers characterize this sample, model quantizations and harness configuration.

With the relevant model running, repeat the comparison using Python 3 and Node.js:

```powershell
python .\compare.py qwen3-coder-next http://127.0.0.1:9931/v1
# Switch models with Start Flash Next.cmd, then run:
python .\compare.py qwen3.8-flash-next http://127.0.0.1:9931/v1
```

Results and raw logs land in the ignored `comparison` directory.
For the expanded context sweep, NVIDIA DFlash2 recipe and TensorFold comparison, see [Benchmark procedure](BENCHMARKING.md).

## Use more of the hardware

- **Long repository sessions.** NVIDIA's Flash Next IQ4_XS/MTP Windows recipe targets a 262,144-token context and reports 78 GB peak GPU memory on the earlier three-shard checkpoint. The download uses the current four-shard checkpoint at NVIDIA's documented revision. This machine verified it at 32K and loads it at 256K through the launcher. Increase context in steps and measure GPU usage and time to a passing patch. OpenCode reads the context limit from the running server. [NVIDIA Flash Next Windows recipe](https://nvidia.github.io/local-ai-inference-recipes/hardware/rtx-spark/index.html?backend=llama-cpp&memory=78&memoryConfig=128&model=qwen%2Fqwen3.8-flash-next&os=windows&precision=iq4-xs&variant=vision-mtp)
- **Long context with more memory headroom.** NVIDIA's general RTX Spark playbook uses Qwen3.8-27B Q4_K_M plus a DFlash2 draft. Its Windows recipe includes 262K context. It is a useful third comparison for repo tasks that make heavy use of context. [NVIDIA Windows llama.cpp playbook](https://build.nvidia.com/rtx-spark/running-llamacpp)
- **FP4 performance experiment.** NVIDIA publishes Flash Next FP4 Local and documents a vLLM recipe for Linux DGX Spark. A community native Windows ARM64 TensorFold port reports roughly 99 tokens/s in its own test. Treat that as a separate backend experiment and measure it on the same coding tasks before relying on it. [NVIDIA FP4 checkpoint](https://huggingface.co/nvidia/Qwen3.8-Flash-Next-FP4-Local) · [Community Windows port](https://forums.developer.nvidia.com/t/99-tok-s-native-windows-arm64-inference-on-rtx-spark-qwen3-8-flash-next-fp4-recipe-one-click-release/389832)
- **A second 120B-class architecture.** Nemotron 3.5 Super VL NVFP4 has 120B total and 12B active parameters. The text-only trial below uses the upstream llama.cpp GGUF and starts at 8K context to leave room for runtime buffers. The 71.6 GiB file is optional, and this configuration has yet to be measured on the Surface. [NVIDIA model card](https://huggingface.co/nvidia/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-NVFP4) · [Upstream GGUF](https://huggingface.co/ggml-org/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-GGUF)

For the optional Nemotron trial, stop the other model first:

```powershell
.\Get-Models.ps1 -Model Nemotron
.\cuda\llama-server.exe --offline --model .\models\NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-NVFP4.gguf --alias nemotron-super --host 127.0.0.1 --port 9931 --no-webui-mcp-proxy --jinja --ctx-size 8192 --parallel 1 --flash-attn on --n-gpu-layers 999
```

Run the same assertions from a second terminal with `python .\compare.py nemotron-super http://127.0.0.1:9931/v1 --context 8192`.

The Surface's 128 GiB is shared across Windows and the GPU. Use the driver-reported GPU allocation and workload measurements when picking context, quantization and concurrency. Monitor with `nvidia-smi`. For concurrent smaller jobs, the 4080 Super can host a separate compact model while the Surface runs Flash Next.
