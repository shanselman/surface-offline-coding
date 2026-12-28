"""Probe one cold request against the single model on the loopback trial port 9932."""
import argparse
import json
import re
import sys

from benchmark_matrix import SHORT, TASK, api, repository_prompt
from benchmark_tensorfold import stream


def score_planted_fact(content):
    expected = r"\s*<\s+RTX-417592\s*"
    plain = re.sub(r"`([^`\r\n]+)`", r"\1", content)
    return {
        "planted_fact_passed": bool(re.fullmatch(expected, plain)),
        "planted_fact_exact_format_passed": bool(re.fullmatch(expected, content)),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", help="the alias the server reports, e.g. qwen4-basalt")
    parser.add_argument("workload", choices=["smoke", "chat", "code"])
    parser.add_argument("--lines", type=int, help="filler lines, identical for both servers")
    args = parser.parse_args()
    if args.workload != "smoke" and (args.lines is None or args.lines < 1):
        parser.error("--lines must be positive for chat and code")
    if [row["id"] for row in api("/v1/models")["data"]] != [args.model]:
        raise RuntimeError(f"Expected only {args.model} on the trial endpoint")

    prompt = SHORT
    if args.workload != "smoke":
        prompt = repository_prompt(args.lines)
        if args.workload == "chat":
            prompt = prompt.removesuffix(TASK) + SHORT
    result = stream(
        args.model, prompt, 256 if args.workload == "smoke" else 16384,
        cache_prompt=False, temperature=1.0, top_p=0.95, top_k=20, min_p=0,
        chat_template_kwargs={"enable_thinking": True, "reasoning_effort": "high"},
    )
    usage = result["usage"] or {}
    cached = (usage.get("prompt_tokens_details") or {}).get("cached_tokens")
    if cached is None:
        cached = (result["timings"] or {}).get("cache_n")
    result.update(model=args.model, workload=args.workload, filler_lines=args.lines, cached_tokens=cached)
    if usage.get("prompt_tokens") and result["ttft_seconds"]:
        # This includes request overhead and first-token generation; it is not raw prefill.
        result["effective_prompt_tps"] = round(usage["prompt_tokens"] / result["ttft_seconds"], 1)
    if args.workload == "code":
        result.update(score_planted_fact(result["content"]))
    result["valid_stream"] = bool(result["stream_done"] and result["ttft_seconds"]
                                  and result["finish_reason"] and usage.get("completion_tokens"))
    print(json.dumps(result), flush=True)
    if not result["valid_stream"] or (args.workload != "smoke" and
                                     (cached != 0 or not usage.get("prompt_tokens"))):
        sys.exit("Invalid or unverified cold sample; do not score it.")


if __name__ == "__main__":
    main()
