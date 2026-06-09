#!/usr/bin/env bash
# =============================================================================
# cdp-chrome.sh — 起一个 agent-browser 能接管、且能过 Cloudflare 的真实 Chrome。
#
# 【为什么是这套】本机 2026-06 实测，四引擎抓取唯一跑通的组合：
#   克隆你的 Default profile（带真实登录 + cookie + cf_clearance）
#   → 真实 Chrome 二进制起 --remote-debugging-port（关键：Chrome 149 禁止对
#     【默认 user-data-dir】开调试端口，所以必须用克隆出的独立目录）
#   → agent-browser 用 --cdp <port> 连接这个手动起的 Chrome
#     （手动起、不带 --enable-automation → navigator.webdriver 不为 true，
#      比让 agent-browser 自己 launch Chrome-for-Testing 隐蔽得多，能过 Turnstile）
#
#   实测：ChatGPT / Claude / Perplexity（三个 Cloudflare 引擎）+ Gemini 全部通过，
#   Perplexity 真打种子问题抓到 4 个竞品域名。
#
# 用法：
#   ./cdp-chrome.sh clone           # ① 克隆 Default → ~/.geo-chrome-clone（排除缓存）
#   ./cdp-chrome.sh start [port]    # ② 在克隆上起调试 Chrome（默认 9222）
#   ./cdp-chrome.sh up    [port]    # = clone(若无) + start，一步到位
#   ./cdp-chrome.sh stop  [port]
#   ./cdp-chrome.sh status [port]
#
# 注意：
#   · 克隆是【一次性】的；之后每轮直接 start 复用克隆里的持久登录态。
#   · 登录态过期 / cf_clearance 失效时，重新 ./cdp-chrome.sh clone 刷新，
#     或在调试窗口里手动重登一次。
#   · 与你日常 Chrome【并存】，互不干扰（不同 user-data-dir），无需退出日常 Chrome。
#   · 克隆前最好关掉日常 Chrome 几秒，确保 cookie SQLite 不被锁（脚本会检查）。
# =============================================================================
set -euo pipefail

PORT="${2:-9222}"
SRC_PROFILE="Default"                       # 要克隆的真实 profile（须已登录四引擎）
CLONE="$HOME/.geo-chrome-clone"

# ── 平台探测（mac 已验证；linux/windows 路径已写，windows 需 Git Bash + 实测）──────
detect_platform() {
  case "$(uname -s 2>/dev/null)" in
    Darwin) PLATFORM="mac" ;;
    Linux)  PLATFORM="linux" ;;
    MINGW*|MSYS*|CYGWIN*) PLATFORM="win" ;;   # Git Bash / MSYS2 on Windows
    *)      PLATFORM="unknown" ;;
  esac
}
detect_platform

case "$PLATFORM" in
  mac)
    CHROME_BIN="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    SRC="$HOME/Library/Application Support/Google/Chrome" ;;
  linux)
    CHROME_BIN="$(command -v google-chrome || command -v google-chrome-stable || command -v chromium || echo google-chrome)"
    SRC="$HOME/.config/google-chrome" ;;
  win)
    # Git Bash 把 C:\ 映射成 /c/；用户 LOCALAPPDATA 经 cygpath 转
    for c in "/c/Program Files/Google/Chrome/Application/chrome.exe" \
             "/c/Program Files (x86)/Google/Chrome/Application/chrome.exe"; do
      [ -f "$c" ] && CHROME_BIN="$c" && break
    done
    : "${CHROME_BIN:=/c/Program Files/Google/Chrome/Application/chrome.exe}"
    SRC="${LOCALAPPDATA:+$(cygpath "$LOCALAPPDATA" 2>/dev/null)}/Google/Chrome/User Data"
    [ -d "$SRC" ] || SRC="$HOME/AppData/Local/Google/Chrome/User Data" ;;
  *)
    echo "❌ 不支持的平台 $(uname -s)。本工具支持 macOS / Linux / Windows(Git Bash)。" >&2
    exit 1 ;;
esac

port_alive() { curl -s "http://127.0.0.1:${PORT}/json/version" >/dev/null 2>&1; }

# 跨平台：检测某 Chrome 是否在跑
chrome_running() {
  case "$PLATFORM" in
    win) tasklist 2>/dev/null | grep -qi "chrome.exe" ;;
    *)   pgrep -f "$CHROME_BIN" >/dev/null 2>&1 ;;
  esac
}
# 跨平台：关掉用了克隆目录的 Chrome 实例
kill_clone_chrome() {
  case "$PLATFORM" in
    win) taskkill //FI "WINDOWTITLE eq *geo-chrome-clone*" //IM chrome.exe //F >/dev/null 2>&1 \
         || echo "  Windows 下请手动关掉调试 Chrome 窗口（或用任务管理器结束对应 chrome.exe）" ;;
    *)   pkill -f -- "--user-data-dir=$CLONE" 2>/dev/null || echo "  （没找到运行中的克隆实例）" ;;
  esac
}
# 跨平台：复制 profile 排除缓存（rsync 优先，无则回退 cp + 手动删缓存）
copy_profile() {  # $1=src dir  $2=dst dir
  if command -v rsync >/dev/null 2>&1; then
    rsync -a \
      --exclude 'Cache/' --exclude 'Code Cache/' --exclude 'GPUCache/' \
      --exclude 'DawnGraphiteCache/' --exclude 'DawnWebGPUCache/' \
      --exclude 'Service Worker/CacheStorage/' --exclude 'Service Worker/ScriptCache/' \
      --exclude 'GrShaderCache/' --exclude 'ShaderCache/' --exclude 'component_crx_cache/' \
      --exclude 'extensions_crx_cache/' --exclude 'Application Cache/' \
      "$1/" "$2/"
  else
    # 回退：整目录拷贝后删大缓存目录（Git Bash 无 rsync 时走这条）
    mkdir -p "$2"; cp -a "$1/." "$2/" 2>/dev/null || cp -r "$1/." "$2/"
    for d in Cache "Code Cache" GPUCache DawnGraphiteCache DawnWebGPUCache \
             GrShaderCache ShaderCache component_crx_cache extensions_crx_cache; do
      rm -rf "$2/$d"
    done
    rm -rf "$2/Service Worker/CacheStorage" "$2/Service Worker/ScriptCache"
  fi
}

do_clone() {
  echo "📋 [$PLATFORM] 克隆 ${SRC_PROFILE} profile → ${CLONE}（排除缓存）…"
  if [ ! -d "$SRC/$SRC_PROFILE" ]; then
    echo "❌ 找不到 Chrome profile：$SRC/$SRC_PROFILE" >&2
    echo "   确认已装 Google Chrome 并至少打开过一次（生成 Default profile）。" >&2
    exit 1
  fi
  # cookie SQLite 在源 Chrome 运行时可能被锁；提醒但不强退（克隆 Cookies 副本通常仍可读）
  if chrome_running; then
    echo "   ⚠️  检测到 Chrome 在运行。建议先退出日常 Chrome 几秒再克隆，确保 cookie 完整。"
  fi
  rm -rf "$CLONE"; mkdir -p "$CLONE/Default"
  cp "$SRC/Local State" "$CLONE/Local State"   # 含 cookie 解密密钥，必拷
  copy_profile "$SRC/$SRC_PROFILE" "$CLONE/Default"
  echo "   ✓ 克隆完成（$(du -sh "$CLONE" 2>/dev/null | cut -f1 || echo '?')）"
}

do_start() {
  if port_alive; then
    echo "✓ 调试 Chrome 已在 ${PORT} 运行。"
    return 0
  fi
  [ -d "$CLONE/Default" ] || { echo "❌ 还没克隆。先跑 ./cdp-chrome.sh clone" >&2; exit 1; }
  echo "🚀 在克隆 profile 上起调试 Chrome（port=${PORT}）…"
  "$CHROME_BIN" \
    --remote-debugging-port="$PORT" \
    --user-data-dir="$CLONE" \
    --no-first-run --no-default-browser-check \
    >/dev/null 2>&1 &
  for i in $(seq 1 40); do
    sleep 0.5
    port_alive && { echo "✓ 调试端口就绪：http://127.0.0.1:${PORT}"; \
      echo "   下一步：agent-browser --cdp ${PORT} navigate <engine_url>"; return 0; }
  done
  echo "❌ 端口 ${PORT} 未就绪。确认 ${CHROME_BIN} 存在、克隆目录可写。" >&2
  exit 1
}

case "${1:-}" in
  clone) do_clone ;;
  start) do_start ;;
  up)    [ -d "$CLONE/Default" ] || do_clone; do_start ;;
  stop)
    echo "⏹  关闭调试 Chrome（port=${PORT}）…"
    kill_clone_chrome
    echo "done"
    ;;
  status)
    if port_alive; then echo "✓ 调试 Chrome 在 ${PORT} 运行"; else echo "✗ ${PORT} 无调试 Chrome"; fi
    [ -d "$CLONE/Default" ] && echo "✓ 克隆存在：$CLONE" || echo "✗ 尚未克隆（./cdp-chrome.sh clone）"
    ;;
  *)
    grep '^#' "$0" | sed 's/^# \{0,1\}//' | head -30
    exit 1
    ;;
esac
