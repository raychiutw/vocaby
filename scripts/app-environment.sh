#!/bin/sh
# App 身分(正式／Beta)的建置設定與守門(照 purrdr.ios 的 app-environment.sh,ADR-0026、ADR-0035;vocaby 沒有後台,所以沒有 stage 網址)。
#
# 身分(bundle id、App Group、URL scheme、顯示名稱、環境標記)只定義在 Config/Production.xcconfig 與 Config/Beta.xcconfig:
#   Debug、Release → Production.xcconfig;Beta → Beta.xcconfig(專案層的建置設定掛上去)。
#   專案檔、Info.plist、entitlements、程式碼與 workflow 都不得寫死,一律引用建置設定或從它讀(check-all 守門)。
#
# 用法:
#   scripts/app-environment.sh get <VOCABY_*> <Debug|Release|Beta>   印出該設定的值(workflow 取 bundle id、App Group 用,不寫死)
#   scripts/app-environment.sh check-all                             以下全部檢查
#   scripts/app-environment.sh check-bindings|check-production|check-beta|check-project|check-sources
#
# 測試可用環境變數 VOCABY_ROOT 指向另一份專案樹。
set -eu

root="${VOCABY_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
project="$root/Vocaby.xcodeproj/project.pbxproj"
keys="VOCABY_BUNDLE_ID VOCABY_APP_GROUP VOCABY_URL_SCHEME VOCABY_DISPLAY_NAME VOCABY_APP_ENVIRONMENT"
fail=0
err() { echo "$*" >&2; fail=1; }

# 專案層建置設定(Debug／Release／Beta)掛的 xcconfig 檔名:「設定名稱 檔名」每行一筆。
bindings() {
  awk '
    /isa = XCBuildConfiguration;/ { inside = 1; ref = ""; next }
    inside && /baseConfigurationReference = / { ref = $0; sub(/.*baseConfigurationReference = /, "", ref); sub(/ .*/, "", ref); sub(/;.*/, "", ref) }
    inside && /^\t\t\tname = / { name = $0; sub(/^\t\t\tname = /, "", name); sub(/;.*/, "", name); if (ref != "") print name, ref; inside = 0 }
  ' "$project" | while read -r name ref; do
    file="$(grep -E "^[[:space:]]+$ref /\*.*isa = PBXFileReference" "$project" | sed -n 's/.*path = \([^;]*\);.*/\1/p' | head -1)"
    echo "$name ${file:-?}"
  done
}

xcconfig_for() { # 設定名稱
  found="$(bindings | awk -v want="$1" '$1 == want { print $2 }')"
  if [ "$(printf '%s\n' "$found" | grep -c .)" -ne 1 ]; then
    echo "$1 設定沒有剛好一個 xcconfig(專案層的 baseConfigurationReference):${found:-沒有}" >&2
    return 1
  fi
  printf '%s\n' "$found"
}

value_in() { # 檔名 key
  v="$(grep -E "^$2[[:space:]]*=" "$root/Config/$1" 2>/dev/null | sed 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//' || true)"
  if [ "$(printf '%s\n' "$v" | grep -c .)" -ne 1 ]; then
    echo "Config/$1 找不到唯一一筆 $2" >&2
    return 1
  fi
  printf '%s\n' "$v"
}

get() { # key 設定名稱
  case " $keys " in *" $1 "*) ;; *) echo "不認得的 key:$1" >&2; return 2 ;; esac
  case "$2" in Debug|Release|Beta) ;; *) echo "不認得的設定:$2(Debug|Release|Beta)" >&2; return 2 ;; esac
  value_in "$(xcconfig_for "$2")" "$1"
}

check_bindings() {
  for pair in "Debug Production.xcconfig" "Release Production.xcconfig" "Beta Beta.xcconfig"; do
    set -- $pair
    actual="$(xcconfig_for "$1" 2>&1)" || { err "$actual"; continue; }
    [ "$actual" = "$2" ] || err "$1 設定掛的是 $actual,必須是 $2(Beta 識別只在 Beta 設定、上架版不得用它)"
  done
}

check_production() {
  for k in $keys; do value_in Production.xcconfig "$k" >/dev/null 2>&1 || err "Config/Production.xcconfig 缺少 $k(或重複)"; done
  [ "$fail" -eq 0 ] || return 0
  [ "$(value_in Production.xcconfig VOCABY_APP_ENVIRONMENT)" = production ] || err "Production 的 VOCABY_APP_ENVIRONMENT 必須是 production(ADR-0026)"
  for k in $keys; do
    if value_in Production.xcconfig "$k" | grep -qi beta; then err "Production 的 $k 含 beta:上架版不得含 Beta 識別(ADR-0035)"; fi
  done
}

check_beta() {
  for k in $keys; do value_in Beta.xcconfig "$k" >/dev/null 2>&1 || err "Config/Beta.xcconfig 缺少 $k(或重複)"; done
  [ "$fail" -eq 0 ] || return 0
  p() { value_in Production.xcconfig "$1" 2>/dev/null || true; }
  b() { value_in Beta.xcconfig "$1"; }
  [ "$(b VOCABY_APP_ENVIRONMENT)" = beta ] || err "Beta 的 VOCABY_APP_ENVIRONMENT 必須是 beta"
  [ "$(b VOCABY_BUNDLE_ID)" = "$(p VOCABY_BUNDLE_ID).beta" ] || err "Beta 的 bundle id 必須是正式 id 加 .beta(Widget 才會是 .beta.Widget)"
  [ "$(b VOCABY_APP_GROUP)" = "$(p VOCABY_APP_GROUP).beta" ] || err "Beta 的 App Group 必須是正式 App Group 加 .beta"
  [ "$(b VOCABY_URL_SCHEME)" = "$(p VOCABY_URL_SCHEME)-beta" ] || err "Beta 的 URL scheme 必須是正式 scheme 加 -beta"
  [ "$(b VOCABY_DISPLAY_NAME)" = "$(p VOCABY_DISPLAY_NAME) Beta" ] || err "Beta 的顯示名稱必須是正式名稱加 ' Beta'"
}

# 專案檔:身分不得寫死;App 的 bundle id 是 $(VOCABY_BUNDLE_ID),Widget 是 $(VOCABY_BUNDLE_ID).Widget(必須以 App id 為前綴)。
check_project() {
  if grep -nE '^[[:space:]]*VOCABY_[A-Z_]+ = ' "$project" >/dev/null; then err "專案檔定義了 VOCABY_* 設定:身分只能在 Config/*.xcconfig"; fi
  if grep -nE 'group\.com\.|vocaby-beta|com\.raychiutw\.Vocaby\.' "$project" >/dev/null; then err "專案檔寫死了 App Group 或 bundle id:身分只能在 Config/*.xcconfig"; fi
  ids="$(grep 'PRODUCT_BUNDLE_IDENTIFIER' "$project" | sed 's/^[[:space:]]*//' | sort | uniq -c | sed 's/^ *//')"
  want='3 PRODUCT_BUNDLE_IDENTIFIER = "$(VOCABY_BUNDLE_ID)";
3 PRODUCT_BUNDLE_IDENTIFIER = "$(VOCABY_BUNDLE_ID).Widget";
3 PRODUCT_BUNDLE_IDENTIFIER = com.raychiutw.VocabyTests;
3 PRODUCT_BUNDLE_IDENTIFIER = com.raychiutw.VocabyUITests;'
  # 各 3 個設定(Debug／Release／Beta);用排序後整段比對,多一筆或少一筆都紅。
  if [ "$(printf '%s\n' "$ids" | sort)" != "$(printf '%s\n' "$want" | sort)" ]; then
    err "PRODUCT_BUNDLE_IDENTIFIER 不是預期的組合(App 與 Widget 各 3 個設定、引用 \$(VOCABY_BUNDLE_ID)):
$ids"
  fi
}

# plist 的某個鍵,下一行的 <string> 必須是指定的建置設定變數。
plist_binds() { # 檔案 鍵 變數
  grep -A1 "<key>$2</key>" "$1" 2>/dev/null | grep -qF "<string>\$($3)</string>" || err "$1 的 $2 必須是 \$($3)"
}

check_sources() {
  for f in "$root"/Vocaby "$root"/VocabyWidget; do
    if grep -rnE --include='*.swift' --include='*.plist' --include='*.entitlements' 'group\.com\.|com\.raychiutw\.Vocaby|vocaby(-beta)?://|== "vocaby' "$f" >&2; then
      err "$f 寫死了 App Group、bundle id 或 URL scheme:一律從 Info.plist(VocabyIdentity)讀"
    fi
  done
  for plist in Vocaby/Info.plist VocabyWidget/Info.plist; do
    f="$root/$plist"
    plist_binds "$f" CFBundleDisplayName VOCABY_DISPLAY_NAME
    plist_binds "$f" VocabyAppGroup VOCABY_APP_GROUP
    plist_binds "$f" VocabyURLScheme VOCABY_URL_SCHEME
    plist_binds "$f" VocabyAppEnvironment VOCABY_APP_ENVIRONMENT
  done
  plist_binds "$root/Vocaby/Info.plist" CFBundleURLName PRODUCT_BUNDLE_IDENTIFIER
  grep -A3 '<key>CFBundleURLSchemes</key>' "$root/Vocaby/Info.plist" | grep -qF '<string>$(VOCABY_URL_SCHEME)</string>' || err "Vocaby/Info.plist 的 CFBundleURLSchemes 必須是 \$(VOCABY_URL_SCHEME)"
  for ent in Vocaby/Vocaby.entitlements VocabyWidget/VocabyWidget.entitlements; do
    grep -qF '<string>$(VOCABY_APP_GROUP)</string>' "$root/$ent" || err "$ent 的 App Group 必須是 \$(VOCABY_APP_GROUP)"
  done
  # workflow 的身分一律用 get 從建置設定取,不寫死。
  if grep -rnE 'com\.raychiutw|group\.com\.' "$root/.github" >&2; then err ".github 寫死了 bundle id 或 App Group:用 scripts/app-environment.sh get 取"; fi
}

case "${1:?用法:$0 <get|check-all|check-bindings|check-production|check-beta|check-project|check-sources>}" in
  get) get "${2:?用法:$0 get <VOCABY_*> <設定>}" "${3:?用法:$0 get <VOCABY_*> <設定>}" ;;
  check-bindings) check_bindings ;;
  check-production) check_production ;;
  check-beta) check_beta ;;
  check-project) check_project ;;
  check-sources) check_sources ;;
  check-all) check_bindings; check_production; check_beta; check_project; check_sources ;;
  *) echo "不認得的子命令:$1" >&2; exit 2 ;;
esac
exit "$fail"
