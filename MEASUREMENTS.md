# Measurements

These are the measurements behind the table in the [README](README.md), all from one 128 GB Surface. It gave 80 GB to the GPU unless a section says 64. Other Surface sizes have not been measured. "Launcher" below means the setup scripts this repository had before `LocalCoding.cmd`; the engine settings are the same unless a section says otherwise.

Flash Next is [no longer in the menu](#flash-next-taken-off-the-menu). Its results stay here as history.

## Basalt 0.12.0 (current)

Measured 2026-12-29 on Windows ARM64 build 28000, driver 621.47, OpenCode 1.19.6 and Copilot CLI 1.0.129, with 64 GB given to the GPU and the PC plugged in. Speeds are the median of three runs (range in brackets), each on a fresh server with nothing cached. The replies are only about 90 to 600 tokens long, so tokens/s is noisy.

| 128K context | First word, 32K prompt | Tokens/s | First word, 112K prompt | Tokens/s | Peak GPU memory |
| --- | ---: | ---: | ---: | ---: | ---: |
| Qwen4 | 4.7 s (4.7 to 4.8) | 185 (139 to 191) | 16.3 s (16.3 to 16.5) | 166 (144 to 175) | 26.1 GB |
| Qwen4 (small) | 7.9 s (7.7 to 7.9) | 166 (156 to 172) | 25.4 s (25.2 to 25.5) | 171 (157 to 172) | 25.1 GB |
| Muse Glimmer | 9.9 s (9.9 to 10.3) | 59 (58 to 79) | 46.6 s (45.0 to 48.6) | 54 (48 to 55) | 20.6 GB |
| Flash Next | 16.0 s (14.9 to 16.5) | 72 (70 to 83) | 53.3 s (52.9 to 54.7) | 71 (70 to 73) | 61.3 GB |

Muse Glimmer was measured on 2026-12-29 and 12-31. It counts the same two texts as fewer tokens, about 27,700 and 94,400. With a longer text of 112,200 tokens it took 59 and 64 s to the first word, wrote 42 and 46 tokens/s, and found the hidden bug both times.

The small model uses more memory when there is room. The menu's 18 GB for it is with Basalt held to a small budget, [measured on 0.11.0](#qwen4-small-and-smaller-surfaces).

| 256K context, one new prompt of about 239,000 tokens | Found the bug | First word | Tokens/s | Peak GPU memory | Lowest free Windows memory |
| --- | --- | ---: | ---: | ---: | ---: |
| Qwen4 | 3 of 3 | 39.5 to 39.8 s | 126 to 153 | 27.3 GB | 28.7 GB |
| Qwen4 (small) | 1 of 1 | 56.4 s | 147 | 25.4 GB | 28.5 GB |
| Flash Next | 1 of 1 | 118.5 s | 63 | 62.1 GB | 10.4 GB |

Muse Glimmer found the hidden bug in all 6 of its speed runs. The other models found it in 16 of the 18 above, and in 3 of 4 later checks at 112K. All three misses gave the right operator and ID, but inside a code block, which the score does not allow.

| Coding runs passed (OpenCode, Copilot) | nested-ranges | async-cache | inventory-ledger |
| --- | --- | --- | --- |
| Qwen4 | 2/2, 2/2 | 1/1, 1/1 | 1/1, 1/1 |
| Qwen4 (small) | 2/2, 2/2 | 1/1, 1/1 | 1/1, 1/1 |
| Muse Glimmer | 2/2, 2/2 | 1/1, 1/1 | 0/1 (time limit), 1/1 |
| Flash Next | 2/2, 2/2 | 0/1, 1/1 | 1/1, 1/1 |

The same session repeated these tasks for Qwen4 on llama.cpp b13146, which has not changed: 6 of 8, with two OpenCode runs stopped at the 240 s limit. The README adds them to the earlier 8 of 8.

### 0.12.0 against 0.11.0

Both versions took turns on the same day at the same 64 GB. Each also passed 4 of 4 nested-ranges runs and its tool checks with both models.

| Median of 3 | 0.11.0 | 0.12.0 | Change |
| --- | ---: | ---: | ---: |
| Qwen4, first word at 32K / 112K | 5.0 s / 18.4 s | 4.7 s / 16.3 s | -5% / -11% |
| Qwen4, tokens/s at 32K / 112K | 132 / 134 | 185 / 166 | +40% / +24% |
| Flash Next, first word at 32K / 112K | 13.8 s / 47.8 s | 16.0 s / 53.3 s | +16% / +11% |
| Flash Next, tokens/s at 32K / 112K | 73 / 66 | 72 / 71 | -2% / +7% |

The rule set before the test allowed no median to get more than 5% worse, so by that rule 0.12.0 failed: Flash Next waits longer for its first word. The owner of this repository chose to move anyway, because Qwen4 is the default and one engine version is simpler than two. Basalt's own notes claim about 7% for Qwen4's writing speed; short replies make the gain here look larger than it may be.

### When an agent disconnects

If a client goes away, the engine should stop working for it. For Qwen4 and Muse Glimmer on Basalt 0.12.0, and Qwen4 on llama.cpp b13146, a connection was dropped in the middle of a streamed reply, while a 112K prompt was being read, and during a reply that was not streamed, both with a clean close and with a reset. Basalt's GPU load was gone within 0.8 s every time and llama.cpp's within 1.9 s, and a new request was answered within 1.8 s.

## Harder coding tasks

Measured 2026-12-29 to 12-31 on the same Surface with Basalt 0.12.0, 128K of context, 64 GB given to the GPU and the PC plugged in. The small bug fixes above are too easy to rank models, so these 30 tasks are harder: bug hunts, features across several files, refactors, concurrency, parsers and audits, in JavaScript or TypeScript, Python and C#.

- AI agents wrote the tasks for this test, and separate AI reviewers checked that every hidden test follows from the prompt. The set was frozen before any model saw it. It isn't published, so that later models can't have trained on it.
- The agent may edit files and run one command, the project's visible tests. Hidden tests decide. The limit is 20 minutes per task, and a timeout counts as a failure.
- Every model used its maker's default reasoning effort. The rules for a verdict were fixed first. Several looks at the data were planned, so the ranges are 99% for early looks and 97% for the last.

### Which model is right for coding?

**Undecided.** Muse Glimmer 1.5 solved more than Qwen4, but not by enough to rule out chance.

| 30 tasks, once with each agent | Solved | With OpenCode | With Copilot | Time per solved task | Failed tool calls |
| --- | ---: | ---: | ---: | ---: | ---: |
| Muse Glimmer 1.5 30B (NVFP4), 32,768-token output limit | 43 of 60 | 22 of 30 | 21 of 30 | 17.0 min | 1 |
| Qwen4, 32,768-token output limit | 31 of 60 | 21 of 30 | 10 of 30 | 18.9 min | 65 |

"Time per solved task" is all the time spent, failures included, divided by the tasks solved. Muse Glimmer's lead is 19 points, with a range from 3 behind to 40 ahead. A rule set beforehand required the whole range to be above zero. Qwen4 isn't confirmed as the best choice either. Where both solved a task, Qwen4 was faster in 15 of 22 runs. Muse Glimmer writes at 54 to 59 tokens/s on 32K and 112K prompts, where Qwen4 writes at 166 to 185. It is in the menu for hard problems and for Copilot.

In almost every failure (44 of 46) the visible tests passed at the end, so the agent looked finished. Review what it wrote.

**With Copilot** Qwen4 did much worse than with OpenCode. This was noticed afterwards, so it is a lead and not a result. Of its 64 failed tool calls there, 41 tried to replace a whole file with Copilot's `create`, which refuses if the file exists, and 20 were edits whose old text didn't match. OpenCode's `write` can replace a file. Both agents send the same model settings and keep the model's thinking between turns.

Leaving out 10 Copilot tools that a local coding session doesn't need (subagents, workflows, SQL, skills and its own documentation) did not help. It cut Copilot's instructions and tool list from about 61,000 to 26,000 characters. The two setups took turns on the same 30 tasks, one run each, on 2026-12-31 and 2027-01-01:

| Qwen4 with Copilot | Solved | Time per solved task | Refused `create` calls |
| --- | ---: | ---: | ---: |
| Unchanged | 14 of 30 | 16.1 min | 45 |
| 10 tools left out | 13 of 30 | 19.4 min | 50 |

The bar was at least 6 more solved in no more time per solved task, so Copilot keeps all its tools. The unchanged setup solved 10 of 30 before and 14 here, which shows how much one round can vary.

### Flash Next: taken off the menu

Flash Next on Basalt was dropped from the comparison after 18 tasks, one run each: it solved 5, Qwen4 with its old limit 9, and Muse Glimmer 12. Eight of its runs hit the 20-minute limit, and it solved nothing that Qwen4 missed. It is also an 82 GB download that needs 61 GB of GPU memory. This was a 3-bit pack, so it says little about Flash Next in general. The 4-bit llama.cpp version was not run on these tasks. It was removed too, because it needs 72 GB of GPU memory at 128K and was the slowest choice.

### Qwen4's output limit: 16,384 to 32,768

An agent's output limit also caps how long the model can think, at about three quarters of it. At 16,384 Qwen4 ran out of thinking room at least once in all 30 of these tasks.

| Same 30 tasks, one run each | Solved | Time per solved task | Runs that hit the thinking cap |
| --- | ---: | ---: | ---: |
| 16,384 | 13 | 21.3 min | 30 |
| 32,768 | 17 | 17.5 min | 24 |

That just met the bar set before the run: at least 4 more solved, in no more time per solved task. It gained 7 tasks and lost 3, which can still be chance. On 9 easier tasks with both agents the two limits tied at 13 of 18. The higher limit is now the setting for Qwen4 on Basalt. It leaves an agent about 96,000 tokens for the prompt at 128K instead of about 112,000. Choose 256K for longer sessions.

### Settings that did not make Qwen4 faster

Six to nine other hard tasks, both agents, a 15-minute limit. The bar was at least 15% less median time to a correct fix with at most 1 fewer solved, and then 10% in a final check on fresh runs.

| Change from the 12,288-token thinking cap | Solved | Median time to a correct fix | Result |
| --- | ---: | ---: | --- |
| None | 19 of 24 | 149 s | |
| Cap 8,192 | 18 of 24 | 115 s | Failed the final check: 146 s against 146 s |
| Cap 4,096 | 18 of 24 | 119 s | Not taken to the final check: 8,192 was the faster of the two |
| Cap 2,048 | 7 of 12 | 165 s | Stopped: 10 of 12 without it |
| Low reasoning effort | 7 of 12 | 98 s | Stopped: 10 of 12 without it |

A failure counts as never fixed in the median. The unchanged setting alone moved from 132 s to about 189 s between rounds, so small gains can't be seen this way.

Draft depths of 4, 6, 12 and 16 and suffix drafting at 0 and 6 wrote 3,000-token replies no faster than the default's 133 tokens/s, which repeats within 0.3%. The MTP drafter was 7% slower. Each was run once. The n-gram table is already in memory, and reading the prompt is only about 2% of an agent's time, so neither was worth tuning. Windows' power mode, a 4-bit context cache and relaxed drafting were not tested.

## Both agents, both engines, with Basalt 0.11.0

The llama.cpp rows here are the current ones. The Basalt rows are kept for comparison.

Measured 2026-12-28 on Windows ARM64 build 28000, driver 621.47, with `LocalCoding.cmd` from a clean clone, llama.cpp b13146, Basalt v0.11.0, OpenCode 1.19.6 and Copilot CLI 1.0.129 in offline mode. Every server ran at 128K context (131,072 tokens), with a 16,384-token output limit and a 240 s limit per task. Every combination also passed a tool-call check and a one-line file fix.

| Runs passed (OpenCode, Copilot) | nested-ranges | async-cache | inventory-ledger |
| --- | --- | --- | --- |
| Qwen4 on Basalt | 2/2, 2/2 | 2/2, 1/2 | 2/2, 2/2 |
| Qwen4 (small) on Basalt | 2/2, 2/2 | 1/1, 1/1 | 0/1, 1/1 |
| Flash Next on Basalt | 2/2, 2/2 | 1/1, 1/1 | 1/1, 1/1 |
| Qwen4 on llama.cpp | 2/2, 2/2 | 1/1, 1/1 | 1/1, 1/1 |
| Flash Next on llama.cpp | 2/2, 2/2 | 1/1, 1/1 | 0/1 (time limit), 1/1 |

Time per passing or failing task was 14 to 51 s for Qwen4 on Basalt, 20 to 223 s for the small version, 31 to 146 s for Flash Next on Basalt, 25 to 187 s for Qwen4 on llama.cpp and 52 to 240 s for Flash Next on llama.cpp. The README's llama.cpp coding scores add up each row, plus the repeat above for Qwen4.

**The nested-ranges wording changed.** The task used to say only "Merge overlapping or touching inclusive ranges". Seven of 30 runs with that wording failed, and all seven failed the last assertion only: they had merged `[1,8]` with `[9,9]`, which is a fair reading for whole numbers. The prompt now adds "Ranges touch only when they share an endpoint, so [1,8] and [9,9] stay separate." The assertions did not change. All 20 runs with the new wording passed, and only those are in the table above. After later fixes to the scripts, all 20 were run again and passed again; the table and the README's score don't count those. With the old wording:

| nested-ranges, old wording | OpenCode | Copilot |
| --- | --- | --- |
| Qwen4 on Basalt | 3/4 | 4/4 |
| Qwen4 (small) on Basalt | 2/4 | 2/2 |
| Flash Next on Basalt | 1/4 | 2/2 |
| Qwen4 on llama.cpp | 2/2 | 3/4 |
| Flash Next on llama.cpp | 2/2 | 2/2 |

All coding results in the older sections below used the old wording.

### The hidden bug at 112K

One new prompt of about 112,000 tokens with a bug and a calibration ID halfway through. The score needs the right operator and ID; Markdown inline code is allowed.

| | First word | Tokens/s | GPU memory after | Found |
| --- | ---: | ---: | ---: | --- |
| Qwen4 on Basalt | 19.8 to 22.8 s | 86 to 140 | 24.4 GB | 4 of 5 |
| Qwen4 (small) on Basalt | 30.5 to 41.6 s | 84 to 159 | 17.9 GB | 4 of 4 |
| Flash Next on Basalt | 69.8 s | 57 | 56.9 GB | 1 of 1 |
| Qwen4 on llama.cpp | 96.6 to 105.9 s | 46 to 54 | 42.7 GB | 2 of 2 |
| Flash Next on llama.cpp | 221.7 s | 33 | 71.6 GB | 1 of 1 |

"After" is once the reply ended. Memory peaks while the prompt is read: 26.8 GB for Qwen4 on Basalt. About 3 GB of every figure here is Windows itself.

The one miss answered `` `attempt < max` RTX-417592 ``: the right fix, in the wrong format. The 32K version of this probe also missed once, in one of three runs of Qwen4 on Basalt; that answer was not kept.

GPU memory for llama.cpp at other context sizes, after one short reply: Qwen4 uses 39.7 GB at 32K, 46.5 GB at 256K and 54.3 GB at 512K; Flash Next uses 69.3 GB at 64K. The menu's figures for Qwen4 at 64K (40.7 GB) and Flash Next at 32K (68.4 GB) are estimated from these.

### 256K of context

Measured later on 2026-12-28 on the same PC and versions, at 262,144 tokens of context. Each run used a fresh server and one new prompt of about 235,000 tokens with the same hidden bug, then a tool-call check. The first run of each model also gave both agents the nested-ranges task (current wording) with 256K limits; every one of those passed.

| | Found | First word | Tokens/s | Peak GPU memory | Lowest free Windows memory |
| --- | --- | ---: | ---: | ---: | ---: |
| Qwen4 on Basalt | 2 of 3 | 46.3 to 48.6 s | 127 to 145 | 28.2 GB | 8.5 GB |
| Qwen4 on llama.cpp | 3 of 3 | 236.7 to 243.7 s | 39 to 49 | 46.5 GB | 14.5 GB |
| Flash Next on Basalt | 1 of 1 | 133.4 s | 61 | 63.0 GB | 18.2 GB |
| Qwen4 (small) on Basalt | 1 of 1 | 84.1 s | 121 | 26.9 GB | 8.7 GB |
| Flash Next on llama.cpp | Stopped | - | - | 76.2 GB | 23.6 GB |

The Qwen4 on Basalt miss answered `` `attempt < max` RTX-417592 ``. The ID is right and the fix would work, but the score needs the operator alone.

**Flash Next on llama.cpp is not offered at 256K.** It loaded and read the whole prompt in 485 s, but left only about 5 GB of the memory Windows can promise to programs (free commit). The test's safety limit stopped it at 5.0 GB, just after it began to answer. Before this test the menu offered it.

The small model's 26.9 GB is with plenty of memory free, when Basalt uses more. Its 18 GB figure for 128K is with Basalt held to a small budget, which was not repeated at 256K.

### Qwen4 at 8 bits: not added

Measured 2026-12-29 on the same PC and versions, but with 64 GB given to the GPU instead of 80. It compares the 4-bit Qwen4 in the menu with the 8-bit pack from the same author ([jesdga](https://huggingface.co/jesdga/Qwen4-35B-A3B-Basalt), `Qwen4-35B-A3B-MXFP8.basalt`, a 57.6 GB download), both on Basalt at 128K. The rule was set before the test: 8-bit had to pass at least 3 more of 30 coding runs, find the hidden bug at 112K as often, write at least 80 tokens/s, and never hit the memory safety limit. It passed no more coding runs, so 4-bit stays.

| | 4-bit | 8-bit |
| --- | ---: | ---: |
| Coding runs passed | 28 of 30 | 28 of 30 |
| nested-ranges (OpenCode, Copilot) | 5/5, 5/5 | 5/5, 5/5 |
| async-cache (OpenCode, Copilot) | 5/5, 4/5 | 5/5, 5/5 |
| inventory-ledger (OpenCode, Copilot) | 4/5, 5/5 | 4/5, 4/5 |
| Median time per task | 23.1 s | 32.5 s |
| First word at 32K, median (range) | 5.1 s (5.1 to 5.1) | 7.1 s (7.1 to 7.4) |
| Tokens/s at 32K, median (range) | 147 (144 to 166) | 112 (96 to 120) |
| First word at 112K, median (range) | 19.5 s (19.4 to 20.0) | 25.5 s (25.4 to 28.3) |
| Tokens/s at 112K, median (range) | 148 (148 to 149) | 93 (89 to 95) |
| Hidden bug found at 112K | 3 of 3 | 3 of 3 |
| Peak GPU memory | 25.7 GB | 42.4 GB |
| Lowest free Windows memory | 30.1 GB | 19.9 GB |
| Lowest free commit | 66.3 GB | 39.9 GB |

Each speed figure is from three runs on a fresh server with nothing cached. The versions took turns, and the PC was plugged in throughout. No task hit the 240 s limit.

All three inventory-ledger failures, one at 4 bits and two at 8, accepted a SKU made only of spaces, although the task says to reject blank ones. The async-cache failure used a variable before it was set when a load failed immediately, so the caller got the wrong error. Thirty runs of three small tasks can miss a small difference in quality, so this shows no measured gain, not that the two are equal.

### Qwen4 (small) and smaller Surfaces

This is a community pack ([florian862-art](https://huggingface.co/florian862-art/Qwen4-35B-A3B-STQ-Basalt)) with the experts at 2.75 bits instead of 4. Basalt's own [precision tests](https://github.com/jesdga95/basalt/blob/v0.11.0/docs/precision/qwen4-35b-a3b.md) put its most likely next word in agreement with the original model 91% of the time.

To estimate a 32 GB Surface, Basalt was started with `--vram-reserve-mib 62000`, which leaves it about 17 GB beside Windows' own 3 GB, and with the n-gram table read from the SSD. At 128K context it then read 32K tokens in 11.8 s and 112K in 35.2 s, wrote 133 to 152 tokens/s, found the hidden bug both times, and total GPU use peaked at 17.9 GB. With about 12 GB it still worked, at 84 to 91 tokens/s. This limits GPU memory only. A real 32 GB machine also has less memory for Windows and may have a smaller GPU.

### Tried and left out: Qwen3.8-27B

This dense model was meant for smaller machines, but at 128K it needs 25.3 GB on Basalt and 28.2 GB on llama.cpp, about the same as Qwen4 on Basalt. It took 14.6 s and 58.3 s to the first word at 32K, 85.6 s and 282.7 s at 112K, and wrote 33 to 44 tokens/s. It was not given the coding tasks.

## Repeat them

`LocalCoding.cmd benchmark <id>` times one new 32K-token prompt with a bug and a calibration ID hidden halfway through. Add `-Long` for the 112K-token version. It fails rather than report a result if the server reused an earlier prompt. `LocalCoding.cmd benchmark <id> -CodingTasks` gives each agent three small JavaScript bugs in a temporary folder, with shell commands denied, then runs assertions against the edited files. That runs JavaScript written by the model. The time limit is 240 seconds per task.

Results go to the ignored `comparison` folder. Keep the raw logs private, because tool traces can contain file paths. A result worth sharing states the Windows build, driver, engine version, context, GPU memory share and model revision. The benchmark uses the running server's normal settings, with a random first line so nothing can come from a prompt cache. The older results used servers with caching turned off.

JavaScript runs in the Bun runtime inside OpenCode, so Node.js is not needed. The older results used Node.js.

## Moving to a new Basalt release

1. Read the release notes' "Upgrading" section. The flags this repository uses are in `Start-Engine` in `LocalCoding.ps1`.
2. In `catalog.json`, change the Basalt entry's `version`, `url`, `bytes` and `sha256`. Nothing else names the version. The next start replaces the old engine; models and Python stay.
3. Compare old and new from two clones, taking turns, on AC power, with nothing else on the GPU. For Qwen4 and Muse Glimmer at 128K: `benchmark` and `benchmark -Long` three times each on a fresh server, `check`, and `benchmark -CodingTasks -Tasks nested-ranges` twice for each agent.
4. The bar used for 0.12.0: everything passes, no median gets more than 5% worse, and Qwen4 improves by more than the old version's own spread. If you move although the bar isn't met, write down why, as above.
5. Run `Test-Acceptance.ps1 -Fresh`. Gates 5 to 8 load models. Leave out models that don't fit with `-Choice`.
6. Update `published` and `gpuGB` in `catalog.json`, the README tables and this file. Don't mix versions in one row.

## Older: Qwen4, Basalt against llama.cpp

Measured 2026-12-28 on Windows ARM64 build 28000, driver 621.47, 80 GiB GPU allocation, Balanced power plan, one request at a time, 128K context on both engines:

- **llama.cpp:** b13146 ARM64 CUDA, Qwen4 Q8_0 (both shards from [catalog.json](catalog.json), hashes verified), built-in MTP with 3 draft tokens, the Qwen4 launcher's settings.
- **Basalt:** v0.11.0 Windows ARM64, NVFP4 pack, INT8 KV cache, 1 slot.

Both used the same synthetic prompts, and every sample reported 0 cached prompt tokens. The gate samples each started a fresh server. The first five llama.cpp 32K samples (the A/A noise-floor run) shared one server with prompt caching off, and the first Basalt 32K sample ran on its own server before the gate script existed. Thinking was on with high effort and the model card's sampling (temperature 1.0, top-p 0.95, top-k 20).

| Cold retry-bug probe | llama.cpp | Basalt |
| --- | ---: | ---: |
| 32,786 tokens: time to first token, median (range) | 32.8 s (29.4–34.3), n=7 | 6.3 s (6.0–6.9), n=5 |
| 65,542 tokens: time to first token | 57.9 s (56.3–60.6), n=3 | 13.0 s (12.8–14.9), n=3 |
| 111,978 tokens (held out): time to first token | 109.9 s, n=1 | 24.1 s, n=1 |
| Prompt read, server-reported (32K / 64K / 112K) | 999 / 1,133 / 1,020 tok/s | 5,243 / 5,112 / 4,683 tok/s |
| Generation, client-measured median (32K / 64K / 112K) | 54.8 / 58.1 / 49.3 tok/s | 135.8 / 129.8 / 129.1 tok/s |
| Correct operator and ID, Markdown inline code allowed (32K / 64K / 112K) | 6/7, 2/3, 0/1 | 5/5, 3/3, 1/1 |
| Plain text exactly as requested | 1/11 | 0/9 |
| Peak GPU memory / Windows committed memory (sampled) | 42.5 / 77.6 GiB | 26.4 / 72.2 GiB |

| OpenCode coding tasks, 16,384-token output limit, 240 s limit | llama.cpp | Basalt |
| --- | --- | --- |
| nested-ranges | Passed, 76.9 s | Passed, 13.9 s |
| async-cache | Passed, 208.4 s | Passed, 19.8 s |
| inventory-ledger | Passed, 175.5 s | Passed, 25.6 s |
| Tool calls | 16, all completed, no errors | 12, all completed, no errors |

The three llama.cpp probe misses were right but formatted differently: a fenced code block (```` ```\n< RTX-417592\n``` ````, which the shared scorer does not unwrap) at 32K and at 64K, and `` `attempt < max` RTX-417592 `` at 112K. Both engines tend to wrap the operator in inline code, so plain-text exact matches were rare on both.

**Verdict.** The pre-registered bar was at least 25% faster median cold time to first token, or time to a passing coding patch, beyond baseline noise, with no regression in assertions, tool parsing, streaming or the planted fact. Basalt was 78–81% faster to first token at every depth, with no overlap between the ranges, and 5.5–10.5× faster to each passing patch. It passed every assertion and probe, and no tool call failed. That clears the bar, so Basalt gets an opt-in launcher. llama.cpp stays the default for its wider model choice, LAN serving and 512K Qwen4 context.

**Limits.** The coding tasks and the 112K holdout ran once per engine, so they show a direction, not a pass rate. The quantization (NVFP4 vs Q8_0), KV cache (INT8 vs F16) and speculation differ, so this compares configurations rather than engines alone. Memory was sampled about every 2 s; Windows committed memory includes other processes. Model files were probably in the OS file cache after the first load. Structured output, concurrency and contexts above 128K were not measured.

The first OpenCode run against Basalt failed all three tasks before any edit with `APIError: Cannot connect to API: ECONNREFUSED ... http://127.0.0.1:9931/v1/chat/completions`. compare.py had created the fixtures inside the checkout, so OpenCode merged the repo's `opencode.json` (port 9931) over the trial config. compare.py now creates fixtures in the system temp folder. Earlier compare.py results in the README ran against port 9931, so they reached the intended server. The first held-out request asked for 114,688 prompt tokens plus 16,384 output tokens, more than the 131,072-token window, and Basalt rejected it with HTTP 400. The holdout was rerun at 111,978 tokens on both engines.

## Older: Flash Next, Basalt against llama.cpp

Same machine, day, harness and rules as the Qwen4 runs, at 128K context on both engines:

- **llama.cpp:** b13146, Unsloth UD-IQ4_XS (4 shards) with the Q8_0 MTP draft at 3 tokens (all hashes from [catalog.json](catalog.json) verified), the Flash Next launcher's settings with prompt caching off.
- **Basalt:** v0.11.0, the UD-IQ3_XXS pack above, INT8 KV cache, 1 slot.

| Cold retry-bug probe | llama.cpp | Basalt |
| --- | ---: | ---: |
| 32,816 tokens: time to first token, median (range) | 54.6 s (54.1–58.5), n=5 | 16.2 s (16.1–17.0), n=5 |
| 65,572 tokens: time to first token | 116.0 s (111.9–117.5), n=3 | 33.6 s (33.2–34.2), n=3 |
| 112,008 tokens (held out): time to first token | 199.7 s, n=1 | 58.9 s, n=1 |
| Prompt read, server-reported (32K / 64K / 112K) | 602 / 566 / 561 tok/s | 2,044 / 1,960 / 1,910 tok/s |
| Generation, client-measured median (32K / 64K / 112K) | 38.5 / 38.2 / 32.2 tok/s | 67.6 / 71.8 / 66.2 tok/s |
| Correct operator and ID (semantic / plain text exactly) | 9/9 / 9/9 | 9/9 / 9/9 |
| Peak GPU memory / Windows committed memory (sampled) | 71.4 / 103.5 GiB | 61.0 / 92.9 GiB |

| OpenCode coding tasks, 4,096-token output limit (Flash Next's profile), 240 s limit | llama.cpp | Basalt |
| --- | --- | --- |
| nested-ranges | Passed, 150.8 s | Passed, 106.2 s |
| async-cache | Failed: `AssertionError [ERR_ASSERTION]: Expected values to be strictly equal: 3 !== 2` (agent finished in 163.4 s) | Passed, 118.1 s |
| inventory-ledger | Timed out at 240 s; its patch then passed the assertions | Passed, 190.1 s |
| Tool calls | 18; 17 completed, 1 error (below) | 28, all completed, no errors |

The llama.cpp tool error was the model calling OpenCode's skill tool with an unknown name: `Skill "nonexistent" not found. Available skills: autoreview, customize-opencode`. Those skills come from this PC's user OpenCode setup, which compare.py does not hide. OpenCode parsed and ran the call; it was a bad call, not a parse failure.

**Verdict.** Basalt was 70–71% faster to first token at every depth, with no overlap between the ranges, and passed all three tasks where llama.cpp passed one inside the time limit. The probe answers were correct on both. That clears the same bar, so Flash Next also gets an opt-in Basalt launcher.

**Limits.** These measurements carry the same caveats as Qwen4, plus two more. The Basalt pack is a smaller 3-bit quantization (UD-IQ3_XXS) against llama.cpp's 4-bit UD-IQ4_XS, so some of the speed comes from moving fewer bytes. Three synthetic tasks, run once each, cannot show whether IQ3_XXS loses quality on real code. The README's earlier llama.cpp Flash Next result (all 3 patches passed, 2 of 3 agent runs within 240 s, at 32K context) came from a different context and harness version, and with one run per task the difference from today's single pass within the time limit is not conclusive. Memory was sampled only about every 6.6 s during these runs. The [older N1X fork](https://github.com/SuperDistance/basalt-rtx-spark) publishes 104.5 tok/s single-chat generation and 2,766 tok/s reading 64K for this pack with a 96 GiB GPU allocation; on this 80 GiB Surface, generation measured 66–72 tok/s on these long prompts and prompt reading about 1,960 tok/s at 64K.

## Older: llama.cpp at 256K

Each model was loaded at 256K and given a single synthetic repository prompt of about 236K tokens with a buggy retry check and calibration ID planted halfway through:

| Model | GPU use at 256K | Time to read 236K tokens | Result |
| --- | --- | --- | --- |
| Coder Next | 52.8 GiB | 246 s (962 tokens/s) | Correct fix and ID |
| Flash Next | 74.1 GiB | 370 s (638 tokens/s) | Found the ID, wrong operator |
| Inkling 2 Mini | 28.9 GiB | 673 s (354 tokens/s) | Correct fix and ID |

GPU use includes about 2 GiB of idle desktop use. Flash Next at 256K leaves little headroom, so close other GPU apps first. Flash Next gave the same wrong operator at 32K, 64K and 128K with thinking disabled, so its miss is not caused by the long context. Reading a full window takes minutes. OpenCode reuses the server's prompt cache between turns, so later turns only process new tokens. This is one synthetic probe per model; it doesn't measure quality across a real repository.

## Older: llama.cpp Qwen4 at 512K

The Qwen4 launcher uses Unsloth's Q8_0 GGUF at a pinned revision. Its second shard holds only the 20B-entry n-gram (Engram) table. The launcher keeps that table on the CPU side and reads rows from disk on demand (`-ot per_layer_token_embd=CPU --lazy-mode on`), so it doesn't take GPU memory or stay resident in RAM. Keep both shards in the same folder. Speculative decoding uses the MTP layer built into the first shard, which includes Qwen's December 7 MTP update. Sampling follows the model card's thinking-mode settings: temperature 1.0, top-p 0.95, top-k 20, min-p 0.

Qwen4 is trained for 1,048,576 tokens and keeps a KV cache on only 10 of its 40 layers, so the launcher also offers 512K. One loopback probe on this Surface, with the default 72 GiB page file:

| Context | GPU use | Probe | Result |
| --- | --- | --- | --- |
| 64K | 38.8 GiB | Short coding reply | Correct. 72 output tokens/s; MTP accepted 99 of 138 drafted tokens |
| 512K | 52.8 GiB | Passphrase at 50% of a 206,508-token prompt | Found. 1,083 tokens/s prefill (191 s), 48 tokens/s output |
| 512K | 52.8 GiB | Passphrase at 90% of a 471,249-token prompt | Found. 845 tokens/s prefill (557 s), 43 tokens/s output |

GPU use includes about 1.4 GiB of idle desktop use. The server's committed memory reached about 61 GiB during the 471K probe. If Windows reports low virtual memory at 512K, close other apps or raise the page file.

## Older: llama.cpp speed settings

llama.cpp uses the fastest speculative decoding measured on this Surface (median of 3 runs each, recommended sampling, 32K context):

| Model | Without speculation (write / edit) | Launcher setting (write / edit) | Also tried |
| --- | --- | --- | --- |
| Coder Next | 77 / 73 | `ngram-mod`: 74 / 93 | — |
| Flash Next | — | MTP, 3 tokens: 66 / 69 | MTP 2: 61 / 62; MTP 3 + ngram: 61 / 62 |
| Inkling 2 Mini | 38 / 37 | DSpark, 3 tokens: 48 / 56 | DSpark 2: 40 / 45; DSpark 4: 36 / 46; ngram only: 38 / 48; DSpark 2 + ngram: 46 / 54; DSpark 3 + ngram: 43 / 48 |

Results from published reports are similar: about 50 tokens/s for Inkling 2 Mini under vLLM on DGX Spark, and 56 with its drafter. The community Flash Next FP4 TensorFold engine measured 56 tokens/s on this machine, below the GGUF/MTP path. Much higher figures online come from GPUs with far more memory bandwidth, such as the RTX 5090. A larger batch did not speed up Inkling's prompt reading (740 vs 722 tokens/s at 59K).

Inkling 2 Mini's model card warns that it can loop while debugging and may delete or overwrite files without confirmation. The included OpenCode profile allows shell commands without prompts, so use it in a project under version control.

The coding comparison used a 32,768-token context and one active slot for both models. The three single-run JavaScript tasks use fresh fixtures and independently executed assertions. Flash Next took 89 s and 227 s on the completed tasks. Its cache patch independently passed the assertions after the agent timed out at 240 s. Coder Next took 21–26 s per task. These numbers characterize this sample, model quantizations and harness configuration.

Qwen4-35B-A3B passed all three tasks against the launcher's 128K server, but the 3/3 combines runs with different output limits. With the 4,096-token output limit that compare.py then applied to every model, it passed nested-ranges in 36 s and async-cache in 124 s. It failed inventory-ledger at the 240 s timeout before making any edit. A rerun with a 900 s timeout showed why: it stopped at exactly 4,096 output tokens while still reasoning. With a 16,384-token limit, which matches its OpenCode profile, it passed in 101 s after a reasoning step of about 3,830 tokens. Flash Next's results above used the old 4,096 limit. Each task was a single run. compare.py now uses each model's output limit from `opencode.json` (16,384 for Qwen4, 4,096 for the others); pass `--output` to override it.
