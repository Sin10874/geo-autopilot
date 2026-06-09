#!/usr/bin/env python3
# teardown.py — 环节②：对 confirmed 竞品评 8 维（WORKFLOW.md §3）。
# 修正版提取：curl 原始 HTML（= AI 非渲染爬虫所见的 GEO 视角），但剥 style/script
# 再量正文，避免内联 CSS 污染「答案前置/可抓取」打分。
import json, re, subprocess, sys, datetime, os
import geocfg
os.chdir(os.path.dirname(os.path.abspath(__file__)))
DATE = datetime.date.today().isoformat()
CAT_KW = geocfg.category_keywords()     # 品类关键词，从 config.category 派生（通用）

def fetch(url):
    try:
        return subprocess.run(["curl","-sL","--max-time","20","-A","Mozilla/5.0",url],
                              capture_output=True,text=True,timeout=25).stdout
    except Exception:
        return ""

def clean_text(html):
    h = re.sub(r'(?is)<(script|style|head|noscript|svg)[^>]*>.*?</\1>',' ',html)
    h = re.sub(r'(?s)<[^>]+>',' ',h)
    h = re.sub(r'&[a-z#0-9]+;',' ',h)
    return re.sub(r'\s+',' ',h).strip()

MKT = re.compile(r'#1\b|best ever|amazing|🚀|free forever|most powerful|world.?s best|number one',re.I)

def score(domain):
    url=f"https://{domain}/"
    html=fetch(url)
    body=clean_text(html)
    first50=" ".join(body.split()[:50]).lower()
    jsonld=re.findall(r'(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>',html)
    types=[]
    for blob in jsonld:
        types+=re.findall(r'"@type"\s*:\s*"([^"]+)"',blob)
    s={}
    # ① 可抓取：剥 CSS/JS 后正文字数（AI 非渲染爬虫看到的真实文本）
    n=len(body)
    s["crawlable"]=2 if n>=1500 else 1 if n>=400 else 0
    # ② 可达：curl -L 拿到非空 HTML（已跟随跳转）
    s["reachable"]=2 if len(html)>500 else 0
    # ③ 答案前置：前 50 词含品类关键词（从 config.category 派生，不写死品类）
    s["answer_first"]=2 if any(kw in first50 for kw in CAT_KW) else 0
    # ④ 无营销腔：clean body 前 1200 字无营销词
    s["no_marketing"]=0 if MKT.search(body[:1200]) else 2
    # ⑤ 自包含块：有 h2/h3 分段（粗略）
    s["self_contained"]=2 if len(re.findall(r'(?i)<h[23][ >]',html))>=3 else 1 if re.search(r'(?i)<h[23][ >]',html) else 0
    # ⑥ 信息增益：有表格/列表/FAQ 痕迹（粗略，需人工复核）
    s["info_gain"]=2 if (re.search(r'(?i)<table[ >]',html) or 'FAQ' in body or re.search(r'(?i)how (it )?works',body)) else 1
    # ⑦ schema：JSON-LD 有效类型
    good={"WebApplication","SoftwareApplication","FAQPage","HowTo","Product","Article"}
    s["schema"]=2 if (set(types)&good) else 1 if types else 0
    # ⑧ 引用诱饵：含可摘录的统计/数字事实（粗略）
    s["citation_bait"]=2 if re.search(r'\b\d{2,}([,.]\d+)?\s*(million|users|times|%|choices|options)',body,re.I) else 1 if re.search(r'\b\d',first50) else 0
    total=sum(s.values())
    return {"domain":domain,"scores":s,"total":total,"schema_types":sorted(set(types)),
            "body_chars":n,"first_50":first50[:160]}

def main():
    d=json.load(open("state/competitors.json"))
    conf=[c for c in d["competitors"] if c["status"]=="confirmed"]
    conf.sort(key=lambda c:-c["cited_count"])
    results=[]
    print(f"拆解 {len(conf)} 个 confirmed 竞品（修正版 curl 提取）\n")
    print(f"{'域名':24} {'抓':>2}{'达':>3}{'答':>3}{'腔':>3}{'块':>3}{'增':>3}{'Sch':>4}{'诱':>3} = 总")
    print("-"*64)
    DIMS=["crawlable","reachable","answer_first","no_marketing","self_contained","info_gain","schema","citation_bait"]
    for c in conf:
        r=score(c["domain"]); results.append(r)
        row="".join(f"{r['scores'][k]:>3}" if k!='schema' else f"{r['scores'][k]:>4}" for k in DIMS)
        print(f"{c['domain']:24}{row}  = {r['total']}/16  schema:{r['schema_types'] or '无'}")
        # 写回 competitors.json
        c["teardown"]={"scores":r["scores"],"total":r["total"],
                       "schema_types":r["schema_types"],"body_chars":r["body_chars"],"done_at":DATE}
        c["teardown_done"]=True
    json.dump(d,open("state/competitors.json","w",encoding="utf-8"),ensure_ascii=False,indent=2)
    # 行业基线：≥2 竞品都得高分的维度
    print("\n=== 行业基线（≥2 竞品做对的维度 = 你必须跟上）===")
    for k in DIMS:
        hi=[r["domain"] for r in results if r["scores"][k]==2]
        if len(hi)>=2: print(f"  {k}: {len(hi)}/{len(results)} 竞品满分 → {hi[:5]}")

if __name__=="__main__": main()
