# GEO Autopilot

一套**完整、可移植、全自动**的 GEO（Generative Engine Optimization）工作流。
让目标站被 AI（ChatGPT / Claude / Gemini / Perplexity）更频繁地引用，全程无人值守。

> **三句话定性**
> 1. **六环节一份 spec**：发现 → 拆解 → 诊断 → 综合 → 生产 → 校验，任何 agent CLI 读 `WORKFLOW.md` 直接跑。
> 2. **四引擎全覆盖、全免费**：用 agent-browser 复用本机已登录浏览器抓真实 UI，不调任何付费 API。
> 3. **生产只产草稿，人审才发**：生产环节需启动时确认，产物落 `drafts/`，绝不自动上线。

---

## 这套工作流到底自动做什么

| 环节 | 做什么 | 产物 |
|------|--------|------|
| ① 发现 | 四引擎跑品类问题，**从 AI 真实引用里自动发现竞品 + 挖白地** | `state/` 账本 + `findings/seed-gaps.json` |
| ② 拆解 | 对发现的每个竞品按 8 维评分，提炼可抄打法 | `findings/competitor-tactics.md` |
| ③ 诊断 | 对目标站打同样 8 维，找缺口 | `geo-findings.json` |
| ④ 综合 | 缺口排 P0–P3 优先级 | `findings/seed-gaps.json` |
| ⑤ 生产 | （确认后）把缺口翻译成页面改动草稿 | `drafts/*.draft.md` |
| ⑥ 校验 | 每份草稿过 Gate + Score rubric | `geo-report-<date>.json` |

**关键：竞品名单和问题库都自己长出来，不靠人工填。** 你只给 5 条种子问题 + 2 个种子竞品冷启动，之后引擎从 AI 真实回答里自动发现新竞品、挖新方向、找无人认领的白地。

---

## 文件清单

| 文件 | 作用 |
|------|------|
| `WORKFLOW.md` | **主 spec**：六环节完整执行说明 + §0.5 工具清单，引擎无关 |
| `engines.md` | **四引擎抓取协议**：agent-browser 怎么抓 ChatGPT/Claude/Gemini/Perplexity 真实 UI |
| `run.sh` | 调度薄层：`$ENGINE` 切执行引擎，启动时询问是否开生产 |
| **脚本（纯 Bash/Py，引擎无关，bash 3.2 兼容）** | |
| `cdp-chrome.sh` | 克隆 Default profile + 真实 Chrome + 调试端口 = 过 Cloudflare |
| `capture.sh` / `run-discovery.sh` | 单抓 / 批量抓四引擎，落 JSONL |
| `aggregate.py` | JSONL → competitors.json + covered.json（竞品自动发现 + verdict）|
| `teardown.py` / `diagnose.py` | 竞品 8 维拆解 / 逐页+off-page 诊断 |
| `evidence.py` / `gate-check.sh` | 生产：取赢家标杆 / 草稿自评分 |
| `validation-rubric.md` | 校验 rubric（4 Gate + 6 Score，按品类调阈值） |
| `config.example.yaml` | 配置模板，复制成 `config.yaml` 填自己的站 |
| `monitor.md` | 监测体系详解（自站来流 + 种子词被引两类） |
| `state/` | 账本：`competitors.json` / `frontier.json` / `covered.json` |
| `drafts/` | 生产草稿落地处（含可上线内容块 + 自评分）|
| `findings/` `geo-findings.json` | 分析产物 |

---

## 环境要求（先确认）

- 装好 **Google Chrome**，并在其中**登录过你要监测的 AI 引擎**（ChatGPT / Claude / Perplexity / Gemini，免费账号即可）。
- **Node.js**（装 agent-browser）+ **Python 3**（脚本）。
- 一个执行 agent：默认 **Claude Code**（`claude` CLI）。codex/hermes/openclaw 见「换引擎」。

### 平台支持

| 平台 | 状态 |
|------|------|
| **macOS** | ✅ 充分验证，开箱即用 |
| **Linux** | 🟡 脚本已适配，未实测（Chrome profile 在 `~/.config/google-chrome`）|
| **Windows** | 🟡 脚本已适配但**未在真机实测**，当 beta 用 |

> **Windows 学员注意**：脚本是 bash，需先装 **Git Bash**，在 Git Bash 里跑所有命令。`cdp-chrome.sh`
> 已写好 Windows 的 Chrome 路径探测，但**我没有 Windows 机器，没真机跑通过**——尤其
> `./cdp-chrome.sh stop` 的关进程（taskkill）未验证，没关掉就用任务管理器手动结束 `chrome.exe`，不影响数据。
> 遇到问题反馈到圈子，我们一起 debug 跑通。详细步骤见 `RUNBOOK.md` 的「平台支持」。

> AI 怎么自主跑完整套：直接把 `RUNBOOK.md` 丢给你的 agent，它读完就知道每一步。下面是人工快速上手版。

> AI 怎么自主跑完整套：直接把 `RUNBOOK.md` 丢给你的 agent，它读完就知道每一步。下面是人工快速上手版。

## 快速开始（四步）

### 1. 装依赖（一次性）
```bash
npm install -g agent-browser && agent-browser install
```

### 2. 填配置
```bash
cp config.example.yaml config.yaml
# 编辑 config.yaml：site_url / site_name / category / competitor_seeds / seed_questions
# （可选 domain_terms：你品类的机制词，提升生产自评分准确度）
```

### 3. 起浏览器（过 Cloudflare 的关键）
```bash
./cdp-chrome.sh up      # 克隆你已登录的 Chrome profile + 起真实 Chrome 调试端口(9222)
                        # 首次某引擎弹 Cloudflare → 在弹出的窗口里手点一次质询，之后复用
```
> ⚠️ 不要用 `agent-browser --profile open` 直接抓——会被 Cloudflare 拦死。
> 唯一能过的是 `cdp-chrome.sh` 这套（克隆真实 profile + 真实 Chrome + `--cdp`）。原理见 `engines.md §8`。

### 4. 跑
```bash
./run.sh                 # 默认 Claude Code 执行；启动时问要不要开生产
./run.sh --produce       # 直接开生产
./run.sh your-project    # 没填 config 时，按项目名自动找 + 推导 site_url

# 跑完收尾
./cdp-chrome.sh stop
```

> **手动跑确定性管线**（不依赖任何 agent，最可靠）：
> ```bash
> ./cdp-chrome.sh up && SKIP_ENGINES="gemini" ./run-discovery.sh && \
>   python3 aggregate.py && python3 teardown.py && python3 diagnose.py && \
>   ./cdp-chrome.sh stop
> cat geo-findings.json   # 结论在这
> ```

---

## 为什么四引擎全走 UI 抓取（而不是 API）

四个引擎检索后端完全不同，引用域名重叠度极低（ChatGPT 与 Perplexity 仅 11% 重合），**只测一个无法代表其余三个**。而能"四引擎统一 + 全免费 + 真实 UI"的唯一方案就是浏览器自动化复用登录态：

| 引擎 | 检索源 | 为什么不用 API |
|------|--------|---------------|
| Perplexity | 自建+混合 | Sonar API 不免费（绑卡+搜索费），Pro credit 2026.3 已取消 |
| ChatGPT | Bing | 无等价免费 grounding API |
| Gemini | Google | grounding 免费层要 GCP 项目；统一走 UI 更简单 |
| Claude | Brave | 无等价免费 grounding API |

代价：工程脆弱性（选择器随版本变、可能遇 Cloudflare）。应对见 `engines.md` 第 4 节——每引擎容忍偶发失败 + 重试，一个挂了不影响其余三个。唯一运维成本是 **session 偶尔要手动续登**。

---

## 换执行引擎（可移植性）

改一个环境变量即可，spec 全不动。四引擎在「读 spec + 调文件/bash/web 工具」上同构，换引擎 = 换执行器。

| 引擎 | 命令 | 关键点 |
|------|------|--------|
| **claude** | `ENGINE=claude ./run.sh` | headless `-p`，`--allowedTools` 放行 |
| **codex** | `ENGINE=codex ./run.sh` | `--sandbox workspace-write` 放行写文件 |
| **hermes** | `ENGINE=hermes ./run.sh` | 需 Gateway 常驻或 `--local` |
| **openclaw** | `ENGINE=openclaw ./run.sh` | `--local` 绕 Gateway |

### 定时调度（外置，跨引擎一致）
```bash
0 9 * * 1 cd /abs/geo-autopilot && ENGINE=claude ./run.sh --produce /abs/site >> geo.log 2>&1
```
每周一 09:00 跑。注意 agent-browser 需要能跑浏览器的环境（见 `engines.md` 第 7 节）。

---

## 生产确认机制

`run.sh` 启动时：
- 不加 `--produce` → 询问「要启用生产环节吗？[y/N]」，注入 `PRODUCE_ENABLED` 到 agent 上下文。
- agent 读到 `false` → 跳过生产，只做发现/拆解/诊断/综合，报告注明。
- agent 读到 `true` → 生成草稿到 `drafts/`，仍只产草稿，不上线。

这样既能无人值守跑分析，又把"写草稿"这步交给人确认。

---

## 迭代闭环

1. 监测出缺口（① ABSENT / 白地）
2. 自动拆解竞品 + 诊断自站（②③）
3. （确认后）生产草稿（⑤）
4. **人审草稿才上线**（⑥后，人决定）
5. 上线后 2–6 周回看四引擎 citation 有没有抬头（AI 心智更新滞后，别看一周下结论）

每次人审打回的判断，写回 `validation-rubric.md` 变成下一轮自动检查项——**越跑越准**。

---

## 首跑前确认（不可凭猜）

- **agent-browser session**：复用真实 Chrome profile（如 `Default`），跑前退出系统 Chrome（profile 会被锁），session 过期需在该 profile 重登。
- **执行引擎命令形态**：`run.sh` 各引擎命令为本机实测形态，端到端首跑请 `--version` 对齐。
- **目标站内容真相**（生产前必须站主确认）：随机算法实现、社媒/外链真实 URL、自报数字——agent 一律标 `[需核]`，不替你拍板。
- **引擎 ToS**：浏览器自动化是否违反各引擎服务条款，自行评估。
