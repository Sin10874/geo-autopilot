#!/usr/bin/env python3
# geocfg.py — config.yaml 唯一读取器（无 yaml 依赖，纯解析）。
# 用法：
#   python3 geocfg.py site_url           # 取标量
#   python3 geocfg.py seed_questions     # 取列表（每行一个）
#   python3 geocfg.py site_domain        # 派生：site_url 去协议/www/尾斜杠
#   import geocfg; cfg=geocfg.load(); geocfg.site_domain()
import re, sys, os
os.chdir(os.path.dirname(os.path.abspath(__file__)))

def load(path="config.yaml"):
    cfg={}; lst=None
    for line in open(path, encoding="utf-8"):
        if re.match(r'^\s*#', line) or not line.strip(): continue
        m=re.match(r'^(\w+):\s*(.*)$', line)
        if m:
            k,v=m.group(1), re.sub(r'\s+#.*$','',m.group(2)).strip()
            if v=='':                                   # 块状列表（- item 每行）
                cfg[k]=[]; lst=cfg[k]
            elif v.startswith('[') and v.endswith(']'): # 行内列表 [a, b, c]
                cfg[k]=[x.strip().strip('"\'') for x in v[1:-1].split(',') if x.strip()]; lst=None
            else:
                cfg[k]=v.strip('"\''); lst=None
        else:
            mm=re.match(r'^\s*-\s*(.+?)\s*$', line)
            if mm and lst is not None:
                lst.append(re.sub(r'\s+#.*$','',mm.group(1)).strip().strip('"\''))
    return cfg

def get(k, default=""):
    return load().get(k, default)

def site_domain():
    return re.sub(r'^https?://(www\.)?','', get("site_url","")).rstrip('/').lower()

def site_token():
    # 站名归一化成一个可在文本里匹配的 token（去非字母数字）
    name=get("site_name","") or site_domain().split('.')[0]
    return re.sub(r'[^a-z0-9]','', name.lower())

_STOP=set("the a an and or for of to in on with your you online free best how what is are "
          "that this what when which who other and/or".split())
def category_keywords():
    # 从 category 抽出有意义的词，供「答案前置/相关性」判定用（通用，不写死品类）
    words=re.findall(r'[a-z]{3,}', get("category","").lower())
    return [w for w in words if w not in _STOP] or ["tool"]

def domain_terms():
    v=get("domain_terms",[])
    return v if isinstance(v,list) else []

if __name__=="__main__":
    if len(sys.argv)>1:
        k=sys.argv[1]
        if k=="site_domain": print(site_domain())
        elif k=="site_token": print(site_token())
        else:
            v=get(k)
            print("\n".join(v) if isinstance(v,list) else v)
    else:
        import json; print(json.dumps(load(), ensure_ascii=False, indent=2))
