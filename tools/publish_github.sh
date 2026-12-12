#!/bin/sh
# 把 iOS 工程推到 GitHub，并等 CI 编译出 IPA。
#
#   GITHUB_TOKEN=github_pat_xxx ./tools/publish_github.sh https://github.com/<user>/<repo>
#
# token 只从环境变量读，不落盘、不进 git、不写进任何文件。
# 需要的权限（fine-grained token）：Contents: Read and write、Actions: Read。
set -e
cd "$(dirname "$0")/.."

REPO_URL="$1"
[ -n "$REPO_URL" ] || { echo "用法：GITHUB_TOKEN=xxx $0 https://github.com/<user>/<repo>"; exit 1; }
: "${GITHUB_TOKEN:?需要 GITHUB_TOKEN 环境变量}"

SLUG=$(echo "$REPO_URL" | sed -e 's#https://github.com/##' -e 's#\.git$##' -e 's#/$##')
OWNER=$(echo "$SLUG" | cut -d/ -f1)
REPO=$(echo "$SLUG" | cut -d/ -f2)
echo "== 目标仓库 $OWNER/$REPO"

# 1. 本地提交
if [ ! -d .git ]; then
  git init -q
  git branch -M main
fi
git config user.email >/dev/null 2>&1 || git config user.email "exviewer@users.noreply.github.com"
git config user.name  >/dev/null 2>&1 || git config user.name  "ExViewer Port"
git add -A
git diff --cached --quiet || git commit -q -m "ExViewer for iOS: native shell port (WKWebView + Telegram WebApp shim)"
echo "== 本地提交：$(git log --oneline -1)"

# 2. 推送（token 走 URL，用完即弃，不写进 remote 配置）
git remote remove origin 2>/dev/null || true
git push -q "https://x-access-token:$GITHUB_TOKEN@github.com/$OWNER/$REPO.git" HEAD:main
echo "== 已推送 main"

# 3. 等 CI
API="https://api.github.com/repos/$OWNER/$REPO"
echo "== 等待 Actions 启动…"
RUN_ID=""
i=0
while [ $i -lt 20 ]; do
  i=$((i + 1))
  sleep 6
  RUN_ID=$(curl -sS -H "Authorization: Bearer $GITHUB_TOKEN" \
      -H "Accept: application/vnd.github+json" \
      "$API/actions/runs?per_page=1" |
      python3 -c 'import sys,json; d=json.load(sys.stdin); print((d.get("workflow_runs") or [{}])[0].get("id",""))' 2>/dev/null)
  [ -n "$RUN_ID" ] && break
done
[ -n "$RUN_ID" ] || { echo "没等到任务，去 Actions 页面看看"; exit 1; }
echo "== run id $RUN_ID"

# 4. 轮询到结束
i=0
while [ $i -lt 120 ]; do
  i=$((i + 1))
  INFO=$(curl -sS -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" "$API/actions/runs/$RUN_ID")
  STATUS=$(echo "$INFO" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("status"),d.get("conclusion"))')
  case "$STATUS" in
    "completed success") echo "== 构建成功"; break ;;
    "completed "*) echo "== 构建失败：$STATUS"; echo "日志：$REPO_URL/actions/runs/$RUN_ID"; exit 1 ;;
  esac
  sleep 15
done

# 5. 下载产物
ART=$(curl -sS -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" "$API/actions/runs/$RUN_ID/artifacts" |
  python3 -c 'import sys,json; d=json.load(sys.stdin); a=(d.get("artifacts") or [{}])[0]; print(a.get("id",""))')
[ -n "$ART" ] || { echo "没有产物"; exit 1; }
mkdir -p out
curl -sSL -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$API/actions/artifacts/$ART/zip" -o out/ipa-artifact.zip
cd out && unzip -oq ipa-artifact.zip && ls -lh
echo "== IPA 在 out/ 里"
