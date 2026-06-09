#!/usr/bin/env python3
# aggregate.py — 读 state/snapshots/citations-<date>.jsonl，按 WORKFLOW.md 环节①
# 更新 competitors.json（自动发现）+ covered.json（verdict）+ frontier 提示。
import json, re, sys, glob, datetime, os
import geocfg

os.chdir(os.path.dirname(os.path.abspath(__file__)))
DATE = datetime.date.today().isoformat()
_snaps = sorted(glob.glob("state/snapshots/citations-*.jsonl"))
if not _snaps:
    print("⚠️  没有抓取数据（state/snapshots/citations-*.jsonl）。")
    print("   先跑发现环节：./cdp-chrome.sh up && ./run-discovery.sh")
    sys.exit(1)
SNAP = _snaps[-1]
NOISE = {"wikipedia.org","reddit.com","youtube.com","quora.com","medium.com",
         "github.com","stackoverflow.com","linkedin.com","facebook.com","x.com",
         "twitter.com","amazon.com","apple.com","microsoft.com"}
SITE = geocfg.site_domain()             # 从 config 读，不写死

def norm_qid(q): return re.sub(r'[^a-z0-9]+','-',q.lower()).strip('-')

rows=[]
for line in open(SNAP, encoding="utf-8"):
    line=line.strip()
    if not line: continue
    try: rows.append(json.loads(line))
    except: pass

# ---- 竞品自动发现：聚合所有 cited_domains ----
comp={}   # domain -> {cited_count, cited_in_questions:set, engines:set}
for r in rows:
    if r.get("status")!="ok": continue
    for d in r.get("cited_domains",[]):
        d=d.lower().replace("www.","")
        if d in NOISE or SITE in d: continue
        c=comp.setdefault(d,{"cited_count":0,"cited_in_questions":set(),"engines":set()})
        c["cited_count"]+=1
        c["cited_in_questions"].add(r["question"])
        c["engines"].add(r["engine"])

competitors=[]
for d,c in sorted(comp.items(), key=lambda kv:-kv[1]["cited_count"]):
    nq=len(c["cited_in_questions"])
    competitors.append({
        "domain": d,
        "status": "confirmed" if nq>=2 else "candidate",  # 跨≥2问题=confirmed
        "source": "ai_cited",
        "cited_count": c["cited_count"],
        "cited_in_n_questions": nq,
        "engines": sorted(c["engines"]),
        "teardown_done": False,
    })

# 合并 config 种子竞品（标 confirmed/source=config_seed，若未被自动发现）
seeds=[]
cap=False
for l in open("config.yaml",encoding="utf-8"):
    if re.match(r'^competitor_seeds:',l): cap=True; continue
    if cap:
        if re.match(r'^\S',l): break
        m=re.match(r'\s*-\s*(\S+)',l)
        if m: seeds.append(m.group(1).strip())
have={c["domain"] for c in competitors}
for s in seeds:
    if s not in have:
        competitors.append({"domain":s,"status":"confirmed","source":"config_seed",
                            "cited_count":0,"cited_in_n_questions":0,"engines":[],"teardown_done":False})

json.dump({"_doc":"竞品动态名单（AI自动发现+种子）。status: candidate|confirmed。",
           "generated_at":DATE,"competitors":competitors},
          open("state/competitors.json","w",encoding="utf-8"),ensure_ascii=False,indent=2)

# ---- verdict：按问题聚合各引擎 ----
byq={}
for r in rows:
    byq.setdefault(r["question"],[]).append(r)

covered=[]
for q,rs in byq.items():
    oks=[r for r in rs if r.get("status")=="ok"]
    site_cited=any(r.get("site_cited") for r in oks)
    comp_cited=sorted({d for r in oks for d in r.get("cited_domains",[])
                       if d not in NOISE and SITE not in d})
    if site_cited: verdict="YOU_WIN"
    elif comp_cited: verdict="ABSENT"            # 竞品在你不在
    else: verdict="WHITE_SPACE"                   # 都没具体工具站 = 白地
    covered.append({
        "qid":norm_qid(q),"question":q,"verdict":verdict,
        "competitors_cited":comp_cited,"site_cited":site_cited,
        "engines_ok":[r["engine"] for r in oks],
        "engines_blocked":[r["engine"] for r in rs if r.get("status")!="ok"],
        "last_run":DATE,"next_review_days":14,
    })

json.dump({"_doc":"已跑问题及结论。verdict: YOU_WIN|ABSENT|WHITE_SPACE。",
           "generated_at":DATE,"items":covered},
          open("state/covered.json","w",encoding="utf-8"),ensure_ascii=False,indent=2)

# ---- 报告 ----
print(f"=== 发现环节聚合（{SNAP}）===")
print(f"问题数: {len(byq)}  抓取行: {len(rows)}")
print(f"\n竞品自动发现（{len(competitors)} 个）:")
for c in competitors[:15]:
    tag="✅confirmed" if c["status"]=="confirmed" else "·candidate"
    print(f"  {tag}  {c['domain']:30} cited×{c['cited_count']} 跨{c['cited_in_n_questions']}问 {c['engines'] or c['source']}")
new=[c for c in competitors if c["source"]=="ai_cited" and c["domain"] not in seeds]
print(f"\n种子外【新发现】竞品: {[c['domain'] for c in new]}")
print(f"\nVerdict 分布:")
from collections import Counter
vc=Counter(c["verdict"] for c in covered)
for v,n in vc.items(): print(f"  {v}: {n}")
ws=[c["question"] for c in covered if c["verdict"]=="WHITE_SPACE"]
ab=[c["question"] for c in covered if c["verdict"]=="ABSENT"]
print(f"\n白地(WHITE_SPACE，最高价值): {ws}")
print(f"缺席(ABSENT，竞品赢你缺席): {ab}")
print(f"\n{geocfg.get('site_name') or SITE} site_cited: {sum(1 for c in covered if c['site_cited'])}/{len(covered)} 个问题被引用")
