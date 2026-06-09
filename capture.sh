#!/usr/bin/env bash
# capture.sh <engine> <question>  → 抓一个引擎一个问题，输出一行 JSON 到 stdout
# 依赖：cdp-chrome.sh 已 up（调试 Chrome 在 9222）
set -uo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.npm-global/bin:$PATH"
PORT=9222
ENGINE="$1"; Q="$2"
SITE_TOKEN="$(python3 geocfg.py site_token)"   # 从 config 读站名 token，判 site_cited
AB() { agent-browser --cdp "$PORT" "$@" 2>/dev/null; }

case "$ENGINE" in
  perplexity) URL="https://www.perplexity.ai" ;;
  chatgpt)    URL="https://chatgpt.com" ;;
  claude)     URL="https://claude.ai/new" ;;
  gemini)     URL="https://gemini.google.com/app" ;;
  *) echo "{\"engine\":\"$ENGINE\",\"status\":\"error\",\"err\":\"unknown engine\"}"; exit 0 ;;
esac

# ChatGPT/Claude 默认未必联网；问题里暗示联网，逼出引用
ASK="$Q"
case "$ENGINE" in
  chatgpt|claude) ASK="search the web: $Q (list the specific tool websites)" ;;
esac

AB navigate "$URL" >/dev/null
sleep 8

# 过墙/输入框检查
HAS=$(AB eval '!!document.querySelector("textarea,[contenteditable=\"true\"]")')
if [ "$HAS" != "true" ]; then
  # 多等一轮再判（Cloudflare/SPA 慢）
  sleep 6
  HAS=$(AB eval '!!document.querySelector("textarea,[contenteditable=\"true\"]")')
fi
if [ "$HAS" != "true" ]; then
  WALL=$(AB eval 'document.body.innerText.includes("安全验证")||document.title.includes("稍候")||document.body.innerText.includes("Verifying")||document.body.innerText.includes("Just a moment")?"blocked":"no_input"')
  python3 - "$ENGINE" "$Q" "$WALL" <<'PY'
import json,sys
e,q,w=sys.argv[1],sys.argv[2],sys.argv[3].strip().strip('"')
print(json.dumps({"engine":e,"question":q,"status":w or "no_input","cited_domains":[],"site_cited":False},ensure_ascii=False))
PY
  exit 0
fi

# 输入（contenteditable 优先，回退 textarea）
if [ "$(AB eval '!!document.querySelector("[contenteditable=\"true\"]")')" = "true" ]; then
  AB click '[contenteditable="true"]' >/dev/null
  AB type '[contenteditable="true"]' "$ASK" >/dev/null
else
  AB click 'textarea' >/dev/null
  AB type 'textarea' "$ASK" >/dev/null
fi
sleep 1
AB press Enter >/dev/null

# 等回答稳定
PREV=0
for i in $(seq 1 18); do
  sleep 4
  L=$(AB eval 'document.body.innerText.length'); L=${L:-0}
  if [ "$L" = "$PREV" ] && [ "$L" -gt 1500 ] 2>/dev/null; then break; fi
  PREV=$L
done
sleep 2

# 提取域名 + 正文（site_cited 看是否提到目标站，token 从 config 注入）
RESULT=$(AB eval '(() => {
  const TOKEN = "'"$SITE_TOKEN"'";
  const root = document.querySelector("main") || document.body;
  const SELF = ["openai.com","chatgpt.com","oaiusercontent.com","claude.ai","anthropic.com","gemini.google.com","google.com","gstatic.com","googleusercontent.com","perplexity.ai","bing.com"];
  const hosts = [...root.querySelectorAll("a[href^=\"http\"]")]
    .map(a => { try { return new URL(a.href).hostname.replace(/^www\./,"").toLowerCase(); } catch { return null; } })
    .filter(Boolean).filter(h => !SELF.some(s => h.endsWith(s)));
  const text = (root.innerText||"");
  return JSON.stringify({
    cited_domains: [...new Set(hosts)],
    site_cited: (TOKEN && new RegExp(TOKEN,"i").test(text)) || hosts.some(h=>TOKEN && h.includes(TOKEN)),
    excerpt: text.replace(/\s+/g," ").slice(0,240)
  });
})()')

# 组装一行 JSON
python3 - "$ENGINE" "$Q" "$RESULT" <<'PY'
import json,sys
engine,q,raw=sys.argv[1],sys.argv[2],sys.argv[3]
r={"cited_domains":[],"site_cited":False,"excerpt":""}
try:
    v=json.loads(raw)
    if isinstance(v,str): v=json.loads(v)   # agent-browser 把返回值再包了一层引号
    if isinstance(v,dict): r=v
except Exception:
    pass
print(json.dumps({
  "engine":engine,"question":q,"status":"ok",
  "cited_domains":r.get("cited_domains",[]),
  "site_cited":bool(r.get("site_cited",False)),
  "excerpt":r.get("excerpt","")
},ensure_ascii=False))
PY
