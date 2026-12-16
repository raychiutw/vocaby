#!/bin/sh
# 印出某個 commit 的 app 版本號,並確認 AGENTS.md 規定的「版本一致」:
#   VERSION 檔 = project.pbxproj 的全部 MARKETING_VERSION(App 與 Widget × Debug／Release／Beta,共 6 處)。
# 不是剛好 6 處、數值不一致、不是 x.y.z、或與 VERSION 檔不同都失敗(避免只改了其中幾處)。
# 用法:scripts/marketing-version.sh [commit](預設 HEAD)
set -eu

commit="${1:-HEAD}"
project="Vocaby.xcodeproj/project.pbxproj"
expected_count=6

git rev-parse --verify --quiet "$commit^{commit}" >/dev/null || { echo "找不到 commit:$commit" >&2; exit 1; }

all="$(git show "$commit:$project" | sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p')"
count="$(printf '%s\n' "$all" | grep -c . || true)"
if [ "$count" -ne "$expected_count" ]; then
  echo "$commit 的 MARKETING_VERSION 有 $count 處,應該剛好 $expected_count 處(App 與 Widget × Debug/Release/Beta)" >&2
  exit 1
fi
versions="$(printf '%s\n' "$all" | sort -u)"
if [ "$(printf '%s\n' "$versions" | grep -c .)" -ne 1 ]; then
  echo "$commit 的 MARKETING_VERSION 不一致:" $versions >&2
  exit 1
fi
printf '%s\n' "$versions" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "$commit 的 MARKETING_VERSION 不是 x.y.z:$versions" >&2; exit 1; }

file_version="$(git show "$commit:VERSION" | tr -d '[:space:]')"
if [ "$file_version" != "$versions" ]; then
  echo "$commit 的 VERSION 檔($file_version)與 MARKETING_VERSION($versions)不一致" >&2
  exit 1
fi
printf '%s\n' "$versions"
