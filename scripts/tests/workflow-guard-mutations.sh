#!/bin/sh
# 發版 workflow 四條結構式不變式(#1391、#1393,來源 purrdr.ios f5b90713,scripts/workflow-guards.rb)的 mutation,beta 與正式的測試共用。
# 載入前要先有 mutate、expect_ok、expect_fail、work、wf,並定義 guard_only <檔案>(只跑 workflow-guards.rb,參數同 check 腳本)。

# 先以 sed 改成 m.yml,再整份改成 4 格縮排(Psych 重新輸出),驗證守門不依賴縮排風格。
reindent() { ruby -ryaml -e 'puts YAML.dump(YAML.safe_load(File.read(ARGV[0])), indentation: 4)' "$1" > "$2"; }
mutate_reindented() { name="$1"; script="$2"; sed "$script" "$wf" > "$work/pre.yml"; reindent "$work/pre.yml" "$work/m4.yml"; expect_fail "mutation(4 格縮排):$name" guard_only "$work/m4.yml"; }

workflow_guard_mutations() {
  reindent "$wf" "$work/base4.yml"
  expect_ok "整份改成 4 格縮排,守門仍判斷為通過" guard_only "$work/base4.yml"

  # 1. 鎖 commit(block 與 flow 寫法、git 切換的各種動詞)
  # 有 with 的(beta)就在原本的 with 裡加,沒有的(正式)新增一個 with;block 與 flow 各一種。
  mutate "checkout 指定 ref(block)" '/uses: actions\/checkout/a\
        with:\
          ref: other
/fetch-depth: 0/a\
          ref: other'
  mutate "checkout 指定 ref(flow)" '/uses: actions\/checkout/a\
        with: { ref: other }
/fetch-depth: 0/a\
          ref: other'
  mutate "checkout 指定 repository" '/uses: actions\/checkout/a\
        with: { repository: other/repo }
/fetch-depth: 0/a\
          repository: other/repo'
  mutate "步驟裡 git checkout" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git checkout origin/other/'
  mutate "步驟裡 git switch" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git switch other/'
  mutate "步驟裡 git reset" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git reset --hard origin/other/'
  # git 帶全域選項時,略過選項後取子指令(-C <dir>、-c k=v、--git-dir=…、--git-dir …、--work-tree …)
  mutate "git -C . checkout" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git -C . checkout main/'
  mutate "git -c a=b switch" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git -c a=b switch x/'
  mutate "git --git-dir=.git reset" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git --git-dir=.git reset --hard/'
  mutate "git --git-dir .git --work-tree . checkout" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git --git-dir .git --work-tree . checkout x/'
  mutate "git restore --source" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git restore --source=HEAD~1 ./'
  mutate "git -C . restore --source 分開寫" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git -C . restore --source HEAD~1 ./'
  mutate "管線後面的 git -C checkout" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          true \&\& git -C . checkout main/'

  # shell:步驟層與任何層級的 defaults.run.shell 只能是字面 bash
  mutate "步驟 shell: bash +e {0}" 's/^      - name: 工具鏈版本/&\
        shell: bash +e {0}/'
  mutate "步驟 shell: sh" 's/^      - name: 工具鏈版本/&\
        shell: sh/'
  mutate "workflow 層 defaults.run.shell: bash +e {0}" 's/^permissions:/defaults:\
  run:\
    shell: bash +e {0}\
permissions:/'
  mutate "job 層 defaults.run.shell: bash +e {0}" 's/^    environment: testflight/&\
    defaults:\
      run:\
        shell: bash +e {0}/'
  mutate "workflow 層 defaults.run.shell: sh" 's/^permissions:/defaults:\
  run:\
    shell: sh\
permissions:/'

  mutate_reindented "checkout 指定 ref(flow)" '/uses: actions\/checkout/a\
        with: { ref: other }
/fetch-depth: 0/a\
          ref: other'

  # 2. 不容錯
  mutate "關鍵步驟 continue-on-error: true" 's/^      - name: 工具鏈版本/&\
        continue-on-error: true/'
  mutate "continue-on-error: false 也不行(任何值)" 's/^      - name: 工具鏈版本/&\
        continue-on-error: false/'
  mutate "continue-on-error 用運算式" 's/^      - name: 工具鏈版本/&\
        continue-on-error: ${{ true }}/'
  mutate "continue-on-error 寫成字串" "s/^      - name: 工具鏈版本/&\\
        continue-on-error: 'true'/"
  mutate "job 層 continue-on-error" 's/^    environment: testflight/&\
    continue-on-error: true/'
  mutate "|| true" 's/run: xcodebuild -version/run: xcodebuild -version || true/'
  mutate "|| :" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version || :/'
  mutate "|| exit 0" 's/run: xcodebuild -version/run: xcodebuild -version || exit 0/'
  mutate "|| echo ignore" 's/run: xcodebuild -version/run: xcodebuild -version || echo ignore/'
  mutate "|| /bin/true" 's/run: xcodebuild -version/run: xcodebuild -version || \/bin\/true/'
  mutate "set +e" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set +e/'
  mutate "set +eu" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set +eu/'
  # set 的判斷是解析參數:任何 + 開頭的選項、或單獨的 `-` 都擋,不論前面還有什麼選項或接在什麼指令後面。
  mutate "set -e +e" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set -e +e/'
  mutate "set -u +x" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set -u +x/'
  mutate "set - e(非常規寫法)" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set - e/'
  mutate "set +o errexit" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set +o errexit/'
  mutate "set +e 接在 then 後面" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          if true; then set +e; fi/'
  mutate "set +e 接在 && 後面" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          true \&\& set +e/'
  # 多份 YAML 文件(--- 分隔):守門只會讀第一份,所以整檔判定失敗。
  mutate "檔尾多一份 YAML 文件" '$a\
---\
name: extra'
  mutate "檔頭前多一份 YAML 文件" '1i\
name: extra\
---'
  mutate "; true 收尾" 's/run: xcodebuild -version/run: xcodebuild -version; true/'
  mutate_reindented "|| echo ignore" 's/run: xcodebuild -version/run: xcodebuild -version || echo ignore/'

  # 3. 機密只在步驟層 env 的值
  mutate "機密放在 job 層 env" 's/^    environment: testflight/&\
    env:\
      LEAK: ${{ secrets.ASC_PRIVATE_KEY }}/'
  mutate "機密放在 workflow 層 env" 's/^env:/env:\
  LEAK: ${{ secrets.ASC_PRIVATE_KEY }}/'
  mutate "機密放進沒用到它的步驟 env" 's/^      - name: 工具鏈版本/&\
        env:\
          UNUSED_SECRET: ${{ secrets.ASC_PRIVATE_KEY }}/'
  mutate "機密用 bracket 寫法" 's/\${{ secrets\.ASC_KEY_ID }}/${{ secrets["ASC_KEY_ID"] }}/'
  mutate "機密包在函式裡" 's/\${{ secrets\.ASC_KEY_ID }}/${{ toJSON(secrets) }}/'
  mutate "機密出現在 run 內文" 's/run: xcodebuild -version/run: echo ${{ secrets.ASC_PRIVATE_KEY }}/'
  mutate "機密放在 with" 's/^      - name: 工具鏈版本/&\
        with:\
          token: ${{ secrets.ASC_PRIVATE_KEY }}/'
  mutate "機密放在 job 的 if" 's/^    environment: testflight/&\
    if: ${{ secrets.ASC_KEY_ID != "" }}/'
  mutate "secrets: inherit" 's/^    uses: \.\/\.github\/workflows\/ci\.yml/&\
    secrets: inherit/'
  mutate_reindented "機密放在 job 層 env" 's/^    environment: testflight/&\
    env:\
      LEAK: ${{ secrets.ASC_PRIVATE_KEY }}/'

  # 本 repo 補的繞過(purrdr 版原本擋不住,見 workflow-guards.rb 檔頭)
  mutate "git -C dir checkout(中間夾選項)" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          git -C /tmp checkout main/'
  mutate "checkout 的 with 是運算式字串" '/uses: actions\/checkout/,/fetch-depth/{s/^        with:.*$/        with: ${{ fromJSON(\x27{"ref":"x"}\x27) }}/;/^          fetch-depth/d;/^          fetch-tags/d}'
  mutate "步驟用到 ASC_PRIVATE_KEY 卻沒在 env 宣告" '/ASC_PRIVATE_KEY: \${{ secrets\.ASC_PRIVATE_KEY }}/d'
  mutate "set -eu +e -o pipefail" 's/^        run: xcodebuild -version$/        run: |\
          xcodebuild -version\
          set -eu +e -o pipefail/'

  # 4. concurrency
  mutate "job 層另設 concurrency" 's/^    environment: testflight/&\
    concurrency: other/'
  mutate "cancel-in-progress 改 true" 's/cancel-in-progress: false/cancel-in-progress: true/'
  mutate "cancel-in-progress 改成運算式" 's/cancel-in-progress: false/cancel-in-progress: ${{ false }}/'
  mutate "拿掉 concurrency" '/^concurrency:/,/^  cancel-in-progress/d'
}
