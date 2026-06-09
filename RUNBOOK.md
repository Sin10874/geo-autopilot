# GEO Autopilot · 自动化说明书（RUNBOOK）

> **你是一个 AI agent。读完这一份，你就能自主把一个网站的 GEO 跑完。**
> 这是入口文档。需要细节时再去读 `WORKFLOW.md`（六环节 spec）和 `engines.md`（抓取协议）。
> 你只有四种通用能力：Read / Write / Bash / 联网。所有重活已封装成脚本，**别重造轮子**。

---

## 0. 一句话 + 一条命令

让目标网站被 AI（ChatGPT/Claude/Perplexity/Gemini）更频繁引用。最小自主跑：

```bash
cd <这个目录>
./cdp-chrome.sh up                                   # 起能过 Cloudflare 的浏览器
SKIP_ENGINES="gemini" ./run-discovery.sh             # 抓四引擎（本机连不上的引擎写进 SKIP）
python3 aggregate.py && python3 teardown.py && python3 diagnose.py
./cdp-chrome.sh stop
cat geo-findings.json                                # ← 结论在这
```

跑完你会得到：竞品名单、每个问题 AI 引没引你（verdict）、根因（on-page 还是 off-page）、优先级缺口。

---

## 1. 心智模型（先懂这个，再动手）

- AI 引擎检索后端各不同（ChatGPT=Bing / Claude=Brave / Perplexity=自建 / Gemini=Google），**引用域名重叠极低**，所以要多引擎都测。
- **唯一能过 Cloudflare 的方法**：克隆用户真实 Chrome profile + 真实 Chrome 二进制 + 调试端口 + `--cdp` 接管。已封装进 `cdp-chrome.sh`。不要用 `agent-browser --profile open`（会被 Turnstile 拦死）。
- **六环节**：①发现 ②拆解 ③诊断 ④综合 ⑤生产 ⑥校验。①②③④是**确定性脚本**（你只管按顺序调）；⑤⑦才需要你的**语言判断**（写草稿、判内容质量）。
- **站点无关**：站名/域名/品类/竞品全部来自 `config.yaml`（经 `geocfg.py` 读）。换站只改 config，不改代码。

---

## 2. 你（AI）要做的判断点

脚本能确定性完成的别瞎掺和。你只在这几处出判断：

1. **哪些引擎本机能跑**：先各 navigate 一次（见 §4.1）。连不上的（区域限制/没登录）写进 `SKIP_ENGINES`，**继续其余的，不要整轮中止**。
2. **读 `geo-findings.json` 的 `root_cause`**：
   - `off-page 驱动`（站点 on-page 不输竞品却没被引）→ 产出 **off-page 行动清单**，**别去改页面**（改了没用）。
   - `on-page 有缺口` → 走环节⑤闭环改页面。
3. **生产时写得够不够好**：`gate-check.sh` 给机检分，但 S2「是否别处抄不到」、S6「是否真能整段摘」要你二值终判。机检 PASS ≠ 终判 PASS。
4. **不确定的事实一律标 `[需核]`**：站点专有功能/数字没核实就标，**绝不编造**。

---

## 3. 一次性准备（首跑前做一次）

```bash
./setup.sh                              # 先自检环境，按它的提示补缺

# 1. 装 agent-browser
npm install -g agent-browser && agent-browser install

# 2. 填 config.yaml（没有就从模板生成；run.sh 也能按项目名自动推导 site_url）
cp config.example.yaml config.yaml
#    必填：site_url / site_name / category / competitor_seeds / seed_questions
#    可选：domain_terms（品类专属机制词，提升生产自评分准确度）

# 3. 克隆浏览器 profile（带用户真实登录态，用于过 Cloudflare）
./cdp-chrome.sh clone
```

### 平台支持

| 平台 | 状态 | 说明 |
|------|------|------|
| **macOS** | ✅ 充分验证 | 直接用 |
| **Linux** | 🟡 脚本兼容，未充分实测 | Chrome profile 在 `~/.config/google-chrome`；首跑留意 |
| **Windows** | 🟡 脚本已适配，需 Git Bash + 首测 | 见下 |

**Windows 用法**：
1. 装 **Git Bash**（脚本是 bash，Windows 不自带）。在 Git Bash 里跑所有命令。
2. 装 Google Chrome、Node、Python，并在 Chrome 里登录四引擎。
3. `cdp-chrome.sh` 已自动探测 Windows 路径（`C:\Program Files\Google\Chrome` + `%LOCALAPPDATA%`）。
4. `./setup.sh` 自检 → `./cdp-chrome.sh clone` → `./cdp-chrome.sh up`。
5. ⚠️ 诚实说明：Windows 分支的进程管理（`taskkill`）未在真机验证。若 `./cdp-chrome.sh stop` 没关掉调试 Chrome，用任务管理器手动结束对应 `chrome.exe` 即可，不影响数据。遇问题反馈到圈子。

> `cdp-chrome.sh clone` 会复制用户的真实 Chrome `Default` profile 到 `~/.geo-chrome-clone`。
> 这样既有真实登录/cookie（过 Cloudflare），又能开调试端口（Chrome 149 禁止对默认目录开端口）。
> 与用户日常 Chrome 并存，不需要退出它。

---

## 4. 自主执行流程（按顺序，每步带容错）

### 4.1 起浏览器 + 探活四引擎
```bash
./cdp-chrome.sh up
for E in https://www.perplexity.ai https://chatgpt.com https://claude.ai/new https://gemini.google.com/app; do
  agent-browser --cdp 9222 navigate "$E"; sleep 8
  agent-browser --cdp 9222 eval '!!document.querySelector("textarea,[contenteditable=\"true\"]")'  # true=可用
done
```
返回 `false` 或卡在「安全验证/Just a moment」的引擎 → 记下来，放进下一步的 `SKIP_ENGINES`。
若某引擎弹 Cloudflare：窗口是可见的，**提示用户手点一次质询**（见 §7），之后复用。

### 4.2 发现（抓引用）
```bash
SKIP_ENGINES="<探活失败的引擎,逗号或空格分隔>" ./run-discovery.sh
```
落 `state/snapshots/citations-<date>.jsonl`。每行 = 一个引擎一个问题的引用域名 + 是否引了你。

### 4.3 聚合 → 拆解 → 诊断
```bash
python3 aggregate.py     # → competitors.json（竞品自动发现）+ covered.json（verdict）
python3 teardown.py      # → 对 confirmed 竞品评 8 维
python3 diagnose.py      # → geo-findings.json（逐页 + off-page 诊断）
```

### 4.4 读诊断，定方向（关键判断）
```bash
python3 -c "import json;d=json.load(open('geo-findings.json'));print(d['root_cause']);print(d['offpage_signal']['interpretation'])"
```
- 含「off-page 驱动」→ 生产 off-page 清单（站点页别动）。
- 含「on-page 确有缺口」→ 生产 on-page 内容块。

### 4.5 生产（仅当 PRODUCE_ENABLED=true）
对每个 P0/P1 缺口走**闭环**（详见 `WORKFLOW.md §6.0`）：
```
① python3 evidence.py "<问题>"        # 抓被引赢家，看要超越的标杆
② 写 drafts/<priority>-<id>-<slug>.draft.md
   on-page 类：必须含一个 ```html ... ``` 可直接上线内容块（真文案 + JSON-LD）
   off-page 类：产「行动清单」（投哪些榜单/对比文/社区，全部来自抓取数据里的真实聚合站）
③ ./gate-check.sh drafts/<file>.draft.md   # 自评分
④ REWORK/REJECT → 针对扣分项重写内容（不是放水改评分器），回 ③，最多 3 轮
⑤ PASS 后对抗式自检：AI 真会整段摘吗？有没有编造（标 [需核]）？
```
若 `PRODUCE_ENABLED=false`：跳过本步，报告里注明。

### 4.6 报告
按 `WORKFLOW.md §8` 的 schema 写 `geo-report-<date>.json` 并打印要点：跑了几问、新竞品、verdict 分布、根因、草稿清单（带 gate-check 分）、`[需核]` 项、下轮建议。

### 4.7 收尾
```bash
./cdp-chrome.sh stop
```

---

## 5. 两层自动化（重要：别让 agent 扛全部）

| 层 | 内容 | 谁来跑 | 可靠性 |
|----|------|--------|--------|
| **确定性层** | ①发现 ②拆解 ③诊断（§4.1–4.4） | 纯脚本，cron 直接跑，**不需要 agent** | ✅ 高 |
| **生成层** | ⑤生产（写优质草稿、S2/S6 二值判断） | 需要 agent 的语言能力 | 取决于 agent |

**cron 跑确定性层**（跨 agent 完全一致）：
```cron
0 9 1,15 * * cd /abs/geo-autopilot && ./cdp-chrome.sh up && SKIP_ENGINES="gemini" ./run-discovery.sh && python3 aggregate.py && python3 teardown.py && python3 diagnose.py && ./cdp-chrome.sh stop >> geo.log 2>&1
```
生产层按需再调 agent（下节）。**能用脚本确定性完成的，别交给 agent。**

---

## 6. 四个 agent 怎么接（生成层）

入口是 `run.sh`，靠环境变量 `ENGINE` 切。它会把「读 WORKFLOW.md 执行全程」的 prompt 喂给对应 agent：

```bash
ENGINE=claude    ./run.sh --produce     # Claude Code: claude -p "$PROMPT" --allowedTools Read,Write,Edit,Bash
ENGINE=codex     ./run.sh --produce     # Codex: codex exec --sandbox workspace-write "$PROMPT"
ENGINE=hermes    ./run.sh --produce     # Hermes: hermes chat -q "$PROMPT" --accept-hooks -Q
ENGINE=openclaw  ./run.sh --produce     # OpenClaw: openclaw agent --local -m "$PROMPT" --tools exec,read,write,web
```

不管哪个 agent，它读 `WORKFLOW.md §0.5 工具清单` 就知道每步调哪个脚本。**因为重活都在 Bash 脚本里，agent 只要会跑 Bash 就能移植。**

> ⚠️ 已实测：只有 `claude` 路径验证过。codex/hermes/openclaw 的命令按各自文档写，**首次用各跑一次确认**（headless 模式、写文件权限、是否读 cwd 的 WORKFLOW.md/AGENTS.md 各有差异）。

---

## 7. 唯一的人工触点：Cloudflare

UI 抓取绕不开这一点，要诚实告诉用户：

- **首次过质询**：某引擎弹 Cloudflare 时，`cdp-chrome.sh up` 开的是**可见窗口**，请用户在窗口里**手点一次**，之后 session 复用。
- **登录态/cf_clearance 过期**：重跑 `./cdp-chrome.sh clone` 刷新克隆，或在调试窗口手动重登一次。
- 无人值守 cron 跑时，过期会导致该引擎记 `blocked`——这不是 bug，是 UI 抓取的固有成本（换来全免费、不付 API 费）。报告里如实标「本轮 X 引擎无数据」。

---

## 8. 出错怎么办

| 现象 | 处理 |
|------|------|
| 某引擎 navigate 后无输入框/卡验证 | 记 `SKIP_ENGINES`，继续其余引擎，不整轮中止 |
| `cdp-chrome.sh up` 端口起不来 | 确认是克隆目录（非默认 profile）；Chrome 149 禁止对默认目录开端口 |
| `--cdp` 连到空白页 | 用 `navigate` 不用 `open`（open 会另开标签） |
| 抓取等太短误判被挡 | 提问后等够 7–10 秒再判（Cloudflare + SPA 渲染） |
| 某竞品 sitemap/页面 404 | 跳过该项，记 `notes`，继续 |
| 任何脚本失败 | 记入报告 `errors[]`，继续下一步，不整体中止 |
| `mapfile: command not found` | macOS 是 bash 3.2，脚本已兼容；别引入 bash 4 语法 |

**铁律**：只产草稿，绝不自动上线/push/部署/改 schema。破坏性操作只写草稿并标 `[需核]`。

---

## 9. 换一个新网站（只改 config，零改代码）

```bash
# 1. 改 config.yaml：site_url / site_name / category / competitor_seeds / seed_questions / domain_terms
# 2. 重新克隆浏览器（用新站要监测的账号登录态，如已登录可跳过）
./cdp-chrome.sh clone
# 3. 按 §4 跑
```

所有站点身份经 `geocfg.py` 从 config 读，竞品/页面映射从数据和 sitemap 自动来。
**RandomHub 只是本仓库跑通的样例，不是默认值。**

---

## 附：文件地图

| 你要做的事 | 看哪 |
|-----------|------|
| 自主跑完整套（你在这） | 本文件 RUNBOOK.md |
| 六环节完整逻辑 + 工具清单 | WORKFLOW.md（§0.5 工具表 / §6 生产闭环 / §8 报告 schema）|
| 怎么过 Cloudflare 抓四引擎 | engines.md |
| 内容验收标准（Gate + Score） | validation-rubric.md |
| 配置字段说明 | config.example.yaml |
