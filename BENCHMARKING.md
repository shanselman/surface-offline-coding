# Benchmark procedure

Run on Windows ARM64 after restoring the runtime and models with `Setup.ps1`. The Windows CUDA benchmark serves only on loopback, port 9932. Stop the regular inference server and any other GPU inference before starting.

```powershell
.\Get-Models.ps1 -Model Qwen27
.\Get-Models.ps1 -Model Nemotron
.\Run-Matrix.ps1 -Suite Context
.\Run-Matrix.ps1 -Suite Challengers
```

Run `python .\benchmark_matrix.py flash-gguf 65536` to repeat an individual configuration. Other accepted IDs are `coder-next`, `inkling`, `qwen-27b`, and `nemotron-super`. `flash-gguf`, `coder-next` and `inkling` use the launcher settings. Use context `262144` for the 256K probe; at that size each run takes 5–12 minutes. The challenges use one request slot. The Qwen3.8-27B test uses the exact pinned Q4_K_M target and DFlash2 draft from the NVIDIA recipe. The 120B Nemotron starts at 8K using the upstream NVFP4 GGUF. Both are text-only tests. Model revisions, byte counts and checksums are in `models.json`.

The standard short request asks for a stable priority queue algorithm and caps generation at 256 tokens. Decode rate comes from llama.cpp timings. The long request inserts a buggy retry condition and calibration ID halfway into generated JavaScript, at approximately 90% of the configured context. The score requires the correct operator and ID. The long workload is a synthetic probe. Each configuration sees roughly the same fraction of its context, so the long-prompt latencies reflect different input lengths.

The optional OpenCode portion uses three fresh JavaScript projects with deterministic assertions. `compare.py` starts each task with an untouched fixture, captures tool events, then independently runs the assertions. The agent limit is 240 seconds per task. A timeout and a failing patch are recorded independently in the report when the patch can be replayed.

## Decode speed presets

`python .\benchmark_speed.py coder coder-ngram inkling inkling-dspark3` starts each named preset on port 9932 and measures decode speed for two workloads: writing a new module and returning a whole file with a small edit. The edit workload rewards speculation that copies from the prompt. Use `--help` to list presets. Results append to `comparison\speed.jsonl`. Sampling uses each model's recommended settings, so runs vary; compare medians over at least three repeats.

## Experimental TensorFold path

Use the [pinned native ARM64 release](https://github.com/edisonchan/Qwen3.8-Flash-Next-Single-DGX-Spark-TensorFold-RTX-Spark/releases/tag/2026.11.22-1805) with [NVIDIA Flash Next FP4 Local](https://huggingface.co/nvidia/Qwen3.8-Flash-Next-FP4-Local/tree/b9ce18a6887e18c089fdea8509a33e63429a3300). The 21 tensor shards plus metadata require about 95.2 GiB of disk. In the extracted release, use the download script with `-Source hf -HfRevision b9ce18a6887e18c089fdea8509a33e63429a3300 -TargetDir <local-checkpoint-directory>`.

The benchmark used `Qwen3.8-Flash-Next-Windows-ARM64-v1.2.7-win1.zip` with SHA-256 `bbd6566b49a3b7c79eaa9988b63dafe61090b1ca6a65a44a2a5187c61afb06e9`.

Start the engine with these environment settings before invoking its `start.ps1`:

```powershell
$env:MODEL_DIR = '<local-checkpoint-directory>'
$env:HOST = '127.0.0.1'
$env:PORT = '9932'
$env:SERVED_NAME = 'flash-fp4'
$env:CONTEXT = '32768'
$env:PARALLEL = '1'
$env:MAX_TOKENS = '4096'
$env:THINKING = '0'
$env:VISION = '0'
$env:PDF = '0'
$env:VIDEO = '0'
$env:DRAFTS = '1'
$env:KV_DTYPE = 'fp8'
.\start.ps1
```

In the benchmarking repo, run `python .\benchmark_tensorfold.py` after the Flash GGUF 32K run. It reuses the same synthetic source text. TensorFold decode is estimated from streamed output and API usage. Its startup launcher checks free CUDA memory and Windows commit headroom independently. Keep the checks active, then use the release's `stop.ps1` when finished.

## Reporting

For the Basalt versus llama.cpp comparisons, see [Qwen4 results](BASALT.md#qwen4-results) and [Flash Next results](BASALT.md#flash-next-results).

Raw results appear under the ignored `comparison/` directory. Keep raw logs private because file locations may appear in tool traces. A shareable result should state Windows build, architecture, driver, runtime versions, loaded context, GPU allocation, and model revision. Report samples, failure modes, and whether a rate is server-reported or measured at the client. Keep synthetic fixture accuracy separate from claims about real repositories.
