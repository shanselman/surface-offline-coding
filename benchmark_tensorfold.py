"""Measure the TensorFold variant using the same inputs and client-side streaming."""
import json
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

from benchmark_matrix import HTTP, ROOT, SHORT, URL, api, gpu, repository_prompt, save


def stream(model, prompt, limit, **options):
    request = urllib.request.Request(URL + "/v1/chat/completions", headers={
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
            "finish_reason": finish, "gpu_mib_after": gpu()[0],
            "timings": timings, "stream_done": done}


def main():
    out = ROOT / "comparison" / "flash-fp4-32768"
    out.mkdir(parents=True, exist_ok=True)
    model = api("/v1/models")["data"][0]["id"]
    if model != "flash-fp4":
        raise RuntimeError(f"Unexpected endpoint model: {model}")
    baseline = ROOT / "comparison" / "flash-gguf-32768" / "metrics.json"
    prior = json.loads(baseline.read_text(encoding="utf-8"))
    lines = prior["long"]["filler_lines"]
    result = {"model": model, "context": 32768, "probe_version": 2,
              "gpu_ready_mib": gpu()[0], "gpu_total_mib": gpu()[1]}
    try:
        result["short"] = stream(model, SHORT, 256)
        save(out / "metrics.json", result)
        result["long"] = stream(model, repository_prompt(lines), 128)
        result["long"]["filler_lines"] = lines
        answer = result["long"]["content"]
        result["long"]["passed"] = bool(re.search(r"(?<![<>=])<(?![=>])", answer)) and "RTX-417592" in answer
        save(out / "metrics.json", result)
        subprocess.run([sys.executable, str(ROOT / "compare.py"), model, URL + "/v1"],
                       cwd=ROOT, check=True)
    except Exception as error:
        result["error"] = str(error)
        raise
    finally:
        save(out / "metrics.json", result)


if __name__ == "__main__":
    main()
