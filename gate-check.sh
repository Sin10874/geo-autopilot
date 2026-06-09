#!/usr/bin/env bash
# gate-check.sh <draft.md> — 对草稿里的【提议内容块】跑 validation-rubric 的机器可检项，
# 输出 Gate 通过情况 + Score 分 + 扣分原因。给生产环节当「自评分闸」，不达标就重写。
# 草稿须含一个 ```html ... ``` 或 ```markdown ... ``` 的【可直接上线内容块】供检测。
set -uo pipefail
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
F="${1:?用法: ./gate-check.sh <draft.md>}"
[ -f "$F" ] || { echo "找不到 $F"; exit 1; }
export GEO_DIR="$SELF_DIR"   # 让内联 python 能 import geocfg + 找到 config.yaml

# 抽出草稿里第一个 html/markdown 代码块作为「待上线内容」
BLOCK=$(python3 - "$F" <<'PY'
import sys,re
t=open(sys.argv[1],encoding="utf-8").read()
m=re.search(r'```(?:html|markdown|md)\n(.*?)```',t,re.S)
print(m.group(1) if m else "")
PY
)
if [ -z "$BLOCK" ]; then echo "⚠️  草稿里没有 \`\`\`html/markdown 内容块，无法机检 S 维（仅评 off-page 类草稿可跳过）"; fi

python3 - "$F" <<'PY'
import sys,re,os
sys.path.insert(0, os.environ.get("GEO_DIR","."))
try:
    import geocfg
    CAT_KW=geocfg.category_keywords()
    DOMAIN_TERMS=[t for t in geocfg.domain_terms() if t]
except Exception:
    CAT_KW=["tool"]; DOMAIN_TERMS=[]
raw=open(sys.argv[1],encoding="utf-8").read()
m=re.search(r'```(?:html|markdown|md)\n(.*?)```',raw,re.S)
block=m.group(1) if m else ""
text=re.sub(r'<[^>]+>',' ',block); text=re.sub(r'\s+',' ',text).strip()
words=text.split()

gates={}
# G3 答案前置：前50词含品类关键词（从 config.category 派生，不写死品类）
first50=" ".join(words[:50]).lower()
gates["G3 答案前置"]=any(kw in first50 for kw in CAT_KW) and len(words)>=20
# G4 无营销腔
mkt=re.findall(r'#1|free forever|best ever|amazing|🎉|🚀|💯|the best \w+ ever|world.?s best',block,re.I)
gates["G4 无营销腔"]=len(mkt)==0

scores={}
# S1 自包含块：含数字的完整句数
selfc=len(re.findall(r'[A-Z][^.<>]*\d[^.<>]*[.!?]',block))
scores["S1 自包含块(w3)"]=(3 if selfc>=5 else 2 if selfc>=3 else 1 if selfc>=1 else 0, f"{selfc}个含数字自包含句", 2)
# S2 信息增益：通用来源/机制标记 + config 的 domain_terms（品类专属词，不写死）
ig_core=r'according to|source:|<cite|\.(gov|edu|org)/|\balgorithm\b|\bmethod\b|\bbecause\b|\buses?\b|\bmechanism\b'
dt=("|"+"|".join(re.escape(t) for t in DOMAIN_TERMS)) if DOMAIN_TERMS else ""
ig=len(re.findall(ig_core+dt,block,re.I))
scores["S2 信息增益(w3)"]=(3 if ig>=4 else 2 if ig>=2 else 1 if ig>=1 else 0, f"{ig}个机制/来源标记", 2)
# S3 schema：JSON-LD 块 + 类型
types=re.findall(r'"@type"\s*:\s*"([^"]+)"',block)
good={"WebApplication","SoftwareApplication","HowTo","FAQPage","Article","Product"}
scores["S3 Schema(w2)"]=(3 if set(types)&good and len(set(types))>=2 else 2 if types else 0, f"类型{sorted(set(types)) or '无'}", 2)
# S4 内链
links=len(set(re.findall(r'href="/[^"]*"',block)))
scores["S4 内链(w2)"]=(3 if links>=5 else 2 if links>=3 else 1 if links>=1 else 0, f"{links}条站内链", 2)
# S6 引用诱饵：通用可摘录模式（对比句/百分比/倍数/概率/精确界限/数量事实），不写死品类名词
bait=len(re.findall(r'(The best [^.]*are|unlike \w|\d+\s*%|\d+x |\d-in-\d|1-in-\d|equal probability|at most \d|differ by at most|n!\s|\d{2,}\s*(users|times|options|items|results|records|entries|seconds))',block,re.I))
scores["S6 引用诱饵(w3)"]=(3 if bait>=4 else 2 if bait>=2 else 1 if bait>=1 else 0, f"{bait}处可摘录诱饵", 2)

print("="*56)
print(f"草稿: {sys.argv[1].split('/')[-1]}   待上线块: {len(words)} 词")
print("="*56)
gate_fail=[]
for g,ok in gates.items():
    print(f"  [{'PASS' if ok else 'FAIL'}] {g}")
    if not ok: gate_fail.append(g)

W={"S1 自包含块(w3)":3,"S2 信息增益(w3)":3,"S3 Schema(w2)":2,"S4 内链(w2)":2,"S6 引用诱饵(w3)":3}
total=0; maxt=0; below=[]
print()
for s,(sc,why,pasn) in scores.items():
    w=W[s]; total+=sc*w; maxt+=3*w
    flag="✓" if sc>=pasn else "✗低于合格线"
    print(f"  {s}: {sc}/3 {flag}  ({why})")
    if sc<pasn: below.append(f"{s}(当前{sc}<{pasn})")
pct=round(100*total/maxt) if maxt else 0
print(f"\n  机检小计: {total}/{maxt}  ({pct}%)  合格线≥73%")
print("="*56)
if gate_fail:
    print(f"❌ REJECT — Gate 未过: {gate_fail}")
elif below or pct<73:
    print(f"⚠️  REWORK — 需改: {below or []}  {'总分不足' if pct<73 else ''}")
    print("   下一步：针对上面 ✗ 项重写对应内容块，再跑本检查。")
else:
    print(f"✅ PASS（机检项）— 还需人工/LLM 二值确认 S2/S6 是否真'别处抄不到'+'可整段摘'")
PY
