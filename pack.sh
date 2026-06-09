#!/usr/bin/env bash
# pack.sh — 打一个【干净的】分享包：只含代码+文档+空模板，绝不含你的配置/数据/cookie。
# 用 .gitignore 当白名单，确保隐私不外泄。输出 geo-autopilot-share.zip。
set -euo pipefail
cd "$(dirname "$0")"
OUT="geo-autopilot-share.zip"

# 用临时 git 列出「该被分享」的文件（= .gitignore 之外的），保证和审计一致
TMP=".pack-tmp"
rm -rf "$TMP" "$OUT"
git init -q "$TMP" 2>/dev/null || { echo "需要 git 来安全筛选文件"; exit 1; }
# 把当前目录的「非忽略」文件列出来
git --git-dir="$TMP/.git" --work-tree=. add -A 2>/dev/null
FILES=$(git --git-dir="$TMP/.git" --work-tree=. diff --cached --name-only 2>/dev/null)
rm -rf "$TMP"

echo "📦 打包以下文件（已按 .gitignore 排除隐私/数据）："
echo "$FILES" | sed 's/^/   /'
# 二次保险：白名单里绝不能出现这些
if echo "$FILES" | grep -qiE 'config\.yaml$|competitors\.json|covered\.json|\.draft\.md|geo-findings|citations-.*\.jsonl|chrome-clone'; then
  echo "❌ 检测到隐私/数据文件混入，中止。检查 .gitignore。" >&2; exit 1
fi

echo "$FILES" | zip -q "$OUT" -@
echo ""
echo "✅ 已生成 ${OUT}（$(du -h "$OUT" | cut -f1)）"
echo "   学员解压后：./setup.sh 自检 → 填 config.yaml → ./cdp-chrome.sh up → ./run.sh"
echo "   （包里 config.yaml/state数据/drafts/cookie 都没有，学员各自生成）"
