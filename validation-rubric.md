# GEO 生产校验 Rubric · 内容验收量化标准

> 生产收尾环节的「验收闸」。生产改完页面/草稿后，按这套逐项跑。
> **只验可机器检的客观项，不验「写得好不好」。**
> 所有阈值/权重反推自三份真实竞品拆解 + RandomHub 诊断（每条注出处或标 `[未验证·需核]`）。

证据基座（绝对路径）：
- `…/geo-reports/research-headshotpro-2026-06-07.html` — 图片站赢家，**0 JSON-LD 实抓核验仍品类 #1**（→ Schema 不是门槛）
- `…/geo-reports/research-pen-to-print-2026-06-07.html` — 工具站赢家，分档 schema + 全 SSR 实测
- `…/geo-reports/research-typology-2026-06-07.html` — 电商赢家，**跨 host 404/403 实测**（→ 可达性独立成 Gate）
- `…/geo-reports/doctor-randomhub-2026-05-31.html` — 自站基线，营销腔/第三方洞（当前 16/24）

---

## 一、设计原理：从赢家反推「什么是合格 GEO 内容」

| 维度 | HeadshotPro（图片） | Pen to Print（工具） | Typology（电商） | RandomHub 现状 | 推论 |
|---|---|---|---|---|---|
| 可抓取 | 强 | 强 | 强 | 强 | 三家全强 → **必过门槛** |
| 答案前置 | 强 | 强 | 强 | 中 | 三家全强 → **必过门槛** |
| 自包含块 | 强（`$262.84`） | 强（字段:数字） | 强（属性:机制） | 中 | 三家全强 → **必过门槛** |
| 信息增益 | 强 | 中 | 强 | 弱（营销腔） | 赢家共性 → 必过；RandomHub 的 P1 洞 |
| Schema | **弱（0 JSON-LD 仍#1）** | 中（分档） | 弱（科普页漏标） | 中（sameAs 空） | **非门槛，按品类调权重** |
| 第三方版图 | 强 | 弱 | 中 | 弱（榜单 0） | 结果维，生产只能埋「引用诱饵」间接撬动 |
| 内链 | 强 | 强 | 强 | 中 | 三家全强 → **必过门槛** |
| 无营销腔 | 强 | 强 | 强 | **弱（"#1""Free forever!"）** | 赢家共性 → 必过；RandomHub 明确扣分 |

**反直觉结论（直接进权重）**：
- HeadshotPro **0 JSON-LD 仍 #1** → Schema 是**可调项**，不是门槛。先投内容+第三方，再投 schema。
- 可抓取 / 答案前置 / 自包含块 / 无营销腔 四项三家满分 → **任何品类的 binary 一票否决门槛**。
- Typology 内容药典级却**跨 host 路由碎裂** → 「内容好」≠「可达」，**可达性独立成一票否决项**。

---

## 二、统一校验框架（8 维 + 权重）

**Gate = binary，任一不过整页打回；Score = 0–3，乘权重累加。**

| # | 维度 | 类型 | 怎么测（可复现） | 判定 | 合格线 | 权重 |
|---|---|---|---|---|---|---|
| **G1** | 可抓取 | Gate | `curl -sA "Googlebot" <url> -o /dev/null -w "%{http_code} %{size_download}\n"`；`grep -c "<h1"`；robots 检查 | 200 且 size>品类阈值；h1≥1；robots 不屏蔽 OAI-SearchBot/PerplexityBot/ClaudeBot | 正文在初始 HTML | 一票否决 |
| **G2** | 可达/路由 | Gate | `curl -sI <canonical-url> \| head -1`；比对 `<link rel=canonical>` 与实际 200 的 host | canonical host 自身 200；无跨 host 404；非浏览器 UA 不 403 | canonical 自身可达 | 一票否决 |
| **G3** | 答案前置 | Gate | `curl -s <url> \| sed 's/<[^>]*>//g' \| tr -s ' ' \| head -c 400` | 前 50 词含痛点句+方案/定义句；H1 含目标 query 词 | 答案落前 50 词 | 一票否决 |
| **G4** | 无营销腔 | Gate | `curl -s <url> \| grep -ioE "#1\|free forever\|best ever\|🎉\|🚀\|amazing"` 计数 | 营销空话/emoji 小标题 = 0（RandomHub 反例） | 0 命中 | 一票否决 |
| S1 | 自包含块 | 0–3 | `grep -oE "[A-Z][^.]*[0-9][^.]*\." \| wc -l`；`grep -c "<blockquote"` | 0=无;1=靠指代;2=≥3 自包含;3=≥5 且含数字 blockquote | ≥2 | 3 |
| S2 | 信息增益 | 0–3 | `grep -ciE "according to\|source:\|<cite\|https://[a-z.]*\.(gov\|edu\|org)"`+ LLM-judge 二值 | 0=泛泛;1=孤立自报;2=专有数据/机制;3=一手研究/权威引述 | ≥2 | 3 |
| S3 | Schema | 0–3 | `grep -o 'application/ld+json' \| wc -l` + validator.schema.org | 0=无;1=报错;2=有效但类型不足;3=按品类配齐且 0 error | 按品类 | 2 |
| S4 | 内链 | 0–3 | `grep -oE 'href="/[^"]*"' \| sort -u \| wc -l` | 0=孤岛;1=<3;2=3-5 语义相关;3=≥5 成簇/供数闭环 | ≥2 | 2 |
| S5 | 新鲜度 | 0–3 | sitemap `lastmod` + schema `dateModified` + 正文「Updated:」三者比对 | 0=无;1=仅 sitemap 批量同日(RandomHub 反例);2=有可见日期;3=三者一致对应真实变更 | ≥1 | 1 |
| S6 | 引用诱饵密度 | 0–3 | 数「为某 query 量身造、可整段摘」的句子 + LLM-judge 二值 | 0=无;1=1处;2=2-3处;3=≥4处且分布多位置 | ≥2 | 3 |

**满分** = 3×3 + 3×3 + 2×3 + 2×3 + 1×3 + 3×3 …按权重：S1(3)+S2(3)+S3(2)+S4(2)+S5(1)+S6(3) 各乘满分 3 = 9+9+6+6+3+9 = **42**。
> 注：原始研究表给出的 33 是部分项满分上限口径；本文件统一用「权重×3」=42 为满分，合格线按 **≥73%** 折算。落地时口径自洽即可，跨时间一致最重要。

---

## 三、三类产品阈值差异表（同框架，阈值/Schema 按品类调）

| 校验项 | 工具站（Pen to Print 系） | 电商/DTC（Typology 系） | 图片/内容站（HeadshotPro 系） |
|---|---|---|---|
| **G1 正文字数阈值**（剥标签后） | ≥1,500 字符（工具页可短，FAQ 页 ≥8,000；Pen to Print FAQ 16,732） | ≥1,200（PDP 短，成分科普页 ≥3,000） | ≥3,000（对比/用例长文） |
| **S3 Schema 必配** | 工具页 `WebApplication`+`WebSite`+`HowTo`+`FAQPage`；用例页 `HowTo`+`FAQPage`两件套（**用例页别白塞 WebApplication**） | PDP `Product`+`Offer`(price/priceCurrency)+`AggregateRating`+`FAQPage`；科普页 `Article`+`FAQPage` | `Article`+`FAQPage` 即可 |
| **S3 权重调整** | **×1.5（拔到 3）** schema 是工具站核心打法 | **×1.5（拔到 3）** product/offer 是商品 query 命门 | **×0.5（降到 1）** 把分给 S2/S6 |
| **S2 信息增益侧重** | HowTo 可操作 + 一手 benchmark | 分子量/浓度/机制/监管事实 | 技术原理 + 一手成本调研（`$262.84` 式） |
| **S6 引用诱饵首选格式** | 无品牌定义型整段 + 论点金句 + 「We do X. You do Y.」 | 「属性:机制」+ 剂量句 + 反差对比(unlike X) | 实测断言 + 数据 blockquote + 结尾排名断言 |
| **必做对比页** | 必做 best-X + vs（Pen to Print 缺=最大可超点） | 必做 best-X 榜单 | 已是标配，对比页本身是核武器 |
| **合格总分线**（Gate 全过后） | ≥73%（≈31/42） | ≥73% | ≥66%（schema 降权，内容占比更高，≈28/42） |

> **RandomHub = 工具站**，用第一列：G1 工具页 ≥1,500 字符；S3 配 `WebApplication+WebSite+HowTo+FAQPage`；合格线 ≥73%（接地研究里以 24/33 口径表达，本文件折算后 ≥31/42，二者等价，取站自身赢家正文长度校准）。

**边界（适合 X 不适合 Y）**：
- **Schema 重投** 适合工具站/电商，**不适合**高商业意图图片/对比品类（HeadshotPro 0 schema 照赢，钱花内容+第三方）。
- **一手 benchmark/数据卡** 适合工具站/电商，**对纯导购内容站收益低**（后者吃「实测排名断言」）。
- **对比页（best-X/vs）对三类都必做**——生产环节唯一能直接撬动「④第三方版图」的杠杆。

---

## 四、可直接用的校验清单（machine-checkable · 给 agent 当验收标准）

```
# ============ GATE（binary，一票否决）============

[GATE-1 可抓取]
  curl -sA "Googlebot" <url> -o /tmp/p.html -w "%{http_code} %{size_download}\n"
  grep -c "<h1" /tmp/p.html
  curl -s <origin>/robots.txt | grep -iE "Disallow.*/"
  PASS: http=200 AND size≥品类阈值 AND h1≥1 AND robots 未屏蔽 OAI-SearchBot/PerplexityBot/ClaudeBot
  FAIL → 打回，标"不可抓取"

[GATE-2 可达/canonical]
  grep -oE 'rel="canonical" href="[^"]*"' /tmp/p.html
  curl -sI <canonical-url> | head -1            # 必须 200，非 301/404
  curl -sI <canonical-url> -A "curl/8" | head -1  # 非浏览器 UA 不得 403
  PASS: canonical host 自身 200 AND 无跨 host 404 AND 非浏览器 UA 非 403
  FAIL → 打回，标"路由碎裂"（Typology 教训）

[GATE-3 答案前置]
  sed 's/<[^>]*>//g' /tmp/p.html | tr -s ' \n' ' ' | head -c 400
  check: 前 50 词含[痛点句]+[方案/定义句]；H1 含目标 query 词
  FAIL → 打回，标"答案埋太深"

[GATE-4 无营销腔]
  grep -ioE "#1|free forever|best ever|amazing|🎉|🚀|💯|the best [a-z]+ ever" /tmp/p.html | wc -l
  PASS: = 0（RandomHub 反例：满页"#1""Free forever!"+emoji）
  FAIL → 打回，标"营销腔超标"

# ============ SCORE（0-3，乘权重）============

[S1 自包含块 · w=3]
  grep -oE "[A-Z][^.<>]*[0-9][^.<>]*\." /tmp/p.html | wc -l
  grep -c "<blockquote" /tmp/p.html
  score: 0=无 / 1=靠指代 / 2=≥3 自包含 / 3=≥5 且数字 blockquote   合格 ≥2

[S2 信息增益 · w=3]
  grep -ciE "according to|source:|<cite|https://[a-z.]*\.(gov|edu|org)" /tmp/p.html
  + LLM-judge 二值：是否有"别处抄不到"的专有数据/机制因果/一手研究
  score: 0=泛泛 / 1=孤立自报 / 2=专有数据或机制 / 3=一手研究/权威引述   合格 ≥2

[S3 Schema · 工具站电商 w=3，图片站 w=1]
  grep -o 'application/ld+json' /tmp/p.html | wc -l
  提取 JSON-LD → validator.schema.org（或 npx structured-data-testing-tool --url <url>）
  score: 0=无 / 1=报错 / 2=有效但类型不足 / 3=按品类配齐且 0 error   合格 工具站/电商≥2，图片站≥1

[S4 内链 · w=2]
  grep -oE 'href="/[^"]*"' /tmp/p.html | sort -u | wc -l
  score: 0=孤岛 / 1=<3 / 2=3-5 语义相关 / 3=≥5 成簇或供数闭环   合格 ≥2

[S5 新鲜度 · w=1]
  curl -s <origin>/sitemap.xml | grep -A1 "<loc>$url" | grep lastmod
  grep -oE '"dateModified":"[^"]*"' /tmp/p.html
  grep -oE "Updated:[^<]*" /tmp/p.html
  score: 0=无 / 1=仅 sitemap 批量同日期 / 2=有可见日期 / 3=三者一致对应真实变更   合格 ≥1

[S6 引用诱饵密度 · w=3]
  grep -oE "(The best [^.]*are|unlike [a-z]|[0-9]+%|[0-9]+x more)" /tmp/p.html | wc -l
  + LLM-judge 二值：该句是否不靠"它/这个"指代即可独立成答，且精确对应一个 query
  score: 0=无 / 1=1处 / 2=2-3处 / 3=≥4处且分布多位置   合格 ≥2

# ============ 判定 ============
VERDICT:
  if any GATE fail: REJECT（列出 fail 项）
  else: total = Σ(score×weight)
        if total ≥ 品类合格线 AND 每个 Score 项 ≥ 各自合格线: PASS
        else: REWORK（列出未达线项 + 当前分）
```

**两个需 LLM-judge 二值化的项**（仍客观，给 yes/no 定义，非「好不好」）：
- **S2「是否有别处抄不到的内容」**：判据 = 含专有数据 / 机制因果 / 一手研究，而非任意竞品页可改写出的泛泛描述。yes/no。
- **S6「是否可被整段摘」**：判据 = 不依赖上下文指代即可独立成答，且精确对应一个 query。yes/no。
用一个固定 prompt 跑 LLM-judge，输出二值 + 引用原句，保证可复现。

---

## 五、怎么按领域发散更多校验维度（方法论）

**第 1 步 · 找该领域「赢家被引时引的是什么」**：用 `geo-research` skill 拆 2-3 个已被 AI 高频引用的竞品，看 AI 实际整段搬走哪种句子。
- 工具站→搬 HowTo 步骤+FAQ → 新增「步骤段是否同步进 HowToStep schema」
- 电商→搬成分/参数数据卡 → 新增「每条属性是否配机制/来源」
- 本地服务→搬 NAP+营业时间 → 新增「是否有 LocalBusiness schema + 一致 NAP」
- 学术/医疗→搬带引文论断 → 新增「机制句是否挂 DOI/参考文献」（Typology 缺这条）

**第 2 步 · 把赢家可量化特征转成 binary/0-3**：每个特征问三连——(a) 能不能 curl/grep/validator 测？(b) binary 还是 0-3？(c) 合格线定在哪个真实数值？测不了的（如「语气是否专业」）不收进 rubric，留人工。

**第 3 步 · 用「该领域 query 的商业意图分布」定权重**：
- 高商业意图（best-X/vs/多少钱）→ 调高 S6 引用诱饵 + 对比页权重（HeadshotPro 模式）
- 高信息意图（什么是/怎么用/为什么）→ 调高 S2 信息增益 + S3 FAQPage/HowTo（Pen to Print/Typology 模式）
- 高信任意图（X 靠谱吗/安全吗）→ 加「是否埋了可验证第三方信号锚（评分/引文/案例具名）」

**不变内核**：G1–G4 四个 Gate 是物理常量级门槛，三品类赢家全部满分，新领域**只增 Score 项、不删 Gate**。

---

**证据强度**：可抓取/答案前置/自包含块/无营销腔的「必过」源于三案例**全部满分**的交集；Schema 降权源于 HeadshotPro **0 JSON-LD 实抓仍 #1**；G2 源于 Typology **跨 host 404/403 实测**；G4 反例阈值源于 RandomHub 诊断③实抓扣分项。
`[未验证·需核]`：字数阈值（1,200/1,500/3,000）是从三案例实测正文字符数（Pen to Print FAQ 16,732 / 首页 12,634）归纳的**保守下限**，非官方标准，落地按 RandomHub 自身品类赢家正文长度校准。
