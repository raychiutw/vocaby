#!/bin/sh
# scripts/scan-archive-identity.sh 的守門測試:sh scripts/tests/scan-archive-identity-test.sh
# 用造出來的 .app 驗證:正確的過、混入另一個環境的識別就擋(每個 mutation 都必須轉紅)。
set -u
cd "$(dirname "$0")/../.."
repo="$(pwd)"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
expect_ok() { name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name(預期通過卻失敗)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }
scan() { sh "$repo/scripts/scan-archive-identity.sh" "$@"; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
envget() { sh "$repo/scripts/app-environment.sh" get "$1" "$2"; }

plist() { # 檔案 bundle id、group、scheme、顯示名稱、環境
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleDisplayName</key><string>$5</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>$4</string></array></dict></array>
<key>VocabyAppGroup</key><string>$3</string>
<key>VocabyURLScheme</key><string>$4</string>
<key>VocabyAppEnvironment</key><string>$6</string>
</dict></plist>
PL
}
# 造一個 .app:環境名稱 Release|Beta
make_app() { # 目錄 設定
  d="$1"; c="$2"; rm -rf "$d"
  b="$(envget VOCABY_BUNDLE_ID "$c")"; g="$(envget VOCABY_APP_GROUP "$c")"; s="$(envget VOCABY_URL_SCHEME "$c")"
  n="$(envget VOCABY_DISPLAY_NAME "$c")"; e="$(envget VOCABY_APP_ENVIRONMENT "$c")"
  plist "$d/Info.plist" "$b" "$g" "$s" "$n" "$e"
  plist "$d/PlugIns/VocabyWidget.appex/Info.plist" "$b.Widget" "$g" "$s" "$n" "$e"
  printf 'binary group=%s end' "$g" > "$d/Vocaby"
}
prod="$work/Prod.app"; beta="$work/Beta.app"
make_app "$prod" Release; make_app "$beta" Beta

expect_ok "正式 .app 過正式掃描" scan "$prod" production
expect_ok "Beta .app 過 Beta 掃描" scan "$beta" beta
expect_fail "正式 .app 不能當 Beta" scan "$prod" beta
expect_fail "Beta .app 不能當正式" scan "$beta" production
expect_fail "不認得的模式" scan "$prod" qa
expect_fail "不存在的路徑" scan "$work/none.app" production

# archive 結構
mkdir -p "$work/P.xcarchive/Products/Applications"; cp -R "$prod" "$work/P.xcarchive/Products/Applications/Vocaby.app"
expect_ok "正式 .xcarchive 過掃描" scan "$work/P.xcarchive" production

# 共用:改一個副本再掃,必須轉紅
mut() { # 說明 模式 來源 檔案(相對 .app) sed
  rm -rf "$work/mut.app"; cp -R "$3" "$work/mut.app"
  sed "$5" "$work/mut.app/$4" > "$work/mut.new"; mv "$work/mut.new" "$work/mut.app/$4"
  expect_fail "mutation:$1" scan "$work/mut.app" "$2"
}
bundle_p="$(envget VOCABY_BUNDLE_ID Release)"; group_p="$(envget VOCABY_APP_GROUP Release)"
bundle_b="$(envget VOCABY_BUNDLE_ID Beta)"; group_b="$(envget VOCABY_APP_GROUP Beta)"

# 正式 build 不得含 Beta 識別
mut "正式 App 的 bundle id 是 Beta 的" production "$prod" Info.plist "s/<string>$bundle_p<\/string>/<string>$bundle_b<\/string>/"
mut "正式 Widget 的 bundle id 是 Beta 的" production "$prod" PlugIns/VocabyWidget.appex/Info.plist "s/<string>$bundle_p.Widget<\/string>/<string>$bundle_b.Widget<\/string>/"
mut "正式 Widget 的 App Group 是 Beta 的" production "$prod" PlugIns/VocabyWidget.appex/Info.plist "s/$group_p/$group_b/"
mut "正式 App 的 App Group 是 Beta 的" production "$prod" Info.plist "s/<key>VocabyAppGroup<\/key><string>$group_p/<key>VocabyAppGroup<\/key><string>$group_b/"
mut "正式 App 的環境標記是 beta" production "$prod" Info.plist 's/<string>production<\/string>/<string>beta<\/string>/'
mut "正式 App 的 URL scheme 是 vocaby-beta" production "$prod" Info.plist 's/<string>vocaby<\/string>/<string>vocaby-beta<\/string>/g'
mut "正式 App 的顯示名稱是 Vocaby Beta" production "$prod" Info.plist 's/<key>CFBundleDisplayName<\/key><string>Vocaby</<key>CFBundleDisplayName<\/key><string>Vocaby Beta</'
mut "正式執行檔裡出現 Beta App Group" production "$prod" Vocaby "s/group=$group_p/group=$group_b/"
mut "正式執行檔裡出現 Beta scheme" production "$prod" Vocaby 's/end/vocaby-beta/'
mut "正式 App 缺環境標記" production "$prod" Info.plist 's/VocabyAppEnvironment/Other/'

# Beta build 必須是 Beta 識別,且不得含正式 App Group
mut "Beta App 的 bundle id 是正式的" beta "$beta" Info.plist "s/<string>$bundle_b<\/string>/<string>$bundle_p<\/string>/"
mut "Beta Widget 的 bundle id 是正式的" beta "$beta" PlugIns/VocabyWidget.appex/Info.plist "s/<string>$bundle_b.Widget<\/string>/<string>$bundle_p.Widget<\/string>/"
mut "Beta Widget 的 App Group 是正式的" beta "$beta" PlugIns/VocabyWidget.appex/Info.plist "s/$group_b/$group_p/"
mut "Beta App 的 App Group 是正式的" beta "$beta" Info.plist "s/<key>VocabyAppGroup<\/key><string>$group_b/<key>VocabyAppGroup<\/key><string>$group_p/"
mut "Beta App 的環境標記是 production" beta "$beta" Info.plist 's/<string>beta<\/string>/<string>production<\/string>/'
mut "Beta App 的 URL scheme 是 vocaby" beta "$beta" Info.plist 's/<string>vocaby-beta<\/string>/<string>vocaby<\/string>/g'
mut "Beta App 的顯示名稱是 Vocaby" beta "$beta" Info.plist 's/<string>Vocaby Beta<\/string>/<string>Vocaby<\/string>/'
mut "Beta 執行檔裡出現正式 App Group" beta "$beta" Vocaby "s/group=$group_b/group=$group_p/"
mut "Beta 執行檔裡出現正式 bundle id" beta "$beta" Vocaby "s/end/$bundle_p.Widget/"
exit "$fail"
