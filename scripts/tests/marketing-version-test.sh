#!/bin/sh
# scripts/marketing-version.sh 的測試(AGENTS.md 的「VERSION 與 6 處 MARKETING_VERSION 一致」):
# sh scripts/tests/marketing-version-test.sh
set -u
script="$(cd "$(dirname "$0")/.." && pwd)/marketing-version.sh"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
eq() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1(預期「$3」,實得「$2」)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cd "$work" && git init -q -b main r && cd r
git config user.email t@t; git config user.name t; git config commit.gpgsign false
proj="Vocaby.xcodeproj/project.pbxproj"; mkdir -p Vocaby.xcodeproj
setup() { # VERSION 檔內容 版本...(每個參數一處)
  v="$1"; shift
  printf '%s\n' "$v" > VERSION; : > "$proj"
  for m in "$@"; do printf '\t\t\t\tMARKETING_VERSION = %s;\n' "$m" >> "$proj"; done
  git add -A; git commit -q -m "set $v $*"
}
mver() { sh "$script" "$@"; }

setup 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1
eq "六處一致且等於 VERSION" "$(mver)" "2.0.1"
eq "指定 commit" "$(mver HEAD)" "2.0.1"
setup 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.2
expect_fail "有一處不同" mver
setup 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1
expect_fail "只有五處(少一個設定)" mver
setup 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1
expect_fail "多於六處" mver
setup 2.0.2 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1
expect_fail "VERSION 檔與專案不同" mver
setup 2.0 2.0 2.0 2.0 2.0 2.0 2.0
expect_fail "不是 x.y.z" mver
setup 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1 2.0.1
expect_fail "不存在的 commit" mver nonexistent
# 規則只有一份實作:讀 MARKETING_VERSION 的 sed 只能出現在 scripts/lib/marketing-version.sh。
root="$(cd "$(dirname "$script")/.." && pwd)"
others="$(grep -rlE "MARKETING_VERSION = " "$root/scripts" --include='*.sh' | grep -v -e '/lib/marketing-version\.sh$' -e '/tests/' || true)"
if [ -z "$others" ]; then pass "只有 lib 讀專案的 MARKETING_VERSION"; else bad "還有別處自己讀 MARKETING_VERSION:$others"; fi
exit "$fail"
