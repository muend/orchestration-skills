---
name: gemini
description: "Bridge to Google Gemini through the local Antigravity CLI (`agy`, subscription sign-in) as a sub-agent. Use for deep research with cited reports (Gemini 4 Neon), current web facts and fact-checking citations (Gemini 4 Hydrogen), reading a whole repo or many long documents outside Claude's context, a third opinion from another model family, or when the user asks for Gemini or Google, and whenever the orchestration skill routes a lane to Gemini."
---

# Gemini sub-agent bridge (Antigravity `agy`)

The old `gemini` CLI can no longer sign in with personal Google accounts. The Antigravity CLI `agy` (1.6.4 as
of 24 Dec 2026) is installed and signed in with the user's Google AI Pro account. **Subscription only: never use or ask
for a `GEMINI_API_KEY`, never enable "AI Credit Overages".** Always call through the wrapper:

```
pwsh -NoProfile -File "$HOME\.claude\skills\gemini\scripts\gemini.ps1" -Mode <mode> -PromptFile <brief.md> -Lane <name> [options]
```

Runs take 10 s to several minutes (deep research up to ~60 min): use `timeout: 600000` or `run_in_background: true`.

## Models on this account (`agy models`, verified 23 Dec 2026)

| Model | Levels | What it is | Use it for |
|---|---|---|---|
| **Gemini 4 Neon** `gemini-4-neon-*` | low · medium · high · xhigh | Frontier reasoning at daily speed; Google's lowest fabrication rate in its own Antigravity testing; 512K context | deep research, digest, independent opinion |
| **Gemini 4 Carbon** `gemini-4-carbon-*` | low · medium · high | Largest model, for the deepest long-horizon work; Neon costs ~32 % less per task | `-Model gemini-4-carbon-high` when Neon failed verification or the stakes justify it |
| **Gemini Helium** `gemini-helium-*` (no "4") | low · medium · high · xhigh | Hydrogen's successor (18 Dec 2026): better at code and tool loops, >40 % fewer output tokens; 512K context | `task` execution. Never `low` on unfamiliar code |
| **Gemini 4 Hydrogen** `gemini-4-hydrogen-*` | low · medium · high · xhigh | Previous fast model | web facts, fact-checking, bulk |
| **Orchestrator** `gemini-pro-orchestrator-neon` (or `gemini-pro-orchestrator` = Carbon) | — | Planner model + fast executor in one run | big multi-step `task` runs (`-Model`) |
| Claude Opus 5.5 / Sonnet 5.5 `claude-opus-5-5-*`, `claude-sonnet-5-5-*` | low · medium · high | Billed to a **separate** "Claude and GPT" pool | spare Claude capacity when the Claude Code budget is low |

**Gemini 4 Argon is gone** from Pro (removed 30 Nov 2026; Enterprise only): any `argon` name fails within seconds.

**Why facts stay on Hydrogen:** on AA-Omniscience Helium hallucinated 18 % at xhigh against Hydrogen's 8 %, and about 30 % at low
(third-party report, [eraofminds](https://eraofminds.com/blog/gemini-helium-antigravity/)). Google claims the opposite for coding
sessions (fabricated claims nearly halved), so Helium gets the execution work only.

Sources: [Neon](https://antigravity.google/blog/gemini-4-neon-in-google-antigravity/) ·
[Helium](https://blog.google/innovation-and-ai/models-and-research/gemini-models/introducing-gemini-helium/) ·
[model table](https://antigravity.google/docs/models/) · [plans](https://antigravity.google/docs/plans/).
Effort is part of the model name (`agy --effort` conflicts with it). Re-check `agy models` and `agy changelog` when something looks off.

## Modes

| Mode | Default model | Writes? | Use for |
|---|---|---|---|
| `deepresearch` | **gemini-4-neon-high** | no | Multi-step investigation → cited Markdown report (plan → search → cross-check → synthesize). Always `-Out report.md`. 60-min default timeout |
| `factcheck` | **gemini-4-hydrogen-high** | no | Re-open the load-bearing citations of a report (`-Pack report.md`) → SUPPORTED / PARTLY / NOT FOUND / CONTRADICTED / URL BAD table + corrections. Run after every deep research whose conclusion you'll act on |
| `research` | gemini-4-hydrogen-high | no | Quick current facts with a URL per claim |
| `digest` | gemini-4-neon-medium | no | Read a big area (`-Cd`, `-Include dirA,dirB`) and return the conclusion or an evidence pack with file:line. `-Model gemini-4-neon-high` when a judge depends on it |
| `opinion` | gemini-4-neon-high | no | Independent peer review / third opinion |
| `ask` | gemini-4-hydrogen-medium | no | Quick question |
| `task` | gemini-helium-high | only with `-Write` (accept-edits in `-Cd`) | Execution by Gemini (when the user asks). Large multi-step: `-Model gemini-pro-orchestrator-neon` |
| `bulk` | gemini-4-hydrogen-low | only with `-Write` | Mechanical batch work under exact rules |

Options: `-Model` · `-Out <file>` · `-Session <GEMINI_SESSION_ID>` · `-Include <dirs>` · `-TimeoutSec` ·
`-Pack a.md,b.md` (shared evidence pack, e.g. the same pack astra judges) · `-Lane <name>` (ledger label) ·
`-EffortReason "<why>"` (required for any `-xhigh` model) · `-AllowMax` (only with the user's explicit OK).

**Effort rule (user, 17 Nov 2026):** medium or high. Any `-xhigh` only with a stated `-EffortReason`
(the script refuses it otherwise, exit 3). For deep reasoning go up a model (Neon-high → Carbon-high), not up to xhigh.

## Safety and headless behaviour (handled by the script)

- `agy` 1.5.7+ starts headless `-p` runs in **Auto** mode where the account offers it (auto-approves workspace edits
  and sandboxed commands). Every run without write access therefore passes `--settings scripts/readonly-settings.json`,
  whose deny rules (`write_file(*)`, `command(*)`) block file writes, edits and shell commands while reading and web
  search keep working. The lane says in its answer that it was blocked; `denied_actions` stays empty.
  Tested 24 Dec 2026 on 1.6.4: `"agentMode": ""` alone no longer stops writes, and `"toolPermission": "strict"` also blocks
  reading. Re-test after an `agy` update: ask for a file with only this settings file and check that none appears.
- `task`/`bulk` cannot run shell commands either (auto-denied, and the run then returns an empty answer), so the wrapper forbids
  them; the lane lists the verification commands and Claude runs them.
- `--mode plan` is "plan and wait for approval", not read-only, so it is not used; `task`/`bulk` without `-Write` get the deny rules too.
- Read-only lanes are told not to run shell commands, not to stop for approval and not to create files.
- Prompts go as an argument (agy ignores stdin); briefs over ~20K chars go via a temp file.
- Citations must be canonical page URLs; Gemini sometimes emits `vertexaisearch…/grounding-api-redirect/…` links,
  which are not checkable later. The research/deepresearch wrappers forbid them; `factcheck` flags them as URL BAD.

## Quota (Antigravity, Google AI Pro)

Refreshes every 5 hours with a weekly cap. **See what is left with `agy usage`** (weekly and 5-hour, free to call).
**All Gemini models share one pool**, so switching between them does not help once it is empty; a cheaper model only
drains it more slowly. The Claude models inside `agy` have their own pool. `agy` sends a ~15k-token system prompt with every
request, so batch questions into one brief. A quota error ends the run with `GEMINI_STATUS=quota` (exit 4): reroute per
the orchestration fallback chain and resume with `-Session` after the refresh. Every run is appended to
`~/.claude/orchestration/ledger.jsonl` (family `gemini`).

**Not available on the subscription path:** Google's managed *Gemini Deep Research agent* (Interactions API,
`deep-research-*-preview`) needs a billed API project, so we don't use it. Our `deepresearch` mode is the
subscription equivalent (Neon-high with a plan → search → cross-check → synthesize wrapper). The Deep
Research inside the Gemini web app is included in Pro, but it's interactive only. The user can run it by
hand if they want a second report.

Not used by this bridge: `/swarm` (preview, quota-heavy) and `run_workflow` (agy's own fan-out). Fan-out
stays with the orchestration skill so each lane is briefed, logged and verified separately.

## Output contract

The final answer text, then these lines:
- `GEMINI_WARNING=` (blocked actions, if any)
- `GEMINI_ERROR=` (if any)
- `GEMINI_TOKENS=`
- `GEMINI_SESSION_ID=`
- `GEMINI_HINT=` (on quota)
- `GEMINI_STATUS=ok|error|quota|blocked`, with exit code 0 | 1 | 4 | 3. Exit 1 is also returned on an empty answer.

`opinion`, `task` and `digest` answers end with `## Obstacles / not verified` and `## Assumptions`.

As a **scout** outside the Codex limit, `digest` is the preferred way to build an evidence pack for an Astra judge.
Ask for the pack format from the orchestration skill (§5) instead of a conclusion.

## Briefing

- **deepresearch:** give it the following:
  - the research question and the decision it feeds
  - scope in/out
  - the sub-topics you already know matter
  - what is *already established* (so it doesn't redo it)
  - recency ("as of <date>")
  - preferred source types (papers, official docs, filings)
  - target length and language of the report

  Always pass `-Out`. Leave out private data the user hasn't cleared: describe the person or project
  anonymously unless it is already public.

  Then run `factcheck` with `-Pack <report>`, naming the 5–15 claims your decision rests on, and surface the
  report's "Contradictions & open questions" to the user.
- **factcheck:** the list of load-bearing claims (or "the executive summary bullets"). Cheap and fast on
  Hydrogen. Fix the report or flag the claims it marks NOT FOUND / CONTRADICTED / URL BAD.
- **research:** the exact question, recency requirement, source types and answer length. Gemini's search can
  lag the live web. It is told to flag what it could not confirm; pass those gaps on.
- **digest:** exact paths, the question, answer format, "file:line for every claim". Prefer this over
  reading dozens of files into Claude's own context.
- **opinion:** the same neutral peer brief you'd give gpt-6.3-astra (problem, evidence, options, uncertainty), never
  your conclusion to rubber-stamp. Run it in parallel with astra for multi-model consensus, with the same `-Pack`.
- **task/bulk:** the same detailed step/acceptance or rule/example format as the codex skill.

## Rules

1. Gemini's answer is a claim. Verify code changes and spot-check cited sources (`factcheck`, or open 2–3 URLs yourself) before relying on them.
2. Briefs go to Google: no secrets, credentials or private data the user hasn't cleared.
3. Never pass `--dangerously-skip-permissions`. Write access only via `-Write` inside the intended folder.
4. On `GEMINI_STATUS=error` with an auth message, ask the user to open Antigravity / run `agy` once and
   sign in; don't loop retries.
