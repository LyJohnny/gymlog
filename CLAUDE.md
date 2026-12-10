# GymLog

Johnny's personal, native iOS replacement for the Strong workout app (he was paying $5/mo).
Personal use only, never distributed. Working name "GymLog"; do not use Strong's name, logo or icon anywhere in the app.

- Full spec: `docs/SPEC.md` (read it before building anything).
- Reference frames from his Strong screen recordings: `docs/reference/*.jpg` (contact sheets, 2 s apart).
- His real export: `data/strong_workouts.csv` (9,603 data rows, 1,349 workouts, 21 exercises, lbs). Bundled into the app for first-run import.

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
