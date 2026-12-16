#!/bin/sh
# scripts/check-beta-workflow.sh 的守門測試。每個 mutation 都要讓守門轉紅:sh scripts/tests/beta-workflow-test.sh
set -u
cd "$(dirname "$0")/../.."
fail=0
pass() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }
expect_ok() { name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name(預期通過卻失敗)"; fi; }
expect_fail() { name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name(預期失敗卻通過)"; else pass "$name"; fi; }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
wf=".github/workflows/testflight-beta.yml"
check() { sh scripts/check-beta-workflow.sh "$1"; }

expect_ok "目前的 Beta workflow 通過" check "$wf"

mutate() { name="$1"; script="$2"; sed "$script" "$wf" > "$work/m.yml"
  if cmp -s "$wf" "$work/m.yml"; then bad "mutation 沒有改到任何東西:$name"; return; fi
  if ! ruby -ryaml -e 'YAML.safe_load(File.read(ARGV[0]))' "$work/m.yml" 2>/dev/null; then bad "mutation 不是合法 YAML(紅燈會是假的):$name"; return; fi
  expect_fail "mutation:$name" check "$work/m.yml"; }

# 觸發方式
mutate "改成不在 main 觸發" 's/branches: \[main\]/branches: [develop]/'
mutate "加上手動觸發" 's/^  push:/  workflow_dispatch:\
  push:/'
mutate "加上 pull_request 觸發" 's/^  push:/  pull_request:\
  push:/'
mutate "改用 paths 篩選" 's/paths-ignore:/paths:/'
mutate "paths-ignore 少了 docs/**" "/- 'docs\/\*\*'/d"
mutate "paths-ignore 少了 **/*.md" "/- '\*\*\/\*\.md'/d"
mutate "paths-ignore 多一項" "s/- 'docs\/\*\*'/- 'docs\/**'\\
      - 'Content\/**'/"
mutate "拿掉 paths-ignore" "/paths-ignore:/,/- 'docs\/\*\*'/d"
mutate "只在 main 上傳的條件拿掉" "s/github\.ref == 'refs\/heads\/main'/true/"

# Beta 身分
mutate "archive 改回正式 scheme" 's/-scheme "Vocaby Beta"/-scheme Vocaby/'
mutate "archive 改回 Release 設定" 's/-configuration Beta/-configuration Release/'
mutate "Beta bundle id 取自 Release 設定" 's/VOCABY_BUNDLE_ID Beta)/VOCABY_BUNDLE_ID Release)/'
mutate "Beta App Group 取自 Release 設定" 's/VOCABY_APP_GROUP Beta)/VOCABY_APP_GROUP Release)/'
mutate "身分掃描改成 production 模式" 's/"\$archive_path" beta$/"$archive_path" production/'
mutate "拿掉身分掃描" '/scan-archive-identity\.sh/d'
mutate "TestFlight 等待指向別的 bundle id" 's/--bundle-id "\$beta_bundle_id"/--bundle-id com.example.x/'
mutate "App Group 檢查改用別的值" 's/"\$found" != "\$beta_app_group"/"$found" != "x"/'
mutate "不檢查 Widget 的 App Group" 's/for found in "\$app_group" "\$widget_group"/for found in "$app_group"/'
mutate "workflow 寫死 bundle id" 's/^          set -euo pipefail$/          set -euo pipefail\
          echo com.raychiutw.Vocaby.beta/'
mutate "workflow 寫死 App Group" 's/^          set -euo pipefail$/          set -euo pipefail\
          echo group.com.raychiutw.Vocaby.beta/'

# 版本與 build 號
mutate "拿掉 beta 版本號計算" 's/scripts\/beta-version\.sh HEAD)"$/echo 1.0.0)"/'
mutate "拿掉 MARKETING_VERSION 覆寫" '/MARKETING_VERSION="\$beta_version"/d'
mutate "MARKETING_VERSION 寫死" 's/MARKETING_VERSION="\$beta_version"/MARKETING_VERSION=2.0.1/'
mutate "checkout 沒取完整歷史" '/fetch-depth: 0/d'
mutate "checkout 沒取 tag" '/fetch-tags: true/d'
mutate "拿掉 archive 後的版本核對" 's/CFBundleShortVersionString raw/CFBundleVersion raw/;s/CFBundleShortVersionString/CFBundleVersion/'
mutate "拿掉版本不符的失敗訊息" 's/必須是 \$beta_version/必須是 x/'
mutate "改寫專案檔版本號" 's/^          set -euo pipefail$/          set -euo pipefail\
          sed -i "" s\/2.0.1\/2.0.9\/ Vocaby.xcodeproj\/project.pbxproj/'
mutate "build 號不是 run id" 's/CURRENT_PROJECT_VERSION="\$GITHUB_RUN_ID"/CURRENT_PROJECT_VERSION=1/'

# 不建 Release、不跑正式發版檢查
mutate "加上 GitHub Release" 's/^          set -euo pipefail$/          set -euo pipefail\
          gh release create v1/'
mutate "混進發版前檢查" 's/^          set -euo pipefail$/          set -euo pipefail\
          scripts\/production-preflight.sh/'

# 重試與沿用 archive
mutate "上傳不經逾時重試" 's/export_with_retry upload \\/xcodebuild -exportArchive \\/'
mutate "簽章檢查匯出不經逾時重試" 's/export_with_retry check \\/xcodebuild -exportArchive \\/'
mutate "不引入重試函式" 's/^\(  *\)\. scripts\/export-with-retry\.sh/\1true/'
mutate "拿掉重跑時取回 archive" 's/actions\/download-artifact@/actions\/noop@/'
mutate "沿用 archive 時仍重新編譯" "s/steps\.reuse\.outputs\.reused != 'true'/true/"
mutate "不保存 archive" 's/VocabyBeta-archive-\${{ github.run_id }}/x/'
mutate "archive 保留太久" 's/retention-days: 2/retention-days: 90/'
mutate "拿掉 TestFlight 等待" 's/tools\/wait_for_testflight\.rb/true/'
mutate "拿掉 dSYM 保留" 's/actions\/upload-artifact@/actions\/noop@/'

# 掃描排在匯出之後也要擋
grep -v 'scripts/scan-archive-identity.sh "\$archive_path" beta' "$wf" > "$work/late.yml"
printf '%s\n' '          scripts/scan-archive-identity.sh "$archive_path" beta' >> "$work/late.yml"
expect_fail "mutation:掃描排在匯出之後" check "$work/late.yml"

# 追加的不變式
mutate "checkout 指定 ref" 's/^          fetch-depth: 0/          fetch-depth: 0\
          ref: main/'
mutate "Archive 步驟容錯(continue-on-error)" 's/^        id: archive$/        id: archive\
        continue-on-error: true/'
mutate "匯出步驟用 || true 吞掉失敗" 's/^          \. scripts\/export-with-retry\.sh/          . scripts\/export-with-retry.sh || true/'
mutate "|| : 吞掉失敗" 's/^          set -euo pipefail$/          set -euo pipefail\
          false || :/'
mutate "機密放在 job 層" 's/^    environment: testflight$/    environment: testflight\
    env:\
      ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}/'
mutate "機密放在 workflow 層" 's/^  DEVELOPER_DIR: \(.*\)$/  DEVELOPER_DIR: \1\
  ASC_ISSUER_ID: ${{ secrets.ASC_ISSUER_ID }}/'
mutate "步驟用到 ASC_PRIVATE_KEY 卻沒在 env 宣告" '/ASC_PRIVATE_KEY: \${{ secrets\.ASC_PRIVATE_KEY }}/d'
mutate "concurrency 取消進行中的上傳" 's/cancel-in-progress: false/cancel-in-progress: true/'
mutate "Beta 沿用別的 concurrency group" 's/group: vocaby-testflight-beta/group: vocaby-testflight/'
mutate "git diff 沒有 --no-renames" 's/^          set -euo pipefail$/          set -euo pipefail\
          git diff --name-only a b/'
mutate "action 沒釘 SHA" 's/actions\/checkout@[0-9a-f]\{40\}/actions\/checkout@v7/'
sed 's/^          set -euo pipefail$/          set -euo pipefail\
          git diff --no-renames --name-only -z a b/' "$wf" > "$work/ok.yml"
expect_ok "git diff 有 --no-renames 才算合格" sh scripts/check-beta-workflow.sh "$work/ok.yml"

# 繞過變體(結構式檢查:不靠縮排、不靠固定寫法)
mutate "|| echo 吞掉失敗" 's/^          set -euo pipefail$/          set -euo pipefail\
          false || echo ignored/'
mutate "|| /bin/true 吞掉失敗" 's/^          set -euo pipefail$/          set -euo pipefail\
          false || \/bin\/true/'
mutate "set +e" 's/^          set -euo pipefail$/          set -euo pipefail\
          set +e/'
mutate "set +e 搭配 pipefail 以外的寫法" 's/^          set -euo pipefail$/          set +eu/'
mutate "continue-on-error: false(任何值都不行)" 's/^        id: archive$/        id: archive\
        continue-on-error: false/'
mutate "job 層 continue-on-error" 's/^    environment: testflight$/    environment: testflight\
    continue-on-error: true/'
mutate "run 內 git checkout" 's/^          set -euo pipefail$/          set -euo pipefail\
          git checkout main/'
mutate "run 內 git switch" 's/^          set -euo pipefail$/          set -euo pipefail\
          git switch -d HEAD~1/'
mutate "run 內 git reset" 's/^          set -euo pipefail$/          set -euo pipefail\
          git reset --hard HEAD~1/'
mutate "機密用 bracket 寫法放在 job 層" 's/^    environment: testflight$/    environment: testflight\
    env:\
      X: ${{ secrets["ASC_KEY_ID"] }}/'
mutate "機密放在 action 的 with" 's/^          retention-days: 2$/          retention-days: 2\
          token: ${{ secrets.ASC_PRIVATE_KEY }}/'
mutate "機密直接寫在 run 裡" 's/^          set -euo pipefail$/          set -euo pipefail\
          echo ${{ secrets.ASC_KEY_ID }}/'
mutate "job 層 secrets: inherit" 's/^    environment: testflight$/    environment: testflight\
    secrets: inherit/'

# 縮排不是檢查的# 結構層的變體:把 YAML 載入、改節點、再輸出(縮排與寫法不同,語意一樣),結構式檢查要照樣抓到。
ymut() { # 說明 ruby 程式(d 是整份 workflow,steps 是所有步驟)
  rm -f "$work/y.yml"
  if ! ruby -ryaml -e 'd = YAML.safe_load(File.read(ARGV[0])); steps = d["jobs"].values.flat_map { |j| j["steps"] || [] }; eval(ARGV[2]); File.write(ARGV[1], d.to_yaml)' "$wf" "$work/y.yml" "$3" 2>/dev/null; then bad "mutation 產生失敗(紅燈會是假的):$1"; return; fi
  expect_fail "mutation:$1" ruby scripts/check-workflow-structure.rb "$work/y.yml" beta
}
ymut "checkout 的 with 指定 ref(重新輸出的縮排)" 'steps.find { |s| s["uses"].to_s.start_with?("actions/checkout@") }["with"] = { "ref" => "x" }'
ymut "checkout 指定 repository" 'steps.find { |s| s["uses"].to_s.start_with?("actions/checkout@") }["with"] = { "repository" => "x/y" }'
ymut "步驟 env 之外用 secrets['X'] bracket 寫法(with)" 'steps.find { |s| s["with"] }["with"]["token"] = "${{ secrets[\"ASC_KEY_ID\"] }}"'
ymut "workflow 層 env 放機密" 'd["env"] = (d["env"] || {}).merge("K" => "${{ secrets.ASC_KEY_ID }}")'
ymut "步驟 if 用到機密" 'steps.first["if"] = "${{ secrets.ASC_KEY_ID != \"\" }}"'
ymut "容錯步驟被改成另一個步驟名稱" 'steps.find { |s| s.key?("continue-on-error") }["name"] = "別的步驟"'
expect_ok "重新輸出的 YAML 基準(未改動)仍通過結構式檢查" sh -c "ruby -ryaml -e 'File.write(ARGV[1], YAML.safe_load(File.read(ARGV[0])).to_yaml)' '$wf' '$work/base.yml' && ruby scripts/check-workflow-structure.rb '$work/base.yml' beta"

依據:整份改成整份平移縮排後仍然通過,加一條 ref 就紅(直接跑結構式檢查,不經文字層檢查)。
awk '{ if ($0 ~ /./) print "   " $0; else print }' "$wf" > "$work/wide.yml"
expect_ok "整份平移縮排的 workflow 結構式檢查仍通過" ruby scripts/check-workflow-structure.rb "$work/wide.yml" beta
awk '{ print } /fetch-depth: 0/ { match($0, /^ */); printf "%*sref: x\n", RLENGTH, "" }' "$work/wide.yml" > "$work/wide-ref.yml"
expect_fail "mutation:整份平移縮排下指定 ref" ruby scripts/check-workflow-structure.rb "$work/wide-ref.yml" beta
awk '{ print } /fetch-depth: 0/ { match($0, /^ */); printf "%*sref: x\n", RLENGTH, "" }' "$wf" > "$work/ref4.yml"
expect_fail "mutation:原縮排下指定 ref" ruby scripts/check-workflow-structure.rb "$work/ref4.yml" beta

# 允許清單:容錯只限「取回先前的 archive」。
expect_ok "允許清單內的步驟可以容錯(取回 archive)" grep -q 'continue-on-error: true' "$wf"

# 舊的 testflight.yml 不能留著。
expect_fail "舊的 testflight.yml 已移除" test -e .github/workflows/testflight.yml
# 反向:正式 workflow 不能被 Beta 守門誤判通過。
expect_fail "正式 workflow 不是 Beta workflow" check .github/workflows/testflight-production.yml
exit "$fail"
