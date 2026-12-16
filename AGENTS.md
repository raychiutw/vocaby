# Agent Instructions - Vocaby

## Product Scope

Vocaby is a local-first native iOS app for English vocabulary and practical-expression learning. It targets Traditional Chinese users first, with English content and Traditional Chinese support.

V1 scope:

- SwiftUI native iOS app, iOS 17+.
- Fully local storage.
- No account, sign-in, backend, iCloud sync, or sync-ready scaffolding.
- Configurable 10-100-item daily vocabulary and expression learning.
- SM-2 review, quizzes, progress charts, achievements, local notification, and WidgetKit widgets.
- App UI localizations: Traditional Chinese and English.

## Design Rules

Always read `DESIGN.md` before making UI, visual, copy, widget, notification, accessibility, or localization decisions.

Do not deviate from `DESIGN.md` without explicit user approval.

Key constraints:

- Use native SwiftUI controls before custom controls.
- Use `TabView` for Home, Learn, Practice, Progress, My.
- Do not build a custom tab bar.
- Keep the UI Apple-native, energetic, and task-focused.
- No mascot, leaderboard, game economy, or generic dashboard-card mosaic. Restrict brand gradients and celebration to the uses defined in `DESIGN.md`.
- Cards are only for actual interactions, such as practice cards or quiz options.

## Architecture Rules

- Keep bundled seed content DTOs separate from SwiftData `@Model` app state.
- Use small pure services for day keys, daily selection, review scheduling, seed loading/validation, notifications, and widget snapshots.
- The app is the only writer of the App Group widget snapshot.
- The widget reads a small derived snapshot, not SwiftData.
- Notification scheduling must use Vocaby-specific request identifiers.
- Do not add network, repository, dependency-injection, or sync abstractions in v1.

## GStack Context

Primary plan artifact:

- `~/.gstack/projects/raychiutw-vocaby/ray-main-design-20260710-110304.md`

Review artifacts:

- `~/.gstack/projects/raychiutw-vocaby/ray-main-eng-review-test-plan-20260710-112635.md`
- `~/.gstack/projects/raychiutw-vocaby/tasks-eng-review-20260710-112635.jsonl`
- `~/.gstack/projects/raychiutw-vocaby/tasks-design-review-20260710-112635.jsonl`

## Testing Expectations

Keep focused tests in `VocabyTests/` for:

- `DayKeyService`: DST, timezone changes, backward date, missed-day streak.
- Daily selection: level filtering, sort order, seed exhaustion, due review fill.
- Review scheduling: correct-count ladder, wrong-answer behavior, mastered exclusion.
- Seed validation: duplicate IDs, invalid correct option, missing fields, sort order.
- Widget snapshot encoding and fallback state.
- Notification scheduler identifiers and cancellation behavior.

Manual or UI checks must cover:

- Notification permission denied/skipped/authorized states.
- Widget small and medium layouts.
- Traditional Chinese and English strings at normal and accessibility Dynamic Type sizes.

## Git Rules

- Keep changes scoped to the current task.
- Do not revert user changes.
- Stage only intentional files.
- Before commit, run `git diff --check`.
- If the user asks `commit + push`, finish both steps and verify `git status --short --branch`.

## Versioning and Releases

- `1.0.0` to `1.0.1`: bug fixes, small visual changes, and App Icon updates.
- `1.0.0` to `1.1.0`: new backward-compatible functionality.
- Increase the major version only for breaking changes after `1.0.0`.
- Keep `VERSION` and every app/widget `MARKETING_VERSION` (6 places: App and Widget × Debug/Release/Beta) equal; `scripts/marketing-version.sh` checks it and fails on any mismatch.
- For a formal release, update `VERSION`, `CHANGELOG.md`, and all `MARKETING_VERSION` values, then create the matching `vX.Y.Z` tag.
- Formal release PR: bump `VERSION`, the 6 `MARKETING_VERSION` values, and add a `## X.Y.Z` section to `CHANGELOG.md` (plain-language, no internal details). The GitHub Release notes are taken from that section.
- Build number is always `GITHUB_RUN_ID` for both Beta and formal builds.

## CI/CD（Beta／正式分流）

照 purrdr.ios 的做法（ADR-0026、ADR-0035），細節在各腳本與 workflow 檔頭註解。

- **Beta**（`.github/workflows/testflight-beta.yml`）：合併進 `main` 自動出，另一顆 App「Vocaby Beta」（`com.raychiutw.Vocaby.beta`），只發它自己的 TestFlight，永不送審，不建 GitHub Release。只改文件（`**/*.md`、`docs/**`，`paths-ignore` 固定這兩項）的合併不出 build。版本號建置時由 `scripts/beta-version.sh` 算出（max(最近正式 tag 的 x.y.(z+N), 專案版本)），以命令列 `MARKETING_VERSION` 覆寫，專案檔不動。
- **正式**（`testflight-production.yml`）：只由維護者手動觸發（`workflow_dispatch`，只能在 `main`）。先跑 `scripts/production-preflight.sh`（身分設定、版本一致、CHANGELOG 有該版段落、版本比最近 tag 新、tag 與 Release 尚未存在），archive 後掃描不含 Beta 識別，上傳並等 TestFlight 可測，最後依 CHANGELOG 建 GitHub Release `v<版本>`。送審在 App Store Connect 手動做。
- **身分只在 `Config/*.xcconfig` 定義一次**：`Production.xcconfig`（Debug、Release）與 `Beta.xcconfig`（Beta 設定）。專案檔、Info.plist（`VocabyAppGroup`、`VocabyURLScheme`、`VocabyAppEnvironment`）、entitlements（`$(VOCABY_APP_GROUP)`）都引用建置設定；程式碼經 `VocabyIdentity` 讀 Info.plist；workflow 用 `scripts/app-environment.sh get` 取值。**不得在其他地方寫死 bundle id、App Group、URL scheme**（`scripts/app-environment.sh check-all` 守門）。
- **archive 掃描**：`scripts/scan-archive-identity.sh <archive|.app> <beta|production>` 確認 App 與 Widget 的識別是該環境的，整個 bundle 不含另一個環境的識別。
- **守門與測試**：`scripts/check-beta-workflow.sh`、`scripts/check-production-workflow.sh` 守 workflow 結構（解析 YAML 的 `scripts/workflow-guards.rb` 與四個 repo 共用，來源 purrdr.ios 543036b4，不在本 repo 改；if 只能列在 `scripts/workflow-tolerated/*-if.tsv`；need/forbid 比對 `workflow-text.rb` 的結構加 `workflow-guards.rb --print-commands` 的實際指令，註解不算）；`scripts/tests/*-test.sh` 以 mutation 驗證每條守門真的會紅；CI 的 `release-guards` job 全部會跑。改 workflow 要同時改守門與測試。
- 重跑（Re-run failed jobs）沿用同一次 run 存下的 archive（保留 2 天），匯出與上傳逾時自動重試 3 次（`scripts/export-with-retry.sh`）。
