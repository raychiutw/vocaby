#!/bin/sh
# 守住 Beta workflow 的結構(照 purrdr.ios #910、ADR-0026、ADR-0035);CI 的 release-guards job 與本機都能跑。
# 用法:scripts/check-beta-workflow.sh [workflow 路徑]
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/testflight-beta.yml}"
fail=0
need() { # 說明 pattern
  if ! grep -qE -- "$2" "$file"; then echo "$file 缺少:$1" >&2; fail=1; fi
}
forbid() { # 說明 pattern(略過註解行)
  if grep -vE '^[[:space:]]*#' "$file" | grep -qE -- "$2"; then echo "$file 不可以有:$1" >&2; fail=1; fi
}
# 容錯允許清單(每行一個步驟名稱;理由:artifact 過期或不存在時就重新 archive,所以取回失敗不能讓整個 build 失敗)。
TOLERANT_STEPS='取回先前的 archive(重跑時)'
. scripts/check-workflow-common.sh

need "合併進 main 自動觸發" '^    branches: \[main\]'
forbid "手動觸發(Beta 只由合併觸發;正式 build 才手動)" '^  workflow_dispatch:'
forbid "其他自動觸發" '^  (pull_request|schedule|workflow_run|release):'
forbid "paths 篩選(只能用 paths-ignore)" '^    paths:'
# 只改文件的合併不出 build:paths-ignore 固定這兩項,不多不少。
ignored="$(awk '/^    paths-ignore:/ { on = 1; next } on && /^      - / { sub(/^      - /, ""); gsub(/'"'"'|"/, ""); print; next } on { exit }' "$file")"
if [ "$ignored" != "**/*.md
docs/**" ]; then
  echo "$file 的 paths-ignore 必須剛好是 '**/*.md' 與 'docs/**'(只改文件的合併不出 build),現在是:$ignored" >&2
  fail=1
fi
need "own concurrency group" '^  group: vocaby-testflight-beta$'
need "archive 的是 Vocaby Beta scheme" '-scheme "Vocaby Beta"'
need "archive 用 Beta 設定" '-configuration Beta'
forbid "archive 用正式 scheme 或 Release／Debug 設定(會產出正式 App)" '-scheme Vocaby( |$)|-configuration (Release|Debug)'
forbid "取正式設定的身分" 'app-environment\.sh get [A-Z_]+ (Release|Debug)'
need "Beta bundle id 取自 Beta 設定" 'beta_bundle_id="\$\(scripts/app-environment\.sh get VOCABY_BUNDLE_ID Beta\)"'
need "Beta App Group 取自 Beta 設定" 'beta_app_group="\$\(scripts/app-environment\.sh get VOCABY_APP_GROUP Beta\)"'
need "身分掃描用 beta 模式" 'scripts/scan-archive-identity\.sh "\$archive_path" beta$'
forbid "身分掃描用 production 模式" 'scan-archive-identity\.sh .* production'
need "App Group 檢查用 Beta 值" '\$app_group" != "\$beta_app_group"'
need "Widget 的 App Group 也要檢查" '\$widget_group" != "\$beta_app_group"'
need "TestFlight 等待指向 Beta bundle id" '--bundle-id "\$beta_bundle_id"'
forbid "TestFlight 等待指向別的 bundle id" '--bundle-id [^"]'
forbid "正式 build 的發版前檢查" 'production-preflight\.sh'
forbid "建立 GitHub Release" 'gh release create'
need "beta 版本號由 beta-version.sh 在建置時算出" 'beta_version="\$\(scripts/beta-version\.sh HEAD\)"'
need "以命令列 MARKETING_VERSION 覆寫" 'MARKETING_VERSION="\$beta_version"'
need "checkout 取完整歷史(算 tag 之後的次數)" 'fetch-depth: 0'
need "checkout 取 tag" 'fetch-tags: true'
need "archive 後核對 app 與 Widget 的版本是算出來的值" 'CFBundleShortVersionString'
need "版本不符就失敗" '必須是 \$beta_version'
forbid "改寫專案檔的版本號(專案檔的 MARKETING_VERSION 只在發版 PR 改)" 'agvtool|sed -i[^#]*pbxproj|PlistBuddy[^#]*pbxproj'
forbid "寫死的 MARKETING_VERSION" 'MARKETING_VERSION="?[0-9]'
need "保存 archive 供重跑" 'VocabyBeta-archive-\$\{\{ github\.run_id \}\}'
need "archive 保留 2 天" 'retention-days: 2'
common_checks
scan_before_export
exit "$fail"
