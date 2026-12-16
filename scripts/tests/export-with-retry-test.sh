#!/bin/bash
# scripts/export-with-retry.sh 的測試:用假的 xcodebuild(依序回放預先寫好的結果),不連 Apple。
# bash scripts/tests/export-with-retry-test.sh
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
eq() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1(預期「$3」,實得「$2」)"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/xcodebuild" <<'STUB'
#!/bin/sh
# 第 N 次呼叫讀 $SCRIPT_DIR/N 的第一行當結束碼,其餘當輸出。
n="$(cat "$SCRIPT_DIR/count" 2>/dev/null || echo 0)"; n=$((n + 1)); echo "$n" > "$SCRIPT_DIR/count"
f="$SCRIPT_DIR/$n"; [ -f "$f" ] || f="$SCRIPT_DIR/last"
code="$(head -1 "$f")"; tail -n +2 "$f"; exit "$code"
STUB
chmod +x "$work/bin/xcodebuild"

# 場景:模式 回放內容(用 | 分隔每次呼叫,每次第一欄是結束碼,第二欄是輸出) → 回傳碼與呼叫次數與睡眠次數
run() { # 模式 呼叫1 呼叫2 …
  mode="$1"; shift
  d="$work/s"; rm -rf "$d"; mkdir -p "$d"; i=0
  for call in "$@"; do i=$((i + 1)); printf '%s\n%s\n' "${call%%:*}" "${call#*:}" > "$d/$i"; done
  cp "$d/$i" "$d/last"
  : > "$d/sleeps"
  printf '#!/bin/sh\necho "$1" >> "%s/sleeps"\n' "$d" > "$work/sleep.sh"; chmod +x "$work/sleep.sh"
  (
    export SCRIPT_DIR="$d" PATH="$work/bin:$PATH" RUNNER_TEMP="$work" EXPORT_RETRY_SLEEP="$work/sleep.sh"
    . "$here/export-with-retry.sh"
    set -e
    export_with_retry "$mode" -archivePath x >/dev/null 2>&1
  ); code=$?
  calls="$(cat "$d/count")"; sleeps="$(tr '\n' ',' < "$d/sleeps")"
  echo "$code $calls $sleeps"
}

eq "第一次就成功" "$(run upload '0:ok')" "0 1 "
eq "逾時兩次後成功(間隔 60、120 秒)" "$(run upload '70:The request timed out' '70:network connection was lost' '0:ok')" "0 3 60,120,"
eq "逾時三次就放棄(最多 3 次)" "$(run upload '70:timed out' '70:timed out' '70:timed out' '0:ok')" "70 3 60,120,"
eq "非逾時的失敗不重試" "$(run upload '70:error: No profiles for bundle id')" "70 1 "
eq "check 模式也會對逾時重試" "$(run check '70:Connection reset' '0:ok')" "0 2 60,"
eq "重複上傳視為已送達" "$(run upload '70:ITMS-90189 redundant binary upload')" "0 1 "
eq "check 模式不把重複上傳當成功" "$(run check '70:ITMS-90189 redundant binary upload')" "70 1 "
exit "$fail"
