#!/usr/bin/env bash
# setup.sh — 首跑前环境自检。告诉学员缺什么、下一步做什么。不改任何东西，只检查。
set -uo pipefail
cd "$(dirname "$0")"
OK="✅"; NO="❌"; WARN="⚠️ "
fail=0

echo "═══ GEO Autopilot 环境自检 ═══"

# 平台
case "$(uname -s 2>/dev/null)" in
  Darwin) PLAT="macOS";      echo "$OK 平台：macOS（已充分验证）";;
  Linux)  PLAT="Linux";      echo "$WARN 平台：Linux（脚本兼容，未充分实测）";;
  MINGW*|MSYS*|CYGWIN*) PLAT="Windows"; echo "$WARN 平台：Windows/Git Bash（脚本已适配，建议参照 RUNBOOK §Windows 实测）";;
  *) PLAT="?"; echo "$NO 平台未知：$(uname -s)";;
esac

chk() { # $1=cmd $2=名称 $3=装法
  if command -v "$1" >/dev/null 2>&1; then echo "$OK $2：$(command -v "$1")"
  else echo "$NO $2 缺失 → $3"; fail=1; fi
}
chk node "Node.js" "https://nodejs.org"
chk python3 "Python 3" "https://python.org"
chk curl "curl" "系统自带，缺则装"
chk agent-browser "agent-browser" "npm install -g agent-browser && agent-browser install"

# Chrome
case "$PLAT" in
  macOS) [ -d "/Applications/Google Chrome.app" ] && echo "$OK Google Chrome 已装" || { echo "$NO Google Chrome 未装 → https://google.com/chrome"; fail=1; }
         [ -d "$HOME/Library/Application Support/Google/Chrome/Default" ] && echo "$OK Chrome Default profile 存在" || echo "$WARN 没找到 Chrome Default profile（先打开一次 Chrome 并登录四引擎）";;
  Linux) [ -d "$HOME/.config/google-chrome/Default" ] && echo "$OK Chrome profile 存在" || echo "$WARN 没找到 Chrome profile（装 google-chrome 并打开一次）";;
  Windows) echo "$WARN Windows：确认装了 Google Chrome 且打开登录过四引擎";;
esac

# config
if [ -f config.yaml ]; then
  SU=$(python3 geocfg.py site_url 2>/dev/null || echo "")
  case "$SU" in
    *YOUR-SITE*|"") echo "$WARN config.yaml 存在但 site_url 还是占位符 → 填你的站";;
    *) echo "$OK config.yaml 已填：$SU";;
  esac
else
  echo "$WARN 没有 config.yaml → cp config.example.yaml config.yaml 并填写"
fi

# 浏览器克隆
[ -d "$HOME/.geo-chrome-clone/Default" ] && echo "$OK 浏览器克隆已就绪" || echo "$WARN 还没克隆浏览器 → ./cdp-chrome.sh clone（首跑前做一次）"

echo "───────────────────────────────"
if [ $fail -eq 0 ]; then
  echo "$OK 核心依赖齐全。下一步："
  echo "   1) 填 config.yaml（若还没）"
  echo "   2) ./cdp-chrome.sh up   # 起浏览器，首次遇 Cloudflare 手点一次"
  echo "   3) ./run.sh             # 或读 RUNBOOK.md 让 agent 自主跑"
else
  echo "$NO 有缺失项（上面 ❌），装好再跑。"
fi
