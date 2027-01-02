# GymLog handoff (2026-12-13)

## Done (all checked in the iPhone 17 Pro simulator, nothing on a real device yet)

- Imports the Strong export on first launch: 1,349 workouts, 5,802 sets, 21 templates rebuilt from history.
- Start Workout, active workout sheet with set table and custom keypad, rest timer (absolute end time, survives relaunch), finish summary, History with day headers, Calendar, Exercises (used first), Profile, Measure.
- Widgets, rest-timer Live Activity with Skip/Done, watch app with phone bridge.
- Template saving: finished sets are written back to the template by stable id (`TemplateMerge`). Four verifier rounds; see `VERIFIER_FINDINGS.md` (three P3s accepted, listed under Round 4).
- Exercise pictures and how-tos: `data/exercise-media/` (8 MB). Every one of the 158 built-in exercises has at least 3 steps, a primary muscle and a picture of some kind: 72 exact everkinetic drawings, 14 exact wger.de pictures, 44 "Similar" drawings of the same movement (captioned "Similar: ..." under the picture), 28 muscle diagram only. Every About tab has a front/back muscle diagram (primary bright blue, secondary lighter); exercises with no picture use a small diagram as their list thumbnail. About tab with tap-to-flip drawing, steps, muscles; thumbnails in lists, picker and template preview; "?" / How To from the workout; your own photo per exercise; a "Machine settings" note per exercise shown under the title in a workout; Credits in Settings.
- Rebuild or check the media bundle: `python3 -I tools/exercise-media/build_media.py build` / `check` (check fails on fewer than 3 steps, no primary muscle, a muscle name the diagram can't draw, or a missing "Similar" caption). Picture tiers are set in `tools/exercise-media/mapping.json`; hand-written steps (24 exercises, incl. Triceps Extension as an overhead rope extension) in `tools/exercise-media/authored.json`. Muscle diagram outlines are vendored from MuscleMap (MIT) in `Vendor/MuscleMap/`.
- Media lookup uses a stable `libraryKey` (original built-in name, backfilled at launch), so renaming a built-in keeps its pictures. Deleting an exercise or "Delete all data" also deletes the photo files.
- "Graphite blue" restyle (2026-12-10): deeper black, brighter blue, each exercise in its own card, completed set rows turn green; same layout and controls. Tokens in `docs/SPEC.md`; before/after shots `docs/reference/shots/style-*`.

- Body-part grouping (2026-12-10): Start templates under collapsible body-part headers (his 21: Legs 7, Chest 2, Back 3, Shoulders 4, Arms 5; group = first exercise) and Exercises in body-part sections with jump chips; "Recent" / "Used First" switches bring back the old lists. Shots `docs/reference/shots/group-*`.

- Polish pass 2 (2026-12-10): add-exercise picker grouped by body part like the Exercises tab; Exercises rows show equipment under a body-part header, body-part dropdown removed (jump chips are the one way), chips restyled grey so they don't look like filters; Start has one "Templates 21" heading with one "..." menu (one-tap, By Body Part / One List, Sort By), no "Quick Start" label, tighter cards; History cards show the start time under the day header and wrap long names; app text scales with Dynamic Type (`.appFont`, checked at accessibility XL: one-column template grid, stacked history stats, Profile Top exercises 1RM under the name; set table and workout bar stop growing at xLarge/xxLarge); Live Activity countdown on a dark pill (contrast); list thumbnails use the muscle diagram for "Similar" pictures. Shots `docs/reference/shots/polish2-before-*` / `polish2-after-*`.
- UI tests run on their own store: `-gymlogTestStore fresh|keep` (DEBUG) opens `UITestStore/` in the App Group; the first launch of each test restores a snapshot taken right after the first import, so finished test workouts no longer pile up. The normal simulator store still holds the workouts earlier test runs left (e.g. "Leg Extension 61 sets" today); delete the app from the simulator once to clear them.

- Refine pass 3 (2026-12-11): History has one fixed header (inline title, List / Calendar / Weeks picker, always-visible
  search field and filter chips in List mode) so nothing jumps on scroll or mode switch; the workout cancel / finish /
  discard-paused confirmations are one in-app card (`App/AppPrompt.swift`, backdrop = safe choice); Profile has a
  Height / Weight card on top (height = new `MeasurementKind.height` row in inches, no schema change) and a "This week
  so far" front/back diagram in Muscles this week; the active workout has a collapsible muscle strip (done / to do)
  with a checklist sheet. Logic + tests: `GymCore/MuscleCoverage.swift`. Shots `docs/reference/shots/refine3-*`.

- Pass 4 (2026-12-11, overnight): data-safety fixes (commit "Fix: data-safety pass"): store-open failure shows an
  error screen (never deletes or resets the store; new builds copy the store to `Backups/<build>/` first, newest 3
  kept), failed saves show a red banner that stays (`saveOrReport`), missing App Group is an error instead of a private
  store, notification permission asked at workout start plus a "Rest alerts are off" chip, keypad digits saved once
  per field instead of per tap, 1,000 lb+ history edits, "Set end time" survives relaunch, missing bundled CSV is an
  error. Then the "Scoreboard" restyle (tokens and components in `docs/SPEC.md`): own header on the 4 root screens,
  own flat tab bar + "now playing" mini bar (system TabView kept underneath with its bar hidden, for state and
  VoiceOver), underline tabs / pill pickers instead of segmented
  controls, blue only for live rest and main actions, numbers-first finish summary (stars only with a PR), Scoreboard
  numerals on Profile and the timer ring, capsule buttons, PromptCard look for the in-app prompts, haptics map.
  Not done: S6 (Delete all data ghost rows) and S9 (rest taken after pausing the timer); later items L1-L10 in the
  brief. Shots `docs/reference/shots/pass4-before-*` / `pass4-after-*`.

## Not verified (needs a real iPhone / watch)

- Notification banner and sound at end of rest, Live Activity on the real lock screen, widgets on the home screen.
- Watch: Digital Crown, haptics, heart rate, HealthKit save, commands queued while the phone is away.
- Store upgrade on a device, the "Finish It and Start New" template prompt.

## Known rough edges

- No exact picture exists (CC BY-SA / CC0 only) for: Lat Pulldown wide bar and Lateral Raise (Cable) and Pull Up (Assisted) (shown as "Similar"), Face Pull and Wrist Roller (muscle diagram only). Add your own photo for these.
- Several older everkinetic drawings are cropped close-ups in one of their two frames (e.g. Deadlift (Dumbbell), Romanian Deadlift, Squat (Barbell), Chest Dip).
- Watch saves the HealthKit workout; the phone must not also save one.

## Installing on the iPhone (on hold until Johnny says go)

Paid developer account; team is set in `project.yml` (`DEVELOPMENT_TEAM`) and Xcode is signed in. Not done yet, on Johnny's instruction (2026-12-10): no device build, nothing registered on the developer account.

When he says go: phone plugged in, unlocked, trusted, Developer Mode on (also on the watch). The first device build registers three app ids, the App Group and the phone on his account; then install on phone and watch and check the "Not verified" list above.

## Open decisions

- App name ("GymLog" is a working name).
- Later: machine/gym tag with separate history, gym check-in email, iCloud sync.

## Lesson: Live Activity renderer crash in the simulator (2026-12-10)

- **Symptom:** macOS pop-up "WidgetRenderer_Activities quit unexpectedly", again and again during UI test runs. 26 crash reports between 6:26 and 7:22 PM ET, all `EXC_BREAKPOINT` in `LayoutSubview.place` under `GeometryReaderLayout.placeSubviews`, while the Dynamic Island resized.
- **Cause (likely, not isolated):** polish pass 2 (5ed910b) put the rest countdown on a dark pill and sized it with `.fixedSize()` on a `Text(timerInterval:)`. A zero-length rest could also hand `ProgressView(timerInterval:)` an empty range.
- **What did not work:** clicking Ignore (26 dialogs were queued behind each other); running one rest test alone did not reproduce it.
- **Fix:** `ActivityRestBar` in `Widgets/Shared/LiveActivityViews.swift`: timer text gets a set width (52) instead of `fixedSize`, and a zero-length rest draws a plain empty bar. Both changes went in together, so which one mattered is not known.
- **Verified:** full UI suite on the iPhone 17 Pro simulator, "Executed 35 tests, with 0 failures", 0 new crash reports (the same suite crashed the renderer many times before).
- **Rule:** never put `.fixedSize()` on a timer `Text` in widget or Live Activity views. To stop pop-ups fast: kill `xcodebuild test`, then `xcrun simctl shutdown all`.
- Crash report file dates can change later without a new crash; read `captureTime` inside the file.

### Keypad saves every digit again (2026-12-11, after the verifier pass)
- Tried: holding keypad digits in memory and saving on focus move / hide / tick / background (commit 6762996).
- Verifier broke it two ways: (1) app killed in the foreground with the keypad up lost the typed value ("90" instead of "123", reproduced); (2) a watch "Done" during typing would overwrite the phone's typed weight with the watch's stale one (reasoned, not run).
- Fix: the keypad calls `setWeight` / `setReps` with the default `commit: true` again. `commit: false` and `commitPendingEdits()` remain but nothing uses the former. Do not re-coalesce without solving both cases.
- Test: `SafetyUITests.testKeypadValueSurvivesKillWithKeypadUp`.
- Still open from the verifier (P2): backups only trigger when the build number changes (Xcode installs are always "1"); decimal-comma regions parse "102,5" as 1025 in the history editor; re-tapping the current tab no longer pops to the top; a failed save before the root view exists shows no banner; "Continue Without Importing" is not remembered.

### TestFlight (2026-12-11)
- App Store Connect app "GymLog Personal" (id 6845922780), internal group "GymLog Me" (all builds, Johnny as tester; testers can only be added on the website, the API refuses with "Tester(s) cannot be assigned").
- Upload: `ASC_KEY_ID=… ASC_ISSUER_ID=… ./scripts/testflight.sh <build number>` (ids are in marketplace-watcher/mobile/scripts/testflight.sh). Build 1 = commit ae6705a, uploaded and "In beta testing".
- Not yet known: whether the TestFlight install keeps the data from the cable-installed dev build (same bundle id, so it should update in place; unverified).
- Final overnight test run: the Mac slept mid-run and stalled 4 UI tests (timeouts); all 4 passed on rerun. Keep the Mac on power for the 30-minute suite.

### Pass 5: feedback on the first installed build (2026-12-11)
Johnny: titles font too wide/heavy; the in-workout body diagram too small and only about the current workout; wants
History to show which body areas each day and week hit; wants to swipe between tabs.
- **Titles** (575a049): `titleFont` = SF Pro Bold 30, tracking -0.4, on the four root screen titles. The expanded heavy
  face (`displayFont`) is now numerals only (Profile stats, finish numbers, timer ring). `ScreenHeader` was the only
  title using it.
- **Workout strip** (22ad0fb): whole-day coverage, ~170 pt figures, legend Done now / Earlier today / To do, collapsed
  still one line. GymCore `MuscleCoverage.dayStatus` / `worked`, `WeekSummary.muscleScores`; 8 new tests written
  fail-first (stubs failed 18 expectations), 3 mutations (count warm-ups, count unfinished workouts, re-ask a muscle done
  earlier) each caught. Day = calendar day the current workout started, in the phone's time zone (as History groups).
  The old `workoutStatus` (ticked warm-up counts) is kept unchanged with its tests; nothing in the app uses it now.
- **History diagrams** (03723e0): day header figures always on; Weeks rows with Profile's tiers; workout detail and the
  day screen (from Calendar) with a large diagram. Scrolling measured with a DEBUG frame counter (`-gymlogFrameStats`,
  `-gymlogHideDayFigures`; `Pass5Tests.testHistoryScroll*`), 15 fast swipes through 1,349 workouts, three runs:
  with figures 40 / 41 / 47 long frames of ~2,630 (1.5-1.8%), without 30 / 36 / 26 (1.0-1.4%), worst frame 52-67 ms
  either way. Kept always-on; if it feels heavy on the phone, make the header tap-to-show (one `DayHeader` flag).
  XCTOSSignpostMetric gives no numbers on the simulator.
- **Tab swipe** (bc9a93a, revert alone if unwanted): `App/UI/TabSwipe.swift`, a UIKit pan on the system TabView.
  Hard-won details: (1) waiting for the row swipe recognizer to fail blocked rightward drags on Exercises rows, so
  leftward drags on rows are refused and rightward ones run alongside the row recognizer; (2) a fast leftward drag on
  an Exercises row is the row's full swipe = Delete (pre-existing), so tests drag across the title there; (3) the
  exercise About picture is a sideways pager, not a place to test back-swipes; (4) right of Exercises is Start.
  Tests: `TabSwipeTests` (all four tabs and back with only the visible tab in the accessibility tree; row swipe
  actions, chip row scroll, pushed screen kept across a tab swipe, edge swipe-back).
- Shots: `docs/reference/shots/pass5-before-*` / `pass5-after-*` (titles, strip 0 done / some done / earlier today /
  accessibility XL, History list, Weeks, workout detail; after-only: history-axl, detail-axl).
- Verified (iPhone 17 Pro simulator): `swift test` 185 passed; full UI suite "Executed 53 tests, with 0 failures",
  TEST SUCCEEDED; 0 new WidgetRenderer crash reports. Not on a real phone yet.

### Pass 6: fonts, glass tab bar, softer cancel haptic (2026-12-11, build 2 feedback)
Johnny (screenshot of the Profile stats grid): "idk why u used some weird font", wants a smaller iOS Liquid Glass bottom
bar that shrinks on scroll "like youtube / instagram", and a gentler haptic on cancelling a workout.
- **Fonts** (0262730): the expanded heavy `displayFont` ("Scoreboard" numerals) is gone; `numberFont` = SF Pro Bold,
  regular width, monospaced digits (stat tiles and This week 30, finish 32, rest ring 44). `appFont` lost its width
  option. Overline tracking 0.8 -> 0.3, History month heads 0.6 -> 0.3. Widgets, Live Activity and watch already used
  plain system text styles (checked, nothing changed there).
- **Tab bar** (bc5f824): system `TabView` bar (iOS 26 Liquid Glass) with icon + short label (Start tab label is now
  "Start"), `.tabBarMinimizeBehavior(.onScrollDown)`, the workout mini bar as `.tabViewBottomAccessory(isEnabled:)`
  (26.1+; on 26.0 it floats above the bar since 26.0 cannot hide an accessory without rebuilding the TabView).
  `App/UI/GymTabBar.swift` became `App/UI/AppTab.swift` (titles + icons only). Note: the rename itself landed in
  76b1a51 (a parallel docs commit picked up the staged `git mv`); the content change is in bc5f824.
  Hard-won details: (1) system tab bar buttons carry no accessibility identifiers, tests find them by label in
  `app.tabBars`; (2) minimised = one button left, value "Collapsed" — tap it to expand (`expandTabBar()`), the test
  helper `tab()` does that; (3) a slow press-and-drag upward does not bring the bar back, a real flick does;
  (4) tab swipe now offsets only the visible screen and ignores touches on the bar/accessory (class-name check
  "TabBar"/"BottomAccessory" in `TabSwipe.swift`).
- **Haptics** (f59f541): destructive prompt (cancel workout, discard paused, finish with unticked sets) = one light
  impact (`Haptics.prompt`), was `.warning` notification.
- Shots: `pass6-before-*` / `pass6-after-*` (four tabs at rest and scrolled, profile-week, profile-stats, rest-ring,
  finish-summary, minibar, minibar-scrolled, history-axl; after-only reduce-transparency, taken with simctl after
  writing `com.apple.Accessibility EnhancedBackgroundContrastEnabled`).
- Verified (iPhone 17 Pro simulator, iOS 27.2): `swift test` 185 passed; full UI suite "Executed 54 tests, with 0
  failures", TEST SUCCEEDED; 0 new WidgetRenderer crash reports. Reduce Transparency: bar and accessory turn opaque
  (system). Accessibility XL: the bar keeps its size (system caps it). Not on a real phone yet; the iOS 26.0 fallback
  for the mini bar was not run (simulator is 27.2).

### Pass 7: flat bar like the Claude iOS app, real paging swipe (2026-12-11, build 3 feedback)
Johnny (screenshot of the Claude iOS app, `docs/reference/claude-ios-tabbar.png`): "make the bottom navbar match
Claude iOS app. Allow swiping tho between tabs and make it smooth".
- **Third bar in a row.** (1) Pass 4 (88a1420): flat bar with icon + label over a hidden system TabView. (2) Pass 6
  (bc5f824): system Liquid Glass bar that shrank on scroll, workout bar as its accessory. (3) Now: no container,
  four filled icons, no labels, selected = white icon on a 68 x 45 `field` capsule; it never shrinks. The glass bar
  could not look like the reference (glass, labels, minimise) and a system TabView only ever shows one tab, which
  rules out a swipe where both pages are visible.
- **Measured reference** (it is an iPhone 15 Pro Max shot, 1188 px wide = 2.763 px/pt, not 2.58): icon centres at
  1/5..4/5 of the width; glyphs ~19-20 pt; pill 68.4 x 45 pt, a plain capsule (fits a circle end exactly), centre
  52.5 pt above the screen bottom (4 pt into the home-indicator area); colours bg 24, pill 42, idle icon 116, white
  246 (grey levels). GymLog uses its tokens (bg, field, textDim, text). The earlier guess "56 x 36, radius 14" was off.
- **Pages** (`App/UI/TabPager.swift`): each root screen is its own UIHostingController in a UIKit container, moved by
  frame. Hard-won: SwiftUI `accessibilityHidden`, UIKit `accessibilityElementsHidden` and even `isHidden` on the
  NavigationStack views of pages inside ONE SwiftUI tree did not take them out of the UI-test tree (dumped:
  still listed). Separate hosting controllers + `isHidden` at rest + `accessibilityElementsHidden` on non-selected
  pages works. A first try with all pages in one SwiftUI HStack also hung at launch (the four-page-wide track sized
  its own measuring frame: a layout loop; fixed with a `Color.clear` base, then dropped with that approach).
  Pages never disappear, so Profile's stats refresh and Exercises' counts now key on `isActiveTab`. Hosting
  controllers do not inherit RootView's environment: RootTabs passes session, modelContext and tint by hand
  (anything new that RootView injects must be added there too).
- **Swipe**: own spring on a CADisplayLink (response 0.34, damping 0.92, keeps release velocity, a new drag grabs it
  mid-flight), commit by position + 0.2 s of velocity past half a page, iOS rubber band at the ends, pill and icon
  colours follow the fractional position. `CADisableMinimumFrameDurationOnPhone` added so it can run at 120 Hz.
  Guards unchanged (`TabSwipeGuard`, was `TabSwipeGesture`'s coordinator); the pan sits on the pages' container,
  so the bar, workout row and sheet never start it.
- **Frame numbers** (simulator, `-gymlogFrameStats`, 10 swipe round trips History<->Start / History<->Profile with
  1 s pauses, deltas of one run): new 40/1,510, 36/1,110, 27/1,130 long frames; the pass-6 build (HEAD c95bdcc, same
  test in a scratch worktree) 87/1,730, 103/1,280, 105/1,060. Tab taps: 33/890 new vs 24/1,900 old. Worst frame
  146 ms new vs 123 ms old (likely the first build of the Profile page). `Pass7Tests.testSwipeFrameStatsAroundHistory`
  (20 swipes, no pauses): 90 long of 1,320, worst 160 ms. The DEBUG reset button "R" did not reset during these
  runs (counts kept growing), so read deltas.
- **Tests**: `Pass7Tests` (bar labels, ids, 44 pt targets, even spacing; swipe keeps History scroll position and a
  pushed detail, selection follows; workout row above the bar, opens the sheet, a sideways swipe on the sheet changes
  nothing; frame stats). `Pass6ShotsTests` minimise checks REPLACED on purpose by: bar still there with four
  hittable buttons after scrolling, and scrolled to the end the lowest content of each tab ends above the bar
  (History narrowed with its search first). Helpers find `tabBar` / `tab-<id>`; Start's label is "Start workout".
- Shots: `pass7-before-*` / `pass7-after-*` (tab-start/history/profile/exercises, minibar, history-axl; after-only
  history-keyboard, mid-swipe), `pass7-compare-tabbar.png` (reference over GymLog at the same pt scale).
- Remaining differences: idle icons are textDim (blue-grey, a bit brighter than the reference's neutral 116 grey);
  pill is the bluish `field`; dumbbell glyph is wider than the reference's square glyphs; screens are 402 vs 430 pt.

### Pass 8: tick and finish feel, exercise on the Live Activity (2026-12-11, build 4 feedback)
Johnny: ticking a set and finishing should feel like the Strong app ("the app feels still"); the Live Activity should
show the exercise. He keeps today's summary after Finish (no "Next exercise" screen).
- **Reference, observed** (his recording `~/Downloads/Strong Workout recordings/ScreenRecording_12-01-2026
  19-15-05_1.MP4`, 1290x2796 at 60 fps; frames extracted with ffmpeg, read only):
  - Tick (set 4, ~2.4 s in): the row's green fill appears in ONE frame (no sweep/wash); the check fills from dark green
    to bright green over ~5 frames (~80 ms); the whole row's contents swell to ~1.04 (measured from the "4" and the
    check moving outward) and settle back by ~0.3 s; the reps field's focus ring fades out over ~150 ms; ~80 ms after
    the tick the thin "1:40" rest line grows into the tall blue bar (~100 ms) and pushes the rows below down; the
    keypad is replaced by the timer panel.
  - Finish (~7.3 s in, 30 fps frames): the workout sheet shrinks and cross-fades INTO the history card (~170 ms) while
    hundreds of grey stars burst at the top with three gold stars and "Great Job!"; the card then pops from ~60% to full
    size (~130 ms); stars keep falling for seconds; "Update Template" prompt after ~1 s.
  - **Assumed, not observable in a video:** Strong's haptics (GymLog keeps its own: rigid on tick, soft on un-tick,
    success on finish); un-tick motion (no un-tick in the recordings; GymLog just fades back); whether Strong honours
    Reduce Motion.
- **Tick** (fbae2ed): `SetRow` keyframe pulse on the row contents (1.035, 0.11 s up / 0.2 s down, fill stays inside
  the card), 0.15 s colour fade, check glyph bounce on tick only, rest bar `growY` transition, tick in one
  `Motion.perform` transaction (keypad -> timer panel slides). Reduce Motion: colour fade only. Comparison strip:
  `pass8-compare-tick.png` (columns Strong / before / after, rows ~0, 50, 100, 150, 300 ms after the tick).
- **Finish + state motion** (c2e2aa3): workout scales to 0.96 and fades as the summary rises from 0.94; summary
  numbers and cards rise 14 pt / fade in 50 ms apart (0.28 s each, first after 0.12 s); success haptic as before;
  stars stay PR-only (pass 4 decision; Strong shows them always). Add set / add exercise / any rest start or end
  (Skip, +/- to zero, running out, lock screen) now animate (`.animation(_, value: restTimer == nil)` on the workout
  screen). `pass8-compare-finish.png` (top Strong, bottom GymLog, same moments).
- **Live Activity** (3af25c0): `WorkoutProgress.currentExercise` (GymCore) + optional `ContentState.exercise`; lock
  screen header shows the exercise instead of "GymLog" (tail truncation, button keeps priority); expanded island has it
  on its own line above the bar; compact/minimal unchanged. Resting = the ticked set's exercise (also after the last set
  of an exercise, where `nextSetText` already names the next one); else next unticked; all done = last ticked. A rest
  that ran out in the background (stale) shows the next set's exercise.
- **Tests**: GymCore `currentExerciseFollowsTicksAcrossTwoExercises` (two exercises, rest running/paused/over, all
  done; mutations "ignore the timer" and "fall back to the first exercise" both caught). `Pass8Tests`: tick / un-tick /
  tick-untick back to back keep values and rest right; finish shows the summary; the real simulator lock screen
  shows the exercise name (springboard text, not "GymLog"); long name truncates in the gallery. No existing test changed.
- Shots: `pass8-before-*` / `pass8-after-*`: tick-mid (from screen recordings), tick-ticked, tick-unticked,
  finish-summary, liveactivity-gallery; after-only finish-mid, lockscreen (real lock screen, with the first-run "Allow
  Live Activities?" prompt), island-compact, liveactivity-gallery-long-name.
- **Verified** (iPhone 17 Pro simulator, iOS 27.2): `swift test` "Test run with 186 tests in 33 suites passed";
  full UI suite "Executed 64 tests, with 0 failures", TEST SUCCEEDED; 0 new WidgetRenderer crash reports. Two earlier
  full runs failed only `Pass8Tests.testTickUntickRecordsSetWithAnimation` at "tap set 2": the suite leaves the muscle
  strip expanded, so with the timer panel up set 2 is below the fold and out of the accessibility tree (test-only fix:
  abe4c2a sets the strip expanded and scrolls; 821e9ac's wait alone did not fix it). So `pass8-after-tick-ticked` shows
  the strip expanded and the before shot collapsed.
- **Not verified on a phone**: haptic feel, whether the pulse reads at 120 Hz, the expanded island (simulator cannot
  open it from tests; seen only in the DEBUG gallery).
- **Could break / watch**: the rest-change animation sits on the whole workout screen (any change in the same update
  animates too); summary numbers are invisible for their first ~0.15-0.4 s (VoiceOver focus on appear may read them
  late); the lock screen no longer says "GymLog" while an exercise is known.

### Pass 9: Instagram-style glass bar, smoother swipe, celebration on every finish (2026-12-11, build 4 feedback)
Johnny: "the bottom navbar needs to be redesigned too like better icon, swiping between doesnt feel as smooth and i
kind of want to go to instagram styled navbar again and keep it clean" / "look at instagram app man come on and see".
- **Fourth bar.** (1) pass 4 flat bar with labels, (2) pass 6 system glass TabView bar (shrank, labels), (3) pass 7
  flat Claude-app bar with a grey pill (never shrank), (4) now Instagram's floating glass capsule. The system TabView
  bar was not reused: it only ever shows one tab (no two-page swipe, the reason pass 7 dropped it), its minimised state
  collapses to one button instead of scaling, and it cannot be made this narrow. So: custom `GymTabBar` with the system
  `glassEffect` over the pass 7 pager (kept; it delivers the smooth swipe, see below).
- **Reference, seen** (Threads post by @theiosguy101, 2026-06-07, two iPhone screenshots of Instagram's iOS 26 bar at
  rest and after scrolling; `pass9-compare-tabbar.png` shows it next to GymLog at the same pt scale): floating dark
  glass capsule ~389 x 66 pt on a 440 pt screen (~25 pt side insets), bottom edge ~25 pt above the screen bottom;
  five icon-only tabs on ~74 pt slots, outline white icons ~25 pt; the selected tab (profile) sits on a lighter grey
  lens ~85 x 55 pt; after scrolling the whole capsule is ~0.83 of its size with every tab still there; content shows
  through. Also seen: a pre-glass Instagram test build (macmagazine.com.br, Oct 2025) with filled = selected, outline =
  idle. Press: shrinks as you scroll, comes back on scroll up / at the top; you can swipe between tabs.
- **Assumed, not seen:** the exact px/pt of the Threads screenshot (taken as 2.94, a 440 pt Pro Max; sizes are +-3%);
  the shrink/grow thresholds and spring (GymLog: 24 pt down shrinks, 12 pt up or the top restores, 0.32/0.86); whether
  Instagram's lens glides during a swipe (GymLog's does); how Instagram handles Reduce Transparency/Motion. An Android
  re-creation (github.com/georgearn/instanavbar_patch) was not used as a reference.
- **Bar** (8a3ed78): 312 x 62 capsule, `.regular.tint(bg 55%)` glass, 24 pt above the screen bottom, 74 pt slots,
  23 pt medium icons, outline/filled, white 13% lens 80 x 52 that follows the swipe, shrink to 0.84 towards its bottom
  edge. Shrink is driven by `PagerController`: `TabSwipeGuard` already sees every touch on the pages, so the pager
  KVO-observes the vertical scroll view under the latest touch (only while dragging or decelerating; the end bounce is
  ignored). Workout row: glass capsule as wide as the bar, 8 pt above it, follows it down when it shrinks. Pages' extra
  bottom safe area is now (bars height from the screen bottom + 8) minus the home-indicator inset, so content scrolls
  under the glass and every last row still ends above it. Reduce Transparency = opaque card capsule (shot), Reduce
  Motion = no lens glide or shrink animation.
- **Icons**: `pass9-icon-options.png`, three sets in the real bar: A person.crop.circle / clock / plus.app /
  dumbbell (shipped: three round-or-square glyphs of the same weight, dumbbell at 0.9), B person / list.bullet.rectangle
  / plus.circle / dumbbell (the list glyph is heavy when filled), C person.circle / book.closed / plus.square /
  dumbbell (the book reads as "library"). calendar has no `.fill` twin, so it was out.
- **Swipe: symptom** "doesn't feel as smooth". **Root cause, with evidence** (Instruments Time Profiler attached to the
  simulator app during `testSwipeFrameStatsAroundHistory`, `xctrace export` + a script that groups main-thread samples
  inside long frames, Points of Interest signposts marking each long swipe frame):
  (1) every tab change re-set each page's `UIHostingController.rootView` (pass 7 did this to flip `isActiveTab`), which
  re-ran the page roots' bodies in the frames right after release: `HistoryView.body` 92 samples incl. its month
  grouping of 1,349 workouts, Start's `TemplateCard`s 25, `prepareNavigationBar`; (2) `isActiveTab` flipped at release,
  so Profile's stats refresh and Exercises' counts started mid-settle; (3) far pages were built on first visit (pass 7's
  146 ms frame). After the fix `HistoryView.body` no longer appears during swipes.
  **Measurement trap:** ~88% of the main-thread samples inside the remaining long frames of the back-to-back test are
  XCTest's own accessibility snapshots (`XCTElementSnapshotRequest`, 30-70 ms each) taken before the next synthetic
  drag while the previous settle is still running. So pass 7's "40 of 1,510" style totals mostly measure the test.
  New: `FrameStats` also counts frames only while the pages move ("swipe" numbers), and
  `Pass9Tests.testSwipeFrameStatsPaused` pauses 1 s after each of 20 swipes.
- **Fix** (cff9a7a): page roots set once; `isActiveTab` from an observed `PageState`, flipped only at rest; all pages
  built one per main-queue turn ~0.8 s after launch (never while moving), laid out hidden at build.
- **Numbers** (iPhone 17 Pro simulator, 3 runs each, swipe-only frames): paused test before (HEAD + counters only,
  scratch worktree) 22/788, 23/784, 20/790 long, worst 78/74/79 ms -> after 0/820, 0/821, 0/820, worst 16 ms (also 0/821
  with the new bar). Back-to-back `testSwipeFrameStatsAroundHistory`: before 74/745, 82/735, 75/743 swipe-long (whole
  run 94-101 of 1,320-1,330, worst 128-168 ms) -> after 48/773, 47/775, 51/771 (whole run 77-82 of ~1,385, worst
  131-147 ms; the rest is XCTest snapshots, see above).
- **What did not work:** moving the pages by shifting a track view's bounds instead of each hosting view's frame
  (theory: frame moves re-lay out SwiftUI per frame). Measured no change (48-51 vs 47-51; paused 0 either way), so it
  was backed out. Not tried (no evidence needed it): UIScrollView paging; spring and direction-lock values are unchanged
  (response 0.34, damping 0.92, |vx| > 1.5 |vy|).
- **Celebration** (96b6630): every finish shows three stars popping in over "Nice work!" (gold + "New record. Nice
  work!" with a record) and stars falling from the top behind the summary (20 dim / 4 s, or 40 with a third bright /
  6 s with a record). Reduce Motion: no falling stars. Summary kept.
- **Tests changed:** `Pass7Tests.testBarButtonsLabelsAndSelection`: "centres at 1/5..4/5 of the width" (the Claude
  app's geometry) replaced by "evenly spaced and centred" (the capsule is narrower on purpose); the 44 pt targets,
  labels, ids, one-selected and "top within 90 pt of the bottom" checks stay. `Pass6ShotsTests`: the "never hides"
  check is unchanged in code (bar exists, 4 buttons, all hittable after scrolling, last content above the bar), only its
  comment now says it shrinks. New `Pass9Tests`: floating geometry; shrink on scroll down / back on scroll up on all four
  tabs and back on a tab change; workout row above the shrunk bar; paused frame stats; finish always celebrates. New
  `Pass9ShotsTests` (PASS9_PREFIX before/after) and its icon-options test.
- Shots: `pass9-before-*` / `pass9-after-*`: tab-start/history/profile/exercises, history-scrolled (after: shrunk),
  history-keyboard, minibar, minibar-scrolled, mid-swipe (from `simctl io` during `testMidSwipeHold`), finish-summary,
  start-axxxl, history-axxxl (largest accessibility size: the bar keeps its size); after-only finish-celebration,
  reduce-transparency (simctl `EnhancedBackgroundContrastEnabled`); `pass9-icon-options.png`, `pass9-compare-tabbar.png`.
- **Verified** (iPhone 17 Pro simulator, iOS 27.2): `swift test` "Test run with 186 tests in 33 suites passed"; full UI
  suite "Executed 71 tests, with 0 failures", TEST SUCCEEDED; 0 new WidgetRenderer crash reports. Frame lines in that
  run: paused "swipe 820 long 0 worst 16ms"; back-to-back "swipe 770 long 56 worst 54ms" (47-51 before the new bar:
  the glass bar and its per-frame lens cost a little in the simulator's software renderer; paused stays 0).
- **Not verifiable off a phone:** real Liquid Glass look and cost (the simulator renders glass on the CPU), 120 Hz
  feel of the swipe and the shrink spring, haptics. Frame numbers are simulator-only, compare side by side.
- **Could break / watch:** the bar shrinks off any vertical scroll view touched on a page (a vertically scrolling
  sheet is not a page, so not that); content now runs under the bar, so anything that relied on the bar's opaque
  background (screens drawing to the very bottom) shows through the glass; the pager reads the window's bottom inset
  (a device without a home indicator gets the full 24 pt gap plus bars as inset); pages are all built at launch now
  (+ memory, Profile's first stats query runs ~1 s after launch even if he never opens Profile); `isActiveTab` flips
  ~0.3 s later than before (after the settle), so Profile/Exercises refresh a beat later after a swipe.

### Pass 10: tick and finish matched to the reference, Start tab icon (2026-12-13, build 5 feedback)
Johnny: make the feedback when you finish a set or a workout "similar or the same as strong workout ... refine it";
the plus on the Start tab "makes me think its something for like adding a new thing".
- **How it was measured:** his three recordings (`~/Downloads/Strong Workout recordings/`, read only) and GymLog
  recorded with `xcrun simctl io <id> recordVideo` while `Pass10Tests.testRecordTick` / `testRecordFinish` play, both
  resampled to a uniform 60 fps (`ffmpeg -vf fps=60`; extracting with `-fps_mode passthrough` + `showinfo` pts
  scrambled the frame order of the simulator's VFR files, don't), t0 = the first frame that changes. Strips:
  `pass10-compare-tick.png` (reference / build 5 / pass 10 at 0, 50, 100, 150, 300 ms) and `pass10-compare-finish.png`
  (reference over GymLog at 0, 100, 170, 300, 500, 1000, 2000, 3500 ms).
- **Two measurement traps (hard-won):** (1) an XCUITest element query right after a tap (`check.tap();
  check.label`) runs an accessibility snapshot on the app's main thread (~150 ms) and froze the first recordings, so
  the recording tests tap by coordinate and query nothing for 2 s; (2) Pass 8's `tick-mid` strips had the same
  problem. Main-thread work was found with `xctrace` Time Profiler attached to the simulator app (start it ~5 s after
  launch; attaching during launch hung the app).
- **Tick, reference (60 fps):** row green in ONE frame (#253935 on #252a30), check bright green by ~33 ms, contents
  grow to ~1.044 by ~50 ms, hold to ~150 ms, back by ~250 ms; focus ring fades 0-150 ms; keypad stays until ~83 ms, then
  the timer panel replaces it at once and the rest line grows into the bar (~83-150 ms). The tick in the recording IS
  the last set of the exercise (set 4 of 4): nothing extra happens for a last set. No un-tick in any recording.
- **Tick, build 5:** fill faded in over 0.15 s to a dim #12301F, check bright only by ~100 ms (the system button's
  pressed dimming faded it in), rest bar already there at 0-50 ms (one transaction), pulse 1.035.
- **Tick, now (measured, simulator):** row (#1A4A30) and check green in the tap's frame; pulse starts ~50 ms, peaks
  ~117 ms, back ~220 ms; rest bar starts ~100 ms, full ~165 ms; ring fades ~100-200 ms. Root causes fixed on the way:
  the check button's pressed highlight (now `InstantButtonStyle`); every tick re-ran History's `@Query` (~1,350
  workouts, ~30 ms) and Start's cards under the sheet, then the save (~10-15 ms) and the Live Activity sync (~25 ms),
  all in the tick's first frames. Now: History freezes its list while the workout sheet is up; the tick's save waits
  0.35 s (`saveSoon`; any other save, Finish or leaving the app saves sooner); the Live Activity sync after a rest
  change waits 0.35 s; the rest bar + timer panel come in a second step (`Motion.restDelay` 50 ms; 80 ms landed at
  ~115-145 ms in the simulator). Remaining gap: SwiftUI animations still start ~50 ms after the green frame in the
  simulator (Start's today query still re-renders its cards, ~25 ms); ring fade starts ~100 ms late.
- **Haptics (not visible in video):** was `rigid 0.8` inside `toggleSetDone`, after the placeholder lookup and rest
  bookkeeping but before save; now `rigid 1.0` first thing in the check button, then `prepare()` for the next one;
  un-tick `soft 0.5`; finish success notification unchanged. Watch / lock-screen ticks keep their old path.
- **Rest timer ending, reference:** bar sits at 0:00 ~0.5 s, screen dims in ~50 ms, card ("Rest Complete!") fades
  in ~120 ms, stays ~1.47 s, everything goes in ~100 ms. GymLog already had the same card: now 1.5 s (was 2.5) and
  0.12 s fades.
- **Finish, reference:** workout sheet shrinks/fades into the history card ~170 ms, the card squashes then pops to
  full size by ~370 ms, a dense burst of grey/white stars from the header covers the top half within ~100 ms and stays
  mostly there for ~2 s, nearly gone by ~3.5 s; gold three-star header from ~100 ms. **Now:** collapse 0.17 s,
  card pop 0.6 -> 1 from 0.15 s, gold header stars from ~0.2 s, 220-star burst (300 + gold with a record) spread by
  ~0.3 s, mostly in the top half, gone by ~4 s; in front of everything, never takes a tap (`testDoneDuringCelebration`).
  Differences left: the reference's grey backdrop flash behind the shrinking sheet (not copied); its burst is visible
  ~50 ms sooner; its "Update Template" prompt (GymLog's alert is unchanged).
- **Icon:** `pass10-start-icon-options.png` (pass 9 plus.app, A play, A2 play.circle, B figure.strengthtraining
  .traditional, C dumbbell + list.bullet, D bolt, D2 flame; Start selected and idle). Shipped A2 `play.circle`: the bare
  triangle read light next to the two round glyphs; B and list.bullet have no `.fill` twin (selected = idle glyph);
  flame already means the week streak in the widgets; bolt says "quick", not "start". Resume already used play.fill.
  "Start an Empty Workout" now uses play.circle too. Watch and widgets had no plus for start.
- **Tests:** `swift test` "Test run with 186 tests in 33 suites passed"; full UI suite "Executed 76 tests, with 0 failures", TEST SUCCEEDED (iPhone 17 Pro simulator, iOS 27.2; a first full run had 2 failures: Pass8Tests.testFinishShowsSummary, same race as below, fixed the same way, and CoverageTests.testCoverShots, the simulator keyboard's search key off screen, passed on rerun); WidgetRenderer 0 new crash reports across both runs.
  Tests changed: `Pass9Tests.testFinishAlwaysCelebrates` and `Pass8Tests.testFinishShowsSummary` scroll to each set
  before tapping it (with the muscle figures
  expanded, as Pass8Tests leaves them, set 2 is under the timer panel; it passed before only because the lookup raced
  the panel's slide-in; build 5 passes, this build failed without the scroll). Seen while checking: `WorkoutFlowTests
  .testA_MainLoop` fails on build 5 too when run alone right after Pass8Tests (figures expanded, set 2 under the keypad),
  not touched. New `Pass10Tests` (record tick / finish, Done during the celebration, shots, icon options).
- Shots: `pass10-before-*` / `pass10-after-*`: tick-ticked, finish-mid (after: from the recording at +500 ms; before:
  pass 9's celebration shot), finish-settled, tab-start/history/profile/exercises (each tab's bar); after-only
  finish-1s; `pass10-compare-tick.png`, `pass10-compare-finish.png`, `pass10-start-icon-options.png`.
- **Only a phone can judge:** haptic strength/timing, whether the 50 ms rest delay and the pulse read the same at
  120 Hz (all timings above are simulator timings), star burst cost on the GPU, whether the 0.35 s save delay is ever
  noticed (a kill within 0.35 s of a tick loses that tick and, since the verifier fixes, its rest too).
- **Could break / watch:** History shows the list as it was when the workout sheet came up (refreshes when it goes
  away); the tick's save and the Live Activity's update after a rest change are 0.35 s later than before; the rest
  timer starts 50 ms after the tick but is dated from the tick; a tick and un-tick within 50 ms leaves no rest (guarded).
- **Verifier pass on the deferred save (2026-12-13), all fixed:**
  1. (P2) The rest timer was stored (App Group, notification) ~50 ms after the tap but the tick ~400 ms after: a kill
     at ~0.58 s relaunched with the set unticked AND a running rest bar + "rest complete" notification. Now a rest
     change made while a tick's save is pending stays in memory (the UI shows it) and is stored with that save
     (`DeferredSave.timerChanged`, `WorkoutSession.reportTimer`); on launch and on return to the foreground a stored
     rest whose set is unticked or gone is dropped and its notification cancelled (`RestRestore.keep`).
  2. (P2) `saveSoon` was a debounce, re-armed by `startRest` 50 ms after every tick, and the focus-change save was
     skipped while one was pending: ticking sets <0.35 s apart postponed the save without end. Now one fixed deadline
     (`DeferredSave.requestSave`: the first change arms a save 0.35 s out, later calls never move it); any other save
     runs at once and clears it; `commitPendingEdits` no longer skips. One exception, kept on purpose: the check
     button's own focus clear (50 ms into the tick, `focusClearedByTick`) does not save, because the only change to
     save is the tick itself, already due. Saving there put ~100 ms of main-thread work (save + timer store +
     notification + Live Activity) into the tick's first frames (measured: animation frozen frames 1-7).
  3. (P2, phone) The Live Activity update after a rest change waited 0.35 s and the leaving-the-foreground request
     was dropped while it was pending. The controller's own delay is gone (a tick's rest only reaches it with the
     tick's save, after the animation); leaving the foreground runs `commitPendingEdits`, which now saves whenever a
     deferred save is pending (`DeferredSave.mustSaveOnLeavingForeground`), releasing the held timer and the Live
     Activity sync at once; Finish and Cancel save, same effect.
  4. (P3) A double tap on Finish landed its second tap on the summary's Share button and opened the share sheet. The
     summary's top row (Close, Share) swallows taps for its first 0.5 s; Done is live at once.
  5. (P3) The delayed rest start read `set.isCompleted` before checking `set.isDeleted`; reordered.
  Tests: `DeferredSaveTests` (4, GymCore; each shown failing on the old semantics first) and `Pass10SaveTests`
  (kill 0.58 s / 0.20 s after a tick, relaunch, tick and rest bar agree; double tap on Finish opens no share sheet).
  On the old code: kill at 0.58 s relaunched "ticked=false restBar=true", and the double tap opened the share sheet.
  Tick timing re-recorded 4 times each, old vs new (frames at 60 fps after the green frame, pulse / rest bar start /
  rest bar full): old 2-5 / 3-7 / 14-17, new 2-5 / 4-7 / 13-16: same within the simulator's noise;
  `pass10-compare-tick.png` unchanged.

### Sweep 1: backups, and iCloud switched off for now (2026-12-22)
- **What it does:** a full backup file after each finished workout, import, restore, delete-all and Back Up Now, plus
  after edits (at most every 10 min; during a workout only once it is idle for 30 min, "Safety 1"). Settings > Backup shows the last one and restores any of
  them. Code in `App/Backup/` and `GymCore` (tests: `BackupTests`, `BackupUITests`).
- **iCloud is OFF in this build**, because the app id does not have the iCloud capability and a signed archive fails.
  Backups go to the phone only; Settings says "On this iPhone only". **Deleting the app deletes them too.**
- **To switch iCloud on:**
  1. developer.apple.com > Identifiers > `com.johnnyly.gymlog` > iCloud, with the container `iCloud.com.johnnyly.gymlog`.
  2. Uncomment `include: [project-icloud.yml]` at the top of `project.yml`.
  3. `xcodegen generate`, then commit `App/GymLog.entitlements` and `App/Info.plist`.
  No Swift change: the app looks for `NSUbiquitousContainers` in its Info.plist (`BackupPlaces.buildHasCloud`).
- **CloudKit trap:** with an iCloud entitlement present, SwiftData tries CloudKit by itself and refuses this schema, so
  the store does not open. Every `ModelConfiguration` must say `cloudKitDatabase: .none`; always go through
  `GymStore.configuration(url:)`.
- **Pruning rule**, per folder and only for backups made by this installation. Kept: the one with the most workouts,
  however old; the newest 5 regular ones; the largest of this month and of each of the 6 months before; the newest 3
  taken before a restore or a delete-all; the newest one taken before an app update added workouts ("Before import",
  own slot); the one just written. Order is by sequence number, not by the clock.
- **Restore replaces the whole store while the app runs.** `SharedStoreAccess.isReplacing` stops lock-screen and
  notification buttons, the watch bridge holds watch commands (`storeWillBeReplaced`), then `AppBoot.reopen()` opens a
  new container and session, and the bridge replays what it held. The old `WorkoutSession` stays in memory after a
  restore (what holds it was not found), so `retire()` cuts its observers and timers. Any new observer or timer in
  `WorkoutSession` or the rest controller must be undone in `retire()`.
- **Only a real phone can confirm:** the store opens after updating over the installed build; a lock-screen or
  notification Done during and after a restore; a watch Done sent during a restore reaches the restored store; backup
  time and size with real photos. Once iCloud is on: files show up in Files > iCloud Drive > GymLog, a delete and
  reinstall offers the restore, and the not-signed-in and storage-full messages.

### Sweep 1, the rest: alerts, watch, workout screen, lists, tabs (2026-12-22/23, build 7)

Six builders on separate branches, merged on `sweep1`, then moved to master. Backups are in the section above.

What changed for the person using it
- Lock-screen timer: the resting card has a Done button as well as Skip, one name line, and the alert reads "100 lb x 13, set 2 of 4" plus the exercise.
- Watch: rest-over alert with Done / +15 s / Open, a "Rest over" screen, digits sized to the ring.
- Workout screen: scrolls to the next set by itself, every key on the keypad is a full-size target, cancel prompt says "Discard Workout" / "Keep Going", the summary ignores taps until it has settled (1 s).
- History and Exercises: search runs off the main thread (180 ms wait), decimal comma is accepted, empty states share one style.
- Tabs: tapping the current tab pops to the top; a fade sits behind the bar; first frame at launch went from about 590 ms to about 130 ms.
- A fresh install now asks before importing the bundled history.

Lessons worth keeping
- iOS ignores a Live Activity `staleDate` that is less than 120 s after the card's last update while the app is suspended. A short rest therefore cannot flip to "rest over" by itself; that is why the resting card carries Done.
- Who buzzes: the phone owns the rest-over alert once it has confirmed the timer; the watch only alerts for a timer the phone has not confirmed. A watch tick that arrives late logs only its own set. A queued watch Finish is dropped if it is over 2 minutes old or the phone has newer events (`App/WatchSync/WatchReplay.swift`).
- Slow tab changes were caused by every page reloading on the `isActiveTab` environment flag flipping mid-swipe. The flag is gone. Use `.onTabShown { }` (`App/UI/TabPager.swift`), which runs 0.4 s after the pages come to rest. Slow frames on a tab change: 15/13/14 before, 0/0/0 after.
- XCUITest overstates jank: an element query right after a tap stalls the app about 150 ms, and accessibility snapshots add slow frames to taps and list scrolls. Measure with `-gymlogFrameStats YES` and timed gestures, not queries.
- The read-only store the widget and notification actions open must also pass `cloudKitDatabase: .none`, or it fails once the iCloud entitlement is on (`SystemQuickSet.makeReadOnlyContainer`).
- `SafetyUITests.testKeypadValueSurvives...` fail if the muscle figures are expanded when the keypad opens. Collapse the strip in setup. This was a test problem, not an app bug.
- Run long suites under `caffeinate -dims` and on mains power. The Mac slept twice on battery and froze the simulator.

Checked (simulator only, iPhone 17 Pro, iOS 27.2, branch `sweep1` at 7762f52)
- UI: "Executed 129 tests, with 17 tests skipped and 0 failures". The 17 are screenshot and frame-count tours that only run on request, plus four Live Activity tests that need their own run (they passed alone on the builder branch).
- Core: "Test run with 246 tests in 42 suites passed". Renderer and app crash reports during the run: 0.

Still only a real phone or watch can confirm
- The 120 s stale rule, the Dynamic Island expanded view, real glass and 120 Hz smoothness, haptics.
- That the watch and phone do not both buzz, and the watch alert buttons.
- That the store opens after updating over build 6 (only a simulated upgrade was checked).
- Real iCloud upload and restore (off until the App ID has iCloud; steps in the section above).

Left as is
- Three pages each block the main thread 110 to 150 ms once at launch.
- The rest line under a set is smaller than 44 pt.
- The About video button truncates at the largest text size.
- The watch target has no time-sensitive entitlement (skipped to avoid a signing risk).
- Agent worktrees and branches under `.claude/worktrees/` are merged and can be removed when Johnny says so.

Next: iCloud backup on (when Johnny says "iCloud is on"), then `docs/PLAN-FEATURES-1.md` (gym visits, progression hints, PR moments). Tool: Claude Code.

### Bundled history updates and CSV export (2026-12-26)
- **New rows in `data/strong_workouts.csv` reach an installed app by themselves**, once, about 2 s after launch: `BundledImport`
  compares the file's hash, saves a "Before import" backup and adds only workouts newer than the last row of the file imported
  before. Strong only appends, so older rows are never added. Nothing is added when nothing of the earlier file is in the store.
- **The CSV has no time zone.** The bundled file is read as US Eastern (`BundledImport.fileTimeZone`). Matching works in any zone:
  same sets, and starts that differ by whole quarter hours (`StrongCSVImporter.matches`).
- **Lesson: a SwiftData save writes whole rows.** A background context that read an exercise before he renamed it wrote the old
  name back. Imports of up to 100 new workouts are now rehearsed in the background and written by the main context in one short
  save, only if nothing was saved meanwhile (`addSafely`). Do the same for any other background write.
- **Known edges, left as is**
  - A manual import of more than 100 new workouts still writes from a background context: an edit saved while it runs can be lost.
  - A phone that first imported in another zone keeps those starts; the new rows have the true Eastern moment.
  - Restoring a backup checks the bundled file again, so a December 10-11 workout he had deleted before making that backup is
    added again.
  - The same workout logged in both apps with any difference in the sets shows up twice.
  - A GymLog workout with the same sets whose start is an exact number of quarter hours from a Strong row (to the second, so in
    practice only after editing its start) counts as that row, which is then not imported.
  - The CSV cannot hold workouts without sets, templates, measurements or photos.
- **Shipped as build 8** (master b27a2f2, TestFlight VALID 2026-12-26). Checked in the iPhone 17 Pro simulator only: UI "Executed 145 tests, with 18 tests skipped and 0 failures", core "265 tests in 44 suites passed" + "Executed 51 tests, with 0 failures". On the phone still to confirm: the update adds exactly 9 workouts (Dec 10-11) and their times look right next to older ones; letter-strip haptics; profile photo picker.
- **Second verifier pass (2026-12-26, on e8463af): SHIP, no P0/P1.** Items it found (the P2 is fixed, the P3s are open):
  - **P2, FIXED (2026-12-26, Claude Code): crash if a workout was deleted while the update was counting or rehearsing**
    (`BackingData.swift:1154 Fatal error: This model instance was invalidated`).
    - Cause: fetching workouts loads their exercises and sets only when they are read. A delete saved on the main context in
      between leaves a model without a row, and reading it can't be caught. Not only `blocks(of:)`: the template pass and the
      PR pass (`Stats.computePRs`) of a rehearsal crashed the same way.
    - Fix: counting and rehearsing read a private copy of the store file, as backups already did (`BackupExport.withCopy`). A
      delete meanwhile is seen by `SaveWatch`, so it is rehearsed again (10 times at most, then `Busy`).
    - Did not work: writing the result back by `persistentModelID`. One read from the copy is not found in the real store and
      crashes (`BackingData.swift:1163`). PR flags and template dates now go by `id`, through a fetch.
    - Verified: `BundledUpdateTests.deleting...` (4 tests, a store file; `StrongCSVImporter.afterFetch` deletes at the exact
      moment); each killed the test process before. Core tests on the Mac only, not in the simulator or on the phone.
    - Still reads the live store: a manual import of more than 100 new workouts, the first import, and the CSV export
      (`StrongCSVExporter`). A delete during one of those can still crash.
  - P3: `isCovered` never uses up a match (one GymLog workout can hide two identical Strong ones 20 min apart); set matching
    ignores distance and time (no cardio rows in his file); an open GymLog workout overlaps everything up to now (manual import
    only); a bodyweight set with no weight vs Strong's 0 is added twice.
  - P3: a restore that fails still clears the "already imported" note (`BackupCenter.swift:317` runs before the replace).
  - P3: no cancel or timeout on a manual import; a file read that never returns keeps Back off until relaunch.

- **Verifier on the delete-crash fix (74cfa1d, 2026-12-26): SHIP, nothing above P3.** Parent trapped in its probe, the fix did not
  in 104 timed runs plus a release build; store copy is one `VACUUM INTO` snapshot (2,000 copies during 37,238 saves: none torn
  or stale); backup bytes identical before and after. UI: BundledUpdate + Backup + Settings "Executed 20 tests, with 0 failures".
  Left open (P3): a force-quit mid-copy leaves `backup-copy-*` (about 1 MB) in the temp folder, nothing sweeps old ones; two
  sets sharing an `id` would get the same PR flags (no known way to create that); when the automatic update gives up after 10
  rehearsals it only logs, and retries next launch. Shipped as build 9 (master, TestFlight VALID 2026-12-26).

### Refine 2: Account sheet and one type scale (2026-12-26)
- **Settings map.** The gear on Profile opens "Account": profile card (name, photo, count), backup status, then five screens.
  Personal (name and photo, height, weight, measurements, units) · Workouts (default rest, weekly goal, one-tap start, always
  update template, timer sound and haptics, video channel) · Data (backup, import, export, counts, Delete all data alone at the
  bottom) · Apple Watch & alerts (read-only status, link to iOS Settings) · About (version, credits). Files:
  `ProfileSettingsView` (the list and `SettingsRoute`), `SettingsScreens`, `DataSettingsView`, `ExportDataView`, `SettingsParts`.
- **Debug:** `-gymlogScreen settings`, `settingsPersonal`, `settingsWorkouts`, `settingsVideo`, `settingsData` (exports,
  re-imports, must add 0), `settingsDataTop`, `settingsAlerts`, `settingsAbout`. UI tests: `openSettings("Data")`, `closeSettings(from:)`.
- **Style tokens** are in `App/UI/Style.swift` (`screenTitle`, `sectionTitle`, `rowTitle`, `rowValue`, `rowSub`, `captionText`,
  `GroupLabel`, `Metric`, `SheetCloseItem`). Boldness is size and space, not heavy fonts. Blue only for the one main button,
  switches and charts. A sheet with nothing to save closes with the round X; one with changes has Cancel and Save.
- **Where the design spec was not followed:** the X is the system's 44 pt glass circle (not 40); grey pills stay 52 pt because the
  workout screen shares them; height is not in Edit Profile (it saves at once, that sheet has Cancel); titles are small at
  accessibility text sizes, because a large title is cut off instead of wrapping.
- **Name and photo** are a setting and one file (`ProfileIdentity`), on this iPhone only: not in backups, and kept by Delete all
  data (its prompt says so). Restore, export and delete are off while an import runs, and Back is hidden.
- **Only a real phone can show:** picking a profile photo from the real library, the status rows with a paired watch, and the
  iCloud wording of the backup card once iCloud is on. Tool: Claude Code.

### Recaps: week, month, year (2026-12-30)
- **Where.** The "Recap" card at the top of Profile shows the newest week with workouts; tap opens the Recap sheet on this week.
  Files: `App/Features/Recap/` (`RecapModel` loading and cache, `RecapView` the sheet, `RecapParts` the shared pieces,
  `RecapYearStory`, `RecapShare`, `RecapCard`). All numbers come from GymCore's `RecapStats`; nothing is stored.
- **A sheet, not a pushed screen:** a rightward swipe on a pushed screen means "back", here it means "the period before".
  In Year a swipe turns the story's page, so only the arrows change the year.
- **Cache:** one result per period in memory (`RecapStore`), dropped on every save, on a new day and on restore. Loads run one at
  a time. Simulator: week about 50 ms, month 150 ms, year 570 ms.
- **Gains are real sets** (Johnny, 2026-12-30: an estimated max was confusing). `LiftChange` in the engine: the best set (heaviest,
  then most reps) of the first fifth of a lift's sessions against the last fifth. Listed only if it got heavier, or kept its weight
  with more reps; ranked by pounds added, then percent, then reps. When the last fifth is 3+ sessions, its weight must have been
  used in 2 of them, so one heavy day is no gain (without this Hip Adductor 130 and Hack Squat 155, one day each, led 2026).
  The line is the heaviest weight of each session. 2026: Seated Row 85 lb × 10 → 100 lb × 8, Hip Adductor 100 × 15 → 115 × 15,
  Triceps Extension 50 × 7 → 60 × 11. The records list says "Best set" for a best estimated max.
- **Comparisons:** "vs this point last month" while a period runs, otherwise the real name ("vs October").
- **During a break:** Profile says "No workouts this week. Last: Dec 11."; the "Week streak" tile and the widget's streak are
  hidden at 0.
- **Debug:** `-gymlogScreen recapWeek|recapMonth|recapYear|recapEmpty`, `-gymlogNow 2026-11-27` pins now (Profile too),
  `-gymlogRecapDate 2026-10-15`, `-gymlogRecapPage 0...5`, `-gymlogRecapFail YES`, `-gymlogRecapShareOut <path>`.
- Tests: `UITests/RecapTests.swift`. Pictures: `docs/reference/shots/recap1-*.png`. Tool: Claude Code.

### Safety 1: no logged workout lost silently (2026-12-29, Claude Code, branch only)
- **Forgotten workout.** Finish looks for the first break of more than 3 h in what he did (sets ticked, last edit; paused time
  is no break). There is one: the Finish button asks "End at last set (time)" (default) or "End now". Paths without a question (watch,
  "Finish It and Start New") take the default. A resume counts as being there; an end time he set himself wins. Pausing
  a forgotten workout stops it at its last set too, so finishing it later is not days long. Rule: `ForgottenWorkout` in
  `GymCore/OpenWorkout.swift`.
- **Backups with a workout open** run once it was idle for 30 min (`OpenWorkoutBackup`). iOS suspends the app, so such a
  backup is made when he is next in the app or leaves it, not while the phone lies in a drawer. An open workout is in the
  file with its sets, and never counts towards "most workouts" (pruning, "biggest ever").
- **Failed saves** (`SaveRetry` = the rules, `SaveFailures` in `StoreErrorView.swift` = the loop): every 5 s, 12 times, then a
  Retry button. Ends on any successful save of that context, on `retire()` (restore), or when the store is being replaced.
  Leaving the app saves through `commitPendingEdits`, as before.
- **Lock-screen and notification buttons** report a failed save like the app does, and leave a note in the App Group
  (`LockScreenFailureStore`): if iOS ends the process first, the next launch says a set was not saved.
- **Making saves fail for real in a test:** `setrlimit(RLIMIT_FSIZE, 0)` refuses every write of the process with an I/O error and
  can be undone. What did not work: SQLite triggers (Core Data takes them for a merge conflict and kills the process) and a
  second connection holding the write lock (the save blocks for minutes). UI tests steer the app with files,
  `App/System/SafetyDebug.swift`.
- **Upgrade guard:** `Tests/Fixtures/shipped-<commit>.store` was written by the shipped models (0358efc, build 9);
  `ShippedStoreTests` opens every fixture with today's models. Never regenerate an old one. After shipping a build whose
  `Models.swift` or `Enums.swift` changed, add one, from the repo root:
  1. `mkdir -p /tmp/shipped && git archive <commit> Packages/GymCore App/Features/Start App/WatchSync Watch data | tar -x -C /tmp/shipped`
  2. If that commit has no `ShippedStoreTests.swift`, copy today's into it.
  3. `GYMLOG_WRITE_FIXTURE=$PWD/Packages/GymCore/Tests/Fixtures/shipped-<commit>.store swift test --package-path /tmp/shipped/Packages/GymCore --filter ShippedStoreTests/testWriteFixture`

### Safety 1: verifier pass (2026-12-30, on 547615f): HOLDS, no P0/P1
Open, not fixed:
- P3: `SaveFailures.saved(_:)` clears every "set from the lock screen wasn't saved" note after any successful save.
- P3: after a failed lock-screen Done the old rest timer runs on and the rest taken is overstated; the card stays unchanged
  until a save works.
- P3: in-app changes lost to a kill while saves fail leave no note at next launch (he saw the banner before leaving).

Fixed 2026-12-30 (with Health 1):
- **P2: a late tick defeated the forgotten-workout rule.** Symptom: sets ticked Monday, one more Wednesday, Finish: no question,
  48 h long. Cause: `ForgottenWorkout.end` looked only at the newest tick. Fix: it walks ticks, the last edit and pauses in order
  and stops at the FIRST break over 3 h (exactly 3 h is none); the end is the last set ticked before it. Later sets stay in the
  workout. Finish asks; watch Finish, "Finish It and Start New" and Pause take that end. Verified: tests written first and seen
  failing (`OpenWorkoutTests`, "Breaks"), `SafetyFixTests/testASetAfterABreakDoesNotHideTheBreak`.
- P3: nothing ticked and no edit known: ends now instead of a zero-length workout.
- The watch's Health workout ends at the phone's end, also after a late Finish. `HealthRecorder` uses the same break rule.
- **Verifier, second pass (on 8ab330f), fixed 2026-12-30:** a break counts only with a set before it, and the end must be after
  the start. Before: paused and resumed before the first tick, all sets two days later: ended before any set was done; start moved
  past every ticked set: zero minutes long. Both now end now (`testABreakBeforeTheFirstSetIsNone`, `testNeverEndsAtTheStart`).
- Still so: only the newest edit is kept, and a set's time is when it was last ticked. So the break is invisible when every set was
  ticked after it (opened Monday, all sets Wednesday, or all re-ticked): that ends now.

### Health 1: the phone starts a strength workout on the watch (2026-12-30, Claude Code, branch only)
- **Start.** `PhoneWatchBridge` hears every session change and tells `WatchWorkoutLauncher` (`App/Health/`), which calls
  `HKHealthStore.startWatchApp`: once at the start or a resume, once more at the first tick after a failed try, then never again
  for that stretch (`WatchWakePolicy` in `GymCore/WatchWake.swift`, kept on disk). `WorkoutSession` is unchanged and never waits.
- **Health is never asked on the main thread (P1 of the verifier, fixed 2026-12-30).** *Symptom:* with the health service hanging, the
  app froze after a tick; killed then, the ticked set was gone. The first call after a restart took 17 s with nothing wrong. *Cause:*
  `authorizationStatus` blocks its thread; it ran on the main thread at every session change, before the tick's delayed save
  (0.35 s), and before looking whether there is a watch or the switch is on, so it was never settled either. The test fakes skipped
  the call. *Fix:* every Health call goes through `PhoneHealth` (own serial queue, `App/Health/PhoneHealth.swift`); the main thread
  only looks at the switch and at what the watch link last reported (`PhoneWatchBridge.hasWatchApp`); sending to the watch has its
  own queue too. Switch off, no watch or Health refused: the stretch is given up at once (`WatchWaker.givenUp`), until the switch,
  the permission or the watch changes. A late answer (20 s) wakes nothing. *Rule:* never call `HKHealthStore` or `WCSession` in
  the path of `.gymlogSessionChanged`. *Verified:* `HealthTests/testFrozenHealthServiceIsNeverFelt` (seen failing before), and with
  the simulator's real `healthd` stopped (`kill -STOP`) and a watch paired: tick, kill the app, the tick was in the store; start,
  ticks, pause, resume, finish and a second workout ran at their normal times. Discard only with the fake.
- **Watch.** `WatchAppDelegate` gets the wake; `WorkoutManager` owns the session, no screen needed. All rules are in
  `GymCore/HealthRecorder.swift` (pure, tested); `WorkoutManager` only carries out start / end / discard / delete.
- **Pauses:** one Health workout per active stretch, as before. Resume wakes the watch again; a paused
  workout never does.
- **Background-start race (found and fixed 2026-12-30).** *Symptom:* in 1 of 2 resumes with the watch app closed, no second
  Health workout. *Cause:* the phone's snapshot can reach the freshly launched app before `handle(_:)` does; watchOS refuses a
  session started in between ("cannot start a workout session while in the background"), and because the state change came
  before the error it was read as "another app took over" and blocked for good. *Fix* (`WorkoutManager`): in the background a
  start is only allowed within 30 s of the wake, and an unexpected end waits 0.5 s for its reason.
- **Real end:** `WatchSnapshot.ended` (new, optional) lists the last 5 finished or discarded workouts with their true end;
  `EndedWorkouts` on the phone fills it. Finish tapped on the watch waits up to 2 min for the phone's word, then ends at the tap.
- **Cap:** nothing changed for 3 h: ends at the last ticked set (nothing ticked in this stretch: discarded), even if the phone is
  in contact, and does not start again for later sets. The phone's default end is the same set. If he picks "End now" after such
  a break, Health keeps the earlier end: a saved Health workout cannot be made longer.
- **Discard** saves nothing; a part already saved before a pause is deleted.
- **Another app's workout** (or any session error): left alone, no retry for that workout. A session broken off after more than
  a minute is saved up to its last ticked set, without one it is discarded (it may be noticed hours later). Apple documents that the second session to start ends the first and offers no way to look
  beforehand, so starting GymLog may end a workout running in Apple's Workout app.
- **Permission:** the phone asks at the first workout with a watch paired, or at the switch (Settings > Workouts > Record on
  Apple Watch); the watch asks when its app is first opened. Reading heart rate on the phone is not asked yet (package H2).
- **Shortcut:** "Start Workout" (`App/Intents/`): opens the Start tab; with a template it starts it; with a workout open it
  shows that one.
- **Debug:** `-gymlogHealthFake ok|fail|hang|freeze` (`freeze`: every Health call blocks its thread for good). With the UI-test store the Health sheet never shows.
- **Checked** in a paired iPhone + Watch simulator (iOS / watchOS 27.2), by reading the watch's Health database: a start on the
  phone woke the closed watch app and recorded from the phone's start; Finish saved the phone's exact end; pause then discard
  saved and then deleted; Discard saved nothing; a killed watch app got its session back and saved it with an end 30 s in the
  past. With the watch app closed at each pause (three full runs, 6 of 6 resumes): resume woke it and a second Health workout was saved, with the
  phone's exact end; discard while paused deleted both parts. **Never run on a real watch:** heart rate, rings, wake with the wrist down, Apple's Workout app already running.
- **Open, not fixed (verifier, 2026-12-30):**
  - P2: a session's error that comes more than 0.5 s after its end is still read as "another app took over": no Health workout for
    the rest of that stretch (`WorkoutManager.endedUnlessFailed`).
  - P3: the watch loses the workout without word how it ended: saved up to that moment, the 3 h rule is not used
    (`HealthRecorder`, `goneAt`).
  - P3: two active workouts at launch: the older one is paused at its newest tick, not before a break (`WorkoutPause.enforceSingleActive`).
  - P3: a workout paused by an old build without pause spans can come out 0 min long.
  - The watch app itself still asks Health on its main thread (`WorkoutManager.mayStart`); it can hold up the watch's screen, never the phone.
- **How to repeat that:** `simctl pair <watch> <phone>`, install the phone app, then `GymLog.app/Watch/GymLogWatch.app` on the watch,
  allow Health on the watch once, drive the phone with `simctl launch` (an `xcodebuild test` reinstalls the phone app and
  the link then says "not installed"). Keep the Mac awake (`caffeinate`): both simulators freeze when it sleeps.
- Tests: `HealthRecorderTests.swift` (two suites), `UITests/HealthTests.swift`.

## Recap 1 / Safety 1 / Health 1: combined run on `recap1` (Claude, 2026-12-30)

- `recap1` = master `ed97c24` + plan doc + recap engine and screens + safety fixes + phone Health entitlement + Health 1
  (watch workout start, "Start Workout" shortcut, forgotten-workout rule). Not on master, not in TestFlight.
- Verifier on Health 1: first pass BROKEN (P1: `HKHealthStore.authorizationStatus` ran on the main thread on every
  session change; with the Health service slow or frozen the phone froze and a ticked set could be lost). Fixed in
  `aabf03e` (all phone Health calls go through `App/Health/PhoneHealth.swift` on their own queue; cheap checks first).
  Second pass HOLDS at `aabf03e`: real frozen `healthd`, ticks saved in every case.
- Full run on the merged branch (simulator, iOS 27.2): core "Test run with 330 tests in 48 suites passed" and
  "Executed 82 tests, with 1 test skipped and 0 failures"; UI "Executed 176 tests, with 18 tests skipped and 1 failure".
  The one failure was `Pass5Tests.testHistoryDiagrams`: it looked for a workout in the newest 3 weeks and the last
  workout was Dec 11. Test now looks at 12 weeks; rerun alone: "Executed 1 test, with 0 failures".
  The full 176 were not rerun after that one-line test change.
- Open P3s from the second verifier pass: the frozen-Health UI test also passes on the old app unless the new fake is
  added there; a workout with nothing ticked that was paused at its start can still come out 0 min; start moved past the
  early ticks then sets days later ends "now" without asking; Settings shows the watch switch Off while Health hangs.
- Open, watch side: `WorkoutManager.mayStart` still asks Health on the watch's main thread; the 0.5 s late-reason case.
- Never run on a real phone or watch. Archive signing with the phone Health entitlement is unproven.
- Landing needs Johnny's yes (touches `project.yml`, entitlements, `Info.plist`, backup code). Next build number: 10.

## Build 10 uploaded (Claude, 2026-12-30)

- Johnny said "Ship" in chat. `recap1` merged into `master` (`60145e3`); `scripts/testflight.sh 10`: "checks OK: build 10",
  EXPORT SUCCEEDED, "Uploaded GymLog". Archive signing with the phone Health entitlement worked.
- Build 10 = build 9 + recaps (card on Profile) + safety fixes + Apple Watch workout start + "Start Workout" shortcut.
- First real test: open GymLog on the watch once (allow Health + notifications), turn on Settings > Workouts >
  Record on Apple Watch, start a workout on the phone with the watch app closed, pause/resume, finish, check Fitness.
- Next: H2 (heart rate and calories in recaps, fallback plain workout write), iCloud backup once Johnny says
  "iCloud is on", a 60-day rebuild cadence for the 90-day TestFlight limit, open P3s listed above.

## Wrap-up of the build 10 chat (Claude, 2026-12-30)

- Shipped: build 10 in TestFlight (VALID), `master` has it. Nothing in progress, nothing uncommitted, no agents running.
  This repo has no git remote, so there is nothing to push.
- Needs Johnny: install build 10 and do the watch setup and first-workout test above; say "iCloud is on" when the
  portal step is done; decide on the 60-day rebuild (default yes) and on removing Strong's name from in-app text.
- Left on disk on purpose (not deleted without his OK): agent worktrees and branches under `.claude/worktrees/`
  (integration/`recap1`, the refine2, sweep1 and this round's agent branches), a scratch worktree `wt-b5` in the
  session scratchpad, and untracked `docs/reference/shots/pass9-iconset-*.png` and `pass10-iconset-*.png`.
- Verifier evidence was in a temp folder and may be gone; the findings that matter are written above.

## Leftovers 1: open P2/P3s from the build 10 verifiers (Claude, 2026-12-31, branch `leftovers1`)

- **Watch, P2:** a session that ended before it ever ran (watchOS refused it, its reason late) was read as "another app took
  over" and blocked for the stretch. Now: never ran = refused, not blocked; tried again at the next wake or when the app is
  in front (`WorkoutManager.ended`). A session that ran and was ended is still left alone.
- **Watch:** Health permission is read off the main thread (`WorkoutManager.readAccess`, cached in `access`); `mayStart`
  and `askIfNeeded` use the cached value.
- **Watch, P3:** workout gone with no word from the phone, noticed only after a 3 h+ break (watch asleep): ends at the last
  set, not when noticed (`HealthRecorder.tick`, test `goneAfterABreakEndsAtTheLastSet`).
- **P3:** two active workouts at launch: the older is paused before its break, like Finish would end it
  (`WorkoutPause.enforceSingleActive`, test `repairPausesAForgottenWorkoutBeforeItsBreak`, seen failing first).
- **P3:** a successful retry save no longer clears every lock-screen "not saved" note: only the ones it settled
  (`LockScreenFailureStore.settle`, test `testASaveSettlesOnlyWhatItSaved`).
- **Left as accepted, with reasons:** 0 min for a workout paused by a pre-spans build (needs `Models.swift`, never-land; no
  such workout can still be open); start moved past early ticks / paused at its start with nothing ticked (needs a hand-edited
  start, rare); Settings switch shows Off while Health hangs (only with a frozen health service); rest overstated after a
  failed lock-screen Done (cosmetic); no note for in-app changes lost to a kill while saves fail (he saw the banner);
  frozen-Health UI test weakness (test-only).
- Verifier (Opus) on 36c4931: HOLDS, no P0-P2. Its P3s fixed after: reads that overlap no longer drop what waits on them
  (the permission ask on opening the app), a wake re-reads the permission (he may have allowed it in Settings since) and
  starts the session when a slow read lands (only 4-30 s after the wake, after the snapshot has had its chance to backdate the start). Accepted: a workout resumed after its break is paused at the resume, not before
  the break (still better than before); a skipped-rest note from an earlier run goes with any good retry save (as before).
- Never run on a real watch. Only a watch can confirm the refused-start retry and the permission timing.

## Build 11 uploaded (Claude, 2026-12-31)

- Johnny said "land it and ship build 11". `build11` = master + `leftovers1` (verifier HOLDS at d93fd5b after two fix rounds)
  + `charts1` (chart scrub + range reshape), fast-forwarded onto `master` (`aa850ee`).
- Checks on the merged branch: GymCore "Test run with 332 tests in 48 suites passed", XCTest "Executed 83 tests, with 1 test
  skipped and 0 failures"; full UI run "Executed 176 tests, with 18 tests skipped and 0 failures", TEST SUCCEEDED.
- `scripts/testflight.sh 11`: "checks OK: build 11", EXPORT SUCCEEDED, "Uploaded GymLog".
- Try on your phone: drag a finger across an exercise chart (Charts tab); the watch fixes only show on a real watch.
- Next: build 12 = the MoneyHabits-style top bar (branch `bars1`, Johnny chose "the mix": Settings + Recap left on every
  tab, each tab's own buttons right). Waiting on Johnny: time zone of start times (shown in the phone's current zone; he
  is on Pacific now, history is Eastern) and "Longest streak" wording.

## Build 12 uploaded: top bar after MoneyHabits (Claude, 2026-12-31)

- Johnny chose "the mix": a small pinned title between two glass pills (`App/UI/TopBar.swift`, `.pinnedTopBar`). Left on every
  tab: Settings and Recap (`RootSheets`, presented once by `RootTabs`). Right: Start = search templates + new template (moved
  up from the Templates row), Exercises = new exercise, History and Profile = nothing. History has no calendar button (its
  List / Calendar / Weeks switch covers it). The big scrolling titles and the date line above "Start Workout" are gone;
  `ScreenHeader` and `HeaderDate` were removed (`HeaderIconButton` and `SearchField` live on in `HeaderControls.swift`).
- Identifiers kept: `screenTitle-<title>`, `settingsButton`, `newExercise`, "Search templates", "New template". Two
  `Sweep2TabTests` now mark scroll position by the first item on the page, not the pinned title.
- Full UI run on `bars1`: "Executed 176 tests, with 18 tests skipped and 1 failure" (`testRetapPopsPushedScreen`, the pinned
  title again); fixed in the test only, `Sweep2TabTests` rerun: "Executed 6 tests, with 0 failures". The app binary did not
  change after the full run. `scripts/testflight.sh 12`: "checks OK: build 12", EXPORT SUCCEEDED, "Uploaded GymLog".
- **Lesson:** a first full run overnight crawled (tests 26 s → 950 s, "Wait for app to idle" timeouts) because the Mac
  slept. Run long UI suites under `caffeinate -dims`. Also: a UI run rewrites `docs/reference/shots/*.png`; never
  `git add -A` after one.
- Waiting on Johnny: time zone of "Usual start time" (phone's current zone; history is Eastern) and "Longest streak" wording.

## Build 13: workouts record their time zone (Claude, 2026-12-31)

- Johnny: "Usual start time" showed 2–3 PM; he trains around 5 PM Eastern, and the phone is on Pacific now. Root cause:
  stats and History read clock times in the phone's current zone. Fix (branch `tz1`, merged `7f1883e`):
  - `Workout.timeZoneID` (optional, lightweight migration). New workouts save the phone's zone; the Strong import saves
    its parse zone (New York); backups carry it (old backups restore as nil). nil reads as `Workout.homeTimeZone` (New
    York): Johnny confirmed the workouts he logged in GymLog before this were Eastern too.
  - Usual start hour, History cards and detail, exercise History and the Edit sheet's Start/End use the workout's
    zone. History adds the zone ("7:33 PM EST") when it isn't the phone's.
  - Profile "Longest streak" → "Most weeks in a row".
- Not changed: which day or week a workout counts in still follows the phone's zone. That only matters near midnight while
  travelling; none of his history starts 9 PM–4 AM.
- Verifier on 599b6d2: BROKEN, P2 (exercise History and the Edit sheet still used the phone's zone). Fixed in cdce657.
  Migration, old backups, re-import idempotency and rollback to build 12 all checked by the verifier.
- Checks: GymCore "Test run with 334 tests in 48 suites passed", XCTest "Executed 83 tests, with 1 test skipped and 0
  failures"; full UI run "Executed 176 tests, with 18 tests skipped and 1 failure": `RecapTests.testShareSheetOpensAndCancels`
  ("still on the summary" right after the share sheet closed). It passed 3/3 alone and in the earlier Recap-only run, and
  it doesn't touch this change. Treated as a flake; watch it.
- `scripts/testflight.sh 13`: "checks OK: build 13", EXPORT SUCCEEDED, "Uploaded GymLog".

## Build 14: launch pass for outside testers (Claude, 2026-12-31)

Johnny asked for a review as if a few hundred testers got the app tomorrow (`docs/REVIEW-LAUNCH.md`, Fable), then
"launch multi agents to handle all of this". Five Opus builders worked in parallel on `launch-firstrun`,
`launch-units`, `launch-workout`, `launch-profile` and `launch-extras`, each followed by a verifier. All were
combined on `launch`, with the verifiers' fixes, plus `launch-kg`.

- **First run:** new installs start empty. The bundled history is imported only in UI-test stores and is left out of
  Release builds (`project.yml`). There's a 3-step welcome (unit, weekly goal, start empty or import a Strong/Hevy CSV),
  a "Create template" button plus 3 starter templates on an empty Start, and one line explaining rest alerts before
  iOS asks. Existing installs (Johnny's) keep everything and see no welcome.
- **Units:** a kg/lb setting and a cm/ft-in setting (`weightUnit`, `heightUnit` in the App Group defaults). Storage stays
  lb; display and input convert everywhere (set table, keypad, history, charts, Profile, Recap, widgets, watch).
  Decimal comma works. Strong CSV import and export follow the setting (Strong has no unit column), and semicolon
  files with decimal commas import.
- **Logging:**
  - Next after typed reps ticks the set and starts the rest.
  - "Save as Template" on the finish screen.
  - Blank sets are dropped at Finish; with nothing ticked, the usual prompt still asks.
  - No records on an exercise's first session (History, Profile, exercise History).
  - Muscle figure collapsed by default; Deadlift muscles fixed; focus metric moved into the "…" menu.
- **Profile:**
  - "Sets per body part" labels fixed.
  - The lifetime tiles are replaced by "3 of 3 this week · 9 of the last 12 weeks on goal".
  - Lifts show as going up / flat / slipping / stuck, with real sets.
  - "Not trained in 10+ days" on Start lists only parts you normally train.
  - Words under the tab icons; Settings is titled "Settings".
- **Extras:**
  - Plate calculator (from a barbell exercise's "…" menu).
  - Hevy CSV import.
  - Privacy manifest files; draft policy at `docs/PRIVACY.md` for Johnny to host.
  - Neutral default exercise video search. Johnny may want to set his channel again in Settings.
- **Time zone:** the year recap's "Usual time" shows the zone ("5–6 PM ET").
- **Checks:**
  - GymCore "Test run with 378 tests in 55 suites passed".
  - Full UI run: "Executed 179 tests, with 18 tests skipped and 6 failures" in 3 tests. All 3 came from branch clashes:
    tab words counted as page content (test fix), and Profile's lift rows reused the Recap's `liftTrend` identifier
    (renamed `profileLiftTrend`).
  - Rerun on the final branch (Pass6ShotsTests, RecapTests, SettingsUITests, BackupUITests): "Executed 30 tests, with 0
    failures", TEST SUCCEEDED. GymCore on the final branch: "Test run with 378 tests in 55 suites passed".
- `scripts/testflight.sh 14`: "checks OK: build 14", EXPORT SUCCEEDED, "Uploaded GymLog".
- **Not done, needs Johnny:**
  - Supersets (changes how workouts are stored).
  - iCloud backups (his step in the developer portal).
  - Hosting the privacy policy.
  - The App Store Connect app name ("GymLog Personal").
- **Known P3s:**
  - Changing kg/lb during an open workout shows the old unit until reopened.
  - The Hevy importer can put a warm-up on the wrong block when an exercise repeats back to back.
  - The rest alert card can be skipped if Start is tapped within moments of the welcome.

## Build 15: new colour theme, a colour per tab (Claude, 2027-01-01)

Johnny wanted a new look without losing the layout he knows: "it was just the ui wise like the theme i guess i wanted
to update". Layout changes, a condensed font, a paper "logbook" look and an all-grey theme were all tried in mock-ups or
on a branch and rejected. What shipped is colour and depth only. Decision record: `docs/PLAN-HEALTH-ACTIVITIES.md`,
"Design direction". Built by an Opus agent on `theme-iron`, checked by a separate verifier, merged as `b2b1d94`.

- **Base:** graphite `18191B` and chalk text `F1EFEA`. Cards are shaded with a lit top edge and a soft shadow
  (`cardStyle`); each screen has a glow at the top in its colour (`screenBackground()`).
- **A colour per tab, live:** Profile and Recap pink `F07FD0`; Start, the workout sheet, the finish screen and the
  welcome sky `4FA8FF`; History and Exercises indigo `8590FF`. The selected tab's icon and label take the colour.
  - One palette per colour and a `\.accentPalette` environment value in `App/Theme.swift`; `.accentPalette(_:)` also
    sets the system tint. Set per tab page in `RootView`, on the root sheets and on the workout sheet.
  - Views read `Theme.tabAccent`. `Theme.accent` stays as fixed sky for the backup, import and data-settings files,
    which were not edited, so Settings > Data shows a sky progress bar even when opened from Profile.
  - Settings takes the colour of the tab it was opened from. Recap is always pink. The workout sheet is always sky.
  - Widgets, the Live Activity, the watch app and the AccentColor asset are fixed sky.
- **Ruled out as accents:** violet (same hue as the drop-set purple) and teal or cyan (too close to done green).
- **Meaning colours:** danger red, warm-up orange and drop-set purple are unchanged. Done green (`34D17A` to `3CCB7F`)
  and record gold (`FFC233` to `E9B949`) are slightly softer; Johnny said to keep them.
- **Copy:** the body map line is now "Brighter = more sets" (it said "Brighter blue").
- **Checks:**
  - GymCore: "Test run with 378 tests in 55 suites passed".
  - Verifier: HOLDS. Release simulator build succeeded with the watch app and widgets; no protected file touched.
  - Scrolling, `Sweep2FrameTests` twice on master and twice on the branch: History list down 26 and 19 slow frames
    before, 24 and 22 after. No measurable cost from the shadows.
  - Full UI run on `e7fd10b`: "Executed 179 tests, with 18 tests skipped and 0 failures", TEST SUCCEEDED.
- `scripts/testflight.sh 15`: "checks OK: build 15", EXPORT SUCCEEDED, "Uploaded GymLog" (5:10 AM ET).
- **Try on the phone:** widgets, the Live Activity rest bar and the watch in sky; fast tab switching.
- **Known P3s:**
  - Settings opened from Profile turns sky if the Start Workout shortcut fires while it is open.
  - The in-workout exercise card has shading but no drop shadow (List rows clip it).
  - `Sweep2FrameTests.testWeeksToggle` crashes when the newest three weeks of the test data have no workouts (line
    72, also on master). It is opt-in and not part of the normal run.
- **Next:** Apple Health workouts (`docs/PLAN-HEALTH-ACTIVITIES.md`): core logic is on `health-core` (`ea8364f`), the
  reader and Settings choice are being built on `health`. Not merged.

## Lesson: the three-simulator test trial was cut off by the lid closing (Claude, 2027-01-01, corrected the same day)

Johnny asked for a faster way than the 2-hour full UI run and said yes to trying three simulators side by side
(`xcodebuild test -parallel-testing-enabled YES -parallel-testing-worker-count 3`, on the tested commit `e7fd10b`).

- **What really happened** (`pmset -g log`): the trial started at 5:22 AM ET. At 5:39 AM ET the Mac went onto battery
  and at 5:41 AM ET it entered "Clamshell Sleep": the lid was closed. From then on it woke for under a minute every
  15 minutes, all day. `caffeinate` cannot hold a closed MacBook awake on battery.
- **What the 19 minutes showed:** booting the three clones took the load average to about 450 and swap from 8.5 GB to
  15 GB in the first five minutes. After that 45 tests passed and none failed, about twice the speed of one simulator.
- **My wrong first reading:** I told Johnny the simulator service had hung for two hours. It had not; the Mac was
  asleep. The load numbers of 200+ I quoted were taken during the short wake-ups. I concluded before looking at the
  power log.
- **So the trial is unfinished, not failed.** The open cost is the start-up spike (6.5 GB more swap). A fair retry
  needs the Mac on power with the lid open, and Johnny's yes.
- **Rules from it:**
  - Before any run longer than a few minutes, check `pmset -g batt`; during a "hang", check
    `pmset -g log | grep -E "Entering Sleep|Wake from"` before blaming the code or the simulator.
  - A long unattended run needs a watchdog that stops it when no test has passed for 10 minutes.
  - Parallel clones are in their own device set (`xcrun simctl --set testing ...`); the normal `simctl list` shows
    none of them.
- **Other ways to shorten the run, not tried:** run the picture-taking tests (about a quarter of the time) nightly
  instead of before every build; run only the classes a small change touches.
