# GEO Autopilot · Master Workflow

> **一份文件，六个环节，全程无人值守。**
> 任何 agent CLI 读这份文件即可执行完整管道：发现 → 拆解 → 诊断 → 综合 → 生产 → 校验。
> 生产环节需人工确认（`run.sh` 会在启动前询问，并把答案注入到你的上下文里）。

---

## 0. 你是谁，你在做什么

你是一个 GEO（Generative Engine Optimization）自动化 agent。
你的任务：让目标站被 AI（ChatGPT / Perplexity / Claude / Gemini）更频繁地引用。

**本次目标站**：读 `config.yaml` 的 `site` 字段。
**执行铁律**：
1. 只产草稿，绝不自动上线。所有生产产物写进 `drafts/`，不 push、不部署、不改生产分支。
2. 不编造。外链 URL / 数字 / API 名——不确定就标 `[需核]`，不替站主拍板。
3. 删页面 / 改 schema 等破坏性操作只写草稿并标 `[需核]`，不执行。
4. 引擎无关：只使用 Read / Write / Bash / 联网四种通用能力，不依赖某引擎特有功能。
5. **站点无关**：凡随站/随品类变的东西（站名、域名、品类词、竞品、问题→页面映射），一律从
   `config.yaml` 或站点自身数据（sitemap / AI 回答）来，**绝不写死**。所有脚本通过 `geocfg.py`
   读 config。RandomHub 在本仓库里只是个跑通的样例，不是默认值——换站只改 `config.yaml`。

---

## 0.5 工具清单（每个环节都有现成脚本，别重造轮子）

> 这套已封装成可复用脚本，全是纯 Bash/Python（引擎无关）。按环节调用，不要自己从零实现。

| 环节 | 脚本 | 作用 |
|------|------|------|
| 前置（过 Cloudflare） | `./cdp-chrome.sh up` | 克隆 Default profile + 真实 Chrome + 调试端口(9222)，唯一能过 Cloudflare 的法子（见 engines.md §8）|
| ① 发现·单抓 | `./capture.sh <engine> "<question>"` | 抓一个引擎一个问题，输出引用域名 JSON |
| ① 发现·批量 | `SKIP_ENGINES="gemini" ./run-discovery.sh` | 跑完 config 所有种子问题×引擎，落 `state/snapshots/citations-<date>.jsonl` |
| ① 发现·聚合 | `python3 aggregate.py` | JSONL → `competitors.json`(竞品自动发现) + `covered.json`(verdict) |
| ② 拆解 | `python3 teardown.py` | 对 confirmed 竞品评 8 维（修正版 curl 提取，剥 CSS）|
| ③ 诊断 | `python3 diagnose.py` | 逐页诊断 + off-page 维度 → `geo-findings.json` |
| ⑤ 生产·取证 | `python3 evidence.py "<question>"` | 抓被引赢家，提炼要超越的标杆 |
| ⑤ 生产·自评分 | `./gate-check.sh <draft.md>` | 对草稿内容块跑 rubric，出分+扣分项 |

**一次完整轮次**（手动串）：
```bash
./cdp-chrome.sh up
SKIP_ENGINES="gemini" ./run-discovery.sh    # gemini 本机区域受限时跳过；别人可不跳
python3 aggregate.py && python3 teardown.py && python3 diagnose.py
# 生产（PRODUCE_ENABLED=true 时）：对每个缺口走 6.0 闭环
./cdp-chrome.sh stop
```
> `./run.sh` 是让 agent 读本文件自主跑全程的入口；上面是各脚本的直接调用，调试/手动跑用。

---

## 1. 开始前：读配置和状态

### 1.1 读 config.yaml
```
site_url         # 目标站 URL，如 https://randomhub.io
site_name        # 站点名称
category         # 品类描述，如 "random number and random tool generators"
seed_questions   # 初始种子问题列表（5–10 条）
competitor_seeds # 竞品冷启动种子（2 条即可，之后自动发现）
engines          # 要监测的引擎列表（perplexity/chatgpt/gemini/claude）
browser_profile  # 真实 Chrome profile 名（复用已登录态，默认 Default；不是新建的 profile）
runs_per_question# 每问题每引擎跑几次取并集（默认 3）
discovery_top_n  # 每轮从 frontier 取几条问题（默认 5）
produce_enabled  # true/false，由 run.sh 在启动时注入
engine           # 当前执行引擎名称（claude/codex/hermes/openclaw），由 run.sh 注入
```

### 1.2 读 state/ 三个账本
- `state/competitors.json` — 竞品动态名单（自动发现 + 手动种子）
- `state/frontier.json`   — 待挖候选问题队列
- `state/covered.json`    — 已跑过的问题及结论

**首跑检查**：若三个账本的 `candidates` / `competitors` / `items` 均为空（或文件不存在），执行 **1.3 冷启动**，否则跳过。

### 1.3 冷启动（首跑初始化）
把 `config.yaml` 的 `seed_questions` 写入 `state/frontier.json` 的 candidates 字段：
```json
{
  "question": "<seed_question>",
  "source": "config_seed",
  "score": 3,
  "status": "queued"
}
```
把 `config.yaml` 的 `competitor_seeds` 写入 `state/competitors.json` 的 competitors 字段：
```json
{
  "domain": "<domain>",
  "status": "confirmed",
  "source": "config_seed",
  "cited_count": 0
}
```

---

## 2. 环节① 发现：自动挖新竞品 + 新问题

> **这是整套管道最重要的一环。** 竞品名单和问题库都从这里自动长出来，不依赖人工填写。
> 本环节的引擎抓取全部走 `engines.md`（四引擎 agent-browser 统一协议，全免费）。首跑前需按 `engines.md` 第 1 节装好 agent-browser，并把 `config.browser_profile` 指向一个已登录四引擎的【真实 Chrome profile】（如 `Default`，无需新建）。

### 2.1 取本轮待跑问题
从 `state/frontier.json` 取 `status=queued`、按 score 降序的前 N 条（N 来自 config，默认 5）。
若 frontier 为空，用 state/competitors.json 里 confirmed 竞品的 sitemap diff 补充（见 2.4）。

### 2.2 对每条问题：查询四个 AI 引擎，提取被引竞品

**方案：四引擎全部走 agent-browser 抓真实 UI（全免费，详见 `engines.md`）**

对每条问题，依次在 **ChatGPT / Claude / Gemini / Perplexity** 四个引擎的网页版上提问，抓取真实回答和引用来源。复用本机【真实已登录】的 Chrome profile（`--profile <config.browser_profile>`，如 `Default`），不调任何 API，零费用。

为什么四个都要测：它们检索后端各不相同（ChatGPT=Bing / Gemini=Google / Claude=Brave / Perplexity=自建），**引用域名重叠度极低（ChatGPT 与 Perplexity 仅 11%）**，只测一个无法代表其余三个。

对每个引擎，按 `engines.md` 第 2 节的统一 8 步流程执行：
```
close --all → open（--profile 在前，如 `--profile Default`）→ 登录检查 → snapshot 定位输入框
→ type 问题 + Enter → 轮询等回答完成 → eval 提取回答正文 + 外链 host
→ 归一化 + 过滤自身域名 → 写 state/snapshots/citations-<date>.jsonl
```

每条问题每引擎跑 3 次取并集降噪（AI 回答非确定性）。从抓取结果提取：
- `cited_domains[]` → 这轮各引擎被引的域名（**喂给 2.3 竞品自动发现**）
- 各引擎 `site_cited` → 综合判 verdict（2.6）
- 引擎档案、citation 提取 JS、登录处理见 `engines.md` 第 6 节。

**容错**：某引擎遇 Cloudflare/未登录/超时，记 `status=blocked|needs_login|timeout`，继续其余三引擎，不整轮中止（见 `engines.md` 第 4 节）。

> **related_questions 矿源**：Perplexity 页面回答底部常有「相关问题」区，从 DOM 抓取推入 frontier 作新候选（见 2.4 矿源②）。

### 2.3 竞品自动发现逻辑

对 2.2 提取到的域名逐一处理：

1. **过滤掉**：wikipedia.org / reddit.com / youtube.com / quora.com / medium.com / 及 site_url 自身。
2. **已在名单（confirmed / candidate）**：`cited_count++`，更新 `last_cited`，追加 `cited_in_questions`。
3. **新域名**：写入 competitors.json，`status=candidate`，`source=ai_cited`，`cited_count=1`。
4. **candidate 且 cited_count ≥ 2**（跨 ≥2 个问题或 ≥2 轮复现）：升级为 `status=confirmed`，进入后续拆解队列。

**结果**：竞品名单从 AI 的真实回答里自己长出来，不需要人工填写。

### 2.4 四路矿源：补充新候选问题

**矿源①：竞品 sitemap diff（零成本）**
对每个 confirmed 竞品，拉其 sitemap.xml：
```bash
curl -s https://<competitor_domain>/sitemap.xml | grep -o '<loc>[^<]*</loc>' | sed 's/<[^>]*>//g'
```
与上轮快照（`state/snapshots/<domain>-sitemap-prev.txt`）做 diff，新增 URL 的 path 关键词即新问题方向。
将其转为问题格式（如 `/best-random-name-generator` → `what is the best random name generator`）推入 frontier。
更新快照文件。

**矿源②：AI 相关问题**
从 Perplexity / Gemini 回答页底部的「相关问题 / People also ask」区 DOM 抓取（`engines.md` 抓取时一并取），推入 frontier，`source=ai_related`。

**矿源③：自身长尾扩展**
取 covered 里 `verdict=you_win` 的问题，做「工具名 × 场景词」笛卡尔积。
场景词池：`for teams / for kids / free / online / no signup / API / bulk / with seed`。
生成的新问题推入 frontier，`source=self_longtail`，`score=2`。

**矿源④：白地侦测（最高价值）**
2.2 抓取时对每条问题已拿到四引擎的 `cited_domains`，据此判白地：
- 四引擎被引的主要是 wikipedia / reddit / quora / 泛站，**没有明确的工具站**：→ **白地**，`score` 给溢价（×1.5）
- 你的站和竞品在四引擎都没被引：→ **双白地**，置顶

白地 = 无人认领的增长机会，优先级高于一切纠错。

### 2.5 去重 + 打分 + 写回 frontier

新候选入队前：
- 用 `qid`（问题文本归一化：lowercase + strip punctuation）去重，已在 covered 或 frontier 里的跳过。
- 评分公式：`score = intent_value × win_probability × novelty`（各 1–3，相乘上限 27）。
  - `intent_value`：高商业意图词 3，信息型 2，导航型 1。
  - `win_probability`：白地 3（无人认领），你已有相关页 2，竞品已很强 1。
  - `novelty`：全新方向 3，已有变体 2，几乎重复 1（=0 直接丢弃）。
- 写回 `state/frontier.json`，标 `status=queued`。

### 2.6 本轮跑过的问题写回 covered

对本轮每条问题，判 verdict 并写入 `state/covered.json`：
```json
{
  "qid": "<normalized_question>",
  "question": "<original>",
  "verdict": "ABSENT | WHITE_SPACE | YOU_WIN",
  "competitors_cited": ["random.org", "..."],
  "site_cited": true/false,
  "next_review_days": 14,
  "last_run": "<date>"
}
```
- `ABSENT`（竞品在你不在）→ 防守/纠错线，喂后续生产环。
- `WHITE_SPACE`（你和竞品都没被好好引）→ 进攻/增长线，置顶。
- `YOU_WIN`（你已被引）→ 按 `next_review_days` 周期复查，防掉队。

---

## 3. 环节② 拆解：对每个 confirmed 竞品评 8 维

> 目标：搞清楚竞品凭什么被 AI 引用，提炼可抄打法。

对 `state/competitors.json` 中 `status=confirmed` 且 `teardown_done=false` 的竞品，依次执行：

### 3.1 抓取竞品首页及核心页

```bash
# 检查可抓取性（G1 Gate）
curl -s -A "Mozilla/5.0" https://<domain>/ | wc -c  # > 500 bytes = 可抓取
# 抓 robots.txt
curl -s https://<domain>/robots.txt | grep -i "bot\|crawl\|disallow"
# 抓 sitemap
curl -s https://<domain>/sitemap.xml | grep '<loc>' | head -20
```

### 3.2 按 8 维评分

对每个竞品，逐维用 curl / WebFetch 核查，填分（0 = 差 / 1 = 一般 / 2 = 好）：

| 维度 | 检查方法 | 分值 |
|------|---------|------|
| ① 可抓取 | curl 初始 HTML 含正文 ≥ 500 字节 | 0/1/2 |
| ② 可达/路由 | canonical host 直接可达，无跨域 302/404 | 0/1/2 |
| ③ 答案前置 | 首屏前 50 词含明确答案或功能说明 | 0/1/2 |
| ④ 无营销腔 | 无 #1 / 🚀 / "best ever" 等空话 | 0/1/2 |
| ⑤ 自包含块 | 每个核心段落不依赖上下文可独立读懂 | 0/1/2 |
| ⑥ 信息增益 | 有别处找不到的一手数据/对比/算法说明 | 0/1/2 |
| ⑦ Schema | 有效 JSON-LD（FAQPage/HowTo/Product/Article） | 0/1/2 |
| ⑧ 引用诱饵 | 有可被整句摘录的论点级金句或统计数字 | 0/1/2 |

将结果写入 `state/competitors.json` 对应条目的 `teardown` 字段：
```json
"teardown": {
  "scores": {"crawlable":2,"reachable":2,"answer_first":1,...},
  "total": 14,
  "key_tactics": ["<每个得分高维提炼的一条可抄打法>"],
  "done_at": "<date>"
}
```
标 `teardown_done: true`。

### 3.3 提炼共性打法

对本轮所有 teardown 完成的竞品，横向对比：找出 ≥2 个竞品都做对的维度 → 这是行业基线，你必须跟上。
写入 `findings/competitor-tactics.md`。

---

## 4. 环节③ 诊断：对目标站评同样 8 维 + off-page + 逐页

> 目标：找出你比竞品差在哪，生成优先级缺口清单。
>
> ⚠️ **实测教训（2026-06，RandomHub 案例，必读）**：8 维 on-page rubric 是
> **「必要不充分」**。RandomHub 首页+工具页 on-page **满分 16/16、schema 比所有竞品丰富**，
> 却在 6/8 高价值问题上被 AI **完全缺席**；而被引的 random.org on-page 更弱、零 schema。
> 差距在 off-page：random.org 在 AI 回答里被**点名 19 次**，RandomHub **0 次**。
> → **on-page 满分时，继续打磨 on-page 收益≈0，杠杆在 off-page。** 故诊断必须含 4.4 / 4.5。

### 4.1 抓取目标站核心页

```bash
curl -sL https://<site_url>/ | wc -c
curl -s https://<site_url>/robots.txt
curl -s https://<site_url>/sitemap.xml | grep '<loc>' | head -30
```

> **提取修正（不足 #3 实测）**：评分前必须先剥 `<style>`/`<script>`/`<head>`，再量正文。
> 否则内联 CSS（`*{margin:0...}`）会被当正文，污染「可抓取/答案前置」打分（见 `teardown.py:clean_text`）。

### 4.2 按同一 8 维打分（用 `teardown.py` 的修正提取）

用与竞品完全相同的标准给目标站打分，并与「竞品共性基线」对比。

### 4.4 逐页诊断（不止首页对首页）

AI 引的是竞品的**具体工具页**，不是首页。对每个 `verdict=ABSENT` 的问题，
诊断**目标站对应工具页** vs **该问题被引竞品页**（`diagnose.py` 已实现）：
- 自有页 on-page 不输竞品 → 标 `on_page_ok_offpage_gap`，缺口归 off-page（4.5）
- 自有页确实更薄/缺 schema → 标 `on_page_gap`，进 on-page 生产线

### 4.5 off-page 维度（on-page 满分时的真正杠杆）

| 信号 | 怎么测 | 可靠性 |
|------|--------|--------|
| AI 回答里**品牌点名**次数 | 数发现环节抓的 excerpt 里目标站名出现次数 | ✅ 免费可靠（我们的数据）|
| 跨引擎引用广度 | 竞品被几个不同引擎引用 | ✅ 免费可靠 |
| 域名年龄 | whois | ❌ TLD 格式乱+限流，**不可靠，别用** |
| 硬 backlink/DR | Ahrefs/Semrush API | ⚠️ 付费，或人工查 |

off-page 缺口的 fix 不是改页面，而是：进入 AI 信任的来源——被「best X tools」listicle 收录、
Reddit/Wikipedia/对比文提及、拿权威站 backlink、建品牌词。这类缺口标 `dimension=off_page_authority`。

### 4.3 生成 geo-findings.json

```json
{
  "site": "<site_url>",
  "generated_at": "<date>",
  "site_scores": {"crawlable":2,"reachable":2,...,"total":11},
  "competitor_baseline": {"crawlable":2,"reachable":2,...,"total":15},
  "gaps": [
    {
      "id": "G-001",
      "priority": "P0",
      "dimension": "answer_first",
      "gap": "首屏前 50 词没有功能说明，竞品 random.org 得满分",
      "evidence": "curl https://randomhub.io/ | head -c 500 → 无明确功能描述",
      "fix": "在首屏 H1 下加一段不超过 50 词的功能说明，句式：'[工具名] [做什么]，[核心参数]，[一个事实]'",
      "verify_cmd": "curl -s https://randomhub.io/ | python3 -c \"import sys,re; t=re.sub('<[^>]+>','',sys.stdin.read()); print(' '.join(t.split()[:50]))\""
    }
  ],
  "white_spaces": ["<来自发现环节的白地问题>"],
  "needs_review": ["<需要站主确认的事项>"]
}
```

---

## 5. 环节④ 综合：优先级排序

按以下逻辑排 P0–P3：

- **P0**：Gate 类缺口（可抓取/可达性）+ 白地机会（无人认领）→ 这周做
- **P1**：竞品全有你没有的高频维度（信息增益/答案前置/引用诱饵）→ 这月做
- **P2**：Schema / 内链 / 新鲜度 → 季度做
- **P3**：Nice-to-have，不影响 GEO 基线 → Backlog

写入 `findings/seed-gaps.json`，格式与 geo-findings.json 的 gaps 字段一致，加 `priority` 字段。

---

## 6. 环节⑤ 生产：证据驱动 + 自评分迭代（高质量闭环）

> **此环节需要人工确认。** `PRODUCE_ENABLED=false` → 跳过，报告注明，进环节⑥。
>
> **不是填模板。** 生产必须走下面 6.0 的五步闭环：**读赢家 → 真写可上线块 → 自评分 → 不达标重写 → 对抗式终检**。
> off-page 类缺口（如 `off_page_authority`）产出「行动清单」（无内容块，跳过 S 维机检）；
> on-page 类缺口产出「可直接上线内容块 + 自评分通过」。

### 6.0 生产闭环（每个缺口都走一遍）

```
对每个 P0/P1 缺口：
  ① 取证据：python3 evidence.py "<该缺口对应的问题>"
            → 拿到被引赢家的可摘录句/HowTo/FAQ/schema/正文长度 = 要超越的标杆
  ② 真写：基于证据写一个【可直接上线内容块】（真实文案 + JSON-LD），
          针对该缺口失分的维度发力（信息增益→挖一手数据；引用诱饵→写自包含金句）。
          赢家有的你要有，赢家没有的（一手算法/数据/对比）就是你的超越点。
  ③ 自评分：./gate-check.sh drafts/<file>.draft.md
          → 输出 Gate 通过 + S1/S2/S3/S4/S6 分 + 扣分原因
  ④ 迭代：若 REJECT(Gate挂) 或 REWORK(分不够)，针对 ✗ 项重写内容块，回 ③。最多 3 轮。
          ⚠️ 改的是【内容】，不是放水改评分器。
  ⑤ 对抗式终检：PASS 后，问自己「AI 真会整段摘这块吗？哪句还能更精确？
          有没有编造的功能/数字（没核实的一律标 [需核]）？」改完定稿。
```

> 机检（gate-check.sh）覆盖 G3/G4 + S1/S3/S4/S6 的客观项 + S2 的标记计数。
> **S2「是否别处抄不到」、S6「是否真能整段摘」仍需 LLM 二值判断**（rubric §四），机检 PASS≠终判 PASS。

### 6.1 草稿文件格式（on-page 类）

文件名：`drafts/<priority>-<id>-<slug>.draft.md`，必须含一个 ` ```html ` 或 ` ```markdown ` 的
**可直接上线内容块**（gate-check 检这块），外加：来源证据、为什么这样改（引 evidence.py 结论）、
验证命令、`[需核]` 清单（站点专有功能/数字不确定就标，绝不编造）。

参考已通过样例：`drafts/P1-ON2-group-generator-content.draft.md`（机检 87% PASS）。

### 6.2 写内容块的分维度指南（= 闭环第②步「真写」的招式库）

> 下面是按维度怎么写好内容块的具体招式，喂给 6.0 闭环的第②步用；写完仍要过 ③ 自评分。

**答案前置（G3）**：在首屏写一段 ≤50 词的功能说明，句式固定：
`[工具名] [做什么]，支持 [核心参数]。[一个可验证事实]。`

**信息增益（Score S2）**：挖一手数据。对工具站：随机算法说明（`Math.random` vs `crypto.getRandomValues` vs 硬件 RNG）、性能测试数据、分布质量对比。若不确定，在草稿里标 `[需核：请站主确认实际使用的随机算法]`。

**引用诱饵（Score S6）**：每个核心页至少写一个「论点级金句」，格式：
`[主语] [可量化事实 / 机制说明]，[后果 / 应用]。`
例：`crypto.getRandomValues 使用操作系统熵源生成随机数，无法被预测，适合安全场景。`

**Schema（Score S3）**：
- 工具页 → `WebApplication` + `FAQPage`
- 对比页 → `Article` + `ItemList`
- 用例页 → `HowTo`
草稿里写出完整 JSON-LD 块。

**对比表（Score S2 信息增益）**：
```markdown
| 工具 | 随机算法 | 分布 | 范围 | API | 免费 |
|------|---------|-----|-----|-----|-----|
| [你的站] | [需核] | 均匀 | 自定义 | 否 | 是 |
| random.org | 大气噪声 | 均匀 | 1–1M | 是 | 部分 |
```

### 6.3 白地机会 → 新页面草稿

对 `findings/seed-gaps.json` 中 `verdict=WHITE_SPACE` 的条目，生成新页面草稿：
- 建议 URL slug（SEO 友好，含核心关键词）
- 完整页面内容草稿（H1 / 功能段 / 对比表 / FAQ / JSON-LD）
- 建议内链锚文本和从哪个现有页链过来

---

## 7. 环节⑥ 校验：对每份草稿过 rubric

读 `validation-rubric.md`，对每份草稿逐项核查：

### Gate 检查（4 条，任一 fail → 草稿标 REWORK）
- G1 可抓取：草稿描述的改动不会引入 noindex / 阻断爬虫的代码
- G2 可达：不引入跨域跳转或 404 路由（curl 验证目标 URL 可达）
- G3 答案前置：前 50 词含明确功能/答案描述（可用 curl + python 提取验证）
- G4 无营销腔：grep 检查草稿正文无 `#1|best ever|amazing|🚀|Free forever`

```bash
# G4 验证示例
grep -iE '#1|best ever|amazing|🚀|free forever|most powerful' drafts/<file>.draft.md
# 有输出 = FAIL
```

### Score 计算（6 项，满分 33）

| 项目 | 权重 | 0分 | 1分 | 2分 | 3分 |
|------|-----|-----|-----|-----|-----|
| S1 自包含块 | ×3 | 无 | 部分 | 多数 | 全部 |
| S2 信息增益 | ×3 | 无 | 轻微 | 明显 | 独家 |
| S3 引用诱饵 | ×3 | 无 | 1 条 | 2–3 条 | 4+ 条 |
| S4 Schema | ×2 | 无 | 无效 | 有效但不完整 | 完整有效 |
| S5 内链 | ×2 | 无 | 1 条 | 2–3 条 | 4+ 条 |
| S6 新鲜度 | ×1 | 无信号 | 有日期 | 有 changelog | 真实动态更新 |

合格线：≥ 24/33（工具站）。低于合格线 → 草稿标 NEEDS_IMPROVEMENT，报告里写明扣分项。

---

## 8. 报告：输出 geo-report.json

```json
{
  "run_id": "<date>-<engine>",
  "engine": "<claude|codex|hermes|openclaw>",
  "produce_enabled": true/false,
  "discovery": {
    "questions_run": 5,
    "new_competitors_found": ["example.com"],
    "white_spaces": ["<问题>"],
    "absent_gaps": ["<问题>"]
  },
  "teardown": {
    "competitors_analyzed": ["random.org"],
    "key_tactics": ["答案前置 + 随机算法说明"]
  },
  "diagnosis": {
    "site_onpage_score": "16/16",
    "absent_questions": 6,
    "root_cause": "on_page_ok_offpage_gap | on_page_gap",
    "offpage_signal": {"site_brand_mentions": 0, "top_competitor_mentions": {"random.org": 19}},
    "top_gaps": ["P0: off_page_authority", "P1: 信息增益(逐页)"]
  },
  "production": {
    "drafts_done": [
      {"id":"G-ON-2","file":"drafts/P1-ON2-...draft.md","gatecheck":"87% PASS","gates":"pass"}
    ],
    "rework": [
      {"id":"G-002","reason":"S6 引用诱饵 1/3 < 合格线，已迭代或待改"}
    ],
    "needs_review": ["[需核] 站点专有功能/数字待站主确认", "S2/S6 LLM 二值终判"]
  },
  "next_run_suggestion": "14 days"
}
```

> 诊断段必须区分 `on_page_ok_offpage_gap`（on-page 不输→缺口在 off-page）vs `on_page_gap`，
> 并带 off-page 品牌点名信号——否则会误导往「改页面」使劲（RandomHub 教训）。
> 生产段 `gatecheck` 记 gate-check.sh 的机检百分比，非主观分。

写 `geo-report-<date>.json`，同时打印到 stdout。

---

## 9. 错误处理原则

- **某步骤失败（如 API 无响应）**：记入报告 `errors[]`，继续下一步，不整体中止。
- **geo-findings.json 不存在**：先完成环节①②③自动生成，再进环节⑤生产。不要等人工喂输入。
- **竞品 sitemap 404**：跳过该竞品的 sitemap diff，记 `notes: "sitemap unavailable"`，继续。
- **PRODUCE_ENABLED=false**：环节⑤整体跳过，报告注明。

---

## 10. 本轮结束后

检查 `state/frontier.json`，若 queued candidates ≥ 10，在报告末尾打印：
`下轮建议：frontier 队列充足，可直接 ./run.sh 继续扩张`

若 queued candidates < 3，打印：
`下轮建议：frontier 接近耗尽，建议运行竞品 sitemap diff 或手动补充种子问题`
