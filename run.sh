#!/usr/bin/env bash
# =============================================================================
# GEO Autopilot · run.sh
# 引擎无关调度薄层 — 唯一知道引擎差异的地方
# =============================================================================
# 用法：
#   ./run.sh [--produce] [/abs/path/to/site-workdir]
#
#   --produce    启用生产环节（写草稿）。不加则只跑发现/拆解/诊断，生产跳过。
#   workdir      目标站的工作目录（可选，默认当前目录）。
#                该目录下需有 config.yaml 或本脚本会提示。
#
# 引擎选择（环境变量 ENGINE，默认 claude）：
#   ENGINE=claude    ./run.sh --produce /abs/your-site
#   ENGINE=codex     ./run.sh /abs/your-site
#   ENGINE=hermes    ./run.sh --produce
#   ENGINE=openclaw  ./run.sh
#
# 最小化首跑（读取当前目录 config.yaml，不开生产）：
#   ./run.sh
# =============================================================================
set -euo pipefail

# ── 参数解析 ─────────────────────────────────────────────────────────────────
# 用法：./run.sh [--produce] [项目名 | 项目路径]
#   不给项目 → 若已有 config.yaml 用之；否则当前目录是站项目就直接开干，再否则问名字去找。
PRODUCE=false
PROJECT=""                              # 目标站项目（名字或路径），用于自动推导 site_url
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

for arg in "$@"; do
  case "$arg" in
    --produce) PRODUCE=true ;;
    --help|-h)
      grep '^#' "$0" | head -30 | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) PROJECT="$arg" ;;                # 路径或项目名，统一交给 resolve_project
  esac
done

ENGINE="${ENGINE:-claude}"
# autopilot 自身的工作目录（state/drafts/config 都在这里，不污染站项目仓库）
cd "$SELF_DIR"

# ── 工具：从一个站项目目录推导 site_url + 名称 ───────────────────────────────
# GEO 抓的是线上站，URL 不能省——但能从项目代码里 grep 出来，不必手填。
derive_site_url() {  # $1 = project dir
  local dir="$1"
  local token; token="$(basename "$dir" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
  # 候选域名（带计数），过滤掉依赖库 / 平台 / 标准组织等噪声
  local cands
  cands="$(grep -rhoiE 'https?://[a-z0-9.-]+\.[a-z]{2,}' "$dir" \
      --include='*.mjs' --include='*.js' --include='*.ts' --include='*.tsx' \
      --include='*.json' --include='*.md' --include='*.xml' --include='*.txt' 2>/dev/null \
    | grep -viE 'localhost|127\.0\.0\.1|example\.(com|org)|vercel\.app|github|googleapis|gstatic|schema\.org|w3\.org|lucide|tailwind|nextjs|npmjs|reactjs|fonts\.g|sentry|cloudflare|jsdelivr|unpkg' \
    | sort | uniq -c | sort -rn)"
  # 1) 优先：host 里含项目名 token 的（最可能是自有域名）
  local own=""
  while read -r h; do
    [ -z "$h" ] && continue
    local n; n="$(printf '%s' "$h" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
    case "$n" in *"$token"*) own="$h"; break;; esac
  done <<< "$(echo "$cands" | awk '{print $2}')"
  if [ -n "$own" ]; then echo "$own"; return 0; fi
  # 2) 退回：高信号文件里的 metadataBase / og:url / sitemap loc / canonical
  local hi
  hi="$(grep -rhoiE 'https?://[a-z0-9.-]+\.[a-z]{2,}' "$dir" \
        --include='layout.tsx' --include='layout.ts' --include='sitemap*' \
        --include='robots*' --include='manifest*' --include='llms*.txt' 2>/dev/null \
      | grep -viE 'localhost|example\.|schema\.org|w3\.org|googleapis' \
      | sort | uniq -c | sort -rn | head -1 | awk '{print $2}')"
  [ -n "$hi" ] && { echo "$hi"; return 0; }
  # 3) 最后：频率最高的非噪声域名
  echo "$cands" | head -1 | awk '{print $2}'
}

# ── 解析目标项目（仅当还没有 config.yaml 时需要）─────────────────────────────
resolve_project() {  # echo 出项目目录，失败 return 1
  local p="$PROJECT"
  # 1) 给了路径
  if [ -n "$p" ] && [ -d "$p" ]; then echo "$(cd "$p" && pwd)"; return 0; fi
  # 2) 给了名字 → 在 $HOME 下找同名项目目录（排除 node_modules / 隐藏目录）
  if [ -n "$p" ]; then
    local hit
    hit="$(find "$HOME" -maxdepth 4 -type d -iname "$p" 2>/dev/null \
            | grep -viE 'node_modules|/\.' | head -1)"
    [ -n "$hit" ] && { echo "$hit"; return 0; }
    echo "❌ 没找到名为「$p」的项目目录。" >&2; return 1
  fi
  # 3) 没给 → 当前 shell 的来源目录是不是站项目？（package.json + next/react）
  local cwd="$OLDPWD"
  if [ -f "$cwd/package.json" ] && grep -qiE '"(next|react|astro|vite|nuxt)"' "$cwd/package.json" 2>/dev/null; then
    echo "$cwd"; return 0
  fi
  return 2
}

# ── 检查 / 自举 config.yaml ──────────────────────────────────────────────────
if [ ! -f "config.yaml" ]; then
  PROJ_DIR="$(resolve_project)"; RC=$?
  if [ $RC -ne 0 ]; then
    echo ""
    if [ $RC -eq 2 ]; then
      echo "⚠️  没有 config.yaml，也没指定目标站项目。"
      echo "   告诉我你的站项目叫什么（或它的路径），我自动推导 site_url 并生成配置："
      echo "     ./run.sh your-project          # 按名字找"
      echo "     ./run.sh /path/to/your-site      # 按路径"
      echo "   或在站项目目录里直接跑：cd /path/to/site && $SELF_DIR/run.sh"
    fi
    exit 1
  fi
  SITE_URL="$(derive_site_url "$PROJ_DIR")"
  SITE_NAME="$(basename "$PROJ_DIR")"
  if [ -z "$SITE_URL" ]; then
    echo "⚠️  在 $PROJ_DIR 没 grep 到线上域名，请手动填 config.yaml 的 site_url。" >&2
    SITE_URL="https://CHANGEME"
  fi
  echo ""
  echo "🔍 自动识别目标站："
  echo "   项目目录：$PROJ_DIR"
  echo "   推导 URL：$SITE_URL"
  cp "$SELF_DIR/config.example.yaml" config.yaml
  # 注入推导出的值（跨平台：用 python 改写，避开 BSD/GNU sed -i 差异）
  SITE_URL="$SITE_URL" SITE_NAME="$SITE_NAME" python3 - <<'PY'
import os,re
t=open("config.yaml",encoding="utf-8").read()
t=re.sub(r'^site_url:.*$',  'site_url: '+os.environ["SITE_URL"],  t, count=1, flags=re.M)
t=re.sub(r'^site_name:.*$', 'site_name: '+os.environ["SITE_NAME"], t, count=1, flags=re.M)
open("config.yaml","w",encoding="utf-8").write(t)
PY
  # 追加 project_dir（若模板没有该字段则补上）
  grep -q '^project_dir:' config.yaml || printf 'project_dir: %s\n' "$PROJ_DIR" >> config.yaml
  echo "   已写入 config.yaml（site_url / site_name / project_dir 自动填）。"
  echo "   ⚠️  请抽 30 秒检查 category 和 seed_questions 是否贴合你的站，再继续。"
  echo ""
fi

# ── 检查 agent-browser（四引擎监测依赖）──────────────────────────────────────
if ! command -v agent-browser >/dev/null 2>&1; then
  echo ""
  echo "⚠️  未检测到 agent-browser（四引擎监测依赖它抓真实 UI）。"
  echo "   安装："
  echo "     npm install -g agent-browser && agent-browser install"
  echo "   然后按 engines.md 第 1 节：把 config.yaml 的 browser_profile 指向一个"
  echo "   已登录四引擎的【真实 Chrome profile】（如 Default），无需新建 profile。"
  echo ""
  printf "  没有 agent-browser 仍要继续吗？发现环节会缺少引擎抓取数据 [y/N] "
  read -r CONT </dev/tty 2>/dev/null || CONT="n"
  [[ "$CONT" =~ ^[Yy]$ ]] || exit 1
fi

# ── 显示当前运行参数 ──────────────────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════════════════"
echo "  GEO Autopilot"
echo "  执行引擎：$ENGINE"
echo "  监测引擎：ChatGPT / Claude / Gemini / Perplexity（agent-browser UI 抓取）"
echo "  目标站：$(grep -E '^site_url:' config.yaml | sed -E 's/^site_url:[[:space:]]*//; s/[[:space:]]*#.*$//')"
echo "  生产环节：$([ "$PRODUCE" = true ] && echo '✅ 启用（将写 drafts/）' || echo '⏭  跳过（只分析，不写草稿）')"
echo "═══════════════════════════════════════════════════════"
echo ""

# ── 生产确认（若 --produce 已传则无需再问）──────────────────────────────────
if [ "$PRODUCE" = false ]; then
  echo "  本次运行将执行：发现 → 拆解 → 诊断 → 综合"
  echo "  跳过：生产（草稿写入）"
  echo ""
  printf "  要启用生产环节吗？将在 drafts/ 写入草稿文件 [y/N] "
  read -r CONFIRM_PRODUCE </dev/tty 2>/dev/null || CONFIRM_PRODUCE="n"
  if [[ "$CONFIRM_PRODUCE" =~ ^[Yy]$ ]]; then
    PRODUCE=true
    echo "  ✅ 生产已启用"
  else
    echo "  ⏭  生产跳过"
  fi
  echo ""
fi

# ── 构建注入给 agent 的 prompt ───────────────────────────────────────────────
PRODUCE_FLAG="$( [ "$PRODUCE" = true ] && echo "PRODUCE_ENABLED=true" || echo "PRODUCE_ENABLED=false" )"

PROMPT="Read WORKFLOW.md in this directory and execute the complete GEO autopilot pipeline.
For the discovery stage (Section 2), read engines.md and query all four engines
(ChatGPT / Claude / Gemini / Perplexity) via agent-browser. CRITICAL — the ONLY
method that passes Cloudflare (verified 2026-06): use the cloned-profile + real
Chrome + debug-port + --cdp flow, NOT 'agent-browser --profile <name> open'.
  1. ./cdp-chrome.sh up                       # clone Default + launch debug Chrome:9222
  2. agent-browser --cdp 9222 navigate <url>  # navigate, NOT open (open lands on blank tab)
  3. sleep 8 (wait for Cloudflare + SPA render), then check for textarea/contenteditable
  4. type into '[contenteditable="true"]' (most engines use a DIV, not textarea), press Enter
  5. extract cited domains via the JS in engines.md §2.2 (also with --cdp 9222)
  ./cdp-chrome.sh stop when the round ends.
See engines.md §8 for why this is the only working method.

Context injected by run.sh:
- ENGINE: $ENGINE
- $PRODUCE_FLAG
- WORKDIR: $SELF_DIR
- DATE: $(date +%Y-%m-%d)

Start from Section 1 (read config and state). Execute all sections in order.
If PRODUCE_ENABLED=false, skip Section 6 (production) and note it in the report.
Write all outputs to the paths specified in WORKFLOW.md.
If an engine is blocked/not-logged-in, record its status and continue the other three.
Never push, deploy, or merge. Never modify files outside this directory.
Report errors inline rather than stopping."

# ── 调试 Chrome 前置（四引擎抓取唯一可行路，见 engines.md §8）────────────────
if command -v agent-browser >/dev/null 2>&1 && [ -x "$SELF_DIR/cdp-chrome.sh" ]; then
  echo "  🌐 四引擎抓取用：克隆 Default profile + 真实 Chrome + 调试端口(9222) + --cdp"
  echo "     首跑建议先手动跑一次确认四引擎都过墙："
  echo "       ./cdp-chrome.sh up && agent-browser --cdp 9222 navigate https://www.perplexity.ai"
  echo "     · 与日常 Chrome 并存，无需退出日常 Chrome"
  echo "     · cf_clearance/登录过期 → ./cdp-chrome.sh clone 刷新，或调试窗口手动重登一次"
  echo ""
fi

echo "  启动 agent（引擎：${ENGINE}）..."
echo ""

# ── 引擎适配层 ───────────────────────────────────────────────────────────────
case "$ENGINE" in

  claude)
    # Claude Code headless 模式
    # 文档：https://docs.anthropic.com/en/docs/claude-code/cli-reference
    # 注意：-p 不支持 /skill；不加 --bare 才自动读 CLAUDE.md
    # auth：默认 OAuth；CI 用 ANTHROPIC_API_KEY 环境变量
    claude -p "$PROMPT" \
      --allowedTools "Read,Write,Edit,Bash,WebFetch" \
      --output-format json 2>&1 | tee geo-run-"$(date +%Y%m%d-%H%M)".log
    ;;

  codex)
    # OpenAI Codex CLI
    # 文档：https://github.com/openai/codex
    # 默认 read-only 沙箱；--sandbox workspace-write 放行文件写入
    # auth：OPENAI_API_KEY 环境变量
    # --no-git 用于非 git 目录（若当前目录不是 git repo 时追加）
    codex exec \
      --sandbox workspace-write \
      "$PROMPT" 2>&1 | tee geo-run-"$(date +%Y%m%d-%H%M)".log
    ;;

  hermes)
    # Hermes（需 Gateway 常驻，或用 --local 绕开）
    # chat -q = 单次非交互；-Q = 静默只出结果
    # --accept-hooks = 防无 TTY 卡在 shell hook 批准
    # 注：若 Gateway 未起，先运行：hermes gateway start
    hermes chat \
      -q "$PROMPT" \
      --accept-hooks \
      -Q 2>&1 | tee geo-run-"$(date +%Y%m%d-%H%M)".log
    ;;

  openclaw)
    # OpenClaw（--local 绕 Gateway 走嵌入式引擎）
    # --tools 放行所需能力；auth 来自 shell 的 provider API key
    # 注：--local 是否读 cwd AGENTS.md 需首跑验证
    openclaw agent \
      --local \
      -m "$PROMPT" \
      --tools "exec,read,write,web" 2>&1 | tee geo-run-"$(date +%Y%m%d-%H%M)".log
    ;;

  *)
    echo "❌ 未知引擎: $ENGINE" >&2
    echo "   支持：claude | codex | hermes | openclaw" >&2
    exit 2
    ;;

esac

# ── 完成提示 ─────────────────────────────────────────────────────────────────
EXIT_CODE=$?
echo ""
if [ $EXIT_CODE -eq 0 ]; then
  echo "✅ 运行完成。产物："
  echo "   drafts/           — 待审草稿（若生产已启用）"
  echo "   geo-report-*.json — 本轮报告"
  echo "   state/            — 账本更新（竞品 / 已跑问题 / 候选队列）"
  echo ""
  echo "下一步："
  if [ "$PRODUCE" = true ]; then
    echo "   1. 审阅 drafts/ 里的草稿"
    echo "   2. 人工决定哪些改动真正上线"
    echo "   3. 14 天后再跑一次监测新变化"
  else
    echo "   1. 查看 geo-report-*.json 看分析结果"
    echo "   2. 准备好后用 --produce 再跑，生成草稿"
  fi
else
  echo "⚠️  运行出错（exit $EXIT_CODE）。查看 geo-run-*.log 定位问题。"
fi
echo ""
