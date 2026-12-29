import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parent
# Version 3 added the last sentence of the nested-ranges prompt. Before that, models could fairly merge [1,8] with [9,9].
PROMPTS = 3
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
        "Fix merge.mjs. Merge overlapping or touching inclusive ranges, sort by start, and never mutate or share array references with the input. Preserve empty-input behavior. "
        "Ranges touch only when they share an endpoint, so [1,8] and [9,9] stay separate.",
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


# The caller (LocalCoding.ps1) sets the environment that points each agent at the local model.
def command(agent, prompt):
    if agent == "Copilot":
        return [str(ROOT / "copilot" / "copilot.exe"), "--no-auto-update", "--no-custom-instructions", "--output-format", "json",
                "--allow-tool", "write", "--deny-tool", "shell", "--no-ask-user", "-p", prompt]
    return [str(ROOT / "opencode" / "opencode.exe"), "run", "--pure", "--format", "json",
            "--model", "surface/" + os.environ["COPILOT_MODEL"], prompt]


def main():
    parser = argparse.ArgumentParser(description="Give a local model three small bugs to fix, then test its edits.")
    parser.add_argument("model")
    parser.add_argument("--agent", choices=["OpenCode", "Copilot"], default="OpenCode")
    parser.add_argument("--tasks", nargs="+", choices=[task[0] for task in TASKS], default=[task[0] for task in TASKS])
    parser.add_argument("--timeout", type=int, default=240)
    args = parser.parse_args()
    if "OPENCODE_CONFIG_CONTENT" not in os.environ:
        parser.exit(2, "Start this with: LocalCoding.cmd benchmark <id> -CodingTasks\n")
    output = ROOT / "comparison" / f"{args.model}-{args.agent}"
    output.mkdir(parents=True, exist_ok=True)
    config = json.loads(os.environ["OPENCODE_CONFIG_CONTENT"])
    config["permission"]["bash"] = "deny"
    env = dict(os.environ, OPENCODE_CONFIG_CONTENT=json.dumps(config))
    tasks = {task[0]: task for task in TASKS}
    for name, files, prompt, tests in (tasks[name] for name in args.tasks):
        # Outside the checkout, so the agents don't read this repository's files or instructions.
        with tempfile.TemporaryDirectory(prefix=f"{name}-", ignore_cleanup_errors=True) as directory:
            project = Path(directory)
            for file, contents in files.items():
                (project / file).write_text(contents, encoding="utf-8")
            started = time.monotonic()
            with (output / f"{name}.jsonl").open("w", encoding="utf-8") as log:
                try:
                    run = subprocess.run(command(args.agent, prompt + " Edit the project files."), cwd=project, env=env,
                                         stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, timeout=args.timeout)
                    code = run.returncode
                except subprocess.TimeoutExpired:
                    code = 124
            elapsed = time.monotonic() - started
            test = project / "verify.mjs"
            test.write_text("import assert from 'node:assert/strict';\n" + tests, encoding="utf-8")
            # OpenCode contains the Bun JavaScript runtime, so this needs no Node.js.
            check = [str(ROOT / "opencode" / "opencode.exe"), "run", str(test)]
            try:
                result = subprocess.run(check, cwd=project, env=dict(os.environ, BUN_BE_BUN="1"), capture_output=True, text=True, timeout=30)
            except subprocess.TimeoutExpired:
                result = subprocess.CompletedProcess(check, 1, "", "The edited code did not finish within 30 seconds.")
            record = dict(prompts=PROMPTS, model=args.model, agent=args.agent, task=name, passed=code == 0 and result.returncode == 0,
                          seconds=round(elapsed, 1), agent_exit=code, test_exit=result.returncode, test_error=result.stderr[-2000:])
            with (ROOT / "comparison" / "coding.jsonl").open("a", encoding="utf-8") as out:
                out.write(json.dumps(record) + "\n")
            why = "" if record["passed"] else " (time limit)" if code == 124 else " (the edit fails its tests)" if result.returncode else f" (agent exit {code})"
            print(f"{'PASS' if record['passed'] else 'FAIL'}  {args.agent:9} {name:17} {elapsed:6.1f} s{why}", flush=True)
    print("Details are in " + str(output))


if __name__ == "__main__":
    main()
