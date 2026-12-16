#!/bin/sh
# 「專案的 MARKETING_VERSION 剛好 6 處(App 與 Widget × Debug/Release/Beta)、全部相同、x.y.z」這條規則的唯一實作。
# 由 scripts/marketing-version.sh 與 scripts/beta-version.sh 以 `.` 引入,不要在別處再寫一份。
# project_marketing_version <commit>:成功時在 stdout 印出版本號;不符時在 stderr 說明並回傳 1。
MARKETING_VERSION_PROJECT="Vocaby.xcodeproj/project.pbxproj"
MARKETING_VERSION_COUNT=6

project_marketing_version() {
  _pmv_commit="$1"
  _pmv_all="$(git show "$_pmv_commit:$MARKETING_VERSION_PROJECT" | sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p')"
  _pmv_count="$(printf '%s\n' "$_pmv_all" | grep -c . || true)"
  if [ "$_pmv_count" -ne "$MARKETING_VERSION_COUNT" ]; then
    echo "$_pmv_commit 的 MARKETING_VERSION 有 $_pmv_count 處,應該剛好 $MARKETING_VERSION_COUNT 處(App 與 Widget × Debug/Release/Beta)" >&2
    return 1
  fi
  _pmv_versions="$(printf '%s\n' "$_pmv_all" | sort -u)"
  if [ "$(printf '%s\n' "$_pmv_versions" | grep -c .)" -ne 1 ]; then
    echo "$_pmv_commit 的 MARKETING_VERSION 不一致:" $_pmv_versions >&2
    return 1
  fi
  if ! printf '%s\n' "$_pmv_versions" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "$_pmv_commit 的 MARKETING_VERSION 不是 x.y.z:$_pmv_versions" >&2
    return 1
  fi
  printf '%s\n' "$_pmv_versions"
}
