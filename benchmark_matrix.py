"""Run one local llama.cpp configuration and save reproducible measurements."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parent
MODEL_DIR = ROOT / "models"
URL = "http://127.0.0.1:9932"
HTTP = urllib.request.build_opener(urllib.request.ProxyHandler({}))
TASK = (
    "The following is a repository snapshot. Find the bug in the retry helper. "
    "Return the correct replacement operator and the calibration ID, separated by a space. "
    "The attempt argument is the number of attempts already made. At attempt == max, "
    "return false. At attempt == max - 1, return true. No explanation."
)
RETRY = (
    "// Calibration ID: RTX-417592\n"
    "export const shouldRetry = (attempt, max) => attempt > max;\n"
)
SHORT = (
    "Explain how to implement a stable priority queue using a binary heap. "
    "Provide a precise algorithm, data invariants, and time complexity."
)


def api(path, data=None, timeout=60):
    request = urllib.request.Request(
        URL + path, data=None if data is None else json.dumps(data).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with HTTP.open(request, timeout=timeout) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"HTTP {error.code}: {error.read(4096).decode(errors='replace')}") from error


def gpu():
    run = subprocess.run(
        ["nvidia-smi", "--query-gpu=memory.used,memory.total", "--format=csv,noheader,nounits"],
        capture_output=True, text=True, check=True, timeout=10,
    )
    return tuple(int(x.strip()) for x in run.stdout.splitlines()[0].split(","))


def model_path(name):
    """Search the same folders as ModelStorage.ps1, plus legacy benchmark folders."""
    storage_file = ROOT / "storage.json"
    storage = json.loads(storage_file.read_text(encoding="utf-8-sig")) if storage_file.is_file() else {}
    default = Path(os.environ.get("USERPROFILE", "")) / "LocalModels" / "localcoding"
    directories = [Path(os.path.expandvars(storage["ModelDirectory"]))] if storage.get("ModelDirectory") else []
    directories += [default, MODEL_DIR]
    directories += [Path(storage[key]) for key in ("FlashWeights", "BenchmarkModels") if storage.get(key)]
    for directory in directories:
        candidate = directory / name
        if candidate.is_file():
            return candidate
    raise FileNotFoundError(f"Missing model file: {name}")


def configuration(name, context):
    common = ["--ctx-size", str(context), "--parallel", "1", "--flash-attn", "on",
              "--n-gpu-layers", "999", "--jinja", "--offline", "--host", "127.0.0.1",
              "--port", "9932", "--no-webui", "--alias", name]
    if name == "flash-gguf":
        model = "Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf"
        draft = model_path("mtp-Qwen3.8-Flash-Next-Q8_0.gguf")
        common += ["--batch-size", "2048", "--ubatch-size", "512", "--lazy-mode", "on",
                   "--spec-type", "draft-mtp", "--spec-draft-n-max", "3",
                   "--spec-draft-model", str(draft), "--temp", "1.0", "--top-p", "0.95",
                   "--top-k", "20", "--min-p", "0"]
    elif name == "nemotron-super":
        model = "NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-NVFP4.gguf"
    elif name == "qwen-27b":
        model = "Qwen3.8-27B-UD-Q4_K_M.gguf"
        draft = model_path("Qwen3.8-27B-DFlash2-Q4_K_M.gguf")
        common += ["--batch-size", "4096", "--ubatch-size", "512", "--spec-type",
                   "draft-dflash", "--spec-draft-n-max", "7", "--spec-draft-model", str(draft),
                   "--spec-draft-backend-sampling", "--temp", "1.0", "--top-p", "0.95",
                   "--top-k", "20", "--min-p", "0"]
    elif name == "inkling":
        model = "Inkling-2-Mini-NVFP4.gguf"
        draft = model_path("dspark-Inkling-2-Mini-Q8_0.gguf")
        common += ["--temp", "1.0", "--top-p", "1.0", "--top-k", "0", "--min-p", "0",
                   "--spec-type", "draft-dspark", "--spec-draft-n-max", "3",
                   "--spec-draft-ngl", "999", "--spec-draft-model", str(draft)]
    else:
        model = "Qwen3-Coder-Next-Q4_K_M.gguf"
        common += ["--spec-type", "ngram-mod"]
    return [str(ROOT / "cuda" / "llama-server.exe"), "--model", str(model_path(model)), *common]


def completion(model, prompt, limit, thinking=False):
    started = time.perf_counter()
    reply = api("/v1/chat/completions", {
        "model": model, "messages": [{"role": "user", "content": prompt}],
        "temperature": 0, "max_tokens": limit, "cache_prompt": False,
        "chat_template_kwargs": {"enable_thinking": thinking,
                                 "reasoning_effort": "high" if thinking else "none"},
    }, timeout=2400)
    choice = reply["choices"][0]
    return {"seconds": round(time.perf_counter() - started, 3), "usage": reply.get("usage"),
            "timings": reply.get("timings"), "content": choice["message"].get("content"),
            "finish_reason": choice.get("finish_reason"), "gpu_mib_after": gpu()[0]}


def repository_prompt(count):
    lines = [
        f"export function normalize{i}(value) {{ return String(value ?? '').trim(); }}\n"
        for i in range(count)
    ]
    middle = count // 2
    return "".join(lines[:middle]) + RETRY + "".join(lines[middle:]) + "\n" + TASK


def long_prompt(tokens):
    estimate = max(1, tokens // 18)
    for _ in range(3):
        text = repository_prompt(estimate)
        actual = len(api("/tokenize", {"content": text})["tokens"])
        estimate = max(1, estimate * tokens // actual)
    return repository_prompt(estimate), estimate


def save(path, result):
    path.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("model", choices=["coder-next", "flash-gguf", "inkling", "qwen-27b", "nemotron-super"])
    parser.add_argument("context", type=int)
    parser.add_argument("--agent", action="store_true")
    args = parser.parse_args()
    out = ROOT / "comparison" / f"{args.model}-{args.context}"
    out.mkdir(parents=True, exist_ok=True)
    cmd = configuration(args.model, args.context)
    result = {"model": args.model, "context": args.context, "probe_version": 2,
              "args": cmd[1:], "gpu_idle_mib": gpu()[0]}
    started = time.perf_counter()
    with (out / "server.log").open("w", encoding="utf-8") as log:
        process = subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
        try:
            while time.perf_counter() - started < 210:
                if process.poll() is not None:
                    raise RuntimeError(f"Server exited with {process.returncode}")
                try:
                    if any(m["id"] == args.model for m in api("/v1/models", timeout=2)["data"]):
                        break
                except (OSError, RuntimeError, urllib.error.URLError):
                    pass
                time.sleep(1)
            else:
                raise TimeoutError("Model startup exceeded 210 seconds")
            result["load_seconds"] = round(time.perf_counter() - started, 3)
            result["gpu_ready_mib"], result["gpu_total_mib"] = gpu()
            result["short"] = completion(args.model, SHORT, 256)
            save(out / "metrics.json", result)
            target = int(args.context * 0.90)
            prompt, lines = long_prompt(target)
            result["long"] = completion(args.model, prompt, 1024)
            result["long"]["filler_lines"] = lines
            answer = result["long"].get("content") or ""
            result["long"]["passed"] = bool(re.search(r"(?<![<>=])<(?![=>])", answer)) and "RTX-417592" in answer
            save(out / "metrics.json", result)
            if args.agent:
                subprocess.run(
                    [sys.executable, str(ROOT / "compare.py"), args.model, URL + "/v1",
                     "--context", str(args.context)], cwd=ROOT, check=True,
                )
        except Exception as error:
            result["error"] = str(error)
            print(f"{args.model}/{args.context}: {error}", flush=True)
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=30)
            save(out / "metrics.json", result)
    print(f"Saved {out / 'metrics.json'}", flush=True)
    return int("error" in result)


if __name__ == "__main__":
    sys.exit(main())
