#!/usr/bin/env python3
# evidence.py "<question>" — 生产前置：抓该问题被引【赢家】页面，提炼可超越的标杆。
# 输出：赢家的可摘录句 / HowTo 步骤 / FAQ / schema / 正文长度。
# 让 agent 基于真实赢家内容写草稿，而非凭空填模板。
import json, re, sys, datetime, os
import teardown
os.chdir(os.path.dirname(os.path.abspath(__file__)))

def extract(url):
    html = teardown.fetch(url)
    body = teardown.clean_text(html)
    # 可摘录句：含数字、完整成句、不靠指代（self-contained / citation-bait 的原料）
    sents = re.findall(r'([A-Z][^.<>]{25,160}?[.!?])', body)
    citeable = [s.strip() for s in sents if re.search(r'\d', s)][:8]
    # FAQ 问句
    faqs = re.findall(r'([A-Z][^.<>?]{8,90}\?)', body)[:8]
    # HowTo 步骤痕迹
    steps = re.findall(r'(Step\s*\d[^.<>]{0,80}|^\d[.)]\s[A-Z][^.<>]{5,80})', body, re.M)[:6]
    # schema 类型
    types = sorted(set(t for blob in re.findall(r'(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>',html)
                       for t in re.findall(r'"@type"\s*:\s*"([^"]+)"',blob)))
    return {"url":url,"chars":len(body),"schema":types,
            "citeable_sentences":citeable,"faqs":faqs,"steps":steps}

def main():
    q = sys.argv[1]
    DATE = datetime.date.today().isoformat()
    cov = {c["question"]:c for c in json.load(open("state/covered.json"))["items"]}
    item = cov.get(q)
    if not item:
        print(f"问题不在 covered.json: {q}"); sys.exit(1)
    comps = item.get("competitors_cited",[])[:3]
    print(f"=== 标杆证据：{q} ===")
    print(f"verdict={item['verdict']}  被引赢家={comps}\n")
    best=None
    for d in comps:
        try: e=extract(f"https://{d}/")
        except Exception as ex: print(f"  {d}: 抓取失败 {ex}"); continue
        print(f"── {d}  ({e['chars']}字, schema:{e['schema'] or '无'})")
        for s in e["citeable_sentences"][:3]: print(f"     摘录句: {s[:120]}")
        for f in e["faqs"][:3]: print(f"     FAQ: {f[:90]}")
        if best is None or e["chars"]>best["chars"]: best=e
        print()
    if best:
        print(f"📌 要超越的标杆：{best['url']}  正文≥{best['chars']}字")
        print(f"   你的草稿目标：正文≥{best['chars']}字 + schema 至少 {best['schema'] or '配齐 WebApplication+HowTo+FAQPage'}")
        print(f"   + 提供赢家没有的一手数据（算法/性能/对比），把 citeable 句写得比上面更精确")

if __name__=="__main__": main()
