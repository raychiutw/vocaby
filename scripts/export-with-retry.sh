#!/bin/bash
# 匯出與上傳的逾時重試(bash,被 workflow `source`;照 purrdr.ios 的 export_with_retry):
#   export_with_retry <check|upload> <xcodebuild -exportArchive 的參數…>
# - 只對逾時、連線中斷類的失敗重試,最多 3 次,間隔 60、120 秒;其他失敗(簽章、capability、驗證)立刻失敗。
# - upload 模式下 log 出現「已經上傳過」(重複上傳)視為已送達,回傳成功(重跑同一個 build 時 Apple 會這樣回)。
# - 這裡的比對字串是依 purrdr.ios 實際遇過的 Apple 回覆;vocaby 第一次遇到逾時或重複上傳時要對照真實 log 確認(見 PR 說明)。
# 測試:EXPORT_RETRY_SLEEP 可換掉 sleep(scripts/tests/export-with-retry-test.sh)。
export_with_retry() {
  local mode="$1"; shift
  local log="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/export-attempt.log"
  local attempt=1 status delay
  while :; do
    set +e
    xcodebuild -exportArchive "$@" 2>&1 | tee "$log"
    status=${PIPESTATUS[0]}
    set -e
    if [ "$status" -eq 0 ]; then return 0; fi
    if [ "$mode" = upload ] && grep -qiE 'ITMS-90189|redundant binary upload|already uploaded a build' "$log"; then
      echo "::warning::Apple 已經收到這個 build(重複上傳),直接等 TestFlight 可測試"
      return 0
    fi
    if [ "$attempt" -ge 3 ] || ! grep -qiE 'timed out|network connection was lost|could not connect|internet connection appears to be offline|service unavailable|temporarily unavailable|connection reset|connection refused' "$log"; then
      return "$status"
    fi
    delay=$((attempt * 60))
    echo "::warning::exportArchive 連線逾時(第 $attempt 次),$delay 秒後重試"
    ${EXPORT_RETRY_SLEEP:-sleep} "$delay"
    attempt=$((attempt + 1))
  done
}
