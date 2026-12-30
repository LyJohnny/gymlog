# GymLog

Johnny's personal, native iOS replacement for the Strong workout app (he was paying $5/mo).
Personal use only, never distributed. Working name "GymLog"; do not use Strong's name, logo or icon anywhere in the app.

- Full spec: `docs/SPEC.md` (read it before building anything).
- Reference frames from his Strong screen recordings: `docs/reference/*.jpg` (contact sheets, 2 s apart).
- His real export: `data/strong_workouts.csv` (9,681 data rows, 1,358 workouts, 21 exercises, lbs). Bundled into the app for first-run import.

## Stack

- SwiftUI + SwiftData, iOS 26+, watchOS 26+. Swift 6 language mode off (Swift 5 mode) to keep concurrency friction low.
- Xcode project is GENERATED: edit `project.yml`, then run `xcodegen generate`. Never hand-edit `GymLog.xcodeproj` (it is git-ignored).
- `Packages/GymCore`: all models and logic with no UI (SwiftData models, Strong CSV importer, stats/PRs, rest-timer engine, exercise library). Unit-tested with `swift test` from that folder.
- Targets: `GymLog` (iPhone app), `GymLogWidgets` (widgets + rest-timer Live Activity), `GymLogWatch` (watch app).
- Shared store lives in the App Group `group.com.johnnyly.gymlog` so widgets can read it.

## Commands (run from the repo root)

- Generate project: `xcodegen generate`
- Core tests: `swift test --package-path Packages/GymCore`
- Build app: `xcodebuild -project GymLog.xcodeproj -scheme GymLog -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build build`

## Rules

- Rest timer state is always an absolute end `Date`, never a ticking counter (must survive backgrounding and app kill).
- Importer must be idempotent: importing the same CSV twice adds nothing.
- Weights are stored in lb as `Double`; format without trailing `.0`.
- Verify UI in the iOS simulator with a screenshot before calling it done.
- Each parallel agent owns the files named in its brief; do not edit other agents' files. `project.yml` and `GymCore` model changes go through the lead.
- GitHub: `origin` = `LyJohnny/gymlog`, PUBLIC since 2026-12-30 (Johnny shows it to recruiters). After a change
  lands on `master`, and before ending a chat, `git push origin master` plus your own branch. Plain push only, never
  force. Everything pushed is public for good: no keys, tokens, account ids or personal details in any commit.

## Standing permission to land (Johnny, 2026-12-27)

Without asking, overnight and in daytime chats, Claude may merge finished work and ship a TestFlight build, but only
through the overnight queue or `overnight land gymlog <branch> --verdict <file>` (rules and checks:
`~/Developer/claude-config/docs/overnight-queue.md`). By hand (a merge into `master`, `scripts/testflight.sh`)
still needs Johnny's yes in the chat.

- **Lands by itself:** a merge of the checked commit into `master`, after the script itself re-runs
  `xcodegen generate`, the GymCore tests and the simulator build, and a separate `verifier` pass says HOLDS. At most
  3 a night. Then ONE TestFlight build for the whole night (or right after a daytime landing): the full UI test run
  must pass first (about 95 minutes), and the build number is the last shipped one plus 1.
- **Never by itself (stops at "ready" on its branch):** how workouts are stored (`Models.swift`, `Enums.swift`,
  `GymStore.swift`, `AppStore.swift`), backup, reset and first-launch import code, `project.yml`, entitlements,
  `Info.plist`, `Package.swift`, `scripts/testflight.sh`.
  Full list: `never_land` in `claude-config/overnight/apps/gymlog.json`.
- Rest timer, widgets, watch, Live Activity and haptics only show on a real phone: the report says
  "try on your phone".
- Unsaved files in this folder are left alone; a landing is skipped only when one of them is also in the change.
- **Undo:** in the TestFlight app, GymLog → Previous Builds → the build before. The merge itself:
  `overnight undo gymlog <merge sha>` (the `UNDO:` line in the report).
- **Daytime:** build on your own branch in a worktree, run the `verifier` agent, save its report with a line
  `COMMIT: <full sha>` and the last line `VERDICT: HOLDS`, then run `overnight land`.
- **Off switch:** set `land.approved` to `null` in `claude-config/overnight/apps/gymlog.json`.
