# orchestration-skills

A skill set for **Claude Code** that turns one Claude session into an orchestrator over three model families:

- **Claude sub-agents**: Fable (hardest roles), Opus, Sonnet and Haiku tiers, through the Agent tool.
- **OpenAI Codex CLI**: the GPT-6.x family. This lane also handles **image generation**, which Claude can't do.
- **Google Gemini**: Gemini 4 Neon (deep research, huge-context digests), Gemini 4 Hydrogen (web facts, fact-checking) and
  Gemini Helium (execution), through the Antigravity CLI `agy`.

**Subscription models only.** Every lane runs on a signed-in account: Claude Code, ChatGPT Plus/Pro (Codex) and
Google AI Pro (Antigravity). Nothing uses a pay-per-token API key.

**Who it's for:** Claude Code users on Windows who also have a ChatGPT Plus/Pro (Codex) and/or Google AI Pro (Antigravity) sign-in.

The main session does the work itself unless handing it off clearly pays: large independent parts, bulk work, something Claude can't do, or a genuinely independent opinion. When it does pay, the main session keeps the plan, the briefs, the hard calls and the final synthesis, and each piece goes to the cheapest lane that can carry it, or to the family that is best at it.

## Contents

```
skills/
  orchestration/   routing policy: which lane gets what, brief style per lane, patterns, rules
  codex/           bridge to `codex exec` (modes: scout, judge, task, image, opinion, bulk, ask, review) + codex.ps1
                   (effort + subscription-limit guards, evidence packs, cost ledger, -DryRun)
                   codex-watch.py: read-only live view of running lanes + 5-hour/weekly limit
                   image-profiles.json: role presets for images (photoreal, illustration, icon, ui-asset, text-heavy)
  codex-image/     detailed art-direction brief template for image generation via gpt-6.2-sol
  gemini/          bridge to Gemini via `agy` (modes: deepresearch, factcheck, research, digest, opinion, ask, task, bulk)
                   (shared evidence packs, quota status, cost ledger)
                   readonly-settings.json: keeps the read-only modes from writing
  orchestration/scripts/ledger.py   cost per model/mode from ~/.claude/orchestration/ledger.jsonl
agents/
  apex-worker.md     Fable  – hardest roles: critical architecture, problems that failed on Opus, adjudication
  deep-worker.md     Opus   – multi-file implementation, real debugging, judgment-heavy work
  scoped-worker.md   Sonnet – scoped edits, pattern clones, templated changes
  researcher.md      Sonnet – read-only wide reading, returns conclusions with pointers
  bulk-processor.md  Haiku  – mechanical batch work under exact rules
  verifier.md        Sonnet – read-only check of another agent's "done" claim
install.ps1        installs skills and agents into ~/.claude (copy, or -Link for symlinks)
```

## Routing at a glance

| Work | Lane |
|---|---|
| Plan, hard judgment, integration, synthesis | main Claude session |
| Hardest roles, adjudicating disagreements between model families | `apex-worker` (Fable) |
| Medium-high implementation / debugging | `deep-worker` (Opus) |
| Scoped edits, lookups | `scoped-worker` (Sonnet) |
| Wide reading → conclusion | `researcher` (Sonnet) or Gemini `digest` |
| Verify a delegate's claim | main Claude session; `verifier` (Sonnet) when the check is itself a large job |
| Bulk mechanical data work | `bulk-processor` (Haiku) or `gpt-6-luna` |
| **Images: generate or edit** | `gpt-6.2-sol` via `codex-image`, plus a role profile |
| **Deep research → cited report** | Gemini 4 Neon (`gemini -Mode deepresearch`), then Gemini 4 Hydrogen (`-Mode factcheck`) |
| Hardest GPT-side judgment (security, architecture, strategy) | scout → `gpt-6.3-astra` judge (`codex -Mode judge -Pack`): strongest, limit-expensive, one lane at a time |
| GPT-side execution, scouting | `gpt-6.2-sol` (`codex -Mode task` / `scout`): the everyday model, at about a quarter of Astra's token price |
| Second opinion | `gpt-6.3-astra` (`codex -Mode opinion`) |
| Current web facts with sources | Gemini `research` |
| Third opinion / multi-model consensus | Gemini `opinion` + astra in parallel |

## Budgets, scout → judge and the ledger

Every lane runs on a subscription, so the real constraint is three separate quotas: Claude Code, Codex (5-hour and
weekly windows) and Antigravity (5-hour refresh, weekly cap). Measured on a Plus sign-in: three GPT-6.2 Astra lanes at
`xhigh` plus one Sol lane took Codex's 5-hour window from 47 % to 99 % in about 20 minutes, ~90 % of it re-sent cached
context. The skill set is built around that:

- **Scout → judge.** Wide reading runs on the most plentiful budget (Claude `researcher`, Gemini `digest`, or
  `codex -Mode scout` on Sol) and returns an *evidence pack* (path:line excerpts per question). The strongest model then
  judges only the pack: `codex -Mode judge -Pack pack.md` (Astra). The same pack feeds Gemini for a comparable third opinion.
- **Guards in the bridge.** Effort stays at `medium`/`high`; `xhigh` needs `-EffortReason`, `max`/`ultra` need
  `-UserApproved`. Astra is refused at ≥ 60 % of the 5-hour window, every Codex lane at ≥ 85 % (`CODEX_STATUS=blocked`,
  exit 3). A lane that hits the limit returns `limit`/`quota` (exit 4) and is resumed with `-Session` after the reset.
- **Ledger.** Both bridges append one line per run to `~/.claude/orchestration/ledger.jsonl`;
  `python skills/orchestration/scripts/ledger.py` shows cost per model and mode. `codex-watch.py` shows running lanes and
  the live limit.
- **Mandatory "Obstacles / not verified" ending** on judgment and execution answers (GPT-6.3 Astra's system card notes
  that it still omits known obstacles and is more likely to proceed without asking for permission).

## Requirements

- Windows with **PowerShell 7** (`pwsh`). The bridge scripts use PS7 syntax.
- [Claude Code](https://claude.com/claude-code).
- **Codex CLI** version 0.167 or later, signed in. Older versions reject the GPT-6.x models.
  ```
  npm i -g @openai/codex
  codex login
  ```
- **Google Antigravity**, signed in once. It provides `agy`. The standalone `gemini` CLI no longer accepts personal Google accounts.

## Install

```powershell
pwsh -File install.ps1 -Check   # see which external CLIs are present
pwsh -File install.ps1          # copy into ~/.claude/skills and ~/.claude/agents
pwsh -File install.ps1 -Link    # or symlink, so `git pull` updates them (may need Developer Mode on Windows)
```

The installer replaces the installed copy of each skill and agent, so bring local edits back into this repo first.

Then start a new Claude Code session. The agents are loaded when a session starts, each with its own model and effort level.

## Using the bridges directly

```powershell
$codex  = "$HOME\.claude\skills\codex\scripts\codex.ps1"
$gemini = "$HOME\.claude\skills\gemini\scripts\gemini.ps1"

pwsh -File $codex  -Mode image   -PromptFile brief.md -Out assets\hero.png
pwsh -File $codex  -Mode image   -ImageProfile icon -PromptFile icon.md -Out assets\icon.png   # transparent
pwsh -File $gemini -Mode deepresearch -PromptFile question.md -Out research\report.md
pwsh -File $codex  -Mode image   -Session <CODEX_THREAD_ID> -Prompt "Keep everything; change only: ..."
pwsh -File $codex  -Mode task    -Cd C:\proj -Write -PromptFile steps.md
pwsh -File $codex  -Mode opinion -PromptFile question.md
pwsh -File $gemini -Mode research -Prompt "Latest stable X as of today?"
pwsh -File $gemini -Mode digest   -Cd C:\proj -PromptFile question.md
```

Each script ends with machine-readable lines:
- Codex: `CODEX_IMAGE=`, `CODEX_THREAD_ID=` and `CODEX_STATUS=ok|error`
- Gemini: `GEMINI_SESSION_ID=` and `GEMINI_STATUS=ok|error`

## Notes and caveats

- **Briefs sent to external lanes go to OpenAI or Google.** Keep secrets and private data out of them.
- **Image model selection.** On the ChatGPT sign-in, Codex's built-in image tool only takes a prompt,
  reference images and a transparent-background flag. The server picks the image model, so you can't
  choose a specific one (e.g. GPT Image 2.6 Sunburst/Flare) without the paid API. Role profiles and the
  brief are the levers instead.
- **Images.** Codex saves the images it generates under `~/.codex/generated_images/<thread_id>/`. `codex.ps1` copies them from there to `-Out`. It checks that each file really is a PNG, JPEG or WebP, so an SVG drawn as a fallback is rejected.
- **Sandboxes.** Lanes run read-only by default. File writes need `-Write` and are limited to `-Cd`. The scripts never use the "bypass all approvals" flags.
- **Gemini research** can lag the live web. The lane is told to flag what it could not confirm, so cross-check anything decision-critical.
- **Not measured.** Routing has not been benchmarked for speed, cost or quality.
- **Credits.** The routing policy is adapted from a user-supplied "fable-orchestration" delegation policy and extended with Gemini lanes and named Claude agents.

## License

Apache-2.0. See [LICENSE](LICENSE).
