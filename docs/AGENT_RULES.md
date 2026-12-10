# Rules for parallel build agents

Several agents are building GymLog at the same time in this one checkout. Read `CLAUDE.md` and `docs/SPEC.md` first.

## Ownership
- You own ONLY the folders/files named in your brief. Never edit another agent's files, even to fix a compile error:
  if someone else's file breaks the build, wait a minute and rebuild (they are mid-edit); if it stays broken, work around it or report it.
- `Packages/GymCore`: you may ADD new source/test files (prefix the file with your area, e.g. `HistoryQueries.swift`).
  Only the "workout" agent may edit existing GymCore files and `App/Session/WorkoutSession.swift`.
- `project.yml`: only the "system" agent edits it. If you need a plist key/entitlement/target change, say so in your report.
- `App/Theme.swift` is shared and frozen: use its tokens/styles; put new reusable styles in your own folder.

## Building without colliding
- New files need `xcodegen generate` (run it right before each build; it is cheap and deterministic).
- Use YOUR derived data path and YOUR simulator (given in the brief):
  `xcodebuild -project GymLog.xcodeproj -scheme GymLog -destination 'platform=iOS Simulator,name=<your sim>' -derivedDataPath <your dd> build 2>&1 | tail -40`
- Then `xcrun simctl boot`, `install`, `launch` on your simulator only. Shut your simulator down when you finish.
- The first launch imports Johnny's 1,349 real workouts automatically, so every screen has real data.

## Proving it works
- Screens must be checked with real screenshots (`xcrun simctl io <sim> screenshot <path>`), saved to
  `docs/reference/shots/<area>-<name>.png`, and LOOKED AT (Read the png) and compared against the Strong frames in
  `docs/reference/*.jpg`. Fix what looks off (clipping, overlap, wrong colours, unreadable text) before reporting.
- To reach a screen without tapping, add DEBUG-only launch arguments handled in your own code (pattern:
  `-gymlogScreen <name>`; read with `UserDefaults.standard.string(forKey: "gymlogScreen")`).
- Do NOT use the `mcp__Claude_Code_iOS_Simulator__*` tools: they raise a permission prompt and Johnny is usually away,
  so the call hangs. `xcrun simctl` only. If any tool blocks on a prompt, skip that step and report it.
- Logic you add to GymCore gets unit tests; run `swift test --package-path Packages/GymCore` (all must pass).

## Style
- Match the spec's look (dark, flat, dense, Strong-like layout). Plain, short UI wording. No Strong branding.
- Minimum code that does the job. No speculative options, no third-party packages. Swift 5 mode.
- Destructive actions (delete workout/template/exercise, cancel workout) always confirm.
- Tap targets at least 44 pt; support Dynamic Type reasonably (no clipped text at default size).

## Finishing
- Commit only your own paths (`git add <your paths>`; if the index is locked, retry). Message ends with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never push.
- Report in under 250 words: what works (checked how), screenshot paths, what is NOT done or not verified, and any
  request for files you do not own.
