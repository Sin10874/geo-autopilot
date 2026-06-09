#!/usr/bin/env bash
# reset.sh — 把仓库恢复成「空白模板」（清掉所有运行产物 + 个人数据）。
# 分享前跑一次：确保学员拿到的是干净起点，不是你用过的箱。
# 用法：./reset.sh [--hard]
#   默认：清运行产物，保留 config.yaml（怕你误删自己的配置）
#   --hard：连 config.yaml 也删，彻底还原成分享态
set -euo pipefail
cd "$(dirname "$0")"

echo "🧹 清理运行产物…"
# 账本回空模板（保留 _doc 说明）
python3 - <<'PY'
import json
tpl={
 "state/competitors.json":{"_doc":"竞品动态名单（AI自动发现+种子）。status: candidate|confirmed。","competitors":[]},
 "state/frontier.json":{"_doc":"待挖候选问题队列。status: queued|running|done|parked。score = intent_value × win_probability × novelty（各1-3）。","candidates":[]},
 "state/covered.json":{"_doc":"已跑问题及结论。verdict: YOU_WIN|ABSENT|WHITE_SPACE。","items":[]},
}
for f,d in tpl.items():
    json.dump(d,open(f,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
    print(f"  ↺ {f}")
PY

# 删抓取快照 / 草稿 / 分析产物 / 日志
rm -f state/snapshots/*.jsonl state/snapshots/*.txt state/*.log 2>/dev/null || true
rm -f drafts/*.draft.md findings/*.json findings/*.md 2>/dev/null || true
rm -f geo-findings.json geo-report-*.json geo-run-*.log 2>/dev/null || true
echo "  ✓ 快照/草稿/findings/报告/日志 已清"

# 保留占位
for d in state state/snapshots drafts findings; do touch "$d/.gitkeep"; done

if [ "${1:-}" = "--hard" ]; then
  rm -f config.yaml
  echo "  ✓ config.yaml 已删（--hard）"
fi

# 提醒克隆（含隐私）
if [ -d "$HOME/.geo-chrome-clone" ]; then
  echo ""
  echo "⚠️  ~/.geo-chrome-clone 仍在（含你的真实 Chrome cookie）。"
  echo "   它在仓库外、且已被 .gitignore 兜底，不会进分享包。"
  echo "   要彻底删：rm -rf ~/.geo-chrome-clone"
fi
echo ""
echo "✅ 已恢复空白模板。分享前确认：git status 里没有 config.yaml / state 数据 / drafts。"
