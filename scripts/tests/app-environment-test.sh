#!/bin/sh
# scripts/app-environment.sh 的守門測試:sh scripts/tests/app-environment-test.sh
# 每個 mutation 都必須讓守門轉紅,證明斷言不是恆真:
# 把 Release 的環境標記改成 beta、把 Beta 身分寫死進程式碼或專案檔、把 Beta 值混進 Production 設定……
set -u
cd "$(dirname "$0")/../.."
repo="$(pwd)"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
eq() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1(預期「$3」,實得「$2」)"; fi; }
expect_ok() { name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name(預期通過卻失敗)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
env_sh() { sh "$repo/scripts/app-environment.sh" "$@"; }

# 複製一份最小的專案樹,讓 mutation 不動到真正的檔案。
fresh() { # 目錄名稱
  d="$work/$1"; rm -rf "$d"; mkdir -p "$d/Vocaby.xcodeproj" "$d/.github/workflows"
  cp -R "$repo/Config" "$d/Config"
  cp "$repo/Vocaby.xcodeproj/project.pbxproj" "$d/Vocaby.xcodeproj/"
  cp -R "$repo/Vocaby" "$d/Vocaby"; cp -R "$repo/VocabyWidget" "$d/VocabyWidget"
  cp "$repo"/.github/workflows/*.yml "$d/.github/workflows/"
  printf '%s' "$d"
}
mut() { # 說明 檔案(相對) sed 腳本
  d="$(fresh m)"; sed "$3" "$d/$2" > "$d/$2.new"; mv "$d/$2.new" "$d/$2"
  if cmp -s "$d/$2" "$repo/$2"; then bad "mutation 沒有改到任何東西:$1"; return; fi
  expect_fail "mutation:$1" env VOCABY_ROOT="$d" sh "$repo/scripts/app-environment.sh" check-all
}

# 1. 目前的專案
expect_ok "目前的專案通過全部檢查" env_sh check-all
eq "Release 環境" "$(env_sh get VOCABY_APP_ENVIRONMENT Release)" "production"
eq "Debug 環境" "$(env_sh get VOCABY_APP_ENVIRONMENT Debug)" "production"
eq "Beta 環境" "$(env_sh get VOCABY_APP_ENVIRONMENT Beta)" "beta"
eq "Release bundle id" "$(env_sh get VOCABY_BUNDLE_ID Release)" "com.raychiutw.Vocaby"
eq "Beta bundle id" "$(env_sh get VOCABY_BUNDLE_ID Beta)" "com.raychiutw.Vocaby.beta"
eq "Release App Group" "$(env_sh get VOCABY_APP_GROUP Release)" "group.com.raychiutw.Vocaby"
eq "Beta App Group" "$(env_sh get VOCABY_APP_GROUP Beta)" "group.com.raychiutw.Vocaby.beta"
eq "Beta URL scheme" "$(env_sh get VOCABY_URL_SCHEME Beta)" "vocaby-beta"
eq "Beta 顯示名稱" "$(env_sh get VOCABY_DISPLAY_NAME Beta)" "Vocaby Beta"
expect_fail "不認得的設定名稱" env_sh get VOCABY_BUNDLE_ID QA
expect_fail "不認得的 key" env_sh get NOPE Beta

# 2. mutation:Production 設定(Debug、Release 共用)
mut "Release 的環境標記改成 beta" Config/Production.xcconfig 's/VOCABY_APP_ENVIRONMENT = production/VOCABY_APP_ENVIRONMENT = beta/'
mut "Production 的 bundle id 帶 .beta" Config/Production.xcconfig 's/VOCABY_BUNDLE_ID = com.raychiutw.Vocaby/VOCABY_BUNDLE_ID = com.raychiutw.Vocaby.beta/'
mut "Production 的 App Group 帶 .beta" Config/Production.xcconfig 's/^VOCABY_APP_GROUP = .*/VOCABY_APP_GROUP = group.com.raychiutw.Vocaby.beta/'
mut "Production 的顯示名稱是 Vocaby Beta" Config/Production.xcconfig 's/^VOCABY_DISPLAY_NAME = .*/VOCABY_DISPLAY_NAME = Vocaby Beta/'
mut "Production 的 URL scheme 是 vocaby-beta" Config/Production.xcconfig 's/^VOCABY_URL_SCHEME = .*/VOCABY_URL_SCHEME = vocaby-beta/'
mut "Production 漏設 App Group" Config/Production.xcconfig '/VOCABY_APP_GROUP/d'

# 3. mutation:Beta 設定
mut "Beta 的環境標記改成 production" Config/Beta.xcconfig 's/VOCABY_APP_ENVIRONMENT = beta/VOCABY_APP_ENVIRONMENT = production/'
mut "Beta 的 bundle id 改成正式的" Config/Beta.xcconfig 's/^VOCABY_BUNDLE_ID = .*/VOCABY_BUNDLE_ID = com.raychiutw.Vocaby/'
mut "Beta 的 App Group 改成正式的" Config/Beta.xcconfig 's/^VOCABY_APP_GROUP = .*/VOCABY_APP_GROUP = group.com.raychiutw.Vocaby/'
mut "Beta 的 URL scheme 改成 vocaby" Config/Beta.xcconfig 's/^VOCABY_URL_SCHEME = .*/VOCABY_URL_SCHEME = vocaby/'
mut "Beta 的顯示名稱改成 Vocaby" Config/Beta.xcconfig 's/^VOCABY_DISPLAY_NAME = .*/VOCABY_DISPLAY_NAME = Vocaby/'

# 4. mutation:專案檔(哪個設定用哪份 xcconfig、身分不得寫死在專案檔)
mut "Release 改用 Beta.xcconfig" Vocaby.xcodeproj/project.pbxproj '/\/\* Release \*\/ = {/,/name = Release;/ s/baseConfigurationReference = 300000000000000000000101/baseConfigurationReference = 300000000000000000000102/'
mut "Beta 改用 Production.xcconfig" Vocaby.xcodeproj/project.pbxproj '/\/\* Beta \*\/ = {/,/name = Beta;/ s/baseConfigurationReference = 300000000000000000000102/baseConfigurationReference = 300000000000000000000101/'
mut "App 的 bundle id 寫死在專案檔" Vocaby.xcodeproj/project.pbxproj 's/PRODUCT_BUNDLE_IDENTIFIER = "\$(VOCABY_BUNDLE_ID)";/PRODUCT_BUNDLE_IDENTIFIER = com.raychiutw.Vocaby;/'
mut "Widget 的 bundle id 不是 App id 加 .Widget" Vocaby.xcodeproj/project.pbxproj 's/PRODUCT_BUNDLE_IDENTIFIER = "\$(VOCABY_BUNDLE_ID)\.Widget";/PRODUCT_BUNDLE_IDENTIFIER = com.raychiutw.Other.Widget;/'
mut "專案檔寫死 Beta 識別" Vocaby.xcodeproj/project.pbxproj 's/SWIFT_VERSION = 5.0;/SWIFT_VERSION = 5.0; VOCABY_APP_GROUP = group.com.raychiutw.Vocaby.beta;/'

# 5. mutation:程式碼與 plist 不得寫死身分(全面掃描)
mut "程式碼寫死 App Group" Vocaby/Services/WidgetSnapshotWriter.swift 's/^struct WidgetSnapshotWriter {/let hardcodedGroup = "group.com.raychiutw.Vocaby"\
struct WidgetSnapshotWriter {/'
mut "通知的 deep link 寫死 scheme" Vocaby/Services/NotificationScheduler.swift 's/static let reminderRequestIdentifiers/static let legacyURL = URL(string: "vocaby:\/\/today")!\
    static let reminderRequestIdentifiers/'
mut "Widget 的 deep link 寫死 scheme" VocabyWidget/VocabyWidget.swift 's/widgetURL(VocabyIdentity.url("today"))/widgetURL(URL(string: "vocaby:\/\/today"))/'
mut "App 的 entitlements 寫死 App Group" Vocaby/Vocaby.entitlements 's/\$(VOCABY_APP_GROUP)/group.com.raychiutw.Vocaby/'
mut "Widget 的 entitlements 寫死 App Group" VocabyWidget/VocabyWidget.entitlements 's/\$(VOCABY_APP_GROUP)/group.com.raychiutw.Vocaby/'
mut "App 的 Info.plist 寫死 App Group" Vocaby/Info.plist 's/\$(VOCABY_APP_GROUP)/group.com.raychiutw.Vocaby/'
mut "Widget 的 Info.plist 缺 App Group 鍵" VocabyWidget/Info.plist 's/VocabyAppGroup/Other/'
mut "App 的 Info.plist 寫死 URL scheme" Vocaby/Info.plist 's/<string>\$(VOCABY_URL_SCHEME)<\/string>/<string>vocaby<\/string>/'
mut "App 的 Info.plist 寫死顯示名稱" Vocaby/Info.plist 's/<string>\$(VOCABY_DISPLAY_NAME)<\/string>/<string>Vocaby<\/string>/'
mut "App 的 Info.plist 寫死環境標記" Vocaby/Info.plist 's/<string>\$(VOCABY_APP_ENVIRONMENT)<\/string>/<string>production<\/string>/'

# 6. mutation:workflow 不得寫死身分(身分只來自建置設定)
mut "正式 workflow 寫死 bundle id" .github/workflows/testflight-production.yml '$a\
          echo com.raychiutw.Vocaby'
mut "Beta workflow 寫死 App Group" .github/workflows/testflight-beta.yml '$a\
          echo group.com.raychiutw.Vocaby.beta'
exit "$fail"
