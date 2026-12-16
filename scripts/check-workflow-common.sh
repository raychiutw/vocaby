#!/bin/sh
# 兩支 TestFlight workflow(Beta、正式)共用的結構守門,由 check-beta-workflow.sh 與 check-production-workflow.sh 以 `.` 引入。
# 呼叫端先設 file、fail=0,並定義 need／forbid(forbid 會略過註解行)。
# 這些都是「少了就會讓上架版出事,或讓 build 悄悄用錯東西」的不變式:
#   1. 每個 job 都建 github.sha:checkout 不得指定 ref(Re-run 只會跑同一個 commit)。
#   2. 關鍵步驟不得容錯:禁止 continue-on-error 與 `|| true`／`|| :`;例外只能是允許清單裡的步驟(呼叫端的 TOLERANT_STEPS,每項附理由)。
#   3. 機密(secrets.*)只放在用到它的那一步的 env,不放 workflow 或 job 層。
#   4. concurrency 不取消進行中的上傳(cancel-in-progress: false)。
#   5. 身分(bundle id、App Group)不寫死,只能從建置設定取。
#   6. 第三方 action 一律釘 commit SHA;最小權限。
#   7. 比對 git diff 一律 --no-renames(改名不能讓「只差文件」的判斷漏掉舊路徑)。

common_checks() {
  need "最小權限" '^  contents: read'
  need "不取消進行中的上傳" '^  cancel-in-progress: false'
  forbid "取消進行中的上傳" 'cancel-in-progress: true'
  need "使用 testflight environment(部署分支限定 main)" '^    environment: testflight'
  need "只在 main 上傳" "github\\.ref == 'refs/heads/main'"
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
  forbid "checkout 指定 ref(每個 job 都要建 github.sha)" '^[[:space:]]+ref:'
  forbid "機密放在 workflow 或 job 層(只能放在用到它的那一步)" '^ {0,9}[A-Za-z_]+: \$\{\{ secrets\.'
  need "機密在用到它的那一步(env)" '^          ASC_PRIVATE_KEY: \$\{\{ secrets\.ASC_PRIVATE_KEY \}\}'
  if grep -nE '^[^#]*git diff' "$file" | grep -qv -- '--no-renames'; then
    echo "$file 不可以有:git diff 沒有 --no-renames" >&2; fail=1
  fi
  # 第三方 action 一律釘 commit SHA。
  if grep -nE '^[^#]*uses: ' "$file" | grep -vE 'uses: +\./' | grep -vE '@[0-9a-f]{40}( |$)' >&2; then
    echo "$file 不可以有:沒釘 commit SHA 的 action" >&2; fail=1
  fi
  # 容錯:continue-on-error 與 `|| true`／`|| :` 只能出現在允許清單的步驟。
  tolerant="$(awk '
    /^      - name: / || /^        name: / { cur = $0; sub(/^ *(- )?name: */, "", cur) }
    /^[^#]*continue-on-error/ || /^[^#]*\|\| *(true|:)([ ;)]|$)/ { print cur }
  ' "$file")"
  printf '%s\n' "$tolerant" | while IFS= read -r step; do
    [ -n "$step" ] || continue
    printf '%s\n' "$TOLERANT_STEPS" | grep -qxF -- "$step" || { echo "$file 不可以有:步驟「$step」容錯(continue-on-error 或 || true)" >&2; exit 1; }
  done || fail=1
}

# 掃描必須在匯出與上傳之前。
scan_before_export() {
  scan_line="$(grep -nE '^ +scripts/scan-archive-identity\.sh ' "$file" | head -1 | cut -d: -f1 || true)"
  export_line="$(grep -nE '^ +export_with_retry (check|upload) ' "$file" | head -1 | cut -d: -f1 || true)"
  if [ -z "$scan_line" ] || [ -z "$export_line" ] || [ "$scan_line" -ge "$export_line" ]; then
    echo "$file:身分掃描要排在匯出與上傳之前" >&2
    fail=1
  fi
}
