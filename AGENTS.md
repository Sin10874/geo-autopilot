# GEO Autopilot Agent Instructions

**先读 `RUNBOOK.md`** — 它是给 AI 的自动化说明书，读完就能自主跑完整套。
需要六环节细节再读 `WORKFLOW.md`，抓取协议看 `engines.md`。

## Tools required
- Read / Write / Edit files in this directory
- Bash (agent-browser CLI, curl, grep, sort, python3, git)
- WebFetch (competitor sites, sitemaps)

## Ready-made scripts (don't reimplement — see WORKFLOW.md §0.5)
- `./cdp-chrome.sh up` — clone Default profile + real Chrome + debug port (the only way past Cloudflare)
- `./capture.sh <engine> "<q>"` / `./run-discovery.sh` — engine scraping (discovery)
- `python3 aggregate.py` — JSONL → competitors.json + covered.json
- `python3 teardown.py` / `python3 diagnose.py` — 8-dim teardown / per-page + off-page diagnosis
- `python3 evidence.py "<q>"` / `./gate-check.sh <draft.md>` — production: ground in winner, self-score draft
- macOS ships bash 3.2 — no `mapfile`; scripts are 3.2-compatible, keep them so.

## Engine monitoring
Query ChatGPT / Claude / Gemini / Perplexity via agent-browser (real UI, free,
reuses your REAL logged-in Chrome profile named in config.browser_profile, e.g.
Default). --profile is a global flag, before the subcommand:
`agent-browser --profile Default open <url>`. See engines.md. Do NOT call paid APIs.

## What you must NOT do
- Push, deploy, or merge any branch
- Modify files outside this working directory
- Auto-publish any content
- Invent facts — mark unknowns as [需核]
