#!/bin/sh
# scripts/changelog-section.sh 的測試:sh scripts/tests/changelog-section-test.sh
set -u
script="$(cd "$(dirname "$0")/.." && pwd)/changelog-section.sh"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
eq() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1(預期「$3」,實得「$2」)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cat > "$work/CHANGELOG.md" <<'MD'
# Changelog

## [Unreleased]

- 還沒發的

## [2.1.0]

- 括號標題

## 2.0.1 - 2026-10-18

- 帶日期的標題

## 2.0.0

- 純版本標題
- 第二行

## 1.9.0 - 2026-01-01

## 1.8.0

- 前一段是空的
MD
get() { sh "$script" "$1" "$work/CHANGELOG.md"; }

eq "純版本標題" "$(get 2.0.0)" "- 純版本標題
- 第二行"
eq "帶日期後綴" "$(get 2.0.1)" "- 帶日期的標題"
eq "方括號標題" "$(get 2.1.0)" "- 括號標題"
expect_fail "找不到版本" get 9.9.9
expect_fail "空段落" get 1.9.0
expect_fail "[Unreleased] 不當版本" get Unreleased
expect_fail "版本是前綴不算(2.0 不等於 2.0.1)" get 2.0
expect_fail "沒有 CHANGELOG 檔" sh "$script" 2.0.0 "$work/none.md"
exit "$fail"
