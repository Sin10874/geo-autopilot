# RandomHub GEO 发现引擎 Workflow（引擎无关 spec）

> 这是发现引擎的**设计深挖文档**：讲清四矿源的「为什么」、账本机制、去重打分、复查周期。
> **执行入口以 `WORKFLOW.md` 第 2 节为准**；**引擎抓取一律走 `engines.md`（四引擎 agent-browser 统一协议，全免费）**。
> 本文里凡提到「Perplexity API / sonar / search_results」的旧抓取路径，均已被 `engines.md` 的四引擎 UI 抓取取代——读到时以 engines.md 为准，本文保留是为讲清发现逻辑的设计依据。
> 配套 `monitor.md`（监测体系）、`WORKFLOW.md`（主 spec）、`state/`（防重复账本）一起读。

---

## 0. 你是谁、在做什么（给执行的 agent 看）

你是一个在**自有站 RandomHub（https://randomhub.io）** 上跑的**发现 agent**。
品类：随机数 / 随机工具。冷启动已知竞品：`random.org`、`randomwordgenerator.com`、`wheelofnames.com`、`pickerwheel.com`。

你这一环只做一件事：**每轮主动挖出新的增长方向，去重、打分、跑监测分类，把"值得做的新问题清单"喂给后面的拆解 / 综合 / 生产环。**

### 为什么需要这一环（要补的能力）

现状缺陷：竞品是 config **写死的静态列表**，种子问题是固定 v1 列表，每轮跑同一批 → **只能纠错（修旧页），不能发现新增长点**。本环补四件事：

1. **竞品自动发现**：从 AI 真实回答里抽 cited domains，竞品名单**自己长出来**，不再写死。
2. **前沿扩张**：每轮挖新方向（竞品 sitemap diff / AI 关联问题 / 自身长尾 / 白地侦测）。
3. **防重复账本**：`state/` 记录跑过什么，去重 + 按周期复查，避免每轮跑同一批退化成一次性流程。
4. **白地侦测**：你和竞品都没被好好引的问题 = 无人认领的增长处女地，**本环最高价值产物**。

### 铁律（不可违反，承袭 WORKFLOW.md）

1. **只读研究竞品**：拉 sitemap、跑监测看引用——只读，绝不碰任何竞品站。
2. **生产只改自有站、只产草稿**：本环不直接生产，只输出"新方向清单"喂给生产环；生产环仍只产草稿到 `drafts/`，不 push 不部署。
3. **不编造**：命令 / API / 外链 URL / 字段名——不确定就标 `[未验证·需核]`，列进 `needs_review`，不替站主拍板。
4. **引擎无关**：只用 Read / Write / Bash / 联网四种能力，不依赖某引擎特有功能。

---

## 1. 本环在闭环里的位置

| 步 | 名字 | 谁做 | 产物 |
|---|---|---|---|
| **0** | **发现** | **本 workflow（你）** | **`state/`（账本回写） + `findings/seed-gaps.json`（新方向清单：ABSENT / 白地 / 新竞品）** |
| 1 | 拆解 | 第一场 skill `geo-research`（拆竞品 GEO，出 HTML 报告） | `research-*.html` |
| 2 | 综合 | 第一场 skill `geo-doctor`（诊断自站，出 8 维评分 + P0–P3） | `geo-findings.json` |
| 3 | 生产收尾 | `WORKFLOW.md`（把缺口翻译成草稿） | `drafts/` + `geo-report-<date>.json` |

> **接口**：本环产出的新候选问题，经监测分类成 `ABSENT`（竞品在你不在）/ `白地`（都没好好引）/ `you_win`（你已被引）。`ABSENT` 喂给拆解+生产纠错；**白地置顶**喂给生产环抢占；新发现竞品域名复现升级后进对比表对手池、排队拆解。
> **与生产环的分工**：本环负责"挖什么 + 验证值不值得做"，生产环负责"做出草稿"。本环不产页面、不改代码。

---

## 2. 工具前提（四引擎都得放行这些能力）

- **读写** `state/` 下三个账本 JSON + `findings/`（纯 JSON，`jq` 增量读写，不依赖数据库）。
- **跑 bash**：`curl` 拉竞品 sitemap、`comm`/`sort`/`sed` 做 diff、`python -m json.tool` 校验、`flock` 写锁。
- **引擎抓取**：四引擎全走 agent-browser 抓真实 UI（ChatGPT/Claude/Gemini/Perplexity），从回答区抽 cited domains + 相关问题。详见 `engines.md`。

---

## 3. 每轮执行步骤（端到端，逐条做，做不到就中止并在报告写清原因）

一轮（round）的 round id 用日期（同日多跑加 `-2`）。下面阶段 A→F 串行执行。

### 阶段 A · 读账本

- 读 `state/covered.json`、`state/competitors.json`、`state/frontier.json`。
- 任一不存在 → 用 §8 空模板初始化，标 `first_run`（首轮先拉一次各竞品 sitemap 存基线到 `state/snapshots/`，sitemap diff 从第二轮才有意义）。

### 阶段 B · 挖新候选（四矿源）→ 填 frontier

每轮在固定 v1 问题集之外，**主动产出新候选问题**。四矿源按成熟度排序，①②③ 零成本可立即上，④ 优先级最低（付费、本期不承诺）。

#### 矿源 ① 竞品 sitemap diff（成熟·最稳·零成本·首选）

竞品**新增一个 URL = 上线一个新工具/话题**，是最硬的"对手往哪扩"信号。纯 curl + unix 工具，sitemap 是给爬虫看的公开文件，无 API 依赖、无反爬。

```bash
# 本轮：抓 confirmed 竞品 sitemap，抽 URL，排序存档到 state/snapshots/
for c in random.org randomwordgenerator.com wheelofnames.com pickerwheel.com; do
  curl -s "https://$c/sitemap.xml" \
    | grep -oE '<loc>[^<]+</loc>' | sed -E 's#</?loc>##g' \
    | sort > "state/snapshots/$c.$(date +%F).xml"
done

# 与上轮存档 diff：comm -13 = 只在新档里的 = 本轮新增 URL
comm -13 state/snapshots/random.org.PREV.xml state/snapshots/random.org.NEW.xml
```

- **sitemap index 嵌套**：大站 `sitemap.xml` 常是 index（指向多个子 sitemap）→ 先抓 index 里的 `<loc>`，再逐个抓子 sitemap（写一层递归）。
- **URL → 候选问题**：新增 URL 的 slug（`/dice-roller` → "dice roller"）转品类问题（"best online dice roller"）。轻量模板化或交执行 agent 一句 prompt 生成。
- `[需核·每站]`：各竞品 sitemap 真实路径可能非 `/sitemap.xml`（查 `/robots.txt` 的 `Sitemap:` 行确认）；`wheelofnames`/`pickerwheel` 是否提供公开 sitemap 需实抓验证，拉不到则对该竞品停用此矿源、标 `[未验证·需核]`。

#### 矿源 ② AI 相关问题收割（从引擎 UI 抓）

Perplexity / Gemini 网页版回答底部常有「相关问题 / People also ask」区。`engines.md` 抓取每条问题时，一并从 DOM 抓这个区块的延伸问法，直接当新候选推入 frontier（`source=ai_related`）。

- 这是抓 UI 顺带拿到的，零额外成本（不另发请求）。
- 不是每个引擎每次都有这个区；有就收，没有就跳过。`related_questions` 已覆盖大部分价值，不再单独抓 Google PAA。

#### 矿源 ③ 自身长尾扩展（成熟·零成本·纯模板）

已覆盖工具 × 场景词笛卡尔积，挖你还没建页的长尾。

- 已覆盖工具：`random number generator` / `team generator` / `name picker` / `word generator` / `color palette`…
- 场景词库：`for raffle` / `for classroom` / `for D&D` / `for giveaway` / `for secret santa` / `for standup order` / `no signup` / `bulk`…
- 笛卡尔积生成候选（`random name picker for secret santa`），纯字符串组合无外部依赖。爆炸量大 → 阶段 D 打分裁剪只跑 top-K。
- **优先对已 `you_win` 的工具做长尾延伸**（自身优势纵深，最易赢）。

#### 矿源 ④ 趋势词（半成熟·有坑·优先级最低·本期不承诺）

- Google Trends 官方 API 2025 推出但仍 **alpha**，配额紧，生产不可靠（已核）。
- **`pytrends` 已确认不可靠**（Google 加 rate-limit、maintainer 停更、静默返回空）——**不写进稳定路径**。
- 稳定路径 = 付费第三方（DataForSEO Trends ~$0.00225/task、SerpApi、Glimpse），`[需付费·按需开]`。
- 主要价值是抓"季节性突发"（节日相关随机工具），不是日常主力。RandomHub 单人/小团队**先用 ①②③，趋势词作后续付费增强**。

#### 四矿源成熟度总表

| 矿源 | 做法 | 成熟度 | 成本 | 反爬/合规 |
|---|---|---|---|---|
| ① sitemap diff | curl + comm | **成熟·首选** | 零 | 无（公开文件） |
| ② AI 相关问题 | 从引擎 UI 回答底部抓（engines.md） | **成熟** | 零（顺带抓） | 同 UI 抓取 |
| ③ 自身长尾 | 字符串笛卡尔积 + 跑三态 | **成熟·纯模板** | 零 | 无 |
| ④ 趋势词 | DataForSEO/SerpApi（**非 pytrends**） | 半成熟·有坑 | 付费 | 第三方代理 |

**入队前去重**（去重第一道闸）：四矿源产出的候选，入 `frontier.json` 前先和 `covered.json` + `frontier.json` 现有 question 按归一化文本去重，重复的不入队。详见 §4。

### 阶段 C · 竞品自动抽取（从 AI 答案抽 cited domains）

四引擎抓取（`engines.md`）时，每条答案的 `cited_domains[]` 已由通用提取 JS 抓好（回答区所有外链 host，已过滤引擎自身域名）。这里只做归一化收敛：

```bash
# 对 engines.md 抓到的 cited_domains 做：去 www. → 收敛注册域 → 过滤自己 + 聚合站
echo "$cited_domains" \
  | sed -E 's/^www\.//' | sort -u \
  | grep -vE '^randomhub\.io$' \
  | grep -vE '\.(wikipedia|reddit|youtube|medium|quora|github)\.(org|com)$'
```

- **抓取主源是四引擎回答区的外链 host**（engines.md 通用 JS 已统一处理），四引擎合并去重，分引擎记录不合并成总分。
- **归一化到注册域**：复杂 TLD（`co.uk`）用 `sed` 不够准 → 用 Python `tldextract`（`tldextract.extract(url).registered_domain`，成熟·pip 装），复杂 TLD 必用它。
- **过滤聚合/泛内容站**：维护 `aggregator_blocklist`（wikipedia/reddit/youtube/quora/medium/各大新闻/edu）——这些被引不代表"有竞品工具"，反而是白地信号（§5）。
- **写回 `competitors.json`**（详见 §6）：已在名单 → `cited_count++`、更新 `last_cited`、并入 `cited_in_questions`；新 domain → `status:candidate` `source:ai_cited` 入账；`candidate` 的 `cited_count ≥ promote_threshold(2)` 升 `confirmed`，进对比表对手池 + 排队拆解。**复现 ≥2 才升级**是降噪关键，避免一次性噪声污染名单。

### 阶段 D · 决定本轮跑哪些（去重 + 复查）+ 打分取 top-N + 跑监测分类

#### D1 算复查集（防掉队）

对 `covered.json` 每条 item 判定 `should_run(today)`：

```
should_run = (today >= item.next_due)        # 到复查期了 → 跑（防永不复查掉队）
否则 skip                                      # 近期做过、没到期 → 跳过（防重复跑）
```

复查周期按 verdict 定（§5.2 表），`white_space` 周期最短（14d 高频盯防）。

#### D2 算新方向集（打分取 top-N）

frontier 里 `status==queued` 的候选，按 `score` 降序取 `meta.top_n_per_round`（默认 5）。

**打分 = novelty × value（或等权加和，见 frontier schema）**，刻意不上 ML（候选量小、无标注、无转化回流，ML 是过度工程；三档可解释、可手调、零依赖）：

| 维度 | 锚点（1–3 / 0–5） |
|---|---|
| **意图价值 value** | 强工具意图+高商业相关（best/tool/generator/online/free 命中核心品类）最高；对比型（alternatives/vs）中；知识型（what is…）最低 |
| **能赢概率**（复用三态，已机检） | **白地**最高（占坑成本最低）；`ABSENT` 且竞品弱引用 中；强域（random.org）牢固占据 最低 |
| **新颖度 novelty**（查账本，已机检） | 本轮首现（sitemap diff 新增 / 全新长尾组合）最高；出现过未深挖 中；跑过多轮老题 最低（去重应已拦，残留压到底，novelty=0 直接丢弃不入队） |

能赢概率 + 新颖度已是机制 ①②③ 的副产品，几乎零额外算力。**白地几乎必然冒头到顶部**，与"白地=最高价值"一致。同分用"SoV gap 大小"或"sitemap diff 新鲜度"做 tiebreaker。

#### D3 本轮任务集

```
本轮任务 = 复查集 ∪ 新方向集
```

- **复查集优先占额度**（防掉队比挖新更不能省）；新方向用剩余预算。
- **预算上限**（如一轮 ≤15 条，避免单轮抓取过久 / 过度请求触发反爬）；复查集若超额，按 `next_due` 最早的优先（拖最久先查）。

#### D4 跑监测 + 分类

对每条任务跑种子监测（`monitor.md` ②，**每条每轮跑 3 次取并集降噪**），取 cited domains 算 verdict：

```
tool_domains = cited ∩ (competitors.confirmed ∪ {randomhub.io})
non_tool     = cited − tool_domains   # 论坛/百科/代码站/泛站

if  randomhub.io ∈ cited:                        → you_win
elif config.competitors ∩ cited ≠ ∅:              → ABSENT（竞品在你不在·喂纠错）
elif len(tool_domains)==0 and len(non_tool)>0:    → white_space（白地·见 §5）
else（连 non_tool 都没/AI 答不出）:                 → park（存疑·标需核）
```

白地判定细则见 §5（不只是"没工具"，还要"答案泛 + 有找工具意图"）。

### 阶段 E · 回写账本（原子写，flock）

- **`covered.json`**：老 item 更新 `verdict` / `last_checked=today` / 重算 `recheck_every_days`(§5.2) / `next_due` / `check_count++` / push `history` / 跑掉队预警(§5.3)；frontier 跑完的候选新建 item（`first_seen=today`），frontier 那条标 `done` 并回填 `promoted_to_covered`。
- **`competitors.json`**：写入阶段 C 的发现/计数/升级/衰退（`confirmed` 域名 `last_cited` 距今 >90 天且本轮未现 → 不删，标 `notes:衰退·近90d未被引`，复查降权）。
- **`frontier.json`**：跑过的 `queued→done`；没跑的留 `queued` 等下轮；白地相关性低的 `park`（停泊不丢，留着以后看）。
- 各 `meta.last_round=today`、`round_count++`。
- **并发安全**：四引擎可能被 cron 并发拉起 → 回写用 `flock`（macOS 用 `shlock` 或写 `state/.lock` 临时文件）粗粒度互斥；或约定同一时刻只跑一个 round（外置 cron 串行，本工作流默认串行）。`[未验证·需核：并发场景]`

### 阶段 F · 输出新方向清单给生产环

写 `findings/seed-gaps.json`（喂给拆解/综合/生产环），扩展现有收尾报告字段：

```json
{
  "date": "<today>",
  "engine": "<claude|codex|hermes|openclaw>",
  "rechecked":        ["q_best_free_rng_2026", "..."],
  "new_frontier_run": ["f_dice_roller_dnd", "..."],
  "absent":           [{"question":"...", "competitors_cited":["random.org"]}],
  "white_spaces":     [{"question":"...", "non_tool_cited":["stackoverflow.com"], "priority":"top"}],
  "regressions":      [{"id":"...", "from":"you_win", "to":"ABSENT"}],
  "new_competitors":  [{"domain":"calculator.net", "status":"candidate", "cited_count":1}]
}
```

> `white_spaces` 置顶喂生产环抢占；`absent` 喂拆解+纠错；`regressions`（you_win→掉队）也要立刻补草稿；`new_competitors` 升级后排队 `geo-research` 拆解。

---

## 4. 防重复与复查规则（账本的心脏）

要同时避免两个失败模式：**①每轮重复跑老问题（浪费）**、**②赢了的页永不再看（悄悄掉队）**。

### 4.1 去重（防重复跑）

- **去重键 `qid`**：候选问题**归一化文本**（小写、去标点、去停用词、排序词 token）哈希。新候选先查 `covered.json` + `frontier.json` 有无同 `qid`，有则不入队。
- 文本归一化**不能完全消除语义重复**（"team generator" vs "group splitter"）→ 残留靠打分压分，或周期人工合并。`[可接受的近似]`
- 新挖的 frontier 候选不经"复查判定"（它们本就是新的），去重在入队前已做。

### 4.2 复查周期表（按 verdict 定，写进 `recheck_every_days`）

| verdict | recheck_every_days | 理由 |
|---|---|---|
| `you_win` | **56**（8 周） | 已站稳低频体检。但**必须**复查——AI 心智会变、对手会追 |
| `gap_drafted` | **28**（4 周） | 草稿推进中，中频看修没修生效 |
| `monitoring` | **21**（3 周） | 在 2–6 周验效窗内，看 citation 抬头没 |
| `white_space` | **14**（2 周） | 处女地易被抢，高频盯防+抢占 |
| `dropped` | **180** | 几乎不看，只防重复挖到 |

> 周期是**默认值**，可单条覆盖。`next_due` 加 ±10% 抖动，避免同类问题同一天集中到期撑爆一轮。

### 4.3 掉队预警（复查的价值兑现点）

复查跑完比对 `history` 上一次 verdict：

| 漂移 | 含义 | 动作 |
|---|---|---|
| `you_win → ABSENT/gap` | **掉队了**（对手追上/AI 改引别人） | 自动产新草稿，verdict 回退，`recheck_every_days` 临时缩到 14d 盯紧，写进报告 `regressions` |
| `gap_drafted → you_win` | 修生效 | 升 `you_win`，周期放长到 56d |
| `monitoring → you_win` | 验效成功 | 转 `you_win` |
| `monitoring → 仍 absent`（超 6 周） | 改了没用 | 标 `notes:验效失败·需重诊`，入 `needs_review` |

> 这套漂移检测就是**复查存在的全部理由**——没有它，you_win 的页就是黑箱。

---

## 5. 白地侦测（核心新能力·最高价值）

**白地的本质**：跑完一条问题，AI **既没引你、也没引任何已知/新发现竞品，只给泛泛通用答案**——这问题在 AI 心智里"没有公认工具答案"→ 谁先做出被引的好工具页谁先占坑。**优先级高于纠错**。

### 5.1 可操作判定（对每条"问题×引擎×轮"的 cited domains 算，全部满足）

1. `randomhub.io ∉ cited_domains` —— 没引你（必要不充分，否则只是普通 ABSENT）。
2. `config.competitors ∩ cited_domains = ∅` —— 也没引已知竞品。
3. `count(tool_domains) < N`（建议 **N=2**）—— 工具类站极少甚至为 0。
4. **且** `count(generic_domains) ≥ count(tool_domains)` —— AI 主要靠维基/泛内容站凑答案，无公认工具。

> 判定 3 是核心："cited 里工具站 < N，或全是维基/泛站"正是"无人认领"的可机检口径。

### 5.2 白地与三态映射（关键接口）

| 三态（monitor §2.5） | 本环细分 | 含义 | 动作 |
|---|---|---|---|
| `ABSENT` | 竞品在你不在 | 竞品已占坑你要追 | 喂 geo-doctor 纠错（已有） |
| `EMPTY` | → 拆 **白地 / 噪声** | AI 没给具体工具 | 过白地 4 规则 |
| — | **白地（white_space）** | 你和竞品都没好好引+答案泛 | **最高价值，打分置顶，喂生产环优先产草稿抢占** |

**白地 = EMPTY 里"答案泛而非指向具体工具"过滤后的子集**。单纯 EMPTY 可能只是问题太冷门；白地是"有意图但 AI 无公认工具答案"——后者才是处女地。

### 5.3 标记与优先（降假阳性）

- **意图校验**：白地问题须本身有"找工具"意图（含 generator/picker/tool/online/free，或属工具型种子派生）。纯知识问题（"what is randomness"）引泛站是正常的，不算白地。
- **跨引擎确认**：同问题 ≥2 引擎都判白地，可信度更高。
- **复现确认**：跨 ≥2 轮稳定白地，排除单次抽样噪声。
- 白地入 `covered.json` 标 `verdict:white_space`、`recheck_every_days:14`，并在 `frontier` 打分时 value 至少给 3（处女地溢价）；若品类相关性低则 `park`（不丢，留着看）。
- 非工具站名单（`non_tool` 判定用）存 `competitors.json` 的 `ignored` 区，可累积维护。

---

## 6. 竞品自动发现（替代 config 写死）

- config 的 4 个竞品作**冷启动种子**一次性导入 `competitors.json`（`source:config_seed`），之后**以账本为准**。config 不再是事实源，只是初始值——解决"写死"且不破坏现有 config 结构。
- 每轮从 AI 答案抽 domain → 归一化（§阶段 C） → 剔自有站 + 明显非竞品（维基/教程入 `ignored`） → 对每 domain 计数/更新/新增 candidate。
- **升级**：`candidate` `cited_count ≥ promote_threshold(2)` → `confirmed`，进对比表对手池 + 排队 `geo-research` 拆解（产 frontier 候选 `competitor_teardown:<domain>`）。
- **衰退**：`confirmed` `last_cited` 距今 >90 天且本轮未现 → 标 `notes:衰退`，复查降权（它强的问题可能已不重要）。
- `calculator.net` 类泛站算不算品类竞品 → 先以 `candidate` 收着 + `notes` 标疑，**不自动当对手拍板**，`[需站主判断]`。

---

## 7. 账本目录与文件（state/）

```
state/
├── covered.json                      # 跑过的问题 + verdict + 复查周期 → 防重复主账本
├── competitors.json                  # 自动发现的竞品活名单 → 替代 config 写死
├── frontier.json                     # 排队的新方向候选 + 评分 + 状态 → 前沿扩张队列
├── snapshots/<competitor>.<date>.xml # 矿源① sitemap diff 存档（git 版本化，diff 可追溯）
└── .gitkeep
```

- 三文件均 **JSON 数组 + 顶层 meta**，`jq` 增量读写，零数据库。JSONL/JSON 起步够用；候选过万再考虑 SQLite。
- 详细 schema 与字段含义见三文件内联注释（initial 文件已建好，含 RandomHub 已知竞品 + v1 种子）。

---

## 8. 冷启动 / 空模板（首跑初始化）

- `covered.json`：把 config `seed_questions.list`（v1 共 12 条）逐条以 `verdict:pending`、`first_seen:today`、`source:seed_v1` 灌入，第一轮跑完得真实 verdict。（initial 文件已预填 12 条 pending。）
- `competitors.json`：4 个竞品以 `status:confirmed`、`source:config_seed` 灌入做冷启动种子。（initial 文件已预填。）
- `frontier.json`：空 `candidates:[]`，从第一轮阶段 B 开始填。
- `state/snapshots/`：首轮拉一次各竞品 sitemap 存基线，sitemap diff 从第二轮才有意义。

空模板通用骨架（competitors 用 `"competitors":[]`，frontier 用 `"candidates":[]`）：

```jsonc
{ "meta": { "schema_version":"1.0", "site":"randomhub.io", "last_round":null, "round_count":0 },
  "items": [] }
```

---

## 9. 边界（适合 X / 不适合 Y · 成熟度总清单）

| 项 | 状态 |
|---|---|
| 四引擎 UI cited domains 抽取（engines.md 通用 JS） | **核心地基** — 回答区外链 host，过滤自身域名，分引擎记录 |
| 四引擎抓取容错（重试 + "本轮缺数据"标记） | **成熟**（engines.md §4）— 受 Cloudflare 反爬限，容忍偶发失败 |
| AI 相关问题（从 UI 回答底部抓） | **成熟** — 顺带抓，零额外成本 |
| sitemap diff（curl + comm） | **成熟·零成本** — 各站真实路径 `[需核·每站]`，处理嵌套 index |
| 自身长尾笛卡尔积 | **成熟·纯模板** |
| tldextract 域名归一化 | **成熟** — 比 sed 准，复杂 TLD 必用 |
| 白地判定阈值 `N` / blocklist | `[需校准]` — 用实跑几十条看分布定，别拍脑袋 |
| 打分锚点阈值 / 复查周期（56/28/21/14/180） | `[需校准]` — 经验初值，看 verdict 漂移频率回调 |
| pytrends 趋势词 | **已确认不可靠·已核** — 不写进 spec，趋势矿源本期不承诺 |
| 并发写账本 | `[未验证·需核：并发场景]` — 默认串行，需并发用 flock，未端到端测 |
| **中文引擎（豆包/Kimi/元宝/DeepSeek/文心/通义）** | `[盲区]` — App 内反爬强，**本期不承诺覆盖**（承袭 monitor §3） |

**核心边界一句话**：发现引擎的**地基是阶段 C 的 cited domains 抽取**——四引擎全走 agent-browser UI 抓取（engines.md），分引擎记录不合并；受反爬限容忍缺数据，一个引擎挂了不影响其余三个。四矿源里 ①②③ 零成本可立即上，④ 趋势词因 pytrends 失修、优先级最低、本期不承诺。

- **本环能当场做**：竞品自动发现、四矿源挖新方向（①②③）、去重打分、白地侦测、账本回写——全靠 engines.md 四引擎抓取 + curl + 文件即可跑通。
- **本环不假装能搞定**：中文引擎被引、趋势词季节性——标盲区/需核，不在本期承诺。
- **本环不替站主拍板**：泛站是否算竞品、随机算法真相、社媒 URL——一律 `needs_review`，交生产环 + 站主。

---

### Sources
[agent-browser](https://github.com/vercel-labs/agent-browser) · [pytrends GitHub](https://github.com/GeneralMills/pytrends)
（项目内依据：`engines.md`（四引擎抓取）、`monitor.md`（监测体系）、`WORKFLOW.md`（主 spec）、`config.example.yaml` 的 `seed_questions`/`competitor_seeds`）
（项目内依据：`monitor.md §2.2/§2.4/§2.5/§2.6`、`WORKFLOW.md` 闭环、`config.example.yaml` 的 `seed_questions`/`competitors`）
