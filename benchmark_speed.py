"""Compare decode speed of launcher presets on a write workload and a copy-heavy edit workload."""
import argparse
import json
import statistics
import subprocess
import sys
import time

from benchmark_matrix import ROOT, api, gpu, model_path

FLASH = ["--batch-size", "2048", "--ubatch-size", "512", "--lazy-mode", "on",
         "--temp", "1.0", "--top-p", "0.95", "--top-k", "20", "--min-p", "0"]
INKLING = ["--temp", "1.0", "--top-p", "1.0", "--top-k", "0", "--min-p", "0"]


def flash_mtp(n):
    return ["--spec-draft-n-max", str(n), "--spec-draft-model",
            str(model_path("mtp-Qwen3.8-Flash-Next-Q8_0.gguf"))]


def dspark(n):
    return ["--spec-draft-n-max", str(n), "--spec-draft-ngl", "999", "--spec-draft-model",
            str(model_path("dspark-Inkling-2-Mini-Q8_0.gguf"))]


PRESETS = {
    "coder": ("Qwen3-Coder-Next-Q4_K_M.gguf", lambda: []),
    "coder-ngram": ("Qwen3-Coder-Next-Q4_K_M.gguf", lambda: ["--spec-type", "ngram-mod"]),
    "flash-mtp3": ("Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf",
                   lambda: FLASH + ["--spec-type", "draft-mtp"] + flash_mtp(3)),
    "flash-mtp2": ("Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf",
                   lambda: FLASH + ["--spec-type", "draft-mtp"] + flash_mtp(2)),
    "flash-mtp3-ngram": ("Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf",
                         lambda: FLASH + ["--spec-type", "draft-mtp,ngram-mod"] + flash_mtp(3)),
    "inkling": ("Inkling-2-Mini-NVFP4.gguf", lambda: INKLING),
    "inkling-ngram": ("Inkling-2-Mini-NVFP4.gguf", lambda: INKLING + ["--spec-type", "ngram-mod"]),
    "inkling-dspark2": ("Inkling-2-Mini-NVFP4.gguf",
                        lambda: INKLING + ["--spec-type", "draft-dspark"] + dspark(2)),
    "inkling-dspark3": ("Inkling-2-Mini-NVFP4.gguf",
                        lambda: INKLING + ["--spec-type", "draft-dspark"] + dspark(3)),
    "inkling-dspark4": ("Inkling-2-Mini-NVFP4.gguf",
                        lambda: INKLING + ["--spec-type", "draft-dspark"] + dspark(4)),
    "inkling-dspark3-ngram": ("Inkling-2-Mini-NVFP4.gguf",
                              lambda: INKLING + ["--spec-type", "draft-dspark,ngram-mod"] + dspark(3)),
    "inkling-dspark2-ngram": ("Inkling-2-Mini-NVFP4.gguf",
                              lambda: INKLING + ["--spec-type", "draft-dspark,ngram-mod"] + dspark(2)),
}

WRITE = ("Write a complete JavaScript module implementing an LRU cache class with get, set, "
         "delete, has, size and a TTL option per entry, plus a short usage example. Code only.")


def source_file():
    parts = []
    for i in range(24):
        parts.append(
            f"export function parseRecord{i}(line) {{\n"
            f"  const fields = line.split(',').map((field) => field.trim());\n"
            f"  if (fields.length < {3 + i % 4}) {{\n"
            f"    throw new Error('Record {i} needs at least {3 + i % 4} fields');\n"
            f"  }}\n"
            f"  return {{ id: Number(fields[0]), name: fields[1], score: Number(fields[2]) * {i + 1} }};\n"
            f"}}\n"
        )
    return "\n".join(parts)


EDIT = ("Rename parseRecord7 to parseInventoryRecord everywhere and make it return score rounded "
        "with Math.round. Reply with the complete updated file and nothing else.\n\n```js\n"
        + source_file() + "```")


def request(alias, prompt, limit):
    reply = api("/v1/chat/completions", {
        "model": alias, "messages": [{"role": "user", "content": prompt}],
        "max_tokens": limit, "cache_prompt": False,
        "chat_template_kwargs": {"enable_thinking": False},
    }, timeout=900)
    timings = reply["timings"]
    return {"tok_s": round(timings["predicted_per_second"], 1), "tokens": timings["predicted_n"],
            "draft": timings.get("draft_n", 0), "accepted": timings.get("draft_n_accepted", 0)}


def run(preset, context, repeats):
    model, extra = PRESETS[preset]
    cmd = [str(ROOT / "cuda" / "llama-server.exe"), "--model", str(model_path(model)),
           "--alias", preset, "--ctx-size", str(context), "--parallel", "1", "--flash-attn", "on",
           "--n-gpu-layers", "999", "--jinja", "--offline", "--host", "127.0.0.1", "--port", "9932",
           "--no-webui", *extra()]
    log = (ROOT / "comparison" / f"speed-{preset}.log").open("w", encoding="utf-8")
    process = subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    try:
        deadline = time.time() + 300
        while True:
            if process.poll() is not None or time.time() > deadline:
                raise RuntimeError(f"{preset} failed to start; see {log.name}")
            try:
                if api("/health", timeout=2).get("status") == "ok":
                    break
            except Exception:
                time.sleep(1)
        result = {"preset": preset, "context": context, "gpu_mib": gpu()[0]}
        for name, prompt in (("write", WRITE), ("edit", EDIT)):
            runs = [request(preset, prompt, 1024) for _ in range(repeats)]
            result[name] = {"median_tok_s": statistics.median(r["tok_s"] for r in runs), "runs": runs}
        return result
    finally:
        process.terminate()
        process.wait(timeout=30)
        log.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("presets", nargs="+", choices=sorted(PRESETS))
    parser.add_argument("--context", type=int, default=32768)
    parser.add_argument("--repeats", type=int, default=3)
    args = parser.parse_args()
    (ROOT / "comparison").mkdir(exist_ok=True)
    for preset in args.presets:
        result = run(preset, args.context, args.repeats)
        with (ROOT / "comparison" / "speed.jsonl").open("a", encoding="utf-8") as out:
            out.write(json.dumps(result) + "\n")
        print(f"{preset}: write {result['write']['median_tok_s']} tok/s, "
              f"edit {result['edit']['median_tok_s']} tok/s, GPU {result['gpu_mib']} MiB", flush=True)


if __name__ == "__main__":
    sys.exit(main())
