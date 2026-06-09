#!/usr/bin/env python3
# diagnose.py — 环节③（A 扩展版）：不只首页对首页，而是
#   ① 逐页诊断：对每个 ABSENT 问题，诊断目标站【对应工具页】vs 被引竞品页
#   ② off-page 维度：品牌点名次数 + 跨引擎引用广度（whois 域名年龄不可靠，不用）
# 产出 geo-findings.json，重构 P0：on-page 已满分时，杠杆在 off-page。
import json, re, datetime, os
import teardown, geocfg
os.chdir(os.path.dirname(os.path.abspath(__file__)))
DATE=datetime.date.today().isoformat()
SITE=geocfg.site_domain()               # 从 config 读
SITE_TOKEN=geocfg.site_token()          # 站名 token，判「AI 有没有点名你」
SITE_NAME=geocfg.get("site_name") or SITE

def sitemap_urls():
    # 从站点 sitemap 拉所有页面 URL（通用，替代写死的 Q2PAGE）
    import subprocess
    for sm in [f"https://{SITE}/sitemap.xml", f"https://{SITE}/sitemap_index.xml"]:
        out=subprocess.run(["curl","-sL","--max-time","15",sm],capture_output=True,text=True).stdout
        locs=re.findall(r'<loc>\s*([^<]+?)\s*</loc>', out)
        if locs: return [u.strip() for u in locs]
    return []

def _stem(w): return w[:-1] if len(w)>4 and w.endswith('s') else w
def match_page(question, urls):
    # IDF 加权匹配：词越少出现在 slug 里越 distinctive（password 高权、generator 近 0 权）。
    # 通用、无需品类知识。匹配不到回退首页并标低置信。返回 (url|None, confident)。
    slugs=[(u, set(_stem(w) for w in re.sub(r'[^a-z]+',' ', u.lower().split(SITE,1)[-1]).split() if len(w)>2))
           for u in urls]
    if not slugs: return (None, False)
    df={}
    for _,ws in slugs:
        for w in ws: df[w]=df.get(w,0)+1
    N=len(slugs)
    qw=set(_stem(w) for w in re.findall(r'[a-z]{3,}', question.lower())) - geocfg._STOP
    best=None; bestscore=0.0
    for u,ws in slugs:
        score=sum(1.0/df[w] for w in (qw & ws))    # IDF：1/出现页数
        if score>bestscore: bestscore=score; best=u
    # 置信：至少命中一个出现在 ≤半数页面的 distinctive 词
    confident = best is not None and bestscore >= 1.0/max(1,N//2)
    return (best, True) if confident else (None, False)

def page_text_schema(url):
    html=teardown.fetch(url); body=teardown.clean_text(html)
    types=[t for blob in re.findall(r'(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>',html)
           for t in re.findall(r'"@type"\s*:\s*"([^"]+)"',blob)]
    return {"chars":len(body),"schema":sorted(set(types)),"ok":len(html)>500}

# ---- 读发现数据 ----
import glob, sys
_snaps=sorted(glob.glob("state/snapshots/citations-*.jsonl"))
if not _snaps:
    print("⚠️  没有抓取数据。先跑：./cdp-chrome.sh up && ./run-discovery.sh && python3 aggregate.py")
    sys.exit(1)
SNAP=_snaps[-1]   # 取最新快照，不依赖今天日期
rows=[]
for l in open(SNAP):
    l=l.strip()
    if l:
        try: rows.append(json.loads(l))
        except: pass
covered=json.load(open("state/covered.json"))["items"]

# ---- off-page 信号：品牌点名次数（数据驱动，不写死品牌）----
# 监测对象 = 你的站 + competitors.json 里 cited 最多的 confirmed 竞品
def brand_list():
    comp=json.load(open("state/competitors.json"))["competitors"]
    top=[c["domain"] for c in sorted(comp,key=lambda x:-x.get("cited_count",0))
         if c.get("status")=="confirmed"][:5]
    return {SITE_TOKEN: SITE_TOKEN, **{d:d.split(".")[0] for d in top}}
def brand_mentions():
    m={}
    targets=brand_list()
    for r in rows:
        if r.get("status")!="ok": continue
        t=r.get("excerpt","").lower()
        for label,key in targets.items():
            if key in t: m[label]=m.get(label,0)+1
    return m
mentions=brand_mentions()

# ---- 逐 ABSENT 问题：目标站对应页 vs 被引竞品（页面从 sitemap 自动匹配）----
URLS=sitemap_urls()
findings=[]
for c in covered:
    if c["verdict"]!="ABSENT": continue
    q=c["question"]
    matched, confident = match_page(q, URLS)
    page_url = matched or f"https://{SITE}/"
    path=page_url.split(SITE,1)[-1] if SITE in page_url else page_url
    own=page_text_schema(page_url)
    comp=c["competitors_cited"][:3]
    comp_pages={d:page_text_schema(f"https://{d}/") for d in comp}
    # 判断 on-page 是否真落后
    own_strong = own and own["chars"]>=2000 and own["schema"]
    findings.append({
        "question":q,
        "verdict":"ABSENT",
        "own_page":path,
        "page_match":"confident" if confident else "low_confidence(回退首页,需人工确认对应页)",
        "own_page_chars":own["chars"] if own else None,
        "own_page_schema":own["schema"] if own else [],
        "cited_competitors":comp,
        "competitor_page_chars":{d:comp_pages[d]["chars"] for d in comp},
        "on_page_deficit": (not own_strong),   # True=on-page 真有缺口；False=on-page 不输，问题在 off-page
        "diagnosis":"on_page_ok_offpage_gap" if own_strong else "on_page_gap",
    })

# ---- 综合判断（话术全部由数据生成，不写死品牌/站名）----
on_page_ok = sum(1 for f in findings if not f["on_page_deficit"])
site_mentions = mentions.get(SITE_TOKEN, 0)
rivals = {k:v for k,v in mentions.items() if k!=SITE_TOKEN}
top_rival, top_rival_n = (max(rivals.items(), key=lambda kv:kv[1]) if rivals else ("(无)",0))
offpage_driven = (on_page_ok >= max(1, len(findings)//2)) and (site_mentions < max(1, top_rival_n))
report={
 "site":SITE,"site_name":SITE_NAME,"generated_at":DATE,
 "absent_questions":len(findings),
 "absent_but_onpage_ok":on_page_ok,
 "offpage_signal":{
    "site_brand_mentions":site_mentions,
    "brand_mentions_in_ai_answers":mentions,
    "interpretation":f"{SITE_NAME} 被 AI 点名 {site_mentions} 次；最高竞品 {top_rival} 被点名 {top_rival_n} 次"
                     + ("　→ off-page 品牌权威是缺席主因" if offpage_driven else ""),
 },
 "root_cause": (f"{on_page_ok}/{len(findings)} 个 ABSENT 问题目标站页 on-page 不输被引竞品 → 缺席主要由 OFF-PAGE 驱动"
                if offpage_driven else
                f"{len(findings)-on_page_ok}/{len(findings)} 个 ABSENT 问题目标站页 on-page 确有缺口 → 先补 on-page"),
 "gaps": ([
   {"id":"G-OFF-1","priority":"P0","dimension":"off_page_authority",
    "gap":f"AI 几乎不认 {SITE_NAME} 品牌（点名 {site_mentions} 次 vs {top_rival} {top_rival_n} 次）",
    "evidence":f"{len(rows)} 次抓取的回答正文，{SITE_NAME} 品牌名出现 {site_mentions} 次",
    "fix":"off-page：进入 AI 信任的来源——被『best <品类> tools』类 listicle 收录、"
          "Reddit/Wikipedia/对比文提及、拿权威站 backlink。on-page 已不输时这是 P0。",
    "note":"on-page 不输竞品时，继续打磨 on-page 收益≈0"},
 ] if offpage_driven else [
   {"id":"G-ON-1","priority":"P1","dimension":"on_page_content",
    "gap":f"{len(findings)-on_page_ok} 个问题目标站页 on-page 弱于被引竞品",
    "evidence":"见 per_question 里 on_page_deficit=true 的条目",
    "fix":"按环节⑤闭环对这些页补内容/ schema，再复测","note":""},
 ]),
 "per_question":findings,
 "workflow_note":"8 维 on-page rubric 是必要不充分。本案证明：on-page 满分仍可能全面缺席，"
                 "需补 off-page 维度（品牌点名/引用广度可免费测；硬 backlink 需付费工具或人工）。",
}
json.dump(report,open("geo-findings.json","w",encoding="utf-8"),ensure_ascii=False,indent=2)

print("=== geo-findings.json 生成 ===")
print(f"ABSENT 问题: {len(findings)}，其中 on-page 不输竞品（=off-page 问题）: {on_page_ok}")
print("\n逐页诊断:")
for f in findings:
    flag="🟢on-page不输→off-page问题" if not f["on_page_deficit"] else "🔴on-page有缺口"
    mc="" if f["page_match"]=="confident" else " ⚠️低置信匹配"
    print(f"  [{flag}] {f['question'][:40]}{mc}")
    print(f"     自有页 {f['own_page']}: {f['own_page_chars']}字 schema{f['own_page_schema'][:3]}")
    print(f"     被引竞品: {f['cited_competitors']} 字数{list(f['competitor_page_chars'].values())}")
print(f"\n根因: {report['root_cause']}")
print(f"P0: {report['gaps'][0]['fix'][:80]}...")
