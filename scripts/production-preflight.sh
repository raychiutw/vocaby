#!/bin/sh
# 正式 build 開跑前的檢查(照 purrdr.ios #911、ADR-0026):testflight-production.yml 的第一關,本機也能跑。依序:
#   1. 身分設定正確:Release 是 production、不含 Beta 識別(scripts/app-environment.sh check-all)
#   2. VERSION 與 6 處 MARKETING_VERSION 一致(scripts/marketing-version.sh)
#   3. CHANGELOG.md 有這個版本的段落(GitHub Release 的「本版更新」取自它)
#   4. 這個版本比最近的正式版 tag 大(沒遞增版本號就發版會拿到一樣的版本)
#   5. tag v<版本> 不存在,GitHub Release v<版本> 也不存在(已存在表示發過了);
#      設 PREFLIGHT_SKIP_RELEASE_LOOKUP=1 只略過 GitHub Release 的查詢(本機沒有 gh 或離線),tag 仍會查
# 測試可用 PREFLIGHT_CHANGELOG 指向另一份 CHANGELOG。
set -eu
cd "$(dirname "$0")/.."

sh scripts/app-environment.sh check-all
version="$(sh scripts/marketing-version.sh HEAD)"
sh scripts/changelog-section.sh "$version" "${PREFLIGHT_CHANGELOG:-CHANGELOG.md}" >/dev/null

latest="$(git tag --merged HEAD -l 'v[0-9]*.[0-9]*.[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1 || true)"
if [ -n "$latest" ] && ! sh scripts/beta-version.sh greater "$version" "${latest#v}"; then
  echo "版本 $version 不比最近的正式版 tag $latest 新;先遞增版本號(VERSION、6 處 MARKETING_VERSION、CHANGELOG)再發版" >&2
  exit 1
fi
if git rev-parse --verify --quiet "refs/tags/v$version" >/dev/null; then
  echo "tag v$version 已存在,這個版本發過了;先遞增版本號" >&2
  exit 1
fi
if [ "${PREFLIGHT_SKIP_RELEASE_LOOKUP:-}" != "1" ]; then
  if gh release view "v$version" >/dev/null 2>&1; then
    echo "GitHub Release v$version 已存在,這個版本發過了;先遞增版本號再發正式版" >&2
    exit 1
  fi
fi
echo "OK:正式版 $version 可以開跑"
