#!/bin/bash
# Voice Lab 自动发布：检测到新 commit 就 build + 打 dmg + 上传 GitHub release。
# 配合 cronjob 定时调用；也可手动 ./release.sh 强制发布当前 HEAD。
set -eo pipefail
cd "$(dirname "$0")"

# 互斥锁：防止快速连续 commit 触发并发发布（两个 build 抢同一 out/dmg）
LOCK="/tmp/voice-lab-release.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  exit 0   # 已有发布在跑，静默退出
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

MARK=".published-commit"
CUR=$(git rev-parse HEAD 2>/dev/null || echo "")
LAST=$(cat "$MARK" 2>/dev/null || echo "")
if [ -n "$CUR" ] && [ "$LAST" = "$CUR" ]; then
  exit 0   # 无新改动，静默跳过
fi

# 只有文档/配置变化（.md/.txt/.gitignore 等）时不发布，仅推进标记
if [ -n "$LAST" ]; then
  CODE_FILES=$(git diff --name-only "$LAST" "$CUR" 2>/dev/null | grep -vE '\.(md|txt)$' | grep -vE '^(\.gitignore|\.published-commit)$' | grep -v '^$' || true)
  if [ -z "$CODE_FILES" ]; then
    echo "$CUR" > "$MARK"
    exit 0
  fi
fi

echo "=== 检测到代码变更 $(git rev-parse --short HEAD 2>/dev/null)，开始发布 ==="

# 停掉运行中的 app（避免占用 bundle）
for pid in $(pgrep -f 'Voice Lab.app/Contents/MacOS/Lab' 2>/dev/null); do kill -9 "$pid" 2>/dev/null; done
pkill -9 -f engine_daemon.py 2>/dev/null || true

# 1) build
echo "--- build ---"
./build.sh >/dev/null 2>&1

# 2) 打 dmg
echo "--- 打包 dmg ---"
STAGE=$(mktemp -d)
cp -R "out/Matr1X Voice Lab.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "Matr1X Voice Lab 2.1.0.dmg"
hdiutil create -volname "Matr1X Voice Lab" -srcfolder "$STAGE" -ov -format UDZO "Matr1X Voice Lab 2.1.0.dmg" >/dev/null 2>&1
rm -rf "$STAGE"

# 3) 上传（覆盖 release 里的旧 dmg）
echo "--- 上传 GitHub release ---"
gh release upload v2.1.0 "Matr1X Voice Lab 2.1.0.dmg" --clobber

# 4) 标记已发布
echo "$CUR" > "$MARK"
echo "✅ 已发布 $(git rev-parse --short HEAD) → release v2.1.0"
