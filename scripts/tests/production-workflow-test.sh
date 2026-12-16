#!/bin/sh
# scripts/check-production-workflow.sh 與 scripts/production-preflight.sh 的守門測試。
# 每個 mutation 都要讓守門轉紅:sh scripts/tests/production-workflow-test.sh
set -u
cd "$(dirname "$0")/../.."
repo="$(pwd)"
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
expect_ok() { name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name(預期通過卻失敗)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
wf=".github/workflows/testflight-production.yml"
check() { sh scripts/check-production-workflow.sh "$1"; }

expect_ok "目前的正式 workflow 通過" check "$wf"

mutate() { name="$1"; script="$2"; sed "$script" "$wf" > "$work/m.yml"
  if cmp -s "$wf" "$work/m.yml"; then bad "mutation 沒有改到任何東西:$name"; return; fi
  expect_fail "mutation:$name" check "$work/m.yml"; }

# 觸發方式與分支
mutate "拿掉手動觸發" 's/^  workflow_dispatch:/  workflow_call:/'
mutate "加上 push 觸發" 's/^  workflow_dispatch:/  push:\
  workflow_dispatch:/'
mutate "加上排程觸發" 's/^  workflow_dispatch:/  schedule:\
  workflow_dispatch:/'
mutate "只在 main 上傳的條件拿掉" "s/github\.ref == 'refs\/heads\/main'/true/"
mutate "非 main 手動觸發不再明確失敗" 's/"\$REF" != "refs\/heads\/main"/false/'

# 發版前檢查與 Release
mutate "拿掉發版前檢查" 's/scripts\/production-preflight\.sh/true/'
mutate "拿掉建立 Release" 's/gh release create/echo skip/'
mutate "Release 說明不取自 CHANGELOG" 's/scripts\/changelog-section\.sh "\$version"/echo x/'
mutate "Release 不指向發版 commit" 's/--target "\$GITHUB_SHA"/--target main/'
mutate "preflight 沒取 tag" '/fetch-tags: true/d'

# 正式身分
mutate "改用 Beta scheme" 's/-scheme Vocaby \\/-scheme "Vocaby Beta" \\/'
mutate "改用 Beta 設定" 's/-configuration Release/-configuration Beta/'
mutate "bundle id 取自 Beta 設定" 's/VOCABY_BUNDLE_ID Release)/VOCABY_BUNDLE_ID Beta)/'
mutate "App Group 取自 Beta 設定" 's/VOCABY_APP_GROUP Release)/VOCABY_APP_GROUP Beta)/'
mutate "TestFlight 等待改指向別的 bundle id" 's/--bundle-id "\$bundle_id"/--bundle-id com.example.x/'
mutate "身分掃描改成 beta 模式" 's/"\$archive_path" production$/"$archive_path" beta/'
mutate "拿掉身分掃描" '/scan-archive-identity\.sh/d'
mutate "混進 Beta 識別(註解以外)" '$a\
          echo vocaby-beta'
mutate "App Group 檢查改用別的值" 's/"\$app_group" != "\$app_group_expected"/"$app_group" != "x"/'
mutate "不檢查 Widget 的 App Group" 's/"\$widget_group" != "\$app_group_expected"/false/'
mutate "workflow 寫死 bundle id" '$a\
          echo com.raychiutw.Vocaby'

# 版本與 build 號
mutate "build 號不是 run id" 's/CURRENT_PROJECT_VERSION="\$GITHUB_RUN_ID"/CURRENT_PROJECT_VERSION=1/'
mutate "覆寫版本號" 's/CURRENT_PROJECT_VERSION="\$GITHUB_RUN_ID"$/CURRENT_PROJECT_VERSION="$GITHUB_RUN_ID" MARKETING_VERSION=9.9.9/'

# 重試與沿用 archive
mutate "上傳不經逾時重試" 's/export_with_retry upload \\/xcodebuild -exportArchive \\/'
mutate "簽章檢查匯出不經逾時重試" 's/export_with_retry check \\/xcodebuild -exportArchive \\/'
mutate "拿掉重跑時取回 archive" 's/actions\/download-artifact@/actions\/noop@/'
mutate "沿用 archive 時仍重新編譯" "s/steps\.reuse\.outputs\.reused != 'true'/true/"
mutate "不保存 archive" 's/Vocaby-archive-\${{ github.run_id }}/x/'
mutate "拿掉 TestFlight 等待" 's/tools\/wait_for_testflight\.rb/true/'

# 「CI 已通過」要以 PR head 查:ci.yml 只在 pull_request 觸發、記的是 PR head,用合併 commit 的 SHA 永遠查不到。
mutate "CI 查詢改回用合併 commit 的 SHA" 's/head_sha=\$head/head_sha=$SHA/g'
mutate "CI 查詢沒限定 pull_request 事件" 's/&event=pull_request//g'
mutate "不取合併 commit 的第二個 parent" 's/parents\[1\]\.sha/parents[0].sha/'
mutate "CI 未通過時不再重跑(拿掉退路)" "s/needs\.check\.outputs\.tested != 'true'/false/"

# 掃描排在匯出之後也要擋
grep -v 'scripts/scan-archive-identity.sh "\$archive_path" production' "$wf" > "$work/late.yml"
printf '%s\n' '          scripts/scan-archive-identity.sh "$archive_path" production' >> "$work/late.yml"
expect_fail "mutation:掃描排在匯出之後" check "$work/late.yml"

# 追加的不變式
mutate "checkout 指定 ref" 's/^          fetch-depth: 0/          fetch-depth: 0\
          ref: main/'
mutate "github-release 的 checkout 指定 ref" 's/^      - uses: actions\/checkout@\(.*\)$/      - uses: actions\/checkout@\1\
        with:\
          ref: main/'
mutate "Archive 步驟容錯(continue-on-error)" 's/^        id: archive$/        id: archive\
        continue-on-error: true/'
mutate "掃描步驟容錯" 's/^      - name: 驗證 archive 身分與版本$/      - name: 驗證 archive 身分與版本\
        continue-on-error: true/'
mutate "|| true 吞掉失敗" 's/^          set -euo pipefail$/          set -euo pipefail\
          false || true/'
mutate "機密放在 job 層" 's/^    environment: testflight$/    environment: testflight\
    env:\
      ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}/'
mutate "機密不在步驟 env(私鑰拿掉)" 's/ASC_PRIVATE_KEY: \${{ secrets\.ASC_PRIVATE_KEY }}/ASC_PRIVATE_KEY: x/'
mutate "concurrency 取消進行中的上傳" 's/cancel-in-progress: false/cancel-in-progress: true/'
mutate "正式沒有自己的 concurrency group" 's/group: vocaby-testflight-production/group: vocaby-testflight/'
mutate "git diff 沒有 --no-renames" '$a\
          git diff --name-only a b'
mutate "action 沒釘 SHA" 's/actions\/upload-artifact@[0-9a-f]\{40\}/actions\/upload-artifact@v7/'

# preflight(在暫存 clone 裡跑,造出各種 tag 與 CHANGELOG 情境)。這需要已 commit 的內容與 tag。
version="$(sh scripts/marketing-version.sh HEAD)"
git clone -q "$repo" "$work/clone" && cd "$work/clone" && git config user.email t@t && git config user.name t
git tag -d v2.0.0 >/dev/null 2>&1; git tag v2.0.0 "$(git rev-list --max-parents=0 HEAD | tail -1)" 2>/dev/null
export PREFLIGHT_SKIP_RELEASE_LOOKUP=1
pf() { sh scripts/production-preflight.sh; }
expect_ok "preflight:目前版本($version)可以開跑" pf
printf '# Changelog\n\n## 0.0.1\n\n- 舊的\n' > "$work/CHANGELOG.md"
expect_fail "preflight:CHANGELOG 沒有這個版本" env PREFLIGHT_CHANGELOG="$work/CHANGELOG.md" sh scripts/production-preflight.sh
printf '# Changelog\n\n## %s\n\n' "$version" > "$work/empty.md"
expect_fail "preflight:CHANGELOG 段落是空的" env PREFLIGHT_CHANGELOG="$work/empty.md" sh scripts/production-preflight.sh
git tag "v$version"
expect_fail "preflight:tag 已存在" pf
git tag -d "v$version" >/dev/null
git tag v99.0.0
expect_fail "preflight:版本沒有比最近的 tag 新" pf
git tag -d v99.0.0 >/dev/null
# 版本不一致(只改 VERSION 檔)
echo 9.9.9 > VERSION; git commit -qam "bump VERSION only"
expect_fail "preflight:VERSION 與 MARKETING_VERSION 不一致" pf
git reset -q --hard HEAD~1
# 身分設定錯(Release 的環境標記是 beta)
sed 's/VOCABY_APP_ENVIRONMENT = production/VOCABY_APP_ENVIRONMENT = beta/' Config/Production.xcconfig > Config/p && mv Config/p Config/Production.xcconfig; git commit -qam "bad env"
expect_fail "preflight:Release 的環境標記是 beta" pf
exit "$fail"
