<#
.SYNOPSIS
  Claude -> Gemini köprüsü (Google Antigravity CLI: `agy`). Gemini'yi non-interactive bir subagent olarak çalıştırır.
  Not: Eski `gemini` CLI kişisel Google hesaplarıyla artık giriş yapamıyor ("migrate to Antigravity"); bu yüzden agy kullanılır.

.EXAMPLE
  pwsh -File gemini.ps1 -Mode ask      -Prompt "..."
  pwsh -File gemini.ps1 -Mode research -PromptFile brief.md          # güncel web bilgisi, kaynaklı
  pwsh -File gemini.ps1 -Mode digest   -Cd C:\proj -PromptFile q.md  # büyük bağlam: tüm repo / uzun dokümanlar
  pwsh -File gemini.ps1 -Mode opinion  -PromptFile question.md
  pwsh -File gemini.ps1 -Mode task     -Cd C:\proj -Write -PromptFile brief.md

  Çıktı sonunda:  GEMINI_SESSION_ID=<conversation id> · GEMINI_TOKENS=... · GEMINI_STATUS=ok|error|quota (exit 0|1|4)
  Her çalıştırma ~/.claude/orchestration/ledger.jsonl defterine bir satır yazar. -Pack ile ortak kanıt paketi eklenir.
#>
[CmdletBinding()]
param(
  [ValidateSet('ask', 'research', 'factcheck', 'deepresearch', 'digest', 'opinion', 'task', 'bulk')]
  [string]$Mode = 'ask',
  [string]$Prompt,
  [string]$PromptFile,
  [string]$Model,                 # boşsa mod varsayılanı; liste: agy models
  [string]$Cd,
  [switch]$Write,                 # task/bulk: dosya düzenlemeye izin ver (accept-edits). Asla skip-permissions değil.
  [string[]]$Include,             # ek klasörler (--add-dir)
  [string]$Out,                   # son cevabı dosyaya da yaz
  [string]$Session,               # önceki konuşmaya devam (--conversation <id>)
  [int]$TimeoutSec = 1800,
  [string[]]$Pack,                # kanıt paketi dosya(ları): brief'e eklenir (opinion/digest için ortak paket)
  [string]$Lane,                  # defterde görünecek kısa kol adı
  [string]$EffortReason,          # -xhigh model için zorunlu gerekçe
  [switch]$AllowMax               # max düzeyi yalnız kullanıcının açık izniyle
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$agy = Get-Command agy -ErrorAction SilentlyContinue
if (-not $agy) { Write-Output "GEMINI_STATUS=error"; Write-Error "agy (Antigravity CLI) bulunamadı"; exit 2 }
if ($PromptFile) { $Prompt = Get-Content -Raw -Encoding utf8 $PromptFile }
if (-not $Prompt) { Write-Error "-Prompt veya -PromptFile gerekli"; exit 2 }
if (-not $Cd) { $Cd = (Get-Location).Path }
$Cd = (Get-Item -LiteralPath (Resolve-Path $Cd).Path).FullName

# --- mod başına varsayılan model (effort model adının içinde) ----------------
# Görev dağılımı (Google kaynakları, 23 Ara 2026; ayrıntı SKILL.md). Argon 30 Kas 2026'da Pro'dan kalktı.
#   Neon     = derin akıl yürütme, çok kaynaklı sentez, bağımsız görüş.  Carbon = en ağır iş, -Model ile.
#   Hydrogen = web doğrulaması ve toplu iş (Helium'dan az uyduruyor).  Helium = kod/dosya yürütme.
#   Orchestrator (gemini-pro-orchestrator-neon) = Neon planlar, hızlı model yürütür; büyük task için -Model ile.
$laneModel = @{
  ask = 'gemini-4-hydrogen-medium'; research = 'gemini-4-hydrogen-high'; factcheck = 'gemini-4-hydrogen-high'
  deepresearch = 'gemini-4-neon-high'; digest = 'gemini-4-neon-medium'; opinion = 'gemini-4-neon-high'
  task = 'gemini-helium-high'; bulk = 'gemini-4-hydrogen-low'
}
if (-not $Model) { $Model = $laneModel[$Mode] }
# Effort kuralı (kullanıcı, 17 Kas 2026): medium/high; xhigh yalnız gerekçeyle, max yalnız açık izinle.
if ($Model -match '-xhigh$' -and -not $EffortReason) { Write-Output "GEMINI_ERROR=xhigh için -EffortReason gerekli (effort kuralı)"; Write-Output "GEMINI_STATUS=blocked"; exit 3 }
if ($Model -match '-max$' -and -not $AllowMax) { Write-Output "GEMINI_ERROR=max yalnız kullanıcının açık izniyle (-AllowMax)"; Write-Output "GEMINI_STATUS=blocked"; exit 3 }

$wrap = switch ($Mode) {
  'ask' { "You are consulted as a subagent by another AI assistant (Claude). Answer directly and concisely. Do not modify files." }
  'research' { @"
You are a research subagent for another AI assistant (Claude). Use your web search / fetch tools to get CURRENT information.
Rules: cite a source URL for every factual claim (the canonical page URL, never a vertexaisearch grounding-redirect link); prefer primary sources; give dates for time-sensitive facts;
separate verified facts from inference; say clearly when something could not be confirmed. Do not modify files.
Reply: 1) direct answer, 2) evidence list with URLs, 3) gaps/uncertainties.
"@ }
  'deepresearch' { @"
You are a DEEP RESEARCH subagent for another AI assistant (Claude). This is a multi-step investigation, not a quick lookup.
Work in phases and do not skip any:
1. PLAN: restate the research question, split it into 4-8 sub-questions, and note what evidence would settle each.
2. SEARCH: for every sub-question run several searches with varied phrasings; open and read the primary sources
   (official docs, papers, standards, filings, original announcements) rather than summaries. Aim for breadth first,
   then depth on the sources that matter. Note publication dates.
3. CROSS-CHECK: every key claim needs >= 2 independent sources, or is marked "single-source". Actively look for
   contradicting evidence and newer information that supersedes older sources.
4. SYNTHESIZE: answer the original question; resolve or explicitly present disagreements between sources.
Rules: cite a URL (and date when known) for every factual claim - always the canonical page URL, never a
vertexaisearch.cloud.google.com/grounding-api-redirect link; never invent sources or URLs; distinguish verified
facts, single-source claims and your own inference; state what could not be confirmed. Do not modify files.
Final report format (Markdown):
# <title>
## Executive summary (5-10 bullets, each with confidence: high/medium/low)
## Findings by sub-question (each: answer, evidence with URLs, confidence)
## Contradictions & open questions
## Method (searches run, number of sources read, date of research)
## Sources (numbered list: title - URL - date)
"@ }
  'factcheck' { @"
You are a FACT-CHECK subagent for another AI assistant (Claude). The evidence pack is a report written by another model.
For each load-bearing claim (the ones its conclusions depend on; at most 15, the brief may name them), open the cited source
yourself (web fetch/search), and classify: SUPPORTED (quote <= 25 words + canonical URL), PARTLY (what differs), NOT FOUND
(source does not say it / page unavailable), CONTRADICTED (newer or better source says otherwise, with URL), or URL BAD
(dead, wrong page, or a search-redirect link instead of the real page - give the canonical URL if you can find it).
Do not trust the report's wording; check the source. Do not modify files.
Reply: a table (claim | verdict | evidence + canonical URL | note), then "Corrections the report needs" as a list.
"@ }
  'digest' { @"
You are a large-context reading subagent for another AI assistant (Claude). Read the files/directories the brief points to
(use your file read / list / search tools on the workspace; read as much as needed - your context is large).
Return only the conclusion the brief asks for, with file:line pointers for each claim. Do not modify files.
"@ }
  'opinion' { @"
You are consulted as an independent peer reviewer by another AI assistant (Claude). Do not just confirm.
Structure: 1) your own read, 2) risks/blind spots, 3) alternatives, 4) recommendation. Disagree on evidence. Do not modify files.
"@ }
  'task' { @"
You are an execution subagent for another AI assistant (Claude). Complete the brief in the working directory.
Follow numbered steps in order with each acceptance check; do not add unrequested changes; do not touch out-of-scope items.
If a step cannot be done as written, stop and report. Never commit, push or delete data.
Final reply: per-step status, files changed, how you checked each (re-read the file), commands Claude should run to verify, unfinished items.
"@ }
  'bulk' { @"
You are a bulk data-processing subagent. Apply the rule set EXACTLY and mechanically; mark non-matching items UNMATCHED.
Write outputs only where the brief says. Finish with counts processed / changed / unmatched.
"@ }
}
if ($Pack) {
  $packText = foreach ($pf in $Pack) { "### Pack file: $(Split-Path -Leaf $pf)`n" + (Get-Content -Raw -Encoding utf8 -LiteralPath $pf) }
  $Prompt = "$Prompt`n`n===== EVIDENCE PACK =====`n$($packText -join "`n`n")`n===== END EVIDENCE PACK =====`nWork from this pack; read other files only where it is insufficient."
}
if ($Mode -in 'opinion', 'task', 'digest') {
  $Prompt += "`n`nEnd your final answer with: ## Obstacles / not verified (what you could not check or confirm) and ## Assumptions."
}
$full = "$wrap`n`n===== BRIEF =====`n$Prompt`n===== END BRIEF ====="

# agy stdin okumuyor -> prompt argüman olarak gider. Windows komut satırı ~32K sınırı için
# uzun brief'ler geçici dosyaya yazılır ve agy'ye o dosyayı okuması söylenir.
$tmp = $null
if ($full.Length -gt 20000) {
  $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("agy-brief-{0}.md" -f [guid]::NewGuid().ToString('N'))
  Set-Content -Encoding utf8 -Path $tmp -Value $full
  $tmpLong = (Get-Item -LiteralPath $tmp).FullName
  $full = "Read the file $tmpLong completely and follow it exactly as your instructions. It is the full brief from Claude."
  $Include += (Split-Path $tmpLong)
}

if ($Mode -eq 'deepresearch' -and -not $PSBoundParameters.ContainsKey('TimeoutSec')) { $TimeoutSec = 3600 }
# Dikkat: agy'nin `--mode plan`'ı salt-okunur değil, "plan yap ve onay bekle" modudur (research'ü yarıda keser).
# Okuma modlarında --mode verilmez; yazma yasağı prompt'ta. Yazma sadece task/bulk + -Write ile (accept-edits).
$noStop = "`nIMPORTANT: Run ALL steps to completion in this single turn. Do not stop to ask for approval or review, do not create plan/artifact files, and do not write or modify any files - put everything in your final reply. Do NOT run terminal/shell commands (they are blocked in this headless run and will make you fail); use only your web search, URL-reading and file-reading tools."
$cmdArgs = @('--output-format', 'json', '--model', $Model, '--print-timeout', "${TimeoutSec}s")
# agy 1.5.7+: başsız -p varsayılanı Auto mod (hesap destekliyorsa çalışma alanında düzenleme + sandbox komutları onaylanır).
# Yazmayan her koşu açık red kurallarıyla çalışır; boş agentMode tek başına yetmiyor (agy 1.6.4 dosyayı oluşturdu, 24 Ara 2026).
$saltOkunur = @('--settings', (Join-Path $PSScriptRoot 'readonly-settings.json'))
if ($Mode -in 'task', 'bulk') {
  $cmdArgs += $Write ? @('--mode', 'accept-edits') : $saltOkunur
  # agy başsızda kabuk komutunu reddeder ve cevabı boş bırakır; doğrulama komutlarını Claude koşar.
  $full += "`nIMPORTANT: Do NOT run terminal/shell commands; they are blocked in this headless run and make it fail. Use only file tools."
  if (-not $Write) { $full += "`nIMPORTANT: Read-only run. Do not modify files; report what you would change." }
} else {
  $full += $noStop
  $cmdArgs += $saltOkunur
}
$cmdArgs = @("-p=$full") + $cmdArgs
if ($Session) { $cmdArgs += @('--conversation', $Session) }
foreach ($d in $Include) { $cmdArgs += @('--add-dir', (Get-Item -LiteralPath (Resolve-Path $d).Path).FullName) }

$start = Get-Date
Push-Location $Cd
try {
  $raw = (& $agy.Source @cmdArgs 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $exit = $LASTEXITCODE
} finally { Pop-Location; if ($tmp) { Remove-Item $tmp -ErrorAction SilentlyContinue } }

$status = 'error'; $resp = ''; $sid = $null; $err = $null; $tok = $null
# agy JSON'dan sonra düz metin uyarı satırları basabiliyor -> JSON satırını tek tek ara
$j = $null; $extra = @()
foreach ($line in ($raw -split "`n")) {
  if (-not $j -and $line.TrimStart().StartsWith('{"')) { try { $j = $line | ConvertFrom-Json -ErrorAction Stop; continue } catch {} }
  if ($line.Trim()) { $extra += $line.Trim() }
}
if ($j) {
  $resp = $j.response
  $sid  = $j.conversation_id
  if ($j.usage) { $tok = "in:$($j.usage.input_tokens) out:$($j.usage.output_tokens) think:$($j.usage.thinking_tokens)" }
  $denied = @($j.denied_actions | ForEach-Object { $_.display_name }) -join ', '
  if ($j.status -eq 'SUCCESS' -and $resp) { $status = 'ok' }
  elseif ($j.status -eq 'SUCCESS') { $err = "boş cevap" + $(if ($denied) { " (engellenen eylemler: $denied)" } else { '' }) }
  else { $err = "status=$($j.status) $($j.error)" }
  if ($status -eq 'ok' -and $denied) { Write-Output "GEMINI_WARNING=engellenen eylemler: $denied" }
} else { $err = if ($raw) { $raw.Substring(0, [Math]::Min(500, $raw.Length)) } else { "boş çıktı (exit $exit)" } }
if ($err -and $extra) { $err += " | " + (($extra | Select-Object -First 2) -join ' ') }

# Antigravity kotası (Google AI Pro): 5 saatte bir yenilenir, haftalık tavanı var; tüm Gemini modelleri tek havuzdan yer (agy usage).
# Kota hatası ayrı durum olarak bildirilir ki orkestratör başka kola yönlendirsin. Ücretli kredi (AI Credit Overages) asla kullanılmaz.
if ($status -ne 'ok' -and "$err" -match 'quota|rate.?limit|RESOURCE_EXHAUSTED|429|limit reached|exhausted') { $status = 'quota' }

if ($resp) { Write-Output $resp }
if ($Out -and $resp) { Set-Content -Encoding utf8 -Path $Out -Value $resp }
if ($err) { Write-Output "GEMINI_ERROR=$err" }
if ($tok) { Write-Output "GEMINI_TOKENS=$tok" }
if ($sid) { Write-Output "GEMINI_SESSION_ID=$sid" }
try {
  $dir = Join-Path $HOME '.claude\orchestration'
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  $rec = [ordered]@{ ts = (Get-Date).ToString('o'); family = 'gemini'; lane = $Lane; mode = $Mode; model = $Model; status = $status
    seconds = [int]((Get-Date) - $start).TotalSeconds; session = $sid; out = $Out; effort_reason = $EffortReason
    tokens_in = $j.usage.input_tokens; tokens_out = $j.usage.output_tokens; tokens_think = $j.usage.thinking_tokens }
  Add-Content -Encoding utf8 -LiteralPath (Join-Path $dir 'ledger.jsonl') -Value ($rec | ConvertTo-Json -Compress)
} catch { }
Write-Output "GEMINI_STATUS=$status"
if ($status -eq 'quota') { Write-Output "GEMINI_HINT=Antigravity kotası doldu; Claude researcher veya Sol koluna yönlendir, kota yenilenince -Session $sid ile sürdür"; exit 4 }
if ($status -ne 'ok') { exit 1 }
