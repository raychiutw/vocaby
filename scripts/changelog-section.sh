#!/bin/sh
# 印出 CHANGELOG.md 裡某個版本那一段(不含標題行)。
# 標題可以是 `## X.Y.Z`、`## [X.Y.Z]`,後面可接 ` - 日期`(例:`## 2.0.1 - 2026-10-18`);
# 比對方式是字串剝除後整段相等,所以 `## [Unreleased]` 不會被當成版本,`2.0` 也不會對到 `2.0.1`。
# 版本號本身必須是 x.y.z(所以 Unreleased 不會被當成版本)。
# 找不到該版本,或那一段是空的就以 1 結束,什麼都不印。
# 用法:scripts/changelog-section.sh <版本號> [CHANGELOG 路徑]
# 發版時 GitHub Release 的「本版更新」從這裡取;正式 build 的 preflight 也用它確認有寫版本說明。
set -eu

version="${1:?用法:scripts/changelog-section.sh <版本號> [CHANGELOG 路徑]}"
file="${2:-CHANGELOG.md}"
printf "%s\n" "$version" | grep -qE "^[0-9]+\.[0-9]+\.[0-9]+$" || { echo "不是 x.y.z 版本號:$version" >&2; exit 1; }
[ -f "$file" ] || { echo "找不到 $file" >&2; exit 1; }

section="$(awk -v want="$version" '
  /^## / {
    if (found) exit
    title = substr($0, 4)
    sub(/ - .*$/, "", title)
    gsub(/^\[|\]$/, "", title)
    sub(/[ \t]+$/, "", title)
    if (title == want) found = 1
    next
  }
  found { print }
' "$file" | sed '/./,$!d')"

if [ -z "$section" ]; then
  echo "$file 沒有 \"## $version\" 的版本說明(或那一段是空的)" >&2
  exit 1
fi
printf '%s\n' "$section"
