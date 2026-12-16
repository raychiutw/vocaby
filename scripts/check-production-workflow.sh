#!/bin/sh
# 守住正式 build workflow 的結構(照 purrdr.ios #911、ADR-0026);CI 的 release-guards job 與本機都能跑。
# 用法:scripts/check-production-workflow.sh [workflow 路徑]
# 這些都是「少了就會讓上架版出事」的條件。
set -eu
cd "$(dirname "$0")/.."
file="${1:-.github/workflows/testflight-production.yml}"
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
KIND=production
GROUP=vocaby-testflight-production
. scripts/check-workflow-common.sh

need "只由手動觸發" '^trigger: workflow_dispatch$'
forbid "手動以外的觸發" '^trigger: (push|pull_request|pull_request_target|schedule|release|repository_dispatch|workflow_run|workflow_call)'
forbid "Beta 識別(Vocaby Beta scheme、Beta 設定、.beta、vocaby-beta,ADR-0035)" '[Bb]eta'
need "正式 App 的 scheme" '-scheme Vocaby \\'
need "Release 設定" '-configuration Release'
forbid "Debug 設定" '-configuration Debug'
need "正式 bundle id 取自 Release 設定" 'bundle_id="\$\(scripts/app-environment\.sh get VOCABY_BUNDLE_ID Release\)"'
need "正式 App Group 取自 Release 設定" 'app_group_expected="\$\(scripts/app-environment\.sh get VOCABY_APP_GROUP Release\)"'
need "身分掃描用 production 模式" 'scripts/scan-archive-identity\.sh "\$archive_path" production$'
need "App Group 檢查用該環境的值" '\$found" != "\$app_group_expected"'
need "App 與 Widget 的 App Group 都要檢查" 'for found in "\$app_group" "\$widget_group"'
need "TestFlight 等待指向正式 bundle id" '--bundle-id "\$bundle_id"'
forbid "TestFlight 等待指向別的 bundle id" '--bundle-id [^"]'
need "發版前檢查" 'scripts/production-preflight\.sh'
need "非 main 手動觸發在第一個 job 明確失敗" '"\$REF" != "refs/heads/main"'
need "preflight 要完整歷史與 tag(比版本是否比 tag 新)" 'fetch-tags: true'
need "正式版本取自專案(不覆寫)" 'scripts/marketing-version\.sh HEAD'
forbid "覆寫版本號(正式版用專案的 MARKETING_VERSION)" 'MARKETING_VERSION='
need "建立 GitHub Release" 'gh release create'
need "Release 說明取自 CHANGELOG" 'scripts/changelog-section\.sh "\$version"'
need "Release 指向發版的 commit" '--target "\$GITHUB_SHA"'
need "保存 archive 供重跑" 'Vocaby-archive-\$\{\{ github\.run_id \}\}'
need "archive 保留 2 天" 'retention-days: 2'
common_checks
scan_before_export
exit "$fail"
