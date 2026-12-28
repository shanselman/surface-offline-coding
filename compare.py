import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parent
TASKS = [
    (
        "nested-ranges",
        {"merge.mjs": """export function merge(ranges) {
  return ranges.sort((a,b) => a[0]-b[0]).reduce((out, row) => {
    const last = out.at(-1)
    if (last && row[0] < last[1]) last[1] = row[1]
    else out.push(row)
    return out
  }, [])
}
"""},
        "Fix merge.mjs. Merge overlapping or touching inclusive ranges, sort by start, and never mutate or share array references with the input. Preserve empty-input behavior.",
        """import {merge} from './merge.mjs';
const src=[[9,10],[2,7],[3,4],[7,9],[-3,-1]];
assert.deepEqual(merge(src),[[-3,-1],[2,10]]);
assert.deepEqual(src,[[9,10],[2,7],[3,4],[7,9],[-3,-1]]);
merge(src)[0][0]=0; assert.equal(src[4][0],-3);
assert.deepEqual(merge([]),[]);
assert.deepEqual(merge([[1,8],[1,2],[9,9]]),[[1,8],[9,9]]);
""",
    ),
    (
        "async-cache",
        {"cache.mjs": """export function memo(load) {
  const byKey = new Map()
  return async key => {
    if (!byKey.has(key)) byKey.set(key, await load(key))
    return byKey.get(key)
  }
}
"""},
        "Fix cache.mjs. Calls with the same key must share in-flight work and cache successful results, including undefined. A failed load must be evicted so the next call retries. Different keys are independent. Support synchronous and asynchronous loaders.",
        """import {memo} from './cache.mjs';
let calls=0, release;
const read=memo(async k=>{calls++; if(k==='x') await new Promise(r=>release=r); return k==='x' ? undefined:k});
const x=read('x'), y=read('x'); assert.equal(await read('y'),'y');
assert.equal(calls,2); release(); await Promise.all([x,y]);
assert.equal(await read('x'),undefined); assert.equal(calls,2);
let failures=0; const fail=memo(()=>{if(!failures++) throw Error('once'); return 5});
await assert.rejects(async()=>fail('a'),/once/); assert.equal(await fail('a'),5);
let attempts=0; const retry=memo(async()=>{if(!attempts++) throw Error('async'); return 9});
const results=await Promise.allSettled([retry('a'),retry('a')]);
assert.deepEqual(results.map(x=>x.status),['rejected','rejected']); assert.equal(attempts,1);
assert.equal(await retry('a'),9);
""",
    ),
    (
        "inventory-ledger",
        {
            "ledger.mjs": """export function add(stock, sku, change) {
  stock.set(sku, (stock.get(sku) || 0) + change)
}
""",
            "inventory.mjs": """import {add} from './ledger.mjs';
export function apply(stock, changes) {
  for(const {sku, change} of changes) {
    add(stock,sku,change)
    if(stock.get(sku)<0) return false
  }
  return true
}
""",
        },
        "Implement atomic inventory updates in inventory.mjs and ledger.mjs as needed. Return false and leave the Map untouched if any row has a blank or non-string SKU, a non-safe-integer change, a negative intermediate balance or an unsafe resulting balance. Apply valid rows in order, preserve the original Map object, and delete SKUs whose resulting balance is zero. Keep the apply API.",
        """import {apply} from './inventory.mjs';
const s=new Map([['a',3],['b',2]]);
assert.equal(apply(s,[{sku:'a',change:-3},{sku:'c',change:4}]),true);
assert.deepEqual([...s],[['b',2],['c',4]]);
assert.equal(apply(s,[{sku:'b',change:1},{sku:'c',change:-5},{sku:'c',change:5}]),false);
assert.deepEqual([...s],[['b',2],['c',4]]);
for(const row of [{sku:' ',change:1},{sku:3,change:1},{sku:'b',change:0.5},{sku:'b',change:Infinity},{sku:'b',change:Number.MAX_SAFE_INTEGER}]) {
 assert.equal(apply(s,[{sku:'c',change:1},row]),false);
 assert.deepEqual([...s],[['b',2],['c',4]]);
}
assert.equal(apply(s,[{sku:'b',change:-2},{sku:'b',change:3}]),true);
assert.equal(s.get('b'),3);
""",
    ),
]


# Thinking models such as Qwen4 can spend more than 4096 tokens reasoning before their first edit.
def model_output_limit(model):
    bundled = json.loads((ROOT / "opencode.json").read_text(encoding="utf-8-sig"))
    for provider in bundled.get("provider", {}).values():
        limit = provider.get("models", {}).get(model, {}).get("limit", {})
        if "output" in limit:
            return limit["output"]
    return 4096


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("model")
    parser.add_argument("endpoint")
    parser.add_argument("--context", type=int, default=32768)
    parser.add_argument("--output", type=int,
                        help="output token limit; defaults to the model's limit in opencode.json, else 4096")
    args = parser.parse_args()
    output = ROOT / "comparison" / args.model
    output.mkdir(parents=True, exist_ok=True)
    config = json.loads((ROOT / "opencode.lan.json").read_text(encoding="utf-8-sig"))
    alias = f"surface/{args.model}"
    config["model"] = config["small_model"] = alias
    config["provider"]["surface"]["options"]["baseURL"] = args.endpoint
    models = config["provider"]["surface"]["models"]
    models[args.model] = models.pop("qwen3-coder-next")
    models[args.model]["limit"]["context"] = args.context
    models[args.model]["limit"]["output"] = args.output or model_output_limit(args.model)
    config_path = output / "config.json"
    config_path.write_text(json.dumps(config), encoding="utf-8")
    env = dict(os.environ, OPENCODE_CONFIG=str(config_path), OPENCODE_DISABLE_MODELS_FETCH="1",
               OPENCODE_DISABLE_AUTOUPDATE="1", OPENCODE_DISABLE_LSP_DOWNLOAD="1")
    for name, files, prompt, tests in TASKS:
        # Outside the checkout, so OpenCode doesn't merge the repo's opencode.json (port 9931) over this config.
        with tempfile.TemporaryDirectory(prefix=f"{name}-") as directory:
            project = Path(directory)
            for file, contents in files.items():
                (project / file).write_text(contents, encoding="utf-8")
            started = time.monotonic()
            with (output / f"{name}.jsonl").open("w", encoding="utf-8") as log:
                try:
                    run = subprocess.run(
                        [str(ROOT / "opencode" / "opencode.exe"), "run", "--pure",
                         "--format", "json", "--model", alias, prompt + " Edit the project files."],
                        cwd=project, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=240)
                    code = run.returncode
                except subprocess.TimeoutExpired:
                    code = 124
            elapsed = time.monotonic() - started
            test = project / "verify.mjs"
            test.write_text("import assert from 'node:assert/strict';\n" + tests, encoding="utf-8")
            result = subprocess.run(["node.exe", str(test)], cwd=project, capture_output=True,
                                    text=True, timeout=10)
            record = dict(task=name, passed=code == 0 and result.returncode == 0,
                          seconds=round(elapsed, 2), agent_exit=code, test_exit=result.returncode,
                          test_error=result.stderr)
            (output / f"{name}.result.json").write_text(json.dumps(record, indent=2), encoding="utf-8")
            print(json.dumps(record), flush=True)


if __name__ == "__main__":
    main()
