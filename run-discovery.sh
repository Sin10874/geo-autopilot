#!/usr/bin/env bash
# run-discovery.sh — 对 config 种子问题批量跑引擎，落 JSONL 到 state/snapshots/
# 引擎列表从 config.yaml 的 engines 读（四引擎齐全）。某引擎本机不可达（如区域限制）
# 会记 blocked/no_input 并继续，不影响其余——分引擎容错。
# 可选环境变量 SKIP_ENGINES="gemini" 跳过指定引擎（本机临时跳过，不改 config）。
set -uo pipefail
cd "$(dirname "$0")"
DATE=$(date +%Y-%m-%d)
OUT="state/snapshots/citations-$DATE.jsonl"
SKIP_ENGINES="${SKIP_ENGINES:-}"
ENGINES=()
while IFS= read -r l; do [ -n "$l" ] && ENGINES+=("$l"); done < <(python3 - <<'PY'
import re
caps=False;es=[]
for line in open("config.yaml",encoding="utf-8"):
    if re.match(r'^engines:',line): caps=True; continue
    if caps:
        if re.match(r'^\S',line): break
        m=re.match(r'\s*-\s*(\w+)',line)
        if m: es.append(m.group(1))
print("\n".join(es) or "perplexity\nchatgpt\nclaude\ngemini")
PY
)

# 从 config.yaml 读种子问题（- 开头的行，在 seed_questions: 之后、下一个顶格 key 之前）
QS=()
while IFS= read -r l; do [ -n "$l" ] && QS+=("$l"); done < <(python3 - <<'PY'
import re
qs=[];cap=False
for line in open("config.yaml",encoding="utf-8"):
    if re.match(r'^seed_questions:',line): cap=True; continue
    if cap:
        if re.match(r'^\S',line): break          # 下一个顶格 key
        m=re.match(r'\s*-\s*(.+?)\s*$',line)
        if m: qs.append(m.group(1).strip().strip(chr(34)+chr(39)))
print("\n".join(qs))
PY
)

echo "种子问题 ${#QS[@]} 条，引擎：${ENGINES[*]}  跳过：${SKIP_ENGINES:-无}" >&2
: > "$OUT"
for q in "${QS[@]}"; do
  for e in "${ENGINES[@]}"; do
    case " $SKIP_ENGINES " in *" $e "*) echo ">>> [$e] 跳过（SKIP_ENGINES）" >&2; continue;; esac
    echo ">>> [$e] $q" >&2
    line=$(./capture.sh "$e" "$q")
    echo "$line" >> "$OUT"
    echo "    -> ${line:0:170}" >&2
    sleep $((RANDOM % 6 + 4))   # 降频
  done
done
echo "完成 → $OUT（$(wc -l < "$OUT") 行）" >&2
