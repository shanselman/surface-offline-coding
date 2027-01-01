# Surface local coding

Run a coding agent on a Surface Laptop Ultra with the model on the same machine. One command shows which models fit your PC, downloads the one you pick, starts it, and connects [OpenCode](https://opencode.ai) or [GitHub Copilot CLI](https://github.com/github/copilot-cli) to it.

## Start

Open PowerShell and paste:

```powershell
irm https://raw.githubusercontent.com/shanselman/surface-offline-coding/main/LocalCoding.ps1 | iex
```

Paste it into an open PowerShell window, not into the Windows Run box. Scams use commands like this one, so Microsoft Defender can block PowerShell when it is launched with one. If you'd rather not paste a command, choose **Code > Download ZIP** at the top of this page on GitHub and extract it.

This puts the scripts in a `localcoding` folder in your user folder and opens the menu. After that, double-click `LocalCoding.cmd` in that folder. If you cloned or downloaded this repository instead, double-click `LocalCoding.cmd` there.

You need a Surface Laptop Ultra or another ARM64 Windows PC with an NVIDIA RTX Spark chip and its NVIDIA driver. Nothing else has to be installed first. The menu shows every download's size and license, and your free disk space, before it downloads anything.

Type a model's number to set it up and start it. If it asks for a context size, press Enter for 128K. Then pick an agent and your project folder.

## Choose

These are measurements from one 128 GB Surface: Basalt 0.12.0 with 64 GB given to the GPU, llama.cpp with 80 GB. Your table shows what fits your PC.

| Model | Engine | Id | Download | GPU memory | First word | Tokens/s | Coding |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Qwen4-35B-A3B | Basalt | `basalt-qwen4` | 32.0 GB | 26.1 GB | 4.7 s | 185 | 8/8 |
| Muse Glimmer 1.5 30B | Basalt | `basalt-glimmer` | 18.0 GB | 20.6 GB | 9.9 s | 59 | 7/8 |
| Qwen4-35B-A3B (small) | Basalt | `basalt-qwen4-small` | 25.6 GB | 18 GB | 7.9 s | 166 | 8/8 |
| Qwen4-35B-A3B | llama.cpp | `llama-qwen4` | 55.9 GB | 42.7 GB | 32.8 s | 55 | 14/16 |

**First word** is the wait before a reply starts after a new 32K-token prompt, about the size of a few dozen source files. Later messages in the same session start much sooner. **Tokens/s** comes from short replies and varies a lot between runs. **Coding** is how many small bug fixes passed their tests, counting OpenCode and Copilot together. The tasks are too small and too few to rank the models. [Measurements](MEASUREMENTS.md) lists every run, including the misses.

- **Start with Qwen4 on Basalt.** It starts replying soonest and writes fastest. Use it with OpenCode: in our [harder coding test](MEASUREMENTS.md#harder-coding-tasks) it solved 21 of 30 tasks with OpenCode. With Copilot it solved 10 of 30, and 14 of 30 in a repeat.
- **Use Muse Glimmer for hard problems, when Qwen4 gets something wrong, or with Copilot.** It is slower. In the same test it solved 22 of 30 with OpenCode and 21 of 30 with Copilot. These are our results on one PC, not proof that it is better. Using it is also subject to [Meta's usage policy](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B/blob/main/USAGE_POLICY.md).
- **Review every change.** When either model got one of those tasks wrong, the tests it could see usually still passed (44 of 46 failures).
- Qwen4 (small) stores most of the model in about 2 to 3 bits per value. We haven't compared it with a higher-bit version on Basalt, so we don't know how much quality that costs.
- **llama.cpp** is slower, but its Qwen4 goes up to 512K of context and other devices at home can use its chat page.
- **Flash Next** is no longer offered. On Basalt it solved 5 of 18 harder tasks, for an 82 GB download. We didn't run those tasks on its llama.cpp version. If you downloaded it, the files are still in your model folder, and you can delete the ones with `Flash-Next` or `Qwen3.8-FN` in their names.

### 256K of context

128K is the default. The menu also offers 256K where it was measured and fits your PC. Reading one new 235K-token prompt took:

| Model | Engine | First word | Tokens/s | GPU memory |
| --- | --- | ---: | ---: | ---: |
| Qwen4-35B-A3B | Basalt | 40 s | 126 to 153 | 27.3 GB |
| Qwen4-35B-A3B | llama.cpp | 237 to 244 s | 39 to 49 | 46.5 GB |
| Qwen4-35B-A3B (small) | Basalt | 56 s | 147 | 25.4 GB |

### Other Surface sizes

Only a 128 GB machine has been measured. This is what the menu recommends for the other sizes if they give the GPU the same 62.5% share of memory. Your PC's real share decides, and the menu reads it.

| Memory | Assumed GPU share | Recommended (estimated) |
| --- | ---: | --- |
| 24 GB | 15 GB | None. No coding model here fits with the 128K context that agents need. |
| 32 GB | 20 GB | Qwen4 (small) on Basalt. Tested on the 128 GB Surface with Basalt held to this budget. |
| 48 GB | 30 GB | Qwen4 on Basalt |
| 64 GB | 40 GB | Qwen4 on Basalt |

On RTX Spark you can change the GPU's share in the NVIDIA Control Panel. Windows then has less memory for everything else. The scripts never change it.

## Code

With a model running, choose **C** in the menu, pick an agent, and drag in your project folder. The model runs in its own window; press Ctrl+C there, or choose **S** in the menu, to stop it.

The agent settings apply only to the program the menu starts. Your own OpenCode and Copilot settings are not changed. Both agents ask before running commands. Copilot runs in offline mode with its own settings folder, so it needs no GitHub sign-in and has none of your usual plugins or MCP servers.

To connect an agent you start yourself, keep the model running and use these settings for 128K. For 256K, use 227328 prompt tokens in the first and a context of 262144 in the second. The port is 9932 for Basalt and 9931 for llama.cpp. The model names are `qwen4-basalt`, `qwen4-small-basalt`, `glimmer-basalt` and `qwen4-35b-a3b`.

```powershell
# GitHub Copilot CLI, for this PowerShell window only
$env:COPILOT_PROVIDER_BASE_URL = 'http://127.0.0.1:9932/v1'
$env:COPILOT_MODEL = 'qwen4-basalt'
$env:COPILOT_PROVIDER_MAX_PROMPT_TOKENS = '96256'
$env:COPILOT_PROVIDER_MAX_OUTPUT_TOKENS = '32768'
$env:COPILOT_OFFLINE = 'true'
copilot
```

For OpenCode, save this as `opencode.json` in your project:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "model": "surface/qwen4-basalt",
  "permission": { "bash": "ask" },
  "provider": {
    "surface": {
      "npm": "@ai-sdk/openai-compatible",
      "options": { "baseURL": "http://127.0.0.1:9932/v1", "apiKey": "local" },
      "models": { "qwen4-basalt": { "tool_call": true, "limit": { "context": 131072, "output": 32768 } } }
    }
  }
}
```

## Test your own Surface

Choose **B** in the menu. The short benchmark takes a minute or two and shows your numbers beside the published ones. The coding tasks are optional and take up to 20 minutes: the model fixes small JavaScript files in a temporary folder, and the script then **runs that JavaScript** to test it. Results stay on your PC, in the `comparison` folder.

## Commands

Everything in the menu is also a command. Open PowerShell in the `localcoding` folder (in File Explorer, right-click the folder and choose **Open in Terminal**):

```powershell
.\LocalCoding.cmd list                                  # the table and the ids below
.\LocalCoding.cmd install basalt-qwen4                  # download only
.\LocalCoding.cmd start basalt-qwen4 -ContextK 256      # run in this window
.\LocalCoding.cmd code basalt-qwen4 -Agent Copilot -Project C:\src\app
.\LocalCoding.cmd check                                 # is the running model ready for agents?
.\LocalCoding.cmd benchmark -Long                       # a 112K-token prompt
.\LocalCoding.cmd benchmark -CodingTasks -Agent OpenCode
.\LocalCoding.cmd stop
```

- **Models** go to `LocalModels\localcoding` in your user folder. To use another drive, run `.\LocalCoding.cmd list -ModelDirectory E:\Models` once. Setup checks files you already have there against their SHA-256 and reuses them. An interrupted download continues where it stopped.
- **Engines, agents and Python** go in this folder. OpenCode and Basalt also keep files in your user folder: `.config\opencode`, `.cache\opencode`, `.local`, `.cache\basalt` and `AppData\Local\npm-cache`. OpenCode downloads about 140 MB of these the first time it runs. If your PC lacks the Microsoft Visual C++ runtime, Windows asks permission to install it. PATH, the page file, the firewall and the GPU's memory share are not changed.
- **Update** by running the first command again, or `git pull` in a clone. When the update has a newer engine, the next start asks before downloading it, stops a running model from this folder, and replaces the old engine. Models are not downloaded again.
- **Remove** by deleting this folder and the model folder. The agents' chat history is in `copilot-home` here and in `.local\share\opencode` in your user folder.

## Use it from other devices at home

A fresh install answers this PC only. To let your home network in, set up a model first, connect to that network, and run this once from an administrator PowerShell in the `localcoding` folder, with your adapter's name:

```powershell
powershell -ExecutionPolicy Bypass -File .\Enable-LanFirewall.ps1 -InterfaceAlias 'Wi-Fi'
```

If Windows marks your home network Public, add `-TrustProfileName <exact network name>` to mark it Private first. Then restart the model. It prints the address to use from other devices.

**There is no password.** Anyone on that network can use the model, and the connection is plain HTTP. Don't forward these ports on your router.

| Engine | Port | What other devices get |
| --- | ---: | --- |
| Basalt | 9932 | The model API, for agents and apps. No chat page unless you open it, below. |
| llama.cpp | 9931 | The model API and its chat page. |

Basalt's own page can show recent prompts and replies, change settings and unload the model, so while the network can use the model, that page moves to `http://127.0.0.1:9933/`, on this PC only. To give everyone on the network that page too, run the command again with `-OpenBasaltPage` added, then restart the model. Anyone there can then read recent chats and change settings, with no password. Run it without `-OpenBasaltPage` to turn that off.

The command adds one firewall rule for each engine you have set up. Each allows only that engine's program and port, only from your network's own addresses, and only while Windows calls the network Private. Basalt's server is a Python program, so its rule names the copy of Python in this folder. If you add Basalt later, or updating this folder changes that Python, run the command again. Without a matching rule, the model answers this PC only.

`Start Qwen4.cmd` starts Qwen4 on llama.cpp directly and asks for a context size. To remove the rules, from the same kind of window:

```powershell
powershell -ExecutionPolicy Bypass -Command "Remove-NetFirewallRule -Name (& .\Get-InferenceEndpoint.ps1).RuleName, (& .\Get-InferenceEndpoint.ps1 -Engine Basalt).RuleName"
```

## What's not here

- **Strata:** as of v0.2.44 it has no native Windows ARM64 release. A version built from source on this Surface loaded Qwen3.8 Flash Next, but its first coding request used up Windows memory so quickly that it had to be stopped.
- **Ollama and LM Studio:** both have their own installers for Windows on ARM and work without this repository.

## Licenses

The scripts here are [MIT](LICENSE). Engines, agents and models are downloaded from their publishers and keep their own licenses: llama.cpp, Basalt and OpenCode are MIT, Copilot CLI is proprietary, and Qwen4 and Muse Glimmer are Apache-2.0. Muse Glimmer also has a usage policy from Meta. Versions, sources and checksums are in [catalog.json](catalog.json).

Maintainers: `Test-Acceptance.ps1` checks all of this from a clean clone and needs PowerShell 7 and git. [Moving to a new Basalt release](MEASUREMENTS.md#moving-to-a-new-basalt-release) is described with the measurements.
