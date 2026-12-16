#!/bin/sh
# 印出某個 commit 的 app 版本號,並確認 AGENTS.md 規定的「版本一致」:
#   VERSION 檔 = project.pbxproj 的全部 MARKETING_VERSION(App 與 Widget × Debug／Release／Beta,共 6 處)。
# 不是剛好 6 處、數值不一致、不是 x.y.z、或與 VERSION 檔不同都失敗(避免只改了其中幾處)。
# 用法:scripts/marketing-version.sh [commit](預設 HEAD)
set -eu

commit="${1:-HEAD}"
. "$(dirname "$0")/lib/marketing-version.sh"

git rev-parse --verify --quiet "$commit^{commit}" >/dev/null || { echo "找不到 commit:$commit" >&2; exit 1; }

versions="$(project_marketing_version "$commit")" || exit 1

file_version="$(git show "$commit:VERSION" | tr -d '[:space:]')"
if [ "$file_version" != "$versions" ]; then
  echo "$commit 的 VERSION 檔($file_version)與 MARKETING_VERSION($versions)不一致" >&2
  exit 1
fi
printf '%s\n' "$versions"
