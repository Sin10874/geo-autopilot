# 四引擎统一抓取协议（agent-browser · 全免费 · 真实 UI）

> 这份文件定义**怎么用 agent-browser 驱动真实浏览器，从 ChatGPT / Claude / Gemini / Perplexity 四个引擎的网页版抓取真实回答和引用来源**。
> 核心思路：**复用你本机已登录的 Chrome profile**，直接用网页版问问题、抓页面里的引用链接。
> **不调任何 API → 不产生 API 费用 → 全免费。** 你已有的账号（免费或付费订阅）就是凭证。
>
> 任何 agent CLI 读这份文件即可执行四引擎监测。引擎无关：只用 Bash 调 `agent-browser` CLI。

---

## 0. 为什么是这个方案（设计依据）

四个引擎检索后端各不相同（ChatGPT=Bing / Gemini=Google / Claude=Brave / Perplexity=自建混合），**引用域名重叠度极低**（ChatGPT 与 Perplexity 仅 11% 重合）。所以**只测一个引擎无法代表其余三个**，必须四个都真实测。

唯一能"四引擎统一 + 全免费 + 真实 UI"的方案，就是**浏览器自动化复用登录态**：

| 维度 | 这个方案 | 为什么不用 API |
|------|---------|---------------|
| Perplexity | UI 抓取 | Sonar API 不免费（绑卡 + 搜索费），Pro 送的 credit 2026.3 已取消 |
| Gemini | UI 抓取 | grounding API 有免费层但要 Google Cloud 项目；统一走 UI 更简单 |
| ChatGPT | UI 抓取 | 无等价免费 grounding API |
| Claude | UI 抓取 | 无等价免费 grounding API |

代价是工程脆弱性（选择器随版本变、可能遇 Cloudflare/Turnstile）。**应对原则**：每引擎容忍偶发失败 + 重试 + 标「本轮缺数据」，不追求 100% 成功率。一轮里某引擎挂了，不影响其余三个。

> **本机实测结论（2026-06，必读）**：用 agent-browser 默认的 Chrome for Testing 访问 Perplexity，**Cloudflare Turnstile 会持续拦截**——Chrome for Testing 的 CDP 指纹被识别为自动程序，质询卡在「正在验证…」40 秒不放行。
> - 用真实 `Default` profile **第一次能过**（命中 profile 里残留的 `cf_clearance` cookie），但反复访问 / 程序化跳转 `/search` URL 后 cookie 失效，再次被拦。
> - **citation 提取 JS 本身实测有效**（在无反爬页面抓到 91 外链→归一化去重 45 域名，过滤+去重全对）。卡点只在「访问层」反爬，不在「提取层」。
> - **真实可行的反爬应对**见第 8 节。Perplexity 反爬最硬（Cloudflare），ChatGPT/Claude/Gemini 用不同检测，逐引擎实测。

---

## 1. 一次性准备（首跑前做一次）

### 1.1 安装 agent-browser（免费开源 Apache-2.0）
```bash
npm install -g agent-browser
agent-browser install          # 装 Chrome for Testing
agent-browser --version        # 确认装好
```
来源：https://github.com/vercel-labs/agent-browser

### 1.2 唯一跑通的方法：克隆真实 profile + 调试端口 + `--cdp`（2026-06 本机实测）

> **不要用 `agent-browser --profile <name> open <url>`。** 实测它会用 agent-browser 自带的 **Chrome for Testing** 二进制，CDP 指纹被 Cloudflare 识别，三个 Cloudflare 引擎（ChatGPT/Claude/Perplexity）全被 Turnstile 挡。

**实测唯一全通的组合**（四引擎 + Perplexity 真打种子问题抓到竞品域名）：

```
克隆你的 Default profile（带真实登录 + cookie + cf_clearance）
  → 真实 Chrome.app 二进制起 --remote-debugging-port（独立目录）
  → agent-browser --cdp 9222 连接这个手动起的 Chrome
```

三个非显然但**决定成败**的点：
1. **Chrome 149+ 禁止对【默认 user-data-dir】开调试端口**（安全策略）。实测：`--user-data-dir=<默认 Chrome 目录>` → 端口死活不绑、无 `DevToolsActivePort`；换独立目录 → 秒绑。所以必须**克隆**到独立目录，不能直接对 Default 开端口。
2. **手动起的 Chrome 没有 `--enable-automation`** → `navigator.webdriver` 不为 true，比 agent-browser 自己 launch 隐蔽得多 → 能过 Turnstile。
3. **真实 cookie**：克隆带过来你日常浏览的登录态 + `cf_clearance`，Cloudflare 直接放行（同一 macOS 钥匙串能解密克隆的 cookie）。

一条命令搞定（封装在 `cdp-chrome.sh`）：
```bash
./cdp-chrome.sh up        # 首次：克隆 Default → ~/.geo-chrome-clone → 起调试 Chrome(9222)
                          # 之后：直接复用克隆，秒起
```

### 1.3 验证四引擎可用
```bash
agent-browser --cdp 9222 navigate https://www.perplexity.ai   # 注意：navigate，不是 open
sleep 7
agent-browser --cdp 9222 eval '!!document.querySelector("textarea,[contenteditable=\"true\"]")'  # true=过墙
```
四引擎逐个 navigate 验证（ChatGPT/Claude 已登录会显示 ProseMirror 输入框；Perplexity 免登录可查）。

> **运维坑（实测）**：
> - **用 `navigate` 不用 `open`**：`open` 会另开标签导致 `--cdp` 连到空白页（实测踩坑）。`navigate` 在当前 target 内跳转，稳。
> - **等够时间**：Cloudflare 放行 + SPA 渲染要 7–10 秒，等太短会误判「被挡/无输入框」。
> - **登录态/`cf_clearance` 过期**：重跑 `./cdp-chrome.sh clone` 刷新，或在调试窗口手动重登一次。
> - **与日常 Chrome 并存**：克隆是独立目录，不锁你日常 Chrome，无需退出。

---

## 2. 统一抓取流程（对每个引擎 × 每个问题）

下面是**引擎无关的通用 8 步**。每步用 `agent-browser` 子命令。引擎差异只在「输入框定位」和「citation 提取」两处，集中在第 6 节的引擎档案里。

```
对 每个引擎 E：
  对 每个问题 Q：
    1. open      打开 E 的对话页（带 --profile "$PROFILE"，先于子命令；$PROFILE 来自 config.browser_profile）
    2. login?    snapshot 检查是否登录；未登录 → 标 needs_login，跳过该引擎本轮
    3. locate    从 snapshot 语义树找输入框 ref（不依赖 CSS 类名）
    4. ask       type 问题 + press Enter
    5. wait      poll 等回答生成完毕（文本停止增长 / 出现引用元素）
    6. extract   eval 跑提取 JS，拿回答正文 + 所有外链 host
    7. record    归一化域名 + 过滤 + 写 raw JSONL
    8. next      清理对话，进入下一问题（或 close 重开）
```

### 2.1 通用命令骨架（Bash）

```bash
PORT=9222                                # cdp-chrome.sh 起的调试端口
ENGINE_URL="https://www.perplexity.ai"   # 按引擎档案替换

# 0. 确保调试 Chrome 在跑（首次会克隆 Default，之后秒起）
./cdp-chrome.sh up "$PORT"

# 1. 导航（用 navigate，不是 open——open 会另开标签连到空白页）
agent-browser --cdp "$PORT" navigate "$ENGINE_URL"

# 2. 等过 Cloudflare + SPA 渲染（必须等够 7-10 秒，否则误判被挡）
sleep 8

# 3. 登录/过墙检查：有输入框 = 可提问
HAS_BOX=$(agent-browser --cdp "$PORT" eval '!!document.querySelector("textarea,[contenteditable=\"true\"]")')
[ "$HAS_BOX" = "true" ] || { echo "blocked_or_needs_login"; }   # 记 status，继续下一引擎

# 4. 输入问题 + 提交（多数引擎是 contenteditable DIV，不是 textarea！）
agent-browser --cdp "$PORT" click '[contenteditable="true"]'
agent-browser --cdp "$PORT" type '[contenteditable="true"]' "$QUESTION"
agent-browser --cdp "$PORT" press Enter

# 5. 等待回答完成（轮询文本长度稳定）
for i in $(seq 1 12); do
  sleep 4
  LEN1=$(agent-browser --cdp "$PORT" eval 'document.body.innerText.length')
  sleep 3
  LEN2=$(agent-browser --cdp "$PORT" eval 'document.body.innerText.length')
  [ "$LEN1" = "$LEN2" ] && break    # 文本不再增长 = 回答生成完毕
done

# 6. 提取回答正文 + 外链 host（通用 JS，见 2.2）
RESULT=$(agent-browser --cdp "$PORT" eval "$EXTRACT_JS")

# 7. 记录（见 §3）
# 8. 下一问题：navigate 到引擎首页重置；整轮结束才 ./cdp-chrome.sh stop
```

> 实测产物（Perplexity 真打种子问题）：
> ```json
> {"question":"best free random number generator online",
>  "cited_domains":["random.org","calculator.net","calculatorsoup.com","pickerwheel.com"],
>  "site_cited":false}
> ```
> `calculatorsoup.com` / `pickerwheel.com` 是种子名单外的新竞品 → 竞品自动发现生效。

### 2.2 通用 citation 提取 JS（核心 · 形式追随功能）

不管 UI 怎么改版，**引用本质就是回答区里指向外部域名的链接**。所以用一段通用 JS 抓回答容器里所有外链 host，比追 CSS 类名稳得多：

```javascript
(() => {
  // 回答容器：各引擎不同，按档案传入 selector；兜底用 main/body
  const root = document.querySelector(ROOT_SELECTOR) || document.querySelector('main') || document.body;
  const text = root.innerText || '';
  const SELF = ['openai.com','chatgpt.com','claude.ai','anthropic.com','gemini.google.com','google.com','perplexity.ai'];
  const hosts = [...root.querySelectorAll('a[href^="http"]')]
    .map(a => { try { return new URL(a.href).hostname.replace(/^www\./,'').toLowerCase(); } catch { return null; } })
    .filter(Boolean)
    .filter(h => !SELF.some(s => h.endsWith(s)));        // 过滤引擎自身域名
  return JSON.stringify({
    text: text.slice(0, 6000),
    cited_domains: [...new Set(hosts)]
  });
})()
```
（执行时把 `ROOT_SELECTOR` 替换成对应引擎档案里的回答容器 selector。）

---

## 3. 抓取产物格式（写入 state/snapshots/）

每条「引擎 × 问题 × 轮次」写一行 JSONL，文件 `state/snapshots/citations-<date>.jsonl`：
```json
{
  "run_id": "2026-06-08-1",
  "ts": "2026-06-08T09:00:00Z",
  "engine": "perplexity",
  "question": "best free random number generator online",
  "qid": "best-free-random-number-generator-online",
  "site_cited": false,
  "cited_domains": ["random.org", "calculator.net"],
  "answer_excerpt": "<前 6000 字回答正文>",
  "status": "ok"
}
```
`status`: `ok` | `needs_login` | `blocked`（遇验证码）| `timeout` | `error`。

---

## 4. 降噪与重试

- **每问题每引擎跑 3 次取并集**：AI 回答非确定性，单次会漏。3 次的 `cited_domains` 取并集，`site_cited` 取「任一次为真」。
- **失败重试一次**：`status != ok` 时隔 30 秒重开重试一次，仍失败就如实记 `status`，不伪造数据。
- **随机延迟**：每次提问间隔 `sleep $((RANDOM % 10 + 5))` 秒，降低被反爬标记的概率。
- **某引擎整轮挂掉**：记录该引擎本轮 `status=blocked`，继续其余三引擎。报告里注明「本轮 X 引擎无数据」。

---

## 5. 喂回主流程

抓取完，把四引擎合并结果交给 WORKFLOW.md 环节①的竞品发现逻辑：
- 所有引擎的 `cited_domains` 汇总 → 走「竞品自动发现」（出现的工具站域名入 competitors.json）。
- 每条问题的四引擎 `site_cited` 综合判 verdict：
  - 任一引擎引用了你 → 该引擎 `YOU_WIN`
  - 都没引你、引了竞品 → `ABSENT`
  - 四引擎都没给具体工具（只引维基/论坛/泛站）→ `WHITE_SPACE`（白地，最高价值）
- **分引擎记录**，不要合并成总分——因为四引擎检索源不同，合并会掩盖结构（你可能在 Perplexity 强、在 ChatGPT 完全缺席）。

---

## 6. 四引擎档案（差异集中在这里）

> 每个引擎只有「对话页 URL」「输入框定位提示」「回答容器 selector」「citation 呈现」四项不同。
> **定位策略统一**：先 `agent-browser snapshot -i` 拿语义树，从里面找 role 匹配的元素 ref，**不要硬编码 CSS 类名**（各引擎 deploy 时类名会变）。
> **导航方式统一（实测重要）**：先 `open` 主页过完验证，再用 `type` 输入框打字 + `press Enter` 提问。**不要直接 `open` 带 query 的搜索 URL**——程序化 URL 跳转更容易触发新一轮 Cloudflare 质询（实测 Perplexity `/search?q=` 跳转必被拦）。

### 6.1 Perplexity（引用最结构化 · 但反爬最硬）
| 项 | 值 |
|----|-----|
| URL | `https://www.perplexity.ai` |
| 登录 | **必须用真实登录 profile**，匿名 + Chrome for Testing 必被 Cloudflare 拦（实测）。 |
| 输入框 | snapshot 找 `role=textbox` 或 placeholder 含 "Ask"。 |
| 回答容器 | `ROOT_SELECTOR = 'main'`（回答 + Sources 卡片都在 main 内） |
| citation 呈现 | 回答正文数字角标 + 顶部/侧栏 "Sources" 卡片列表，外链直接在 DOM。通用 JS 直接抓到。 |
| 备注 | **引用最好抓，但访问层 Cloudflare 反爬最硬**（见第 8 节）。引用结构虽好，先调通访问再说。 |

### 6.2 ChatGPT（反爬较硬 · 价值高）
| 项 | 值 |
|----|-----|
| URL | `https://chatgpt.com` |
| 登录 | 需登录态（免费账号即可）。匿名易触发挑战。 |
| 输入框 | snapshot 找 `contenteditable` 的 `role=textbox`（ProseMirror 编辑器）。 |
| 回答容器 | `ROOT_SELECTOR = 'main'`；逐条消息在 `[data-message-author-role="assistant"]`，取最后一条。 |
| citation 呈现 | 联网回答时内联 `url_citation` 角标 + 行内链接。需触发 web search（问题里可暗示"latest/2026/compare"促使联网）。 |
| 备注 | SSE 流式响应，等待要靠文本稳定判断（§2.1 第 5 步）。类名每次 deploy 变，务必走 snapshot 定位。 |

### 6.3 Gemini（引用要交互才出全）
| 项 | 值 |
|----|-----|
| URL | `https://gemini.google.com/app` |
| 登录 | 需 Google 账号登录态。 |
| 输入框 | snapshot 找 `role=textbox` / contenteditable（rich-textarea）。 |
| 回答容器 | `ROOT_SELECTOR = 'main'`；回答在 `model-response` 类组件内。 |
| citation 呈现 | **异步渲染，常要点开 "Show more" / sources 图标才出全引用**。提取前先尝试点击 sources 触发器：`agent-browser snapshot -i` 找 role=button 含 "source"/"related" 的，click 后再 eval。 |
| 备注 | 同一 query 几小时内结果会变（非确定性），3 次取并集尤其必要。 |

### 6.4 Claude（联网才有引用）
| 项 | 值 |
|----|-----|
| URL | `https://claude.ai/new` |
| 登录 | 必须登录，匿名不能问。 |
| 输入框 | snapshot 找 `contenteditable` 的 `role=textbox`（ProseMirror）。 |
| 回答容器 | `ROOT_SELECTOR = 'main'`；取最后一条 assistant 消息。 |
| citation 呈现 | **只有开启 web search 时才有引用**。Claude 默认可能不联网——问题里加"search the web for"或确保账号开了 web search 功能。无引用时 `cited_domains` 为空属正常，记 `site_cited` 仍可从正文 mention 判断。 |
| 备注 | 检索源是 Brave Search，引用域名与其余三家差异最大，必测。 |

---

## 7. 与定时调度的关系

agent-browser 走真实浏览器，**需要一个能弹出/常驻浏览器的环境**（有显示器的 Mac，或 headless 但 profile 已登录）。

- **交互式 Mac**：直接 crontab 跑，浏览器后台运行。
- **headless 服务器**：profile 登录态需先在有界面环境登录好再拷贝；Cloudflare 对 headless 更敏感，成功率下降，可加 `xvfb`。
- **登录态过期**：session 失效时本轮记 `needs_login`，报告提醒你手动重登一次 profile。

> 这是这套方案唯一的运维成本：**session 偶尔要手动续**。换来的是四引擎全覆盖 + 全免费 + 真实 UI 引用，没有 API 账单。

---

## 8. 反爬应对（2026-06 本机实测 · 已找到全通方法）

### 8.0 实测矩阵（最终）

**方法 A — `agent-browser --profile <name> open`（Chrome for Testing）→ 三个 Cloudflare 引擎全挂**

| 引擎 | 反爬后端 | 方法 A 结果 |
|------|---------|------|
| Gemini | Google 自家 | ✅ 通过 |
| Perplexity / ChatGPT / Claude | Cloudflare | ❌ Turnstile 拦死（Chrome for Testing 的 CDP 指纹被识别）|

**方法 B — 克隆 Default profile + 真实 Chrome 二进制 + 调试端口 + `--cdp`（`cdp-chrome.sh`）→ 四引擎全通** ✅

| 引擎 | 方法 B 结果 | 实证 |
|------|------|------|
| **Gemini** | ✅ | 加载出真实登录态（带历史对话）|
| **ChatGPT** | ✅ | 过墙 + 输入框可用 |
| **Claude** | ✅ | `loggedIn:true` + ProseMirror 输入框 |
| **Perplexity** | ✅ | 过 Turnstile，真打种子问题抓到 4 个竞品域名 |

### 8.1 为什么方法 B 能过（三个关键，缺一不可）

1. **真实 Chrome.app 二进制**（不是 agent-browser 自带的 Chrome for Testing）→ 指纹干净。
2. **手动起、不带 `--enable-automation`** → `navigator.webdriver` 不为 true，CDP 痕迹弱。
3. **克隆带真实 cookie + `cf_clearance` + 浏览历史** → Cloudflare 直接放行。

外加一个被 Chrome 安全策略逼出来的设计：**Chrome 149+ 禁止对【默认 user-data-dir】开 `--remote-debugging-port`**（实测：Default 目录端口死活不绑）。所以必须**克隆**到独立目录才能既有真实 cookie、又能开调试端口。`cdp-chrome.sh` 封装了全过程。

```bash
./cdp-chrome.sh up              # 克隆(首次) + 起调试 Chrome(9222)
agent-browser --cdp 9222 navigate https://www.perplexity.ai
# ...抓取（见 §2）...
./cdp-chrome.sh stop            # 整轮结束
```

### 8.2 运维成本（诚实底线）
- **`cf_clearance` / 登录态过期**：重跑 `./cdp-chrome.sh clone` 刷新克隆；或在调试窗口手动重登一次。Perplexity 偶发仍弹 Turnstile，窗口是真实可见的，手点一次即可。
- **降频**：每问题间隔 `sleep $((RANDOM%10+5))`，每轮 ≤10 问，避免频率检测。
- **分引擎容错**：某引擎本轮挂了记 `status=blocked` 继续其余三个，不整轮中止。

> **安全提醒**：`--remote-debugging-port` 在 localhost 暴露完整浏览器控制权；克隆目录含你的真实 cookie，勿提交、勿外传，跑完 `./cdp-chrome.sh stop`。
