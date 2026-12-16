#!/bin/sh
# 兩支 TestFlight workflow(Beta、正式)共用的結構守門,由 check-beta-workflow.sh 與 check-production-workflow.sh 以 `.` 引入。
# 呼叫端先設 file、KIND(beta|production)、fail=0,並定義 need／forbid(forbid 會略過註解行)。
# 1、2、3、4 由 scripts/workflow-guards.rb 以解析後的 YAML 結構檢查(不靠固定縮排);這裡是其餘的文字層檢查。
# 這些都是「少了就會讓上架版出事,或讓 build 悄悄用錯東西」的不變式:
#   1. 每個 job 都建 github.sha:checkout 不得指定 ref(Re-run 只會跑同一個 commit)。
#   2. 關鍵步驟不得容錯:run 內任何 `||`、`set +e`、continue-on-error(任何值)一律禁止,例外只在 scripts/workflow-guards.rb 的允許清單(附理由)。
#   3. 機密(secrets.*)只放在用到它的那一步的 env,不放 workflow 或 job 層。
#   4. concurrency 不取消進行中的上傳(cancel-in-progress: false)。
#   5. 身分(bundle id、App Group)不寫死,只能從建置設定取。
#   6. 第三方 action 一律釘 commit SHA;最小權限。
#   7. 比對 git diff 一律 --no-renames(改名不能讓「只差文件」的判斷漏掉舊路徑)。

common_checks() {
  need "build 號用 GITHUB_RUN_ID" 'CURRENT_PROJECT_VERSION="\$GITHUB_RUN_ID"'
  need "PR 的 CI 沒過先跑 ci.yml" 'uses: \./\.github/workflows/ci\.yml'
  need "取合併 commit 的第二個 parent(PR head)" 'parents\[1\]\.sha'
  need "查 pull_request 事件的 ci.yml 成功 run" 'head_sha=\$head&event=pull_request&status=success'
  forbid "用合併 commit 的 SHA 查 CI" 'head_sha=\$SHA'
  need "CI 未通過時仍跑 CI 的退路" "needs\\.check\\.outputs\\.tested != 'true'"
  need "上傳經逾時重試" 'export_with_retry upload \\'
  need "簽章檢查匯出經逾時重試" 'export_with_retry check \\'
  need "重試函式來自 scripts/export-with-retry.sh" '\. scripts/export-with-retry\.sh'
  forbid "不經重試的 exportArchive" 'xcodebuild -exportArchive'
  need "重跑時取回先前的 archive" 'actions/download-artifact@'
  need "有沿用 archive 時略過編譯" "steps\\.reuse\\.outputs\\.reused != 'true'"
  need "身分掃描" 'scripts/scan-archive-identity\.sh "\$archive_path" '
  need "上傳等 TestFlight 可測試" 'tools/wait_for_testflight\.rb'
  need "App Group 檢查" 'App Group 不對'
  need "保留 dSYM" 'actions/upload-artifact'
  need "身分取自建置設定" 'scripts/app-environment\.sh get VOCABY_BUNDLE_ID '
  need "App Group 取自建置設定" 'scripts/app-environment\.sh get VOCABY_APP_GROUP '
  forbid "寫死的 bundle id 或 App Group(身分只在 Config/*.xcconfig)" 'com\.raychiutw|group\.com\.'
  if grep -nE 'git diff' "$text" | grep -qv -- '--no-renames'; then
    echo "$file 不可以有:git diff 沒有 --no-renames" >&2; fail=1
  fi
  # 第三方 action 一律釘 commit SHA。
  if grep -E '^uses: ' "$text" | grep -vE '^uses: +\./' | grep -vE '@[0-9a-f]{40}$' >&2; then
    echo "$file 不可以有:沒釘 commit SHA 的 action" >&2; fail=1
  fi
  # 四條結構式不變式(共用實作 scripts/workflow-guards.rb:鎖 commit、不容錯、機密位置、concurrency)。
  # 容錯只有「取回先前的 archive」一步放行(artifact 過期時改成重新 archive);run 內的 `||` 沒有任何允許項。
  if ! ruby scripts/workflow-guards.rb "$file" --group "$GROUP" --tolerate-step '取回先前的 archive(重跑時)' --allowed-if "scripts/workflow-tolerated/$KIND-if.tsv"; then fail=1; fi
  need "最小權限" '^permissions: \{"contents":"read"\}$'
  need "deploy 用 testflight environment" '^environment: testflight$'
  need "只在 main 上傳" "^if: .*github\\.ref == 'refs/heads/main'"
}

# 掃描必須在匯出與上傳之前:讀 --print-commands-json,以「步驟序號」比先後(同一步內的寫法順序不算,掃描與匯出放同一步一律失敗)。
scan_before_export() {
  if ! ruby -rjson -e '
    jobs = JSON.parse(ARGV[0])["jobs"]
    ok = jobs.values.any? do |list|
      scan = list.index { |s| s["commands"].to_s =~ /^\s*scripts\/scan-archive-identity\.sh / }
      exp = list.index { |s| s["commands"].to_s =~ /^\s*export_with_retry (check|upload) / }
      scan && exp && scan < exp
    end
    exit(ok ? 0 : 1)
  ' "$(ruby scripts/workflow-guards.rb "$file" --print-commands-json)"; then
    echo "$file:身分掃描要排在匯出與上傳之前(以步驟序號判斷,同一步內不算)" >&2
    fail=1
  fi
}
