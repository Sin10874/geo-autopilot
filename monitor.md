# GEO 监测体系 · 可落地工作流

> 生产收尾环的「仪表盘」。没有它，你改完页面不知道有没有用。
> **铁律**：所有命令/regex/指标公式来自真实抓取或官方文档（带 URL）；无法从公开证据确认的（尤其中文引擎）标 `[未验证·需核]`。

---

## 0. 两类监测分开做（第一场 D1）

| | ① 自站 AI 来流 | ② 种子词被引监测 |
|---|---|---|
| 回答 | AI 把人**送到我站**没有？多少？ | AI 在品类问题里**提到/引用谁**？我占多少？ |
| 数据源 | 自己的 GA4 / GSC / 日志 | 公开 AI 引擎的真实回答 |
| 自动化 | 不强求，手动每周一次 | **必须自动化**，定期跑几十条 prompt |
| 指标 | AI referral sessions / 转化（结果指标，滞后） | SoV / citation rate / presence / 三态（先行指标，领先数周–月） |

**不能合成一套**：①是结果（已上门流量），②是先行（AI 心智份额）。只看①滞后，只看②不知变现。两条管线都要。

---

# 第一部分 · ① 自站 AI 来流（手动，低频）

## 1.1 三个硬约束（决定只能「估」不能「精算」）
1. **大量 AI 来流无 referrer，落进 Direct**。免费 ChatGPT 用户不发 referrer，**35%–70% AI referral 会话不带 referrer**（[discoveredlabs](https://discoveredlabs.com/blog/how-to-track-chatgpt-perplexity-and-ai-overviews-traffic-in-ga4-without-guessing) / [searchengineland](https://searchengineland.com/googles-ai-mode-traffic-untrackable-455883)）→ referral 口径永远是**下限**。
2. **GSC 不给第三方 AI 数据**。其 AI Mode 报告只覆盖 Google 自家 AI，只有 impressions，无 click/CTR/position/query 拆分（[digitalapplied](https://www.digitalapplied.com/blog/google-search-console-ai-mode-track-ai-overview-traffic)）。
3. **Google AI Mode 点击基本不可追踪**（[ahrefs](https://ahrefs.com/blog/google-ai-mode-is-here-but-you-cant-track-it-properly/)）。

→ ① 主力是 **GA4 + 服务器日志**，GSC 仅辅助看 Google 自家 AI 曝光趋势。

## 1.2 GA4 步骤（主力）
真实 AI referrer 域 regex（覆盖 >99% 可测 AI 引荐流量，[authoritytech](https://authoritytech.io/blog/ai-traffic-attribution-how-to-track-chatgpt-perplexity-gemini)）：
```
chatgpt\.com|chat\.openai\.com|openai\.com|perplexity\.ai|claude\.ai|gemini\.google\.com|bard\.google\.com|copilot\.microsoft\.com|bing\.com/chat|deepseek\.com|grok\.com|meta\.ai|you\.com
```
- **步骤 A** 建渠道组：Admin → Channel groups → Create → 新建 `AI Assistants`，规则 `Session source` matches regex → 粘上面。
- **步骤 B** 建 Exploration（看单引擎拆分+落地页）：Explore → Free form，行维度 `Session source / medium` + `Landing page`，指标 Sessions/Engaged/Conversions，加 regex filter。看哪个引擎送流量、落哪个工具页、转化如何。
- **步骤 C（进阶，抢救 Direct）**：自布链接加 `?utm_source=chatgpt`；`Direct + 新用户 + landing=深层内容页` 当 AI 来流代理信号 `[未验证·需核：业界经验法则，非官方]`。

> **边界**：GA4 是**方向盘**不是**财务报表**——referrer 缺失结构性存在，别用它精算「AI 贡献多少 GMV」。

## 1.3 GSC：只做一件事
收窄到 **Google AI Overview/AI Mode 曝光趋势感知**（GSC → Performance，用 2025-12 上线的 AI 配置报告，[Google](https://developers.google.com/search/blog/2025/12/ai-powered-configuration)）。**拿不到** click/CTR/position/query 拆分，拿不到任何非 Google AI 数据。

## 1.4 SimilarWeb：只看竞品大盘
第三方估算，看 `random.org` / `randomwordgenerator` 的 referral 里 AI 占比 + 趋势方向。`[盲区]` 小站样本不足，**自己站以 GA4 为准，SimilarWeb 只看竞品大盘**。

## 1.5 存储（低频手动，一张表即可）
CSV / Google Sheet 每周追加：`date | engine | sessions | engaged_sessions | key_events | landing_page | note`。
`note` 记当周做了什么生产动作（埋因果点）。看趋势：周对周看 AI sessions 斜率、转化率、生产动作后 2–4 周该工具页 AI sessions 有没有抬头。

---

# 第二部分 · ② 种子词被引监测（必须自动化）

## 2.1 技术路线：四引擎全走 agent-browser 抓真实 UI（全免费）
**统一方案**：ChatGPT / Claude / Gemini / Perplexity 四个引擎全部用 agent-browser 复用本机已登录浏览器，从网页版 UI 抓真实回答 + 引用域名。**不调任何 API，零费用。** 完整协议见 `engines.md`。

为什么不用 Perplexity Sonar API：它不免费（绑卡 + 按搜索请求计费），Pro 送的 credit 2026.3 已取消。统一走 UI 抓取，四引擎一套架构，全免费。各引擎检索源不同（ChatGPT=Bing / Gemini=Google / Claude=Brave / Perplexity=自建），引用域名重叠极低（ChatGPT 与 Perplexity 仅 11%），所以**四个必须都测**。

## 2.2 浏览器自动化方案（诚实标注成熟度）
| 方案 | 是什么 | 成熟度 | 适合/不适合 | 证据 |
|---|---|---|---|---|
| **vercel-labs/agent-browser** | Rust CLI+daemon，CDP 驱动真实 Chrome，`snapshot` 出可访问性树带 ref | 成熟，v0.27.1(2026-06-01)，35.4k★ | 适合脚本编排「开页→问→抽 DOM 链接」；抽 cited domains 纯 DOM 解析不需 LLM | [GitHub](https://github.com/vercel-labs/agent-browser) |
| **browser-use** | Python 库，LLM 驱动浏览器 | 成熟，78k★ MIT | 适合多步自主导航；**不适合 reliability 敏感场景**（Cloudflare/CAPTCHA 卡） | [GitHub](https://github.com/browser-use/browser-use) / [issue#356](https://github.com/browser-use/browser-use/issues/356) |
| **steel-browser** | 开源 browser sandbox | 成熟活跃 | 适合托管化/隔离 session 基础设施 | [GitHub](https://github.com/steel-dev/steel-browser) |
| **OpenAI Operator/CUA** | Operator 已 2025-08-31 关停并入 ChatGPT agent mode；CUA 仍在 | 变动大，欧洲不可用 | 不适合稳定底座（形态变/地域限/贵） | [Operator](https://openai.com/index/introducing-operator/) |

> `[未验证·需核]` 任务里的 OpenCLI / OpenClaw·Hermes 在公开检索未找到可确认主页/文档，不纳入②推荐（注：它们作为**生产收尾引擎**已在本机实测可用，是另一回事；这里说的是**作监测底座**未找到证据）。

**关键诚实结论**：反爬是结构性风险（Cloudflare 用 TLS+浏览器指纹+行为+IP 四信号，多数开源绕过项目失修，[brightdata](https://brightdata.com/blog/web-data/bypass-cloudflare) / [datadome](https://datadome.co/anti-detect-tools/cloudflare-captcha/)）→ **容忍偶发失败 + 重试 + 「本轮缺数据」标记**，不追求 100% 成功率，一个引擎挂了不影响其余三个。登录态用 agent-browser 的 profile 持久化复用（手动登录一次，过期再续）。各引擎自动化是否违反 ToS `[未验证·需核]`，自行评估。

**落地方案（全免费四引擎）**：四引擎全走 agent-browser 抓真实 UI，复用本机真实已登录的 Chrome profile（如 `Default`），完整协议见 `engines.md`。先调通 Perplexity（最好抓、引用最结构化）验证指标 + 时序管线，再依次加 ChatGPT / Gemini / Claude。

## 2.3 种子词 / 问题集
对象是**品类问题**不是关键词（见 `config.example.yaml` 的 `seed_questions`，扩到 30–50 条）。覆盖三类意图：工具型 / 对比型 / 知识型。**固定问题集 + 版本化**，改问题记版本号，新旧分开看。每条问题 × 每个引擎跑，存全量回答原文留证。

## 2.4 抽取
1. **citations（硬引用）**：四引擎统一用 engines.md 的通用提取 JS，从回答区抓所有外链 host（已过滤引擎自身域名）。
2. **mentions（软提及）**：正文点名的品牌/域名（哪怕无链接），对正文做品牌词表匹配。
3. **归一化**：URL 收敛到注册域（`www.random.org/integers`→`random.org`），维护 `domain→brand` 映射表。

## 2.5 指标公式（设一轮固定问题集×引擎产生 N 个回答）
> 业界无单一标准（[averi](https://www.averi.ai/how-to/how-to-track-ai-citations-and-measure-geo-success-the-2026-metrics-guide)）→ 给明确自定义口径，关键是**自洽 + 跨时间一致**。
- **SoV(brand)** = 提到 brand 的回答数 / N（主口径用 mention，贴近心智份额）
- **CitationRate(brand)** = 引用了 brand 域名的回答数 / N（更严，只算真给链接=能带流量的部分）
- **Presence(brand)** = 至少出现一次 brand 的问题数 / 总问题数（以问题为分母）
- **三态**（每条 问题×引擎）：`PRESENT`（被提/被引）/ `ABSENT`（给了竞品没提你=**P0 缺口清单**，喂回 geo-doctor 补内容）/ `EMPTY`（答案没给任何具体工具=**机会**，谁先做谁吃）
- 辅助：avg position（被提时排第几）、SoV gap = `SoV(竞品max) − SoV(you)`

## 2.6 存储（时间序列）
- **Raw 层**（一行一条 问题×引擎×轮次，留证）：`run_id, ts, engine, question_id, question_text, version, answer_raw, cited_domains[], mentioned_brands[], status, my_position`
- **Metric 层**（一行一条 轮次×品牌×引擎）：`run_id, ts, engine, brand, sov, citation_rate, presence, avg_position, n_total`
- **选型**：起步 Raw 存 JSONL + Metric 存宽 CSV/SQLite（零运维、git 可版本化、量极小，**不需要专门时序数据库**）。
- **频率**：每条问题每轮跑 3 次取并集降噪；**每周 1–2 轮**起步（商业产品 Otterly 是每日口径，自建按周足够，[otterly](https://otterly.ai/)）。固定星期几时段，减时间噪声。

## 2.7 怎么看趋势
1. 主图：`SoV(you)` 时序叠竞品，看线抬没抬、gap 收没收窄。
2. **生产动作打点**：每次改 RandomHub 在时间轴打标记，**2–6 周后**看相关问题 SoV/citation 有没有动——判断「生产有没有效」的唯一闭环。AI 心智更新滞后，别看一周下结论。
3. 三态迁移：`ABSENT→PRESENT` 数 = 本季真正攻下的问题数，比单看 SoV% 有体感。
4. 分引擎看，别合并成总分掩盖结构。
5. **对照 ①**：②的 citation_rate 上升后 ①对应引擎 AI sessions 是否跟随上升？②领先①数周——这是最强「生产→心智→来流」因果链。

---

## 3. 盲区总表
| 盲区 | 性质 | 应对 |
|---|---|---|
| ① referral 丢失 35–70% | 结构性 | 当下限看趋势，自布链接加 UTM |
| GSC 不给第三方 AI | 官方限制 | 仅看 Google AI 曝光趋势，主力 GA4+日志 |
| Google AI Mode 点击不可追踪 | 官方限制 | 接受 |
| 浏览器自动化遇 Cloudflare/CAPTCHA/登录态 | 工程风险 | 容忍偶发失败+重试+标缺数据；session 过期手动续登 |
| 引擎 ToS/合规 | `[未验证·需核]` | 自行评估 |
| **中文引擎（豆包/Kimi/元宝/DeepSeek/文心/通义）** | `[盲区]` | 见下 |
| SimilarWeb 小站样本不足 | 估算误差 | 只看竞品大盘 |

**中文引擎盲区**：① 来流侧未找到各自真实 referrer 域+GA4 可识别性的权威证据 `[未验证·需核]`，需用 GA4 实时报告反向确认，不能照搬西方 regex。② 被引侧无统一 citation API、App 内反爬强，**先把西方引擎管线跑通，中文引擎作后续专项，不在本期承诺覆盖**。`deepseek.com` 已在 regex 里可纳入①，其余实测后再加。

---

## 4. 落地优先级
1. **本周**：GA4 建 `AI Assistants` 渠道组 + Exploration（§1.2），每周快照 ①。零成本。
2. **本周**：`npm i -g agent-browser && agent-browser install`，把 `config.browser_profile` 指向已登录四引擎的真实 Chrome profile（如 `Default`，见 engines.md §1）。先调通 Perplexity 抓取，跑种子问题落 Raw JSONL + 算 SoV/citation/presence。
3. **第 2–3 周**：依次加 ChatGPT / Gemini / Claude 抓取，四引擎分引擎记录。
4. **持续**：每次生产改动时间轴打点，2–6 周后回看 SoV/citation/AI sessions 是否抬头——**判断生产收尾有没有用的唯一闭环**。

---
### Sources
[authoritytech](https://authoritytech.io/blog/ai-traffic-attribution-how-to-track-chatgpt-perplexity-gemini) · [discoveredlabs](https://discoveredlabs.com/blog/how-to-track-chatgpt-perplexity-and-ai-overviews-traffic-in-ga4-without-guessing) · [searchengineland](https://searchengineland.com/googles-ai-mode-traffic-untrackable-455883) · [ahrefs](https://ahrefs.com/blog/google-ai-mode-is-here-but-you-cant-track-it-properly/) · [digitalapplied](https://www.digitalapplied.com/blog/google-search-console-ai-mode-track-ai-overview-traffic) · [Google Search Central](https://developers.google.com/search/blog/2025/12/ai-powered-configuration) · [agent-browser](https://github.com/vercel-labs/agent-browser) · [browser-use](https://github.com/browser-use/browser-use) · [steel-browser](https://github.com/steel-dev/steel-browser) · [Perplexity Sonar](https://docs.perplexity.ai/docs/sonar/quickstart) · [Otterly](https://otterly.ai/) · [Averi](https://www.averi.ai/how-to/how-to-track-ai-citations-and-measure-geo-success-the-2026-metrics-guide) · [Bright Data](https://brightdata.com/blog/web-data/bypass-cloudflare) · [DataDome](https://datadome.co/anti-detect-tools/cloudflare-captcha/)
