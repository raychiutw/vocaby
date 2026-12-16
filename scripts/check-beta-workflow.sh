#!/bin/sh
# 守住 Beta workflow 的結構(照 purrdr.ios #910、ADR-0026、ADR-0035);CI 的 release-guards job 與本機都能跑。
# 用法:scripts/check-beta-workflow.sh [workflow 路徑]
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/testflight-beta.yml}"
fail=0
# 所有 need／forbid 比對的是解析後的內容:結構(scripts/workflow-text.rb)加 run 步驟實際會執行的指令(workflow-guards.rb --print-commands,
# 去掉 shell 註解,行尾註解也不算);不靠縮排。
text="$(mktemp)"; cmds="$(mktemp)"; trap 'rm -f "$text" "$cmds"' EXIT
ruby scripts/workflow-guards.rb "$file" --print-commands > "$cmds" || { echo "$file 解析失敗" >&2; exit 1; }
{ ruby scripts/workflow-text.rb "$file" && cat "$cmds"; } > "$text" || { echo "$file 解析失敗" >&2; exit 1; }
need() { # 說明 pattern
  if ! grep -qE -- "$2" "$text"; then echo "$file 缺少:$1" >&2; fail=1; fi
}
forbid() { # 說明 pattern
  if grep -qE -- "$2" "$text"; then echo "$file 不可以有:$1" >&2; fail=1; fi
}
KIND=beta
GROUP=vocaby-testflight-beta
. scripts/check-workflow-common.sh

need "只由 push 觸發" '^trigger: push$'
forbid "push 以外的觸發(手動、PR、排程…)" '^trigger: (workflow_dispatch|workflow_call|pull_request|pull_request_target|schedule|release|repository_dispatch|workflow_run)'
need "只在 main、paths-ignore 固定這兩項(只改文件的合併不出 build)" '^trigger-config push: \{"branches":\["main"\],"paths-ignore":\["\*\*/\*\.md","docs/\*\*"\]\}$'
need "archive 的是 Vocaby Beta scheme" '-scheme "Vocaby Beta"'
need "archive 用 Beta 設定" '-configuration Beta'
forbid "archive 用正式 scheme 或 Release／Debug 設定(會產出正式 App)" '-scheme Vocaby( |$)|-configuration (Release|Debug)'
forbid "取正式設定的身分" 'app-environment\.sh get [A-Z_]+ (Release|Debug)'
need "Beta bundle id 取自 Beta 設定" 'beta_bundle_id="\$\(scripts/app-environment\.sh get VOCABY_BUNDLE_ID Beta\)"'
need "Beta App Group 取自 Beta 設定" 'beta_app_group="\$\(scripts/app-environment\.sh get VOCABY_APP_GROUP Beta\)"'
need "身分掃描用 beta 模式" 'scripts/scan-archive-identity\.sh "\$archive_path" beta$'
forbid "身分掃描用 production 模式" 'scan-archive-identity\.sh .* production'
need "App Group 檢查用該環境的值" '\$found" != "\$beta_app_group"'
need "App 與 Widget 的 App Group 都要檢查" 'for found in "\$app_group" "\$widget_group"'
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
