"""Time one new long prompt against a running local model, and check that it found the bug hidden halfway through."""
import argparse
import json
from datetime import datetime
from pathlib import Path
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parent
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


def repository_prompt(count):
    lines = [
        f"export function normalize{i}(value) {{ return String(value ?? '').trim(); }}\n"
        for i in range(count)
    ]
    middle = count // 2
    return "".join(lines[:middle]) + RETRY + "".join(lines[middle:]) + "\n" + TASK


def stream(url, model, prompt, limit, **options):
    request = urllib.request.Request(url + "/v1/chat/completions", headers={
        "Content-Type": "application/json",
    }, data=json.dumps({
        "model": model, "messages": [{"role": "user", "content": prompt}],
        "temperature": 0, "max_tokens": limit, "stream": True,
        "stream_options": {"include_usage": True},
        **options,
    }).encode())
    started = time.perf_counter()
    first = last = None
    usage = finish = timings = None
    done = False
    text = []
    try:
        response = HTTP.open(request, timeout=900)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"HTTP {error.code}: {error.read(4096).decode(errors='replace')}") from error
    with response:
        for line in response:
            if not line.startswith(b"data:"):
                continue
            data = line[5:].strip()
            if data == b"[DONE]":
                done = True
                break
            event = json.loads(data)
            if "error" in event:
                raise RuntimeError(f"Streaming error: {event['error']}")
            usage = event.get("usage") or usage
            timings = event.get("timings") or timings
            for choice in event.get("choices", []):
                finish = choice.get("finish_reason") or finish
                delta = choice.get("delta", {})
                content = delta.get("content")
                if content:
                    text.append(content)
                if content or delta.get("reasoning_content"):
                    last = time.perf_counter()
                    first = first or last
    elapsed = time.perf_counter() - started
    tokens = (usage or {}).get("completion_tokens", 0)
    rate = (tokens - 1) / (last - first) if tokens > 1 and last and first and last > first else None
    return {"seconds": round(elapsed, 3), "ttft_seconds": round(first - started, 3) if first else None,
            "client_decode_tps": rate, "usage": usage, "content": "".join(text),
            "finish_reason": finish, "timings": timings, "stream_done": done}


def score_planted_fact(content):
    expected = r"\s*<\s+RTX-417592\s*"
    plain = re.sub(r"`([^`\r\n]+)`", r"\1", content)
    return {
        "planted_fact_passed": bool(re.fullmatch(expected, plain)),
        "planted_fact_exact_format_passed": bool(re.fullmatch(expected, content)),
    }


def gpu():
    run = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.used,memory.total,driver_version", "--format=csv,noheader,nounits"],
                         capture_output=True, text=True, check=True, timeout=10)
    name, used, total, driver = run.stdout.splitlines()[0].split(", ")
    return {"gpu": name, "gpu_used_gb": round(int(used) / 1024, 1), "gpu_total_gb": round(int(total) / 1024, 1), "driver": driver}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", help="the name the server reports, e.g. qwen4-basalt")
    parser.add_argument("url", help="e.g. http://127.0.0.1:9932")
    parser.add_argument("--lines", type=int, default=1778, help="1778 is about 32K tokens, 3502 about 64K, 5946 about 112K")
    parser.add_argument("--choice", required=True, help="catalog id, used to find the published numbers")
    args = parser.parse_args()

    # A different first line each time, so the server can't reuse an earlier run's work.
    prompt = f"// Run {uuid.uuid4()}\n" + repository_prompt(args.lines)
    result = stream(args.url, args.model, prompt, 16384, temperature=1.0, top_p=0.95, top_k=20, min_p=0,
                    chat_template_kwargs={"enable_thinking": True, "reasoning_effort": "high"})
    usage = result["usage"] or {}
    cached = (usage.get("prompt_tokens_details") or {}).get("cached_tokens")
    if cached is None:
        cached = (result["timings"] or {}).get("cache_n")
    if not (result["stream_done"] and result["ttft_seconds"] and result["finish_reason"] and result["client_decode_tps"]):
        sys.exit("The reply was incomplete, so there is no result. Run it again.")
    if cached is None or cached > 64:
        sys.exit(f"The server reused {cached} tokens from an earlier prompt, so this is not a cold result. Run it again.")

    row = {"time": datetime.now().isoformat(timespec="seconds"), "choice": args.choice, "prompt_tokens": usage["prompt_tokens"],
           "first_token_seconds": result["ttft_seconds"], "tokens_per_second": round(result["client_decode_tps"], 1),
           "output_tokens": usage["completion_tokens"], "cached_tokens": cached, **score_planted_fact(result["content"]), **gpu()}
    folder = ROOT / "comparison"
    folder.mkdir(exist_ok=True)
    with (folder / "results.jsonl").open("a", encoding="utf-8") as out:
        out.write(json.dumps(row) + "\n")
    (folder / f"cold-{args.choice}-{args.lines}.json").write_text(json.dumps({**row, "answer": result["content"]}, indent=2), encoding="utf-8")

    catalog = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
    published = next(c for c in catalog["choices"] if c["id"] == args.choice)["published"]
    size = {1778: "32K", 5946: "112K"}.get(args.lines)
    first, speed = published.get(f"firstToken{size}", "-"), published.get(f"tokensPerSecond{size}", "-")
    print(f"\n{'':28}{'This PC':>12}{'Published*':>12}")
    print(f"{'Wait for the first word (s)':28}{row['first_token_seconds']:>12.1f}{first:>12}")
    print(f"{'Writing speed (tokens/s)':28}{row['tokens_per_second']:>12.1f}{speed:>12}")
    print(f"{'Found the hidden bug':28}{'yes' if row['planted_fact_passed'] else 'no':>12}")
    if not row["planted_fact_passed"]:
        print(f"  Expected: < RTX-417592   It answered: {' '.join(result['content'].split())[:200]}")
    print(f"* {usage['prompt_tokens']:,}-token prompt here; published numbers are medians from a 128 GB Surface with 80 GB for the GPU.")
    print("Saved to comparison\\results.jsonl")


if __name__ == "__main__":
    main()
