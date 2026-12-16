#!/bin/sh
# 掃 archive(或 .app)確認 App 的身分是預期的環境,且不含另一個環境的識別(ADR-0035:Beta 是另一顆 App)。
# vocaby 沒有後台,所以沒有 purrdr.ios 的 stage 網址掃描;身分掃描取代它。
# 用法:scripts/scan-archive-identity.sh <.xcarchive 或 .app 路徑> <beta|production>
# 預期值不寫死:一律從建置設定讀(scripts/app-environment.sh get;production 對應 Release、beta 對應 Beta)。
# 檢查:
#   (1) App 與每個 .appex 的 Info.plist:bundle id(Widget 是 App id 加 .Widget)、顯示名稱、App Group、URL scheme、環境標記都是預期值;
#   (2) 整個 bundle(含執行檔)裡出現的 bundle id／App Group／URL scheme 字串,只能是預期環境的值(正式的 id 是 Beta id 的前綴,所以逐個字串比對、不用前綴);
#   (3) 正式 build 不得出現「Vocaby Beta」。
# 本機可跑;正式與 Beta 的 workflow 在 archive 後、匯出與上傳之前呼叫它。
set -eu

target="${1:?用法:$0 <.xcarchive 或 .app 路徑> <beta|production>}"
mode="${2:?用法:$0 <.xcarchive 或 .app 路徑> <beta|production>}"
here="$(cd "$(dirname "$0")" && pwd)"

case "$mode" in
  production) config=Release; other=Beta ;;
  beta) config=Beta; other=Release ;;
  *) echo "不認得的模式:$mode(beta|production)" >&2; exit 2 ;;
esac

[ -e "$target" ] || { echo "找不到 $target" >&2; exit 1; }
case "$target" in
  *.xcarchive) root="$target/Products/Applications" ;;
  *) root="$target" ;;
esac
[ -d "$root" ] || { echo "找不到 app 內容:$root" >&2; exit 1; }

get() { sh "$here/app-environment.sh" get "$1" "$2"; }
bundle="$(get VOCABY_BUNDLE_ID "$config")"; group="$(get VOCABY_APP_GROUP "$config")"; scheme="$(get VOCABY_URL_SCHEME "$config")"
display="$(get VOCABY_DISPLAY_NAME "$config")"; environment="$(get VOCABY_APP_ENVIRONMENT "$config")"
other_display="$(get VOCABY_DISPLAY_NAME "$other")"

fail=0
err() { echo "$*" >&2; fail=1; }

# 取 plist 的值(XML 或二進位都行);鍵路徑用 / 分隔,陣列用數字。沒有就印空字串。
plist_value() { # 檔案 路徑
  python3 -I - "$1" "$2" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    value = plistlib.load(f)
for part in sys.argv[2].split("/"):
    try:
        value = value[int(part)] if isinstance(value, list) else value[part]
    except (KeyError, IndexError, ValueError, TypeError):
        value = ""
        break
print(value if isinstance(value, str) else "")
PY
}

expect() { # 說明 實際 預期
  [ "$2" = "$3" ] || err "$1 是「$2」,$mode build 必須是「$3」"
}

# 找 .app(root 本身就是 .app,或 xcarchive 底下的 .app)。
apps="$(find "$root" -maxdepth 1 -name '*.app' -type d)"
if [ -z "$apps" ] && [ -f "$root/Info.plist" ]; then apps="$root"; fi
[ "$(printf '%s\n' "$apps" | grep -c .)" -eq 1 ] || { echo "$root 裡要剛好一個 .app" >&2; exit 1; }
app="$apps"

check_bundle() { # 目錄 預期 bundle id
  p="$1/Info.plist"
  [ -f "$p" ] || { err "$1 沒有 Info.plist"; return; }
  expect "$p 的 CFBundleIdentifier" "$(plist_value "$p" CFBundleIdentifier)" "$2"
  expect "$p 的 CFBundleDisplayName" "$(plist_value "$p" CFBundleDisplayName)" "$display"
  expect "$p 的 VocabyAppGroup" "$(plist_value "$p" VocabyAppGroup)" "$group"
  expect "$p 的 VocabyURLScheme" "$(plist_value "$p" VocabyURLScheme)" "$scheme"
  expect "$p 的 VocabyAppEnvironment" "$(plist_value "$p" VocabyAppEnvironment)" "$environment"
}
check_bundle "$app" "$bundle"
expect "$app/Info.plist 的 CFBundleURLSchemes[0]" "$(plist_value "$app/Info.plist" CFBundleURLTypes/0/CFBundleURLSchemes/0)" "$scheme"
found_extension=0
for appex in "$app"/PlugIns/*.appex; do
  [ -d "$appex" ] || continue
  found_extension=1
  check_bundle "$appex" "$bundle.Widget"
done
[ "$found_extension" -eq 1 ] || err "$app 沒有 Widget extension"

# 整個 bundle 出現的身分字串:逐個比對,只能是預期環境的值。
tokens() { # 規則
  grep -aroEh "$1" "$root" 2>/dev/null | sed 's/\.*$//' | sort -u || true
}
for t in $(tokens 'com\.raychiutw\.Vocaby(\.beta)?(\.Widget)?'); do
  case "$t" in "$bundle"|"$bundle.Widget") ;; *) err "$mode build 含不屬於這個環境的 bundle id:$t" ;; esac
done
for t in $(tokens 'group\.com\.raychiutw\.Vocaby(\.beta)?'); do
  [ "$t" = "$group" ] || err "$mode build 含不屬於這個環境的 App Group:$t"
done
for t in $(tokens 'vocaby(-beta)?://|vocaby-beta'); do
  case "$t" in "$scheme://"|"$scheme") ;; *) err "$mode build 含不屬於這個環境的 URL scheme:$t" ;; esac
done
if grep -arqF "$other_display" "$root" 2>/dev/null && [ "$mode" = production ]; then
  err "正式 build 含「$other_display」"
fi
[ "$fail" -eq 0 ] || exit 1
echo "OK:$root 是 $mode(${bundle}、${group}、${scheme}),不含另一個環境的識別"
